package com.local.audiobook.core.engine

import com.local.audiobook.core.AudioExtractor
import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.ExtractedAudio
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.ErrorClassifier
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.data.ximalaya.XimalayaLinkParser
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

// 播放地址提取器（1–3 级思想）：
// 级1 直链（输入已是音频文件 URL，零请求）→
// 级2 HTML 解析（ksoup，预留接口，当前主路线非网页，不实现）→
// 级3 官方播放接口 + Cookie（bridge get_audio_url 语义对齐：src/url/playUrl 回退链，expires 3600s）。
// 失败按 ErrorClassifier 分类抛 SourceErrors，级间不自动重试（不硬冲）。
class XimalayaAudioExtractor(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val cookieProvider: CookieProvider,
    /**
     * 时钟。baseInfo 的 URL 里带毫秒时间戳（服务端当缓存键用）。
     * 恒传 0 会让同一次安装内**永远命中第一次的缓存**，而 redirect 形态的地址带 buy_key/sign，
     * 是会过期的 —— 第二次播放就可能 403。所以每请求取一次真实时间。
     */
    private val nowMs: () -> Long = { 0L },
) : AudioExtractor {

    /** 多档探测（懒建：只在真要看高码率时才用得上，不占启动开销） */
    private val qualityProbe: XimalayaQualityProbe by lazy {
        // nowMs 必须传给签名：xm-sign 的时间戳就是它，缺了签出来是废串
        XimalayaQualityProbe(fetcher, throttle, cookieProvider, nowMs)
    }

    override suspend fun extract(url: String, timeoutMs: Int): ExtractedAudio {
        // 级1：直链（零请求，最快）
        if (AudioUrlHeaders.isDirectAudio(url)) {
            return ExtractedAudio(url, AudioUrlHeaders.headersFor(url), 0L)
        }

        // 【2026-11-26 P0】喜马门户网页（/sound/{id}、/album/{id}）直接跳级 2，改走客户端通道。
        //
        // 真机报错「源站只给了网页地址，没给音频直链」就是这条路上出来的：
        // Player 把空 url 改写成 https://www.ximalaya.com/sound/{trackId}，
        // 级 2 去解析那个页面，抓到的东西被出口闸拦下，**新的 baseInfo 通道根本没走到**。
        //
        // 这类页面本来就不该爬：音源不在页面里，在客户端接口里。
        val trackIdFromPage = if (url.contains("ximalaya.com")) XimalayaLinkParser.parse(url).trackId else null

        // 级2/4：多级提取器给出的 HTML / JSON / 自定义命中（有就省掉官方接口一次请求）
        // 注意：这里只对「输入本身像页面 URL」的情况尝试，纯数字 trackId 直接走官方接口
        val looksLikePage = url.startsWith("http") && !url.all { ch -> ch.isDigit() } &&
            trackIdFromPage == null   // 喜马自己的页面不进级 2：音源不在 HTML 里
        if (looksLikePage) {
            try {
                val hit = MultistepAudioExtractor.extract(
                    raw = url,
                    bodyFetcher = { target ->
                        val r = throttle.run { fetcher.get(target, AudioUrlHeaders.headersFor(target)) }
                        (r as? FetchOutcome.Ok)?.text
                    },
                )
                if (hit.level != MultistepAudioExtractor.Level.Direct) {
                    guardPlayable(hit.url, "multistep:" + hit.level.label)
                    return ExtractedAudio(hit.url, hit.headers, 0L)
                }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e   // 协程取消必须透传，否则切源/退出时旧请求继续跑满超时
            } catch (e: Throwable) {
                // 提取器失败不致命：继续走官方接口
            }
        }
        // trackId 解析统一走 XimalayaLinkParser（/sound/{id}、?trackId=）；
        // 纯数字输入按本 API 的约定解释为 trackId（extract 是 track 作用域，LinkParser 的纯数字=albumId 语义不变）
        val trackId = trackIdFromPage
            ?: url.trim().takeIf { it.isNotEmpty() && it.all { ch -> ch.isDigit() } }?.toLongOrNull()
            ?: throw SourceErrors.ParseFailed("无法解析 trackId：" + url)

        // ============ 级3：客户端通道 track/baseInfo（2026-11-25 破局） ============
        //
        // 旧实现在这里打 `www.ximalaya.com/revision/play/v1/audio` —— 那个端点已被 dws 风控
        // 接管，要浏览器指纹算出的 xm-sign，命令行侧复刻不了，匿名/假 Cookie 全部 404。
        // 官方客户端走的是 mobile 通道，只要登录 Cookie，不要指纹。实测：
        //   免费集 → isAuthorized=true，playUrl64 = /mobile/redirect/free/play/{id}/1
        //            → 302 → audiopay.cos.tx.xmcdn.com/...m4a?buy_key=...&sign=...（200 audio/x-m4a）
        //   会员集 → 带会员 Cookie 时 isAuthorized=true，同样给 redirect 链
        //   无权限 → isAuthorized=false、playUrl64=null（这是「没权限」，不是「接口坏了」）
        //
        // **这个接口不需要 Cookie 也能问**（免费集会直接给地址），所以不再「无 Cookie 直接抛」——
        // 那样会让未登录用户连前 20 集免费内容都听不了。
        val cookie = cookieProvider.cookie()

        // ============ 级 2.5：登录态高码率探测（128k / 320k，2026-12-01） ============
        //
        // 【为什么放在 baseInfo 前面】baseInfo 只给 redirect 链（= 64k）。真实高码率只能问
        // `mobile-playpage/track/v3/baseInfo`（新版 AES xm-sign + 加密 playUrlList）。
        //
        // 【2026-12-02 起不再要求登录】旧路 revision 匿名必 404，所以以前只在有 Cookie 时才试。
        // playpage 对**免费集**匿名也会回 isAuthorized=true + M4A_128，用户不登录也能听 128k；
        // 未授权时它回 isAuthorized=false，我们据此回落，代价只有一次被 3s 上限罩住的请求。
        //
        // 【为什么不许抛】这条是**增强**不是主路：超时/404/风控/字段不认识，全部当「没有更高档」，
        // 继续走 baseInfo。播放能不能成功，绝不由这条路决定。
        run {
            val tiers = probeQualities(trackId, cookie)
            val top = QualityOptions.pick(QualityOptions.encode(tiers), QualityOptions.AUTO)
            // 【绝不降档】只有**严格高于** baseInfo 的 64k 才替换（任务口径：能拿到 >64k 才替换）；
            // 32k/64k 探到等于白忙，直接走 baseInfo。
            val probedKbps = top?.let { QualityOptions.kbpsOf(it.label) } ?: 0
            // 未知码率（标签兜底成「默认」）不否决，但要留日志，真机才知道到底用了哪档
            if (top != null && (probedKbps == 0 || probedKbps > 64)) {
                if (probedKbps == 0) {
                    QualityLog.quality("ximalaya", listOf(QualityLevel(top.label, top.url)),
                        AudioUrlHeaders.hostOf(top.url).orEmpty(), note = "unknown-bitrate")
                }
                QualityLog.quality(
                    "ximalaya", tiers,
                    AudioUrlHeaders.hostOf(top.url).orEmpty(),
                    note = "picked=" + top.label + " from=playpage",
                )
                return ExtractedAudio(top.url, AudioUrlHeaders.headersFor(top.url), 3_600L)
            }
        }

        val headers = OpenRoutes.clientHeaders() +
            (cookie?.let { mapOf("Cookie" to it) } ?: emptyMap())

        val resp = throttle.run { fetcher.get(OpenRoutes.trackBaseInfo(trackId, nowMs()), headers) }
        if (resp !is FetchOutcome.Ok) {
            val f = resp as FetchOutcome.Failed
            throw SourceErrors.Network(f.kind)
        }
        val info = parse(resp.text) ?: throw SourceErrors.ParseFailed("单集接口响应非JSON")
        fun strOf(k: String): String {
            val v = info[k] as? kotlinx.serialization.json.JsonPrimitive ?: return ""
            if (v is kotlinx.serialization.json.JsonNull) return ""
            return v.content
        }
        val ret = strOf("ret")
        if (ret != "0") {
            // ret=999 是限流（裸 IP 长冷却），ret=1001 是风控校验 —— 不能一律说「解析失败」
            throw when (ret) {
                "999" -> SourceErrors.Network("喜马拉雅限流（ret=999），等一会儿再试")
                "1001" -> SourceErrors.Network("喜马拉雅风控校验（ret=1001），稍后重试")
                "924" -> SourceErrors.NotFound("喜马拉雅说这一集已下架（ret=924）；若是会员内容，登录后重试")
                else -> SourceErrors.ParseFailed("单集接口返回 ret=" + ret)
            }
        }

        // 优先 HQ（aacv1 64k），其次 64k，再次 32k。空串/null 都跳过。
        fun pick(vararg keys: String): String {
            for (k in keys) {
                val v = strOf(k)
                if (v.isNotBlank()) return v
            }
            return ""
        }
        // 【2026-11-27 诊断】真机上「登录了会员却提示上游未返回地址」，需要看清这一集
        // 上游到底给了什么。把关键字段压成一行塞进错误文案 —— 用户截图就能定位，
        // 不用再导日志（日志里也不该出现 Cookie 值）。
        fun len(k: String) = strOf(k).length
        val diag = "isFree=" + strOf("isFree") +
            " isAuth=" + strOf("isAuthorized") +
            " pa164=" + len("playPathAacv164") +
            " p64=" + len("playUrl64") +
            " pa224=" + len("playPathAacv224") +
            " p32=" + len("playUrl32") +
            " hq=" + len("playPathHq") +
            " dl=" + len("downloadUrl") +
            " cookieLen=" + (cookie?.length ?: 0)

        val picked0 = pick("playPathAacv164", "playUrl64", "playPathAacv224", "playUrl32", "playPathHq")
        // 上游偶尔给相对路径（/mobile/redirect/...）：补协议，否则 URL(string:) 会是 nil，死在 loader 之前。
        val picked = if (picked0.startsWith("//")) "https:" + picked0
            else if (picked0.startsWith("/")) "https://mobile.ximalaya.com" + picked0
            else picked0
        if (picked.isBlank()) {
            // 有地址字段但全空 → 说明这一集需要权限（会员未开通 / 未登录 / 超出免费集）
            val authorized = strOf("isAuthorized") == "true"
            val free = strOf("isFree") == "true"
            val msg = when {
                !authorized && cookie == null -> "这一集需要登录喜马拉雅账号（" + diag + "）"
                !authorized && !free -> "这一集需要会员权限，前 20 集免费（" + diag + "）"
                !authorized -> "没有权限播放这一集（" + diag + "）"
                else -> "上游没给这一集的地址（" + diag + "）"
            }
            throw SourceErrors.Vip(msg)
        }
        // redirect 链有几秒时效，expiresInSeconds 给保守值；播放器会自己跟 302（loader 已支持）。
        return ExtractedAudio(picked, emptyMap(), 3_600L)
    }

    // ---- 旧的 revision/play/v1/audio 实现保留在 git 历史里，别再修它 ----
    @Suppress("unused")
    private suspend fun legacyPlayV1Audio(): Nothing =
        throw SourceErrors.ParseFailed("revision/play/v1/audio 需要 xm-sign 指纹签名，已弃用")

    /**
     * 探测 128k/320k 档位。**吞掉一切失败**（网络 / 404 / 风控 / 非 JSON / 字段不认识），
     * 只把协程取消透传出去 —— 否则用户返回上一页后这个请求会继续占着限速队列。
     */
    private suspend fun probeQualities(trackId: Long, cookie: String?): List<QualityLevel> =
        try {
            withTimeoutOrNull(QUALITY_PROBE_TIMEOUT_MS) { qualityProbe.probe(trackId, cookie) }
                ?: emptyList()
        } catch (e: kotlinx.coroutines.CancellationException) {
            if (!currentCoroutineContext().isActive) throw e
            emptyList()
        } catch (e: Throwable) {
            emptyList()
        }

    private companion object {
        /**
         * 探测上限。喜马限速是 1 次/秒，正常「等 1 秒 + RTT」约 1.5 秒；
         * 3 秒还没回来就别等了（含限速排队，1.5 秒会大概率误杀） —— 播放首帧比多一个档位重要。
         */
        const val QUALITY_PROBE_TIMEOUT_MS = 3_000L
    }

    /**
     * 出口闸（2026-11-24 P0）。
     *
     * 真机日志：我们把 https://www.ximalaya.com/sound/{id} 这个网页当成音频播了，
     * AVPlayer 报 -12847。原因：上游字段的值被当“地址”直接透传。
     * 从此以后，不是音频直链就当失败处理，绝不把网页地址当成功结果返回。
     */
    private fun guardPlayable(url: String, from: String) {
        if (AudioUrlHeaders.isPlayableAudio(url)) return
        throw SourceErrors.ParseFailed(
            "源站只给了网页地址，没给音频直链（" + from + "）: " + url.take(120)
        )
    }

    private fun parse(text: String): JsonObject? =
        runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull()
}
