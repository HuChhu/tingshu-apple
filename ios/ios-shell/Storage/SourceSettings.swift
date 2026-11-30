import Foundation

/// 书源设置（2026-11-29 多书源）。
///
/// 两个概念，别混：
///   · 启用（enabled）：可以**同时启用多个**源，用于搜索 —— 搜索时所有启用的源并发查，结果标注来源。
///   · 主页源（home）：**恰好一个**，用于「发现」推荐流和「分类」页。
///     各源的分类体系互不兼容（喜马拉雅的分类码和模板站的分类不是一回事），
///     合成一个「大分类」只能靠关键词硬搜，浏览体验差；所以浏览按源走，主页只显示一个源。
///
/// 存储 key 与旧版一致（enabledSources），语义不变：
///   空串 = 用户没设置过 = 默认启用集；__none__ 哨兵 = 明确全关（P1-8）。
/// 旧数据里的 ximalaya-open 读出来时归一成 ximalaya（2026-11-27 两个喜马源合并成了一个）。
enum SourceSettings {
    static let enabledKey = "enabledSources"
    static let homeKey = "homeSourceId"
    static let noneSentinel = "__none__"
    static let defaultHome = "ximalaya"

    /// 默认启用：5 个原生快源（搜索时并发，几秒内都有交代）。
    /// 模板站多数要 5–45 秒才回，不默认启用；要用的去「源管理」自己勾。
    static let defaultEnabled: Set<String> = ["ximalaya", "kuwo", "bilibili", "qingting", "netease"]

    /// 设置变了发这个通知（启用集合或主页源），各页收到后重载
    static let changed = Notification.Name("sourceSettingsChanged")

    /// 喜马拉雅免登录/登录版在源列表里已合并成一个：旧 id 一律归一到 ximalaya
    static func normalize(_ id: String) -> String { id == "ximalaya-open" ? "ximalaya" : id }

    /// 当前启用的源（已归一）。空集合 = 用户明确全关。
    static var enabled: Set<String> {
        let raw = UserDefaults.standard.string(forKey: enabledKey) ?? ""
        if raw == noneSentinel { return [] }
        if raw.isEmpty { return defaultEnabled }
        return Set(raw.split(separator: ",").map { normalize(String($0)) })
    }

    static func isEnabled(_ id: String) -> Bool { enabled.contains(normalize(id)) }

    /// 整体写回。空集合必须落成哨兵，不能落成空串（空串会被读成「默认启用集」）。
    static func setEnabled(_ set: Set<String>) {
        let cur = Set(set.map(normalize).filter { !$0.isEmpty })
        UserDefaults.standard.set(cur.isEmpty ? noneSentinel : cur.sorted().joined(separator: ","),
                                  forKey: enabledKey)
        if !cur.contains(homeSourceId), let first = enabledOrdered.first {
            UserDefaults.standard.set(first.id, forKey: homeKey)
        }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func setEnabled(_ id: String, _ on: Bool) {
        var cur = enabled
        if on { cur.insert(normalize(id)) } else { cur.remove(normalize(id)) }
        setEnabled(cur)
    }

    /// 启用源按「源清单」的顺序排（喜马拉雅 → 酷我 → B站 → 蜻蜓 → 网易云 → 模板站）
    static var enabledOrdered: [SharedBridge.SourceItem] {
        let on = enabled
        return SharedBridge.allSources().filter { on.contains($0.id) }
    }

    /// 主页源：发现页推荐流和分类页都用它。
    /// 存的值不在启用集合里（被关了）就回落到第一个启用的源；一个都没启用时返回默认值。
    static var homeSourceId: String {
        let stored = normalize(UserDefaults.standard.string(forKey: homeKey) ?? "")
        if enabled.contains(stored) { return stored }
        return enabledOrdered.first?.id ?? defaultHome
    }

    static func setHome(_ id: String) {
        UserDefaults.standard.set(normalize(id), forKey: homeKey)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// 给人看的源名。历史记录里可能是旧 id，查不到就原样返回。
    static func displayName(_ id: String) -> String {
        let norm = normalize(id)
        if let hit = SharedBridge.allSources().first(where: { $0.id == norm }) { return hit.name }
        if norm.hasPrefix("ximalaya") { return "喜马拉雅" }
        return id
    }
}
