import SwiftUI

/// 分类页用不到官方分类的源（酷我/B站/蜻蜓/网易云）：用这组类型词当「分类」，按词搜索分页。
/// 发现页主页源不是喜马拉雅时的兜底也用这一组。
enum KeywordPresets {
    static let genres: [String] = [
        "玄幻", "都市", "悬疑", "历史", "科幻", "言情", "穿越", "网游",
        "相声评书", "广播剧", "儿童", "鬼故事",
    ]
}

/// T2：分类书单的两种**互斥**取数模式（接口决定的，混不了）。
/// · filter = v2 + metadatas：同一 categoryId 上叠加多组筛选（组间 AND）；排序只有「综合 / 播放最多」
/// · sort   = search：多种排序；筛选只有「完结 / 付费」（search 的 tags 实测对 facet 值一律 0 条，不摆题材）
enum CategoryBrowseMode: String, CaseIterable, Identifiable {
    case filter, sort

    var id: String { rawValue }

    var label: String {
        switch self {
        case .filter: return "筛选"
        case .sort: return "排序"
        }
    }
}

/// 筛选模式的排序 = v2 的 calcDimension（只有两个值）
enum CategoryFilterSort: Int, CaseIterable, Identifiable {
    case hot = 1
    case mostPlayed = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        // v2 的 calcDimension=hot 是**热门序**（首条 77855794 第九特区），
        // 和排序模式 sortType=4 的「综合推荐」不是一回事，所以这里叫「热门」不叫「综合」。
        case .hot: return "热门"
        case .mostPlayed: return "播放最多"
        }
    }
}

/// 排序模式 = search 的 sortType，值就是接口值，直接写死（6 种，实测两两互异）。
/// 注意：「热门(0)」是官方默认热门序，「综合(4)」是推荐序 —— 首条完全不同，不是同义项。
enum CategorySearchSort: Int, CaseIterable, Identifiable {
    case trending = 0
    case hot = 4
    case mostPlayed = 3
    case newest = 5
    case bestRated = 6
    case recentlyUpdated = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .trending: return "热门"
        case .hot: return "综合"
        case .mostPlayed: return "播放最多"
        case .newest: return "最新发布"
        case .bestRated: return "口碑最高"
        case .recentlyUpdated: return "最近更新"
        }
    }

    var detail: String {
        switch self {
        case .trending: return "按官方默认热门排序"
        case .hot: return "按综合推荐排序"
        case .mostPlayed: return "按真实播放量从高到低"
        case .newest: return "按发布时间倒序"
        case .bestRated: return "按评分从高到低"
        case .recentlyUpdated: return "按最近更新时间"
        }
    }
}

/// 三种浏览方式
enum BrowseMode {
    /// 喜马拉雅：官方分类树 + 分类专辑分页
    case ximalayaCategories
    /// 模板站：站点自己的分类（不分页）
    case templateCategories
    /// 其它原生源：没有分类接口，用类型词搜索分页
    case keywordPresets
}

/// 跨页传话：书架「去别的源找」先把关键词放这里，分类页出现后再取（通知不回放，第一次切过去时收不到）
enum BrowseInbox {
    static var pendingKeyword: String?
}

/// 模板站的一个分类（名字 + 分类页地址 + 在站点配置里的下标）
struct SiteCategory: Identifiable {
    let name: String
    let url: String
    let index: Int
    var id: String { url }
}

/// 去重保序：按 key 只留第一次出现的。模板站分类 URL 可能重复，网格 / ForEach 同 id 会出重复格子
func uniqByKey<T>(_ items: [T], key: (T) -> String) -> [T] {
    var seen = Set<String>()
    return items.filter { seen.insert(key($0)).inserted }
}

/// 分类页的状态机。
///
/// 以前「分类」= 把「有声书」的搜索结果当分类（21 本，还不换），用户根本没法按分类找书。
/// 现在按源走：喜马拉雅接官方分类树 + 分类专辑分页；模板站用它自己的分类；
/// 其它原生源没有分类接口，用类型词当分类。各源分类体系互不兼容，所以不合成一个「大分类」。
@MainActor
final class CategoryModel: ObservableObject {
    @Published private(set) var sourceId = ""
    @Published private(set) var sourceName = ""
    @Published private(set) var tree: [SharedBridge.Category] = []
    @Published private(set) var siteCategories: [SiteCategory] = []
    @Published private(set) var categoryId: Int64 = 0
    /// 当前选中的官方分类名（嵌入模式的标题用；搜索 / 模板站 / 类型词模式下为空）
    @Published private(set) var categoryName = ""
    // MARK: - T2：筛选 / 排序（两种模式互斥，切模式清另一侧）

    /// 当前模式（筛选 = v2 / 排序 = search）
    @Published private(set) var browseMode: CategoryBrowseMode = .filter
    @Published private(set) var filterSort: CategoryFilterSort = .hot
    @Published private(set) var searchSort: CategorySearchSort = .hot
    /// 排序模式的单选筛选：search 的 paidType=1 / finishedType=2（0 = 全部，实测可用）
    @Published private(set) var paidOnly = false
    @Published private(set) var finishedOnly = false
    /// 筛选字典（每个分类一份，进分类时拉一次）
    @Published private(set) var facetGroups: [SharedBridge.FacetGroup] = []
    @Published private(set) var facetsLoading = false
    /// 字典拉取失败（UI 给「筛选条件取不到 · 重试」，不能只转圈）
    @Published private(set) var facetsFailed = false
    /// 组 → 取值：同组单选（同组多值接口会 400），组间 AND
    @Published private(set) var facetPicks: [Int64: Int64] = [:]
    /// 被分页上限截断（页脚要说「更多内容请用搜索」，不能说「就这些了」）
    @Published private(set) var capped = false
    private var facetsCache: [Int64: [SharedBridge.FacetGroup]] = [:]
    @Published private(set) var books: [SharedBridge.BookCard] = []
    // 【Q2 性能】去重索引：以前 isDuplicate 对每张卡线性扫 books，
    // 2000 本时是 20 万次比较（滑动掉帧的真凶之一）。改成两个 Set，O(1) 查。
    private var seenAlbumIds: Set<Int64> = []
    private var seenBookUrls: Set<String> = []

    /// books 每次整体变更后重建索引（O(n) 一次，而不是每张卡 O(n)）
    private func rebuildSeen() {
        var ids = Set<Int64>(minimumCapacity: books.count)
        var urls = Set<String>(minimumCapacity: books.count)
        for b in books {
            if b.albumId > 0 { ids.insert(b.albumId) }
            else if !b.bookUrl.isEmpty { urls.insert(b.bookUrl) }
        }
        seenAlbumIds = ids
        seenBookUrls = urls
    }

    private func isDuplicateFast(_ card: SharedBridge.BookCard) -> Bool {
        if card.albumId > 0 { return seenAlbumIds.contains(card.albumId) }
        if !card.bookUrl.isEmpty { return seenBookUrls.contains(card.bookUrl) }
        return false
    }
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    @Published private(set) var reachedEnd = false
    /// 续页失败（页脚给「重试」）。和 reachedEnd 分开：失败不是「就这些了」
    @Published private(set) var moreFailed = false
    @Published var hint = ""
    /// 非空 = 正在看搜索结果（这时不显示分类网格 / 排序条，书单换成搜索结果）
    @Published private(set) var keyword = ""
    @Published private(set) var treeFailed = false
    @Published private(set) var mode: BrowseMode = .keywordPresets
    /// 当前选中的模板站分类下标；-1 = 停在分类网格上，没进任何分类
    @Published private(set) var templateIndex = -1

    /// 停在分类网格上（没进任何分类的书单）。进了书单后 keyword 非空 = 在看搜索结果
    var onGrid: Bool {
        switch mode {
        case .ximalayaCategories:
            return categoryId == 0
        case .templateCategories:
            return templateIndex < 0
        case .keywordPresets:
            return true
        }
    }

    // MARK: - T2：筛选 / 排序的控制方法

    var hasActiveFilter: Bool { !facetPicks.isEmpty || paidOnly || finishedOnly }

    /// 当前筛选组合的稳定签名（View 的 .id() 用：换筛选就重建滚动视图、回到顶部）
    var facetSignature: String {
        facetPicks.sorted { $0.key < $1.key }
            .map { "\($0.key):\($0.value)" }
            .joined(separator: ",")
    }

    /// 子行的 metadatas 组 id：男频(11486)/女频(11487) 两行都写 **11510:<题材id>**（官方口径），
    /// 其余行（情节/恋爱/角色/风格/背景，11505–11509 / 11511–11515）用行自己的 key。
    /// 注意：男频/女频共享 11510 —— 服务端同组只认一个值，所以选中一行会自动清掉另一行。
    static func metadatasGroup(forSubGroup key: Int64) -> Int64 {
        (key == 11486 || key == 11487) ? 11510 : key
    }

    /// 当前生效的筛选文字（书单副标题用）
    var activeFilterLabels: [String] {
        var out: [String] = []
        for group in facetGroups {
            if let value = facetPicks[group.key],
               let hit = group.options.first(where: { $0.id == value }) {
                out.append(hit.label)
            }
            // 多行组：按「行 → metadatas 组」的映射找标签
            for sub in group.subGroups {
                let wire = Self.metadatasGroup(forSubGroup: sub.key)
                guard let value = facetPicks[wire],
                      let hit = sub.options.first(where: { $0.id == value }) else { continue }
                out.append(hit.label)
            }
        }
        if paidOnly { out.append("付费") }
        if finishedOnly { out.append("完结") }
        return out
    }

    /// 切模式：另一侧的选项全部清掉（接口互斥，留着就是假状态），回第一页重取
    func setBrowseMode(_ next: CategoryBrowseMode) {
        guard browseMode != next else { return }
        browseMode = next
        clearFilters()
        Task { await loadAlbums(reset: true) }
        if next == .filter, facetGroups.isEmpty {
            Task { await loadFacets() }
        }
    }

    func setFilterSort(_ next: CategoryFilterSort) {
        guard filterSort != next else { return }
        filterSort = next
        Task { await loadAlbums(reset: true) }
    }

    func setSearchSort(_ next: CategorySearchSort) {
        guard searchSort != next else { return }
        searchSort = next
        Task { await loadAlbums(reset: true) }
    }

    func setPaidOnly(_ on: Bool) {
        guard paidOnly != on else { return }
        paidOnly = on
        Task { await loadAlbums(reset: true) }
    }

    func setFinishedOnly(_ on: Bool) {
        guard finishedOnly != on else { return }
        finishedOnly = on
        Task { await loadAlbums(reset: true) }
    }

    /// 点同一个值 = 取消（同组单选；组间可叠加）
    func toggleFacet(group: Int64, value: Int64) {
        if facetPicks[group] == value {
            facetPicks[group] = nil
        } else {
            facetPicks[group] = value
        }
        Task { await loadAlbums(reset: true) }
    }

    func clearFilters() {
        facetPicks = [:]
        paidOnly = false
        finishedOnly = false
    }

    /// 清筛选并重取（空态里的「清除筛选」按钮）
    func clearFiltersAndReload() {
        guard hasActiveFilter else { return }
        clearFilters()
        Task { await loadAlbums(reset: true) }
    }

    /// 拉筛选字典：只对喜马拉雅官方分类有意义。失败就保持空 —— UI 自然不显示筛选行，不给假选项。
    func loadFacets() async {
        guard mode == .ximalayaCategories, categoryId != 0, sourceId.hasPrefix("ximalaya") else { return }
        let id = categoryId
        if let cached = facetsCache[id] {
            facetGroups = cached
            return
        }
        facetsLoading = true
        facetsFailed = false
        let got = await SharedBridge.categoryFacets(categoryId: id)
        guard categoryId == id else { return }
        facetsLoading = false
        // 空字典 = 取不到（接口正常时至少有一组）；不写缓存，重试才真的重拉
        if got.isEmpty {
            facetsFailed = true
            facetGroups = []
        } else {
            facetsCache[id] = got
            facetGroups = got
        }
    }

    /// 字典重试：清掉这个分类的缓存再拉一次
    func retryFacets() {
        guard categoryId != 0 else { return }
        facetsCache[categoryId] = nil
        facetsFailed = false
        Task { await loadFacets() }
    }

    /// 书单视图的大标题：当前进的分类名（三种模式都有），网格上为空
    var currentCategoryName: String {
        switch mode {
        case .ximalayaCategories:
            return categoryName
        case .templateCategories:
            return siteCategories.first(where: { $0.index == templateIndex })?.name ?? ""
        case .keywordPresets:
            return ""
        }
    }


    /// 已成功加载到第几页（View 的哨兵 id 要用：只靠 books.count 在「整页重复」时会卡死）
    private(set) var page = 0
    private var generation = 0

    /// 结果集「整体换掉」的计数器：只在 loadAlbums(reset: true) 里 +1。
    /// 用途是给列表 FLIP 当动画驱动值 —— 翻页追加不该触发整屏淡入，
    /// 所以不能用「count + 首尾 id」那种签名（翻页时它也会变）。
    @Published private(set) var reloadToken = 0

    private var treeLoadedAt: Date?
    /// 「看更多」要定位的分类：树没到手前先记着，树回来再选（见 focusCategory / loadTree）
    private var pendingFocus: Int64?

    /// 切源 / 首次进入
    func selectSource(_ id: String) {
        guard !id.isEmpty else { return }
        sourceId = id
        sourceName = SourceSettings.displayName(id)
        // 未就绪按空处理，避免冷启动主线程等源表构造（review-swift-b J1）
        let kind = SharedBridge.sourcesIfReady?.first(where: { $0.id == id })?.kind ?? ""
        if id == "ximalaya" {
            mode = .ximalayaCategories
        } else if kind == "template" {
            mode = .templateCategories
        } else {
            mode = .keywordPresets
        }
        keyword = ""
        // 切源时把筛选/排序归零：目标源未必有同一套维度，带着旧条件会静默筛空
        clearFilters()
        facetGroups = []
        facetsLoading = false
        capped = false
        treeFailed = false
        categoryId = 0
        templateIndex = -1
        resetForNewList()
        // 进源先停在分类网格上，不替用户选第一个分类；网格不是书单，不要书单骨架
        loading = false

        switch mode {
        case .ximalayaCategories:
            // 嵌入模式下 focusCategory 紧跟在后面记下 pendingFocus，树到手就直接定位；页签只显示网格
            Task { await loadTree() }
        case .templateCategories:
            // 按 url 去重保序，index 保留原始下标（categoryBooks 要用它）：重复的分类只留第一条
            siteCategories = uniqByKey(SharedBridge.categories(sourceId: id).enumerated().map {
                SiteCategory(name: $0.element.0, url: $0.element.1, index: $0.offset)
            }) { $0.url }
            if siteCategories.isEmpty {
                hint = "这个站没配分类，点上面的搜索框用关键词找书。"
            }
        case .keywordPresets:
            // 只有酷我有真实分类入口（kuwoCategoryOrder）；其它源没有分类接口，只能搜
            if id != "kuwo" {
                hint = "这个源没有分类接口，请用上面的搜索框找书。"
            }
        }
    }

    /// 回到分类网格（「‹ 全部分类」/ 结束搜索）：不选任何分类，书单清空、在途请求作废。
    /// 树 / 站点分类 / 类型词还在就直接显示网格，不重新拉
    /// 【2026-12-09】从首页放大镜进来：把分类页切成「搜索态」。
    /// 分类网格是默认态（onGrid=true），搜索态需要 onGrid=false 且 keyword 为空 ——
    /// 此时 content 区显示的是书单骨架，搜索框一提交就出结果。
    func showSearchEntry() async {
        // onGrid 是只读计算属性（由 categoryId / templateIndex 推导），不能直接赋值。
        // 这里不改它：搜索框在分类页顶部，用户直接打字即可；
        // 提交后 runSearch 会把 keyword 置上，界面自然从网格切到结果列表。
        // 唯一要做的是清掉可能残留的上一次结果，避免「一进来就看到旧搜索」。
        keyword = ""
        books = []
        hint = ""
        reachedEnd = false
        moreFailed = false
        stalled = false
        noNewStreak = 0
        emptyStreak = 0
    }

    func showGrid() {
        if sourceId == "kuwo" { mode = .keywordPresets }
        categoryId = 0
        keyword = ""
        templateIndex = -1
        resetForNewList()
        treeFailed = false
        // 网格不是书单：不要骨架
        loading = false
        if mode == .templateCategories, siteCategories.isEmpty {
            hint = "这个站没配分类，点上面的搜索框用关键词找书。"
        }
    }

    /// 换了一本书单：旧请求全部作废
    private func resetForNewList() {
        generation += 1
        page = 0
        books = []
        hint = ""
        reachedEnd = false
        moreFailed = false
        loadingMore = false
        loading = true
        categoryName = ""
        // 换了书单，之前没来得及用的「看更多」定位作废，免得下次拉树时突然跳过去
        pendingFocus = nil
    }

    /// 官方分类树：1 小时内不重拉；拉不到给「重试」
    func loadTree() async {
        let stale = treeLoadedAt.map { Date().timeIntervalSince($0) > 3600 } ?? true
        // 等树这段时间里用户可能已经搜了词 / 切了源：晚到的树只能存起来，不能再把书单换成分类专辑
        // （否则「书架 → 去别的源找」第一次会闪一下搜索结果然后被分类专辑顶掉）
        let gen = generation
        if tree.isEmpty || stale {
            // 已经在搜了（keyword 非空）就不碰 loading：那是 runSearch 的，它回来自己置 false。
            // 开头不置 true、失败和结尾都不置 false —— 只置不清会让搜索结束卡在骨架上，中途清又会把搜索中的骨架提前撤掉
            let ownLoading = tree.isEmpty && keyword.isEmpty
            if ownLoading { loading = true }
            let got = await SharedBridge.discoverCategories()
            guard !got.isEmpty else {
                guard gen == generation else { return }
                if tree.isEmpty {
                    if ownLoading { loading = false }
                    treeFailed = true
                    hint = ""
                }
                return
            }
            tree = got
            treeLoadedAt = Date()
            treeFailed = false
        }
        guard gen == generation else { return }
        // 用户已经在搜了：树回来也别把书单换成分类专辑（「看更多」的定位也一并作废）。loading 不动，归 runSearch 管
        guard keyword.isEmpty else {
            pendingFocus = nil
            return
        }
        // 「看更多」指定的分类。树是全量的，里面没有这个 id 就等不来，直接作废；
        // 用过也清掉，免得下次拉树（1 小时过期 / 切源）又跳回去。没有定位需求就停在分类网格上
        let focus = pendingFocus
        pendingFocus = nil
        if let focus, tree.contains(where: { $0.id == focus }) {
            await selectCategory(focus)
        } else {
            loading = false
        }
    }

    /// 定位到某个喜马拉雅官方分类（发现页「看更多」用）。
    /// 树已在手且含该分类就直接选；否则只记下，等正在跑的 loadTree（selectSource 起的那次）把树取回来再定位。
    /// 只对喜马拉雅源有意义：别的源没有官方分类树，静默忽略。
    func focusCategory(_ id: Int64) {
        guard mode == .ximalayaCategories else { return }
        // 先记下再动手：树已经在手时下面会直接选，但 selectSource 刚起的那次 loadTree 可能还没跑 ——
        // 记下 pendingFocus，它就会选同一个分类（树没在手时它拉回来再选；页签里 pendingFocus 为空，停在网格上）。
        // 这条记录会一直留到下次拉树 / 切源（resetForNewList 清掉）：期间不会再有拉树，留着无害。
        pendingFocus = id
        if !tree.isEmpty, tree.contains(where: { $0.id == id }) {
            Task { await selectCategory(id) }
            return
        }
        // 这里不再自己起拉树：嵌入流程里 selectSource 刚起了一次 loadTree，它会消费 pendingFocus。
        // 再起一次会并发两个请求，后到的那个走到「没有定位需求 → loading = false」，
        // 会把先到的 selectCategory 正在等专辑的骨架提前撤掉（弱网空白最长 12 秒）
        // 例外：上次拉树失败（没有任务在跑），不自己拉一次就永远定位不到
        if treeFailed {
            Task { await loadTree() }
        }
    }

    func selectCategory(_ id: Int64) async {
        categoryId = id
        // 嵌入模式的标题跟着真实分类名走（「猜你喜欢」这种块标题对用户没意义）
        categoryName = tree.first(where: { $0.id == id })?.name ?? ""
        keyword = ""
        // [G 审查发现·真 bug] 原来只清 keyword：
        // 在「有声书」选了「免费」→ 切到不返回付费字段的分类 → 每本 paymentType 判假 →
        // 列表静默筛空，筛选条却还显示「免费」。换分类必须一并清筛选 + 重置字段可用性。
        clearFilters()
        facetGroups = []
        capped = false
        await loadFacets()
        await loadAlbums(reset: true)
    }

    /// 酷我真实分类 id（2026-12-01 用 filter/albums?classifyId=N 采样专辑名反推）。
    /// 全部逐条用真实接口核对过（2026-12-02）：
    /// 44=玄幻(剑来/修罗武神) 42=都市(女总裁的全能兵王) 45=悬疑盗墓(盗墓笔记)
    /// 61=历史(白鹿原/三国) 41=言情(霸总甜宠) 52=穿越(神医嫡女) 57=网游(网游之纵横天下)
    /// 48=仙侠修仙(六至道尊/逆天仙尊) 53=官场(官途) 55=校园青春(校园女特工)
    /// 84=相声评书 213=广播剧 209=儿童 230=鬼故事
    /// 【修正】原来把「科幻」也映射到 57 是错的 —— 57 实测全是网游文；
    /// 科幻没有可用的 classifyId（46~65 逐个采样都没有科幻分类），
    /// 所以科幻回落到关键词搜索，宁可少几本也不给错内容。
    static let kuwoClassify: [String: Int64] = [
        "玄幻": 44, "都市": 42, "悬疑": 45, "历史": 61,
        "言情": 41, "穿越": 52, "网游": 57,
        "仙侠": 48, "修仙": 48, "官场": 53, "校园": 55,
        "相声评书": 84, "广播剧": 213, "儿童": 209, "鬼故事": 230,
    ]

    /// 酷我分类在网格上的展示顺序（都是真实 classifyId，见 kuwoClassify）。
    /// 自建类型词目录删除后，酷我的入口就从这里来 —— 不再用「玄幻/都市…」这些搜索词冒充分类。
    static let kuwoCategoryOrder: [String] = [
        "玄幻", "都市", "悬疑", "历史", "言情", "穿越", "网游",
        "仙侠", "修仙", "官场", "校园", "相声评书", "广播剧", "儿童", "鬼故事",
    ]

    /// 酷我分类：走真实 classifyId 分页（total/maxPage 可信），不再用搜索词条顶替。
    func loadKuwoCategory(_ name: String) async {
        guard let id = Self.kuwoClassify[name] else { return }
        mode = .ximalayaCategories
        categoryId = id
        categoryName = name
        keyword = ""
        await loadAlbums(reset: true)
    }

    /// 喜马拉雅：分类下的专辑，一页一页取（接口上限 50 页）
    /// 当前书单是离线快照铺的：实时第一页回来后要整批换掉，不留旧数据。
    private var seededFromCatalog = false

    /// 分类列表每页条数。实测 v2 pageSize=100 一次 0.38s 就能回 100 本（上限也是 100），
    /// 从 20 提到 100 = 同样本数只要 1/5 的请求数（限速是 1 次/秒，请求数就是等待时间）。
    static let listPageSize = 100

    /// - Parameter silent: 预取用。失败时**不**写 moreFailed / hint，也不弹重试，完全静默。
    func loadAlbums(reset: Bool, silent: Bool = false) async {
        guard mode == .ximalayaCategories, categoryId != 0 else { return }
        if reset {
            generation += 1
            // 只在这里 +1：换分类 / 换筛选 / 换排序 / 重试首屏才算「结果集换了」。
            // 翻页追加**不** +1 —— 否则每翻一页整屏都会重放一次淡入。
            reloadToken &+= 1
            page = 0
            books = []
            hint = ""
            reachedEnd = false
            moreFailed = false
            capped = false
            emptyStreak = 0
            noNewStreak = 0
            stalled = false
            loading = true
            loadingMore = false
        }
        let isXimalaya = sourceId.hasPrefix("ximalaya")
        // [catalog] 离线快照只在「喜马 + 筛选模式 + 综合 + 没有任何筛选」时兜底首屏：
        // 有排序/筛选时快照的批次与顺序都不代表真实结果，混进来就是假数据（G 审查结论）。
        if reset, isXimalaya, browseMode == .filter, filterSort == .hot, facetPicks.isEmpty, books.isEmpty {
            let seedBooks = CatalogStore.albums(categoryId: categoryId)
            if !seedBooks.isEmpty {
                books = seedBooks
                loading = false
                seededFromCatalog = true
            }
        }
        let gen = generation
        let next = page + 1
        let id = categoryId
        let got: SharedBridge.AlbumPage
        if !isXimalaya {
            // 酷我：真实分类分页接口（没有 v2 / search；sort 沿用旧值 1 综合 / 3 播放最多）
            let legacySort = filterSort == .mostPlayed ? 3 : 1
            got = await SharedBridge.categoryAlbums(sourceId: sourceId, categoryId: id,
                                                    page: next, sort: legacySort)
        } else if browseMode == .filter {
            let picks: [(group: Int64, value: Int64)] = facetPicks
                .sorted { $0.key < $1.key }
                .map { (group: $0.key, value: $0.value) }
            got = await SharedBridge.categoryV2Albums(categoryId: id, page: next,
                                                      pageSize: Self.listPageSize,
                                                      sort: filterSort.rawValue,
                                                      metadatas: picks)
        } else {
            got = await SharedBridge.categorySearchAlbums(categoryId: id, page: next,
                                                          pageSize: Self.listPageSize,
                                                          sortType: searchSort.rawValue,
                                                          paidType: paidOnly ? 1 : 0,
                                                          finishedType: finishedOnly ? 2 : 0,
                                                          tags: [])
        }
        guard gen == generation else { return }
        loading = false
        loadingMore = false
        // 失败判据（P2）：failed=true 一律走「加载失败 + 重试」，即使带筛选、即使 total=0。
        // 失败必须**不推进 page**；预取（silent）失败则完全静默，不污染首屏状态。
        if Self.looksFailed(got) {
            reachedEnd = false
            capped = false
            if !silent {
                moreFailed = true
                hint = ""      // 文案由「加载失败了，点这里重试」按钮承载，不重复写两遍
            }
            return
        }
        // 真·空结果（服务端明确返回 0 条）：**必须区分首屏和续页**。
        // 【Q3 致命 bug】以前这里不判 reset：续页空页（v2 深页上限约 2100 条，page22 返回 list=0/totalCount=0）
        // 也会执行 books = []，把已加载的 2100 本全抹掉 → 界面「已加载 0 本」。
        if got.books.isEmpty && got.total <= 0 && Self.looksEmpty(got) {
            page = next
            reachedEnd = true
            if reset {
                // 首屏就空：这才是真空态（例如限免组 18 分类全 0）
                books = []
                if silent { return }
                hint = hasActiveFilter
                    ? "当前没有符合条件的专辑，换一组筛选试试。"
                    : "这个分类暂时没有书，换一个分类试试。"
            } else {
                // 续页空页：可能是深页上限，也可能是服务端瞬时抖动。
                // 单次空先静默再试一页；连续 2 次空才判上限（保留已加载内容 + 页脚「更多内容请用搜索」）。
                emptyStreak += 1
                if emptyStreak < 2 {
                    await loadAlbums(reset: false, silent: true)
                    return
                }
                emptyStreak = 0
                capped = true
            }
            return
        }
        emptyStreak = 0
        // 去重身份用 albumId 优先：v2 分类结果不设 bookUrl（空串），
        // 旧写法按 bookUrl 比 → 第 2 页整页被判重复 → fresh 空 → 直接「就这些了」（真机只加载 20 本）
        // 过滤前重建一次索引（O(n) 一次），保证与 books 当前内容一致
        rebuildSeen()
        let fresh = got.books.filter { b in !isDuplicateFast(b) }
        if seededFromCatalog, next == 1 {
            // 实时第一页到了：整批替换离线快照，不把旧数据混进新列表
            books = got.books
            seededFromCatalog = false
        } else if !fresh.isEmpty {
            // 【Q2 性能】append(contentsOf:) 原地追加；原先的 books = books + fresh 会 CoW 整表拷贝
            books.append(contentsOf: fresh)
        }
        // 【T1】整页都是重复：books.count 不涨，页脚哨兵（id 含 books.count）会失效。
        // 自己数连续次数，到 3 页就停并给明确提示（不清空 books、不判 failed）。
        if fresh.isEmpty && !seededFromCatalog {
            noNewStreak += 1
        } else {
            noNewStreak = 0
        }
        if noNewStreak >= 3 {
            reachedEnd = true
            stalled = true
            hint = ""
        }
        rebuildSeen()
        page = next
        if isXimalaya {
            // T1 给的 hasMore / capped：区分「真到底」和「被上限截断」。
            // capped 时 hasMore 必为 false，所以 reachedEnd 必须排除 capped，
            // 否则「更多内容请用搜索」会被「就这些了」吃掉（H1）。
            capped = got.capped
            // 只看接口的 hasMore/capped。fresh 为空 **不能**单独判到底：
            // 整页重复只说明这一页没新书，不代表后面没有（真机就是被这一条提前掐死的）
            reachedEnd = !got.hasMore && !got.capped
        } else {
            // 酷我的 maxPage/total 可信，同样不拿「这一页没新书」当到底
            reachedEnd = got.maxPage <= next
            capped = false
        }
        if books.isEmpty, !silent {
            hint = hasActiveFilter
                ? "当前没有符合条件的专辑，换一组筛选试试。"
                : "这个分类暂时没有书，换一个分类试试。"
        }
        // 首屏成功且有下一页：后台预取第 2/3 页（只在重置首页时触发一次）
        if reset, isXimalaya, got.hasMore, !got.capped {
            prefetchNextPages()
        }
        // 排序模式（search）没有卡片富字段：首屏先上屏，再并发补前 6 本，不阻塞首屏；
        // 换代（换分类/换排序/搜索）回来就丢弃，绝不把旧数据贴到新列表上。
        if isXimalaya, browseMode == .sort, next == 1, !books.isEmpty {
            let need = books.prefix(6).filter { $0.tracks == 0 || $0.playCount == 0 }.map { $0.albumId }
            if !need.isEmpty {
                let gen2 = generation
                Task { [weak self] in
                    guard let self else { return }
                    let infos = await Self.fetchAlbumInfos(need)
                    guard gen2 == self.generation else { return }
                    self.mergeAlbumInfos(infos)
                }
            }
        }
    }

    /// 去重身份：albumId 优先（v2 分类结果只给 albumId，bookUrl 是空串），
    /// albumId 缺失才退回 bookUrl；两者都没有 → 不算重复（绝不把整页判成重复）。
    private static func isDuplicate(_ card: SharedBridge.BookCard,
                                    in existing: [SharedBridge.BookCard]) -> Bool {
        if card.albumId > 0 {
            return existing.contains { $0.albumId == card.albumId }
        }
        if !card.bookUrl.isEmpty {
            return existing.contains { $0.bookUrl == card.bookUrl }
        }
        return false
    }

    /// 首屏后的预取是否在跑（同一时刻只允许一个预取任务）
    private var prefetching = false
    /// Y2：预取任务句柄 + 序号。用户快速滑到底时取消预取，把手动续页让到限流桶前面；
    /// 序号防止被取消的旧任务在 defer 里清掉新任务的状态。
    private var prefetchTask: Task<Void, Never>?
    private var prefetchSeq = 0

    /// 连续空页计数（P2-2）：服务端偶发 200+0 条不能让分页永久停住，
    /// 单次空先自动再试一页，连续 2 次才判「到深页上限」。
    private var emptyStreak = 0

    /// 连续「整页都是重复」的计数（T1）：服务端一直回旧数据时，books.count 不涨，
    /// 页脚哨兵就再也不会触发 —— 必须自己数，连续 3 页没有新增就停并给提示。
    private var noNewStreak = 0
    /// 刚因为「连续无新增」停下：页脚给明确文案，不是「就这些了」
    @Published private(set) var stalled = false

    /// 首屏铺完后预取第 2/3 页：v2 一页 100 本，这两页 + 首屏够滑好几屏，
    /// 用户滑到底时下一页通常已经在列表里了。走同一条 loadAlbums 路径（去重/换代/失败处理不另写一套）。
    private func prefetchNextPages() {
        guard !prefetching, !loadingMore else { return }
        prefetching = true
        prefetchSeq += 1
        let seq = prefetchSeq
        let gen = generation
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            defer {
                // 只清自己的状态：被 loadMore 取消后旧任务的 defer 不能把新任务的 prefetching 抹掉
                if self.prefetchSeq == seq {
                    self.prefetching = false
                    self.prefetchTask = nil
                }
            }
            // 【P1】预取和首屏共用同一个限速桶：晚 300ms 再起步，先把首屏那几发让出去，
            // 否则预取会把首屏挤到后面，出现「首屏反而更慢、分类时好时坏」。
            try? await Task.sleep(nanoseconds: 300_000_000)
            for _ in 0..<2 {
                guard !Task.isCancelled else { return }
                guard gen == self.generation,
                      !self.reachedEnd, !self.capped, !self.moreFailed else { return }
                await self.loadAlbums(reset: false, silent: true)
            }
        }
    }

    /// 失败判据（P2）：**只看 `failed`**。
    /// `failed` 由引擎/桥接在「HTTP 非 200、超时、异常、JSON 解析失败」时置 true；
    /// 服务端明确 200 且返回 0 条时是 false —— 两者本来就能分开。
    ///
    /// 【P2 修的就是这里】之前多了一条「带筛选 + total=0 + 空列表 → 不算失败」的例外：
    /// 用户选了筛选、请求又失败（返回的也是 total=0/books=[]）→ 被这条例外吞掉 → 走空态，
    /// 于是把「网络失败」误报成「这个分类暂时没有书」。例外删掉，失败优先判。
    private static func looksFailed(_ p: SharedBridge.AlbumPage) -> Bool {
        p.failed
    }

    /// 真·空结果（服务端明确 200 且 0 条）：failed 已在上面被拦掉，这里只看「空 + 没有下一页 + 没被截断」
    private static func looksEmpty(_ p: SharedBridge.AlbumPage) -> Bool {
        p.books.isEmpty && p.total <= 0 && !p.hasMore && !p.capped && !p.failed
    }

    /// 首屏失败后的重试（空态里的「加载失败，点这里重试」）
    func retryFirstPage() async {
        moreFailed = false
        await loadAlbums(reset: true)
    }

    /// 并发取 album/info（只给排序模式首屏的 6 本用）
    private static func fetchAlbumInfos(_ ids: [Int64]) async -> [Int64: SharedBridge.BookCard] {
        await withTaskGroup(of: (Int64, SharedBridge.BookCard?).self) { group in
            for id in ids where id > 0 {
                group.addTask { (id, await SharedBridge.albumInfo(albumId: id)) }
            }
            var out: [Int64: SharedBridge.BookCard] = [:]
            for await (id, card) in group {
                if let card { out[id] = card }
            }
            return out
        }
    }

    /// 把补全结果并回列表（只补空字段，search 结果自己的标题/封面优先）
    private func mergeAlbumInfos(_ infos: [Int64: SharedBridge.BookCard]) {
        guard !infos.isEmpty else { return }
        books = books.map { base in
            guard let full = infos[base.albumId] else { return base }
            return Self.merged(base, full)
        }
    }

    private static func merged(_ base: SharedBridge.BookCard,
                               _ full: SharedBridge.BookCard) -> SharedBridge.BookCard {
        SharedBridge.BookCard(
            bookUrl: base.bookUrl,
            title: base.title.isEmpty ? full.title : base.title,
            author: base.author.isEmpty ? full.author : base.author,
            coverUrl: base.coverUrl.isEmpty ? full.coverUrl : base.coverUrl,
            albumId: base.albumId,
            trackCount: base.trackCount > 0 ? base.trackCount : full.trackCount,
            playCount: base.playCount > 0 ? base.playCount : full.playCount,
            isFinished: base.isFinished ?? full.isFinished,
            intro: base.intro.isEmpty ? full.intro : base.intro,
            sourceId: base.sourceId.isEmpty ? "ximalaya" : base.sourceId,
            rank: base.rank,
            narrator: base.narrator.isEmpty ? full.narrator : base.narrator,
            categories: base.categories.isEmpty ? full.categories : base.categories,
            latestChapter: base.latestChapter.isEmpty ? full.latestChapter : base.latestChapter,
            paymentType: base.paymentType.isEmpty ? full.paymentType : base.paymentType,
            nickname: base.nickname.isEmpty ? full.nickname : base.nickname,
            tracks: base.tracks > 0 ? base.tracks : full.tracks,
            serialState: base.serialState != 0 ? base.serialState : full.serialState,
            vipFreeType: base.vipFreeType != 0 ? base.vipFreeType : full.vipFreeType,
            priceTypeEnum: base.priceTypeEnum != 0 ? base.priceTypeEnum : full.priceTypeEnum,
            score: base.score > 0 ? base.score : full.score,
            albumSubscriptValue: base.albumSubscriptValue != 0 ? base.albumSubscriptValue : full.albumSubscriptValue,
            albumSubscriptURL: base.albumSubscriptURL.isEmpty ? full.albumSubscriptURL : base.albumSubscriptURL)
    }

    /// 模板站：站点自己的分类（一次全给，没有分页）
    func loadTemplate(_ cat: SiteCategory) async {
        categoryId = 0
        keyword = ""
        resetForNewList()
        let gen = generation
        templateIndex = cat.index
        let src = sourceId
        let list = await SharedBridge.categoryBooks(sourceId: src, catIndex: cat.index)
        guard gen == generation else { return }
        loading = false
        reachedEnd = true
        books = list.map { SharedBridge.card(from: $0) }
        if books.isEmpty {
            hint = "这个分类没抓到书，换一个分类试试。"
        }
    }


    /// 在当前源里按关键词搜
    func search(_ text: String) async {
        let kw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, !sourceId.isEmpty else { return }
        await runSearch(kw, isPreset: false, reset: true)
    }

    private func runSearch(_ kw: String, isPreset: Bool, reset: Bool) async {
        if reset {
            generation += 1
            page = 0
            books = []
            hint = ""
            reachedEnd = false
            moreFailed = false
            loading = true
            loadingMore = false
            keyword = isPreset ? "" : kw
        }
        // 续页的 loadingMore 由调用方（loadMore）置位和复位
        let gen = generation
        let src = sourceId
        let next = page + 1
        let r = await SharedBridge.search(sourceId: src, keywords: kw, page: next)
        guard gen == generation else { return }
        loading = false
        loadingMore = false
        guard let r else {
            if !reset, !books.isEmpty {
                // 续页失败：不是「就这些了」，不置 reachedEnd、不写 hint，页脚给「重试」
                moreFailed = true
                return
            }
            reachedEnd = true
            if books.isEmpty { hint = "搜索失败了，稍后再试。" }
            return
        }
        rebuildSeen()
        let fresh = SharedBridge.cards(from: r).filter { b in !isDuplicateFast(b) }
        books.append(contentsOf: fresh)
        rebuildSeen()
        page = next
        // 【T1】同分类路径：整页重复时计数，连续 3 页停下并提示
        if fresh.isEmpty {
            noNewStreak += 1
        } else {
            noNewStreak = 0
        }
        if noNewStreak >= 3 {
            reachedEnd = true
            stalled = true
        }
        // 【V9】fresh.isEmpty 不再单独判到底：整页重复只说明这页没新书，不代表后面没有。
        // 与分类页 v2 路径保持一致（那边早已改成只看 hasMore/capped）。
        reachedEnd = Int(r.maxPage) <= next
        if books.isEmpty {
            hint = "「\(sourceName)」里没搜到「\(kw)」。换个源或换个词。"
        }
    }

    /// 滚到底：按当前的浏览方式续页。
    /// 请求放进自己起的任务里，不挂在页脚哨兵的 .task 上（理由见 FeedModel.loadMore）。
    func loadMore() {
        // moreFailed：续页失败后由页脚「重试」按钮走 retryMore，哨兵不再自动续。
        // capped：已到分页上限（v2 pageId>100 / search 2000 条深度），这里必须挡住 ——
        // 否则 retryMore / 哨兵等路径会越过闸去请求第 101 页（返回空页，把「更多内容请用搜索」顶掉）。
        // Y2：滑快时以用户的手动续页优先。预取还在跑就取消它（并作废旧任务的 defer），
        // 否则守卫里的 !prefetching 会把手动续页直接丢掉，等预取跑完才继续 —— 表现就是「滑快了反而加载慢」。
        if prefetching {
            prefetchTask?.cancel()
            prefetchTask = nil
            prefetchSeq += 1
            prefetching = false
        }
        guard !books.isEmpty, !loading, !loadingMore, !reachedEnd, !moreFailed, !capped,
              !prefetching else { return }
        // 模板站一次给全，没有下一页
        guard mode != .templateCategories || !keyword.isEmpty else {
            reachedEnd = true
            return
        }
        loadingMore = true
        // 代际必须在这个同步段取好：下面的 Task 从排队到执行之间可能已经换代（书架「去别的源找」的关键词刚好到）。
        // 以前在 loadMoreBody 里才取，守卫拿到的是新代际、形同虚设：会用新列表的 page+1 再发一次请求，
        // 回来全是重复 → reachedEnd 置真 → 新搜索只出第一页就「就这些了」
        let gen = generation
        Task { [weak self] in
            guard let self else { return }
            await self.loadMoreBody(gen: gen)
        }
    }

    /// 续页失败后的「重试」：清掉失败态再按常规续页
    func retryMore() {
        moreFailed = false
        loadMore()
    }

    private func loadMoreBody(gen: Int) async {
        // 换批 / 换分类之后旧请求回来，不能再碰新一轮的状态（所有换代路径都已自己复位 loadingMore）
        defer {
            // 代了对就不碰 loadingMore：新一轮自己已经复位过了
            if gen == generation {
                loadingMore = false
            }
        }
        guard gen == generation else { return }
        // 正在看搜索结果时（任何源），续的都是搜索的下一页 —— 以前喜马拉雅源下会错续成分类专辑
        if !keyword.isEmpty {
            await runSearch(keyword, isPreset: false, reset: false)
            return
        }
        switch mode {
        case .ximalayaCategories:
            await loadAlbums(reset: false)
        case .templateCategories:
            reachedEnd = true
        case .keywordPresets:
            reachedEnd = true
        }
    }

    /// 结束搜索：回到搜索前所在的地方 —— 从某个分类里搜的回那个分类，从网格搜的回网格
    func exitSearch() async {
        guard !keyword.isEmpty else { return }
        // 酷我分类借用了 ximalayaCategories 模式，但 tree 为空：结束搜索应回到当前分类，
        // 不能去拉喜马的树（否则整页空白，review task-42 P1）。
        if sourceId == "kuwo", categoryId != 0 {
            keyword = ""
            await loadAlbums(reset: true)
            return
        }
        switch mode {
        case .ximalayaCategories:
            // 树没取到（上次拉树失败，搜索结果盖住了重试按钮）：结束搜索 = 清掉结果、重新拉树，
            // 不然用户只能靠切源脱困
            guard tree.first != nil else {
                // 先结束搜索态：不清 keyword 的话树到手后 loadTree 会「用户在搜索」直接返回，骨架永远停着
                keyword = ""
                resetForNewList()
                await loadTree()
                return
            }
            if categoryId != 0, tree.contains(where: { $0.id == categoryId }) {
                await selectCategory(categoryId)
            } else {
                showGrid()
            }
        case .templateCategories:
            if let c = siteCategories.first(where: { $0.index == templateIndex }) {
                await loadTemplate(c)
            } else {
                showGrid()
            }
        case .keywordPresets:
            showGrid()
        }
    }
}
