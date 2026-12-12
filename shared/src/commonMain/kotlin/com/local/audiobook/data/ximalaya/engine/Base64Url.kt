package com.local.audiobook.data.ximalaya.engine

/**
 * URL-safe Base64（**无填充**），纯 Kotlin。
 *
 * commonMain 没有 `java.util.Base64`，而 xm-sign 与 playUrl 解密都要用它：
 *  · 签名输出：urlsafe 编码后去掉 '='；
 *  · 解密输入：先把 '_'/'-' 当 '/'/'+' 解回，再补 '=' 到 4 的倍数。
 */
internal object Base64Url {

    private const val ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

    fun encodeNoPad(data: ByteArray): String {
        val sb = StringBuilder((data.size + 2) / 3 * 4)
        var i = 0
        while (i + 2 < data.size) {
            val n = ((data[i].toInt() and 0xff) shl 16) or
                ((data[i + 1].toInt() and 0xff) shl 8) or (data[i + 2].toInt() and 0xff)
            sb.append(ALPHABET[(n ushr 18) and 63])
            sb.append(ALPHABET[(n ushr 12) and 63])
            sb.append(ALPHABET[(n ushr 6) and 63])
            sb.append(ALPHABET[n and 63])
            i += 3
        }
        when (data.size - i) {
            1 -> {
                val n = (data[i].toInt() and 0xff) shl 16
                sb.append(ALPHABET[(n ushr 18) and 63]).append(ALPHABET[(n ushr 12) and 63])
            }
            2 -> {
                val n = ((data[i].toInt() and 0xff) shl 16) or ((data[i + 1].toInt() and 0xff) shl 8)
                sb.append(ALPHABET[(n ushr 18) and 63]).append(ALPHABET[(n ushr 12) and 63])
                    .append(ALPHABET[(n ushr 6) and 63])
            }
        }
        return sb.toString()
    }

    /** 宽松解码：兼容标准与 urlsafe 两种字母表，忽略 '='、空白与无法识别的字符 */
    fun decode(raw: String): ByteArray {
        val out = ArrayList<Byte>(raw.length * 3 / 4 + 3)
        var buffer = 0
        var bits = 0
        for (ch in raw) {
            val v = when (ch) {
                in 'A'..'Z' -> ch - 'A'
                in 'a'..'z' -> ch - 'a' + 26
                in '0'..'9' -> ch - '0' + 52
                '+', '-' -> 62
                '/', '_' -> 63
                '=' -> continue
                else -> continue
            }
            buffer = (buffer shl 6) or v
            bits += 6
            if (bits >= 8) {
                bits -= 8
                out.add(((buffer ushr bits) and 0xff).toByte())
            }
        }
        return out.toByteArray()
    }
}
