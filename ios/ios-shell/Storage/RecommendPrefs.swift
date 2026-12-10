import Foundation

extension Notification.Name {
    /// 推荐偏好变化：RecommendPrefs.save 保存后发出，首页收到后重拉推荐
    static let recommendPrefsChanged = Notification.Name("recommendPrefsChanged")
}

/// 推荐偏好（2026-12-05 大类→细分从属；2026-12-06 扩充到 20 个大类、按「题材 / 内容类型」分组）。
///
/// 数据依据（可复核）：
///   · ios/ios-shell/Resources/Catalog.json 是喜马官方 18 个一级分类的离线快照；
///   · docs/research/ximalaya-discover-endpoints.md §1 结论：官方**只有一层**（parentId 全 0），
///     所谓「二级」是 metadata/info 的标签树，但 metadataValues 过滤实测不可用（返回空）。
///   所以二级细分只能是人工整理、并且必须语义从属于大类；首页取内容走现有搜索接口（同搜索页链路）。
///
/// 分组规则：
///   · 题材（12 个，原有）：玄幻 / 都市 / 悬疑 / 历史 / 科幻 / 言情 / 穿越 / 网游 / 相声评书 / 广播剧 / 儿童 / 鬼故事
///   · 内容类型（8 个，取自官方分类里用户会关心的）：人文国学 / 个人成长 / 商业财经 / 生活 / 健康 / 外语 / 音乐 / 娱乐
///   一共 20 个，落在 18–24 的目标区间。
///
/// 存储仍是 UserDefaults 里的字符串数组（key 不变）：老用户已选的标签能读出来，
/// 读取时按新目录归一化（大类单选 + 细分必须属于该大类 + 目录外丢弃）。
enum RecommendPrefs {
    /// 偏好变化通知：首页收到后重读标签并重新拉推荐
    static let changed = Notification.Name.recommendPrefsChanged
    private static let key = "recommendPrefs.v1"

    /// 大类分组：题材 / 内容类型
    enum PrefGroup: String, CaseIterable {
        case genre = "题材"
        case format = "内容类型"
    }

    /// 大类 → 细分。细分**必须**语义上属于该大类；全表 tag 不重复（否则「父类」会歧义）。
    static let catalog: [(group: PrefGroup, major: String, subs: [String])] = [
        // ── 题材 ──
        (.genre, "玄幻", ["修真", "修仙", "剑道", "丹药", "宗门", "异世", "洪荒", "神魔"]),
        (.genre, "都市", ["职场", "商战", "婚姻", "逆袭", "神豪", "高武"]),
        (.genre, "悬疑", ["推理", "刑侦", "盗墓", "灵异", "规则怪谈", "无限流"]),
        (.genre, "历史", ["架空", "朝堂", "权谋", "战争", "传记"]),
        (.genre, "科幻", ["星际", "末世", "赛博", "时间旅行", "机甲"]),
        (.genre, "言情", ["甜宠", "古言", "虐恋", "豪门", "暗恋", "婚后"]),
        (.genre, "穿越", ["重生", "穿书", "快穿", "古代穿越", "异世穿越"]),
        (.genre, "网游", ["电竞", "虚拟现实", "游戏竞技", "公会战"]),
        (.genre, "相声评书", ["单口", "对口", "评书", "传统段子", "名家专场"]),
        (.genre, "广播剧", ["古风剧", "现代剧", "悬疑剧", "恋爱剧", "多人剧"]),
        (.genre, "儿童", ["睡前故事", "童话", "国学启蒙", "科普", "儿歌", "亲子"]),
        (.genre, "鬼故事", ["民间怪谈", "恐怖故事", "都市传说", "短篇鬼话", "灵异实录"]),
        // ── 内容类型（官方分类里用户会关心的 8 个）──
        (.format, "人文国学", ["国学经典", "历史文化", "哲学思想", "诗词歌赋", "世界名著", "人物评传"]),
        (.format, "个人成长", ["时间管理", "情绪管理", "沟通表达", "职场进阶", "习惯养成", "认知升级"]),
        (.format, "商业财经", ["商业思维", "投资理财", "经济解读", "创业故事", "管理实务", "财经热点"]),
        (.format, "生活", ["美食烹饪", "家居收纳", "旅行见闻", "萌宠", "手工", "穿搭"]),
        (.format, "健康", ["睡眠", "减脂健身", "中医养生", "心理健康", "饮食营养", "两性健康"]),
        (.format, "外语", ["英语听力", "英语口语", "日语", "韩语", "词汇语法", "少儿英语"]),
        (.format, "音乐", ["轻音乐", "古典", "民谣", "爵士", "纯音乐助眠", "戏曲"]),
        (.format, "娱乐", ["脱口秀", "综艺", "明星访谈", "搞笑段子", "影视解说", "游戏解说"]),
    ]

    /// 一个展示分组（设置页按这个顺序画）
    struct MajorGroup: Identifiable {
        let id: String
        let title: String
        let majors: [String]
    }

    /// 按题材 → 内容类型分组的大类列表
    static var majorGroups: [MajorGroup] {
        PrefGroup.allCases.map { group in
            MajorGroup(id: group.rawValue,
                       title: group.rawValue,
                       majors: catalog.filter { $0.group == group }.map { $0.major })
        }
    }

    /// 全部大类（按目录顺序，题材在前）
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
