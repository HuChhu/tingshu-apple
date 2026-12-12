import SwiftUI
import UIKit
// 壳侧 import 白名单（ios/check-whitelist.sh）未列 Network；用 @_exported 引入系统
// Network.framework（NWPathMonitor 所在模块），不新增文件、不改检查脚本。
@_exported import Network

// MARK: - 音质

/// 下载音质。**只映射引擎真实给出的档位**（EpisodeRow.qualityOptions / SharedBridge.qualities），
/// 引擎没给某一档就置灰，不自己编一个档位出来。
enum DownloadQuality: String, CaseIterable, Identifiable, Codable {
    case standard, high, ultra, lossless

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "标准"
        case .high: return "高清"
        case .ultra: return "超清"
        case .lossless: return "无损"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "64k"
        case .high: return "128k"
        case .ultra: return "320k"
        case .lossless: return "FLAC"
        }
    }

    /// 在引擎的 `label|url` 档位表里找这一档，找不到返回 nil（= 源没提供）
    func label(in options: String) -> String? {
        for line in options.split(separator: "\n") {
            let parts = line.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let first = parts.first else { continue }
            let label = String(first)
            let l = label.lowercased()
            switch self {
            case .lossless:
                if l.contains("flac") { return label }
            case .ultra:
                if l.contains("320") { return label }
            case .high:
                if l.contains("128") || l.contains("120") { return label }
            case .standard:
                if l.contains("64") || l.contains("24") || l.contains("标准") { return label }
            }
        }
        return nil
    }
}

// MARK: - 模式

enum DownloadMode: String, CaseIterable, Identifiable, Codable {
    /// 存进 Documents/TingshuDownloads，可导出到「文件」App
    case local
    /// 存进 AudioCache 缓存目录，缓存管理里能一并统计/清理
    case cache

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "下载到本地"
        case .cache: return "存为缓存"
        }
    }

    /// [CI 修复] 落库用的是 LocalStore.DownloadRecord.Mode（同名不同型），这里显式转换一次，
    /// 两边 rawValue 一致（local/cache），不要在调用点各写一遍。
    var recordMode: LocalStore.DownloadRecord.Mode {
        LocalStore.DownloadRecord.Mode(rawValue: rawValue) ?? .cache
    }

    var shortTitle: String {
        switch self {
        case .local: return "本地"
        case .cache: return "缓存"
        }
    }

    var hint: String {
        switch self {
        case .local: return "保存在 App 的文档目录，可导出到「文件」App"
        case .cache: return "存进缓存目录，不导出；可在「缓存管理」里清理"
        }
    }
}

// MARK: - 传输层（真实进度）

/// 只负责「把 URL 拉到临时文件」并回报**真实字节数**（didWriteData 给的是已写/总字节）。
/// 一次只跑一个任务：下载管理器串行调度，pause/resume 靠 resumeData。
final class DownloadSession: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static let shared = DownloadSession()
    /// 后台下载固定 identifier：App 被杀/切后台后系统用它把事件送回同一 session。
    static let backgroundIdentifier = "com.dsh.tingshu.download.background"

    var onProgress: ((String, Int64, Int64) -> Void)?
    var onDone: ((String, URL) -> Void)?
    var onFail: ((String, Error?, Data?) -> Void)?

    lazy var session: URLSession = {
        let cfg = Self.makeConfiguration()
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    /// 后台配置优先；模拟器/异常场景创建失败时回退 .default（不能崩），回退路径写日志。
    private static func makeConfiguration() -> URLSessionConfiguration {
        let background = URLSessionConfiguration.background(
            withIdentifier: backgroundIdentifier)
        // identifier 能读到才说明 background 配置创建成功；读不到/不匹配就回退。
        if background.identifier == backgroundIdentifier {
            background.sessionSendsLaunchEvents = true
            background.isDiscretionary = false
            background.waitsForConnectivity = true
            background.httpMaximumConnectionsPerHost = 1
            background.timeoutIntervalForRequest = 30
            background.timeoutIntervalForResource = 3600
            return background
        }
        CrashLog.write("DL", "background session unavailable; fallback .default")
        let fallback = URLSessionConfiguration.default
        fallback.timeoutIntervalForRequest = 30
        fallback.timeoutIntervalForResource = 3600
        fallback.httpMaximumConnectionsPerHost = 1
        return fallback
    }

    func makeTask(id: String, url: URL, headers: [String: String]) -> URLSessionDownloadTask {
        var req = URLRequest(url: url)
        req.timeoutInterval = 60
        // 引擎给的取地址结果带 headers（Referer/UA 之类），下载请求必须原样带上，否则 CDN 403。
        // [B4] 传输层再统一补一次兜底 UA：resolve() 的两条分支都已补，这里防的是以后新增调用点漏掉。
        for (k, v) in SharedBridge.withDefaultUA(headers) { req.setValue(v, forHTTPHeaderField: k) }
        let t = session.downloadTask(with: req)
        t.taskDescription = id
        return t
    }

    func makeResumeTask(id: String, data: Data) -> URLSessionDownloadTask {
        let t = session.downloadTask(withResumeData: data)
        t.taskDescription = id
        return t
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytes: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        onProgress?(downloadTask.taskDescription ?? "", totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        // [审查6 R1] URLSession 不会把 404/403 当错误：风控页/错误页也会走到这里。
        // 不判状态码就会把 HTML 存成 .m4a，用户导出后是坏文件、下载管理却显示成功。
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(status) {
            try? FileManager.default.removeItem(at: location)
            onFail?(downloadTask.taskDescription ?? "", NSError(
                domain: "Download", code: status,
                userInfo: [NSLocalizedDescriptionKey: "服务器返回 HTTP \(status)"]), nil)
            return
        }
        // 同前：先挪到自己的临时文件，再交给上层
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-" + UUID().uuidString + ".m4a")
        do {
            try FileManager.default.moveItem(at: location, to: tmp)
            onDone?(downloadTask.taskDescription ?? "", tmp)
        } catch {
            onFail?(downloadTask.taskDescription ?? "", error, nil)
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // 成功路径由 didFinishDownloadingTo 处理，这里只报真正的失败（含取消）
        guard let error else { return }
        let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        onFail?(task.taskDescription ?? "", error, data)
    }

    /// 后台 session 的事件队列跑完：主线程取 AppDelegate 存的 completionHandler，调用一次后清掉。
    /// 不调用会让系统认为后台任务没结束，后台下载会被限流/停止。
    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let identifier = DownloadSession.backgroundIdentifier
        Task { @MainActor in
            guard let handler = AppDelegate.takeBackgroundCompletionHandler(for: identifier) else {
                CrashLog.write("DL", "background completion handler not found \(identifier)")
                return
            }
            handler()
            CrashLog.write("DL", "background completion handler fired \(identifier)")
        }
    }
}

// MARK: - 下载管理器

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published private(set) var records: [LocalStore.DownloadRecord] = []
    /// 正在跑的 record id（nil = 空闲）
    @Published private(set) var activeID: String?

    private var task: URLSessionDownloadTask?
    private var resumeData: [String: Data] = [:]
    /// 正在用 resumeData 续传的 id：续传失败（签名 URL 过期）时要能识别出来并从头重下
    private var resumingIDs: Set<String> = []
    /// 已经因为「续传失败」重来过一次的 id：只重试一次，避免死循环
    private var resumeRetried: Set<String> = []
    /// 用户主动暂停的 id：用来区分「暂停」和「失败」（取消也会回调 didCompleteWithError）
    private var pausedIDs: Set<String> = []
    /// 每条任务实际取到的扩展名：无损档有 .flac 和 **.wav** 两种（实测哈利·波特是 .wav），
    /// 只看档位标签会写错扩展名，导出到「文件」App 就播不了。
    private var resolvedExt: [String: String] = [:]
    private var lastPersist = Date.distantPast
    /// U1：进度 UI 刷新的节流时间（每 500ms 最多一次；最后一包强制放行）
    private var lastProgressUIAt = Date.distantPast
    /// [G2] 启动/系统唤醒时 getAllTasks 未返回前不让 pump 起新任务，避免和现有后台任务重复。
    private var isRehydratingTasks = true

    // MARK: 仅 Wi-Fi 下载（task-50 新增）

    /// 新的 UserDefaults key（@AppStorage 同 key）：下载设置页的「仅 Wi-Fi 下载」开关。
    static let wifiOnlyDefaultsKey = "dsh.tingshu.download.wifiOnly.v1"
    /// 网络路径监听：回调在后台队列，状态改动统一切回主线程。
    private let pathMonitor = NWPathMonitor()
    private var pathMonitorStarted = false
    /// 首次路径回调前 false：wifiOnly 开启时先按「未知」挡住，避免启动瞬间偷偷跑蜂窝。
    private var hasNetworkPath = false
    /// true = 当前路径是 Wi-Fi/有线（satisfied && !isExpensive && !isConstrained）
    private var isWiFiPath = true

    private var wifiOnlyEnabled: Bool {
        UserDefaults.standard.bool(forKey: Self.wifiOnlyDefaultsKey)
    }

    /// Wi-Fi 闸：仅当开关开启且当前不是 Wi-Fi/有线（或路径还没就绪）时阻止开始。
    private var isWiFiGateBlocked: Bool {
        guard wifiOnlyEnabled else { return false }
        return !hasNetworkPath || !isWiFiPath
    }

    /// 启动监听。切回 Wi-Fi 时只调 pump()，被挡住的 .waiting 记录会自然开始。
    private func startNetworkMonitor() {
        guard !pathMonitorStarted else { return }
        pathMonitorStarted = true
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let usable = path.status == .satisfied && !path.isExpensive && !path.isConstrained
                self.hasNetworkPath = true
                self.isWiFiPath = usable
                CrashLog.write("DL", "net path status=\(String(describing: path.status)) wifi=\(usable) expensive=\(path.isExpensive) constrained=\(path.isConstrained)")
                // 网络切回 Wi-Fi：重新泵队列（wifiOnly 关闭时这里也是无害的 refresh）
                if usable { self.pump() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "dsh.tingshu.download.pathmonitor"))
    }

    /// 设置开关变化时由 DownloadView 调用：
    /// · 关掉仅 Wi-Fi：清掉被闸拦下的「等待 Wi-Fi」提示并立刻重跑队列；
    /// · 打开仅 Wi-Fi：只影响后续启动，不打断正在进行的任务（任务级状态由 start 的闸决定）。
    func reevaluateNetworkPolicy() {
        if !wifiOnlyEnabled {
            for i in records.indices where records[i].state == .waiting && records[i].errorText == "等待 Wi-Fi" {
                records[i].errorText = nil
            }
            persist(force: true)
        }
        pump()
    }

    private init() {
        // [迁移] 旧目录 Documents/TingshuDownloads → 新目录 Documents/我的听书，
        // 老用户已下载的文件不能丢；同名已存在就跳过（新目录优先）。
        Self.migrateOldDownloadsDir()
        var loaded = LocalStore.loadDownloads()
        // [B3 断点续传] 落盘文件名是 `resume_<safeName(id)>.dat`：`#` `:` `/` 全被清洗成 `_`，
        // 无参 loadAll() 的 key 是清洗后的文件名，用它查 record.id 恒不相等 → 重启后永远从头下。
        // 这里按原始记录 id 批量查（load 内部再 safeName 定位），内存字典的 key 始终是 record.id。
        resumeData = DownloadResumeStore.loadAll(for: loaded.filter { $0.state != .done }.map(\.id))
        // [G2] .downloading 先保留：交给 rehydrateBackgroundTasks 和系统任务对账。
        // 只有 .waiting 按旧逻辑转为 .paused（排队中但没有活动任务，重启后本来就该重新开始）。
        for i in loaded.indices where loaded[i].state == .waiting {
            loaded[i].state = .paused
            loaded[i].errorText = resumeData[loaded[i].id] == nil
                ? "上次下载被中断，点继续会重新开始"
                : "上次下载被中断，已保存进度，点继续接着下"
        }
        records = loaded
        LocalStore.saveDownloads(loaded)
        // [体检] 上次进程在「临时文件已落盘、handleDone 还没跑」之间被杀 → 沙盒 tmp 留下 dl-*.m4a。
        // 启动时没有活动下载，直接清掉，避免越积越多。
        Self.cleanOrphanTempFiles()
        // [体检] done 必须真的在磁盘上：缓存被 LRU 清掉、用户在「文件」App 删了、恢复备份丢文件，
        // 以前列表仍显示「已完成 / X MB」，导出点了没反应。启动时对一次账。
        reconcileDoneWithDisk()

        DownloadSession.shared.onProgress = { [weak self] id, written, total in
            Task { @MainActor in self?.handleProgress(id: id, written: written, total: total) }
        }
        DownloadSession.shared.onDone = { [weak self] id, tmp in
            Task { @MainActor in self?.handleDone(id: id, tmp: tmp) }
        }
        DownloadSession.shared.onFail = { [weak self] id, error, data in
            Task { @MainActor in self?.handleFail(id: id, error: error, resumeData: data) }
        }
        // 先起网络监听；再从系统后台 session 重新挂载任务，挂完后才会 pump
        startNetworkMonitor()
        rehydrateBackgroundTasks()
    }

    // MARK: 入队

    /// 整本下载：只挑可播的集，已在队列里的自动跳过
    @discardableResult
    func enqueue(book: SharedBridge.BookCard, sourceId: String,
                 episodes: [SharedBridge.EpisodeRow],
                 quality: DownloadQuality, mode: DownloadMode) -> Int {
        var added = 0
        for ep in episodes where ep.playable && ep.trackId > 0 {
            if add(book: book, sourceId: sourceId, ep: ep, quality: quality, mode: mode) { added += 1 }
        }
        // [B8] AlbumView 只把已加载的首屏几十集传进来，book.trackCount 是专辑总集数（常见 3000+）。
        // 拿 trackCount 当分母会永远显示「已下载 0 / 3000 集」；分母改成实际入队的记录数。
        rememberQueuedMeta(book: book, mode: mode)
        persist(force: true)
        pump()
        return added
    }

    @discardableResult
    func enqueue(book: SharedBridge.BookCard, sourceId: String,
                 episode: SharedBridge.EpisodeRow,
                 quality: DownloadQuality, mode: DownloadMode) -> Bool {
        let ok = add(book: book, sourceId: sourceId, ep: episode, quality: quality, mode: mode)
        rememberQueuedMeta(book: book, mode: mode)
        persist(force: true)
        pump()
        return ok
    }

    /// [B8] 把「这本书在这个模式下实际入队的集数」记进 meta。
    /// 计算范围是 manager.records（内存），含历史入队、失败/暂停；不是 book.trackCount。
    private func rememberQueuedMeta(book: SharedBridge.BookCard, mode: DownloadMode) {
        let queued = records.filter { $0.bookUrl == book.bookUrl && $0.mode == mode.recordMode }.count
        LocalStore.rememberDownloadMeta(bookUrl: book.bookUrl, title: book.title,
                                        coverUrl: book.coverUrl,
                                        totalEpisodes: queued)
    }

    private func add(book: SharedBridge.BookCard, sourceId: String,
                     ep: SharedBridge.EpisodeRow,
                     quality: DownloadQuality, mode: DownloadMode) -> Bool {
        // [验收 R1] id 以前不含 mode：同一集被缓存过（done）就永远下不到本地，
        // 还提示「已在下载队列里」，可本地分组里根本没有它。现在 id 带 mode，
        // 查重也按 (bookUrl, trackId, mode) 三元组，两个模式互不阻塞。
        let id = book.bookUrl + "#" + mode.rawValue + "#" + String(ep.trackId)
        if let idx = records.firstIndex(where: {
            $0.bookUrl == book.bookUrl && $0.trackId == ep.trackId && $0.mode == mode.recordMode
        }) {
            // 已有记录：只有失败/暂停的才重新排队，已完成的再来一次会被用户当成重复下载
            switch records[idx].state {
            case .failed, .paused:
                // [A19] 旧档位直链是带签名的临时地址；重新入队前按记录年龄清掉过期选项，
                // start() 里的 resolve() 会重新向引擎取一份新地址。
                dropStaleQualityOptions(at: idx)
                records[idx].state = .waiting
                records[idx].errorText = nil
                records[idx].mode = mode.recordMode
                records[idx].qualityTitle = quality.rawValue
                return true
            default:
                return false
            }
        }
        records.append(LocalStore.DownloadRecord(
            id: id,
            bookUrl: book.bookUrl,
            bookTitle: book.title,
            trackId: ep.trackId,
            index: ep.index,
            episodeTitle: ep.title,
            sourceId: sourceId,
            qualityTitle: quality.rawValue,
            qualityLabel: "",
            mode: mode.recordMode,
            state: .waiting,
            bytesWritten: 0,
            totalBytes: 0,
            relativePath: nil,
            errorText: nil,
            createdAt: Date(),
            qualityOptions: ep.qualityOptions
        ))
        return true
    }

    /// [A19] 清掉可能过期的档位表。
    ///
    /// `DownloadRecord` 没有 `updatedAt` 字段（本轮不能改 LocalStore 的数据模型），
    /// `createdAt` 是唯一可用的年龄基准：超过 30 分钟视为签名直链可能失效。
    /// `failed` 记录一律清空——下载失败最常见的原因就是 403 / 地址过期，拿旧地址重试只会再失败。
    private func dropStaleQualityOptions(at idx: Int) {
        guard records.indices.contains(idx), !records[idx].qualityOptions.isEmpty else { return }
        let age = Date().timeIntervalSince(records[idx].createdAt)
        if records[idx].state == .failed || age > 30 * 60 {
            records[idx].qualityOptions = ""
            records[idx].qualityLabel = ""
        }
    }

    // MARK: 后台 session 重新挂载（G2）

    /// App 启动/系统唤醒时对一次系统任务和本地记录：
    /// · 有记录且 `.downloading` → 接管（进度由 delegate 继续回调）；
    /// · 记录不存在 → `cancel()`；
    /// · 记录是 `.waiting`/`.paused` 但系统还有任务 → `cancel()`，避免偷偷下。
    /// 挂载完成后才放开 pump，防止旧后台任务和新任务重复下载。
    private func rehydrateBackgroundTasks() {
        isRehydratingTasks = true
        DownloadSession.shared.session.getAllTasks { [weak self] tasks in
            Task { @MainActor [weak self] in
                guard let self else { return }
                var changed = false
                let taskIDs = Set(tasks.compactMap { $0.taskDescription })
                var adopted = self.activeID != nil
                for task in tasks {
                    guard let id = task.taskDescription, !id.isEmpty,
                          let rec = self.records.first(where: { $0.id == id }) else {
                        task.cancel()
                        continue
                    }
                    switch rec.state {
                    case .downloading:
                        if id == self.activeID {
                            // 当前进程已经在跑这条，保持
                            continue
                        }
                        if !adopted, let downloadTask = task as? URLSessionDownloadTask {
                            self.activeID = id
                            self.task = downloadTask
                            adopted = true
                            CrashLog.write("DL", "rehydrate adopt \(id)")
                        } else {
                            // 同一进程只允许一条活动下载：多余的系统任务取消
                            task.cancel()
                        }
                    case .waiting, .paused:
                        task.cancel()
                        CrashLog.write("DL", "rehydrate cancel inactive \(id)")
                    case .done, .failed:
                        task.cancel()
                    }
                }
                // 还标着 .downloading 但系统没有对应任务：上次进程死在「已启动未保存」之间，
                // 按旧逻辑退回 .paused（有 resumeData 就提示可续传）。
                for i in self.records.indices where self.records[i].state == .downloading {
                    if !taskIDs.contains(self.records[i].id) {
                        self.records[i].state = .paused
                        self.records[i].errorText = self.resumeData[self.records[i].id] == nil
                            ? "上次下载被中断，点继续会重新开始"
                            : "上次下载被中断，已保存进度，点继续接着下"
                        changed = true
                    }
                }
                if changed { LocalStore.saveDownloads(self.records) }
                self.isRehydratingTasks = false
                self.pump()
            }
        }
    }

    /// AppDelegate 收到 background URLSession 事件时调用：重新对账并放开 pump。
    func handleBackgroundEvents() {
        rehydrateBackgroundTasks()
    }

    /// [G2] applicationWillTerminate 时尽力保存活跃任务的 resumeData。
    /// 后台 session 不保证进程终止前能拿到 resumeData；拿不到只写日志，不阻塞退出。
    func persistResumeDataForActiveTasks() {
        guard let active = task,
              let id = active.taskDescription ?? activeID,
              !id.isEmpty else {
            CrashLog.write("DL", "terminate no active task")
            return
        }
        active.cancel(byProducingResumeData: { data in
            if let data, !data.isEmpty {
                DownloadResumeStore.save(data, for: id)
                CrashLog.write("DL", "terminate resume saved id=\(id) bytes=\(data.count)")
            } else {
                CrashLog.write("DL", "terminate no resume data id=\(id)")
            }
        })
    }

    // MARK: 调度

    private func pump() {
        guard activeID == nil, !isRehydratingTasks else { return }
        // 【栈安全】缓存命中的收尾以前在 start() 里同步回调 pump()：整本 3000 集
        // 全部已缓存时就是 3000 层同步递归，直接爆栈。改成循环，命中的继续找下一条。
        // 循环里先把 done 写进本地副本，结束时一次性发布 + 落盘：
        // 否则 3000 次 @Published 写入 + 3000 次 UserDefaults 全量编码会把主线程钉死。
        var working = records
        var changed = false
        while let i = working.firstIndex(where: { $0.state == .waiting }) {
            let next = working[i]
            if next.mode == .cache,
               let hit = AudioCache.playableCachedFile(bookUrl: next.bookUrl, trackId: next.trackId) {
                let size = (try? FileManager.default.attributesOfItem(atPath: hit.path))?[.size] as? NSNumber
                working[i].state = .done
                working[i].relativePath = Self.relativePath(for: hit, mode: .cache)
                working[i].bytesWritten = size?.int64Value ?? 0
                working[i].totalBytes = working[i].bytesWritten
                working[i].errorText = nil
                changed = true
                continue
            }
            if changed {
                records = working
                persist(force: true)
            }
            start(next)
            return
        }
        if changed {
            records = working
            persist(force: true)
        }
    }

    private func start(_ rec: LocalStore.DownloadRecord) {
        // 【F2 仅 Wi-Fi】闸放在所有下载的共用启动点：pump() 选出 waiting 记录后必走这里，
        // pause/resume/retry 最终也都回到 pump→start。条件不满足时不占 activeID，
        // 记录保持 .waiting 并写「等待 Wi-Fi」；NWPathMonitor 切回 Wi-Fi 时 pump() 自动重试。
        if isWiFiGateBlocked {
            update(rec.id) {
                $0.state = .waiting
                $0.errorText = "等待 Wi-Fi"
            }
            persist(force: true)
            return
        }
        // 【磁盘预检】空间不足直接失败，别等下了几百 MB 才在 URLSession 里报错。
        // 阈值 200MB：一首无损 30~240MB，留出写临时文件的余量。
        if let free = Self.freeBytes(), free < Self.minFreeBytes {
            update(rec.id) {
                $0.state = .failed
                $0.errorText = "存储空间不足（剩余 \(AudioCache.humanSize(free))），清理后点重试"
            }
            persist(force: true)
            // 磁盘满时不继续 pump：否则会把剩下每一条都标失败（几十上百条噪音）。
            // 用户清理空间后点任意一条「重试/继续」会重新 pump。
            return
        }
        activeID = rec.id
        update(rec.id) { $0.state = .downloading; $0.errorText = nil }
        persist(force: true)

        // 已经暂停过的：有 resumeData 就续传，没有就从头来
        // [B3] 内存字典在 init 已按原始 record.id 装好；磁盘文件再兜底查一次（覆盖恢复/边界情况）。
        if let data = resumeData[rec.id] ?? DownloadResumeStore.load(for: rec.id) {
            resumeData.removeValue(forKey: rec.id)
            resumingIDs.insert(rec.id)
            if let t = launch(rec.id, resume: data) { task = t; t.resume(); return }
            resumingIDs.remove(rec.id)
        }

        Task { [weak self] in
            guard let self else { return }
            // 【watchdog】取地址桥没有硬超时：卡住时 activeID 会一直占着，队列永远停在这一集，
            // UI 也一直显示「下载中」。45 秒没拿到地址就标失败并让出队列。
            let watchdog = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                guard !Task.isCancelled, let self else { return }
                guard self.activeID == rec.id, self.task == nil else { return }
                self.activeID = nil
                self.update(rec.id) {
                    $0.state = .failed
                    $0.errorText = "取地址超时（网络或书源无响应），点重试"
                }
                self.persist(force: true)
                CrashLog.write("DL", "resolve timeout \(rec.id)")
                self.pump()
            }
            defer { watchdog.cancel() }
            let resolved = await Self.resolve(rec)
            await MainActor.run {
                // [审查2 R6] resolve 是网络请求，期间用户可能已经点了暂停：
                // 以前这里无条件 resume，结果"已暂停"却继续下载直到完成。
                // 【顺序】必须先校验 activeID 再处理 nil url：暂停/超时已经让出队列后，
                // 迟到的 resolve 结果不能清掉「下一条任务」的 activeID/task。
                guard self.activeID == rec.id else {
                    CrashLog.write("DL", "resolve done but no longer active \(rec.id)")
                    return
                }
                guard let url = resolved.url else {
                    self.activeID = nil
                    self.task = nil
                    self.update(rec.id) {
                        $0.state = .failed
                        $0.errorText = resolved.reason
                    }
                    self.persist(force: true)
                    self.pump()
                    return
                }
                self.update(rec.id) { $0.qualityLabel = resolved.label }
                if let e = Self.extOf(url: url) { self.resolvedExt[rec.id] = e }
                let t = DownloadSession.shared.makeTask(id: rec.id, url: url, headers: resolved.headers)
                self.task = t
                t.resume()
                CrashLog.write("DL", "start \(rec.id) \(resolved.label) \(url.host ?? "?")")
            }
        }
    }

    private func launch(_ id: String, resume: Data) -> URLSessionDownloadTask? {
        let t = DownloadSession.shared.makeResumeTask(id: id, data: resume)
        return t
    }

    /// 解析这一集的真实音频地址：优先用引擎给的档位表（真实可播档），没有再走取地址桥
    nonisolated private static func resolve(_ rec: LocalStore.DownloadRecord) async
        -> (url: URL?, label: String, headers: [String: String], reason: String) {
        var options = rec.qualityOptions
        if options.isEmpty, rec.trackId > 0 {
            // 引擎接口：按需探测真实档位（失败原样返回 known，不会抛）
            options = await SharedBridge.qualities(sourceId: rec.sourceId,
                                                   trackId: rec.trackId,
                                                   known: "")
        }
        if !options.isEmpty {
            // 用户选的档位在不在？在就用它，不在就退到最高档（和播放器同一套挑选逻辑）
            let wantedLabel = DownloadQuality(rawValue: rec.qualityTitle)?.label(in: options)
            let label = wantedLabel ?? options.split(separator: "\n").compactMap { line -> String? in
                line.split(separator: "|", maxSplits: 1).first.map(String.init)
            }.first ?? ""
            // [CI 修复] Player 是 @MainActor，纯函数也要在主 actor 上调；下载传输层在后台队列。
            let pickedURL: String? = await MainActor.run { Player.pickQualityURL(options, pref: label) }
            if let urlString = pickedURL, let u = URL(string: urlString) {
                // [B4] 档位表直链以前 headers 为空：模板站/CDN 对裸请求回 403。
                // 播放路径统一过 audioWithDefaultUA，下载这一支也补同一层兜底 UA（不覆盖引擎已有 UA）。
                let headers = SharedBridge.makeAudio(url: urlString)
                    .map { SharedBridge.audioWithDefaultUA($0).headers }
                    ?? SharedBridge.withDefaultUA([:])
                return (u, label, headers, "")
            }
        }
        // 档位表为空 / 全是网页地址：走原来的取地址桥（和播放器一条路），headers 一并带上
        let input = rec.trackId > 0 ? String(rec.trackId) : rec.bookUrl
        if let audio = await SharedBridge.audio(sourceId: rec.sourceId, url: input),
           !audio.url.isEmpty, let u = URL(string: audio.url) {
            // [B4] 引擎某些分支返回空 headers；播放路径统一补兜底 UA，下载也补。
            let headers = SharedBridge.audioWithDefaultUA(audio).headers
            return (u, "默认", headers, "")
        }
        return (nil, "", [:], SharedBridge.lastAudioError ?? "取不到音频地址（可能未登录或该集无直链）")
    }

    // MARK: 回调

    private func handleProgress(id: String, written: Int64, total: Int64) {
        // U1：URLSession 每收一块就回调一次，3000 集的下载页会被拖着重算分组。
        // UI 每 500ms 最多刷一次；最后一包（written >= total）强制放行，进度条能满格。
        let now = Date()
        if now.timeIntervalSince(lastProgressUIAt) < 0.5,
           !(total > 0 && written >= total) { return }
        lastProgressUIAt = now
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        // 【j 数据一致性】didFinish 之后仍可能排着一个旧进度回调：目标已经 done/failed 时
        // 不许再用中途字节数覆盖最终大小，否则「已完成」会显示成偏小的值。
        guard records[idx].state == .downloading else { return }
        records[idx].bytesWritten = written
        if total > 0 { records[idx].totalBytes = total }
        // 进度回调很密：界面每次刷新，落盘降频
        persist(force: false)
    }

    private func handleDone(id: String, tmp: URL) {
        defer {
            // 只让出自己：完成回调可能晚于「暂停/超时后已经启动的下一条任务」，
            // 无条件清 activeID 会把别人的任务杀掉（表现为队列卡死、UI 永远下载中）。
            if activeID == id { activeID = nil; task = nil }
            // [W4] 下载完成：内存与磁盘的续传数据都不再需要
            resumeData.removeValue(forKey: id)
            resumingIDs.remove(id)
            DownloadResumeStore.remove(for: id)
            persist(force: true)
            pump()
        }
        guard let idx = records.firstIndex(where: { $0.id == id }) else {
            try? FileManager.default.removeItem(at: tmp)
            return
        }
        let rec = records[idx]
        do {
            let dst = try Self.destination(for: rec, ext: resolvedExt[id])
            try? FileManager.default.removeItem(at: dst)
            try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: tmp, to: dst)
            // [审查6 R1] 再用魔数复核一次：不是音频就删掉并标失败，别让"下载成功"骗人。
            if !AudioCache.looksLikeAudio(dst) {
                try? FileManager.default.removeItem(at: dst)
                throw NSError(domain: "Download", code: -2,
                              userInfo: [NSLocalizedDescriptionKey: "下载到的不是音频文件（可能被风控页替换）"])
            }
            // 魔数只证明「开头像音频」：风控页、截断文件都可能撞过前几个字节。
            // 缓存路径（AudioCache.audioFile）一直有 16 KB 下限，下载路径以前没有 —— 补上，
            // 两边用同一个门槛，别让「下载完成」和「能播」两个判断分叉。
            let size = (try? FileManager.default.attributesOfItem(atPath: dst.path))?[.size] as? NSNumber
            let audioBytes = size?.int64Value ?? 0
            if audioBytes < 16 * 1024 {
                try? FileManager.default.removeItem(at: dst)
                throw NSError(domain: "Download", code: -3,
                              userInfo: [NSLocalizedDescriptionKey:
                                          "下载到的文件不完整（只有 \(max(1, audioBytes / 1024)) KB）"])
            }
            records[idx].state = .done
            records[idx].relativePath = Self.relativePath(for: dst, mode: rec.mode)
            records[idx].bytesWritten = size?.int64Value ?? records[idx].bytesWritten
            records[idx].totalBytes = records[idx].bytesWritten
            records[idx].errorText = nil
            CrashLog.write("DL", "done \(rec.id) bytes=\(records[idx].bytesWritten) mode=\(rec.mode.rawValue)")
        } catch {
            // [审查2 R1] 失败必须清临时文件：否则每失败一次就在沙盒 tmp 留一份几十 MB 的 dl-*.m4a。
            try? FileManager.default.removeItem(at: tmp)
            records[idx].state = .failed
            records[idx].errorText = "保存失败：" + error.localizedDescription
            CrashLog.write("DL", "save failed \(rec.id) \(error.localizedDescription.prefix(80))")
        }
    }

    private func handleFail(id: String, error: Error?, resumeData data: Data?) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        // 【状态机】-999 = 我们自己 cancel 的（暂停/删除/超时）。cancel 的 completion 与
        // didCompleteWithError 先后顺序不保证：如果这里当失败处理，会在「已经恢复下一条」之后
        // 把别人的 activeID 清掉、把暂停的集标成失败。取消一律不判失败。
        if (error as? NSError)?.code == NSURLErrorCancelled {
            if let data {
                self.resumeData[id] = data
                DownloadResumeStore.save(data, for: id)
            }
            return
        }
        if pausedIDs.contains(id) {
            // 用户主动暂停：不动状态（pause() 已经写过 paused），只收下 resumeData
            if let data {
                self.resumeData[id] = data
                DownloadResumeStore.save(data, for: id)
            }
            resumingIDs.remove(id)
            // 不依赖 cancel completion 一定会跑：先让出队列（幂等，completion 里也会判一次）
            if activeID == id { activeID = nil; task = nil; persist(force: true); pump() }
            return
        }
        // [W4 关键兜底] 用 resumeData 续传失败：喜马音频是带签名的临时 URL，
        // 地址过期后续传必失败（NSURLErrorDomain -1008 / 416 等）。
        // 处理：删掉 resumeData → 记录退回 waiting → pump() 重新取地址从头下；
        // 每个 id 只这样重试一次，避免「续传→失败→续传」死循环。
        if resumingIDs.remove(id) != nil, !resumeRetried.contains(id) {
            resumeRetried.insert(id)
            self.resumeData.removeValue(forKey: id)
            DownloadResumeStore.remove(for: id)
            records[idx].state = .waiting
            records[idx].errorText = nil
            records[idx].bytesWritten = 0
            if activeID == id { activeID = nil; task = nil }
            persist(force: true)
            let why = error.map { String($0.localizedDescription.prefix(60)) } ?? "?"
            CrashLog.write("DL", "resume expired, restart fresh id=" + id + " err=" + why)
            pump()
            return
        }
        // 普通失败也把续传进度留下：下次点重试/继续还能接着下
        if let data {
            self.resumeData[id] = data
            DownloadResumeStore.save(data, for: id)
        }
        records[idx].state = .failed
        records[idx].errorText = (error?.localizedDescription).map { String($0.prefix(120)) } ?? "下载失败"
        // 同上：只让出自己，别清掉可能已经接棒的下一条任务
        if activeID == id { activeID = nil; task = nil }
        persist(force: true)
        CrashLog.write("DL", "fail \(id) \((error?.localizedDescription ?? "?").prefix(80))")
        pump()
    }

    // MARK: 用户操作

    func pause(_ id: String) {
        // 只有「等待/下载中」能暂停：防住「下载完成的同一帧点了暂停」把 done 改成 paused。
        guard let rec = records.first(where: { $0.id == id }),
              rec.state == .waiting || rec.state == .downloading else { return }
        guard activeID == id else {
            // 还没开始下的直接标记暂停
            update(id) { $0.state = .paused }
            persist(force: true)
            pump()
            return
        }
        guard let t = task else {
            // 【A 修正】resolve 阶段（还没拿到 URL）：必须清掉 activeID，
            // 否则 resolve 回来的 guard「activeID == rec.id」照样通过，暂停被静默忽略、下载继续。
            activeID = nil
            update(id) { $0.state = .paused }
            persist(force: true)
            pump()
            return
        }
        pausedIDs.insert(id)
        update(id) { $0.state = .paused }
        t.cancel { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data {
                    self.resumeData[id] = data
                    // [W4] 落盘：切后台被杀 / 崩溃后还能接着下
                    DownloadResumeStore.save(data, for: id)
                    self.resumingIDs.remove(id)
                }
                self.pausedIDs.remove(id)
                if self.activeID == id { self.activeID = nil; self.task = nil }
                self.persist(force: true)
                self.pump()
            }
        }
    }

    func resume(_ id: String) {
        // 只允许把「暂停/失败」重新排队；done / downloading 不动，避免重复下载。
        guard let idx = records.firstIndex(where: { $0.id == id }),
              records[idx].state == .paused || records[idx].state == .failed else { return }
        // [A19] 暂停/失败记录上的档位直链可能已经过期：清掉后 start()/resolve() 重新取地址。
        dropStaleQualityOptions(at: idx)
        update(id) { $0.state = .waiting; $0.errorText = nil }
        persist(force: true)
        pump()
    }

    func retry(_ id: String) {
        guard let idx = records.firstIndex(where: { $0.id == id }), records[idx].state == .failed else { return }
        // [A19] 失败重试必须换新地址：旧 qualityOptions 多半就是这次 403/过期的原因。
        dropStaleQualityOptions(at: idx)
        update(id) { $0.state = .waiting; $0.bytesWritten = 0; $0.errorText = nil }
        resumeData.removeValue(forKey: id)
        DownloadResumeStore.remove(for: id)
        // 手动重试重新给一次「续传过期 → 从头重下」的机会
        resumeRetried.remove(id)
        persist(force: true)
        pump()
    }

    /// 把旧下载目录整体搬到「我的听书」下，保留书名子目录结构。
    static func migrateOldDownloadsDir() {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let old = docs.appendingPathComponent("TingshuDownloads", isDirectory: true)
        let new = docs.appendingPathComponent("我的听书", isDirectory: true)
        guard fm.fileExists(atPath: old.path) else { return }
        try? fm.createDirectory(at: new, withIntermediateDirectories: true)
        let kids = (try? fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? []
        for src in kids {
            let dst = new.appendingPathComponent(src.lastPathComponent)
            if fm.fileExists(atPath: dst.path) { continue }
            try? fm.moveItem(at: src, to: dst)
        }
        if ((try? fm.contentsOfDirectory(at: old, includingPropertiesForKeys: nil)) ?? []).isEmpty {
            try? fm.removeItem(at: old)
        }
    }

    /// [验收 R2] 清空缓存目录后调用：把 cache 模式、文件已不在的记录标成失败，
    /// 避免列表还显示「已缓存 N 集 / X MB」、导出拿到死链。
    func markCacheFilesMissing() {
        var changed = false
        for i in records.indices where records[i].mode == .cache {
            guard records[i].state == .done else { continue }
            let path = Self.fileURL(for: records[i])
            let exists = path.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            if !exists {
                records[i].state = .failed
                records[i].errorText = "缓存已被清理，可重新下载"
                records[i].bytesWritten = 0
                changed = true
            }
        }
        if changed { persist(force: true) }
    }

    /// 这一集有没有可用的续传数据（UI 用来显示「可续传」标记）
    func hasResumeData(_ id: String) -> Bool {
        resumeData[id] != nil || DownloadResumeStore.has(for: id)
    }

    func remove(_ id: String) {
        guard let rec = records.first(where: { $0.id == id }) else { return }
        if let url = Self.fileURL(for: rec) {
            try? FileManager.default.removeItem(at: url)
        }
        // [B29] 本地下完后播放会在 AudioCache 里建硬链接（stageForPlayback）；只删 Documents 原件
        // 会留下同一个 inode，空间不释放、playableCachedFile 仍能命中，删完还能播。
        // 同一本书同一集若还有另一模式的 done 记录（例如手动缓存），那个槽位是它的文件，不能连坐删。
        let otherModeHasFile = records.contains {
            $0.id != rec.id && $0.bookUrl == rec.bookUrl && $0.trackId == rec.trackId
                && $0.state == .done && $0.mode != rec.mode
        }
        if !otherModeHasFile {
            Self.removeCachedAudioFiles(bookUrl: rec.bookUrl, trackId: rec.trackId)
        }
        if activeID == id {
            task?.cancel()
            task = nil
            activeID = nil
        }
        resumeData.removeValue(forKey: id)
        resumingIDs.remove(id)
        resumeRetried.remove(id)
        pausedIDs.remove(id)
        resolvedExt.removeValue(forKey: id)
        DownloadResumeStore.remove(for: id)
        records.removeAll { $0.id == id }
        LocalStore.saveDownloads(records)
        pump()
    }

    /// [A17] 只清 `.local` 的完成记录：`.cache` 模式有自己的「清理全部缓存」入口，不能在这里连坐删除。
    /// [B29] 同时清掉每集在 AudioCache 里的播放槽位（硬链接/不同扩展名副本），删完既释放空间也不能再播。
    func removeAllFinished() {
        let targets = records.filter { $0.state == .done && $0.mode == .local }
        let remainingCacheKeys = Set(
            records.filter { $0.state == .done && $0.mode == .cache }
                .map { $0.bookUrl + "#" + String($0.trackId) }
        )
        for rec in targets {
            if let url = Self.fileURL(for: rec) { try? FileManager.default.removeItem(at: url) }
            let key = rec.bookUrl + "#" + String(rec.trackId)
            if !remainingCacheKeys.contains(key) {
                Self.removeCachedAudioFiles(bookUrl: rec.bookUrl, trackId: rec.trackId)
            }
        }
        records.removeAll { $0.state == .done && $0.mode == .local }
        LocalStore.saveDownloads(records)
    }

    /// 删除某集在 AudioCache 目录里的全部落盘文件（`<trackId>.m4a` 硬链接、`.flac`/`.mnac` 等真实扩展名副本）。
    /// 只按 `trackId.` 前缀删，不碰同一本书的其它集；目录不存在时静默返回。
    private static func removeCachedAudioFiles(bookUrl: String, trackId: Int64) {
        guard trackId > 0, !bookUrl.isEmpty else { return }
        let d = AudioCache.dir(for: bookUrl)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: d, includingPropertiesForKeys: nil) else { return }
        let prefix = "\(trackId)."
        for f in files where f.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: f)
        }
    }

    // MARK: 磁盘 / 启动对账

    /// 低于这个余量就不开始下载（一首无损最大约 240MB，留出写临时文件的空间）
    private static let minFreeBytes: Int64 = 200 * 1024 * 1024

    /// 剩余空间（ImportantUsage：把系统可回收的空间也算进来，比纯 free 更接近用户可用的量）
    static func freeBytes() -> Int64? {
        let values = try? documentsDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// 上次进程死在「临时文件已落盘、handleDone 还没跑」会留下 dl-*.m4a；启动时统一清掉。
    /// 启动阶段没有活动下载（不是 background URLSession），清掉是安全的。
    private static func cleanOrphanTempFiles() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: fm.temporaryDirectory,
                                                      includingPropertiesForKeys: nil) else { return }
        var removed = 0
        for f in files where f.lastPathComponent.hasPrefix("dl-") {
            if (try? fm.removeItem(at: f)) != nil { removed += 1 }
        }
        if removed > 0 { CrashLog.write("DL", "clean orphan tmp \(removed)") }
    }

    /// done 记录与磁盘对账：
    /// · 文件不在（缓存被 LRU 清掉 / 用户在「文件」App 删了 / 恢复备份丢文件）→ failed，别继续显示「已完成」
    /// · 记录大小与磁盘不一致 → 以磁盘为准，避免进度/总占用算错
    private func reconcileDoneWithDisk() {
        var changed = false
        for i in records.indices where records[i].state == .done {
            guard let url = Self.fileURL(for: records[i]) else {
                records[i].state = .failed
                records[i].errorText = "文件已丢失，可重新下载"
                records[i].bytesWritten = 0
                changed = true
                continue
            }
            // done 也要能证明「真的能播」：文件被替换/截断时魔数会挂，直接标失败。
            if !AudioCache.looksLikeAudio(url) {
                records[i].state = .failed
                records[i].errorText = "文件不是可播放音频，可重新下载"
                records[i].bytesWritten = 0
                changed = true
                continue
            }
            let size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
            if let size, size > 0, size != records[i].bytesWritten {
                records[i].bytesWritten = size
                records[i].totalBytes = size
                changed = true
            }
        }
        if changed { LocalStore.saveDownloads(records) }
    }

    // MARK: 落盘

    private func update(_ id: String, _ body: (inout LocalStore.DownloadRecord) -> Void) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        body(&records[idx])
    }

    private func persist(force: Bool) {
        let now = Date()
        guard force || now.timeIntervalSince(lastPersist) > 1.0 else { return }
        lastPersist = now
        LocalStore.saveDownloads(records)
    }

    // MARK: 路径

    static var documentsDir: URL {
        // [体检] 不写 [0]：数组越界是崩溃，不是「理论上不会发生」。
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
    }

    static func safeName(_ raw: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = raw.components(separatedBy: bad).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var name = cleaned.isEmpty ? "未命名" : cleaned
        // [审查2 R4] "." / ".." 会被 appendingPathComponent 当成路径语义，能把文件写到目录外。
        if name == "." || name == ".." { name = "未命名" }
        return String(name.prefix(60))
    }

    /// 落盘扩展名：按实际档位标签判断（无损 = flac），拿不准就用 m4a。
    static func fileExtension(for rec: LocalStore.DownloadRecord) -> String {
        let l = (rec.qualityLabel + " " + rec.qualityTitle).lowercased()
        if l.contains("fhq") || l.contains("flac") || l.contains("lossless") || l.contains("无损") {
            return "flac"
        }
        return "m4a"
    }

    /// 从真实地址里取扩展名；只认能播的那几种，认不出返回 nil（回落按档位标签猜）。
    static func extOf(url: URL) -> String? {
        let e = url.pathExtension.lowercased()
        return ["mp3", "m4a", "aac", "flac", "wav", "mnac", "mp4"].contains(e) ? e : nil
    }

    static func destination(for rec: LocalStore.DownloadRecord, ext: String? = nil) throws -> URL {
        switch rec.mode {
        case .local:
            let dir = documentsDir
                .appendingPathComponent("我的听书", isDirectory: true)
                .appendingPathComponent(safeName(rec.bookTitle), isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let idx = rec.index > 0 ? String(format: "%04d", rec.index) : String(rec.trackId)
            // [实测] 无损档下发的就是 .flac；写死 .m4a 导出去在「文件」App 里按扩展名播不了。
            // 优先用真实地址的扩展名，其次才按档位标签猜
            let useExt = ext ?? Self.fileExtension(for: rec)
            return dir.appendingPathComponent(idx + "-" + safeName(rec.episodeTitle) + "." + useExt)
        case .cache:
            _ = AudioCache.ensureDir(bookUrl: rec.bookUrl)
            return AudioCache.file(bookUrl: rec.bookUrl, trackId: rec.trackId, ext: ext ?? "m4a")
        }
    }

    static func relativePath(for url: URL, mode: LocalStore.DownloadRecord.Mode) -> String? {
        let base = mode == .local ? documentsDir : AudioCache.rootDir
        let bp = base.standardizedFileURL.path
        let fp = url.standardizedFileURL.path
        guard fp.hasPrefix(bp) else { return nil }
        return String(fp.dropFirst(bp.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }


    static func fileURL(for rec: LocalStore.DownloadRecord) -> URL? {
        guard let rel = rec.relativePath, !rel.isEmpty else { return nil }
        let base = rec.mode == .local ? documentsDir : AudioCache.rootDir
        let url = base.appendingPathComponent(rel)
        // [验收 R2] 文件可能已被「清理缓存」或系统清掉：导出前必须确认存在，
        // 否则 ShareSheet 会拿到一个不存在的 URL（表现为点了没反应）。
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// 【离线点播 2026-12-11】把一条已下载的本机文件接进 AudioCache 的槽位，Player 才会走 local 分支。
    ///
    /// 为什么必须接：Player.startItem 判「播本地文件」只看 `AudioCache.playableCachedFile`
    /// （= Caches/audio/<fnv(bookUrl)>/`<trackId>`.m4a；AudioCache 侧按 trackId 前缀认扩展名，命中靠魔数不靠后缀），
    /// 而 `.local` 下载落在 Documents/我的听书/<书名>/<集号>-<标题>.<ext>，两者没有任何交集。
    /// 这里补一条**硬链接**（同一卷，不占第二份空间）；跨卷 / 系统拒绝时退回拷贝。
    /// 缓存侧删槽位只删链接，Documents 里的原件不动 —— 下载 / 导出 / 删除的业务逻辑都不受影响。
    @discardableResult
    static func stageForPlayback(_ rec: LocalStore.DownloadRecord) -> Bool {
        guard rec.state == .done, rec.trackId > 0, !rec.bookUrl.isEmpty else { return false }
        guard let src = fileURL(for: rec) else { return false }
        // 槽位里已经有可播文件（之前接过的，或 .cache 模式自己下的）就直接用
        if AudioCache.playableCachedFile(bookUrl: rec.bookUrl, trackId: rec.trackId) != nil { return true }
        guard AudioCache.ensureDir(bookUrl: rec.bookUrl) else { return false }
        let dst = AudioCache.file(bookUrl: rec.bookUrl, trackId: rec.trackId)
        let fm = FileManager.default
        // 槽位里留着的是坏文件时 playableCachedFile 已经删掉了；这里再清一次，link/copy 遇到已存在的目标会抛错
        try? fm.removeItem(at: dst)
        if (try? fm.linkItem(at: src, to: dst)) != nil { return true }
        return (try? fm.copyItem(at: src, to: dst)) != nil
    }

    /// 已完成条目的总占用（用真实落盘字节，不用估算）
    var totalBytes: Int64 {
        records.filter { $0.state == .done }.reduce(0) { $0 + $1.bytesWritten }
    }
}

/// 书封面兜底：meta → 收藏 → 最近播放（列表卡片与详情页共用）。
func downloadBookCover(bookUrl: String, meta: LocalStore.DownloadBookMeta?) -> String {
    if let c = meta?.coverUrl, !c.isEmpty { return c }
    if let f = LocalStore.loadFavorites().first(where: { $0.bookUrl == bookUrl }), !f.coverUrl.isEmpty {
        return f.coverUrl
    }
    if let r = LocalStore.loadRecent().first(where: { $0.bookUrl == bookUrl }), !r.coverUrl.isEmpty {
        return r.coverUrl
    }
    return ""
}

// MARK: - 下载管理页（按书聚合，2026-12-03）

/// 导出用的包装：URL 不是 Identifiable，sheet(item:) 需要一个 id
private struct ExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// 下载 / 缓存两个页签的根页面：**按书**分组，点进书里看集列表。
struct DownloadView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject private var manager = DownloadManager.shared
    /// 书架嵌页：true 时**不设**导航标题（书架外层自己管「书架」）；
    /// 一条 `.cache` 旧记录都没有时收掉顶部「下载｜缓存」分段（书架 5 分段正下方再叠一排是叠罗汉）。
    /// 默认 false：专辑页「下载管理」那个独立入口行为不变。
    var embeddedInShelf: Bool = false
    @State private var mode: LocalStore.DownloadRecord.Mode = .local
    /// 撤销窗口内被隐藏的记录 id（落盘推迟到撤销条过期）
    @State private var hiddenRecords: Set<String> = []
    @State private var autoCache: [LocalStore.CacheEntry] = []
    @State private var autoBytes: Int64 = 0
    /// [B9] 两个不可逆的清空操作都要二次确认：点一下先问，不直接删。
    @State private var showClearDownloadsConfirm = false
    @State private var showClearCacheConfirm = false
    /// [F2] 仅 Wi-Fi 下载开关（key 与 DownloadManager.wifiOnlyDefaultsKey 一致）
    @AppStorage("dsh.tingshu.download.wifiOnly.v1") private var wifiOnly = false
    /// [F2] 书顺序：@AppStorage 存 JSON 编码的 [String] bookUrl 数组（AppStorage 不支持数组类型）
    @AppStorage("dsh.tingshu.download.order.v1") private var orderJSON = "[]"
    /// [F2] 全局操作反馈
    @State private var toastText: String?

    // U1：用内存里的 manager.records 聚合，不再每次渲染都从磁盘解码全部下载记录
    private var groups: [LocalStore.DownloadBookGroup] {
        let base = LocalStore.downloadGroups(records: manager.records, mode: mode)
        let order = savedBookOrder
        guard !order.isEmpty else { return base }
        // 已保存的顺序优先；没在顺序表里的书保持 base 的相对顺序排在后面。
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { (offset, element) in
            (element, offset)
        })
        return base.enumerated().sorted { lhs, rhs in
            let l = rank[lhs.element.bookUrl] ?? Int.max
            let r = rank[rhs.element.bookUrl] ?? Int.max
            if l != r { return l < r }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }
    private var savedBookOrder: [String] {
        guard let data = orderJSON.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }
    private var groupBytes: Int64 { groups.reduce(0) { $0 + $1.bytes } }
    private var doneCount: Int { groups.reduce(0) { $0 + $1.doneCount } }

    // 「全部任务」计数：跨下载/缓存两个模式统计
    private var globalPauseCount: Int {
        manager.records.filter { $0.state == .downloading || $0.state == .waiting }.count
    }
    private var globalResumeCount: Int {
        manager.records.filter { $0.state == .paused }.count
    }
    private var globalRetryCount: Int {
        manager.records.filter { $0.state == .failed }.count
    }

    /// 有没有 `.cache` 模式的旧记录（只数记录，不数系统自动缓存）
    private var hasCacheRecords: Bool {
        manager.records.contains { $0.mode == .cache }
    }

    /// 顶部「下载｜缓存」分段渲不渲染：独立页恒显；书架嵌页只在有缓存旧记录时保留
    private var showsModePicker: Bool { !embeddedInShelf || hasCacheRecords }

    var body: some View {
        Group {
            if embeddedInShelf {
                listBody
            } else {
                listBody
                    .navigationTitle(mode == .local ? "下载管理" : "缓存管理")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onAppear {
            // 书架嵌页：有缓存旧记录时才保留分段，但默认落在「下载」
            if embeddedInShelf { mode = .local }
        }
        .onChange(of: hasCacheRecords) { _, hasCache in
            // 分段被收掉的那一刻 mode 可能还停在 .cache（用户刚把最后一条缓存记录删了）：
            // 锁回 .local，否则会卡在一个没有分段可切的「缓存」空页里
            if embeddedInShelf, !hasCache { mode = .local }
        }
        .task { reloadAutoCache() }
        .onReceive(NotificationCenter.default.publisher(for: .audioCacheCleared)) { _ in
            reloadAutoCache()
        }
        .onChange(of: wifiOnly) { _, _ in
            // [F2] 关掉仅 Wi-Fi 时要立刻把「等待 Wi-Fi」的任务放出来；打开时只影响后续任务。
            DownloadManager.shared.reevaluateNetworkPolicy()
        }
        .overlay(alignment: .bottom) {
            if let toastText {
                Text(toastText)
                    .font(DS.Font.footnote)
                    .padding(.horizontal, DS.Space.m)
                    .padding(.vertical, DS.Space.s)
                    .dsGlass(.container, radius: DS.Radius.full)
                    .padding(.bottom, MiniPlayerBar.barHeight + Layout.miniBarGap + Layout.dockBaseline + DS.Space.l)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
    }

    /// 列表本体：嵌页 / 独立页两条分支共用同一份，只有导航标题不同
    @ViewBuilder
    private var listBody: some View {
        List {
            // [F2] 全局任务管理：跨「下载 / 缓存」两个模式统计，不只是当前分段。
            Section {
                Button("全部暂停（\(globalPauseCount)）") { pauseAllGlobal() }
                    .disabled(globalPauseCount == 0)
                Button("全部继续（\(globalResumeCount)）") { resumeAllGlobal() }
                    .disabled(globalResumeCount == 0)
                Button("全部重试（\(globalRetryCount)）") { retryAllGlobal() }
                    .disabled(globalRetryCount == 0)
            } header: {
                Text("全部任务")
            } footer: {
                Text("对全部下载与缓存任务生效；计数为 0 的按钮不可点。")
            }

            if showsModePicker {
                Section {
                    Picker("", selection: $mode) {
                        Text("下载").tag(LocalStore.DownloadRecord.Mode.local)
                        Text("缓存").tag(LocalStore.DownloadRecord.Mode.cache)
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                }
            }

            // [F2] 仅 Wi-Fi 下载开关：真正的闸在 DownloadManager.start()，这里只负责持久化。
            Section {
                Toggle("仅 Wi-Fi 下载", isOn: $wifiOnly)
            } header: {
                Text("下载设置")
            } footer: {
                Text("开启后蜂窝网络下任务保持「等待 Wi-Fi」，切回 Wi-Fi 会自动开始。")
            }

            Section {
                LabeledContent(mode == .local ? "下载占用" : "手动缓存占用",
                               value: AudioCache.humanSize(groupBytes))
                LabeledContent("已完成", value: "\(doneCount) 集")
                if mode == .local, !groups.isEmpty {
                    Button(role: .destructive) {
                        showClearDownloadsConfirm = true
                    } label: {
                        Text("清除全部已下载文件")
                    }
                    // [B9] 不可逆（本地文件删了就没了，无法撤销）：点一下先弹二次确认。
                    .confirmationDialog("清除全部已下载文件？", isPresented: $showClearDownloadsConfirm,
                                        titleVisibility: .visible) {
                        Button("全部删除", role: .destructive) {
                            manager.removeAllFinished()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("已完成的本地下载文件会全部删除，无法恢复；收藏和播放进度不受影响，需要时得重新下载。")
                    }
                }
            } footer: {
                Text(mode == .local
                     ? "本地下载存在 App 文档目录，点进书里可以导出到「文件」App。"
                     : "缓存不导出；播放器读的也是同一份文件，下面「系统自动缓存」可以统一清理。")
            }

            if groups.isEmpty {
                Section {
                    ContentUnavailableView(mode == .local ? "还没有下载" : "还没有手动缓存",
                                           systemImage: "arrow.down.circle",
                                           description: Text("在专辑页右上角「下载」或长按章节可以开始"))
                }
            } else {
                Section {
                    ForEach(groups) { g in
                        NavigationLink {
                            DownloadBookView(bookUrl: g.bookUrl, mode: mode)
                        } label: {
                            BookDownloadCard(group: g)
                        }
                        .listRowInsets(PanelRow.insets)
                    }
                    // [F2] 长按拖动排序：iOS 16+ List + onMove 不需要进编辑模式；
                    // 排序只写展示顺序 key，不改下载优先级（DownloadManager.pump 仍按 records 状态跑）。
                    .onMove { from, to in
                        moveGroups(from: from, to: to)
                    }
                } header: {
                    Text("按书查看")
                } footer: {
                    Text("长按拖动调整书籍顺序，只影响列表展示，不影响下载优先级。")
                }
            }

            if mode == .cache { autoCacheSection }
        }
        // 【FK】页面级底部占位
        .modifier(MiniBarSpacerModifier())
    }

    // MARK: 自动缓存（缓存目录里那些没有下载记录的音频）

    @ViewBuilder
    private var autoCacheSection: some View {
        Section {
            LabeledContent("系统自动缓存", value: AudioCache.humanSize(autoBytes))
            ForEach(autoCache) { e in
                HStack {
                    Text(e.title).lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    Spacer()
                    Text("\(e.files) 集 · " + AudioCache.humanSize(e.bytes)).monospacedDigit()
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            if autoCache.isEmpty {
                Text("播放时自动缓存的音频会出现在这里")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            } else {
                Button(role: .destructive) {
                    showClearCacheConfirm = true
                } label: {
                    Text("清理全部缓存")
                }
                // [B9] 不可逆：缓存文件删了就没了，点一下先弹二次确认。
                .confirmationDialog("清理全部缓存？", isPresented: $showClearCacheConfirm,
                                    titleVisibility: .visible) {
                    Button("清除缓存", role: .destructive) {
                        AudioCache.clearAll()
                        // [验收 R2] 清缓存后 cache 记录还显示「已完成」，占用虚高、导出拿到死链。
                        // 这里把所有 cache 模式且文件已不存在的记录标成失败。
                        DownloadManager.shared.markCacheFilesMissing()
                        reloadAutoCache()
                        // 设置页/我的页的占用也跟着刷新
                        NotificationCenter.default.post(name: .audioCacheCleared, object: nil)
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("系统自动缓存和手动缓存的音频会全部删除，无法恢复；下次播放会重新缓存，手动缓存记录需要重新下载。")
                }
            }
        } header: {
            Text("系统自动缓存")
        } footer: {
            Text("自动缓存与手动缓存共用同一个缓存目录，这里清理会一起删掉（手动缓存那几条记录需要重新下载）。")
        }
    }

    // MARK: 全局任务操作（F2）

    private func pauseAllGlobal() {
        let targets = manager.records.filter { $0.state == .downloading || $0.state == .waiting }
        for rec in targets { manager.pause(rec.id) }
        showToast("已暂停 \(targets.count) 个任务")
    }

    private func resumeAllGlobal() {
        let targets = manager.records.filter { $0.state == .paused }
        for rec in targets { manager.resume(rec.id) }
        showToast("已继续 \(targets.count) 个任务")
    }

    private func retryAllGlobal() {
        let targets = manager.records.filter { $0.state == .failed }
        for rec in targets { manager.retry(rec.id) }
        showToast("已重试 \(targets.count) 个任务")
    }

    // MARK: 队列排序（F2）

    /// 保存展示顺序：JSON 编码的 [String] bookUrl 数组。
    private func saveBookOrder(_ order: [String]) {
        guard let data = try? JSONEncoder().encode(order),
              let text = String(data: data, encoding: .utf8) else { return }
        orderJSON = text
    }

    /// 与 SwiftUI List.onMove 的 IndexSet/toOffset 语义一致：toOffset 是删除后的插入槽位。
    private func moveGroups(from source: IndexSet, to destination: Int) {
        var order = groups.map(\.bookUrl)
        let indices = source.sorted().filter { order.indices.contains($0) }
        guard !indices.isEmpty else { return }
        let moving = indices.map { order[$0] }
        for i in indices.sorted(by: >) { order.remove(at: i) }
        var dest = destination - indices.filter { $0 < destination }.count
        dest = min(max(0, dest), order.count)
        order.insert(contentsOf: moving, at: dest)
        saveBookOrder(order)
    }

    // MARK: 轻提示（F2）

    private func showToast(_ text: String) {
        toastText = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toastText == text { toastText = nil }
        }
    }

    /// 目录名是 hash，用收藏/最近/进度里记过的 bookUrl 反查书名（反查不到也要列出来）
    private func reloadAutoCache() {
        var byName: [String: (bookUrl: String, title: String)] = [:]
        for k in LocalStore.knownBookUrls() { byName[AudioCache.stableName(k.bookUrl)] = k }
        var out: [LocalStore.CacheEntry] = []
        var sum: Int64 = 0
        for d in AudioCache.listDirs() {
            let hit = byName[d.dirName]
            out.append(LocalStore.CacheEntry(id: d.dirName,
                                             bookUrl: hit?.bookUrl ?? "",
                                             title: hit?.title ?? "其他专辑",
                                             bytes: d.bytes,
                                             files: d.fileCount))
            sum += d.bytes
        }
        autoCache = out.sorted { $0.bytes > $1.bytes }
        autoBytes = sum
    }
}

/// 下载管理首页的一张书卡片：封面 / 书名 / 已下载集数 / 占用 / 状态
private struct BookDownloadCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let group: LocalStore.DownloadBookGroup

    var body: some View {
        // 行度量与队列页同源（PanelRow）：首列 48、间距 12、行高 ≥64、左边缘 16（insets 挂在调用处）。
        HStack(spacing: PanelRow.gap) {
            CoverImage(group.coverUrl, cornerRadius: PanelRow.inner)
                .frame(width: PanelRow.thumb, height: PanelRow.thumb)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(group.bookTitle.isEmpty ? "未命名专辑" : group.bookTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Text(countText)
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Text(group.stateText)
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(group.isActive ? Theme.accent : DS.Palette.onSurfaceVariant)
                // U1：整本下载的集数进度（records 是 @Published，每完成一集自然刷新，
                // 不需要 500ms 定时轮询；字节级进度在集列表每行里）。
                // 【行高恒定】进度条不再按 if 增删：槽位常驻、只切 opacity ——
                // 下完最后一集时 progress 变 nil，卡片不会突然矮一截。
                ProgressView(value: progress ?? 0)
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .frame(height: DS.Space.xxs)
                    .frame(maxWidth: 180)
                    .opacity(progress == nil ? 0 : 1)
                    .accessibilityHidden(progress == nil)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: PanelRow.minHeight, alignment: .leading)
    }

    private var countText: String {
        // [B8] 分母用「实际入队的记录数」：meta.totalEpisodes 对旧记录可能是专辑总集数（3000+），
        // AlbumView 只传首屏几十集时，这里会显示成「已下载 0 / 3000」。records.count 才是真队列规模。
        let total = group.records.count > 0 ? " / \(group.records.count)" : ""
        return "已下载 \(group.doneCount)\(total) 集 · " + AudioCache.humanSize(group.bytes)
    }

    /// 已下载集数 / 实际入队集数；没有记录时不画假进度
    private var progress: Double? {
        guard group.records.count > 0 else { return nil }
        return min(1, Double(group.doneCount) / Double(group.records.count))
    }
}

/// 一本书的下载/缓存详情：头部信息 + 批量操作 + 集列表。
struct DownloadBookView: View {
    let bookUrl: String
    let mode: LocalStore.DownloadRecord.Mode
    /// 从专辑页进来时带上：可以直接在这页「继续下载」；从下载管理进来时为 nil
    var book: SharedBridge.BookCard? = nil
    var episodes: [SharedBridge.EpisodeRow] = []
    var sourceId: String = ""

    @ObservedObject private var manager = DownloadManager.shared
    @State private var exportItem: ExportItem?
    /// 【H4】整本打包中（拷贝到临时目录期间挡住重复点击）
    @State private var isPacking = false
    /// 撤销窗口内被「逻辑删除」的记录 id：先从列表隐去，落盘推迟到撤销条过期。
    /// 【2026-12-10 修编译错误】这个状态原先只声明在 DownloadView（:866）里，
    /// 但 row(_:) 属于 DownloadBookView —— 跨 struct 访问不到，CI 报
    /// "cannot find 'hiddenRecords' in scope"（4 处）。这里补上本 struct 自己的副本。
    @State private var hiddenRecords: Set<String> = []
    /// [A15] 下载详情的轻提示：enqueue / 导出 / 起播失败三处「点了没反应」用它反馈。
    @State private var toastText: String?

    /// 显式 init：manager/exportItem 是 private 的，靠合成的 memberwise init 会变成 private，
    /// 别的文件就构造不了这个 View 了。
    init(bookUrl: String,
         mode: LocalStore.DownloadRecord.Mode,
         book: SharedBridge.BookCard? = nil,
         episodes: [SharedBridge.EpisodeRow] = [],
         sourceId: String = "") {
        self.bookUrl = bookUrl
        self.mode = mode
        self.book = book
        self.episodes = episodes
        self.sourceId = sourceId
    }

    private var records: [LocalStore.DownloadRecord] {
        manager.records
            .filter { $0.bookUrl == bookUrl && $0.mode == mode }
            .sorted { $0.index < $1.index }
    }

    private var meta: LocalStore.DownloadBookMeta? { LocalStore.downloadMeta(for: bookUrl) }

    private var title: String {
        let t = meta?.bookTitle ?? ""
        if !t.isEmpty { return t }
        return records.first?.bookTitle ?? "下载详情"
    }

    private var doneCount: Int { records.filter { $0.state == .done }.count }
    private var bytes: Int64 { records.filter { $0.state == .done }.reduce(0) { $0 + $1.bytesWritten } }

    private var countText: String {
        // [B8] 与首页卡片同口径：分母是实际入队的记录数，不用旧 meta 的专辑总集数。
        let total = records.count > 0 ? " / \(records.count)" : ""
        return "已下载 \(doneCount)\(total) 集 · " + AudioCache.humanSize(bytes)
    }

    /// 整本进度：分母是实际入队记录数（0 = 没有记录，不画）
    private var progress: Double? {
        guard records.count > 0 else { return nil }
        return min(1, Double(doneCount) / Double(records.count))
    }

    /// 【离线点播 2026-12-11】能直接起播的记录：已完成 + 本地模式 + 有 trackId
    ///（trackId 是 Player 命中本地槽位的键，enqueue 本来就只收 trackId > 0 的集）
    private var playableRecords: [LocalStore.DownloadRecord] {
        records.filter { $0.state == .done && $0.mode == .local && $0.trackId > 0 }
    }

    var body: some View {
        List {
            Section { header }

            // 【离线点播】整本入口：≥1 条已完成的本地下载才可点；.cache 模式不走这条（见 stageForPlayback）
            if mode == .local {
                Section {
                    Button { playDownloaded(nil) } label: {
                        Label("播放已下载章节", systemImage: "play.circle")
                    }
                    .disabled(playableRecords.isEmpty)
                    // 【H4】整本打包分享：把已完成的文件拷到临时目录，用系统分享面板导出。
                    // iOS 没有公开的 zip API，所以分享的是**目录**（系统会打包成文件夹给「文件」App）。
                    Button { shareWholeBook() } label: {
                        Label(isPacking ? "正在打包…" : "分享整本", systemImage: "square.and.arrow.up")
                    }
                    .disabled(playableRecords.isEmpty || isPacking)
                } footer: {
                    Text(playableRecords.isEmpty
                         ? "这本书还没有已完成的本地下载，下完才能听。"
                         : "从已下载的本机文件起播（共 \(playableRecords.count) 集），按集号顺序连播。")
                }
            }

            Section {
                Button { pauseAll() } label: { Label("暂停全部", systemImage: "pause.circle") }
                    .disabled(!records.contains { $0.state == .downloading || $0.state == .waiting })
                Button { resumeAll() } label: { Label("继续全部", systemImage: "play.circle") }
                    .disabled(!records.contains { $0.state == .paused || $0.state == .failed })
                // 【2026-12-10】不可逆：改成长按 1.2s 确认（hold-confirm），不再弹窗
                HoldConfirmButton(action: { deleteAll() }) {
                    Label(mode == .local ? "删除本书全部下载" : "删除本书全部缓存", systemImage: "trash")
                        .foregroundStyle(DS.Palette.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(records.isEmpty)
            } header: {
                Text("批量操作")
            } footer: {
                Text(mode == .local
                     ? "删除只清本机文件，不影响收藏和播放进度。"
                     : "缓存删除后，播放到这里会重新走在线地址。")
            }

            Section("集列表") {
                if records.isEmpty {
                    Text("这本书现在没有\(mode == .local ? "下载" : "缓存")记录")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                } else {
                    ForEach(records.filter { !hiddenRecords.contains($0.id) }) { rec in
                        row(rec)
                            .listRowInsets(PanelRow.insets)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if book != nil, !episodes.isEmpty {
                ToolbarItem(placement: .topBarTrailing) { addMenu }
            }
        }
        .sheet(item: $exportItem) { item in
            ShareSheet(items: [item.url])
        }
        // 删除单集走撤销条（落盘推迟到条过期）；离开页面 = 接受删除
        .undoBar(owner: "downloads")
        // [A15] 下载详情轻提示：enqueue 结果 / 导出缺文件 / 起播失败都在这里反馈，避免「点了没反应」。
        .overlay(alignment: .bottom) {
            if let toastText {
                Text(toastText)
                    .font(DS.Font.footnote)
                    .padding(.horizontal, DS.Space.m)
                    .padding(.vertical, DS.Space.s)
                    .dsGlass(.container, radius: DS.Radius.full)
                    .padding(.bottom, MiniPlayerBar.barHeight + Layout.miniBarGap + Layout.dockBaseline + DS.Space.l)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .onDisappear { UndoCenter.shared.flush() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: PanelRow.gap) {
            // [验收 R3] 详情页以前只认 meta：1.5.64 之前的旧记录没有 meta，点进去是空封面。
            // 这里复用列表卡片那套兜底（meta → 收藏 → 最近）。
            CoverImage(downloadBookCover(bookUrl: bookUrl, meta: meta), cornerRadius: PanelRow.inner)
                .frame(width: PanelRow.thumb, height: PanelRow.thumb)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(title).font(.headline).lineLimit(2)
                Text(countText).monospacedDigit().font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                // U1：整本书的集数进度条（和下载管理首页卡片同一口径）。
                // 【行高恒定】同卡片：槽位常驻、只切 opacity，完成时 header 不会矮一截。
                ProgressView(value: progress ?? 0)
                    .progressViewStyle(.linear)
                    .tint(Theme.accent)
                    .frame(height: DS.Space.xxs)
                    .frame(maxWidth: 200)
                    .opacity(progress == nil ? 0 : 1)
                    .accessibilityHidden(progress == nil)
                Text(mode == .local ? "本地下载 · 可在集列表里导出" : "缓存 · 不导出")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: PanelRow.minHeight, alignment: .leading)
    }

    private var addMenu: some View {
        Menu {
            // 【P1-10 2026-12-11】只给「下载到本地」：缓存目录会被 LRU 淘汰 / 一键清空，
            // 手动下载的东西不该住在那里（旧的 .cache 记录仍能正常显示与导出）。
            ForEach(DownloadQuality.allCases) { q in
                Button("下载到本地 · " + q.title + " " + q.detail) {
                    guard let book else { return }
                    // [A15] enqueue 的返回值以前丢掉，0 集入队也毫无提示；现在按结果给 toast。
                    let added = manager.enqueue(book: book, sourceId: sourceId,
                                                episodes: episodes, quality: q, mode: .local)
                    showToast(added > 0 ? "已加入下载：\(added) 集" : "这些章节已在下载队列里")
                }
            }
        } label: {
            Image(systemName: "plus.circle")
        }
        .accessibilityLabel("继续下载")
    }

    @ViewBuilder
    private func row(_ rec: LocalStore.DownloadRecord) -> some View {
        DownloadRow(rec: rec,
                    onPause: { manager.pause(rec.id) },
                    onResume: { manager.resume(rec.id) },
                    onRetry: { manager.retry(rec.id) },
                    onDelete: {
                        // 撤销窗口：先从列表隐去，落盘（删文件 + 删记录）推迟到撤销条过期
                        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                            hiddenRecords.insert(rec.id)
                        }
                        UndoCenter.shared.show(
                            kind: "download", noun: "下载记录", owner: "downloads",
                            commit: {
                                manager.remove(rec.id)
                                hiddenRecords.remove(rec.id)
                            },
                            undo: {
                                // 【2026-12-10 修编译错误】Set.remove 返回 Element?（这里是 String?），
                                // withAnimation 的尾随闭包会把这个值当成返回值，于是 undo 变成 () -> String?，
                                // 与 UndoCenter.show 要求的 () -> Void 冲突（CI: conflicting arguments to
                                // generic parameter 'Result'）。用 _ 丢弃返回值，闭包类型回到 Void。
                                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                                    _ = hiddenRecords.remove(rec.id)
                                }
                            })
                    },
                    onExport: {
                        if let url = DownloadManager.fileURL(for: rec) {
                            exportItem = ExportItem(url: url)
                        } else {
                            // [A15] fileURL 对丢失文件返回 nil，以前静默不弹 ShareSheet；补 toast。
                            showToast("文件已丢失，无法导出")
                        }
                    },
                    // 成员初始化器的参数顺序必须与 DownloadRow 的声明顺序一致（onPlay 在最后）
                    onPlay: { playDownloaded(rec) })
    }

    // MARK: 轻提示（下载详情）

    /// [A15] 2 秒自动消失的轻提示；同一个文案重复触发时只重置计时，不会叠加多条。
    private func showToast(_ text: String) {
        toastText = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toastText == text { toastText = nil }
        }
    }

    private func pauseAll() {
        for r in records where r.state == .downloading || r.state == .waiting {
            manager.pause(r.id)
        }
    }

    // MARK: 离线点播

    /// 从已下载的本机文件起播。`rec` = 行内点的那一条；nil = 整本入口（正在播的那条，否则第一条）。
    ///
    /// 播放列表 = 本书全部 `.done` 的 `.local` 记录（`records` 已按 index 升序）。
    /// 起播那一条先接进 AudioCache 槽位（stageForPlayback），Player.startItem 才会播本机文件。
    /// `ep.url` 只是让 Player 走完取地址那一步用的**远端提示**：优先记录里存的真实档位直链；
    /// 没有、又不是喜马系（喜马按 trackId 就能取址）时去详情缓存按 trackId 找这一集的地址。
    /// 【H4】整本打包：把 `state == .done` 的文件按原文件名拷到 `Caches/share/<书名>/`，
    /// 然后交给系统分享面板（目录）。不做 zip —— iOS 没有公开 API，硬写压缩包自己实现
    /// 反而会出兼容问题。完成后清掉上一次的临时目录，避免越攒越多。
    private func shareWholeBook() {
        let done = playableRecords
        guard !done.isEmpty else {
            showToast("还没有下载完成的集，无法分享")
            return
        }
        isPacking = true
        let bookTitle = title
        Task {
            let result = await Self.packForShare(title: bookTitle, records: done)
            await MainActor.run {
                isPacking = false
                if let dir = result.url {
                    exportItem = ExportItem(url: dir)
                } else {
                    showToast(result.message ?? "分享失败")
                }
            }
        }
    }

    /// 后台线程拷贝；返回临时目录 URL 或一句人话错误。
    private static func packForShare(title: String,
                                     records: [LocalStore.DownloadRecord]) async -> (url: URL?, message: String?) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("ting-share", isDirectory: true)
        let safe = title.replacingOccurrences(of: "/", with: "_")
                        .replacingOccurrences(of: ":", with: "_")
        let dir = root.appendingPathComponent(safe, isDirectory: true)
        do {
            // 清掉上一次的同名目录（分享面板关掉后系统仍可能持有引用，这里只删自己的副本）
            if fm.fileExists(atPath: dir.path) { try? fm.removeItem(at: dir) }
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            return (nil, "打包目录创建失败")
        }

        var copied = 0
        for rec in records.sorted(by: { ($0.index, $0.trackId) < ($1.index, $1.trackId) }) {
            guard let src = DownloadManager.fileURL(for: rec) else { continue }
            let dest = dir.appendingPathComponent(src.lastPathComponent)
            do {
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                try fm.copyItem(at: src, to: dest)
                copied += 1
            } catch {
                CrashLog.write("DL", "pack copy failed \(rec.id) \(error.localizedDescription)")
            }
        }
        guard copied > 0 else {
            try? fm.removeItem(at: dir)
            return (nil, "本地文件都不在了，无法分享")
        }
        return (dir, nil)
    }

    private func playDownloaded(_ rec: LocalStore.DownloadRecord?) {
        let done = playableRecords
        guard !done.isEmpty else { return }
        let player = Player.shared
        let target = rec.flatMap { r in done.first { $0.id == r.id } }
            ?? done.first { $0.trackId == player.currentTrackId
                && $0.sourceId == player.currentSourceId
                && (player.state == .playing || player.state == .paused) }
            ?? done[0]
        // 文件不在了（用户在「文件」App 删了 / 缓存被清）就不起播：启动对账会把这种记录标成失败
        guard DownloadManager.stageForPlayback(target) else {
            CrashLog.write("DL", "stage for playback failed \(target.id)")
            // [A15] 以前只写日志，用户点播放没反应；补 toast 说明原因。
            showToast("本地文件不在了，无法播放")
            return
        }
        let book = SharedBridge.BookCard(bookUrl: target.bookUrl,
                                         title: title,
                                         author: "",
                                         coverUrl: downloadBookCover(bookUrl: bookUrl, meta: meta),
                                         albumId: SharedBridge.albumId(from: target.bookUrl),
                                         trackCount: Int64(done.count),
                                         playCount: 0,
                                         isFinished: nil,
                                         sourceId: target.sourceId)
        let rows = done.map { Self.episodeRow(for: $0) }
        let ep = rows.first { $0.trackId == target.trackId } ?? Self.episodeRow(for: target)
        let sourceId = target.sourceId
        let needsLookup = ep.url.isEmpty && !sourceId.hasPrefix("ximalaya") && !target.bookUrl.isEmpty
        if !needsLookup {
            player.playEpisode(ep, book: book, sourceId: sourceId, episodes: rows)
            player.showFullScreen = true
            return
        }
        // 模板站 / 酷我 / B 站：记录里没存单集地址，详情缓存按 trackId 找；找不到照原样起播，由 Player 报出真实原因
        Task { @MainActor in
            let hit = await DetailCache.loadOffMain(sourceId: sourceId, bookUrl: target.bookUrl)?
                .rows.first { $0.trackId == target.trackId }
            let resolved: SharedBridge.EpisodeRow
            if let hit, !hit.url.isEmpty {
                resolved = SharedBridge.episodeRow(title: ep.title, trackId: ep.trackId,
                                                   index: ep.index, durationMs: ep.durationMs,
                                                   coverUrl: ep.coverUrl, url: hit.url)
            } else {
                resolved = ep
            }
            Player.shared.playEpisode(resolved, book: book, sourceId: sourceId, episodes: rows)
            Player.shared.showFullScreen = true
        }
    }

    /// 一条下载记录 → 播放列表里的一行。url 用记录里存的真实档位直链（没有就空串，交给 Player 兜底）
    private static func episodeRow(for rec: LocalStore.DownloadRecord) -> SharedBridge.EpisodeRow {
        SharedBridge.episodeRow(title: rec.episodeTitle.isEmpty ? "第 \(rec.index) 集" : rec.episodeTitle,
                                trackId: rec.trackId,
                                index: rec.index > 0 ? rec.index : 1,
                                durationMs: 0,
                                coverUrl: "",
                                url: Player.pickQualityURL(rec.qualityOptions, pref: "") ?? "")
    }

    private func resumeAll() {
        for r in records where r.state == .paused || r.state == .failed {
            manager.resume(r.id)
        }
    }

    private func deleteAll() {
        for r in records { manager.remove(r.id) }
    }
}

/// 单集一行：集号 / 标题 / 音质 / 大小 / 状态 / 操作
private struct DownloadRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let rec: LocalStore.DownloadRecord
    let onPause: () -> Void
    let onResume: () -> Void
    let onRetry: () -> Void
    let onDelete: () -> Void
    let onExport: () -> Void
    /// 【离线点播】这一集已下到本地时行首的播放钮
    let onPlay: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.gapBar) {
            HStack(spacing: DS.Space.s) {
                // 【离线点播】只有「已完成 + 本地模式 + 有 trackId」才给播放钮：
                // 行里已经有 暂停/继续/重试/导出/删除 四枚操作，整行可点会和它们抢手势，所以放在行首。
                if isPlayable {
                    Button(action: onPlay) {
                        Image(systemName: "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放这一集")
                }
                Text(rec.index > 0 ? "第 \(rec.index) 集" : "第 ? 集")
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(minWidth: DS.hitTarget, alignment: .leading)
                Text(rec.episodeTitle.isEmpty ? "未命名章节" : rec.episodeTitle)
                    .font(.subheadline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Spacer(minLength: 0)
                Text(stateText)
                    .font(.caption2)
                    .foregroundStyle(stateColor)
            }

            // 【行高恒定】进度条槽位常驻（4pt），只按状态切 opacity。
            // 以前这里按 if 增删：每下完一集，这一行就从 ~60pt 掉到 ~44pt，整张列表在眼前塌一下。
            // 槽位用 DS.Space.xs（=4），不是裸数字；隐藏时也不吃触摸/无障碍。
            ProgressView(value: rec.fraction)
                .tint(Theme.accent)
                .frame(height: DS.Space.xs)
                .opacity(showsProgress ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(!showsProgress)

            HStack(spacing: DS.Space.gapTitle) {
                Text(qualityText)
                    .font(.caption2)
                    .padding(.horizontal, DS.Space.gapBar)
                    .padding(.vertical, DS.Space.xxs)
                    .background(Capsule().fill(Theme.accent.opacity(0.12)))
                    .foregroundStyle(Theme.accent)
                // 失败时这一格改显示原因（单行截断）：不再额外长出一行，
                // 行高在所有状态下一致 —— 失败不会把下面的行推下去。
                Text(rec.state == .failed ? failureText : sizeText)
                    .font(.caption2)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(rec.state == .failed ? DS.Palette.error : DS.Palette.onSurfaceVariant)
                    .accessibilityLabel(rec.state == .failed ? "失败：" + failureText : sizeText)
                Spacer(minLength: 0)
                // 【宽度恒定】操作区按最宽状态预留：「暂停/继续/重试/导出」这一枚的位置常驻，
                // 状态切换时按钮不左右跳。宽度用 DS.hitTarget × 2（=88），不写裸数字。
                HStack(spacing: DS.Space.gapTitle) {
                    if rec.state == .downloading {
                        Button("暂停", action: onPause).font(.caption)
                    } else if rec.state == .paused {
                        Button("继续", action: onResume).font(.caption)
                    } else if rec.state == .failed {
                        Button("重试", action: onRetry).font(.caption)
                    } else if rec.state == .done, rec.mode == .local {
                        Button("导出", action: onExport).font(.caption)
                    }
                    Button("删除", role: .destructive, action: onDelete).font(.caption)
                }
                .frame(minWidth: DS.hitTarget * 2, alignment: .trailing)
            }

        }
        // 行高与队列页同源：≥64（内容更多时按内容长，不裁字）
        .frame(minHeight: PanelRow.minHeight, alignment: .leading)
        // 失败那一刻抖一次（不 onAppear：冷启动时列表里已有的失败行不该集体发抖）。
        // border: false —— 这一行已经有红色的失败原因，再套红框是双重编码。
        .dsError(rec.state == .failed, border: false)
    }

    /// 失败原因：去掉换行/首尾空白，空串给兜底文案；只显示单行，完整内容走无障碍标签
    private var failureText: String {
        let raw = (rec.errorText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "下载失败" : raw.replacingOccurrences(of: "\n", with: " ")
    }

    /// 行首播放钮的显示条件：已完成 + 本地模式 + 有 trackId（Player 命中本地槽位要靠它）
    private var isPlayable: Bool {
        rec.state == .done && rec.mode == .local && rec.trackId > 0
    }

    private var qualityText: String {
        let selected = DownloadQuality(rawValue: rec.qualityTitle)?.title ?? rec.qualityTitle
        let actual = rec.qualityLabel.isEmpty ? "" : " · " + rec.qualityLabel
        return selected + actual
    }

    /// 进度条只在这三种状态下可见（槽位始终占位，见 body 里的「行高恒定」注释）
    private var showsProgress: Bool {
        switch rec.state {
        case .downloading, .paused, .waiting: return true
        case .done, .failed: return false
        }
    }

    private var stateText: String {
        switch rec.state {
        case .waiting:
            // [F2] Wi-Fi 闸拦下的任务在行内可见，不再只藏在 errorText 里
            return rec.errorText == "等待 Wi-Fi" ? "等待 Wi-Fi" : "等待中"
        case .downloading: return "下载中"
        case .paused:
            // [W4] 有落盘的续传数据时明确告诉用户「接着下」而不是「重下」
            return DownloadManager.shared.hasResumeData(rec.id) ? "已暂停 · 可续传" : "已暂停"
        case .done: return "已完成"
        case .failed: return "失败"
        }
    }

    private var stateColor: Color {
        switch rec.state {
        case .done: return DS.Palette.success
        case .failed: return DS.Palette.error
        case .downloading: return Theme.accent
        default: return DS.Palette.onSurfaceVariant
        }
    }

    private var sizeText: String {
        let written = AudioCache.humanSize(rec.bytesWritten)
        if rec.totalBytes > 0, rec.state != .done {
            return written + " / " + AudioCache.humanSize(rec.totalBytes)
        }
        return written
    }
}

// MARK: - 导出
// [CI] ShareSheet 已定义在 MineView.swift:590（同 target、internal），这里复用，不要再声明一份。
// 之前重写 UI 段时被覆盖回来了，导致 invalid redeclaration。
