package com.local.audiobook.data.ximalaya.engine

/** CRC32（IEEE 802.3，多项式 0xEDB88320），纯 Kotlin，用于 xm-sign 新版算法。 */
object Crc32 {

    private val TABLE = IntArray(256).also { t ->
        for (n in 0 until 256) {
            var c = n
            repeat(8) { c = if (c and 1 != 0) (c ushr 1) xor 0xEDB88320.toInt() else c ushr 1 }
            t[n] = c
        }
    }

    fun of(data: ByteArray): Long {
        var crc = -1  // 0xFFFFFFFF
        for (b in data) {
            crc = TABLE[(crc xor b.toInt()) and 0xff] xor (crc ushr 8)
        }
        return (crc.inv().toLong() and 0xFFFFFFFFL)
    }

    /** 8 位小写十六进制（与参考实现 `{crc:08x}` 一致） */
    fun hex8(data: ByteArray): String = of(data).toString(16).padStart(8, '0')
}
