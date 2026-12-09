package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlin.random.Random
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * 喜马拉雅「发现 / 分类」（2026-11-29）。全部走官方匿名接口、不带 Cookie、不登录。
 *
 * 【来源】docs/research/ximalaya-discover-endpoints.md（2026-11-29 凌晨 60 次匿名实测，0 风控信号）：
 *   分类树   category/v2/allCategory          18 个顶层分类，只有一层
 *   分类专辑 category/v2/albums               pageNum ≤ 50 / pageSize ≤ 100 / sort 1 热门 2 最新 3 播放最多
 *   官方榜   rank/v3/element                  6 榜 × 各前 10 条（飙升榜质量差，不用）
 *   官方推荐 explore/v2/getRecommend          5 张卡 × 21–31 张专辑（**每次请求随机抽样**，要按播放量过滤）
 *   热搜词   search/hotWord?size=10
 *
 * 【推荐流怎么组成】feed(seed, page) 是 (seed, page) 的确定性函数：同一个 seed 的同一页每次一样，换 seed = 换一批。
 *   第 1 页  ：官方榜 2 块 + 官方推荐 2 块 + 猜你喜欢 2 块 + 热搜词
 *   第 2 页起：猜你喜欢 1 块
 *   猜你喜欢 = 随机分类 × 随机页 × 热门/播放最多，过滤低播放与短专辑后打乱取 12 张
 * 同一个 seed 内跨块、跨页按 albumId 去重（rank → rail → grid 先到先得）。
 *
 * 【确定性的边界】榜单每天更新、分类专辑同页顺序稳定，这两类块跨进程也可复现；
 * 但 explore/v2/getRecommend 每次请求都是随机抽样，所以 rail 块只能做到「进程内同 seed 确定」——
 * 第一次拿到的 5 张卡缓存在 SeedState 里（只留最近 2 个 seed），同 seed 再取第 1 页不再请求、结果不变。
 *
 * 【容错与风控纪律】失败不重试。单路网络/解析失败只丢那一块（榜单、官方推荐、热搜词都是锦上添花，
 * 「猜你喜欢」才是主线）；ret=999/1001 或 risk invalid → riskBackoff + RateLimited，整页失败；协程取消透传。
 * 每个请求各自走 throttle.runBulk（并发 3、150ms 起始间隔）；**不能**再套 throttle.run —— 不可重入锁，套了必死锁。
 *
 * 【全部榜单】ranks() 给榜单块的「看更多」：同一个 rank/v3/element，跳过飙升榜、每榜前 10，
 * 结果在进程内缓存 10 分钟（榜单一天才变一次）。推荐流 feed() 里的榜单请求保持独立、不走这个缓存 ——
 * 它只要 1 次请求组装第一页，且有自己的单路容错；DiscoverComposeTest 对 feed 的请求次数有断言。
 */
class XimalayaDiscover(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    /** 接口全部匿名可用，目前不带 Cookie；参数保留是为了与 SourceRegistry 的装配签名一致 */
    private val cookieProvider: CookieProvider,
    /** 榜单缓存用的时钟。commonMain 没有 System，默认用单调时钟；可注入是为了能测「10 分钟过期」 */
    private val timeSource: TimeSource = TimeSource.Monotonic,
) {
    private companion object {
        /** 官方 pageNum 上限：超过会被服务端钳到 50（调研 §2.3），所以第 50 页就是底 */
        const val MAX_PAGE = 50
        /** 分类页一页 30 张：3 列 × 10 行，比 20 少翻一页、比 50 轻一半 */
        const val ALBUM_PAGE_SIZE = 30
        /** 猜你喜欢一次多拉候选，客户端过滤后仍够挑 12 张 */
        const val GUESS_PAGE_SIZE = 40
        const val GUESS_TAKE = 12
        /** 一块过滤后不足这个数就整块丢弃（一行都排不满的块很难看） */
        const val MIN_BLOCK = 4
        /** 播放量 ≥ 10 万：历史/有声图书第 5 页起就混进 30～186 播放的尾部条目（调研 §3） */
        const val MIN_PLAY = 100_000L
        /** 集数 ≥ 10：滤掉 1 集的课程/预告专辑（飙升榜第一名就是 1 集） */
        const val MIN_TRACKS = 10L
        /** 推荐流总页数上限：20 页 × 12 张 ≈ 240 张够刷了，再多就是在重复刷分类深页 */
        const val MAX_FEED_PAGE = 20
        /** 飙升榜的 rankId：1 集的课程专辑排第一（调研 §4.3），不要 */
        const val SOAR_RANK_ID = 103L
        /** 只保留最近 2 个 seed 的状态（去重表 + 推荐卡）：用户连点几次「换一批」不会让内存无限涨 */
        const val KEEP_SEEDS = 2
        /** 全部榜单：每榜最多给这么多条（接口固定给前 10，这里是防御上限） */
        const val RANK_TAKE = 10
    }

    /** 榜单缓存有效期：榜单一天才更新一次，10 分钟内重复打开「看更多」不再请求 */
    private val RANK_TTL: Duration = 10.minutes

    /** 榜单缓存（解析后的列表）与写入时刻；读写都在 ranksMutex 里，并发两次只打一次请求 */
    private val ranksMutex = Mutex()
    private var ranksCache: List<XmRankList>? = null
    private var ranksCachedAt: TimeMark? = null

    /** 「猜你喜欢」的候选分类。deep=true 的分类整区间 [1,50] 随机页，其余 [1,20] */
    private class GuessCategory(val id: Long, val name: String, val deep: Boolean)

    /**
     * 「猜你喜欢」的候选分类 —— 从 allCategory 的 18 个顶层分类里挑出 7 个（调研 §1.3 的 ★ 评级）。
     * 有声书(3) 是全站质量最好的池子：第 50 页中位播放仍有 6985 万、最小 3.2 万，所以整区间随机；
     * 其余分类第 5 页起就有 <1 万播放的条目，页码收到 [1,20] 并按播放量 / 集数过滤。
     *
     * 排除的 11 个（id · 名称 · 原因）：
     *   2 音乐 · 4 娱乐 · 15 广播剧 —— 不是「听书」：一首歌 / 一段综艺 / 一集广播剧就是一个专辑，与书架场景不搭；
     *   5 外语(培训) · 13 个人成长 · 8 商业财经 —— 课程与财经资讯，碎片化，听完没有「一本书」的感觉；
     *   1005 热点 · 1006 生活 · 1062 健康 · 1065 汽车 · 1054 新红色频道 —— 资讯 / 生活类，与有声书关系最弱。
     * 要调整只改这张表；目前均匀随机、未加权。
     */
    private val guessCategories: List<GuessCategory> = listOf(
        GuessCategory(3L, "有声书", deep = true),
        GuessCategory(1001L, "有声图书", deep = false),
        GuessCategory(9L, "历史", deep = false),
        GuessCategory(1002L, "人文国学", deep = false),
        GuessCategory(12L, "相声评书", deep = false),
        GuessCategory(1061L, "悬疑", deep = false),
        GuessCategory(6L, "儿童", deep = false),
    )

    /**
     * 一个 seed 的浏览状态：
     *   seen     —— 这个 seed 下已经出现过的 albumId（跨块、跨页去重）；
     *   recCards —— 第 1 页用过的官方推荐卡。explore/v2/getRecommend 的 albumList **每次请求都是服务端随机抽样**
     *               （实测 3 次：同一卡 21～31 条、内容完全不同），同 seed 要复现就必须把第一次拿到的留在内存里。
     */
    private class SeedState {
        val seen: MutableSet<Long> = HashSet()
        var recCards: List<RecCard>? = null
    }

    /** seed → 浏览状态。插入序即 LRU 序，只保留最近 KEEP_SEEDS 个 */
    private val seeds = LinkedHashMap<Long, SeedState>()
    private val seedsMutex = Mutex()

    // ==================== 分类 ====================

    /**
     * 分类树：官方 18 个顶层分类，只有一层。
     * 按 orderNum 排 —— 那是官方分类页的展示顺序（有声书第一）；接口数组本身是按 id 排的，不是展示序。
     */
    suspend fun categories(): List<XmCategory> {
        val root = fetchJson(OpenRoutes.discoverCategories())
        val arr = root["data"].asObj()?.get("categories").asArr()
            ?: throw SourceErrors.ParseFailed("allCategory 没有 data.categories")
        return arr.mapIndexedNotNull { idx, el ->
            val o = el.asObj() ?: return@mapIndexedNotNull null
            val id = o["id"].asLong() ?: return@mapIndexedNotNull null
            // 中文名在 title（name 是 URL 键，如 "book" / "humanities-sinology"）；新分类 1054/1061 的 name 也是中文，所以 title 空时退回 name
            val name = o["title"].asStr()?.takeIf { it.isNotBlank() }
                ?: o["name"].asStr()?.takeIf { it.isNotBlank() } ?: return@mapIndexedNotNull null
            Triple(o["orderNum"].asLong() ?: Long.MAX_VALUE, idx, XmCategory(id, name, o["parentId"].asLong() ?: 0L, emptyList()))
        }.sortedWith(compareBy({ t: Triple<Long, Int, XmCategory> -> t.first }, { it.second }))
            .map { it.third }
    }

    // ==================== 分类下的专辑 ====================

    /** 一页专辑。page 钳到 1..50；pageSize 固定 30；sort 只认 1/2/3，其它值（官方 4、5 与 1 等价）归 1 */
    suspend fun albums(categoryId: Long, page: Int, sort: Int): XmAlbumPage {
        val p = page.coerceIn(1, MAX_PAGE)
        val s = if (sort == 2 || sort == 3) sort else 1
        val root = fetchJson(OpenRoutes.categoryV2Albums(categoryId, p, ALBUM_PAGE_SIZE, s))
        val data = root["data"].asObj() ?: throw SourceErrors.ParseFailed("albums 没有 data")
        val books = data["albums"].asArr()?.mapNotNull { it.asObj()?.let(::albumToBook) } ?: emptyList()
        // 空页 = 翻到底了：告诉界面上一页就是最后一页（第 1 页就空 → 0，与 SourceRegistry 的失败哨兵一致）
        val maxPage = if (books.isEmpty()) p - 1 else MAX_PAGE
        return XmAlbumPage(categoryId, p, maxPage, data["total"].asLong() ?: 0L, books)
    }

    // ==================== 全部榜单（「看更多」） ====================

    /**
     * 全部官方榜：跳过飙升榜、保持接口顺序、每榜最多 RANK_TAKE 条。失败不重试，异常原样抛出，
     * 由 SourceRegistry.rankBoard 兜成空表。
     *
     * 缓存 10 分钟（进程内）。锁包住整个「查缓存 → 请求 → 写缓存」：并发的两个调用只打一次接口，
     * 后到的那个等前者写完直接拿缓存。锁在请求期间被持有没有死锁风险 —— fetchJson 不会再回到这里。
     * 时钟用单调的 TimeMark.elapsedNow()，不受系统时间被改动影响。
     */
    suspend fun ranks(): List<XmRankList> = ranksMutex.withLock {
        val cached = ranksCache
        val cachedAt = ranksCachedAt
        if (cached != null && cachedAt != null && cachedAt.elapsedNow() < RANK_TTL) return cached
        val out = parseRanks(fetchJson(OpenRoutes.rankElementV3()))
        // 空表不缓存：HTTP 200 但没有 rankList（接口改版 / 地区限制）时如果也缓存 10 分钟，
        // 榜单页的「重试」10 分钟内必然还是空 —— 和「失败不缓存」同一个道理。
        // 「有榜无名次」（albums 全空）同理：那种响应等于没给内容
        if (out.any { it.books.isNotEmpty() }) {
            ranksCache = out
            ranksCachedAt = timeSource.markNow()
        }
        out
    }

    /**
     * rank/v3/element 的 data.rankList[] → XmRankList。没有 rankId / title 的榜跳过；
     * subtitle 缺失给空串（Swift 侧直接展示，不想判空）；专辑复用 rankToBook（id → albumId、相对封面补 host、tagStr=="完结" → isFinished）。
     */
    private fun parseRanks(root: JsonObject): List<XmRankList> =
        root["data"].asObj()?.get("rankList").asArr()
            ?.mapNotNull { it.asObj() }
            ?.filter { it["rankId"].asLong() != SOAR_RANK_ID }
            ?.mapNotNull { r ->
                val id = r["rankId"].asLong() ?: return@mapNotNull null
                val title = r["title"].asStr()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
                XmRankList(
                    rankId = id,
                    title = title,
                    subtitle = r["subtitle"].asStr() ?: "",
                    books = r["albums"].asArr()?.take(RANK_TAKE)
                        ?.mapNotNull { it.asObj()?.let(::rankToBook) } ?: emptyList(),
                )
            }
            ?: emptyList()

    // ==================== 推荐流 ====================

    /**
     * 推荐流的一页。(seed, page) → 内容确定。
     * 一页里的多个请求并发发出；所有随机决策先于请求做完、结果按 rank → rail → grid 的固定顺序组装，
     * 所以 rnd 的消费顺序与请求完成顺序无关，同 seed 同页才能复现。
     */
    suspend fun feed(seed: Long, page: Int): XmDiscoverPage = coroutineScope {
        val pg = page.coerceAtLeast(1)
        val rnd = Random(seed * 1000003L + pg * 7919L)
        val first = pg == 1
        // 回到第 1 页 = 重新开始刷：清去重表，但保留这个 seed 第一次拿到的官方推荐卡
        val state = beginSeed(seed, reset = first)
        // ① 先把随机决策做完：每页的「猜你喜欢」块数固定（第 1 页 2 块，之后 1 块）
        val guesses = (1..(if (first) 2 else 1)).map { n -> guessPlan(rnd, pg, n) }
        // ② 并发发请求。【2026-11-29 CI 实测后的修正】单路失败只丢它那一块，不拖垮整页 ——
        //    推荐流是首页，榜单 / 官方推荐 / 热搜词任何一路临时抽风、被地区限制或日后下线，
        //    用户都还应该能看到「猜你喜欢」。第一版是「任一路失败整页失败」，结果海外 runner 上
        //    榜单或推荐拿不全，整页直接空了。
        //    例外：风控信号（ret 999/1001、risk invalid）说明对方已经在防我们，必须立刻停手 ——
        //    RateLimited 原样抛出、整页失败（SourceRegistry 转成空页，界面不会继续猛刷）。
        //    协程取消同样透传。
        val rankJob = if (first) async { soft { fetchJson(OpenRoutes.rankElementV3()) } } else null
        val recJob = if (first) async { soft { recCardsFor(state) } } else null
        val hotJob = if (first) async { soft { fetchJson(OpenRoutes.hotWords(10)) } } else null
        val guessJobs = guesses.map { g -> async { g to soft { fetchJson(g.url) } } }
        // ③ 固定顺序组装，先到先得地去重
        val seen = state.seen
        val blocks = ArrayList<XmFeedBlock>()
        var hotWords: List<String> = emptyList()
        if (first) {
            rankJob!!.await()?.let { root -> rankBlocks(root, seed, seen).forEach(blocks::add) }
            recJob!!.await()?.let { cards -> railBlocks(cards, seed, seen, rnd).forEach(blocks::add) }
            hotWords = hotJob!!.await()?.let(::hotWordsOf) ?: emptyList()
        }
        for (job in guessJobs) {
            val (plan, root) = job.await()
            if (root != null) {
                guessBlock(plan, root, seen, rnd)?.let(blocks::add)
            }
        }
        // 一块都没有 = 这一路全挂了：按「到底」处理，界面不再一页页空转
        val hasMore = pg < MAX_FEED_PAGE && blocks.isNotEmpty()
        XmDiscoverPage(seed, pg, hasMore = hasMore, blocks = blocks, hotWords = hotWords)
    }

    /**
     * 单路请求的「软失败」：网络 / 解析失败返回 null（这一块就不要了）；
     * 风控信号（RateLimited）和协程取消原样抛出，由整页统一处理。
     */
    private suspend fun <T> soft(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (e: SourceErrors.RateLimited) {
        throw e
    } catch (e: Throwable) {
        null
    }

    /** 一次「猜你喜欢」的抽样方案：随机分类 → 随机页（有声书 1..50，其余 1..20）→ sort 在 1 / 3 里随机 */
    private class GuessPlan(val n: Int, val page: Int, val category: GuessCategory, val pageNum: Int, val sort: Int) {
        val url: String get() = OpenRoutes.categoryV2Albums(category.id, pageNum, GUESS_PAGE_SIZE, sort)
        val sortName: String get() = if (sort == 3) "播放最多" else "热门"
    }

    private fun guessPlan(rnd: Random, page: Int, n: Int): GuessPlan {
        val cat = guessCategories[rnd.nextInt(guessCategories.size)]
        val pageNum = 1 + rnd.nextInt(if (cat.deep) MAX_PAGE else 20)
        val sort = if (rnd.nextInt(2) == 0) 1 else 3
        return GuessPlan(n, page, cat, pageNum, sort)
    }

    /** 猜你喜欢：播放量 ≥ 10 万 且 集数 ≥ 10 → rnd 打乱 → 去重取 12 */
    private fun guessBlock(plan: GuessPlan, root: JsonObject, seen: MutableSet<Long>, rnd: Random): XmFeedBlock? {
        val candidates = root["data"].asObj()?.get("albums").asArr()
            ?.mapNotNull { it.asObj()?.let(::albumToBook) }
            ?.filter { it.playCount >= MIN_PLAY && it.trackCount >= MIN_TRACKS }
            ?: emptyList()
        return blockFrom(
            id = "guess-" + plan.page + "-" + plan.n, kind = "grid", title = "猜你喜欢",
            subtitle = plan.category.name + " · " + plan.sortName, categoryId = plan.category.id,
            candidates = candidates.shuffled(rnd), seen = seen, limit = GUESS_TAKE,
        )
    }

    /**
     * 官方榜 → 2 块。接口一次给 6 个榜 × 各前 10 条；只在 精选 / 人气 / 热播 / 畅销书 / 每月上新 里按 seed 轮换取两个
     * （下标 seed%n 与 (seed+2)%n），飙升榜跳过。
     */
    private fun rankBlocks(root: JsonObject, seed: Long, seen: MutableSet<Long>): List<XmFeedBlock> {
        val ranks = root["data"].asObj()?.get("rankList").asArr()
            ?.mapNotNull { it.asObj() }
            ?.filter { it["rankId"].asLong() != SOAR_RANK_ID }
            ?: emptyList()
        val picks = rotate(seed, ranks.size) ?: return emptyList()
        return picks.mapNotNull { i ->
            val r = ranks[i]
            val title = r["title"].asStr() ?: return@mapNotNull null
            blockFrom(
                id = "rank-" + title, kind = "rank", title = title, subtitle = "喜马拉雅官方榜", categoryId = 0L,
                candidates = r["albums"].asArr()?.mapNotNull { it.asObj()?.let(::rankToBook) } ?: emptyList(),
                seen = seen, limit = 10,
            )
        }
    }

    /**
     * 官方推荐 → 2 块。5 张卡按 seed 轮换取两张（下标 seed%n 与 (seed+2)%n）。
     * albumList 是从分类池里随机抽的（偏新品），≥ 10 万播放的占比不定（实测 9～29 / 21～31 条），先按播放量 ≥ 10 万过滤；
     * 过滤后不足 6 条就退回按播放量取前 10；打乱后取 12。
     */
    private fun railBlocks(cards: List<RecCard>, seed: Long, seen: MutableSet<Long>, rnd: Random): List<XmFeedBlock> {
        val picks = rotate(seed, cards.size) ?: return emptyList()
        return picks.mapNotNull { i ->
            val c = cards[i]
            val all = c.books
            val hot = all.filter { it.playCount >= MIN_PLAY }
            val pool = if (hot.size >= 6) hot else all.sortedByDescending { it.playCount }.take(10)
            blockFrom(
                id = "rec-" + i, kind = "rail", title = c.title, subtitle = "官方推荐",
                categoryId = c.categoryId, candidates = pool.shuffled(rnd), seen = seen, limit = GUESS_TAKE,
            )
        }
    }

    /** 官方推荐的一张卡：标题 + 「看更多」的分类 + 解析好的专辑 */
    private class RecCard(val title: String, val categoryId: Long, val books: List<Book>)

    /** 这个 seed 第一次用到时才请求 explore 接口，之后复用（接口每次返回的都不同，不复现就没法确定） */
    private suspend fun recCardsFor(state: SeedState): List<RecCard> {
        state.recCards?.let { return it }
        val root = fetchJson(OpenRoutes.exploreRecommend())
        val cards = root["data"].asObj()?.get("cards").asArr()?.mapNotNull { el ->
            val c = el.asObj() ?: return@mapNotNull null
            RecCard(
                title = c["title"].asStr() ?: "",
                categoryId = c["categoryId"].asLong() ?: 0L,
                books = c["albumList"].asArr()?.mapNotNull { it.asObj()?.let(::albumToBook) } ?: emptyList(),
            )
        } ?: emptyList()
        state.recCards = cards
        return cards
    }

    /** 热搜词：data.hots[] 的字符串数组。搜索域是风控最敏感的地方，失败不重试（调研 §4.7） */
    private fun hotWordsOf(root: JsonObject): List<String> =
        root["data"].asObj()?.get("hots").asArr()?.mapNotNull { it.asStr()?.takeIf { it.isNotBlank() } } ?: emptyList()

    /** 按 seed 从 n 个里轮换出两个不同的下标；n ≤ 0 返回 null，n = 1 只有一个 */
    private fun rotate(seed: Long, n: Int): List<Int>? {
        if (n <= 0) return null
        val a = seed.mod(n)
        val b = (seed + 2).mod(n)
        return if (a == b) listOf(a) else listOf(a, b)
    }

    /**
     * 候选 → 一块：按候选顺序取还没出现过的专辑（同块内也去重），最多 [limit] 张；
     * 不足 MIN_BLOCK 张返回 null —— 整块丢弃，且它的 id 不进去重表，留给后面的块用。
     */
    private fun blockFrom(id: String, kind: String, title: String, subtitle: String, categoryId: Long,
                          candidates: List<Book>, seen: MutableSet<Long>, limit: Int): XmFeedBlock? {
        val local = HashSet<Long>()
        val books = ArrayList<Book>(limit)
        for (b in candidates) {
            if (books.size >= limit) break
            if (b.albumId <= 0L || b.albumId in seen || !local.add(b.albumId)) continue
            books.add(b)
        }
        if (books.size < MIN_BLOCK) return null
        seen.addAll(local)
        return XmFeedBlock(id, kind, title, subtitle, categoryId, books)
    }

    /**
     * 取这个 seed 的浏览状态。回到第 1 页 = 重新开始刷（下拉刷新 / 换一批后回到第 1 页），清掉该 seed 的去重记录 ——
     * 否则同一 seed 再取第 1 页会被上一轮全部去重掉；第 2 页起接着累计，保证跨页不重复。
     * 访问时把 seed 挪到队尾（LRU），只保留最近 KEEP_SEEDS 个。
     */
    private suspend fun beginSeed(seed: Long, reset: Boolean): SeedState = seedsMutex.withLock {
        val state = seeds.remove(seed) ?: SeedState()
        if (reset) state.seen.clear()
        seeds[seed] = state
        while (seeds.size > KEEP_SEEDS) seeds.remove(seeds.keys.first())
        state
    }

    // ==================== 字段映射 ====================

    /**
     * category/v2/albums 与 explore/v2/getRecommend 的 albumList 是同一 schema：
     * albumId / albumTitle / albumCoverPath（相对路径）/ albumUserNickName / albumTrackCount / albumPlayCount / isFinished（2 = 完结）/ intro
     */
    private fun albumToBook(o: JsonObject): Book? {
        val id = o["albumId"].asLong() ?: return null
        val title = o["albumTitle"].asStr()?.takeIf { it.isNotBlank() } ?: return null
        return Book(
            sourceId = "ximalaya",
            bookUrl = "https://www.ximalaya.com/album/" + id,
            title = title,
            author = o["albumUserNickName"].asStr() ?: "",
            coverUrl = normalizeCover(o["albumCoverPath"].asStr() ?: ""),
            intro = o["intro"].asStr()?.take(200) ?: "",
            albumId = id,
            trackCount = o["albumTrackCount"].asLong() ?: 0L,
            playCount = o["albumPlayCount"].asLong() ?: 0L,
            isFinished = o["isFinished"].asLong() == 2L,
            // [2026-12-06 ui-detail 依赖] 分类专辑路径以前没填 paymentType，Swift 拿不到 isPaid
            // → 「付费/免费」筛选做不出真数据。口径与 AlbumNormalizer.normalizeAlbum 完全一致：
            // isPaid=true → "vip"；isFree/free=true → "free"；其余 ""（未知，UI 该隐藏而不是猜）。
            // 单测覆盖 bool 的三种写法：JSON true、字符串 "true"、数字/字符串 "1"。
            paymentType = when {
                AlbumNormalizer.bool(o, "isPaid", "is_paid") -> "vip"
                AlbumNormalizer.bool(o, "isFree", "is_free", "free") -> "free"
                else -> ""
            },
        )
    }

    /** rank/v3/element 的专辑字段名不同：id / cover / anchorName / playCount / trackCount / description / tagStr（"完结"） */
    private fun rankToBook(o: JsonObject): Book? {
        val id = o["id"].asLong() ?: return null
        val title = o["albumTitle"].asStr()?.takeIf { it.isNotBlank() } ?: return null
        return Book(
            sourceId = "ximalaya",
            bookUrl = "https://www.ximalaya.com/album/" + id,
            title = title,
            author = o["anchorName"].asStr() ?: "",
            coverUrl = normalizeCover(o["cover"].asStr() ?: ""),
            intro = o["description"].asStr()?.take(200) ?: "",
            albumId = id,
            trackCount = o["trackCount"].asLong() ?: 0L,
            playCount = o["playCount"].asLong() ?: 0L,
            // 榜单只给 tagStr："完结" 才敢说完结，其它（""/"连载"）一律当未知，不给错标签
            isFinished = if (o["tagStr"].asStr() == "完结") true else null,
        )
    }

    /** 封面归一：这些接口给的是相对路径（storages/…jpeg），要拼 imagev2 的 host；协议相对的补 https: */
    private fun normalizeCover(raw: String): String {
        val s = raw.trim()
        if (s.isEmpty()) return ""
        if (s.startsWith("//")) return "https:" + s
        if (s.startsWith("http")) return s
        val path = s.trimStart('/')
        return when {
            path.startsWith("imagev2.xmcdn.com/") -> "https://" + path
            path.startsWith("fdfs.xmcdn.com/") -> "https://" + path
            else -> "https://imagev2.xmcdn.com/" + path
        }
    }

    // ==================== 请求 ====================

    /**
     * 取一份 JSON 并识别风控信号。失败不重试：
     *   HTTP 失败 → Network（403/429 另加 riskBackoff）；非 JSON → ParseFailed；
     *   ret=999（限流）/ 1001（风控校验）或 data.reason/msg 含 "risk invalid" → riskBackoff + RateLimited。
     * 协程取消必须透传：catch 里单独放行 CancellationException（runCatching 会把它吞掉）。
     */
    private suspend fun fetchJson(url: String): JsonObject {
        val resp = throttle.runBulk(concurrency = 3) { fetcher.get(url, OpenRoutes.desktopHeaders()) }
        if (resp !is FetchOutcome.Ok) {
            val f = resp as FetchOutcome.Failed
            // KtorJsonFetcher 把状态码放在 detail（"status=403 …"），kind 只有 "HTTP" 或异常类名 —— 两处都看
            val blocked = f.kind.contains("403") || f.kind.contains("429") ||
                f.detail.contains("status=403") || f.detail.contains("status=429")
            // 403/429 是「对方已经在挡」的信号：退避并按风控处理（整页停手），不能被 soft{} 当成单路失败吞掉
            if (blocked) {
                throttle.riskBackoff()
                throw SourceErrors.RateLimited(false)
            }
            throw SourceErrors.Network(f.kind + " " + f.detail)
        }
        val root = try {
            Json.parseToJsonElement(resp.text).jsonObject
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            throw SourceErrors.ParseFailed("响应非 JSON：" + url.take(80))
        }
        val ret = root["ret"].asStr()
        val risk = root["data"].asObj()?.get("reason").asStr() ?: root["msg"].asStr() ?: ""
        if (ret == "999" || ret == "1001" || risk.contains("risk invalid", ignoreCase = true)) {
            throttle.riskBackoff()
            throw SourceErrors.RateLimited(false)
        }
        return root
    }

    // 接收者可空：JsonObject[] 返回 JsonElement?，这样 root["data"].asObj() 不用每一处都写 ?.
    private fun JsonElement?.asObj(): JsonObject? = runCatching { this?.jsonObject }.getOrNull()
    private fun JsonElement?.asArr(): JsonArray? = runCatching { this?.jsonArray }.getOrNull()
    private fun JsonElement?.asStr(): String? = (this as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
    private fun JsonElement?.asLong(): Long? = (this as? JsonPrimitive)?.content?.toLongOrNull()
}
