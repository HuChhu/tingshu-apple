package com.local.audiobook.core

import com.local.audiobook.core.engine.QingtingSource
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlin.system.measureTimeMillis

/**
 * 蜻蜓详情出全部节目（2026-11-29，用户实测「只出 1 集」）。
 * 以前只读 capi/channel 的 latest_program（只有最新一条）。现在三条路：
 *   ① webapi.qtfm.cn 分页（全量，capi 的 data.v 当 version）→ 假 fetcher 模拟 310 条 11 页；
 *   ② 频道页 HTML 的 window.__initStores（只前 30）→ 本地 fixture：一份实测的移动 UA 页面（VChannelStore 形态），
 *      一份手造桌面形态（AlbumStore.plist，故意塞花括号 / 转义引号 / 同名变量，验花括号配平截取）；
 *   ③ latest_program。全部不联网。
 */
class QingtingDetailTest {

    /**
     * 假接口：capi 给固定 JSON；webapi 按 page_index 交给 [web]（null = 不模拟，返回 404）；
     * 频道页给构造时指定的结果；记下每次请求的地址和 UA。
     */
    private class Fake(
        var page: FetchOutcome,
        private val capi: String = CAPI,
        private val web: ((Int) -> FetchOutcome)? = null,
    ) : JsonFetcher {
        val calls = ArrayList<Pair<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            calls.add(url to (headers["User-Agent"] ?: ""))
            val pageIdx = Regex("page_index=(\\d+)").find(url)?.groupValues?.get(1)?.toInt()
            return when {
                url.contains("capi/channel/") -> FetchOutcome.Ok(200, capi)
                url.contains("webapi.qtfm.cn") -> web?.invoke(pageIdx ?: 0) ?: FetchOutcome.Failed("404", "Not Found")
                url.contains("www.qtfm.cn/channels/") -> page
                else -> FetchOutcome.Failed("404", "unexpected " + url)
            }
        }
    }

    private fun source(fake: Fake, throttle: RequestThrottle = RequestThrottle(0L, { 0L }), now: () -> Long = { 0L }) =
        QingtingSource(fake, throttle, now)

    private fun fixture(name: String): FetchOutcome =
        FetchOutcome.Ok(200, File("fixtures/" + name).readText())

    @Test
    fun mobilePageGivesEveryProgramInPageOrder() = runBlocking {
        val fake = Fake(fixture("qtfm-channel-407910-mobile.html"))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/407910", true, false, NeverCancelled)
        }
        // 改前只有 latest_program 那 1 条；改后是页面里的全部 6 条，顺序按页面
        assertEquals(6, d.episodes.size)
        assertEquals(listOf(18310540L, 18310490L, 18252863L, 18214371L, 18180991L, 18179106L), d.episodes.map { it.trackId })
        assertEquals("vol.06 你永远不知道，你的同事在做的副业是工资的几倍！", d.episodes[0].title)
        assertEquals("qtfm://play/407910/18310540", d.episodes[0].url)
        assertEquals((1..6).toList(), d.episodes.map { it.index })
        assertEquals(2578_000L, d.episodes[0].durationMs, "duration 秒 → 毫秒")
        assertEquals("https://img.qtfm.cn/cover.png", d.episodes[0].coverUrl)
        assertTrue(d.episodes.all { it.playable }, "播放权限由签名重定向那头判，这里一律放行")
        // 书本身还是来自 capi；总数信页面的 programs.total
        assertEquals("中年少女坦白局", d.book.title)
        assertEquals("主播甲", d.book.author)
        assertEquals(6L, d.book.trackCount)
        // 频道页必须用移动 UA：桌面 UA 给的是 AlbumStore 形态
        val page = fake.calls.first { it.first.contains("www.qtfm.cn") }
        assertEquals(QingtingSource.MOBILE_UA, page.second)
        assertEquals(2, fake.calls.size, "capi + 频道页，各一次")
    }

    @Test
    fun fullPagesGiveEveryProgramInOrder() = runBlocking {
        val fake = Fake(page = FetchOutcome.Ok(200, "<html></html>"), capi = CAPI_WITH_V, web = { pg -> FetchOutcome.Ok(200, webPage(pg)) })
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled)
        }
        // 310 集频道：频道页 HTML 只嵌 30 条，loadFullPages=true 必须走 webapi 分页拿全
        assertEquals(310, d.episodes.size)
        assertEquals((1..310).map { 100_000L + it }, d.episodes.map { it.trackId }, "顺序 = 接口给定顺序（第 1 页在前，页内顺序不变）")
        assertEquals((1..310).toList(), d.episodes.map { it.index }, "跨页 index 连续")
        assertEquals("qtfm://play/496717/100001", d.episodes[0].url)
        assertEquals("第1期", d.episodes[0].title)
        assertEquals(600_000L, d.episodes[0].durationMs)
        assertEquals(310L, d.book.trackCount, "拿全时总数 = total")
        val webCalls = fake.calls.filter { it.first.contains("webapi.qtfm.cn") }
        assertEquals(11, webCalls.size, "capi 之外：11 页 webapi")
        assertTrue(webCalls.all { it.first.contains("version=abc123") }, "version 必须带 capi 的 data.v")
        assertTrue(fake.calls.none { it.first.contains("www.qtfm.cn/channels/") }, "webapi 拿到了就不再抓频道页")
        assertEquals(12, fake.calls.size)
    }

    @Test
    fun failedSecondPageKeepsOnlyWhatWasLoaded() = runBlocking {
        // 第 2 页失败：后面的页即便拿到了也不能拼进来（中间有洞），列表在第 1 页末尾截断；总数诚实显示实际条数
        val fake = Fake(
            page = FetchOutcome.Ok(200, "<html></html>"),
            capi = CAPI_WITH_V,
            web = { pg -> if (pg == 2) FetchOutcome.Failed("HTTP", "status=500") else FetchOutcome.Ok(200, webPage(pg)) },
        )
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled)
        }
        assertEquals(30, d.episodes.size)
        assertEquals((1..30).map { 100_000L + it }, d.episodes.map { it.trackId })
        assertEquals((1..30).toList(), d.episodes.map { it.index })
        assertEquals(30L, d.book.trackCount, "只拿到一部分：min(total, 实际条数)")
    }

    @Test
    fun previewTakesOnlyTheFirstPageWithRealTotal() = runBlocking {
        // loadFullPages=false 是「先出首屏」那一跳：只打 1 次 webapi，30 条 + 真实总数（不钳），其余页等 true 再翻
        val fake = Fake(page = FetchOutcome.Ok(200, "<html></html>"), capi = CAPI_WITH_V, web = { pg -> FetchOutcome.Ok(200, webPage(pg)) })
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/496717", true, false, NeverCancelled)
        }
        assertEquals(30, d.episodes.size, "首屏只有第 1 页")
        assertEquals((1..30).map { 100_000L + it }, d.episodes.map { it.trackId })
        assertEquals((1..30).toList(), d.episodes.map { it.index })
        assertEquals(310L, d.book.trackCount, "首屏总数 = 接口的 total，不能钳到 30")
        assertEquals(2, fake.calls.size, "capi + webapi 第 1 页，仅此两次")
        assertTrue(fake.calls.none { it.first.contains("www.qtfm.cn/channels/") })
    }

    @Test
    fun webApiFailureFallsBackToChannelPage() = runBlocking {
        // P2：webapi 第 1 页就失败（500）→ 退回频道页 HTML，而不是整本只剩 latest_program
        val fake = Fake(
            page = fixture("qtfm-channel-407910-mobile.html"),
            capi = CAPI_WITH_V,
            web = { _ -> FetchOutcome.Failed("HTTP", "status=500") },
        )
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled)
        }
        assertEquals(6, d.episodes.size, "退回 HTML：页面内嵌 6 条")
        assertEquals(18310540L, d.episodes[0].trackId)
        assertEquals(6L, d.book.trackCount, "全量模式下只拿到 HTML 的 6 条：总数 = min(HTML 的 total 6, 实际 6)")
        assertTrue(fake.calls.any { it.first.contains("www.qtfm.cn/channels/") }, "webapi 失败后必须抓频道页")
    }

    @Test
    fun forbiddenPageStopsRemainingPagesAndBacksOff() = runBlocking {
        // 第 2 页 403：限速器退避；还没发的页（3..11）不再发；结果 = 第 1 页 30 条；60 秒内下一次详情直接走 HTML
        val throttle = RequestThrottle(0L, { 0L })
        val fake = Fake(
            page = fixture("qtfm-channel-407910-mobile.html"),
            capi = CAPI_WITH_V,
            web = { pg -> if (pg == 2) FetchOutcome.Failed("HTTP", "status=403 Forbidden") else FetchOutcome.Ok(200, webPage(pg)) },
        )
        val s = source(fake, throttle)
        val d = withTimeout(10_000) {
            s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled)
        }
        assertEquals(30, d.episodes.size, "第 2 页缺席，列表在第 1 页末尾截断")
        assertEquals(30L, d.book.trackCount)
        assertEquals(2, fake.calls.count { it.first.contains("webapi.qtfm.cn") }, "只发了第 1、2 页：3..11 在退避期内不再发")
        assertTrue(throttle.isBackingOff, "403 必须触发限速器退避")
        // 第二次详情（时钟不动 = 仍在 60 秒冷静期）：webapi 一次都不发，直接退回 HTML
        val d2 = withTimeout(10_000) {
            s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled)
        }
        assertEquals(6, d2.episodes.size, "退避期内退回频道页 HTML")
        assertEquals(2, fake.calls.count { it.first.contains("webapi.qtfm.cn") }, "退避期内不再碰 webapi")
    }

    @Test
    fun forbiddenPageReturnsFastWithoutIdleWaiting() = runBlocking {
        // 以前每页一个协程直接进 runBulk 排队：403 之后闸内等待变 1 秒，第 3..11 页每页都要空等 1 秒才被跳过（≈ 8 秒）。
        // 现在 3 个 worker 领页，退避一命中就不再进闸：整本 < 3 秒、只发 ≤ 4 个请求。
        // 时钟不动 = 退避永不过期（本用例只验「快」）；minIntervalMs=1000 让惩罚期的闸内等待是真实的 1 秒。
        val throttle = RequestThrottle(minIntervalMs = 1_000L, clock = { 0L })
        val fake = Fake(
            page = FetchOutcome.Ok(200, "<html></html>"),
            capi = CAPI_WITH_V,
            web = { pg -> if (pg == 2) FetchOutcome.Failed("HTTP", "status=403 Forbidden") else FetchOutcome.Ok(200, webPage(pg)) },
        )
        val s = source(fake, throttle)
        val elapsed = measureTimeMillis {
            val d = withTimeout(10_000) { s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled) }
            assertEquals(30, d.episodes.size, "第 2 页缺席，列表在第 1 页末尾截断")
            assertEquals(30L, d.book.trackCount)
        }
        val webCalls = fake.calls.count { it.first.contains("webapi.qtfm.cn") }
        assertTrue(webCalls in 2..4, "只发第 1、2 页，最多加上 403 时已在飞的两页，实测 " + webCalls)
        assertTrue(elapsed < 3_000, "403 后不能逐页空等，实测 " + elapsed + "ms")
    }

    @Test
    fun backoffRecoversAfterSixtyOneSeconds() = runBlocking {
        // 退避 60 秒：拨时钟 +61 秒后下一次详情重新走 webapi，并拿全 310 条
        var now = 0L
        var failPage2 = true
        val fake = Fake(
            page = FetchOutcome.Ok(200, "<html></html>"),
            capi = CAPI_WITH_V,
            web = { pg -> if (pg == 2 && failPage2) FetchOutcome.Failed("HTTP", "status=403 Forbidden") else FetchOutcome.Ok(200, webPage(pg)) },
        )
        val throttle = RequestThrottle(1_000L, { now })
        val s = source(fake, throttle) { now }
        val first = withTimeout(10_000) { s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled) }
        assertEquals(30, first.episodes.size)
        assertTrue(throttle.isBackingOff, "403 后限速器在退避")
        val callsAfterFirst = fake.calls.count { it.first.contains("webapi.qtfm.cn") }
        // 时钟还在退避期内：webapi 一次都不发（这里给它一个 HTML 页，证明走的是兜底）
        fake.page = FetchOutcome.Ok(200, File("fixtures/qtfm-channel-407910-mobile.html").readText())
        val second = withTimeout(10_000) { s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled) }
        assertEquals(6, second.episodes.size, "退避期内退回频道页 HTML")
        assertEquals(callsAfterFirst, fake.calls.count { it.first.contains("webapi.qtfm.cn") })
        // 拨快 61 秒：限速器惩罚与 webapi 冷静期一起过期 → 重新走 webapi，这次 403 不再出现 → 全量
        now += 61_000L
        failPage2 = false
        val third = withTimeout(10_000) { s.bookDetail("https://m.qtfm.cn/channels/496717", true, true, NeverCancelled) }
        assertEquals(310, third.episodes.size, "恢复后拿全")
        assertEquals(310L, third.book.trackCount)
        assertEquals(callsAfterFirst + 11, fake.calls.count { it.first.contains("webapi.qtfm.cn") }, "恢复后重新打 11 页")
        assertFalse(throttle.isBackingOff, "惩罚期已过")
    }

    @Test
    fun firstBrokenInitStoresCandidateIsSkipped() = runBlocking {
        // 第一个 window.__initStores 是被截断的坏对象：解析失败要继续试后面的候选，不能直接放弃
        val html = "<script>window.__initStores = {broken json; </script>" +
            "<script>window.__initStores = {\"VChannelStore\":{\"programs\":{\"total\":1," +
            "\"items\":[{\"programId\":9,\"title\":\"第二条候选\",\"duration\":10}]}}}};</script>"
        val fake = Fake(page = FetchOutcome.Ok(200, html))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/407910", true, false, NeverCancelled)
        }
        assertEquals(listOf(9L), d.episodes.map { it.trackId })
        assertEquals("第二条候选", d.episodes[0].title)
        assertEquals(10_000L, d.episodes[0].durationMs)
        assertEquals(1L, d.book.trackCount)
    }

    @Test
    fun desktopShapePlistAndTrickyStringsAreParsed() = runBlocking {
        val fake = Fake(fixture("qtfm-channel-desktop-shape.html"))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/123", true, false, NeverCancelled)
        }
        // 脏数据（没有 id）跳过，index 重排成连续的 1..n
        assertEquals(listOf(1001L, 1002L), d.episodes.map { it.trackId })
        assertEquals(listOf(1, 2), d.episodes.map { it.index })
        // 字符串里的花括号 / 转义引号 / 反斜杠不能把配平截取带偏
        assertEquals("第1集 {花括号} \"引号\" 反斜杠\\ 结尾", d.episodes[0].title)
        assertEquals(60_000L, d.episodes[0].durationMs)
        assertEquals(90_000L, d.episodes[1].durationMs)
        assertEquals(2L, d.book.trackCount, "桌面形态的总数取 album.program_count")
    }

    @Test
    fun pageWithoutStoresFallsBackToLatestProgram() = runBlocking {
        // m 站页面是 window.__initStores=undefined：不是对象字面量 → 退回 latest_program
        val fake = Fake(FetchOutcome.Ok(200, "<script>window.__initStores=undefined;</script>"))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/407910", true, false, NeverCancelled)
        }
        assertEquals(1, d.episodes.size)
        assertEquals("vol.06 最新", d.episodes[0].title)
        assertEquals(6L, d.book.trackCount, "退回时总数还是 capi 的 program_count")
    }

    @Test
    fun pageFailureFallsBackToLatestProgram() = runBlocking {
        // 频道页失败（风控 / 断网）只影响节目列表，不能让整本详情失败
        val fake = Fake(FetchOutcome.Failed("HTTP", "status=403"))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/407910", true, false, NeverCancelled)
        }
        assertEquals(1, d.episodes.size)
        assertEquals("vol.06 最新", d.episodes[0].title)
    }

    @Test
    fun previewWithoutEpisodesSkipsTheChannelPage() = runBlocking {
        val fake = Fake(FetchOutcome.Ok(200, "<html></html>"))
        val d = withTimeout(10_000) {
            source(fake).bookDetail("https://m.qtfm.cn/channels/407910", false, false, NeverCancelled)
        }
        assertTrue(d.episodes.isEmpty())
        assertEquals(6L, d.book.trackCount)
        assertEquals(1, fake.calls.size, "loadEpisodes=false 只要书头：只打 capi，不抓频道页")
    }

    @Test
    fun declaresMultipleEpisodePages() {
        assertTrue(source(Fake(FetchOutcome.Ok(200, ""))).capabilities.multipleEpisodePages)
    }

    private companion object {
        /** i.qtfm.cn/capi/channel/407910 的精简形态：latest_program 是字符串（实测如此）；没有 v → 不走 webapi */
        const val CAPI: String = """{"ret":0,"data":{"id":407910,"title":"中年少女坦白局",""" +
            """"cover":"https://img.qtfm.cn/cover.png","description":"测试简介","program_count":6,""" +
            """"playcount":"5289","finished":0,"podcasters":[{"nick_name":"主播甲"}],""" +
            """"latest_program":"vol.06 最新"}}"""

        /** 496717 形态：带 v（频道版本号，webapi 必需），program_count=310 */
        const val CAPI_WITH_V: String = """{"ret":0,"data":{"id":496717,"v":"abc123","title":"测试频道",""" +
            """"cover":"https://img.qtfm.cn/cover.png","description":"测试简介","program_count":310,""" +
            """"playcount":"5289","finished":0,"podcasters":[{"nick_name":"主播甲"}],""" +
            """"latest_program":"最新一期"}}"""

        /** webapi 一页：programId = 100000 + 全局序号，方便断言顺序 */
        fun webPage(page: Int, total: Int = 310, pageSize: Int = 30): String {
            val from = (page - 1) * pageSize
            val n = minOf(pageSize, total - from)
            val items = (0 until n).joinToString(",") { k ->
                val id = from + k + 1
                """{"programId":${100_000 + id},"title":"第${id}期","duration":600,""" +
                    """"updateTime":"2026-11-06T06:37:53.000Z","isFree":false,"fee":0,"playCount":"15","saleStatus":"free"}"""
            }
            return """{"total":${total},"pageIndex":${page},"pageSize":${pageSize},"programs":[${items}]}"""
        }
    }
}
