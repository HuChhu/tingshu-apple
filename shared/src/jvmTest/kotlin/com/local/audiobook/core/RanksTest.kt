package com.local.audiobook.core

import com.local.audiobook.core.engine.XimalayaDiscover
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * 全部榜单 XimalayaDiscover.ranks()（2026-11-29）：内联 JSON 验「怎么解析」，假时钟验「缓存 10 分钟」。
 * 线上今天有什么榜由 DiscoverTest 看结构；这里用固定数据把规则钉死（飙升榜跳过、顺序、每榜 10、字段映射）。
 */
class RanksTest {

    /** 可拨快的时钟：标记的 elapsedNow() 读的是「此刻 - 打标时刻」，拨 nowMs 就等于时间过去了 */
    private class FakeTimeSource : TimeSource {
        var nowMs = 0L
        override fun markNow(): TimeMark = object : TimeMark {
            private val atMs = nowMs
            override fun elapsedNow(): Duration = (nowMs - atMs).milliseconds
        }
    }

    /** 记地址的假接口：榜单给 [rankBody]，其它地址给 {}；failed=true 时全部网络失败 */
    private class Fake(var rankBody: String = BODY) : JsonFetcher {
        val calls = ArrayList<String>()
        var failed = false
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.add(url)
            if (failed) return FetchOutcome.Failed("ConnectTimeout", "timed out")
            val body = if (url.contains("rank/v3/element")) rankBody else "{}"
            return FetchOutcome.Ok(200, body)
        }
    }

    private fun discover(fake: Fake, timeSource: TimeSource): XimalayaDiscover = XimalayaDiscover(
        fetcher = fake,
        throttle = RequestThrottle(0L, { 0L }),
        cookieProvider = object : CookieProvider {
            override suspend fun cookie(): String? = null
            override suspend fun refresh() {}
        },
        timeSource = timeSource,
    )

    private fun rankCalls(fake: Fake): Int = fake.calls.count { it.contains("rank/v3/element") }

    @Test
    fun parsesRanksInOrderSkippingSoarAndCappingAtTen() = runBlocking {
        val fake = Fake()
        val ranks = withTimeout(10_000) { discover(fake, FakeTimeSource()).ranks() }
        // 飙升榜（103）跳过，其余保持接口顺序
        assertEquals(listOf(291L, 292L, 294L, 105L, 293L), ranks.map { it.rankId })
        assertEquals(listOf("精选榜", "人气榜", "热播榜", "畅销书", "每月上新"), ranks.map { it.title })
        // subtitle：有就原样，缺失 / 空串都给空串
        assertEquals(listOf("喜马拉雅VIP", "", "", "畅销书榜", "上新"), ranks.map { it.subtitle })
        // 每榜最多 10（热播榜给了 12 条）
        assertTrue(ranks.all { it.books.size == 10 }, "sizes=" + ranks.map { it.books.size })
        // 专辑映射：id → albumId / bookUrl，相对封面补 imagev2 host，tagStr=="完结" 才是 isFinished=true，其它为 null
        val hot = ranks[2].books
        assertEquals((1..10).map { 294L * 100 + it }, hot.map { it.albumId })
        assertEquals("榜书294_1", hot[0].title)
        assertEquals("https://www.ximalaya.com/album/29401", hot[0].bookUrl)
        assertEquals("https://imagev2.xmcdn.com/storages/r1.jpeg", hot[0].coverUrl)
        assertEquals("主播1", hot[0].author)
        assertEquals(50L, hot[0].trackCount)
        assertEquals(500_000L, hot[0].playCount)
        assertEquals("简介1", hot[0].intro)
        assertEquals(true, hot[0].isFinished)
        assertNull(hot[1].isFinished, "tagStr=连载 不能标完结")
        assertEquals("ximalaya", hot[0].sourceId)
        assertEquals(1, rankCalls(fake))
    }

    @Test
    fun cachesForTenMinutesAndFeedKeepsItsOwnRankRequest() = runBlocking {
        val fake = Fake()
        val time = FakeTimeSource()
        val d = discover(fake, time)
        val a = withTimeout(10_000) { d.ranks() }
        val b = withTimeout(10_000) { d.ranks() }
        assertEquals(1, rankCalls(fake), "10 分钟内两次 ranks() 只能打一次接口")
        assertEquals(a.map { it.rankId }, b.map { it.rankId })
        // 拨快 11 分钟 → 过期 → 重新请求
        time.nowMs += 11 * 60_000L
        val c = withTimeout(10_000) { d.ranks() }
        assertEquals(2, rankCalls(fake), "过 10 分钟要重新请求")
        assertEquals(c.map { it.rankId }, a.map { it.rankId })
        // 推荐流的榜单请求保持独立：不走这个缓存（DiscoverComposeTest 对 feed 的请求次数有断言）
        val feed = withTimeout(10_000) { d.feed(42L, 1) }
        assertEquals(42L, feed.seed)
        assertEquals(3, rankCalls(fake), "feed 要自己请求一次榜单")
    }

    @Test
    fun failureIsNotCachedAndPropagates() = runBlocking {
        val fake = Fake()
        val d = discover(fake, FakeTimeSource())
        fake.failed = true
        // 失败不重试、不缓存：异常原样抛出（SourceRegistry.rankBoard 兜成空表）
        assertFailsWith<SourceErrors.Network> { withTimeout(10_000) { d.ranks() } }
        fake.failed = false
        assertEquals(5, withTimeout(10_000) { d.ranks() }.size, "上一次失败不能被当成缓存")
        assertEquals(2, rankCalls(fake))
    }

    @Test
    fun emptyOrAlbumlessRankListIsNotCached() = runBlocking {
        // HTTP 200 但没有 rankList：榜单页显示「暂时取不到」+ 重试，重试必须真的再请求，不能命中一个空缓存
        val fake = Fake(rankBody = """{"ret":200,"data":{}}""")
        val d = discover(fake, FakeTimeSource())
        assertTrue(withTimeout(10_000) { d.ranks() }.isEmpty())
        assertTrue(withTimeout(10_000) { d.ranks() }.isEmpty())
        assertEquals(2, rankCalls(fake), "空表不能当缓存")
        // 有榜但没有名次（albums 全空）同样不算拿到内容
        fake.rankBody = """{"ret":200,"data":{"rankList":[{"rankId":291,"title":"精选榜","albums":[]}]}}"""
        val lists = withTimeout(10_000) { d.ranks() }
        assertEquals(1, lists.size)
        assertTrue(lists[0].books.isEmpty())
        assertEquals(3, rankCalls(fake))
        withTimeout(10_000) { d.ranks() }
        assertEquals(4, rankCalls(fake), "有名次全空的榜也不缓存")
    }

    companion object {
        /** rank/v3/element 的一行专辑：字段名与 albumList 不同（id / cover / anchorName / tagStr / description） */
        fun rankAlbum(rankId: Int, k: Int, tag: String): String =
            """{"id":${rankId * 100 + k},"albumTitle":"榜书${rankId}_${k}","cover":"storages/r${k}.jpeg",""" +
                """"anchorName":"主播${k}","trackCount":50,"playCount":${500_000L * k},"description":"简介${k}","tagStr":"${tag}"}"""

        fun rank(rankId: Int, title: String, subtitle: String?, albums: Int, tag: (Int) -> String = { _ -> "完结" }): String {
            val list = (1..albums).joinToString(",") { k -> rankAlbum(rankId, k, tag(k)) }
            val sub = if (subtitle == null) "" else """"subtitle":"${subtitle}","""
            return """{"rankId":${rankId},"title":"${title}",${sub}"count":${albums},"albums":[${list}]}"""
        }

        /** 6 个榜按接口顺序：精选 / 人气(无 subtitle) / 热播(12 条，奇偶交替完结/连载) / 飙升(103) / 畅销书(subtitle 空串) / 每月上新 */
        val BODY: String = """{"ret":200,"data":{"typeId":0,"clusterId":-1,"rankList":[""" +
            rank(291, "精选榜", "喜马拉雅VIP", 10) + "," +
            rank(292, "人气榜", null, 10) + "," +
            rank(294, "热播榜", "", 12) { k -> if (k % 2 == 1) "完结" else "连载" } + "," +
            rank(103, "飙升榜", "飙升", 10) + "," +
            rank(105, "畅销书", "畅销书榜", 10) + "," +
            rank(293, "每月上新", "上新", 10) + "]}}"
    }
}
