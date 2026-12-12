package com.local.audiobook.core.deeplink

/**
 * 深链接（2026-12-08 W3）。
 *
 * 目标：通知 / 分享 / Safari 点进来能直达专辑或搜索，而不是永远停在首页。
 *
 * ============ URL 规范（scheme 固定 tingshu，host 与参数大小写不敏感） ============
 *   tingshu://album/<albumId>?source=<sourceId>              打开专辑
 *   tingshu://play/<albumId>?track=<trackId>&source=<src>     打开专辑并定位到某集
 *   tingshu://category/<categoryId>                           切到分类页并选中分类
 *   tingshu://search?q=<关键词>                                切到分类页并直接搜索
 *
 * · source 缺省为空 → 由调用方按默认源处理；
 * · albumId / categoryId 必须是正整数，否则整条链接视为无效（返回 null，**不做猜测**）；
 * · 未知 host 一律返回 null —— 宁可什么都不做，也不要跳到错误页面。
 *
 * 为什么用 Kotlin 写：纯 Swift 在本机（Linux，无 Xcode）跑不了单测，
 * 放 commonMain 就能进全量测试回归。
 */
data class DeepLink(
    val host: String,
    /** album / play 时有值 */
    val albumId: Long = 0L,
    /** play 时有值（0 = 不指定集） */
    val trackId: Long = 0L,
    /** 来源 id（空 = 未指定，调用方用默认源） */
    val source: String = "",
    /** category 时有值 */
    val categoryId: Long = 0L,
    /** search 的查询词（已 URL 解码） */
    val query: String = "",
)

object DeepLinkParser {

    const val SCHEME = "tingshu"

    /** 解析一条深链接；无效返回 null（未知 host / 缺 id / id<=0 / 不是本 scheme） */
    fun parse(raw: String): DeepLink? {
        val text = raw.trim()
        if (text.isEmpty()) return null
        val schemeEnd = text.indexOf("://")
        if (schemeEnd <= 0) return null
        if (!text.substring(0, schemeEnd).equals(SCHEME, ignoreCase = true)) return null
        val rest = text.substring(schemeEnd + 3)
        val hostEnd = rest.indexOfFirst { it == '/' || it == '?' || it == '#' }.let { if (it < 0) rest.length else it }
        val host = rest.substring(0, hostEnd).lowercase()
        val afterHost = if (hostEnd >= rest.length) "" else rest.substring(hostEnd)

        val pathPart = afterHost.substringBefore('?').substringBefore('#').trim('/')
        val queryPart = afterHost.substringAfter('?', "").substringBefore('#')
        val params = parseQuery(queryPart)

        return when (host) {
            "album" -> {
                val segs = pathPart.split('/').filter { it.isNotEmpty() }
                val id = segs.getOrNull(0)?.toLongOrNull() ?: params["albumid"]?.toLongOrNull() ?: 0L
                if (id <= 0L) return null
                // 支持 /album/<id>/track/<trackId> 这种路径形式
                val pathTrack = if (segs.size >= 3 && segs[1].equals("track", ignoreCase = true)) {
                    segs[2].toLongOrNull() ?: 0L
                } else 0L
                DeepLink(
                    host = host,
                    albumId = id,
                    trackId = pathTrack,
                    source = params["source"].orEmpty(),
                )
            }
            "play" -> {
                val segs = pathPart.split('/').filter { it.isNotEmpty() }
                val id = segs.getOrNull(0)?.toLongOrNull() ?: params["albumid"]?.toLongOrNull() ?: 0L
                if (id <= 0L) return null
                val pathTrack = if (segs.size >= 3 && segs[1].equals("track", ignoreCase = true)) {
                    segs[2].toLongOrNull() ?: 0L
                } else 0L
                DeepLink(
                    host = host,
                    albumId = id,
                    trackId = pathTrack
                        .takeIf { it > 0L }
                        ?: params["track"]?.toLongOrNull()
                        ?: params["trackid"]?.toLongOrNull()
                        ?: 0L,
                    source = params["source"].orEmpty(),
                )
            }
            "category" -> {
                val id = pathPart.toLongOrNull() ?: params["categoryid"]?.toLongOrNull() ?: 0L
                if (id <= 0L) return null
                DeepLink(host = host, categoryId = id)
            }
            "search" -> {
                val q = params["q"] ?: params["query"] ?: params["keyword"] ?: ""
                if (q.isBlank()) return null
                DeepLink(host = host, query = q)
            }
            else -> null
        }
    }

    /** 极简 query 解析：按 & 拆，key 小写，值做 URL 解码（+ → 空格） */
    private fun parseQuery(q: String): Map<String, String> {
        if (q.isBlank()) return emptyMap()
        val out = HashMap<String, String>()
        for (kv in q.split('&')) {
            if (kv.isEmpty()) continue
            val k = kv.substringBefore('=').lowercase()
            val v = kv.substringAfter('=', "")
            if (k.isNotEmpty()) out[k] = urlDecode(v)
        }
        return out
    }

    /** 只处理 %XX 与 + 两种，够 URL 查询串用（不引第三方库） */
    fun urlDecode(s: String): String {
        if (s.isEmpty()) return s
        val bytes = ArrayList<Byte>(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            when {
                c == '+' -> { bytes.add(' '.code.toByte()); i++ }
                c == '%' && i + 2 < s.length -> {
                    val hex = s.substring(i + 1, i + 3).toIntOrNull(16)
                    if (hex != null) { bytes.add(hex.toByte()); i += 3 }
                    else { bytes.add(c.code.toByte()); i++ }
                }
                else -> { bytes.add(c.code.toByte()); i++ }
            }
        }
        return bytes.toByteArray().decodeToString()
    }
}
