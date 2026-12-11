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
    /// 深链接进来的专辑（W3）：收到通知后 push 到 AlbumView
    @State private var deepLinkAlbum: DeepLinkAlbum?

    var body: some View {
        NavigationStack {
            CategoryPage()
                .navigationDestination(item: $deepLinkAlbum) { target in
                    AlbumView(card: target.card, sourceId: target.sourceId)
                }
        }
        // Y2：Tab 根不透明底（CategoryPage 内部还有一层，这里兜住转场）
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: DeepLinkRouter.openAlbum)) { note in
            if let target = note.object as? DeepLinkAlbum { deepLinkAlbum = target }
        }
    }
}

/// 分类页本体（不含 NavigationStack，必须放在某个 NavigationStack 里用）。
///
/// 两种用法：① 分类页签 CategoryView 包一层 NavigationStack；② 发现页「看更多」传 focusCategoryId —— 嵌入模式，
/// 打开后直接定位到那个喜马拉雅官方分类。嵌入模式不读写页签记忆 lastSourceId：那只属于分类页签。
/// 【task-30】热门书库的构建闸已随死代码删除：它只在被删掉的 .task 里用过，全仓无其它引用。

/// 【task-21】分类页的单源搜索整套已删（搜索统一到书架）：本页不再有搜索框、搜索态、关键词待办。
struct CategoryPage: View {
    var focusCategoryId: Int64 = 0      // > 0：打开后直接定位到这个分类
    var focusSourceId: String = ""      // 配合 focusCategoryId；空 = 用默认选源逻辑
    var pageTitle: String = ""          // 非空用作 navigationTitle

    @AppStorage("lastSourceId") private var lastSourceId: String = ""
    @State private var sources: [SharedBridge.SourceItem] = []
    @State private var selectedId = ""
    /// 源表是否已经从后台加载完（首帧为 false，显示骨架而不是「源全关了」）
    @State private var sourcesLoaded = false
    /// 【包 F】源表构造超过 8 秒：不再无限骨架，换成一行「源表还没准备好 · 点一下重试」
    @State private var sourcesTimedOut = false
    @StateObject private var model = CategoryModel()
    /// 【G-04】「降低透明度」：本文件唯一剩下的手写玻璃配方（未选中 chip 底）要跟着降级，
    /// 否则同一个开关下 dsGlass 控件换了底、这些手写控件没换，全 App 两套表现。
    /// 必须声明在 **CategoryPage**（这个配方在它里面）；BookRow 里那处 dynamicTypeSize 是别的视图的。
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// 【task-30】手写玻璃配方补传配色方案 / 对比度：与 DSGlassModifier.body 同一套光学参数，
    /// 否则深色模式 / 提高对比度下 chip 和全站 dsGlass 控件两套表现。
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    /// 嵌入模式里用户切到了别的源：标题不能再挂着原来那个分类名
    @State private var leftFocusSource = false
    /// 筛选抽屉（完整维度）是否弹出。首屏只留吸顶两行，全部维度进这个 sheet。
    @State private var filterSheetPresented = false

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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.titleGap, pinnedViews: [.sectionHeaders]) {
                    if !sourcesLoaded {
                    // 源表在后台构造（5 原生 + 32 模板站），首帧先给骨架：
                    // 以前这里是同步 allSources()，而且空数组会让「源全关了」闪一下。
                    // 【包 F】构造超过 8 秒就不再无限转：换一行说明 + 重试按钮。
                    if sourcesTimedOut {
                        sourcesTimeoutRow
                    } else {
                        sourceSkeleton
                    }
                } else if enabledSources.isEmpty {
                    // 区分两种空：一个源都没勾（真要去开源），和勾了源但它们没有分类树
                    //（模板站现在 category=false，只勾模板站时会命中这个分支）。
                    if enabledCount == 0 {
                        Text("源全关了。去「我的 → 书源管理」重新勾选至少一个。")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .padding(.horizontal, Layout.hPadding)
                    } else {
                        Text("当前已启用的源都没有分类列表，去「书源管理」勾一个喜马拉雅。")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .padding(.horizontal, Layout.hPadding)
                    }
                } else {
                    if enabledSources.count > 1 { sourceChips }
                    if model.onGrid {
                        // 【2026-12-09 用户反馈】分类页顶部不该出现推荐书卡片：
                        // 「你看分类里怎么会有推荐」。分类页的职责就是「选分类」，
                        // 上面压两排言情/穿越书会被当成推荐位，和分类页语义冲突。
                        // 【task-30】热门书库的读路径与死状态已从本文件删净（没有 UI 消费者）；
                        // 数据层（HotLibraryStore / LibraryDB）原样保留，等独立入口再接。
                        // 只保留官方分类网格（自建的「按题材找书」目录已删除）
                        gridSection
                    } else {
                        listHeader
                        if model.mode == .ximalayaCategories, model.sourceId == "ximalaya" {
                            // T2：筛选（v2）/ 排序（search）二选一，只给喜马。
                            // 酷我没有这两套接口，摆出来就是假按钮（回归D R2）。
                            // 【task-20】工具条包成 section header 吸顶：滚过「全部分类 + 分类名」之后
                            // 排序 / 快捷筛选两行一直留在顶上，首屏留给书单。
                            Section {
                                content
                            } header: {
                                categoryToolsBar
                            }
                        } else {
                            content
                        }
                    }
                }
                // 【2026-12-06 F1】底部留白交给 BottomDock 的 safeAreaInset 预留（条高 + 间隙），
                // 这里不再手写 90pt —— 那会和预留叠成双倍空白。
            }
                .padding(.top, DS.Space.s)
                // 【V6 中4】占位必须挂在 **ScrollView 自己** 上（挂在页面根 VStack 上不保证传播进滚动容器）
                .modifier(MiniBarSpacerModifier())
                // 【S1】滚动时交互式收起键盘（和 PlayerView 同款）：搜索框常驻滚动区外，
                // 以前只能点「取消」才收键盘
                .scrollDismissesKeyboard(.interactively)
            }
            // 换题材/换源/回网格时重建滚动视图：否则从 142 格深处点进去会停在结果页中段
            // 排序进 id：切排序重建滚动视图，回到第一页顶部（需求 4）
            // 【FLIP 2026-12-09】.id() 只留「换数据源」的维度：关键词 / 源 / 分类 / 筛选⇄排序。
            // 筛选值（facetSignature / 付费 / 完结）**不再参与 id**：以前这三个键让每次点筛选
            // 都把整个 ScrollView 连同已加载的上千个 cell 重建一遍，节点身份全丢，
            // 留在结果里的书只能「重新出现」，永远滑不起来。
            // 排序仍留在 id 里：切排序要回到第一页顶部（需求 4），那是换排序口径不是筛结果。
            .id(model.keyword + "|" + selectedId
                + "|" + String(model.categoryId) + "|" + model.browseMode.rawValue
                + "|" + String(model.filterSort.rawValue) + "|" + String(model.searchSort.rawValue))
        }
        .background(Color(uiColor: .systemGroupedBackground))
        // 【task-20】完整筛选进抽屉：点吸顶条右侧「筛选」弹出
        .sheet(isPresented: $filterSheetPresented) { filterSheet }
        // 页签固定「分类」；嵌入模式先用调用方给的标题，分类定位到之后换成真实分类名
        .navigationTitle(title)
        // 【发现页审计 P6】分类页的搜索出口：网格里没有的分类以前是死路 ——
        // 必须切回首页再点放大镜（多 2 步）。搜索统一在书架，这里直接跳过去。
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    ShelfSearchInbox.pendingOpen = true
                    TabRouter.switchTo(2)
                    NotificationCenter.default.post(name: .openGlobalSearch, object: nil)
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .accessibilityLabel("搜索")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
            // 启用集合变了：当前源被关掉就回落到第一个启用的源。
            // 不再在主线程同步 allSources()（review-swift-a S2）：缓存没热时那条路会卡满一次构造。
            Task { await reloadSourcesAsync() }
        }
        .task { await loadSourcesIfNeeded() }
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

    // MARK: - 源表加载（2026-12-01 冷启动提速）

    /// 源表异步加载 + 首次选源。
    /// 以前 onAppear 里同步调 SharedBridge.allSources()，第一次要构造 38 个源，
    /// 主线程直接卡住；现在先画骨架，KMP 工厂在后台线程跑完再上屏。
    /// 【包 F】套 8 秒超时：到点返回 nil，那条 detached 任务不取消也不等（跑完后缓存自然就绪），
    /// 页面停在「源表还没准备好 · 点一下重试」，不再永远转骨架。
    @MainActor
    private func loadSourcesIfNeeded() async {
        if !sources.isEmpty {
            sourcesLoaded = true
            sourcesTimedOut = false
            selectInitialSourceIfNeeded()
            return
        }
        guard let list = await SharedBridge.allSources(timeout: 8) else {
            sourcesTimedOut = true
            return
        }
        sources = list
        sourcesLoaded = true
        sourcesTimedOut = false
        selectInitialSourceIfNeeded()
    }

    /// 通知路径 / 重试按钮专用：后台重载源表，回来后校正当前源（主线程不构造）
    @MainActor
    private func reloadSourcesAsync() async {
        guard let list = await SharedBridge.allSources(timeout: 8) else {
            sourcesTimedOut = true
            return
        }
        sources = list
        sourcesLoaded = true
        sourcesTimedOut = false
        if !enabledSources.contains(where: { $0.id == selectedId }) {
            select(enabledSources.first?.id ?? "")
        }
    }

    /// 只在第一次（还没选源）时决定当前源：嵌入模式优先 focusSourceId，否则用页签记忆。
    private func selectInitialSourceIfNeeded() {
        guard selectedId.isEmpty, !enabledSources.isEmpty else { return }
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

    /// 源表加载中的骨架：三个圆角条，和真实 chip 同尺寸，避免布局跳动
    private var sourceSkeleton: some View {
        HStack(spacing: DS.Space.s) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .fill(DS.Palette.onSurfaceVariant.opacity(0.10))
                    .frame(width: 72, height: 32)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("正在加载书源")
    }

    /// 【包 F】源表 8 秒没构造完：整行可点（最小高度 DS.hitTarget），点一下重新要一次。
    /// 后台那条构造任务跑完后缓存自然就绪，重试通常立刻命中。
    private var sourcesTimeoutRow: some View {
        Button {
            sourcesTimedOut = false
            Task { await reloadSourcesAsync() }
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "arrow.clockwise")
                Text("源表还没准备好 · 点一下重试")
                Spacer(minLength: 0)
                Text("重试")
                    .font(DS.Font.footnote.weight(.semibold))
                    .foregroundStyle(DS.Palette.primary)
            }
            .font(.footnote)
            .foregroundStyle(DS.Palette.onSurfaceVariant)
            .frame(maxWidth: .infinity, minHeight: DS.hitTarget, alignment: .leading)
            .padding(.horizontal, Layout.hPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("源表还没准备好，重试加载书源")
    }

    // MARK: - 源 / 分类 / 排序

    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s) {
                ForEach(enabledSources, id: \.id) { s in
                    chip(s.name, on: s.id == selectedId) { select(s.id) }
                }
            }
            // [2026-12-10 滚动吸附] chips 此前自由滑动：滑到一半松手就停，chip 被屏幕边切成半截。
            // viewAligned 让它按整格停靠（iOS 17+）；scrollTargetLayout 标在 HStack 上让每个 chip 成为独立目标。
            .scrollTargetLayout()
            .padding(.horizontal, Layout.hPadding)
        }
        .scrollTargetBehavior(.viewAligned)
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
                    covers: seed.prefix(3).map { $0.coverUrl })
            }
        case .templateCategories:
            all = model.siteCategories.map { CategoryTile(id: $0.url, name: $0.name, icon: CategoryTile.icon(for: 0, name: $0.name)) }
        case .keywordPresets:
            // 自建类型词目录已删：酷我用真实 classifyId 的 15 个分类当入口；
            // 其它没有分类接口的源没有格子（走搜索框），不再拿搜索词冒充分类。
            all = model.sourceId == "kuwo"
                ? CategoryModel.kuwoCategoryOrder.map {
                    CategoryTile(id: $0, name: $0, icon: CategoryTile.icon(for: 0, name: $0))
                }
                : []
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
            // 酷我：只有真实 classifyId 的入口（kuwoClassify）；没有映射的源没有格子可点。
            if model.sourceId == "kuwo", CategoryModel.kuwoClassify[tile.id] != nil {
                Task { await model.loadKuwoCategory(tile.id) }
            }
        }
    }

    /// 官方分类网格
    private var officialGridSection: some View {
        gridSection
    }

    /// 分类网格：拉取中给占位；树拉取失败给重试；没分类给提示
    @ViewBuilder
    private var gridSection: some View {
        gridSectionBody
            .animation(DSCrossfade.driver, value: model.loading)
    }

    @ViewBuilder
    private var gridSectionBody: some View {
        if model.loading {
            tileSkeleton
                .transition(DSCrossfade.skeleton)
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
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .padding(.horizontal, Layout.hPadding)
            }
        } else {
            CategoryTileGrid(tiles: tiles) { tile in
                openTile(tile)
            }
            .transition(DSCrossfade.content)
        }
    }

    /// 书单头部：返回网格一行 + 分类名大标题
    private var listHeader: some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            Button {
                // 官方分类进来的，返回到官方分类网格；细分题材进来的，返回到题材目录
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
                VStack(spacing: DS.Space.s) {
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(Layout.skeletonFill)
                        // [2026-12-06] 真实海报是「满宽 × 78」，骨架占位同步（原来 78×78 会窄一截）
                        .frame(maxWidth: .infinity)
                        .frame(height: CategoryTileGrid.iconSize)
                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(Layout.skeletonFill).frame(width: 56, height: 12)
                }
                .frame(maxWidth: .infinity, minHeight: CategoryTileGrid.tileHeight)
                .padding(.vertical, DS.Space.s)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(DS.Palette.onSurfaceVariant.opacity(0.06))
                )
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity)
    }

    // MARK: - L1 玻璃控件（规范 §2.1–2.3；LG1 的 DS.Glass 到位后把这里换成令牌即可）

    /// L1 玻璃 chip：未选中 = 材质 + 顶部高光 + 上下渐亮描边；选中 = 主色实心（文字 onPrimary）。
    /// 高度 40（规范 §4 的 md 行高），外补 2pt 到 44 触控；同一行所有 chip 高度一致。
    /// 源 / 细分标签统一走 L1 玻璃 chip（规范 §2.1–2.3）：未选中是材质玻璃、选中是主色实心，
    /// 行高 40 + 外补 2pt 到 44 触控；行名（L0 文字）不加玻璃。
    /// 【task-30】原「模式分段」透镜 + L2 托底（玻璃叠玻璃）已删；本文件只剩这一处手写玻璃配方。
    /// 未选中 chip 的胶囊底：底 / 散射 / 描边 / 顶部高光全部取自 DS.Glass，本地不再有任何玻璃配方。
    /// 散射 / 描边 / 高光补传 colorScheme 与 colorSchemeContrast，与 DSGlassModifier.body 同一套光学参数
    /// （深色模式、提高对比度下不再和全站 dsGlass 控件割裂）。
    @ViewBuilder
    private func chipBackground(selected: Bool) -> some View {
        if selected {
            Capsule(style: .continuous).fill(DS.Palette.primary)
        } else if reduceTransparency {
            // 【G-04】「降低透明度」：手写配方也要降级成不透明语义底，
            // 否则同一个开关下 dsGlass 控件换了底、这些手写控件没换，全 App 两套表现。
            Capsule(style: .continuous).fill(DS.Palette.surface)
        } else {
            ZStack {
                Capsule(style: .continuous).fill(DS.Glass.blur(.control))
                Capsule(style: .continuous).fill(DS.Glass.fill(material: .control, scheme: colorScheme,
                                                               contrast: colorSchemeContrast))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(DS.Glass.edge(for: DS.Radius.full, scheme: colorScheme,
                                                contrast: colorSchemeContrast), lineWidth: 1)
            }
            .overlay(alignment: .top) {
                DS.Glass.specular(for: DS.Radius.full, scheme: colorScheme, contrast: colorSchemeContrast)
            }
        }
    }

    /// 单个 chip：行高 DS.Glass.Row.md（40）+ 外补 2pt = 44 触控；选中主色实心，未选中 L1 玻璃。
    private func chipLabel(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(DS.Font.caption)
            .foregroundStyle(selected ? DS.Palette.onPrimary : DS.Palette.onSurfaceVariant)
            .lineLimit(1)
            .padding(.horizontal, DS.Space.m)
            // 【P2-13 2026-12-11】height → minHeight：常规字号下文字远矮于 40，布局逐字不变；
            // 无障碍大字号下文字会长高，写死 40 会被胶囊底上下削掉半个字。
            .frame(minHeight: DS.Glass.Row.md)
            .background { chipBackground(selected: selected) }
            .contentShape(Capsule(style: .continuous))
            .padding(.vertical, DS.Space.xxs)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            chipLabel(title, selected: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - T2 筛选 / 排序工具条

    /// 吸顶条 / 抽屉共用的排序选项。【task-30】
    /// 前两个是筛选（v2）原生排序；后四个只有搜索接口有。search 自己的「热门 / 播放最多」与 v2 同名，
    /// 摆进同一行用户分不清，只保留名字不重复的四个。
    private enum SortChoice: String, CaseIterable, Identifiable {
        case hot, mostPlayed
        case comprehensive, newest, bestRated, recentlyUpdated

        var id: String { rawValue }

        /// 筛选模式（v2）摆出来的两个
        static let filterNative: [SortChoice] = [.hot, .mostPlayed]
        /// 排序模式（search）摆出来的四个
        static let searchOnly: [SortChoice] = [.comprehensive, .newest, .bestRated, .recentlyUpdated]

        var label: String {
            switch self {
            case .hot: return CategoryFilterSort.hot.label
            case .mostPlayed: return CategoryFilterSort.mostPlayed.label
            case .comprehensive: return CategorySearchSort.hot.label
            case .newest: return CategorySearchSort.newest.label
            case .bestRated: return CategorySearchSort.bestRated.label
            case .recentlyUpdated: return CategorySearchSort.recentlyUpdated.label
            }
        }

        /// 落到筛选（v2）的排序值；搜索专用项返回 nil
        var filterSort: CategoryFilterSort? {
            switch self {
            case .hot: return .hot
            case .mostPlayed: return .mostPlayed
            case .comprehensive, .newest, .bestRated, .recentlyUpdated: return nil
            }
        }

        /// 落到搜索接口的 sortType；筛选原生项返回 nil
        var searchSort: CategorySearchSort? {
            switch self {
            case .hot, .mostPlayed: return nil
            case .comprehensive: return .hot
            case .newest: return .newest
            case .bestRated: return .bestRated
            case .recentlyUpdated: return .recentlyUpdated
            }
        }
    }

    /// 当前生效的排序对应哪个选项；nil = 一个都不高亮（排序模式停在 UI 不摆的两个 search 口径上）。
    /// 抽屉里选了哪个，吸顶条第一行就亮哪个 —— 两处读的是同一份 model 状态。
    private var currentSortChoice: SortChoice? {
        if model.browseMode == .filter {
            return model.filterSort == .mostPlayed ? .mostPlayed : .hot
        }
        switch model.searchSort {
        case .hot: return .comprehensive
        case .newest: return .newest
        case .bestRated: return .bestRated
        case .recentlyUpdated: return .recentlyUpdated
        case .trending, .mostPlayed: return nil
        }
    }

    /// 选一个排序。跨模式时先切模式再设排序（两个 setter 各自会重取，generation 会把先发的那个丢掉）。
    /// 吸顶条只摆当前模式自己的选项，所以切模式只会发生在抽屉里，吸顶条上点 chip 不会清掉任何筛选。
    private func applySort(_ choice: SortChoice) {
        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
            if let s = choice.filterSort {
                if model.browseMode != .filter { model.setBrowseMode(.filter) }
                model.setFilterSort(s)
            } else if let s = choice.searchSort {
                if model.browseMode != .sort { model.setBrowseMode(.sort) }
                model.setSearchSort(s)
            }
        }
    }

    /// 一行横向滚动的排序 chip（吸顶条第一行 / 抽屉排序行共用）。selectedID 为 nil = 都不高亮。
    private func sortChoiceChips(_ choices: [SortChoice], selectedID: String?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s) {
                ForEach(choices) { c in
                    let on = c.id == selectedID
                    Button {
                        guard !on else { return }
                        applySort(c)
                    } label: {
                        chipLabel(c.label, selected: on)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
                    .accessibilityLabel("按\(c.label)排序")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }

    /// 分类书单的工具条（section header，吸顶）。【task-30】任何排序下都是同一套两行框架：
    ///   第一行 = 当前模式自己的排序 + 右侧「筛选 · N」（打开抽屉）；
    ///   第二行 = 当前模式真正生效的快捷筛选（筛选模式：字典第一组前 8 个细分；排序模式：完结 / 付费）。
    /// 吸顶条上点任何 chip 都不切模式 —— 跨模式的口径只进抽屉选（见 filterModeRows）。
    private var categoryToolsBar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            compactSortRow
            quickFacetRow
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 吸顶后书单从它下面滚过去：底色必须不透明，否则两行 chip 会和书卡叠在一起
        .background(DS.Palette.surfaceDim)
    }

    /// 吸顶条第一行：当前模式自己的排序（筛选 = 热门 / 播放最多；排序 = 综合 / 最新发布 / 口碑最高 / 最近更新）
    /// + 右侧「筛选 · N」按钮。选中态直接读 model.filterSort / model.searchSort。
    private var compactSortRow: some View {
        HStack(spacing: DS.Space.s) {
            sortChoiceChips(model.browseMode == .filter ? SortChoice.filterNative : SortChoice.searchOnly,
                            selectedID: currentSortChoice?.id)
            Button {
                filterSheetPresented = true
            } label: {
                chipLabel(activeFilterCount > 0 ? "筛选 · \(activeFilterCount)" : "筛选",
                          selected: activeFilterCount > 0)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(activeFilterCount > 0 ? "筛选，已选 \(activeFilterCount) 项" : "筛选")
        }
    }

    /// 「筛选」按钮上的激活数：按当前模式算真正生效的过滤条件。【task-30 / 包E】
    /// 筛选模式 = 字典选中数（paidOnly / finishedOnly 在 v2 请求里不带，不算）；
    /// 排序模式 = 完结 / 付费两枚开关（字典值在 search 接口上不生效，不算）——
    /// 原先两种模式都只数 facetPicks，排序模式下勾了「完结 / 付费」仍显示未选中的「筛选」。
    private var activeFilterCount: Int {
        model.browseMode == .filter
            ? model.facetPicks.count
            : (model.finishedOnly ? 1 : 0) + (model.paidOnly ? 1 : 0)
    }

    /// 吸顶条第二行的数据源：字典第一组的 options，按原顺序取前 8 个。
    /// 第一组是多行组时（cat3 小说分类：options 为空，题材在 subGroups 的各行里）退到第一行（男频）的 options。
    private var quickFacetSource: (wireGroup: Int64, options: [(id: Int64, label: String)])? {
        guard let group = model.facetGroups.first else { return nil }
        if !group.options.isEmpty {
            return (group.key, Array(group.options.prefix(8)))
        }
        guard let sub = group.subGroups.first else { return nil }
        return (CategoryModel.metadatasGroup(forSubGroup: sub.key), Array(sub.options.prefix(8)))
    }

    /// 吸顶条第二行：当前模式真正生效的快捷筛选，横向单行。【task-30】
    /// 筛选模式 = 字典第一组的前 8 个二级细分（选中态与抽屉里同一行一致，点击走 model.toggleFacet）；
    /// 排序模式 = 完结 / 付费（search 的两个筛选参数；字典值在 search 接口上不生效，不摆假按钮）。
    @ViewBuilder
    private var quickFacetRow: some View {
        if model.browseMode == .filter {
            if let source = quickFacetSource, !source.options.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Space.s) {
                        ForEach(source.options, id: \.id) { opt in
                            let on = model.facetPicks[source.wireGroup] == opt.id
                            Button {
                                withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                                    model.toggleFacet(group: source.wireGroup, value: opt.id)
                                }
                            } label: {
                                chipLabel(opt.label, selected: on)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
            }
        } else {
            HStack(spacing: DS.Space.s) {
                toggleChip("完结", on: model.finishedOnly) { model.setFinishedOnly(!model.finishedOnly) }
                toggleChip("付费", on: model.paidOnly) { model.setPaidOnly(!model.paidOnly) }
                Spacer(minLength: 0)
            }
        }
    }

    /// 筛选抽屉：全部维度（排序 6 个口径单选 + 当前模式生效的筛选），底部「重置 / 完成」。
    /// 付费 / 完结在筛选模式下来自字典组（cat3 的 132 是否付费 / 131 是否完本），由 facetRow 渲染；
    /// model.paidOnly / finishedOnly 是排序模式（search）的参数，v2 请求不带，筛选模式下不摆同名开关。
    private var filterSheet: some View {
        VStack(spacing: 0) {
            HStack {
                Text("筛选")
                    .font(DS.Font.headline)
                    .foregroundStyle(DS.Palette.onSurface)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.m)

            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    filterModeRows
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.l)
                .padding(.bottom, DS.Space.l)
            }

            HStack(spacing: DS.Space.m) {
                Button {
                    withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                        model.clearFiltersAndReload()
                    }
                } label: {
                    Text("重置")
                        .font(DS.Font.title)
                        .foregroundStyle(DS.Palette.primary)
                        .frame(maxWidth: .infinity, minHeight: DS.hitTarget)
                        .background(Capsule(style: .continuous).fill(DS.Palette.primaryContainer))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("重置筛选")

                Button {
                    filterSheetPresented = false
                } label: {
                    Text("完成")
                        .font(DS.Font.title)
                        .foregroundStyle(DS.Palette.onPrimary)
                        .frame(maxWidth: .infinity, minHeight: DS.hitTarget)
                        .background(Capsule(style: .continuous).fill(DS.Palette.primary))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("完成筛选")
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.vertical, DS.Space.m)
        }
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.surfaceDim)
        .presentationCornerRadius(DS.Radius.xl)
    }

    /// 抽屉排序行下面的一行说明：跨模式选排序会清掉另一侧的筛选（接口互斥），先说清楚再让点。
    private var sortModeHint: String {
        model.browseMode == .filter
            ? "选「综合 / 最新发布 / 口碑最高 / 最近更新」会改用搜索排序，并清空已选筛选条件。"
            : "选「热门 / 播放最多」会回到筛选排序，并清空完结 / 付费。"
    }

    /// 抽屉里的全部维度：排序一行（6 个口径单选）+ 当前模式真正生效的筛选。【task-30】
    /// 筛选模式：字典动态渲染的维度（同组单选、组间 AND）；
    /// 排序模式：完结 / 付费两个单选（字典值在 search 接口上不生效，不摆假按钮）。
    /// 跨模式的排序只在这里选：选后模型清掉另一侧的筛选，所以排序行下面跟一行说明。
    @ViewBuilder
    private var filterModeRows: some View {
        HStack(spacing: DS.Space.s) {
            Text("排序")
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(width: 64, alignment: .leading)
            sortChoiceChips(SortChoice.allCases, selectedID: currentSortChoice?.id)
        }
        Text(sortModeHint)
            .font(DS.Font.caption)
            .foregroundStyle(DS.Palette.onSurfaceVariant)
            .padding(.leading, 64)  // 结构对齐（行名/缩进），非尺度档位
        if model.browseMode == .filter {
            if model.facetsLoading && model.facetGroups.isEmpty {
                ProgressView()
                    .controlSize(.small)
                    .padding(.leading, 64)  // 结构对齐（行名/缩进），非尺度档位
            } else if model.facetsFailed && model.facetGroups.isEmpty {
                // 字典拉不到也要说话：只转圈会让用户以为界面卡死
                Button("筛选条件取不到 · 重试") {
                    model.retryFacets()
                }
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.primary)
                .frame(minHeight: DS.hitTarget)
                .padding(.leading, 64)  // 结构对齐（行名/缩进），非尺度档位
                .accessibilityLabel("重新加载筛选条件")
            }
            ForEach(model.facetGroups) { group in
                facetRow(group)
            }
        } else {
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
    }

    /// 一组筛选：值全部来自字典接口；同行单选（再点一次取消），不同行可叠加（AND）。
    /// 多行组（官方「小说分类」的男频/情节/恋爱/角色/风格/背景 × 男女频 = 12 行）逐行渲染，
    /// 行名 64pt + 横向 chips；单层组仍是一行。
    @ViewBuilder
    private func facetRow(_ group: SharedBridge.FacetGroup) -> some View {
        if group.subGroups.isEmpty {
            facetChipsRow(title: group.title, options: group.options, wireGroup: group.key)
        } else {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(group.title)
                    .font(DS.Font.footnote.weight(.semibold))
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .padding(.leading, 64)  // 结构对齐（行名/缩进），非尺度档位
                ForEach(group.subGroups) { sub in
                    // 男频/女频两行都写 11510:<题材id>；其余行用行自己的 key（见 metadatasGroup）
                    facetChipsRow(title: sub.title, options: sub.options,
                                  wireGroup: CategoryModel.metadatasGroup(forSubGroup: sub.key))
                }
            }
            .padding(.top, DS.Space.xxs)
        }
    }

    /// 一行「行名(64pt) + 横向滚动 chips」；wireGroup = 该行对应到 metadatas 的组 id
    private func facetChipsRow(title: String,
                               options: [(id: Int64, label: String)],
                               wireGroup: Int64) -> some View {
        HStack(spacing: DS.Space.s) {
            Text(title)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(1)
                .frame(width: 64, alignment: .leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s) {
                    ForEach(options, id: \.id) { opt in
                        let on = model.facetPicks[wireGroup] == opt.id
                        Button {
                            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                                model.toggleFacet(group: wireGroup, value: opt.id)
                            }
                        } label: {
                            chipLabel(opt.label, selected: on)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
        }
    }

    /// 单选开关 chip（全部 / 具体值）
    private func toggleChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            chipLabel(title, selected: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - 书单

    /// 内容区：骨架 ↔ 书单 ↔ 空态之间的切换统一由 `model.loading` 驱动。
    /// 首屏骨架走 DSCrossfade.skeleton（0.42s，先淡出后淡入），不硬切。
    @ViewBuilder
    private var content: some View {
        contentBody
            .animation(DSCrossfade.driver, value: model.loading)
    }

    @ViewBuilder
    private var contentBody: some View {
        if model.loading {
            gridSkeleton
                .transition(DSCrossfade.skeleton)
        } else if !model.books.isEmpty || model.hasActiveFilter {
            // 有书就先给书：树拉取失败（treeFailed）之后用户在搜索框里搜到了结果，不能被「分类暂时取不到」挡住。
            // 筛选筛空时也进 bookGrid：那里有「当前筛选下没有符合条件的专辑 + 清除筛选」的出口
            bookGrid
                .transition(DSCrossfade.content)
        } else if model.moreFailed && model.books.isEmpty {
            // 首屏列表就失败（不是树失败）：给整页重试，和页脚同一条路径
            Button("加载失败了，点这里重试") {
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
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .padding(.horizontal, Layout.hPadding)
        }
    }

    /// 书单本体：已加载计数 + 三列小卡 + 页脚
    private var bookGrid: some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            // 【Y3】空串不渲染，否则会留一条空白行
            if !listMetaText.isEmpty {
                Text(listMetaText)
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .padding(.horizontal, DS.Space.l)
            }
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
                    // 【Q2 性能】id 用 albumId（Int64）而不是 bookUrl 长字符串：2000 本时每次 diff 都要哈希整段 URL
                    ForEach(model.books, id: \.stableId) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: card.sourceId.isEmpty ? model.sourceId : card.sourceId)
                        } label: {
                            GridPosterCard(card: card)
                        }
                        .buttonStyle(.plain)
                        // 【FLIP】留在结果里的书：同一个 cell 身份让它按布局插值滑到新位置；
                        // 被筛掉的走 row 的淡出（旧内容先走，不和新内容同起同止）。
                        .transition(DSCrossfade.row)
                    }
                }
                // 【2026-12-08 性能】列表追加一页时，把新页最靠前的封面提前塞进 Kingfisher 缓存：
                // LazyVGrid 没有 prefetchDataSource，等 cell 出现才开始下载必然「先白一片再冒图」。
                .onChange(of: model.books.count) { oldCount, newCount in
                    // 只在**追加**时预取；换源/筛选会重置成更小的数，要挡掉
                    guard newCount > oldCount else { return }
                    CoverPrefetcher.shared.prefetchNewlyAppended(model.books, from: oldCount)
                }
                // 【FLIP 2026-12-09】结果集一变就动画：留下的书按 identity 插值从原位滑到新位
                // （等价 FLIP 的 Last→First 位移），被筛掉的走 DSCrossfade.row 的淡出。
                // 签名只取 count + 首尾 id（O(1)）——2100 本时不能每次 body 都拼整串 stableId。
                // 驱动值用 reloadToken（只在换分类/筛选/排序时 +1）：
                // 以前用 booksSignature（count + 首尾 id），翻页追加也会变 → 每翻一页整屏重放淡入。
                .animation(DSCrossfade.driver, value: model.reloadToken)
                .padding(.horizontal, Layout.hPadding)
                .frame(maxWidth: .infinity)
            }
            listFooter
        }
    }

    // 【2026-12-09 删除】原来这里有个 booksSignature（count + 首尾 id）当 FLIP 的驱动值。
    // 问题：翻页追加时 count 和 last 都会变 → 每翻一页整屏重放一次淡入。
    // 已换成 model.reloadToken（只在换分类/筛选/排序时 +1）。

    /// 书单副标题：当前模式 / 排序 / 生效筛选。
    /// 【Y3 用户要求】不显示「已加载 N 本」—— 用户知道站内有几十万本，
    /// 只看到几千只会觉得被砍过；显示计数只会放大这种落差，所以整段去掉。
    private var listMetaText: String {
        // 排序/筛选只在喜马分类书单里存在；搜索页不写，免得让人以为搜索结果也能排
        guard model.mode == .ximalayaCategories, model.sourceId == "ximalaya",
              model.keyword.isEmpty else { return "" }
        var parts: [String] = []
        if model.browseMode == .filter {
            parts.append("筛选")
            parts.append(model.filterSort.label)
        } else {
            parts.append("排序")
            parts.append(model.searchSort.label)
        }
        parts.append(contentsOf: model.activeFilterLabels)
        return parts.joined(separator: " · ")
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
                Button("加载失败了，点这里重试") {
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
                // Q2：撞服务端深度上限时要说清「已加载多少」，不能只丢一句提示
                Text("更多内容请用搜索")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
            } else if model.stalled {
                // 【T1】连续 3 页没有新内容：说清楚，别让用户以为「就这些了」
                Text("连续几页没有新内容了，换个筛选或稍后再试")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity)
            } else if model.reachedEnd && !model.books.isEmpty {
                // L1：空结果/空态由内容区说明，这里不要再来一句「就这些了」
                Text("就这些了")
                    .font(DS.Font.caption)
                    .foregroundStyle(.tertiary)
            } else if !model.books.isEmpty {
                // 【T1】id 必须带 page：整页全是重复时 books.count 不变，
                // 只用 count 会让哨兵不再触发 → 滑到底静默卡住。
                Color.clear.frame(height: 1).task(id: "\(model.books.count)-\(model.page)") {
                    model.loadMore()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.s)
    }

    private var gridSkeleton: some View {
        LazyVGrid(columns: columns, spacing: Layout.sectionSpacing) {
            ForEach(0..<9, id: \.self) { _ in
                VStack(alignment: .leading, spacing: DS.Space.gapBar) {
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

extension SharedBridge.BookCard {
    /// ForEach 身份：albumId 优先，为 0 时退回 bookUrl（B 站 BilibiliSource 固定 albumId=0L）。
    /// 加 "a"/"u" 前缀避免两种 id 空间混淆；同一列表里 bookUrl 为空且 albumId=0 的极端情况
    /// 仍会撞，但那是上游连唯一标识都没给，UI 无从区分。
    var stableId: String {
        albumId > 0 ? "a\(albumId)" : "u\(bookUrl)"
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
                        Text(card.author).font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                    HStack(spacing: 8) {
                        if card.trackCount > 0 {
                            Text("\(card.trackCount) 集").font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                        if card.playCount > 0 {
                            Text(CountFmt.play(card.playCount) + " 播放").font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
}

/// 章节列表
struct EpisodeListView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
                            Text("\(ep.index).").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                                .frame(width: 28, alignment: .trailing)
                            Text(ep.title)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            Spacer()
                            if ep.durationMs > 0 {
                                Text(fmt(ep.durationMs)).font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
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
        // 【2026-12-09 漏网入口】这是全仓第 6 个 playEpisode 调用点，也是唯一没带
        // showFullScreen 的：从分类页进专辑详情后点某一集，只开始播放、不进播放页。
        // 用户报「所有入口都进不了播放器」时，这条路径一直是坏的。
        Player.shared.showFullScreen = true
    }

    private func fmt(_ ms: Int64) -> String {
        let s = ms / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
