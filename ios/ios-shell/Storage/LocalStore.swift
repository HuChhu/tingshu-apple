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

/// 播放模式（播放页工具条那枚按钮的四种状态）。
///
/// 存在 LocalStore.AlbumPlayback 里，和 reverseOrder 同一份按专辑存档：
/// 两者决定的都是「下一集是谁」，放一起才不会有「这本书倒序 / 那本书正序但模式串了」。
/// PlayPrefs 是全局单份、没有按专辑覆盖的开关，所以不往它里面加字段。
enum PlayMode: String, CaseIterable, Codable {
    /// 顺序：播完进下一集，到全书末尾停
    case sequential
    /// 单集循环：只重复当前这一集（自动连播与锁屏「下一集」都不进下一集）
    case single
    /// 列表循环：播完进下一集，末集回到首集
    case listLoop
    /// 随机：从已加载的集里抽，可沿历史回退
    case shuffle

    /// 工具条按钮点一次的切换顺序：顺序 → 单集 → 列表 → 随机 → 顺序
    var next: PlayMode {
        switch self {
        case .sequential: return .single
        case .single: return .listLoop
        case .listLoop: return .shuffle
        case .shuffle: return .sequential
        }
    }

    /// 容错解码：将来版本新增模式后，旧版本读到未知值也不该让**整份**专辑配置解码失败。
    /// loadAlbumPlaybacks() 是 all-or-nothing 的 —— 一个坏值会连累所有书的倍速/跳过设置，
    /// 所以未知值一律按顺序播处理，而不是抛错。
    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = PlayMode(rawValue: raw) ?? .sequential
    }
}

/// B7 容错解码：整表 `try? decoder.decode([...])` 是 all-or-nothing ——
/// 任何一条坏记录都会让整张表读成空，下一次写入再把空表落盘，用户数据永久丢失。
/// 这里先走整表快路径（兼容现有数据），失败后把顶层 JSON 拆成单条逐个解码：
/// 坏条目跳过、好条目保留。纯函数，不读不写 UserDefaults，由调用方持锁后调用。
private enum StoreDecode {

    /// 数组型表（收藏 / 最近 / 下载 / 书签 / 关注 / 不感兴趣）。
    static func array<T: Decodable>(_ type: T.Type, from data: Data, key: String) -> [T] {
        var ignored = false
        return array(type, from: data, key: key, salvaged: &ignored)
    }

    /// 同上的带标记版本：`salvaged == true` 表示整表解码失败、结果来自逐条抢救。
    /// 读路径据此跳过「一次性迁移」写盘 —— 抢救结果只能等下一次正常写入落盘。
    static func array<T: Decodable>(_ type: T.Type, from data: Data, key: String,
                                    salvaged: inout Bool) -> [T] {
        salvaged = false
        let decoder = JSONDecoder()
        // 快路径：正常数据一次解码，行为和以前完全一致。
        if let whole = try? decoder.decode([T].self, from: data) { return whole }
        salvaged = true
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            CrashLog.write("STORE", "decode failed key=\(key) reason=unparseable")
            return []
        }
        guard let array = raw as? [Any] else {
            CrashLog.write("STORE", "decode failed key=\(key) reason=top-level-not-array")
            return []
        }
        var kept: [T] = []
        var dropped = 0
        kept.reserveCapacity(array.count)
        for element in array {
            guard let itemData = try? JSONSerialization.data(withJSONObject: element, options: [.fragmentsAllowed]),
                  let decoded = try? decoder.decode(T.self, from: itemData) else {
                dropped += 1
                continue
            }
            kept.append(decoded)
        }
        CrashLog.write("STORE", "decode salvaged key=\(key) kept=\(kept.count) dropped=\(dropped)")
        return kept
    }

    /// 字典型表（进度 / 单书播放配置 / 下载附加信息 / 播放队列）。
    static func dict<T: Decodable>(_ type: T.Type, from data: Data, key: String) -> [String: T] {
        var ignored = false
        return dict(type, from: data, key: key, salvaged: &ignored)
    }

    /// 同上的带标记版本（旧 key 迁移前用它判断整表是否真的干净解出）。
    static func dict<T: Decodable>(_ type: T.Type, from data: Data, key: String,
                                   salvaged: inout Bool) -> [String: T] {
        salvaged = false
        let decoder = JSONDecoder()
        if let whole = try? decoder.decode([String: T].self, from: data) { return whole }
        salvaged = true
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            CrashLog.write("STORE", "decode failed key=\(key) reason=unparseable")
            return [:]
        }
        guard let object = raw as? [String: Any] else {
            CrashLog.write("STORE", "decode failed key=\(key) reason=top-level-not-dict")
            return [:]
        }
        var kept: [String: T] = [:]
        var dropped = 0
        for (k, value) in object {
            guard let itemData = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
                  let decoded = try? decoder.decode(T.self, from: itemData) else {
                dropped += 1
                continue
            }
            kept[k] = decoded
        }
        CrashLog.write("STORE", "decode salvaged key=\(key) kept=\(kept.count) dropped=\(dropped)")
        return kept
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
    /// 最近播放条数上限。按书去重后一条 = 一本书（不是一集），30 条就是 30 本不同的书，
    /// 列表比「同一本书刷掉 20 条」值钱得多。
    private static let maxRecent = 30
    /// 「最近播放按书去重」的一次性迁移标记位（见 migrateRecentDedupLocked）。
    private static let recentDedupedKey = "dsh.tingshu.recentDeduped.v1"

    /// JSONEncoder / JSONDecoder **都不是线程安全的**，而本文件每张表各有一把独立的锁
    /// （进度 / 收藏 / 不感兴趣 / 最近 / 听书统计 / 下载 / 下载附加信息 / 书签 / 关注）。共用同一份实例等于
    /// 「两把锁互不排斥地同时 encode」，典型踩法：下载回调在后台线程写 DownloadRecord，
    /// 主线程同时在写书签。
    /// 改成每次新建：开销在微秒级（真正贵的是编解码本身），换的是「不存在共享可变状态」。
    private static var decoder: JSONDecoder { JSONDecoder() }
    private static var encoder: JSONEncoder { JSONEncoder() }

    // MARK: - 进度（按 bookUrl 存，一本一条）

    /// 进度表的读-改-写锁。
    /// 播放中每 5 秒落一次进度（Player.saveProgress），备份恢复（mergeProgress）与自动快照
    /// （后台队列读整表）也会碰这张表；写路径都是「读整表 → 改一条 → 写整表」，
    /// 不加锁会互相覆盖（刚听的进度消失 / 恢复进来的进度被回滚）。
    private static let progressLock = NSLock()
    /// 进度条数上限：超出按 updatedAt 丢最旧的。
    /// 不设上限的话这张表随听过的书无限增长，而每次落进度都要「全量解码 → 改一条 → 全量编码」，
    /// 表越大每 5 秒那一刀越贵。
    private static let maxProgress = 500
    /// 进度的内存缓存（受 progressLock 保护）：第一次读才解码 UserDefaults，之后读写都只碰这份字典。
    /// 没有它的话，播放中每 5 秒那一刀仍然是「主线程全量解码 500 本 → 改 1 条 → 全量编码写盘」。
    private static var progressCache: [String: Progress]?
    /// 缓存比磁盘新（有改动还没落盘）。
    private static var progressDirty = false
    /// 每次改缓存 +1。IO 块写完时只有「代次没变」才清 dirty：
    /// 写盘期间又有新进度进来的话 dirty 留着，后面排队的块（或 flushProgressSync）会把它带上。
    private static var progressGeneration: UInt64 = 0
    /// 进度写盘的串行 IO 队列：编码 + UserDefaults.set 都不占主线程；串行保证后写覆盖先写。
    private static let progressIOQueue = DispatchQueue(
        label: "com.dsh.tingshu.progress", qos: .utility)

    static func saveProgress(_ p: Progress) {
        progressLock.lock()
        var all = loadProgressLocked()
        // 只写新键。旧键（裸 bookUrl）在读取时做一次迁移，不再双写 ——
        // 双写会导致同一本书换源后出现两条进度、各自覆盖，续播位置错乱。
        all[p.bookKey.id] = p
        all = cappedProgress(all, keeping: p.bookKey.id)
        markProgressDirtyLocked(all)
        progressLock.unlock()
        scheduleProgressWrite()
    }

    static func loadProgress() -> [String: Progress] {
        progressLock.lock()
        defer { progressLock.unlock() }
        return loadProgressLocked()
    }

    /// 不加锁的读：只给已经持有 progressLock 的写路径用（NSLock 不可重入，持锁时别再调 loadProgress）
    private static func loadProgressLocked() -> [String: Progress] {
        if let cached = progressCache { return cached }
        var dict: [String: Progress] = [:]
        if let data = UserDefaults.standard.data(forKey: progressKey) {
            dict = StoreDecode.dict(Progress.self, from: data, key: progressKey)
        }
        // 读不到按空表缓存；整表解不开时 StoreDecode 已逐条抢救。这份 blob 在下次写入前不会变，
        // 没必要每 5 秒重解一遍。
        progressCache = dict
        return dict
    }

    /// 锁内调用：把改完的整表交回缓存，并标记「该落盘了」。
    private static func markProgressDirtyLocked(_ all: [String: Progress]) {
        progressCache = all
        progressDirty = true
        progressGeneration &+= 1
    }

    private static func scheduleProgressWrite() {
        progressIOQueue.async { writeProgressNow() }
    }

    /// 只在 progressIOQueue 上跑：取缓存快照 → 编码 → 写盘。调用方不持 progressLock。
    private static func writeProgressNow() {
        progressLock.lock()
        guard progressDirty, let all = progressCache else { progressLock.unlock(); return }
        let generation = progressGeneration
        progressLock.unlock()
        // 编码失败就留着 dirty：下一次落进度或 flushProgressSync 会再试。
        guard let data = try? encoder.encode(all) else { return }
        progressLock.lock()
        if progressGeneration == generation { progressDirty = false }
        progressLock.unlock()
        UserDefaults.standard.set(data, forKey: progressKey)
    }

    /// 同步刷一次进度（didEnterBackground / willTerminate 用）：把还没落盘的缓存写进 UserDefaults。
    /// 调用方会等 IO 队列排空 —— 编码几百条进度是毫秒级，换的是「系统挂起前一定落地」。
    /// 只能在 progressIOQueue 以外的线程调（主线程 / autoQueue 都行）。
    static func flushProgressSync() {
        progressIOQueue.sync { writeProgressNow() }
    }

    /// 超上限时按 updatedAt 丢最旧的。`keeping` 是这次刚写进去的键：它不会被自己这次写入淘汰
    /// （调用方传进来的 updatedAt 可能是旧的，比如补记一条历史进度）。
    private static func cappedProgress(_ all: [String: Progress], keeping key: String? = nil) -> [String: Progress] {
        guard all.count > maxProgress else { return all }
        if let key, let pinned = all[key] {
            var rest = all
            rest.removeValue(forKey: key)
            let newest = rest.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(maxProgress - 1)
            var out = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
            out[key] = pinned
            return out
        }
        let newest = all.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(maxProgress)
        return Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }

    /// B3 备份恢复：合并进度（同 key 取 updatedAt 较新；不删本地、不覆盖较新的本机进度）
    @discardableResult
    static func mergeProgress(_ incoming: [String: Progress]) -> (added: Int, updated: Int) {
        progressLock.lock()
        var all = loadProgressLocked()
        var added = 0, updated = 0
        for (k, p) in incoming {
            if let old = all[k] {
                if p.updatedAt > old.updatedAt { all[k] = p; updated += 1 }
            } else {
                all[k] = p; added += 1
            }
        }
        let changed = added + updated > 0
        if changed { markProgressDirtyLocked(cappedProgress(all)) }
        progressLock.unlock()
        if changed { scheduleProgressWrite() }
        return (added, updated)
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
        let all = loadProgress()
        if let p = all[bookUrl] { return p }
        // 兼容旧调用：键是 sourceId:albumId:bookUrl，按 bookUrl 后缀取最新一条
        return all.filter { $0.key.hasSuffix(":" + bookUrl) }
            .values.max(by: { $0.updatedAt < $1.updatedAt })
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
        guard let data = UserDefaults.standard.data(forKey: favoriteKey) else { return [] }
        return StoreDecode.array(Favorite.self, from: data, key: favoriteKey)
    }

    /// B3 备份恢复：合并收藏（同 bookKey 保留本机，不覆盖；返回新增/跳过）
    @discardableResult
    static func mergeFavorites(_ incoming: [Favorite]) -> (added: Int, skipped: Int) {
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        var keys = Set(list.map { $0.bookKey.id })
        var added = 0, skipped = 0
        for f in incoming {
            let k = f.bookKey.id
            if keys.contains(k) { skipped += 1; continue }
            list.append(f)
            keys.insert(k)
            added += 1
        }
        if added > 0 {
            // 按收藏时间倒序，和 toggleFavorite 的「新收藏在最前」一致
            list.sort { $0.addedAt > $1.addedAt }
            persist(list, favoriteKey)
        }
        return (added, skipped)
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

    /// 取消收藏（幂等）：只删不增。书架左滑用 —— 不能用 toggleFavorite 兜底，
    /// 因为 5 秒撤销窗口内用户可能在别处重新收藏，toggle 会把「取消」反变成「收藏」。
    /// 与 toggleFavorite 共用 favoriteLock；本来就不在收藏表里就什么都不写。
    @discardableResult
    static func removeFavorite(bookUrl: String, albumId: Int64, sourceId: String) -> Bool {
        let probe = BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl)
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        let before = list.count
        list.removeAll { $0.bookKey == probe }
        guard list.count != before else { return false }
        persist(list, favoriteKey)
        return true
    }

    /// 撤销「取消收藏」：把原记录（含原 addedAt）按原索引插回，收藏顺序不因一次撤销而改变。
    /// 已经在收藏表里就什么都不写（幂等）。
    @discardableResult
    static func restoreFavorite(_ favorite: Favorite, at index: Int) -> Bool {
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        guard !list.contains(where: { $0.bookKey == favorite.bookKey }) else { return false }
        list.insert(favorite, at: min(max(0, index), list.count))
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

    // MARK: - 不感兴趣（O3，2026-12-11）

    /// 「不感兴趣」集合：只存 albumId —— BooksTagged 的 id 与喜马拉雅 albumId 同源，
    /// 情绪书单过滤和口味扣分都按它对齐（docs/audit/discover-2026-12-11.md §3.3 的口径）。
    ///
    /// 与收藏完全同构：**独立 key + 独立锁**，读整表 / 改一条 / 写整表。
    /// 刻意不塞进 favorites、也不给 Favorite 加字段：老存档没有这个键时
    /// `data(forKey:)` 直接返回 nil → 空集合，其它 key 的解码路径一行都不用动。
    private static let dislikeKey = "dsh.tingshu.dislike.v1"
    /// 上限 300 条（审计 §3.3）：数组头部最新，超出丢尾部最旧
    private static let dislikeCap = 300
    private static let dislikeLock = NSLock()

    static func loadDislikedAlbums() -> Set<Int64> {
        dislikeLock.lock()
        defer { dislikeLock.unlock() }
        return Set(loadDislikedLocked())
    }

    /// 不加锁的读：只给已持有 dislikeLock 的写路径用（NSLock 不可重入，持锁时别再调 loadDislikedAlbums）
    private static func loadDislikedLocked() -> [Int64] {
        guard let data = UserDefaults.standard.data(forKey: dislikeKey) else { return [] }
        return StoreDecode.array(Int64.self, from: data, key: dislikeKey)
    }

    /// 写入一条。幂等：长按连点、或撤销条把两次操作合并成一条，都不会写重复。
    static func addDislikedAlbum(_ albumId: Int64) {
        // albumId = 0 是跨源对不上的书（见 Progress.albumId 的默认值），写进去也匹配不到任何标签
        guard albumId > 0 else { return }
        dislikeLock.lock()
        defer { dislikeLock.unlock() }
        var list = loadDislikedLocked()
        guard !list.contains(albumId) else { return }
        list.insert(albumId, at: 0)
        if list.count > dislikeCap { list.removeLast(list.count - dislikeCap) }
        persist(list, dislikeKey)
    }

    /// 删掉一条（撤销用）。本来就不在表里就什么都不写 —— 撤销可能发生在 commit 之前。
    static func removeDislikedAlbum(_ albumId: Int64) {
        dislikeLock.lock()
        defer { dislikeLock.unlock() }
        var list = loadDislikedLocked()
        let before = list.count
        list.removeAll { $0 == albumId }
        if list.count != before { persist(list, dislikeKey) }
    }

    /// 清空整个「不感兴趣」集合（「重置推荐口味」用）。集合本来就空就什么都不写。
    static func clearDislikedAlbums() {
        dislikeLock.lock()
        defer { dislikeLock.unlock() }
        guard !loadDislikedLocked().isEmpty else { return }
        // 显式 [Int64]()：persist 是泛型函数，空字面量推不出元素类型（CI 报 type 'Any' cannot conform to 'Encodable'）
        persist([Int64](), dislikeKey)
    }

    /// 封面地址是否「看起来能用」：空串、占位串、相对路径、明显假域名都算坏。
    /// 用户反馈的「收藏里有书但没海报」多数不是空串，而是搜索卡带了一个 404 / 占位地址，
    /// 旧逻辑只补空串，所以这种坏地址永远补不上。
    static func isCoverUsable(_ url: String) -> Bool {
        let s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count > 8 else { return false }
        if s.contains("<") || s.contains(">") { return false }
        let lower = s.lowercased()
        if lower.contains("placeholder") || lower.contains("dummyimage") { return false }
        // 【2026-12-01 判据收口】「能不能加载」只由 Layout.coverURL 回答：
        // 它负责补 scheme、百分号编码、协议相对、xmcdn 缩略，绝对地址校验也在那里。
        // 这里如果自己再写一套归一化，必然出现「判据说坏、加载器能显示」或反过来的分裂
        //（ui-detail 复查应修-1/建议-1：空格/中文被误杀，a.b/c 这类垃圾串被误放行）。
        guard let u = Layout.coverURL(s), let host = u.host?.lowercased(), host.contains(".") else { return false }
        let badHosts = ["placehold.co", "placehold.it", "via.placeholder.com",
                        "example.com", "example.org", "example.net", "localhost"]
        return !badHosts.contains(host)
    }

    /// 【2026-11-29】收藏封面回填：详情页拿到真封面/主播后，把收藏列表里同一本书的空字段补上。
    /// 场景：从「继续收听」或占位卡进详情再收藏时，卡上没有封面和主播，
    /// 收藏页那一格就是空白书壳（用户反馈「海报在外面加载不出来」）。
    /// 同一本书的口径：bookUrl 相同，或 sourceId + albumId 相同（albumId > 0）。
    /// 只补空字段，已有的不覆盖；没有要补的就不写盘。
    /// 注意：Favorite 只有标题/主播/封面三个可补的字段，没有集数/播放量，所以补不了那两项。
    /// 返回是否真的改了。
    @discardableResult
    static func backfillFavorite(card: SharedBridge.BookCard, sourceId: String,
                                 replaceCover: Bool = false) -> Bool {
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
        let incoming = card.coverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let oldUsable = isCoverUsable(old.coverUrl)
        let incomingUsable = isCoverUsable(incoming)
        let newCover: String
        if old.coverUrl.isEmpty {
            // 空字段只写「看起来能用」的地址，绝不再把占位串写进去
            newCover = incomingUsable ? incoming : old.coverUrl
        } else if replaceCover && !oldUsable && incomingUsable {
            // 只替换坏地址；用户原本能显示的封面不因为详情返回了另一个地址就被换掉
            newCover = incoming
        } else {
            newCover = old.coverUrl
        }
        guard newTitle != old.title || newAuthor != old.author || newCover != old.coverUrl else {
            return false
        }
        list[i] = Favorite(bookUrl: old.bookUrl, title: newTitle, author: newAuthor,
                           coverUrl: newCover, albumId: old.albumId, addedAt: old.addedAt,
                           sourceId: old.sourceId)
        persist(list, favoriteKey)
        return true
    }

    /// 封面「加载失败」后的强制回修（2026-12-01）。
    ///
    /// 为什么不复用 backfillFavorite：它只替换「空/看起来坏」的地址，而这次用户遇到的
    /// 是**看起来完全合法、实际 404/403** 的地址 —— 判据永远猜不到网络结果。
    /// 只有列表真的加载失败（PosterThumb 拿到 nil）才走这里，用详情接口的权威封面覆盖。
    @discardableResult
    static func forceFavoriteCover(bookUrl: String, sourceId: String, coverUrl: String) -> Bool {
        let incoming = coverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !incoming.isEmpty, !incoming.contains("<"), !incoming.contains(">") else { return false }
        favoriteLock.lock()
        defer { favoriteLock.unlock() }
        var list = loadFavoritesLocked()
        guard let i = list.firstIndex(where: { $0.bookUrl == bookUrl && ($0.sourceId == sourceId || $0.sourceId.isEmpty) }) else {
            return false
        }
        let old = list[i]
        guard old.coverUrl != incoming else { return false }
        list[i] = Favorite(bookUrl: old.bookUrl, title: old.title, author: old.author,
                           coverUrl: incoming, albumId: old.albumId, addedAt: old.addedAt,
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

    // MARK: - 听书统计（三款 App 都有；我们之前完全没有）

    /// 累计听书时长。只由播放器真实前进的秒数累加（每秒最多 2 秒），暂停/缓冲不计。
    struct ListeningStats: Codable, Equatable {
        var totalMs: Int64 = 0
        /// key = yyyy-MM-dd（本地时区）
        var dailyMs: [String: Int64] = [:]
        var lastPlayedAt: Date? = nil

        var todayMs: Int64 {
            dailyMs[LocalStore.dayKey(for: Date())] ?? 0
        }
    }

    private static let listeningStatsKey = "dsh.tingshu.listeningStats.v1"

    static func dayKey(for date: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func loadListeningStats() -> ListeningStats {
        guard let data = UserDefaults.standard.data(forKey: listeningStatsKey),
              let s = try? decoder.decode(ListeningStats.self, from: data) else {
            return ListeningStats()
        }
        return s
    }

    // MARK: - 听书统计（内存累积 + 节流落盘）

    /// 累积中的统计。播放器每秒调一次 addListeningTime，
    /// 以前每次都「全量 decode → 改 → 全量 encode → UserDefaults.set」，
    /// 也就是**每秒一次全量读写**（Player 的 1Hz ticker 驱动）。这纯粹是白烧 CPU 和电。
    /// 现在改成：内存里累加，最多每 15 秒或收到 flush 信号时落一次盘。
    /// 崩溃最多丢 15 秒的统计（统计不是进度，丢这点无所谓；进度是另一条路径，5 秒节流 + 强制落盘）。
    private static var pendingStats: ListeningStats?
    private static var pendingSince: Date?
    private static var lastFlushAt: Date = .distantPast
    private static let statsFlushInterval: TimeInterval = 15
    private static let statsLock = NSLock()

    /// 记一段真实播放时长。单次调用自带 2 秒上限：定时器漏 tick / App 回前台不能一次补几小时。
    static func addListeningTime(seconds: Double, at date: Date = Date()) {
        let clamped = max(0, min(2.0, seconds))
        let delta = Int64(clamped * 1000)
        guard delta > 0 else { return }

        statsLock.lock()
        var s = pendingStats ?? loadListeningStats()
        s.totalMs += delta
        s.dailyMs[dayKey(for: date), default: 0] += delta
        s.lastPlayedAt = date
        pendingStats = s
        let shouldFlush = Date().timeIntervalSince(lastFlushAt) >= statsFlushInterval
        statsLock.unlock()

        if shouldFlush { flushListeningStats() }
    }

    /// 把累积的统计写盘。暂停 / 进后台 / 退出时调一次即可（不调也只丢最近 15 秒）。
    /// 读-改-写全程持 statsLock：以前是「取出 pending → 放锁 → 写 UserDefaults」，
    /// 与 mergeListeningStats（持锁读旧值再写）撞在一起时，落盘会把刚合并进来的统计盖掉。
    static func flushListeningStats() {
        statsLock.lock()
        defer { statsLock.unlock() }
        guard var s = pendingStats else { return }
        pendingStats = nil
        lastFlushAt = Date()

        // 只保留最近 400 天，别让 UserDefaults 无限长（key 是 yyyy-MM-dd，字典序即时间序）
        if s.dailyMs.count > 400 {
            let keep = Set(s.dailyMs.keys.sorted().suffix(400))
            s.dailyMs = s.dailyMs.filter { keep.contains($0.key) }
        }
        if let data = try? encoder.encode(s) {
            UserDefaults.standard.set(data, forKey: listeningStatsKey)
        }
    }

    /// 最近 N 天（旧→新），缺的日期补 0。days 夹到 1...90。
    static func lastNDays(_ stats: ListeningStats, days: Int,
                          now: Date = Date()) -> [(day: String, ms: Int64)] {
        let count = min(90, max(1, days))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return (0..<count).reversed().map { offset in
            let d = cal.date(byAdding: .day, value: -offset, to: now) ?? now
            let key = dayKey(for: d)
            return (key, stats.dailyMs[key] ?? 0)
        }
    }

    /// 最近 7 天（旧→新）：lastNDays 的薄包装，对外签名保持不变
    static func last7Days(_ stats: ListeningStats, now: Date = Date()) -> [(day: String, ms: Int64)] {
        lastNDays(stats, days: 7, now: now)
    }

    /// 清空收听统计。
    /// 【2026-12-11 补】以前只 `removeObject`：既不持 `statsLock`，也不清 `pendingStats` ——
    /// 内存里还没落盘的那 15 秒累积下一次 flush 会把刚清掉的统计**写回来**（清了个寂寞）。
    /// 现在持锁删键 + 清空 pending + 把 lastFlushAt 推到现在（清空后不该立刻又被判成「该落盘」）。
    static func clearListeningStats() {
        statsLock.lock()
        defer { statsLock.unlock() }
        pendingStats = nil
        lastFlushAt = Date()
        UserDefaults.standard.removeObject(forKey: listeningStatsKey)
    }

    /// B3 备份恢复：合并听书时长。返回是否有变化。
    ///
    /// 口径：按天取并集、同一天取较大值（两台设备各记了同一天，取大不取和 ——
    /// 加起来会把同一段收听算两遍）；totalMs 取较大值；lastPlayedAt 取较新。
    @discardableResult
    static func mergeListeningStats(_ incoming: ListeningStats) -> Bool {
        statsLock.lock()
        defer { statsLock.unlock() }
        // 内存里还有没落盘的累积时以它为基底：否则下一次 flush 会拿合并前的旧值把结果盖掉
        var local = pendingStats ?? loadListeningStats()
        var changed = false
        if incoming.totalMs > local.totalMs { local.totalMs = incoming.totalMs; changed = true }
        for (day, ms) in incoming.dailyMs where ms > (local.dailyMs[day] ?? 0) {
            local.dailyMs[day] = ms; changed = true
        }
        if let t = incoming.lastPlayedAt, t > (local.lastPlayedAt ?? .distantPast) {
            local.lastPlayedAt = t; changed = true
        }
        guard changed else { return false }
        // 只保留最近 400 天（与 flushListeningStats 同一口径）
        if local.dailyMs.count > 400 {
            let keep = Set(local.dailyMs.keys.sorted().suffix(400))
            local.dailyMs = local.dailyMs.filter { keep.contains($0.key) }
        }
        if pendingStats != nil { pendingStats = local }
        if let data = try? encoder.encode(local) {
            UserDefaults.standard.set(data, forKey: listeningStatsKey)
        }
        return true
    }

    /// 「2 小时 13 分」这种人类可读时长
    static func humanDuration(_ ms: Int64) -> String {
        let totalMin = ms / 60_000
        if totalMin < 1 { return ms > 0 ? "不到 1 分钟" : "0 分钟" }
        let h = totalMin / 60
        let m = totalMin % 60
        if h <= 0 { return "\(m) 分钟" }
        return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
    }

    // MARK: - 搜索历史（三款 App 都有；我们之前完全没有）

    private static let searchHistoryKey = "dsh.tingshu.searchHistory.v1"
    /// 【发现页审计 P21】旧 key（没有 `dsh.tingshu.` 前缀，2026-12-11 之前一直在用）：
    /// 读不到新 key 时回落读它，读到后写回新 key 并删掉旧 key —— 一次性迁移，老用户历史不丢。
    private static let legacySearchHistoryKey = "searchHistory.v1"
    private static let maxSearchHistory = 12
    /// 搜索历史表的读-改-写锁。
    /// 搜索页在主线程推词/删词（读整表 → 改一条 → 写整表），后台快照 / 口味打分同时读整表，
    /// 而读路径还带「旧 key 迁移」写盘 —— 不加锁会互相覆盖（刚搜的词消失）。
    private static let searchHistoryLock = NSLock()

    static func loadSearchHistory() -> [String] {
        searchHistoryLock.lock()
        defer { searchHistoryLock.unlock() }
        return loadSearchHistoryLocked()
    }

    /// 不加锁的读（含旧 key 迁移）：只给已经持有 searchHistoryLock 的写路径用（NSLock 不可重入）
    private static func loadSearchHistoryLocked() -> [String] {
        let d = UserDefaults.standard
        if let list = d.stringArray(forKey: searchHistoryKey) { return list }
        guard let legacy = d.stringArray(forKey: legacySearchHistoryKey), !legacy.isEmpty else { return [] }
        d.set(legacy, forKey: searchHistoryKey)
        d.removeObject(forKey: legacySearchHistoryKey)
        CrashLog.write("STORE", "migrated searchHistory key")
        return legacy
    }

    /// 记一条搜索词：去重、置顶、截断到 12 条。空白/超长的不记
    static func pushSearchHistory(_ kw: String) {
        let t = kw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 60 else { return }
        searchHistoryLock.lock()
        defer { searchHistoryLock.unlock() }
        var list = loadSearchHistoryLocked().filter { $0 != t }
        list.insert(t, at: 0)
        if list.count > maxSearchHistory { list = Array(list.prefix(maxSearchHistory)) }
        UserDefaults.standard.set(list, forKey: searchHistoryKey)
    }

    static func removeSearchHistory(_ kw: String) {
        searchHistoryLock.lock()
        defer { searchHistoryLock.unlock() }
        let list = loadSearchHistoryLocked().filter { $0 != kw }
        UserDefaults.standard.set(list, forKey: searchHistoryKey)
    }

    static func clearSearchHistory() {
        searchHistoryLock.lock()
        defer { searchHistoryLock.unlock() }
        UserDefaults.standard.removeObject(forKey: searchHistoryKey)
        // 【2.7.1】旧 key 也要删：新 key 读不到时 loadSearchHistoryLocked 会回落读旧 key，
        // 只删新 key 的话，清完历史一打开又从旧 key 迁移回来了（清了个寂寞）。
        UserDefaults.standard.removeObject(forKey: legacySearchHistoryKey)
    }

    /// 按书去重的分组键。
    /// · bookUrl 非空 → 一本书 = sourceId + bookUrl（跨源同名书不合并）。
    /// · bookUrl 为空串 → 退化成按 `Recent.id`（含 trackId）分组：没有书地址的几条记录
    ///   各占一行，绝不会因为「都是空串」被误并成一条。
    /// 两种键各带一个不会互相撞的前缀。
    private static func recentGroupKey(_ r: Recent) -> String {
        r.bookUrl.isEmpty ? "T" + r.id : "B" + r.sourceId + ":" + r.bookUrl
    }

    /// 按书去重：每组只留 playedAt 最新的一条（同分取先出现的那条），顺序保持原样。
    /// 只删重复项 —— 每组必有且只有一条留下来。
    private static func dedupeRecentByBook(_ list: [Recent]) -> [Recent] {
        var newestAt: [String: Date] = [:]   // 组键 → 该组最新 playedAt
        var winner: [String: Int] = [:]      // 组键 → 最新那一条的下标
        for (i, r) in list.enumerated() {
            let key = recentGroupKey(r)
            if let cur = newestAt[key], cur >= r.playedAt { continue }
            newestAt[key] = r.playedAt
            winner[key] = i
        }
        var out: [Recent] = []
        out.reserveCapacity(winner.count)
        for (i, r) in list.enumerated() {
            guard let w = winner[recentGroupKey(r)], w == i else { continue }
            out.append(r)
        }
        return out
    }

    static func pushRecent(_ r: Recent) {
        recentLock.lock()
        defer { recentLock.unlock() }
        // 按书去重：同一 sourceId + bookUrl 的旧记录全删（bookUrl 为空时退化成按 id），
        // 新播的这条置顶 —— 从第 1 集听到第 10 集，「最近」里这本书只剩第 10 集。
        let key = recentGroupKey(r)
        var list = loadRecentLocked().filter { recentGroupKey($0) != key }
        list.insert(r, at: 0)
        if list.count > maxRecent { list = Array(list.prefix(maxRecent)) }
        persist(list, recentKey)
    }

    /// B3 备份恢复：合并最近播放（同 id 取 playedAt 较新；按书去重；按时间倒序；保留上限）
    @discardableResult
    static func mergeRecent(_ incoming: [Recent]) -> (added: Int, updated: Int) {
        recentLock.lock()
        defer { recentLock.unlock() }
        var byId: [String: Recent] = [:]
        for r in loadRecentLocked() { byId[r.id] = r }
        var added = 0, updated = 0
        for r in incoming {
            if let old = byId[r.id] {
                if r.playedAt > old.playedAt { byId[r.id] = r; updated += 1 }
            } else {
                byId[r.id] = r; added += 1
            }
        }
        // 老备份里同一本书有多集 → 同样按书去重，免得一次恢复把同一本书的多集又带回来
        var merged = dedupeRecentByBook(Array(byId.values)).sorted { $0.playedAt > $1.playedAt }
        if merged.count > maxRecent { merged = Array(merged.prefix(maxRecent)) }
        persist(merged, recentKey)
        return (added, updated)
    }

    /// 【build195】播放历史封面回填：老记录里 coverUrl 是空串（当时还没记封面），
    /// 书架「最近」和首页「继续收听」就只能显示占位书壳。
    /// 口径：同 bookUrl + 同 sourceId，只补空的 coverUrl，不动其它字段。
    @discardableResult
    static func backfillRecentCover(card: SharedBridge.BookCard, sourceId: String,
                                    replaceCover: Bool = false) -> Bool {
        let incoming = card.coverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !incoming.isEmpty else { return false }
        recentLock.lock()
        defer { recentLock.unlock() }
        var list = loadRecentLocked()
        var changed = false
        for i in list.indices {
            guard list[i].bookUrl == card.bookUrl, list[i].sourceId == sourceId else { continue }
            let old = list[i].coverUrl
            let oldUsable = isCoverUsable(old)
            let incomingUsable = isCoverUsable(incoming)
            let wants: Bool
            if old.isEmpty {
                wants = incomingUsable
            } else if replaceCover {
                wants = !oldUsable && incomingUsable && old != incoming
            } else {
                wants = false
            }
            guard wants else { continue }
            var r = list[i]
            r.coverUrl = incoming
            list[i] = r
            changed = true
        }
        if changed { persist(list, recentKey) }
        return changed
    }

    /// 最近播放表的锁：pushRecent 在主线程、FavCoverFix.backfillRecentCover 在后台，
    /// 两边都是「读整表 → 改一条 → 写整表」，不加锁会互相覆盖（用户会看到刚听的记录消失/封面回滚）。
    private static let recentLock = NSLock()

    static func loadRecent() -> [Recent] {
        recentLock.lock()
        defer { recentLock.unlock() }
        return loadRecentLocked()
    }

    private static func loadRecentLocked() -> [Recent] {
        guard let data = UserDefaults.standard.data(forKey: recentKey) else { return [] }
        var salvaged = false
        let list = StoreDecode.array(Recent.self, from: data, key: recentKey, salvaged: &salvaged)
        // 抢救结果不许在读路径回写：跳过一次性去重迁移，等下一次正常写入落盘。
        return salvaged ? list : migrateRecentDedupLocked(list)
    }

    /// 老数据一次性按书去重：老用户的历史里同一本书每播一集就占一条，
    /// 不迁移的话要等下一次播放才变干净。
    /// 标记位保证只回写一次 —— 先置标记再写盘：写盘失败也不重跑，而下一次 pushRecent
    /// 本身按书去重，残留的重复项照样会被清掉。
    /// 调用方已持 recentLock（loadRecent / pushRecent / mergeRecent / removeRecent /
    /// backfillRecentCover 全都先加锁），这里只调 persist，不再碰锁 —— NSLock 不可重入。
    private static func migrateRecentDedupLocked(_ list: [Recent]) -> [Recent] {
        let d = UserDefaults.standard
        guard !d.bool(forKey: recentDedupedKey) else { return list }
        d.set(true, forKey: recentDedupedKey)
        let deduped = dedupeRecentByBook(list)
        guard deduped.count != list.count else { return list }
        persist(deduped, recentKey)
        CrashLog.write("STORE", "recent deduped by book \(list.count)->\(deduped.count)")
        return deduped
    }

    static func clearRecent() {
        recentLock.lock()
        defer { recentLock.unlock() }
        UserDefaults.standard.removeObject(forKey: recentKey)
    }

    /// 删一条最近记录（历史页左滑删除）。id 是 bookUrl#trackId，与 pushRecent 去重口径一致。
    static func removeRecent(id: String) {
        recentLock.lock()
        defer { recentLock.unlock() }
        var list = loadRecentLocked()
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

    /// 清空全部本地用户数据。
    /// 【发现页审计 P21】以前只清 5 个 key（进度/收藏/最近/队列/快照），书签、关注、不感兴趣、
    /// 搜索历史、单书播放配置、收听统计、下载记录全留着 —— 真要「清空所有数据」时是半清。
    /// 现在覆盖全部用户数据 key（含两个旧裸 key，防止迁移前清不干净）。
    /// 仍然没有调用方：留给「设置 → 清空所有数据」这类入口用。

    /// clearAll 要补清的 6 类审计缺口 key。
    /// `audioQuality.<sourceId>` 是前缀 key，源 id 会增减，clearAll 里按前缀动态清，不写死源列表。
    private static let clearAllExtraKeys: [String] = [
        playPrefsKey,                            // dsh.tingshu.playPrefs（全局播放偏好）
        "enabledSources",                        // 源启用集合
        "homeSourceId",                          // 主页源
        "dsh.tingshu.audioCache.settings",       // AudioCache 设置
        "sourceSpeed.v1",                        // 源速度表
        "sourceHealth.v1",                       // 源健康度表
        "recommendPrefs.v1",                     // 推荐题材偏好
        recentDedupedKey,                        // 最近播放按书去重迁移标记
        "dsh.tingshu.detailCache.legacyCleaned", // DetailCache 旧索引清理标记
    ]

    static func clearAll() {
        // 进度：先清缓存，再排空 IO 队列删键。顺序反过来的话，排队中的写盘会把刚清掉的进度又写回来。
        progressLock.lock()
        progressCache = [:]
        progressDirty = false
        progressGeneration &+= 1
        progressLock.unlock()
        progressIOQueue.sync {
            UserDefaults.standard.removeObject(forKey: progressKey)
        }
        [favoriteKey, recentKey, playbackSnapshotKey,
         dislikeKey, listeningStatsKey,
         downloadsKey, downloadMetaKey, bookmarkKey, followedAnchorKey].forEach {
            UserDefaults.standard.removeObject(forKey: $0)
        }
        // 三张补了锁的表：删键也在各自的锁内，跟并发的读-改-写互斥。
        searchHistoryLock.lock()
        UserDefaults.standard.removeObject(forKey: searchHistoryKey)
        UserDefaults.standard.removeObject(forKey: legacySearchHistoryKey)
        searchHistoryLock.unlock()
        albumPlaybackLock.lock()
        UserDefaults.standard.removeObject(forKey: albumPlaybackKey)
        UserDefaults.standard.removeObject(forKey: legacyAlbumPlaybackKey)
        albumPlaybackLock.unlock()
        playQueueLock.lock()
        UserDefaults.standard.removeObject(forKey: playQueueKey)
        playQueueLock.unlock()
        // 审计 6 类缺口：显式 key + 动态 audioQuality.* 前缀。
        clearAllExtraKeys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
        UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("audioQuality.") }
            .forEach { UserDefaults.standard.removeObject(forKey: $0) }
        CrashLog.write("STORE", "clearAll done")
    }

    // MARK: - 播放偏好（对应安卓设置页第 7/8 项）

    /// 专辑维度的播放配置（对标摸鱼听书每本书独立记住倍速/跳过片头）。
    /// 空白专辑（没设置过）返回 nil，播放器就回落全局默认。
    struct AlbumPlayback: Codable {
        var speed: Double = 1.0
        var skipIntroSec: Int = 0
        var skipOutroSec: Int = 0
        var reverseOrder: Bool = false
        /// 播放模式。写成 Optional 是刻意的：老存档没有这个键，合成的 Decodable 对
        /// Optional 走 decodeIfPresent，不会因为缺键把整本书的配置读废；nil 按 .sequential 处理。
        var playMode: PlayMode?
        var volumeGainDb: Double = 0
        /// 记录时间，用于排障与「最近改过」排序
        var updatedAt: Date = Date()
    }

    private static let albumPlaybackKey = "dsh.tingshu.albumPlayback.v1"
    /// 【P21】旧裸 key，同 searchHistory：读不到新 key 时回落 + 一次性迁移。
    private static let legacyAlbumPlaybackKey = "albumPlayback.v1"
    /// 单书播放配置表的读-改-写锁。
    /// Player 在主线程改倍速/跳过/播放模式，备份快照与口味打分（TagStore）在后台读整表，
    /// 读路径还带「旧 key 迁移」写盘 —— 不加锁会互相覆盖（刚调的倍速被回滚）。
    private static let albumPlaybackLock = NSLock()

    static func loadAlbumPlaybacks() -> [String: AlbumPlayback] {
        albumPlaybackLock.lock()
        defer { albumPlaybackLock.unlock() }
        return loadAlbumPlaybacksLocked()
    }

    /// 不加锁的读（含旧 key 迁移）：只给已经持有 albumPlaybackLock 的写路径用（NSLock 不可重入）
    private static func loadAlbumPlaybacksLocked() -> [String: AlbumPlayback] {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: albumPlaybackKey) ?? d.data(forKey: legacyAlbumPlaybackKey) else { return [:] }
        var salvaged = false
        let map = StoreDecode.dict(AlbumPlayback.self, from: data, key: albumPlaybackKey, salvaged: &salvaged)
        // 只有整表干净解出才做旧 key 迁移：抢救结果不许在读路径回写。
        if d.data(forKey: albumPlaybackKey) == nil, !salvaged {
            d.set(data, forKey: albumPlaybackKey)
            d.removeObject(forKey: legacyAlbumPlaybackKey)
            CrashLog.write("STORE", "migrated albumPlayback key")
        }
        return map
    }

    static func albumPlayback(for key: BookKey) -> AlbumPlayback? {
        loadAlbumPlaybacks()[key.id]
    }

    static func saveAlbumPlayback(_ value: AlbumPlayback, for key: BookKey) {
        albumPlaybackLock.lock()
        defer { albumPlaybackLock.unlock() }
        var map = loadAlbumPlaybacksLocked()
        var v = value
        v.updatedAt = Date()
        map[key.id] = v
        if let data = try? Self.encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: albumPlaybackKey)
        }
    }

    static func clearAlbumPlayback(for key: BookKey) {
        albumPlaybackLock.lock()
        defer { albumPlaybackLock.unlock() }
        var map = loadAlbumPlaybacksLocked()
        map.removeValue(forKey: key.id)
        if let data = try? encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: albumPlaybackKey)
        }
    }

    /// B3 备份恢复：合并每本书的播放配置（同 key 取 updatedAt 较新；本机没有的补上）。
    /// 读-改-写全程持 albumPlaybackLock，与 saveAlbumPlayback / clearAlbumPlayback 互斥。
    @discardableResult
    static func mergeAlbumPlaybacks(_ incoming: [String: AlbumPlayback]) -> (added: Int, updated: Int) {
        albumPlaybackLock.lock()
        defer { albumPlaybackLock.unlock() }
        var map = loadAlbumPlaybacksLocked()
        var added = 0, updated = 0
        for (k, v) in incoming {
            if let old = map[k] {
                if v.updatedAt > old.updatedAt { map[k] = v; updated += 1 }
            } else {
                map[k] = v; added += 1
            }
        }
        if added + updated > 0 {
            persist(map, albumPlaybackKey)
        }
        return (added, updated)
    }

    struct PlayPrefs: Codable {
        /// 快进快退秒数（安卓默认 10，重启生效）
        var seekSeconds: Int = 10
        /// 恢复播放时后退几秒，0=关闭（安卓默认 0）
        /// 恢复播放时回退秒数。产品要求「暂停>10 分钟才回退 15 秒」，所以默认 15（0 = 关闭）
        var resumeRewindSeconds: Int = 15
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
            // 老用户存档里没有这个键 → 用产品默认值 15（不是 0）
            resumeRewindSeconds = try c.decodeIfPresent(Int.self, forKey: .resumeRewindSeconds) ?? 15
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
        out.playMode = album?.playMode ?? .sequential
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

    // MARK: - 下载记录（2026-12-03）

    /// 一条下载任务 / 结果。
    ///
    /// 路径纪律：只存**相对路径**。沙盒容器 UUID 会随重装/更新变化，存绝对路径重启就失效。
    ///   · .local → 相对 Documents（导出后用户能在「文件」App 里看到）
    ///   · .cache → 相对 AudioCache.rootDir（缓存管理能一起统计/清理）
    struct DownloadRecord: Codable, Identifiable {
        enum State: String, Codable {
            case waiting, downloading, paused, done, failed
        }

        enum Mode: String, Codable {
            case local, cache
        }

        /// bookUrl#trackId：和最近播放同一口径，重复入队能去重
        var id: String
        var bookUrl: String
        var bookTitle: String
        var trackId: Int64
        var index: Int32
        var episodeTitle: String
        var sourceId: String
        /// 用户选的那一档，存的是 DownloadQuality.rawValue（standard/high/ultra/lossless）：
        /// 存中文标题会让解析拿不到枚举，音质选择等于失效
        var qualityTitle: String
        /// 实际用到的引擎档位标签（64k / 320k / flac）；解析失败时为空
        var qualityLabel: String
        var mode: Mode
        var state: State
        var bytesWritten: Int64
        var totalBytes: Int64
        var relativePath: String?
        var errorText: String?
        var createdAt: Date
        /// 入队时引擎给的档位表（`label|url` 换行），下载时不必再问一次
        var qualityOptions: String

        var fraction: Double {
            totalBytes > 0 ? min(1, max(0, Double(bytesWritten) / Double(totalBytes))) : 0
        }

        var isActive: Bool { state == .waiting || state == .downloading }
    }

    private static let downloadsKey = "dsh.tingshu.downloads"
    private static let downloadLock = NSLock()
    private static let maxDownloads = 500

    static func loadDownloads() -> [DownloadRecord] {
        downloadLock.lock()
        defer { downloadLock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: downloadsKey) else { return [] }
        return StoreDecode.array(DownloadRecord.self, from: data, key: downloadsKey)
    }

    static func saveDownloads(_ list: [DownloadRecord]) {
        downloadLock.lock()
        defer { downloadLock.unlock() }
        // 只截保留上限：优先丢最老的「已完成」，别把正在下的挤掉
        var kept = list
        if kept.count > maxDownloads {
            let overflow = kept.count - maxDownloads
            var removed = 0
            kept.removeAll { rec in
                guard removed < overflow, rec.state == .done else { return false }
                removed += 1
                return true
            }
            if kept.count > maxDownloads { kept = Array(kept.prefix(maxDownloads)) }
        }
        persist(kept, downloadsKey)
    }

    static func removeDownload(id: String) {
        var list = loadDownloads()
        list.removeAll { $0.id == id }
        saveDownloads(list)
    }

    // MARK: - 下载按书聚合（2026-12-03）

    /// 每本书的附加信息：封面 / 总集数 / 书名。
    ///
    /// 单独存一份、**不往 DownloadRecord 里加字段**：已装机用户的旧记录没有新键，
    /// 加非可选字段会让整个 [DownloadRecord] 解码失败（等于把已有下载全丢了）。
    struct DownloadBookMeta: Codable {
        var coverUrl: String
        var totalEpisodes: Int
        var bookTitle: String
    }

    private static let downloadMetaKey = "dsh.tingshu.downloadMeta"
    private static let metaLock = NSLock()

    private static func loadMetaLocked() -> [String: DownloadBookMeta] {
        guard let data = UserDefaults.standard.data(forKey: downloadMetaKey) else { return [:] }
        return StoreDecode.dict(DownloadBookMeta.self, from: data, key: downloadMetaKey)
    }

    static func loadDownloadMeta() -> [String: DownloadBookMeta] {
        metaLock.lock()
        defer { metaLock.unlock() }
        return loadMetaLocked()
    }

    static func downloadMeta(for bookUrl: String) -> DownloadBookMeta? {
        loadDownloadMeta()[bookUrl]
    }

    /// 入队时记一次：书名 / 封面 / 总集数（只在有新值时覆盖，避免把已有封面清成空）
    static func rememberDownloadMeta(bookUrl: String, title: String, coverUrl: String, totalEpisodes: Int) {
        guard !bookUrl.isEmpty else { return }
        metaLock.lock()
        defer { metaLock.unlock() }
        var all = loadMetaLocked()
        var m = all[bookUrl] ?? DownloadBookMeta(coverUrl: "", totalEpisodes: 0, bookTitle: "")
        if !title.isEmpty { m.bookTitle = title }
        if !coverUrl.isEmpty { m.coverUrl = coverUrl }
        if totalEpisodes > 0 { m.totalEpisodes = totalEpisodes }
        all[bookUrl] = m
        persist(all, downloadMetaKey)
    }

    /// 一本书在某个模式下的全部记录（按集号升序）
    static func downloadRecords(bookUrl: String, mode: DownloadRecord.Mode) -> [DownloadRecord] {
        loadDownloads()
            .filter { $0.bookUrl == bookUrl && $0.mode == mode }
            .sorted { $0.index < $1.index }
    }

    /// 按书分组的聚合视图（下载管理首页用）
    struct DownloadBookGroup: Identifiable {
        let bookUrl: String
        let mode: DownloadRecord.Mode
        let bookTitle: String
        let coverUrl: String
        let totalEpisodes: Int
        let records: [DownloadRecord]

        var id: String { bookUrl + "|" + mode.rawValue }

        var doneCount: Int { records.filter { $0.state == .done }.count }
        var failedCount: Int { records.filter { $0.state == .failed }.count }
        var pausedCount: Int { records.filter { $0.state == .paused }.count }
        var activeCount: Int {
            records.filter { $0.state == .downloading || $0.state == .waiting }.count
        }
        var bytes: Int64 { records.filter { $0.state == .done }.reduce(0) { $0 + $1.bytesWritten } }
        var latest: Date { records.map { $0.createdAt }.max() ?? Date.distantPast }

        /// 卡片第三行：优先级 进行中 > 暂停 > 失败 > 完成
        var stateText: String {
            if activeCount > 0 { return "下载中 \(activeCount) 集" }
            if pausedCount > 0 { return "已暂停 \(pausedCount) 集" }
            if failedCount > 0 { return "\(failedCount) 集失败" }
            if doneCount > 0 { return "已完成" }
            return "等待中"
        }

        var isActive: Bool { activeCount > 0 }
    }

    /// 按书聚合。封面优先级：下载时记的 httpx 封面 > 收藏封面 > 最近播放封面。
    static func downloadGroups(mode: DownloadRecord.Mode) -> [DownloadBookGroup] {
        downloadGroups(records: loadDownloads(), mode: mode)
    }

    /// 用内存里的 records 聚合（U1）：下载页每次进度回调都会重算分组，
    /// 不能每次都去磁盘解码几千条记录（3000 集的书会明显卡）。
    static func downloadGroups(records: [DownloadRecord],
                               mode: DownloadRecord.Mode) -> [DownloadBookGroup] {
        let list = records.filter { $0.mode == mode }
        guard !list.isEmpty else { return [] }

        var order: [String] = []
        var byBook: [String: [DownloadRecord]] = [:]
        for r in list {
            if byBook[r.bookUrl] == nil { order.append(r.bookUrl) }
            byBook[r.bookUrl, default: []].append(r)
        }

        let meta = loadDownloadMeta()
        let favCovers = Dictionary(loadFavorites().map { ($0.bookUrl, $0.coverUrl) },
                                   uniquingKeysWith: { a, _ in a })
        let recentCovers = Dictionary(loadRecent().map { ($0.bookUrl, $0.coverUrl) },
                                      uniquingKeysWith: { a, _ in a })

        var out: [DownloadBookGroup] = []
        for url in order {
            let recs = byBook[url] ?? []
            let m = meta[url]
            let metaTitle = m?.bookTitle ?? ""
            let title = metaTitle.isEmpty ? (recs.first?.bookTitle ?? "") : metaTitle
            let cover: String = {
                if let c = m?.coverUrl, !c.isEmpty { return c }
                if let c = favCovers[url], !c.isEmpty { return c }
                if let c = recentCovers[url], !c.isEmpty { return c }
                return ""
            }()
            out.append(DownloadBookGroup(
                bookUrl: url,
                mode: mode,
                bookTitle: title,
                coverUrl: cover,
                totalEpisodes: m?.totalEpisodes ?? 0,
                records: recs.sorted { $0.index < $1.index }
            ))
        }
        // 正在下的排最前，其余按最近入队时间
        return out.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive }
            return a.latest > b.latest
        }
    }

    // MARK: - 播放队列（待播列表，2026-12-08）

    /// 队列里的一集。**自带书身份**（sourceId / bookUrl / albumId / 书名），
    /// 于是队列可以跨书存在，冷启动时也不依赖「当前播的是哪本」就能还原成可播的行。
    ///
    /// 刻意**不存** bitrateOptions / qualityOptions：那两个字段里塞的是带签名的档位直链，
    /// 存下来就是一批过期地址，起播时反而会被当成"已知档位"用坏。
    /// 队列只存稳定字段，档位每次起播按源重新取（与 playEpisode 的档位选择逻辑一致）。
    struct PlayQueueItem: Codable, Identifiable {
        let trackId: Int64
        let title: String
        let index: Int32
        let durationMs: Int64
        let coverUrl: String
        let url: String
        let playable: Bool
        let hint: String
        let sourceId: String
        let bookUrl: String
        let albumId: Int64
        let trackCount: Int64
        let bookTitle: String
        let bookAuthor: String
        let bookCoverUrl: String

        /// trackId 在队列内唯一（加入时按它去重），所以可以直接当 Identifiable 的 id
        var id: Int64 { trackId }
    }

    /// 一本书的待播列表。
    ///
    /// - rows   ：完整队列，按播放顺序排（前面是已经播过的、当前是正在播的、后面是待播的）
    /// - cursor ：正在播的那一集在 rows 里的下标；**-1 = 当前这一集不在队列里**
    ///            （用户从专辑页直接点的，没经过队列）
    ///
    /// cursor 只是「显示用的游标」，真正的"下一个是谁"由 **trackId 身份**推导：
    /// 拖动排序 / 左滑删除 / 倒序之后，按下标记的游标会错位，按身份算永远不会错。
    /// 每次改动都调 normalizeCursor(playing:) 把两者对齐。
    struct PlayQueue: Codable {
        var rows: [PlayQueueItem] = []
        var cursor: Int = -1
        var updatedAt: Date = Date()

        var isEmpty: Bool { rows.isEmpty }

        /// 正在播的这一集在队列里吗？
        func index(of trackId: Int64) -> Int? {
            rows.firstIndex { $0.trackId == trackId }
        }

        /// 待播集数 = 正在播的那一集之后的条目数。
        /// 当前集不在队列里时：有游标就按游标算（删掉当前项的场景），否则整条队列都算待播。
        func pendingCount(playing trackId: Int64?) -> Int {
            guard !rows.isEmpty else { return 0 }
            if let tid = trackId, let i = index(of: tid) {
                return max(0, rows.count - (i + 1))
            }
            if cursor >= 0 { return max(0, rows.count - (cursor + 1)) }
            return rows.count
        }

        /// 队列优先的「下一集」：返回 rows 下标；nil = 队列里没有可当"下一个"的了。
        /// 当前集在队列里 → 取它后面那条；当前集不在队列里但有游标 → 接着游标走；都没有 → 队首。
        ///
        /// 【为什么认游标】「正在播的那一条被用户从队列里删掉」之后，当前集已经不在 rows 里，
        /// 这时若一律回落队首，会把**早就播过的**条目再播一遍。删的时候游标已经退了一格
        ///（见 Player.removeFromQueue），所以 cursor+1 正好还是它原来后面那一条。
        func nextIndex(playing trackId: Int64?) -> Int? {
            guard !rows.isEmpty else { return nil }
            if let tid = trackId, let i = index(of: tid) {
                let n = i + 1
                return n < rows.count ? n : nil
            }
            if cursor >= 0 {
                let n = cursor + 1
                return n < rows.count ? n : nil
            }
            return 0
        }

        /// 当前集**不在**队列里时，游标怎么办
        enum CursorFallback {
            /// 归 -1，让「下一个」从队首算。正常情况：用户从专辑页直接起播，队列还没开始用
            case head
            /// 只把越界的游标夹回合法范围 —— 用于「刚把正在播的那一条从队列里删掉」：
            /// 游标要退一格，这样「下一个」仍是它原来后面那一条，而不是从队首重来
            case keep
        }

        /// 按"正在播的 trackId"重新归一游标。
        /// 当前集在队列里 → 游标指到它；不在 → 按 fallback 处理（默认归 -1）。
        mutating func normalizeCursor(playing trackId: Int64?, fallback: CursorFallback = .head) {
            if let tid = trackId, let i = index(of: tid) {
                cursor = i
                return
            }
            switch fallback {
            case .head:
                cursor = -1
            case .keep:
                if cursor >= rows.count { cursor = rows.count - 1 }
                if cursor < -1 { cursor = -1 }
            }
        }
    }

    // MARK: - 播放快照（清后台重开恢复队列/索引/进度）

    /// 原子快照：比「最近一条」多出完整队列、当前索引、倍速/播放模式。
    /// 只用于冷启动恢复；播放进度仍以 Progress 为准，两者写入时机相同。
    struct PlaybackSnapshot: Codable {
        struct Episode: Codable {
            let trackId: Int64
            let title: String
            let index: Int32
            let durationMs: Int64
            let url: String
            let coverUrl: String
            /// 队列里的可播/提示也带上，恢复后 VIP/不可播集不会假装能播。
            var playable: Bool = true
            var hint: String = ""
        }

        let sourceId: String
        let bookUrl: String
        let albumId: Int64
        let bookTitle: String
        let coverUrl: String
        /// 整本总集数（快照里的 episodes 可能被截到 300，不能用 episodes.count 代替）。
        var bookTrackCount: Int64? = 0
        let episodes: [Episode]
        let currentIndex: Int
        let positionMs: Int64
        let durationMs: Int64
        let speed: Double
        let repeatMode: String
        let updatedAt: Date

        /// 跨源归一化身份：sourceId + albumId + 去尾斜杠/fragment 的 bookUrl。
        var identityKey: String {
            LocalStore.playbackIdentityKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl)
        }

        var isExpired: Bool {
            Date().timeIntervalSince(updatedAt) > 30 * 24 * 60 * 60
        }
    }

    private static let playbackSnapshotKey = "dsh.tingshu.playback.snapshot.v1"
    /// 快照可能几百 KB：编码/解码都不放主线程；串行队列保证后写覆盖先写。
    private static let playbackSnapshotQueue = DispatchQueue(
        label: "com.dsh.tingshu.playback.snapshot", qos: .utility)

    static func savePlaybackSnapshot(_ snapshot: PlaybackSnapshot,
                                     synchronously: Bool = false) {
        let encoder = Self.encoder
        let write = {
            guard let data = try? encoder.encode(snapshot) else { return }
            // UserDefaults.set(Data) 本身原子；这里只保证编码不在主线程。
            UserDefaults.standard.set(data, forKey: playbackSnapshotKey)
        }
        if synchronously {
            playbackSnapshotQueue.sync(execute: write)
        } else {
            playbackSnapshotQueue.async(execute: write)
        }
    }

    /// 后台解码；损坏/缺失都返回 nil，调用方静默回落 recent。
    static func loadPlaybackSnapshot() async -> PlaybackSnapshot? {
        await Task.detached(priority: .utility) {
            guard let data = UserDefaults.standard.data(forKey: playbackSnapshotKey) else { return nil }
            return try? Self.decoder.decode(PlaybackSnapshot.self, from: data)
        }.value
    }

    static func clearPlaybackSnapshot() {
        UserDefaults.standard.removeObject(forKey: playbackSnapshotKey)
    }

    /// 跨源唯一键：sourceId 归一化 + albumId + 去尾斜杠/去掉 #fragment 的 bookUrl。
    /// 不直接改 BookKey.id（会动历史进度键），只用于快照/新逻辑判断同一本书。
    static func playbackIdentityKey(sourceId: String, albumId: Int64, bookUrl: String) -> String {
        let src = Progress.normalizeSourceId(sourceId)
        var url = bookUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = url.firstIndex(of: "#") { url = String(url[..<hash]) }
        while url.count > 1, url.hasSuffix("/") { url.removeLast() }
        return src + ":" + String(albumId) + ":" + url
    }

    /// 队列持久化键（独立 key，不跟进度/收藏混在一起，出问题能单独清）
    private static let playQueueKey = "dsh.tingshu.queue.v1"
    /// 单本队列上限：整本 2000 集全塞进队列会把 UserDefaults 撑到几 MB，
    /// 解码一次卡一次。超了就从最老的已播条目开始砍（正在播的永远保留）。
    private static let maxQueueRows = 300
    /// 同时保留几本书的队列（按最近改动淘汰），够覆盖"听几本换着来"的场景
    private static let maxQueueBooks = 8
    /// 队列表的读-改-写锁。
    /// Player 在主线程改队列（加曲/删曲/换书/清空），后台快照与口味打分（TagStore）读整表；
    /// savePlayQueue 是「读整表 → 改一条 → 写整表」，不加锁会互相覆盖（刚加的集消失）。
    private static let playQueueLock = NSLock()

    static func loadPlayQueues() -> [String: PlayQueue] {
        playQueueLock.lock()
        defer { playQueueLock.unlock() }
        return loadPlayQueuesLocked()
    }

    /// 不加锁的读：只给已经持有 playQueueLock 的写路径用（NSLock 不可重入）
    private static func loadPlayQueuesLocked() -> [String: PlayQueue] {
        guard let data = UserDefaults.standard.data(forKey: playQueueKey) else { return [:] }
        return StoreDecode.dict(PlayQueue.self, from: data, key: playQueueKey)
    }

    /// 读一本书的队列。
    ///
    /// **按 bookUrl + sourceId 兜底匹配**：BookKey 里的 albumId 有两个来源 ——
    /// 专辑页拿的是真实 albumId，冷启动恢复用的是 SharedBridge.albumId(from: bookUrl) 推出来的，
    /// 两者可能不等。只按 key.id 精确查，杀 App 重开就会"队列凭空消失"。
    /// 所以精确键miss 时按 bookUrl+sourceId 再找一次（map 最多 8 条，扫描成本可忽略）。
    static func loadPlayQueue(for key: BookKey) -> PlayQueue {
        let map = loadPlayQueues()
        if let hit = map[key.id] { return hit }
        let fallback = map.first { _, q in
            guard let first = q.rows.first else { return false }
            return first.bookUrl == key.bookUrl && first.sourceId == key.sourceId
        }
        return fallback?.value ?? PlayQueue()
    }

    static func savePlayQueue(_ queue: PlayQueue, for key: BookKey) {
        playQueueLock.lock()
        defer { playQueueLock.unlock() }
        var map = loadPlayQueuesLocked()
        // 同一个 bookUrl+sourceId 只留一条：把 albumId 推导差异留下的旧记录清掉，避免双份
        if let dup = map.first(where: { k, q in
            k != key.id && q.rows.first?.bookUrl == key.bookUrl && q.rows.first?.sourceId == key.sourceId
        }) {
            map.removeValue(forKey: dup.key)
        }
        var q = trimmed(queue)
        q.updatedAt = Date()
        if q.rows.isEmpty {
            map.removeValue(forKey: key.id)      // 空队列不落盘：不留垃圾键
        } else {
            map[key.id] = q
        }
        if map.count > maxQueueBooks {
            let keep = map.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(maxQueueBooks)
            map = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if let data = try? Self.encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: playQueueKey)
        }
    }

    static func clearPlayQueue(for key: BookKey) {
        playQueueLock.lock()
        defer { playQueueLock.unlock() }
        var map = loadPlayQueuesLocked()
        map.removeValue(forKey: key.id)
        map = map.filter { _, q in
            !(q.rows.first?.bookUrl == key.bookUrl && q.rows.first?.sourceId == key.sourceId)
        }
        if let data = try? encoder.encode(map) {
            UserDefaults.standard.set(data, forKey: playQueueKey)
        }
    }

    /// 砍到上限：从队首（最老的、已经播过的）砍，游标同步左移，正在播/待播一条不动。
    /// 整条队列进出，不用 inout 只改游标 —— 两个同源 stored property 一起当参数传，
    /// 早晚有人改成 inout 写回，然后踩上 overlapping accesses。
    private static func trimmed(_ queue: PlayQueue) -> PlayQueue {
        guard queue.rows.count > maxQueueRows else { return queue }
        var q = queue
        let drop = q.rows.count - maxQueueRows
        if q.cursor >= 0 { q.cursor = max(-1, q.cursor - drop) }
        q.rows = Array(q.rows.dropFirst(drop))
        return q
    }

    // MARK: 队列条目 ↔ 引擎行 / 书卡

    /// 引擎行 → 队列条目（加入队列时唯一入口）
    static func queueItem(from ep: SharedBridge.EpisodeRow,
                          book: SharedBridge.BookCard?,
                          sourceId: String) -> PlayQueueItem {
        PlayQueueItem(
            trackId: ep.trackId,
            title: ep.title,
            index: ep.index,
            durationMs: ep.durationMs,
            coverUrl: ep.coverUrl,
            url: ep.url,
            playable: ep.playable,
            hint: ep.hint,
            sourceId: sourceId,
            bookUrl: book?.bookUrl ?? "",
            albumId: book?.albumId ?? 0,
            trackCount: book?.trackCount ?? 0,
            bookTitle: book?.title ?? "",
            bookAuthor: book?.author ?? "",
            bookCoverUrl: book?.coverUrl ?? ""
        )
    }

    /// 队列条目 → 引擎行（起播时唯一方向：只从队列还原行，不从行反推队列）
    static func episodeRow(from item: PlayQueueItem) -> SharedBridge.EpisodeRow {
        SharedBridge.EpisodeRow(
            title: item.title,
            trackId: item.trackId,
            index: item.index,
            durationMs: item.durationMs,
            coverUrl: item.coverUrl,
            url: item.url,
            playable: item.playable,
            hint: item.hint
        )
    }

    /// 队列条目 → 书卡：跨书播放时 playEpisode 要靠它判定"换书"并落对进度键
    static func bookCard(from item: PlayQueueItem) -> SharedBridge.BookCard {
        SharedBridge.BookCard(
            bookUrl: item.bookUrl,
            title: item.bookTitle,
            author: item.bookAuthor,
            coverUrl: item.bookCoverUrl,
            albumId: item.albumId,
            trackCount: item.trackCount,
            playCount: 0,
            isFinished: nil,
            sourceId: item.sourceId
        )
    }

    // MARK: - 书签 + 备注（2026-12-09）

    /// 一条书签。
    ///
    /// 位置一律用**毫秒**并且字段名带 `Ms`：进度（Progress.positionMs）、
    /// 下载记录（durationMs）都是这个口径，混进"秒"会在跳转时差 1000 倍。
    ///
    /// 身份用 `sourceId + bookUrl + trackId`：换源之后同一本书的 bookUrl 可能变，
    /// 但书签是**用户自己写的东西**，不跟着源漂移 —— 所以在哪个源下建的，
    /// 就只在那个源下显示（和收藏/进度同一套跨源隔离规则）。
    struct Bookmark: Codable, Identifiable, Equatable {
        /// UUID：同一位置可以有两条不同备注，不做位置去重
        let id: String
        let bookUrl: String
        let sourceId: String
        let albumId: Int64
        let bookTitle: String
        let trackId: Int64
        let episodeTitle: String
        /// 全书序号（1 起；0 = 引擎没给）
        let episodeIndex: Int32
        /// 书签位置（毫秒）
        let positionMs: Int64
        /// 备注（0…1000 字，空串 = 只标了个位置）
        var note: String
        let createdAt: Date
        /// 【2.7.1】建书签时这一集的播放地址（空串 = 旧数据 / 当时没拿到）。
        /// 只新增，不改其它字段的语义；旧书签没有这个键，按空串解（见文件末尾的 init(from:)）。
        var episodeUrl: String = ""

        var bookKey: BookKey { BookKey(sourceId: sourceId, albumId: albumId, bookUrl: bookUrl) }

        /// "第 12 集 · 03:41" 这种一行标题（列表和播放页提示共用）
        var positionText: String {
            let total = max(0, positionMs) / 1000
            let clock = String(format: "%d:%02d", total / 60, total % 60)
            if episodeIndex > 0 { return "第 \(episodeIndex) 集 · \(clock)" }
            return clock
        }
    }

    private static let bookmarkKey = "dsh.tingshu.bookmarks.v1"
    private static let bookmarkLock = NSLock()
    /// 单机上限：一条 ≈ 200 字节，2000 条 ≈ 400KB，UserDefaults 还能一次读完。
    /// 超了先丢**最旧的空备注**（用户真正写下的备注尽量留）。
    private static let maxBookmarks = 2000
    /// 备注长度上限（与 XMGO 的 1000 字一致）
    static let bookmarkNoteLimit = 1000

    static func loadBookmarks() -> [Bookmark] {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return [] }
        return StoreDecode.array(Bookmark.self, from: data, key: bookmarkKey)
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// 一本书的书签（按位置升序 —— 和章节顺序一致，方便顺着听）
    static func bookmarks(bookUrl: String, sourceId: String) -> [Bookmark] {
        loadBookmarks()
            .filter { $0.bookUrl == bookUrl && $0.sourceId == sourceId }
            .sorted { $0.positionMs < $1.positionMs }
    }

    /// 某一集的书签（按位置升序）
    static func bookmarks(trackId: Int64) -> [Bookmark] {
        loadBookmarks()
            .filter { $0.trackId == trackId }
            .sorted { $0.positionMs < $1.positionMs }
    }

    /// 加书签。同一集 1 秒内重复添加视为"改备注"，不堆重复条目。
    @discardableResult
    static func addBookmark(bookUrl: String, sourceId: String, albumId: Int64, bookTitle: String,
                            trackId: Int64, episodeTitle: String,
                            episodeIndex: Int32, positionMs: Int64,
                            note: String, episodeUrl: String = "") -> Bookmark {
        let clean = String(note.prefix(bookmarkNoteLimit))
        let ms = max(0, positionMs)

        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        var list = rawBookmarksLocked()

        if let i = list.firstIndex(where: {
            $0.bookUrl == bookUrl && $0.trackId == trackId && abs($0.positionMs - ms) <= 1000
        }) {
            list[i].note = clean
            persistBookmarksLocked(list)
            return list[i]
        }

        let item = Bookmark(id: UUID().uuidString, bookUrl: bookUrl, sourceId: sourceId,
                            albumId: albumId, bookTitle: bookTitle, trackId: trackId,
                            episodeTitle: episodeTitle, episodeIndex: episodeIndex,
                            positionMs: ms, note: clean, createdAt: Date(),
                            episodeUrl: episodeUrl)
        list.append(item)
        list = trimmedBookmarks(list)
        persistBookmarksLocked(list)
        return item
    }

    static func updateBookmarkNote(id: String, note: String) {
        let clean = String(note.prefix(bookmarkNoteLimit))
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        var list = rawBookmarksLocked()
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        list[i].note = clean
        persistBookmarksLocked(list)
    }

    static func deleteBookmark(id: String) {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        var list = rawBookmarksLocked()
        list.removeAll { $0.id == id }
        persistBookmarksLocked(list)
    }

    /// B3 备份恢复：合并书签（按 id 取并集，本机已有保留）。
    /// 同 id 的备注以本机为准 —— 书签是用户自己写的东西，恢复不该把本机改过的备注改回去。
    @discardableResult
    static func mergeBookmarks(_ incoming: [Bookmark]) -> (added: Int, skipped: Int) {
        bookmarkLock.lock()
        defer { bookmarkLock.unlock() }
        var list = rawBookmarksLocked()
        var ids = Set(list.map { $0.id })
        var added = 0, skipped = 0
        for b in incoming {
            if ids.contains(b.id) { skipped += 1; continue }
            list.append(b)
            ids.insert(b.id)
            added += 1
        }
        if added > 0 {
            persistBookmarksLocked(trimmedBookmarks(list))
        }
        return (added, skipped)
    }

    private static func rawBookmarksLocked() -> [Bookmark] {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return [] }
        return StoreDecode.array(Bookmark.self, from: data, key: bookmarkKey)
    }

    private static func persistBookmarksLocked(_ list: [Bookmark]) {
        persist(list, bookmarkKey)
    }

    /// 超上限时：先丢最旧的无备注条目；还不够就丢最旧的（用户明确写过的备注最后才动）
    private static func trimmedBookmarks(_ list: [Bookmark]) -> [Bookmark] {
        guard list.count > maxBookmarks else { return list }
        var overflow = list.count - maxBookmarks
        // 从最旧的开始看：无备注的先丢，有备注的最后才丢
        let oldestFirst = list.sorted { $0.createdAt < $1.createdAt }
        var kept: [Bookmark] = []
        kept.reserveCapacity(oldestFirst.count)
        for item in oldestFirst {
            if overflow > 0 && item.note.isEmpty {
                overflow -= 1
                continue
            }
            kept.append(item)
        }
        if overflow > 0 { kept.removeFirst(min(overflow, kept.count)) }
        return kept
    }

    // MARK: - 关注的主播（2026-12-09，纯本地）

    /// 关注关系**只存在本机**：不上报、不依赖登录。
    /// 所以换设备/重装会丢，这是刻意的取舍 —— 官方关注接口要 cookie + 风控，
    /// 为了一个"收藏主播"把登录态绑死不值。
    struct FollowedAnchor: Codable, Identifiable, Equatable {
        let uid: Int64
        var name: String
        var avatarUrl: String
        var signature: String
        var followers: Int64
        var region: String
        let followedAt: Date

        var id: Int64 { uid }
    }

    private static let followedAnchorKey = "dsh.tingshu.followedAnchors.v1"
    private static let followedAnchorLock = NSLock()
    private static let maxFollowedAnchors = 500

    static func loadFollowedAnchors() -> [FollowedAnchor] {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: followedAnchorKey) else { return [] }
        return StoreDecode.array(FollowedAnchor.self, from: data, key: followedAnchorKey)
            .sorted { $0.followedAt > $1.followedAt }
    }

    static func isFollowingAnchor(_ uid: Int64) -> Bool {
        guard uid > 0 else { return false }
        return loadFollowedAnchors().contains { $0.uid == uid }
    }

    /// 关注 / 取关。返回**操作后**的状态（true = 已关注）。
    ///
    /// 已关注时再点只更新资料（昵称/头像会变），不重复插入 —— 按钮文案和列表
    /// 因此不会出现"点了两次出现两条"。
    @discardableResult
    static func toggleFollowAnchor(uid: Int64, name: String, avatarUrl: String,
                                   signature: String, followers: Int64,
                                   region: String) -> Bool {
        guard uid > 0 else { return false }
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        var list = rawFollowedAnchorsLocked()

        if let i = list.firstIndex(where: { $0.uid == uid }) {
            list.remove(at: i)
            persist(list, followedAnchorKey)
            return false
        }

        let item = FollowedAnchor(uid: uid, name: name, avatarUrl: avatarUrl,
                                  signature: signature, followers: followers,
                                  region: region, followedAt: Date())
        list.append(item)
        if list.count > maxFollowedAnchors {
            list = Array(list.sorted { $0.followedAt > $1.followedAt }.prefix(maxFollowedAnchors))
        }
        persist(list, followedAnchorKey)
        return true
    }

    /// 【B2】资料到达后补全已关注记录：只更新资料，**不改变关注状态**。
    /// 以前「资料没回来就点关注」会存下空头像/0 粉丝，之后再点按钮是取关，资料永远补不上。
    static func updateFollowedAnchorProfile(uid: Int64, name: String, avatarUrl: String,
                                            signature: String, followers: Int64, region: String) {
        guard uid > 0 else { return }
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        var list = rawFollowedAnchorsLocked()
        guard let i = list.firstIndex(where: { $0.uid == uid }) else { return }
        var item = list[i]
        if !name.isEmpty { item.name = name }
        if !avatarUrl.isEmpty { item.avatarUrl = avatarUrl }
        if !signature.isEmpty { item.signature = signature }
        if followers > 0 { item.followers = followers }
        if !region.isEmpty { item.region = region }
        list[i] = item
        persist(list, followedAnchorKey)
    }

    static func unfollowAnchor(uid: Int64) {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        var list = rawFollowedAnchorsLocked()
        list.removeAll { $0.uid == uid }
        persist(list, followedAnchorKey)
    }

    // MARK: - 关注主播的更新快照（H1，纯本地）

    /// 关注主播的「上次看到多少集」快照 + 待办更新。
    /// 只在前台比对，不做后台刷新（不新增 Background Modes），所以没有额外的系统权限成本。
    struct AnchorWatch: Codable, Equatable {
        let uid: Int64
        var name: String
        /// albumId(String) → 上次看到的集数
        var trackCounts: [String: Int]
        /// albumId(String) → 专辑名（提示文案用）
        var albumTitles: [String: String]
        var checkedAt: Date
    }

    /// 一条「有更新」提示：同一本书同一天只提示一次，比对到增集就写进来。
    struct AnchorUpdate: Codable, Equatable, Identifiable {
        var id: String { "\(uid)#\(albumId)" }
        let uid: Int64
        let anchorName: String
        let albumId: Int64
        let albumTitle: String
        let oldCount: Int
        let newCount: Int
        let foundAt: Date
    }

    private static let anchorWatchKey = "dsh.tingshu.anchorWatch.v1"
    private static let anchorUpdatesKey = "dsh.tingshu.anchorUpdates.v1"
    /// 复用关注表的锁：两张表总是一起读写，单开一把锁只会多一处死锁面。
    private static let maxAnchorUpdates = 100

    static func loadAnchorWatch() -> [Int64: AnchorWatch] {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        return rawAnchorWatchLocked()
    }

    private static func rawAnchorWatchLocked() -> [Int64: AnchorWatch] {
        guard let data = UserDefaults.standard.data(forKey: anchorWatchKey) else { return [:] }
        let list = StoreDecode.array(AnchorWatch.self, from: data, key: anchorWatchKey)
        var map: [Int64: AnchorWatch] = [:]
        for w in list { map[w.uid] = w }
        return map
    }

    static func loadAnchorUpdates() -> [AnchorUpdate] {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: anchorUpdatesKey) else { return [] }
        return StoreDecode.array(AnchorUpdate.self, from: data, key: anchorUpdatesKey)
            .sorted { $0.foundAt > $1.foundAt }
    }

    static func clearAnchorUpdates() {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        UserDefaults.standard.removeObject(forKey: anchorUpdatesKey)
    }

    /// 记录一次拉取结果：返回「本次新发现」的增集项，并把快照写回。
    /// 首次记录（oldCount == 0 / 没有记录）不算更新 —— 否则第一次打开就满屏红点。
    @discardableResult
    static func recordAnchorSnapshot(uid: Int64, name: String,
                                     albums: [(albumId: Int64, title: String, trackCount: Int)]) -> [AnchorUpdate] {
        guard uid > 0, !albums.isEmpty else { return [] }
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }

        var map = rawAnchorWatchLocked()
        var existing = map[uid] ?? AnchorWatch(uid: uid, name: name,
                                              trackCounts: [:], albumTitles: [:],
                                              checkedAt: Date())
        existing.name = name
        var found: [AnchorUpdate] = []
        let now = Date()

        for album in albums where album.albumId > 0 {
            let key = String(album.albumId)
            let old = existing.trackCounts[key] ?? 0
            if old > 0, album.trackCount > old {
                found.append(AnchorUpdate(uid: uid, anchorName: name,
                                          albumId: album.albumId,
                                          albumTitle: album.title,
                                          oldCount: old, newCount: album.trackCount,
                                          foundAt: now))
            }
            // 集数减少（下架）也照写：下次以新值为基线，避免反复提示
            existing.trackCounts[key] = album.trackCount
            existing.albumTitles[key] = album.title
        }
        existing.checkedAt = now
        map[uid] = existing

        // 写快照
        let list = Array(map.values)
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: anchorWatchKey)
        }

        // 合并待提示（同书去重、只留最新）
        if !found.isEmpty {
            var pending = loadAnchorUpdatesLocked()
            for f in found {
                pending.removeAll { $0.uid == f.uid && $0.albumId == f.albumId }
                pending.append(f)
            }
            if pending.count > maxAnchorUpdates {
                pending = Array(pending.sorted { $0.foundAt > $1.foundAt }.prefix(maxAnchorUpdates))
            }
            if let data = try? JSONEncoder().encode(pending) {
                UserDefaults.standard.set(data, forKey: anchorUpdatesKey)
            }
        }
        return found
    }

    private static func loadAnchorUpdatesLocked() -> [AnchorUpdate] {
        guard let data = UserDefaults.standard.data(forKey: anchorUpdatesKey) else { return [] }
        return StoreDecode.array(AnchorUpdate.self, from: data, key: anchorUpdatesKey)
    }

    /// 距上次检查多久（秒）。没有记录时返回 `.greatestFiniteMagnitude`，让调用方立刻检查一次。
    static func secondsSinceAnchorCheck(uid: Int64) -> TimeInterval {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        guard let w = rawAnchorWatchLocked()[uid] else { return .greatestFiniteMagnitude }
        return Date().timeIntervalSince(w.checkedAt)
    }

    /// B3 备份恢复：合并关注（按 uid 取并集，本机已有保留）
    @discardableResult
    static func mergeFollowedAnchors(_ incoming: [FollowedAnchor]) -> (added: Int, skipped: Int) {
        followedAnchorLock.lock()
        defer { followedAnchorLock.unlock() }
        var list = rawFollowedAnchorsLocked()
        var uids = Set(list.map { $0.uid })
        var added = 0, skipped = 0
        for a in incoming {
            // uid <= 0 不是真实主播（与 toggleFollowAnchor 同一口径），直接算跳过
            guard a.uid > 0, !uids.contains(a.uid) else { skipped += 1; continue }
            list.append(a)
            uids.insert(a.uid)
            added += 1
        }
        if added > 0 {
            if list.count > maxFollowedAnchors {
                list = Array(list.sorted { $0.followedAt > $1.followedAt }.prefix(maxFollowedAnchors))
            }
            persist(list, followedAnchorKey)
        }
        return (added, skipped)
    }

    private static func rawFollowedAnchorsLocked() -> [FollowedAnchor] {
        guard let data = UserDefaults.standard.data(forKey: followedAnchorKey) else { return [] }
        return StoreDecode.array(FollowedAnchor.self, from: data, key: followedAnchorKey)
    }

    // MARK: - 本地音频导入（H5，纯本地）

    /// 一本「导入的书」= 一个文件夹里的若干音频文件。
    struct ImportedBook: Codable, Identifiable, Equatable {
        var id: String          // = folderName（同时是唯一键）
        var title: String
        var folderName: String
        var addedAt: Date
        var trackCount: Int
    }

    struct ImportedTrack: Codable, Identifiable, Equatable {
        var id: String          // bookId#index
        var bookId: String
        var index: Int
        var title: String
        var fileName: String
        var durationMs: Int64
    }

    private static let importedBooksKey = "dsh.tingshu.importedBooks.v1"
    private static let importedTracksKey = "dsh.tingshu.importedTracks.v1"
    /// 唯一新增的一把锁：导入是「拷文件 + 写两张表」的一笔事务，不跟关注/书签共锁。
    private static let importLock = NSLock()

    static var importedRootDir: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("我的听书-导入", isDirectory: true)
    }

    static func importedFileURL(bookId: String, fileName: String) -> URL? {
        guard let book = importedBook(id: bookId), !fileName.isEmpty else { return nil }
        return importedRootDir
            .appendingPathComponent(book.folderName, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func loadImportedBooks() -> [ImportedBook] {
        importLock.lock()
        defer { importLock.unlock() }
        return rawImportedBooksLocked().sorted { $0.addedAt > $1.addedAt }
    }

    static func importedBook(id: String) -> ImportedBook? {
        importLock.lock()
        defer { importLock.unlock() }
        return rawImportedBooksLocked().first { $0.id == id }
    }

    static func importedTracks(bookId: String) -> [ImportedTrack] {
        importLock.lock()
        defer { importLock.unlock() }
        return rawImportedTracksLocked()
            .filter { $0.bookId == bookId }
            .sorted { $0.index < $1.index }
    }

    private static func rawImportedBooksLocked() -> [ImportedBook] {
        guard let data = UserDefaults.standard.data(forKey: importedBooksKey) else { return [] }
        return StoreDecode.array(ImportedBook.self, from: data, key: importedBooksKey)
    }

    private static func rawImportedTracksLocked() -> [ImportedTrack] {
        guard let data = UserDefaults.standard.data(forKey: importedTracksKey) else { return [] }
        return StoreDecode.array(ImportedTrack.self, from: data, key: importedTracksKey)
    }

    /// 导入一批音频文件。同步执行（文件拷贝本来就得在后台线程调用它，由调用方 `Task` 包裹）。
    /// - 书名：调用方给；空则取第一个文件名。
    /// - 文件夹名：书名去掉路径分隔符；重名时追加 `-2`、`-3`。
    /// - 时长：这里不解码（读 AVAsset 是异步的，且首版不需要精确时长），统一记 0。
    static func importAudio(title: String, urls: [URL]) -> (book: ImportedBook?, message: String?) {
        let audioExts: Set<String> = ["m4a", "mp3", "aac", "flac", "wav", "m4b", "ogg", "opus", "wma"]
        let files = urls
            .filter { audioExts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        guard !files.isEmpty else { return (nil, "没有可导入的音频文件") }

        let rawTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseTitle = rawTitle.isEmpty
            ? files[0].deletingPathExtension().lastPathComponent
            : rawTitle
        let folder = uniqueImportFolderName(baseTitle)
        let dir = importedRootDir.appendingPathComponent(folder, isDirectory: true)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return (nil, "创建导入目录失败")
        }

        var tracks: [ImportedTrack] = []
        for (offset, src) in files.enumerated() {
            let scoped = src.startAccessingSecurityScopedResource()
            let dest = dir.appendingPathComponent(src.lastPathComponent)
            do {
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try fm.copyItem(at: src, to: dest)
                let name = src.deletingPathExtension().lastPathComponent
                tracks.append(ImportedTrack(id: "\(folder)#\(offset + 1)", bookId: folder,
                                            index: offset + 1, title: name,
                                            fileName: src.lastPathComponent, durationMs: 0))
            } catch {
                CrashLog.write("IMPORT", "copy failed \(src.lastPathComponent) \(error.localizedDescription)")
            }
            if scoped { src.stopAccessingSecurityScopedResource() }
        }
        guard !tracks.isEmpty else {
            try? fm.removeItem(at: dir)
            return (nil, "文件拷贝失败，检查空间是否足够")
        }

        let book = ImportedBook(id: folder, title: baseTitle, folderName: folder,
                                addedAt: Date(), trackCount: tracks.count)

        importLock.lock()
        defer { importLock.unlock() }
        var books = rawImportedBooksLocked()
        books.removeAll { $0.id == book.id }
        books.append(book)
        persist(books, importedBooksKey)
        var allTracks = rawImportedTracksLocked()
        allTracks.removeAll { $0.bookId == book.id }
        allTracks.append(contentsOf: tracks)
        persist(allTracks, importedTracksKey)
        return (book, nil)
    }

    /// 删除导入的书：先删文件，再删两张表。返回是否真的删了记录。
    @discardableResult
    static func removeImportedBook(id: String) -> Bool {
        importLock.lock()
        defer { importLock.unlock() }
        var books = rawImportedBooksLocked()
        guard let idx = books.firstIndex(where: { $0.id == id }) else { return false }
        let book = books.remove(at: idx)
        let dir = importedRootDir.appendingPathComponent(book.folderName, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        persist(books, importedBooksKey)
        var allTracks = rawImportedTracksLocked()
        allTracks.removeAll { $0.bookId == id }
        persist(allTracks, importedTracksKey)
        return true
    }

    private static func uniqueImportFolderName(_ title: String) -> String {
        var base = title.replacingOccurrences(of: "/", with: "_")
                        .replacingOccurrences(of: ":", with: "_")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "导入" + Self.shortStamp() }
        var candidate = base
        var n = 2
        while FileManager.default.fileExists(atPath: importedRootDir.appendingPathComponent(candidate).path) {
            candidate = base + "-\(n)"
            n += 1
        }
        return candidate
    }

    private static func shortStamp() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMddHHmmss"
        return f.string(from: Date())
    }
}

// MARK: - Bookmark 容错解码（2.7.1）

/// 合成的 `init(from:)` 对**缺键**是直接抛错的，而 `loadBookmarks` / `rawBookmarksLocked`
/// 是整表 `try?` 解码：旧书签没有 `episodeUrl` 这个键，一条就能把整张书签表读成空。
/// 这里只把 `episodeUrl` 改成 `decodeIfPresent` 回落空串，其余字段的解码口径一行不变
/// （该缺的还是缺、该坏的还是坏，不放宽）。
///
/// 写在文件级 extension 里：结构体**体内**一旦出现自定义 init，成员初始化器 `Bookmark(...)`
/// 就不再合成，`addBookmark` 那处构造点会直接编译不过。
extension LocalStore.Bookmark {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        bookUrl = try c.decode(String.self, forKey: .bookUrl)
        sourceId = try c.decode(String.self, forKey: .sourceId)
        albumId = try c.decode(Int64.self, forKey: .albumId)
        bookTitle = try c.decode(String.self, forKey: .bookTitle)
        trackId = try c.decode(Int64.self, forKey: .trackId)
        episodeTitle = try c.decode(String.self, forKey: .episodeTitle)
        episodeIndex = try c.decode(Int32.self, forKey: .episodeIndex)
        positionMs = try c.decode(Int64.self, forKey: .positionMs)
        note = try c.decode(String.self, forKey: .note)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        episodeUrl = try c.decodeIfPresent(String.self, forKey: .episodeUrl) ?? ""
    }
}
