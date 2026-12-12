package com.local.audiobook.core.engine

// 头部纪律（§19.2 血泪教训）：按 host 精确匹配才注入 UA+Referer；不匹配必须原样（空 headers）。
// 纯函数，单测覆盖正例与错配必须不动 headers 的用例。
object AudioUrlHeaders {

    private val AUDIO_HOSTS = listOf("ximalaya.com", "xmcdn.com")
    // .m4s 是 B 站的分片音频（非 m3u8 清单，是可直接播的独立片段）
    // .mnac 是喜马 audiopay CDN 的 AAC 容器后缀（2026-12-02 实测：playpage 解出来的
    // 128KMP3/66KMNAC 档地址是 .../xxx.mnac?sign=...&buy_key=...；不加这条出口闸会把
    // 真正的高码率地址当成"网页地址"拦掉，整条 320k 通路白做）
    private val AUDIO_EXT = listOf(".mp3", ".m4a", ".aac", ".flac", ".m3u8", ".m4s", ".ogg", ".wav", ".mnac")

    fun hostOf(url: String): String? =
        url.substringAfter("://", missingDelimiterValue = "")
            .substringBefore('/')
            .substringBefore(':')
            .takeIf { it.isNotEmpty() }
            ?.lowercase()

    // host == 域 或以「.域」结尾（子域）。防 fakeximalaya.com 这类后缀伪装。
    fun isAudioHost(url: String): Boolean {
        val h = hostOf(url) ?: return false
        return AUDIO_HOSTS.any { h == it || h.endsWith("." + it) }
    }

    // 级1 判定：输入已是音频直链（扩展名判断，剥查询串）
    fun isDirectAudio(url: String): Boolean {
        val clean = url.substringBefore('?').lowercase()
        return AUDIO_EXT.any { clean.endsWith(it) }
    }

    /**
     * 出口闸：这个 URL 能不能当"音频直链"交给播放器。
     *
     * isDirectAudio 只看扩展名（.mp3/.m4a/...），但网页地址也可能带查询串伪造扩展名，
     * 而且 m3u8 是播放列表不是音频文件，AVPlayer 能吃、原生播放器不一定。
     *
     * 2026-11-24 血泪：https://www.ximalaya.com/sound/{id} 这个**网页**被当成音频播了，
     * AVPlayer 报 -12847（kAudioFormatUnsupportedDataFormatError），用户只看到一句无用的错误码。
     * 网页页面永远不是音频直链 —— 这里显式拦掉门户域名。
     */
    fun isPlayableAudio(url: String): Boolean {
        val ok = url.trim()
        if (!ok.startsWith("http://") && !ok.startsWith("https://")) return false
        // 网页后缀直接否掉（防 /sound/123.html?x=.mp3 这种伪造）。必须在解析 query 之前判。
        val path = ok.substringBefore('?').substringBefore('#').lowercase()
        if (path.endsWith(".html") || path.endsWith(".htm") || path.endsWith(".php")) return false
        val fact = pageHost(ok)
        // 门户/页面域名下永远不是音频文件（音频都在 xmcdn / files.xxx 这类 CDN 上）
        if (fact != null && PAGE_HOSTS.any { fact == it || fact.endsWith("." + it) }) return false
        // 末段必须是音频扩展名
        val clean = ok.substringBefore('?').substringBefore('#').lowercase()
        return AUDIO_EXT.any { clean.endsWith(it) }
    }

    /**
     * 允许「无扩展名但确实是音频」的中转口：
     *   /program/get-source/N  vbus 中转，302 到 files.*.mp3
     *   /meting/               netease 中转，302 到 music.126.net 的 mp3
     *   /get-source/           同类中转型音频口
     *   /audiostream/redirect/ 蜻蜓 FM（实测：200 audio/mpeg → 302 到 vohwod-client-sign.qtfm.cn/....m4a）
     *
     * v1.4.9 审计：蜻蜓的地址路径没有扩展名，不列这里会被威威实实地全部拦掉 ——
     * 该源会「永远播不了」而且报错文案还是「只给了网页地址」。
     */
    private val RELAY_PATH = listOf(
        "/program/get-source/",   // vbus：302 到 files.vbus.cc/xxx.mp3
        "/meting/",               // netease：音乐代理，302 到 126.net
        "/get-source/",           // 同类中转口
        "/audiostream/redirect/", // 蜻蜓 FM：audio.qtfm.cn/audiostream/redirect/...，302 到 *.m4a
        "/mobile/redirect/",       // 喜马拉雅：mobile.ximalaya.com/mobile/redirect/free/play/{id}/{q}，302 到 audiopay CDN 的 m4a
    )

    /**
     * 出口闸的宽松版：在 isPlayableAudio 之外，额外放行三类**已知会被播放器跟 302/直读**的地址：
     *  - 中转过路口（vbus /program/get-source/N → 302 到 files.*.mp3）
     *  - 已知音频 CDN 上的无扩展名资源（xmcdn / files.vbus.cc）
     *
     * 门户域名（ximalaya.com/kuwo.cn/bilibili.com/...）依然一票否决 —— 这条没有任何例外，
     * 因为 https://www.ximalaya.com/sound/{id} 这类网页地址就是这样被当音频播出去、
     * 让 AVPlayer 报 -12847 的。
     */
    fun isPlayableAudioOrRelay(url: String): Boolean {
        val ok = url.trim()
        if (!ok.startsWith("http://") && !ok.startsWith("https://")) return false
        // 【2026-11-28 P0 顺序修正】中转口必须**先于**「门户域名一票否决」来判断。
        // 原来的顺序是先看域名：喜马的中转口 mobile.ximalaya.com/mobile/redirect/... 落在 ximalaya.com 下，
        // 直接连否，根本轮不到下面的放行表 —— 于是引擎连免费集都交不出地址（baseInfo 给的就是这种中转口），
        // 那种专辑的每一集都只能靠网页嗅探，前台也慢、后台更没保证。
        // 只拿「路径部分」比对（去掉 query 和 fragment），避免页面地址靠查询串里带个关键词混过去。
        val path = ok.substringBefore('?').substringBefore('#')
        if (RELAY_PATH.any { path.contains(it) }) return true
        val fact = pageHost(ok)
        if (fact != null && PAGE_HOSTS.any { fact == it || fact.endsWith("." + it) }) return false
        return isPlayableAudio(ok)
    }

    /**
     * 引擎统一出口：所有 extract 返回给播放器的地址都必须先过这里。
     * 不过就抛 ParseFailed，绝不把网页地址当成功结果返回。
     */
    fun requirePlayable(url: String, source: String): String {
        if (!isPlayableAudioOrRelay(url)) {
            throw com.local.audiobook.core.SourceErrors.ParseFailed(
                source + " 只给了网页地址，没给音频直链：" + url.take(120)
            )
        }
        return url
    }

    /** 门户/页面域名：这些域下的地址绝不会是音频文件（音频都在 xmcdn 这类 CDN 上） */
    private val PAGE_HOSTS = listOf(
        "ximalaya.com", "ximalaya.cn", "ximalaya.net",
        // kuwo 必须写全名：kw-bj.kuwo.cn 是它自己的音频 CDN，按父域一票否决会把 kuwo 整个源杀掉
        "www.kuwo.cn", "m.kuwo.cn", "bilibili.com", "b23.tv", "qingting.fm",
        // 蜻蜓同理：audio.qtfm.cn 是它自己的音频 CDN，按父域写会把整个蜻蜓源杀掉
        "www.qtfm.cn", "m.qtfm.cn",
        // 163.com 全域会误杀 music.126.net？不会，不同域；但 m.163.com 的页面地址要拦，音频在 126.net
        "music.163.com", "m.163.com", "y.qq.com",
    )

    /** 取去掉端口和用户信息的 host，用于门户域名判断 */
    private fun pageHost(url: String): String? =
        url.substringAfter("://", missingDelimiterValue = "")
            .substringBefore('/')
            .substringAfterLast('@')
            .substringBefore(':')
            .takeIf { it.isNotEmpty() }
            ?.lowercase()

    /**
     * 音频请求头。音频 CDN（xmcdn）只发 UA ——
     * 2026-11-25 真机复测修正：xmcdn 对 Referer **不校验**（带不带都是 206），403 的真实边界是
     *
     * 2026-11-25 修：这里以前对 xmcdn 也塞 Referer，而 XimalayaOpenSource 只发 UA。
     * 结果同一个 CDN 地址两个源行为分裂：登录用户走登录版引擎反而 403，
     * 未登录走 open 源反而正常 —— 表现就是「同一个源，有时能播有时不能」。
     * 页面请求（ximalaya.com 的网页/接口）仍然需要 Referer。
     */
    fun headersFor(audioUrl: String): Map<String, String> = when {
        isAudioCdn(audioUrl) -> mapOf("User-Agent" to OpenRoutes.AUDIO_UA)
        isAudioHost(audioUrl) -> mapOf("User-Agent" to SearchRoutes.WEB_UA, "Referer" to "https://www.ximalaya.com/")
        else -> emptyMap()
    }

    /** 音频 CDN 专属：与 OpenRoutes.isAudioCdn 同一套判定，避免两处漂移 */
    private fun isAudioCdn(url: String): Boolean = OpenRoutes.isAudioCdn(url)
}
