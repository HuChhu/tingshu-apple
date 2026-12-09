package com.local.audiobook.core

import com.local.audiobook.core.engine.AggregateSearch
import com.local.audiobook.core.engine.CrossSourceDedup
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class CrossSourceDedupTest {

    private fun book(
        sourceId: String,
        albumId: Long,
        title: String = "在暴雪时分",
        author: String = "墨宝非宝",
    ) = Book(
        sourceId = sourceId,
        bookUrl = "https://example.test/$sourceId/album/$albumId",
        title = title,
        author = author,
        coverUrl = "",
        intro = "",
        albumId = albumId,
    )

    @Test
    fun exactTitleAndAuthorGroupAcrossSources() {
        val a = book("ximalaya", 77615573)
        val b = book("kuwo", 77615573)
        val groups = CrossSourceDedup.groupByWork(listOf(a, b))
        assertEquals(1, groups.size)
        assertEquals(2, groups[0].editions.size, "跨源同作品保留两个 editions，UI 不能隐藏版本")
        assertEquals("ximalaya", groups[0].primary.sourceId)
    }

    @Test
    fun blankAuthorNeverGroups() {
        val groups = CrossSourceDedup.groupByWork(
            listOf(
                book("ximalaya", 1, author = "--"),
                book("kuwo", 2, author = "  "),
            )
        )
        assertEquals(2, groups.size)
        assertTrue(groups.all { it.editions.size == 1 })
    }

    @Test
    fun differentAuthorNeverGroups() {
        val groups = CrossSourceDedup.groupByWork(
            listOf(book("ximalaya", 1, author = "作者A"), book("kuwo", 1, author = "作者B"))
        )
        assertEquals(2, groups.size)
    }

    @Test
    fun titlePromotionSuffixIsNormalized() {
        val groups = CrossSourceDedup.groupByWork(
            listOf(
                book("ximalaya", 1, title = "修罗武神|全站最热"),
                book("kuwo", 2, title = "修罗武神"),
            )
        )
        assertEquals(1, groups.size)
        assertEquals(2, groups[0].editions.size)
    }

    @Test
    fun aggregateExposesWorkGroupsWithoutHidingBooks() = runBlocking {
        val results = listOf(
            AggregateSearch.ChannelResult("a", listOf(book("ximalaya", 1)), 1),
            AggregateSearch.ChannelResult("b", listOf(book("kuwo", 1)), 1),
        )
        val merged = AggregateSearch.mergeDedup(results)
        assertEquals(2, merged.size, "平铺结果仍保留两个源，不做跨源删除")
        val groups = CrossSourceDedup.groupByWork(merged)
        assertEquals(1, groups.size)
        assertEquals(2, groups[0].editions.size)
    }

    @Test
    fun aggregateSearchPopulatesWorkGroups() = runBlocking {
        val agg = AggregateSearch.search(
            channels = listOf(
                AggregateSearch.Channel("a", 1) { _, _ -> SearchResult(listOf(book("ximalaya", 1)), 0, "a") },
                AggregateSearch.Channel("b", 2) { _, _ -> SearchResult(listOf(book("kuwo", 1)), 0, "b") },
            ),
            keyword = "在暴雪时分",
        )
        assertEquals(1, agg.workGroups.size)
        assertEquals(2, agg.workGroups[0].editions.size)
    }

    @Test
    fun sourceInfoCapabilitiesAreExplicit() {
        val byId = SourceRegistry(FakeFetcher()).list().associateBy { it.id }
        val x = byId.getValue("ximalaya")
        assertTrue(x.search && x.detail && x.audio && x.category && x.rank && x.download && x.login)
        val kuwo = byId.getValue("kuwo")
        assertTrue(kuwo.search && kuwo.detail && kuwo.audio && kuwo.download)
        assertFalse(kuwo.login)
        val template = byId.values.first { it.kind == "template" }
        assertTrue(template.search && template.detail && template.audio)
    }

    @Test
    fun workKeyRequiresBothTitleAndAuthor() {
        assertEquals(null, CrossSourceDedup.workKey("", "作者"))
        assertEquals(null, CrossSourceDedup.workKey("书名", ""))
        assertEquals("在暴雪时分|墨宝非宝", CrossSourceDedup.workKey("在暴雪时分", "墨宝非宝"))
    }
}
