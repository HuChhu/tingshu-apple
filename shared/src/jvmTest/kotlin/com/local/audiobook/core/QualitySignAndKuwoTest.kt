package com.local.audiobook.core

import com.local.audiobook.core.engine.KuwoSource
import com.local.audiobook.core.engine.KuwoWebParser
import com.local.audiobook.core.engine.XimalayaQualityProbe
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.data.ximalaya.engine.XmSignEngine
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * 2026-12-01 修复的验证：喜马 xm-sign 探测 + 酷我正片接口。
 *
 * 【本文件能证明什么】签名串怎么拼、请求头带什么、酷我应该先问哪个接口、回落怎么走。
 * 【证明不了什么】真账号下 320k 是否真能拿到、酷我网页接口在真机上是否放行 ——
 * 这两个必须真机 + 登录态验证，报告里单独列。
 */
class QualitySignAndKuwoTest {

    /** 可编程假网：记录 get/head 的 URL 与请求头，按 URL 片段路由 */
    private class FakeNet(private val answer: (String) -> FetchOutcome?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val seenHead = java.util.concurrent.CopyOnWriteArrayList<String>()
        val headers = java.util.concurrent.ConcurrentHashMap<String, Map<String, String>>()

        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url)
            this.headers[url] = headers
            return answer(url) ?: FetchOutcome.Failed("NoRoute", url)
        }

        override suspend fun head(url: String, headers: Map<String, String>): FetchOutcome? {
            seenHead.add(url)
            return answer(url)
        }
    }

    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    private fun cookieOf(c: String?) = object : CookieProvider {
        override suspend fun cookie(): String? = c
        override suspend fun refresh() {}
    }

    private val u320 = "https://aod.cos.tx.xmcdn.com/320.m4a"
    private val u64 = "https://aod.cos.tx.xmcdn.com/64.m4a"

    /** playpage 的 url 是加密串；这对常量来自参考实现生成的金向量（见 XmSignV2Test） */
    private val encProbe =
        "erUmHHfIZDbHCavIdUK4N68Qx0K8W1DmGI1d4AogziwyrpeP2AJSNrrLkY6_PFdopwKKcrzYg1FhBkLWxZ5FDYeYZyV3TJDUz0aKoRAREhMUFRYXGBkaGxwdHh8"

    private fun playpageJson(type: String) =
        """{"ret":0,"trackInfo":{"isAuthorized":true,"playUrlList":[{"type":"$type","url":"$encProbe"}]}}"""

    // ---------------- 喜马：签名 ----------------

    @Test fun signedProbeCarriesXmSignInQueryAndHeader() = runBlocking {
        val net = FakeNet { url ->
            if (url.contains("mobile-playpage")) FetchOutcome.Ok(200, playpageJson("M4A_320"))
            else null
        }
        val probe = XimalayaQualityProbe(net, throttle0(), cookieOf(null), nowMs = { 1_700_000_000_000L })
        val levels = probe.probe(665497021L, cookie = "1&_token=tok123; xmly=1")

        val url = net.seen.single()
        // 2026-12-02 起走 mobile-playpage（新版 AES xm-sign），签名只放请求头
        assertTrue(url.contains("mobile-playpage/track/v3/baseInfo/1700000000000"), url)
        assertTrue(url.contains("device=www2") && url.contains("trackQualityLevel=2"), url)
        assertTrue(url.contains("trackId=665497021"), url)

        val h = net.headers[url].orEmpty()
        val sign = h["xm-sign"].orEmpty()
        assertTrue(sign.startsWith("&&") && sign.endsWith("_2") && sign.length == 68, "签名形状不对: $sign")
        assertEquals("1&_token=tok123; xmly=1", h["Cookie"])
        assertEquals("ting_6.7.9(GM1900,Android29)", h["User-Agent"])
        assertEquals("https://www.ximalaya.com/sound/665497021", h["Referer"])
        assertEquals("320k", levels.single().label)
        assertEquals("https://aod.cos.tx.xmcdn.com/group1/M00/AB/12/track.m4a?buy_key=abc&sign=def", levels.single().url)
    }

    /**
     * 新版签名**不依赖** 1&_token（算法只用时间戳 + 随机前缀），所以未登录也照签、照发：
     * 接口回 isAuthorized=false，我们再回落 —— 这比"没 token 就不发"多一次请求，
     * 但换来的是免费集匿名也能拿到 128k 的机会。
     */
    @Test fun signatureDoesNotRequireTokenCookie() = runBlocking {
        val net = FakeNet { url ->
            if (url.contains("mobile-playpage")) FetchOutcome.Ok(404, "<html>404</html>") else null
        }
        val probe = XimalayaQualityProbe(net, throttle0(), cookieOf(null), nowMs = { 1L })
        val levels = probe.probe(1L, cookie = "xmly=1")
        assertTrue(levels.isEmpty())
        val url = net.seen.single()
        val h = net.headers[url].orEmpty()
        assertTrue(h["xm-sign"].orEmpty().startsWith("&&"), "未登录也要有签名: " + h["xm-sign"])
        assertEquals("xmly=1", h["Cookie"])
    }

    /** 没 Cookie 也可以问一次（接口会回 isAuthorized=false）；但绝不带空 Cookie 头 */
    @Test fun probeRequestsWithoutCookieHeader() = runBlocking {
        val net = FakeNet { null }
        val probe = XimalayaQualityProbe(net, throttle0(), cookieOf(null), nowMs = { 1L })
        assertTrue(probe.probe(9L).isEmpty())
        assertEquals(1, net.seen.size, "无登录态也要问一次 playpage")
        assertFalse(net.headers[net.seen.single()].orEmpty().containsKey("Cookie"))
    }

    // ---------------- 酷我：网页接口解析 ----------------

    @Test fun kuwoWebParserReadsDataUrl() {
        assertEquals("http://a/1.mp3", KuwoWebParser.playUrl("""{"success":true,"data":{"url":"http://a/1.mp3"}}"""))
        assertEquals("http://b/2.mp3", KuwoWebParser.playUrl("""{"data":"http://b/2.mp3"}"""))
        assertEquals("http://c/3.mp3", KuwoWebParser.playUrl("""{"data":{"playUrl":"http://c/3.mp3"}}"""))
        assertEquals(null, KuwoWebParser.playUrl("""{"success":false,"message":"The request is illegal!"}"""))
        assertEquals(null, KuwoWebParser.playUrl("not json"))
        assertEquals(null, KuwoWebParser.playUrl("""{"data":{"url":""}}"""))
    }

    @Test fun noticeHeuristic() {
        assertTrue(KuwoWebParser.looksLikeNotice(181_521L))     // 实测 11 秒提示音
        assertFalse(KuwoWebParser.looksLikeNotice(5_000_000L))  // 正片
        assertFalse(KuwoWebParser.looksLikeNotice(-1L))         // 未知不算
    }

    @Test fun kwTokenFromSetCookie() {
        assertEquals("abc123", KuwoWebParser.kwTokenOf("kw_token=abc123; path=/; domain=.kuwo.cn"))
        assertEquals(null, KuwoWebParser.kwTokenOf("Hm_Iuvt_x=1; path=/"))
        assertEquals(null, KuwoWebParser.kwTokenOf(null))
    }

    // ---------------- 酷我：优先网页接口 ----------------

    @Test fun kuwoPrefersWebApiAndSkipsAntiS() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("api/v1/www/music/playUrl") ->
                    FetchOutcome.Ok(200, """{"success":true,"data":{"url":"https://kw-bj.kuwo.cn/real.mp3"}}""")
                url.contains("www.kuwo.cn/") ->
                    FetchOutcome.Ok(200, "<html>", mapOf("set-cookie" to "kw_token=tok999; path=/"))
                else -> null
            }
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        val a = kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/228908")
        assertEquals("https://kw-bj.kuwo.cn/real.mp3", a.url)
        assertTrue(net.seen.none { it.contains("anti.s") }, "拿到正片就不该再打 anti.s: " + net.seen)

        val apiCall = net.seen.first { it.contains("playUrl") }
        val h = net.headers[apiCall].orEmpty()
        assertEquals("kw_token=tok999", h["Cookie"], "token 必须来自首页 Set-Cookie")
        assertEquals("tok999", h["csrf"], "csrf 与 Cookie 同值")
        assertTrue(apiCall.contains("mid=228908") && apiCall.contains("type=music"), apiCall)
    }

    /** 网页接口失败 → 回落 anti.s；这条路必须还是能出地址 */
    @Test fun kuwoFallsBackToAntiSWhenWebApiFails() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("api/v1/www/music/playUrl") ->
                    FetchOutcome.Ok(200, """{"success":false,"message":"The request is illegal!"}""")
                url.contains("www.kuwo.cn/") -> FetchOutcome.Ok(200, "<html>")
                url.contains("format=flac") -> FetchOutcome.Ok(200, "refuse request!")
                url.contains("br=320kmp3") -> FetchOutcome.Ok(200, "http://kw-bj.kuwo.cn/a/320.mp3")
                else -> FetchOutcome.Ok(200, "http://kw-bj.kuwo.cn/a/128.mp3")
            }
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        val a = kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/1")
        assertTrue(a.url.endsWith("/320.mp3"), a.url)
        assertTrue(net.seen.any { it.contains("anti.s") }, "回落必须走 anti.s")
    }

    /** 首页没下发 kw_token 时用本地生成值（服务端只校验与 csrf 同值） */
    @Test fun kuwoGeneratesTokenWhenHomeSetsNone() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("api/v1/www/music/playUrl") ->
                    FetchOutcome.Ok(200, """{"success":true,"data":{"url":"https://kw-bj.kuwo.cn/x.mp3"}}""")
                url.contains("www.kuwo.cn/") -> FetchOutcome.Ok(200, "<html>", mapOf("set-cookie" to "Hm_Iuvt_x=1"))
                else -> null
            }
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/2")
        val apiCall = net.seen.first { it.contains("playUrl") }
        val h = net.headers[apiCall].orEmpty()
        val token = h["Cookie"].orEmpty().removePrefix("kw_token=")
        assertEquals(32, token.length, "生成的 token 要是 32 位十六进制: " + token)
        assertEquals(token, h["csrf"])
    }

    /** anti.s 回落时要用 HEAD 量体积（版权提示音 181 KB 比正片小两个数量级） */
    @Test fun kuwoProbesSizeOnAntiSFallback() = runBlocking {
        val net = FakeNet { url ->
            when {
                url.contains("api/v1/www/music/playUrl") -> FetchOutcome.Failed("HTTP", "500")
                url.contains("www.kuwo.cn/") -> FetchOutcome.Ok(200, "<html>")
                url.contains("format=flac") -> FetchOutcome.Ok(200, "")
                url.contains("anti.s") -> FetchOutcome.Ok(200, "http://kw-bj.kuwo.cn/a/128.mp3")
                url.endsWith(".mp3") -> FetchOutcome.Ok(200, "", emptyMap(), 181_521L)
                else -> null
            }
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        // 181KB 是实测的 11 秒版权提示音：现在必须拒播（否则用户听到广告）
        val err = runCatching { kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/3") }.exceptionOrNull()
        assertTrue(err is com.local.audiobook.core.SourceErrors.Vip, "应拒播提示音，实际: " + err)
        assertTrue(net.seenHead.any { it.endsWith(".mp3") }, "回落路径必须量体积: " + net.seenHead)
    }

    /** 老字段/老行为不能坏：没有 head 支持的平台照样出地址 */
    @Test fun kuwoWorksWhenHeadUnsupported() = runBlocking {
        val net = object : JsonFetcher {
            override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome =
                if (url.contains("api/v1/www/music/playUrl")) FetchOutcome.Failed("HTTP", "403")
                else if (url.contains("www.kuwo.cn/")) FetchOutcome.Failed("HTTP", "403")
                else if (url.contains("format=flac")) FetchOutcome.Ok(200, "")
                else FetchOutcome.Ok(200, "http://kw-bj.kuwo.cn/b/128.mp3")
        }
        val kw = KuwoSource(fetcher = net, throttle = throttle0())
        assertEquals("http://kw-bj.kuwo.cn/b/128.mp3", kw.audioExtractor().extract("https://www.kuwo.cn/play_detail/4").url)
    }
}
