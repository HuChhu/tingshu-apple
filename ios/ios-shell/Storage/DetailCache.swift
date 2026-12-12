import Foundation

/// 专辑详情磁盘缓存（2026-11-29「打开过的书秒开」）。
///
/// 引擎侧「专辑信息 + 曲目第一页」并发之后一本 67 集的书也要 800ms 起，大书更久；
/// 用户第二次点开同一本书还让他看骨架就是浪费。这里把**详情头 + 完整章节表**落成
/// Caches 目录下的 JSON：
///   · 键 = 源 id + bookUrl（和 LocalStore.BookKey 同口径，只是不带 albumId ——
///     占位卡和真实卡的 albumId 可能不同，但 bookUrl 一定相同）；
///   · 最多保留 40 本，按保存时间淘汰；单本超过 5000 集不缓存（文件大、解码慢）；
///   · 超过 10 分钟算过期：命中照样秒开，然后后台静默刷新（见 AlbumView）。
/// 只用 FileManager / JSONEncoder 这些最普通的 API。Caches 目录系统可以随时清，
/// 所以索引和文件都要能自愈：文件没了就从索引里删掉，下次重新走网络再写。
struct DetailCache {

    /// 一集的磁盘形态。SharedBridge.EpisodeRow 不是 Codable，这里平移一份，
    /// 进出各一个转换，字段和 EpisodeRow 一一对应。
    struct Episode: Codable {
        let title: String
        let trackId: Int64
        let index: Int32
        let durationMs: Int64
        let coverUrl: String
        let url: String
        let playable: Bool
        let hint: String
        let pageNo: Int
        let orderNo: Int
        let bitrateOptions: String
        let qualityOptions: String

        init(row: SharedBridge.EpisodeRow) {
            title = row.title
            trackId = row.trackId
            index = row.index
            durationMs = row.durationMs
            coverUrl = row.coverUrl
            url = row.url
            playable = row.playable
            hint = row.hint
            pageNo = row.pageNo
            orderNo = row.orderNo
            bitrateOptions = row.bitrateOptions
            qualityOptions = row.qualityOptions
        }

        /// 旧 g2 缓存没有 pageNo/orderNo/bitrateOptions，必须 decodeIfPresent，否则整本缓存解不出来。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            trackId = try c.decode(Int64.self, forKey: .trackId)
            index = try c.decode(Int32.self, forKey: .index)
            durationMs = try c.decode(Int64.self, forKey: .durationMs)
            coverUrl = try c.decode(String.self, forKey: .coverUrl)
            url = try c.decode(String.self, forKey: .url)
            playable = try c.decode(Bool.self, forKey: .playable)
            hint = try c.decodeIfPresent(String.self, forKey: .hint) ?? ""
            pageNo = try c.decodeIfPresent(Int.self, forKey: .pageNo) ?? 0
            orderNo = try c.decodeIfPresent(Int.self, forKey: .orderNo) ?? 0
            bitrateOptions = try c.decodeIfPresent(String.self, forKey: .bitrateOptions) ?? ""
            qualityOptions = try c.decodeIfPresent(String.self, forKey: .qualityOptions) ?? ""
        }

        /// 转回视图/播放器用的行
        var row: SharedBridge.EpisodeRow {
            SharedBridge.EpisodeRow(
                title: title, trackId: trackId, index: index, durationMs: durationMs,
                coverUrl: coverUrl, url: url, playable: playable, hint: hint,
                pageNo: pageNo, orderNo: orderNo, bitrateOptions: bitrateOptions,
                qualityOptions: qualityOptions)
        }
    }

    /// 一本书的缓存
    struct Entry: Codable {
        /// 缓存键（cacheKey(sourceId:bookUrl:)）
        let key: String
        let savedAt: Date
        /// 详情头：标题/主播/封面/集数/播放量/简介都在 BookCard 里（它本身是 Codable）
        let book: SharedBridge.BookCard
        /// 详情给的 trackCount（上游钳到实际条数；0 = 上游没给）
        let totalChapters: Int
        /// 完整章节表
        let episodes: [Episode]

        /// 缓存里的章节转成界面用的行
        var rows: [SharedBridge.EpisodeRow] {
            episodes.map { $0.row }
        }
    }

    /// 已解码的一本书：Entry（头部 + 磁盘形态的章节）+ 直接能铺界面的行。
    /// 磁盘命中要读文件 + 解码整本章节表，大书几十毫秒；放在主线程就把「秒开」变成卡顿，
    /// 所以解码结果留在内存里，主线程 peek 零解码。
    struct Loaded {
        let entry: Entry
        let rows: [SharedBridge.EpisodeRow]
    }

    // MARK: - 参数

    /// 最多保留多少本
    static let maxEntries = 40
    /// 单本超过这么多集就不缓存（文件大、解码慢，不如直接走网络）
    static let maxEpisodes = 5000
    /// 多久算过期（命中仍秒开，只是后台静默刷新）
    static let freshInterval: TimeInterval = 10 * 60
    /// 内存命中层最多留几本（数组当 LRU，最旧的先丢）
    static let maxMemoryBooks = 6
    /// 内存命中层总行数上限：超过就把最旧的丢掉，别让几本大书占着几十 MB
    static let maxMemoryRows = 20000

    /// 缓存格式代数：改字段 / 改含义就 +1，索引键和目录一起换名，旧缓存全部作废。
    /// g2（2026-11-29）：g1 曾把「蜻蜓只返回 1 集、trackCount 却是 310」的残缺条目当完整缓存落盘，
    /// 命中后 savedAt 是新鲜的、10 分钟内连静默刷新都不触发，用户永远只看到 1 集 —— g1 一律不认。
    static let cacheGeneration = 2
    private static let indexKey = "dsh.tingshu.detailCache.index.g\(cacheGeneration)"
    /// g1 的索引键 / 目录名 + 「清过了」标记：只用来做一次性清理
    private static let legacyIndexKey = "dsh.tingshu.detailCache.index"
    private static let legacyCleanedKey = "dsh.tingshu.detailCache.legacyCleaned"
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()
    /// 索引读写 + 文件落盘串行化：首页预取在后台线程，详情页在主线程，两边都会写
    private static let lock = NSLock()
    /// 正在跑的首页预取；用户真打开书时取消，别占着限速队列
    private static var prefetchFlag: SharedBridge.CancelFlag?
    /// 已解码的内存命中层：尾部是最近使用；读写都在 memLock 里
    private static var memory: [(key: String, loaded: Loaded)] = []
    /// 内存层自己的锁。不跟 disk 的 lock 共用：save 在 lock 里编码 + 落盘要几十毫秒，
    /// 主线程的 peek 若拿同一把锁就得等它（大书 20–150ms）。memLock 里只做数组操作，微秒级
    private static let memLock = NSLock()

    // MARK: - 键 / 路径

    static func cacheKey(sourceId: String, bookUrl: String) -> String {
        // 历史记录里的喜马拉雅源 id 可能是旧的 ximalaya-open：不归一的话，
        // 首页预取写的缓存和详情页按 ximalaya 查的是两个键，永远命中不了
        SourceSettings.normalize(sourceId) + ":" + bookUrl
    }

    private static var directory: URL {
        cachesBase.appendingPathComponent("DetailCache-g\(cacheGeneration)", isDirectory: true)
    }

    private static var cachesBase: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return base ?? FileManager.default.temporaryDirectory
    }

    /// 调用方必须已拿 lock。g1 留下的索引键 + 目录只清一次：不清就是 Caches 里几 MB 的死文件
    private static func cleanLegacyOnce() {
        guard !UserDefaults.standard.bool(forKey: legacyCleanedKey) else {
            return
        }
        UserDefaults.standard.removeObject(forKey: legacyIndexKey)
        let legacyDir = cachesBase.appendingPathComponent("DetailCache", isDirectory: true)
        _ = try? FileManager.default.removeItem(at: legacyDir)
        UserDefaults.standard.set(true, forKey: legacyCleanedKey)
    }

    /// 键里有 "/" 和 ":"，不能直接当文件名：转成 base64 再把路径分隔符换掉
    private static func fileURL(for key: String) -> URL {
        let safe = (key.data(using: .utf8) ?? Data()).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return directory.appendingPathComponent(safe + ".json")
    }

    private static func prepareDirectory() -> Bool {
        let dir = directory
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) {
            return isDir.boolValue
        }
        return (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil
    }

    // MARK: - 索引（键 -> 保存时刻，UserDefaults；淘汰只看它，不解码大文件）

    private static func readIndex() -> [String: Double] {
        guard let data = UserDefaults.standard.data(forKey: indexKey) else {
            return [:]
        }
        return (try? decoder.decode([String: Double].self, from: data)) ?? [:]
    }

    private static func writeIndex(_ index: [String: Double]) {
        if let data = try? encoder.encode(index) {
            UserDefaults.standard.set(data, forKey: indexKey)
        }
    }

    // MARK: - 读

    /// 命中返回缓存；索引里没有直接返回 nil（不碰磁盘）；
    /// 文件没了/坏了就把索引里的这条也清掉（Caches 会被系统清）。
    static func load(sourceId: String, bookUrl: String) -> Entry? {
        let key = cacheKey(sourceId: sourceId, bookUrl: bookUrl)
        lock.lock()
        defer { lock.unlock() }
        cleanLegacyOnce()
        var index = readIndex()
        guard index[key] != nil else {
            return nil
        }
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url) else {
            index.removeValue(forKey: key)
            writeIndex(index)
            return nil
        }
        guard let entry = try? decoder.decode(Entry.self, from: data) else {
            index.removeValue(forKey: key)
            writeIndex(index)
            return nil
        }
        // 【2026-11-29 完整性】上游说有 N 集、缓存里却少于 N：残缺条目。命中它就是永远只显示前几集，
        // 而且 savedAt 新鲜、连静默刷新都不触发。当作未命中：索引 + 文件一起删，这次老实走网络
        if isIncomplete(entry) {
            index.removeValue(forKey: key)
            writeIndex(index)
            _ = try? FileManager.default.removeItem(at: url)
            return nil
        }
        return entry
    }

    /// 超过 freshInterval 没刷新过就算过期
    static func isStale(_ entry: Entry) -> Bool {
        Date().timeIntervalSince(entry.savedAt) > freshInterval
    }

    /// 残缺条目：上游给了总数（>1）但缓存里的章节少于它。0 = 上游没给，判断不了，当完整
    static func isIncomplete(_ entry: Entry) -> Bool {
        entry.totalChapters > 1 && entry.episodes.count < entry.totalChapters
    }

    // MARK: - 内存命中层（已解码，零解码秒开）

    /// 只查内存层：同步、不碰磁盘、不解码，给主线程用。命中就挪到最近使用位置。
    static func peek(sourceId: String, bookUrl: String) -> Loaded? {
        let key = cacheKey(sourceId: sourceId, bookUrl: bookUrl)
        memLock.lock()
        defer { memLock.unlock() }
        guard let hit = memoryPeek(key: key) else {
            return nil
        }
        // 内存层和磁盘一个规矩：残缺条目当未命中，顺手从内存层删掉（磁盘那份等 load() 去删）
        if isIncomplete(hit.entry) {
            memory.removeAll { $0.key == key }
            return nil
        }
        return hit
    }

    /// 主线程专用：先 peek；未命中就把「读索引 → 读文件 → 解码」整段放到后台
    /// （detached 任务里照旧拿 lock），解码后顺手把 entry.rows 转好，写进内存层再返回。
    /// 调用方 await 之后回到主线程，再改 @State。
    static func loadOffMain(sourceId: String, bookUrl: String) async -> Loaded? {
        if let hit = peek(sourceId: sourceId, bookUrl: bookUrl) {
            return hit
        }
        let key = cacheKey(sourceId: sourceId, bookUrl: bookUrl)
        let loaded: Loaded? = await Task.detached(priority: .userInitiated) { () -> Loaded? in
            // 同步 load() 保留给后台调用方；这里就在后台线程里用它读盘 + 解码
            guard let entry = load(sourceId: sourceId, bookUrl: bookUrl) else {
                return nil
            }
            return Loaded(entry: entry, rows: entry.rows)
        }.value
        if let loaded = loaded {
            memLock.lock()
            memoryStore(key: key, loaded: loaded)
            memLock.unlock()
        }
        return loaded
    }

    /// 调用方必须已拿 memLock。命中就挪到尾部（最近使用）
    private static func memoryPeek(key: String) -> Loaded? {
        guard let i = memory.firstIndex(where: { $0.key == key }) else {
            return nil
        }
        let item = memory.remove(at: i)
        memory.append(item)
        return item.loaded
    }

    /// 调用方必须已拿 memLock。写进去 + 按 LRU 收缩（本数、总行数两条上限）
    private static func memoryStore(key: String, loaded: Loaded) {
        memory.removeAll { $0.key == key }
        memory.append((key, loaded))
        while memory.count > maxMemoryBooks {
            memory.removeFirst()
        }
        while memory.count > 1 {
            let totalRows = memory.reduce(0) { $0 + $1.loaded.rows.count }
            if totalRows <= maxMemoryRows {
                break
            }
            memory.removeFirst()
        }
    }

    // MARK: - 写

    /// 落盘。空列表不缓存（没内容可秒开）；超过 maxEpisodes 不缓存。
    static func save(sourceId: String, bookUrl: String, book: SharedBridge.BookCard,
                     rows: [SharedBridge.EpisodeRow], totalChapters: Int) {
        guard !rows.isEmpty, rows.count <= maxEpisodes else {
            return
        }
        // 【2026-11-29 完整性】蜻蜓详情曾只返回 1 集却带真实 trackCount（310）：「1 集 / 共 310 集」
        // 的残缺条目一旦落盘，下次命中就是永远只显示 1 集。拒绝写入，让下次老老实实走网络
        guard !(totalChapters > 1 && rows.count <= 1) else {
            return
        }
        let key = cacheKey(sourceId: sourceId, bookUrl: bookUrl)
        // [回归C R2] 部分结果不许覆盖完整缓存。
        // 场景：先拿到 85 集完整缓存 → 10 分钟后再打开走网络刷新 → 酷我限流只回 10 集 →
        // 这里用 10 行覆盖 85 行 → 下次 load 判 isIncomplete 把整本缓存删掉 →
        // 用户体感是"越点越慢、每次都要重新加载"。
        // 判据：旧条目是完整的、而新结果更少 → 保留旧的（宁可用旧数据，也不要把可用缓存擦掉）。
        // peek 返回的是 Loaded { entry, rows }，不是 Entry 本身。
        // 【锁序】peek 拿 memLock，下面那段拿 lock。全流程固定「先 peek（锁外）→ 再 lock」，
        // lock 内不再回调 peek（NSLock 不可重入，顺序反了就是死锁）。
        let memOld = peek(sourceId: sourceId, bookUrl: bookUrl)
        if let old = memOld,
           old.entry.totalChapters > 1,
           old.rows.count >= old.entry.totalChapters,    // 旧的是完整的
           rows.count < old.rows.count {                 // 新的更少
            return
        }
        let entry = Entry(key: key, savedAt: Date(), book: book, totalChapters: totalChapters,
                          episodes: rows.map { Episode(row: $0) })
        lock.lock()
        cleanLegacyOnce()
        var index = readIndex()
        // [回归C R2 补] 内存层只留 maxMemoryBooks 本：旧条目被 LRU 挤掉后 peek 必然 miss，
        // 只靠内存判断的话，磁盘上那份完整缓存还是会被这次的部分结果覆盖。
        // 所以内存没命中时再读一次磁盘（索引 + 文件 + 解码），同样"旧的完整且更多就不写"。
        if memOld == nil,
           diskHasLongerCompleteEntryLocked(key: key, newCount: rows.count, index: index) {
            lock.unlock()
            return
        }
        // 【2026-11-29】encode 挪进 lock：静态 encoder 只有一份，原来这里在 lock 外用，
        // 和 load / writeIndex 的解码并发就是数据竞争。save 只在后台线程跑，拿着 lock 编码不卡主线程
        //（主线程的 peek 走的是 memLock，不碰这把锁）。
        guard let data = try? encoder.encode(entry) else {
            lock.unlock()
            return
        }
        guard prepareDirectory() else {
            lock.unlock()
            return
        }
        do {
            try data.write(to: fileURL(for: key), options: .atomic)
        } catch {
            lock.unlock()
            return
        }
        index[key] = Date().timeIntervalSince1970
        if index.count > maxEntries {
            // 按保存时间升序，最旧的先淘汰（索引 + 文件一起删）
            let oldest = index.sorted { $0.value < $1.value }
            let overflow = index.count - maxEntries
            for pair in oldest.prefix(overflow) {
                index.removeValue(forKey: pair.key)
                _ = try? FileManager.default.removeItem(at: fileURL(for: pair.key))
            }
        }
        writeIndex(index)
        lock.unlock()
        // 落盘成功顺手进内存层：下次打开连读盘 + 解码都省了。rows 就是入参，不用再 map 一遍；
        // save 只在后台任务里被调用，这里不会在主线程做转换。
        // 残缺条目（≥2 集但少于总数）不进内存层：peek 本来就不认它，塞进去只占地方
        if isIncomplete(entry) {
            return
        }
        memLock.lock()
        memoryStore(key: key, loaded: Loaded(entry: entry, rows: rows))
        memLock.unlock()
    }

    /// 调用方必须已拿 lock。
    ///
    /// 判「磁盘上那一条是不是完整的、而且比这次的新结果更多」——只有这种情况才拒绝覆盖。
    /// 存在的理由：内存层只有 maxMemoryBooks 本，旧条目被 LRU 挤掉后 peek 必然 miss，
    /// 只靠内存判断会让酷我限流回来的 10 集把磁盘上的 85 集整本覆盖掉。
    ///
    /// 为什么不用 load(sourceId:bookUrl:)：它自己会拿 lock（NSLock 不可重入），
    /// 而且会把残缺条目连文件一起删掉 —— 这里只需要"读一眼判完整"，不能有副作用。
    /// decoder 是共享静态实例，解码必须在 lock 内做，否则和 load/writeIndex 并发就是数据竞争。
    private static func diskHasLongerCompleteEntryLocked(key: String, newCount: Int,
                                                        index: [String: Double]) -> Bool {
        guard index[key] != nil,
              let data = try? Data(contentsOf: fileURL(for: key)),
              let old = try? decoder.decode(Entry.self, from: data) else {
            return false
        }
        return old.totalChapters > 1
            && old.episodes.count >= old.totalChapters
            && newCount < old.episodes.count
    }

    /// 后台落盘：大书的 JSON 编码 + 原子写有几十毫秒，别卡主线程首屏。
    /// 详情页两条成功路径（网络首开 / 缓存过期后的静默刷新）都走这里。
    static func saveInBackground(sourceId: String, bookUrl: String, book: SharedBridge.BookCard,
                                 rows: [SharedBridge.EpisodeRow], totalChapters: Int) {
        Task.detached(priority: .utility) {
            save(sourceId: sourceId, bookUrl: bookUrl, book: book,
                 rows: rows, totalChapters: totalChapters)
        }
    }

    // MARK: - 首页预取

    /// 首页调用：把最近听过的那本预热进缓存。只做这一本，失败不重试。
    /// 已有且未过期 → 什么都不做；否则后台取一次详情并落盘。
    static func prefetchRecent() async {
        guard let recent = LocalStore.loadRecent().first else {
            return
        }
        if let entry = load(sourceId: recent.sourceId, bookUrl: recent.bookUrl), !isStale(entry) {
            return
        }
        // 几千集的大书一次要翻几十页：不在冷启动时为它预热（用户真点开时再取）
        if LocalStore.recentBook(recent).trackCount > 800 {
            return
        }
        let flag = SharedBridge.CancelFlag()
        lock.lock()
        prefetchFlag = flag
        lock.unlock()
        defer {
            lock.lock()
            if prefetchFlag === flag {
                prefetchFlag = nil
            }
            lock.unlock()
        }
        guard let d = await SharedBridge.bookDetail(
            sourceId: recent.sourceId, bookUrl: recent.bookUrl,
            loadFullPages: true, cancel: flag) else {
            return
        }
        let header = SharedBridge.card(from: d.book)
        let rows = SharedBridge.rows(from: d)
        save(sourceId: recent.sourceId, bookUrl: recent.bookUrl,
             book: header, rows: rows, totalChapters: Int(d.book.trackCount))
    }

    /// 用户打开任何一本书时调用：预取正在跑就让它停，别占着全局 1 秒/次的限速队列
    static func cancelPrefetch() {
        lock.lock()
        let flag = prefetchFlag
        lock.unlock()
        flag?.cancel()
    }
}
