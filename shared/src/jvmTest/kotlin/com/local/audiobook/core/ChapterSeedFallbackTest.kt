package com.local.audiobook.core

import com.local.audiobook.core.engine.AudioUrlHeaders
import com.local.audiobook.core.engine.XimalayaOpenSource
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * S2：章节加载的两个回归。
 *
 * 1) mobile/v1 第 1 页失败时，必须用并发拿到的 mobwsa 种子页兜底（至少前 20 集能播），
 *    以前会返回空章节列表，用户看到「这本书没有章节」。
 * 2) 跨页 trackId 去重：服务端重复返回某页 / 翻页期间改专辑时，列表不能出现重复集。
 */
class ChapterSeedFallbackTest {

    private fun openSource(fetcher: JsonFetcher) =
        XimalayaOpenSource(fetcher, RequestThrottle(0L, { 0L }))

    private val albumJson = """{"data":{"albumPageMainInfo":{"albumTitle":"ce-shi","anchorName":"a","shortIntro":"intro-intro-intro-intro","isFinished":2}}}"""

    /** mobwsa 种子页：20 条、带 playUrl64 */
    private fun seedPage(total: Int = 200): String {
        val items = (1..20).joinToString(",") { id ->
            """{"trackId":$id,"title":"t$id","playUrl64":"https://a.xmcdn.com/$id.mp3","duration":600}"""
        }
        return """{"ret":0,"totalCount":$total,"maxPageId":10,"list":[$items]}"""
    }

    /** mobile/v1 某一页：不带 playUrl */
    private fun v1Page(from: Int, count: Int, total: Int): String {
        val items = (0 until count).joinToString(",") { k ->
            val id = from + k
            """{"trackId":$id,"title":"t$id","duration":600}"""
        }
        return """{"data":{"list":[$items],"totalCount":$total,"maxPageId":2}}"""
    }

    @Test
    fun firstPageFailureFallsBackToMobwsaSeed() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> FetchOutcome.Failed("Http502", "bad gateway")
                url.contains("mobile/playlist/album/page") -> FetchOutcome.Ok(200, seedPage())
                else -> FetchOutcome.Failed("Http404", "")
            }
        }
        val d = openSource(fetcher).bookDetail("https://www.ximalaya.com/album/123", true, true)
        assertEquals(20, d.episodes.size, "首页失败时必须用种子页兜底，不能返回空章节")
        assertTrue(d.episodes.all { AudioUrlHeaders.isPlayableAudio(it.url) }, "兜底页必须带可播直链")
        assertEquals(1, d.episodes.first().index, "序号从 1 开始")
        assertEquals(20, d.episodes.last().index, "序号连续")
    }

    @Test
    fun duplicateTrackIdsAcrossPagesAreDropped() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> {
                    val page = Regex("pageId=(\\d+)").find(url)?.groupValues?.get(1)?.toInt() ?: 1
                    if (page == 1) FetchOutcome.Ok(200, v1Page(1, 200, 390))
                    else FetchOutcome.Ok(200, v1Page(191, 200, 390))
                }
                url.contains("mobile/playlist/album/page") -> FetchOutcome.Ok(200, seedPage())
                else -> FetchOutcome.Failed("Http404", "")
            }
        }
        val d = openSource(fetcher).bookDetail("https://www.ximalaya.com/album/123", true, true)
        val ids = d.episodes.map { it.trackId }
        assertEquals(ids.distinct().size, ids.size, "章节列表不能出现重复 trackId")
        assertEquals(390, d.episodes.size, "200 + 200 重叠 10 条 = 390")
        val idx = d.episodes.map { it.index }
        assertEquals(idx.sorted(), idx, "去重后序号仍单调递增")
    }
}
