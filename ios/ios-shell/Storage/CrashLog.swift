import Foundation
import UIKit

/// 崩溃与错误记录（写在 Documents/crash/ 下；通过「我的 → 运行日志」页分享导出，
/// 不依赖 UIFileSharingEnabled，避免整个 Documents 暴露给文件 App）。
/// 参考摸鱼听书的 RepoLog / SourceLog：它把关键路径都打日志，出问题能定位。
/// iOS 有个限制：App 自己闪退时进程被杀，来不及写日志，所以这里分两类：
///   ① 可捕获的错误（Kotlin 异常、网络失败、解码失败）—— 立即落盘
///   ② 未捕获异常（NSException）—— 用 NSSetUncaughtExceptionHandler 抢在进程结束前写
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

    /// 只保留最近 7 天。用户装了好几个版本，日志一天一个文件永不清理，
    /// merged() 又把**全部**文件读进内存拼字符串 —— 日志页打开要卡好几秒。
    /// 清理只在写日志时顺手做一次（同一天只做一次），不在读路径上做。
    private static var lastPruneDay: String = ""
    private static func pruneIfNeeded() {
        let today = dayDf.string(from: Date())
        if lastPruneDay == today { return }
        lastPruneDay = today
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        for f in allFiles() {
            let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if m < cutoff { try? FileManager.default.removeItem(at: f) }
        }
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

    /// 高频标签（每秒都会打）不做 fsync，否则主线程被拖慢
    private static let highFrequencyTags: Set<String> = ["TICK", "PROGRESS", "UI"]

    /// 写一条日志。线程安全，写失败静默（日志不能拖垮主流程）。
    /// 日期格式器只建一次（每次 new DateFormatter 在主线程上是毫秒级开销）
    private static let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// 复用文件句柄：每次 open/close 比写好几百字节本身贵得多
    private static var handle: FileHandle?
    private static var handlePath: String?

    static func write(_ tag: String, _ message: String) {
        lock.lock()
        defer { lock.unlock() }
        let line = "[\(df.string(from: Date()))][\(tag)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        pruneIfNeeded()
        let file = currentFile

        // 跨天换文件：路径变了就重开句柄
        if handle == nil || handlePath != file.path {
            try? handle?.close()
            if !FileManager.default.fileExists(atPath: file.path) {
                FileManager.default.createFile(atPath: file.path, contents: nil)
            }
            handle = try? FileHandle(forWritingTo: file)
            handlePath = file.path
            try? handle?.seekToEnd()
        }
        guard let h = handle else { return }
        try? h.write(contentsOf: data)

        // 只对「关键事件」fsync：崩溃后要保住的那几条。高频标签不同步，避免拖慢主线程。
        if !highFrequencyTags.contains(tag) {
            try? h.synchronize()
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

    /// 合并全部日志成一份文本（给用户复制/分享）
    static func merged() -> String {
        // 最近 7 个文件就够排查了；以前是全部读进内存，装过几个版本之后会很慢。
        // [回归C R3] allFiles() 按修改时间降序（最新在前）。以前写 suffix(7) 取到的是数组尾部
        // = 最旧 7 个，导出的日志里没有刚复现的那条，和排障目的正好相反。
        allFiles().prefix(7).compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    static func clear() {
        lock.lock()
        defer { lock.unlock() }
        // 必须先关句柄再删文件：否则后续写入会进已 unlink 的 fd，静默丢日志
        try? handle?.close()
        handle = nil
        handlePath = nil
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
