package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 主播的其他作品（A4，2026-12-08）。XMGO 有这个区块，我们以前没有。
 *
 * GET https://mobile.ximalaya.com/album-mobile/album/similar/querySimilarAlbumList/ts-{millis}?albumId=...
 * 实测（albumId=47517749，ret=0）：
 *   · data.anchorOtherAlbums 是**对象**，不是数组：列表在 .albums.list[]
 *   · 条目字段：albumId / albumTitle / coverLarge / coverMiddle / nickname /
 *     albumPlayCount / albumTrackCount / isFinished / isPaid
 *
 * 硬规则：
 * · 失败（非 200 / ret!=0 / 解析失败 / 超时）一律返回**空列表**，不抛 —— 这是详情页的增强区块，
 *   不该把整页拖垮。
 * · 字段全部 null 兜底：直接复用 [XmAlbumMapper.toBook]，它已经认 albumTitle / coverLarge→coverMiddle→coverSmall /
 *   albumPlayCount / albumTrackCount / isFinished / nickname，并把 bookUrl 拼成 www.ximalaya.com/album/{id}。
 * · Kotlin/Native 兼容：只用 runCatching + 协程，不用 synchronized / Thread / java.*。
 */
class XmlyAnchorWorks(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val nowMs: () -> Long = { 0L },
) {
    suspend fun anchorOtherAlbums(albumId: Long): List<Book> {
        if (albumId <= 0L) return emptyList()
        val url = OpenRoutes.anchorOtherAlbums(albumId, nowMs())
        val resp = runCatching {
            throttle.runBulk { fetcher.get(url, mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA)) }
        }.getOrNull()
        if (resp !is FetchOutcome.Ok) return emptyList()
        return parse(resp.text)
    }

    /** 纯解析：单测直接喂 JSON，网络与限速都不参与。 */
    fun parse(text: String): List<Book> {
        val root = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return emptyList()
        // ret 缺失时放行（个别返回不带 ret）；给了且非 0 才认失败
        val ret = (root["ret"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull()
        if (ret != null && ret != 0) return emptyList()
        val data = root["data"] as? JsonObject ?: return emptyList()
        val anchor = data["anchorOtherAlbums"] as? JsonObject ?: return emptyList()
        val albums = anchor["albums"] as? JsonObject ?: return emptyList()
        val list = albums["list"] as? JsonArray ?: return emptyList()
        val out = ArrayList<Book>(list.size)
        for (el in list) {
            val o = el as? JsonObject ?: continue
            val base = runCatching { XmAlbumMapper.toBook(o) }.getOrNull() ?: continue
            // 【实测】相似接口的 isFinished 是**数字**（1=连载 / 2=完结），不是布尔也不是 serialState，
            // XmAlbumMapper.toBook 认不到 → 这里按数值覆盖一次；缺失/未知保持原值（nil = 未知）。
            val fin = (o["isFinished"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull()
            val book = when (fin) {
                2 -> base.copy(isFinished = true)
                1 -> base.copy(isFinished = false)
                else -> base
            }
            out.add(book)
        }
        return out
    }
}
