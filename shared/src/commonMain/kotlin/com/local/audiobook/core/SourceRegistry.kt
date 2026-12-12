package com.local.audiobook.core

import com.local.audiobook.core.engine.BilibiliSource
import com.local.audiobook.core.engine.KuwoSource
import com.local.audiobook.core.engine.NeteaseSource
import com.local.audiobook.core.engine.QingtingSource
import com.local.audiobook.core.engine.SearchEngine
import com.local.audiobook.core.engine.TemplateSites
import com.local.audiobook.core.engine.TemplateTingSite
import com.local.audiobook.core.engine.WebSearchBudget
import com.local.audiobook.core.engine.XimalayaDiscover
import com.local.audiobook.core.engine.XimalayaRankSource
import com.local.audiobook.core.engine.XimalayaCategoryBannerSource
import com.local.audiobook.core.engine.XimalayaFilterDictionarySource
import com.local.audiobook.core.engine.XimalayaV2CategorySource
import com.local.audiobook.core.engine.XimalayaSearchSource
import com.local.audiobook.core.engine.XimalayaAlbumInfoSource
import com.local.audiobook.core.engine.XmlyAnchorWorks
import com.local.audiobook.core.engine.XimalayaJsonPoster
import com.local.audiobook.core.engine.XmRankTab
import com.local.audiobook.core.engine.XmAlbumPageV2
import com.local.audiobook.core.engine.XmCategoryBanner
import com.local.audiobook.core.engine.XmFilterGroup
import com.local.audiobook.core.engine.XmFilterPick
import com.local.audiobook.core.engine.XmAlbumMapper
import com.local.audiobook.core.engine.HotIndexResult
import com.local.audiobook.core.engine.HotTopic
import com.local.audiobook.core.engine.HotTopicIndexer
import com.local.audiobook.core.engine.HotTopicPlanner
import com.local.audiobook.core.engine.XmAlbumCommentResult
import com.local.audiobook.core.engine.XmCommentPage
import com.local.audiobook.core.engine.XmlyCommentsParser
import com.local.audiobook.core.engine.XmlyCommentsSource
import com.local.audiobook.core.engine.XmlyAnchorSource
import com.local.audiobook.core.engine.AnchorProfile
import com.local.audiobook.core.engine.AnchorTrackPage
import com.local.audiobook.core.engine.AnchorAlbumPage
import kotlinx.atomicfu.atomic
import kotlinx.coroutines.withTimeoutOrNull
import com.local.audiobook.core.engine.XimalayaOpenSource
import com.local.audiobook.core.engine.XmAlbumPage
import com.local.audiobook.core.engine.XmCategory
import com.local.audiobook.core.engine.XmDiscoverPage
import com.local.audiobook.core.engine.XmRankList
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle

/**
 * 源的统一注册表（SourceRegistry）
 *
 * iOS 侧只需要跟这一个类打交道：
 *   list()                     → 全部可用源（名字 + id + 类型）
 *   search(sourceId, kw, pg)   → 按源搜索
 *   detail(sourceId, url)      → 按源详情
 *   audio(sourceId, url)       → 按源取播放地址
 *
 * 内部持有：
 *   - 5 个原生源（喜马拉雅免登录 / 酷我 / B站 / 蜻蜓 / 网易云）
 *   - 32 个模板站（TemplateSites 配置表）
 *   - 1 个登录版喜马拉雅（SearchEngine）
 */
class SourceRegistry(
    private val fetcher: JsonFetcher,
    private val nowMs: () -> Long = { 0L },
    /** 登录态提供者（P0-2：原来写死 null，登录版永远匿名） */
    private val cookieProvider: CookieProvider = object : CookieProvider {
        override suspend fun cookie(): String? = null
        override suspend fun refresh() {}
    },
) {
    /// [2026-12-02] 酷我 / B站 各自的登录态。
    /// 以前只有一个 cookieProvider（喜马的），直接复用会把喜马 cookie 发给酷我/B站 —— 必须分开。
    private val kuwoCookieProvider: CookieProvider = object : CookieProvider {
        override suspend fun cookie(): String? = KuwoSessionCookie.value
        override suspend fun refresh() {}
    }
    private val biliCookieProvider: CookieProvider = object : CookieProvider {
        override suspend fun cookie(): String? = BiliSessionCookie.value
        override suspend fun refresh() {}
    }

    // 【P1 2026-11-25】以前 38 个源共用**同一个** throttle 实例。
    // RequestThrottle.run() 是 mutex + 单飞闸门 —— 共用等于全局串行：
    //   · AggregateSearch 里 async+awaitAll 的「并发」实际完全排队；
    //   · 一个慢站（实测 aisongli/eshengda 要 45s）持锁期间，用户点任何别的源都在排队。
    // 实测 3 路并发 × 300ms 网络：共用一个 2318ms，各自一个 303ms，差 7.7 倍。
    // 现在按源分桶：**同一个源仍然 1 请求/秒**（防风控不能松），跨源互不阻塞。
    // 【并发 P0 2026-12-09】原来是 mutableMapOf + getOrPut。
    // 这个 map 会被**首次使用时**填：rankSource / bannerSource / anchorWorks / commentsSource
    // 全是 `by lazy`，第一次用到才初始化；而它们分布在不同调用路径上，
    // Swift 壳完全可能同时从两个 Task 打进来 → 两个线程同时 getOrPut 一个普通 HashMap =
    // 结构性并发写（K/N 新内存模型下允许共享，但不保证 HashMap 线程安全）：
    // 轻则丢桶（两个 id 拿到同一个 throttle，跨源串行），重则桶链环状化后死循环。
    // 换成「不可变 Map + 原子引用替换」（copy-on-write）：读无锁，写 CAS 重试，
    // 且不需要 synchronized（commonMain 禁用）。
    private val throttles = atomic<Map<String, RequestThrottle>>(emptyMap())
    /**
     * 已登录用户的专辑详情：主路走 XimalayaOpenSource（并发翻页 + 250ms 批量闸 + 带 Cookie），
     * 失败或一条曲目都没有时再退回登录版 SearchEngine。
     *
     * 协程取消必须透传：runCatching 会把 CancellationException 也吞掉，
     * 不单独放行的话，用户返回上一页后旧请求会继续跑完整本书。
     */
    private suspend fun ximalayaDetail(bookUrl: String, loadEpisodes: Boolean,
                                       loadFullPages: Boolean, cancel: CancelToken): BookDetail {
        val primary = runCatching {
            ximalayaOpen.bookDetail(bookUrl, loadEpisodes, loadFullPages, cancel)
        }
        primary.fold(
            onSuccess = { d -> if (!loadEpisodes || d.episodes.isNotEmpty()) return d },
            onFailure = { e -> if (e is kotlinx.coroutines.CancellationException) throw e },
        )
        return ximalayaLogin.bookDetail(bookUrl, loadEpisodes, loadFullPages, cancel)
    }

    /**
     * 取某个源的限速桶（同一个 id 永远拿到同一个实例）。
     *
     * 【P1 2026-12-07】250ms 太激进：真机出现「分类时好时坏」—— 短间隔把风控（ret=999/1001、403/429）
     * 触发了，riskBackoff 一开惩罚期就把后续请求压回 1s 且保持 60s，表现为「一会儿快一会儿全卡住」。
     * 回退到 400ms：比 1s 快一倍多，又不至于踩线。
     */
    private fun throttleFor(sourceId: String): RequestThrottle {
        throttles.value[sourceId]?.let { return it }
        val fresh = RequestThrottle(minIntervalMs = 400L, clock = nowMs)
        while (true) {
            val cur = throttles.value
            // 别人先建好了就用别人的：并发首次访问只可能多造一个被丢弃的实例，不会有两个桶同时生效
            cur[sourceId]?.let { return it }
            if (throttles.compareAndSet(cur, cur + (sourceId to fresh))) return fresh
        }
    }
    private val clock = nowMs

    // ---------- 原生源 ----------

    // 【P3】章节翻页走独立桶 ximalaya-chapters：3047 集的书翻页时不再和分类/搜索抢同一个 1req/s 桶
    val ximalayaOpen = XimalayaOpenSource(fetcher, throttleFor("ximalaya-open"),
                                          cookieProvider = cookieProvider, clock = clock,
                                          chaptersThrottle = throttleFor("ximalaya-chapters"))
    val kuwo = KuwoSource(fetcher, throttleFor("kuwo"), cookieProvider = kuwoCookieProvider)
    val bilibili = BilibiliSource(fetcher, throttleFor("bilibili"), cookieProvider = biliCookieProvider)
    val qingting = QingtingSource(fetcher, throttleFor("qingting"), clock)
    val netease = NeteaseSource(fetcher, throttleFor("netease"))

    /** 登录版（需要 Cookie） */
    val ximalayaLogin = SearchEngine(
        fetcher = fetcher,
        throttle = throttleFor("ximalaya"),
        budget = WebSearchBudget(now = clock),
        nowMs = clock,
        cookieProvider = cookieProvider,
        sourceId = "ximalaya",
    )

    // ---------- 模板站 ----------

    /**
     * 模板站实例表。
     * P0（审计 2026-11-23）：原来这里 inline 装配，漏传 chapterPattern / chapterPrefix，
     * tingdada 的 /mp3/N-N-N.html 在真机上全变成 /play/N-N-N.html → detail 返回 0 章。
     * 现在统一走 TemplateSites.build()，CLI 与 App 只有一条装配路径。
     */
    private val templates: Map<String, TemplateTingSite> =
        TemplateSites.build(fetcher) { id -> throttleFor(id) }.associateBy { it.sourceId }

    companion object {
        /** 原生源 id：不在 when 里写的都归模板站，写错 id 会静默掉到 templates[null] 再报"没有这个源" */
        val NATIVE_IDS = listOf("ximalaya-open", "kuwo", "bilibili", "qingting", "netease", "ximalaya")
    }

    /** 这个 id 是原生源还是模板站（UI 与排障用；未知 id 返回 null） */
    fun kindOf(sourceId: String): String? = when (sourceId) {
        in NATIVE_IDS -> if (sourceId == "ximalaya") "login" else "native"
        else -> if (templates.containsKey(sourceId)) "template" else null
    }

    // ---------- 统一接口 ----------

    /** 一个源的描述（给 UI 列表用） */
    data class SourceInfo(
        val id: String,
        val name: String,
        val desc: String,
        /** "native" = 原生实现，"template" = 模板站，"login" = 需登录 */
        val kind: String,
        /** 能力矩阵（给 UI/排障直接读，不靠猜 kind） */
        val search: Boolean = true,
        val detail: Boolean = true,
        val audio: Boolean = true,
        val category: Boolean = false,
        val rank: Boolean = false,
        val download: Boolean = false,
        val login: Boolean = false,
    )

    /**
     * 音频提取结果（K/N 安全返回类型）。
     * 为什么需要：K/N 头文件明确「Other uncaught Kotlin exceptions are fatal」，
     * SourceErrors 继承 KotlinRuntimeException，直接抛给 Swift 会 fatal。
     * 所以 audio() 改为返回此类型，错误用 reason 字段表达。
     */
    data class BookDetailResult(
        val detail: BookDetail? = null,
        val reason: String? = null,
    )

    data class AudioResult(
        val audio: ExtractedAudio? = null,
        val reason: String? = null,
    )

    /** 全部源 */
    fun list(): List<SourceInfo> {
        val out = mutableListOf<SourceInfo>()
        // 【2026-11-27 用户要求】喜马拉雅**只保留一个源**。
        // 以前拆成「免登录」和「登录版」两个，用户看到两条同名条目，搜索结果里同一本书出现两次，
        // 还会因为走错通道导致「登录了会员却播不了」。
        //
        // 现在：只显示这一个，内部自动按登录态选通道（有 Cookie 走登录通道、无 Cookie 走公开接口）。
        // 旧数据里的 `ximalaya-open` id 仍然受理（见 search/bookDetail/audio 的 when 分支），
        // 这样历史记录、收藏、缓存的搜索结果都不会因为改名而失效。
        out.add(SourceInfo("ximalaya", "喜马拉雅", "登录后可听会员内容；未登录只能听免费集", "login",
            search = true, detail = true, audio = true, category = true, rank = true, download = true, login = true))
        out.add(SourceInfo("kuwo", "酷我听书", "免登录，返回多码率", "native",
            search = true, detail = true, audio = true, download = true))
        out.add(SourceInfo("bilibili", "哔哩哔哩", "B站有声书，buvid3 可伪造", "native",
            search = true, detail = true, audio = true))
        out.add(SourceInfo("qingting", "蜻蜓FM", "HMAC-MD5 签名已逆出", "native",
            search = true, detail = true, audio = true))
        out.add(SourceInfo("netease", "网易云音乐", "走 Meting 代理", "native",
            search = true, detail = true, audio = true))
        // 模板站 id 必须和 NATIVE_IDS 不撞：撞了 list() 会出现两个同名条目，search() 也会静默走原生源
        for (cfg in TemplateSites.all) {
            if (cfg.key in NATIVE_IDS) continue
            out.add(SourceInfo(cfg.key, cfg.name, "模板站 " + cfg.base, "template",
                search = true, detail = true, audio = true,
                // 模板站的“分类”只是站点分类页，和喜马拉雅官方分类树不可比；
                // 分类页只展示有真实分类树的源，避免一排 GuShiYa/PicFxApp 噪声。
                category = false, download = true))
        }
        return out
    }

    /**
     * 按源搜索。找不到源时返回空 + 提示。
     * cancel：Swift 侧超时后置为取消态，看门狗中止在飞的请求并释放限速锁（见 CancelWatch.kt）。
     */
    suspend fun search(sourceId: String, keywords: String, page: Int,
                       cancel: CancelToken = NeverCancelled): SearchResult = try {
        cancelWatched(cancel) {
            when (sourceId) {
                "ximalaya-open" -> ximalayaOpen.search(keywords, page)
                "kuwo" -> kuwo.search(keywords, page)
                "bilibili" -> bilibili.search(keywords, page)
                "qingting" -> qingting.search(keywords, page)
                "netease" -> netease.search(keywords, page)
                // 【2026-11-28 「什么都慢」的真凶】已登录用户走的是 id="ximalaya"，
                // 而它一直指向登录版 SearchEngine —— 那边每个请求都是 `throttle.run`（1 次/秒、单飞）。
                // 于是首页 3 个分区要排 3 秒、67 集的详情要翻 5 秒；之前给 XimalayaOpenSource 做的
                // 所有提速（250ms 批量闸、并发翻页）对已登录用户**一点都没生效**。
                // 现在主路走快的那个，拿不到结果再退回登录版（它多一条网页搜索兜底）。
                "ximalaya" -> {
                    val fast = ximalayaOpen.search(keywords, page)
                    if (fast.books.isNotEmpty()) fast else ximalayaLogin.search(keywords, page)
                }
                else -> templates[sourceId]?.search(keywords, page)
                    ?: SearchResult(emptyList(), 0, sourceId, page, unknownSource(sourceId))
            }
        }
    } catch (e: SourceErrors) {
        SearchResult(emptyList(), 0, "error", page, describe(e))
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e   // 协程取消必须透传，否则切源/退出时旧请求继续跑
    } catch (e: Throwable) {
        SearchResult(emptyList(), 0, "error", page, e.message ?: "未知错误")
    }

    /**
     * 按源取详情。
     * 返回 BookDetailResult 而不是抛异常（K/N fatal 语义同上）。
     */
    suspend fun bookDetail(sourceId: String, bookUrl: String, loadEpisodes: Boolean,
                           loadFullPages: Boolean = true,
                           cancel: CancelToken = NeverCancelled): BookDetailResult = try {
        // cancel 说明见 Contract.kt 的 CancelToken：翻页循环每页检查一次，
        // 用户返回上一页后不再白翻 40 页、不再占着全局限速队列。
        // 【P0 2026-11-25】这里原来把 loadFullPages 写死成 false，全部源都只抓第一页。
        // 引擎侧 XimalayaOpenSource 是 `maxPages = if (loadFullPages) 60 else 1`，
        // 于是 App 上「在暴雪时分」显示 20 集、官方 App 是 67 集 —— 后 47 集根本没请求过。
        // 默认改成 true（详情页就是要全书）；真要只取一页的调用方显式传 false。
        // 【2026-11-29】整个 when 包进 cancelWatched：令牌取消时连在飞的 HTTP 一起中止
        // （以前只有翻页循环在页间检查令牌，最后一页的请求照样跑完、照样占着限速锁）。
        // ximalayaDetail 里的 runCatching 会把取消也接住，但它单独放行 CancellationException，不会退回登录版再取一遍。
        // 【P0 2026-12-09 引擎侧统一超时】
        // 以前详情**没有任何引擎侧上限**：它有多慢，Swift 那边就等多久（而 Swift 那层的超时实现
        // 到这次才修好，见 SharedBridge.withTimeoutOrNil）。一旦上游被风控拖住，
        // 这个桶（ximalaya-open / ximalaya-chapters）就被一条请求长期占着，后面所有详情/翻页排队 ——
        // 表现就是「大专辑第一次进，节目列表骨架永不消失」。
        // 现在：到点取消协程 → 在飞 HTTP 随之中止 → RequestThrottle 的 finally 释放名额
        //（release() 在 run/runBulk 的 finally 里，取消也一定会走），界面拿到可读原因。
        // 首屏 15s / 全量 28s：2000+ 集实测 2~3 秒拉完，这里是余量；
        // 也不能更小 —— 模板站首页实测 40s+ 才返回，卡太紧会把「慢但能回来」的源判死。
        val budget = if (loadFullPages) DETAIL_FULL_TIMEOUT_MS else DETAIL_FIRST_TIMEOUT_MS
        val d = withTimeoutOrNull(budget) {
            cancelWatched(cancel) {
                when (sourceId) {
                    "ximalaya-open" -> ximalayaOpen.bookDetail(bookUrl, loadEpisodes, loadFullPages, cancel)
                    "kuwo" -> kuwo.bookDetail(bookUrl, loadEpisodes, loadFullPages)
                    "bilibili" -> bilibili.bookDetail(bookUrl, loadEpisodes, loadFullPages)
                    "qingting" -> qingting.bookDetail(bookUrl, loadEpisodes, loadFullPages)
                    "netease" -> netease.bookDetail(bookUrl, loadEpisodes, loadFullPages)
                    "ximalaya" -> ximalayaDetail(bookUrl, loadEpisodes, loadFullPages, cancel)
                    else -> templates[sourceId]?.bookDetail(bookUrl, loadEpisodes, loadFullPages)
                }
            }
        } ?: return BookDetailResult(
            reason = if (cancel.isCancelled) "已取消（页面已离开）"
                     else "详情超时（" + (budget / 1000) + " 秒没有返回），换网络或稍后重试"
        )
        BookDetailResult(detail = d)
    } catch (e: SourceErrors) {
        BookDetailResult(reason = describe(e))
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        BookDetailResult(reason = e.message ?: "未知错误")
    }

    /**
     * 按源取播放地址。
     * 返回 AudioResult 而不是抛异常：K/N 的 fatal 语义会让 Swift 侧直接崩溃。
     * 失败时 audio=null，reason=可读原因。
     * cancel：Swift 侧超时后置为取消态，看门狗中止在飞的请求并释放限速锁（见 CancelWatch.kt）。
     */
    suspend fun audio(sourceId: String, url: String,
                      cancel: CancelToken = NeverCancelled): AudioResult = try {
        val a = cancelWatched(cancel) {
            when (sourceId) {
                "ximalaya-open" -> ximalayaOpen.audioExtractor().extract(url)
                "kuwo" -> kuwo.audioExtractor().extract(url)
                "bilibili" -> bilibili.audioExtractor().extract(url)
                "qingting" -> qingting.audioExtractor().extract(url)
                "netease" -> netease.audioExtractor().extract(url)
                "ximalaya" -> ximalayaLogin.audioExtractor().extract(url)
                else -> templates[sourceId]?.audioExtractor()?.extract(url)
            }
        } ?: return AudioResult(reason = unknownSource(sourceId))
        // 【P0 2026-11-24 出口总闸】任何源返回的地址都必须真的是音频。
        // 历史上 https://www.ximalaya.com/sound/{id}（网页）被原样交给 AVPlayer，
        // 报 -12847（kAudioFormatUnsupportedDataFormatError），用户只看到无意义的错误码。
        com.local.audiobook.core.engine.AudioUrlHeaders.requirePlayable(a.url, kindOf(sourceId) ?: sourceId)
        AudioResult(audio = a)
    } catch (e: SourceErrors) {
        AudioResult(reason = describe(e))
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        AudioResult(reason = e.message ?: "未知错误")
    }

    /** 模板站的分类浏览。失败返回空列表，不抛异常（K/N fatal 防护）。cancel 说明见 CancelWatch.kt。 */
    suspend fun categoryBooks(sourceId: String, catIndex: Int,
                              cancel: CancelToken = NeverCancelled): List<Book> = try {
        cancelWatched(cancel) { templates[sourceId]?.categoryBooks(catIndex) ?: emptyList() }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        emptyList()
    }

    /** 模板站的分类列表 */
    fun categories(sourceId: String): List<Pair<String, String>> {
        return TemplateSites.all.firstOrNull { it.key == sourceId }?.cats ?: emptyList()
    }

    // ==================== 发现 / 分类（2026-11-29，喜马拉雅官方匿名接口） ====================
    //
    // 以前的「发现」是三个写死的关键词各搜第一页（永远不换），「分类」是把搜索结果当分类（21 本）。
    // 现在直接接官方分类树 / 分类专辑 / 推荐流。失败一律返回空结构，不让一次接口失败炸掉整页。

    private val discover: XimalayaDiscover by lazy {
        XimalayaDiscover(fetcher, throttleFor("ximalaya-open"), cookieProvider)
    }

    // ---------- T1：榜单 / 分类 banner 门面（Swift 只能看到这里） ----------
    // Swift 不能直接构造 XimalayaRankSource / XimalayaCategoryBannerSource（它们要 fetcher + throttle，
    // 都是本类私有）。所以在这里暴露三个门面方法；**名字与 Swift 桥接逐字对应**：
    // rankTabs / rankAlbums / categoryBanners（改名会让 CI 编译失败）。
    // 参数**不写默认值**：K/N 导 completionHandler 时默认参数不会自动补，Swift 侧已显式全参。
    private val rankSource by lazy { XimalayaRankSource(fetcher, throttleFor("ximalaya")) }
    private val bannerSource by lazy { XimalayaCategoryBannerSource(fetcher, throttleFor("ximalaya")) }

    /** 榜单目录（一步）：cat3 → 432 热播 / 488 畅销 / 534 口碑 */
    suspend fun rankTabs(categoryId: Long): List<XmRankTab> =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { rankSource.tabs(categoryId) } ?: emptyList()

    /** 榜单专辑（二步）：字段与 v2 分类一致；pageSize≤100、pageId≤100 由源头本地拦截 */
    suspend fun rankAlbums(rankingListId: Long, pageId: Int, pageSize: Int): XmAlbumPageV2 =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { rankSource.albums(rankingListId, pageId, pageSize) }
            ?: XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)

    /** 分类页 banner（cardId=138，必须带 device+version，最多 9 个） */
    suspend fun categoryBanners(categoryId: Long): List<XmCategoryBanner> =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { bannerSource.fetch(categoryId) } ?: emptyList()

    // ---------- T1：分类 v2 / 筛选字典 / search / 单本补全 门面 ----------
    // Swift 侧只能看到这些方法；名字与 SharedBridge 逐字对应，参数不写默认值（K/N 不补默认参数）。
    private val categorySource by lazy { XimalayaV2CategorySource(fetcher, throttleFor("ximalaya-open")) }
    private val dictionarySource by lazy { XimalayaFilterDictionarySource(fetcher, throttleFor("ximalaya-open")) }
    /** 主播的其他作品（A4）：只读增强区块，失败返回空。 */
    private val anchorWorks by lazy { XmlyAnchorWorks(fetcher, throttleFor("ximalaya-open"), nowMs) }
    private val albumInfoSource by lazy { XimalayaAlbumInfoSource(fetcher, throttleFor("ximalaya-open")) }
    /** search 要 JSON POST：用平台 fetcher 的 postJson（Ktor setBody），不新建限速器 */
    private val searchSource by lazy {
        XimalayaSearchSource(
            XimalayaJsonPoster { url, headers, body -> fetcher.postJson(url, headers, body) },
            throttleFor("ximalaya-open"),
        )
    }

    /** 筛选字典：18 个分类各不相同，按 categoryId 动态取 */
    /**
     * 主播的其他作品（A4）。
     * 失败 / 超时 / 空都返回空列表 —— 调用方按「没有就不显示」处理，不需要区分错误。
     */
    suspend fun anchorOtherAlbums(albumId: Long): List<Book> =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { anchorWorks.anchorOtherAlbums(albumId) } ?: emptyList()

    suspend fun categoryFacets(categoryId: Long): List<XmFilterGroup> =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { dictionarySource.fetch(categoryId) } ?: emptyList()

    /** v2 分类筛选列表：dim = "hot"（综合）/ "classic"（播放最多） */
    suspend fun categoryV2Albums(
        categoryId: Long,
        calcDimension: String,
        pageId: Int,
        pageSize: Int,
        picks: List<XmFilterPick>,
    ): XmAlbumPageV2 = withTimeoutOrNull(FACADE_TIMEOUT_MS) {
        categorySource.albums(categoryId, calcDimension, pageId, pageSize, picks)
    } ?: XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)

    /** 分类页 search（sortType 0–40，含 2=最近更新；2000 条深度本地截断） */
    suspend fun categorySearchAlbums(
        categoryId: Long,
        pageId: Int,
        pageSize: Int,
        sortType: Int,
        paidType: Int,
        finishedType: Int,
        tags: List<Long>,
    ): XmAlbumPageV2 = withTimeoutOrNull(FACADE_TIMEOUT_MS) {
        searchSource.search(categoryId, sortType, paidType, finishedType, tags, pageId, pageSize)
    } ?: XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)

    /**
     * 热门题材预索引（Z1）：分类页「热门书库」的数据源。
     *
     * 步骤：筛选字典取 11510 的叶子题材 → 每个题材用 pageSize=1 探一次 total（528 次）
     *      → 取 total 前 50 → HotTopicIndexer 按 4/12 维分片翻页 → 跨题材按 albumId 去重。
     * 全程可取消（[isCancelled] 每步检查），不阻塞首屏（调用方在后台 Task 里跑）。
     */
    suspend fun hotLibrary(
        categoryId: Long,
        topN: Int = HotTopicPlanner.TOP_N,
        isCancelled: () -> Boolean = { false },
        onProgress: (done: Int, total: Int) -> Unit = { _, _ -> },
    ): HotIndexResult {
        val groups = categoryFacets(categoryId)
        val novel = groups.firstOrNull { it.id == 11510L } ?: return HotIndexResult(emptyList(), 0, 0, 0)
        // 叶子题材：两级组的每一行 chips（男频/女频的题材）优先；单层组直接用 values
        val leaves = LinkedHashMap<Long, String>()
        if (novel.subGroups.isNotEmpty()) {
            for (sub in novel.subGroups) {
                if (sub.id == 11486L || sub.id == 11487L || sub.name == "男频" || sub.name == "女频") {
                    for (v in sub.values) leaves[v.id] = v.name
                }
            }
        }
        for (v in novel.values) leaves[v.id] = v.name
        if (leaves.isEmpty()) return HotIndexResult(emptyList(), 0, 0, 0)

        // 探 total：每个题材 pageSize=1 只取一条，读 totalCount
        val topics = ArrayList<HotTopic>(leaves.size)
        for ((id, name) in leaves) {
            if (isCancelled()) break
            val page = categoryV2Albums(categoryId, "hot", 1, 1, listOf(XmFilterPick(11510L, id)))
            if (!page.failed && page.totalCount > 0L) topics.add(HotTopic(id, name, page.totalCount))
        }
        val top = HotTopicPlanner.topTopics(topics, topN)
        val indexer = HotTopicIndexer { q ->
            categoryV2Albums(categoryId, "hot", q.pageId, HotTopicPlanner.PAGE_SIZE, q.picks).books
        }
        return indexer.build(top, isCancelled = isCancelled, onProgress = onProgress)
    }

    // ---------- B1：主播主页 ----------
    private val anchorSource by lazy { XmlyAnchorSource(fetcher, throttleFor("ximalaya-anchor")) }

    /** 专辑 → 主播 uid（0 = 没有） */
    suspend fun anchorUidOfAlbum(albumId: Long): Long =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { anchorSource.anchorUidOfAlbum(albumId) } ?: 0L

    suspend fun anchorProfile(uid: Long): AnchorProfile? =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { anchorSource.profile(uid) }

    suspend fun anchorTracks(anchorId: Long, page: Int, pageSize: Int): AnchorTrackPage =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { anchorSource.tracks(anchorId, page, pageSize) }
            ?: AnchorTrackPage(emptyList(), 0, page, pageSize, failed = true)

    suspend fun anchorAlbums(anchorId: Long, page: Int, pageSize: Int): AnchorAlbumPage =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { anchorSource.albums(anchorId, page, pageSize) }
            ?: AnchorAlbumPage(emptyList(), 0, page, pageSize, failed = true)

    // ---------- A1：评论 ----------
    /// 【B5】评论源现在也拿登录态（以前漏传，专辑短评永远匿名 → 被登录闸挡成空列表）
    private val commentsSource by lazy {
        XmlyCommentsSource(fetcher, throttleFor("ximalaya-comments"), clock, cookieProvider)
    }

    /** 专辑评价 + 第一页评论（order 必填：1 最新 / 2 最热） */
    suspend fun albumComments(albumId: Long, order: Int, page: Int, pageSize: Int): XmAlbumCommentResult =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) {
            commentsSource.albumComments(albumId, order, page, pageSize)
        } ?: XmAlbumCommentResult(null, XmlyCommentsParser.failedPage("timeout"))

    /** 单集评论 */
    suspend fun trackComments(trackId: Long, page: Int, pageSize: Int): XmCommentPage =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) {
            commentsSource.trackComments(trackId, page, pageSize)
        } ?: XmlyCommentsParser.failedPage("timeout")

    /** 单本补全（扁平对象，播放量字段 playTimes） */
    suspend fun albumInfo(albumId: Long): com.local.audiobook.core.Book? =
        withTimeoutOrNull(FACADE_TIMEOUT_MS) { albumInfoSource.fetch(albumId) }



    // 下面四个入口都包 cancelWatched：Swift 侧 9 秒硬超时后令牌置为取消态，
    // 在飞的 HTTP 立刻中止、runBulk 的并发位立刻归还（见 CancelWatch.kt）。

    /** 分类树（18 个顶层分类，官方没有二级）。失败返回空列表，界面显示重试。 */
    suspend fun discoverCategories(cancel: CancelToken = NeverCancelled): List<XmCategory> = try {
        cancelWatched(cancel) { discover.categories() }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        emptyList()
    }

    /** 推荐流的一页。同一个 seed 的同一页内容确定；换 seed = 换一批。失败返回空页（hasMore=false）。 */
    suspend fun discoverFeed(seed: Long, page: Int,
                             cancel: CancelToken = NeverCancelled): XmDiscoverPage = try {
        cancelWatched(cancel) { discover.feed(seed, page) }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        XmDiscoverPage(seed, page, false, emptyList(), emptyList())
    }

    /** 分类下的专辑（一页）。sort：1 热门 / 2 最新 / 3 播放最多。失败返回空页（maxPage=0）。 */
    suspend fun categoryAlbums(categoryId: Long, page: Int, sort: Int,
                              cancel: CancelToken = NeverCancelled): XmAlbumPage = try {
        cancelWatched(cancel) { discover.albums(categoryId, page, sort) }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        XmAlbumPage(categoryId, page, 0, 0, emptyList())
    }

    /**
     * **按源**的分类分页（2026-12-01）。
     *
     * · `"kuwo"`        → 酷我 `filter/albums`（pn/rn + 真实 total，见 KuwoSource.categoryAlbums）
     * · `"ximalaya"` / 其它 → 官方分类树（保持原行为，一行没改）
     *
     * 【为什么加这条而不是改 categoryAlbums】后者是喜马专用签名（categoryId/page/sort，无 pageSize），
     * Swift 已经在用；换签名就是跨仓破坏。新入口带 pageSize + total，Swift 的 loadMore 按
     * 返回的 maxPage/total 决定"还有没有下一页"，酷我分类才不会再停在 10 本。
     * 失败返回空页（maxPage=0），不抛 —— K/N fatal 防护。
     */
    suspend fun categoryAlbumsBySource(
        sourceId: String,
        categoryId: Long,
        page: Int,
        pageSize: Int = 20,
        sort: Int = 1,
        cancel: CancelToken = NeverCancelled,
    ): XmAlbumPage = try {
        cancelWatched(cancel) {
            if (sourceId == "kuwo") kuwo.categoryAlbums(categoryId, page, pageSize)
            else discover.albums(categoryId, page, sort)
        }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        XmAlbumPage(categoryId, page, 0, 0L, emptyList())
    }

    /**
     * 全部官方榜（榜单块「看更多」）。rank/v3/element 一次给 6 个榜 × 各前 10 条，没有分页，
     * 推荐流只轮换展示 2 个，剩下的一页里全给。失败返回空表（与上面的发现接口一样不抛，K/N fatal 防护）。
     */
    suspend fun rankBoard(cancel: CancelToken = NeverCancelled): List<XmRankList> = try {
        cancelWatched(cancel) { discover.ranks() }
    } catch (e: kotlinx.coroutines.CancellationException) {
        throw e
    } catch (e: Throwable) {
        emptyList()
    }

    /** 区分"原生源写错"和"模板站 key 不存在"，不然排障时看不出是哪种 */
    private fun unknownSource(sourceId: String): String =
        if (sourceId in NATIVE_IDS) "原生源未接入该动作：" + sourceId
        else "没有这个源：" + sourceId + "（可用模板站 " + TemplateSites.all.size + " 个）"

    // [W4 L10n] 用户可见的错误前缀走文案表；引擎给的 detail（e.reason）保持原样拼接。
    private fun describe(e: SourceErrors): String = when (e) {
        is SourceErrors.NotFound -> L10n.t("error.not_found")
        is SourceErrors.ParseFailed -> L10n.t("error.parse") + "：" + e.reason
        is SourceErrors.RateLimited -> L10n.t("error.rate_limited")
        is SourceErrors.Network -> L10n.t("error.network") + "：" + e.reason
        is SourceErrors.Auth -> L10n.t("error.auth")
        is SourceErrors.Vip -> e.reason
        is SourceErrors.Upstream -> L10n.t("error.http") + "（HTTP " + e.status + "）"
    }
}

/** 【L2】T1 门面统一超时：Swift 侧超时后 Kotlin 不再把 1req/s 的桶占满 45s */
private const val FACADE_TIMEOUT_MS = 9_000L

/**
 * 详情（bookDetail）的引擎侧硬上限。
 *
 * 【P0 2026-12-09】详情是用户唯一会「对着骨架干等」的入口，此前它没有任何引擎侧超时：
 * 一条被风控拖住的请求会长期占着该源的限速桶，后面所有详情/翻页/装饰请求排队 ——
 * 大专辑第一次进（2073 / 3061 集）就是这个形状：骨架永不消失。
 * 首屏只打一页（专辑信息 + 第 1 页 + 种子页，实测 1~3 秒），给 15s；
 * 全量按 200/页翻（2813 集实测 2.4 秒），给 28s。都比 Swift 那两档预算略小，
 * 保证「引擎先认输、界面拿到可读原因」，而不是让桥接层空等。
 */
private const val DETAIL_FIRST_TIMEOUT_MS = 15_000L
private const val DETAIL_FULL_TIMEOUT_MS = 28_000L
