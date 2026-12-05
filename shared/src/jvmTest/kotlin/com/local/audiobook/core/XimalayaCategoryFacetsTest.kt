package com.local.audiobook.core

import com.local.audiobook.core.engine.XimalayaCategoryFacetsParser
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.core.engine.XimalayaCategoryFacetsSource
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/** 2026-12-06 分类筛选维度：解析/映射/请求形状（样本来自真实接口响应） */
class XimalayaCategoryFacetsTest {

    private val sample = """
    {"data":{
      "finishedTypeKvs":[{"k":"全部","v":0},{"k":"完结","v":2},{"k":"连载","v":1}],
      "paidTypeKvs":[{"k":"全部","v":0},{"k":"免费","v":1},{"k":"付费","v":2}],
      "sortTypeKvs":[{"k":"综合排序","v":4},{"k":"播放最多","v":3},{"k":"最新发布","v":5},{"k":"口碑最高","v":6}],
      "specialTags":[[{"summary":"全部"},{"id":11563,"refId":2110787,"summary":"1-300集"}],
                     [{"summary":"全部"},{"id":11566,"refId":2560,"summary":"真人演绎"}]],
      "hotTags":[],"themeTags":[]
    }}
    """.trimIndent()

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject

    @Test fun parsesRealDimensionValues() {
        val f = XimalayaCategoryFacetsParser.parse(obj(sample), 3L)
        assertEquals(listOf("全部", "完结", "连载"), f.finishedOptions.map { it.label })
        assertEquals(listOf(0, 2, 1), f.finishedOptions.map { it.value })
        assertEquals(listOf("全部", "免费", "付费"), f.paidOptions.map { it.label })
        assertEquals(listOf("综合排序", "播放最多", "最新发布", "口碑最高"), f.sortOptions.map { it.label })
        assertEquals(listOf(4, 3, 5, 6), f.sortOptions.map { it.value })
        assertEquals(2, f.tagGroups.size)
        assertEquals("1-300集", f.tagGroups[0].options[1].label)
        assertEquals(2110787, f.tagGroups[0].options[1].value)
    }

    /** 官方 sortType → 列表接口真实认的 sort；6（口碑最高）没有接口 → null */
    @Test fun mapsOfficialSortTypeToRealSortParam() {
        assertEquals(1, XimalayaCategoryFacetsParser.sortParamFor(4))
        assertEquals(3, XimalayaCategoryFacetsParser.sortParamFor(3))
        assertEquals(2, XimalayaCategoryFacetsParser.sortParamFor(5))
        assertNull(XimalayaCategoryFacetsParser.sortParamFor(6))
        assertNull(XimalayaCategoryFacetsParser.sortParamFor(0))
    }

    @Test fun supportedSortsAreOnlyTheRealOnes() {
        val f = XimalayaCategoryFacetsParser.parse(obj(sample), 3L)
        assertEquals(listOf(1, 2, 3), f.supportedSorts)
    }

    @Test fun emptyOrBrokenResponseDoesNotInventOptions() {
        val f = XimalayaCategoryFacetsParser.parse(obj("""{"data":{}}"""), 9L)
        assertEquals(0, f.sortOptions.size)
        assertEquals(0, f.tagGroups.size)
        val g = XimalayaCategoryFacetsParser.parse(obj("""{"ret":400}"""), 9L)
        assertEquals(0, g.finishedOptions.size)
    }

    private class Fake(private val body: String?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url)
            return body?.let { FetchOutcome.Ok(200, it) } ?: FetchOutcome.Failed("HTTP", "400")
        }
    }

    @Test fun sourceHitsRealRoute() = runBlocking {
        val fk = Fake(sample)
        val src = XimalayaCategoryFacetsSource(fk, RequestThrottle(minIntervalMs = 0L, clock = { 0L }))
        val f = src.fetch(3L)
        assertNotNull(f)
        assertEquals(
            "https://m.ximalaya.com/mobile-category/v1/meta/searchParams?categoryId=3",
            fk.seen.single(),
        )
        assertNull(XimalayaCategoryFacetsSource(Fake(null), RequestThrottle(0L, { 0L })).fetch(3L))
    }
}
