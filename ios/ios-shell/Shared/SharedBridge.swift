import Foundation
import shared

/// 壳 ↔ 共享核心唯一对接层（契约 v1.1：framework 产物名 shared）。
/// 白名单：本文件是壳内唯一允许 import shared 的文件，只消费结果模型
/// Book / BookDetail / Episode / SearchResult / ExtractedAudio / SourceErrors；
/// 引擎网络栈与解析器类型一律不得出现在壳内任何 Swift 文件
/// （C1 机械检查线：check-whitelist.sh 本机跑，CI 同口径）。
///
/// v1.1 对齐（docs/契约v1.1字段增量对照表.md · commit f3e75b4）：
/// - Book 增量：albumId/trackCount/playCount/isFinished(Boolean?→NSNumber?)
/// - Episode 增量：trackId/index(Int→Int32)/durationMs(毫秒)/coverUrl
/// - SearchResult 增量：source/page/hint(String?→Optional)
/// - ExtractedAudio 增量：expiresInSeconds(时效秒，UI 可显示)
/// - SourceErrors.Network.cause → reason（唯一破坏性改名，已按 reason 消费）
/// 桥接纪律（对照表 §二）：sealed 错误族 = 基类+子类，匹配用 is/as? 链（不用 enum
/// case 语法）；List<T> 桥接 NSArray，消费前防御转 [T]；data class init 全参无默认值；
/// Long→Int64 / Int→Int32；String?/Boolean? 一律判空，禁 ! 强解。
/// 命名对拍：framework 首产物头文件为准（nm -gU / 类名回填），Mac 窗口第 2 步执行。
enum SharedBridge {

    // MARK: - 书架卡片（v1.1 全字段消费；bookUrl 形态 = /album/{albumId}）
    struct BookCard: Codable {
        let bookUrl: String
        let title: String
        let author: String
        let coverUrl: String
        let albumId: Int64          // 数值专辑 ID，直拼 URL 免正则
        let trackCount: Int64       // 总集数（书架角标）
        let playCount: Int64        // 播放量（「2887万播放」）
        let isFinished: Bool?       // nil = 上游未给，UI 不渲染
        var intro: String = ""      // 专辑简介（详情页展示）
        /// 【P0 v1.4.7】这条搜索结果来自哪个源。
        ///
        /// 之前没有这个字段 —— 搜索结果从三路（引擎/网页/免登录）合并而来，来源当场丢失，
        /// 于是 ShelfView 只能猜「登录了就是 ximalaya」。结果：任何非喜马拉雅的书
        /// （模板站、懒人、酷我、网易云、B站…）都会用喜马拉雅的解析器去拿详情和播放地址，
        /// 必然失败。表现就是「推荐的书能播，自己搜的书播不了」——
        /// 推荐页自带 sourceId，搜索页把它猜成 ximalaya 了。
        /// 旧缓存里没有这个键，必须 decodeIfPresent 兜底成空串。
        var sourceId: String = ""

        /// 上游给的**相关度序号**，用来在多路结果合并后保住原来的搜索排序。
        /// 99 = 没有 rank（网页抓取/兜底），排在有 rank 的后面。
        var rank: Int32 = 99

        /// 三款 App 都有的扩展字段；旧缓存/旧源没有时为空串，不影响解码。
        var narrator: String = ""
        var categories: String = ""
        var latestChapter: String = ""
        var paymentType: String = ""

        // ---- T1（分类 v2 / 榜单）扩展字段：**非可选 + 默认值**，T2/T3 直接读，不用拆 Optional ----
        /// 主播昵称（v2 的 nickname）
        var nickname: String = ""
        /// 总集数（v2 的 tracks；与 trackCount 同值，命名对齐接口）
        var tracks: Int = 0
        /// 2=完结 / 1=连载 / 0=未知（v2 的 serialState）
        var serialState: Int = 0
        /// 1=VIP免费 / 0=非VIP
        var vipFreeType: Int = 0
        /// 1=按集付费 / 2=整本付费 / 0=免费
        var priceTypeEnum: Int = 0
        /// 0–10 评分；0 = 无评分（接口缺失时不显示）
        var score: Double = 0
        /// 2=VIP / 4=付费 / 0=无角标。**引擎已把 albumSubscript 的 JSON 串解析成 Int**，UI 直接用
        var albumSubscriptValue: Int = 0
        /// 角标图片（albumSubscript.url，fdfs/xmcdn）；空 = 无角标图
        var albumSubscriptURL: String = ""

        /// 手写解码：intro 是后加的字段，旧缓存里没有，必须 decodeIfPresent
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bookUrl = try c.decode(String.self, forKey: .bookUrl)
            title = try c.decode(String.self, forKey: .title)
            author = try c.decode(String.self, forKey: .author)
            coverUrl = try c.decode(String.self, forKey: .coverUrl)
            albumId = try c.decode(Int64.self, forKey: .albumId)
            trackCount = try c.decode(Int64.self, forKey: .trackCount)
            playCount = try c.decode(Int64.self, forKey: .playCount)
            isFinished = try c.decodeIfPresent(Bool.self, forKey: .isFinished)
            intro = try c.decodeIfPresent(String.self, forKey: .intro) ?? ""
            sourceId = try c.decodeIfPresent(String.self, forKey: .sourceId) ?? ""
            rank = try c.decodeIfPresent(Int32.self, forKey: .rank) ?? 99
            narrator = try c.decodeIfPresent(String.self, forKey: .narrator) ?? ""
            categories = try c.decodeIfPresent(String.self, forKey: .categories) ?? ""
            latestChapter = try c.decodeIfPresent(String.self, forKey: .latestChapter) ?? ""
            paymentType = try c.decodeIfPresent(String.self, forKey: .paymentType) ?? ""
            // T1 扩展字段：旧缓存没有这些键，全部 decodeIfPresent 兜底
            nickname = try c.decodeIfPresent(String.self, forKey: .nickname) ?? ""
            tracks = try c.decodeIfPresent(Int.self, forKey: .tracks) ?? 0
            serialState = try c.decodeIfPresent(Int.self, forKey: .serialState) ?? 0
            vipFreeType = try c.decodeIfPresent(Int.self, forKey: .vipFreeType) ?? 0
            priceTypeEnum = try c.decodeIfPresent(Int.self, forKey: .priceTypeEnum) ?? 0
            score = try c.decodeIfPresent(Double.self, forKey: .score) ?? 0
            albumSubscriptValue = try c.decodeIfPresent(Int.self, forKey: .albumSubscriptValue) ?? 0
            albumSubscriptURL = try c.decodeIfPresent(String.self, forKey: .albumSubscriptURL) ?? ""
        }

        init(bookUrl: String, title: String, author: String, coverUrl: String,
             albumId: Int64, trackCount: Int64, playCount: Int64, isFinished: Bool?,
             intro: String = "", sourceId: String = "", rank: Int32 = 99,
             narrator: String = "", categories: String = "", latestChapter: String = "", paymentType: String = "",
             nickname: String = "", tracks: Int = 0, serialState: Int = 0, vipFreeType: Int = 0,
             priceTypeEnum: Int = 0, score: Double = 0, albumSubscriptValue: Int = 0,
             albumSubscriptURL: String = "") {
            self.bookUrl = bookUrl; self.title = title; self.author = author
            self.coverUrl = coverUrl; self.albumId = albumId
            self.trackCount = trackCount; self.playCount = playCount
            self.isFinished = isFinished; self.intro = intro; self.sourceId = sourceId
            self.rank = rank
            self.narrator = narrator; self.categories = categories
            self.latestChapter = latestChapter; self.paymentType = paymentType
            self.nickname = nickname; self.tracks = tracks; self.serialState = serialState
            self.vipFreeType = vipFreeType; self.priceTypeEnum = priceTypeEnum; self.score = score
            self.albumSubscriptValue = albumSubscriptValue; self.albumSubscriptURL = albumSubscriptURL
        }
    }

    static func card(from b: Book) -> BookCard {
        BookCard(
            bookUrl: b.bookUrl,
            title: b.title,
            author: b.author,
            coverUrl: b.coverUrl,
            albumId: b.albumId,
            trackCount: b.trackCount,
            playCount: b.playCount,
            isFinished: (b.isFinished as NSNumber?)?.boolValue,
            intro: b.intro,
            // K/N 导出的 Book 自带 sourceId（Kotlin 侧每条结果都填了来源）。
            // 这里是唯一读它的地方，其它调用方走 card(from:defaultSource:) 补默认值。
            sourceId: b.sourceId,
            narrator: b.narrator,
            categories: b.categories,
            latestChapter: b.latestChapter,
            paymentType: b.paymentType
        )
    }

    /// card(from:) 的带源版本：Known 来源优先用 Book 自带的，Book 没带就用参数。
    static func cards(from result: SearchResult?, defaultSource: String) -> [BookCard] {
        guard let result = result else { return [] }
        // 保序：给每条打上它在本次搜索里的名次。
        // 三路并发谁先回来不定，但**每一路内部**的顺序是上游算好的相关度，不能丢。
        return books(from: result).enumerated().map { idx, b in
            var c = card(from: b, defaultSource: defaultSource)
            if c.rank == 99 { c.rank = Int32(idx) }
            return c
        }
    }

    static func card(from b: Book, defaultSource: String) -> BookCard {
        var c = card(from: b)
        if c.sourceId.isEmpty { c.sourceId = defaultSource }
        return c
    }

    // MARK: - 搜索结果消费（防御转换 + 降级 hint 直显，不自己拼文案）
    /// SearchResult → [BookCard]，Views 层不碰 KMP 的 Book 类型
    static func cards(from result: SearchResult?) -> [BookCard] {
        guard let result = result else { return [] }
        return books(from: result).map(card(from:))
    }

    static func books(from result: SearchResult) -> [Book] {
        (result.books as? [Book]) ?? []      // NSArray → [Book] 防御转换
    }
    /// 降级语义：books 空 + source=none + hint 非空 → UI 原样展示 hint
    static func degradedHint(from result: SearchResult) -> String? {
        result.hint
    }

    // MARK: - 集行（Episode v1.1 全字段）
    struct EpisodeRow {
        let title: String
        let trackId: Int64           // extract 的输入（三形态之一：裸 trackId 直通）
        let index: Int32             // 全书序号 1 起，跨页连续
        let durationMs: Int64        // 毫秒；UI 显示需 /1000
        let coverUrl: String
        let url: String              // 音频直链；**空串 = 本集没有直链**（VIP/付费/已下架）
        /// 本集能不能直接播。false 时 hint 一定非空。
        ///
        /// 2026-11-25：这是「搜出来的书播不了」的正面解。
        /// 喜马 VIP 轨在 mobwsa 里 playUrl64=""、isPaid=true，旧引擎拿 /sound/{id} 网页顶上，
        /// 播放器出口闸拦下后只报「只给了网页地址」，用户看不出是要钱。
        /// 现在引擎直接告诉我们「这集不能播 + 为什么」，UI 和播放器都不用瞎猜。
        let playable: Bool
        let hint: String
        /// 飞鸟 ZhuanJiVo 的 pageNo/orderNo（0=未知）；不影响现有播放逻辑
        let pageNo: Int
        let orderNo: Int
        /// 多码率选项（KMP 侧 URL|码率 逗号分隔；空=未提供）
        let bitrateOptions: String
        /// 真实可播档位（`label|url` 换行，按码率降序；空=源没提供）
        let qualityOptions: String

        init(title: String, trackId: Int64, index: Int32, durationMs: Int64,
             coverUrl: String, url: String, playable: Bool = true, hint: String = "",
             pageNo: Int = 0, orderNo: Int = 0, bitrateOptions: String = "",
             qualityOptions: String = "") {
            self.title = title
            self.trackId = trackId
            self.index = index
            self.durationMs = durationMs
            self.coverUrl = coverUrl
            self.url = url
            self.playable = playable
            self.hint = hint
            self.pageNo = pageNo
            self.orderNo = orderNo
            self.bitrateOptions = bitrateOptions
            self.qualityOptions = qualityOptions
        }
    }
    /// 壳内自造一行（最近播放/队列续播用）：不经过 KMP，纯 Swift 值类型
    static func episodeRow(title: String, trackId: Int64, index: Int32,
                           durationMs: Int64, coverUrl: String, url: String,
                           playable: Bool = true, hint: String = "") -> EpisodeRow {
        EpisodeRow(title: title, trackId: trackId, index: index,
                   durationMs: durationMs, coverUrl: coverUrl, url: url,
                   playable: playable, hint: hint)
    }

    static func row(from e: Episode) -> EpisodeRow {
        EpisodeRow(
            title: e.title,
            trackId: e.trackId,
            index: e.index,
            durationMs: e.durationMs,
            coverUrl: e.coverUrl,
            url: e.url,
            playable: e.playable,
            hint: e.hint,
            pageNo: Int(e.pageNo),
            orderNo: Int(e.orderNo),
            bitrateOptions: e.bitrateOptions,
            qualityOptions: e.qualityOptions
        )
    }

    /// 补齐集地址（修复「解析失败：不是直链」）。
    /// 线上看到的两种数据形态：
    ///   ① 免登录专辑接口不给 playUrl64 → 集 url 变成网页地址 https://www.ximalaya.com/sound/{id}
    ///   ② 有些集 trackId=0，只剩网页地址
    /// 这两种都拿去给 extract() 就会被判「不是直链」。这里拿 trackId 反向补真直链：
    /// 先用免登录源的 track 接口换一次 playUrl，换不到再让 Player 走 WebView 嗅探。

    /// 视作「需要重新解析」的地址：网页详情页，不是媒体文件。
    ///
    /// 【2026-11-27 P0 真机复现】原来的实现是「只要是 ximalaya.com 就判网页」，
    /// 于是客户端通道返回的 `http://mobile.ximalaya.com/mobile/redirect/free/play/{id}/1`
    /// 被判成网页，Player 的第二道闸直接拒播，报「源站只给了网页地址」——
    /// 而那个地址 302 之后就是 audiopay CDN 的 .m4a，是真正的音频。
    ///
    /// 现在改成**正向判定页面路径**（/sound/ /album/ /track/ /show/），而不是「是这个域就算页面」。
    /// 另外把中转型路径（/redirect /play/ /stream/ /get-source/）显式放行。
    static func looksLikeWebPage(_ url: String) -> Bool {
        guard url.hasPrefix("http") else { return false }
        let l = url.lowercased()
        // 中转型直链：无扩展名但 302 到音频，必须先放行（否则蜻蜓/酷我/喜马 redirect 全挂）
        let relayMarks = ["/redirect", "/play/", "/stream/", "/get-source/", "/meting/",
                          "/audiostream/", "/program/get-source/"]
        if relayMarks.contains(where: { l.contains($0) }) { return false }
        // 音频扩展名：直接判音频
        let media = [".mp3", ".m4a", ".m4s", ".m4b", ".aac", ".flac", ".wav", ".ogg", ".opus"]
        if media.contains(where: { l.contains($0) }) { return false }
        // 只有这些**页面路径**才是网页
        let pagePaths = ["/sound/", "/album/", "/track/", "/show/", "/xiangqing/", "/zhubo/"]
        if pagePaths.contains(where: { l.contains($0) }) { return true }
        // 其余 http 地址一律不当网页：宁可让 AVPlayer 去试，也别把真音频拦掉。
        // （真错了会得到 -12847，那时再针对性加规则，而不是提前一刀切。）
        return false
    }
    /// 曲目列表转换（供壳内视图调用，避免视图层直接 import shared）
    /// 引擎返回的播放地址对象（视图/播放器不 import shared，用这个别名引用）
    typealias Audio = ExtractedAudio

    /// 视图层不许 import shared（白名单纪律），这里给个可引用的别名。
    /// 目前只有「目录流式加载」需要在视图里声明这个中间态变量。
    typealias Detail = BookDetail

    static func rows(from detail: BookDetail) -> [EpisodeRow] {
        (detail.episodes as? [Episode])?.map(row(from:)) ?? []
    }

    // MARK: - 真机对接（framework 门面 com.local.audiobook.core.TingshuApp）
    /// 引擎 CookieProvider 的 iOS 实现。
    /// 未登录时 cookie() 返回 nil，引擎走匿名预检、不白发请求。
    /// 放在本文件是因为壳侧只有这里允许 import shared（CookieProvider 协议来自 framework）。
    final class XimalayaCookieProvider: NSObject, CookieProvider {
        private var cached: String?
        private let lock = NSLock()

        func cookie(completionHandler: @escaping (String?, (any Error)?) -> Void) {
            lock.lock()
            if let c = cached { lock.unlock(); completionHandler(c, nil); return }
            lock.unlock()

            let flat = CookieStore.flatMap()
            guard CookieStore.isLoggedIn(flat) else {
                completionHandler(nil, nil)   // 未登录：匿名预检
                return
            }
            let header = flat.sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: "; ")
            lock.lock(); cached = header; lock.unlock()
            completionHandler(header, nil)
        }

        func refresh(completionHandler: @escaping ((any Error)?) -> Void) {
            lock.lock(); cached = nil; lock.unlock()
            completionHandler(nil)
        }

        /// 登录完成 / 登出后调用，使下次请求重读 Cookie 存储
        func invalidate() { lock.lock(); cached = nil; lock.unlock() }
    }

    static let cookieProvider = XimalayaCookieProvider()

    /// 全局唯一引擎实例。App 生命周期内复用，限速状态与搜索预算随之保留。
    /// K/N 不保留 Kotlin 默认参数，构造器全参必填。
    static let app: TingshuApp = TingshuApp(cookieProvider: cookieProvider)

    /// 桥接回调的一次性门闩。
    /// K/N suspend 正常只回调一次；但超时/取消/引擎异常叠加时，任何重复 resume
    /// 都会让 CheckedContinuation 直接 trap（进程崩溃）。这里锁死，只兑现第一次。
    private final class ResumeGate: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }

    /// K/N 不生成 Swift async 重载，suspend 函数只暴露 completionHandler 形式。
    /// 这里统一包成 async，让视图层能直接 await，同时不把 NSError 桥接细节散到各处。
    private static func bridge<T>(_ body: (@escaping (T?, Error?) -> Void) -> Void) async -> T? {
        await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let gate = ResumeGate()
            body { value, _ in
                guard gate.claim() else { return }
                cont.resume(returning: value)
            }
        }
    }

    /// 带错误透传的 bridge（Swift 席 P0-3）：
    /// 原来 error 被吞成 nil，UI 只能说「取不到播放地址」，
    /// 分不清「需要登录」还是「网络断了」还是「章节下架」。
    @discardableResult
    private static func bridgeWithError<T>(_ body: (@escaping (T?, Error?) -> Void) -> Void) async -> (value: T?, error: Error?) {
        await withCheckedContinuation { (cont: CheckedContinuation<(T?, Error?), Never>) in
            let gate = ResumeGate()
            body { value, error in
                guard gate.claim() else { return }
                cont.resume(returning: (value, error))
            }
        }
    }

    /// 取走引擎侧积攒的请求记录（一行一条，空串 = 这段没有引擎请求）。
    ///
    /// 【为什么需要】引擎跑在 Kotlin 侧，壳完全看不见它请求过什么。真机上「某个源突然播不了」
    /// 只能猜：是地址没解析出来（引擎侧），还是地址拿到了但 CDN 回 401/403/超时（Swift 侧
    /// ResourceLoader）？现在两边都落在同一个日志文件里，用户分享日志就能一次看全。
    ///
    /// 非 suspend：K/N 只把非 suspend 函数导成同步调用，这里直接转调，不套 completionHandler。
    /// 引擎那边是 256 条的环形缓冲，拉一次清空 —— 重复打开日志页不会拿到重复内容。
    static func drainNetLog() -> String {
        app.drainNetLog()
    }

    /// 当前是否为已登录态（读 HTTPCookieStorage，规则与 Kotlin 侧一致）
    static var loggedIn: Bool { CookieStore.isLoggedInNow }

    /// 登录完成/登出后调用：清引擎侧 cookie 缓存，使下次请求重新读取
    static func invalidateSession() {
        cookieProvider.invalidate()
        // 搜索/音质缓存都按登录态分桶；账号切换后旧桶不能继续命中。
        clearSearchCache()
        qualityCacheLock.lock(); qualityCache.removeAll(); qualityCacheLock.unlock()
        injectCookie()      // 登录态变了，重新灌给引擎
    }

    /// 搜索。引擎内部已限速(1/s)+预算(3次/30s)，失败降级返回空书单+hint，不抛。
    ///
    /// 2026-11-24：套 9s 硬超时。原来底层请求超时 32s 会把风控/慢站拖满 32 秒，
    /// 而搜索只要「有没有结果」，超时就当没有，让并发里另外两路接上。
    static func search(keywords: String, page: Int, cancel: CancelFlag? = nil) async -> SearchResult? {
        // 超时即取消：到点让引擎真正中止这次搜索，别继续占着搜索预算和限速锁。
        // cancel 是调用方的令牌（多源搜索换代时取消上一轮），传了就复用
        let flag = cancel ?? CancelFlag()
        let call = { await bridge { done in
            app.search(keywords: keywords, page: Int32(page), cancel: flag, completionHandler: { res, err in done(res, err) })
        } }
        return await withTimeout(seconds: searchTimeoutSeconds, cancel: flag, call)
    }

    /// 浏览器搜索：走 WKWebView 打开喜马拉雅搜索页，抓结构化结果。
    /// 引擎直连会撞风控（riskLevel=5）与 webtk 缺失，这条路绕开这两个门。
    /// 返回空数组表示页面里没找到结果。
    /// 失败时（含 P1-9 的 busy / 超时）把可读原因写进 lastWebSearchError，不再一律吞成「没结果」。
    private static let webErrLock = NSLock()
    private static var _lastWebSearchError: String?
    static var lastWebSearchError: String? {
        get { webErrLock.lock(); defer { webErrLock.unlock() }; return _lastWebSearchError }
        set { webErrLock.lock(); defer { webErrLock.unlock() }; _lastWebSearchError = newValue }
    }

    static func browserSearch(keyword: String, page: Int = 1,
                              timeout: Double = WebSearchBridge.webSoftSeconds) async -> [BookCard] {
        lastWebSearchError = nil
        do {
            let raw = try await WebSearchBridge.shared.search(keyword: keyword, page: page, timeout: timeout)
            var rank: Int32 = 0
            return raw.compactMap { dict -> BookCard? in
                guard let id = dict["albumId"] as? String, !id.isEmpty,
                      let title = dict["title"] as? String, !title.isEmpty else { return nil }
                let cover = (dict["cover"] as? String) ?? ""
                return BookCard(
                    bookUrl: "/album/\(id)",
                    title: title,
                    author: (dict["author"] as? String) ?? "",
                    coverUrl: cover.hasPrefix("//") ? "https:" + cover : cover,
                    albumId: Int64(id) ?? 0,
                    trackCount: Int64((dict["trackCount"] as? NSNumber)?.int64Value ?? 0),
                    playCount: Int64((dict["playCount"] as? NSNumber)?.int64Value ?? 0),
                    isFinished: dict["isFinished"] as? Bool,
                    // 网页搜索抓的是喜马拉雅页面 → 来源是登录通道
                    sourceId: "ximalaya",
                    rank: { defer { rank += 1 }; return rank }()
                )
            }
        } catch {
            // P1-9：busy / 超时 / 页面失败各自带明确文案，交给书架原样显示
            let desc = error.localizedDescription
            lastWebSearchError = desc.isEmpty ? String(describing: error) : desc
            return []
        }
    }

    // MARK: - 搜索（并发三路 + 早返回合并 + 缓存）

    /// 搜索总超时（秒）。引擎与网页两路都在这个时间内必须给出交代。
    /// 依据：喜马拉雅 front 接口本机实测 0.4~2.5s；WKWebView 冷启动打开搜索页 3~6s。
    /// 原来 32s(引擎请求) + 20s(WKWebView) 串行 = 最坏 52s，再加 open 兜底 32s ≈ 84s，
    /// 对应用户报的「一分多钟」。
    static let searchTimeoutSeconds: Double = 9

    /// 网页那路的软上限：到点就用已经抓到的部分（可能是 0 条），不阻塞合并
    static let webSoftTimeoutSeconds: Double = 6.5

    /// 内存缓存 TTL 与磁盘缓存 schema（结构变了就 +1，旧缓存自动失效）
    private static let searchCacheTTL: TimeInterval = 5 * 60
    // v1.4.7：BookCard 新增 sourceId。旧缓存里的搜索结果没有来源，
    // 反序列化后是空串 → sourceOf 回退成「猜 ximalaya」→ 非喜马拉雅的书又播不了。
    // 所以把 schema 升到 2，旧搜索结果直接失效重搜。
    private static let searchCacheSchema = 3
    private static let searchCacheNamespace = "search"

    private struct CachedSearch: Codable {
        var cards: [BookCard]
        var savedAt: Date
    }

    /// 并发三路共用的累加器。TaskGroup 的 addTask 闭包是 @Sendable，
    /// 结果只能往一个带锁的盒子里塞（不能用 var 捕获 —— Swift 6 语言模式会直接报错）。
    private final class SearchBox: @unchecked Sendable {
        private let lock = NSLock()
        private var _cards: [BookCard] = []
        private var _reason: String?
        /// 键 -> 在 _cards 里的下标（合并需要定位，不能只存 seen 集合）
        private var _indexByKey: [String: Int] = [:]

        var cards: [BookCard] {
            lock.lock(); defer { lock.unlock() }
            // 按各源自带的相关度 rank 排序（同一路内保持原顺序）。
            // 没有 rank 的（网页搜索抓来的）排在后面，但它们之间仍保持抓取顺序。
            return _cards.enumerated().sorted { lhs, rhs in
                let lr = lhs.element.rank, rr = rhs.element.rank
                if lr != rr { return lr < rr }
                return lhs.offset < rhs.offset
            }.map { $0.element }
        }

        var reason: String? {
            lock.lock(); defer { lock.unlock() }; return _reason
        }

        /// 去重 + **合并**（不是丢弃）。
        ///
        /// 2026-11-25：以前键是 sourceId:albumId，而 engine 路给的是 "ximalaya"、
        /// open 路给的是 "ximalaya-open" —— 同一本喜马书出两行，用户看到重复结果。
        /// 现在把两个喜马源归一成 "ximalaya" 作为身份，然后按「登录态适用性」择优保留：
        /// 登录了留登录通道的卡（能取会员集），未登录留免登录的卡（否则点进去要登录）。
        /// 并发三路到达顺序不定，所以不能「先到先赢」。
        /// 每路结果的插入序号。并发三路谁先回来不确定，但界面上的顺序不能因此乱跳。
        /// 2026-11-25：用户搜「在暴雪时分」，官方那条（1510 万播放、VIP 剧场）排在第 8 位
        /// —— 因为它是 open 路第 8 条，而这次 engine 路先回来把前 7 个位置占了。
        /// 换成 engine 先超时，那本书就会跑到最前面。顺序不稳定 = 用户找不到。
        private var lastRank: Int32 = .max

        func add(_ items: [BookCard]) {
            lock.lock(); defer { lock.unlock() }
            let preferLogin = SharedBridge.loggedIn
            for c in items {
                let src = Self.identitySource(c.sourceId)
                let idPart = c.albumId > 0 ? String(c.albumId) : c.bookUrl
                let key = src + ":" + idPart
                if let idx = _indexByKey[key] {
                    if Self.richer(c, than: _cards[idx], preferLogin: preferLogin) {
                        _cards[idx] = c
                    }
                } else {
                    _indexByKey[key] = _cards.count
                    _cards.append(c)
                }
            }
        }

        /// 身份用源：两个喜马通道视为同一个源，其它源保持原样
        private static func identitySource(_ sourceId: String) -> String {
            switch sourceId {
            case "ximalaya", "ximalaya-open": return "ximalaya"
            case "": return "-"
            default: return sourceId
            }
        }

        /// 同一本书的两个候选，留哪个：先看登录态适用性，再看信息完整度
        private static func richer(_ candidate: BookCard, than existing: BookCard,
                                   preferLogin: Bool) -> Bool {
            let wanted = preferLogin ? "ximalaya" : "ximalaya-open"
            let candOK = candidate.sourceId == wanted
            let existOK = existing.sourceId == wanted
            if candOK != existOK { return candOK }
            func score(_ c: BookCard) -> Int {
                var n = 0
                if !c.author.isEmpty { n += 1 }
                if !c.coverUrl.isEmpty { n += 1 }
                if !c.intro.isEmpty { n += 1 }
                if c.trackCount > 0 { n += 1 }
                if c.playCount > 0 { n += 1 }
                return n
            }
            return score(candidate) > score(existing)
        }

        func note(_ why: String) {
            lock.lock(); defer { lock.unlock() }
            if _reason == nil { _reason = why }
        }
    }

    private static let cacheLock = NSLock()
    private static var memCache: [String: (cards: [BookCard], at: Date)] = [:]

    private static func cacheKey(_ keyword: String, _ page: Int) -> String {
        // 登录态必须进 key：登录/未登录拿到的通道不同（ximalaya vs ximalaya-open）。
        // 不隔离的话，退出登录后仍会命中登录通道的卡，点进去又提示要登录。
        let state = loggedIn ? "L" : "A"
        return keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            + "#p" + String(page) + "#" + state
    }

    private static func cachedSearch(_ key: String) -> [BookCard]? {
        cacheLock.lock()
        let hit = memCache[key]
        cacheLock.unlock()
        if let hit, Date().timeIntervalSince(hit.at) < searchCacheTTL, !hit.cards.isEmpty {
            return hit.cards
        }
        // 磁盘缓存：跨启动也能命中（内存 5 分钟、磁盘同样 5 分钟，schema=1）
        if let disk = DiskCache.read(CachedSearch.self, schema: searchCacheSchema,
                                     namespace: searchCacheNamespace, key: key, ttl: searchCacheTTL),
           !disk.isStale, !disk.value.cards.isEmpty {
            cacheLock.lock(); memCache[key] = (disk.value.cards, disk.value.savedAt); cacheLock.unlock()
            return disk.value.cards
        }
        return nil
    }

    private static func storeSearch(_ key: String, _ cards: [BookCard]) {
        guard !cards.isEmpty else { return }
        cacheLock.lock(); memCache[key] = (cards, Date()); cacheLock.unlock()
        DiskCache.write(CachedSearch(cards: cards, savedAt: Date()), schema: searchCacheSchema,
                        namespace: searchCacheNamespace, key: key)
    }

    /// 登录/登出时清空搜索缓存（内存 + 磁盘）。搜索缓存按登录态分桶，但账号切换（L→L）
    /// 时旧结果仍可能被读；登出/登录是低频事件，直接清掉最省心。
    private static func clearSearchCache() {
        cacheLock.lock()
        memCache.removeAll()
        cacheLock.unlock()
        DiskCache.clear(namespace: searchCacheNamespace)
    }

    /// 搜索（对外唯一入口，书架调这个）。
    ///
    /// 改造要点（2026-11-24，对应「搜索一分多钟」）：
    ///   ① 命中缓存直接返回（5 分钟内同关键词 + 跨启动磁盘缓存）
    ///   ② 未登录不再跑登录版引擎 / 网页两路（它们必失败，白耗 32s+20s），
    ///      直接走免登录 search.ximalaya.com/front —— 实测这条不受 riskLevel 5 影响
    ///   ③ 已登录时两条路（引擎直连 + WKWebView）真并发，谁先出结果谁先渲染，
    ///      另一路最多再等 searchTimeoutSeconds，到点用已到的部分合并
    ///   ④ 整体套 searchTimeoutSeconds 硬上限，任何一路卡死都不会拖住 UI
    /// 带阶段回调的版本：每路一有结果就回调一次，UI 可以先渲染再追加。
    /// （【搜索审计 #12】原来的 `searchBoth` 只是它的零回调包装，全仓 0 调用、注释却写着
    ///   「其它调用方用 searchBoth 即可」—— 死 API 会误导后续接入方，已删；唯一入口就是这里。）
    static func searchFast(keyword: String, page: Int = 1,
                           onPartial: (@Sendable ([BookCard]) -> Void)? = nil,
                           cancel: CancelFlag? = nil) async -> [BookCard] {
        lastWebSearchError = nil
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return [] }

        let key = cacheKey(kw, page)
        if let hit = cachedSearch(key) {
            CrashLog.search(kw, path: "cache", ms: 0, count: hit.count)
            return hit
        }

        let t0 = Date()
        let merged: [BookCard]
        if !loggedIn {
            // 未登录：登录版引擎与网页搜索都拿不到东西，跳过（这是原先最慢的一段）
            merged = await searchOpenOnly(keyword: kw, page: page, cancel: cancel)
        } else {
            merged = await searchConcurrent(keyword: kw, page: page, onPartial: onPartial, cancel: cancel)
        }
        CrashLog.search(kw, path: loggedIn ? "concurrent" : "open-only",
                        ms: Int(Date().timeIntervalSince(t0) * 1000), count: merged.count)
        if !merged.isEmpty { storeSearch(key, merged) }
        return merged
    }

    /// 已登录：引擎直连 + WKWebView + 免登录 front 三路并发，先到的先用
    private static func searchConcurrent(keyword: String, page: Int,
                                         onPartial: (@Sendable ([BookCard]) -> Void)? = nil,
                                          cancel: CancelFlag? = nil) async -> [BookCard] {
        let box = SearchBox()
        await withTaskGroup(of: (String, [BookCard], String?).self) { group in
            group.addTask {
                let t = Date()
                let res = await search(keywords: keyword, page: page, cancel: cancel)
                let cards = res.map { self.cards(from: $0, defaultSource: "ximalaya") } ?? []
                let why = res.flatMap { self.degradedHint(from: $0) }
                CrashLog.search(keyword, path: "engine",
                                ms: Int(Date().timeIntervalSince(t) * 1000), count: cards.count)
                return ("engine", cards, why)
            }
            group.addTask {
                let t = Date()
                let cards = await browserSearch(keyword: keyword, page: page, timeout: webSoftTimeoutSeconds)
                CrashLog.search(keyword, path: "web",
                                ms: Int(Date().timeIntervalSince(t) * 1000), count: cards.count)
                return ("web", cards, lastWebSearchError)
            }
            group.addTask {
                let t = Date()
                let cards = await searchOpenOnly(keyword: keyword, page: page, cancel: cancel)
                CrashLog.search(keyword, path: "open",
                                ms: Int(Date().timeIntervalSince(t) * 1000), count: cards.count)
                return ("open", cards, nil)
            }

            // 硬上限：到点不管还有几路没回，直接用已合并的结果。
            // 注意：不能在子 Task 里捕获 group（它是 inout 参数，逃逸闭包捕获会编译失败），
            // 所以改成「循环里自己数时间」，超时就 break，剩下交给 cancelAll。
            let startedAt = Date()
            for await (path, cards, why) in group {
                box.add(cards)
                if let why { box.note(path + "：" + why) }
                if !cards.isEmpty, let onPartial { onPartial(box.cards) }   // 早返回：先到的先渲染
                if Date().timeIntervalSince(startedAt) >= searchTimeoutSeconds { break }
            }
            group.cancelAll()
        }
        lastWebSearchError = box.cards.isEmpty ? box.reason : nil
        return box.cards
    }

    /// 未登录（或作为并发中的第三路）：只走免登录 front 接口，8~9s 内必有交代
    private static func searchOpenOnly(keyword: String, page: Int, cancel: CancelFlag? = nil) async -> [BookCard] {
        let res = await withTimeout(seconds: searchTimeoutSeconds) {
            await search(sourceId: "ximalaya-open", keywords: keyword, page: page, cancel: cancel)
        }
        guard let res else { return [] }
        let cards = cards(from: res, defaultSource: "ximalaya-open")
        if cards.isEmpty, let h = degradedHint(from: res) { lastWebSearchError = "免登录源：" + h }
        return cards
    }

    /// 超时结果盒：桥接调用放进后台任务照常跑完，这边按点轮询取结果。
    private final class TimeoutBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var value: T?

        func put(_ v: T?) {
            lock.lock()
            defer { lock.unlock() }
            if !done {
                done = true
                value = v
            }
        }

        func take() -> (Bool, T?) {
            lock.lock()
            defer { lock.unlock() }
            return (done, value)
        }
    }

    /// 给任意 async 调用套一个硬超时（超时返回 nil，不抛）。
    ///
    /// 【2026-11-29 复核修正】以前是 withTaskGroup + 一个睡眠任务：到点只是决定了「返回 nil」，
    /// 返回的**时间**却要等那个不响应取消的桥接子任务跑完（结构化并发在闭包返回前会等全部子任务）。
    /// 所以 9 秒 / 12 秒的硬超时从来没真正生效过 —— 弱网下骨架屏会一直转到引擎自己的 HTTP 超时。
    ///
    /// 【2026-11-29 超时即取消】以前到点只是「不等了」，引擎那边照旧跑完 —— 最长 45 秒占着该源的限速锁
    /// （单飞），用户切下一集、换页面都得排在它后面。现在到点、或调用方 Task 被取消（用户离开了这个页面）时，
    /// 先 cancel?.cancel() 把在飞的引擎请求真正中止，再返回 nil。cancel 传 nil 时行为与以前相同。
    private static func withTimeout<T>(seconds: Double, cancel: CancelFlag? = nil, _ op: @escaping () async -> T?) async -> T? {
        let box = TimeoutBox<T>()
        Task.detached(priority: .userInitiated) {
            box.put(await op())
        }
        let deadline = Date().addingTimeInterval(seconds)
        while !Task.isCancelled {
            let (done, value) = box.take()
            if done { return value }
            if Date() >= deadline {
                cancel?.cancel()
                return nil
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        // 跳出循环只有一种可能：调用方 Task 被取消 = 用户离开了这个页面，引擎请求也该停
        cancel?.cancel()
        return nil
    }

    /// 专辑详情 + 曲目。失败返回 nil。
    static func bookDetail(bookUrl: String) async -> BookDetail? {
        let r = await bridge { (done: @escaping (SourceRegistry.BookDetailResult?, Error?) -> Void) in
            app.bookDetailSafe(bookUrl: bookUrl, loadEpisodes: true, loadFullPages: false,
                               completionHandler: { res, err in done(res, err) })
        }
        lastDetailError = r?.reason
        return r?.detail
    }

    /// 取播放地址（级1→级3 提取链）。
    /// timeoutMs：引擎侧硬超时（毫秒）。默认 15_000 保持现有调用点行为不变；
    /// 调用方要按「取地址总预算还剩多少」收紧时传更小的值（Player 的 ① 兜底就这么用）。
    static func extract(url: String, timeoutMs: Int = 15_000) async -> ExtractedAudio? {
        let r = await bridge { (done: @escaping (SourceRegistry.AudioResult?, Error?) -> Void) in
            // KMP 桥接的 timeoutMs 是 Int32：这里显式转换，别把 Int 直接塞进去
            // （CI 报过 `cannot convert value of type 'Int' to expected argument type 'Int32'`）。
            app.extractSafe(url: url, timeoutMs: Int32(clamping: timeoutMs),
                            completionHandler: { res, err in done(res, err) })
        }
        if let r, r.audio == nil { lastAudioError = r.reason }
        return r?.audio
    }

    /// 解析专辑 ID（/album/{id}、?albumId=、纯数字 ≥4 位）。同步函数，K/N 直接导出。
    static func albumId(from bookUrl: String) -> Int64 {
        app.parseAlbumId(bookUrl: bookUrl)
    }

    /// 播放地址时效展示（M3 最小用例可直接读）
    static func expiresText(from a: ExtractedAudio) -> String? {
        a.expiresInSeconds > 0 ? "地址有效 \(a.expiresInSeconds / 60) 分钟" : nil
    }

    // MARK: - 错误族 → 壳侧文案（is 链匹配；RateLimited = 不硬冲语义）
    static func message(for error: SourceErrors) -> String {
        if error is SourceErrors.NotFound { return "没有找到该资源" }
        if error is SourceErrors.ParseFailed { return "解析失败" }
        if error is SourceErrors.RateLimited { return "触发限流，稍后再试，不硬冲" }
        if let e = error as? SourceErrors.Network { return "网络异常：" + e.reason }  // v1.1: cause→reason
        if error is SourceErrors.Auth { return "登录态失效，请重新登录" }
        if let e = error as? SourceErrors.Vip { return e.reason }
        if error is SourceErrors.Upstream { return "上游服务异常" }
        return "未知错误"
    }

    // ==================== 源管理（SourceRegistry） ====================

    /// 全局源注册表（38 个源：5 原生 + 1 登录版 + 32 模板站）
    static let registry: SourceRegistry = {
        let r = SourceRegistryFactory().registry()
        // 启动即注入真实登录态（装机反馈：之前永远 null，导致登录版必报「需要登录」）
        injectCookie()
        return r
    }()

    /// 把 HTTPCookieStorage 里的喜马拉雅 Cookie 灌进引擎。
    /// 登录成功、登出、启动时都要调。
    /// 注册「引擎要求重读登录态」的回调。
    /// 引擎在遇到 need_login 时会调 CookieProvider.refresh()，
    /// 以前那个实现是空的，所以 Cookie 过期后同一进程内永远恢复不了。
    private static var refreshHookInstalled = false
    private static let refreshHookLock = NSLock()
    static func installRefreshHookOnce() {
        // 只装一次；锁防止多场景启动时重复覆盖 hook（repeat 覆盖本身不崩，但会丢一次回调）。
        refreshHookLock.lock(); defer { refreshHookLock.unlock() }
        guard !refreshHookInstalled else { return }
        SourceRegistryFactory().setRefreshHook(hook: {
            injectCookie()
        })
        refreshHookInstalled = true
    }

    /// 注入串行锁：主线程登录、引擎 refresh hook（后台线程）都会调，
    /// 两个写者同时 setCookie 会让引擎看到旧值（Kotlin 侧是普通 var，见 SourceRegistryFactory）。
    private static let cookieInjectLock = NSLock()
    static func injectCookie() {
        cookieInjectLock.lock(); defer { cookieInjectLock.unlock() }
        let cookies = CookieStore.ximalayaCookies()
        guard !cookies.isEmpty else {
            SourceRegistryFactory().setCookie(cookie: nil)
            cookieProvider.invalidate()
            // 喜马没登录也要把酷我/B站 的登录态送进去，否则只登录酷我的用户永远注入不到引擎
            SourceRegistryFactory().setKuwoCookie(cookie: CookieStore.cookieHeader(hosts: CookieStore.kuwoHosts))
            SourceRegistryFactory().setBiliCookie(cookie: CookieStore.cookieHeader(hosts: CookieStore.biliHosts))
            return
        }
        // 拼成 "k=v; k2=v2" 形式
        let header = cookies.map { $0.name + "=" + $0.value }.joined(separator: "; ")
        SourceRegistryFactory().setCookie(cookie: header)
        // 两套缓存都要失效：工厂的 injectedCookie 与 provider 的 cached 各自独立，
        // 只刷一个会出现「设置页显示已同步 355 字符，引擎照样报未登录」
        cookieProvider.invalidate()
        // [2026-12-02] 酷我 / B站 的登录态单独注入（以前只存不用 = 假登录）。
        SourceRegistryFactory().setKuwoCookie(cookie: CookieStore.cookieHeader(hosts: CookieStore.kuwoHosts))
        SourceRegistryFactory().setBiliCookie(cookie: CookieStore.cookieHeader(hosts: CookieStore.biliHosts))
    }

    /// 供设置页显示：引擎当前拿到的 Cookie 长度（0 = 没注入）
    static var engineCookieLength: Int {
        Int(SourceRegistryFactory().currentCookieLength())
    }

    /// 源描述（纯 Swift 类型，UI 层不碰 KMP 类型）
    struct SourceItem: Identifiable, Hashable {
        let id: String
        let name: String
        let desc: String
        /// "native" / "template" / "login"
        let kind: String
        /// 能力矩阵：来自 KMP SourceInfo，UI 用来隐藏不可用入口或显示徽标
        let search: Bool
        let detail: Bool
        let audio: Bool
        let category: Bool
        let rank: Bool
        let download: Bool
        let login: Bool

        /// 供源管理一行展示的紧凑能力标签
        var capabilityText: String {
            var items: [String] = []
            if search { items.append("搜索") }
            if detail { items.append("详情") }
            if audio { items.append("播放") }
            if category { items.append("分类") }
            if rank { items.append("榜单") }
            if download { items.append("下载") }
            if login { items.append("登录") }
            return items.joined(separator: " · ")
        }
    }

    // MARK: - 取消令牌（跨 K/N 桥传递）

    /// Kotlin 的 CancelToken 实现。
    /// SwiftUI 取消 .task 只会丢弃 await 的挂起点，**传不到 Kotlin 协程** ——
    /// 那个协程会继续翻完剩下的章节页（最多 20 页、批量 150ms/次），占着限速队列，
    /// 用户返回后点别的书、点播放取地址都要排队。这个对象是唯一能过桥的信号。
    final class CancelFlag: NSObject, CancelToken {
        private let lock = NSLock()
        private var _cancelled = false
        var isCancelled: Bool {
            lock.lock(); defer { lock.unlock() }
            return _cancelled
        }
        func cancel() {
            lock.lock(); defer { lock.unlock() }
            _cancelled = true
        }
    }

    // MARK: - 会员状态（接口优先，WebView 兜底）

    /// 会员状态。**先问接口**（`/revision/main/getCurrentUser` + `/revision/user/basic`），
    /// 只有接口全拿不到时才让调用方去开 WebView。
    ///
    /// 2026-11-25 修：以前「我的」页直接开 WKWebView 读 https://www.ximalaya.com/vip 的 innerText，
    /// 而那个页面每个用户（含未登录）导航栏都有「开通会员」，旧的 parse 把「会员」二字当命中级联到
    /// .standard —— 没开 VIP 的号也会显示绿勾「会员已开通」。接口这条路本来就写好了，只是没接上。
    static func vipStatus() async -> (tier: String, expire: String, nickname: String, source: String) {
        let r = await bridge { done in
            app.vipStatusSafe(completionHandler: { res, e in done(res, e) })
        }
        guard let r = r else { return ("unknown", "", "", "bridge") }
        return (vipTierName(r.tier), r.expireDate, r.nickname, r.source)
    }

    /// K/N 的 VipTier 是 enum，导出成 ObjC 类；这里用名称映射，避免依赖具体导出符号。
    private static func vipTierName(_ t: shared.VipTier) -> String {
        let s = String(describing: t).lowercased()
        if s.contains("notloggedin") { return "notLoggedIn" }
        if s.contains("normal") { return "standard" }
        if s.contains("none") { return "none" }
        return "unknown"
    }

    /// 源清单缓存（2026-12-01）。
    ///
    /// 以前每个页面 onAppear 都同步调 allSources() → registry.list()，第一次还要构造
    /// 5 个原生源 + 32 个模板站，冷启动主线程直接卡 2–3 秒。源表在进程内是静态的
    /// （启用/停用只影响 UI 过滤，不改源表），所以第一次算完就留住。
    /// 串行队列做 single-flight：check-then-act 必须**持锁构造**，
    /// 否则预热（utility）和分类页（userInitiated）同时 miss 会各构造一遍 38 个源（review-swift-a S1 / ui-home 应修）。
    private static let sourcesQueue = DispatchQueue(label: "com.dsh.tingshu.sources")
    /// 只保护缓存字段本身：读快照不能排在「正在构造」的队列后面，
    /// 否则 sourcesIfReady 又会变成阻塞调用（ui-home 阻断项的关键）。
    private static let sourcesCacheLock = NSLock()
    private static var sourcesCache: [SourceItem]?

    /// 源清单（给 UI 列表用）。命中缓存时是纯内存读；未命中会在这条队列上构造，
    /// 其它调用方等锁，不会重复构造。主线程不要直接调（第一次仍要等构造完成）。
    static func allSources() -> [SourceItem] {
        sourcesQueue.sync {
            sourcesCacheLock.lock()
            let cached = sourcesCache
            sourcesCacheLock.unlock()
            if let cached { return cached }
            let items = registry.list().map { info in
                SourceItem(
                    id: info.id,
                    name: info.name,
                    desc: info.desc,
                    kind: info.kind,
                    search: info.search,
                    detail: info.detail,
                    audio: info.audio,
                    category: info.category,
                    rank: info.rank,
                    download: info.download,
                    login: info.login,
                )
            }
            sourcesCacheLock.lock()
            sourcesCache = items
            sourcesCacheLock.unlock()
            return items
        }
    }

    /// 【包 F】带超时的源表：到点返回 nil —— 那条 detached 任务**不取消也不等**，
    /// 它跑完后 sourcesCache 自然就绪，下一次调用（重试按钮 / 通知路径）直接命中缓存。
    /// 缓存已热时是纯内存读，连任务都不起。原有的同步 allSources() 签名与行为一字未动（13 个调用点照旧）。
    static func allSources(timeout: TimeInterval) async -> [SourceItem]? {
        if let ready = sourcesIfReady { return ready }
        return await withTimeout(seconds: timeout) { Optional(allSources()) }
    }

    /// 未就绪时返回 nil，绝不阻塞主线程（首页/发现页用）
    static var sourcesIfReady: [SourceItem]? {
        sourcesCacheLock.lock()
        defer { sourcesCacheLock.unlock() }
        return sourcesCache
    }

    /// 后台预热：启动时在 utility 队列把注册表和源表先建好，
    /// 用户点进分类页时直接命中缓存，不再在主线程构造 38 个源。
    /// 只碰 Kotlin 对象，不碰 UI，可以在任意线程调。
    static func prewarm() {
        DispatchQueue.global(qos: .utility).async {
            _ = allSources()
            // 源表就绪后回主线程广播：首页/书架/发现按真实启用源重算，
            // 否则冷启动会一直停在 defaultHome（review task-12/14）。
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: SourceSettings.changed, object: nil)
            }
        }
    }

    /// 仅供测试/调试：丢掉源缓存（源表本身是静态的，正常流程不需要）
    static func invalidateSourcesCache() {
        sourcesCacheLock.lock()
        sourcesCache = nil
        sourcesCacheLock.unlock()
    }

    /// 按源搜索。
    /// cancel：调用方自己的令牌（多源搜索换代时用它取消上一轮在飞的请求）。传了就复用 ——
    /// 外部把它置为取消态时引擎立刻中止这次搜索、本调用随之返回 nil；没传就自建一个，只服务于 9 秒超时。
    static func search(sourceId: String, keywords: String, page: Int,
                       cancel: CancelFlag? = nil) async -> SearchResult? {
        // 超时即取消：到点让引擎真正中止这次搜索，释放该源的限速锁（单飞），后面的请求不用排队
        let flag = cancel ?? CancelFlag()
        let call: () async -> SearchResult? = {
            await bridge { (done: @escaping (SearchResult?, Error?) -> Void) in
                registry.search(sourceId: sourceId, keywords: keywords, page: Int32(page), cancel: flag,
                                completionHandler: { r, e in
                    if e != nil { done(nil, e) } else { done(r, nil) }
                })
            }
        }
        // 同样套 9s 硬上限：模板站慢站（aj006 实测 29.8s）不该拖住搜索
        return await withTimeout(seconds: searchTimeoutSeconds, cancel: flag, call)
    }

    /// 按源详情。Kotlin 侧返回 BookDetailResult，失败时 reason 非空。
    /// 上一次取专辑详情的失败原因（UI 要显示「为什么没出来」，不能只给一句「加载失败」）
    private static let detailErrLock = NSLock()
    private static var _lastDetailError: String?
    static var lastDetailError: String? {
        get { detailErrLock.lock(); defer { detailErrLock.unlock() }; return _lastDetailError }
        set { detailErrLock.lock(); defer { detailErrLock.unlock() }; _lastDetailError = newValue }
    }

    /// loadEpisodes: false = 只拿 book 头部（书名/封面/集数），不拉曲目分页。
    /// 给收藏封面回填用：一本一个请求；要播的时候才拉曲目。
    static func bookDetail(sourceId: String, bookUrl: String,
                           loadFullPages: Bool = true,
                           loadEpisodes: Bool = true,
                           cancel: CancelFlag? = nil) async -> BookDetail? {
        lastDetailError = nil
        if let d = await rawBookDetail(sourceId: sourceId, bookUrl: bookUrl, loadFullPages: loadFullPages,
                                       loadEpisodes: loadEpisodes, cancel: cancel) {
            // 【2026-11-25 修语义】上一版这里直接 return，于是「详情取到了但一条都播不了」
            // 的免登录结果被当成成功返回，1b 那段永远跑不到（它的触发条件是「取详情失败」）。
            // 现在：免登录通道成功但**全不可播**且用户已登录时，换登录通道再取一次；
            // 登录通道拿到的可播集更多才采用，否则还回原来那份（至少还有书名/封面/章节列表）。
            // loadEpisodes 为 false 时没有曲目可判可播，这段换通道的重试没有意义，跳过（省一个请求）。
            if loadEpisodes, sourceId == "ximalaya-open", bookUrl.contains("/album/"), loggedIn {
                let rows = (d.episodes as? [Episode]) ?? []
                let anyPlayable = rows.contains(where: { $0.playable })
                if !anyPlayable, let login = await rawBookDetail(sourceId: "ximalaya", bookUrl: bookUrl,
                                                                 loadFullPages: loadFullPages,
                                                                 loadEpisodes: loadEpisodes, cancel: cancel) {
                    let loginRows = (login.episodes as? [Episode]) ?? []
                    if loginRows.contains(where: { $0.playable }) {
                        lastDetailError = nil
                        return login
                    }
                }
            }
            return d
        }
        let firstReason = lastDetailError

        // 兜底 1：喜马拉雅登录版失败（Cookie 过期/风控）→ 换免登录版同一专辑
        if sourceId == "ximalaya", bookUrl.contains("/album/") {
            if let d = await rawBookDetail(sourceId: "ximalaya-open", bookUrl: bookUrl,
                                           loadEpisodes: loadEpisodes, cancel: cancel) {
                lastDetailError = nil
                return d
            }
        }
        // 兜底 2：书是酷我/B站等别的源搜出来的，专辑地址却是网页地址 → 试一次模板/原生解析
        lastDetailError = firstReason
        return nil
    }

    /// 超时返回 nil 的包装：详情这类"取不到就降级"的路径用它，
    /// 不抛异常，调用方本来就处理 nil。
    ///
    /// 【P0 2026-12-09 根因修复】这里原来是 `withTaskGroup` + 一个睡眠子任务，
    /// 和 [withTimeout] 修掉之前是**同一个 bug**（见上面 2026-11-29 那条注释）：
    /// 结构化并发在闭包返回前必须等**全部**子任务结束，而桥接子任务挂在
    /// `withCheckedContinuation` 上 —— 那个挂起点根本不响应取消。
    /// 于是：group.next() 到点、cancelAll() 也调了，但函数还是在等引擎回调。
    /// 结果「详情 18 秒 / 32 秒硬超时」从来没有生效过：引擎慢多久，详情页骨架就停多久；
    /// 引擎不回调（大专辑翻页被限速/风控拖住），骨架就是**永久**的。
    /// 现在统一走 [withTimeout]：后台任务 + 结果盒 + 到点 cancel 令牌（真的把引擎请求掐掉），
    /// 超时的那一刻函数就返回。
    private static func withTimeoutOrNil<T>(seconds: Int, cancel: CancelFlag? = nil,
                                            _ body: @escaping () async -> T?) async -> T? {
        await withTimeout(seconds: Double(max(1, seconds)), cancel: cancel, body)
    }

    private static func rawBookDetail(sourceId: String, bookUrl: String,
                                     loadFullPages: Bool = true,
                                     loadEpisodes: Bool = true,
                                     cancel: CancelFlag? = nil) async -> BookDetail? {
        // [复查G R2] 详情是唯一没有超时上限的用户可见 await：
        // Kotlin 侧若因重试/卡死永不回调，页面会永久骨架。搜索 9s、取址 8/12s 都有闸，这里也补上。
        // [2026-12-02] 全量翻页的引擎预算已提到 25s（2000+ 集要 10 页并发），
        // 桥接闸必须比它大，否则 18s 一到就把已经拿到的部分结果截断。
        // 首屏（loadFullPages=false）仍然 18s：它只打一页，不需要更长。
        // 【真机反馈 2026-12-12】32 → 48：喜马的 mobwsa 种子兜底路径要按 20/页 翻页
        // （25 页 × 20 = 500 集，3 并发 + 200ms 批间隔 ≈ 26s），32s 会在最后几页被截断。
        let budgetSeconds = loadFullPages ? 48 : 18
        // 同一个令牌必须同时给 withTimeout 和引擎：以前 withTimeout 收 nil、引擎却自建一个
        // CancelFlag，超时那一下根本取消不到在飞请求（引擎继续跑完，调用方却以为停了）。
        let flag = cancel ?? CancelFlag()
        let r = await withTimeoutOrNil(seconds: budgetSeconds, cancel: flag) {
            await bridge { done in
                registry.bookDetail(sourceId: sourceId, bookUrl: bookUrl, loadEpisodes: loadEpisodes, loadFullPages: loadFullPages,
                                   cancel: flag,
                                    completionHandler: { res, e in done(res, e) })
            }
        }
        guard let r = r else { return nil }
        if let d = r.detail { return d }
        lastDetailError = r.reason
        return nil
    }

    /// 上一次取播放地址的失败原因（P0-3：让「需要登录」能区分于「网络断了」）。
    /// Player 在 audio() 返回 nil 后读它，把真实原因显示给用户。
    /// 跨线程读写（回调线程写、@MainActor 读），用锁保护。
    /// Swift 5 语言模式下不用 nonisolated(unsafe)（那是 5.10+ 才有）。
    private static let audioErrLock = NSLock()
    private static var _lastAudioError: String?
    static var lastAudioError: String? {
        get { audioErrLock.lock(); defer { audioErrLock.unlock() }; return _lastAudioError }
        set { audioErrLock.lock(); defer { audioErrLock.unlock() }; _lastAudioError = newValue }
    }

    /// 按源取播放地址。失败返回 nil，同时把可读原因记进 lastAudioError。
    /// K/N  fatal 防护：Kotlin 侧现在返回 AudioResult，不再抛异常给 Swift。
    /// 取地址**并**返回失败原因，一次调用内自洽。
    ///
    /// 2026-11-25 修竞态：以前失败原因写在静态 `lastAudioError` 里，
    /// 而 `audio()` 入口会把它清空。用户连点两集时，B 的入口清空会擦掉 A 刚写入的原因，
    /// A 的报错就退化成一句兜底废话。改成随返回值一起带出来，谁的原因谁负责。
    /// cancel：调用方（audioExCapped）的取消令牌，超时时由 withTimeout 触发，引擎据此中止在飞请求。
    /// 默认 nil 时自建一个（老调用方 Player 里还有两参写法，那个文件不在本次改动范围）。
    static func audioEx(sourceId: String, url: String, cancel: CancelFlag? = nil) async -> (audio: ExtractedAudio?, reason: String?) {
        let r = await bridge { done in
            registry.audio(sourceId: sourceId, url: url, cancel: cancel ?? CancelFlag(), completionHandler: { res, e in done(res, e) })
        }
        guard let r = r else { return (nil, "引擎无响应") }
        if let reason = r.reason { return (nil, reason) }
        return (r.audio, nil)
    }

    // 档位探测结果的短缓存（2026-12-05 起播提速）：
    // 面板打开 / 预取下一集时已经探过一次的同一集，播放时直接复用，省一次 1 req/s 的单飞请求。
    // 只缓存非空结果；TTL 120s（签名 URL 的有效期远大于它），且不缓存失败，失败语义不变。
    private static let qualityCacheLock = NSLock()
    private static var qualityCache: [String: (text: String, at: Date)] = [:]

    /// 音质面板：按需探测某集真实档位（喜马登录态 128k/320k）。
    /// 引擎保证失败时原样返回 known（未登录/404/无 cookie 都不会抛）。
    static func qualities(sourceId: String, trackId: Int64, known: String) async -> String {
        // 登录态也进 key：登录后 320k/128k 档位可能多出来，不能让匿名结果在登录后 2 分钟内继续生效
        let key = sourceId + "|" + String(trackId) + "|" + (loggedIn ? "L" : "A")
        qualityCacheLock.lock()
        if let hit = qualityCache[key], Date().timeIntervalSince(hit.at) < 120 {
            qualityCacheLock.unlock()
            CrashLog.write("PLAY", "quality cache_hit src=\(sourceId) track=\(trackId) bytes=\(hit.text.count)")
            return hit.text
        }
        qualityCacheLock.unlock()
        // K/N 把 suspend 导成 async throws；Kotlin 侧已经 catch 过，这里只兜桥接层
        do {
            let result = try await app.qualitiesBySourceSafe(sourceId: sourceId, trackId: trackId, known: known)
            if !result.isEmpty {
                qualityCacheLock.lock()
                if qualityCache.count > 64 { qualityCache.removeAll() }
                qualityCache[key] = (result, Date())
                qualityCacheLock.unlock()
            }
            return result
        } catch {
            return known
        }
    }

    /// 带超时的取地址。
    ///
    /// 【2026-11-28】引擎单个请求最长能等 45 秒（HttpClient 的超时），而且 `RequestThrottle.run`
    /// 在整个请求期间都持锁 —— 网络差的时候，切下一集会被它挡住将近一分钟，预取还会挡住手动点播。
    /// search 早就套了 9 秒上限，audio 一直没有。到点就当引擎没给，让调用方直接走网页兜底。
    /// 注意它**一定有返回值**（超时也返回一份带原因的结果），不是可选类型。
    static func audioExCapped(sourceId: String, url: String,
                              seconds: Double,
                              cancel: CancelFlag? = nil) async -> (audio: ExtractedAudio?, reason: String?) {
        // 超时即取消：到点把在飞的取地址请求真正中止，释放该源的限速锁，下一集 / 预取不用排队等它跑完。
        // cancel：预取可以传自己的令牌，用户点下一集时由 Player 立刻取消，别让后台请求排在手动点播前面。
        let flag = cancel ?? CancelFlag()
        let r: (audio: ExtractedAudio?, reason: String?)? = await withTimeout(seconds: seconds, cancel: flag) {
            await audioEx(sourceId: sourceId, url: url, cancel: flag)
        }
        if let r = r { return r }
        return (audio: nil, reason: "引擎 \(Int(seconds)) 秒没有返回（网络很差）")
    }
    static func audio(sourceId: String, url: String) async -> ExtractedAudio? {
        lastAudioError = nil
        // 老入口不套超时，令牌只补齐签名（K/N 不导出默认参数，cancel: 必须显式传）
        let r = await bridge { done in
            registry.audio(sourceId: sourceId, url: url, cancel: CancelFlag(), completionHandler: { res, e in
                done(res, e)
            })
        }
        guard let r = r else { return nil }
        if let reason = r.reason {
            Self.lastAudioError = reason
            return nil
        }
        return r.audio
    }

    /// 模板站分类浏览。
    /// timeout：给了就套硬超时（首页兜底流用 —— 续页不能挂 45 秒），到点取消引擎请求并返回空；
    /// 不给就等引擎自己回（分类页用，那里有骨架、慢站也值得等）。
    static func categoryBooks(sourceId: String, catIndex: Int, timeout: Double? = nil) async -> [Book] {
        // 令牌只补齐签名 + 配合超时；自建一个，不和别的请求共用
        let flag = CancelFlag()
        let call: () async -> [Book]? = {
            await bridge { done in
                registry.categoryBooks(sourceId: sourceId, catIndex: Int32(catIndex), cancel: flag,
                                       completionHandler: { list, e in done(list, e) })
            }
        }
        if let timeout {
            return (await withTimeout(seconds: timeout, cancel: flag, call)) ?? []
        }
        return (await call()) ?? []
    }

    /// 模板站分类名列表
    static func categories(sourceId: String) -> [(String, String)] {
        registry.categories(sourceId: sourceId).map { (String(describing: $0.first ?? ""), String(describing: $0.second ?? "")) }
    }

    // ==================== 发现 / 分类（2026-11-29，喜马拉雅官方接口） ====================
    //
    // 以前的「发现」= 三个写死的关键词各搜第一页，「分类」= 把「有声书」的搜索结果当分类 ——
    // 21 本书、永远不换，用户根本没法按分类找书。
    // 现在引擎直接接官方分类树和分类专辑接口，发现流按种子轮换取数。

    /// 一个分类节点（官方分类树，两层：顶层 → 子分类）
    struct Category: Identifiable, Hashable {
        let id: Int64
        let name: String
        let parentId: Int64
        let children: [Category]
    }

    /// 分类下的专辑（一页）
    /// T1 筛选字典的一组（T2 的 CategoryView 直接消费）。
    /// 注：T2 若已在自己的文件里定义同名类型，删掉这里那份即可（当前全仓无定义）。
    /// 两级的行（官方「小说分类」= 男频/情节/恋爱/角色/风格/背景 × 男女频）
    struct FacetSubGroup: Identifiable {
        let key: Int64
        let title: String
        let options: [(id: Int64, label: String)]
        var id: Int64 { key }
    }

    struct FacetGroup: Identifiable {
        let key: Int64
        let title: String
        let options: [(id: Int64, label: String)]
        /// 非空 = 多行组（每行一组 chips，同行单选、跨行 AND）；空 = 单层组，用 options
        var subGroups: [FacetSubGroup] = []
        var id: Int64 { key }
    }

    struct AlbumPage: Codable {
        let categoryId: Int64
        let page: Int
        let maxPage: Int
        let total: Int64
        let books: [BookCard]
        /// T1：还有下一页（UI 用它决定是否继续加载）
        var hasMore: Bool = false
        /// T1：被客户端上限截断（v2 pageId>100 / search 2000 条深度）。
        /// 用来区分「真的到底了」和「被截断」——后者要给「已到上限」提示，而不是「就这些了」
        var capped: Bool = false
        /// 【F2】请求失败。失败时 maxPage=0、books=[]、hasMore=false ——
        /// UI 必须按它给重试入口，且**不要推进 page**；绝不能当「就这些了」
        var failed: Bool = false
    }

    /// 推荐流里的一个分区
    struct FeedBlock: Identifiable, Codable {
        let id: String
        /// rail = 横滑一排 / grid = 两列大卡（推荐流主体） / rank = 带序号榜单
        let kind: String
        let title: String
        let subtitle: String
        let categoryId: Int64
        let books: [BookCard]
    }

    /// 推荐流的一页。同一个 seed 下同一页取到的内容是确定的；换 seed = 换一批。
    struct FeedPage: Codable {
        let seed: Int64
        let page: Int
        let hasMore: Bool
        let blocks: [FeedBlock]
        let hotWords: [String]
    }

    /// 发现/分类请求的硬上限。推荐流一页要打 2–3 个接口，比单个搜索慢。
    static let discoverTimeoutSeconds: Double = 12

    /// 分类树。失败返回空数组（界面显示「分类暂时取不到」+ 重试）。
    static func discoverCategories() async -> [Category] {
        // 补 12s 硬超时 + 超时即取消：以前没有超时，弱网会一直等到引擎自己的 45s；到点把请求真正中止
        let flag = CancelFlag()
        let r = await withTimeout(seconds: discoverTimeoutSeconds, cancel: flag) {
            await bridge { (done: @escaping ([XmCategory]?, Error?) -> Void) in
                registry.discoverCategories(cancel: flag, completionHandler: { nodes, e in done(nodes, e) })
            }
        }
        return (r ?? []).map(category(from:))
    }

    private static func category(from c: XmCategory) -> Category {
        Category(id: c.id, name: c.name, parentId: c.parentId,
                 children: ((c.children as? [XmCategory]) ?? []).map(category(from:)))
    }

    /// 推荐流的一页。失败返回 nil。
    static func discoverFeed(seed: Int64, page: Int) async -> FeedPage? {
        // 超时即取消：到点让引擎中止这一页（它要打 2–3 个接口，不取消会一直占着限速锁）
        let flag = CancelFlag()
        let r = await withTimeout(seconds: discoverTimeoutSeconds, cancel: flag) {
            await bridge { (done: @escaping (XmDiscoverPage?, Error?) -> Void) in
                registry.discoverFeed(seed: seed, page: Int32(page), cancel: flag,
                                      completionHandler: { p, e in done(p, e) })
            }
        }
        guard let r else { return nil }
        return FeedPage(seed: r.seed, page: Int(r.page), hasMore: r.hasMore,
                        blocks: ((r.blocks as? [XmFeedBlock]) ?? []).map(feedBlock(from:)),
                        hotWords: (r.hotWords as? [String]) ?? [])
    }

    private static func feedBlock(from b: XmFeedBlock) -> FeedBlock {
        FeedBlock(id: b.id, kind: b.kind, title: b.title, subtitle: b.subtitle,
                  categoryId: b.categoryId, books: cards(from: b.books))
    }

    /// 官方榜（榜单页用）。id 就是引擎的 rankId，界面按它去重/定位。
    struct RankList: Identifiable {
        let id: Int64
        let title: String
        let subtitle: String
        let books: [BookCard]
    }

    /// 榜单页：全部官方榜（引擎跳过飙升榜）。失败返回空数组。
    /// 同样套 12s 硬超时 + 超时即取消：rankBoard 一次要拉好几个榜，弱网下不取消会长时间占着限速锁。
    static func discoverRanks() async -> [RankList] {
        await discoverRanksChecked().lists
    }

    /// 【包 F】带失败标记的官方榜（首页用）：failed = true 表示桥接报错 / 12s 超时 / 调用方取消，
    /// 与「接口正常返回、只是榜单为空」区分开 —— 首页靠它决定要不要给「这一块没加载出来 · 点一下重试」。
    static func discoverRanksChecked() async -> (lists: [RankList], failed: Bool) {
        let flag = CancelFlag()
        let r = await withTimeout(seconds: discoverTimeoutSeconds, cancel: flag) {
            await bridge { (done: @escaping ([XmRankList]?, Error?) -> Void) in
                registry.rankBoard(cancel: flag, completionHandler: { list, e in done(list, e) })
            }
        }
        guard let list = r else { return ([], true) }
        return (list.map(rankList(from:)), false)
    }

    private static func rankList(from x: XmRankList) -> RankList {
        RankList(id: x.rankId, title: x.title, subtitle: x.subtitle,
                 books: cards(from: (x.books as? [Book]) ?? []))
    }

    // MARK: - T3 榜单 / 分类运营位（引擎 T1：XimalayaRankSource / XimalayaCategoryBannerSource）
    //
    // 返回类型是 Swift 侧纯数据（RankGroupItem/RankAlbumPage 在 Views/RankListView.swift，
    // CategoryBannerItem 在 Views/CategoryBanner.swift）。
    // Kotlin 侧（T1，SourceRegistry）需要补三个 suspend 门面，Swift 只认这三个名字：
    //   suspend fun rankTabs(categoryId: Long): List<XmRankTab>
    //   suspend fun rankAlbums(rankingListId: Long, pageId: Int, pageSize: Int): XmAlbumPageV2
    //   suspend fun categoryBanners(categoryId: Long): List<XmCategoryBanner>
    // 三个都走引擎的 1req/s 单飞；K/N 不导出 async 重载，这里统一用 completionHandler + bridge。

    /// 榜单三 Tab：rankGroup/categories → rankingLists[]（热播 432 / 畅销 488 / 口碑 534）。
    static func rankGroups(categoryId: Int64) async -> [RankGroupItem] {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping ([XmRankTab]?, Error?) -> Void) in
                registry.rankTabs(categoryId: categoryId,
                                  completionHandler: { list, e in done(list, e) })
            }
        }
        return (r ?? []).map {
            RankGroupItem(id: $0.rankingListId, title: $0.displayName, rule: $0.rankingRule)
        }
    }

    /// 榜单专辑（一页）：rankingList/album，pageSize 20、totalCount 100 → 最多 5 页。
    static func rankAlbums(rankingListId: Int64, page: Int, pageSize: Int = 20) async -> RankAlbumPage? {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping (XmAlbumPageV2?, Error?) -> Void) in
                registry.rankAlbums(rankingListId: rankingListId,
                                    pageId: Int32(page), pageSize: Int32(pageSize),
                                    completionHandler: { p, e in done(p, e) })
            }
        }
        guard let got = r else { return nil }
        return RankAlbumPage(total: max(0, Int(got.totalCount)),
                             books: cards(from: (got.books as? [Book]) ?? []))
    }

    // ================= T1：分类 v2 / 筛选字典 / search / 单本补全 =================
    // 引擎门面（SourceRegistry）：categoryFacets / categoryV2Albums / categorySearchAlbums / albumInfo
    // 全部 completionHandler + withTimeout，与上面三个 rank/banner 同一写法。

    /// 筛选字典：18 个分类各不相同（cat3 六组：小说分类/播讲形式/是否付费/是否完本/是否新品/是否限免）
    static func categoryFacets(categoryId: Int64) async -> [FacetGroup] {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping ([XmFilterGroup]?, Error?) -> Void) in
                registry.categoryFacets(categoryId: categoryId,
                                        completionHandler: { list, e in done(list, e) })
            }
        }
        return (r ?? []).map { g in
            FacetGroup(key: g.id, title: g.name,
                       options: (g.values as? [XmFilterValue] ?? []).map { (id: $0.id, label: $0.name) },
                       subGroups: (g.subGroups as? [XmFilterSubGroup] ?? []).map { s in
                           FacetSubGroup(key: s.id, title: s.name,
                                         options: (s.values as? [XmFilterValue] ?? []).map { (id: $0.id, label: $0.name) })
                       })
        }
    }

    /// v2 分类筛选列表：sort 1=综合(hot) 2=播放最多(classic)；metadatas 多组 AND（同组多值前端必须拦住）
    static func categoryV2Albums(categoryId: Int64, page: Int, pageSize: Int, sort: Int,
                                 metadatas: [(group: Int64, value: Int64)]) async -> AlbumPage {
        let dim = (sort == 2) ? "classic" : "hot"
        let picks = metadatas.map { XmFilterPick(groupId: $0.group, valueId: $0.value) }
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping (XmAlbumPageV2?, Error?) -> Void) in
                registry.categoryV2Albums(categoryId: categoryId, calcDimension: dim,
                                          pageId: Int32(page), pageSize: Int32(pageSize),
                                          picks: picks,
                                          completionHandler: { p, e in done(p, e) })
            }
        }
        // 【Q2 2026-12-07】v2 服务端深分页上限实测约 2100 本：
        //   pageSize=100 → pageId=21 还有 100 条，pageId=22 直接 total=0/maxPageId=1。
        // 所以客户端到 22 页就停（22×100=2200，贴着上限），比 100 页省 78% 的无效请求。
        return albumPage(from: r, mode: "filter", categoryId: categoryId, page: page,
                         pageSize: pageSize, hardMaxPage: 22)
    }

    /// 分类页 search：sortType 4 综合 / 3 播放最多 / 5 最新发布 / 6 口碑最高 / 2 最近更新 / 其余默认热门
    static func categorySearchAlbums(categoryId: Int64, page: Int, pageSize: Int, sortType: Int,
                                     paidType: Int, finishedType: Int, tags: [Int64]) async -> AlbumPage {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping (XmAlbumPageV2?, Error?) -> Void) in
                registry.categorySearchAlbums(categoryId: categoryId,
                                              pageId: Int32(page), pageSize: Int32(pageSize),
                                              sortType: Int32(sortType), paidType: Int32(paidType),
                                              finishedType: Int32(finishedType), tags: tags.map { KotlinLong(value: $0) },
                                              completionHandler: { p, e in done(p, e) })
            }
        }
        let depth = min(100, max(1, 2000 / max(1, pageSize) + 1))
        return albumPage(from: r, mode: "search", categoryId: categoryId, page: page,
                         pageSize: pageSize, hardMaxPage: depth)
    }

    /// 热门题材预索引（Z1）：后台跑，返回去重后的书单；失败返回空。
    /// 注意：这是**重活**（约 4-6 千请求 / 3-5 分钟），调用方必须在后台 Task 里跑，不能阻塞首屏。
    static func buildHotLibrary(categoryId: Int64, topN: Int32 = 50,
                                cancel: CancelFlag? = nil) async -> [SharedBridge.BookCard] {
        // 这是 4–6 千请求的重活；没有取消令牌时页面走了也停不下来。现在调用方可传 flag，
        // 引擎每轮检查 isCancelled 后退出。
        let flag = cancel ?? CancelFlag()
        let r = await bridge { (done: @escaping (HotIndexResult?, Error?) -> Void) in
            // Kotlin 的 `() -> Boolean` 桥接成 Swift 的 `() -> KotlinBoolean`（K/N 的 Boolean 是
            // 装箱类型，不能直接返回 Swift Bool）。`SharedBoolean` 的 `initWithBool:` 在 Swift 侧
            // 映射为 `KotlinBoolean(bool:)` —— 依据是生成头 shared.h:141-144。
            registry.hotLibrary(categoryId: categoryId, topN: topN,
                                isCancelled: { KotlinBoolean(bool: flag.isCancelled) },
                                onProgress: { _, _ in },
                                completionHandler: { res, e in done(res, e) })
        }
        guard let res = r else { return [] }
        return cards(from: (res.books as? [Book]) ?? [])
    }

    // ================= B1：主播主页（数据全在 Kotlin，这里只转模型） =================
    struct AnchorProfileCard: Equatable {
        let uid: Int64
        let nickName: String
        let coverUrl: String
        let backgroundUrl: String
        let signature: String
        let description: String
        let fansCount: Int64
        let province: String
        let city: String
        let isVip: Bool
        let gender: Int
    }

    struct AnchorTrackItem: Identifiable, Equatable {
        let id: Int64
        let title: String
        let albumId: Int64
        let albumTitle: String
        let coverUrl: String
        let durationSec: Int64
        let playCount: Int64
        let createdAtMs: Int64
        let isPaid: Bool
    }

    struct AnchorAlbumItem: Identifiable, Equatable {
        let id: Int64
        let title: String
        let coverUrl: String
        let intro: String
        let trackCount: Int64
        let playCount: Int64
        let isFinished: Bool
        let payType: String
    }

    struct AnchorTracksPage: Equatable {
        let items: [AnchorTrackItem]
        let totalCount: Int64
        let page: Int
        let pageSize: Int
        let failed: Bool
    }

    struct AnchorAlbumsPage: Equatable {
        let items: [AnchorAlbumItem]
        let totalCount: Int64
        let page: Int
        let pageSize: Int
        let failed: Bool
    }

    /// 专辑 → 主播 uid（0 = 该专辑没有主播）
    static func anchorUidOfAlbum(albumId: Int64) async -> Int64 {
        let r = await bridge { (done: @escaping (KotlinLong?, Error?) -> Void) in
            registry.anchorUidOfAlbum(albumId: albumId, completionHandler: { v, e in done(v, e) })
        }
        return r?.int64Value ?? 0
    }

    static func anchorProfile(uid: Int64) async -> AnchorProfileCard? {
        let r = await bridge { (done: @escaping (AnchorProfile?, Error?) -> Void) in
            registry.anchorProfile(uid: uid, completionHandler: { p, e in done(p, e) })
        }
        guard let p = r else { return nil }
        return AnchorProfileCard(uid: p.uid, nickName: p.nickName, coverUrl: p.coverUrl,
                                 backgroundUrl: p.backgroundUrl, signature: p.signature,
                                 description: p.bio, fansCount: p.fansCount,
                                 province: p.province, city: p.city, isVip: p.isVip,
                                 gender: Int(p.gender))
    }

    static func anchorTracks(anchorId: Int64, page: Int, pageSize: Int = 10) async -> AnchorTracksPage? {
        let r = await bridge { (done: @escaping (AnchorTrackPage?, Error?) -> Void) in
            registry.anchorTracks(anchorId: anchorId, page: Int32(page), pageSize: Int32(pageSize),
                                  completionHandler: { p, e in done(p, e) })
        }
        guard let p = r else { return nil }
        let items: [AnchorTrackItem] = (p.tracks as? [AnchorTrack] ?? []).map {
            AnchorTrackItem(id: $0.trackId, title: $0.title, albumId: $0.albumId,
                            albumTitle: $0.albumTitle, coverUrl: $0.coverUrl,
                            durationSec: $0.durationSec, playCount: $0.playCount,
                            createdAtMs: $0.createdAtMs, isPaid: $0.isPaid)
        }
        return AnchorTracksPage(items: items, totalCount: p.totalCount,
                                page: Int(p.page), pageSize: Int(p.pageSize), failed: p.failed)
    }

    static func anchorAlbums(anchorId: Int64, page: Int, pageSize: Int = 10) async -> AnchorAlbumsPage? {
        let r = await bridge { (done: @escaping (AnchorAlbumPage?, Error?) -> Void) in
            registry.anchorAlbums(anchorId: anchorId, page: Int32(page), pageSize: Int32(pageSize),
                                  completionHandler: { p, e in done(p, e) })
        }
        guard let p = r else { return nil }
        let items: [AnchorAlbumItem] = (p.albums as? [AnchorAlbum] ?? []).map {
            AnchorAlbumItem(id: $0.albumId, title: $0.title, coverUrl: $0.coverUrl,
                            intro: $0.intro, trackCount: $0.trackCount,
                            playCount: $0.playCount, isFinished: $0.isFinished,
                            payType: $0.payType)
        }
        return AnchorAlbumsPage(items: items, totalCount: p.totalCount,
                                page: Int(p.page), pageSize: Int(p.pageSize), failed: p.failed)
    }

    // ================= A1：评论（ui-detail 的 ReviewSummary/ReviewItem 契约） =================
    struct ReviewTagChip: Identifiable, Equatable {
        let id: Int64
        let tag: String
        let count: Int64
    }

    struct ReviewSummary: Equatable {
        let score: Double        // 原始 0–1（UI 自己 ×10 显示 9.5）
        let totalNum: Int64
        let label: String
        let fiveStar: Double
        let fourStar: Double
        let threeStar: Double
        let twoStar: Double
        let oneStar: Double
        let tags: [ReviewTagChip]
    }

    struct ReviewItem: Identifiable, Equatable {
        let commentId: Int64
        let content: String
        let likes: Int64
        let nickname: String
        let avatarUrl: String
        let createdAtMs: Int64
        let replyCount: Int64
        let score: Int
        let isHighQuality: Bool
        let uid: Int64
        var id: Int64 { commentId }
    }

    struct ReviewPage: Equatable {
        let reviews: [ReviewItem]
        let totalCount: Int64
        let maxPageId: Int
        let page: Int
        let failed: Bool
        /// 【B5】列表被登录闸挡住（入口接口 ret=50）：UI 给真实登录入口
        let loginRequired: Bool
    }

    struct TrackCommentItem: Identifiable, Equatable {
        let id: Int64
        let content: String
        let likes: Int64
        let nickname: String
        let avatarUrl: String
        let createdAtMs: Int64
        let replyCount: Int64
        let uid: Int64
    }

    struct TrackCommentPage: Equatable {
        let comments: [TrackCommentItem]
        let totalCount: Int64
        let maxPageId: Int
        let page: Int
        let failed: Bool
    }

    /// 专辑评价摘要（分数/五星分布/推荐语）；拿不到返回 nil
    static func albumReviewSummary(albumId: Int64) async -> ReviewSummary? {
        let r = await bridge { (done: @escaping (XmAlbumCommentResult?, Error?) -> Void) in
            registry.albumComments(albumId: albumId, order: 1, page: 1, pageSize: 20,
                                   completionHandler: { res, e in done(res, e) })
        }
        guard let rating = r?.rating else { return nil }
        return ReviewSummary(score: rating.recommendScore,
                             totalNum: rating.diagram.validCount,
                             label: rating.label,
                             fiveStar: rating.diagram.fiveStar,
                             fourStar: rating.diagram.fourStar,
                             threeStar: rating.diagram.threeStar,
                             twoStar: rating.diagram.twoStar,
                             oneStar: rating.diagram.oneStar,
                             tags: (rating.tags as? [XmReviewTag] ?? []).map {
                                 ReviewTagChip(id: $0.id, tag: $0.tag, count: $0.count)
                             })
    }

    /// 专辑评论一页；newest=true → order=1（最新），false → order=2（最热）
    static func albumReviews(albumId: Int64, pageId: Int, newest: Bool = false) async -> ReviewPage? {
        let r = await bridge { (done: @escaping (XmAlbumCommentResult?, Error?) -> Void) in
            registry.albumComments(albumId: albumId,
                                   order: newest ? 1 : 2,
                                   page: Int32(pageId),
                                   pageSize: 20,
                                   completionHandler: { res, e in done(res, e) })
        }
        guard let page = r?.page else { return nil }
        let loginRequired = r?.loginRequired ?? false
        let items: [ReviewItem] = (page.comments as? [XmComment] ?? []).map {
            ReviewItem(commentId: $0.id, content: $0.content,
                       likes: Int64($0.likes), nickname: $0.userName,
                       avatarUrl: $0.avatarUrl, createdAtMs: $0.createdAtMs,
                       replyCount: Int64($0.replies), score: Int($0.score),
                       isHighQuality: $0.isHighQuality, uid: $0.uid)
        }
        return ReviewPage(reviews: items, totalCount: page.totalCount,
                          maxPageId: Int(page.maxPageId), page: Int(page.pageId), failed: page.failed,
                          loginRequired: loginRequired)
    }

    /// 单集评论一页
    static func trackComments(trackId: Int64, pageId: Int) async -> TrackCommentPage? {
        let r = await bridge { (done: @escaping (XmCommentPage?, Error?) -> Void) in
            registry.trackComments(trackId: trackId, page: Int32(pageId), pageSize: 20,
                                   completionHandler: { res, e in done(res, e) })
        }
        guard let page = r else { return nil }
        let items: [TrackCommentItem] = (page.comments as? [XmComment] ?? []).map {
            TrackCommentItem(id: $0.id, content: $0.content, likes: Int64($0.likes),
                             nickname: $0.userName, avatarUrl: $0.avatarUrl,
                             createdAtMs: $0.createdAtMs, replyCount: Int64($0.replies),
                             uid: $0.uid)
        }
        return TrackCommentPage(comments: items, totalCount: page.totalCount,
                                maxPageId: Int(page.maxPageId), page: Int(page.pageId), failed: page.failed)
    }

    /// 主播的其他作品（A4）：失败/超时/空都是 []，UI 按「少于 2 本不显示」处理。
    static func anchorOtherAlbums(albumId: Int64) async -> [BookCard] {
        guard albumId > 0 else { return [] }
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping ([Book]?, Error?) -> Void) in
                registry.anchorOtherAlbums(albumId: albumId, completionHandler: { list, _ in done(list, nil) })
            }
        }
        guard let list = r else { return [] }
        return cards(from: list)
    }

    /// 单本补全：mobile/v1/album/info（扁平对象、播放量 playTimes）
    static func albumInfo(albumId: Int64) async -> BookCard? {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: (@escaping (Book?, Error?) -> Void)) in
                registry.albumInfo(albumId: albumId, completionHandler: { b, e in done(b, e) })
            }
        }
        guard let b = r else { return nil }
        return card(from: b)
    }

    // 【Q2】服务端到深度上限会回 **total=0 / maxPageId=1** 的空页，那个 0 不可信。
    // 这里缓存「上一次成功页的 total」，空页时用它判断「是不是撞上限了」，而不是当成「就这些了」。
    private static let totalLock = NSLock()
    private static var lastTotals: [String: Int64] = [:]

    /// 缓存 key：**模式 + 分类 + 页大小**。
    /// 以前少插值（所有分类共用 "(categoryId)-(pageSize)" 一个字面量），而且没有模式前缀 ——
    /// v2 筛选和 search 排序共用同一个 key 会互相污染 total，深页判定跟着错。
    private static func totalKey(_ mode: String, _ categoryId: Int64, _ pageSize: Int) -> String {
        "\(mode)-\(categoryId)-\(pageSize)"
    }

    private static func rememberTotal(_ mode: String, _ categoryId: Int64, _ pageSize: Int, _ total: Int64) {
        guard total > 0 else { return }
        totalLock.lock(); defer { totalLock.unlock() }
        lastTotals[totalKey(mode, categoryId, pageSize)] = total
    }

    private static func lastKnownTotal(_ mode: String, _ categoryId: Int64, _ pageSize: Int) -> Int64 {
        totalLock.lock(); defer { totalLock.unlock() }
        return lastTotals[totalKey(mode, categoryId, pageSize)] ?? 0
    }

    /// 页面模型统一装配：total / maxPage / hasMore / capped（区分「真到底」与「被上限截断」）
    private static func albumPage(from p: XmAlbumPageV2?, mode: String, categoryId: Int64, page: Int,
                                  pageSize: Int, hardMaxPage: Int) -> AlbumPage {
        guard let got = p else {
            // 桥接 nil/异常 = 失败：maxPage=0，让 UI 的分页判据（page<maxPage）自然停下
            var out = AlbumPage(categoryId: categoryId, page: page, maxPage: 0, total: 0, books: [])
            out.failed = true
            return out
        }
        if got.failed {
            var out = AlbumPage(categoryId: categoryId, page: page, maxPage: 0, total: 0, books: [])
            out.failed = true
            return out
        }
        let books = (got.books as? [Book]) ?? []
        let badges = (got.badges as? [XmAlbumBadge]) ?? []
        var badgeById: [Int64: XmAlbumBadge] = [:]
        for b in badges { badgeById[b.albumId] = b }
        let cards: [BookCard] = cards(from: books).map { c in
            var out = c
            if let b = badgeById[c.albumId] {
                out.albumSubscriptValue = Int(b.subscriptValue)
                out.albumSubscriptURL = b.subscriptUrl
                out.vipFreeType = Int(b.vipFreeType)
                out.priceTypeEnum = Int(b.priceType)
                out.serialState = Int(b.serialState)
                out.score = b.score
            }
            if out.tracks == 0 { out.tracks = Int(c.trackCount) }
            if out.nickname.isEmpty { out.nickname = c.narrator }
            return out
        }
        let size = max(1, pageSize)
        let rawTotal = Int(got.totalCount)
        if rawTotal > 0 {
            rememberTotal(mode, categoryId, size, got.totalCount)
        }
        let known = lastKnownTotal(mode, categoryId, size)
        // 空页 + 之前见过更大的 total = **撞到服务端深度上限**，不是「没有更多了」
        let depthLimited = cards.isEmpty && page > 1 && known > Int64(page * size)
        let effectiveTotal = rawTotal > 0 ? rawTotal : Int(known)
        let serverMax = effectiveTotal > 0 ? max(1, Int(ceil(Double(effectiveTotal) / Double(size)))) : 1
        let maxPage = depthLimited ? page : min(hardMaxPage, serverMax)
        let hasMore = !depthLimited && page < maxPage && !cards.isEmpty
        let capped = depthLimited || (page >= hardMaxPage && effectiveTotal > page * size)
        var out = AlbumPage(categoryId: categoryId, page: page, maxPage: maxPage,
                            total: Int64(effectiveTotal), books: cards)
        out.hasMore = hasMore
        out.capped = capped
        return out
    }

    /// 分类页运营位：queryCategoryPageData cardId=138（引擎 URL 已强制 device+version，最多 9 个）。
    static func categoryBanners(categoryId: Int64) async -> [CategoryBannerItem] {
        let r = await withTimeout(seconds: discoverTimeoutSeconds) {
            await bridge { (done: @escaping ([XmCategoryBanner]?, Error?) -> Void) in
                registry.categoryBanners(categoryId: categoryId,
                                         completionHandler: { list, e in done(list, e) })
            }
        }
        return (r ?? []).map {
            CategoryBannerItem(id: $0.id, title: $0.title, subtitle: $0.subtitle,
                               imageUrl: $0.imageUrl, landingPage: $0.landingPage)
        }
    }

    /// 分类下的专辑。sort：1 = 热门（播放量），其余取值见引擎 XimalayaDiscover。
    /// 失败返回空页（maxPage = 0，books 空）。
    /// 按源取分类页（酷我用真正的分类接口与 total；喜马沿用旧路径）。
    static func categoryAlbums(sourceId: String, categoryId: Int64, page: Int,
                               pageSize: Int = 20, sort: Int) async -> AlbumPage {
        guard sourceId == "kuwo" else {
            return await categoryAlbums(categoryId: categoryId, page: page, sort: sort)
        }
        let flag = CancelFlag()
        let r = await withTimeout(seconds: discoverTimeoutSeconds, cancel: flag) {
            await bridge { (done: @escaping (XmAlbumPage?, Error?) -> Void) in
                registry.categoryAlbumsBySource(sourceId: sourceId, categoryId: categoryId,
                                                page: Int32(page), pageSize: Int32(pageSize),
                                                sort: Int32(sort), cancel: flag,
                                                completionHandler: { p, e in done(p, e) })
            }
        }
        guard let r else { return AlbumPage(categoryId: categoryId, page: page, maxPage: 0, total: 0, books: []) }
        return AlbumPage(categoryId: r.categoryId, page: Int(r.page), maxPage: Int(r.maxPage),
                         total: r.total, books: cards(from: r.books))
    }

    static func categoryAlbums(categoryId: Int64, page: Int, sort: Int) async -> AlbumPage {
        await categoryAlbumsChecked(categoryId: categoryId, page: page, sort: sort).page
    }

    /// 【包 F】带失败标记的分类页（首页用）：failed = true 表示桥接报错 / 12s 超时 / 调用方取消，
    /// 与「接口正常返回、这一页本来就没有书」区分开 —— 首页靠它决定要不要给重试入口。
    static func categoryAlbumsChecked(categoryId: Int64, page: Int, sort: Int) async -> (page: AlbumPage, failed: Bool) {
        // 超时即取消：到点让引擎中止这一页，释放限速锁
        let flag = CancelFlag()
        let r = await withTimeout(seconds: discoverTimeoutSeconds, cancel: flag) {
            await bridge { (done: @escaping (XmAlbumPage?, Error?) -> Void) in
                registry.categoryAlbums(categoryId: categoryId, page: Int32(page), sort: Int32(sort), cancel: flag,
                                        completionHandler: { p, e in done(p, e) })
            }
        }
        guard let got = r else {
            return (AlbumPage(categoryId: categoryId, page: page, maxPage: 0, total: 0, books: []), true)
        }
        return (AlbumPage(categoryId: got.categoryId, page: Int(got.page), maxPage: Int(got.maxPage),
                          total: got.total, books: cards(from: got.books)), false)
    }

    private static func cards(from books: [Book]) -> [BookCard] {
        books.map(card(from:))
    }


    // ==================== WebView 嗅探（JS 渲染站兜底） ====================

    /// 引擎拿不到直链时的最后一级：用 WKWebView 打开播放页，
    /// 五路 hook 抓真实媒体 URL（vbus / ting15 这类 JS 渲染站靠它）。
    /// 失败返回 nil，不猜地址。
    static func sniffAudio(pageUrl: String, timeoutMs: Int = 20_000) async -> String? {
        do {
            return try await WebViewSniffer.shared.sniff(url: pageUrl, timeoutMs: timeoutMs)
        } catch {
            return nil
        }
    }


    /// 构造一个只有 URL 的 ExtractedAudio（嗅探兜底用）
    static func makeAudio(url: String) -> ExtractedAudio? {
        ExtractedAudio(url: url, headers: [:], expiresInSeconds: 0)
    }

    /// 兜底 UA：模板站/嗅探出来的直链经常「裸请求 403」，带一个桌面 UA 就能过。
    /// 只在引擎没给 User-Agent 时补，绝不覆盖引擎已经算好的那个。
    static let fallbackUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    /// 复制一份 ExtractedAudio 并补上缺省 UA。
    /// 不能让调用方直接写 SharedBridge.ExtractedAudio(...)：那是 framework 里
    /// shared 模块顶层的类型，只有本文件（唯一 import shared 的文件）能看见；
    /// Views/Engine 层写全名会报 type 'SharedBridge' has no member 'ExtractedAudio'（已在 CI 实测）。
    static func audioWithDefaultUA(_ a: ExtractedAudio) -> ExtractedAudio {
        ExtractedAudio(url: a.url, headers: withDefaultUA(a.headers),
                       expiresInSeconds: a.expiresInSeconds)
    }

    /// 给一份 headers 补上缺省的 UA（返回新字典）
    static func withDefaultUA(_ headers: [String: String]) -> [String: String] {
        if headers.keys.contains(where: { $0.lowercased() == "user-agent" }) { return headers }
        var h = headers
        h["User-Agent"] = fallbackUA
        return h
    }


    /// 续播回退（V7）：判定与钳制在引擎纯函数 ResumeRules 里，这里只做转发。
    /// 白名单只允许本文件 import shared，其它 Swift 文件必须经这里。
    /// 深链接解析（W3）：纯逻辑在引擎 DeepLinkParser 里，这里只做转发。
    /// 白名单只允许本文件 import shared，其它 Swift 文件必须经这里。
    /// 返回 nil = 不认识这个 URL（不猜、不 fallback）。
    struct DeepLinkResult {
        let host: String
        let albumId: Int64
        let trackId: Int64
        let source: String
        let categoryId: Int64
        let query: String
    }

    static func parseDeepLink(_ raw: String) -> DeepLinkResult? {
        guard let link = DeepLinkParser.shared.parse(raw: raw) else { return nil }
        return DeepLinkResult(host: link.host,
                              albumId: link.albumId,
                              trackId: link.trackId,
                              source: link.source,
                              categoryId: link.categoryId,
                              query: link.query)
    }

    static func resumeOffset(lastPositionMs: Int64, updatedAtMs: Int64,
                             nowMs: Int64, rewindSeconds: Int) -> Int64 {
        ResumeRules.shared.resumeOffset(lastPositionMs: lastPositionMs,
                                        updatedAtMs: updatedAtMs,
                                        nowMs: nowMs,
                                        rewindSeconds: Int32(rewindSeconds))
    }
}
