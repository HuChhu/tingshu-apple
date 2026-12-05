import SwiftUI

/// 分类页用不到官方分类的源（酷我/B站/蜻蜓/网易云）：用这组类型词当「分类」，按词搜索分页。
/// 发现页主页源不是喜马拉雅时的兜底也用这一组。
enum KeywordPresets {
    static let genres: [String] = [
        "玄幻", "都市", "悬疑", "历史", "科幻", "言情", "穿越", "网游",
        "相声评书", "广播剧", "儿童", "鬼故事",
    ]
}

/// 喜马拉雅一级分类 → 二级细分标签。
/// 官方分类树只有一层（18 个大类），没有真的二级接口；「细分」= 在当前源里按标签词搜索（runSearch(keyword:)），
/// 所以标签词要选搜索能命中的题材 / 流派词，不是站方分类名。没列到的分类 tags 为空、页面不显示这一行。
enum SubGenreCatalog {
    static func tags(for categoryId: Int64) -> [String] {
        switch categoryId {
        case 3:    // 有声书
            return ["都市反派", "都市装逼打脸", "高武", "系统流", "重生", "赘婿",
                    "神医", "盗墓", "无限流", "末世", "甜宠", "古言"]
        case 1001: // 音频书
            return ["玄幻", "悬疑", "历史", "科幻", "言情", "武侠", "仙侠", "恐怖", "同人", "轻小说"]
        case 9:    // 历史（官方 id 9 是「历史」，不是「人文国学」；人文国学是 1002）
            return ["历史", "历史讲读", "传记", "国学", "诗词", "诗词朗诵", "明史", "资治通鉴"]
        case 6:    // 儿童
            return ["睡前故事", "童话", "国学启蒙", "科普", "英语", "儿歌", "亲子", "卡通"]
        case 2:    // 音乐
            return ["民谣", "古典", "流行", "摇滚", "爵士", "轻音乐", "戏曲", "说唱"]
        case 4:    // 娱乐
            return ["脱口秀", "相声小品", "影视", "游戏", "二次元", "情感", "八卦", "星座"]
        case 1002:    // 人文国学
            return ["国学", "哲学", "心理学", "诗词", "世界名著", "人文", "讲书"]
        case 12:   // 相声评书
            return ["单田芳", "郭德纲", "评书", "相声", "小品", "快板", "苏州评弹", "京韵大鼓"]
        case 15:   // 广播剧
            return ["悬疑广播剧", "言情广播剧", "科幻广播剧", "历史广播剧", "儿童广播剧", "有声剧", "多人剧"]
        case 1061: // 悬疑
            return ["推理", "刑侦", "盗墓", "灵异", "鬼故事", "心理悬疑", "无限流", "规则怪谈"]
        case 13:   // 个人成长
            return ["心理学", "沟通", "演讲", "效率", "习惯", "职场", "理财", "自我提升"]
        case 8:    // 商业财经
            return ["投资", "理财", "创业", "管理", "营销", "经济", "金融", "商业模式"]
        case 5:    // 外语
            return ["英语", "日语", "韩语", "法语", "德语", "口语", "听力", "考试"]
        case 1005: // 热点
            return ["时事", "社会", "民生", "国际", "科技热点", "财经热点"]
        case 1006: // 生活
            return ["美食", "旅行", "健康", "家居", "情感", "育儿", "宠物", "汽车"]
        case 1062: // 健康
            return ["养生", "中医", "健身", "睡眠", "心理", "营养", "减脂"]
        case 1054: // 新红色频道
            return ["党史", "红色故事", "革命历史", "时代楷模"]
        case 1065: // 汽车
            return ["选车", "用车", "新能源", "赛车", "汽车文化"]
        default:
            return []
        }
    }
}

/// 喜马拉雅分类专辑的排序。
///
/// 三个值都**真的**作为 `sort` 参数打到 `revision/category/v2/albums`：
/// `XimalayaDiscover.albums` 只放行 2/3，其余按 1 处理；`OpenRoutes.categoryV2Albums` 拼进 URL。
/// 所以切排序 = 重新取数，不是本地重排。
///
/// 「收藏」排序官方接口没有这个值（引擎只认 1/2/3），不列。
enum CategorySort: Int, CaseIterable, Identifiable {
    case hot = 1
    case newest = 2
    case mostPlayed = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .hot:
            return "综合"
        case .newest:
            return "最新更新"
        case .mostPlayed:
            return "播放最多"
        }
    }

    /// 无障碍/副标题：把「真接口」的含义说清楚
    var detail: String {
        switch self {
        case .hot:
            return "按官方综合排序"
        case .newest:
            return "按最近更新时间"
        case .mostPlayed:
            return "按真实播放量从高到低"
        }
    }
}

/// 付费筛选（本地，task C）：只认引擎给的 paymentType（isPaid→vip / isFree→free）。
/// 空串 = 上游没给，不猜成免费；整页都没有付费字段时 UI 不显示这一维（见 supportsPayFilter）。
enum CategoryPayFilter: String, CaseIterable, Identifiable {
    case all, paid, free

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部"
        case .paid: return "付费"
        case .free: return "免费"
        }
    }
}

/// 完结筛选（本地）：isFinished == true = 完结（喜马 isFinished=2，引擎 albumToBook 已按 2 判定）；
/// false = 连载中（0/1）；nil = 上游没给，两个具体筛选项都不收（不猜）。
enum CategoryFinishFilter: String, CaseIterable, Identifiable {
    case all, finished, ongoing

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "全部"
        case .finished: return "完结"
        case .ongoing: return "连载中"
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
    @Published var sort: CategorySort = .hot
    /// 本地筛选（task C）：只作用于已取回的 books，不改接口参数、不冒充服务端筛选
    @Published var payFilter: CategoryPayFilter = .all
    @Published var finishFilter: CategoryFinishFilter = .all
    @Published private(set) var books: [SharedBridge.BookCard] = []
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
    /// 当前选中的类型词下标；-1 = 停在分类网格上
    @Published private(set) var presetIndex = -1
    /// 当前选中的「细分题材」（GenreCatalog 里点进来的词）。非空 = 正在看这个题材的搜索结果。
    /// 和 presetIndex 分开：细分类目有一百多个，不能都塞进 KeywordPresets 的 12 个下标里。
    @Published private(set) var catalogGenre = ""

    /// 停在分类网格上（没进任何分类的书单）。进了书单后 keyword 非空 = 在看搜索结果
    var onGrid: Bool {
        if !catalogGenre.isEmpty { return false }
        switch mode {
        case .ximalayaCategories:
            return categoryId == 0
        case .templateCategories:
            return templateIndex < 0
        case .keywordPresets:
            return presetIndex < 0
        }
    }

    // MARK: - 本地筛选（task C：只筛已加载的页，不是服务端筛选）

    /// 这条链路有没有给过付费标记（一旦见过就保持，切排序/翻页时筛选条不会闪一下消失）。
    /// 整页都是空串 = 引擎没映射 isPaid，UI 不显示付费维度（宁可少一个，也不给假选项）。
    @Published private(set) var sawPayField = false
    /// 这条链路有没有给过完结标记（喜马 albumToBook 已按 isFinished==2 映射）
    @Published private(set) var sawFinishField = false

    var supportsPayFilter: Bool { sawPayField }
    var supportsFinishFilter: Bool { sawFinishField }

    private func noteFilterFields(_ list: [SharedBridge.BookCard]) {
        if !sawPayField { sawPayField = list.contains { !$0.paymentType.isEmpty } }
        if !sawFinishField { sawFinishField = list.contains { $0.isFinished != nil } }
    }

    var isFiltering: Bool {
        payFilter != .all || finishFilter != .all
    }

    /// 当前已加载页（books）按本地条件过滤后的书单。
    /// 不改 page/reachedEnd，也不发请求；续页照常追加到 books 再重算这里。
    var filteredBooks: [SharedBridge.BookCard] {
        guard isFiltering else { return books }
        return books.filter { b in
            switch payFilter {
            case .all:
                break
            case .paid:
                guard b.paymentType == "vip" else { return false }
            case .free:
                guard b.paymentType == "free" else { return false }
            }
            switch finishFilter {
            case .all:
                break
            case .finished:
                guard b.isFinished == true else { return false }
            case .ongoing:
                guard b.isFinished == false else { return false }
            }
            return true
        }
    }

    func clearFilters() {
        payFilter = .all
        finishFilter = .all
    }

    /// 书单视图的大标题：当前进的分类名（三种模式都有），网格上为空
    var currentCategoryName: String {
        if !catalogGenre.isEmpty { return catalogGenre }
        switch mode {
        case .ximalayaCategories:
            return categoryName
        case .templateCategories:
            return siteCategories.first(where: { $0.index == templateIndex })?.name ?? ""
        case .keywordPresets:
            return currentPreset ?? ""
        }
    }

    /// 当前类型词；没选或下标越界为 nil（续页 / 结束搜索用，避免 genres[-1] 崩溃）
    private var currentPreset: String? {
        KeywordPresets.genres.indices.contains(presetIndex) ? KeywordPresets.genres[presetIndex] : nil
    }

    private var page = 0
    private var generation = 0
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
        catalogGenre = ""
        // 切源时把本地筛选归零：目标源未必有 paymentType/isFinished，带着旧条件会静默筛空
        payFilter = .all
        finishFilter = .all
        sawPayField = false
        sawFinishField = false
        treeFailed = false
        categoryId = 0
        templateIndex = -1
        presetIndex = -1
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
            break
        }
    }

    /// 回到分类网格（「‹ 全部分类」/ 结束搜索）：不选任何分类，书单清空、在途请求作废。
    /// 树 / 站点分类 / 类型词还在就直接显示网格，不重新拉
    func showGrid() {
        if sourceId == "kuwo" { mode = .keywordPresets }
        categoryId = 0
        keyword = ""
        catalogGenre = ""
        templateIndex = -1
        presetIndex = -1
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
        sawPayField = false
        sawFinishField = false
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

    /// 酷我分类：走真实 classifyId 分页（total/maxPage 可信），不再用搜索词条顶替。
    func loadKuwoCategory(_ name: String) async {
        guard let id = Self.kuwoClassify[name] else { return }
        mode = .ximalayaCategories
        categoryId = id
        categoryName = name
        keyword = ""
        catalogGenre = ""
        await loadAlbums(reset: true)
    }

    /// 喜马拉雅：分类下的专辑，一页一页取（接口上限 50 页）
    /// 当前书单是离线快照铺的：实时第一页回来后要整批换掉，不留旧数据。
    private var seededFromCatalog = false

    func loadAlbums(reset: Bool) async {
        guard mode == .ximalayaCategories, categoryId != 0 else { return }
        if reset {
            generation += 1
            page = 0
            books = []
            hint = ""
            reachedEnd = false
            moreFailed = false
            loading = true
            loadingMore = false
        }
        // [catalog] 离线快照先铺首屏：实时接口要过同源 1 次/秒的闸，这里立刻有 60 本可看。
        // [G 审查建议] 快照不区分排序：切「最新更新」时先看到一批热门顺序的书，
        // 接口回来才替换；更糟的是接口失败时快照留在屏上并显示「就这些了」。
        // 所以只有「首次进入该分类 + 综合排序」才用快照。
        if reset, sourceId.hasPrefix("ximalaya"), sort == .hot, books.isEmpty {
            let seedBooks = CatalogStore.albums(categoryId: categoryId)
            if !seedBooks.isEmpty {
                books = seedBooks
                noteFilterFields(seedBooks)
                loading = false
                seededFromCatalog = true
            }
        }
        // 续页的 loadingMore 由调用方（loadMore）置位和复位
        let gen = generation
        let next = page + 1
        let id = categoryId
        let order = sort
        // 酷我有真正的分类分页接口（total/maxPage 都可信）；喜马保持旧路径
        let got = await SharedBridge.categoryAlbums(sourceId: sourceId, categoryId: id, page: next, sort: order.rawValue)
        guard gen == generation else { return }
        loading = false
        loadingMore = false
        // 引擎失败时回的是「空页且 maxPage=0」；真翻到底的空页 maxPage = 上一页页码。两者要分开说
        if got.maxPage <= 0 {
            if !reset, !books.isEmpty {
                // 续页失败：不是「就这些了」，不置 reachedEnd、不写 hint，页脚给「重试」
                moreFailed = true
                return
            }
            // [G 审查建议] 失败时不置 reachedEnd：否则屏上的快照会被当成「这个分类就这些」，
            // 用户以为分类只有 60 本。改成给重试入口。
            if books.isEmpty {
                reachedEnd = true
                hint = "这个分类暂时取不到，请检查网络后换个分类再试。"
            } else {
                moreFailed = true
                hint = "实时数据没取到，下面是离线目录；点「重试」再取一次。"
            }
            return
        }
        // fresh 要在分支外算：下面的 reachedEnd 还要用它判断「这一页是不是全是重复」。
        let fresh = got.books.filter { b in
            !books.contains(where: { $0.bookUrl == b.bookUrl })
        }
        if seededFromCatalog, next == 1 {
            // 实时第一页到了：整批替换离线快照，不把旧数据混进新列表
            books = got.books
            seededFromCatalog = false
        } else {
            books = books + fresh
        }
        page = next
        noteFilterFields(books)
        reachedEnd = got.maxPage <= next || (fresh.isEmpty && !seededFromCatalog)
        if books.isEmpty {
            hint = "这个分类暂时没有书，换一个分类试试。"
        }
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

    func loadPreset(_ kw: String, reset: Bool) async {
        presetIndex = KeywordPresets.genres.firstIndex(of: kw) ?? -1
        await runSearch(kw, isPreset: true, reset: reset)
    }

    /// 细分题材：按题材词在当前源里搜（和搜索框同一条路径，分页/续页不变）。
    /// 不做成「关键词 chip」是因为用户明确要的是详细分类，不是几个搜索词。
    func loadGenre(_ kw: String) async {
        let word = kw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        // 酷我：题材名命中真实分类 id 时走分类分页，不再用搜索词条（只有 10 本）
        if sourceId == "kuwo", Self.kuwoClassify[word] != nil {
            await loadKuwoCategory(word)
            return
        }
        catalogGenre = word
        categoryId = 0
        templateIndex = -1
        presetIndex = -1
        await runSearch(word, isPreset: false, reset: true)
    }

    /// 在当前源里按关键词搜
    func search(_ text: String) async {
        let kw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty, !sourceId.isEmpty else { return }
        // 自由搜索覆盖掉之前点的细分题材，标题/返回条不再挂着旧题材
        catalogGenre = ""
        await runSearch(kw, isPreset: false, reset: true)
    }

    /// 细分标签入口：和搜索框同一条路径（search），分页 / 续页逻辑不变
    func runSearch(keyword: String) async {
        await search(keyword)
    }

    /// 细分标签的「全部」：清掉搜索词，回到当前分类的专辑。
    /// 不走 exitSearch —— 那个在页签里会回第一个分类；用户从「娱乐 → 影视」点「全部」应该还在娱乐
    func exitSubGenre() async {
        guard !keyword.isEmpty, mode == .ximalayaCategories, categoryId != 0 else { return }
        await selectCategory(categoryId)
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
        let fresh = SharedBridge.cards(from: r).filter { b in
            !books.contains(where: { $0.bookUrl == b.bookUrl })
        }
        books = books + fresh
        page = next
        reachedEnd = fresh.isEmpty || Int(r.maxPage) <= next
        if books.isEmpty {
            hint = "「\(sourceName)」里没搜到「\(kw)」。换个源或换个词。"
        }
    }

    /// 滚到底：按当前的浏览方式续页。
    /// 请求放进自己起的任务里，不挂在页脚哨兵的 .task 上（理由见 FeedModel.loadMore）。
    func loadMore() {
        // moreFailed：续页失败后由页脚「重试」按钮走 retryMore，哨兵不再自动续
        guard !books.isEmpty, !loading, !loadingMore, !reachedEnd, !moreFailed else { return }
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
            guard let kw = currentPreset else { return }
            await loadPreset(kw, reset: false)
        }
    }

    /// 结束搜索：回到搜索前所在的地方 —— 从某个分类里搜的回那个分类，从网格搜的回网格
    func exitSearch() async {
        guard !keyword.isEmpty else { return }
        // 酷我分类借用了 ximalayaCategories 模式，但 tree 为空：结束搜索应回到当前分类，
        // 不能去拉喜马的树（否则整页空白，review task-42 P1）。
        if sourceId == "kuwo", categoryId != 0 {
            keyword = ""
            catalogGenre = ""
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
            if let kw = currentPreset {
                await loadPreset(kw, reset: true)
            } else {
                showGrid()
            }
        }
    }
}
