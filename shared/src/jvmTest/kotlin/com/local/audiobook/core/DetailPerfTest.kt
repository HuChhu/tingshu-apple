package com.local.audiobook.core

import com.local.audiobook.core.engine.XimalayaOpenSource
import com.local.audiobook.core.net.KtorJsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import io.ktor.client.HttpClient
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.HttpTimeout
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 详情提速 + 官方主推封面（2026-11-29）。
 *
 * 背景：用户反馈「点一下专辑不会立马加载成功」「首页每个分区第一本没有海报」。
 * 改动：专辑信息与曲目第 1 页并发；主搜与官方主推并发；主推那条多打一次专辑信息拿封面/主播。
 * 这里的断言都是「改前会红」的：改前 author 为空、coverUrl 是恒 404 的地址。
 * 全部打真实接口，必须套 withTimeout（死锁类问题不许把 CI 挂死）。
 */
class DetailPerfTest {
    private fun source(): XimalayaOpenSource = XimalayaOpenSource(
        fetcher = KtorJsonFetcher(HttpClient(CIO) { install(HttpTimeout) { requestTimeoutMillis = 30_000 } }),
        throttle = RequestThrottle(1000L, { System.currentTimeMillis() }),
    )

    @Test
    fun detailLoadsEveryEpisodeAndIsFast() = runBlocking {
        val s = source()
        val t0 = System.currentTimeMillis()
        val d = withTimeout(30_000L) {
            s.bookDetail("https://www.ximalaya.com/album/77615573", true, true, NeverCancelled)
        }
        val ms = System.currentTimeMillis() - t0
        println("DETAIL 77615573 eps=" + d.episodes.size + " trackCount=" + d.book.trackCount + " ms=" + ms)
        // 「在暴雪时分」是完结专辑，当前 67 集。关键是「拿到全部」而不是恰好等于 67：
        // 条数必须等于接口报的总数，不能像以前那样只给前 30 集。
        assertTrue(d.episodes.size >= 60, "episodes=" + d.episodes.size)
        assertEquals(d.episodes.size.toLong(), d.book.trackCount)
        assertEquals(d.episodes.size, d.episodes.map { it.index }.distinct().size)
        // 并发后应该比原来的 1.4 秒更快。CI 是共享 runner，跨洋网络偶发抖动；
        // 15 秒仍远低于「串行 40 页 × 1 秒」的旧实现（>40s），不会把性能回归放过去
        assertTrue(ms < 15_000L, "detail took " + ms + "ms")
        // 封面 / 主播：详情页头部立刻显示的就是这些
        assertEquals("边江工作室", d.book.author)
        assertTrue(d.book.coverUrl.startsWith("https://"), "cover=" + d.book.coverUrl)
        assertFalse(d.book.intro.isBlank())
    }

    @Test
    fun officialPickCarriesCoverAndAuthor() = runBlocking {
        val s = source()
        val t0 = System.currentTimeMillis()
        val r = withTimeout(30_000L) { s.search("在暴雪时分", 1) }
        val ms = System.currentTimeMillis() - t0
        val first = assertNotNull(r.books.firstOrNull(), "no results")
        println("SEARCH page1 ms=" + ms + " first=" + first.albumId + " author=" + first.author + " cover=" + first.coverUrl.take(90))
        // 官方主推（suggest 池的那一条）必须排在第一位
        assertEquals(77615573L, first.albumId)
        assertFalse(first.author.isBlank(), "official pick has no author")
        assertTrue(first.coverUrl.startsWith("https://"), "official pick cover=" + first.coverUrl)
        assertFalse(first.coverUrl.contains("fdfs.xmcdn.com"), "dead cover url: " + first.coverUrl)
        assertTrue(first.title.isNotBlank())
    }

    @Test
    fun secondPageHasNoOfficialPick() = runBlocking {
        val s = source()
        val r = withTimeout(30_000L) { s.search("在暴雪时分", 2) }
        // 只在第一页补 suggest；第二页不该出现那条官方主推
        assertTrue(r.books.none { it.albumId == 77615573L }, "official pick leaked to page 2")
        assertEquals(2, r.page)
    }
}
