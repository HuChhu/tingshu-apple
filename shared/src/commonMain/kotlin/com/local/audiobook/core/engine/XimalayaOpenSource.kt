package com.local.audiobook.core.engine

import com.local.audiobook.core.CookieProvider
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withTimeoutOrNull

import com.local.audiobook.core.Book
import com.local.audiobook.core.BookDetail
import com.local.audiobook.core.Capabilities
import com.local.audiobook.core.Episode
import com.local.audiobook.core.ExtractedAudio
import com.local.audiobook.core.SourceActions
import com.local.audiobook.core.SearchResult
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.data.ximalaya.XimalayaLinkParser
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject

/**
 * 喜马拉雅免登录源
 *
 * 【来源】反编译 sources_by_agg.jar 的 XimalayaLogin，发现源作者的绕法：
 *   搜索用 search.ximalaya.com/front/v1（不是 revision/search）
 *   曲目用 mobwsa/mobile/playlist/album/page（不是 revision/getTracksList）
 *   后者直接返回 playUrl64 / playUrl32 直链
 *
 * 【实测 2026-11-23】全部 200，不需要登录、webtk、极验
 */
class XimalayaOpenSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    /** 有 Cookie 说明用户已登录：官方主推那张要交给登录通道，否则 VIP 集永远拿不到地址 */
    private val cookieProvider: CookieProvider = object : CookieProvider {
        override suspend fun cookie(): String? = null
        override suspend fun refresh() {}
    },
    private val clock: () -> Long = { 0L },
    /**
     * 【P3 2026-12-07】章节翻页用**独立限速桶**：和搜索/分类分开。
     * 以前 3047 集的书翻 16 页会和分类请求挤同一个 1req/s 桶，
     * 用户切分类时排在 18 个请求后面 → 看起来卡死（图 1）。
     */
    private val chaptersThrottle: RequestThrottle = throttle,
    override val sourceId: String = "ximalaya-open",
    override val name: String = "喜马拉雅（免登录）",
) : SourceActions {

    override val url = "https://www.ximalaya.com"
    override val desc = "官方公开接口直连，免登录，不需要过验证码"
    override val capabilities = Capabilities(
        searchable = true,
        discoverable = true,
        cacheable = false,
        needsWebView = false,
        searchVerifiable = false,
        needsLogin = false,
        multipleEpisodePages = true,
    )

    private companion object {
        /** mobile/v1 章节接口每页上限（实测 200；500/1000 被服务端钳到 200） */
        const val TRACK_PAGE_SIZE_V1 = 200
        /** 一次最多翻多少页：200/页 × 20 = 4000 集（覆盖 99% 的有声书；超了如实回填，绝不虚报） */
        const val MAX_CHAPTER_PAGES = 20

        /** 【P3】翻页分批：每批最多 3 个在飞，批间 200ms 让路 */
        const val CHAPTER_BATCH_SIZE = 3
        /// mobwsa（种子源）每页固定 20，pageId 分页
        const val MOBWS_PAGE_SIZE = 20
        /// 种子兜底时的翻页上限（20 × 25 = 500 集）。再大就必须靠 mobile/v1 的 200/页。
        const val MAX_SEED_PAGES = 25
        /// totalCount 缺失时，两个连续的成功空页才判定目录结束；请求失败不算空页。
        const val SEED_EMPTY_PAGE_STOP = 2
        const val CHAPTER_BATCH_GAP_MS = 200L
    }

    override suspend fun search(keywords: String, page: Int): SearchResult {
        // 首页/搜索的两次请求（front + suggest）走批量闸：250ms 间隔而不是 1 秒，
        // 否则「3 个分区 × 2 次请求」光间隔就要 6 秒 —— 那正是发现页骨架屏卡那么久的原因。
        val headers = headersWithCookie()
        // 【2026-11-29 提速】主搜与官方主推**并发**。以前是串行：主搜回来才去打 suggest，
        // 第一页搜索平白多等一个来回。两条都走批量闸（150ms 起始间隔），互不阻塞。
        return coroutineScope {
            val officialJob = if (page <= 1) async { fetchOfficialPick(keywords) } else null
            val root = getJsonFast(OpenRoutes.search(keywords, page), headers, page == 1)
            val docs = root["response"]?.asObj()?.get("docs")?.asArr() ?: JsonArray(emptyList())
            val books = docs.mapNotNull { d -> d.asObj()?.let { docToBook(it) } }.toMutableList()

            // 主搜之外再打一次 suggest。两个是**不同的池子**：
            //   front/v1 是网页搜索池（免费优先，VIP 专辑压根不进结果）；
            //   suggest 是官方运营联想池（每个词 1 条，但给的是官方主推那张）。
            // 只在第一页补，按 albumId 去重；补在最前面，因为它是「用户心里的第一名」。
            val official = officialJob?.await()
            if (official != null && books.none { it.albumId == official.albumId }) {
                books.add(0, official)
            }

            val maxPage = if (books.size >= 20) page + 1 else page
            SearchResult(
                books = books,
                maxPage = maxPage,
                source = sourceId,
                page = page,
                hint = if (books.isEmpty()) "喜马拉雅没搜到这本书" else null,
            )
        }
    }

    /**
     * 官方主推那一张。失败一律返回 null —— 搜索不能因为补一条而整体失败。
     * 只取 albumResultList 第一条，它是官方运营挑过的，正好就是官方 App 里的第一名。
     */
    /** 当前有没有登录 Cookie（决定 suggest 补的那条该交给哪个通道） */
    private suspend fun hasLoginCookie(): Boolean =
        !cookieProvider.cookie().isNullOrBlank()

    private suspend fun fetchOfficialPick(keywords: String): Book? = try {
        // 【2026-11-28 死锁修复】这里曾经是 throttle.run { throttle.runBulk { ... } } ——
        // run() 在整个函数体期间都持有 mutex，runBulk 再去拿同一把不可重入的 mutex，
        // 于是永远等下去：**所有第一页搜索都会卡死**。runBulk 自己就是一道闸，外面不能再套 run。
        val headers = headersWithCookie()
        val r = throttle.runBulk(concurrency = 2) {
            fetcher.get(OpenRoutes.suggest(keywords), headers)
        }
        val ok = (r as? FetchOutcome.Ok)?.text
        if (ok.isNullOrBlank()) null
        else {
            val j = Json.parseToJsonElement(ok).asObj() ?: return null
            val first = j["albumResultList"]?.asArr()?.firstOrNull()?.asObj()
            val id = first?.get("id")?.asLong() ?: 0L
            val kw = first?.get("keyword")?.asStr() ?: ""
            if (id <= 0L || kw.isBlank()) null
            else {
                // 【2026-11-29 修首页第一张没海报】suggest 只给 id / 标题 / 一个**已失效的**封面地址
                // （fdfs.xmcdn.com/storages/..._mobile_small.jpeg，实测 404），也没有主播和播放量，
                // 界面上这一条就只剩一行标题。现在多打一次专辑信息（与主搜并发，不多等），
                // 封面 / 主播 / 播放量都从那里拿；拿不到再退回 suggest 的标题（封面留空）。
                val rich = albumBookOrNull(id, headers)
                rich ?: Book(
                // 【2026-11-25 P0】suggest 补的这条以前硬编码成当前源（= ximalaya-open）。
                // 官方主推的往往是 VIP 专辑，而 VIP 集的直链只有登录通道能换到；
                // 免登录通道对 VIP 集永远返回空 playUrl。
                // 于是登录用户点进来也全是锁 —— 不是会员没生效，是我们把他推到了错的那条路。
                // 现在按登录态给源：有 Cookie 就给登录通道，没有才给免登录。
                sourceId = "ximalaya",
                bookUrl = "https://www.ximalaya.com/album/" + id,
                title = kw,
                author = "",
                // imgPath 实测恒为 404，宁可不显示封面也不给一个必挂的地址
                coverUrl = "",
                intro = "",
                albumId = id,
                trackCount = 0L,
                playCount = 0L,
                isFinished = null,
            )
            }
        }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        null
    }

    /** 取专辑信息；失败返回 null，但协程取消必须透传（runCatching 会把取消也吞掉）。 */
    private suspend fun albumBookOrNull(albumId: Long, headers: Map<String, String>): Book? = try {
        albumBook(getJsonFast(OpenRoutes.albumSimple(albumId), headers, true), albumId)
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        null
    }

    /**
     * albumSimple 的响应 → Book。data 缺失 = 专辑不存在或已下架（抛 NotFound）。
     * 详情页和「官方主推」共用这一份字段取值，别再各写一遍（之前主推那条就是这么漏掉主播和封面的）。
     */
    private fun albumBook(root: JsonObject, albumId: Long): Book {
        val data = root["data"]?.asObj() ?: throw SourceErrors.NotFound("https://www.ximalaya.com/album/" + albumId)
        val main = data["albumPageMainInfo"]?.asObj() ?: data
        return Book(
            sourceId = "ximalaya",
            bookUrl = "https://www.ximalaya.com/album/" + albumId,
            title = main["albumTitle"]?.asStr() ?: main["title"]?.asStr() ?: ("专辑 " + albumId),
            author = main["anchorName"]?.asStr() ?: "",
            coverUrl = normalizeCover(main["cover"]?.asStr() ?: ""),
            // 【2026-11-28 简介为空】richIntro 是一大段带 style 的 HTML，某些专辑里它只有占位内容，
            // strip 完就剩 "..." —— 界面只剩一排点。shortIntro 是官方提炼好的纯文本，优先用它。
            intro = run {
                val short = main["shortIntro"]?.asStr()?.trim().orEmpty()
                if (short.length >= 8 && short.any { it != '.' && it != '。' }) return@run short
                val rich = main["richIntro"]?.asStr()
                    ?.replace(Regex("<[^>]+>"), "")?.replace("&nbsp;", " ")?.trim().orEmpty()
                if (rich.length >= 8 && rich.any { it != '.' && it != '。' }) return@run rich.take(500)
                main["intro"]?.asStr()?.trim().orEmpty().take(500)
            },
            albumId = albumId,
            trackCount = main["trackCount"]?.asLong() ?: 0L,
            playCount = main["playCount"]?.asLong() ?: 0L,
            // 【2026-11-29 复核修正】专辑信息接口的 isFinished 是数字：2 = 完结、1 = 连载中、0 = 未完结。
            // 以前按 "1" 当完结，结果正好反了：完结的书永远没有「已完结」。
            isFinished = main["isFinished"]?.asStr() == "2" || main["isFinished"]?.asStr() == "true",
        )
    }

    private fun docToBook(o: JsonObject): Book? {
        val id = o["id"]?.asStr()?.toLongOrNull() ?: return null
        val title = o["title"]?.asStr()?.takeIf { it.isNotBlank() } ?: return null
        return Book(
            sourceId = "ximalaya",
            bookUrl = "https://www.ximalaya.com/album/" + id,
            title = title,
            author = o["nickname"]?.asStr() ?: o["anchorName"]?.asStr() ?: "",
            coverUrl = normalizeCover(
                o["cover_path"]?.asStr()
                    ?: o["coverPath"]?.asStr()
                    ?: o["cover"]?.asStr()
                    ?: o["albumCoverPath"]?.asStr()
                    ?: o["albumCover"]?.asStr()
                    ?: ""
            ),
            intro = o["intro"]?.asStr()?.take(300) ?: "",
            albumId = id,
            trackCount = o["track_count"]?.asLong() ?: o["trackCount"]?.asLong() ?: 0L,
            playCount = o["play"]?.asLong() ?: 0L,
            isFinished = (o["is_finished"]?.asStr() == "1") || (o["isFinished"]?.asStr() == "1"),
        )
    }

    override suspend fun bookDetail(bookUrl: String, loadEpisodes: Boolean, loadFullPages: Boolean,
                                cancel: com.local.audiobook.core.CancelToken): BookDetail {
        val albumId = parseAlbumId(bookUrl) ?: throw SourceErrors.ParseFailed("无法解析 albumId：" + bookUrl)
        val headers = headersWithCookie()
        // 【FH 2026-12-07 章节加载提速】索引换到 mobile/v1/album/track：实测 pageSize 上限 200
        // （500/1000 会被服务端钳到 200），响应信封是 data{list,totalCount,maxPageId}。
        // mobwsa 的 pageSize 固定 20（传 50/200/500/1000 都只回 20 条），不能再用来翻页；
        // 它只保留**第 1 页的直链**当 URL 种子（免费集有 playUrl64/32，VIP 集本来就是空串）。
        // 旧实现：mobwsa 20/页 × 40 页 = 800 集，39 次批量（150ms 起始、4 并发）≈ 6 秒，
        // 且 2813 集永远只看得到 800；新实现 200/页，2813 集 = 15 页，实测 2.4 秒拉完。
        // 三路并发：专辑信息 / mobile-v1 第 1 页(200) / mobwsa 第 1 页(20 条直链种子)。
        val (info, firstPage, urlSeed) = if (loadEpisodes) coroutineScope {
            val infoJob = async { getJsonFast(OpenRoutes.albumSimple(albumId), headers, true) }
            val pageJob = async {
                // [S2 真 bug 1] 首页失败不能把整次详情带崩：拿不到就交空对象，
                // 由下面的 mobwsa 种子页兜底（以前这里直接抛 Network，用户看到加载失败/没有章节）
                val first = runCatching {
                    getJsonBulk(OpenRoutes.tracksMobile2(albumId, 1, TRACK_PAGE_SIZE_V1), headers)
                }.getOrNull()
                if (first != null && jsonTrackCount(first) > 0) return@async first
                // 【真机反馈 2026-12-12】第 1 页空 = 20 集封顶（种子兜底）的唯一入口。
                // 实测多数是瞬时失败（限速 / 抖动），再打一次就能过；过了就是 200/页，1521 集 8 页拉完。
                runCatching {
                    getJsonBulk(OpenRoutes.tracksMobile2(albumId, 1, TRACK_PAGE_SIZE_V1), headers)
                }.getOrNull() ?: first ?: JsonObject(emptyMap())
            }
            val seedJob = async {
                runCatching { getJsonBulk(OpenRoutes.tracksMobile(albumId, 1), headers) }
                    .getOrNull() ?: JsonObject(emptyMap())
            }
            Triple(infoJob.await(), pageJob.await(), seedJob.await())
        } else {
            Triple(getJsonFast(OpenRoutes.albumSimple(albumId), headers, true),
                   JsonObject(emptyMap()), JsonObject(emptyMap()))
        }
        val book = albumBook(info, albumId)
        if (!loadEpisodes) return BookDetail(book, emptyList())

        val eps = mutableListOf<Episode>()
        // [S2 真 bug 2] 跨页 trackId 去重：服务端翻页期间改专辑、或同一页被重复返回时，
        // 同一集会被 append 多次，章节列表出现重复集。mobwsa 那条路径一直有去重，这里补齐。
        val seenTrackIds = HashSet<Long>()
        var realTotal = 0L
        // 总页数封顶 MAX_CHAPTER_PAGES=20：200/页 × 20 = 4000 集（旧值是 40 页 × 20 = 800）。
        // 再大的书先给前 4000 集，数字如实回填 —— 不承诺拉不到的集。
        val maxPages = if (loadFullPages) MAX_CHAPTER_PAGES else 1

        // mobile/v1 的信封：data{list,totalCount,maxPageId}；兼容裸对象（防御上游变体）
        val firstData = firstPage["data"]?.asObj() ?: firstPage
        val firstList = firstData["list"]?.asArr() ?: JsonArray(emptyList())
        var seedFallback = false
        var seedMaxPageId = 0L
        if (firstList.isNotEmpty()) {
            appendTracks(firstList, eps, seenTrackIds)
            val tc0 = firstData["totalCount"]?.asLong() ?: 0L
            if (tc0 > 0L) realTotal = tc0
        } else {
            // [S2 真 bug 1] mobile/v1 第 1 页失败 → firstList 为空。旧实现直接往下走，
            // 最终返回空章节列表（用户看到「这本书没有章节」），而并发拿到的 mobwsa 种子页
            // （20 条、带直链）被白白丢掉。现在用种子页兜底：至少前 20 集能播。
            val seedData = urlSeed["data"]?.asObj() ?: urlSeed
            val seedList = seedData["list"]?.asArr() ?: JsonArray(emptyList())
            if (seedList.isNotEmpty()) {
                appendTracks(seedList, eps, seenTrackIds)
                seedFallback = true
                val tcSeed = seedData["totalCount"]?.asLong() ?: 0L
                if (tcSeed > 0L) realTotal = tcSeed
                // 【B3】种子页自己的 maxPageId 也要留着：缺 totalCount 时它是唯一的页数依据
                seedMaxPageId = seedData["maxPageId"]?.asLong() ?: 0L
            }
        }
        // 第 1 页的 mobwsa 直链合进前 20 条：有直链的集直接播；其余 allowRetry 已放行，
        // Player 会按 trackId 换地址，不会因为「没有 playUrl」少一集。
        mergeDirectAudio(urlSeed, eps)

        val maxPageId0 = firstData["maxPageId"]?.asLong() ?: 0L
        // 总页数：信 maxPageId；没有就按 totalCount/200 推；最后统一卡 maxPages。
        val declared = when {
            maxPageId0 > 0L -> maxPageId0
            realTotal > 0L -> (realTotal + TRACK_PAGE_SIZE_V1 - 1) / TRACK_PAGE_SIZE_V1
            else -> 1L
        }
        // 【真机反馈 2026-12-12】种子兜底以前固定 lastPage = 1 —— 1521 集的书只出 20 集。
        // 种子页就是 mobwsa 第 1 页（20/页），用 mobwsa 继续翻 2..N 索引是连续的（21 起），没有空洞。
        // 上限 MAX_SEED_PAGES=25（500 集）：再大必须靠 mobile/v1 的 200/页，硬翻会被限速拖死。
        // 【B3】capped = 我们自己主动截断；这种时候**不能**把总数钳到已抓条数（否则 500 会被
        // 当成全书 500 集，页脚误报「已全部加载」）。
        var capped = false
        val lastPage = if (seedFallback) {
            if (!loadFullPages) 1 else {
                val byTotal = if (realTotal > 0L)
                    (realTotal + MOBWS_PAGE_SIZE - 1) / MOBWS_PAGE_SIZE else 1L
                val want = maxOf(byTotal, seedMaxPageId)
                if (want > MAX_SEED_PAGES) capped = true
                minOf(maxOf(want, 2L), MAX_SEED_PAGES.toLong()).toInt()
            }
        } else {
            if (declared > maxPages.toLong()) capped = true
            minOf(declared, maxPages.toLong()).toInt()
        }
        var failedPages = 0
        var cancelledEarly = false
        if (lastPage > 1 && !cancel.isCancelled) {
            // 【P3 2026-12-07】以前是 (2..lastPage).map { async { ... } } —— 3047 集的书一次起 15 个协程，
            // 加上首屏 3 个 = 18 个请求抢同一个桶：切分类排到最后（图 1 卡死），
            // 还容易触发风控 → riskBackoff 1 秒保持 60 秒（图 3 时好时坏）。
            // 现在：每批最多 CHAPTER_BATCH_SIZE 个在飞，批间 delay 让路；用独立桶，不占分类的队。
            val pages = ArrayList<Pair<Int, JsonArray>>(lastPage)
            val nums = (2..lastPage).toList()
            val batches = nums.chunked(CHAPTER_BATCH_SIZE)
            var maxTotal = realTotal
            for ((bi, batch) in batches.withIndex()) {
                if (cancel.isCancelled) { cancelledEarly = true; break }
                val got = coroutineScope {
                    batch.map { pg ->
                        async {
                            if (cancel.isCancelled) return@async null
                            // 种子兜底走 mobwsa（20/页），正常路径走 mobile/v1（200/页）
                            val route = if (seedFallback) OpenRoutes.tracksMobile(albumId, pg)
                                        else OpenRoutes.tracksMobile2(albumId, pg, TRACK_PAGE_SIZE_V1)
                            // 【B3】区分「取页失败」与「这一页真的空」：tc = -1 表示失败
                            val tr = runCatching {
                                getJsonChapters(route, headersWithCookie())
                            }.getOrNull() ?: return@async Triple(pg, JsonArray(emptyList()), -1L)
                            val td = tr["data"]?.asObj() ?: tr
                            val list = td["list"]?.asArr() ?: JsonArray(emptyList())
                            val tc = td["totalCount"]?.asLong() ?: 0L
                            Triple(pg, list, tc)
                        }
                    }.map { it.await() }
                }
                for (g in got) {
                    if (g == null) continue
                    val (pg, list, tc) = g
                    if (tc < 0L) { failedPages++; continue }
                    if (tc > maxTotal) maxTotal = tc
                    if (list.isEmpty()) continue
                    pages.add(pg to list)
                }
                if (bi != batches.lastIndex) delay(CHAPTER_BATCH_GAP_MS)
            }
            if (maxTotal > realTotal) realTotal = maxTotal
            // 按页码排序后追加，保证跨页 index 单调
            pages.sortBy { it.first }
            for ((_, list) in pages) appendTracks(list, eps, seenTrackIds)
        }
        // 把真实总集数回填：albumSimple 不给 trackCount，只有曲目接口给 totalCount。
        // 【B3】口径改成三档：
        //   · 首屏（loadFullPages=false）：给接口报的真实总数；
        //   · 全量且**确实翻完了**（没被我们截断、没有失败页）：钳到实际条数
        //     —— 上游多报时不至于永远显示「只拿到 N 集」；
        //   · 全量但**没翻完**（自己封顶 / 有失败页 / 被取消）：保留上游总数，
        //     让 UI 如实显示「只拿到 N 集」并给重试，绝不谎报「已全部加载」。
        val incomplete = capped || failedPages > 0 || cancelledEarly
        val effectiveTotal = when {
            !loadFullPages -> realTotal
            realTotal <= 0L -> eps.size.toLong()
            incomplete -> maxOf(realTotal, eps.size.toLong())
            else -> minOf(realTotal, eps.size.toLong())
        }
        val finalBook = if (effectiveTotal > 0L && book.trackCount != effectiveTotal)
            book.copy(trackCount = effectiveTotal) else book
        return BookDetail(finalBook, eps)
    }

    /** 客户端通道提取器：直接复用登录版那套（同一端点、同一 UA、同一权限判定） */
    private fun clientExtractor(): com.local.audiobook.core.AudioExtractor =
        XimalayaAudioExtractor(fetcher, throttle, cookieProvider, clock)

    override fun audioExtractor(): com.local.audiobook.core.AudioExtractor =
        object : com.local.audiobook.core.AudioExtractor {
            override suspend fun extract(url: String, timeoutMs: Int): ExtractedAudio {
                // 【2026-11-27】三条输入形态都要能换到地址：
                //   ① 纯数字         = trackId（VIP 集的 playUrl64 在 mobwsa 里是空串，只留了 id）
                //   ② 喜马拉雅网页   = https://www.ximalaya.com/sound/{id}，从路径里抠 trackId
                //   ③ 其它直链       = 原样校验后返回
                // 以前 ② 会被 requirePlayable 拦下抛「只给了网页地址」——
                // 但那本来就是我们自己塞进去的占位地址，不是上游给的坏数据。
                if (!url.startsWith("http")) {
                    val id = url.trim().toLongOrNull()
                        ?: throw SourceErrors.ParseFailed("不是直链：" + url)
                    return clientExtractor().extract(id.toString(), timeoutMs)
                }
                // 【2026-12-01 真机证据】Player 的「换免登录源」分支会把**酷我**地址喂进喜马通道，
                // 于是用户看到「喜马拉雅（免登录）只给了网页地址：https://www.kuwo.cn/play_detail/…」——
                // 像是喜马坏了，其实只是走错源。必须在解析 trackId **之前**拦：
                // LinkParser 会把 /play_detail/228908 末尾数字当 trackId，那样就变成"拿着酷我 id 去问喜马"了。
                FOREIGN_PAGE_HOSTS.firstOrNull { h ->
                    AudioUrlHeaders.hostOf(url)?.let { it == h || it.endsWith("." + h) } == true
                }?.let { h ->
                    throw SourceErrors.ParseFailed(
                        "这个地址属于 " + h + "，不能走喜马拉雅通道（源路由错了：请用对应源取播放地址）"
                    )
                }
                val pageTrack = XimalayaLinkParser.parse(url).trackId
                if (pageTrack != null && pageTrack > 0L) {
                    return clientExtractor().extract(pageTrack.toString(), timeoutMs)
                }
                // 【P0 2026-11-24】这里原来是把输入原样返回，于是
                // https://www.ximalaya.com/sound/{trackId}（专辑详情阶段 TrackNormalizer 给出的**网页**地址）
                // 被当成音频交给 AVPlayer，报 -12847（kAudioFormatUnsupportedDataFormatError）。
                // 出口必须校验：门户域名/网页后缀一律拦，绝不原样透传。
                AudioUrlHeaders.requirePlayable(url, "喜马拉雅（免登录）")
                return ExtractedAudio(
                    url = url,
                    headers = if (OpenRoutes.isAudioCdn(url)) OpenRoutes.audioHeaders() else emptyMap(),
                    expiresInSeconds = 0L,
                )
            }
        }

    /**
     * 音质面板数据源：这一集的**真实**档位（`label|url` 换行，语义同 Episode.qualityOptions）。
     *
     * 【为什么需要单独的接口】详情阶段只有 mobwsa 给的 64k/32k；128k/320k 必须带登录态
     * 打一次 `revision/play/v1/audio` 才知道。那是一次网络请求，不能塞进详情页的循环里
     * （300 集的专辑会变成 300 次请求）。**打开音质面板时调一次**，正好。
     *
     * 【契约】
     *  · 已登录且探测成功 → 返回探测到的档位 + [known] 合并去重（按码率降序）；
     *  · 未登录 / 探测失败 / 上游改字段 → 原样返回 [known]（可能是空串）；
     *  · 永不抛业务异常 —— 面板拿不到档位只能「少显示几档」，不能因此报错。
     */
    suspend fun qualities(trackId: Long, known: String = ""): String {
        if (trackId <= 0L) return known
        val probed = try {
            withTimeoutOrNull(4_000L) {
                XimalayaQualityProbe(fetcher, throttle, cookieProvider, clock).probe(trackId)
            } ?: emptyList()
        } catch (e: kotlinx.coroutines.CancellationException) {
            if (!currentCoroutineContext().isActive) throw e
            emptyList()
        } catch (e: Throwable) {
            emptyList()
        }
        if (probed.isEmpty()) return known
        val merged = QualityOptions.merge(QualityOptions.parse(known), probed)
        QualityLog.quality(
            "ximalaya", merged,
            AudioUrlHeaders.hostOf(merged.first().url).orEmpty(),
            note = "from=probe",
        )
        return QualityOptions.encode(merged)
    }

    /** 非喜马的门户域名：这些地址出现在喜马通道里 = 上游把源路由错了，不是喜马的问题 */
    private val FOREIGN_PAGE_HOSTS = listOf(
        "kuwo.cn", "bilibili.com", "bilivideo.com", "bilivideo.cn",
        "qingting.fm", "qtfm.cn", "music.163.com", "126.net",
    )

    private fun parseAlbumId(bookUrl: String): Long? {
        XimalayaLinkParser.parse(bookUrl).albumId?.let { return it }
        if (bookUrl.all { it.isDigit() }) return bookUrl.toLongOrNull()
        Regex("/album/(\\d+)").find(bookUrl)?.let { return it.groupValues[1].toLongOrNull() }
        return null
    }

    private fun normalizeCover(raw: String): String {
        val s = raw.trim()
        if (s.isEmpty()) return ""
        if (s.startsWith("//")) return "https:" + s
        if (s.startsWith("http")) return s
        val path = s.trimStart('/')
        // 搜索接口常见 cover_path 形如 "/imagev2.xmcdn.com/storages/..."，
        // 旧逻辑会拼成 imagev2.xmcdn.com/imagev2.xmcdn.com/...，导致所有搜索结果无海报。
        return when {
            path.startsWith("imagev2.xmcdn.com/") -> "https://" + path
            path.startsWith("fdfs.xmcdn.com/") -> "https://" + path
            else -> "https://imagev2.xmcdn.com/" + path
        }
    }

    /**
     * 把一页曲目解析追加进 eps（index 按当前条数续排）。
     *
     * 【2026-11-25 P0 放行】mobwsa 的 VIP 专辑里，**前 20 集对所有人免费**（isFree=true / isAuthorized=true），
     * 但它的 playUrl64 同样返回空串 —— 地址只有客户端通道 `track/baseInfo` 能给。
     * 如果这里把 20 集也标成 playable=false，Player 的 `guard ep.playable` 会直接拒播，
     * 那条通道就永远走不到了（用户连免费集都听不了）。
     *
     * 所以：只要曲子带 trackId，就标 playable=true，让 Player 去调 extractor ——
     * extractor 会用 isAuthorized 判权限，没权限时给出准确文案（比这里瞎猜准）。
     */
    private fun appendTracks(list: JsonArray, eps: MutableList<Episode>, seen: MutableSet<Long>) {
        for (el in list) {
            val t = el.asObj() ?: continue
            val id = t["trackId"]?.asLong() ?: continue
            // [S2 真 bug 2] 跨页去重：同一 trackId 只收一次，index 仍按 eps.size+1 连续递增
            if (!seen.add(id)) continue
            val ep = TrackNormalizer.normalizeTrack(t, eps.size + 1, sourceId)
            // 有 trackId 就走客户端通道试一次；没权限时由 extractor 给出「需要会员」文案。
            eps.add(TrackNormalizer.allowRetry(ep))
        }
    }

    /**
     * 把 mobwsa 第 1 页（≤20 条，带 playUrl64/32）的直链按 trackId 合进 eps。
     *
     * 为什么需要：章节索引改走 mobile/v1（pageSize 200）后，它**不返回** playUrl（实测免费/VIP 都为空）；
     * 而 mobwsa 固定 20/页、但有直链。所以只拿它的第 1 页当「URL 种子」：
     * 有直链的集直接播，其余集 allowRetry 已放行，Player 按 trackId 走客户端通道换地址。
     * 只补 url/bitrateOptions/playable，不动顺序与 index；种子为空/请求失败时静默跳过。
     */
    private fun mergeDirectAudio(seed: JsonObject, eps: MutableList<Episode>) {
        if (eps.isEmpty()) return
        val sd = seed["data"]?.asObj() ?: seed
        val list = sd["list"]?.asArr() ?: return
        if (list.isEmpty()) return
        val seeds = mutableMapOf<Long, Episode>()
        for (el in list) {
            val t = el.asObj() ?: continue
            val e = TrackNormalizer.normalizeTrack(t, 0, sourceId)
            if (e.trackId > 0L && e.url.isNotEmpty()) seeds[e.trackId] = e
        }
        if (seeds.isEmpty()) return
        for (i in eps.indices) {
            val s = seeds[eps[i].trackId] ?: continue
            eps[i] = eps[i].copy(url = s.url, playable = true, hint = "",
                                 bitrateOptions = s.bitrateOptions)
        }
    }

    /**
     * 带登录态的请求头。
     *
     * 【2026-11-27 P0 破局】以前整个类都用 `OpenRoutes.desktopHeaders()`，**不带 Cookie** ——
     * 于是 mobwsa 永远是匿名视角：会员集的 playUrl64 全是空串，
     * 而我们已经知道服务器认可登录态（baseInfo 返回 isAuth=true）。
     * 把 Cookie 带上之后，mobwsa 很可能直接给会员集的直链 —— 这是最省事的一条路。
     */
    private suspend fun headersWithCookie(): Map<String, String> {
        val base = OpenRoutes.desktopHeaders()
        val c = cookieProvider.cookie() ?: return base
        return base + mapOf("Cookie" to c)
    }


    /**
     * 取一份 JSON，并识别风控信号。
     *
     * 快闸 = runBulk（150ms 起始间隔，允许并发在飞）；慢闸 = run（1 次/秒、单飞）。
     * 两者**不能嵌套**：run() 全程持有 mutex，里面再 runBulk 会自己等自己（2026-11-28 真死锁）。
     *
     * 风控信号：HTTP 403/429，或响应体 ret=999（限流）/ 1001（风控校验）。
     * 命中就调 throttle.riskBackoff() —— 批量间隔自动退回 1 秒并保持 60 秒，之后自己恢复。
     */
    private suspend fun fetchJson(target: String, headers: Map<String, String>,
                                  concurrency: Int, fast: Boolean): JsonObject =
        fetchJsonOn(throttle, target, headers, concurrency, fast)

    /**
     * 【P3】指定限速桶的请求（章节翻页用 chaptersThrottle）。
     * 退避与错误分类完全沿用原实现，只是换桶，行为不变。
     */
    private suspend fun fetchJsonOn(
        bucket: RequestThrottle,
        target: String,
        headers: Map<String, String>,
        concurrency: Int,
        fast: Boolean,
    ): JsonObject {
        val resp = if (fast) bucket.runBulk(concurrency = concurrency) { fetcher.get(target, headers) }
                   else bucket.run { fetcher.get(target, headers) }
        if (resp !is FetchOutcome.Ok) {
            val f = resp as FetchOutcome.Failed
            // 【2026-11-29 复核修正】KtorJsonFetcher 把状态码放在 detail（"status=403 …"），kind 恒为 "HTTP" ——
            // 以前只看 kind，等于搜索/详情从没因为 403/429 退避过。两处都看。
            if (f.kind.contains("403") || f.kind.contains("429") ||
                f.detail.contains("status=403") || f.detail.contains("status=429")) bucket.riskBackoff()
            throw SourceErrors.Network(f.kind + " " + f.detail)
        }
        val root = runCatching { Json.parseToJsonElement(resp.text).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("响应非 JSON：" + target.take(80))
        val ret = (root["ret"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
        if (ret == "999" || ret == "1001") throttle.riskBackoff()
        return root
    }

    /** 翻页专用：最多 4 个在飞、150ms 起始间隔（大书详情从 ~52 秒降到 ~7 秒） */
    private suspend fun getJsonBulk(target: String, headers: Map<String, String>): JsonObject =
        fetchJson(target, headers, concurrency = 4, fast = true)

    /** 【P3】章节翻页专用：走 chaptersThrottle（独立桶），并发 3，和分类/搜索互不排队 */
    private suspend fun getJsonChapters(target: String, headers: Map<String, String>): JsonObject =
        fetchJsonOn(chaptersThrottle, target, headers, concurrency = 3, fast = true)

    /**
     * 搜索/详情首跳专用：fast=true 走批量闸（150ms），false 退回普通闸（1 秒）。
     */
    private suspend fun getJsonFast(target: String, headers: Map<String, String>, fast: Boolean): JsonObject =
        fetchJson(target, headers, concurrency = 2, fast = fast)

    private suspend fun getJson(target: String, headers: Map<String, String>): JsonObject {
        val resp = throttle.run { fetcher.get(target, headers) }
        if (resp !is FetchOutcome.Ok) throw SourceErrors.Network((resp as FetchOutcome.Failed).kind)
        return runCatching { Json.parseToJsonElement(resp.text).jsonObject }.getOrNull()
            ?: throw SourceErrors.ParseFailed("响应非 JSON：" + target.take(80))
    }

    private fun JsonElement.asObj(): JsonObject? = runCatching { jsonObject }.getOrNull()
    private fun JsonElement.asArr(): JsonArray? = runCatching { jsonArray }.getOrNull()

    /// 曲目接口信封里的条数（data.list 或顶层 list）。
    /// 只用来判断「第 1 页到底有没有东西」，不参与解析。
    private fun jsonTrackCount(obj: JsonObject): Int {
        val data = obj["data"]?.asObj() ?: obj
        return data["list"]?.asArr()?.size ?: 0
    }
    private fun JsonElement.asStr(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
    private fun JsonElement.asLong(): Long? = (this as? JsonPrimitive)?.content?.toLongOrNull()
}
