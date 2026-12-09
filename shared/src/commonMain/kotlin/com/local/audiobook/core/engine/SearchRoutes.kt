package com.local.audiobook.core.engine

// 对拍基准：bridge api.py 的 URL 模板 + UA（bridge 是我们的代码）
object SearchRoutes {
    const val MOBILE_BASE = "https://mobile.ximalaya.com"
    const val WEB_BASE = "https://www.ximalaya.com"
    const val MOBILE_UA = "ting_6.6.90(Galaxy,Android15)"
    const val WEB_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    /** 图床前缀。旧值是 "https://<cdn>/" 占位符，直接拼出的是坏地址 → 全部海报出不来。
     * 实测喜马图床走 imagev2，无防盗链；已是完整 URL 或协议相对写法时走其它分支，不进这里。 */
    const val IMAGE_CDN = "https://imagev2.xmcdn.com/"

    fun mobileSearch(kw: String, page: Int, rows: Int) =
        MOBILE_BASE + "/mobile-search-search-words-mobile/android/search?kw=" + enc(kw) + "&page=" + page + "&rows=" + rows

    fun webSearch(kw: String, page: Int, rows: Int) =
        WEB_BASE + "/revision/search/main?core=album&kw=" + enc(kw) + "&page=" + page +
            "&spellchecker=true&rows=" + rows + "&condition=relation&device=iPhone"

    fun categoryAlbums(categoryId: Long, pageNum: Int, pageSize: Int) =
        WEB_BASE + "/revision/category/v2/albums?categoryId=" + categoryId + "&pageNum=" + pageNum + "&pageSize=" + pageSize + "&sort=1"

    fun albumUrl(albumId: Long) = WEB_BASE + "/album/" + albumId

    /** 封面地址归一：已经是完整 URL / 协议相对写法原样透出；纯路径才拼图床前缀。 */
    fun coverUrl(path: String): String {
        val s = path.trim()
        if (s.isEmpty()) return ""
        if (s.startsWith("//")) return "https:" + s
        if (s.startsWith("http")) return s
        // 先去掉前导斜杠再判 host：上游会发 "/imagev2.xmcdn.com/storages/a.jpg" 这种带前导斜杠的路径，
        // 以前直接拿原串判 startsWith("imagev2...") 判不中，拼出双 host 的坏地址。
        val bare = s.trimStart('/')
        return when {
            bare.startsWith("imagev2.xmcdn.com/") -> "https://" + bare
            bare.startsWith("fdfs.xmcdn.com/") -> "https://" + bare
            bare.startsWith("a1.xmcdn.com/") -> "https://" + bare
            bare.startsWith("s1.xmcdn.com/") -> "https://" + bare
            else -> IMAGE_CDN + bare
        }
    }

    // UTF-8 百分号编码（commonMain 纯实现）
    fun enc(s: String): String {
        val out = StringBuilder()
        val hex = "0123456789ABCDEF"
        for (byte in s.encodeToByteArray()) {
            val b = byte.toInt() and 0xFF
            val c = b.toChar()
            if (c in 'A'..'Z' || c in 'a'..'z' || c in '0'..'9' || c == '-' || c == '_' || c == '.' || c == '~') out.append(c)
            else { out.append('%'); out.append(hex[b shr 4]); out.append(hex[b and 0x0F]) }
        }
        return out.toString()
    }
}
