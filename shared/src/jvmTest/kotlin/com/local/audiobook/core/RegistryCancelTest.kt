package com.local.audiobook.core

import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.util.concurrent.atomic.AtomicInteger
import kotlin.system.measureTimeMillis
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * SourceRegistry 真实入口的取消（2026-11-29）：假接口卡 30 秒，令牌 200ms 后取消 ——
 * 必须很快以 CancellationException 结束（既不是被兜成「搜索出错」的空结果，也不是等 30 秒）。
 * 再用立刻返回的假接口验一遍新签名（cancel 参数 / 默认令牌）都能跑通。
 */
class RegistryCancelTest {

    /** 每个请求都卡 30 秒的假接口（模拟 HttpClient 超时前的慢站） */
    private class SlowFetcher : JsonFetcher {
        val calls = AtomicInteger()
        /** 第一个请求「已经进到 get 里」的信号：测试等它再取消，不靠固定 sleep 赌时序 */
        val entered = kotlinx.coroutines.CompletableDeferred<Unit>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.incrementAndGet()
            entered.complete(Unit)
            delay(30_000)
            return FetchOutcome.Ok(200, "{}")
        }
    }

    /** 立刻返回的假接口：榜单给 2 个榜（含飙升榜，人气榜给 12 条），其余地址给空对象 */
    private class FastFetcher : JsonFetcher {
        val calls = ArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.add(url)
            val body = if (url.contains("rank/v3/element")) RANK_BODY else "{}"
            return FetchOutcome.Ok(200, body)
        }
    }

    private class ManualToken : CancelToken {
        @Volatile
        var cancelled: Boolean = false
        override val isCancelled: Boolean get() = cancelled
    }

    @Test
    fun cancelledSearchEndsFastAndPropagates() = runBlocking {
        val fetcher = SlowFetcher()
        val reg = SourceRegistry(fetcher = fetcher, nowMs = { 0L })
        val token = ManualToken()
        val d = async {
            try {
                reg.search("kuwo", "x", 1, token)
                "returned"
            } catch (e: CancellationException) {
                "cancelled"
            }
        }
        // 等请求真的发出去再取消（极端卡顿的 runner 上固定 sleep 会赌输）
        withTimeout(10_000) { fetcher.entered.await() }
        token.cancelled = true
        val elapsed = measureTimeMillis {
            assertEquals("cancelled", withTimeout(10_000) { d.await() })
        }
        assertTrue(elapsed < 2_000, "取消后应 2 秒内结束，实测 ${elapsed}ms")
        assertEquals(1, fetcher.calls.get(), "请求应当已经发出（验的是在飞请求被中止）")
    }

    @Test
    fun newSignaturesRunWithDefaultToken() = runBlocking {
        val fetcher = FastFetcher()
        val reg = SourceRegistry(fetcher = fetcher, nowMs = { 0L })
        // rankBoard：飙升榜跳过、每榜最多 10、完整解析
        val ranks = withTimeout(10_000) { reg.rankBoard() }
        assertEquals(listOf(1L, 2L), ranks.map { it.rankId })
        assertEquals(listOf("精选榜", "人气榜"), ranks.map { it.title })
        assertEquals(listOf("副题精选榜", "副题人气榜"), ranks.map { it.subtitle })
        assertEquals(10, ranks[1].books.size, "人气榜给了 12 条，只能取 10")
        assertEquals("榜书2_1", ranks[1].books[0].title)
        assertEquals("https://imagev2.xmcdn.com/storages/r1.jpeg", ranks[1].books[0].coverUrl)
        assertEquals(true, ranks[1].books[0].isFinished)
        // 缓存：再取一次不打接口
        assertEquals(ranks.map { it.rankId }, withTimeout(10_000) { reg.rankBoard() }.map { it.rankId })
        assertEquals(1, fetcher.calls.count { it.contains("rank/v3/element") })
        // 推荐流：显式传默认令牌；榜单那一路自己请求（不走 ranks 的缓存），其它路拿 {} 只丢各自的块
        val feed = withTimeout(10_000) { reg.discoverFeed(7L, 1, NeverCancelled) }
        assertEquals(7L, feed.seed)
        assertEquals(1, feed.page)
        assertEquals(2, fetcher.calls.count { it.contains("rank/v3/element") }, "feed 要自己请求一次榜单")
        // 其它新签名：返回结构正常、不抛（假接口给 {}，各走各的兜底）
        assertTrue(withTimeout(10_000) { reg.discoverCategories() }.isEmpty())
        assertTrue(withTimeout(10_000) { reg.categoryAlbums(3L, 1, 1) }.books.isEmpty())
        assertTrue(withTimeout(10_000) { reg.categoryBooks("kuwo", 0) }.isEmpty())
        assertTrue(withTimeout(10_000) { reg.search("kuwo", "x", 1) }.books.isEmpty())
        assertTrue(withTimeout(10_000) { reg.audio("kuwo", "kuwo://album/1") }.audio == null)
    }

    private companion object {
        /** rank/v3/element 的一行专辑：字段名与 albumList 不同（id / cover / anchorName / tagStr） */
        fun rankAlbum(rankId: Int, k: Int): String =
            """{"id":${rankId * 100 + k},"albumTitle":"榜书${rankId}_${k}","cover":"storages/r${k}.jpeg",""" +
                """"anchorName":"主播${k}","trackCount":50,"playCount":${500_000L * k},"tagStr":"完结"}"""

        fun rank(rankId: Int, title: String, albums: Int): String {
            val list = (1..albums).joinToString(",") { k -> rankAlbum(rankId, k) }
            return """{"rankId":${rankId},"title":"${title}","subtitle":"副题${title}","albums":[${list}]}"""
        }

        val RANK_BODY: String = """{"ret":200,"data":{"rankList":[""" +
            rank(1, "精选榜", 10) + "," + rank(103, "飙升榜", 10) + "," + rank(2, "人气榜", 12) + "]}}"
    }
}
