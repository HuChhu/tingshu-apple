import Foundation

extension Notification.Name {
    /// 推荐偏好变化：RecommendPrefs.save 保存后发出，首页收到后重拉推荐
    static let recommendPrefsChanged = Notification.Name("recommendPrefsChanged")
}

/// 推荐偏好（2026-11-30 新增）。
///
/// 首页的「最火的」按用户勾的题材去搜；这里只负责存标签集合，不碰网络。
/// 空集合 = 不限定题材 = 首页保持官方推荐流（默认值，老用户升级后行为不变）。
/// key 带版本号：以后改分类体系时直接换 key，旧数据不会串味。
enum RecommendPrefs {
    /// 偏好变化通知：首页收到后重读标签并重新拉推荐
    static let changed = Notification.Name.recommendPrefsChanged
    private static let key = "recommendPrefs.v1"

    /// 一个分组（大类 / 细分）。用 struct 而不是元组：SwiftUI 的 ForEach 不认元组元素 keyPath
    struct Group: Identifiable {
        let id: String
        let title: String
        let tags: [String]
    }

    /// 分类目录：先给常用大类，再给更细的题材。顺序同时决定设置页展示顺序和种子轮换顺序。
    static let catalog: [Group] = [
        Group(id: "major", title: "大类",
              tags: ["玄幻", "都市", "悬疑", "历史", "科幻", "言情", "穿越", "网游",
                     "相声评书", "广播剧", "儿童", "鬼故事"]),
        Group(id: "sub", title: "细分",
              tags: ["高武", "都市反派", "都市装逼打脸", "系统流", "重生", "赘婿", "神医",
                     "盗墓", "无限流", "末世", "甜宠", "古言"]),
    ]

    /// 分组目录（设置页按这个顺序画）
    static var groups: [Group] { catalog }

    /// 目录里的全部标签（按展示顺序）
    static var allTags: [String] { catalog.flatMap { $0.tags } }

    /// 已选标签；空 = 全部热门。目录外的脏数据直接忽略（换过目录版本也不会崩）
    static var selected: Set<String> {
        get {
            let raw = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
            return raw.intersection(Set(allTags))
        }
        set {
            let clean = newValue.intersection(Set(allTags))
            UserDefaults.standard.set(ordered(clean), forKey: key)
        }
    }

    /// 按目录顺序整理选中项：Set 无序，直接拼文案会每次顺序不同
    static func ordered(_ tags: Set<String>) -> [String] {
        allTags.filter { tags.contains($0) }
    }

    /// 当前偏好（按目录顺序）
    static var orderedSelected: [String] { ordered(selected) }

    /// 首页顶部提示文案：空集显示「全部热门」，否则「推荐偏好：玄幻 · 都市反派」
    static var displayText: String {
        let picked = orderedSelected
        return picked.isEmpty ? "全部热门" : "推荐偏好：" + picked.joined(separator: " · ")
    }

    /// 通知首页重拉（配合 selected 的 setter 用）
    static func save() {
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// 保存一组标签并通知首页重拉。写入前只保留目录内的标签，避免脏数据进磁盘。
    static func save(_ set: Set<String>) {
        selected = set
        save()
    }
}
