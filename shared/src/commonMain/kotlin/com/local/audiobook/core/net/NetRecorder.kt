package com.local.audiobook.core.net

import io.ktor.client.HttpClientConfig
import io.ktor.client.call.HttpClientCall
import io.ktor.client.plugins.observer.ResponseObserver
import io.ktor.client.statement.HttpResponse
import io.ktor.client.statement.bodyAsBytes
import io.ktor.http.HttpHeaders
import kotlinx.atomicfu.atomic
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel

/**
 * 引擎请求记录器（commonMain，零第三方依赖）。
 *
 * 【为什么要有它】引擎跑在 Kotlin 侧，Swift 壳完全看不见它请求过什么：
 * 真机上「某个源突然播不了」只能靠猜 —— 是地址没解析出来，还是解析出来了但 CDN 回 403？
 * 装了它以后，壳打开「我的 → 运行日志」时拉一次，每条请求都落进 App 自己的日志文件，
 * 用户分享日志时排障的人直接能看到引擎这一侧发生了什么。
 *
 * 【实现纪律】
 *  · commonMain 不能用 synchronized / Thread / java.* / System.currentTimeMillis ——
 *    并发交给 kotlinx.coroutines 的 Channel（本身线程安全），时间取 Ktor 的 GMTDate
 *    （requestTime / responseTime），计数用 atomicfu（commonMain 已有先例）。
 *  · 环形缓冲 256 条：满了丢最旧的（BufferOverflow.DROP_OLDEST），永不阻塞请求线程，
 *    也永不因为日志把磁盘写爆。
 *  · 非 suspend 的 drain()：Swift 侧（K-N 桥）直接同步调用，不需要 completionHandler。
 *
 * 【为什么不记正文/query】
 * 日志会被用户分享出去。query 里常带 token、签名、手机号；正文里可能有 Cookie 回显。
 * 记「方法 + host + 路径 + 状态码 + 长度 + 耗时」已经够定位哪个源的哪个接口坏了。
 */
internal object NetRecorder {

    /** 环形缓冲容量：够看「最近 256 次引擎请求」，再多也没人翻 */
    private const val CAPACITY = 256

    // 正文上限 MAX_OBSERVE_BYTES 放在文件末尾（顶层函数也要用它，见那里的注释）

    /** 路径截断长度：日志页一行就手机屏那么宽，超过 96 字符的部分对排障没用 */
    private const val PATH_LIMIT = 96

    /** 满了丢最旧 —— 这就是「环形」两个字的全部实现 */
    private val buffer: Channel<String> = Channel(
        capacity = CAPACITY,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
        onUndeliveredElement = { dropped.incrementAndGet() },
    )

    /** 被丢弃的条数：日志里少了东西时，得能说清是「没记」还是「记了被挤掉」 */
    private val dropped = atomic(0)

    /** 记一条（非 suspend，任何线程可调；满了丢最旧，不阻塞） */
    fun record(line: String) {
        buffer.trySend(line)
    }

    /**
     * 取走并清空缓冲区，一行一条（换行分隔）。
     * 没有内容时返回空串 —— Swift 侧据此判断「这段真的没有引擎请求」。
     * 非 suspend：Swift 打开日志页时直接同步拉，不绕 completionHandler。
     */
    fun drain(): String {
        val out = StringBuilder()
        var count = 0
        while (true) {
            val r = buffer.tryReceive()
            if (!r.isSuccess) break
            val line = r.getOrNull() ?: continue
            if (count > 0) out.append('\n')
            out.append(line)
            count++
        }
        // 【2026-12-09】丢包计数必须**先读再判空**：
        // 原来 count == 0 就 return ""，而 dropped 只在非空分支里被读走 ——
        // 于是「这一轮全被挤掉了（缓冲里正好一条不剩）」这种情况会把计数静默吞掉，
        // 排障时看到的日志「干干净净」，实际丢了 N 条。
        val lost = dropped.getAndSet(0)
        if (count == 0 && lost == 0) return ""
        if (lost > 0) {
            if (count > 0) out.append('\n')
            out.append("dropped=").append(lost).append("（缓冲已满，最旧丢弃）")
        }
        return out.toString()
    }

    // ---------- 行格式（internal：安装函数与本文件共用） ----------

    internal fun line(resp: HttpResponse, bodyBytes: Int): String {
        val req = resp.call.request
        val url = req.url
        return buildString {
            append(req.method.value)
            append(' ')
            append(url.host)
            append(pathOf(url.encodedPath))
            append(" status=")
            append(resp.status.value)
            append(" len=")
            append(bodyBytes)
            // 耗时取 Ktor 自己记的 requestTime/responseTime（不额外记状态、不用系统时钟）。
            // 拿不到（0 / 反序）就不写，免得日志里出现 took=0ms 这种假数据。
            val rt = resp.requestTime.timestamp
            val took = resp.responseTime.timestamp - rt
            if (rt > 0 && took in 0 until 600_000L) {
                append(" took=")
                append(took)
                append("ms")
            }
        }
    }

    /** 被 filter 挡下的那类：只记元信息，正文一个字都不碰 */
    internal fun skipLine(call: HttpClientCall, headerLen: Long): String {
        val url = call.request.url
        return buildString {
            append(call.request.method.value)
            append(' ')
            append(url.host)
            append(pathOf(url.encodedPath))
            append(" status=")
            append(call.response.status.value)
            append(" len=")
            append(if (headerLen < 0) "?" else headerLen.toString())
            append(" body=skipped")
        }
    }

    private fun pathOf(path: String): String =
        if (path.length <= PATH_LIMIT) path else path.take(PATH_LIMIT) + "…"
}

/**
 * 把引擎请求记录器装进一个 HttpClient。用法（放在 client 配置块里）：
 *
 *     HttpClient(Darwin) {
 *         install(HttpTimeout) { ... }
 *         installNetRecorder()
 *     }
 *
 * 插件顺序无所谓：ResponseObserver 挂在「收到响应之后」的钩子上，不参与请求构造。
 *
 * 刻意是 internal：public 顶层函数会把 Ktor 的 HttpClientConfig 带进 K/N 导出的
 * framework 头文件（Ktor 是 implementation 依赖，不参与导出），那种改动要到 macOS 链接阶段
 * 才会炸。internal 不导出，iosMain 同模块照样能调。
 */
internal fun HttpClientConfig<*>.installNetRecorder() {
    install(ResponseObserver) {
        // filter 决定「要不要为这次响应复制一份正文」。返回 false 时连 split 都不会发生，
        // 业务响应原封不动 —— 大响应（无 Content-Length 或超过 256KB）走这条路。
        filter { call: HttpClientCall ->
            val len = call.response.headers[HttpHeaders.ContentLength]?.toLongOrNull() ?: -1L
            val ok = len in 0..MAX_OBSERVE_BYTES
            if (!ok) NetRecorder.record(NetRecorder.skipLine(call, len))
            ok
        }
        onResponse { resp: HttpResponse ->
            // 必须读干净：split 出来的副本不读，业务侧读到缓冲满就会卡在这里。
            // 大小已被 filter 封在 256KB 内，读完不会撑爆内存。
            //
            // 【2026-12-09 记录器不许反过来打断业务】
            // bodyAsBytes() 会抛：对端 RST、连接被取消、响应体已被业务侧消费。
            // 这个 lambda 跑在**业务请求的协程上下文**里，异常会一路上冒到调用方 ——
            // 于是「日志没记成」被放大成「请求失败」，业务拿到 Failed 而不是它本该拿到的响应。
            // 所以这里自己兜住；但 CancellationException 必须原样抛（否则取消传不出去）。
            try {
                val bytes = resp.bodyAsBytes()
                NetRecorder.record(NetRecorder.line(resp, bytes.size))
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Throwable) {
                // 记一条「没读出来的元信息」比什么都不留有用；再失败就算了，绝不影响业务
                runCatching { NetRecorder.record(NetRecorder.skipLine(resp.call, -1L)) }
            }
        }
    }
}

/**
 * 允许观察正文的响应上限（256KB）。
 *
 * 观察器为了不消耗业务响应，会把正文 split 成两份（业务一份、我们一份）。
 * 我们这份是**固定缓冲**的通道：不读就会把业务侧堵死 —— 业务侧读到缓冲满就停下等，
 * 而管道另一头正卡在往我们这份里写。所以两道闸：
 *   ① filter 只放行 Content-Length 已知且 ≤ 256KB 的响应（其余连 split 都不做）；
 *   ② onResponse 里把正文读干净（已在 ① 里封过顶，读起来是纯内存拷贝）。
 * 大响应只记元信息 —— 引擎只拉 JSON，理论上碰不到；真碰到也不值得为它冒卡死的风险。
 */
private const val MAX_OBSERVE_BYTES = 256L * 1024L
