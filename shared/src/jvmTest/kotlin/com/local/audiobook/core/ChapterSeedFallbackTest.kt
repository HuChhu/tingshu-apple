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
 * S2：章节加载的回归。
 *
 * 1) mobile/v1 第 1 页失败时，必须用并发拿到的 mobwsa 种子页兜底（至少前 20 集能播），
 *    以前会返回空章节列表，用户看到「这本书没有章节」。
 * 2) 【B3】种子兜底必须**继续翻页**（mobwsa 20/页，索引连续），不能只停在第 1 页。
 *    旧测试的 fake 对每个 pageId 都返回同一批 20 个 id，翻页与否去重后都是 20 条，
 *    所以旧断言根本测不出翻页 —— 现在 fake 按 pageId 生成不重复 id。
 * 3) 【B3】我们自己封顶（MAX_SEED_PAGES）时，**不能**把总数钳到已抓条数：
 *    1521 集只抓到 500 集时必须仍然报 1521，否则 UI 会误报「已全部加载」。
 * 4) 【B3】种子页缺 totalCount 时，用它自己的 maxPageId 决定页数（旧实现固定只翻 2 页）。
 * 5) 跨页 trackId 去重：服务端重复返回某页 / 翻页期间改专辑时，列表不能出现重复集。
 */
class ChapterSeedFallbackTest {

    private fun openSource(fetcher: JsonFetcher) =
        XimalayaOpenSource(fetcher, RequestThrottle(0L, { 0L }))

    private val albumJson = """{"data":{"albumPageMainInfo":{"albumTitle":"ce-shi","anchorName":"a","shortIntro":"intro-intro-intro-intro","isFinished":2}}}"""

    private fun pageOf(url: String): Int =
        Regex("pageId=(\\d+)").find(url)?.groupValues?.get(1)?.toInt() ?: 1

    /** mobwsa 某一页：按 pageId 生成**不重复**的 20 条（带 playUrl64）。total=null 表示上游不给 totalCount。 */
    private fun seedPageFor(page: Int, total: Int?, maxPageId: Int): String {
        val from = (page - 1) * 20 + 1
        val items = (from until from + 20).joinToString(",") { id ->
            """{"trackId":$id,"title":"t$id","playUrl64":"https://a.xmcdn.com/$id.mp3","duration":600}"""
        }
        val tc = if (total == null) "" else ""","totalCount":$total"""
        return """{"ret":0,"maxPageId":$maxPageId$tc,"list":[$items]}"""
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
    fun seedFallbackKeepsPagingThroughMobwsa() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> FetchOutcome.Failed("Http502", "bad gateway")
                url.contains("mobile/playlist/album/page") ->
                    FetchOutcome.Ok(200, seedPageFor(pageOf(url), 60, 3))
                else -> FetchOutcome.Failed("Http404", "")
            }
        }
        val d = openSource(fetcher).bookDetail("https://www.ximalaya.com/album/123", true, true)
        assertEquals(60, d.episodes.size, "种子兜底必须继续翻页：3 页 × 20 条，不能停在 20")
        assertTrue(d.episodes.all { AudioUrlHeaders.isPlayableAudio(it.url) }, "兜底页必须带可播直链")
        val idx = d.episodes.map { it.index }
        assertEquals(idx.sorted(), idx, "跨页序号必须单调递增")
        assertEquals(1, idx.first(), "序号从 1 开始")
        assertEquals(60, idx.last(), "序号连续到最后一集")
        assertEquals(60L, d.book.trackCount, "确实翻完了：总数按实际条数回填")
    }

    @Test
    fun cappedSeedFallbackKeepsUpstreamTotal() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> FetchOutcome.Failed("Http502", "bad gateway")
                url.contains("mobile/playlist/album/page") ->
                    FetchOutcome.Ok(200, seedPageFor(pageOf(url), 1521, 77))
                else -> FetchOutcome.Failed("Http404", "")
            }
        }
        val d = openSource(fetcher).bookDetail("https://www.ximalaya.com/album/123", true, true)
        assertEquals(500, d.episodes.size, "MAX_SEED_PAGES=25 → 25 × 20 = 500 集封顶")
        assertEquals(1521L, d.book.trackCount,
            "被我们自己截断时必须保留上游总数，否则 UI 会把 500 当成全书 500 集、误报已全部加载")
    }

    @Test
    fun seedFallbackUsesMaxPageIdWhenTotalMissing() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> FetchOutcome.Failed("Http502", "bad gateway")
                url.contains("mobile/playlist/album/page") ->
                    FetchOutcome.Ok(200, seedPageFor(pageOf(url), null, 3))
                else -> FetchOutcome.Failed("Http404", "")
            }
        }
        val d = openSource(fetcher).bookDetail("https://www.ximalaya.com/album/123", true, true)
        assertEquals(60, d.episodes.size, "缺 totalCount 时按 maxPageId=3 翻 3 页（旧实现固定只翻 2 页）")
    }

    @Test
    fun duplicateTrackIdsAcrossPagesAreDropped() = runBlocking {
        val fetcher = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome = when {
                url.contains("revision/album/v1/simple") -> FetchOutcome.Ok(200, albumJson)
                url.contains("mobile/v1/album/track") -> {
                    val page = pageOf(url)
                    if (page == 1) FetchOutcome.Ok(200, v1Page(1, 200, 390))
                    else FetchOutcome.Ok(200, v1Page(191, 200, 390))
                }
                url.contains("mobile/playlist/album/page") -> FetchOutcome.Ok(200, seedPageFor(1, 390, 2))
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
