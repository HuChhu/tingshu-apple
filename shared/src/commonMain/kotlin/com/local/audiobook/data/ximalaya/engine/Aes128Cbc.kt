package com.local.audiobook.data.ximalaya.engine

/**
 * 纯 Kotlin AES-128-CBC（**只加密**）+ PKCS7。
 *
 * 【为什么自己写】commonMain 不能碰 javax.crypto（iOS 也没有），而 xm-sign 的新版算法
 * 必须做一次 AES。参考实现（musicdl 的 ximalaya.py）用的是 pycryptodome，
 * 这里按 FIPS-197 重写，并用其官方测试向量把实现钉死（见 AesCbcTest）。
 *
 * 【范围】只做「加密一个 16 字节块」所需的全部逻辑：密钥扩展、SubBytes/ShiftRows/MixColumns、
 * CBC 链接、PKCS7 填充。**不做解密**——签名只需要单向加密，多写一半代码就多一半出错面。
 */
object Aes128Cbc {

    /** FIPS-197 S-box（加密方向） */
    private val SBOX = intArrayOf(
        0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
        0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
        0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
        0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
        0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
        0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
        0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
        0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
        0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
        0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
        0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
        0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
        0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
        0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
        0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
        0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16,
    )

    private val RCON = intArrayOf(0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36)

    /** PKCS7 填充（整块时补满一整块 —— 与参考实现 `padding = 16 - len%16` 一致） */
    fun pkcs7(data: ByteArray, blockSize: Int = 16): ByteArray {
        val pad = blockSize - data.size % blockSize
        val out = ByteArray(data.size + pad)
        for (i in data.indices) out[i] = data[i]
        for (i in data.size until out.size) out[i] = pad.toByte()
        return out
    }

    /**
     * AES-128-CBC 加密。[data] 必须是 16 的整数倍（先 [pkcs7]）。
     * [key] / [iv] 都必须 16 字节。
     */
    fun encrypt(key: ByteArray, iv: ByteArray, data: ByteArray): ByteArray {
        require(key.size == 16) { "AES-128 key must be 16 bytes" }
        require(iv.size == 16) { "IV must be 16 bytes" }
        require(data.size % 16 == 0) { "data must be padded to 16-byte blocks" }
        val roundKeys = expandKey(key)
        val out = ByteArray(data.size)
        var prev = iv.copyOf()
        val block = ByteArray(16)
        var off = 0
        while (off < data.size) {
            for (i in 0 until 16) block[i] = (data[off + i].toInt() xor prev[i].toInt()).toByte()
            encryptBlock(roundKeys, block)
            for (i in 0 until 16) out[off + i] = block[i]
            prev = block.copyOf()
            off += 16
        }
        return out
    }

    /** 11 轮密钥 × 16 字节 = 176 字节（列主序，与 FIPS-197 一致） */
    private fun expandKey(key: ByteArray): ByteArray {
        val w = ByteArray(176)
        for (i in 0 until 16) w[i] = key[i]
        var bytesGenerated = 16
        var rconIndex = 0
        val temp = ByteArray(4)
        while (bytesGenerated < 176) {
            for (i in 0 until 4) temp[i] = w[bytesGenerated - 4 + i]
            if (bytesGenerated % 16 == 0) {
                // RotWord + SubWord + Rcon
                val t0 = temp[0]
                temp[0] = (SBOX[temp[1].toInt() and 0xff] xor RCON[rconIndex]).toByte()
                temp[1] = SBOX[temp[2].toInt() and 0xff].toByte()
                temp[2] = SBOX[temp[3].toInt() and 0xff].toByte()
                temp[3] = SBOX[t0.toInt() and 0xff].toByte()
                rconIndex++
            }
            for (i in 0 until 4) {
                w[bytesGenerated] = (w[bytesGenerated - 16].toInt() xor temp[i].toInt()).toByte()
                bytesGenerated++
            }
        }
        return w
    }

    private fun encryptBlock(roundKeys: ByteArray, s: ByteArray) {
        addRoundKey(roundKeys, 0, s)
        for (round in 1 until 10) {
            subBytes(s)
            shiftRows(s)
            mixColumns(s)
            addRoundKey(roundKeys, round * 16, s)
        }
        subBytes(s)
        shiftRows(s)
        addRoundKey(roundKeys, 160, s)
    }

    private fun addRoundKey(roundKeys: ByteArray, keyOff: Int, s: ByteArray) {
        for (i in 0 until 16) s[i] = (s[i].toInt() xor roundKeys[keyOff + i].toInt()).toByte()
    }

    private fun subBytes(s: ByteArray) {
        for (i in 0 until 16) s[i] = SBOX[s[i].toInt() and 0xff].toByte()
    }

    /** 行移位：第 r 行循环左移 r 字节（布局 i = r + 4c） */
    private fun shiftRows(s: ByteArray) {
        var t = s[1]; s[1] = s[5]; s[5] = s[9]; s[9] = s[13]; s[13] = t
        t = s[2]; s[2] = s[10]; s[10] = t
        t = s[6]; s[6] = s[14]; s[14] = t
        t = s[15]; s[15] = s[11]; s[11] = s[7]; s[7] = s[3]; s[3] = t
    }

    private fun mixColumns(s: ByteArray) {
        for (c in 0 until 4) {
            val i = c * 4
            val a0 = s[i].toInt() and 0xff
            val a1 = s[i + 1].toInt() and 0xff
            val a2 = s[i + 2].toInt() and 0xff
            val a3 = s[i + 3].toInt() and 0xff
            s[i] = (xtime(a0) xor (xtime(a1) xor a1) xor a2 xor a3).toByte()
            s[i + 1] = (a0 xor xtime(a1) xor (xtime(a2) xor a2) xor a3).toByte()
            s[i + 2] = (a0 xor a1 xor xtime(a2) xor (xtime(a3) xor a3)).toByte()
            s[i + 3] = ((xtime(a0) xor a0) xor a1 xor a2 xor xtime(a3)).toByte()
        }
    }

    private fun xtime(x: Int): Int {
        val r = (x shl 1) and 0xff
        return if (x and 0x80 != 0) r xor 0x1b else r
    }
}
