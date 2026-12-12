package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * T1：喜马 v2 分类筛选 / 榜单 / 筛选字典 / 搜索 / 单本补全（2026-12-07 按封口规格实现）。
 *
 * ============ 硬规则（写死在代码里，不靠调用方自觉） ============
 * · v2 与榜单接口的 `device` + `version` 是**必需参数**，缺任一 HTTP 400；version 传空串会拿到
 *   totalCount=1000 的兜底列表 —— 所以常量写死，[OpenRoutes.v2CategoryAlbums] 不接受覆盖。
 * · `metadatas` 是**多组 AND**、逗号拼接；**同组多值会 400**，本地直接拒绝（不发请求）。
 *   任意组值为负 = 该组省略；全部省略 = 不带 metadatas = 全部。
 * · 排序只有 `calcDimension=hot`（综合）/ `classic`（播放最多）；`sortType` 这个接口忽略。
 * · 分页：v2/榜单 pageSize ≤ 100、pageId ≤ 100，超限**本地拦截返回空**，不发请求。
 *
 * ============ 覆盖口径（来自实测，用于 UI 提示，不是猜的） ============
 * · 付费 84,234 + 免费 723,280 = 807,514 = 全量 → **「是否付费」是唯一全覆盖维度**。
 * · 完本仅 229,767（28%）；播讲形式 51,614（6%）；小说分类 141,433。
 *   也就是说除付费外，其余筛选都会把可听范围缩到很小 —— UI 要如实显示数量。
 */
data class XmAlbumPageV2(
    val books: List<Book>,
    val badges: List<XmAlbumBadge>,
    val totalCount: Long,
    val pageId: Int,
    val pageSize: Int,
    /** 服务端说有下一页（search 的 data.hasMore）；v2/榜单用 totalCount 推算 */
    val hasMore: Boolean = false,
    /**
     * 请求失败（网络/非 200/非 JSON）。
     * **失败绝不能伪装成 total=0 的空页** —— UI 会把它当「就这些了」，用户永远看不到重试入口。
     */
    val failed: Boolean = false,
)

/** 角标/付费语义（字段缺失就留空，绝不脑补） */
data class XmAlbumBadge(
    val albumId: Long,
    /** albumSubscript.albumSubscriptValue：2=VIP / 4=付费 / 0=无角标 */
    val subscriptValue: Int = 0,
    /** albumSubscript.url（角标图片，fdfs/xmcdn） */
    val subscriptUrl: String = "",
    /** vipFreeType：1=VIP免费 / 0=非VIP */
    val vipFreeType: Int = 0,
    /** priceTypeEnum：1=按集付费 / 2=整本付费 / 0=免费 */
    val priceType: Int = 0,
    /** serialState：2=完结 / 1=连载 / 0=未知 */
    val serialState: Int = 0,
    /** 0–10 评分；缺失 = -1（不显示） */
    val score: Double = -1.0,
)

/** 一组筛选选择：groupId + valueId */
data class XmFilterPick(val groupId: Long, val valueId: Long)

/** 筛选字典：分组 + 组内取值（18 个分类各不相同，必须按 categoryId 动态取） */
data class XmFilterValue(val id: Long, val name: String)

/**
 * 两级结构（2026-12-07 FC）：官方「小说分类」不是一层 chip，而是**多行**：
 *   男频｜情节｜恋爱｜角色｜风格｜背景（每行右侧横向可选）。
 * 所以这类组用 [XmFilterGroup.subGroups] 表达行，行内 [XmFilterValue] 是 chip；
 * 其它单层组（播讲形式/付费/完本/新品/限免…）继续用 [XmFilterGroup.values]。
 */
data class XmFilterSubGroup(val id: Long, val name: String, val values: List<XmFilterValue>)

data class XmFilterGroup(
    val id: Long,
    val name: String,
    val values: List<XmFilterValue>,
    val subGroups: List<XmFilterSubGroup> = emptyList(),
)

/** 榜单目录项（第一步结果） */
data class XmRankTab(
    val rankingListId: Long,
    val displayName: String,
    val rankingRule: String,
    val contentType: String,
    val rankClusterId: Long,
)

object XmMetadatas {
    /**
     * 每组一个值 → 返回 `["132:2560","11050:4363"]`（**重复参数**最稳，实测 AND 生效；
     * 逗号跨组也可用，但重复参数不容易和「同组多值」混淆）。
     *
     * 返回 null = **同组出现两个值**（服务端 HTTP 400），调用方必须拒绝且不发请求。
     * 返回空列表 = 没有有效选择（任意组值 <0 视为省略；全省略 = 不带 metadatas = 全部）。
     */
    fun entries(picks: List<XmFilterPick>): List<String>? {
        // 【L1 修复】valueId > 0：0 不是有效值（之前 >=0 会发出 "132:0" 这种脏请求）
        val kept = picks.filter { it.groupId > 0L && it.valueId > 0L }
        if (kept.isEmpty()) return emptyList()
        if (kept.groupBy { it.groupId }.values.any { it.size > 1 }) return null
        return kept.map { it.groupId.toString() + ":" + it.valueId.toString() }
    }

    /** 兼容旧调用：逗号形式（多组 AND） */
    fun encode(picks: List<XmFilterPick>): String? = entries(picks)?.joinToString(",")
}

/** v2 专辑对象解析（分类与榜单两处字段一致，共用这一个） */
object XmAlbumMapper {

    fun page(json: JsonObject, fallbackPageId: Int, pageSize: Int): XmAlbumPageV2 {
        // 【实测】v2 把 list/totalCount/pageId/maxPageId 放在**根级**（没有 data 包一层）；
        // search 放在 data.body[]，榜单在 data.albums[] —— 两种都收
        val data = (json["data"] as? JsonObject) ?: json
        // search 接口的专辑卡片在 data.body[]（v2/榜单在 data.albums[] / 根级 list[]）
        val arr = (data["albums"] as? JsonArray) ?: (data["list"] as? JsonArray)
            ?: (data["body"] as? JsonArray) ?: JsonArray(emptyList())
        val books = ArrayList<Book>(arr.size)
        val badges = ArrayList<XmAlbumBadge>(arr.size)
        for (el in arr) {
            val o = el as? JsonObject ?: continue
            val b = toBook(o) ?: continue
            books.add(b)
            badges.add(toBadge(o))
        }
        // 【实测】search 的总数在 data.header.extraInfo.totalCount（807740），不在 data.totalCount；
        // 另有 data.hasMore 表示还有下一页。v2 在根级 totalCount。
        val header = data["header"] as? JsonObject
        val extra = header?.get("extraInfo") as? JsonObject
        val total = (data["totalCount"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull()
            ?: (extra?.get("totalCount") as? JsonPrimitive)?.content?.trim()?.toLongOrNull()
            ?: (data["total"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull()
            ?: books.size.toLong()
        val hasMore = (data["hasMore"] as? JsonPrimitive)?.content?.trim()?.lowercase() == "true"
        val maxPageId = (data["maxPageId"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull() ?: 0
        val pageId = (data["pageId"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull() ?: fallbackPageId
        val more = hasMore || (maxPageId > 0 && pageId < maxPageId) ||
            (total > 0 && pageId * pageSize < total)
        return XmAlbumPageV2(books, badges, total, pageId, pageSize, more)
    }

    fun emptyPage(pageId: Int, pageSize: Int, failed: Boolean = false) =
        XmAlbumPageV2(emptyList(), emptyList(), 0L, pageId, pageSize, hasMore = false, failed = failed)

    fun toBook(o: JsonObject): Book? {
        // 【实测坑】search 的 body[] 里 id 是卡片 id，专辑 id 在 refId（用 id 打 album/info 会 ret=76）
        val id = num(o, "albumId", "refId", "id")?.toLong() ?: return null
        val title = str(o, "title", "albumTitle").ifBlank { return null }
        val serial = (num(o, "serialState")?.toInt()) ?: 0
        val isPaid = boolOf(o, "isPaid")
        val priceType = (num(o, "priceTypeEnum")?.toInt()) ?: 0
        val subscript = subscriptOf(o).first
        return Book(
            sourceId = "ximalaya",
            bookUrl = "https://www.ximalaya.com/album/" + id,
            title = title,
            author = str(o, "nickname", "albumUserNickName"),
            coverUrl = cover(o),
            intro = str(o, "intro").take(200),
            albumId = id,
            trackCount = num(o, "tracks", "albumTrackCount")?.toLong() ?: 0L,
            // album/info 是扁平对象且播放量叫 playTimes；v2/榜单叫 playsCounts
            playCount = num(o, "playsCounts", "playTimes", "albumPlayCount")?.toLong() ?: 0L,
            // serialState 2=完结 / 1=连载 / 0=未知；老字段 isFinished 也认
            isFinished = when {
                serial == 2 -> true
                serial == 1 -> false
                else -> boolOrNull(o, "isFinished")
            },
            narrator = str(o, "nickname"),
            categories = str(o, "tags"),
            latestChapter = str(o, "trackTitle"),
            // 付费语义：isPaid → vip；角标/价格 → paid；priceTypeEnum=0 → free；都没有 → 空（未知）
            paymentType = when {
                isPaid == true -> "vip"
                subscript == 2 -> "vip"
                subscript == 4 -> "paid"
                priceType in 1..2 -> "paid"
                priceType == 0 && has(o, "priceTypeEnum") -> "free"
                else -> ""
            },
        )
    }

    /**
     * albumSubscript 实测是**字符串里再套一段 JSON**：
     * `{"albumSubscriptValue":2,"trackingId":"2","url":"http://imagev2.xmcdn.com/...png"}`
     * 所以先反序列化再取 albumSubscriptValue；兼容裸数字（老样本）。
     */
    fun subscriptOf(o: JsonObject): Pair<Int, String> {
        val el: JsonElement = o["albumSubscript"] ?: return 0 to ""
        if (el is kotlinx.serialization.json.JsonNull) return 0 to ""
        val asObj = el as? JsonObject
        if (asObj != null) {
            return ((num(asObj, "albumSubscriptValue")?.toInt() ?: 0)) to str(asObj, "url")
        }
        val raw = (el as? JsonPrimitive)?.content?.trim().orEmpty()
        if (raw.startsWith("{")) {
            val inner = runCatching { Json.parseToJsonElement(raw) as? JsonObject }.getOrNull()
            if (inner != null) {
                return ((num(inner, "albumSubscriptValue")?.toInt() ?: 0)) to str(inner, "url")
            }
        }
        return (raw.toIntOrNull() ?: 0) to ""
    }

    fun toBadge(o: JsonObject): XmAlbumBadge {
        val id = num(o, "albumId", "refId", "id")?.toLong() ?: 0L
        val (sub, subUrl) = subscriptOf(o)
        return XmAlbumBadge(
            albumId = id,
            subscriptValue = sub,
            subscriptUrl = subUrl,
            vipFreeType = (num(o, "vipFreeType")?.toInt()) ?: 0,
            priceType = (num(o, "priceTypeEnum")?.toInt()) ?: 0,
            serialState = (num(o, "serialState")?.toInt()) ?: 0,
            score = (num(o, "score") ?: -1.0).takeIf { it in 0.0..10.0 } ?: -1.0,
        )
    }

    private fun cover(o: JsonObject): String {
        val raw = str(o, "coverLarge", "coverMiddle", "coverSmall", "albumCoverUrl290", "cover")
        return when {
            raw.isEmpty() -> ""
            raw.startsWith("//") -> "https:" + raw
            else -> raw
        }
    }

    fun str(o: JsonObject, vararg keys: String): String {
        for (k in keys) {
            val v = o[k] ?: continue
            if (v is kotlinx.serialization.json.JsonNull) continue
            val c = (v as? JsonPrimitive)?.content ?: continue
            if (c.isNotBlank()) return c.trim()
        }
        return ""
    }

    fun num(o: JsonObject, vararg keys: String): Double? {
        for (k in keys) {
            val v = o[k] as? JsonPrimitive ?: continue
            if (v is kotlinx.serialization.json.JsonNull) continue
            v.content.trim().toDoubleOrNull()?.let { return it }
        }
        return null
    }

    fun has(o: JsonObject, k: String): Boolean = o[k] != null && o[k] !is kotlinx.serialization.json.JsonNull

    /** isPaid 可能是 JSON bool、字符串 "true"、数字 1 —— 三种都认 */
    fun boolOf(o: JsonObject, vararg keys: String): Boolean? {
        for (k in keys) {
            val v = o[k] ?: continue
            if (v is kotlinx.serialization.json.JsonNull) continue
            val c = (v as? JsonPrimitive)?.content?.trim()?.lowercase() ?: continue
            if (c == "true" || c == "1") return true
            if (c == "false" || c == "0") return false
        }
        return null
    }

    private fun boolOrNull(o: JsonObject, vararg keys: String): Boolean? = boolOf(o, *keys)
}

/** v2 分类筛选列表。所有越界/非法组合**本地拒绝**（返回空页，不发请求）。 */
class XimalayaV2CategorySource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    companion object {
        const val MAX_PAGE_SIZE = 100
        const val MAX_PAGE_ID = 100

        fun dimension(raw: String): String = if (raw == "classic") "classic" else "hot"
    }

    suspend fun albums(
        categoryId: Long,
        calcDimension: String = "hot",
        pageId: Int = 1,
        pageSize: Int = 20,
        picks: List<XmFilterPick> = emptyList(),
    ): XmAlbumPageV2 {
        if (categoryId <= 0L) return XmAlbumMapper.emptyPage(pageId, pageSize)
        if (pageId > MAX_PAGE_ID || pageSize > MAX_PAGE_SIZE || pageId < 1 || pageSize < 1) {
            // 超限本地拦截：不发请求，也不标 failed（这是调用方的参数问题，不是网络失败）
            return XmAlbumMapper.emptyPage(pageId, pageSize)
        }
        val metadatas = XmMetadatas.entries(picks)
        if (metadatas == null) {
            // 同组多值服务端 400：本地拒绝，不发请求
            return XmAlbumMapper.emptyPage(pageId, pageSize)
        }
        val url = OpenRoutes.v2CategoryAlbums(categoryId, dimension(calcDimension), pageId, pageSize, metadatas)
        val resp = throttle.runBulk { fetcher.get(url, mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Accept" to "application/json")) }
        if (resp !is FetchOutcome.Ok) {
            return XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)
        }
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull()
            ?: return XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)
        return XmAlbumMapper.page(json, pageId, pageSize)
    }
}

/** 榜单：第一步取目录，第二步取专辑（字段与 v2 一致） */
class XimalayaRankSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    suspend fun tabs(categoryId: Long): List<XmRankTab> {
        if (categoryId <= 0L) return emptyList()
        val resp = throttle.runBulk {
            fetcher.get(OpenRoutes.rankGroupCategories(categoryId), mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA))
        }
        if (resp !is FetchOutcome.Ok) return emptyList()
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull() ?: return emptyList()
        return parseTabs(json, categoryId)
    }

    /**
     * 【B1 修复】真实响应是**根级** `{msg, ret, list:[{categoryId, name, rankingList:[...]}]}`，
     * 不是 data.rankingLists。list 有 28 项，**每一项是一个分类**：
     *   list[0].categoryId=0 → 163/62/123 属于别的分类；categoryId=3 才是 432 热播 / 488 畅销 / 534 口碑。
     * 所以必须**按请求的 categoryId 精确定位**再读它的 rankingList；找不到就返回空，
     * **绝不 fallback 到 list[0]**（那会把别的分类的榜当成当前分类）。
     */
    fun parseTabs(json: JsonObject, categoryId: Long): List<XmRankTab> {
        val lists = (json["list"] as? JsonArray)
            ?: ((json["data"] as? JsonObject)?.get("rankingLists") as? JsonArray)
            ?: JsonArray(emptyList())
        val out = ArrayList<XmRankTab>()
        for (el in lists) {
            val o = el as? JsonObject ?: continue
            // 【B1】list 有 28 项、每项一个分类（list[0] 的 categoryId=0 → 163/62/123 是**别的分类**的榜）。
            // 必须按请求的 categoryId 精确定位；找不到就返回空，**绝不 fallback 到 list[0]**。
            val cid = (o["categoryId"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull()
            if (cid != null && cid != categoryId) continue
            // 兼容两种：list[i] 自己就是榜（有 rankingListId），或 list[i].rankingList[] 才是榜
            val inner = o["rankingList"] as? JsonArray
            val candidates: List<JsonObject> = if (inner != null) {
                inner.mapNotNull { it as? JsonObject }
            } else {
                listOf(o)
            }
            for (c in candidates) {
                val id = XmAlbumMapper.num(c, "rankingListId", "id")?.toLong() ?: continue
                val name = XmAlbumMapper.str(c, "displayName", "name", "title")
                if (name.isBlank()) continue
                out.add(
                    XmRankTab(
                        rankingListId = id,
                        displayName = name,
                        rankingRule = XmAlbumMapper.str(c, "rankingRule", "rule"),
                        contentType = XmAlbumMapper.str(c, "contentType"),
                        rankClusterId = XmAlbumMapper.num(c, "rankClusterId")?.toLong() ?: 0L,
                    ),
                )
            }
        }
        return out
    }

    suspend fun albums(rankingListId: Long, pageId: Int = 1, pageSize: Int = 20): XmAlbumPageV2 {
        if (rankingListId <= 0L) return XmAlbumMapper.emptyPage(pageId, pageSize)
        if (pageId > XimalayaV2CategorySource.MAX_PAGE_ID || pageSize > XimalayaV2CategorySource.MAX_PAGE_SIZE ||
            pageId < 1 || pageSize < 1
        ) {
            return XmAlbumMapper.emptyPage(pageId, pageSize)
        }
        val resp = throttle.runBulk {
            fetcher.get(
                OpenRoutes.rankAlbums(rankingListId, pageId, pageSize),
                mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA),
            )
        }
        if (resp !is FetchOutcome.Ok) return XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull()
            ?: return XmAlbumMapper.emptyPage(pageId, pageSize, failed = true)
        return XmAlbumMapper.page(json, pageId, pageSize)
    }
}

/** 筛选字典：18 个分类各不相同，必须按 categoryId 动态取（cat3 六组见规格注释） */
class XimalayaFilterDictionarySource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    suspend fun fetch(categoryId: Long): List<XmFilterGroup> {
        if (categoryId <= 0L) return emptyList()
        val resp = throttle.runBulk {
            fetcher.get(OpenRoutes.filterDictionary(categoryId), mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA))
        }
        if (resp !is FetchOutcome.Ok) return emptyList()
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull() ?: return emptyList()
        val groups = parse(json, categoryId)
        return groups
    }

    fun parse(json: JsonObject, categoryId: Long): List<XmFilterGroup> {
        // 实测：这个接口把树放在**根级 metadatas**（不是 data 下）；data 里偶尔也有，两种都收
        val rootArr = (json["metadatas"] as? JsonArray)
            ?: (json["data"] as? JsonArray)
        val data = json["data"]
        val arr: JsonArray = when {
            rootArr != null -> rootArr
            data is JsonObject -> (data["metadata"] as? JsonArray)
                ?: (data["metadatas"] as? JsonArray)
                ?: (data["groups"] as? JsonArray)
                ?: (data["list"] as? JsonArray)
                ?: JsonArray(emptyList())
            else -> JsonArray(emptyList())
        }
        val out = ArrayList<XmFilterGroup>(arr.size)
        for (el in arr) {
            val o = el as? JsonObject ?: continue
            val id = XmAlbumMapper.num(o, "id", "metadataId", "groupId")?.toLong() ?: continue
            // 【H3 修复】布尔组是 {displayName:"付费", name:"true"} —— 必须**先 displayName**，
            // 否则 chip 上会显示 true/false
            val name = XmAlbumMapper.str(o, "displayName", "name", "title")
            val sub: JsonArray = (o["metadataValues"] as? JsonArray)
                ?: (o["values"] as? JsonArray)
                ?: (o["children"] as? JsonArray)
                ?: JsonArray(emptyList())
            // 【FC 2026-12-07】两级结构（官方就是多行）：组下有「多子节点」的容器 → 展开成子分组（行）；
            // 只有单子节点的同名包装（外语分类那种）→ 继续按叶子拍平（保持单层，行为不变）。
            val values = ArrayList<XmFilterValue>()
            val subs = ArrayList<XmFilterSubGroup>()
            for (v in sub) {
                val vo = v as? JsonObject ?: continue
                val vName = XmAlbumMapper.str(vo, "displayName", "name", "summary", "title")
                val vId = XmAlbumMapper.num(vo, "id", "valueId", "refId")?.toLong() ?: continue
                val kids = childrenOf(vo)
                // 【V8】子节点**全是属性层**（表演者/表演机构/表演类型/题材/曲种/情节/恋爱/角色/风格/背景）
                // 说明这个值自己就是「题材」（相声/评书），不能下钻成行 —— 否则 cat12 会冒出
                // 两行「表演者」，真题材一个都不显示。
                val kidNames = kids.map { XmAlbumMapper.str(it, "displayName", "name", "summary", "title") }
                val allAttributeKids = kidNames.isNotEmpty() && kidNames.all { it in ATTRIBUTE_LAYER_NAMES }
                if (kids.size > 1 && !allAttributeKids) {
                    // 多行组：每个子节点是一行（男频/情节/恋爱/角色/风格/背景）
                    for (k in kids) {
                        val kName = XmAlbumMapper.str(k, "displayName", "name", "summary", "title")
                        val kId = XmAlbumMapper.num(k, "id", "valueId", "refId")?.toLong() ?: continue
                        val opts = optionsOf(k)
                        if (kName.isNotBlank() && opts.isNotEmpty()) subs.add(XmFilterSubGroup(kId, kName, opts))
                    }
                } else {
                    // 单层（含同名包装）→ 沿用原来的拍平
                    for (leaf in topicOf(vo)) {
                        if (values.none { it.id == leaf.id }) values.add(leaf)
                    }
                }
            }
            if (subs.isNotEmpty() || values.isNotEmpty()) {
                out.add(XmFilterGroup(id, name.ifBlank { "分类" + id }, values, subs))
            }
        }
        return out
    }

    /** 见上：把组下的容器值拍平成题材（去重：先按 id，再按名字，避免 男频玄幻/女频玄幻 重复出 chip） */
    fun flattenTopics(sub: JsonArray): List<XmFilterValue> {
        val byId = LinkedHashMap<Long, XmFilterValue>()
        for (v in sub) {
            val vo = v as? JsonObject ?: continue
            for (leaf in topicOf(vo)) {
                // 【M1 修复】只按 id 去重。按名字去重会把女频的「情节/恋爱」等同名叶子吃掉，
                // 而 11505 与 11511 本来就是两组不同的 id。
                if (byId.containsKey(leaf.id)) continue
                byId[leaf.id] = leaf
                if (byId.size >= 80) return byId.values.toList()
            }
        }
        return byId.values.toList()
    }

    // 【2026-12-07 F8】这里**故意没有** id 黑名单。
    // 容器（情节/恋爱/角色/风格/背景，以及相声的 表演者/表演机构/表演类型/题材/曲种）
    // 之所以不会进 chip，是因为它们的**名字与父节点不同 → 不会触发同名包装下钻**，规则天然挡住了。
    // 曾用 ATTRIBUTE_CONTAINER_IDS(11505–11509,11511–11515) 兜底，实测是 **no-op**（去掉后 34 组
    // options 逐组数量完全一致），而且 id 是各分类独立命名空间 —— cat12 相声→表演者→「刘宝瑞」
    // 正好是 11513，一个真实人名落在黑名单区间，随时会被静默吞掉，故整段移除。

    /**
     * 属性层名字（V8 实测：cat12 相声/评书的子节点就是这几类）。
     * 某值的子节点**全**落在这个集合里 → 它本身是题材，不下钻成行。
     */
    private val ATTRIBUTE_LAYER_NAMES = setOf(
        "表演者", "表演机构", "表演类型", "题材", "曲种",
        "情节", "恋爱", "角色", "风格", "背景",
    )

    private fun childrenOf(o: JsonObject): List<JsonObject> {
        // 实测：组级用 metadataValues，嵌套层用 **metadatas**（同一个字面量的两种拼法都要认）
        val arr = (o["metadataValues"] as? JsonArray) ?: (o["metadatas"] as? JsonArray)
            ?: (o["values"] as? JsonArray) ?: (o["children"] as? JsonArray)
            ?: (o["subElements"] as? JsonArray) ?: return emptyList()
        return arr.mapNotNull { it as? JsonObject }
    }

    /**
     * 真实树（cat3 实测）：
     *   11510 小说分类 → 男频(5162){男频(11486){玄幻 1274, 奇幻, 武侠, 仙侠, 科幻, 军事…}, 情节(11505){穿越…}, …}
     *                  → 女频(5163){女频(11487){现代言情…}, 情节, 恋爱…}
     * 所以规则是：
     *   · 子节点与父同名 → 是**包装层**，继续下钻（男频 → 男频 → 玄幻）
     *   · 子节点自己带同名子节点（5162 男频 带 11486 男频）→ 同样当作包装层下钻
     *   · 其余子节点就是「题材」（玄幻/情节/恋爱…），**不再往东方玄幻那一层递归**
     */
    /** 一个「行」里的 chips：同名包装先下钻一层，再取子节点（不再往下） */
    private fun optionsOf(node: JsonObject): List<XmFilterValue> {
        val name = XmAlbumMapper.str(node, "displayName", "name", "summary", "title")
        val kids = childrenOf(node)
        if (kids.isEmpty()) {
            val id = XmAlbumMapper.num(node, "id", "valueId", "refId")?.toLong() ?: return emptyList()
            return if (name.isNotBlank()) listOf(XmFilterValue(id, name)) else emptyList()
        }
        val wrapper = kids.firstOrNull {
            XmAlbumMapper.str(it, "displayName", "name", "summary", "title") == name
        }
        val src = if (wrapper != null) childrenOf(wrapper) else kids
        return src.mapNotNull { k ->
            val id = XmAlbumMapper.num(k, "id", "valueId", "refId")?.toLong() ?: return@mapNotNull null
            val n = XmAlbumMapper.str(k, "displayName", "name", "summary", "title")
            if (n.isBlank()) null else XmFilterValue(id, n)
        }
    }

    private fun topicOf(node: JsonObject): List<XmFilterValue> {
        val name = XmAlbumMapper.str(node, "displayName", "name", "summary", "title")
        // 「同名包装」→ **只下钻一层**，把它下面的子层当题材（男频 5162 → 男频 11486 → 玄幻/奇幻/…）
        // 不再继续递归：再往下就是「东方玄幻 / 异世大陆」这种细分，chip 会爆掉
        val wrapper = childrenOf(node).firstOrNull {
            XmAlbumMapper.str(it, "displayName", "name", "summary", "title") == name
        }
        if (wrapper != null) {
            val kids = childrenOf(wrapper)
            if (kids.isNotEmpty()) {
                // 真实树比想象的深一层：玄幻(1274) 下面还挂着一个**同名包装** 玄幻(11488)，
                // 其子层才是 东方玄幻/异世大陆…。
                //   · 孩子是「同名包装」→ **用自身 id 当题材收下**（1274:玄幻），不丢弃、也不继续下钻
                //   · 孩子是「属性容器」（情节 11505 / 恋爱 / 角色 / 风格 / 背景，子层名字都不同）
                //     → 丢弃（它们不是题材，混进 chip 会误导二级下钻）
                return kids.mapNotNull { k ->
                    val n = XmAlbumMapper.str(k, "displayName", "name", "summary", "title")
                    if (n.isBlank()) return@mapNotNull null
                    val id = XmAlbumMapper.num(k, "id", "valueId", "refId")?.toLong() ?: return@mapNotNull null
                    XmFilterValue(id, n)
                }
            }
        }
        val id = XmAlbumMapper.num(node, "id", "valueId", "refId")?.toLong() ?: return emptyList()
        return if (name.isNotBlank()) listOf(XmFilterValue(id, name)) else emptyList()
    }
}

/**
 * 分类页搜索（POST JSON）。
 *
 * 【与 v2 分类的差异，必须写清避免 UI 误用】
 * · `metadatas` 在这个接口**被忽略**；`tags` 多值是 **OR**（v2 的 metadatas 是 AND）。
 * · 响应**没有 maxPageId**，分页深度靠本地公式：min(100, floor(2000/pageSize) + 1)。
 * · sortType：4 综合 / 3 播放最多 / 5 最新发布 / 6 口碑最高 / **2 最近更新** / 0,1,7–40 默认热门。
 */
/**
 * 平台注入的 JSON POST（搜索接口要 `application/json` 的 body）。
 *
 * 【为什么不复用 JsonFetcher.post】那个签名是表单（form: Map），把 JSON 塞进表单字段会被
 * 服务器当表单解析。这里单独开一个最小接口，平台用 Ktor 的 `setBody(json)` 实现即可；
 * JVM/iOS 各一行适配，测试用假实现。
 */
fun interface XimalayaJsonPoster {
    suspend fun postJson(url: String, headers: Map<String, String>, jsonBody: String): FetchOutcome
}

class XimalayaSearchSource(
    private val poster: XimalayaJsonPoster,
    private val throttle: RequestThrottle,
) {
    companion object {
        const val MAX_PAGE_SIZE = 200
        const val MAX_PAGE_ID = 100
        /** 总深约 2000 条 */
        const val MAX_TOTAL = 2000

        fun normalizedSortType(v: Int): Int = if (v in 0..40) v else 0

        fun maxPageId(pageSize: Int): Int {
            val size = pageSize.coerceIn(1, MAX_PAGE_SIZE)
            return minOf(MAX_PAGE_ID, MAX_TOTAL / size + 1)
        }
    }

    suspend fun search(
        categoryId: Long,
        sortType: Int = 4,
        paidType: Int = 0,
        finishedType: Int = 0,
        tags: List<Long> = emptyList(),
        pageId: Int = 1,
        pageSize: Int = 20,
    ): XmAlbumPageV2 {
        if (categoryId <= 0L) return XmAlbumMapper.emptyPage(pageId, pageSize)
        val size = pageSize.coerceIn(1, MAX_PAGE_SIZE)
        val maxPage = maxPageId(size)
        if (pageId < 1 || pageId > maxPage) {
            return XmAlbumMapper.emptyPage(pageId, size)
        }
        val tagJson = tags.joinToString(",") { it.toString() }
        val body = "{\"categoryId\":" + categoryId +
            ",\"sortType\":" + normalizedSortType(sortType) +
            ",\"paidType\":" + paidType +
            ",\"finishedType\":" + finishedType +
            ",\"tags\":[" + tagJson + "]" +
            ",\"pageId\":" + pageId +
            ",\"pageSize\":" + size + "}"
        val resp = throttle.runBulk {
            poster.postJson(
                OpenRoutes.SEARCH_V1,
                mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Content-Type" to "application/json"),
                body,
            )
        }
        if (resp !is FetchOutcome.Ok) {
            return XmAlbumMapper.emptyPage(pageId, size, failed = true)
        }
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull()
            ?: return XmAlbumMapper.emptyPage(pageId, size, failed = true)
        val page = XmAlbumMapper.page(json, pageId, size)
        return page
    }
}

/** 分类页 Banner（queryCategoryPageData cardId=138；**必须带 device/version**，缺则封面全空） */
data class XmCategoryBanner(
    val id: Long,
    val title: String,
    val subtitle: String,
    val imageUrl: String,
    val landingPage: String,
)

class XimalayaCategoryBannerSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    companion object {
        /** 规格：取 body 容器里的 9 个 banner */
        const val MAX_BANNERS = 9
    }

    suspend fun fetch(categoryId: Long): List<XmCategoryBanner> {
        if (categoryId <= 0L) return emptyList()
        val resp = throttle.runBulk {
            fetcher.get(OpenRoutes.categoryPageData(categoryId), mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA))
        }
        if (resp !is FetchOutcome.Ok) return emptyList()
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull() ?: return emptyList()
        val list = parse(json)
        return list
    }

    /**
     * 纯函数（单测覆盖）：cards → data.body[] → 取最多 9 个 banner。
     *
     * 【实测 2026-12-07 V8】cardId=138 的 body 只有 **1 项**，真数据藏在 **字符串化的 ext** 里：
     *   body[0].ext = "{\"focusImages\":{\"data\":[9 条]}}"
     * ext 是 **JSON 字符串**（不是对象），必须二次 parse；每条里有
     *   cover（图片）/ realLink 或 link（落地页）/ adId（id）/ title 或 summary（标题，常缺）。
     * 之前直接在 body 项上找 imageUrl/landingPage → 恒 0 条。
     * cardId=139 的 8 项没有图片字段 → 直接跳过，**不要因为跳过就返回空列表**。
     */
    fun parse(json: JsonObject): List<XmCategoryBanner> {
        val data = json["data"] as? JsonObject ?: return emptyList()
        val cards = data["cards"] as? JsonArray ?: return emptyList()
        val out = ArrayList<XmCategoryBanner>()
        for (c in cards) {
            val card = c as? JsonObject ?: continue
            val body = ((card["data"] as? JsonObject)?.get("body") as? JsonArray) ?: continue
            for (el in body) {
                val o = el as? JsonObject ?: continue
                // ① 优先：字符串化 ext → focusImages.data[]
                val ext = (o["ext"] as? JsonPrimitive)?.content?.takeIf { it.trimStart().startsWith("{") }
                if (ext != null) {
                    val parsed = runCatching { Json.parseToJsonElement(ext) as? JsonObject }.getOrNull()
                    val focus = (parsed?.get("focusImages") as? JsonObject)?.get("data") as? JsonArray
                    if (focus != null) {
                        for (f in focus) {
                            val fo = f as? JsonObject ?: continue
                            addBanner(out, fo) ?: continue
                            if (out.size >= MAX_BANNERS) return out
                        }
                        continue
                    }
                }
                // ② 兜底：老形状（字段直接挂在 body 项上）
                addBanner(out, o) ?: continue
                if (out.size >= MAX_BANNERS) return out
            }
        }
        return out
    }

    /** 加一条 banner；缺图或缺落地页返回 null（不产出空卡） */
    private fun addBanner(out: MutableList<XmCategoryBanner>, o: JsonObject): Unit? {
        val img = XmAlbumMapper.str(o, "cover", "imageUrl", "image", "coverUrl", "pic", "imgUrl")
        val land = XmAlbumMapper.str(o, "realLink", "landingPage", "link", "url", "targetUrl", "jumpUrl")
        if (img.isBlank() || land.isBlank()) return null
        out.add(
            XmCategoryBanner(
                id = XmAlbumMapper.num(o, "adId", "id", "bannerId")?.toLong() ?: (out.size + 1).toLong(),
                title = XmAlbumMapper.str(o, "title", "name", "summary"),
                subtitle = XmAlbumMapper.str(o, "subtitle", "subTitle", "desc"),
                imageUrl = if (img.startsWith("//")) "https:" + img else img,
                landingPage = land,
            ),
        )
        return Unit
    }
}

/** 单本补全：匿名可用，一次拿齐 nickname/tracks/playTimes/封面/isPaid/serialState/简介/最后更新 */
class XimalayaAlbumInfoSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {
    suspend fun fetch(albumId: Long): Book? {
        if (albumId <= 0L) return null
        val resp = throttle.runBulk {
            fetcher.get(OpenRoutes.albumInfo(albumId), mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA))
        }
        if (resp !is FetchOutcome.Ok) return null
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull() ?: return null
        // 【H1 修复】album/info 是**顶层扁平**对象（实测 offlinereason/playTimes/tracks/nickname 都在根级），
        // 之前读 json["data"] → 恒 null → 单本补全永远拿不到。
        val data = (json["data"] as? JsonObject) ?: json
        val book = XmAlbumMapper.toBook(data) ?: return null
        return book
    }
}
