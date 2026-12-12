package com.local.audiobook.core

import com.local.audiobook.core.engine.XimalayaDownloadLevel
import com.local.audiobook.core.engine.XimalayaDownloadPlanner
import com.local.audiobook.core.engine.XimalayaDownloadQualityList
import com.local.audiobook.core.engine.XimalayaDownloadQualityParser
import com.local.audiobook.core.engine.XimalayaDownloadSource
import com.local.audiobook.core.engine.XimalayaDownloader
import com.local.audiobook.core.engine.XimalayaByteSource
import com.local.audiobook.core.engine.XimalayaDownloadSink
import com.local.audiobook.core.engine.QualityLevel
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 喜马下载（2026-12-03）：档位清单解析 / 档位→地址映射 / 流式落盘校验。
 *
 * 黄金数据来自本机实测（task-72）：
 *  · trackId=2015326 → 0 标准 853043B、1 高清 1681400B
 *  · trackId=666248221 → 额外 2 超高 10844770B 且 hasAuthorized=false
 *  · playpage 真实 type：66KMNAC / 128KMP3 / M4A_64 / MP3_64 / M4A_24 / MP3_32 / 32KMNAC
 */
class XimalayaDownloadTest {

    private val encProbe =
        "erUmHHfIZDbHCavIdUK4N68Qx0K8W1DmGI1d4AogziwyrpeP2AJSNrrLkY6_PFdopwKKcrzYg1FhBkLWxZ5FDYeYZyV3TJDUz0aKoRAREhMUFRYXGBkaGxwdHh8"
    private val decProbe = "https://aod.cos.tx.xmcdn.com/group1/M00/AB/12/track.m4a?buy_key=abc&sign=def"

    private class FakeNet(private val answer: (String) -> FetchOutcome?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val headers = java.util.concurrent.ConcurrentHashMap<String, Map<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url); this.headers[url] = headers
            return answer(url) ?: FetchOutcome.Failed("NoRoute", url)
        }
    }

    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })
    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject
    private fun cookieOf(c: String?) = object : CookieProvider {
        override suspend fun cookie(): String? = c
        override suspend fun refresh() {}
    }

    private val qualityJson = """
    {"msg":"0","ret":0,"data":[
      {"desc":"流量消耗少","fileSize":853043,"hasAuthorized":true,"qualityLevel":0,"qualityName":"标准音质"},
      {"desc":"更高品质","fileSize":1681400,"hasAuthorized":true,"qualityLevel":1,"qualityName":"高清音质"}
    ]}
    """.trimIndent()

    // ---------------- 档位清单 ----------------

    @Test fun parsesProvidedLevelsAndFillsMissingOnes() {
        val levels = XimalayaDownloadQualityParser.parse(obj(qualityJson))
        assertEquals(4, levels.size, "固定 0..3 四档")
        assertEquals("标准音质", levels[0].qualityName)
        assertEquals(853043L, levels[0].fileSize)
        assertTrue(levels[0].hasAuthorized && levels[0].provided)
        assertEquals("高清音质", levels[1].qualityName)
        // 2/3 档上游没给 → 明确标「源未提供」，而不是编一个 0 字节档
        assertTrue(!levels[2].provided && !levels[3].provided)
        assertEquals("源未提供", levels[2].qualityName)
        assertEquals(0L, levels[2].fileSize)
    }

    @Test fun vipLevelKeepsUnauthorizedFlag() {
        val json = obj(
            """{"ret":0,"data":[
                 {"fileSize":0,"hasAuthorized":true,"qualityLevel":0,"qualityName":"标准音质"},
                 {"fileSize":10844770,"hasAuthorized":false,"qualityLevel":2,"qualityName":"超高音质"}]}"""
        )
        val levels = XimalayaDownloadQualityParser.parse(json)
        assertEquals(10844770L, levels[2].fileSize)
        assertTrue(!levels[2].hasAuthorized, "没权限要如实标 false")
        assertTrue(levels[2].provided, "档位存在但没权限 ≠ 源未提供")
    }

    @Test fun errorResponseYieldsAllUnprovided() {
        val levels = XimalayaDownloadQualityParser.parse(obj("""{"ret":400,"msg":"busy"}"""))
        assertEquals(4, levels.size)
        assertTrue(levels.all { !it.provided })
    }

    @Test fun qualityListRequestShape() = runBlocking {
        val net = FakeNet { url ->
            if (url.contains("download/track/quality/list")) FetchOutcome.Ok(200, qualityJson) else null
        }
        val list = XimalayaDownloadQualityList(net, throttle0(), nowMs = { 1_733_000_000_000L })
        val levels = list.fetch(2015326L)
        assertEquals(4, levels.size)
        val url = net.seen.single()
        assertEquals(
            "https://mobile.ximalaya.com/mobile/download/track/quality/list/ts-1733000000000?trackId=2015326",
            url,
        )
        assertEquals("ting_6.7.9(GM1900,Android29)", net.headers[url].orEmpty()["User-Agent"])
    }

    // ---------------- 档位 → playpage 档位 ----------------

    @Test fun plannerMapsOfficialLevelsToRealTiers() {
        val tiers = listOf(
            QualityLevel("24k", decProbe), QualityLevel("32k", decProbe),
            QualityLevel("64k", decProbe), QualityLevel("66k", decProbe),
            QualityLevel("128k", decProbe),
        )
        assertEquals("32k", XimalayaDownloadPlanner.pick(tiers, 0)?.label)
        assertEquals("66k", XimalayaDownloadPlanner.pick(tiers, 1)?.label)
        assertEquals("128k", XimalayaDownloadPlanner.pick(tiers, 2)?.label)
        // 3 无损：源里没有 flac 档 → 明确拿不到（不拿 128k 冒充无损）
        assertNull(XimalayaDownloadPlanner.pick(tiers, 3))
    }

    @Test fun plannerLevel3AcceptsLosslessLabel() {
        val tiers = listOf(QualityLevel("128k", decProbe), QualityLevel("flac", decProbe))
        assertEquals("flac", XimalayaDownloadPlanner.pick(tiers, 3)?.label)
    }

    // ---------------- 计划组装 ----------------

    private fun playpageJson(): String =
        """{"ret":0,"trackInfo":{"isAuthorized":true,"playUrlList":[
             {"type":"32KMNAC","url":"$encProbe"},{"type":"M4A_24","url":"$encProbe"},
             {"type":"MP3_64","url":"$encProbe"},{"type":"66KMNAC","url":"$encProbe"},
             {"type":"128KMP3","url":"$encProbe"}]}}"""

    @Test fun planCombinesPlaypageUrlAndQualityMeta() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("mobile-playpage") -> FetchOutcome.Ok(200, playpageJson())
                url.contains("quality/list") -> FetchOutcome.Ok(200, qualityJson)
                else -> null
            }
        }
        val src = XimalayaDownloadSource(net, throttle0(), cookieOf("1&_token=t"), nowMs = { 1L })
        val plan = src.plan(2015326L, 1)
        assertNotNull(plan)
        assertEquals(decProbe, plan.url)
        assertEquals("高清音质", plan.qualityName)
        assertEquals(1681400L, plan.expectedBytes)
        assertEquals("66k", plan.tierLabel)
        assertTrue(plan.headers.isNotEmpty(), "音频 CDN 需要 UA")
    }

    @Test fun planReturnsNullWhenTierMissing() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("mobile-playpage") -> FetchOutcome.Ok(200, playpageJson())
                url.contains("quality/list") -> FetchOutcome.Ok(200, qualityJson)
                else -> null
            }
        }
        val src = XimalayaDownloadSource(net, throttle0(), cookieOf(null), nowMs = { 1L })
        assertNull(src.plan(2015326L, 3), "没有无损档就不能给出无损计划")
    }

    // ---------------- 流式下载 ----------------

    private class FakeSource(private val chunks: List<ByteArray>, private val declaredTotal: Long? = null) : XimalayaByteSource {
        var closed = false
        override suspend fun read(url: String, headers: Map<String, String>, onChunk: suspend (ByteArray, Int) -> Unit): Long {
            var n = 0L
            for (c in chunks) {
                onChunk(c, c.size)
                n += c.size
            }
            return declaredTotal ?: n
        }
    }

    private class MemorySink : XimalayaDownloadSink {
        val bytes = java.io.ByteArrayOutputStream()
        var closed = false
        override suspend fun write(buffer: ByteArray, offset: Int, length: Int) {
            bytes.write(buffer, offset, length)
        }
        override suspend fun close() { closed = true }
    }

    private fun plan(bytes: Long) = com.local.audiobook.core.engine.XimalayaDownloadPlan(
        trackId = 2015326L, qualityLevel = 1, qualityName = "高清音质",
        url = decProbe, headers = mapOf("User-Agent" to "x"), expectedBytes = bytes, tierLabel = "66k",
    )

    @Test fun downloaderWritesAllChunksAndReportsProgress() = runBlocking {
        val chunks = listOf(ByteArray(100) { 1 }, ByteArray(200) { 2 }, ByteArray(50) { 3 })
        val sink = MemorySink()
        val progress = ArrayList<Long>()
        val n = XimalayaDownloader(FakeSource(chunks)).download(plan(350), sink) { w, _ -> progress.add(w) }
        assertEquals(350L, n)
        assertEquals(350, sink.bytes.size())
        assertEquals(listOf(100L, 300L, 350L), progress)
        assertTrue(sink.closed, "无论成功失败都要关文件")
    }

    @Test fun downloaderRejectsTruncatedStream() = runBlocking {
        val sink = MemorySink()
        val err = assertFailsWith<SourceErrors.ParseFailed> {
            XimalayaDownloader(FakeSource(listOf(ByteArray(10)), declaredTotal = 999)).download(plan(999), sink)
        }
        assertTrue(err.reason.contains("不完整"), err.reason)
        assertTrue(sink.closed)
    }

    @Test fun downloaderRejectsLengthMismatchAgainstQualityList() = runBlocking {
        val sink = MemorySink()
        val err = assertFailsWith<SourceErrors.ParseFailed> {
            XimalayaDownloader(FakeSource(listOf(ByteArray(10)))).download(plan(20), sink)
        }
        assertTrue(err.reason.contains("体积不符"), err.reason)
    }

    @Test fun downloaderHonoursCancelToken() = runBlocking {
        val sink = MemorySink()
        val cancel = object : CancelToken { override val isCancelled = true }
        assertFailsWith<kotlinx.coroutines.CancellationException> {
            XimalayaDownloader(FakeSource(listOf(ByteArray(10)))).download(plan(10), sink, cancel)
        }
        assertTrue(sink.closed, "取消也必须关文件")
        assertEquals(0, sink.bytes.size())
    }
}
