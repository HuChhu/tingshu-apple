package com.local.audiobook.core.engine

/**
 * 免登录端点（Open Routes）
 *
 * 【来源】反编译 sources_by_agg.jar 的 XimalayaLogin 类时发现：
 * 源作者根本没走 webtk，而是用了另外三个域名的端点。
 *
 * 【实测结果 2026-11-23】
 *   搜索   search.ximalaya.com/front/v1            → 200, 40KB, 完整 docs
 *   详情   www.ximalaya.com/revision/album/v1/simple → 200, ret:200, 7.2KB
 *   曲目   www.ximalaya.com/revision/album/getTracksList → 200, 64 首
 *   曲目   mobwsa.ximalaya.com/mobile/playlist/album/page → 200, **含 playUrl64 直链**
 *   音频   aod.cos.tx.xmcdn.com/.../xxx.mp3       → 200（只要带 UA）
 *
 * 【关键结论】
 *   ① 不需要登录
 *   ② 不需要 webtk
 *   ③ 不需要过极验
 *   ④ 音频 CDN 只校验 User-Agent，不校验 Referer / 签名
 *
 * 这推翻了之前「必须登录才能用」的判断。
 */
object OpenRoutes {

    /** 搜索：返回 response.docs[] */
    const val SEARCH = "https://search.ximalaya.com/front/v1"

    /**
     * 搜索联想：返回 albumResultList[]（**单条**），结构与 front/v1 完全不同。
     *
     * 【2026-11-25 实测发现，很关键】front/v1 和 suggest 是**两个不同的池子**：
     *   · front/v1（网页搜索池）：免费优先。搜「在暴雪时分」返回 19 条，numFound=19 就封顶，
     *     VIP 专辑一条都没有。
     *   · suggest（官方运营联想池）：每个词只给 1 条，但给的是**官方主推那张** ——
     *     正是官方 App 搜索页第一名的那个。
     * 对照实测（同一时刻）：
     *   在暴雪时分 → 77615573（1510 万播放，边江工作室，VIP）
     *   三体       → 40121646（王明军单播）
     *   盗墓笔记   → 3544633（周建龙经典版）
     *   鬼吹灯     → 59325711（潘粤明影视原著）
     *   雪中悍刀行 → 2684034（大斌精品有声）
     *   诡秘之主   → 49808826（多人有声剧）
     * 全都是那条「用户觉得应该有、我们却搜不到」的官方扛把子。
     * 所以主搜之后必须再打一次 suggest 合并，否则用户永远看不到官方主推。
     */
    const val SUGGEST = "https://search.ximalaya.com/suggest"

    /** 专辑详情：返回 data.albumPageMainInfo */
    const val ALBUM_SIMPLE = "https://www.ximalaya.com/revision/album/v1/simple"

    /** 曲目列表（PC）：返回 data.tracks[] */
    const val TRACKS_PC = "https://www.ximalaya.com/revision/album/getTracksList"

    /** 曲目列表（移动）：返回 list[] 且**含 playUrl64/playUrl32 直链** */
    const val TRACKS_MOBILE = "https://mobwsa.ximalaya.com/mobile/playlist/album/page"

    /** 曲目列表（移动备用）：返回 data.list[] */
    const val TRACKS_MOBILE2 = "https://mobile.ximalaya.com/mobile/v1/album/track"

    /** 分类列表 */
    const val CATEGORY = "https://www.ximalaya.com/revision/category/queryCategoryPageAlbums"

    /** 桌面 UA：搜索/详情端点需要它才不触发风控 */
    const val DESKTOP_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0 Safari/537.36"

    /**
     * 音频 CDN 必需的 UA（实测规律 2026-11-23）：
     *   "Mozilla/5.0"（太短）        → 403
     *   ""（curl 默认）              → 403
     *   完整 Chrome UA               → 200 ✓
     *   "ting_6.6.90(Galaxy,Android15)" → 200 ✓
     *
     * 规律：CDN 校验 UA 的「像不像真实客户端」，短 UA 会被拦。
     * 2026-11-25 复测修正：xmcdn 不校验 Referer（带不带都 206），真正的边界是缺 UA。
     */
    const val AUDIO_UA =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    // ---------- URL 构造 ----------

    fun search(keyword: String, page: Int, rows: Int = 20): String =
        SEARCH +
            "?core=album&kw=" + SearchRoutes.enc(keyword) +
            "&page=" + page +
            "&rows=" + rows +
            "&spellchecker=true&condition=relation&device=android&version=9.0.75"

    fun suggest(keyword: String): String = SUGGEST + "?kw=" + SearchRoutes.enc(keyword)

    fun albumSimple(albumId: Long): String =
        ALBUM_SIMPLE + "?albumId=" + albumId

    fun tracksPc(albumId: Long, page: Int, size: Int = 30): String =
        TRACKS_PC + "?albumId=" + albumId + "&pageNum=" + page + "&pageSize=" + size

    fun tracksMobile(albumId: Long, page: Int, size: Int = 20): String =
        // 【P0 v1.4.9】mobwsa 的分页参数是 pageId，不是 pageNum。
        // 写错的话每页都返回第 1 页：1300 集的专辑只能拿到 20 集，而且这 20 集会被反复 addAll。
        TRACKS_MOBILE + "?albumId=" + albumId + "&pageId=" + page + "&pageSize=" + size

    /**
     * 单集播放信息（**客户端通道**，不需要 xm-sign）。
     *
     * 【2026-11-25 破局】`www.ximalaya.com/revision/play/v1/audio` 被 dws 风控接管，
     * 要浏览器指纹算出的 xm-sign，命令行侧复刻不了，全部 404。
     * 但官方客户端走的是这条 mobile 通道，只要登录 Cookie，不要指纹：
     *   · 免费集：isAuthorized=true，playUrl64 = /mobile/redirect/free/play/{id}/1，302 到 audiopay CDN
     *   · 会员集：带会员 Cookie 时 isAuthorized=true，同样给 redirect 链
     *   · 无权限：isAuthorized=false、playUrl64=null（不是报错，是「你没权限」）
     * UA 必须是**客户端 UA**，用浏览器 UA 会被限流成 ret:999。
     */
    const val TRACK_BASE_INFO = "https://mobile.ximalaya.com/mobile/v1/track/baseInfo"

    /** 客户端 UA —— 用浏览器 UA 打这个接口会 ret:999 */
    const val CLIENT_UA = "ting_9.2.62(Galaxy,Android15)"

    fun trackBaseInfo(trackId: Long, nowMs: Long): String =
        TRACK_BASE_INFO + "/" + nowMs + "?device=android&trackId=" + trackId

    /**
     * 网页端播放接口（多档音质的**唯一**候选来源）。
     *
     * 【真机证据 2026-12-01】1080p 那版日志：`quality levels=0`，probe 全失败。
     * 匿名/无签名请求一律 404 —— 这个端点被 dws 风控接管，要浏览器侧的 xm-sign。
     *
     * 【现在怎么打】用 [com.local.audiobook.data.ximalaya.engine.XmSignEngine] 签：
     *   · path = /revision/play/v1/audio
     *   · params = id / ptype（**参与签名的只有这两个**，xm-sign 自己不算）
     *   · token = Cookie 里的 `1&_token`（未登录时为空串，那种签出来也没用）
     * 签名同时放进 **query 参数**（官方网页就这么调）和 **请求头**（两路都给，成本为零）。
     *
     * 仍然失败（404/风控/字段不认识）→ 回落 baseInfo 的 64k，绝不让播放失败。
     */
    const val PLAY_V1_AUDIO = "https://www.ximalaya.com/revision/play/v1/audio"

    /** 签名路径常量（与 XmSignEngine 的 path 入参必须逐字一致，差一个字符签名就废） */
    const val PLAY_V1_AUDIO_PATH = "/revision/play/v1/audio"

    /**
     * @param xmSign 已签好的 xm-sign 值；null/空 = 不带签名（匿名也能试一次，失败就走回落）
     */
    fun playV1Audio(trackId: Long, xmSign: String? = null): String {
        val base = PLAY_V1_AUDIO + "?id=" + trackId + "&ptype=1"
        // 签名值形如 1700000000000~d41d8cd98f00b204~e8b7be43aec6a6a4，
        // 只含数字、~ 和十六进制，属于 URL 安全字符，**不再二次编码**（编码反而不对）。
        return if (xmSign.isNullOrBlank()) base else base + "&xm-sign=" + xmSign
    }

    // ---------- 新版播放页接口（mobile-playpage，2026-12-02） ----------
    //
    // 旧 revision/play/v1/audio 一直 404；改走这条：只要 xm-sign（AES 那套）+ Cookie。

    const val PLAY_PAGE_BASE = "https://www.ximalaya.com/mobile-playpage/track/v3/baseInfo"

    /** 播放入口 UA（参考实现写死的那条，必须是客户端 UA） */
    const val PLAY_PAGE_UA = "ting_6.7.9(GM1900,Android29)"

    fun playPage(trackId: Long, nowMs: Long, level: Int = 2, device: String = "www2"): String =
        PLAY_PAGE_BASE + "/" + nowMs + "?device=" + device +
            "&trackQualityLevel=" + level + "&trackId=" + trackId

    /**
     * playpage 请求头：客户端 UA + 页面 Referer + xm-sign(+Cookie)。
     * 注意 UA 与 revision 系列那条路的桌面 UA **不能混用**：这条要客户端 UA，那条要桌面 UA。
     */
    fun playPageHeaders(trackId: Long, cookie: String?, xmSign: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        out["User-Agent"] = PLAY_PAGE_UA
        out["Referer"] = "https://www.ximalaya.com/sound/" + trackId
        out["Accept"] = "application/json, text/plain"
        out["xm-sign"] = xmSign
        if (!cookie.isNullOrBlank()) out["Cookie"] = cookie
        return out
    }

    // ---------- 下载档位清单（2026-12-03） ----------
    //
    // 实测（本机）：GET mobile/download/track/quality/list/ts-<ms>?trackId=<id>
    //   → data[{qualityLevel, qualityName, fileSize, hasAuthorized, desc}]
    // trackId=2015326 → 0 标准 853,043B / 1 高清 1,681,400B；
    // trackId=666248221（VIP）→ 多一档 2 超高 10,844,770B（hasAuthorized=false）。
    // 只读接口，只要客户端 UA，不需要 Cookie。

    const val DOWNLOAD_QUALITY_LIST = "https://mobile.ximalaya.com/mobile/download/track/quality/list"

    fun downloadQualityList(trackId: Long, nowMs: Long): String =
        DOWNLOAD_QUALITY_LIST + "/ts-" + nowMs + "?trackId=" + trackId

    /** 带登录 Cookie 与签名的完整请求头 */
    fun playV1Headers(cookie: String? = null, xmSign: String? = null): Map<String, String> {
        val base = playV1Headers()
        val out = LinkedHashMap(base)
        if (!cookie.isNullOrBlank()) out["Cookie"] = cookie
        if (!xmSign.isNullOrBlank()) out["xm-sign"] = xmSign
        return out
    }

    /**
     * 打 revision 系列网页接口的请求头。
     * UA 必须是桌面浏览器：客户端 UA 打网页接口会 ret:999（限流），
     * 而桌面 UA 打 baseInfo 反过来也会被限流 —— 两边不能混用，这是实测结论。
     */
    fun playV1Headers(): Map<String, String> = mapOf(
        "User-Agent" to DESKTOP_UA,
        "Referer" to "https://www.ximalaya.com/",
        // 注意：这里**不能**写浏览器的通配 Accept（含星号斜杠）—— 那串字符会提前闭合上面的 KDoc 注释，
        // 编译器报的是一堆「Expecting member declaration」，查起来能花半小时。要加通配请用字符串拼接。
        "Accept" to "application/json, text/plain",
    )

    fun clientHeaders(): Map<String, String> = mapOf(
        "User-Agent" to CLIENT_UA,
        "Accept" to "application/json",
    )

    fun tracksMobile2(albumId: Long, page: Int, size: Int = 10): String =
        TRACKS_MOBILE2 + "?albumId=" + albumId + "&pageId=" + page + "&pageSize=" + size + "&device=android"

    fun category(categoryId: Long, page: Int, size: Int = 20): String =
        CATEGORY + "?categoryId=" + categoryId + "&pageNum=" + page + "&pageSize=" + size + "&sort=1"

    /** 请求头：桌面端点用 */
    fun desktopHeaders(): Map<String, String> = mapOf(
        "User-Agent" to DESKTOP_UA,
        "Referer" to "https://www.ximalaya.com/",
        "Accept" to "application/json",
    )

    /**
     * 请求头：音频 CDN 只发 UA。
     * 不带 Referer 是「够用、变量最少」，不是因为带了会挂。
     * 实测（2026-11-25 复测修正）：带不带 Referer 都是 206；缺 UA 才 403。
     */
    fun audioHeaders(): Map<String, String> = mapOf(
        "User-Agent" to AUDIO_UA,
    )

    /** 判断是否音频 CDN 域名 */
    fun isAudioCdn(url: String): Boolean {
        val h = AudioUrlHeaders.hostOf(url) ?: return false
        return h == "xmcdn.com" || h.endsWith(".xmcdn.com") ||
            h == "xmcdn.cn" || h.endsWith(".xmcdn.cn")
    }

    // ---------- 发现 / 分类（2026-11-29 追加：喜马拉雅官方匿名接口，调研见 docs/research/ximalaya-discover-endpoints.md） ----------
    // 请求头一律 desktopHeaders()；全部匿名可用、不带 Cookie。

    /** 分类树：18 个顶层分类，只有一层（parentId 全 0） */
    fun discoverCategories(): String =
        "https://www.ximalaya.com/revision/category/v2/allCategory"

    /**
     * 分类下的专辑（v2）。pageNum 上限 50（超出被服务端钳到 50）、pageSize 上限 100；
     * sort：1 热门（综合）/ 2 最新 / 3 播放最多（4、5 与 1 等价）。
     * 上面旧的 category() 走 queryCategoryPageAlbums，字段名不同，留给老调用方。
     */
    fun categoryV2Albums(categoryId: Long, page: Int, pageSize: Int, sort: Int): String =
        "https://www.ximalaya.com/revision/category/v2/albums?categoryId=" + categoryId +
            "&pageNum=" + page + "&pageSize=" + pageSize + "&sort=" + sort

    // ---------- T1：v2 分类 / 榜单 / 筛选字典 / 搜索 / 单本补全（2026-12-07 按封口规格） ----------
    // device + version 是 v2 与榜单接口的**必需参数**，缺任一 → HTTP 400；version 传空串会返回
    // totalCount=1000 的兜底列表，所以这里写死常量、不接受调用方覆盖。

    const val V2_DEVICE = "android"
    const val V2_VERSION = "9.5.31.3"

    /** 分类筛选列表（AND 关系；metadatas 为空则不传 = 全部） */
    fun v2CategoryAlbums(
        categoryId: Long,
        calcDimension: String,
        pageId: Int,
        pageSize: Int,
        metadatas: List<String>,
    ): String {
        val base = "https://mobile.ximalaya.com/mobile/discovery/v2/category/metadata/albums" +
            "?categoryId=" + categoryId +
            "&calcDimension=" + calcDimension +
            "&pageId=" + pageId +
            "&pageSize=" + pageSize +
            "&device=" + V2_DEVICE +
            "&version=" + V2_VERSION
        // 重复参数（每组一个值）：metadatas=132:2560&metadatas=11050:4363；AND 关系
        return if (metadatas.isEmpty()) base else base + metadatas.joinToString("") { "&metadatas=" + it }
    }

    /** 榜单目录（第一步）：返回 data.rankingLists[] */
    fun rankGroupCategories(categoryId: Long): String =
        "https://mobile.ximalaya.com/mobile/discovery/v1/rankGroup/categories" +
            "?msg_type=366&category_id=" + categoryId + "&source=3&scene_id=5"

    /** 榜单专辑（第二步）：字段与 v2 分类一致，可复用同一解析器 */
    fun rankAlbums(rankingListId: Long, pageId: Int, pageSize: Int): String =
        "https://mobile.ximalaya.com/mobile/discovery/v3/rankingList/album" +
            "?device=" + V2_DEVICE + "&version=" + V2_VERSION +
            "&rankingListId=" + rankingListId + "&target=main" +
            "&pageId=" + pageId + "&pageSize=" + pageSize

    /** 筛选字典（按 categoryId 动态取，18 个分类各不相同） */
    fun filterDictionary(categoryId: Long): String =
        "https://mobile.ximalaya.com/discovery-category/channel/metadatas?categoryId=" + categoryId

    /** 分类页搜索（POST JSON body，见 XimalayaSearchSource） */
    const val SEARCH_V1 = "https://mobile.ximalaya.com/mobile-category/v1/search"

    /**
     * 分类页 Banner（cardId=138）。**device + version 必须带**，缺则封面全空 ——
     * 与 v2 分类同一个坑，常量写死。
     */
    fun categoryPageData(categoryId: Long): String =
        "https://m.ximalaya.com/mobile-category/v1/category/page/queryCategoryPageData" +
            "?categoryId=" + categoryId + "&pageId=1&preview=0" +
            "&device=" + V2_DEVICE + "&version=" + V2_VERSION

    // ---------- B1：主播主页（2026-12-08 实测通，必须网页版 UA + Referer） ----------
    // 注：albumSimple(albumId) 已在上方存在（ALBUM_SIMPLE + ?albumId=），这里不再重复定义

    fun userBasic(uid: Long): String =
        "https://www.ximalaya.com/revision/user/basic?uid=" + uid

    /** 声音列表：data.trackDetailInfos[]；page 从 1 开始 */
    fun anchorTracks(anchorId: Long, page: Int, pageSize: Int): String =
        "https://www.ximalaya.com/m-revision/common/anchor/queryAnchorTracksByPage" +
            "?anchorId=" + anchorId + "&page=" + page + "&pageSize=" + pageSize + "&asc=false"

    /** 专辑列表：data.albumBriefDetailInfos[]；**asc=false&orderBy=0 必带，否则 400** */
    fun anchorAlbums(anchorId: Long, page: Int, pageSize: Int): String =
        "https://www.ximalaya.com/m-revision/common/anchor/queryAnchorAlbumsByPage" +
            "?anchorId=" + anchorId + "&page=" + page + "&pageSize=" + pageSize + "&asc=false&orderBy=0"

    // ---------- A1：评论（2026-12-08 实测通） ----------
    // 专辑评价：order 是**必填**（漏了 400 MissingServletRequestParameterException）。
    // 单集评论：路径里的 ts 是毫秒时间戳。
    /** 【B5】评论入口是否可用：ret=0 可用；ret=50 = 需要登录（实测匿名就是这个） */
    fun albumCommentEntrance(albumId: Long, nowMs: Long): String =
        "https://mobile.ximalaya.com/album-comment-mobile/album/comment/entrance/available/" + nowMs +
            "?albumId=" + albumId

    fun albumComments(albumId: Long, order: Int, page: Int, pageSize: Int, nowMs: Long): String =
        "https://mobile.ximalaya.com/album-comment-mobile/album/comment/list/query/" + nowMs +
            "?albumId=" + albumId + "&order=" + order + "&page=" + page + "&pageSize=" + pageSize

    fun trackComments(trackId: Long, page: Int, pageSize: Int, nowMs: Long): String =
        "https://mobile.ximalaya.com/comment-mobile/v1/track/comment/" + nowMs +
            "?trackId=" + trackId + "&page=" + page + "&pageSize=" + pageSize

    /** 单本补全（匿名可用；device/version 是 no-op） */
    fun albumInfo(albumId: Long): String =
        "https://mobile.ximalaya.com/mobile/v1/album/info?albumId=" + albumId

    /**
     * 官方榜（rank v3）。一次返回 6 个榜 × 各前 10 条（精选 / 人气 / 热播 / 飙升 / 畅销书 / 每月上新）。
     * rankId / rankType 实测被忽略（传 1 或 2 结果相同）；网页版 rank v4 要 xm-sign，匿名不可用。
     */
    fun rankElementV3(): String =
        "https://www.ximalaya.com/revision/rank/v3/element?rankId=48&rankType=2"

    /** 官方首页推荐（explore v2）：5 张卡 × 21–31 张专辑 + 每卡 6 个热搜词；网页不传任何参数 */
    fun exploreRecommend(): String =
        "https://www.ximalaya.com/revision/explore/v2/getRecommend"

    /** 热搜词：data.hots[]，默认要 10 个 */
    fun hotWords(size: Int = 10): String =
        "https://www.ximalaya.com/revision/search/hotWord?size=" + size

    /**
     * 主播的其他作品（A4）。ts-{millis} 是路径的一部分，不是查询参数。
     * 响应：data.anchorOtherAlbums.albums.list[]
     */
    fun anchorOtherAlbums(albumId: Long, ts: Long): String =
        "https://mobile.ximalaya.com/album-mobile/album/similar/querySimilarAlbumList/ts-" + ts +
            "?albumId=" + albumId
}
