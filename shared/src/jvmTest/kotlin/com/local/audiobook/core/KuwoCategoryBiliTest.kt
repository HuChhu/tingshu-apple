package com.local.audiobook.core

import com.local.audiobook.core.engine.BilibiliAudioPicker
import com.local.audiobook.core.engine.BilibiliSource
import com.local.audiobook.core.engine.KuwoCategoryParser
import com.local.audiobook.core.engine.KuwoSource
import com.local.audiobook.core.engine.XimalayaOpenSource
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

/**
 * 2026-12-01 修复：酷我分类分页 + B站备用地址/Origin + 喜马跨源报错。
 *
 * 【本文件能证明】total→maxPage 的数学、字段映射、请求参数 pn/rn、备用地址顺序、
 * 主地址失败时确实换备用、跨源地址报错文案。
 * 【证明不了】B站真机上 403 是否因此消失（要真机 + 大文件），报告里单独列。
 */
class KuwoCategoryBiliTest {

    private class FakeNet(private val answer: (String) -> FetchOutcome?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val seenHead = java.util.concurrent.CopyOnWriteArrayList<String>()
        val headers = java.util.concurrent.ConcurrentHashMap<String, Map<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url); this.headers[url] = headers
            return answer(url) ?: FetchOutcome.Failed("NoRoute", url)
        }
        override suspend fun head(url: String, headers: Map<String, String>): FetchOutcome? {
            seenHead.add(url); this.headers[url] = headers
            return answer(url)
        }
    }

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject
    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    // ---------------- 酷我分类 ----------------

    private val catBody = """
    {"data":{"total":40799,"data":[
      {"albumId":6579253,"albumName":"郭德纲对口相声全集","artistName":"郭德纲","coverImg":"http://img/a.jpg",
       "playCnt":1561000000,"songTotal":85,"finished":1},
      {"albumId":2,"albumName":"第二本","artistName":"","coverImg":"//img/b.jpg","playCnt":10,"songNum":3,"finished":0}
    ]}}
    """.trimIndent()

    @Test fun categoryParsesTotalAndMaxPage() {
        val p = KuwoCategoryParser.parse(catBody, page = 1, pageSize = 20, classifyId = 0L, sourceId = "kuwo")
        assertEquals(40799L, p.total)
        assertEquals(1, p.page)
        // ceil(40799/20) = 2040 —— 老路径没读 total，所以永远没有第二页
        assertEquals(2040, p.maxPage)
        assertEquals(2, p.books.size)
    }

    @Test fun categoryMapsFields() {
        val p = KuwoCategoryParser.parse(catBody, 1, 20, 0L, "kuwo")
        val b = p.books.first()
        assertEquals(6579253L, b.albumId)
        assertEquals("郭德纲对口相声全集", b.title)
        assertEquals("郭德纲", b.author)
        assertEquals(85L, b.trackCount)
        assertEquals(1561000000L, b.playCount)
        assertTrue(b.isFinished == true)
        assertEquals("kuwo://album/6579253", b.bookUrl)
        assertEquals("kuwo", b.sourceId)
        // 协议相对封面要补 https:
        assertEquals("https://img/b.jpg", p.books[1].coverUrl)
    }

    @Test fun categoryTinyClassifyStillHasOnePage() {
        val p = KuwoCategoryParser.parse("""{"data":{"total":4,"data":[]}}""", 1, 20, 1L, "kuwo")
        assertEquals(4L, p.total)
        assertEquals(1, p.maxPage)
    }

    @Test fun categoryBadBodyIsEmptyNotCrash() {
        val p = KuwoCategoryParser.parse("not json", 2, 20, 0L, "kuwo")
        assertEquals(0, p.books.size)
        assertEquals(0, p.maxPage)
        assertEquals(2, p.page)
    }

    @Test fun categoryRequestUsesPnRnAndClassifyId() = runBlocking {
        val net = FakeNet { url ->
            if (url.contains("filter/albums")) FetchOutcome.Ok(200, catBody) else null
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        kw.categoryAlbums(classifyId = 0L, page = 3, pageSize = 40)
        val u = net.seen.single()
        assertTrue(u.contains("pn=3"), u)
        assertTrue(u.contains("rn=40"), u)
        assertTrue(!u.contains("classifyId"), "classifyId=0 表示全站，不该出现在 query 里: $u")

        net.seen.clear()
        kw.categoryAlbums(classifyId = 12L, page = 1, pageSize = 20)
        assertTrue(net.seen.single().contains("classifyId=12"))
    }

    // ---------------- B站：备选地址 ----------------

    private val dash = """
    {"code":0,"data":{"dash":{"audio":[
      {"baseUrl":"https://upos-a.bilivideo.com/p.m4s","bandwidth":192000,
       "backupUrl":["https://upos-b.bilivideo.com/p.m4s","https://upos-c.bilivideo.com/p.m4s"]},
      {"baseUrl":"https://upos-a.bilivideo.com/q.m4s","bandwidth":65556,
       "backup_url":["https://upos-d.bilivideo.com/q.m4s"]}
    ]}}}
    """.trimIndent()

    @Test fun biliPickerKeepsBackupsInOrder() {
        val t = BilibiliAudioPicker.pick(obj(dash))
        assertNotNull(t)
        assertEquals(192000L, t.bandwidth)
        assertEquals(
            listOf(
                "https://upos-a.bilivideo.com/p.m4s",
                "https://upos-b.bilivideo.com/p.m4s",
                "https://upos-c.bilivideo.com/p.m4s",
            ),
            t.candidates(),
        )
    }

    @Test fun biliLargeThreshold() {
        assertTrue(BilibiliAudioPicker.isLarge(297_714_079L))     // 真机那集
        assertTrue(!BilibiliAudioPicker.isLarge(-1L))             // 量不到不算大
        assertTrue(!BilibiliAudioPicker.isLarge(12_291_942L))     // 普通集
    }

    /** 主地址 HEAD 403 → 换 backupUrl 的第一条；并且所有请求都带 Origin */
    @Test fun biliFallsBackToBackupOnPrimary403() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("x/player/playurl") -> FetchOutcome.Ok(200, dash)
                url.contains("upos-a.bilivideo.com/p.m4s") -> FetchOutcome.Failed("HTTP", "status=403")
                url.contains("upos-b.bilivideo.com/p.m4s") -> FetchOutcome.Ok(200, "", emptyMap(), 12_291_942L)
                else -> null
            }
        }
        val bili = BilibiliSource(fetcher = net, throttle = throttle0())
        val a = bili.audioExtractor().extract("bilibili://play/117657592/43812261")
        assertEquals("https://upos-b.bilivideo.com/p.m4s", a.url)
        val h = net.headers["https://upos-b.bilivideo.com/p.m4s"].orEmpty()
        assertEquals("https://www.bilibili.com", h["Origin"], "缺 Origin 是 403 的可疑因素之一")
        assertEquals("https://www.bilibili.com/", h["Referer"])
    }

    /** 平台不支持 HEAD（返回 null）时不能卡住：直接给主 URL */
    @Test fun biliWorksWhenHeadUnsupported() = runBlocking {
        val net = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome =
                if (url.contains("x/player/playurl")) FetchOutcome.Ok(200, dash)
                else FetchOutcome.Failed("NoRoute", url)
        }
        val bili = BilibiliSource(fetcher = net, throttle = throttle0())
        assertEquals("https://upos-a.bilivideo.com/p.m4s",
            bili.audioExtractor().extract("bilibili://play/1/2").url)
    }

    // ---------------- 跨源报错 ----------------

    @Test fun ximalayaRejectsForeignSourceUrl() = runBlocking {
        val net = FakeNet { null }
        val src = XimalayaOpenSource(fetcher = net, throttle = throttle0())
        val err = runCatching {
            src.audioExtractor().extract("https://www.kuwo.cn/play_detail/228908")
        }.exceptionOrNull()
        assertNotNull(err)
        // ParseFailed 是 data class(reason)，RuntimeException 的 message 是 null —— 断言 reason
        val pf = err as? SourceErrors.ParseFailed
        assertNotNull(pf, "必须是 ParseFailed，实际: " + err)
        assertTrue(pf.reason.contains("kuwo.cn"), "必须点名是哪个源: " + pf.reason)
        assertTrue(net.seen.isEmpty(), "跨源地址不该发出任何请求")
    }
}
