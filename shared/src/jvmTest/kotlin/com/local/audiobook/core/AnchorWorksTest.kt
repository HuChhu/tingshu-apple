package com.local.audiobook.core

import com.local.audiobook.core.engine.XmlyAnchorWorks
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A4：主播的其他作品解析。
 *
 * **用真实响应字段**（2026-12-08 实测 albumId=47517749）：
 *   · data.anchorOtherAlbums 是**对象**：{ albums: { list, totalCount, maxPageId, pageSize }, isShowMoreButton }
 *   · 条目里标题叫 title（不是 albumTitle）、播放量叫 playTimes（不是 albumPlayCount）、
 *     集数叫 tracks（不是 albumTrackCount）、完结态是 serialState 与数字 isFinished（1 连载 / 2 完结）
 *   · 条目里**没有**主播 nickname —— author 只能是空串，别去猜
 */
class AnchorWorksTest {

    private class FakeFetcher(private var body: String?) : JsonFetcher {
        val calls = ArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.add(url)
            val b = body ?: return FetchOutcome.Failed("network", "boom")
            return FetchOutcome.Ok(200, b)
        }
    }

    private fun works(f: FakeFetcher) = XmlyAnchorWorks(f, RequestThrottle(0L, { 0L }), { 1_700_000_000_000L })

    /** 真实字段名（跑过线上接口） */
    private val realShape = """
        {"ret":0,"data":{"anchorOtherAlbums":{"albums":{"totalCount":5,"pageId":1,"maxPageId":1,"pageSize":20,"list":[
          {"albumId":119757262,"title":"一路高升丨头陀渊出品","coverLarge":"http://img/1.jpg","coverMiddle":"http://img/1m.jpg",
           "playTimes":141218658,"tracks":3019,"serialState":1,"isFinished":1,"isPaid":true,"uid":10778196},
          {"albumId":119757263,"title":"棺材铺的那些事","coverLarge":"","coverMiddle":"http://img/2m.jpg",
           "playTimes":0,"tracks":0,"serialState":2,"isFinished":2,"isPaid":false}
        ],"isShowMoreButton":true}}}}
    """.trimIndent()

    /** 老字段名兜底（接口换字段时不至于全空） */
    private val legacyShape = """
        {"ret":0,"data":{"anchorOtherAlbums":{"albums":{"list":[
          {"albumId":119757300,"albumTitle":"老字段专辑","albumPlayCount":7,"albumTrackCount":3,"isFinished":2}
        ]}}}}
    """.trimIndent()

    @Test
    fun parsesRealFieldNamesUnderAlbumsList() = runBlocking {
        val f = FakeFetcher(realShape)
        val list = works(f).anchorOtherAlbums(47517749L)

        assertEquals(2, list.size, "anchorOtherAlbums.albums.list 里两本（它是对象不是数组）")
        assertTrue(f.calls.single().contains("querySimilarAlbumList/ts-1700000000000"))
        assertTrue(f.calls.single().contains("albumId=47517749"))

        val a = list[0]
        assertEquals("ximalaya", a.sourceId)
        assertEquals(119757262L, a.albumId)
        assertEquals("一路高升丨头陀渊出品", a.title, "真实字段是 title")
        assertEquals("https://www.ximalaya.com/album/119757262", a.bookUrl, "bookUrl 拼专辑页，供导航")
        assertEquals("http://img/1.jpg", a.coverUrl, "coverLarge 优先")
        assertEquals(141218658L, a.playCount, "真实字段是 playTimes")
        assertEquals(3019L, a.trackCount, "真实字段是 tracks")
        assertEquals(false, a.isFinished, "serialState/isFinished=1 → 连载")
        assertEquals("vip", a.paymentType, "isPaid=true → vip")
        assertEquals("", a.author, "条目里没有 nickname，不猜")
    }

    @Test
    fun fallsBackToCoverMiddleAndLegacyFieldNames() = runBlocking {
        val b = works(FakeFetcher(realShape)).anchorOtherAlbums(1L)[1]
        assertEquals("http://img/2m.jpg", b.coverUrl, "coverLarge 空 → coverMiddle")
        assertEquals(true, b.isFinished, "isFinished=2 → 完结")
        assertEquals(0L, b.playCount)

        val legacy = works(FakeFetcher(legacyShape)).anchorOtherAlbums(1L).single()
        assertEquals("老字段专辑", legacy.title, "albumTitle 兜底")
        assertEquals(7L, legacy.playCount, "albumPlayCount 兜底")
        assertEquals(3L, legacy.trackCount, "albumTrackCount 兜底")
        assertEquals(true, legacy.isFinished)
    }

    @Test
    fun failureAndBadShapeReturnEmptyNotThrow() = runBlocking {
        assertEquals(0, works(FakeFetcher(null)).anchorOtherAlbums(1L).size, "网络失败 → 空")
        assertEquals(0, works(FakeFetcher("""{"ret":999,"data":{}}""")).anchorOtherAlbums(1L).size, "ret!=0 → 空")
        assertEquals(0, works(FakeFetcher("""{"data":{"anchorOtherAlbums":[]}}""")).anchorOtherAlbums(1L).size,
            "anchorOtherAlbums 是数组（不是对象）→ 空，不崩")
        assertEquals(0, works(FakeFetcher("not json")).anchorOtherAlbums(1L).size, "非 JSON → 空")
        assertEquals(0, works(FakeFetcher("""{"ret":0,"data":{"anchorOtherAlbums":{"albums":{"list":[]}}}}"""))
            .anchorOtherAlbums(1L).size, "空 list → 空")
    }

    @Test
    fun negativeAlbumIdMakesNoRequest() = runBlocking {
        val f = FakeFetcher(realShape)
        assertEquals(0, works(f).anchorOtherAlbums(0L).size)
        assertEquals(0, f.calls.size, "albumId<=0 本地拦截，不发请求")
    }
}
