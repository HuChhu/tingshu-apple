import Foundation

/// 本地持久化：播放进度 / 书架收藏 / 最近播放。
/// 用 UserDefaults + JSON，不引第三方依赖。
/// 键名带前缀 dsh.tingshu. 便于排查与清理。
/// 跨源唯一标识（修复 UI-04：以前只拿 bookUrl 当主键，不同源的同一本书会串车）。
/// 取值优先级：albumId > 0 用它，否则退回 bookUrl。sourceId 永远参与，保证跨源隔离。
struct BookKey: Hashable, Codable {
    let sourceId: String
    let albumId: Int64
    let bookUrl: String

    init(sourceId: String, albumId: Int64, bookUrl: String) {
        self.sourceId = sourceId
        self.albumId = albumId
        self.bookUrl = bookUrl
    }

    /// 存储用字符串键。
    /// 必须 sourceId + bookUrl + albumId 三者都参与：
    /// 只取 albumId 会让「不同站恰好同 albumId」的两本书共用进度/倍速/收藏；
    /// 不给 albumId 又会让「同一本书不同 URL 形态」分裂成两条记录。
    var id: String {
        sourceId + ":" + String(albumId) + ":" + bookUrl
    }
}

enum LocalStore {

    // MARK: - 播放进度

    struct Progress: Codable {
        let bookUrl: String
        /// 用哪个源播的（旧数据缺字段时回落 ximalaya-open）
        var sourceId: String = "ximalaya-open"
        /// 专辑 ID（>0 时与 sourceId 一起构成唯一键）
        var albumId: Int64 = 0

        var bookKey: BookKey { BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl) }

        let title: String
        let trackId: Int64
        let episodeTitle: String
        let positionMs: Int64
        let durationMs: Int64
        let updatedAt: Date

        var fraction: Double {
            guard durationMs > 0 else { return 0 }
            return min(1.0, Double(positionMs) / Double(durationMs))
        }

        /// 旧数据没有 sourceId / albumId，必须 decodeIfPresent 才不会整条丢
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bookUrl = try c.decode(String.self, forKey: .bookUrl)
            title = try c.decode(String.self, forKey: .title)
            trackId = try c.decode(Int64.self, forKey: .trackId)
            episodeTitle = try c.decode(String.self, forKey: .episodeTitle)
            positionMs = try c.decode(Int64.self, forKey: .positionMs)
            durationMs = try c.decode(Int64.self, forKey: .durationMs)
            updatedAt = try c.decode(Date.self, forKey: .updatedAt)
            // 历史数据里的 sourceId 可能是：空串、历史 UUID（a6f3c1de-...）或短 id。
            // 前两种都不是合法源 key，续播会直接取不到地址 —— 统一归一成 ximalaya-open。
            let raw = try c.decodeIfPresent(String.self, forKey: .sourceId) ?? ""
            sourceId = Self.normalizeSourceId(raw)
            albumId = try c.decodeIfPresent(Int64.self, forKey: .albumId) ?? 0
        }

        /// 把历史上的脏 sourceId 归一成合法 key。
        /// 只知道三种脏值：空串、UUID 形态（含 "-" 且长度 36）、以及未来可能的新名字。
        static func normalizeSourceId(_ raw: String) -> String {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { return "ximalaya-open" }
            if s.count == 36, s.filter({ $0 == "-" }).count == 4 { return "ximalaya" }
            return s
        }

        init(bookUrl: String, title: String, trackId: Int64, episodeTitle: String,
             positionMs: Int64, durationMs: Int64, updatedAt: Date,
             sourceId: String = "ximalaya-open", albumId: Int64 = 0) {
            self.bookUrl = bookUrl; self.title = title; self.trackId = trackId
            self.episodeTitle = episodeTitle; self.positionMs = positionMs
            self.durationMs = durationMs; self.updatedAt = updatedAt
            self.sourceId = sourceId; self.albumId = albumId
        }
    }

    private static let progressKey = "dsh.tingshu.progress"
    private static let favoriteKey = "dsh.tingshu.favorites"
    private static let recentKey = "dsh.tingshu.recent"
    private static let maxRecent = 20

    private static let decoder = JSONDecoder()
    private static let encoder = JSONEncoder()

    // MARK: - 进度（按 bookUrl 存，一本一条）

    static func saveProgress(_ p: Progress) {
        var all = loadProgress()
        // 只写新键。旧键（裸 bookUrl）在读取时做一次迁移，不再双写 ——
        // 双写会导致同一本书换源后出现两条进度、各自覆盖，续播位置错乱。
        all[p.bookKey.id] = p
        if let data = try? encoder.encode(all) {
            UserDefaults.standard.set(data, forKey: progressKey)
        }
    }

    static func loadProgress() -> [String: Progress] {
        guard let data = UserDefaults.standard.data(forKey: progressKey),
              let dict = try? decoder.decode([String: Progress].self, from: data) else { return [:] }
        return dict
    }

    /// 按 BookKey 读（跨源正确）
    static func progress(for key: BookKey) -> Progress? {
        let all = loadProgress()
        if let p = all[key.id] { return p }
        // 【v1.4.9】不再按「旧 bookUrl 键」迁移。
        // 旧键不带 albumId 与 sourceId，无法判断属于哪本书 —— 按它迁移会把
        // 「不同源同 albumId」的书串到一起（播错书比丢一次续播点更糟）。
        // 旧数据留着不动，用户下次播放会写新键。
        return nil
    }

    static func progress(for bookUrl: String) -> Progress? {
        loadProgress()[bookUrl]
    }

    // MARK: - 收藏

    struct Favorite: Codable, Identifiable {
        /// 兼容旧 id（旧数据没有 sourceId 时等价于 bookUrl）
        var id: String { bookKey.id }
        var bookKey: BookKey { BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl) }
        let bookUrl: String
        let title: String
        let author: String
        let coverUrl: String
        let albumId: Int64
        let addedAt: Date
        /// 收藏时用的源（多源支持；旧数据缺字段时回落 ximalaya-open）
        let sourceId: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bookUrl = try c.decode(String.self, forKey: .bookUrl)
            title = try c.decode(String.self, forKey: .title)
            author = try c.decode(String.self, forKey: .author)
            coverUrl = try c.decode(String.self, forKey: .coverUrl)
            albumId = try c.decode(Int64.self, forKey: .albumId)
            addedAt = try c.decode(Date.self, forKey: .addedAt)
            // 一次算完：先按 URL 反推旧版本「猜」出来的源，再赋值（sourceId 是 let，只能赋一次）
            let rawSource = try c.decodeIfPresent(String.self, forKey: .sourceId) ?? "ximalaya-open"
            sourceId = LocalStore.forProgress(bookUrl: bookUrl, raw: rawSource)
        }
        init(bookUrl: String, title: String, author: String, coverUrl: String, albumId: Int64, addedAt: Date, sourceId: String) {
            self.bookUrl = bookUrl; self.title = title; self.author = author
            self.coverUrl = coverUrl; self.albumId = albumId
            self.addedAt = addedAt; self.sourceId = sourceId
        }
    }

    /// 从历史记录里反推来源：旧版本的 sourceId 是「猜」的（一律 ximalaya / ximalaya-open），
    /// 但 bookUrl / episodeUrl 里往往还留着真实域名。能认出来就纠正，认不出就保持原值。
    /// 这是「历史里那本模板站的书点开还是播不了」的补丁。
    static func inferSourceId(current: String, bookUrl: String, episodeUrl: String = "") -> String {
        // 已经是明确的非喜马拉雅源，不动
        let known = ["kuwo", "netease", "bilibili", "qingting"]
        if known.contains(current) { return current }
        let hay = (bookUrl + " " + episodeUrl).lowercased()
        if hay.contains("kuwo.cn") || hay.hasPrefix("kuwo://") { return "kuwo" }
        // netease 的 bookUrl 是 netease://song/{id}，没有 .com 域名可匹配 —— 补前缀判断
        if hay.hasPrefix("netease://") { return "netease" }
        if hay.contains("126.net") || hay.contains("163.com") { return "netease" }
        if hay.contains("bilibili") || hay.contains("bilivideo") { return "bilibili" }
        if hay.contains("qtfm.cn") || hay.contains("qingting") { return "qingting" }
        // 模板站：bookUrl 是普通网页地址（http://xxx.com/ting/123.html）。
        // 喜马拉雅是 /album/{id} 或 ximalaya.com —— 命中这些就保持原值。
        if hay.contains("ximalaya") || hay.contains("/album/") { return current }
        // 普通网页地址（模板站）：bookUrl 既不是 /album/ 也不含 ximalaya。
        // 但模板站的 key 是站名（qmtsw / ting954…），不是域名，无法从 URL 反查，
        // 所以保持原值不动 —— 上层取不到详情时会给出准确文案，而不是静默播错书。
        return current
    }

    /// 收藏：没有 episodeUrl，只用 bookUrl 反推。
    static func forProgress(bookUrl: String, raw: String) -> String {
        let normalized = Progress.normalizeSourceId(raw)
        // 已经明确是模板站（bookUrl 是网页而非 /album/）就别动
        return LocalStore.inferSourceId(current: normalized, bookUrl: bookUrl)
    }

    /// 最近播放：bookUrl + episodeUrl 一起反推。
    static func forRecent(bookUrl: String, episodeUrl: String, raw: String) -> String {
        let normalized = Progress.normalizeSourceId(raw)
        return LocalStore.inferSourceId(current: normalized, bookUrl: bookUrl, episodeUrl: episodeUrl)
    }

    /// 收藏表的读-改-写锁：toggleFavorite / isFavorite 在主线程，backfillFavorite 还会被 FavCoverFix 在后台调；
    /// 两边都是「读整表 → 改一条 → 写整表」，不加锁会互相覆盖掉对方刚写的那条
    private static let favoriteLock = NSLock()

    static func loadFavorites() -> [Favorite] {
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        return loadFavoritesLocked()
    }

    /// 不加锁的读：只给已经持有 favoriteLock 的写路径用（NSLock 不可重入，持锁时别再调 loadFavorites）
    private static func loadFavoritesLocked() -> [Favorite] {
        guard let data = UserDefaults.standard.data(forKey: favoriteKey),
              let list = try? decoder.decode([Favorite].self, from: data) else { return [] }
        return list
    }

    @discardableResult
    static func toggleFavorite(
        bookUrl: String, title: String, author: String,
        coverUrl: String, albumId: Int64,
        sourceId: String = "ximalaya"
    ) -> Bool {
        let probe = BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl)
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        if let i = list.firstIndex(where: { $0.bookKey == probe }) {
            list.remove(at: i)
            persist(list, favoriteKey)
            return false
        }
        list.insert(Favorite(
            bookUrl: bookUrl, title: title, author: author,
            coverUrl: coverUrl, albumId: albumId,
            addedAt: Date(), sourceId: sourceId), at: 0)
        persist(list, favoriteKey)
        return true
    }

    static func isFavorite(_ bookUrl: String) -> Bool {
        loadFavorites().contains { $0.bookUrl == bookUrl }
    }

    /// 按 BookKey 判重（跨源隔离）
    static func isFavorite(sourceId: String, albumId: Int64, bookUrl: String) -> Bool {
        let probe = BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl)
        return loadFavorites().contains { $0.bookKey == probe }
    }

    /// 【2026-11-29】收藏封面回填：详情页拿到真封面/主播后，把收藏列表里同一本书的空字段补上。
    /// 场景：从「继续收听」或占位卡进详情再收藏时，卡上没有封面和主播，
    /// 收藏页那一格就是空白书壳（用户反馈「海报在外面加载不出来」）。
    /// 同一本书的口径：bookUrl 相同，或 sourceId + albumId 相同（albumId > 0）。
    /// 只补空字段，已有的不覆盖；没有要补的就不写盘。
    /// 注意：Favorite 只有标题/主播/封面三个可补的字段，没有集数/播放量，所以补不了那两项。
    /// 返回是否真的改了。
    @discardableResult
    static func backfillFavorite(card: SharedBridge.BookCard, sourceId: String) -> Bool {
        // 和 toggleFavorite 共用一把锁：后台回填（FavCoverFix）与主线程取消收藏同时发生时不丢写
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        guard let i = list.firstIndex(where: { f in
            f.bookUrl == card.bookUrl || (card.albumId > 0 && f.albumId == card.albumId && f.sourceId == sourceId)
        }) else {
            return false
        }
        let old = list[i]
        let newTitle = old.title.isEmpty ? card.title : old.title
        let newAuthor = old.author.isEmpty ? card.author : old.author
        let newCover = old.coverUrl.isEmpty ? card.coverUrl : old.coverUrl
        guard newTitle != old.title || newAuthor != old.author || newCover != old.coverUrl else {
            return false
        }
        list[i] = Favorite(bookUrl: old.bookUrl, title: newTitle, author: newAuthor,
                           coverUrl: newCover, albumId: old.albumId, addedAt: old.addedAt,
                           sourceId: old.sourceId)
        persist(list, favoriteKey)
        return true
    }

    // MARK: - 最近播放

    struct Recent: Codable, Identifiable {
        // 带 sourceId：不同源同 bookUrl 同 trackId 的书不能互相覆盖历史
        var id: String { sourceId + ":" + bookUrl + "#" + String(trackId) }
        let bookUrl: String
        let bookTitle: String
        let trackId: Int64
        let episodeTitle: String
        let playedAt: Date
        /// 用哪个源播的（多源支持；旧记录没有此字段时默认 ximalaya-open）
        let sourceId: String
        /// 该集的原始页面/音频地址（P1-07：模板集的 trackId 是数字，不能当 URL 用）
        let episodeUrl: String
        /// 封面（首页「继续收听」展示用）
        var coverUrl: String = ""

        private enum CodingKeys: String, CodingKey {
            case bookUrl, bookTitle, trackId, episodeTitle, playedAt, sourceId, episodeUrl, coverUrl
        }

        /// 兼容旧数据：缺 sourceId 字段时不崩，回落到喜马拉雅免登录源
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            bookUrl = try c.decode(String.self, forKey: .bookUrl)
            bookTitle = try c.decode(String.self, forKey: .bookTitle)
            trackId = try c.decode(Int64.self, forKey: .trackId)
            episodeTitle = try c.decode(String.self, forKey: .episodeTitle)
            playedAt = try c.decode(Date.self, forKey: .playedAt)
            episodeUrl = try c.decodeIfPresent(String.self, forKey: .episodeUrl) ?? ""
            let rawSource = try c.decodeIfPresent(String.self, forKey: .sourceId) ?? ""
            // 旧版本的 sourceId 是猜的；用 bookUrl / episodeUrl 里的域名把它纠正回来
            sourceId = LocalStore.forRecent(bookUrl: bookUrl, episodeUrl: episodeUrl, raw: rawSource)
            coverUrl = try c.decodeIfPresent(String.self, forKey: .coverUrl) ?? ""
        }
        init(bookUrl: String, bookTitle: String, trackId: Int64, episodeTitle: String, playedAt: Date, sourceId: String, episodeUrl: String = "", coverUrl: String = "") {
            self.coverUrl = coverUrl
            self.bookUrl = bookUrl; self.bookTitle = bookTitle
            self.trackId = trackId; self.episodeTitle = episodeTitle
            self.playedAt = playedAt; self.sourceId = sourceId; self.episodeUrl = episodeUrl
        }

        // 显式编码：字段里有 let 也有 var（coverUrl 有默认值），
        // 手写 init(from:) 之后让编译器再合成 encode(to:) 容易踩对称性问题，
        // 这里两边都写死，键名与上面 decode 调用一一对应。
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(bookUrl, forKey: .bookUrl)
            try c.encode(bookTitle, forKey: .bookTitle)
            try c.encode(trackId, forKey: .trackId)
            try c.encode(episodeTitle, forKey: .episodeTitle)
            try c.encode(playedAt, forKey: .playedAt)
            try c.encode(sourceId, forKey: .sourceId)
            try c.encode(episodeUrl, forKey: .episodeUrl)
            try c.encode(coverUrl, forKey: .coverUrl)
        }
    }

    static func pushRecent(_ r: Recent) {
        var list = loadRecent().filter { $0.id != r.id }
        list.insert(r, at: 0)
        if list.count > maxRecent { list = Array(list.prefix(maxRecent)) }
        persist(list, recentKey)
    }

    static func loadRecent() -> [Recent] {
        guard let data = UserDefaults.standard.data(forKey: recentKey),
              let list = try? decoder.decode([Recent].self, from: data) else { return [] }
        return list
    }

    static func clearRecent() { UserDefaults.standard.removeObject(forKey: recentKey) }

    /// 删一条最近记录（历史页左滑删除）。id 是 bookUrl#trackId，与 pushRecent 去重口径一致。
    static func removeRecent(id: String) {
        var list = loadRecent()
        list.removeAll { $0.id == id }
        persist(list, recentKey)
    }

    /// 从最近记录还原「播放要用的那一集」。
    /// P1-07：优先用记录的 episodeUrl（模板集的 trackId 是数字，当 URL 会 ParseFailed）；
    /// 老记录没有 episodeUrl 时，登录版可以用纯数字 trackId，其余退到专辑页。
    /// 以前这段判断在 ShelfView 里抄了一份、MineView/HomeView 直接用空 URL，
    /// 结果「书架能续播、历史/首页点了没反应」——统一收到这里，Views 只调它。
    static func recentEpisode(_ r: Recent) -> SharedBridge.EpisodeRow {
        let input: String
        if !r.episodeUrl.isEmpty {
            input = r.episodeUrl
        } else if r.sourceId == "ximalaya", r.trackId > 0 {
            input = String(r.trackId)
        } else {
            input = r.bookUrl
        }
        return SharedBridge.episodeRow(title: r.episodeTitle, trackId: r.trackId,
                                       index: 1, durationMs: 0,
                                       coverUrl: r.coverUrl, url: input)
    }

    /// 从最近记录还原书卡（封面与 albumId 都要带上，否则锁屏没有封面）
    static func recentBook(_ r: Recent) -> SharedBridge.BookCard {
        SharedBridge.BookCard(bookUrl: r.bookUrl, title: r.bookTitle, author: "",
                              coverUrl: r.coverUrl, albumId: SharedBridge.albumId(from: r.bookUrl),
                              trackCount: 0, playCount: 0, isFinished: nil,
                              // 续播必须记住当初是哪个源播的，否则换源就取不到地址
                              sourceId: r.sourceId)
    }

    // MARK: - 缓存目录统计（「缓存管理」页用）
    //
    // AudioCache 把文件按 bookUrl 哈希分目录存，目录名是哈希，界面上没法直接显示。
    // 这里用收藏/最近/进度里记过的 bookUrl 反查哈希，能把目录还原成书名；
    // 反查不到的（比如已取消收藏的书）归到「其他专辑」，仍可统计与删除。

    struct CacheEntry: Identifiable {
        let id: String          // 目录名（AudioCache.stableName）
        let bookUrl: String     // 反查到的 bookUrl；反查不到时为空
        let title: String
        let bytes: Int64
        let files: Int
    }

    /// 已知 bookUrl 的全集（收藏 + 最近播放 + 播放进度）
    static func knownBookUrls() -> [(bookUrl: String, title: String)] {
        var seen = Set<String>()
        var out: [(String, String)] = []
        for f in loadFavorites() where seen.insert(f.bookUrl).inserted {
            out.append((f.bookUrl, f.title))
        }
        for r in loadRecent() where seen.insert(r.bookUrl).inserted {
            out.append((r.bookUrl, r.bookTitle))
        }
        for (_, p) in loadProgress() where seen.insert(p.bookUrl).inserted {
            out.append((p.bookUrl, p.title))
        }
        return out
    }

    // MARK: - 清理

    static func clearAll() {
        [progressKey, favoriteKey, recentKey].forEach {
            UserDefaults.standard.removeObject(forKey: $0)
        }
    }

    // MARK: - 播放偏好（对应安卓设置页第 7/8 项）

    /// 专辑维度的播放配置（对标摸鱼听书每本书独立记住倍速/跳过片头）。
    /// 空白专辑（没设置过）返回 nil，播放器就回落全局默认。
    struct AlbumPlayback: Codable {
        var speed: Double = 1.0
        var skipIntroSec: Int = 0
        var skipOutroSec: Int = 0
        var reverseOrder: Bool = false
        var volumeGainDb: Double = 0
        /// 记录时间，用于排障与「最近改过」排序
        var updatedAt: Date = Date()
    }

    private static let albumPlaybackKey = "albumPlayback.v1"

    static func loadAlbumPlaybacks() -> [String: AlbumPlayback] {
        guard let data = UserDefaults.standard.data(forKey: albumPlaybackKey),
              let map = try? Self.decoder.decode([String: AlbumPlayback].self, from: data) else { return [:] }
        return map
    }

    static func albumPlayback(for key: BookKey) -> AlbumPlayback? {
        loadAlbumPlaybacks()[key.id]
    }

    static func saveAlbumPlayback(_ value: AlbumPlayback, for key: BookKey) {
        var map = loadAlbumPlaybacks()
        var v = value
        v.updatedAt = Date()
        map[key.id] = v
        if let data = try? Self.encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: albumPlaybackKey)
        }
    }

    static func clearAlbumPlayback(for key: BookKey) {
        var map = loadAlbumPlaybacks()
        map.removeValue(forKey: key.id)
        if let data = try? encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: albumPlaybackKey)
        }
    }

    struct PlayPrefs: Codable {
        /// 快进快退秒数（安卓默认 10，重启生效）
        var seekSeconds: Int = 10
        /// 恢复播放时后退几秒，0=关闭（安卓默认 0）
        var resumeRewindSeconds: Int = 0
        /// 进入播放页自动播放（安卓默认关）
        var autoPlayOnOpen: Bool = false
        /// 跳过无声部分（安卓默认关）
        var skipSilence: Bool = false
        /// 忽略其它 App 音频焦点（普通模式：接电话仍暂停）
        var ignoreAudioFocus: Bool = false

        // ===== v1.3.0 新增：全局默认值 + 作用域开关（对标摸鱼 is_global_*）=====

        /// 全局默认倍速
        var defaultSpeed: Double = 1.0
        /// true = 所有专辑都用全局倍速，忽略专辑自己的设置
        var useGlobalSpeed: Bool = true
        /// 全局默认跳过片头（秒）
        var defaultSkipIntroSec: Int = 0
        /// 全局默认跳过片尾（秒）
        var defaultSkipOutroSec: Int = 0
        /// true = 跳过片头片尾用全局值
        var useGlobalSkip: Bool = true
        /// true = 音量增益用全局值
        var useGlobalVolume: Bool = true
        /// 全局音量增益（dB，-12 ~ +12）
        var volumeGainDb: Double = 0

        // ===== 睡眠定时 =====

        /// 重启 App 后按上次设置重新定时
        var sleepAutoEnable: Bool = false
        /// 上次「按时间」的分钟数
        var sleepLastMinutes: Int = 30
        /// 上次「按章节」的章节数
        var sleepLastChapters: Int = 3

        /// 旧数据没有这些新键，必须手写 decode 兜底
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            seekSeconds = try c.decodeIfPresent(Int.self, forKey: .seekSeconds) ?? 10
            resumeRewindSeconds = try c.decodeIfPresent(Int.self, forKey: .resumeRewindSeconds) ?? 0
            autoPlayOnOpen = try c.decodeIfPresent(Bool.self, forKey: .autoPlayOnOpen) ?? false
            skipSilence = try c.decodeIfPresent(Bool.self, forKey: .skipSilence) ?? false
            ignoreAudioFocus = try c.decodeIfPresent(Bool.self, forKey: .ignoreAudioFocus) ?? false
            defaultSpeed = try c.decodeIfPresent(Double.self, forKey: .defaultSpeed) ?? 1.0
            useGlobalSpeed = try c.decodeIfPresent(Bool.self, forKey: .useGlobalSpeed) ?? true
            defaultSkipIntroSec = try c.decodeIfPresent(Int.self, forKey: .defaultSkipIntroSec) ?? 0
            defaultSkipOutroSec = try c.decodeIfPresent(Int.self, forKey: .defaultSkipOutroSec) ?? 0
            useGlobalSkip = try c.decodeIfPresent(Bool.self, forKey: .useGlobalSkip) ?? true
            useGlobalVolume = try c.decodeIfPresent(Bool.self, forKey: .useGlobalVolume) ?? true
            volumeGainDb = try c.decodeIfPresent(Double.self, forKey: .volumeGainDb) ?? 0
            sleepAutoEnable = try c.decodeIfPresent(Bool.self, forKey: .sleepAutoEnable) ?? false
            sleepLastMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepLastMinutes) ?? 30
            sleepLastChapters = try c.decodeIfPresent(Int.self, forKey: .sleepLastChapters) ?? 3
        }

        init() {}
    }

    /// 解析某本书最终生效的播放参数（专辑值 > 全局默认）
    static func effective(for key: BookKey, prefs: PlayPrefs) -> AlbumPlayback {
        let album = albumPlayback(for: key)
        var out = AlbumPlayback()
        // 夹紧到合法区间：AVPlayer 收到 rate <= 0 或 NaN 会出问题，这是搜索书闪退的高危点
        let rawSpeed = prefs.useGlobalSpeed ? prefs.defaultSpeed : (album?.speed ?? prefs.defaultSpeed)
        out.speed = rawSpeed.isFinite ? min(3.0, max(0.5, rawSpeed)) : 1.0
        out.skipIntroSec = max(0, prefs.useGlobalSkip ? prefs.defaultSkipIntroSec : (album?.skipIntroSec ?? 0))
        out.skipOutroSec = max(0, prefs.useGlobalSkip ? prefs.defaultSkipOutroSec : (album?.skipOutroSec ?? 0))
        let rawGain = prefs.useGlobalVolume ? prefs.volumeGainDb : (album?.volumeGainDb ?? 0)
        out.volumeGainDb = rawGain.isFinite ? min(12, max(-12, rawGain)) : 0
        out.reverseOrder = album?.reverseOrder ?? false
        return out
    }

    private static let playPrefsKey = "dsh.tingshu.playPrefs"

    static func loadPlayPrefs() -> PlayPrefs {
        guard let data = UserDefaults.standard.data(forKey: playPrefsKey),
              let p = try? decoder.decode(PlayPrefs.self, from: data) else {
            return PlayPrefs()
        }
        return p
    }

    /// 跳过片头/片尾是否走全局（true=用全局默认值，false=用本专辑专属配置）
    static func setUseGlobalSkip(_ on: Bool) {
        var p = loadPlayPrefs()
        p.useGlobalSkip = on
        savePlayPrefs(p)
    }

    /// 写全局跳过秒数（面板里勾了「应用全局跳过」时生效）
    static func setGlobalSkip(intro: Int, outro: Int) {
        var p = loadPlayPrefs()
        p.defaultSkipIntroSec = max(0, min(600, intro))
        p.defaultSkipOutroSec = max(0, min(600, outro))
        savePlayPrefs(p)
    }
    static func savePlayPrefs(_ p: PlayPrefs) {
        if let data = try? encoder.encode(p) {
            UserDefaults.standard.set(data, forKey: playPrefsKey)
        }
    }

    private static func persist<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? encoder.encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
