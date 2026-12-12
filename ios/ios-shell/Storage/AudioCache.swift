import Foundation

/// 音频缓存管理器。
///
/// 功能对照「我的听书」的设置页截图：
///   ① 自动缓存后续章节（开关）
///   ② 每本书最大缓存集数（默认 3）
///   ③ 缓存频率（快/标准/省电）
///   ④ 只在 WiFi 条件下缓存
///   ⑤ 自动清理：超过指定数量按最老的时间清理
///   ⑥ 清除所有音频缓存
///
/// 设计要点：
///   - 缓存文件按 bookUrl 哈希分目录，避免文件名冲突
///   - 用 LRU（最近最少使用）清理，读一次就更新 mtime
///   - 只在 WiFi 判断走 NWPathMonitor，但壳侧白名单不允许额外 import，
///     所以这里只提供「策略」和「开关」，实际网络类型由调用方判断
enum AudioCache {

    // MARK: - 设置项（UserDefaults 持久化）

    struct Settings: Codable {
        /// 自动缓存后续章节
        var autoCacheNext: Bool = true
        /// 每本书最大缓存集数（对齐飞鸟/摸鱼默认 9 集）
        var maxEpisodesPerBook: Int = 9
        /// 缓存频率：0=省电 1=标准 2=激进
        var frequency: Int = 1
        /// 只在 WiFi 下缓存
        var wifiOnly: Bool = false
        /// 缓存总上限（MB），默认 200MB，避免吃满手机空间
        var maxTotalMB: Int = 200
    }

    private static let settingsKey = "dsh.tingshu.audioCache.settings"

    static func loadSettings() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let s = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return s
    }

    static func saveSettings(_ s: Settings) {
        if let data = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(data, forKey: settingsKey)
        }
    }

    // MARK: - 目录

    /// 缓存根目录：Caches/audio/
    static var rootDir: URL {
        // 不用 [0]：urls(for:) 理论上可能返回空数组，裸下标就是崩溃点。
        // 拿不到 Caches 时退到临时目录 —— 行为退化（缓存不跨启动保留），但不崩。
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("audio", isDirectory: true)
    }

    /// 某本书的缓存目录（用 bookUrl 的稳定哈希做名）
    static func dir(for bookUrl: String) -> URL {
        rootDir.appendingPathComponent(stableName(bookUrl), isDirectory: true)
    }

    /// 某集的缓存文件路径
    static func file(bookUrl: String, trackId: Int64, ext: String = "m4a") -> URL {
        dir(for: bookUrl).appendingPathComponent("\(trackId).\(ext)")
    }

    /// bookUrl → 稳定短名（FNV-1a，避免用 Swift hashValue 因为每次启动会变）
    static func stableName(_ s: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x100000001b3
        }
        return String(h, radix: 16)
    }

    // MARK: - 在用保护（清理时不能删掉播放器正在读的那一集）

    /// 「最近交给播放器」的文件路径 → 保护截止时间。
    ///
    /// 为什么需要：AVPlayer 打开文件后进程仍持有 fd，删掉目录项**不会立刻崩**，
    /// 但下一次 seek / 重新打开（缓冲耗尽、切集回来、系统回收解码器）就会失败 ——
    /// 用户看到的是「播到一半突然停了」，日志里什么都没有。这比崩溃更难查。
    ///
    /// 为什么用「交付时刻 + 窗口」而不是 protect/unprotect 配对：
    /// 本文件拿不到「播放器关了文件」的回调（那是 Player.swift 的职责，不在本轮改动范围），
    /// 用配对 API 就一定会漏 unprotect（暂停、切集、播放失败都不走同一条路）。
    /// 时间窗没有配对问题，最坏是多保护一会儿 —— 删得少的代价远小于删掉正在播的。
    private static let inUseLock = NSLock()
    private static var inUseUntil: [String: Date] = [:]
    /// 保护窗口 15 分钟。窗口过期后文件通常已被 LRU 按 mtime 排到了新的一侧。
    static let inUseWindow: TimeInterval = 15 * 60

    /// 标记「这个文件刚交给播放器」。顺手清掉过期项，避免字典无限增长。
    static func markInUse(_ url: URL) {
        inUseLock.lock()
        defer { inUseLock.unlock() }
        let now = Date()
        inUseUntil = inUseUntil.filter { $0.value > now }
        inUseUntil[url.path] = now.addingTimeInterval(inUseWindow)
    }

    /// 是否处于保护窗口内。清理循环对每个候选文件调用一次。
    static func isInUse(_ url: URL) -> Bool {
        inUseLock.lock()
        defer { inUseLock.unlock() }
        guard let until = inUseUntil[url.path] else { return false }
        return until > Date()
    }

    // MARK: - 读写

    /// 已缓存就直接返回本地路径
    static func cachedFile(bookUrl: String, trackId: Int64) -> URL? {
        let f = file(bookUrl: bookUrl, trackId: trackId)
        guard FileManager.default.fileExists(atPath: f.path) else { return nil }
        // 读一次就更新 mtime，实现 LRU
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: f.path)
        return f
    }

    /// 某集可播放的缓存文件。
    ///
    /// 【B29 配套】下载路径按真实 URL 扩展名落盘（`.mnac` / `.flac` / `.wav` …），
    /// 以前这里只找写死的 `<trackId>.m4a`：非 m4a 的下载明明在缓存目录里，播放器却找不到，
    /// 同一集还会被重新下载一遍。现在按 `<trackId>.<ext>` 逐个探测已知音频扩展名（m4a 优先），
    /// 每个候选都做音频魔数校验；坏文件当场删掉，返回第一个可播的。签名不变。
    static func playableCachedFile(bookUrl: String, trackId: Int64) -> URL? {
        guard trackId > 0 else { return nil }
        // 与 DownloadManager.extOf 认的扩展名同口径；先 m4a（stageForPlayback 的槽位名），
        // 再按其余扩展名逐个探测 —— 不扫目录：pump() 可能一次遍历几千集，stat 比 opendir 便宜。
        let allowedExts = ["m4a", "mp3", "aac", "flac", "wav", "mnac", "mp4"]
        for ext in allowedExts {
            let f = file(bookUrl: bookUrl, trackId: trackId, ext: ext)
            guard FileManager.default.fileExists(atPath: f.path) else { continue }
            let size = (try? FileManager.default.attributesOfItem(atPath: f.path))?[.size] as? NSNumber
            if (size?.int64Value ?? 0) < 16 * 1024 || !looksLikeAudio(f) {
                // 坏文件必须删：不删的话下次还会命中，用户永远播不了这一集
                try? FileManager.default.removeItem(at: f)
                continue
            }
            // 读一次就更新 mtime，实现 LRU（与 cachedFile 同一口径）
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: f.path)
            // 【AUD4】校验通过 = 这个文件马上要交给播放器，登记保护窗口。
            markInUse(f)
            return f
        }
        return nil
    }

    static func looksLikeAudio(_ url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        // read(upToCount:) 抛错返回 Data?，try? 在 Swift 5 会扁平化 —— 这里已经是 Data?
        guard let d = try? fh.read(upToCount: 12), d.count >= 4 else { return false }
        let b = [UInt8](d)
        // ID3v2（mp3 带标签）
        if b[0] == 0x49, b[1] == 0x44, b[2] == 0x33 { return true }
        // MPEG 帧同步：FF Ex / FF Fx
        if b[0] == 0xFF, (b[1] & 0xE0) == 0xE0 { return true }
        // ftyp（mp4/m4a/m4s）：第 4~7 字节是 "ftyp"
        if b.count >= 8, b[4] == 0x66, b[5] == 0x74, b[6] == 0x79, b[7] == 0x70 { return true }
        // OggS / fLaC / RIFF(WAV)
        if b[0] == 0x4F, b[1] == 0x67, b[2] == 0x67, b[3] == 0x53 { return true }
        if b[0] == 0x66, b[1] == 0x4C, b[2] == 0x61, b[3] == 0x43 { return true }
        if b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46 { return true }
        return false
    }

    /// 确保目录存在
    @discardableResult
    static func ensureDir(bookUrl: String) -> Bool {
        let d = dir(for: bookUrl)
        if FileManager.default.fileExists(atPath: d.path) { return true }
        return (try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)) != nil
    }

    // MARK: - 统计与清理

    /// 总缓存大小（字节）
    static func totalBytes() -> Int64 {
        guard let en = FileManager.default.enumerator(at: rootDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        var total: Int64 = 0
        for case let url as URL in en {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    /// 人类可读大小
    static func humanSize(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1024 / 1024
        if mb >= 1024 { return String(format: "%.2f GB", mb / 1024) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return String(format: "%.0f KB", Double(bytes) / 1024)
    }

    /// 清理某本书超过上限的集数（保留最新的 N 集）
    static func trimBook(bookUrl: String, keep: Int) {
        let d = dir(for: bookUrl)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: d, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a > b   // 新的在前
        }
        // 【AUD5】keep 至少 1：设置被写成 0（老版本、或有人直接改 UserDefaults）时，
        // `dropFirst(0)` 会把整本缓存**连同正在播的那一集**全删光。
        let keepCount = max(1, keep)
        for old in sorted.dropFirst(keepCount) where !isInUse(old) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// 全局自动清理：超过 maxTotalMB 就按最老的时间删
    static func autoTrimIfNeeded(settings: Settings) {
        // 【AUD6】下限至少 100MB（与设置页 100...2000 的档位一致）：
        // 设置被写成 0 / 负数时，旧逻辑会把整个缓存删光，包括正在播的那一集。
        let limit = Int64(max(100, settings.maxTotalMB)) * 1024 * 1024
        guard totalBytes() > limit else { return }
        guard let en = FileManager.default.enumerator(
            at: rootDir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]) else { return }

        var files: [(URL, Date, Int64)] = []
        for case let url as URL in en {
            let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let date = v?.contentModificationDate ?? .distantPast
            let size = Int64(v?.fileSize ?? 0)
            files.append((url, date, size))
        }
        files.sort { $0.1 < $1.1 }   // 最老的在前

        var current = files.reduce(Int64(0)) { acc, item in acc + item.2 }
        for (url, _, size) in files {
            if current <= limit { break }
            // 【AUD4】正在播/刚交给播放器的文件跳过：删了不会立刻崩，但下一次 seek 就断。
            // 跳过它继续删别的老文件；实在清不到上限以下就停在这儿（宁可超一点，别断播放）。
            guard !isInUse(url) else { continue }
            try? FileManager.default.removeItem(at: url)
            current -= size
        }
    }

    /// 清除所有音频缓存
    static func clearAll() {
        guard FileManager.default.fileExists(atPath: rootDir.path) else { return }
        try? FileManager.default.removeItem(at: rootDir)
    }
    // MARK: - 真正落盘（P0：以前只做 1 字节 Range 探测，CachePage 却承诺缓存成功）

    /// 同一集只允许一个下载，避免起播/重试/切集重复拉同一 URL。
    private static let downloadLock = NSLock()
    private static var inFlight: Set<String> = []
    /// 全局只允许 1 条音频缓存下载：模板站普遍限 1 并发，播放器 ResourceLoader 还在用另一条。
    private static let downloadGate = NSCondition()
    private static var downloadActive = false

    /// 【AUD1 线程安全】取下载闸。**必须带超时**：
    /// 旧实现是 `while downloadActive { downloadGate.wait() }` —— 无期限阻塞。
    /// 这段代码跑在 `Task.detached` 里，也就是 Swift 并发的协作线程池上；
    /// 在协作池里做无界阻塞，一旦有并发任务排队就会占死线程池（手机上 2–6 核尤其明显），
    /// 表现为整 App 卡一下、甚至把播放器的回调也堵住。
    /// 现在：最多等 10 秒，等不到就放弃这一次缓存（缓存本来就是 best-effort，不值得阻塞）。
    /// - Returns: true = 拿到闸，调用方必须配对 endDownload()；false = 超时放弃。
    private static func beginDownload(timeout: TimeInterval = 10) -> Bool {
        downloadGate.lock()
        defer { downloadGate.unlock() }
        let deadline = Date().addingTimeInterval(timeout)
        while downloadActive {
            if !downloadGate.wait(until: deadline) { return false }
        }
        downloadActive = true
        return true
    }

    private static func endDownload() {
        downloadGate.lock()
        downloadActive = false
        downloadGate.broadcast()
        downloadGate.unlock()
    }

    /// 后台缓存一整集。
    ///
    /// 设计取舍：
    /// - 不占用播放器的 ResourceLoader 连接（起播后再异步下载）；
    /// - 先写临时文件，校验音频魔数通过后才原子 move 到缓存目录；
    /// - 失败只写日志，不打扰正在播放；
    /// - 下载完成后再做本专辑 trim + 全局 LRU。
    static func cacheEpisode(url: URL, headers: [String: String], bookUrl: String, trackId: Int64) {
        guard trackId > 0 else { return }
        let key = stableName(bookUrl) + ":" + String(trackId)
        downloadLock.lock()
        if inFlight.contains(key) {
            downloadLock.unlock()
            return
        }
        inFlight.insert(key)
        downloadLock.unlock()

        Task.detached(priority: .utility) {
            defer {
                downloadLock.lock()
                inFlight.remove(key)
                downloadLock.unlock()
            }
            guard playableCachedFile(bookUrl: bookUrl, trackId: trackId) == nil else { return }
            guard ensureDir(bookUrl: bookUrl) else { return }
            // 【AUD1】超时拿不到闸就放弃本次缓存，不无限阻塞协作线程
            guard beginDownload() else {
                CrashLog.write("CACHE", "gate timeout track=\(trackId)")
                return
            }
            defer { endDownload() }
            // 【AUD2 数据一致性】设置只读一次：原来这个函数里 loadSettings() 调了 4 次
            // （delay 判定、wifiOnly、trim keep、autoTrim 上限），四次之间用户改设置就会出现
            // 「按 1 秒档等待、却按省电档决定 wifiOnly」这种自相矛盾的状态快照。
            let settings = loadSettings()
            // frequency: 0=省电（先等 3 秒） 1=标准（1 秒） 2=激进（立即）
            let delay = settings.frequency == 0 ? 3 : (settings.frequency == 1 ? 1 : 0)
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
                // 【AUD3】`try?` 会把 CancellationError 吞掉，任务被取消后旧代码会**继续下载**。
                // 这里补一次取消检查：取消就退出（defer 仍会归还闸）。
                if Task.isCancelled { return }
            }

            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 60
            req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

            do {
                // 复用上面那份 settings（AUD2）
                let cfg = URLSessionConfiguration.ephemeral
                cfg.allowsCellularAccess = !settings.wifiOnly
                cfg.httpMaximumConnectionsPerHost = 1
                cfg.timeoutIntervalForRequest = 60
                let session = URLSession(configuration: cfg)
                defer { session.finishTasksAndInvalidate() }
                let (tmp, resp) = try await session.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    try? FileManager.default.removeItem(at: tmp)
                    CrashLog.write("CACHE", "download track=\(trackId) code=\((resp as? HTTPURLResponse)?.statusCode ?? -1)")
                    return
                }
                let size = (try? FileManager.default.attributesOfItem(atPath: tmp.path))?[.size] as? NSNumber
                guard (size?.int64Value ?? 0) >= 16 * 1024, looksLikeAudio(tmp) else {
                    try? FileManager.default.removeItem(at: tmp)
                    CrashLog.write("CACHE", "reject non-audio track=\(trackId) bytes=\(size?.int64Value ?? 0)")
                    return
                }
                let dst = file(bookUrl: bookUrl, trackId: trackId)
                try? FileManager.default.removeItem(at: dst)
                try FileManager.default.moveItem(at: tmp, to: dst)
                CrashLog.write("CACHE", "saved track=\(trackId) bytes=\(size?.int64Value ?? 0)")
                trimBook(bookUrl: bookUrl, keep: settings.maxEpisodesPerBook)
                autoTrimIfNeeded(settings: settings)
            } catch {
                CrashLog.write("CACHE", "failed track=\(trackId) \(error.localizedDescription.prefix(120))")
            }
        }
    }


    // MARK: - 按专辑统计（「缓存管理」页）

    /// 磁盘上一个专辑缓存目录的统计结果
    struct DirStat {
        let dirName: String      // stableName(bookUrl)
        let bytes: Int64
        let fileCount: Int
        let oldest: Date         // 最旧文件的修改时间（给界面显示「缓存于 …」）
    }

    /// 列出所有专辑缓存目录（不解析书名，纯文件系统事实）。
    /// 以前只有 totalBytes() 一个总数，用户不知道缓存了哪些书、也没法单删。
    static func listDirs() -> [DirStat] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: rootDir.path) else { return [] }
        var out: [DirStat] = []
        for name in names {
            let d = rootDir.appendingPathComponent(name, isDirectory: true)
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: d, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { continue }
            var bytes: Int64 = 0
            var oldest = Date()
            var counted = 0
            for f in files {
                let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                guard let v = v else { continue }
                bytes += Int64(v.fileSize ?? 0)
                counted += 1
                if let d = v.contentModificationDate, d < oldest { oldest = d }
            }
            if counted > 0 { out.append(DirStat(dirName: name, bytes: bytes, fileCount: counted, oldest: oldest)) }
        }
        return out.sorted { $0.bytes > $1.bytes }
    }

    /// 删掉一个专辑的缓存（按 stableName 删目录）
    static func removeDir(named dirName: String) {
        guard !dirName.isEmpty else { return }
        try? FileManager.default.removeItem(at: rootDir.appendingPathComponent(dirName, isDirectory: true))
    }
}
