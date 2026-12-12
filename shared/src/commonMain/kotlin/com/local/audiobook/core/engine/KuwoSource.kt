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
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.jsonObject

/**
 * 酷我听书源（免登录）
 *
 * 【来源】反编译 sources_by_agg.jar 的 KuWoTing
 * 【实测 2026-11-23】
 *   搜索  tingshu.kuwo.cn/tingshu/api/search/Search 200 / 133 条
 *   详情  search.kuwo.cn/r.s?stype=albuminfo      200 / 305KB / 97 集
 *   播放  antiserver.kuwo.cn/anti.s               200 / 直链 / 181KB 实测可下载
 *
 * 注意：酷我返回 Python dict 格式（单引号 + &nbsp;），需要预处理
 */
class KuwoSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    override val sourceId: String = "kuwo",
    override val name: String = "酷我听书",
    /// [2026-12-02] 酷我登录态：网页端取播放地址要 kw_token + csrf，
    /// 以前完全没有 cookie 通道，用户登录了也等于没登（假登录）。
    private val cookieProvider: CookieProvider? = null,
) : SourceActions {

    override val url = "http://tingshu.kuwo.cn"
    override val desc = "酷我音乐有声书，免登录"
    override val capabilities = Capabilities(
        searchable = true, discoverable = true, cacheable = true,
        needsWebView = false, searchVerifiable = false, needsLogin = false,
        multipleEpisodePages = false,
    )

    override suspend fun search(keywords: String, page: Int): SearchResult {
        val target = MOBILE_BASE + "/tingshu/api/search/Search?rn=10&type=album&version=8.5.6.1&wd=" +
            SearchRoutes.enc(keywords)
        val root = getJson(target)
        val arr = root["data"]?.asObj()?.get("data")?.asArr() ?: JsonArray(emptyList())
        val books = arr.mapNotNull { el ->
            val o = el.asObj() ?: return@mapNotNull null
            val id = o["albumId"]?.asStr()?.toLongOrNull() ?: return@mapNotNull null
            val title = o["albumName"]?.asStr() ?: o["name"]?.asStr() ?: return@mapNotNull null
            Book(
                sourceId = sourceId, bookUrl = "kuwo://album/" + id, title = title,
                author = o["artist"]?.asStr() ?: "", coverUrl = o["coverImg"]?.asStr() ?: "",
                intro = "", albumId = id,
                trackCount = o["songTotal"]?.asStr()?.toLongOrNull() ?: 0L,
                playCount = o["playCnt"]?.asStr()?.toLongOrNull() ?: 0L,
                isFinished = o["finished"]?.asStr() == "1",
            )
        }
        return SearchResult(books, if (books.size >= 10) page + 1 else page, sourceId, page,
            if (books.isEmpty()) "酷我没搜到这本书" else null)
    }

    override suspend fun bookDetail(bookUrl: String, loadEpisodes: Boolean, loadFullPages: Boolean,
                                cancel: com.local.audiobook.core.CancelToken): BookDetail {
        val albumId = Regex("(\\d+)").findAll(bookUrl).lastOrNull()?.value?.toLongOrNull()
            ?: throw SourceErrors.ParseFailed("无法解析 albumId：" + bookUrl)
        val target = SEARCH_BASE + "/r.s?stype=albuminfo&albumid=" + albumId +
            "&loginUid=0&loginSid=null&prod=kwplayer_ar_9.1.7.0&bkprod=kwbook.9.1.7.0&pn=0&rn=200"
        // [2026-12-02 实测] 酷我对连续请求会限流：连打 3 次里有 2 次首包直接失败，
        // 以前这里一次失败就抛 Network，用户只看到"加载失败"。首屏也要重试。
        val text = fetchKuwoTextWithRetry(target)
            ?: throw SourceErrors.Network("kuwo albuminfo")
        val cleaned = text.replace("'", "\"").replace("&nbsp;", " ")
        val root = runCatching { Json.parseToJsonElement(cleaned).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("酷我响应无法解析")

        val book = Book(
            sourceId = sourceId, bookUrl = "kuwo://album/" + albumId,
            title = root["album"]?.asStr() ?: root["name"]?.asStr() ?: ("酷我专辑 " + albumId),
            author = root["artist"]?.asStr() ?: "",
            coverUrl = root["img"]?.asStr() ?: root["hts_img"]?.asStr() ?: "",
            intro = root["info"]?.asStr()?.take(300) ?: "",
            albumId = albumId,
            trackCount = root["songnum"]?.asStr()?.toLongOrNull() ?: 0L,
            playCount = 0L, isFinished = root["finished"]?.asStr() == "1",
        )

        if (!loadEpisodes) return BookDetail(book, emptyList())

        val rawList = root["musiclist"]?.asArr() ?: JsonArray(emptyList())
        var eps = parseKuwoTracks(rawList)
        // [2026-12-02 真机] albuminfo 只给 200 条（pn=0），但支持 pn 翻页：
        // 实测 1198 集的书 pn=0..5 每页 200，共 1198。以前只取第一页 → 永远 200 集。
        if (loadFullPages && book.trackCount > eps.size) {
            // [2026-12-02 真机] 专辑 26391884 共 2138 集：albuminfo 支持 pn 分页（每页 200，共 11 页）。
            // 老实现是**串行**翻页 + 每页 8s 超时 + 1 req/s 串行桶 → 2000+ 集要 20 秒以上，
            // UI 等不到就丢结果，只剩首屏 200 条（真机现象：正序时从 2138 往下排）。
            //
            // 现在：剩余页走**专用并发通道**（闸 3，不占 throttle 的串行桶），总预算 25s；
            // 到点就把已拿到的页交出去，trackCount 保持真实值 → UI 显示「已显示 N / 共 2138」并可重试。
            // 首屏（loadFullPages=false）完全不走这里，200 条依旧第一时间返回。
            val started = kotlin.time.TimeSource.Monotonic.markNow()
            val lastPn = kuwoLastPage(book.trackCount, eps.size)
            val pages = fetchPagesConcurrent(albumId, 1, lastPn, cancel)
            val all = eps.toMutableList()
            val seen = all.map { it.trackId }.toMutableSet()
            for ((_, list) in pages) {
                for (ep in list) if (seen.add(ep.trackId)) all += ep
            }
            // [复查F R8] 条目缺 track 时 index 回落成**页内序号**，按 index 去重会把第 2 页起吃掉；
            // 改用 (index, 标题)：上游 8 对重复条目（同号同标题）仍去掉，跨页同号不同标题不误杀。
            val deduped = all.sortedBy { it.index }
                .distinctBy { ep -> ep.index.toString() + "|" + ep.title }
            eps = deduped
            // 只有**所有页都拿到**才算取全，这时才把总数改成去重后的条数（上游有重复条目）；
            // 预算到点 / 有页失败 → 保留真实 trackCount，UI 显示 N/总数并给重试。
            // lastPn=0 表示"没有剩余页"（首屏一页就够），这时也算取全。
            // 【2026-12-03】被 MAX_FULL_PAGES 截断时**绝不能**算"取全"：
            // 修罗武神 7394 集实测被 20 页上限截到 4000 集，却因为"19/19 页都拿到了"
            // 被判成 complete，于是 trackCount 被改写成 4000 —— 用户看到的总数直接缩水。
            val cappedByLimit = lastPn >= MAX_FULL_PAGES - 1
            val complete = !cappedByLimit && (lastPn == 0 || pages.size >= lastPn)
            println(
                "KUWO detail album=" + albumId + " pages=" + pages.size + "/" + lastPn +
                    " eps=" + deduped.size + "/" + book.trackCount +
                    " partial=" + (pages.size < lastPn) +
                    " ms=" + started.elapsedNow().inWholeMilliseconds,
            )
            if (complete && book.trackCount != deduped.size.toLong()) {
                return BookDetail(book.copy(trackCount = deduped.size.toLong()), deduped)
            }
        }
        return BookDetail(book, eps)
    }

    /** 带重试的取文本：酷我限流时首包常直接失败（实测 3 次里 2 次），退避 300/800/1500ms */
    private suspend fun fetchKuwoTextWithRetry(url: String): String? {
        val waits = longArrayOf(600L, 1_500L, 3_000L)
        for (attempt in 0..3) {
            // [回归B R5] 取消必须透传，不能被 runCatching 吞成"这一页失败"
            // [复查G R1] 每次尝试必须有单档超时：iOS 侧 HttpClient 是 45s，
            // 4 次重试最坏会把详情卡到 3 分钟，期间用户点别的酷我书要排队。
            val text = try {
                kotlinx.coroutines.withTimeoutOrNull(KUWO_ATTEMPT_TIMEOUT_MS) { getText(url) }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                null
            }
            if (text != null && text.isNotBlank()) return text
            if (attempt < 1) kotlinx.coroutines.delay(waits[attempt])
        }
        return null
    }

    /** 取一页曲目；失败重试 2 次（间隔 400/900ms），仍失败返回 null 让上层停下并保留真实总数 */
    private suspend fun fetchKuwoTrackPage(
        albumId: Long, pn: Int, cancel: com.local.audiobook.core.CancelToken,
    ): JsonArray? {
        val url = SEARCH_BASE + "/r.s?stype=albuminfo&albumid=" + albumId +
            "&loginUid=0&loginSid=null&prod=kwplayer_ar_9.1.7.0&bkprod=kwbook.9.1.7.0&pn=" + pn + "&rn=200"
        // [复核5 R1] 重试必须有总预算：4 次 × 12s + 退避 ≈ 53s 会撞穿桥接闸（首屏 18s / 全量 32s），
        // 结果是「已拿到的页也被丢掉」。现在 2 次 × 8s + 0.6s 退避 ≈ 16.6s，首屏闸内。
        val waits = longArrayOf(600L)
        for (attempt in 0..1) {
            if (cancel.isCancelled) return null
            val text = try {
                kotlinx.coroutines.withTimeoutOrNull(KUWO_ATTEMPT_TIMEOUT_MS) { getText(url) }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Throwable) {
                null
            }
            if (text != null) {
                val root = runCatching {
                    Json.parseToJsonElement(text.replace("'", "\"").replace("&nbsp;", " ")).jsonObject
                }.getOrNull()
                val list = root?.get("musiclist")?.asArr()
                if (list != null) return list
            }
            if (attempt < 3) kotlinx.coroutines.delay(waits[attempt])
        }
        return null
    }

    /**
     * 剩余页的**最后一页序号**（pn 从 1 开始，第 0 页已经在首屏拿过了）。
     *
     * 例：2138 集 → 总页数 ceil(2138/200)=11（pn=0..10）→ 剩余 1..10 → 返回 10。
     * 只有一页时返回 0，调用方据此"没有剩余页"，不会去抓一个必空的 pn=1。
     */
    private fun kuwoLastPage(trackCount: Long, firstPageSize: Int): Int {
        if (trackCount <= 0L) return 0
        val totalPages = ((trackCount + KUWO_PAGE_SIZE - 1) / KUWO_PAGE_SIZE).toInt()
        return (totalPages - 1).coerceIn(0, MAX_FULL_PAGES - 1)
    }

    /**
     * 并发抓剩余页 —— **专用通道，不走 1 req/s 的 throttle**。
     *
     * 【为什么必须绕开 throttle】串行桶是给「翻页/搜索同时打同一个站」兜底的，
     * 但大专辑 11 页按 1 req/s 串行 = 11 秒起步，再加每页超时就是真机看到的"只留 200 条"。
     * 这里用独立闸 [FULL_PAGES_CONCURRENCY]=3（实测酷我对 2~3 并发没有额外限流），
     * 起跑错峰 [FULL_PAGES_STAGGER_MS]，并用 [FULL_PAGES_BUDGET_MS] 封顶总时长。
     *
     * 【失败/到点怎么办】已拿到的页照常返回（调用方合并），没拿到的页不编造；
     * 上层据此判断"没取全"，保留真实 trackCount 让 UI 显示 N/总数。
     *
     * 【并发安全】只有**一个消费者**（本函数的 for 循环）往 ArrayList 里写，
     * 生产者只 send 到 Channel(UNLIMITED)，不需要额外锁。
     */
    private suspend fun fetchPagesConcurrent(
        albumId: Long, firstPn: Int, lastPn: Int, cancel: com.local.audiobook.core.CancelToken,
    ): List<Pair<Int, List<Episode>>> {
        if (lastPn < firstPn) return emptyList()
        val out = ArrayList<Pair<Int, List<Episode>>>()
        withTimeoutOrNull(FULL_PAGES_BUDGET_MS) {
            coroutineScope {
                val gate = Semaphore(FULL_PAGES_CONCURRENCY)
                val done = Channel<Pair<Int, List<Episode>>>(Channel.UNLIMITED)
                val producer = launch {
                    // 必须等**所有**发页子协程跑完再 close：否则晚启动的子协程
                    // 会对已关闭的 channel send，抛 ClosedSendChannelException（临时验证踩到过）。
                    coroutineScope {
                        for (pn in firstPn..lastPn) {
                            if (cancel.isCancelled) break
                            launch {
                                gate.withPermit {
                                    val eps = fetchKuwoPageDirect(albumId, pn)
                                    if (eps != null) done.send(pn to eps)
                                }
                            }
                            delay(FULL_PAGES_STAGGER_MS)   // 错峰起跑：别让 3 个请求同一毫秒打过去
                        }
                    }
                    done.close()
                }
                for (item in done) out.add(item)
                producer.join()
            }
        }
        return out
    }

    /** 单页直取（并发通道专用）：自带超时，不经过 throttle */
    private suspend fun fetchKuwoPageDirect(albumId: Long, pn: Int): List<Episode>? =
        withTimeoutOrNull(KUWO_PAGE_TIMEOUT_MS) {
            val url = SEARCH_BASE + "/r.s?stype=albuminfo&albumid=" + albumId +
                "&loginUid=0&loginSid=null&prod=kwplayer_ar_9.1.7.0&bkprod=kwbook.9.1.7.0" +
                "&pn=" + pn + "&rn=" + KUWO_PAGE_SIZE
            val resp = fetcher.get(url, mapOf("User-Agent" to MOBILE_UA, "Accept" to "application/json"))
            if (resp !is FetchOutcome.Ok) return@withTimeoutOrNull null
            val root = runCatching {
                Json.parseToJsonElement(normalizeKuwoText(resp.text)).jsonObject
            }.getOrNull()
            root?.get("musiclist")?.asArr()?.let { parseKuwoTracks(it) }
        }

    /** 酷我返回 Python dict 风格（单引号 + &nbsp;），统一清洗 */
    private fun normalizeKuwoText(raw: String): String = raw.replace("'", "\"").replace("&nbsp;", " ")

    /** 酷我 musiclist → Episode：index 优先用**标题里的权威集号**（见 KuwoEpisodeIndex） */
    private fun parseKuwoTracks(raw: JsonArray): List<Episode> =
        raw.mapIndexedNotNull { idx, el ->
            val o = el.asObj() ?: return@mapIndexedNotNull null
            val rid = o["rid"]?.asStr()?.toLongOrNull()
                ?: o["musicrid"]?.asStr()?.toLongOrNull()
                ?: o["id"]?.asStr()?.toLongOrNull() ?: return@mapIndexedNotNull null
            val dur = o["duration"]?.asStr()?.toLongOrNull() ?: 0L
            val trackNo = o["track"]?.asStr()?.toLongOrNull()?.takeIf { it > 0L }
            val title = o["name"]?.asStr() ?: o["songname"]?.asStr() ?: ("第" + (idx + 1) + "集")
            Episode(
                title = title,
                url = "https://www.kuwo.cn/play_detail/" + rid,
                trackId = rid,
                // [2026-12-03] 标题里的集号才是**权威**：
                //   "第二季·040 君子不救（第二季大结局）" → 40（track=85 只是专辑内位置）
                //   "…（对应动漫第2季第21集）" 这类括号里的小数字**不能**被当成集号
                // 解析不出来才退回 track，再退回页内序号。
                index = (KuwoEpisodeIndex.fromTitle(title)
                    ?: trackNo?.toInt()
                    ?: (idx + 1)),
                durationMs = dur * 1000,
                coverUrl = o["pic120"]?.asStr() ?: "",
            )
        }

    /**
     * 分类分页（2026-12-01）。
     *
     * 接口：`/api/v2/search/filter/albums?sortType=tsScore&version=8.5.6.1&pn=<page>&rn=<size>[&classifyId=<id>]`
     * 实测（匿名 App UA）：不带 classifyId 时 `data.total=40799`、pn/rn 正常翻页；
     * `classifyId=1` 只有 **4 条** —— 那是分类本身内容就少，不是接口坏了。
     *
     * 【为什么之前只出 10 本/4 本】老路径拿搜索结果顶分类：搜索写死 `rn=10`，
     * 于是"分类"永远只有 10 条、翻页也没得翻。这里补上真正的分页接口与 total。
     * UA 必须 App UA（桌面 Chrome UA 会回"该版本已停止运营"）。
     */
    suspend fun categoryAlbums(classifyId: Long, page: Int, pageSize: Int): XmAlbumPage {
        val pn = page.coerceAtLeast(1)
        val rn = pageSize.coerceIn(1, MAX_CATEGORY_PAGE_SIZE)
        val target = CATEGORY_API + "?sortType=tsScore&version=8.5.6.1&pn=" + pn + "&rn=" + rn +
            (if (classifyId > 0L) "&classifyId=" + classifyId else "")
        // 与 bookDetail 一致：酷我限流时单次失败会返回空页，用户看到"这个分类没书"
        val text = fetchKuwoTextWithRetry(target) ?: ""
        val parsed = KuwoCategoryParser.parse(text, pn, rn, classifyId, sourceId)
        // 【任务要求的日志】只记页码/条数/总数/分类，不记 url
        QualityLog.kuwoCategory(pn, parsed.books.size, parsed.total, classifyId)
        return parsed
    }

    /** 上次成功的档位下标。成功过就从它开始试，不每次都先白打一次 flac（省 1 秒播放延迟）。 */
    // 播放与预取并发写：用 atomicfu（commonMain 已有先例），3 档 × 2.4s = 7.2s < 预取 8s 闸
    private val preferredAttempt = kotlinx.atomicfu.atomic(0)

    /** 网页接口要的 kw_token：进程内复用（拿不到就本地生成，见 ensureKwToken） */
    private val kwToken = kotlinx.atomicfu.atomic<String?>(null)

    override fun audioExtractor(): com.local.audiobook.core.AudioExtractor =
        object : com.local.audiobook.core.AudioExtractor {
            /**
             * 酷我 anti.s 多档：按 [ATTEMPTS] 顺序试，**取第一个以 http 开头的结果**。
             *
             * 【为什么不能只写死 format=mp3】那是 128k 档；同一首歌 flac/320k 是现成的，
             * 白白丢掉高码率对「音质」这个功能就是假实现。
             * 【为什么失败只跳过、不抛】某个档位回 "ERROR"/空串是常态（非 VIP、曲库没有母带），
             * 那是「这一档没有」，不是「这首歌播不了」—— 必须继续试下一档。
             * 只有三档全空才抛，文案写清「已试过哪几档」，用户/日志一眼能看明白。
             */
            override suspend fun extract(url: String, timeoutMs: Int): ExtractedAudio {
                val rid = Regex("(\\d+)").findAll(url).lastOrNull()?.value
                    ?: throw SourceErrors.ParseFailed("无法解析 rid：" + url)

                // ============ 取址总预算（2026-12-02 真机「引擎12秒没有返回」） ============
                //
                // 以前：网页接口(3s token + 3s api) → anti.s 三档(2.4s×3) → 提示音 HEAD(1.5s)，
                // 最坏 12s+，直接把 Swift 的 8/12 秒闸吃满，用户看到的是"引擎没有返回"。
                // 现在整条链路共用一个 7.5s 预算（[KUWO_AUDIO_BUDGET_MS]），每一步取
                // min(自己的上限, 剩余预算)：到点立刻收手并抛可读错误，而不是让上层超时。
                val mark = kotlin.time.TimeSource.Monotonic.markNow()
                fun left() = KUWO_AUDIO_BUDGET_MS - mark.elapsedNow().inWholeMilliseconds

                // ============ ① 正片优先：网页播放接口（2026-12-01） ============
                //
                // 【真机证据】anti.s 对这批曲目回的是 **11 秒版权提示音**（181 KB，kw-bj.kuwo.cn），
                // 不是正片。所以先问网页接口 —— 它给的才是网页播放器实际用的那条正片。
                // 【失败怎么办】网页接口失败（风控 / 需要登录 / 字段不认识）→ 原样落回下面 anti.s 三档，
                // 一行都不改；绝不因为这条路失败就让酷我播不了。
                val web = if (left() > 300L) try {
                    withTimeoutOrNull(minOf(WEB_PATH_BUDGET_MS, left())) { webPlayUrl(rid) }
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Throwable) {
                    null
                } else null
                if (web != null) {
                    QualityLog.quality(
                        "kuwo", listOf(QualityLevel("web", web)),
                        AudioUrlHeaders.hostOf(web).orEmpty(),
                        note = "src=web-api",
                    )
                    return ExtractedAudio(web, emptyMap(), 0L)
                }

                val order = buildList {
                    val preferred = preferredAttempt.value.coerceIn(0, ATTEMPTS.lastIndex)
                    add(preferred)
                    ATTEMPTS.indices.forEach { if (it != preferred) add(it) }
                }
                var lastBody = ""
                for (idx in order) {
                    val a = ATTEMPTS[idx]
                    // 预算见底就收手：继续试只会把上层闸吃满，用户看到的是超时而不是可读错误
                    if (left() < 300L) break
                    val api = "http://antiserver.kuwo.cn/anti.s?type=convert_url&response=url" +
                        "&rid=MUSIC_" + rid + "&" + a.query
                    val body = try {
                        // 每档短超时（[ANTI_S_TIER_TIMEOUT_MS]=2s，且不超过剩余预算）：
                        // 一档拿不到就立刻换下一档，不再串成 12 秒
                        withTimeoutOrNull(minOf(ANTI_S_TIER_TIMEOUT_MS, left())) { getText(api).trim() } ?: ""
                    } catch (e: kotlinx.coroutines.CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        ""            // 网络抖动 = 这一档没拿到，继续下一档（都不行才报错）
                    }
                    val link = firstHttpUrl(body)
                    // [真机 -66681] 酷我 anti.s 的 flac 档对老曲库会返回 **.wma**（还有 .ape），
                    // AVPlayer 不支持这些格式，直接交给播放器就是 OSStatus -66681「音频无法播放」。
                    // 判据放在这里：不支持的扩展名当作「这一档没有」，继续试下一档 mp3。
                    if (link != null && !isPlayableFormat(link)) {
                        QualityLog.quality(
                            "kuwo", listOf(QualityLevel(a.label, link)),
                            AudioUrlHeaders.hostOf(link).orEmpty(),
                            note = "skip=unsupported-format " + link.takeLast(8),
                        )
                        lastBody = "unsupported:" + link.takeLast(8)
                        continue
                    }
                    if (link != null) {
                        preferredAttempt.value = idx
                        // 走到这里 = 网页接口没给出地址，这条**可能**是版权提示音（实测 181 KB）。
                        // 量得到就明确标 drm_notice，量不到写 unknown，绝不假装正常。
                        // 预算不够就不量：少一条标注，好过把播放闸吃满。
                        val probe = if (left() > 400L) {
                            // [验收 R3] 用 left() 当上限时探针最坏能吃满剩余预算（~7.1s），
                            // Swift 8s 预取闸只剩 0.5s。固定 3.5s，给返回地址留确定余量。
                            withTimeoutOrNull(minOf(left(), 3_500L)) { probeCandidate(link) }
                        } else {
                            null
                        }
                        val kind = probe?.kind ?: CandidateKind.UNKNOWN
                        val note = "try=" + a.label + " " + (probe?.note ?: "drm_check=skipped")
                        QualityLog.quality(
                            "kuwo", listOf(QualityLevel(a.label, link)),
                            AudioUrlHeaders.hostOf(link).orEmpty(),
                            note = note,
                        )
                        when (kind) {
                            // 403/网页/JSON：这条地址根本放不了，换下一档，绝不交给播放器
                            CandidateKind.DEAD -> {
                                lastBody = "dead:" + (probe?.note ?: "")
                                continue
                            }
                            // 11 秒版权提示音：明确告知，不要播 11 秒广告（真机验收反馈）
                            CandidateKind.NOTICE -> throw SourceErrors.Vip(
                                "酷我：疑似版权提示音（该曲目仅酷我客户端可播放），已跳过",
                            )
                            else -> return ExtractedAudio(link, emptyMap(), 0L)
                        }
                    }
                    lastBody = body
                }
                throw SourceErrors.ParseFailed(
                    "酷我未返回直链（web + anti.s 已试 " + ATTEMPTS.joinToString("/") { it.label } +
                        "，耗时 " + mark.elapsedNow().inWholeMilliseconds + "ms）：" + lastBody.take(60)
                )
            }
        }

    /**
     * 网页播放接口（**正片**来源）。失败返回 null —— 调用方继续走 anti.s，不影响播放链路。
     *
     * 接口：GET https://www.kuwo.cn/api/v1/www/music/playUrl?mid=<rid>&type=music&httpsStatus=1
     * 要求：`Cookie: kw_token=<token>` + `csrf: <token>`（两者同值；站点用它确认"是网页发起的"）。
     * 实测（本机 2026-12-01）：不带 token / token 不匹配 → `{"success":false,"message":"The request is illegal!"}`。
     * 真机上带站点真 token 才有正片；拿不到就走 anti.s，不在引擎里假造地址。
     */
    private suspend fun webPlayUrl(rid: String): String? {
        val token = ensureKwToken() ?: return null
        val api = WEB_PLAY_URL + "?mid=" + rid + "&type=music&httpsStatus=1"
        val headers = linkedMapOf(
            "User-Agent" to DESKTOP_UA,
            "Referer" to (WEB_HOME + "play_detail/" + rid),
            "Accept" to "application/json, text/plain",
            // [复核4 R5] 会员正片这条接口最需要登录态，以前只带 kw_token，用户 cookie 到不了。
            // 有登录 cookie 就追加在后面；没有就保持原样（匿名可用）。
            "Cookie" to (run {
                val user = runCatching { cookieProvider?.cookie() }.getOrNull()
                if (user.isNullOrBlank() || user.contains("kw_token=")) "kw_token=" + token
                else "kw_token=" + token + "; " + user
            }),
            "csrf" to token,
        )
        val resp = try {
            withTimeoutOrNull(WEB_API_TIMEOUT_MS) { throttle.run { fetcher.get(api, headers) } }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
        if (resp !is FetchOutcome.Ok) {
            QualityLog.probe("kuwo", -1, "api=playUrl net=" + ((resp as? FetchOutcome.Failed)?.kind ?: "?"))
            return null
        }
        val url = KuwoWebParser.playUrl(resp.text)
        QualityLog.probe("kuwo", resp.httpStatus, "api=playUrl got=" + (url != null))
        return url
    }

    /**
     * 拿 kw_token。
     *
     * ① 正规路径：GET 首页，从 **Set-Cookie** 里读（这才是任务说的"先取 token"）。
     * ② 兜底：首页没下发（实测多数 IP 的 kw_token 是页面 JS 写的，HTTP 头里根本没有）→ 本地生成。
     *    服务端只校验"存在且与 csrf 同值"，不会回溯 token 来源；生成值失败也只是回落 anti.s。
     */
    private suspend fun ensureKwToken(): String? {
        kwToken.value?.let { return it }
        val home = try {
            withTimeoutOrNull(WEB_API_TIMEOUT_MS) {
                throttle.run {
                    fetcher.get(WEB_HOME, mapOf("User-Agent" to DESKTOP_UA, "Accept" to "text/html"))
                }
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
        val fromCookie = KuwoWebParser.kwTokenOf((home as? FetchOutcome.Ok)?.headers?.get("set-cookie"))
        val token = fromCookie ?: randomKwToken()
        kwToken.value = token
        QualityLog.probe(
            "kuwo", (home as? FetchOutcome.Ok)?.httpStatus ?: -1,
            "token=" + (if (fromCookie != null) "cookie" else "generated"),
        )
        return token
    }

    /** 32 位十六进制 token（与站点 kw_token 同形状） */
    private fun randomKwToken(): String =
        // toULong() 是必须的：Long.toString(16) 对负数会带 '-'，拼出来就不是 32 位十六进制了
        kotlin.random.Random.nextLong().toULong().toString(16).padStart(16, '0') +
            kotlin.random.Random.nextLong().toULong().toString(16).padStart(16, '0')

    /** 取址后的内容判定（-66681 的真凶就藏在这四类里） */
    private enum class CandidateKind { AUDIO, NOTICE, DEAD, UNKNOWN }

    private data class CandidateProbe(val kind: CandidateKind, val bytes: Long, val note: String)

    /**
     * 播放地址内容嗅探（2026-12-03，真机 OSStatus -66681）。
     *
     * 以前只量体积（HEAD），所以只要 CDN 回一个 200 就把地址交给播放器 ——
     * 网页/风控页/JSON/过期 403 全都能漏过去，表现成 `-66681`（AVPlayer 解不了这个容器）。
     *
     * 现在两步：
     *  ① HEAD 拿 Content-Length（判 11 秒版权提示音：实测 181 KB，正片通常 3–10 MB）；
     *  ② `Range: bytes=0-1023` 取**前 1KB**：看 Content-Type 与魔数
     *     （ID3 / ftyp = 真音频；`<!doctype`/`<html`/`{` = 网页或 JSON = 不是音频）。
     * 拿不到就标 UNKNOWN（照常播放，但日志写明），**绝不假装正常**。
     */
    private suspend fun probeCandidate(audioUrl: String): CandidateProbe {
        val headMeta = try {
            withTimeoutOrNull(NOTICE_PROBE_TIMEOUT_MS) {
                throttle.run { fetcher.head(audioUrl, mapOf("User-Agent" to MOBILE_UA)) }
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }
        val len = (headMeta as? FetchOutcome.Ok)?.contentLength ?: -1L

        val sniff = try {
            withTimeoutOrNull(NOTICE_PROBE_TIMEOUT_MS) {
                throttle.run {
                    fetcher.get(audioUrl, mapOf("User-Agent" to MOBILE_UA, "Range" to "bytes=0-1023"))
                }
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            null
        }

        if (sniff == null) {
            val note = if (KuwoWebParser.looksLikeNotice(len)) {
                "drm_notice contentLength=" + len
            } else {
                "drm_check=unknown contentLength=" + len
            }
            return CandidateProbe(
                if (note.startsWith("drm_notice")) CandidateKind.NOTICE else CandidateKind.UNKNOWN,
                len, note,
            )
        }
        if (sniff !is FetchOutcome.Ok) {
            val kind = (sniff as? FetchOutcome.Failed)?.kind ?: "?"
            return CandidateProbe(CandidateKind.DEAD, len, "sniff=dead(" + kind + ")")
        }
        val ct = sniff.headers["content-type"].orEmpty().lowercase()
        val kind = classifyContent(ct, sniff.text.take(512))
        val note = "sniff=" + kind.name.lowercase() + " ct=" + (ct.ifBlank { "-" }) + " contentLength=" + len
        val finalKind = when {
            KuwoWebParser.looksLikeNotice(len) -> CandidateKind.NOTICE
            else -> kind
        }
        return CandidateProbe(finalKind, len, note)
    }

    /**
     * 前 1KB 判类型：
     *  · Content-Type 以 `audio/` 开头（或含 mpeg/mp4）→ AUDIO
     *  · 文本头 `ID3`（MP3）/ 前 16 字符里出现 `ftyp`（M4A/MP4）→ AUDIO
     *  · `<!doctype` / `<html` / `<?xml` / `{` → DEAD（网页/风控页/JSON 错误体）
     *  · 其它 → UNKNOWN（照常播，日志留痕）
     */
    private fun classifyContent(contentType: String, head: String): CandidateKind {
        if (contentType.startsWith("audio/") || contentType.contains("mpeg") ||
            contentType.contains("mp4") || contentType.contains("aac")
        ) return CandidateKind.AUDIO
        val t = head.trimStart()
        if (t.startsWith("ID3")) return CandidateKind.AUDIO
        if (t.take(16).contains("ftyp")) return CandidateKind.AUDIO
        if (t.startsWith("<!doctype", ignoreCase = true) || t.startsWith("<html", ignoreCase = true) ||
            t.startsWith("<?xml", ignoreCase = true)
        ) return CandidateKind.DEAD
        if (t.startsWith("{")) return CandidateKind.DEAD
        return CandidateKind.UNKNOWN
    }

    /**
     * anti.s 的返回里抠出第一个 http(s) 地址。
     * 实测三种形态都要吃：纯地址 / `type:convert_url2|url:http://...` / 带换行。
     * 抠不到就是这一档没有 —— 返回 null，调用方试下一档。
     */
    private fun firstHttpUrl(body: String): String? =
        Regex("https?://[^\\s\"'<>\\\\]+").find(body.trim())?.value

    private suspend fun getText(
        target: String,
        headers: Map<String, String> = mapOf("User-Agent" to MOBILE_UA, "Accept" to "application/json"),
    ): String {
        // 有登录态就带上：kw_token/csrf 是网页端取播放地址的前置条件，
        // 也是会员集能否拿到真地址的关键。没有就按匿名发，行为与以前一致。
        val withCookie = if (headers.containsKey("Cookie")) headers else {
            val ck = runCatching { cookieProvider?.cookie() }.getOrNull()
            if (ck.isNullOrBlank()) headers else headers + ("Cookie" to ck)
        }
        val resp = throttle.run { fetcher.get(target, withCookie) }
        if (resp !is FetchOutcome.Ok) throw SourceErrors.Network((resp as FetchOutcome.Failed).kind)
        return resp.text
    }

    private suspend fun getJson(target: String): JsonObject {
        val text = getText(target)
        return runCatching { Json.parseToJsonElement(text).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("响应非 JSON：" + target.take(60))
    }

    private fun JsonElement.asObj(): JsonObject? = runCatching { jsonObject }.getOrNull()
    private fun JsonElement.asArr(): JsonArray? = runCatching { jsonArray }.getOrNull()
    private fun JsonElement.asStr(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content

    /** 一次 anti.s 尝试：label 只用在 QUALITY 日志里；query 是拼到 URL 尾部的参数 */
    data class QualityAttempt(val label: String, val query: String)

    companion object {
        /**
         * anti.s 档位尝试表，顺序 = 优先级：
         *   1. `format=flac`   → 无损
         *   2. `br=320kmp3`    → 请求 320k mp3
         *   3. `format=mp3`    → 默认档
         *
         * 【实测 2026-12-01，匿名，3 个 rid】这三个参数**不能**当成「拿到什么码率」的承诺：
         *   · `format=flac`  → 返回纯文本 `refuse request!`（当前 IP/客户端被拒，不是我们解析错）；
         *   · `br=320kmp3` 与 `format=mp3` 对同一 rid 返回**完全相同的 URL**（CDN 路径里不含码率），
         *     也就是说这个参数在匿名单机上下没有可观察效果。
         * 所以标签写成「请求参数」而不是「结果档位」：日志里看到 `try=br320` 只说明
         * 「这一档被接受了、拿到了直链」，**不说明它真的是 320k**。要证明 320k 必须抓包看码流，
         * 那条留给真机/账号验证，不在这里编。
         */
        val ATTEMPTS: List<QualityAttempt> = listOf(
            QualityAttempt("flac", "format=flac"),
            QualityAttempt("br320", "br=320kmp3"),
            QualityAttempt("默认mp3", "format=mp3"),
        )

        /**
         * 只有这些扩展名能交给 AVPlayer。
         * 酷我 flac 档实测会给 .wma / .ape（老曲库转码），iOS 解不了，会报 -66681。
         */
        fun isPlayableFormat(url: String): Boolean {
            val path = url.substringBefore('?').lowercase()
            val ext = path.substringAfterLast('.', "")
            return ext == "mp3" || ext == "m4a" || ext == "aac" || ext == "mp4" || ext == "flac"
        }

        /** 网页端首页：按官方流程拿 kw_token 的入口 */
        const val WEB_HOME = "https://www.kuwo.cn/"

        /** 网页端播放接口（正片） */
        const val WEB_PLAY_URL = "https://www.kuwo.cn/api/v1/www/music/playUrl"

        /** 网页端要桌面 UA：移动 UA 打这个接口直接判非法 */
        const val DESKTOP_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

        /** 网页接口/首页各自的上限（两次请求，1 req/s 桶下共约 2s） */
        const val WEB_API_TIMEOUT_MS = 3_000L

        /** HEAD 量体积的上限（失败只是少一条风险标注，不影响播放） */
        const val NOTICE_PROBE_TIMEOUT_MS = 1_500L

        // 分类/筛选列表（实测唯一可用的分类入口；老的 /tingshu/api/category 系列路径全是 404）
        // 注意：注释里别写「斜杠+星号」，Kotlin 支持嵌套块注释，写了会把后面整段代码注释掉。
        const val CATEGORY_API = "https://tingshu.kuwo.cn/api/v2/search/filter/albums"

        /** rn 上限：实测 100 可用（文档记录 pn=50 也可用）；再大没有收益 */
        const val MAX_CATEGORY_PAGE_SIZE = 100

        /** 单次请求上限：必须明显小于 iOS HttpClient 的 45s，否则重试会叠成分钟级等待 */
        // [2026-12-02] 8s 在真机弱网下单页 albuminfo 可能超时（实测运营商链路单页 500KB 要 30s+）；
        // 提到 12s，仍在上层桥接闸（首屏 18s / 全量 32s）之内。
        const val KUWO_ATTEMPT_TIMEOUT_MS = 8_000L

        // ---------- 大专辑并发翻页（2026-12-02 真机 2138 集只出 200 集） ----------
        /** albuminfo 每页条数（rn=200，实测 pn=0..10 各 200 条） */
        const val KUWO_PAGE_SIZE = 200

        /** 剩余页并发闸：实测酷我对 2~3 并发没有额外限流，再高容易被掐 */
        const val FULL_PAGES_CONCURRENCY = 4

        /** 单页超时（并发通道里每页独立算） */
        const val KUWO_PAGE_TIMEOUT_MS = 8_000L

        /** 全部剩余页的总预算：到点就交已拿到的部分，trackCount 保持真实值让 UI 显示 N/总数 */
        // [复核5 R1] 14s：首屏最坏 16.6s + 14s ≈ 30.6s，仍在桥接全量闸 32s 内。
        // [2026-12-03] 从 14s 压到 12s：Swift 侧详情闸是 14s，留 2s 余量让引擎先把
        // "已拿到的部分 + 真实 trackCount" 交出去，而不是被上层取消（否则 UI 只剩首屏 200 条）。
        const val FULL_PAGES_BUDGET_MS = 12_000L

        /** 错峰起跑间隔：避免 3 个请求同一毫秒打过去被判定为刷 */
        const val FULL_PAGES_STAGGER_MS = 120L

        /** 全量翻页硬上限（4000 集），与老实现一致 */
        /** 全量翻页硬上限：200 页 = 40000 集（原 20 页会把 3000+ 集的书截到 4000 集并改写总数） */
        const val MAX_FULL_PAGES = 200

        // ---------- 播放取址预算（2026-12-02 真机「引擎12秒没有返回」） ----------
        /** 整条取址链路的总预算：必须小于 Swift 的 8s/12s 闸，否则用户看到的是超时而不是可读错误 */
        const val KUWO_AUDIO_BUDGET_MS = 7_500L

        /** 网页正片接口（首页 token + playUrl）合计预算 */
        const val WEB_PATH_BUDGET_MS = 4_000L

        /** anti.s 单档超时：三档串行时每档都要短，否则又串回 12s */
        const val ANTI_S_TIER_TIMEOUT_MS = 2_000L
        const val MOBILE_BASE = "http://tingshu.kuwo.cn"
        const val SEARCH_BASE = "https://search.kuwo.cn"
        const val MOBILE_UA = "Mozilla/5.0 (Linux; Android 12) AppleWebKit/537.36 Chrome/120.0 Mobile Safari/537.36"
    }
}

/**
 * 酷我网页播放接口的响应解析（纯函数，单测覆盖）。
 *
 * 【为什么单独抽出来】真实响应形态没有官方文档，本机拿到的只有失败态
 * `{"success":false,"message":"The request is illegal!"}`。所以这里按"字段可选"写：
 * data.url / data.playUrl / data.src / 顶层 url 依次试，都认不出就返回 null（调用方回落 anti.s）。
 * 宁可少给一条地址，也不编一条。
 */
object KuwoWebParser {

    /** 版权提示音的体积上界：实测 11 秒提示音 181 KB；正片通常 3–10 MB */
    const val NOTICE_MAX_BYTES = 220_000L

    /** 从响应里取正片地址；拿不到返回 null（**不抛**） */
    fun playUrl(body: String): String? {
        val json = runCatching {
            kotlinx.serialization.json.Json.parseToJsonElement(body) as? JsonObject
        }.getOrNull() ?: return null
        val data = json["data"]
        val candidates = listOf(
            (data as? JsonObject)?.get("url"),
            (data as? JsonObject)?.get("playUrl"),
            (data as? JsonObject)?.get("src"),
            data,
            json["url"],
        )
        for (c in candidates) {
            val s = (c as? JsonPrimitive)?.content?.trim().orEmpty()
            if (s.startsWith("http://") || s.startsWith("https://")) return s
        }
        return null
    }

    /** 体积像不像"提示音"（未知长度不算） */
    fun looksLikeNotice(contentLength: Long): Boolean = contentLength in 1..NOTICE_MAX_BYTES

    /** 从 Set-Cookie 串里抠 kw_token；没有返回 null */
    fun kwTokenOf(setCookie: String?): String? {
        if (setCookie.isNullOrBlank()) return null
        return Regex("kw_token=([0-9A-Za-z]+)").find(setCookie)?.groupValues?.get(1)
    }
}

/**
 * 酷我分类列表解析（纯函数，单测覆盖）。
 *
 * 实测响应：
 * `{"data":{"total":40799,"data":[{"albumId":6579253,"albumName":"…","playCnt":1561000000,
 *   "songTotal":85,"finished":1,"coverImg":"http://…","artistName":"…"}]}}`
 * total 是**全站/分类总条数**，不是本页条数 —— 这正是"只出 10 本"的病根：老路径根本没读它。
 */
object KuwoCategoryParser {

    fun parse(body: String, page: Int, pageSize: Int, classifyId: Long, sourceId: String): XmAlbumPage {
        val empty = XmAlbumPage(classifyId, page, 0, 0L, emptyList())
        val root = runCatching {
            kotlinx.serialization.json.Json.parseToJsonElement(body) as? JsonObject
        }.getOrNull() ?: return empty
        // code!=200 时 data 通常不存在；这一层只为"别抛异常"
        val data = root["data"] as? JsonObject ?: return empty
        val total = (data["total"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull() ?: 0L
        val rows = (data["data"] as? JsonArray) ?: (data["list"] as? JsonArray) ?: JsonArray(emptyList())

        val books = rows.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val id = str(o, "albumId", "albumid", "id").toLongOrNull() ?: return@mapNotNull null
            val title = str(o, "albumName", "title", "name")
            if (title.isBlank()) return@mapNotNull null
            Book(
                sourceId = sourceId,
                bookUrl = "kuwo://album/" + id,
                title = title,
                author = str(o, "artistName", "artist", "nickname"),
                coverUrl = cover(str(o, "coverImg", "cover", "img")),
                intro = str(o, "info", "intro").take(300),
                albumId = id,
                trackCount = str(o, "songTotal", "songNum", "nowTotal").toLongOrNull() ?: 0L,
                playCount = str(o, "playCnt", "playCount").toLongOrNull() ?: 0L,
                isFinished = str(o, "finished") == "1",
            )
        }
        // total 可信就用它算总页数；total 缺失（0）退化成"这一页满了就还有下一页"
        val maxPage = when {
            total > 0L && pageSize > 0 -> ((total + pageSize - 1) / pageSize).toInt()
            books.size >= pageSize -> page + 1
            else -> page
        }
        return XmAlbumPage(classifyId, page, maxPage, total, books)
    }

    private fun str(o: JsonObject, vararg keys: String): String {
        for (k in keys) {
            val v = o[k] ?: continue
            if (v is JsonNull) continue
            val c = (v as? JsonPrimitive)?.content ?: continue
            if (c.isNotBlank()) return c.trim()
        }
        return ""
    }

    /** 封面可能是 `//img…` 协议相对地址 */
    private fun cover(raw: String): String = when {
        raw.isEmpty() -> ""
        raw.startsWith("//") -> "https:" + raw
        else -> raw
    }
}

/**
 * 从标题解析**权威集号**（2026-12-03 真机「剑来」顺序错乱）。
 *
 * 真机证据：列表显示 21, 27, 1, 2, 3…，因为 UI 用 `第?([0-9]{1,5})[集章]` firstMatch
 * 命中了括号里的「（对应动漫第2季第21集）」；而标题主体其实是「第二季·037 …」→ 37。
 *
 * 解析顺序（先剥离括号，再按优先级）：
 *   a) 去掉圆括号/方括号/书名号包裹的片段（括号里的数字一律不算集号）
 *   b) 第N集 / 第N章 / 第N回 / 第N话 / 第N期（阿拉伯数字 + 中文数字）
 *   c) 季·NNN（"第二季·040"）或 -NNN- 这样的分隔数字
 *   d) 都解析不出 → null，调用方退回 track / 页内序号
 *
 * 注意：**不跨季合并**。同一本专辑若同时有第一季·037 与第二季·037，两者 index 都是 37，
 * 需要跨季排序时得再加"季"字段（不在本次范围）。
 */
object KuwoEpisodeIndex {

    private val PAREN = Regex("[（(【\\[《][^）)】\\]》]*[）)】\\]》]")
    private val ARABIC = Regex("第\\s*(\\d{1,5})\\s*[集章回话期]")
    private val CN = Regex("第\\s*([零〇一二三四五六七八九十百千两]{1,6})\\s*[集章回话期]")
    private val SEASON_DOT = Regex("[·•]\\s*(\\d{1,5})(?!\\d)")
    private val DASH_NUM = Regex("[-—–]\\s*(\\d{1,5})\\s*(?:[-—–]|$)")
    // 【真机】「【第一季】001 劣马黄酒的归途」：括号删掉后是「001 劣马…」，
    // 上面三条都不命中，会回退 track 导致整列编号变成专辑位置。补一条行首裸编号：
    // 必须带分隔空白，避免把「2024 年…」当成集号。
    private val LEADING_NUM = Regex("^\\s*(\\d{1,5})\\s+\\S")

    fun fromTitle(raw: String): Int? {
        if (raw.isBlank()) return null
        val body = PAREN.replace(raw, " ").trim()
        ARABIC.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { if (it > 0) return it }
        CN.find(body)?.groupValues?.get(1)?.let { cnToInt(it) }?.let { if (it > 0) return it }
        SEASON_DOT.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { if (it > 0) return it }
        DASH_NUM.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { if (it in 1..99999) return it }
        LEADING_NUM.find(body)?.groupValues?.get(1)?.toIntOrNull()?.let { if (it in 1..99999) return it }
        return null
    }

    private val CN_DIGIT = mapOf(
        '零' to 0, '〇' to 0, '一' to 1, '二' to 2, '两' to 2, '三' to 3, '四' to 4,
        '五' to 5, '六' to 6, '七' to 7, '八' to 8, '九' to 9,
    )
    private val CN_UNIT = mapOf('十' to 10, '百' to 100, '千' to 1000)

    /** 中文数字 → Int（支持到 9999；「一千零六十二」= 1062，「十二」= 12）。解析不了返回 null。 */
    fun cnToInt(s: String): Int? {
        if (s.isEmpty()) return null
        var total = 0
        var num = 0
        var seen = false
        for (ch in s) {
            val d = CN_DIGIT[ch]
            if (d != null) {
                num = d
                seen = true
                continue
            }
            val u = CN_UNIT[ch] ?: return null
            if (num == 0) num = 1          // 「十二」的十 = 1×10
            total += num * u
            num = 0
            seen = true
        }
        if (!seen) return null
        return total + num
    }
}
