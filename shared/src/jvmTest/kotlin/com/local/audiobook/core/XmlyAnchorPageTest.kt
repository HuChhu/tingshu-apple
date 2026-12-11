package com.local.audiobook.core

import com.local.audiobook.core.engine.XmlyAnchorParser
import com.local.audiobook.core.engine.XmlyAnchorSource
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** B1：主播主页 4 个接口的解析与请求形状（样本取自真实响应） */
class XmlyAnchorPageTest {

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject
    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    private val simple = """{"ret":200,"data":{"albumPageMainInfo":{"anchorUid":10778196,"albumStatus":1}}}"""

    private val basic = """{"ret":200,"data":{"uid":10778196,"nickName":"头陀渊讲故事",
        "cover":"//imagev2.xmcdn.com/a.jpg","background":"//imagev2.xmcdn.com/b.jpg",
        "personalSignature":"抖音：头陀渊","personalDescription":"简介",
        "fansCount":16701608,"province":"山东","city":"菏泽","isVip":true,"gender":1}}""".trimIndent()

    private val tracks = """{"ret":200,"data":{"page":1,"pageSize":3,"totalCount":108162,
        "trackDetailInfos":[{"id":1039331064,"trackInfo":{"id":1039331064,"title":"第3019集",
        "albumId":119757262,"albumTitle":"一路高升","cover":"storages/x.jpeg","duration":487,
        "createdAt":1796662698000,"isPaid":false},
        "statCountInfo":{"playCount":1856,"commentCount":0}}]}}""".trimIndent()

    private val albums = """{"ret":200,"data":{"page":1,"pageSize":3,"totalCount":82,
        "albumBriefDetailInfos":[{"id":132166175,"albumInfo":{"id":132166175,"title":"棺材铺的那些事",
        "cover":"storages/y.jpeg","shortIntro":"简介","albumFinishTag":"完结","albumPayType":"VIP"},
        "statCountInfo":{"playCount":11274759,"trackCount":380}}]}}""".trimIndent()

    @Test fun parsesAnchorUidFromAlbum() {
        assertEquals(10778196L, XmlyAnchorParser.anchorUid(obj(simple)))
        assertEquals(0L, XmlyAnchorParser.anchorUid(obj("""{"ret":200,"data":{}}""")))
    }

    @Test fun parsesProfile() {
        val p = XmlyAnchorParser.profile(obj(basic), 10778196L)
        assertNotNull(p)
        assertEquals("头陀渊讲故事", p.nickName)
        assertEquals(16701608L, p.fansCount)
        assertEquals("山东", p.province)
        assertEquals("菏泽", p.city)
        assertTrue(p.isVip)
        assertEquals(1, p.gender)
        assertEquals("简介", p.bio)
        assertEquals("https://imagev2.xmcdn.com/a.jpg", p.coverUrl)
        assertEquals("https://imagev2.xmcdn.com/b.jpg", p.backgroundUrl)
    }

    @Test fun parsesTracksWithNestedInfo() {
        val page = XmlyAnchorParser.tracks(obj(tracks))
        assertEquals(108162L, page.totalCount)
        assertEquals(1, page.tracks.size)
        val t = page.tracks.first()
        assertEquals(1039331064L, t.trackId)
        assertEquals(119757262L, t.albumId)
        assertEquals(487L, t.durationSec)
        assertEquals(1856L, t.playCount)
        assertEquals("https://imagev2.xmcdn.com/storages/x.jpeg", t.coverUrl)
    }

    @Test fun parsesAlbumsWithStatCounts() {
        val page = XmlyAnchorParser.albums(obj(albums))
        assertEquals(82L, page.totalCount)
        val a = page.albums.first()
        assertEquals(132166175L, a.albumId)
        assertEquals(380L, a.trackCount)
        assertEquals(11274759L, a.playCount)
        assertTrue(a.isFinished)
        assertEquals("VIP", a.payType)
    }

    private class Rec(private val body: String?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val heads = java.util.concurrent.ConcurrentHashMap<String, Map<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url); heads[url] = headers
            return body?.let { FetchOutcome.Ok(200, it) } ?: FetchOutcome.Failed("HTTP", "400")
        }
    }

    @Test fun requestsUseWebHeadersAndRequiredParams() = runBlocking {
        val f = Rec(tracks)
        val src = XmlyAnchorSource(f, throttle0())
        src.tracks(10778196L, page = 2, pageSize = 10)
        val u = f.seen.single()
        assertTrue(u.contains("anchorId=10778196") && u.contains("page=2") && u.contains("asc=false"), u)
        val h = f.heads[u].orEmpty()
        assertTrue(h["User-Agent"]!!.contains("iPhone"), "必须网页版 UA")
        assertEquals("https://www.ximalaya.com/", h["Referer"])
    }

    @Test fun albumsUrlCarriesOrderByZero() = runBlocking {
        val f = Rec(albums)
        XmlyAnchorSource(f, throttle0()).albums(10778196L, 1, 10)
        val u = f.seen.single()
        assertTrue(u.contains("asc=false") && u.contains("orderBy=0"), "少这个参数服务端直接 400：" + u)
    }

    @Test fun invalidIdsDoNotHitNetwork() = runBlocking {
        val f = Rec(tracks)
        val src = XmlyAnchorSource(f, throttle0())
        assertEquals(0, src.tracks(0L).tracks.size)
        assertEquals(0, src.albums(0L).albums.size)
        assertEquals(0L, src.anchorUidOfAlbum(0L))
        assertNull(src.profile(0L))
        assertTrue(f.seen.isEmpty())
    }
}
