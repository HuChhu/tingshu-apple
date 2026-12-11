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

    /// 【1.5.50 源收窄】一期只放这三个源。
    ///
    /// 模板站 / 蜻蜓 / 网易云的真机失败率太高（模板站 10–60 秒、酷我/蜻蜓经常只回版权提示音），
    /// 先只保留喜马拉雅、酷我听书、哔哩哔哩；**代码一行不删**，只是从 UI 和搜索里隐藏。
    /// 以后放开：改这一个数组即可（模板站、蜻蜓、网易云的实现仍在 registry 里）。
    static let phaseOne: [String] = ["ximalaya", "kuwo", "bilibili"]
    static let phaseOneSet: Set<String> = Set(phaseOne)

    /// 这个源是不是一期可见（ximalaya-open 归一后等于 ximalaya，内部兜底仍然可用）
    static func isPhaseOne(_ id: String) -> Bool {
        phaseOneSet.contains(normalize(id))
    }

    /// 默认启用：一期的三个源（搜索时并发，几秒内都有交代）。
    /// 模板站多数要 5–45 秒才回，且一期不放出，默认集里也不该出现。
    static let defaultEnabled: Set<String> = Set(phaseOne)

    /// 设置变了发这个通知（启用集合或主页源），各页收到后重载
    static let changed = Notification.Name("sourceSettingsChanged")

    /// 发 `.changed`：调用方可能在 `BackupManager.autoQueue` 等后台线程（恢复自动备份的
    /// `mergeSettings`），而监听方会直接写 `@State` —— 非主线程一律切回主线程再发。
    private static func postChanged() {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: changed, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: changed, object: nil)
            }
        }
    }

    /// 喜马拉雅免登录/登录版在源列表里已合并成一个：旧 id 一律归一到 ximalaya
    static func normalize(_ id: String) -> String { id == "ximalaya-open" ? "ximalaya" : id }

    /// 当前启用的源（已归一 + 一期白名单过滤）。空集合 = 用户明确全关。
    ///
    /// 【源收窄】老用户的 enabledSources 里可能存着模板站/蜻蜓/网易云：
    /// 这里只**读取时过滤**，绝不写回他们的原始设置 —— 以后放开白名单，
    /// 他们之前勾的源会自动回来，不用重新勾一遍。
    /// 用户真正存着的集合（不做白名单过滤）。写回必须以它为基底，
    /// 否则在书源管理点一下开关就会把隐藏源永久删掉（review G R1）。
    private static var storedEnabled: Set<String> {
        let raw = UserDefaults.standard.string(forKey: enabledKey) ?? ""
        if raw == noneSentinel { return [] }
        if raw.isEmpty { return defaultEnabled }
        return Set(raw.split(separator: ",").map { normalize(String($0)) })
    }

    static var enabled: Set<String> {
        // [回归C R1] 用户点"清空/全关"时 setEnabled 落的是 noneSentinel。
        // storedEnabled 会把它翻成 []，而这里以前把"空集合"当成"没设置过"回落到默认三源 ——
        // 于是关掉的源立刻弹回、重启照旧并发打三个站，设置项形同虚设。
        // 判据必须看**存储原值**，不能看过滤后的空集。
        let raw = UserDefaults.standard.string(forKey: enabledKey) ?? ""
        if raw == noneSentinel { return [] }
        let scoped = storedEnabled.filter { phaseOneSet.contains($0) }
        // 存过内容但全被白名单过滤掉（例如只勾了模板站）—— 这也算"用户明确选的"，不再回落默认。
        if raw.isEmpty { return defaultEnabled }
        return scoped
    }

    static func isEnabled(_ id: String) -> Bool { enabled.contains(normalize(id)) }

    /// 整体写回。空集合必须落成哨兵，不能落成空串（空串会被读成「默认启用集」）。
    static func setEnabled(_ set: Set<String>) {
        // 可见三源 + 原有隐藏源（不写回不等于可以删）
        let visible = Set(set.map(normalize).filter { !$0.isEmpty && phaseOneSet.contains($0) })
        let hidden = storedEnabled.filter { !phaseOneSet.contains($0) }
        let cur = visible.union(hidden)
        UserDefaults.standard.set(cur.isEmpty ? noneSentinel : cur.sorted().joined(separator: ","),
                                  forKey: enabledKey)
        if !cur.contains(homeSourceId), let first = enabledOrdered.first {
            UserDefaults.standard.set(first.id, forKey: homeKey)
        }
        postChanged()
    }

    static func setEnabled(_ id: String, _ on: Bool) {
        var cur = storedEnabled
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
        // 【2026-12-01】冷启动主线程不能碰 registry：缓存没热时先给默认源，
        // 预热完成后首页下一次 reload 会按真实源表重算（ui-home 阻断项）。
        if let ready = SharedBridge.sourcesIfReady {
            return ready.first(where: { enabled.contains($0.id) })?.id ?? defaultHome
        }
        return defaultHome
    }

    static func setHome(_ id: String) {
        UserDefaults.standard.set(normalize(id), forKey: homeKey)
        postChanged()
    }

    /// 给人看的源名。历史记录里可能是旧 id，查不到就原样返回。
    static func displayName(_ id: String) -> String {
        let norm = normalize(id)
        if let hit = SharedBridge.sourcesIfReady?.first(where: { $0.id == norm }) { return hit.name }
        // 源表没热时也给中文名，别把 "kuwo" 这种 id 直接甩给用户
        let fallback: [String: String] = ["ximalaya": "喜马拉雅", "ximalaya-open": "喜马拉雅免登录",
                                          "kuwo": "酷我听书", "bilibili": "哔哩哔哩",
                                          "qingting": "蜻蜓FM", "netease": "网易云音乐"]
        if let name = fallback[norm] { return name }
        if norm.hasPrefix("ximalaya") { return "喜马拉雅" }
        return id
    }

    // MARK: - 音质偏好（2026-12-01 1.5.47）

    /// 音质按**源**记：编码能力是源属性，喜马的 320k 搬到酷我上没有意义。
    ///
    /// 存的值就是引擎原样返回的档位标签（64k / 320k / flac / 标准），
    /// 键不存在 = auto = 引擎自己挑最高可用档（默认，也是所有老用户的行为）。
    static let qualityKeyPrefix = "audioQuality."
    static let qualityAuto = "auto"

    /// 某个源的音质偏好变了（选档后发一次）。
    /// 播放器想「立刻按新档重取地址」可以听它；不听也不会错 —— 下一次取地址会读到新值。
    static let qualityChanged = Notification.Name("audioQualityChanged")

    /// 引擎给的档位串 → 真实可用的档位。
    ///
    /// 兼容两种写法（都是引擎给的，壳侧绝不自己编档位）：
    ///   · 新：`qualityOptions` —— `label|url` 换行分隔；
    ///   · 旧：`bitrateOptions` —— `64k|url,32k|url` 逗号分隔。
    /// 没有 `|`、label/url 为空、url 不是 http(s) 的条目一律丢掉：
    /// 宁可这一集不出音质入口，也不给用户一个点了没反应的假档位。
    static func qualityOptions(from raw: String) -> [AudioQualityOption] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        var pieces: [String] = []
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == ";" }) {
            let lineText = String(line)
            if lineText.contains(",") {
                pieces.append(contentsOf: lineText.split(separator: ",").map(String.init))
            } else {
                pieces.append(lineText)
            }
        }
        var out: [AudioQualityOption] = []
        var seen: Set<String> = []
        for piece in pieces {
            let item = piece.trimmingCharacters(in: .whitespaces)
            guard let bar = item.firstIndex(of: "|") else { continue }
            let label = String(item[item.startIndex..<bar]).trimmingCharacters(in: .whitespaces)
            let url = String(item[item.index(after: bar)...]).trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty, !url.isEmpty else { continue }
            let lower = url.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { continue }
            let key = label.lowercased()
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            out.append(AudioQualityOption(label: label, url: url))
        }
        return out
    }

    /// 这个源记住的档位；没设过（或存的空串）= auto。
    static func quality(for sourceId: String) -> String {
        let key = qualityKeyPrefix + normalize(sourceId)
        let raw = (UserDefaults.standard.string(forKey: key) ?? "")
            .trimmingCharacters(in: .whitespaces)
        return raw.isEmpty ? qualityAuto : raw
    }

    /// 记住某个源的档位。传 auto（或空）就是清除，回到「引擎挑最高可用档」。
    static func setQuality(_ label: String, for sourceId: String) {
        let key = qualityKeyPrefix + normalize(sourceId)
        let clean = label.trimmingCharacters(in: .whitespaces)
        if clean.isEmpty || clean.caseInsensitiveCompare(qualityAuto) == .orderedSame {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(clean, forKey: key)
        }
        NotificationCenter.default.post(name: qualityChanged, object: nil)
    }

    /// 播放取地址时要传给 `SharedBridge.audio(sourceId:trackUrl:quality:)` 的实参：
    /// auto → 空串（约定空串 = 引擎挑最高可用档），其余原样传标签。
    /// Player 的两个取地址入口（播放 / 预取）都必须走这里，别各自拼字符串。
    static func qualityArgument(for sourceId: String) -> String {
        let q = quality(for: sourceId)
        return q == qualityAuto ? "" : q
    }

    /// 面板上给人看的档位名
    static func displayQuality(_ label: String) -> String {
        label == qualityAuto ? "自动（最高可用）" : label
    }
}

/// 一档真实音质。字段全部来自引擎/源站，没有壳侧编出来的选项。
struct AudioQualityOption: Identifiable, Equatable {
    /// 引擎原始标签（64k / 320k / flac / 标准），原样展示，不改写
    let label: String
    /// 这一档的真实直链。只用来证明「这一档确实可播」；
    /// 播放时播放器按标签重新取地址，不缓存这里的 url（地址有时效）。
    let url: String

    var id: String { label }

    /// 标签里带的码率（64k → 64）；读不出来就是 nil，不猜。
    var bitrateKbps: Int? {
        let digits = label.prefix { $0.isNumber }
        guard !digits.isEmpty, let value = Int(digits) else { return nil }
        let rest = label.dropFirst(digits.count).lowercased()
        guard rest.hasPrefix("k") else { return nil }
        return value
    }

    /// 面板副标题：只做单位换算，不添油加醋
    var detailText: String {
        if let kbps = bitrateKbps { return "\(kbps) kbps" }
        return label.lowercased().contains("flac") ? "FLAC 无损" : ""
    }
}
