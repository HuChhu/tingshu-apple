package com.local.audiobook.core.engine

import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 喜马评论数据层（A1 2026-12-08，接口已实测通）。
 *
 * · 专辑评价：`/album-comment-mobile/album/comment/list/query/{ts}?albumId=&order=&page=&pageSize=`
 *   实测 albumId=47517749 → albumScore=9.5、recScoreSummary.label=「神作必听」、
 *   scoreDiagram.fiveStar=93.3、comments.totalCount=120,865、allCommentsCount=120,865。
 *   **order 是必填参数**（漏了直接 400 MissingServletRequestParameterException）。
 * · 单集评论：`/comment-mobile/v1/track/comment/{ts}?trackId=&page=&pageSize=`
 *   实测 trackId=400097657 → comment.list[]（content/createdAt/id/likes…）+ totalCount。
 *
 * Kotlin/Native 兼容：本文件只用 Kotlin 标准库 + kotlinx（不碰 synchronized/Thread/java.*）。
 */
data class XmComment(
    val id: Long,
    val content: String,
    val userName: String,
    /** 头像（实测字段 smallHeader） */
    val avatarUrl: String,
    val uid: Long,
    val createdAtMs: Long,
    val likes: Int,
    val replies: Int,
    /** 该条评论的打分（部分接口没有 → 0） */
    val score: Int,
    /** 高质量评论（实测字段 quality > 0） */
    val isHighQuality: Boolean,
    val isTop: Boolean,
    val isVip: Boolean,
)

/** 五星分布（百分比，服务端直接给 0–100 的 double） */
data class XmScoreDiagram(
    val fiveStar: Double,
    val fourStar: Double,
    val threeStar: Double,
    val twoStar: Double,
    val oneStar: Double,
    /** 参与评分的有效人数（albumValidScoreNum） */
    val validCount: Long,
)

data class XmAlbumRating(
    /** 10 分制综合分（albumScore = 9.5） */
    val albumScore: Double,
    /** 推荐分 0–1（recScoreSummary.score = 0.95） */
    val recommendScore: Double,
    /** 推荐语（「神作必听」），空串 = 无 */
    val label: String,
    val diagram: XmScoreDiagram,
    /** 全部评论数 */
    val allCommentsCount: Long,
    /**
     * 评价标签（「标签统计」）。
     * 实测：当前专辑评价响应里**没有** tags 字段（pageSize=20、order=1 都没有），
     * 所以永远是空表；UI 要按「有就渲染、没有就不显示整块」处理。
     */
    val tags: List<XmReviewTag> = emptyList(),
)

/** 评价标签：id + 文案 + 命中次数 */
data class XmReviewTag(val id: Long, val tag: String, val count: Long)

data class XmCommentPage(
    val comments: List<XmComment>,
    val totalCount: Long,
    val pageId: Int,
    val pageSize: Int,
    val maxPageId: Int,
    /** 【B4】真实失败：HTTP 非 2xx / 非 JSON / 超时。成功但没有评论时为 false。 */
    val failed: Boolean = false,
    /** 失败原因（脱敏：只写 kind，不写 Cookie 与正文） */
    val error: String = "",
)

data class XmAlbumCommentResult(val rating: XmAlbumRating?, val page: XmCommentPage)

object XmlyCommentsParser {

    fun json(raw: String): JsonObject? = runCatching { Json.parseToJsonElement(raw) as? JsonObject }.getOrNull()

    /** 专辑评价：rating 与评论页一起给（一次请求两用） */
    fun parseAlbum(root: JsonObject): XmAlbumCommentResult {
        val data = root["data"] as? JsonObject
            ?: return XmAlbumCommentResult(null, failedPage("no_data"))
        val diagramObj = data["scoreDiagram"] as? JsonObject
        val rec = data["recScoreSummary"] as? JsonObject
        val diagram = XmScoreDiagram(
            fiveStar = dbl(diagramObj, "fiveStar"),
            fourStar = dbl(diagramObj, "fourStar"),
            threeStar = dbl(diagramObj, "threeStar"),
            twoStar = dbl(diagramObj, "twoStar"),
            oneStar = dbl(diagramObj, "oneStar"),
            validCount = lng(data, "albumValidScoreNum"),
        )
        val rating = XmAlbumRating(
            albumScore = dbl(data, "albumScore"),
            recommendScore = dbl(rec, "score"),
            label = str(rec, "label"),
            diagram = diagram,
            allCommentsCount = lng(data, "allCommentsCount"),
            tags = parseTags(data),
        )
        val comments = data["comments"] as? JsonObject
        return XmAlbumCommentResult(rating, pageOf(comments))
    }

    /** 单集评论：list 直接挂在 comment 下 */
    fun parseTrack(root: JsonObject): XmCommentPage {
        val comment = root["comment"] as? JsonObject ?: return failedPage("no_comment_node")
        return pageOf(comment)
    }

    fun emptyPage(): XmCommentPage = XmCommentPage(emptyList(), 0L, 1, 0, 0)

    /** 失败页：调用方必须能区分「取不到」和「确实没有」，不能再把失败当空列表。 */
    fun failedPage(error: String): XmCommentPage =
        XmCommentPage(emptyList(), 0L, 1, 0, 0, failed = true, error = error)

    /** 标签：兼容 tags / tagList / commentTags 三种键名；都没有就空表 */
    private fun parseTags(data: JsonObject): List<XmReviewTag> {
        val arr = (data["tags"] as? JsonArray)
            ?: (data["tagList"] as? JsonArray)
            ?: (data["commentTags"] as? JsonArray)
            ?: return emptyList()
        val out = ArrayList<XmReviewTag>(arr.size)
        for (el in arr) {
            val o = el as? JsonObject ?: continue
            val tag = str(o, "tag").ifBlank { str(o, "name") }
            if (tag.isBlank()) continue
            out.add(XmReviewTag(id = lng(o, "id"), tag = tag, count = lng(o, "count")))
        }
        return out
    }

    private fun pageOf(o: JsonObject?): XmCommentPage {
        if (o == null) return emptyPage()
        val arr = o["list"] as? JsonArray ?: JsonArray(emptyList())
        val out = ArrayList<XmComment>(arr.size)
        for (el in arr) {
            val c = el as? JsonObject ?: continue
            val id = lng(c, "id")
            val content = str(c, "content")
            if (id <= 0L && content.isBlank()) continue
            out.add(
                XmComment(
                    id = id,
                    content = content,
                    // 实测字段是顶层 nickname（不是 userName / userInfo.nickname）
                    userName = str(c, "nickname").ifBlank { str(c, "userName") }.ifBlank {
                        ((c["userInfo"] as? JsonObject)?.let { str(it, "nickname") } ?: "")
                    },
                    avatarUrl = str(c, "smallHeader").ifBlank { str(c, "avatar") },
                    uid = lng(c, "uid"),
                    createdAtMs = lng(c, "createdAt"),
                    likes = lng(c, "likes").toInt(),
                    replies = lng(c, "replyCount").toInt(),
                    score = lng(c, "score").toInt(),
                    isHighQuality = lng(c, "quality") > 0L,
                    isTop = bool(c, "isTop"),
                    isVip = bool(c, "isVip"),
                ),
            )
        }
        return XmCommentPage(
            comments = out,
            totalCount = lng(o, "totalCount"),
            pageId = lng(o, "pageId").toInt().coerceAtLeast(1),
            pageSize = lng(o, "pageSize").toInt(),
            maxPageId = lng(o, "maxPageId").toInt(),
        )
    }

    private fun str(o: JsonObject?, k: String): String {
        val v = o?.get(k) as? JsonPrimitive ?: return ""
        return v.content
    }

    private fun lng(o: JsonObject?, k: String): Long {
        val v = o?.get(k) as? JsonPrimitive ?: return 0L
        return v.content.trim().toLongOrNull() ?: v.content.trim().toDoubleOrNull()?.toLong() ?: 0L
    }

    private fun dbl(o: JsonObject?, k: String): Double {
        val v = o?.get(k) as? JsonPrimitive ?: return 0.0
        return v.content.trim().toDoubleOrNull() ?: 0.0
    }

    private fun bool(o: JsonObject?, k: String): Boolean {
        val v = o?.get(k) as? JsonPrimitive ?: return false
        return v.content.trim().lowercase() == "true"
    }
}

class XmlyCommentsSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val nowMs: () -> Long = { 0L },
) {

    companion object {
        /** 服务端实测每页上限 20；传更大也只回 20 */
        const val PAGE_SIZE = 20
        const val MAX_PAGE = 100
    }

    /** 专辑评价 + 第一页评论；albumId<=0 或越界返回空（不发请求） */
    suspend fun albumComments(albumId: Long, order: Int = 1, page: Int = 1, pageSize: Int = PAGE_SIZE): XmAlbumCommentResult {
        if (albumId <= 0L || page < 1 || page > MAX_PAGE || pageSize < 1) {
            return XmAlbumCommentResult(null, XmlyCommentsParser.emptyPage())
        }
        val resp = throttle.run {
            fetcher.get(
                OpenRoutes.albumComments(albumId, order, page, pageSize, nowMs()),
                mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Accept" to "application/json"),
            )
        }
        if (resp !is FetchOutcome.Ok) return XmAlbumCommentResult(null, XmlyCommentsParser.failedPage("http"))
        val root = XmlyCommentsParser.json(resp.text)
            ?: return XmAlbumCommentResult(null, XmlyCommentsParser.failedPage("json"))
        return XmlyCommentsParser.parseAlbum(root)
    }

    /** 单集评论 */
    suspend fun trackComments(trackId: Long, page: Int = 1, pageSize: Int = PAGE_SIZE): XmCommentPage {
        if (trackId <= 0L || page < 1 || page > MAX_PAGE || pageSize < 1) return XmlyCommentsParser.emptyPage()
        val resp = throttle.run {
            fetcher.get(
                OpenRoutes.trackComments(trackId, page, pageSize, nowMs()),
                mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Accept" to "application/json"),
            )
        }
        if (resp !is FetchOutcome.Ok) return XmlyCommentsParser.failedPage("http")
        val root = XmlyCommentsParser.json(resp.text) ?: return XmlyCommentsParser.failedPage("json")
        return XmlyCommentsParser.parseTrack(root)
    }
}
