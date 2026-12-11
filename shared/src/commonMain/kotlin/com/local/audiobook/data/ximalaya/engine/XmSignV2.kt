package com.local.audiobook.data.ximalaya.engine

import kotlin.random.Random

/**
 * 新版 xm-sign（2026-12-02）。
 *
 * 参考实现：musicdl 的 `XimalayaMusicClient.getxmsign`：
 * ```
 * head = urandom(4).hex() + urandom(2).hex() + base62(nowMs) + "0202"   // 8+4+8+4 = 24 字符
 * crc  = crc32(head) 8 位小写 hex
 * raw  = PKCS7(head + crc)                                             // 32 → 48 字节
 * sid  = urlsafe_b64(AES-128-CBC(key=iv="y3hbnr8d4s2ztjbc", raw)).rstrip("=")
 * sign = "&&" + sid + "_2"
 * ```
 *
 * 【为什么不复用旧 XmSignEngine】旧版是 `xmly + path + query + token + ts` 的摘要签名，
 * 只对 revision 系列接口有效；新版走 AES，只对 `mobile-playpage/track/v3/baseInfo` 有效。
 * 两套算法**并存**：旧文件保留（还有单测在钉它），新签名单独立一个对象。
 */
object XmSignV2 {

    private const val ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private val KEY = "y3hbnr8d4s2ztjbc".encodeToByteArray()

    /**
     * base62，左侧补 0 到 8 位。
     * 注意字母表顺序是 0-9a-zA-Z（**小写在大写前面**），与常见实现相反，抄错就签不过。
     */
    fun base62(value: Long): String {
        if (value <= 0L) return "0".padStart(8, '0')
        var n = value
        val sb = StringBuilder()
        while (n > 0) {
            sb.append(ALPHABET[(n % 62L).toInt()])
            n /= 62L
        }
        return sb.reverse().toString().padStart(8, '0')
    }

    /** head = 12 位随机 hex + base62(nowMs) + "0202"。纯函数（随机前缀由调用方给），供单测逐字比对。 */
    fun head(nowMs: Long, randomPrefix12Hex: String): String =
        randomPrefix12Hex + base62(nowMs) + "0202"

    /**
     * 生成 xm-sign 头。
     *
     * @param nowMs 毫秒时间戳（生产用真实时钟）
     * @param randomHex 12 位 hex 随机前缀；默认取 6 个随机字节，测试时注入固定值
     */
    fun sign(nowMs: Long, randomHex: () -> String = ::randomHex12): String {
        val h = head(nowMs, randomHex())
        val crc = Crc32.hex8(h.encodeToByteArray())
        val padded = Aes128Cbc.pkcs7((h + crc).encodeToByteArray())
        val sid = Base64Url.encodeNoPad(Aes128Cbc.encrypt(KEY, KEY, padded))
        return "&&" + sid + "_2"
    }

    /** 6 个随机字节 → 12 位小写 hex */
    fun randomHex12(): String {
        val chars = CharArray(12)
        for (i in 0 until 6) {
            val b = Random.nextInt(256)
            chars[i * 2] = HEX[b ushr 4]
            chars[i * 2 + 1] = HEX[b and 0x0f]
        }
        return chars.concatToString()
    }

    private const val HEX = "0123456789abcdef"
}
