package com.local.audiobook.core.engine

import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 喜马分类的**真实筛选维度**（2026-12-06，实测 `mobile-category/v1/meta/searchParams`）。
 *
 * ============ 为什么只做这些 ============
 * 官方 App 的分类页有 8 个维度（排序/完结/付费/播讲形式/男频女频/题材/集数/新品限免）。
 * 实测结论（本机匿名，逐条打真接口）：
 *  · `searchParams` 能拿到**全部维度的定义与取值**（下面这些 kv 都是真的）；
 *  · 但**没有任何匿名列表接口能按这些值返回结果**：
 *      - `revision/category/v2/albums` 只认 sort=1/2/3；sortType=3/4/5/6 被忽略；
 *        metadataValues（各种格式：5162 / 10787:5162 / [5162] / 11566:true …）一律 total=0；
 *      - `mobile-category/v1/search` 是 POST 且只回卡片配置；
 *      - `mobile-category/v1/category/page/queryCategoryPageData` 只回布局（0 个 albumId）；
 *      - mobile discovery 的 v2 和 v3 category 系列端点匿名一律 400（要设备参数/签名）。
 * 所以本文件**只做「把真实维度交给 UI」**这一件事：UI 可以据此渲染筛选条，
 * 但只有 [supportedSorts]（1/2/3）能真正改变列表；其它维度在拿到列表接口前
 * 只能标成「接口未打通」，**不许用本地过滤冒充服务端筛选**。
 */
data class XmFacetOption(val label: String, val value: Int)

data class XmFacetGroup(val key: String, val title: String, val options: List<XmFacetOption>)

data class XimalayaCategoryFacets(
    val categoryId: Long,
    /** 官方给的排序项（label 原样来自接口，例如 综合排序/播放最多/最新发布/口碑最高） */
    val sortOptions: List<XmFacetOption>,
    val finishedOptions: List<XmFacetOption>,
    val paidOptions: List<XmFacetOption>,
    /** 集数区间 / 播讲形式（真人演绎·智能朗读）等分组 */
    val tagGroups: List<XmFacetGroup>,
    /**
     * **真正能打通列表接口**的 sort 值（revision/category/v2/albums 认的 1/2/3）。
     * 官方 sortType 里 5=最新发布、6=口碑最高 目前没有匿名列表接口 —— 不在这个列表里。
     */
    val supportedSorts: List<Int> = listOf(1, 2, 3),
)

object XimalayaCategoryFacetsParser {

    /** sortTypeKvs 的官方值 → 列表接口真实认的 sort；null = 没有可用接口 */
    fun sortParamFor(sortTypeValue: Int): Int? = when (sortTypeValue) {
        4 -> 1   // 综合排序
        3 -> 3   // 播放最多
        5 -> 2   // 最新发布（列表接口的 sort=2 就是按时间倒序，实测可用）
        else -> null   // 6 口碑最高：无匿名接口
    }

    fun parse(json: JsonObject, categoryId: Long): XimalayaCategoryFacets {
        val data = json["data"] as? JsonObject ?: return empty(categoryId)
        val sort = kvs(data["sortTypeKvs"])
        val finished = kvs(data["finishedTypeKvs"])
        val paid = kvs(data["paidTypeKvs"])
        val groups = ArrayList<XmFacetGroup>()
        // specialTags: 数组的数组，每组第一项是「全部」
        (data["specialTags"] as? JsonArray)?.forEachIndexed { i, el ->
            val arr = el as? JsonArray ?: return@forEachIndexed
            val opts = ArrayList<XmFacetOption>()
            for (o in arr) {
                val obj = o as? JsonObject ?: continue
                val label = (obj["summary"] as? JsonPrimitive)?.content?.trim().orEmpty()
                if (label.isEmpty()) continue
                val refId = (obj["refId"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull() ?: 0
                opts.add(XmFacetOption(label, refId))
            }
            if (opts.isNotEmpty()) groups.add(XmFacetGroup("special-" + i, "筛选" + (i + 1), opts))
        }
        return XimalayaCategoryFacets(
            categoryId = categoryId,
            sortOptions = sort,
            finishedOptions = finished,
            paidOptions = paid,
            tagGroups = groups,
        )
    }

    private fun empty(categoryId: Long) = XimalayaCategoryFacets(categoryId, emptyList(), emptyList(), emptyList(), emptyList())

    private fun kvs(el: kotlinx.serialization.json.JsonElement?): List<XmFacetOption> {
        val arr = el as? JsonArray ?: return emptyList()
        return arr.mapNotNull { o ->
            val obj = o as? JsonObject ?: return@mapNotNull null
            val k = (obj["k"] as? JsonPrimitive)?.content?.trim().orEmpty()
            val v = (obj["v"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull() ?: return@mapNotNull null
            if (k.isEmpty()) null else XmFacetOption(k, v)
        }
    }
}

/**
 * 拉取某分类的真实筛选维度。失败返回 null（UI 只显示排序，且只用 1/2/3）。
 * 只读、匿名、无需登录。
 */
class XimalayaCategoryFacetsSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    suspend fun fetch(categoryId: Long): XimalayaCategoryFacets? {
        if (categoryId <= 0L) return null
        val resp = throttle.run {
            fetcher.get(
                OpenRoutes.categorySearchParams(categoryId),
                mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Accept" to "application/json"),
            )
        }
        if (resp !is FetchOutcome.Ok) {
            println("FACETS category=" + categoryId + " failed=" + ((resp as? FetchOutcome.Failed)?.kind ?: "?"))
            return null
        }
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull() ?: return null
        val facets = XimalayaCategoryFacetsParser.parse(json, categoryId)
        println(
            "FACETS category=" + categoryId +
                " sort=" + facets.sortOptions.joinToString(",") { it.label + ":" + it.value } +
                " finished=" + facets.finishedOptions.size +
                " paid=" + facets.paidOptions.size +
                " groups=" + facets.tagGroups.size +
                " supportedSorts=" + facets.supportedSorts.joinToString(","),
        )
        return facets
    }
}
