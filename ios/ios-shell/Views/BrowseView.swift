import SwiftUI

/// 分类（2026-11-29 重做）：按源浏览各自的分类。
///
/// 以前这一页是把「有声书」的搜索结果当分类 —— 21 本、永远不换，看不出分类的意义。
/// 现在：顶部一行源（启用且能浏览的源）→ 三列大分类图标网格 → 点进分类看三列小书卡，滚到底自动翻页。
///   · 喜马拉雅：官方 18 个分类 + 热门/最新/播放最多 排序 + 分页（50 页）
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
    @StateObject private var model = CategoryModel()
    /// 嵌入模式里用户切到了别的源：标题不能再挂着原来那个分类名
    @State private var leftFocusSource = false

    /// 嵌入模式 = 被发现页「看更多」打开，指定了要定位的分类
    private var isEmbedded: Bool { focusCategoryId > 0 }

    /// 只列「已启用」的源。启用集合与「源管理」共用同一份（Storage/SourceSettings.swift）。
    private var enabledSources: [SharedBridge.SourceItem] {
        let on = SourceSettings.enabled
        return sources.filter { on.contains($0.id) && $0.category }
    }

    /// 书单三列固定 88 宽（对齐摸鱼：容器 328、内边距 16、列间距 16）；iPad 不放大，靠居中留白
    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(GridPosterCard.width), spacing: GridPosterCard.columnSpacing), count: 3)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Layout.titleGap) {
                if enabledSources.isEmpty {
                    Text("源全关了。去「我的 → 书源管理」重新勾选至少一个。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Layout.hPadding)
                } else {
                    sourceChips
                    if model.keyword.isEmpty {
                        if model.onGrid {
                            // 进源先看大分类网格，点分类才进书单
                            gridSection
                        } else {
                            listHeader
                            if model.mode == .ximalayaCategories {
                                // 二级细分：官方树只有一层，细分 = 按标签词搜；只给有映射的分类显示
                                if !subTags.isEmpty {
                                    subGenreChips
                                }
                                sortBar
                            }
                            content
                        }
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
                // 底部留白要盖过迷你条 overlay（56 + 6）+ 安全区基线 16 + 12 = 90，否则最后一行 / 页脚被盖住
                Color.clear.frame(height: Layout.miniBarHeight + Layout.miniBarGap + Layout.dockBaseline + 12)
            }
            .padding(.top, 8)
        }
        // 页签固定「分类」；嵌入模式先用调用方给的标题，分类定位到之后换成真实分类名
        .navigationTitle(title)
        .searchable(text: $searchText, prompt: "在「\(model.sourceName)」里搜书名")
        .onSubmit(of: .search) { runSearch() }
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
                if sources.isEmpty { sources = SharedBridge.allSources() }
                select(enabledSources.first?.id ?? "")
            }
            Task { await model.search(kw) }
        }
        .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
            // 启用集合变了：当前源被关掉就回落到第一个启用的源
            sources = SharedBridge.allSources()
            if !enabledSources.contains(where: { $0.id == selectedId }) {
                select(enabledSources.first?.id ?? "")
            }
        }
        .onAppear {
            if sources.isEmpty { sources = SharedBridge.allSources() }
            if selectedId.isEmpty {
                if isEmbedded {
                    // 嵌入模式：优先用调用方指定的源（得还在启用集合里；enabledSources 已按启用集合过滤，
                    // 顺带保证 id 是源表里的正式 id），不行就退到第一个启用的源。不读页签记忆。
                    let want = SourceSettings.normalize(focusSourceId)
                    if !want.isEmpty, enabledSources.contains(where: { $0.id == want }) {
                        select(want)
                    } else {
                        select(enabledSources.first?.id ?? "")
                    }
                    // 树没到手也没关系：focusCategory 会先记下，等树回来再定位（不是喜马拉雅源时它什么都不做）
                    model.focusCategory(focusCategoryId)
                    return
                }
                // 上次选的源可能已被关掉；旧数据里可能还是 ximalaya-open
                let want = SourceSettings.normalize(lastSourceId)
                if enabledSources.contains(where: { $0.id == want }) {
                    select(want)
                } else {
                    select(enabledSources.first?.id ?? "")
                }
            }
            // 书架「去别的源找」：这一页第一次出现时通知已经发过了，从待办箱里取。
            // 待办只属于分类页签：嵌入模式即使页面再次出现也不碰（上面的嵌入分支只在首次选源时走到）
            if !isEmbedded, let kw = BrowseInbox.pendingKeyword {
                BrowseInbox.pendingKeyword = nil
                searchText = kw
                Task { await model.search(kw) }
            }
        }
        .onChange(of: model.sort) { _, _ in
            Task { await model.loadAlbums(reset: true) }
        }
    }

    /// 标题：页签固定「分类」；嵌入模式先显示调用方给的块标题，定位到分类后换成真实分类名
    private var title: String {
        if !isEmbedded || pageTitle.isEmpty || leftFocusSource {
            return "分类"
        }
        return model.categoryName.isEmpty ? pageTitle : model.categoryName
    }

    private func select(_ id: String) {
        selectedId = id
        if isEmbedded, id != SourceSettings.normalize(focusSourceId) {
            leftFocusSource = true
        }
        // lastSourceId 是分类页签的记忆；嵌入模式只是借页面一用，不能把页签记住的源改掉
        if !isEmbedded { lastSourceId = id }
        model.selectSource(id)
    }

    private func runSearch() {
        Task { await model.search(searchText) }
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
            all = model.tree.map { CategoryTile(id: String($0.id), name: $0.name, icon: CategoryTile.icon(for: $0.id, name: $0.name)) }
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
            Task { await model.loadPreset(tile.id, reset: true) }
        }
    }

    /// 分类网格：拉取中给占位；树拉取失败给重试；没分类给提示
    @ViewBuilder
    private var gridSection: some View {
        if model.loading {
            tileSkeleton
        } else if model.treeFailed {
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
        }
    }

    /// 网格拉取中的占位：和 CategoryTileGrid 同一套尺寸（104×84、间距 8/16、328 居中），六个方块
    private var tileSkeleton: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(CategoryTileGrid.tileWidth), spacing: CategoryTileGrid.columnSpacing), count: 3), alignment: .center, spacing: CategoryTileGrid.rowSpacing) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: Layout.radiusImage)
                        .fill(Layout.skeletonFill)
                        .frame(width: CategoryTileGrid.iconSize, height: CategoryTileGrid.iconSize)
                    RoundedRectangle(cornerRadius: 4).fill(Layout.skeletonFill).frame(width: 56, height: 12)
                }
                .frame(width: CategoryTileGrid.tileWidth, height: CategoryTileGrid.tileHeight)
            }
        }
        .frame(maxWidth: CategoryTileGrid.contentWidth)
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

    /// 胶囊按钮：字号 .subheadline（原 .footnote 太小），点按高度 ≥ 44
    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .frame(minHeight: 44)
        }
        .buttonStyle(.bordered)
        .tint(on ? Theme.accent : Color.secondary)
        .font(.subheadline)
    }

    private var sortBar: some View {
        Picker("排序", selection: $model.sort) {
            ForEach(CategorySort.allCases) { s in
                Text(s.label).tag(s)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, Layout.hPadding)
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
        } else if !model.books.isEmpty {
            // 有书就先给书：树拉取失败（treeFailed）之后用户在搜索框里搜到了结果，不能被「分类暂时取不到」挡住
            bookGrid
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
            Text("已加载 \(model.books.count) 本")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Layout.hPadding)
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
            // 内层 16：328 容器扣掉两边 = 296，正好 3*88 + 2*16；容器居中；外层再留 16 和页面其它内容对齐
            .padding(.horizontal, Layout.hPadding)
            .frame(maxWidth: GridPosterCard.containerWidth)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Layout.hPadding)
            listFooter
        }
    }

    /// 页脚：加载中 / 到底了；其余情况是一个哨兵，一出现就翻下一页
    @ViewBuilder
    private var listFooter: some View {
        Group {
            if model.loadingMore {
                ProgressView("加载中…")
            } else if model.moreFailed {
                // 续页失败 ≠ 到底：给重试，不给「就这些了」
                Button("加载失败，点这里重试") { model.retryMore() }
                    .font(.footnote)
            } else if model.reachedEnd {
                Text("就这些了")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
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
                    RoundedRectangle(cornerRadius: 4).fill(Layout.skeletonFill).frame(height: 12)
                    RoundedRectangle(cornerRadius: 4).fill(Layout.skeletonFill).frame(width: 60, height: 10)
                }
                .frame(width: GridPosterCard.width)
            }
        }
        // 和书单网格同一套容器：内层 16 → 328 居中 → 外层 16
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: GridPosterCard.containerWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Layout.hPadding)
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
