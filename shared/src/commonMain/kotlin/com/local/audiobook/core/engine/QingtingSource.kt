package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import com.local.audiobook.core.BookDetail
import com.local.audiobook.core.Capabilities
import com.local.audiobook.core.Episode
import com.local.audiobook.core.ExtractedAudio
import com.local.audiobook.core.SearchResult
import com.local.audiobook.core.SourceActions
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.engine.Crypto
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.atomicfu.atomic
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope

/**
 * 蜻蜓 FM 源（免登录 + HMAC 签名）
 *
 * 【来源】反编译 sources_by_agg.jar 的 QingTingFM + QingTingFM$getAudioUrlExtractor$1
 *
 * 【完全解开的签名机制】
 *   密钥   HMAC_KEY = "7l8CZ)SgZgM_bkrw"
 *   算法   HMAC-MD5，输出 hex
 *   被签串 "/audiostream/redirect/{channelId}/{programId}" +
 *          "?access_token=&device_id=MOBILESITE&qingting_id=&t={毫秒时间戳}"
 *   （注意：签的是路径+参数，**不含域名**）
 *
 * 【端点】
 *   搜索  https://search.qtfm.cn/v3/search?categoryid=0&k={kw}&page={p}
 *         → 27KB / 30 条 / program_ondemand
 *   频道  https://i.qtfm.cn/capi/channel/{channelId}
 *         → 2.5KB / title / cover / description / program_count
 *   音频  https://audio.qtfm.cn{被签串}&sign={hmacMd5}
 *         → 597,179 字节 / ftypM4A ✓
 *   节目  https://webapi.qtfm.cn/api/mobile/channels/{channelId}/programs?version={v}&page_index={n}
 *         → {total, pageIndex, pageSize=30, programs[]}，全量分页；v = capi/channel 的 data.v
 *   兜底  https://www.qtfm.cn/channels/{channelId}（HTML）
 *         → <script>window.__initStores={...}</script>，只嵌前 30 条
 *
 * 【实测 2026-11-23】搜索和频道不需要签名，只有音频需要
 * 【实测 2026-11-29】capi/channel 只给 latest_program 一条；节目列表要抓频道页 HTML 里的 __initStores。
 *   同一个地址按 UA 给两种 store：移动 UA → VChannelStore.programs{total,items[programId/…]}，
 *   桌面 UA → AlbumStore{album.program_count, plist[id/…]}。两种都认，见 programsFromInitStores。
 */
class QingtingSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val nowMs: () -> Long,
    override val sourceId: String = "qingting",
    override val name: String = "蜻蜓FM",
) : SourceActions {

    override val url = "https://m.qtfm.cn"
    override val desc = "蜻蜓FM，免登录，音频地址用 HMAC-MD5 签名"
    override val capabilities = Capabilities(
        searchable = true, discoverable = false, cacheable = false,
        needsWebView = false, searchVerifiable = false, needsLogin = false,
        // 详情分两段：loadFullPages=false 先给第 1 页（30 条）+ 真实总数；true 再翻完全量
        multipleEpisodePages = true,
    )

    /**
     * webapi 的退避截止时间（nowMs 读数）。收到 HTTP 403/429 时置为 now+60s：期间不再向 webapi 发请求，
     * 详情退回频道页 HTML。为什么不用一个布尔量：QingtingSource 是进程级单例，布尔量一旦置位就永远回不来；
     * 带时间戳才能像 throttle.riskBackoff 那样自动恢复。
     */
    private val webBackoffUntil = atomic(0L)

    // ---------- 搜索 ----------

    override suspend fun search(keywords: String, page: Int): SearchResult {
        val target = "https://search.qtfm.cn/v3/search?categoryid=0&k=" +
            SearchRoutes.enc(keywords) + "&page=" + page
        val root = getJson(target)

        // 结构：data.data.docs[]
        val docs = root["data"]?.asObj()?.get("data")?.asObj()?.get("docs")?.asArr()
            ?: JsonArray(emptyList())

        val books = docs.mapNotNull { el ->
            val o = el.asObj() ?: return@mapNotNull null
            val channelId = o["parent_id"]?.optLong() ?: return@mapNotNull null
            val title = o["title"]?.asStr()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
            Book(
                sourceId = sourceId,
                bookUrl = "https://m.qtfm.cn/channels/" + channelId,
                title = title,
                author = "",
                coverUrl = o["cover"]?.asStr() ?: "",
                intro = o["description"]?.asStr()?.take(300) ?: "",
                albumId = channelId,
                trackCount = 0L,
                playCount = o["playcount"]?.optLong() ?: 0L,
                isFinished = false,
            )
        }

        return SearchResult(books, if (books.isNotEmpty()) page + 1 else page, sourceId, page,
            if (books.isEmpty()) "蜻蜓没搜到" else null)
    }

    // ---------- 频道详情 ----------

    override suspend fun bookDetail(bookUrl: String, loadEpisodes: Boolean, loadFullPages: Boolean,
                                cancel: com.local.audiobook.core.CancelToken): BookDetail {
        val channelId = Regex("channels/(\\d+)").find(bookUrl)?.groupValues?.get(1)
            ?: bookUrl.filter { it.isDigit() }.takeIf { it.isNotEmpty() }
            ?: throw SourceErrors.ParseFailed("无法解析 channelId：" + bookUrl)

        val root = getJson("https://i.qtfm.cn/capi/channel/" + channelId)
        val d = root["data"]?.asObj() ?: throw SourceErrors.NotFound(bookUrl)

        var book = Book(
            sourceId = sourceId,
            bookUrl = "https://m.qtfm.cn/channels/" + channelId,
            title = d["title"]?.asStr() ?: ("蜻蜓频道 " + channelId),
            author = d["podcasters"]?.asArr()?.joinToString(" ") {
                it.asObj()?.get("nick_name")?.asStr() ?: ""
            }?.trim() ?: "",
            coverUrl = d["cover"]?.asStr() ?: "",
            intro = d["description"]?.asStr()?.take(500) ?: "",
            albumId = channelId.toLongOrNull() ?: 0L,
            trackCount = d["program_count"]?.optLong() ?: 0L,
            playCount = d["playcount"]?.optLong() ?: 0L,
            isFinished = d["finished"]?.asStr() == "1",
        )

        if (!loadEpisodes) return BookDetail(book, emptyList())

        // 【2026-11-29 用户实测「只出 1 集」】capi/channel 的 latest_program 只有最新一条，
        // 几百集的书详情也只给 1 集。节目列表三条路，按优先级：
        //   ① webapi.qtfm.cn 分页接口（需要 capi 给的频道版本号 data.v）；
        //   ② 频道页 HTML 的 window.__initStores（只嵌前 30 条，webapi 不可用时的兜底）；
        //   ③ latest_program（只剩最新一条，页面也解析不出时的兜底）。
        // 任何一路失败只影响节目列表 —— 退回下一路，不让整本详情失败；
        // 协程取消必须透传（catch Throwable 会把它吞掉，Swift 超时后就收不回限速锁）。
        //
        // 【2026-11-29 两段式】loadFullPages=false 是 Swift「先出首屏」那一跳：只拿第 1 页（30 条），
        // trackCount 给接口报的真实总数、不钳（与喜马首屏语义一致），其余页等 true 再翻 ——
        // 以前这里无视 loadFullPages，310 集的频道首屏也翻完整本（12 次请求 2.5–4 秒）。
        val programs = try {
            channelPrograms(channelId, d["v"]?.asStr() ?: "", book.coverUrl, loadFullPages)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
        if (programs != null && programs.episodes.isNotEmpty()) {
            // 总数口径：首屏 = total（真实总数，Swift 拿它决定要不要发全量那一跳）；
            // 全量时诚实 —— 拿到全部 = total，只拿到一部分（某页失败 / 40 页封顶）= 实际条数，承诺兑现不了就别承诺。
            val count = if (loadFullPages) {
                if (programs.total > 0L) minOf(programs.total, programs.episodes.size.toLong()) else 0L
            } else programs.total
            if (count > 0L && book.trackCount != count) {
                book = book.copy(trackCount = count)
            }
            return BookDetail(book, programs.episodes)
        }

        // P0-1：latest_program 可能是字符串（标题）也可能是对象（含 id）。
        // 实测 i.qtfm.cn/capi/channel/403408 返回的是字符串，asObj() 得 null → 永远 0 章。
        val eps = mutableListOf<Episode>()
        when (val lp = d["latest_program"]) {
            is JsonObject -> {
                val pid = lp["id"]?.optLong()
                if (pid != null) {
                    eps.add(Episode(
                        title = lp["title"]?.asStr() ?: "最新一期",
                        url = "qtfm://play/" + channelId + "/" + pid,
                        trackId = pid,
                        index = 1,
                        durationMs = (lp["duration"]?.optLong() ?: 0L) * 1000,
                        coverUrl = book.coverUrl,
                    ))
                }
            }
            is JsonPrimitive -> {
                // 字符串形态：只有标题，没有 id。尝试用搜索结果的 program id 兜底。
                // 搜索时 parent_id 就是 channelId，id 是 program id。
                // 这里如果没有 id，只能提示「需通过搜索进入该集」。
                val title = lp.content
                if (title.isNotBlank()) {
                    eps.add(Episode(
                        title = title,
                        url = "qtfm://channel/" + channelId + "/latest",
                        trackId = 0L,
                        index = 1,
                        durationMs = 0L,
                        coverUrl = book.coverUrl,
                    ))
                }
            }
            else -> {}
        }

        return BookDetail(book, eps)
    }

    /**
     * 节目列表解析结果。episodes 按接口给定顺序（index 从 1 起、连续）；total 是接口声明的节目总数（拿不到为 0）。
     */
    private class ChannelPrograms(val episodes: List<Episode>, val total: Long)

    /** 一页 webapi 节目：episodes（index 先按页内 1 起，组装时统一重排）、total、pageSize */
    private class ProgramPage(val episodes: List<Episode>, val total: Long, val pageSize: Int)

    /**
     * 节目列表：webapi 优先，拿不到再退回频道页 HTML 的 __initStores（只前 30 条）。
     * 两路都拿不到 → null（调用方再退回 latest_program）。
     *
     * 【P2 失败兜底】webapi 任何失败（第 1 页网络错 / 404 / 改版 / 退避期内）都退回 HTML，不让整本只剩 latest_program；
     * 协程取消照常透传。webapi 刚吃过 403/429 的 60 秒内直接不发请求（见 webBackoffUntil）。
     */
    private suspend fun channelPrograms(channelId: String, v: String, coverUrl: String, loadFullPages: Boolean): ChannelPrograms? {
        if (v.isNotBlank() && nowMs() >= webBackoffUntil.value) {
            val web = try {
                webPrograms(channelId, v, coverUrl, loadFullPages)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                null
            }
            if (web != null && web.episodes.isNotEmpty()) return web
        }
        return try {
            htmlPrograms(channelId, coverUrl)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
    }

    /**
     * webapi 分页（全量）：
     *   GET https://webapi.qtfm.cn/api/mobile/channels/{id}/programs?version={v}&page_index={n}
     *   → {total, pageIndex, pageSize(=30), programs[]}；page_size 参数被忽略；超过末页返回 404；没有 version 直接 404。
     * v 是频道版本号（capi/channel 的 data.v），所以只能在拿到书头之后请求。
     *
     * 【2026-11-29 实测 496717】total=310，page_index 1..10 各 30 条，11 页 10 条 —— 频道页 HTML 只嵌前 30 条，
     * 310 集的频道必须走这里才有全量。
     *
     * 分页纪律与 XimalayaOpenSource 一致：第 1 页先探 total / pageSize 算末页，总页数封顶 40（= 1200 集）；
     * 其余页由固定 3 个 worker 领页并发取（runBulk，最多 3 个在飞、150ms 起始间隔）。某页失败只让这一页缺席 ——
     * 组装时从第 1 页起连续取，遇到第一个缺页就停（不给中间有洞的列表）。第 1 页就拿不到 → null。
     *
     * loadFullPages=false（首屏）：只取第 1 页就返回，total 原样带回去（调用方不钳）。
     */
    private suspend fun webPrograms(channelId: String, v: String, coverUrl: String, loadFullPages: Boolean): ChannelPrograms? {
        val first = fetchProgramPage(channelId, v, 1, coverUrl, guarded = false) ?: return null
        if (first.episodes.isEmpty()) return null
        if (!loadFullPages) return ChannelPrograms(reindex(first.episodes), first.total)
        val pageSize = first.pageSize
        val lastPage = if (first.total > 0L) {
            minOf(((first.total + pageSize - 1) / pageSize).toInt(), MAX_PROGRAM_PAGES)
        } else 1
        val pages = arrayOfNulls<List<Episode>>(lastPage + 1)
        pages[1] = first.episodes
        if (lastPage > 1) {
            // 【2026-11-29 403 后的空等】以前每页一个 async，全部直接进 runBulk 排队：riskBackoff 之后闸内等待
            // 从 150ms 变成 1 秒，第 3..40 页每页都要在锁里等满 1 秒才被「发请求前检查」跳过 ——
            // 40 页频道要 38 秒、11 页要 8 秒才返回。现在固定 3 个 worker 从原子计数器领页：
            // 每轮先在闸外看退避（过期才继续），再 runBulk { 发请求前再查一次 }，再领下一页。
            // 退避一命中，worker 领到下一页就直接退出，不再进闸空等；任何时刻最多 3 个协程在 runBulk。
            val next = atomic(2)
            coroutineScope {
                repeat(PROGRAM_WORKERS) {
                    async {
                        while (true) {
                            val pg = next.getAndAdd(1)
                            if (pg > lastPage) return@async
                            if (nowMs() < webBackoffUntil.value) return@async
                            pages[pg] = fetchProgramPageSafe(channelId, v, pg, coverUrl)?.episodes
                        }
                    }
                }
            }
        }
        val eps = ArrayList<Episode>()
        for (pg in 1..lastPage) {
            val part = pages[pg] ?: break
            if (part.isEmpty()) break
            eps.addAll(part)
        }
        return ChannelPrograms(reindex(eps), first.total)
    }

    /**
     * 第 2 页起用：单页失败只让这一页缺席，协程取消照常透传。
     * 发请求前先看退避：兄弟页刚吃了 403/429，这一页就不发了（不 cancel —— 取消会把整本变成 CancellationException）。
     */
    private suspend fun fetchProgramPageSafe(channelId: String, v: String, page: Int, coverUrl: String): ProgramPage? {
        if (nowMs() < webBackoffUntil.value) return null
        return try {
            fetchProgramPage(channelId, v, page, coverUrl, guarded = true)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
    }

    /**
     * guarded=true（第 2 页起）：真正发请求前在闸里再看一眼退避 —— 兄弟页可能在我们排队等闸的这 150ms 里吃了 403，
     * 那这一页就不发了（返回 null = 缺页）。第 1 页不设防：channelPrograms 已经在进 webapi 前检查过。
     */
    private suspend fun fetchProgramPage(channelId: String, v: String, page: Int, coverUrl: String, guarded: Boolean): ProgramPage? {
        val resp = throttle.runBulk(concurrency = 3) {
            if (guarded && nowMs() < webBackoffUntil.value) {
                null
            } else {
                fetcher.get(
                    "https://webapi.qtfm.cn/api/mobile/channels/" + channelId + "/programs?version=" + v + "&page_index=" + page,
                    mapOf("User-Agent" to UA, "Referer" to "https://www.qtfm.cn/", "Accept" to "application/json"),
                )
            }
        } ?: return null
        if (resp !is FetchOutcome.Ok) {
            val f = resp as FetchOutcome.Failed
            // 风控信号：HTTP 403/429 → 限速器退避 + 60 秒内不再碰 webapi（详情退回 HTML）。
            // KtorJsonFetcher 把状态码放在 detail（"status=403 …"），kind 恒为 "HTTP" —— 两处都看（与 XimalayaOpenSource 同一条纪律）。
            if (f.kind.contains("403") || f.kind.contains("429") ||
                f.detail.contains("status=403") || f.detail.contains("status=429")) {
                throttle.riskBackoff()
                webBackoffUntil.value = nowMs() + WEB_BACKOFF_MS
            }
            throw SourceErrors.Network(f.kind + " " + f.detail)
        }
        val root = runCatching { Json.parseToJsonElement(resp.text).jsonObject }.getOrNull() ?: return null
        val arr = root["programs"]?.asArr() ?: return null
        val eps = arr.mapNotNull { el ->
            val o = el.asObj() ?: return@mapNotNull null
            val pid = o["programId"]?.optLong() ?: return@mapNotNull null
            programEpisode(o, pid, channelId, coverUrl)
        }
        val pageSize = root["pageSize"]?.optLong()?.toInt()?.takeIf { it > 0 } ?: DEFAULT_PROGRAM_PAGE_SIZE
        return ProgramPage(eps, root["total"]?.optLong() ?: 0L, pageSize)
    }

    /**
     * 抓 https://www.qtfm.cn/channels/{id} 并解析 __initStores 里的节目列表（只嵌前 30 条）。
     * 用移动 UA：这个 UA 下页面内嵌的是 VChannelStore（带 programs.total / isFree 等字段），桌面 UA 给的是 AlbumStore。
     * 页面里没有可识别的 __initStores → null；网络失败抛 Network。
     */
    private suspend fun htmlPrograms(channelId: String, coverUrl: String): ChannelPrograms? {
        val resp = throttle.run {
            fetcher.get(
                "https://www.qtfm.cn/channels/" + channelId,
                mapOf("User-Agent" to MOBILE_UA, "Referer" to "https://www.qtfm.cn/", "Accept" to "text/html"),
            )
        }
        if (resp !is FetchOutcome.Ok) throw SourceErrors.Network((resp as FetchOutcome.Failed).kind)
        val root = parseInitStores(resp.text) ?: return null
        return programsFromInitStores(root, channelId, coverUrl)
    }

    /**
     * 截取 window.__initStores={...} 并按 JSON 解析。
     *
     * 为什么不用贪心正则：页面后面还有别的 <script> 和对象，对象里的字符串也可能带 { } 和转义引号。
     * 这里按花括号配平截取：字符串内的字符一律跳过（反斜杠开头的转义算一个普通字符），深度归零即结束。
     * 变量名可能出现多次（注释 / 其它脚本里提到它，或前面那个是被截断的坏对象），所以逐个候选看：
     * 「后面紧跟 = {」且配平截出来能解析成 JSON 对象才算；某个候选解析失败就继续试后面的，不直接放弃。
     * 全部候选都不行（没有这个变量 / 不是对象字面量，例如 m 站是 =undefined）→ null。
     */
    private fun parseInitStores(html: String): JsonObject? {
        val key = "window.__initStores"
        var from = 0
        while (true) {
            val at = html.indexOf(key, from)
            if (at < 0) return null
            from = at + key.length
            var i = from
            while (i < html.length && html[i].isWhitespace()) i++
            if (i >= html.length || html[i] != '=') continue
            i++
            while (i < html.length && html[i].isWhitespace()) i++
            if (i >= html.length || html[i] != '{') continue
            val end = balancedObjectEnd(html, i)
            if (end < 0) continue
            val parsed = runCatching { Json.parseToJsonElement(html.substring(i, end + 1)).jsonObject }.getOrNull()
            if (parsed != null) return parsed
        }
    }

    /** 从 start 处的 { 起按花括号配平，返回配平的那个 } 的下标；字符串里的字符一律跳过；配不平返回 -1 */
    private fun balancedObjectEnd(html: String, start: Int): Int {
        var depth = 0
        var inString = false
        var escaped = false
        var i = start
        while (i < html.length) {
            val c = html[i]
            if (inString) {
                when {
                    escaped -> escaped = false
                    c == '\\' -> escaped = true
                    c == '"' -> inString = false
                }
            } else {
                when (c) {
                    '"' -> inString = true
                    '{' -> depth++
                    '}' -> {
                        depth--
                        if (depth == 0) return i
                    }
                }
            }
            i++
        }
        return -1
    }

    /**
     * __initStores → 节目列表。两种页面形态都认（见类注释）：
     *  - 移动 UA：VChannelStore.programs.{total, items[]}，项字段 programId / title / duration / updateTime / isFree / fee / playCount / saleStatus；
     *  - 桌面 UA：AlbumStore.{album.program_count, plist[]}，项字段 id / title / duration / update_time / playcount。
     * duration 两边都是秒。顺序按页面给定顺序；没有 programId 的项跳过，index 重排成连续的 1..n。
     * isFree / fee 只用来决定能不能播，而蜻蜓的播放地址是签名重定向、由服务端判权限，这里不替它判（与旧行为一致：一律 playable=true）。
     */
    private fun programsFromInitStores(root: JsonObject, channelId: String, coverUrl: String): ChannelPrograms? {
        val v = root["VChannelStore"]?.asObj()
        val programs = v?.get("programs")?.asObj()
        val items = programs?.get("items")?.asArr()
        if (programs != null && items != null) {
            val total = programs["total"]?.optLong() ?: 0L
            val eps = items.mapNotNull { el ->
                val o = el.asObj() ?: return@mapNotNull null
                val pid = o["programId"]?.optLong() ?: return@mapNotNull null
                programEpisode(o, pid, channelId, coverUrl)
            }
            return ChannelPrograms(reindex(eps), total)
        }
        val a = root["AlbumStore"]?.asObj() ?: return null
        val plist = a["plist"]?.asArr() ?: return null
        val total = a["album"]?.asObj()?.get("program_count")?.optLong() ?: 0L
        val eps = plist.mapNotNull { el ->
            val o = el.asObj() ?: return@mapNotNull null
            val pid = o["id"]?.optLong() ?: return@mapNotNull null
            programEpisode(o, pid, channelId, coverUrl)
        }
        return ChannelPrograms(reindex(eps), total)
    }

    private fun programEpisode(o: JsonObject, pid: Long, channelId: String, coverUrl: String): Episode =
        Episode(
            title = o["title"]?.asStr()?.takeIf { it.isNotBlank() } ?: ("节目 " + pid),
            url = "qtfm://play/" + channelId + "/" + pid,
            trackId = pid,
            index = 0,
            durationMs = (o["duration"]?.optLong() ?: 0L) * 1000,
            coverUrl = coverUrl,
        )

    private fun reindex(eps: List<Episode>): List<Episode> =
        eps.mapIndexed { i, e -> if (e.index == i + 1) e else e.copy(index = i + 1) }

    // ---------- 音频（HMAC 签名） ----------

    override fun audioExtractor(): com.local.audiobook.core.AudioExtractor =
        object : com.local.audiobook.core.AudioExtractor {
            override suspend fun extract(url: String, timeoutMs: Int): ExtractedAudio {
                // 两种 URL 形态：
                //   qtfm://play/{channelId}/{programId}   正常单集
                //   qtfm://channel/{channelId}/latest    字符串型 latest_program 的兜底
                var channelId: String
                var programId: Long
                if (url.contains("/channel/")) {
                    channelId = url.substringAfterLast("channel/", "").substringBefore("/")
                    // 再取一次频道详情，拿最新一集的 id（这次可能是对象形态）
                    val detail = getJson("https://i.qtfm.cn/capi/channel/" + channelId)
                    val lp = detail["data"]?.asObj()?.get("latest_program")
                    programId = when (lp) {
                        is JsonObject -> lp["id"]?.optLong() ?: 0L
                        else -> 0L
                    }
                    if (programId == 0L) throw SourceErrors.ParseFailed("该频道没有可播放的节目")
                } else {
                    val parts = url.substringAfterLast("play/", url).split("/")
                    channelId = parts.getOrNull(0) ?: throw SourceErrors.ParseFailed("缺 channelId")
                    programId = parts.getOrNull(1)?.toLongOrNull()
                        ?: throw SourceErrors.ParseFailed("缺 programId")
                }

                val ts = nowMs().toString()
                // 被签名的串：路径 + 参数（不含域名）
                val signedPath = "/audiostream/redirect/" + channelId + "/" + programId +
                    "?access_token=&device_id=MOBILESITE&qingting_id=&t=" + ts
                val sign = Crypto.hmacMd5Hex(signedPath, HMAC_KEY)

                val full = "https://audio.qtfm.cn" + signedPath + "&sign=" + sign
                return ExtractedAudio(full, mapOf("User-Agent" to UA), 0L)
            }
        }

    // ---------- 工具 ----------

    private suspend fun getJson(target: String): JsonObject {
        val headers = mapOf(
            "User-Agent" to UA,
            "Referer" to "https://m.qtfm.cn/",
            "Accept" to "application/json",
        )
        val resp = throttle.run { fetcher.get(target, headers) }
        if (resp !is FetchOutcome.Ok) throw SourceErrors.Network((resp as FetchOutcome.Failed).kind)
        return runCatching { Json.parseToJsonElement(resp.text).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("响应非 JSON：" + target.take(60))
    }

    private fun JsonElement.asObj(): JsonObject? = runCatching { jsonObject }.getOrNull()
    private fun JsonElement.asArr(): JsonArray? = runCatching { jsonArray }.getOrNull()
    private fun JsonElement.asStr(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
    private fun JsonElement.optLong(): Long? = (this as? JsonPrimitive)?.content?.toLongOrNull()

    companion object {
        /** 从 jar 里逆出的 HMAC 密钥 */
        const val HMAC_KEY = "7l8CZ)SgZgM_bkrw"
        const val UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"
        /** webapi 节目分页的页数上限：40 页 × 30 条 = 1200 集，与项目既有「40 页封顶」纪律一致 */
        const val MAX_PROGRAM_PAGES = 40
        /** 全量翻页的 worker 数：与 runBulk 的并发上限一致，任何时刻最多这么多协程在闸里 */
        const val PROGRAM_WORKERS = 3
        /** webapi 吃到 403/429 后的冷静期，与 throttle.riskBackoff 的默认 60 秒对齐 */
        const val WEB_BACKOFF_MS = 60_000L
        /** webapi 实测 pageSize=30（page_size 参数被忽略）；接口没给时按这个算末页 */
        const val DEFAULT_PROGRAM_PAGE_SIZE = 30
        /** 频道页用移动 UA：只有这个 UA 下页面才内嵌 VChannelStore.programs（桌面 UA 给 AlbumStore） */
        const val MOBILE_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    }
}
