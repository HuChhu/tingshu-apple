package com.local.audiobook.core

import com.local.audiobook.core.engine.SearchEngine
import com.local.audiobook.core.engine.WebSearchBudget
import com.local.audiobook.core.engine.XimalayaOpenSource
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals

/**
 * 详情「先出首屏」的总集数语义（2026-11-29）。
 *
 * loadFullPages=false 是 Swift 先出首屏的那一跳：只拉第 1 页。以前把 trackCount 钳到已加载条数，
 * 310 集的书头部显示「共 20 集」，后续翻页也按 20 收口。现在首屏给接口报的真实总数；
 * loadFullPages=true（翻完）保持钳到实际拿到的条数。假接口：totalCount=310、每页 20 条，不联网。
 */
class DetailPreviewTest {

    /** 假接口：带 pageId 的是 mobwsa 曲目页，其它是专辑信息 */
    private class PagedFetcher(private val total: Int = 310, private val pageSize: Int = 20) : JsonFetcher {
        val calls = ArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.add(url)
            val page = Regex("pageId=(\\d+)").find(url)?.groupValues?.get(1)?.toInt()
            if (page == null) {
                return FetchOutcome.Ok(200, """{"data":{"albumPageMainInfo":{""" +
                    """"albumTitle":"测试专辑","anchorName":"主播","shortIntro":"这是一段足够长的简介文字","isFinished":2}}}""")
            }
            val pages = (total + pageSize - 1) / pageSize
            val from = (page - 1) * pageSize
            val n = minOf(pageSize, total - from)
            val items = (0 until n).joinToString(",") { k ->
                val id = from + k + 1
                """{"trackId":${id},"title":"第${id}集","playUrl64":"https://a.xmcdn.com/${id}.mp3","duration":600}"""
            }
            return FetchOutcome.Ok(200, """{"list":[${items}],"totalCount":${total},"maxPageId":${pages}}""")
        }
    }

    private fun openSource(f: PagedFetcher) = XimalayaOpenSource(f, RequestThrottle(0L, { 0L }))

    private fun loginSource(f: PagedFetcher) = SearchEngine(
        fetcher = f,
        throttle = RequestThrottle(0L, { 0L }),
        budget = WebSearchBudget(now = { 0L }),
        nowMs = { 0L },
    )

    @Test
    fun openPreviewKeepsRealTotalCount() = runBlocking {
        val f = PagedFetcher()
        val d = withTimeout(10_000) {
            openSource(f).bookDetail("https://www.ximalaya.com/album/1", true, false, NeverCancelled)
        }
        assertEquals(20, d.episodes.size, "首屏只有第 1 页")
        assertEquals(310L, d.book.trackCount, "首屏不能把总数钳到已加载条数")
        assertEquals(2, f.calls.size, "专辑信息 + 第 1 页")
    }

    @Test
    fun openFullPagesLoadEverythingAndClampToLoaded() = runBlocking {
        val f = PagedFetcher()
        val d = withTimeout(10_000) {
            openSource(f).bookDetail("https://www.ximalaya.com/album/1", true, true, NeverCancelled)
        }
        assertEquals(310, d.episodes.size)
        assertEquals(310L, d.book.trackCount)
        assertEquals((1..310).toList(), d.episodes.map { it.index }, "跨页 index 连续")
        assertEquals(17, f.calls.size, "专辑信息 + 16 页")
    }

    @Test
    fun loginPreviewKeepsRealTotalCount() = runBlocking {
        val f = PagedFetcher()
        val d = withTimeout(10_000) {
            loginSource(f).bookDetail("https://www.ximalaya.com/album/1", true, false, NeverCancelled)
        }
        assertEquals(20, d.episodes.size)
        assertEquals(310L, d.book.trackCount, "免登录通道首屏：总数 = totalCount")
        assertEquals(1, f.calls.size, "只探第 1 页")
    }

    @Test
    fun loginFullPagesLoadEverythingAndClampToLoaded() = runBlocking {
        val f = PagedFetcher()
        val d = withTimeout(10_000) {
            loginSource(f).bookDetail("https://www.ximalaya.com/album/1", true, true, NeverCancelled)
        }
        assertEquals(310, d.episodes.size)
        assertEquals(310L, d.book.trackCount)
        assertEquals(17, f.calls.size, "探 1 页 + 再拉 16 页")
    }
}
