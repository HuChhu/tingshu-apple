package com.local.audiobook.core

import com.local.audiobook.core.engine.XimalayaDiscover
import com.local.audiobook.core.engine.XmDiscoverPage
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 推荐流「怎么拼」（2026-11-29）：假接口喂固定数据，确定性地验证组装、容错和风控停手。
 *
 * 为什么要有这一份：DiscoverTest.kt 打的是线上接口，GitHub 的 runner 在海外，
 * 榜单 / 官方推荐 / 热搜词会因地区或风控拿不全 —— 第一版 CI 就是这样红的。
 * 「线上今天有什么」只能看结构；「拿到了怎么拼、拿不到怎么办」在这里用假数据验死。
 */
class DiscoverComposeTest {

    /** 假接口：按地址片段分路。fail 里的路返回网络失败，risk 里的路返回风控信号，其余回预置 JSON */
    private class Fake(
        val fail: Set<String> = emptySet(),
        val risk: Set<String> = emptySet(),
    ) : JsonFetcher {
        /** 每次请求记下是哪一路（不带参数），用来数「这一路到底请求了几次」 */
        val calls = ArrayList<String>()

        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            val key = KEYS.firstOrNull { url.contains(it) } ?: "other"
            calls.add(key)
            if (key in risk) return FetchOutcome.Ok(200, """{"ret":999,"msg":"risk"}""")
            if (key in fail) return FetchOutcome.Failed("ConnectTimeout", "timed out")
            if (key == "categoryId") return FetchOutcome.Ok(200, albumsBody(url))
            return FetchOutcome.Ok(200, BODY.getValue(key))
        }

        companion object {
            val KEYS = listOf("rank", "explore", "hotWord", "categoryId")

            /** category/v2/albums 与 explore 的 albumList 是同一个 schema */
            fun album(id: Int, plays: Long = 1_000_000L, tracks: Long = 30L): String =
                """{"albumId":$id,"albumTitle":"书$id","albumCoverPath":"storages/$id.jpeg",""" +
                    """"albumUserNickName":"主播$id","albumTrackCount":$tracks,"albumPlayCount":$plays,""" +
                    """"isFinished":2,"intro":"简介"}"""

            /** rank/v3/element 的一行：字段名和 albumList 不同 */
            fun rank(id: Int, title: String): String {
                val albums = (1..6).joinToString(",") { k ->
                    """{"id":${id * 100 + k},"albumTitle":"榜书${id}_$k","cover":"storages/r$k.jpeg",""" +
                        """"anchorName":"主播$k","trackCount":50,"playCount":${500_000L * k},"tagStr":"完结"}"""
                }
                return """{"rankId":$id,"title":"$title","albums":[$albums]}"""
            }

            /** 分类专辑：专辑号由 分类 + 页码 推出来，不同分类 / 页码的页内容一定不同 */
            fun albumsBody(url: String): String {
                val cat = Regex("categoryId=(\\d+)").find(url)!!.groupValues[1].toLong()
                val pg = Regex("pageNum=(\\d+)").find(url)!!.groupValues[1].toLong()
                val list = (0..19).joinToString(",") { k ->
                    album((cat * 100_000L + pg * 1_000L + k).toInt(), plays = 1_000_000L + k * 10L, tracks = 30L)
                }
                return """{"ret":200,"data":{"total":3000,"pageNum":$pg,"pageSize":40,"albums":[$list]}}"""
            }

            /** 官方推荐：5 张卡，每张 12 条，其中 4 条播放只有 50、2 条只有 1 集（都该被过滤） */
            fun exploreBody(): String {
                val cards = (0..4).joinToString(",") { c ->
                    val list = (0..11).joinToString(",") { k ->
                        album(
                            1000 + c * 100 + k,
                            plays = if (k < 8) 500_000L else 50L,
                            tracks = if (k < 10) 40L else 1L,
                        )
                    }
                    """{"title":"推荐卡$c","categoryId":3,"albumList":[$list]}"""
                }
                return """{"ret":200,"data":{"cards":[$cards]}}"""
            }

            val BODY: Map<String, String> = mapOf(
                // 5 个榜，其中飙升榜（103）必须被跳过
                "rank" to ("{\"ret\":200,\"data\":{\"rankList\":[" +
                    rank(1, "精选榜") + "," + rank(2, "人气榜") + "," + rank(3, "热播榜") + "," +
                    rank(103, "飙升榜") + "," + rank(4, "畅销书") + "]}}"),
                "explore" to exploreBody(),
                "hotWord" to """{"ret":200,"data":{"hots":["三体","盗墓笔记","鬼吹灯"]}}""",
            )
        }
    }

    private fun discover(fake: Fake): XimalayaDiscover = XimalayaDiscover(
        fetcher = fake,
        throttle = RequestThrottle(0L, { 0L }),
        cookieProvider = object : CookieProvider {
            override suspend fun cookie(): String? = null
            override suspend fun refresh() {}
        },
    )

    private fun ids(p: XmDiscoverPage): List<Long> =
        p.blocks.flatMap { b -> b.books.map { it.albumId } }

    @Test
    fun firstPageComposesRankRailGridAndHotWords() = runBlocking {
        val fake = Fake()
        val p = discover(fake).feed(42, 1)
        val kinds = p.blocks.map { it.kind }
        // 固定顺序：榜单 2 → 官方推荐 2 → 猜你喜欢 1～2（两次随机抽样撞同分类同页时第二块会被去重掉）
        assertEquals(listOf("rank", "rank", "rail", "rail"), kinds.take(4))
        assertTrue(kinds.size in 5..6, "kinds=" + kinds)
        assertTrue(kinds.drop(4).all { it == "grid" }, "kinds=" + kinds)
        // seed=42：4 个榜里取下标 42%4=2 和 44%4=0 → 热播榜、精选榜；5 张卡里取下标 2 和 4
        assertEquals(listOf("rank-热播榜", "rank-精选榜"), p.blocks.take(2).map { it.id })
        assertEquals(listOf("rec-2", "rec-4"), p.blocks.drop(2).take(2).map { it.id })
        assertEquals(listOf("三体", "盗墓笔记", "鬼吹灯"), p.hotWords)
        assertTrue(p.hasMore)
        assertTrue(p.blocks.all { it.books.size >= 4 }, "blocks=" + p.blocks.map { it.id + "=" + it.books.size })
        val all = ids(p)
        assertEquals(all.size, all.distinct().size, "同一页里不能出现重复的专辑")
        // 每一路各请求了它该请求的次数：榜单 1、官方推荐 1、热搜词 1、猜你喜欢 2
        assertEquals(1, fake.calls.count { it == "rank" })
        assertEquals(1, fake.calls.count { it == "explore" })
        assertEquals(1, fake.calls.count { it == "hotWord" })
        assertEquals(2, fake.calls.count { it == "categoryId" })
        // 飙升榜不进推荐流
        assertTrue(p.blocks.none { it.id.contains("飙升") })
        // 官方推荐按播放量过滤：50 播放的条目不出现；每块最多 12
        val rails = p.blocks.filter { it.kind == "rail" }
        assertTrue(rails.all { b -> b.books.all { it.playCount >= 100_000L } })
        assertTrue(rails.all { it.books.size <= 12 })
        // 封面是相对路径拼出来的绝对地址
        assertTrue(all.isNotEmpty())
        assertTrue(p.blocks.all { b -> b.books.all { it.coverUrl.startsWith("https://imagev2.xmcdn.com/storages/") } })
    }

    @Test
    fun sameSeedFirstPageIsStableAndExploreIsCached() = runBlocking {
        val fake = Fake()
        val d = discover(fake)
        val a = d.feed(7, 1)
        val b = d.feed(7, 1)
        assertEquals(a.blocks.map { it.id }, b.blocks.map { it.id })
        assertEquals(a.blocks.map { it.books.map { x -> x.albumId } }, b.blocks.map { it.books.map { x -> x.albumId } })
        // 官方推荐接口每次返回都不同，同一个 seed 只能请求一次，之后复用
        assertEquals(1, fake.calls.count { it == "explore" })
    }

    @Test
    fun laterPageOnlyGuessesAndNeverRepeats() = runBlocking {
        val d = discover(Fake())
        val p1 = d.feed(42, 1)
        val p2 = d.feed(42, 2)
        assertTrue(p2.blocks.isNotEmpty(), "page 2 has no block")
        assertTrue(p2.blocks.all { it.kind == "grid" }, "ids=" + p2.blocks.map { it.id })
        assertTrue(p2.hotWords.isEmpty())
        assertTrue(p2.hasMore)
        val s1 = ids(p1).toSet()
        val s2 = ids(p2).toSet()
        assertTrue(s2.none { it in s1 }, "page 2 repeated page 1")
    }

    @Test
    fun rankExploreAndHotWordFailuresOnlyDropTheirOwnBlocks() = runBlocking {
        // 海外 / 被地区限制时真实发生的情况：榜单、官方推荐、热搜词拿不到，页面不能跟着空
        val p = discover(Fake(fail = setOf("rank", "explore", "hotWord"))).feed(42, 1)
        assertTrue(p.blocks.isNotEmpty(), "everything dropped")
        assertTrue(p.blocks.all { it.kind == "grid" }, "ids=" + p.blocks.map { it.id })
        assertTrue(p.hotWords.isEmpty())
        assertTrue(p.hasMore)
        assertTrue(p.blocks.all { it.books.size >= 4 })
    }

    @Test
    fun riskSignalStopsTheWholePage() = runBlocking {
        // 风控信号不能当「没拿到」继续刷：必须整页停手
        var hit: Throwable? = null
        try {
            discover(Fake(risk = setOf("hotWord"))).feed(7, 1)
        } catch (e: SourceErrors.RateLimited) {
            hit = e
        }
        assertNotNull(hit, "风控信号没有让整页失败")
        Unit
    }

    @Test
    fun everySourceFailingGivesAnEmptyEndedPage() = runBlocking {
        val fake = Fake(fail = setOf("rank", "explore", "hotWord", "categoryId"))
        val p = discover(fake).feed(9, 1)
        assertTrue(p.blocks.isEmpty())
        assertFalse(p.hasMore, "空页不能还让界面往下翻")
        assertTrue(p.hotWords.isEmpty())
        Unit
    }
}
