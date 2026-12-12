package com.local.audiobook.core.engine

import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 主播主页数据层（B1 2026-12-08，四个接口都实测通）。
 *
 * · 拿 uid：`/revision/album/v1/simple?albumId=` → `data.albumPageMainInfo.anchorUid`（实测 10778196）
 * · 资料：`/revision/user/basic?uid=` → `data.{nickName,cover,background,personalSignature,personalDescription,fansCount,province,city,isVip,gender}`
 * · 声音：`/m-revision/common/anchor/queryAnchorTracksByPage?anchorId=&page=&pageSize=&asc=false`
 *   → **`data.trackDetailInfos[]`**（不是 list），每项 `trackInfo{}` + `statCountInfo{playCount,commentCount}`；page 从 1 开始
 * · 专辑：`/m-revision/common/anchor/queryAnchorAlbumsByPage?anchorId=&page=&pageSize=&asc=false&orderBy=0`
 *   → `data.albumBriefDetailInfos[]`（每项 `albumInfo{}` + `statCountInfo{playCount,trackCount}`）；**asc/orderBy 必带，否则 400**
 *
 * header 必须是**网页版**（iPhone Safari UA + Referer 指向 ximalaya.com），移动端 UA 会被拒。
 * Kotlin/Native 兼容：不碰 synchronized/Thread/java.*。
 */
data class AnchorProfile(
    val uid: Long,
    val nickName: String,
    val coverUrl: String,
    val backgroundUrl: String,
    val signature: String,
    /** 个人简介（后端字段 personalDescription；不叫 description，避开 K/N 与 NSObject 的命名冲突） */
    val bio: String,
    val fansCount: Long,
    val province: String,
    val city: String,
    val isVip: Boolean,
    val gender: Int,
)

data class AnchorTrack(
    val trackId: Long,
    val title: String,
    val albumId: Long,
    val albumTitle: String,
    val coverUrl: String,
    val durationSec: Long,
    val playCount: Long,
    val createdAtMs: Long,
    val isPaid: Boolean,
)

data class AnchorAlbum(
    val albumId: Long,
    val title: String,
    val coverUrl: String,
    val intro: String,
    val trackCount: Long,
    val playCount: Long,
    /** 完结标记：albumFinishTag 非空 或 status==1 */
    val isFinished: Boolean,
    val payType: String,
)

data class AnchorTrackPage(
    val tracks: List<AnchorTrack>,
    val totalCount: Long,
    val page: Int,
    val pageSize: Int,
    /** 【B4】真实失败（HTTP 非 2xx / 非 JSON / 超时）。成功空页为 false。 */
    val failed: Boolean = false,
)

data class AnchorAlbumPage(
    val albums: List<AnchorAlbum>,
    val totalCount: Long,
    val page: Int,
    val pageSize: Int,
    val failed: Boolean = false,
)

object XmlyAnchorParser {

    fun json(raw: String): JsonObject? = runCatching { Json.parseToJsonElement(raw) as? JsonObject }.getOrNull()

    /** album/v1/simple → anchorUid（0 = 没有） */
    fun anchorUid(root: JsonObject): Long {
        val data = root["data"] as? JsonObject ?: return 0L
        val main = data["albumPageMainInfo"] as? JsonObject ?: return 0L
        return lng(main, "anchorUid")
    }

    fun profile(root: JsonObject, uid: Long): AnchorProfile? {
        val u = root["data"] as? JsonObject ?: return null
        val nick = str(u, "nickName")
        if (nick.isBlank() && lng(u, "fansCount") == 0L) return null
        return AnchorProfile(
            uid = if (lng(u, "uid") > 0L) lng(u, "uid") else uid,
            nickName = nick,
            coverUrl = fix(str(u, "cover")),
            backgroundUrl = fix(str(u, "background")),
            signature = str(u, "personalSignature"),
            bio = str(u, "personalDescription"),
            fansCount = lng(u, "fansCount"),
            province = str(u, "province"),
            city = str(u, "city"),
            isVip = bool(u, "isVip"),
            gender = lng(u, "gender").toInt(),
        )
    }

    fun tracks(root: JsonObject): AnchorTrackPage {
        val data = root["data"] as? JsonObject ?: return AnchorTrackPage(emptyList(), 0, 1, 0, failed = true)
        val arr = data["trackDetailInfos"] as? JsonArray ?: JsonArray(emptyList())
        val out = ArrayList<AnchorTrack>(arr.size)
        for (el in arr) {
            val item = el as? JsonObject ?: continue
            val info = item["trackInfo"] as? JsonObject ?: continue
            val stat = item["statCountInfo"] as? JsonObject
            val id = lng(info, "id")
            if (id <= 0L) continue
            out.add(
                AnchorTrack(
                    trackId = id,
                    title = str(info, "title"),
                    albumId = lng(info, "albumId"),
                    albumTitle = str(info, "albumTitle"),
                    coverUrl = fix(str(info, "cover")),
                    durationSec = lng(info, "duration"),
                    playCount = lng(stat, "playCount"),
                    createdAtMs = lng(info, "createdAt"),
                    isPaid = bool(info, "isPaid"),
                ),
            )
        }
        return AnchorTrackPage(out, lng(data, "totalCount"), lng(data, "page").toInt().coerceAtLeast(1), lng(data, "pageSize").toInt())
    }

    fun albums(root: JsonObject): AnchorAlbumPage {
        val data = root["data"] as? JsonObject ?: return AnchorAlbumPage(emptyList(), 0, 1, 0, failed = true)
        val arr = data["albumBriefDetailInfos"] as? JsonArray ?: JsonArray(emptyList())
        val out = ArrayList<AnchorAlbum>(arr.size)
        for (el in arr) {
            val item = el as? JsonObject ?: continue
            val info = item["albumInfo"] as? JsonObject ?: continue
            val stat = item["statCountInfo"] as? JsonObject
            val id = lng(info, "id")
            if (id <= 0L) continue
            val finishTag = str(info, "albumFinishTag")
            out.add(
                AnchorAlbum(
                    albumId = id,
                    title = str(info, "title").ifBlank { str(info, "customTitle") },
                    coverUrl = fix(str(info, "cover")),
                    intro = str(info, "shortIntro"),
                    trackCount = lng(stat, "trackCount"),
                    playCount = lng(stat, "playCount"),
                    isFinished = finishTag.isNotBlank() || str(info, "status") == "1",
                    payType = str(info, "albumPayType"),
                ),
            )
        }
        return AnchorAlbumPage(out, lng(data, "totalCount"), lng(data, "page").toInt().coerceAtLeast(1), lng(data, "pageSize").toInt())
    }

    /** 封面常常是裸相对路径（storages/…）或 //host —— 统一补成 https */
    private fun fix(raw: String): String = when {
        raw.isEmpty() -> ""
        raw.startsWith("//") -> "https:" + raw
        raw.startsWith("http") -> raw
        else -> "https://imagev2.xmcdn.com/" + raw
    }

    private fun str(o: JsonObject?, k: String): String = ((o?.get(k) as? JsonPrimitive)?.content ?: "").trim()
    private fun lng(o: JsonObject?, k: String): Long {
        val c = str(o, k)
        return c.toLongOrNull() ?: c.toDoubleOrNull()?.toLong() ?: 0L
    }
    private fun bool(o: JsonObject?, k: String): Boolean = str(o, k).lowercase() == "true"
}

class XmlyAnchorSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
) {

    companion object {
        /** 网页版 UA（移动 UA 会被拒），Referer 必须有 */
        const val WEB_UA =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 " +
                "(KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        const val PAGE_SIZE = 10
        const val MAX_PAGE = 100
    }

    private fun headers(): Map<String, String> = mapOf(
        "User-Agent" to WEB_UA,
        "Referer" to "https://www.ximalaya.com/",
        "Accept" to "application/json",
    )

    private suspend fun getJson(url: String): JsonObject? {
        val resp = throttle.run { fetcher.get(url, headers()) }
        if (resp !is FetchOutcome.Ok) return null
        return XmlyAnchorParser.json(resp.text)
    }

    /** 专辑 → 主播 uid（0 = 该专辑没有主播信息） */
    suspend fun anchorUidOfAlbum(albumId: Long): Long {
        if (albumId <= 0L) return 0L
        val root = getJson(OpenRoutes.albumSimple(albumId)) ?: return 0L
        return XmlyAnchorParser.anchorUid(root)
    }

    suspend fun profile(uid: Long): AnchorProfile? {
        if (uid <= 0L) return null
        val root = getJson(OpenRoutes.userBasic(uid)) ?: return null
        return XmlyAnchorParser.profile(root, uid)
    }

    suspend fun tracks(anchorId: Long, page: Int = 1, pageSize: Int = PAGE_SIZE): AnchorTrackPage {
        if (anchorId <= 0L || page < 1 || page > MAX_PAGE) return AnchorTrackPage(emptyList(), 0, page, pageSize)
        val root = getJson(OpenRoutes.anchorTracks(anchorId, page, pageSize))
            ?: return AnchorTrackPage(emptyList(), 0, page, pageSize, failed = true)
        return XmlyAnchorParser.tracks(root)
    }

    suspend fun albums(anchorId: Long, page: Int = 1, pageSize: Int = PAGE_SIZE): AnchorAlbumPage {
        if (anchorId <= 0L || page < 1 || page > MAX_PAGE) return AnchorAlbumPage(emptyList(), 0, page, pageSize)
        val root = getJson(OpenRoutes.anchorAlbums(anchorId, page, pageSize))
            ?: return AnchorAlbumPage(emptyList(), 0, page, pageSize, failed = true)
        return XmlyAnchorParser.albums(root)
    }
}
