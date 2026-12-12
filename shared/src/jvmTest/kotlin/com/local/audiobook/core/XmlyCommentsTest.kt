package com.local.audiobook.core

import com.local.audiobook.core.engine.XmlyCommentsParser
import com.local.audiobook.core.engine.XmlyCommentsSource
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

/** A1：评论解析与取数（样本形状取自真实响应） */
class XmlyCommentsTest {

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject
    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    private val album = """
    {"ret":0,"msg":"0","data":{
      "albumValidScoreNum":112278,
      "scoreDiagram":{"fiveStar":93.3,"fourStar":3.0,"threeStar":1.1,"twoStar":0.7,"oneStar":1.9,"isExited":true},
      "comments":{"list":[],"maxPageId":1,"pageId":1,"pageSize":3,"totalCount":120865},
      "recScoreSummary":{"score":0.95,"totalNum":106035,"label":"神作必听","diagram":{"1":0.95,"2":0.04,"3":0.04}},
      "allCommentsCount":120865,"albumScore":9.5,"isRecentScore":false}}
    """.trimIndent()

    private val track = """
    {"ret":0,"msg":"0","comment":{"foldedCount":0,"totalCount":32451,"pageId":1,"maxPageId":1623,"pageSize":20,
      "list":[{"id":1077748635,"content":"三刷了，这书咋写的呢你说","createdAt":1796662698000,"likes":2,
                "uid":268155151,"replyCount":3,"quality":1,"isTop":false,"isVip":true,
                "nickname":"听友A","smallHeader":"https://img/x.jpg"}]}}
    """.trimIndent()

    @Test fun parsesAlbumRatingAndCounts() {
        val r = XmlyCommentsParser.parseAlbum(obj(album))
        val rating = r.rating
        assertNotNull(rating)
        assertEquals(9.5, rating.albumScore)
        assertEquals(0.95, rating.recommendScore)
        assertEquals("神作必听", rating.label)
        assertEquals(93.3, rating.diagram.fiveStar)
        assertEquals(112278L, rating.diagram.validCount)
        assertEquals(120865L, rating.allCommentsCount)
        assertEquals(120865L, r.page.totalCount)
        assertTrue(rating.tags.isEmpty(), "真实响应没有 tags 字段 → 必须是空表，不能编")
    }

    @Test fun parsesTrackCommentFields() {
        val page = XmlyCommentsParser.parseTrack(obj(track))
        assertEquals(32451L, page.totalCount)
        assertEquals(1623, page.maxPageId)
        assertEquals(1, page.comments.size)
        val c = page.comments.first()
        assertEquals(1077748635L, c.id)
        assertEquals("听友A", c.userName)
        assertEquals("https://img/x.jpg", c.avatarUrl)
        assertEquals(268155151L, c.uid)
        assertEquals(2, c.likes)
        assertEquals(3, c.replies)
        assertTrue(c.isHighQuality)
        assertTrue(c.isVip)
    }

    @Test fun emptyOrBrokenResponseYieldsEmptyPage() {
        assertNull(XmlyCommentsParser.parseAlbum(obj("""{"ret":400}""")).rating)
        assertEquals(0, XmlyCommentsParser.parseTrack(obj("""{"ret":0}""")).comments.size)
    }

    private class Rec(
        private val body: String?,
        /** 【B5】入口接口单独给响应（ret=50 = 需要登录） */
        private val entranceBody: String? = null,
    ) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val headersSeen = java.util.concurrent.CopyOnWriteArrayList<Map<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url)
            headersSeen.add(headers)
            if (url.contains("entrance/available")) {
                val b = entranceBody ?: return FetchOutcome.Failed("HTTP", "404")
                return FetchOutcome.Ok(200, b)
            }
            return body?.let { FetchOutcome.Ok(200, it) } ?: FetchOutcome.Failed("HTTP", "400")
        }
    }

    @Test fun albumRequestShapeIncludesOrder() = runBlocking {
        val f = Rec(album)
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 1_700_000_000_000L })
        val r = src.albumComments(47517749L, order = 1, page = 2, pageSize = 20)
        assertNotNull(r.rating)
        // 【B5】列表空 + 总数有 → 会再打一次入口接口；断言只看第一条列表请求
        val u = f.seen.first()
        assertTrue(u.contains("albumId=47517749"), u)
        assertTrue(u.contains("order=1"), "order 是必填参数，漏了服务端直接 400")
        assertTrue(u.contains("page=2") && u.contains("pageSize=20"), u)
        assertTrue(u.startsWith("https://mobile.ximalaya.com/album-comment-mobile/album/comment/list/query/"), u)
    }

    @Test fun emptyListWithTotalMarksLoginRequired() = runBlocking {
        val f = Rec(album, entranceBody = """{"ret":50,"msg":"请登录"}""")
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 1_700_000_000_000L })
        val r = src.albumComments(47517749L, order = 2, page = 1, pageSize = 20)
        assertTrue(r.loginRequired, "入口接口 ret=50 → 必须告诉 UI「需要登录」")
        assertTrue(f.seen.any { it.contains("entrance/available") }, "必须真的问了入口接口")
    }

    @Test fun entranceAvailableMeansNotLoginRequired() = runBlocking {
        val f = Rec(album, entranceBody = """{"ret":0,"msg":"0"}""")
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 1_700_000_000_000L })
        val r = src.albumComments(47517749L, order = 2, page = 1, pageSize = 20)
        assertTrue(!r.loginRequired, "入口可用时不能谎报需要登录")
    }

    @Test fun cookieIsAttachedWhenLoggedIn() = runBlocking {
        val f = Rec(track)
        val provider = object : CookieProvider {
            override suspend fun cookie(): String? = "1&_token=abc&_uid=1"
            override suspend fun refresh() {}
        }
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 42L }, cookieProvider = provider)
        src.trackComments(400097657L, page = 1, pageSize = 20)
        assertEquals("1&_token=abc&_uid=1", f.headersSeen.first()["Cookie"], "登录态必须随评论请求发出")
    }

    @Test fun noCookieHeaderWhenAnonymous() = runBlocking {
        val f = Rec(track)
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 42L })
        src.trackComments(400097657L, page = 1, pageSize = 20)
        assertTrue(f.headersSeen.first()["Cookie"] == null, "没登录就不能瞎发 Cookie")
    }

    @Test fun trackRequestShape() = runBlocking {
        val f = Rec(track)
        val src = XmlyCommentsSource(f, throttle0(), nowMs = { 42L })
        val p = src.trackComments(400097657L, page = 1, pageSize = 20)
        assertEquals(1, p.comments.size)
        val u = f.seen.single()
        assertEquals("https://mobile.ximalaya.com/comment-mobile/v1/track/comment/42?trackId=400097657&page=1&pageSize=20", u)
    }

    @Test fun invalidIdsDoNotHitNetwork() = runBlocking {
        val f = Rec(track)
        val src = XmlyCommentsSource(f, throttle0())
        assertEquals(0, src.trackComments(0L).comments.size)
        assertNull(src.albumComments(0L).rating)
        assertEquals(0, src.trackComments(1L, page = 999).comments.size)
        assertTrue(f.seen.isEmpty(), "非法参数不能发请求")
    }
}
