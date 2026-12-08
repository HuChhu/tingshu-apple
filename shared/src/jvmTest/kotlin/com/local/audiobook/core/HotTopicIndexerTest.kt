package com.local.audiobook.core

import com.local.audiobook.core.Book
import com.local.audiobook.core.engine.HotQuery
import com.local.audiobook.core.engine.HotTopic
import com.local.audiobook.core.engine.HotTopicIndexer
import com.local.audiobook.core.engine.HotTopicPlanner
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Z1：热门题材预索引（题材展开 / 超限拆片 / 去重 / 取消） */
class HotTopicIndexerTest {

    private fun topic(id: Long, total: Long, name: String = "t" + id) = HotTopic(id, name, total)

    private fun book(id: Long) = Book(
        sourceId = "ximalaya",
        bookUrl = "https://www.ximalaya.com/album/" + id,
        title = "书" + id,
        author = "",
        coverUrl = "",
        intro = "",
        albumId = id,
    )

    @Test fun takesTopFiftyByTotalDescending() {
        val all = (1L..60L).map { topic(it, it * 10) }
        val top = HotTopicPlanner.topTopics(all)
        assertEquals(50, top.size)
        assertEquals(60L, top.first().id)
        assertEquals(11L, top.last().id)
    }

    @Test fun smallTopicDoesNotSplit() {
        val plan = HotTopicPlanner.plan(listOf(topic(1274L, 1500)))
        // 1500 本 / 100 = 15 页；<=2100 不拆片
        assertEquals(15, plan.size)
        assertTrue(plan.all { it.picks.size == 1 })
        assertEquals(11510L, plan[0].picks[0].groupId)
        assertEquals(1274L, plan[0].picks[0].valueId)
        assertEquals(1, plan[0].pageId)
    }

    @Test fun mediumTopicSplitsIntoFourShards() {
        val plan = HotTopicPlanner.plan(listOf(topic(8888L, 5000)))
        val shardSets = plan.map { q -> q.picks.map { it.groupId to it.valueId }.sortedBy { it.first } }.distinct()
        assertEquals(4, shardSets.size, "2100 < total <= 8400 拆 4 片（付费×完本）")
        // 每片 5000/4/100 = 12.5 → 13 页
        assertEquals(4 * 13, plan.size)
    }

    @Test fun bigTopicSplitsIntoTwelveShards() {
        val plan = HotTopicPlanner.plan(listOf(topic(9999L, 50_000)))
        val shardSets = plan.map { q -> q.picks.map { it.groupId to it.valueId }.sortedBy { it.first } }.distinct()
        assertEquals(12, shardSets.size, "total>8400 要拆 12 维（付费×完本×播讲形式）")
        // 每片都带题材组 11510:9999
        assertTrue(plan.all { q -> q.picks.any { it.groupId == 11510L && it.valueId == 9999L } })
        // 叶子 id 顺序：每片页数 = 50000/4/100 = 125 → 封顶 21
        assertEquals(12 * 21, plan.size)
    }

    @Test fun minorityTopicKeepsSinglePage() {
        val plan = HotTopicPlanner.plan(listOf(topic(1L, 40)))
        assertEquals(1, plan.size)
        assertEquals(1, plan[0].pageId)
    }

    @Test fun dedupeByAlbumId() {
        val merged = HotTopicPlanner.dedupe(listOf(book(1), book(2), book(1), book(3), book(2)))
        assertEquals(listOf(1L, 2L, 3L), merged.map { it.albumId })
        // albumId<=0 不参与去重（不能误杀）
        val zero = Book(sourceId = "x", bookUrl = "", title = "a", author = "", coverUrl = "", intro = "")
        assertEquals(2, HotTopicPlanner.dedupe(listOf(zero, zero)).size)
    }

    @Test fun buildRunsPlanAndDedupes() = runBlocking {
        var calls = 0
        val indexer = HotTopicIndexer { q: HotQuery ->
            calls++
            listOf(book(1), book(2))   // 每个请求都返回同样两本 → 去重后 2 本
        }
        val r = indexer.build(listOf(topic(1274L, 40)))
        assertEquals(1, r.queries)
        assertEquals(1, calls)
        assertEquals(2, r.fetched)
        assertEquals(2, r.books.size)
    }

    @Test fun cancellationStopsEarly() = runBlocking {
        var calls = 0
        val indexer = HotTopicIndexer { _: HotQuery -> calls++; listOf(book(1)) }
        val r = indexer.build(listOf(topic(5L, 10_000)), isCancelled = { true })
        assertEquals(0, calls)
        assertEquals(0, r.books.size)
        assertTrue(r.queries > 0)
    }

    @Test fun progressReportsMonotonic() = runBlocking {
        val seen = ArrayList<Int>()
        val indexer = HotTopicIndexer { _: HotQuery -> listOf(book(1)) }
        indexer.build(listOf(topic(7L, 100)), onProgress = { d, _ -> synchronized(seen) { seen.add(d) } })
        assertEquals(seen.sorted(), seen)
        assertTrue(seen.isNotEmpty())
    }
}
