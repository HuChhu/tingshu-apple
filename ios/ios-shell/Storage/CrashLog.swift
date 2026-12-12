import Foundation
import SwiftUI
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
        // 不裸下标：苹果目前保证 Document 目录一定存在，但这条路径在启动早期就会走到，
        // 一旦为空中括号就是启动即崩。退到沙盒根目录，日志依然写得出去。
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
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
    /// 【2026-12-09 性能】当天的日期串缓存。
    /// DateFormatter.format 是重活（10–40µs）；以前**每条日志**要算 3 次（时间戳 + prune + 换天判断），
    /// tab 来回切、播放进度刷新时这些全压在主线程上。现在"今天是几号"最多 5 秒算一次。
    private static var cachedDay = ""
    private static var cachedDayAtMs: Int64 = -1
    /// 同一毫秒内复用时间戳文本：切 tab / 一次交互打 3-5 行时，格式化只做一次
    private static var cachedTs = ""
    private static var cachedTsMs: Int64 = -1
    private static func dayString(_ now: Date) -> String {
        let ms = Int64(now.timeIntervalSince1970 * 1000)
        if !cachedDay.isEmpty, ms >= cachedDayAtMs, ms - cachedDayAtMs < 5_000 { return cachedDay }
        let s = dayDf.string(from: now)
        cachedDay = s
        cachedDayAtMs = ms
        return s
    }
    /// 目录已经确认存在（省掉每行一次 createDirectory 系统调用）
    private static var dirReady = false

    /// 返回 true 表示这次真的删了东西（总量记账要重新扫一遍）
    private static func pruneIfNeeded(day today: String) -> Bool {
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

    /// 安装崩溃钩子。放在 App 启动最早处（AppDelegate/init 里）。
    ///
    /// 【2026-12-09 补齐】以前这里只接 NSSetUncaughtExceptionHandler —— 它**只**接 ObjC 异常。
    /// Swift 运行时崩溃（数组越界、强制解包 nil、栈溢出、断言…）走的是 POSIX 信号，
    /// 那条路以前一条现场都不留，用户只看到闪退。现在三类一起装：
    ///   ① NSException → writeFatalSync（进程还活着，可以用 Foundation 拼字符串）
    ///   ② POSIX 信号   → crashSignalHandler（只能 async-signal-safe，见文件末尾那一段）
    ///   ③ 运行标记     → 启动写 run.marker、正常退出删；下次启动据此知道「上次没退干净」
    static func installUncaughtHandler() {
        // C 函数指针不能捕获上下文（dir 是实例属性）→ 用文件级自由函数
        NSSetUncaughtExceptionHandler { exception in
            writeFatalSync(name: exception.name.rawValue,
                           reason: exception.reason ?? "(no reason)",
                           stack: exception.callStackSymbols.joined(separator: "\n"))
        }
        installSignalCapture()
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
        let now = Date()                                     // 只取一次：下面时间戳和"今天"共用
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        if nowMs != cachedTsMs || cachedTs.isEmpty {
            cachedTs = df.string(from: now)
            cachedTsMs = nowMs
        }
        let line = "[\(cachedTs)][\(tag)][\(level.mark)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if !dirReady, (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil {
            dirReady = true
        }
        let day = dayString(now)
        if pruneIfNeeded(day: day) { totalTally = -1 }
        if totalTally < 0 { totalTally = totalBytes }
        ensureFileLocked(day: day, extra: Int64(data.count))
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
    private static func ensureFileLocked(day: String, extra: Int64) {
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
                       object: nil, queue: nil) { _ in
            flush()
            // 正常退出：清掉运行标记。被系统直接杀掉/被信号杀死时走不到这里 → 下次启动就知道没退干净
            markRunClean()
        }
    }

    /// 便捷：记录一次播放失败（带上下文，出问题时一眼看出是哪本书哪一集）
    /// 播放页入口（2026-12-09）。一次点击**只打 1 行**，tag 仍用 PLAY。
    ///
    /// 专治「所有入口进不了播放器」这类问题：把「谁点的 / 当时播放状态 / 开关前后值」写在一起，
    /// 事后一眼能分出三种失败：
    ///   · entry=... fullscreen=0->1 但**没有**紧跟一条 cover appear → 呈现链路没触发
    ///   · entry=... fullscreen=1->1 → 值本来就是 true，Binding 没变化，cover 不会重新呈现
    ///   · 有 cover appear 但立刻跟一条 cover disappear → 被别处 set(false) 关掉了
    static func playerEntry(_ site: String, state: String, from: Bool, to: Bool) {
        write("PLAY", "entry=\(site) state=\(state) fullscreen=\(from ? "1" : "0")->\(to ? "1" : "0")")
    }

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

    /// 只取合并日志的尾部 `maxBytes` 字节（B17：日志页首屏只渲染尾部，避免最多 6MB 一次塞进 Text）。
    /// 起点先回退到 UTF-8 字符边界，再退到本行行首：不出现半个汉字 / 半行日志。
    static func mergedTail(maxBytes: Int) -> String {
        tail(of: merged(), maxBytes: maxBytes)
    }

    /// 从已有文本取尾部；供日志页在已拿到全文时复用，避免二次读盘。
    static func tail(of text: String, maxBytes: Int) -> String {
        guard maxBytes > 0 else { return "" }
        let data = Data(text.utf8)
        guard data.count > maxBytes else { return text }
        var start = data.count - maxBytes
        // 跳过 UTF-8 续字节，避免从半个字符开始
        while start < data.count, (data[start] & 0xC0) == 0x80 { start += 1 }
        // 再退到本行行首：最多多带一行，不出现半行
        if let lastNewline = data[..<start].lastIndex(of: 0x0A) {
            start = lastNewline + 1
        }
        return String(decoding: data[start...], as: UTF8.self)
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


// MARK: - 崩溃捕获（POSIX 信号路径，2026-12-09）

/// 信号上下文的共享现场：**全部在 install 阶段预分配 / 预拼好**。
///
/// 为什么非得这么写：signal handler 跑在崩溃现场，只能调 async-signal-safe 的函数
/// （POSIX 白名单：read / write / open / close / fsync / signal / raise / _exit 等）。
/// 任何一次 malloc、Swift String 拼接、Foundation 调用都可能二次崩溃，把唯一的现场弄丢。
/// 所以 handler 里只做三件事：写预拼好的头部 → 让系统把调用栈直接写进预开的 fd → 写结尾，然后重抛信号。
private enum CrashScene {
    /// 本次启动的崩溃文件句柄（install 时 open；handler 里只 write）
    static var fd: Int32 = -1
    /// 6 个信号各一段预拼头部：槽位首字节 = 长度，其后是 ASCII
    static var headPool: UnsafeMutablePointer<UInt8>?
    /// backtrace 的输出缓冲（预分配，handler 里绝不 malloc）
    static var frames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    /// 结尾标记（同样预分配）
    static var tail: UnsafeMutablePointer<UInt8>?
    static var tailLen = 0
    /// 本次启动的崩溃文件路径（读报告时要排除它：它此刻是空的，不代表崩溃）
    static var currentPath = ""
    /// 上次进程是否非正常退出（启动那一刻的快照；上滑杀后台也会是 true）
    static var previousRunUnclean = false
    /// 上次运行**真的崩了**（有现场文件才算）——把「被强杀」和「崩溃」分开，避免误报
    static var previousRunCrashed = false
    /// 运行标记：启动写、正常退出删
    static var runMarkerURL: URL { CrashLog.dir.appendingPathComponent("run.marker") }
}

private let crashSlotBytes = 128
private let crashFrameCount = 64
private let crashSignalNames = ["SIGABRT", "SIGSEGV", "SIGBUS", "SIGFPE", "SIGILL", "SIGTRAP"]

private let reportStamp: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f
}()

private let fileStamp: DateFormatter = {
    let f = DateFormatter()
    // 带毫秒：万一「崩溃 → 1 秒内重启」，同一秒的文件名会撞上并被 O_TRUNC 清掉
    f.dateFormat = "yyyyMMdd-HHmmss-SSS"
    return f
}()

/// 信号 → 槽位序号（handler 里不能建字典/字符串，只能这样查）
private func crashSlot(_ sig: Int32) -> Int {
    switch sig {
    case SIGABRT: return 0
    case SIGSEGV: return 1
    case SIGBUS: return 2
    case SIGFPE: return 3
    case SIGILL: return 4
    default: return 5
    }
}

/// 信号处理函数。
///
/// **这里出现的每一个 C 函数都必须是 async-signal-safe**：
///     write / backtrace / backtrace_symbols_fd / fsync / signal / raise / _exit
/// backtrace() 严格讲不在 POSIX 白名单里（首次调用可能要加载 libgcc），但它是 Apple 平台上
/// 唯一能在信号上下文里拿到调用栈的手段；backtrace_symbols_fd 是故意挑的 —— 它直接往 fd 写，不 malloc。
private func crashSignalHandler(_ sig: Int32) {
    let fd = CrashScene.fd
    if fd >= 0 {
        if let pool = CrashScene.headPool {
            let base = pool + crashSlot(sig) * crashSlotBytes
            let len = Int(base.pointee)
            if len > 0 { _ = write(fd, base + 1, len) }
        }
        if let frames = CrashScene.frames {
            let n = backtrace(frames, Int32(crashFrameCount))
            if n > 0 { backtrace_symbols_fd(frames, n, fd) }
        }
        if let tail = CrashScene.tail, CrashScene.tailLen > 0 {
            _ = write(fd, tail, CrashScene.tailLen)
        }
        // 只为掉电兜底：进程被信号杀死时，write 过的数据本来就在内核页缓存里，不会丢
        _ = fsync(fd)
    }
    // 恢复系统默认处理再重抛：崩溃仍按系统规矩走，设置→隐私→分析与改进 里的官方报告也还在
    signal(sig, SIG_DFL)
    raise(sig)
    _exit(4)
}

extension CrashLog {
    /// 上次运行是否非正常退出（启动时算好，UI 直接读）
    static var previousRunUnclean: Bool { CrashScene.previousRunUnclean }

    /// 上次运行是不是**真的崩了**（有崩溃现场）
    static var lastRunCrashed: Bool { CrashScene.previousRunCrashed }

    /// 上次退出方式的一句话 —— 空态页和分享抬头都用它。
    /// 三态是为了不误报：用户从后台把 App 上滑杀掉不会走 willTerminate，marker 会留下来，
    /// 但那不是崩溃，不能对用户说「上次崩了」。
    static var lastExitText: String {
        if CrashScene.previousRunCrashed { return "上次运行崩溃了，现场已保留（见下方记录）" }
        if CrashScene.previousRunUnclean { return "上次被强制结束（上滑杀后台 / 系统回收），没有崩溃现场" }
        return "上次正常退出"
    }

    /// 上一轮那次运行有没有留下崩溃现场：拿 marker 里的启动时间当下界，只认之后写下的非空文件。
    private static func crashFileExists(since markerText: String?) -> Bool {
        guard let markerText = markerText?
            .trimmingCharacters(in: .whitespacesAndNewlines), !markerText.isEmpty else { return false }
        // 解析不出来（文件被截断/被改过）就当有 —— 宁可多提示一句，也别把真崩溃藏了
        guard let since = reportStamp.date(from: markerText) else { return true }
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        for url in urls {
            let name = url.lastPathComponent
            guard name.hasPrefix("signal-") || name.hasPrefix(fatalFilePrefix) else { continue }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0 else { continue }
            let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if mtime >= since.addingTimeInterval(-1) { return true }   // 容 1 秒：同一秒内写完的
        }
        return false
    }

    /// 预分配现场 + 装 6 个信号 + 打运行标记。幂等。
    static func installSignalCapture() {
        guard CrashScene.fd < 0 else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // 【2026-12-09 误报修正】先把上一轮的 marker 读出来：里面存的就是上一轮的启动时间，
        // 只有这个时间点之后写下的崩溃文件才算「上一轮崩的」。上滑杀后台不会调 willTerminate，
        // marker 留了下来 —— 以前这种情况会被当成「非正常退出」，但根本没有崩溃现场。
        let prevMarkerText = try? String(contentsOf: CrashScene.runMarkerURL, encoding: .utf8)
        CrashScene.previousRunUnclean = prevMarkerText != nil
        CrashScene.previousRunCrashed = crashFileExists(since: prevMarkerText)

        // 再清掉上一轮留下的空崩溃文件（每次启动都建一个空的；空 = 没崩）
        purgeEmptyCrashFiles()

        let now = Date()
        let stampText = reportStamp.string(from: now)
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"

        // ① 本次启动的崩溃文件：install 时就 open 好 —— handler 里再 open 不安全
        let url = dir.appendingPathComponent("signal-\(fileStamp.string(from: now)).log")
        CrashScene.currentPath = url.path
        CrashScene.fd = open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)

        // ② 6 段预拼头部（槽位首字节 = 长度，后面是 ASCII 正文）
        let pool = UnsafeMutablePointer<UInt8>.allocate(capacity: crashSlotBytes * crashSignalNames.count)
        pool.initialize(repeating: 0, count: crashSlotBytes * crashSignalNames.count)
        for (i, name) in crashSignalNames.enumerated() {
            let line = "\(fatalMarker) SIG=\(name) v=\(version) at=\(stampText)\n"
            let bytes = Array(line.utf8.prefix(crashSlotBytes - 1))
            pool[i * crashSlotBytes] = UInt8(bytes.count)
            for (j, b) in bytes.enumerated() { pool[i * crashSlotBytes + 1 + j] = b }
        }
        CrashScene.headPool = pool

        // ③ 结尾标记
        let tailBytes = Array("\n=== END TINGSHU-CRASH ===\n".utf8)
        let tail = UnsafeMutablePointer<UInt8>.allocate(capacity: tailBytes.count)
        tail.initialize(from: tailBytes, count: tailBytes.count)
        CrashScene.tail = tail
        CrashScene.tailLen = tailBytes.count

        // ④ 调用栈缓冲
        CrashScene.frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: crashFrameCount)

        // ⑤ 装信号（Swift 运行时崩溃都走这几条）
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGTRAP] {
            signal(sig, crashSignalHandler)
        }

        // ⑥ 运行标记：启动写、正常退出删 —— 下次启动据此知道上次没退干净
        try? stampText.write(to: CrashScene.runMarkerURL, atomically: true, encoding: .utf8)
    }

    /// 正常退出时清标记（willTerminate 里调；被系统直接杀掉时不会走到，那就按「非正常」算）
    static func markRunClean() {
        try? FileManager.default.removeItem(at: CrashScene.runMarkerURL)
    }

    /// 一次崩溃的摘要（给 UI 用）
    struct CrashSummary {
        let date: Date
        let signal: String
        let path: String
        let body: String
    }

    /// 所有已捕获的崩溃（按时间倒序）。空的 signal-*.log 不算。
    static func crashReports() -> [CrashSummary] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        var out: [CrashSummary] = []
        for url in urls {
            let name = url.lastPathComponent
            guard name.hasPrefix("signal-") || name.hasPrefix(fatalFilePrefix) else { continue }
            if url.path == CrashScene.currentPath { continue }        // 本次运行的空文件
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, let body = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let when = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            out.append(CrashSummary(date: when, signal: signalName(in: body), path: url.path, body: body))
        }
        return out.sorted { $0.date > $1.date }
    }

    /// 分享用的整份文本：能直接贴给人看
    static func crashReportText() -> String {
        let reports = crashReports()
        guard !reports.isEmpty else { return "（没有崩溃记录）" }
        let head = "=== 听书 崩溃报告 ===\nApp \(Bundle.main.versionText)\n设备 \(UIDevice.current.model) / iOS \(UIDevice.current.systemVersion)\n上次退出：\(lastExitText)\n"
        return ([head] + reports.map { r in
            "\n--- \(reportStamp.string(from: r.date)) · \(r.signal) ---\n\(r.body)"
        }).joined(separator: "\n")
    }

    /// 清空崩溃记录（用户点「清空」）
    static func clearCrashReports() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        for url in urls {
            let name = url.lastPathComponent
            guard name.hasPrefix("signal-") || name.hasPrefix(fatalFilePrefix) else { continue }
            if url.path == CrashScene.currentPath { continue }   // 正在用的那个不能删
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 从报告正文里抠出信号名（第一行形如 `TINGSHU_CRASH_LOG_V1 SIG=SEGV v=2.0.4 at=...`）
    private static func signalName(in text: String) -> String {
        for line in text.split(separator: "\n") {
            for token in line.split(separator: " ") where token.hasPrefix("SIG=") {
                return String(token.dropFirst(4))
            }
            if !line.hasPrefix("TINGSHU") { break }   // 只在头部那几行找
        }
        return "异常退出"
    }

    /// 上一轮留下的空崩溃文件（0 字节）直接删，免得目录越攒越多
    private static func purgeEmptyCrashFiles() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for url in urls where url.lastPathComponent.hasPrefix("signal-") {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size == 0 { try? FileManager.default.removeItem(at: url) }
        }
    }
}

// MARK: - 崩溃报告页（设置 → 关于 → 崩溃日志）

/// 给用户看的崩溃页：能看、能整份分享（分享格式直接贴给人就能定位）。
struct CrashReportPage: View {
    @State private var reports: [CrashLog.CrashSummary] = []
    @State private var showShare = false

    var body: some View {
        Group {
            if reports.isEmpty {
                // 【2026-12-09】空态必须独立成页：塞在 List 里会变成一个左对齐的行，
                // 看着像"加载失败"而不是"确实没有崩溃"。
                ContentUnavailableView {
                    Label("没有崩溃记录", systemImage: "checkmark.seal")
                } description: {
                    Text("真闪退了的话，这里会显示信号名和调用栈。")
                } actions: {
                    // 没有现场也要交代「上次是怎么退出的」，否则这页等于什么都没说
                    Text(CrashLog.lastExitText)
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
            } else {
                List {
                ForEach(reports, id: \.path) { r in
                    Section {
                        Text(r.body)
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    } header: {
                        Text(verbatim: reportStamp.string(from: r.date) + " · " + r.signal)
                    }
                }
                }
            }
        }
        .navigationTitle("崩溃日志")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showShare = true } label: { Label("分享", systemImage: "square.and.arrow.up") }
                        .disabled(reports.isEmpty)
                    Button(role: .destructive) {
                        CrashLog.clearCrashReports()
                        reports = CrashLog.crashReports()
                    } label: { Label("清空", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("更多操作")
            }
        }
        .sheet(isPresented: $showShare) { ShareSheet(items: [CrashLog.crashReportText()]) }
        .onAppear { reports = CrashLog.crashReports() }
    }
}

/// 崩溃处理器专用：无锁、不捕获上下文（C 函数指针限制）。
/// 崩溃路径绝对不能抢 NSLock —— 主线程若正持锁写日志，这里会死锁，
/// 最需要的那条崩溃栈反而丢失。
@inline(never)
private func writeFatalSync(name: String, reason: String, stack: String) {
    // 崩溃处理器里任何一次 trap 都会让这条栈彻底丢失：这里也不裸下标
    let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    let dir = base.appendingPathComponent(CrashLog.fatalDirName, isDirectory: true)
    let text = CrashLog.fatalHeader + name + ": " + reason + "\n" + stack + "\n"
    let f = dir.appendingPathComponent(CrashLog.fatalFilePrefix
        + String(Int(Date().timeIntervalSince1970)) + ".log")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? text.data(using: .utf8)?.write(to: f)
}
