package com.local.audiobook.core.engine

import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.data.ximalaya.engine.Base64Url
import com.local.audiobook.data.ximalaya.engine.XmSignV2
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 喜马 `mobile-playpage/track/v3/baseInfo`（2026-12-02）。
 *
 * ============ 为什么换这条路 ============
 * 旧路 `revision/play/v1/audio` 匿名/带 Cookie 都 404（dws 风控），真机一直 `levels=0`。
 * 新版走客户端网页播放页接口：只要 `xm-sign`（AES 那套，见 [XmSignV2]）+ Cookie，
 * 返回 `trackInfo.playUrlList[]`，里面的 url 是**加密串**，按参考实现解出来才是真地址。
 *
 * ============ 事实边界 ============
 * · 只有 `trackInfo.isAuthorized == true` 才有地址；未登录/无版权就是 false，直接回落。
 * · playUrlList 的 type **实测**（2026-12-02，匿名 trackId=665497021）是这 7 个：
 *   `66KMNAC / 128KMP3 / M4A_64 / MP3_64 / M4A_24 / MP3_32 / 32KMNAC` ——
 *   参考实现里那张 QUALITY_ORDER 表（M4A_128/MP3_64/MP3_32）**对不上真实数据**，
 *   照着查表会把 128KMP3 当"未知"排到最后、永远只拿到 64k。
 *   所以这里不查表：直接从 type 里取 8..500 之间最大的数字当 kbps，按码率降序排。
 * · 未授权（isAuthorized=false）时**没有**可用地址，返回 null 让调用方回落。
 * · 这条**不是**免费集的主路：拿不到 >64k 就原样回落 baseInfo，播放不受影响。
 */
object PlayUrlCipher {

    /** 参考实现 XimalayaMusicClient.SBOX_O（逐字节抄自 /tmp/xm.py，勿手改） */
    private val SBOX_O = intArrayOf(
        183, 174, 108, 16, 131, 159, 250, 5, 239, 110, 193, 202, 153, 137, 251, 176,
        119, 150, 47, 204, 97, 237, 1, 71, 177, 42, 88, 218, 166, 82, 87, 94,
        14, 195, 69, 127, 215, 240, 225, 197, 238, 142, 123, 44, 219, 50, 190, 29,
        181, 186, 169, 98, 139, 185, 152, 13, 141, 76, 6, 157, 200, 132, 182, 49,
        20, 116, 136, 43, 155, 194, 101, 231, 162, 242, 151, 213, 53, 60, 26, 134,
        211, 56, 28, 223, 107, 161, 199, 15, 229, 61, 96, 41, 66, 158, 254, 21,
        165, 253, 103, 89, 3, 168, 40, 246, 81, 95, 58, 31, 172, 78, 99, 45,
        148, 187, 222, 124, 55, 203, 235, 64, 68, 149, 180, 35, 113, 207, 118, 111,
        91, 38, 247, 214, 7, 212, 209, 189, 241, 18, 115, 173, 25, 236, 121, 249,
        75, 57, 216, 10, 175, 112, 234, 164, 70, 206, 198, 255, 140, 230, 12, 32,
        83, 46, 245, 0, 62, 227, 72, 191, 156, 138, 248, 114, 220, 90, 84, 170,
        128, 19, 24, 122, 146, 80, 39, 37, 8, 34, 22, 11, 93, 130, 63, 154,
        244, 160, 144, 79, 23, 133, 92, 54, 102, 210, 65, 67, 27, 196, 201, 106,
        143, 52, 74, 100, 217, 179, 48, 233, 126, 117, 184, 226, 85, 171, 167, 86,
        2, 147, 17, 135, 228, 252, 105, 30, 192, 129, 178, 120, 36, 145, 51, 163,
        77, 205, 73, 4, 188, 125, 232, 33, 243, 109, 224, 104, 208, 221, 59, 9,
    )

    /** 参考实现 XimalayaMusicClient.KEY_A */
    private val KEY_A = intArrayOf(
        204, 53, 135, 197, 39, 73, 58, 160, 79, 24, 12, 83, 180, 250, 101, 60, 206, 30, 10, 227, 36, 95, 161, 16, 135, 150, 235, 116, 242, 116, 165, 171,
    )

    /**
     * 解密 playUrlList[].url。
     *
     * 算法（与参考实现 `decryptplayurl` 逐行对应）：
     *   data = b64url_decode(enc)[0..-16], iv = enc[-16..]
     *   out[i] = SBOX_O[data[i]] ^ iv[i%16] ^ KEY_A[i%32]
     *
     * 边界：
     *  · 解出来 <16 字节 → 原样返回（参考实现同款）
     *  · 解码失败/空串 → 返回空串，调用方跳过这一档
     */
    fun decrypt(encrypted: String): String {
        if (encrypted.isBlank()) return ""
        val decoded = Base64Url.decode(encrypted)
        if (decoded.size < 16) return encrypted
        val dataLen = decoded.size - 16
        val out = ByteArray(dataLen)
        for (i in 0 until dataLen) {
            val s = SBOX_O[decoded[i].toInt() and 0xff]
            val iv = decoded[dataLen + (i % 16)].toInt() and 0xff
            out[i] = (s xor iv xor KEY_A[i % 32]).toByte()
        }
        // 参考实现用 errors='ignore'：解不出来的字节直接丢，别把替换符带进 URL
        return out.decodeToString().replace("\uFFFD", "")
    }
}

/** playUrlList 解析（纯函数，单测覆盖） */
object XimalayaPlaypageParser {

    /**
     * 从 type 里读码率（kbps）。
     *
     * 真实 type 长这样：`128KMP3` / `66KMNAC` / `M4A_64` / `MP3_32` / `32KMNAC`。
     * 规则：取所有数字串里**落在 8..500 的最大值** —— `M4A_64` 的 "4" 被范围滤掉，剩 64；
     * `128KMP3` 的 "3" 同理，剩 128。取不到返回 0（= 未知，排最后，不猜）。
     */
    fun kbpsOfType(type: String): Int {
        // [实测] 无损档 type = FHQ（URL 后缀 .flac）。数字规则取不到码率，这里先认掉，
        // 否则它会以 0 参与排序被排到最后。
        val t = type.trim().lowercase()
        if (t.contains("fhq") || t.contains("flac") || t.contains("lossless")) return 1500
        var best = 0
        var i = 0
        while (i < type.length) {
            if (!type[i].isDigit()) { i++; continue }
            val start = i
            while (i < type.length && type[i].isDigit()) i++
            val n = type.substring(start, i).toIntOrNull() ?: 0
            if (n in 8..500 && n > best) best = n
        }
        return best
    }

    /**
     * 返回可用档位（按码率降序）；返回 null 表示"这次请求没拿到可用的东西"
     * （ret!=0 / 未授权 / 不是对象）—— 调用方据此回落，不要当成"没有更高档"。
     */
    fun parse(json: JsonObject): List<QualityLevel>? {
        val ret = (json["ret"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull()
        if (ret != null && ret != 0) return null
        val info = json["trackInfo"] as? JsonObject ?: return null
        val authorized = (info["isAuthorized"] as? JsonPrimitive)?.content?.trim() == "true"
        if (!authorized) return null

        val list = info["playUrlList"] as? JsonArray ?: return emptyList()
        return list.mapNotNull { el ->
            val o = el as? JsonObject ?: return@mapNotNull null
            val type = (o["type"] as? JsonPrimitive)?.content?.trim().orEmpty()
            val enc = (o["url"] as? JsonPrimitive)?.content?.trim().orEmpty()
            if (enc.isEmpty()) return@mapNotNull null
            val url = PlayUrlCipher.decrypt(enc)
            if (!url.startsWith("http")) return@mapNotNull null
            val kbps = kbpsOfType(type)
            QualityLevel(labelOf(type), url) to kbps
        }
            .sortedByDescending { it.second }   // 稳定排序：同码率保持上游顺序
            .map { it.first }
    }

    /** 展示名：读得出码率就用「128k」，读不出就原样用 type（不猜） */
    private fun labelOf(type: String): String {
        val kb = kbpsOfType(type)
        return if (kb > 0) kb.toString() + "k" else type.ifBlank { "默认" }
    }
}

/**
 * 新版取址探测：请求 → 解析 → 档位列表。任何失败都返回空列表（调用方回落 baseInfo）。
 */
class XimalayaPlaypageProbe(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val cookieProvider: CookieProvider,
    private val nowMs: () -> Long = { 0L },
) {

    suspend fun probe(trackId: Long, cookie: String? = null, level: Int = 2, device: String = "www2"): List<QualityLevel> {
        if (trackId <= 0L) return emptyList()
        val c = cookie ?: runCatching { cookieProvider.cookie() }.getOrNull()
        // 签名只要时间戳；没登录也照签（接口会回 isAuthorized=false，我们据此回落）
        val sign = XmSignV2.sign(nowMs())
        val headers = OpenRoutes.playPageHeaders(trackId, c, sign)
        val resp = throttle.run { fetcher.get(OpenRoutes.playPage(trackId, nowMs(), level, device), headers) }

        if (resp !is FetchOutcome.Ok) {
            val kind = (resp as? FetchOutcome.Failed)?.kind ?: "?"
            QualityLog.probe("ximalaya", -1, "api=playpage net=" + kind)
            return emptyList()
        }
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull()
        if (json == null) {
            QualityLog.probe("ximalaya", resp.httpStatus, "api=playpage non-json chars=" + resp.text.length)
            return emptyList()
        }
        val levels = XimalayaPlaypageParser.parse(json)
        val types = (json["trackInfo"] as? JsonObject)?.let { info ->
            (info["playUrlList"] as? JsonArray)?.joinToString(",") { el ->
                ((el as? JsonObject)?.get("type") as? JsonPrimitive)?.content ?: "?"
            }
        }.orEmpty()
        QualityLog.probe(
            "ximalaya", resp.httpStatus,
            "api=playpage levels=" + (levels?.size ?: 0) +
                " types=" + types.ifBlank { "-" } +
                " auth=" + (((json["trackInfo"] as? JsonObject)?.get("isAuthorized") as? JsonPrimitive)?.content ?: "?"),
        )
        return levels ?: emptyList()
    }
}
