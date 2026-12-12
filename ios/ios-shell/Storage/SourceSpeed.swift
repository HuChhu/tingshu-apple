import Foundation

/// 每个书源上一次搜索的耗时估计（毫秒），用来决定模板站的起跑先后：快的先发，用户更早看到第一批结果。
/// 模板站搜索 10–60 秒、每路 9 秒硬超时，所以这里记录的值都在 0–9 秒出头，只做相对快慢的参考。
/// 写入来自后台 Task、读取在主线程（search()），用 NSLock 保护；持久化到 UserDefaults 的 "sourceSpeed.v1"。
enum SourceSpeed {

    private static let key = "sourceSpeed.v1"
    private static let lock = NSLock()
    /// 第一次用到时从 UserDefaults 读一次，之后只走内存；写入时同步落盘
    private static var table: [String: Double]?

    /// 记一次耗时：指数移动平均，old == nil 取 sample，否则 (old + sample) / 2
    static func record(sourceId: String, ms: Int) {
        lock.lock()
        defer { lock.unlock() }
        var t = loadLocked()
        let sample = Double(ms)
        if let old = t[sourceId] {
            t[sourceId] = (old + sample) / 2
        } else {
            t[sourceId] = sample
        }
        table = t
        persistLocked(t)
    }

    /// 上次耗时的估计；从没记过返回 nil（调用方排在有记录的后面）
    static func estimateMs(sourceId: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        guard let v = loadLocked()[sourceId] else { return nil }
        // 用 Int(exactly:) 而不是 Int(v)：磁盘上若有脏数据（NaN / inf）不会崩
        return Int(exactly: v.rounded())
    }

    private static func loadLocked() -> [String: Double] {
        if let t = table {
            return t
        }
        var t: [String: Double] = [:]
        if let data = UserDefaults.standard.data(forKey: key) {
            if let decoded = try? JSONDecoder().decode([String: Double].self, from: data) {
                t = decoded
            }
        }
        table = t
        return t
    }

    private static func persistLocked(_ t: [String: Double]) {
        guard let data = try? JSONEncoder().encode(t) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    // MARK: - 源健康度（P1：成功率/失败率/连续失败/熔断）

    struct Health: Codable {
        var attempts: Int = 0
        var successes: Int = 0
        var failures: Int = 0
        var consecutiveFailures: Int = 0
        var lastMs: Int = 0
        /// epoch ms；到点之前该源进入冷却，不参与自动起跑
        var cooldownUntil: Int64 = 0
    }

    private static let healthKey = "sourceHealth.v1"
    private static var healthTable: [String: Health]?

    private static func loadHealthLocked() -> [String: Health] {
        if let t = healthTable { return t }
        var t: [String: Health] = [:]
        if let data = UserDefaults.standard.data(forKey: healthKey),
           let decoded = try? JSONDecoder().decode([String: Health].self, from: data) {
            t = decoded
        }
        healthTable = t
        return t
    }

    private static func persistHealthLocked(_ t: [String: Health]) {
        guard let data = try? JSONEncoder().encode(t) else { return }
        UserDefaults.standard.set(data, forKey: healthKey)
    }

    /// 记录一次搜索健康结果。ok=false 时累计连续失败，并按指数退避写入 30s~5min 冷却。
    static func recordHealth(sourceId: String, ms: Int, ok: Bool) {
        lock.lock()
        defer { lock.unlock() }
        var t = loadHealthLocked()
        var h = t[sourceId] ?? Health()
        h.attempts += 1
        h.lastMs = ms
        if ok {
            h.successes += 1
            h.consecutiveFailures = 0
            h.cooldownUntil = 0
        } else {
            h.failures += 1
            h.consecutiveFailures += 1
            let backoffMs = min(300_000, 30_000 * (1 << min(4, h.consecutiveFailures - 1)))
            h.cooldownUntil = Int64(Date().timeIntervalSince1970 * 1000) + Int64(backoffMs)
        }
        t[sourceId] = h
        healthTable = t
        persistHealthLocked(t)
    }

    static func health(sourceId: String) -> Health? {
        lock.lock()
        defer { lock.unlock() }
        return loadHealthLocked()[sourceId]
    }

    /// 0..1；没有样本返回 0.5（中性），避免新源被当成坏源
    static func successRate(sourceId: String) -> Double {
        guard let h = health(sourceId: sourceId), h.attempts > 0 else { return 0.5 }
        return Double(h.successes) / Double(h.attempts)
    }

    static func isCoolingDown(sourceId: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        guard let h = health(sourceId: sourceId) else { return false }
        return h.cooldownUntil > nowMs
    }

    /// 给 UI 的健康徽标：健康 / 观察 / 冷却
    static func healthLabel(sourceId: String) -> String? {
        guard let h = health(sourceId: sourceId), h.attempts > 0 else { return nil }
        if h.cooldownUntil > Int64(Date().timeIntervalSince1970 * 1000) { return "冷却中" }
        if h.consecutiveFailures >= 2 { return "连续失败" }
        if h.attempts >= 2, Double(h.successes) / Double(h.attempts) < 0.5 { return "不稳定" }
        return "健康"
    }

    /// 供模板站排序：冷却中的源排最后；其余按成功率降序、上次耗时升序。
    static func sortKey(sourceId: String) -> (cooling: Bool, success: Double, lastMs: Int) {
        let h = health(sourceId: sourceId)
        return (
            h.map { $0.cooldownUntil > Int64(Date().timeIntervalSince1970 * 1000) } ?? false,
            h.map { Double($0.successes) / Double(max(1, $0.attempts)) } ?? 0.5,
            h?.lastMs ?? Int.max
        )
    }
}
