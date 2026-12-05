import Foundation

extension Notification.Name {
    /// 推荐偏好变化：RecommendPrefs.save 保存后发出，首页收到后重拉推荐
    static let recommendPrefsChanged = Notification.Name("recommendPrefsChanged")
}

/// 推荐偏好（2026-12-05 重做：大类 → 细分从属）。
///
/// 旧版的毛病：大类 12 个、细分 12 个是两张互不相干的平铺清单，
/// 选了「玄幻」还会看到「都市装逼打脸」，语义完全对不上。
/// 现在细分**挂在所属大类下面**：换大类时细分整组换掉，不属于新大类的已选细分自动清掉。
///
/// 存储仍是 UserDefaults 里的字符串数组（key 不变）：老用户已选的标签能读出来，
/// 只是读的时候按新目录做一次归一化（大类单选 + 细分必须属于该大类）。
enum RecommendPrefs {
    /// 偏好变化通知：首页收到后重读标签并重新拉推荐
    static let changed = Notification.Name.recommendPrefsChanged
    private static let key = "recommendPrefs.v1"

    /// 大类 → 细分。细分**必须**语义上属于该大类；全表内 tag 不重复（否则「父类」会歧义）。
    static let catalog: [(major: String, subs: [String])] = [
        ("玄幻", ["修真", "修仙", "剑道", "丹药", "宗门", "异世", "洪荒", "神魔"]),
        ("都市", ["职场", "商战", "婚姻", "逆袭", "神豪", "高武"]),
        ("悬疑", ["推理", "刑侦", "盗墓", "灵异", "规则怪谈", "无限流"]),
        ("历史", ["架空", "朝堂", "权谋", "战争", "传记"]),
        ("科幻", ["星际", "末世", "赛博", "时间旅行", "机甲"]),
        ("言情", ["甜宠", "古言", "虐恋", "豪门", "暗恋", "婚后"]),
        ("穿越", ["重生", "穿书", "快穿", "古代穿越", "异世穿越"]),
        ("网游", ["电竞", "虚拟现实", "游戏竞技", "公会战"]),
        ("相声评书", ["单口", "对口", "评书", "传统段子", "名家专场"]),
        ("广播剧", ["古风剧", "现代剧", "悬疑剧", "恋爱剧", "多人剧"]),
        ("儿童", ["睡前故事", "童话", "国学启蒙", "科普", "儿歌", "亲子"]),
        ("鬼故事", ["民间怪谈", "恐怖故事", "都市传说", "短篇鬼话", "灵异实录"]),
    ]

    /// 全部大类（按目录顺序）
    static var majors: [String] { catalog.map { $0.major } }

    /// 全部细分（按目录顺序，跨大类）
    static var allSubTags: [String] { catalog.flatMap { $0.subs } }

    /// 某个大类下的细分；未知大类返回空
    static func subs(for major: String) -> [String] {
        catalog.first { $0.major == major }?.subs ?? []
    }

    /// 某个细分所属的大类（反向查找；不是细分返回 nil）
    static func major(containing sub: String) -> String? {
        catalog.first { $0.subs.contains(sub) }?.major
    }

    // MARK: - 选择

    /// 已选标签（大类 + 细分）。读取时归一化，写入前也归一化，磁盘里不会留脏数据。
    static var selected: Set<String> {
        get {
            let raw = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
            return normalized(raw)
        }
        set {
            UserDefaults.standard.set(ordered(normalized(newValue)), forKey: key)
        }
    }

    /// 当前选中的大类（单选；多个时按目录顺序取第一个）
    static var selectedMajor: String? {
        let on = selected
        return majors.first { on.contains($0) }
    }

    /// 当前大类下已选的细分（按目录顺序）
    static var selectedSubs: [String] {
        guard let major = selectedMajor else { return [] }
        let on = selected
        return subs(for: major).filter { on.contains($0) }
    }

    /// 按「大类 → 细分」的目录顺序整理选中项：Set 无序，直接拼文案会每次顺序不同
    static func ordered(_ tags: Set<String>) -> [String] {
        majors.filter { tags.contains($0) } + allSubTags.filter { tags.contains($0) }
    }

    /// 当前偏好（按目录顺序）
    static var orderedSelected: [String] { ordered(selected) }

    /// 首页顶部提示文案：空集显示「全部热门」，否则「推荐偏好：玄幻 · 修真」
    static var displayText: String {
        let picked = orderedSelected
        return picked.isEmpty ? "全部热门" : "推荐偏好：" + picked.joined(separator: " · ")
    }

    /// 归一化：大类单选 → 细分必须属于该大类；目录外的标签一律丢掉
    private static func normalized(_ raw: Set<String>) -> Set<String> {
        let majorPool = Set(majors)
        let subPool = Set(allSubTags)
        var out = raw.intersection(majorPool).union(raw.intersection(subPool))

        let pickedMajors = majors.filter { out.contains($0) }
        if pickedMajors.count > 1 {
            for extra in pickedMajors.dropFirst() { out.remove(extra) }
        }
        guard let major = pickedMajors.first else {
            // 没选大类：细分没有归属，直接清空（旧数据里只勾了细分的会被清掉）
            return out.subtracting(subPool)
        }
        let allowed = Set(subs(for: major))
        return out.filter { !subPool.contains($0) || allowed.contains($0) }
    }

    /// 通知首页重拉（配合 selected 的 setter 用）
    static func save() {
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// 保存一组标签并通知首页重拉。
    static func save(_ set: Set<String>) {
        selected = set
        save()
    }
}
