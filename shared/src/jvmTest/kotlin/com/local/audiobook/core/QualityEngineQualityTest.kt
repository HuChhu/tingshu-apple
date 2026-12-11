package com.local.audiobook.core

import com.local.audiobook.core.engine.BilibiliAudioPicker
import com.local.audiobook.core.engine.KuwoSource
import com.local.audiobook.core.engine.SearchEngine
import com.local.audiobook.core.engine.WebSearchBudget
import com.local.audiobook.core.engine.XimalayaOpenSource
import com.local.audiobook.core.engine.QualityLevel
import com.local.audiobook.core.engine.QualityOptions
import com.local.audiobook.core.engine.TrackNormalizer
import com.local.audiobook.core.engine.XimalayaAudioExtractor
import com.local.audiobook.core.engine.XimalayaQualityParser
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 引擎音质档位（2026-12-01）。
 *
 * 覆盖四件事，且**每一条都钉在「失败回落」上**：
 *  1. qualityOptions 编解码：排序 / 去重 / 坏行 / 网页地址不能进面板；
 *  2. 喜马：登录态探测成功用高码率，探测失败（404/异常/无 Cookie）必须回落 baseInfo；
 *  3. 酷我：anti.s 依次试 flac → 320k → 默认，全空才报错；
 *  4. B站：dash.audio 按 bandwidth 取最高（不是第一条）。
 *
 * 【本文件的边界】全部是**离线桩**。真实账号能不能拿到 320k 必须真机验证，
 * 这里测的是「拿到了怎么用」和「拿不到怎么退」，不是「上游一定会给」。
 */
class QualityEngineQualityTest {

    // ---------------- 工具 ----------------

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject

    /** 会记录请求 URL 的桩：用来断言「打了哪个端点 / 没打哪个端点」 */
    private class RecordingFetcher(private val answer: (String) -> FetchOutcome) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url)
            return answer(url)
        }
    }

    private fun cookieOf(c: String?) = object : CookieProvider {
        override suspend fun cookie(): String? = c
        override suspend fun refresh() {}
    }

    private fun noWaitThrottle() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    // playpage 的 url 是加密串；这对常量来自参考实现生成的金向量（见 XmSignV2Test）
    private val encProbe =
        "erUmHHfIZDbHCavIdUK4N68Qx0K8W1DmGI1d4AogziwyrpeP2AJSNrrLkY6_PFdopwKKcrzYg1FhBkLWxZ5FDYeYZyV3TJDUz0aKoRAREhMUFRYXGBkaGxwdHh8"
    private val decProbe = "https://aod.cos.tx.xmcdn.com/group1/M00/AB/12/track.m4a?buy_key=abc&sign=def"

    private fun playpage(type: String = "M4A_128") =
        """{"ret":0,"trackInfo":{"isAuthorized":true,"playUrlList":[{"type":"$type","url":"$encProbe"}]}}"""

    private val u32 = "https://aod.cos.tx.xmcdn.com/32.m4a"
    private val u64 = "https://aod.cos.tx.xmcdn.com/64.m4a"
    private val u128 = "https://aod.cos.tx.xmcdn.com/128.m4a"
    private val u320 = "https://aod.cos.tx.xmcdn.com/320.m4a"
    private val redirect = "http://mobile.ximalaya.com/mobile/redirect/free/play/665497021/1"

    // ---------------- 1. 编解码 ----------------

    @Test fun encodeSortsByBitrateAndRoundTrips() {
        val raw = QualityOptions.encode(
            listOf(QualityLevel("32k", u32), QualityLevel("320k", u320), QualityLevel("64k", u64))
        )
        assertEquals("320k|$u320\n64k|$u64\n32k|$u32", raw)
        assertEquals(listOf("320k", "64k", "32k"), QualityOptions.parse(raw).map { it.label })
    }

    /** 坏行逐行丢弃；网页地址绝不能当档位（点了播不了） */
    @Test fun parseDropsJunkAndWebPages() {
        val raw = listOf(
            "",
            "没有竖线的一行",
            "|$u64",                                     // 空 label
            "320k|",                                      // 空 url
            "320k|https://www.ximalaya.com/sound/123",    // 门户网页：出口闸必须拦
            "128k|$u128",
            "128k|$u128",                                 // 重复
        ).joinToString("\n")
        val got = QualityOptions.parse(raw)
        assertEquals(1, got.size)
        assertEquals("128k", got.single().label)
        assertEquals(u128, got.single().url)
    }

    @Test fun emptyMeansNotProvided() {
        assertEquals("", QualityOptions.encode(emptyList()))
        assertEquals("", QualityOptions.encode(listOf(QualityLevel("320k", "https://www.ximalaya.com/album/1"))))
        assertEquals(emptyList(), QualityOptions.parse(""))
        assertEquals(emptyList(), QualityOptions.parse("\n\n  \n"))
        assertNull(QualityOptions.best(""))
    }

    @Test fun kbpsOfLabels() {
        assertEquals(320, QualityOptions.kbpsOf("320k"))
        assertEquals(64, QualityOptions.kbpsOf(" 64K "))
        assertEquals(1500, QualityOptions.kbpsOf("flac"))
        assertEquals(0, QualityOptions.kbpsOf("Q3"))      // 档位序号不是码率，不猜
        assertEquals(0, QualityOptions.kbpsOf(""))
    }

    @Test fun pickAcceptsAutoLabelUrlAndReturnsNullWhenMissing() {
        val raw = QualityOptions.encode(listOf(QualityLevel("64k", u64), QualityLevel("320k", u320)))
        assertEquals(u320, QualityOptions.pick(raw, QualityOptions.AUTO)?.url)
        assertEquals(u320, QualityOptions.pick(raw, "")?.url)
        assertEquals(u320, QualityOptions.pick(raw, "320k")?.url)
        assertEquals(u320, QualityOptions.pick(raw, "320")?.url)     // 前缀兼容
        assertEquals(u320, QualityOptions.pick(raw, u320)?.url)
        assertNull(QualityOptions.pick(raw, "flac"))                  // 没有就是没有
        assertNull(QualityOptions.pick("", "auto"))
    }

    // ---------------- 2. 喜马解析 ----------------

    @Test fun ximalayaParseSingleSrcUsesRealBitrate() {
        val tiers = XimalayaQualityParser.parse(
            obj("""{"ret":200,"msg":"成功","data":{"trackId":1,"src":"$u128","bitrate":128}}""")
        )
        assertEquals(1, tiers.size)
        assertEquals("128k", tiers.single().label)
        assertEquals(u128, tiers.single().url)
    }

    /** 多档列表字段名未证实 —— 有就吃，没有不能报错（样本是构造的，不代表上游真给） */
    @Test fun ximalayaParseTierListWhenPresent() {
        val tiers = XimalayaQualityParser.parse(
            obj(
                """{"ret":200,"data":{"src":"$u64","bitrate":64,"trackQualityList":[""" +
                    """{"bitrate":320,"src":"$u320"},{"bitrate":128,"src":"$u128"}]}}"""
            )
        )
        assertEquals(listOf("320k", "128k", "64k"), tiers.map { it.label })
        assertEquals("320k", QualityOptions.pick(QualityOptions.encode(tiers), QualityOptions.AUTO)?.label)
    }

    @Test fun ximalayaFailureResponsesYieldNothing() {
        assertEquals(0, XimalayaQualityParser.parse(obj("""{"ret":404,"msg":"请登录"}""")).size)
        assertEquals(0, XimalayaQualityParser.parse(obj("""{"ret":999}""")).size)
        assertEquals(0, XimalayaQualityParser.parse(obj("""{"ret":200}""")).size)
        assertEquals(0, XimalayaQualityParser.parse(obj("""{"ret":200,"data":{"src":""}}""")).size)
    }

    // ---------------- 3. 喜马提取器：升档与回落 ----------------

    @Test fun ximalayaUsesProbedTierWhenLoggedIn() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("mobile-playpage") -> FetchOutcome.Ok(200, playpage("M4A_128"))
                url.contains("track/baseInfo") ->
                    FetchOutcome.Ok(200, """{"ret":"0","isAuthorized":"true","playUrl64":"$redirect"}""")
                else -> FetchOutcome.Failed("NoRoute", url)
            }
        }
        val x = XimalayaAudioExtractor(f, noWaitThrottle(), cookieOf("1&_token=abc"))
        assertEquals(decProbe, x.extract("665497021").url)
        assertTrue(f.seen.any { it.contains("mobile-playpage") })
    }

    @Test fun ximalayaFallsBackToBaseInfoWhenProbeSays404() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("mobile-playpage") -> FetchOutcome.Ok(200, """{"ret":404}""")
                url.contains("track/baseInfo") ->
                    FetchOutcome.Ok(200, """{"ret":"0","isAuthorized":"true","playUrl64":"$redirect"}""")
                else -> FetchOutcome.Failed("NoRoute", url)
            }
        }
        val x = XimalayaAudioExtractor(f, noWaitThrottle(), cookieOf("1&_token=abc"))
        assertEquals(redirect, x.extract("665497021").url)   // 回落，播放不受影响
    }

    @Test fun ximalayaFallsBackWhenProbeThrows() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("revision/play/v1/audio") -> throw RuntimeException("boom")
                url.contains("track/baseInfo") ->
                    FetchOutcome.Ok(200, """{"ret":"0","isAuthorized":"true","playUrl64":"$redirect"}""")
                else -> FetchOutcome.Failed("NoRoute", url)
            }
        }
        val x = XimalayaAudioExtractor(f, noWaitThrottle(), cookieOf("1&_token=abc"))
        assertEquals(redirect, x.extract("665497021").url)
    }

    /** 没登录就别白打一次必 404 的风控端点（还占限速额度、拖慢播放） */
    /**
     * 匿名也要问一次 playpage：免费集匿名也回 isAuthorized=true + M4A_128（新版接口的特性）。
     * 拿不到就回落 baseInfo —— 所以这里断言「问了」且「结果仍是 redirect」。
     */
    @Test fun ximalayaProbesAnonymouslyThenFallsBack() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("mobile-playpage") -> FetchOutcome.Ok(200, """{"ret":0,"trackInfo":{"isAuthorized":false}}""")
                url.contains("track/baseInfo") ->
                    FetchOutcome.Ok(200, """{"ret":"0","isAuthorized":"true","playUrl64":"$redirect"}""")
                else -> FetchOutcome.Failed("NoRoute", url)
            }
        }
        val x = XimalayaAudioExtractor(f, noWaitThrottle(), cookieOf(null))
        assertEquals(redirect, x.extract("665497021").url)
        assertTrue(f.seen.any { it.contains("mobile-playpage") }, "匿名也要问一次: " + f.seen)
    }

    // ---------------- 4. 酷我：flac → 320k → 默认 ----------------

    @Test fun kuwoTriesFlacFirstThen320() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("format=flac") -> FetchOutcome.Ok(200, "ERROR")
                url.contains("br=320kmp3") -> FetchOutcome.Ok(200, "http://other.web.rc01.sycdn.kuwo.cn/a/320.mp3")
                else -> FetchOutcome.Ok(200, "http://other.web.rc01.sycdn.kuwo.cn/a/128.mp3")
            }
        }
        val kw = KuwoSource(fetcher = f, throttle = noWaitThrottle())
        val a = kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/12345")
        assertTrue(a.url.endsWith("/320.mp3"), a.url)
        assertTrue(f.seen.any { it.contains("format=flac") }, "必须先试无损")
    }

    @Test fun kuwoFallsThroughToDefaultMp3() = runBlocking {
        val f = RecordingFetcher { url ->
            when {
                url.contains("br=320kmp3") -> FetchOutcome.Ok(200, "")
                url.contains("format=flac") -> FetchOutcome.Ok(200, "ERROR")
                else -> FetchOutcome.Ok(200, "http://other.web.rc01.sycdn.kuwo.cn/a/128.mp3")
            }
        }
        val kw = KuwoSource(fetcher = f, throttle = noWaitThrottle())
        assertTrue(kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/999").url.endsWith("/128.mp3"))
    }

    @Test fun kuwoThrowsOnlyWhenAllTiersEmpty() = runBlocking {
        val f = RecordingFetcher { FetchOutcome.Ok(200, "") }
        val kw = KuwoSource(fetcher = f, throttle = noWaitThrottle())
        val err = runCatching { kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/1") }.exceptionOrNull()
        assertTrue(err is SourceErrors.ParseFailed, "三档全空必须报错，不能返回空地址：" + err)
    }

    // ---------------- 5. B站：按 bandwidth 取最高 ----------------

    @Test fun bilibiliPicksHighestBandwidth() {
        val t = BilibiliAudioPicker.pick(
            obj(
                """{"code":0,"data":{"dash":{"audio":[""" +
                    """{"baseUrl":"https://cdn/a64.m4s","bandwidth":64000},""" +
                    """{"baseUrl":"https://cdn/a128.m4s","bandwidth":132000},""" +
                    """{"base_url":"https://cdn/a192.m4s","bandwidth":192000}]}}}"""
            )
        )
        assertEquals("https://cdn/a192.m4s", t?.url)
        assertEquals("192k", t?.label)
    }

    @Test fun bilibiliCountsFlacAndIgnoresNullDolby() {
        val t = BilibiliAudioPicker.pick(
            obj(
                """{"data":{"dash":{"audio":[{"baseUrl":"https://cdn/a192.m4s","bandwidth":192000}],""" +
                    """"flac":{"audio":{"baseUrl":"https://cdn/f.flac","bandwidth":900000}},""" +
                    """"dolby":{"audio":null}}}}"""
            )
        )
        assertEquals("https://cdn/f.flac", t?.url)
    }

    @Test fun bilibiliNullWhenNoDash() {
        assertNull(BilibiliAudioPicker.pick(obj("""{"code":0,"data":{}}""")))
        assertNull(BilibiliAudioPicker.pick(obj("""{"code":-404,"data":null}""")))
    }

    // ---------------- 6. Episode.qualityOptions 与旧字段并存 ----------------

    @Test fun normalizeTrackExposesOnlyRealTiers() {
        val ep = TrackNormalizer.normalizeTrack(
            obj(
                """{"trackId":7,"title":"第7集","duration":100,""" +
                    """"playUrl64":"$u64","playUrl32":"$u32"}"""
            ),
            index = 7, sourceId = "ximalaya-open"
        )
        // 新字段：label|url 换行，按码率降序
        assertEquals("64k|$u64\n32k|$u32", ep.qualityOptions)
        // 旧字段格式原样保留（Swift 壳已在读，不能改）
        assertEquals("64k|$u64,32k|$u32", ep.bitrateOptions)
    }

    // ---------------- 7. 音质面板接口 qualities()（打开面板时才探测） ----------------

    @Test fun qualitiesMergesProbeWithKnownTiers() = runBlocking {
        val f = RecordingFetcher { url ->
            if (url.contains("mobile-playpage")) FetchOutcome.Ok(200, playpage("M4A_128"))
            else FetchOutcome.Failed("NoRoute", url)
        }
        val src = XimalayaOpenSource(fetcher = f, throttle = noWaitThrottle(), cookieProvider = cookieOf("1&_token=abc"))
        val got = src.qualities(665497021L, known = "64k|$u64\n32k|$u32")
        assertEquals("128k|$decProbe\n64k|$u64\n32k|$u32", got)
    }

    @Test fun qualitiesFallsBackToKnownWhenProbeFails() = runBlocking {
        val f = RecordingFetcher { url ->
            if (url.contains("revision/play/v1/audio")) FetchOutcome.Ok(200, """{"ret":404}""")
            else FetchOutcome.Failed("NoRoute", url)
        }
        val src = XimalayaOpenSource(fetcher = f, throttle = noWaitThrottle(), cookieProvider = cookieOf("1&_token=abc"))
        assertEquals("64k|$u64", src.qualities(1L, known = "64k|$u64"))
        assertEquals("", src.qualities(1L))               // 没有已知档位也不能编造
        assertEquals("", src.qualities(0L, known = ""))   // 非法 trackId 不打请求
    }

    /** 登录路由（SearchEngine）与免登录路由（XimalayaOpenSource）必须是同一套契约 */
    @Test fun searchEngineQualitiesSameContract() = runBlocking {
        val f = RecordingFetcher { url ->
            if (url.contains("mobile-playpage")) FetchOutcome.Ok(200, playpage("M4A_128"))
            else FetchOutcome.Failed("NoRoute", url)
        }
        val eng = SearchEngine(
            fetcher = f, throttle = noWaitThrottle(),
            budget = WebSearchBudget(now = { 0L }),
            nowMs = { 0L }, cookieProvider = cookieOf("1&_token=abc"),
        )
        assertEquals("128k|$decProbe\n64k|$u64", eng.qualities(2L, known = "64k|$u64"))
    }

    @Test fun normalizeTrackHasNoTierWhenSourceGivesNothing() {
        val ep = TrackNormalizer.normalizeTrack(
            obj("""{"trackId":8,"title":"会员集","duration":100,"isPaid":true,"displayPrice":"0.20喜点/集"}"""),
            index = 8, sourceId = "ximalaya-open"
        )
        assertEquals("", ep.qualityOptions, "没有真实地址就不能有档位")
        assertEquals("", ep.bitrateOptions)
        assertTrue(!ep.playable)
    }

    /** playUrl64 若是门户网页（/sound/{id}），不许当档位写进面板 */
    @Test fun normalizeTrackDropsWebPageUrl() {
        val ep = TrackNormalizer.normalizeTrack(
            obj("""{"trackId":9,"title":"x","playUrl64":"https://www.ximalaya.com/sound/9"}"""),
            index = 9, sourceId = "ximalaya-open"
        )
        assertEquals("", ep.qualityOptions)
    }
}
