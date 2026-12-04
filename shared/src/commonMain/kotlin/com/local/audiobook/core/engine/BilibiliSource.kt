package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.BookDetail
import com.local.audiobook.core.Capabilities
import com.local.audiobook.core.Episode
import com.local.audiobook.core.ExtractedAudio
import com.local.audiobook.core.SearchResult
import com.local.audiobook.core.SourceActions
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject

/**
 * 哔哩哔哩源（免登录）
 *
 * 【来源】反编译 sources_by_agg.jar 的 BiLiBiLi / BiliBili
 * 【实测 2026-11-23】
 *   无 cookie    → 412 风控
 *   伪造 buvid3  → 200，20 条结果
 *   详情 view    → 200，44KB，含 pages[].cid
 *   播放 playurl → 200，41KB，dash.audio 3 条音轨
 *   下载音频     → 1,352,083 字节，ftypiso5（标准 fMP4）
 *
 * 【关键】buvid3 只校验格式（UUID 大写 + infoc 后缀），不校验真实性。
 *   每次随机生成 UUID 就能过风控。
 */
class BilibiliSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    override val sourceId: String = "bilibili",
    override val name: String = "哔哩哔哩",
    /// [2026-12-02] 登录态：SESSDATA 决定能否拿到大会员/高码率音轨，
    /// 以前只有设备指纹 buvid3，没有登录 cookie。
    private val cookieProvider: CookieProvider? = null,
) : SourceActions {

    override val url = "https://www.bilibili.com"
    override val desc = "B站有声书/广播剧，多P视频每P一集，免登录"
    override val capabilities = Capabilities(
        searchable = true, discoverable = true, cacheable = false,
        needsWebView = false, searchVerifiable = false, needsLogin = false,
        multipleEpisodePages = false,
    )

    private val buvid3: String = "buvid3=" + randomUuidUpper() + "infoc"

    private fun randomUuidUpper(): String {
        val hex = "0123456789ABCDEF"
        val sb = StringBuilder()
        for (i in 0 until 32) {
            if (i == 8 || i == 12 || i == 16 || i == 20) sb.append('-')
            sb.append(hex[(0..15).random()])
        }
        return sb.toString()
    }

    override suspend fun search(keywords: String, page: Int): SearchResult {
        val target = "https://api.bilibili.com/x/web-interface/search/type" +
            "?search_type=video&keyword=" + SearchRoutes.enc(keywords) + "&page=" + page
        val root = getJson(target)
        if (root.optInt("code") != 0) {
            return SearchResult(emptyList(), 0, sourceId, page,
                "B站返回：" + (root["message"]?.asStr() ?: "未知错误"))
        }
        val result = root["data"]?.asObj()?.get("result")?.asArr() ?: JsonArray(emptyList())
        val books = result.mapNotNull { el ->
            val o = el.asObj() ?: return@mapNotNull null
            val bvid = o["bvid"]?.asStr() ?: return@mapNotNull null
            val title = (o["title"]?.asStr() ?: "").replace(Regex("<[^>]+>"), "")
            if (title.isBlank()) return@mapNotNull null
            Book(
                sourceId = sourceId,
                bookUrl = "bilibili://video/" + bvid,
                title = title,
                author = o["author"]?.asStr() ?: "",
                coverUrl = normalizeCover(o["pic"]?.asStr() ?: ""),
                intro = o["description"]?.asStr()?.take(300) ?: "",
                albumId = 0L, trackCount = 0L,
                playCount = o["play"]?.optInt()?.toLong() ?: 0L,
                isFinished = false,
            )
        }
        return SearchResult(books, if (books.size >= 20) page + 1 else page, sourceId, page,
            if (books.isEmpty()) "B站没搜到" else null)
    }

    override suspend fun bookDetail(bookUrl: String, loadEpisodes: Boolean, loadFullPages: Boolean,
                                cancel: com.local.audiobook.core.CancelToken): BookDetail {
        val bvid = bookUrl.substringAfterLast('/')
        if (bvid.isEmpty()) throw SourceErrors.ParseFailed("无法解析 bvid：" + bookUrl)
        val root = getJson("https://api.bilibili.com/x/web-interface/view?bvid=" + bvid)
        if (root.optInt("code") != 0) throw SourceErrors.NotFound(bookUrl)
        val data = root["data"]?.asObj() ?: throw SourceErrors.NotFound(bookUrl)
        val pages = data["pages"]?.asArr() ?: JsonArray(emptyList())

        val book = Book(
            sourceId = sourceId,
            bookUrl = "bilibili://video/" + bvid,
            title = data["title"]?.asStr() ?: "B站视频",
            author = data["owner"]?.asObj()?.get("name")?.asStr() ?: "",
            coverUrl = normalizeCover(data["pic"]?.asStr() ?: ""),
            intro = data["desc"]?.asStr()?.take(500) ?: "",
            albumId = 0L,
            trackCount = pages.size.toLong(),
            playCount = data["stat"]?.asObj()?.get("view")?.optLong() ?: 0L,
            isFinished = false,
        )
        if (!loadEpisodes) return BookDetail(book, emptyList())

        val aid = data["aid"]?.optLong() ?: 0L
        val eps = pages.mapIndexedNotNull { idx, el ->
            val p = el.asObj() ?: return@mapIndexedNotNull null
            val cid = p["cid"]?.optLong() ?: return@mapIndexedNotNull null
            Episode(
                title = p["part"]?.asStr() ?: ("P" + (idx + 1)),
                url = "bilibili://play/" + aid + "/" + cid,
                trackId = cid,
                index = idx + 1,
                durationMs = (p["duration"]?.optLong() ?: 0L) * 1000,
                coverUrl = book.coverUrl,
            )
        }
        return BookDetail(book, eps)
    }

    override fun audioExtractor(): com.local.audiobook.core.AudioExtractor =
        object : com.local.audiobook.core.AudioExtractor {
            override suspend fun extract(url: String, timeoutMs: Int): ExtractedAudio {
                val parts = url.substringAfterLast("play/", url).split("/")
                val aid = parts.getOrNull(0)?.toLongOrNull() ?: 0L
                val cid = parts.getOrNull(1)?.toLongOrNull()
                    ?: url.toLongOrNull()
                    ?: throw SourceErrors.ParseFailed("无法解析 aid/cid：" + url)
                val api = "https://api.bilibili.com/x/player/playurl" +
                    "?avid=" + aid + "&cid=" + cid + "&qn=64&fnval=16"
                val root = getJson(api)
                if (root.optInt("code") != 0) {
                    throw SourceErrors.Auth("B站播放接口失败：" + (root["message"]?.asStr() ?: ""))
                }
                // 【2026-12-01】以前取 dash.audio 的**第一条**，那条常常是 30216（64k）。
                // B站按 bandwidth 从低到高排，第一条 = 最差的一档。现在按 bandwidth 降序取最高，
                // 并且把 dash.flac / dash.dolby 里的轨也算进候选（有就顺带拿到，没有不影响）。
                val best = BilibiliAudioPicker.pick(root)
                    ?: throw SourceErrors.ParseFailed("B站未返回音频轨")
                // 【2026-12-02 提速】长集（估体积 > 8MB）且存在 64k 档时改选最低档：
                // 同样时长要的数据少一半以上，起播更快；音质换速度，日志注明 low-for-speed。
                val chosen = BilibiliAudioPicker.pickForSpeed(root, best)
                val lowForSpeed = chosen !== best

                // 【2026-12-01 真机证据】start remote 后 206 正常，但 AVPlayer 大量乱序 Range、
                // watchdog T+6s not ready，最终 OSStatus 403，单集 297,714,079 字节。
                // 所以：主 URL 先用 HEAD 探一次（顺带量体积），失败就换 dash 里的 backupUrl；
                // 体积 >100MB 只记警告、仍然返回（怎么处理交给 Swift）。
                val picked = choosePlayable(chosen)
                // 【2026-12-02 实测纠正】上一版对大文件改走 durl，方向是反的：
                // 同一集 durl=28.1MB、dash 音频=12.3MB，durl 带视频轨、体积 2.3 倍，
                // 大文件走它只会更慢。durl 现在只在**所有 dash 候选都取不到**时兜底。
                if (picked.bytes == 0L) {
                    val durl = runCatching { fetchDurl(aid, cid) }.getOrNull()
                    if (!durl.isNullOrBlank()) {
                        QualityLog.quality("bilibili", listOf(QualityLevel("mp4", durl)),
                            AudioUrlHeaders.hostOf(durl).orEmpty(), note = "fallback=durl-all-dead")
                        return ExtractedAudio(durl, biliAudioHeaders(), 7_200L)
                    }
                }
                QualityLog.quality(
                    "bilibili", listOf(QualityLevel(chosen.label, picked.url)),
                    AudioUrlHeaders.hostOf(picked.url).orEmpty(),
                    note = "bw=" + chosen.bandwidth +
                        " cand=" + picked.index +
                        " bytes=" + picked.bytes +
                        (if (lowForSpeed) " selected=low-for-speed" else "") +
                        (if (BilibiliAudioPicker.isLarge(picked.bytes)) " LARGE" else ""),
                )
                return ExtractedAudio(picked.url, biliAudioHeaders(), 7_200L)
            }
        }

    /**
     * 音频请求头：UA + Referer + **Origin**（2026-12-01 补）。
     *
     * 真机 403 的证据链：AVPlayer 大量乱序 Range → watchdog T+6s not ready → OSStatus 403。
     * 官方网页的媒体请求一律带 Origin；本机 HEAD 实测带不带都 200，但边缘节点有校验，
     * 补上它成本为零（缺失时某些节点直接拒 Range 请求）。
     */
    /// 老式 MP4 直链：fnval=0 时播放接口返回 durl[0].url，AVPlayer 对普通 MP4 的兼容性最好。
    private suspend fun fetchDurl(aid: Long, cid: Long): String? {
        val api = "https://api.bilibili.com/x/player/playurl?avid=" + aid + "&cid=" + cid + "&qn=64&fnval=0"
        val root = getJson(api)
        if (root.optInt("code") != 0) return null
        val data = root["data"]?.asObj() ?: return null
        val durl = data["durl"]?.asArr() ?: return null
        return (durl.firstOrNull()?.asObj()?.get("url"))?.asStr()
    }

    private fun biliAudioHeaders(): Map<String, String> = mapOf(
        "User-Agent" to UA,
        "Referer" to "https://www.bilibili.com/",
        "Origin" to "https://www.bilibili.com",
    )

    /** 选中的音频地址：url + 体积（-1=量不到）+ 第几个候选（0=主 URL） */
    private data class Picked(val url: String, val bytes: Long, val index: Int)

    /**
     * 主 URL → 备用 URL 依次 HEAD 探测，取第一个 2xx。
     *
     * · 平台不支持 HEAD（返回 null）→ 直接交还当前候选，不阻塞播放；
     * · 全部探测失败 → 仍交还**主 URL**（播放器自己会重试，engine 不替它判死）；
     * · 最多试 [MAX_AUDIO_CANDIDATES] 条：每条 1 req/s，试多了会把取址时间吃光。
     */
    private suspend fun choosePlayable(t: BilibiliAudioPicker.Track): Picked =
        // [回归B R3] 取址总预算必须小于 Swift 侧 resolveAddress 的 8s 闸，否则用户看到的是
        // "引擎 8 秒没返回"而不是"已换备用"。2026-12-02 起每条候选只打 1 次探测（Range GET），
        // 2 候选最坏 ≈ 2s + 限速空档，整段封顶 3s，超时就交还主 URL。
        withTimeoutOrNull(CHOOSE_BUDGET_MS) { choosePlayableInner(t) }
            ?: Picked(t.candidates().firstOrNull().orEmpty(), -1L, 0)

    private suspend fun choosePlayableInner(t: BilibiliAudioPicker.Track): Picked {
        val cands = t.candidates().take(MAX_AUDIO_CANDIDATES)
        var fallback: Picked? = null
        for ((i, u) in cands.withIndex()) {
            // 【2026-12-02 提速】B站镜像节点对 HEAD 回 **567**、对同一个地址 GET 回 206（真机证据），
            // 而全局限速是 1 请求/秒 —— 先 HEAD 再 GET 等于白烧一个 1s 槽位，结论还是 GET 给的。
            // 现在只打一次 Range GET 0-1023：206 既证明可播，又能从 Content-Range 读出整集体积。
            val probe = safeRangeGet(u)
            // [回归B R2] 只有真的按 Range 回（206）或体量很小，才算"活着"。
            // 否则 CDN 忽略 Range 回 200 全量，bodyAsText() 会把整集读进内存。
            if (probe is FetchOutcome.Ok && probe.httpStatus in 200..299 &&
                (probe.httpStatus == 206 || (probe.contentLength in 1L..8_192L))
            ) {
                val total = totalBytes(probe)
                QualityLog.probe("bilibili", probe.httpStatus, "cand=" + i + " range-ok bytes=" + total)
                // 量不到体积给 -1（未知），不能给 0 —— 0 是"全死"哨兵，会把正常集误推去 durl。
                return Picked(u, total, i)
            }
            // GET 明确失败才补一次 HEAD：个别边缘节点只放行 HEAD、不放行 Range。
            val headMeta = safeHead(u)
            if (headMeta is FetchOutcome.Ok && headMeta.httpStatus in 200..299) {
                // [回归B R4] 个别节点回 200 + Content-Length: 0；0 是"全死"哨兵，会把正常集误推去 durl。
                QualityLog.probe("bilibili", headMeta.httpStatus, "cand=" + i + " get-bad-head-ok")
                return Picked(u, if (headMeta.contentLength > 0L) headMeta.contentLength else -1L, i)
            }
            QualityLog.probe("bilibili", -1, "cand=" + i + " dead(get+head) -> try-backup")
            if (fallback == null) fallback = Picked(u, 0L, i)
        }
        // 全死：返回 bytes=0 让上层走 durl 兜底；没有 fallback 就交还主 URL
        return fallback ?: Picked(cands.firstOrNull().orEmpty(), 0L, 0)
    }

    /** Range GET 的 Content-Range: bytes 0-1023/12345678 → 12345678；读不到返回 -1 */
    private fun totalBytes(probe: FetchOutcome.Ok): Long {
        val cr = probe.headers.entries
            .firstOrNull { it.key.equals("Content-Range", ignoreCase = true) }?.value ?: return -1L
        val total = cr.substringAfterLast('/', "").trim().toLongOrNull() ?: return -1L
        return if (total > 0L) total else -1L
    }

    private suspend fun safeHead(u: String): FetchOutcome? = try {
        withTimeoutOrNull(HEAD_TIMEOUT_MS) { throttle.run { fetcher.head(u, biliAudioHeaders()) } }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        null
    }

    /** 只取前 1KB：既验证"能不能下"，又不把流量吃光 */
    private suspend fun safeRangeGet(u: String): FetchOutcome? = try {
        withTimeoutOrNull(HEAD_TIMEOUT_MS) {
            throttle.run {
                fetcher.get(u, biliAudioHeaders() + ("Range" to "bytes=0-1023"))
            }
        }
    } catch (e: CancellationException) {
        throw e
    } catch (e: Throwable) {
        null
    }

    private fun normalizeCover(raw: String): String = when {
        raw.isEmpty() -> ""
        raw.startsWith("//") -> "https:" + raw
        else -> raw
    }

    private suspend fun getJson(target: String): JsonObject {
        val loginCookie = runCatching { cookieProvider?.cookie() }.getOrNull()
        // [复核4 R4] 登录后浏览器 cookie 里通常已经有真 buvid3/buvid4；
        // 再拼一串伪造的会出现同名重复。有就不加。
        val cookieHeader = when {
            loginCookie.isNullOrBlank() -> buvid3
            loginCookie.contains("buvid3=") -> loginCookie
            else -> loginCookie + "; " + buvid3
        }
        val headers = mapOf(
            "User-Agent" to UA,
            "Referer" to "https://www.bilibili.com/",
            "Cookie" to cookieHeader,
        )
        val resp = throttle.run { fetcher.get(target, headers) }
        if (resp !is FetchOutcome.Ok) throw SourceErrors.Network((resp as FetchOutcome.Failed).kind)
        return runCatching { Json.parseToJsonElement(resp.text).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("响应非 JSON")
    }

    private fun JsonElement.asObj(): JsonObject? = runCatching { jsonObject }.getOrNull()
    private fun JsonElement.asArr(): JsonArray? = runCatching { jsonArray }.getOrNull()
    private fun JsonElement.asStr(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
    private fun JsonObject.optInt(key: String): Int = (this[key] as? JsonPrimitive)?.content?.toIntOrNull() ?: -1
    private fun JsonElement.optInt(): Int? = (this as? JsonPrimitive)?.content?.toIntOrNull()
    private fun JsonElement.optLong(): Long? = (this as? JsonPrimitive)?.content?.toLongOrNull()

    companion object {
        const val UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"

        /** 最多试 2 条候选（主 + 1 备用）：B站源 1 req/s，再多会把取址时间吃光 */
        /** 选路总预算：必须小于 Swift 侧 resolveAddress 的 8s 闸 */
        const val CHOOSE_BUDGET_MS = 3_000L
        const val MAX_AUDIO_CANDIDATES = 2

        /** 单条探测上限（Range GET 或 HEAD；失败只是少一次校验，不影响播放） */
        const val HEAD_TIMEOUT_MS = 1_200L
    }
}

/**
 * dash 音频轨选择器：**按 bandwidth 降序取最高**（纯函数，单测钉死）。
 *
 * 【为什么必须改】B站的 dash.audio 按码率**从低到高**排列，第一条是 30216（64k）。
 * 旧实现取 first()，等于永远播最差的那一档 —— 用户开了「最高音质」也听不出区别。
 *
 * 候选来源（全部可选，缺了不影响）：
 *  · `dash.audio[]`           常规音轨（64k / 132k / 192k）
 *  · `dash.flac.audio`        FLAC 无损（要大会员，匿名字段常为 null）
 *  · `dash.dolby.audio`       杜比全景声（同上）
 * 这里只做「有就参与比较」，绝不因为字段缺失报错 —— 也不能因为想去拿 flac 就让免费用户播不了。
 */
object BilibiliAudioPicker {

    /** 一条音频轨：主 url + 码率（bit/s）+ dash 给的备用 url 列表 */
    data class Track(val url: String, val bandwidth: Long, val backups: List<String> = emptyList()) {
        /** 展示/日志用档位：bandwidth 是 bit/s，换算成 kbps 才算「192k」 */
        val label: String get() = if (bandwidth > 0) (bandwidth / 1000).toString() + "k" else "默认"

        /**
         * 候选顺序：主 URL 在前，备用按 dash 给的顺序。
         * 真机 403 的那一集就是主 URL 的边缘节点拒了 —— 备用必须能顶上。
         */
        fun candidates(): List<String> =
            (listOf(url) + backups).filter { it.startsWith("http") }.distinct()
    }

    /** 单集超过 100MB 只提醒、不拦截（真机那集 297MB，怎么处理交给 Swift） */
    const val LARGE_AUDIO_BYTES = 100L * 1024L * 1024L

    fun isLarge(bytes: Long): Boolean = bytes > LARGE_AUDIO_BYTES

    fun pick(root: JsonObject): Track? = all(root).maxByOrNull { it.bandwidth }

    /** 全部候选轨（dash.audio + flac + dolby），顺序不保证；挑哪条由调用方决定。 */
    fun all(root: JsonObject): List<Track> {
        val dash = (root["data"] as? JsonObject)?.get("dash") as? JsonObject ?: return emptyList()
        val out = ArrayList<Track>()
        collect(dash["audio"], out)
        (dash["flac"] as? JsonObject)?.let { collect(it["audio"], out) }
        (dash["dolby"] as? JsonObject)?.let { collect(it["audio"], out) }
        return out
    }

    /** dash.duration（秒）；B站 playurl 会给整集时长，缺失就是 0（未知）。 */
    fun durationSec(root: JsonObject): Long {
        val dash = (root["data"] as? JsonObject)?.get("dash") as? JsonObject ?: return 0L
        return (dash["duration"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull() ?: 0L
    }

    /** 估算整集体积（字节）= bandwidth(bit/s)/8 * duration(s)；任一未知返回 -1。 */
    fun estimatedBytes(t: Track, durationSec: Long): Long =
        if (t.bandwidth > 0L && durationSec > 0L) t.bandwidth / 8L * durationSec else -1L

    /**
     * 超过这个估体积才「音质换速度」：8MB 约等于 92k 下 12 分钟、192k 下 6 分钟。
     * 短集（有声剧单集、试听）不降档，避免为了省一点起播时间把音质拉低。
     */
    const val SPEED_DOWNGRADE_BYTES = 8L * 1024L * 1024L

    /**
     * 长集提速选档（2026-12-02 真机「加载很缓慢」）：
     * 估体积超过 SPEED_DOWNGRADE_BYTES 且存在 96k 及以下的档位时，改选最低档 ——
     * 同样时长需要的数据量少一半以上，首包和起播都会快；返回 best 本身表示没有降档。
     * 调用方据此打 selected=low-for-speed，便于真机核对选的是哪一档。
     */
    fun pickForSpeed(root: JsonObject, best: Track): Track {
        val dur = durationSec(root)
        if (dur <= 0L) return best
        if (estimatedBytes(best, dur) <= SPEED_DOWNGRADE_BYTES) return best
        return all(root).filter { it.bandwidth in 1L..96_000L }.minByOrNull { it.bandwidth } ?: best
    }

    private fun collect(el: JsonElement?, out: MutableList<Track>) {
        when (el) {
            is JsonArray -> for (x in el) collect(x, out)
            is JsonObject -> {
                val url = ((el["baseUrl"] as? JsonPrimitive)?.content
                    ?: (el["base_url"] as? JsonPrimitive)?.content).orEmpty()
                if (url.startsWith("http")) {
                    val bw = (el["bandwidth"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull() ?: 0L
                    // dash 同时给驼峰与下划线两套键；backupUrl 是字符串数组（实测 2 条）
                    val backups = ArrayList<String>()
                    collectUrls(el["backupUrl"], backups)
                    collectUrls(el["backup_url"], backups)
                    out.add(Track(url, bw, backups))
                }
            }
            else -> Unit
        }
    }

    /** backupUrl 可能是字符串数组，也可能是单条字符串；两种都收 */
    private fun collectUrls(el: JsonElement?, out: MutableList<String>) {
        when (el) {
            is JsonArray -> for (x in el) collectUrls(x, out)
            is JsonPrimitive -> {
                val s = el.content.trim()
                if (s.startsWith("http")) out.add(s)
            }
            else -> Unit
        }
    }
}
