import SwiftUI

/// 分类（2026-11-29 重做）：按源浏览各自的分类。
///
/// 以前这一页是把「有声书」的搜索结果当分类 —— 21 本、永远不换，看不出分类的意义。
/// 现在：顶部一行源（启用且能浏览的源）→ 三列大分类图标网格 → 点进分类看三列小书卡，滚到底自动翻页。
///   · 喜马拉雅：官方 18 个分类 + 综合/最新更新/播放最多 排序（真 sort 参数）
///     + 本地筛选（付费/完结，只筛已加载页）+ 分页（50 页）
///   · 模板站：站点自己的分类
///   · 其它原生源（酷我/B站/蜻蜓/网易云）：没有分类接口，用类型词当分类
/// 默认选主页源；在这里切换只影响本页，不改主页源。
/// 分类页签：只负责自带 NavigationStack，页面本体在 CategoryPage。
/// 发现页「看更多」要把同一个页面嵌进它自己的 NavigationStack，NavigationStack 包在页面里就会套两层、推不进去。
struct CategoryView: View {
    var body: some View {
        NavigationStack {
            CategoryPage()
        }
    }
}

/// 分类页本体（不含 NavigationStack，必须放在某个 NavigationStack 里用）。
///
/// 两种用法：① 分类页签 CategoryView 包一层 NavigationStack；② 发现页「看更多」传 focusCategoryId —— 嵌入模式，
/// 打开后直接定位到那个喜马拉雅官方分类。嵌入模式不读写页签记忆 lastSourceId、不处理书架待办关键词、
/// 不响应 browseSearchKeyword：那些只属于分类页签。
struct CategoryPage: View {
    var focusCategoryId: Int64 = 0      // > 0：打开后直接定位到这个分类
    var focusSourceId: String = ""      // 配合 focusCategoryId；空 = 用默认选源逻辑
    var pageTitle: String = ""          // 非空用作 navigationTitle

    @AppStorage("lastSourceId") private var lastSourceId: String = ""
    @State private var sources: [SharedBridge.SourceItem] = []
    @State private var selectedId = ""
    @State private var searchText = ""
    /// 源表是否已经从后台加载完（首帧为 false，显示骨架而不是「源全关了」）
    @State private var sourcesLoaded = false
    /// 搜索框焦点：提交/清空后主动收起键盘（自定义搜索框没有 .searchable 的自动行为）
    @FocusState private var searchFocused: Bool
    @StateObject private var model = CategoryModel()
    /// 嵌入模式里用户切到了别的源：标题不能再挂着原来那个分类名
    @State private var leftFocusSource = false
    /// 分类页默认显示细分题材目录；这个开关切到官方 18 类（按官方分类翻页/排序）
    @State private var showOfficialGrid = false
    /// 筛选区展开状态（需求 3：默认展开，可收起）
    @State private var filtersExpanded = true

    /// 嵌入模式 = 被发现页「看更多」打开，指定了要定位的分类
    private var isEmbedded: Bool { focusCategoryId > 0 }

    /// 只列「已启用」的源。启用集合与「源管理」共用同一份（Storage/SourceSettings.swift）。
    /// 2026-11-30：细分题材目录对每个源都可用（点题材 = 在该源搜索），所以不再要求
    /// 源自己带官方分类树；否则只勾酷我/B站/模板站时，分类页会显示「没有分类列表」。
    private var enabledSources: [SharedBridge.SourceItem] {
        let on = SourceSettings.enabled
        // 一期白名单再挡一道（SourceSettings.enabled 已过滤过）：防止以后有人改回「全显示」
        // 时模板站又从分类页冒出来。放开源收窄只需改 SourceSettings.phaseOne。
        return sources.filter { on.contains($0.id) && $0.search && SourceSettings.isPhaseOne($0.id) }
    }

    /// 已启用的源总数（区分「一个都没勾」和「勾了但没有分类树」）
    private var enabledCount: Int {
        SourceSettings.enabled.count
    }

    /// 书单三列固定 88 宽（对齐摸鱼：容器 328、内边距 16、列间距 16）；iPad 不放大，靠居中留白
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: GridPosterCard.columnSpacing), count: 3)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 搜索框常驻滚动区外：LazyVStack 会回收离屏子视图，滚到 142 格深处
            // TextField 被回收会掉键盘/丢焦点（review-swift-a J1）
            searchBar
                .padding(.top, 8)
                .padding(.bottom, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.titleGap) {
                    if !sourcesLoaded {
                    // 源表在后台构造（5 原生 + 32 模板站），首帧先给骨架：
                    // 以前这里是同步 allSources()，而且空数组会让「源全关了」闪一下
                    sourceSkeleton
                } else if enabledSources.isEmpty {
                    // 区分两种空：一个源都没勾（真要去开源），和勾了源但它们没有分类树
                    //（模板站现在 category=false，只勾模板站时会命中这个分支）。
                    if enabledCount == 0 {
                        Text("源全关了。去「我的 → 书源管理」重新勾选至少一个。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Layout.hPadding)
                    } else {
                        Text("当前已启用的源都没有分类列表，去「书源管理」勾一个喜马拉雅。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Layout.hPadding)
                    }
                } else {
                    if enabledSources.count > 1 { sourceChips }
                    if model.keyword.isEmpty {
                        if model.onGrid {
                            // 默认看细分题材目录（140+ 个，像摸鱼/飞鸟那样按分区铺开）；
                            // 「官方分类」按钮切到官方 18 类网格，用于按官方分类翻页/排序。
                            if showOfficialGrid {
                                officialGridSection
                            } else {
                                genreCatalogSection
                            }
                        } else {
                            listHeader
                            if model.mode == .ximalayaCategories {
                                // 二级细分：官方树只有一层，细分 = 按标签词搜；只给有映射的分类显示
                                if !subTags.isEmpty {
                                    subGenreChips
                                }
                                // T2：筛选（v2）/ 排序（search）二选一，只给喜马。
                                // 酷我没有这两套接口，摆出来就是假按钮（回归D R2）。
                                if model.sourceId == "ximalaya" {
                                    categoryToolsBar
                                }
                            }
                            content
                        }
                    } else if !model.catalogGenre.isEmpty {
                        // 细分题材搜索：显示返回条 + 题材名，用户得知道自己在看「玄幻」而不是一堆散书
                        listHeader
                        content
                    } else if subTags.contains(model.keyword) {
                        // 细分标签搜索中：头部照留着（用户得知道自己在哪个分类里筛），排序条藏（搜索结果没排序）。
                        // 不显示「结束搜索」条：「全部」就是它，而且回的是当前分类。
                        // 严格按「keyword 为空才显示」的话，点一下标签这行就没了，「全部」永远点不到
                        listHeader
                        subGenreChips
                        content
                    } else {
                        // 自由词搜索：直接看书单（keyword 非空不显示分类网格）
                        endSearchBar
                        content
                    }
                }
                // 【2026-12-06 F1】底部留白交给 BottomDock 的 safeAreaInset 预留（条高 + 间隙），
                // 这里不再手写 90pt —— 那会和预留叠成双倍空白。
            }
                .padding(.top, 8)
            }
            // 换题材/换源/回网格时重建滚动视图：否则从 142 格深处点进去会停在结果页中段
            // 排序进 id：切排序重建滚动视图，回到第一页顶部（需求 4）
            .id(model.catalogGenre + "|" + model.keyword + "|" + String(showOfficialGrid) + "|" + selectedId
                + "|" + String(model.categoryId) + "|" + model.browseMode.rawValue
                + "|" + String(model.filterSort.rawValue) + "|" + String(model.searchSort.rawValue)
                + "|" + model.facetSignature
                + "|" + String(model.paidOnly) + "|" + String(model.finishedOnly))
        }
        .background(Color(uiColor: .systemGroupedBackground))
        // 页签固定「分类」；嵌入模式先用调用方给的标题，分类定位到之后换成真实分类名
        .navigationTitle(title)
        .onReceive(NotificationCenter.default.publisher(for: .browseSearchKeyword)) { note in
            // 书架「去别的源找」只对分类页签说话；嵌入模式是冲着 focusCategoryId 来的，不能被别的源的关键词带跑
            guard !isEmbedded else { return }
            // 书架搜索页的「去别的源找」会把关键词发到这里
            guard let kw = note.object as? String, !kw.isEmpty else { return }
            // 这里处理过了就把待办箱清掉，免得页面再次出现时 onAppear 又搜一遍
            BrowseInbox.pendingKeyword = nil
            searchText = kw
            // 还没选过源就先选（select 会同步写好 model.sourceId，search 才不会因为「没有源」被吞掉）
            if model.sourceId.isEmpty {
                if sources.isEmpty { Task { await reloadSourcesAsync() } }
                select(enabledSources.first?.id ?? "", clearSearch: false)
            }
            Task { await model.search(kw) }
        }
        .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
            // 启用集合变了：当前源被关掉就回落到第一个启用的源。
            // 不再在主线程同步 allSources()（review-swift-a S2）：缓存没热时那条路会卡满一次构造。
            Task { await reloadSourcesAsync() }
        }
        .task { await loadSourcesIfNeeded() }
        .onAppear {
            // 书架「去别的源找」：这一页第一次出现时通知已经发过了，从待办箱里取。
            // 待办只属于分类页签：嵌入模式即使页面再次出现也不碰。
            // 源表还没加载完就先留在箱子里，等 loadSourcesIfNeeded 选完源再消费。
            consumePendingKeywordIfReady()
        }
    }

    /// 标题：页签固定「分类」；嵌入模式先显示调用方给的块标题，定位到分类后换成真实分类名
    private var title: String {
        if !isEmbedded || pageTitle.isEmpty || leftFocusSource {
            return "分类"
        }
        return model.categoryName.isEmpty ? pageTitle : model.categoryName
    }

    private func select(_ id: String, clearSearch: Bool = true) {
        selectedId = id
        // 默认清空：用户手动切源时搜索框不该留着上一个源的词。
        // 但书架「去别的源找」是「先设关键词再补选源」，那条路必须保留（review-swift-b Y2）。
        if clearSearch { searchText = "" }
        showOfficialGrid = false
        if isEmbedded, id != SourceSettings.normalize(focusSourceId) {
            leftFocusSource = true
        }
        // lastSourceId 是分类页签的记忆；嵌入模式只是借页面一用，不能把页签记住的源改掉
        if !isEmbedded { lastSourceId = id }
        model.selectSource(id)
    }

    private func runSearch() {
        searchFocused = false
        Task { await model.search(searchText) }
    }
    // MARK: - 源表加载（2026-12-01 冷启动提速）

    /// 源表异步加载 + 首次选源。
    /// 以前 onAppear 里同步调 SharedBridge.allSources()，第一次要构造 38 个源，
    /// 主线程直接卡住；现在先画骨架，KMP 工厂在后台线程跑完再上屏。
    @MainActor
    private func loadSourcesIfNeeded() async {
        if !sources.isEmpty {
            sourcesLoaded = true
            selectInitialSourceIfNeeded()
            consumePendingKeywordIfReady()
            return
        }
        let list = await Task.detached(priority: .userInitiated) { SharedBridge.allSources() }.value
        sources = list
        sourcesLoaded = true
        selectInitialSourceIfNeeded()
        consumePendingKeywordIfReady()
    }

    /// 通知路径专用：后台重载源表，回来后校正当前源（主线程不构造）
    @MainActor
    private func reloadSourcesAsync() async {
        let list = await Task.detached(priority: .userInitiated) { SharedBridge.allSources() }.value
        sources = list
        sourcesLoaded = true
        if !enabledSources.contains(where: { $0.id == selectedId }) {
            select(enabledSources.first?.id ?? "")
        }
    }

    /// 只在第一次（还没选源）时决定当前源：嵌入模式优先 focusSourceId，否则用页签记忆。
    private func selectInitialSourceIfNeeded() {
        guard selectedId.isEmpty, !enabledSources.isEmpty else { return }
        // 骨架期用户可能已经在搜索框里输入：选源时不能顺手清掉，选完补搜一次（review R1）
        let pending = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if isEmbedded {
            // 嵌入模式：优先用调用方指定的源（得还在启用集合里；enabledSources 已按启用集合过滤，
            // 顺带保证 id 是源表里的正式 id），不行就退到第一个启用的源。不读页签记忆。
            let want = SourceSettings.normalize(focusSourceId)
            if !want.isEmpty, enabledSources.contains(where: { $0.id == want }) {
                select(want, clearSearch: false)
            } else {
                select(enabledSources.first?.id ?? "", clearSearch: false)
            }
            // 树没到手也没关系：focusCategory 会先记下，等树回来再定位（不是喜马拉雅源时它什么都不做）
            model.focusCategory(focusCategoryId)
            return
        }
        // 上次选的源可能已被关掉；旧数据里可能还是 ximalaya-open
        let want = SourceSettings.normalize(lastSourceId)
        if enabledSources.contains(where: { $0.id == want }) {
            select(want, clearSearch: false)
        } else {
            select(enabledSources.first?.id ?? "", clearSearch: false)
        }
        if !pending.isEmpty {
            searchText = pending
            Task { await model.search(pending) }
        }
    }

    /// 书架「去别的源找」的待办：源表还没就绪时不动它，避免把关键词吞掉
    private func consumePendingKeywordIfReady() {
        guard !isEmbedded, sourcesLoaded, let kw = BrowseInbox.pendingKeyword else { return }
        BrowseInbox.pendingKeyword = nil
        searchText = kw
        Task { await model.search(kw) }
    }

    /// 自定义搜索框（圆角 14）：系统 .searchable 是胶囊，跟下面的圆角分类卡不是一套语言。
    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextField(searchPrompt, text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .font(.subheadline)
                .focused($searchFocused)
                .onSubmit { runSearch() }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    searchFocused = false
                    Task { await model.exitSearch() }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.6)
        )
        .padding(.horizontal, Layout.hPadding)
    }

    private var searchPrompt: String {
        model.sourceName.isEmpty ? "搜书名" : "在「\(model.sourceName)」里搜书名"
    }

    /// 源表加载中的骨架：三个圆角条，和真实 chip 同尺寸，避免布局跳动
    private var sourceSkeleton: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .fill(Color.secondary.opacity(0.10))
                    .frame(width: 72, height: 32)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("正在加载书源")
    }

    // MARK: - 源 / 分类 / 排序

    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(enabledSources, id: \.id) { s in
                    chip(s.name, on: s.id == selectedId) { select(s.id) }
                }
            }
            .padding(.horizontal, Layout.hPadding)
        }
    }

    // MARK: - 分类网格 / 书单头部

    /// 网格上的一级分类：喜马拉雅官方分类树 / 模板站分类 / 类型词，统一成 CategoryTile。
    /// 按 id 去重保序：模板站分类 URL 可能重复，同 id 会出重复格子
    private var tiles: [CategoryTile] {
        let all: [CategoryTile]
        switch model.mode {
        case .ximalayaCategories:
            all = model.tree.map { node in
                // [分类优化] 离线目录里有这个分类就带封面预览和本数，首屏不用等接口
                let seed = CatalogStore.albums(categoryId: node.id)
                return CategoryTile(
                    id: String(node.id),
                    name: node.name,
                    icon: CategoryTile.icon(for: node.id, name: node.name),
                    covers: seed.prefix(3).map { $0.coverUrl },
                    count: seed.count)
            }
        case .templateCategories:
            all = model.siteCategories.map { CategoryTile(id: $0.url, name: $0.name, icon: CategoryTile.icon(for: 0, name: $0.name)) }
        case .keywordPresets:
            all = KeywordPresets.genres.map { CategoryTile(id: $0, name: $0, icon: CategoryTile.icon(for: 0, name: $0)) }
        }
        return uniqByKey(all) { $0.id }
    }

    /// 点一个分类 = 进它的书单（三种模式各走各的加载路径）
    private func openTile(_ tile: CategoryTile) {
        switch model.mode {
        case .ximalayaCategories:
            guard let id = Int64(tile.id) else { return }
            Task { await model.selectCategory(id) }
        case .templateCategories:
            guard let c = model.siteCategories.first(where: { $0.url == tile.id }) else { return }
            Task { await model.loadTemplate(c) }
        case .keywordPresets:
            // [回归D R3] 同一题材两条入口必须一个口径：
            // 142 题材目录走 loadGenre 已命中真实分类，网格这边以前还走搜索（只有 10 本）。
            if model.sourceId == "kuwo", CategoryModel.kuwoClassify[tile.id] != nil {
                Task { await model.loadKuwoCategory(tile.id) }
            } else {
                Task { await model.loadPreset(tile.id, reset: true) }
            }
        }
    }

    /// 细分题材目录：按 7 个分区铺 140+ 个题材，点一个直接在当前源搜。
    private var genreCatalogSection: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("按题材找书").font(.title2.bold())
                    Text("\(GenreCatalog.groups.reduce(0) { $0 + $1.items.count }) 个细分题材 · 点一个直接搜")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    showOfficialGrid = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2")
                        Text("官方分类")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 34)
                    .background(
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .fill(Theme.accent.opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .strokeBorder(Theme.accent.opacity(0.35), lineWidth: 0.8)
                    )
                    .padding(.vertical, 5)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换到官方分类")
            }
            .padding(.horizontal, Layout.hPadding)

            if model.treeFailed {
                // 题材目录是默认页：树失败时必须有入口，不能只把重试藏在官方网格里（review R4）
                Button("分类暂时取不到，点这里重试") {
                    Task { await model.loadTree() }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, Layout.hPadding)
            }

            ForEach(Array(GenreCatalog.groups.enumerated()), id: \.element.id) { index, group in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(group.title).font(.headline)
                        Text(group.subtitle).font(.caption2).foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text("\(group.items.count)").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, Layout.hPadding)
                    GenreTileGrid(items: group.items,
                                  tint: GenreCatalog.tints[index % GenreCatalog.tints.count]) { item in
                        Task { await model.loadGenre(item.keyword) }
                    }
                }
            }
        }
    }

    /// 官方分类网格 + 返回细分题材的入口
    private var officialGridSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                showOfficialGrid = false
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("细分题材")
                }
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, Layout.hPadding)
            }
            .buttonStyle(.plain)
            gridSection
        }
    }

    /// 分类网格：拉取中给占位；树拉取失败给重试；没分类给提示
    @ViewBuilder
    private var gridSection: some View {
        if model.loading {
            tileSkeleton
        } else if model.treeFailed && model.hint.isEmpty {
            // 有 hint 说明这次是「搜索没结果」，别拿树失败盖掉真正的提示
            Button("分类暂时取不到，点这里重试") {
                Task { await model.loadTree() }
            }
            .font(.subheadline)
            .padding(.horizontal, Layout.hPadding)
        } else if tiles.isEmpty {
            if !model.hint.isEmpty {
                Text(model.hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Layout.hPadding)
            }
        } else {
            CategoryTileGrid(tiles: tiles) { tile in
                openTile(tile)
            }
        }
    }

    /// 书单头部：返回网格一行 + 分类名大标题
    private var listHeader: some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            Button {
                // 官方分类进来的，返回到官方分类网格；细分题材进来的，返回到题材目录
                searchText = ""
                model.showGrid()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("全部分类")
                }
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, Layout.hPadding)
            }
            .buttonStyle(.plain)
            Text(model.currentCategoryName)
                .font(.title2.bold())
                .padding(.horizontal, Layout.hPadding)
            // 运营位（T3，cardId=138）：只在喜马官方的真实分类页出现。
            // categoryId == 0（模板站 / 类型词 / 搜索 / 题材搜索）整块不渲染；
            // 组件自身在空数据时高度为 0，不会留白。
            if model.mode == .ximalayaCategories, model.categoryId > 0 {
                CategoryBannerView(categoryId: model.categoryId)
                    .padding(.top, DS.Space.xs)
            }
        }
    }

    /// 网格拉取中的占位：和 CategoryTileGrid 同一套尺寸（104×84、间距 8/16、328 居中），六个方块
    private var tileSkeleton: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: CategoryTileGrid.columnSpacing), count: 3), alignment: .center, spacing: CategoryTileGrid.rowSpacing) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(Layout.skeletonFill)
                        // [2026-12-06] 真实海报是「满宽 × 78」，骨架占位同步（原来 78×78 会窄一截）
                        .frame(maxWidth: .infinity)
                        .frame(height: CategoryTileGrid.iconSize)
                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(Layout.skeletonFill).frame(width: 56, height: 12)
                }
                .frame(maxWidth: .infinity, minHeight: CategoryTileGrid.tileHeight)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(Color.secondary.opacity(0.06))
                )
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity)
    }

    /// 当前分类的二级细分标签；非喜马拉雅模式 / 没映射的分类为空（空 = 不显示这一行）
    private var subTags: [String] {
        guard model.mode == .ximalayaCategories, model.categoryId != 0 else { return [] }
        return SubGenreCatalog.tags(for: model.categoryId)
    }

    /// 二级细分标签行：「全部」+ 当前分类的标签词。选中态 = model.keyword 正好是那个词（「全部」= keyword 为空）
    private var subGenreChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部", on: model.keyword.isEmpty) {
                    Task { await model.exitSubGenre() }
                }
                ForEach(subTags, id: \.self) { tag in
                    chip(tag, on: model.keyword == tag) {
                        Task { await model.runSearch(keyword: tag) }
                    }
                }
            }
            .padding(.horizontal, Layout.hPadding)
        }
    }

    /// 源 / 细分标签 / 排序 / 筛选统一走设计令牌的 dsChip（task C 要求 5）：
    /// 胶囊底 + 语义色，外框补到 44 保证点按面积。
    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .dsChip(selected: on)
                .frame(minHeight: DS.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - T2 筛选 / 排序工具条

    /// 两种模式互斥：筛选 = v2（排序只有 综合/播放最多），排序 = search（筛选只有 完结/付费）。
    /// 当前模式不支持的维度直接不渲染 —— 绝不出现点了没反应的按钮。
    private var categoryToolsBar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                Text("方式")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(width: 64, alignment: .leading)
                ForEach(CategoryBrowseMode.allCases) { m in
                    Button {
                        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                            model.setBrowseMode(m)
                        }
                    } label: {
                        Text(m.label)
                            .lineLimit(1)
                            .dsChip(selected: model.browseMode == m)
                            .frame(minHeight: DS.hitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.browseMode == m ? AccessibilityTraits.isSelected : [])
                }
                Spacer(minLength: 0)
                if model.hasActiveFilter {
                    Button("清除") {
                        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                            model.clearFiltersAndReload()
                        }
                    }
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.primary)
                    .frame(minHeight: DS.hitTarget)
                    .accessibilityLabel("清除筛选")
                }
            }
            if model.browseMode == .filter {
                filterModeRows
            } else {
                sortModeRows
            }
        }
        .padding(.horizontal, DS.Space.l)
    }

    /// 筛选模式：v2 的两个排序 + 字典动态渲染的维度（同组单选、组间 AND）
    @ViewBuilder
    private var filterModeRows: some View {
        chipRow("排序", options: Array(CategoryFilterSort.allCases),
                selected: model.filterSort, label: { $0.label }) { model.setFilterSort($0) }
        if model.facetsLoading && model.facetGroups.isEmpty {
            ProgressView()
                .controlSize(.small)
                .padding(.leading, 64)
        } else if model.facetsFailed && model.facetGroups.isEmpty {
            // 字典拉不到也要说话：只转圈会让用户以为界面卡死
            Button("筛选条件取不到 · 重试") {
                model.retryFacets()
            }
            .font(DS.Font.footnote)
            .foregroundStyle(DS.Palette.primary)
            .frame(minHeight: DS.hitTarget)
            .padding(.leading, 64)
            .accessibilityLabel("重新加载筛选条件")
        }
        ForEach(model.facetGroups) { group in
            facetRow(group)
        }
    }

    /// 一组筛选：值全部来自字典接口；同组单选（再点一次取消），不同组可叠加
    private func facetRow(_ group: SharedBridge.FacetGroup) -> some View {
        HStack(spacing: DS.Space.s) {
            Text(group.title)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(1)
                .frame(width: 64, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s) {
                    ForEach(group.options, id: \.id) { opt in
                        let on = model.facetPicks[group.key] == opt.id
                        Button {
                            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                                model.toggleFacet(group: group.key, value: opt.id)
                            }
                        } label: {
                            Text(opt.label)
                                .lineLimit(1)
                                .dsChip(selected: on)
                                .frame(minHeight: DS.hitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
                    }
                }
            }
        }
    }

    /// 排序模式：search 的 6 种 sortType（热门0/综合4/播放最多3/最新发布5/口碑最高6/最近更新2）
    /// + 完结 / 付费两个单选（实测 search 只有这两个筛选参数可用）
    @ViewBuilder
    private var sortModeRows: some View {
        chipRow("排序", options: Array(CategorySearchSort.allCases),
                selected: model.searchSort, label: { $0.label }) { model.setSearchSort($0) }
        HStack(spacing: DS.Space.s) {
            Text("完结")
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(width: 64, alignment: .leading)
            toggleChip("全部", on: !model.finishedOnly) { model.setFinishedOnly(false) }
            toggleChip("完结", on: model.finishedOnly) { model.setFinishedOnly(true) }
            Spacer(minLength: 0)
        }
        HStack(spacing: DS.Space.s) {
            Text("付费")
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(width: 64, alignment: .leading)
            toggleChip("全部", on: !model.paidOnly) { model.setPaidOnly(false) }
            toggleChip("付费", on: model.paidOnly) { model.setPaidOnly(true) }
            Spacer(minLength: 0)
        }
    }

    /// 一行「维度名 + 横向滚动 chip」
    private func chipRow<T: Identifiable>(
        _ title: String, options: [T], selected: T,
        label: @escaping (T) -> String, onSelect: @escaping (T) -> Void
    ) -> some View where T.ID: Hashable {
        HStack(spacing: DS.Space.s) {
            Text(title)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(width: 64, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s) {
                    ForEach(options) { opt in
                        let on = selected.id == opt.id
                        Button {
                            guard !on else { return }
                            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { onSelect(opt) }
                        } label: {
                            Text(label(opt))
                                .lineLimit(1)
                                .dsChip(selected: on)
                                .frame(minHeight: DS.hitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
                    }
                }
            }
        }
    }

    /// 单选开关 chip（全部 / 具体值）
    private func toggleChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .dsChip(selected: on)
                .frame(minHeight: DS.hitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
    }

    private var endSearchBar: some View {
        Button {
            searchText = ""
            Task { await model.exitSearch() }
        } label: {
            Label("结束搜索，回到分类", systemImage: "xmark.circle")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, Layout.hPadding)
    }

    // MARK: - 书单

    @ViewBuilder
    private var content: some View {
        if model.loading {
            gridSkeleton
        } else if !model.books.isEmpty || model.hasActiveFilter {
            // 有书就先给书：树拉取失败（treeFailed）之后用户在搜索框里搜到了结果，不能被「分类暂时取不到」挡住。
            // 筛选筛空时也进 bookGrid：那里有「当前筛选下没有符合条件的专辑 + 清除筛选」的出口
            bookGrid
        } else if model.moreFailed && model.books.isEmpty {
            // 首屏列表就失败（不是树失败）：给整页重试，和页脚同一条路径
            Button("加载失败，点这里重试") {
                Task { await model.retryFirstPage() }
            }
            .font(DS.Font.subheadline)
            .frame(minHeight: DS.hitTarget)
            .padding(.horizontal, Layout.hPadding)
        } else if model.treeFailed {
            Button("分类暂时取不到，点这里重试") {
                Task { await model.loadTree() }
            }
            .font(.subheadline)
            .padding(.horizontal, Layout.hPadding)
        } else if !model.hint.isEmpty {
            Text(model.hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Layout.hPadding)
        }
    }

    /// 书单本体：已加载计数 + 三列小卡 + 页脚
    private var bookGrid: some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            Text(listMetaText)
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .padding(.horizontal, DS.Space.l)
            if model.books.isEmpty, model.hasActiveFilter {
                // 服务端筛选筛空：说清是筛选条件的问题，并给清除入口
                VStack(spacing: DS.Space.s) {
                    Text("当前筛选下没有符合条件的专辑")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button("清除筛选") {
                        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { model.clearFiltersAndReload() }
                    }
                    .font(DS.Font.footnote.weight(.semibold))
                    .foregroundStyle(DS.Palette.primary)
                    .frame(minHeight: DS.hitTarget)
                    .accessibilityLabel("清除筛选")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, DS.Space.l)
            } else {
                LazyVGrid(columns: columns, alignment: .center, spacing: Layout.sectionSpacing) {
                    ForEach(model.books, id: \.bookUrl) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: card.sourceId.isEmpty ? model.sourceId : card.sourceId)
                        } label: {
                            GridPosterCard(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.hPadding)
                .frame(maxWidth: .infinity)
            }
            listFooter
        }
    }

    /// 书单副标题：当前模式 / 排序 / 生效筛选 + 已加载数（条件必须反映在书单上）
    private var listMetaText: String {
        let loaded = "已加载 \(model.books.count) 本"
        // 排序/筛选只在喜马分类书单里存在；搜索页不写，免得让人以为搜索结果也能排
        guard model.mode == .ximalayaCategories, model.sourceId == "ximalaya",
              model.keyword.isEmpty else { return loaded }
        var parts: [String] = []
        if model.browseMode == .filter {
            parts.append("筛选")
            parts.append(model.filterSort.label)
        } else {
            parts.append("排序")
            parts.append(model.searchSort.label)
        }
        parts.append(contentsOf: model.activeFilterLabels)
        return parts.joined(separator: " · ") + " · " + loaded
    }

    /// 页脚：加载中 / 到底了；其余情况是一个哨兵，一出现就翻下一页
    @ViewBuilder
    private var listFooter: some View {
        Group {
            if model.loadingMore {
                ProgressView("加载中…")
            } else if model.moreFailed {
                // 失败 ≠ 到底：给重试，不给「就这些了」。
                // 首屏就失败（books 为空）时走整页重取，续页失败走 retryMore —— 后者不会推进 page
                Button("加载失败，点这里重试") {
                    if model.books.isEmpty {
                        Task { await model.retryFirstPage() }
                    } else {
                        model.retryMore()
                    }
                }
                .font(DS.Font.footnote)
                .frame(minHeight: DS.hitTarget)
            } else if model.capped {
                // H1：被分页上限截断 ≠ 真的到底。这一支必须在 reachedEnd 之前，
                // 否则 capped（此时 hasMore=false）会被「就这些了」吃掉
                Text("更多内容请用搜索")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
            } else if model.reachedEnd && !model.books.isEmpty {
                // L1：空结果/空态由内容区说明，这里不要再来一句「就这些了」
                Text("就这些了")
                    .font(DS.Font.caption)
                    .foregroundStyle(.tertiary)
            } else if !model.books.isEmpty {
                Color.clear.frame(height: 1).task(id: model.books.count) {
                    model.loadMore()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var gridSkeleton: some View {
        LazyVGrid(columns: columns, spacing: Layout.sectionSpacing) {
            ForEach(0..<9, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: Layout.radiusImage)
                        .fill(Layout.skeletonFill)
                        .aspectRatio(0.72, contentMode: .fit)
                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(Layout.skeletonFill).frame(height: 12)
                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(Layout.skeletonFill).frame(width: 60, height: 10)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("正在加载")
    }
}

/// 书单行（搜索结果页等列表用）
struct BookRow: View {
    let card: SharedBridge.BookCard
    let sourceId: String

    var body: some View {
        NavigationLink {
            AlbumView(card: card, sourceId: sourceId)
        } label: {
            HStack(spacing: 12) {
                CoverImage(card.coverUrl)
                    .frame(width: 52, height: 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text(card.title).font(.body).lineLimit(2)
                    if !card.author.isEmpty {
                        Text(card.author).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        if card.trackCount > 0 {
                            Text("\(card.trackCount) 集").font(.caption2).foregroundStyle(.secondary)
                        }
                        if card.playCount > 0 {
                            Text(CountFmt.play(card.playCount) + " 播放").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

/// 章节列表
struct EpisodeListView: View {
    let card: SharedBridge.BookCard
    let sourceId: String

    @State private var episodes: [SharedBridge.EpisodeRow] = []
    @State private var loading = true
    @State private var errorText: String = ""

    var body: some View {
        Group {
            if loading {
                ProgressView("读取章节…")
            } else if !errorText.isEmpty {
                ContentUnavailableView("读不到章节", systemImage: "exclamationmark.triangle", description: Text(errorText))
            } else {
                // P1-4：模板站的 index 是 1,2,3… 连续整数且可能重复，
                // 用 url 当 id（每集播放页地址唯一），追加加载不会撞 key。
                List(episodes, id: \.url) { ep in
                    Button {
                        play(ep)
                    } label: {
                        HStack {
                            Text("\(ep.index).").font(.caption).foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                            Text(ep.title).lineLimit(1)
                            Spacer()
                            if ep.durationMs > 0 {
                                Text(fmt(ep.durationMs)).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(card.title)
        .task { await load() }
    }

    private func load() async {
        guard let detail = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl) else {
            await MainActor.run {
                errorText = "这个源暂时取不到章节"
                loading = false
            }
            return
        }
        await MainActor.run {
            episodes = SharedBridge.rows(from: detail)
            loading = false
        }
    }

    private func play(_ ep: SharedBridge.EpisodeRow) {
        Player.shared.playEpisode(ep, book: card, sourceId: sourceId, episodes: episodes)
    }

    private func fmt(_ ms: Int64) -> String {
        let s = ms / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
