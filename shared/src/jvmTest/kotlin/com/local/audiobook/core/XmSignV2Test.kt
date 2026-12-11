package com.local.audiobook.core

import com.local.audiobook.core.engine.PlayUrlCipher
import com.local.audiobook.core.engine.XimalayaPlaypageParser
import com.local.audiobook.core.engine.XimalayaQualityProbe
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.data.ximalaya.engine.Aes128Cbc
import com.local.audiobook.data.ximalaya.engine.Crc32
import com.local.audiobook.data.ximalaya.engine.XmSignV2
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * 新版 xm-sign + playpage 取址（2026-12-02）。
 *
 * 【黄金向量来源】不是自己算的：head / crc / AES 全部用参考实现（musicdl ximalaya.py）
 * 的常量 + openssl 的 AES-CBC 独立算出，见报告里的生成命令。
 * 只要 Kotlin 实现与这组向量逐字一致，就说明 base62 / crc32 / PKCS7 / AES / base64url 五段都对。
 */
class XmSignV2Test {

    // ---------- 参考实现的黄金向量（openSSL 独立计算） ----------
    private val ms = 1_733_000_000_000L
    private val prefix12 = "0123456789ab"
    private val expectedHead = "0123456789ab0uvE7obe0202"
    private val expectedSign =
        "&&9cwhep74k5FzeEAxRs5zSTOAX6Lwuqatv-qTahl9l1fyYnuSMhbrqFgtVxHLizUl_2"

    private val plainUrl = "https://aod.cos.tx.xmcdn.com/group1/M00/AB/12/track.m4a?buy_key=abc&sign=def"
    private val encryptedUrl =
        "erUmHHfIZDbHCavIdUK4N68Qx0K8W1DmGI1d4AogziwyrpeP2AJSNrrLkY6_PFdopwKKcrzYg1FhBkLWxZ5FDYeYZyV3TJDUz0aKoRAREhMUFRYXGBkaGxwdHh8"

    @Test fun base62MatchesReference() {
        // base62(1733000000000) 在向量里就是 0uvE7obe
        assertEquals("0uvE7obe", XmSignV2.base62(ms))
        assertEquals("00000000", XmSignV2.base62(0L))
        assertEquals("00000010", XmSignV2.base62(62L))
        assertEquals(8, XmSignV2.base62(1L).length)
    }

    @Test fun crc32KnownVectors() {
        assertEquals("cbf43926", Crc32.hex8("123456789".toByteArray()))
        assertEquals("00000000", Crc32.hex8(ByteArray(0)))
    }

    /** FIPS-197 C.1：单块 AES-128（CBC + 全零 IV 等价于 ECB 单块） */
    @Test fun aesMatchesFips197Vector() {
        val key = ByteArray(16) { it.toByte() }
        val plain = byteArrayOf(
            0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
            0x88.toByte(), 0x99.toByte(), 0xaa.toByte(), 0xbb.toByte(),
            0xcc.toByte(), 0xdd.toByte(), 0xee.toByte(), 0xff.toByte(),
        )
        val out = Aes128Cbc.encrypt(key, ByteArray(16), plain)
        val hex = out.joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
        assertEquals("69c4e0d86a7b0430d8cdb78070b4c55a", hex)
    }

    @Test fun headMatchesReference() {
        assertEquals(expectedHead, XmSignV2.head(ms, prefix12))
    }

    @Test fun signMatchesReferenceVector() {
        assertEquals(expectedSign, XmSignV2.sign(ms) { prefix12 })
    }

    @Test fun signShapeIsStable() {
        val s = XmSignV2.sign(ms) { prefix12 }
        assertTrue(s.startsWith("&&"), s)
        assertTrue(s.endsWith("_2"), s)
        assertEquals(68, s.length, "2 + 64(base64 of 48 bytes) + 2")
        assertTrue(!s.contains("="), "urlsafe 必须去填充")
        assertTrue(!s.contains("+") && !s.contains("/"), "必须是 urlsafe 字母表")
    }

    /** 线上解出来的 128k 地址是 `.mnac` 后缀：出口闸必须放行，否则高码率会被当"网页地址"拦掉 */
    @Test fun mnacUrlsPassExitGate() {
        val u = "https://audiopay.cos.tx.xmcdn.com/download/1.0.0/storages/c58d-audiopay/71/94/GKwRIUEO4FpkAGS3kQUDFSE1.mnac?sign=cfc2&buy_key=FM"
        assertTrue(com.local.audiobook.core.engine.AudioUrlHeaders.isPlayableAudioOrRelay(u), u)
    }

    @Test fun decryptMatchesReferenceVector() {
        assertEquals(plainUrl, PlayUrlCipher.decrypt(encryptedUrl))
    }

    @Test fun decryptShortInputReturnedAsIs() {
        // 解出来不足 16 字节 → 参考实现原样返回
        assertEquals("http://a/b.mp3", PlayUrlCipher.decrypt("http://a/b.mp3"))
        assertEquals("", PlayUrlCipher.decrypt(""))
    }

    // ---------- playUrlList 解析 ----------

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject

    private fun body(ret: Int, authorized: Boolean, list: String): JsonObject = obj(
        """{"ret":$ret,"trackInfo":{"isAuthorized":$authorized,"playUrlList":$list}}"""
    )

    @Test fun playUrlListSortedByQuality() {
        val j = body(
            0, true,
            """[{"type":"MP3_32","url":"$encryptedUrl"},
                {"type":"MP3_64","url":"$encryptedUrl"},
                {"type":"M4A_128","url":"$encryptedUrl"},
                {"type":"M4A_320","url":"$encryptedUrl"}]"""
        )
        val levels = XimalayaPlaypageParser.parse(j)
        assertNotNull(levels)
        assertEquals(listOf("320k", "128k", "64k", "32k"), levels.map { it.label })
        assertTrue(levels.all { it.url == plainUrl })
    }

    /** 真实 type 名（2026-12-02 匿名实测 trackId=665497021 的 7 条）必须能正确排序 */
    @Test fun realTypeNamesFromLiveSample() {
        val j = body(
            0, true,
            """[{"type":"66KMNAC","url":"$encryptedUrl"},
                {"type":"128KMP3","url":"$encryptedUrl"},
                {"type":"M4A_64","url":"$encryptedUrl"},
                {"type":"MP3_64","url":"$encryptedUrl"},
                {"type":"M4A_24","url":"$encryptedUrl"},
                {"type":"MP3_32","url":"$encryptedUrl"},
                {"type":"32KMNAC","url":"$encryptedUrl"}]"""
        )
        val levels = XimalayaPlaypageParser.parse(j)
        assertNotNull(levels)
        assertEquals(listOf("128k", "66k", "64k", "64k", "32k", "32k", "24k"), levels.map { it.label })
        // 最高档必须是 128KMP3 —— 参考实现那张 QUALITY_ORDER 表会把 128k 当未知排到最后
        assertEquals(128, com.local.audiobook.core.engine.QualityOptions.kbpsOf(levels.first().label))
    }

    @Test fun kbpsOfTypeHandlesRealNames() {
        assertEquals(128, XimalayaPlaypageParser.kbpsOfType("128KMP3"))
        assertEquals(66, XimalayaPlaypageParser.kbpsOfType("66KMNAC"))
        assertEquals(64, XimalayaPlaypageParser.kbpsOfType("M4A_64"))
        assertEquals(32, XimalayaPlaypageParser.kbpsOfType("32KMNAC"))
        assertEquals(24, XimalayaPlaypageParser.kbpsOfType("M4A_24"))
        assertEquals(0, XimalayaPlaypageParser.kbpsOfType("WEIRD"))
    }

    @Test fun unknownTypeGoesLastAndNonHttpDropped() {
        val j = body(
            0, true,
            """[{"type":"WEIRD_1","url":"$encryptedUrl"},
                {"type":"MP3_64","url":"$encryptedUrl"},
                {"type":"MP3_32","url":"not-a-real-cipher"}]"""
        )
        val levels = XimalayaPlaypageParser.parse(j)
        assertNotNull(levels)
        assertEquals(listOf("64k", "WEIRD_1"), levels.map { it.label })
    }

    @Test fun unauthorizedYieldsNullNotFakeTiers() {
        assertNull(XimalayaPlaypageParser.parse(body(0, false, """[{"type":"M4A_128","url":"$encryptedUrl"}]""")))
        assertNull(XimalayaPlaypageParser.parse(obj("""{"ret":401,"msg":"need login"}""")))
        assertNull(XimalayaPlaypageParser.parse(obj("""{"ret":0}""")))
    }

    // ---------- 探测与回落 ----------

    private class FakeNet(private val answer: (String) -> FetchOutcome?) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        val headers = java.util.concurrent.ConcurrentHashMap<String, Map<String, String>>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url); this.headers[url] = headers
            return answer(url) ?: FetchOutcome.Failed("NoRoute", url)
        }
    }

    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    @Test fun probeUsesPlaypageAndSendsSignedHeaders() = runBlocking {
        val net = FakeNet { url ->
            if (url.contains("mobile-playpage")) FetchOutcome.Ok(
                200,
                """{"ret":0,"trackInfo":{"isAuthorized":true,"playUrlList":[
                   {"type":"M4A_128","url":"$encryptedUrl"}]}}""",
            ) else null
        }
        val probe = XimalayaQualityProbe(net, throttle0(), object : CookieProvider {
            override suspend fun cookie(): String? = "1&_token=t"
            override suspend fun refresh() {}
        }, nowMs = { ms })
        val levels = probe.probe(665497021L)
        assertEquals(1, levels.size)
        assertEquals("128k", levels.single().label)

        val u = net.seen.single()
        assertTrue(u.contains("/mobile-playpage/track/v3/baseInfo/$ms"), u)
        assertTrue(u.contains("device=www2") && u.contains("trackQualityLevel=2") && u.contains("trackId=665497021"), u)
        val h = net.headers[u].orEmpty()
        assertEquals("ting_6.7.9(GM1900,Android29)", h["User-Agent"])
        assertEquals("https://www.ximalaya.com/sound/665497021", h["Referer"])
        // 签名里含随机前缀，不能与固定向量逐字比；比形状 + 用固定前缀的单测钉算法
        val sign = h["xm-sign"].orEmpty()
        assertTrue(sign.startsWith("&&") && sign.endsWith("_2") && sign.length == 68, sign)
        assertEquals("1&_token=t", h["Cookie"])
    }

    /** 404 / 未授权 → 空列表（调用方回落 baseInfo），且只打一次请求，不再白试老接口 */
    @Test fun probeFallsBackWithoutRetryingDeadEndpoint() = runBlocking {
        val net = FakeNet { FetchOutcome.Failed("HTTP", "status=404") }
        val probe = XimalayaQualityProbe(net, throttle0(), object : CookieProvider {
            override suspend fun cookie(): String? = null
            override suspend fun refresh() {}
        }, nowMs = { ms })
        assertTrue(probe.probe(1L).isEmpty())
        assertEquals(1, net.seen.size, "只打 playpage，一次；老 revision 接口已证实 404 不再重试")
    }
}
