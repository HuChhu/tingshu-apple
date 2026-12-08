import Foundation
import UIKit

/// 崩溃与错误记录（写在 Documents/crash/ 下；通过「我的 → 运行日志」页分享导出，
/// 不依赖 UIFileSharingEnabled，避免整个 Documents 暴露给文件 App）。
/// 参考摸鱼听书的 RepoLog / SourceLog：它把关键路径都打日志，出问题能定位。
/// iOS 有个限制：App 自己闪退时进程被杀，来不及写日志，所以这里分两类：
///   ① 可捕获的错误（Kotlin 异常、网络失败、解码失败）—— 立即落盘
///   ② 未捕获异常（NSException）—— 用 NSSetUncaughtExceptionHandler 抢在进程结束前写
///
/// 【v1.4.10 补齐三个短板，仍不引第三方库】
///  · 大小轮转：单文件 2MB 封顶、目录总量 24MB 封顶。以前只有「按天分文件 + 7 天保留」，
///    一个 PROGRESS 死循环能在几小时里写出几十 MB，而 merged() 又是整文件读进内存 → 日志页卡死。
///  · 等级：trace/debug/info/warn/error。148 个调用点的 write(tag, message) 签名一个字没动，
///    内部默认 .info；要分级时走三参重载。
///  · 导出有界：merged() 只读最新 3 个文件（单文件已被 2MB 封顶 → 上限 6MB）。
enum CrashLog {
    private static let dirName = "crash"

    // 崩溃处理器专用常量：必须是 internal static let，
    // 写成函数内字面量会被优化掉（实测 Release 包里 FATAL 串 0 命中）。
    static let fatalDirName = "crash"
    static let fatalFilePrefix = "fatal-"
    // 注意：Swift 对 <=15 字节的字符串会用立即数指令内联，**不进 __cstring**，
    // 所以外面 strings 扫不到。这里刻意写长（>15 字节），确保产物可被审计验证。
    static let fatalHeader = "=== TINGSHU-FATAL-CRASH ===\n"
    static let fatalMarker = "TINGSHU_CRASH_LOG_V1"
    private static let lock = NSLock()

    /// 日志等级。数字越大越严重：只有 warn 以上才配「出事了也要留下」的待遇。
    enum Level: Int, Comparable {
        case trace = 0
        case debug = 1
        case info = 2
        case warn = 3
        case error = 4

        /// 行里只放一个字母：日志页一行本来就长，再写五个字符会顶到折行。
        var mark: String {
            switch self {
            case .trace: return "T"
            case .debug: return "D"
            case .info: return "I"
            case .warn: return "W"
            case .error: return "E"
            }
        }

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// 单文件上限 2MB。超了就从下一号文件接着写（app-2026-12-08.log → app-2026-12-08-1.log）。
    /// 不做 rename/move：那要引入新的 FileManager 语义，而「换文件名重开句柄」效果一样。
    private static let maxFileBytes: Int64 = 2 * 1024 * 1024
    /// 目录总量上限 24MB（含崩溃处理器写的 fatal-*.log）。超了按修改时间从旧到新删。
    private static let maxTotalBytes: Int64 = 24 * 1024 * 1024
    /// merged() 只读最新几个文件：单文件已被 2MB 封顶 → 导出上限 6MB。
    private static let mergedFileLimit = 3

    static var dir: URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(dirName, isDirectory: true)
    }

    /// 日期格式器只建一次。以前 currentFile 每写一条日志 new 一个 DateFormatter，
    /// 而文件里 :48 的注释还写着「日期格式器只建一次」—— 自己打自己的脸，
    /// 每秒几十条 PROGRESS 的时候这就是纯浪费。
    private static let dayDf: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static var currentFile: URL {
        dir.appendingPathComponent("app-\(dayDf.string(from: Date())).log")
    }

    /// 当天第 index 号文件：0 = app-<day>.log，n = app-<day>-<n>.log
    private static func rotatedFile(day: String, index: Int) -> URL {
        let name = index <= 0 ? "app-\(day).log" : "app-\(day)-\(index).log"
        return dir.appendingPathComponent(name)
    }

    /// 只保留最近 7 天。用户装了好几个版本，日志一天一个文件永不清理，
    /// merged() 又把**全部**文件读进内存拼字符串 —— 日志页打开要卡好几秒。
    /// 清理只在写日志时顺手做一次（同一天只做一次），不在读路径上做。
    private static var lastPruneDay: String = ""
    /// 返回 true 表示这次真的删了东西（总量记账要重新扫一遍）
    private static func pruneIfNeeded() -> Bool {
        let today = dayDf.string(from: Date())
        if lastPruneDay == today { return false }
        lastPruneDay = today
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        var removed = false
        for f in allFiles() {
            let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if m < cutoff {
                try? FileManager.default.removeItem(at: f)
                removed = true
            }
        }
        return removed
    }

    /// 安装未捕获异常处理器。放在 App 启动最早处（AppDelegate/init 里）。
    static func installUncaughtHandler() {
        // C 函数指针不能捕获上下文（dir 是实例属性）→ 用文件级自由函数
        NSSetUncaughtExceptionHandler { exception in
            writeFatalSync(name: exception.name.rawValue,
                           reason: exception.reason ?? "(no reason)",
                           stack: exception.callStackSymbols.joined(separator: "\n"))
        }
    }

    /// 高频标签（每秒都会打）不做 fsync，否则主线程被拖慢。
    /// NET：引擎请求是成批回传的（一次打开日志页可能几十条），逐条 fsync 是纯浪费；
    /// 调用方批量写完自己调一次 flush() 就够（见 MineView 的日志页）。
    private static let highFrequencyTags: Set<String> = ["TICK", "PROGRESS", "UI", "NET"]

    /// 写一条日志。线程安全，写失败静默（日志不能拖垮主流程）。
    /// 日期格式器只建一次（每次 new DateFormatter 在主线程上是毫秒级开销）
    private static let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// 复用文件句柄：每次 open/close 比写好几百字节本身贵得多
    private static var handle: FileHandle?
    /// 当前句柄对准的文件路径（跨天/轮转靠它判断要不要重开）
    private static var activePath: String?
    /// 当前文件已写字节数。open 时以磁盘实际大小为准，之后按本次写入累加 ——
    /// 这样每条日志都不用再 stat 一次（高频日志里 stat 就是纯开销）。
    private static var activeBytes: Int64 = 0
    /// 当前文件属于哪一天（跨天要换文件）
    private static var activeDay: String = ""
    /// 当天文件序号（0 = app-<day>.log）
    private static var dayIndex: Int = 0
    /// 目录总字节的增量记账。-1 = 本次进程还没扫过，首次写入时扫一次。
    private static var totalTally: Int64 = -1

    /// 写一条日志（默认 info）。签名与 v1.4.9 完全一致，148 个调用点不用动。
    static func write(_ tag: String, _ message: String) {
        write(tag, message, level: .info)
    }

    /// 带等级的写入口（v1.4.10 新增）。tag 仍是聚合键（PLAY/NET/SEARCH…），
    /// level 决定行里的等级标记和是否强制 fsync；warn 以上不论 tag 一律同步落盘 ——
    /// 真正出事的那几行最值钱，宁可慢一点。
    static func write(_ tag: String, _ message: String, level: Level) {
        lock.lock()
        defer { lock.unlock() }
        appendLocked(tag: tag, message: message, level: level)
    }

    /// 调用方必须已持锁
    private static func appendLocked(tag: String, message: String, level: Level) {
        let line = "[\(df.string(from: Date()))][\(tag)][\(level.mark)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if pruneIfNeeded() { totalTally = -1 }
        if totalTally < 0 { totalTally = totalBytes }
        ensureFileLocked(extra: Int64(data.count))
        guard let h = handle else { return }
        do {
            try h.write(contentsOf: data)
        } catch {
            return
        }
        activeBytes += Int64(data.count)
        totalTally += Int64(data.count)

        // 只对「关键事件」fsync：崩溃后要保住的那几条。高频标签不同步，避免拖慢主线程。
        // 等级 warn 以上例外 —— 那是真出事了，慢也要落盘。
        if level >= .warn || !highFrequencyTags.contains(tag) {
            try? h.synchronize()
        }
        // 总量超了就按 mtime 从旧到新删（记账先超再扫，扫描本身不在每条日志上做）
        if totalTally > maxTotalBytes { enforceTotalCapLocked() }
    }

    /// 保证句柄指向一个「还有空间」的文件：跨天、轮转、首次写入都走这里。
    private static func ensureFileLocked(extra: Int64) {
        let day = dayDf.string(from: Date())
        if handle == nil || activeDay != day {
            // 新的一天（或本次进程第一次写）：接着当天最后一个文件写；
            // 它已经写满就直接从下一号开始，不往满文件里硬塞。
            try? handle?.close()
            handle = nil
            activeDay = day
            dayIndex = latestIndexLocked(day: day)
            openLocked(rotatedFile(day: day, index: dayIndex))
            if activeBytes >= maxFileBytes {
                rotateLocked(day: day)
                return
            }
            if activeBytes + extra > maxFileBytes { rotateLocked(day: day) }
            return
        }
        // activeBytes > 0 才轮转：否则一条超长日志会把自己轮转进死循环
        if activeBytes > 0, activeBytes + extra > maxFileBytes {
            rotateLocked(day: day)
        }
    }

    private static func rotateLocked(day: String) {
        try? handle?.close()
        handle = nil
        dayIndex += 1
        openLocked(rotatedFile(day: day, index: dayIndex))
    }

    /// 打开（必要时创建）文件并把句柄挪到末尾
    private static func openLocked(_ file: URL) {
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: file)
        activePath = file.path
        try? handle?.seekToEnd()
        // 文件可能是上一个进程写的：以磁盘实际大小为准（resourceValues 在本仓库已在用）
        activeBytes = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// 当天已有文件的最大序号（0 = 无后缀那份）。只为「重启 App 后接着写」用，一次 open 扫一次。
    private static func latestIndexLocked(day: String) -> Int {
        let prefix = "app-\(day)"
        var maxIndex = 0
        for f in allFiles() {
            let name = f.lastPathComponent
            guard name.hasPrefix(prefix), name.hasSuffix(".log") else { continue }
            let mid = name.dropFirst(prefix.count).dropLast(4)
            guard mid.hasPrefix("-"), let n = Int(mid.dropFirst()), n > 0 else { continue }
            if n > maxIndex { maxIndex = n }
        }
        return maxIndex
    }

    /// 目录总量超过 24MB：按修改时间从旧到新删，删到回到上限以内。
    /// 正在写的那个文件跳过（它是刚写的，正常情况下也轮不到它）。
    private static func enforceTotalCapLocked() {
        var current = totalBytes
        totalTally = current
        guard current > maxTotalBytes else { return }
        // allFiles() 是「新 → 旧」，倒过来就是从最旧的删
        for f in allFiles().reversed() {
            if current <= maxTotalBytes { break }
            if let p = activePath, f.path == p { continue }
            let size = Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            do {
                try FileManager.default.removeItem(at: f)
                current -= size
                totalTally = current
            } catch {
                continue
            }
        }
    }

    /// 进程退出前调用一次，把缓冲刷盘
    static func flush() {
        lock.lock(); defer { lock.unlock() }
        try? handle?.synchronize()
    }

    /// 装「进后台 / 将终止」钩子：非关键事件的日志这时统一刷盘，
    /// 平时不做 fsync 省主线程开销，真正退出前一条都不丢。
    static func installFlushObservers() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                       object: nil, queue: nil) { _ in flush() }
        nc.addObserver(forName: UIApplication.willTerminateNotification,
                       object: nil, queue: nil) { _ in flush() }
    }

    /// 便捷：记录一次播放失败（带上下文，出问题时一眼看出是哪本书哪一集）
    static func playbackFailed(book: String, episode: String, trackId: Int64,
                               source: String, reason: String) {
        write("PLAY", "book=\(book) ep=\(episode) track=\(trackId) src=\(source) -> \(reason)")
    }

    /// 便捷：记录搜索（慢的时候能看出慢在哪一路）
    static func search(_ keyword: String, path: String, ms: Int, count: Int, note: String = "") {
        write("SEARCH", "kw=\(keyword) path=\(path) took=\(ms)ms count=\(count) \(note)")
    }

    /// 列出所有日志文件（设置页「导出日志」用）
    static func allFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey]))?
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            } ?? []
    }

    /// 合并日志成一份文本（给用户复制/分享）
    /// v1.4.10：只读最新 3 个文件。单文件已有 2MB 轮转封顶 → 导出上限 6MB，
    /// 日志页打开不会再因为几十 MB 的历史把主线程卡住。
    /// [回归C R3] allFiles() 按修改时间降序（最新在前）。以前写 suffix(7) 取到的是数组尾部
    /// = 最旧 7 个，导出的日志里没有刚复现的那条，和排障目的正好相反。
    static func merged() -> String {
        allFiles().prefix(mergedFileLimit).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        // 必须先关句柄再删文件：否则后续写入会进已 unlink 的 fd，静默丢日志
        try? handle?.close()
        handle = nil
        activePath = nil
        activeBytes = 0
        activeDay = ""
        dayIndex = 0
        totalTally = 0
        for f in allFiles() { try? FileManager.default.removeItem(at: f) }
    }

    static var totalBytes: Int64 {
        allFiles().reduce(0) { sum, f in
            sum + Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

/// 崩溃处理器专用：无锁、不捕获上下文（C 函数指针限制）。
/// 崩溃路径绝对不能抢 NSLock —— 主线程若正持锁写日志，这里会死锁，
/// 最需要的那条崩溃栈反而丢失。
@inline(never)
private func writeFatalSync(name: String, reason: String, stack: String) {
    let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    let dir = base.appendingPathComponent(CrashLog.fatalDirName, isDirectory: true)
    let text = CrashLog.fatalHeader + name + ": " + reason + "\n" + stack + "\n"
    let f = dir.appendingPathComponent(CrashLog.fatalFilePrefix
        + String(Int(Date().timeIntervalSince1970)) + ".log")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? text.data(using: .utf8)?.write(to: f)
}
