package com.local.audiobook.core.engine

/**
 * 一个**真实**音质档位：label 给人看（320k / 128k / 64k / flac），url 是能直接播放的直链。
 *
 * 这里的每一条都必须来自上游响应里真实存在的地址 —— 见 [QualityOptions] 的纪律。
 */
data class QualityLevel(val label: String, val url: String) {
    val kbps: Int get() = QualityOptions.kbpsOf(label)
}

/**
 * 音质档位编解码（`label|url` 换行分隔）。
 *
 * 【为什么不复用 bitrateOptions】
 * bitrateOptions 是旧格式（`label|url` **逗号**分隔），Swift 壳已经在读，
 * 改它 = 跨仓破坏；而且它的语义是「同一条轨的备选地址」，没有排序、没有出口闸。
 * qualityOptions 的语义是「播放页音质面板的行」：有序、可选、每行都能播。
 *
 * 【三条纪律】
 *  1. **不放假档位**：没有真实 url 的档位一律不进结果，宁可为空。
 *  2. **进不来网页**：每行都要过 [AudioUrlHeaders.isPlayableAudioOrRelay]，
 *     `https://www.ximalaya.com/sound/{id}` 这种地址写进面板 = 用户点了播不了。
 *  3. **排序稳定**：encode 统一按码率降序，UI 不用自己比大小；同码率保持调用方顺序。
 */
object QualityOptions {

    /** 偏好值：交给引擎「自己挑最高可用」 */
    const val AUTO: String = "auto"

    private const val SEPARATOR = "\n"
    private const val FIELD = "|"

    /**
     * 从 label 推码率（只用于排序与「自动」选最高，不参与展示）。
     *
     * - `320k` / `128k` / `64k` / `32k` → 数字本身
     * - `flac` / `lossless` / `hires` → 1500（无损，永远排在有损之上）
     * - `Q1`/`默认` 这类认不出的 → 0（不猜，排最后）
     */
    fun kbpsOf(label: String): Int {
        val l = label.trim().lowercase()
        if (l.isEmpty()) return 0
        // [实测] 喜马播放页的无损档 type 是 **FHQ**（URL 才是 .flac），不认它就会把无损
        // 当成「未知码率」排到最后 —— 明明有 1300kbps 的档，却取了 96k 的 AAC。
        if (l.contains("flac") || l.contains("lossless") || l.contains("hires") ||
            l.contains("fhq") || l.contains("无损") || l == "sq") return 1500
        val digits = l.filter { it.isDigit() }
        val n = digits.toIntOrNull() ?: return 0
        // 【假解锁根因】原来写的是 8..1000：无损档的标签是 "1500k"（由 type=FHQ 换算），
        // 1500 落在范围外 → 码率算成 0 → 排序垫底 → 明明探到无损，实际取的是 128k。
        // 实测无损在 1300~2123 kbps，放宽到 4000。
        return if (n in 8..4000) n else 0
    }

    /** 出口闸：能不能作为一档「能播的地址」 */
    private fun usable(url: String): Boolean =
        url.isNotBlank() && AudioUrlHeaders.isPlayableAudioOrRelay(url)

    /**
     * 编码成 Episode.qualityOptions。已按码率降序；重复 url 只留第一条；不可播的整行丢弃。
     * 全部被丢弃时返回空串（= 未提供），绝不返回只有换行符的「看起来有档位」的垃圾。
     */
    fun encode(levels: List<QualityLevel>): String =
        levels
            .filter { it.label.isNotBlank() && usable(it.url) }
            .sortedByDescending { it.kbps }
            .distinctBy { it.url }
            .joinToString(SEPARATOR) { sanitizeLabel(it.label) + FIELD + it.url }

    /** 解码；坏行（没竖线 / 空 label / 网页地址 / 重复）逐行丢弃，不抛异常。 */
    fun parse(raw: String): List<QualityLevel> {
        if (raw.isBlank()) return emptyList()
        val out = ArrayList<QualityLevel>()
        for (line in raw.split('\n', '\r')) {
            val s = line.trim()
            if (s.isEmpty()) continue
            val i = s.indexOf('|')
            if (i <= 0 || i >= s.length - 1) continue
            val label = s.substring(0, i).trim()
            val url = s.substring(i + 1).trim()
            if (label.isEmpty() || !usable(url)) continue
            if (out.any { it.url == url }) continue
            out.add(QualityLevel(label, url))
        }
        return out.sortedByDescending { it.kbps }
    }

    /** 最高可用档；空/全坏 → null */
    fun best(raw: String): QualityLevel? = parse(raw).firstOrNull()

    /**
     * 按偏好挑一档。
     *
     * quality 的三种输入形态（Swift 壳的偏好值直接透传，不用在壳里判断）：
     *  · 空 / "auto"        → 最高可用
     *  · 完整 url           → 该 url 对应的档（用户点的是某一行的地址）
     *  · label（"320k"/"flac"）→ 该 label 的档，找不到再按前缀兼容（"320" → "320k"）
     * 找不到就返回 null —— 调用方据此回落，不能瞎给一档。
     */
    fun pick(raw: String, quality: String?): QualityLevel? {
        val levels = parse(raw)
        if (levels.isEmpty()) return null
        val q = quality?.trim().orEmpty()
        if (q.isEmpty() || q.equals(AUTO, ignoreCase = true)) return levels.first()
        return levels.firstOrNull { it.url == q }
            ?: levels.firstOrNull { it.label.equals(q, ignoreCase = true) }
            ?: levels.firstOrNull { it.label.startsWith(q, ignoreCase = true) }
    }

    /** 合并多组档位（同一 url 只留先出现的），结果按码率降序 */
    fun merge(vararg groups: List<QualityLevel>): List<QualityLevel> =
        groups.flatMap { it }
            .filter { it.label.isNotBlank() && usable(it.url) }
            .distinctBy { it.url }
            .sortedByDescending { it.kbps }

    /** 拼 url 用，label 里不许出现分隔符（否则解析回来会错位） */
    private fun sanitizeLabel(label: String): String =
        label.replace(FIELD, "/").replace("\n", " ").replace("\r", " ").trim()
}

/**
 * 音质日志（QUALITY 前缀）。
 *
 * 【纪律】**只记档位与 host**：不记 url 全文（喜马的 redirect 链带 buy_key/sign，
 * 等于把可播放凭据写进日志），也不记 Cookie 值。用户在真机上截图/导日志时
 * 这一行要能直接贴出来，而不泄露任何能复用的东西。
 */
object QualityLog {
    /**
     * 探测过程日志（每次 probe 必打一行，成功失败都打）。
     *
     * 【为什么单独一条】真机反馈只有「quality levels=0」，看不出是没发请求、404、风控还是字段不认识。
     * 这条只记 **HTTP 状态 + 档位数 + 是否带签名 + 上游 ret**，同样不含 url / cookie 值。
     */
    fun probe(source: String, status: Int, note: String = "") {
        val tail = if (note.isBlank()) "" else " " + note
        println("QUALITY probe source=" + source + " status=" + status + tail)
    }

    /** 酷我分类分页日志（任务指定前缀 KUWO cat）：只记页码/条数/总数/分类 id */
    fun kuwoCategory(page: Int, rows: Int, total: Long, classifyId: Long) {
        println("KUWO cat page=" + page + " rows=" + rows + " total=" + total + " classify=" + classifyId)
    }

    fun quality(source: String, tiers: List<QualityLevel>, host: String, note: String = "") {
        val labels = if (tiers.isEmpty()) "-" else tiers.joinToString(",") { it.label }
        val h = host.ifBlank { "-" }
        val tail = if (note.isBlank()) "" else " " + note
        println("QUALITY " + source + " tiers=" + labels + " host=" + h + tail)
    }
}
