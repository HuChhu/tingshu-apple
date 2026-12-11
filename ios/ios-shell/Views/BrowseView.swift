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
/// 打开后直接定位到那个喜马拉雅官方分类。嵌入模式不读写页签记忆 lastSourceId、不处理书架待办关键词、
/// 不响应 browseSearchKeyword：那些只属于分类页签。
/// 【Z2 补】热门书库构建的全局闸：防止极短时间多次进分类页时起多个构建任务。
/// 结果幂等，只是浪费请求 —— 但 8000 个请求的浪费不能忍。
enum HotLibraryBuildGate {
    @MainActor static var isBuilding = false
}

/// 首页放大镜 → 分类页搜索态的跨 Tab 待办。
/// TabView 懒加载：Home 发通知时 CategoryPage 可能还没挂载，通知会丢。
/// 由 CategoryPage 的 onReceive（已挂载）或 onAppear（切页签后首挂载）消费；只在主线程读写。
enum BrowseSearchInbox {
    static var pending = false
}

struct CategoryPage: View {
    var focusCategoryId: Int64 = 0      // > 0：打开后直接定位到这个分类
    var focusSourceId: String = ""      // 配合 focusCategoryId；空 = 用默认选源逻辑
    var pageTitle: String = ""          // 非空用作 navigationTitle

    @AppStorage("lastSourceId") private var lastSourceId: String = ""
    @State private var sources: [SharedBridge.SourceItem] = []
    @State private var selectedId = ""
    @State private var searchText = ""
    /// 首页放大镜打开的搜索态：只有此时挂 searchBar，分类页平时没有搜索框。
    @State private var searchModeActive = false
    /// 源表是否已经从后台加载完（首帧为 false，显示骨架而不是「源全关了」）
    @State private var sourcesLoaded = false
    /// 搜索框焦点：提交/清空后主动收起键盘（自定义搜索框没有 .searchable 的自动行为）
    @FocusState private var searchFocused: Bool
    @StateObject private var model = CategoryModel()
    /// 嵌入模式里用户切到了别的源：标题不能再挂着原来那个分类名
    @State private var leftFocusSource = false
    /// 筛选抽屉（完整维度）是否弹出。筛选模式首屏只留吸顶两行，全部维度进这个 sheet。
    @State private var filterSheetPresented = false
    /// 【Z2-A】热门书库快照（来自 HotLibraryStore / LibraryDB）
    @State private var hotBooks: [SharedBridge.BookCard] = []
    /// 【读路径】热门书库来源：db = SQLite 分页读；json = 旧快照回落（行为与旧版一致）
    private enum HotBookSource: Equatable { case none, db, json }
    @State private var hotBookSource: HotBookSource = .none
    @State private var hotTotal = 0
    @State private var hotLoadingMore = false
    @State private var hotReachedEnd = true
    /// 首屏只读 60 本：与旧版渲染量一致，避免可见的布局变化（读 60 与读 200 的解码开销一样）。
    /// static：实例存储会压掉 memberwise init（private let 会让跨文件的 CategoryPage(...) 编不过）。
    private static let hotFirstScreenSize = 60
    /// 「查看全部」页每页 200：本轮不接 UI，loadMoreHotBooks 留给下一轮直接用。
    private static let hotPageSize = 200
    /// 热门书库是否已有 UI 消费者。分类页 2026-12-09 已移除热门区（用户反馈「分类页怎么会有推荐」）；
    /// 数据与读路径全部保留，但在「首页分区 / 查看全部」接上之前不启动：
    /// 1) 避免无消费者的 DB/JSON 读（DB 缺失时会整份 decode 217MB）；
    /// 2) 避免快照过期时凭空发起 ~8000 个构建请求。
    private static let hotLibraryConsumerConnected = false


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
            // 搜索框（仅首页放大镜的搜索态）挂在滚动区外：LazyVStack 会回收离屏子视图，滚到 142 格深处
            // TextField 被回收会掉键盘/丢焦点（review-swift-a J1）
            // 【2026-12-09 用户要求】分类页去掉搜索框。
            // 用户原话：「分类页面弄个搜索干嘛？搜索也搜索不出来东西」「书架那里已经有一个搜索了，
            // 这里还弄个搜索，有点多此一举。只弄一个就好了：这个搜索可以弄到首页」。
            // 分类页的职责是「选分类」—— 上面十几个分类一屏就看完，不需要滚动，也就没有搜索的必要。
            // 全网搜索统一收到首页右上角的放大镜（见 HomeView.searchButton）；
            // 只有它触发的 searchModeActive 才临时挂 searchBar，平时分类页仍然没有搜索框。
            // 书架里的搜索保留，但只管「收藏 / 最近播放」的本地过滤。
            if searchModeActive {
                searchBar
                    .padding(.top, DS.Space.s)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.titleGap, pinnedViews: [.sectionHeaders]) {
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
                    if model.keyword.isEmpty {
                        if model.onGrid {
                            // 【2026-12-09 用户反馈】分类页顶部不该出现推荐书卡片：
                            // 「你看分类里怎么会有推荐」。分类页的职责就是「选分类」，
                            // 上面压两排言情/穿越书会被当成推荐位，和分类页语义冲突。
                            // 热门书库的数据与读取路径（DB 首屏 60 / JSON 回落）全部保留，
                            // 只是不再挂在分类页；它需要一个自己的入口（首页分区或独立页），
                            // 定下来再挂，不在这里临时塞。
                            // 只保留官方分类网格（自建的「按题材找书」目录已删除）
                            gridSection
                        } else {
                            listHeader
                            if model.mode == .ximalayaCategories, model.sourceId == "ximalaya" {
                                // T2：筛选（v2）/ 排序（search）二选一，只给喜马。
                                // 酷我没有这两套接口，摆出来就是假按钮（回归D R2）。
                                // 【task-20】工具条包成 section header 吸顶：滚过「全部分类 + 分类名」之后
                                // 排序/筛选两行一直留在顶上，首屏留给书单。
                                Section {
                                    content
                                } header: {
                                    categoryToolsBar
                                }
                            } else {
                                content
                            }
                        }
                    } else {
                        // 自由词搜索：直接看书单（keyword 非空不显示分类网格）
                        endSearchBar
                        content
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
        // 【task-20】完整筛选进抽屉：筛选模式点吸顶条右侧「筛选」弹出
        .sheet(isPresented: $filterSheetPresented) { filterSheet }
        // 页签固定「分类」；嵌入模式先用调用方给的标题，分类定位到之后换成真实分类名
        .navigationTitle(title)
        // 【2026-12-09】首页放大镜 → 切到搜索态并聚焦。
        // 分类页的搜索框已从界面移除，但搜索能力本身保留在这里（多源搜索逻辑复用），
        // 由首页这一个入口驱动：进来就把搜索态打开，用户直接打字。
        .onReceive(NotificationCenter.default.publisher(for: .openGlobalSearch)) { _ in
            // 嵌入模式只借页面显示分类，不接搜索入口（同 browseSearchKeyword 的纪律）。
            guard !isEmbedded else { return }
            // onAppear 可能先消费了待办并已激活：这条迟到的通知只补焦点，不重置用户刚输入的字。
            let wasPending = BrowseSearchInbox.pending
            BrowseSearchInbox.pending = false
            CrashLog.write("UI", "open global search from home")
            if wasPending || !searchModeActive {
                activateGlobalSearch()
            } else {
                searchFocused = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .browseSearchKeyword)) { note in
            // 书架「去别的源找」只对分类页签说话；嵌入模式是冲着 focusCategoryId 来的，不能被别的源的关键词带跑
            guard !isEmbedded else { return }
            // 书架搜索页的「去别的源找」会把关键词发到这里
            guard let kw = note.object as? String, !kw.isEmpty else { return }
            // 这里处理过了就把待办箱清掉，免得页面再次出现时 onAppear 又搜一遍
            BrowseInbox.pendingKeyword = nil
            // 【P6】这条路径有两个来源：深链 tingshu://search?q=（以前完全不入历史）和书架「用其他源搜」
            // （书架已记过，靠 pushSearchHistory 的去重只把它置顶，不会多一条）。和 runSearch 同口径。
            LocalStore.pushSearchHistory(kw)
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
        .task {
            // 分类页已不展示热门书库：没有 UI 消费者前不跑（读路径与重建代码保留，入口接上后把开关置 true）。
            guard Self.hotLibraryConsumerConnected else { return }
            // 【读路径】先读 SQLite 首屏 60 本：hot_index 可能有 41 万本，整份 decode 峰值 600MB。
            // DB 关闭 / 为空 / 读失败 → 完全回落旧 JSON 全量路径；是否需要重建也由实际来源决定。
            let needsRebuild = await loadHotLibraryFirstScreen()
            guard needsRebuild else { return }
            // 【Z2 补】并发去重：极短时间内多次进分类页时，只允许一个构建任务在跑
            guard !HotLibraryBuildGate.isBuilding else { return }
            HotLibraryBuildGate.isBuilding = true
            // utility 优先级 + detached：不占首屏的线程，也不阻塞 UI
            Task.detached(priority: .utility) {
                let built = await SharedBridge.buildHotLibrary(categoryId: 3, topN: 60)
                if !built.isEmpty {
                    HotLibraryStore.save(built)
                    // 双写：JSON 已落盘后再入队写 SQLite；串行队列 + 失败只记 CrashLog。
                    // topicId 传 nil：HotLibrarySnapshot 只有 schemaVersion/builtAt/books，没有题材字段。
                    LibraryDBWriter.save(built, topicId: nil)
                }
                // 本次会话不立刻读库（写入还在串行队列排队）：只留首屏 60 在内存，
                // 渲染与旧版一致（prefix 60），下次冷启动才走 DB 首屏。
                let firstPage = Array(built.prefix(60))
                await MainActor.run {
                    // 闸必须在主线程放：detached 线程直接写 @MainActor 的 build gate 属于跨线程访问。
                    HotLibraryBuildGate.isBuilding = false
                    if !built.isEmpty {
                        hotBooks = firstPage
                        hotBookSource = .json
                        hotReachedEnd = true
                    }
                }
            }
        }
        .onAppear {
            // 首页放大镜的跨 Tab 待办：发通知时这一页可能还没挂载，切页签后在这里补消费。
            // 嵌入模式只借页面显示分类，不接搜索入口。
            if BrowseSearchInbox.pending, !isEmbedded {
                BrowseSearchInbox.pending = false
                activateGlobalSearch()
            }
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
        if isEmbedded, id != SourceSettings.normalize(focusSourceId) {
            leftFocusSource = true
        }
        // lastSourceId 是分类页签的记忆；嵌入模式只是借页面一用，不能把页签记住的源改掉
        if !isEmbedded { lastSourceId = id }
        model.selectSource(id)
    }

    private func runSearch() {
        let kw = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        // 【P6 2026-12-11】首页放大镜是冷启动后最常用的搜索入口，以前只有书架入口写历史
        // （ShelfView.beginSearch），搜索历史长期只有半份。和书架保持一致：先记词、再发请求。
        // LocalStore.pushSearchHistory 自带 trim / 空词跳过 / 去重置顶 / 12 条截断，同一个词重搜不会多写一条。
        LocalStore.pushSearchHistory(kw)
        searchFocused = false
        Task { await model.search(kw) }
    }

    /// 首页放大镜：挂搜索框 + 聚焦。
    /// 旧实现只延迟 0.15s 设 FocusState，但 searchBar 当时根本没挂载（TextField 不在树里），
    /// focus 是空操作。现在先把 searchModeActive 置真让框进树，再在挂载后补两次焦点
    /// （Tab 切换动画期间第一次可能被系统丢掉）。
    @MainActor
    private func activateGlobalSearch() {
        searchModeActive = true
        searchText = ""
        searchFocused = false
        Task { @MainActor in
            // 先回分类网格：showSearchEntry() 只清 keyword/books，不改只读的 onGrid；
            // 用户之前停在某个分类时，不 showGrid 会看到「分类标题 + 空书单」而不是搜索入口背景。
            model.showGrid()
            await model.showSearchEntry()
            try? await Task.sleep(nanoseconds: 120_000_000)
            if searchModeActive { searchFocused = true }
            try? await Task.sleep(nanoseconds: 230_000_000)
            if searchModeActive && !searchFocused { searchFocused = true }
        }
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
    /// 只在首页放大镜触发的 searchModeActive 状态挂载；分类页平时不显示搜索框。
    private var searchBar: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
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
                        // 【无障碍 2026-12-09】视觉仍是 32pt、布局零影响，热区 32→44。
                        // 左右不居中扩：左只留 2pt（再多就压到 TextField 右缘，点输入框会误触清空），
                        // 右边扩 10pt（落在行的 trailing padding 里，不抢别的元素）。
                        .padding(.top, 6).padding(.bottom, 6)
                        .padding(.leading, 2).padding(.trailing, 10)
                        .contentShape(Rectangle())
                        .padding(.top, -6).padding(.bottom, -6)
                        .padding(.leading, -2).padding(.trailing, -10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
                // 【1.4】取消/清空按钮「滑入」而不是闪现：位移 + 淡入，删除只淡出。
                // 减弱动态效果由 adaptiveNonNil 统一降级成 150ms 淡入淡出。
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity)
                        .animation(DS.Motion.adaptiveNonNil(.easeIn(duration: 0.22).delay(0.06))),
                    removal: .opacity.animation(DS.Motion.adaptiveNonNil(.easeOut(duration: 0.12)))))
            }
            if searchModeActive {
                Button("取消") {
                    searchModeActive = false
                    searchText = ""
                    searchFocused = false
                    model.showGrid()
                }
                .font(.subheadline)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .buttonStyle(.plain)
                .frame(minHeight: DS.hitTarget)
                .accessibilityLabel("取消搜索")
            }
        }
        // 驱动上面那个按钮的进出场：由「搜索框空/非空」这一个状态切换
        .animation(DSCrossfade.driver, value: searchText.isEmpty)
        .padding(.horizontal, DS.Space.m)
        .frame(height: DS.Glass.Row.md)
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
        HStack(spacing: DS.Space.s) {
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

    /// 【Z2-A / 读路径】热门书库区块。
    /// - 当前未挂任何页面：分类页 2026-12-09 已移除（见 body 里的用户反馈注释），留待独立入口。
    /// - 数据源：db = LibraryDB 首屏 60 本；json = 旧快照回落（整份已在内存）
    /// - 渲染数量固定 prefix 60：与旧版一致（板块长度、布局位置都不变）
    /// - 本轮不挂续页哨兵：热门区无限加载是新交互，留给「查看全部」页
    /// - 只在有内容时出现：空 → 完全不留痕迹（不显示空态、不占位）
    /// - 不显示任何「N 本」计数（用户明确不要）
    @ViewBuilder
    private var hotLibrarySection: some View {
        if !hotBooks.isEmpty {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                Text("热门书库")
                    .font(DS.Font.title)
                    .padding(.horizontal, Layout.hPadding)
                LazyVGrid(columns: columns, spacing: Layout.sectionSpacing) {
                    ForEach(hotBooks.prefix(60), id: \.stableId) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: card.sourceId.isEmpty ? model.sourceId : card.sourceId)
                        } label: {
                            GridPosterCard(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Layout.hPadding)
            }
        }
    }

    // MARK: - 热门书库读路径（首屏 60；全量页 200 留给「查看全部」）

    /// 冷启动：先试 SQLite 首屏 60；DB 关闭/为空/读失败 → 旧 JSON 全量。
    /// - Returns: 是否需要后台重建（DB 路径看 meta.snapshot.at，JSON 路径看 builtAt）
    @MainActor
    private func loadHotLibraryFirstScreen() async -> Bool {
        guard StorageFlags.libraryDBWrite else {
            CrashLog.write("DB", "hot first screen fallback json (flag off)")
            return await loadHotLibraryFromJSON()
        }
        // 首次安装根本没有库文件：不 open、不 migrate，直接旧路径（体验与旧版一致）。
        guard LibraryDB.databaseFileExists else {
            CrashLog.write("DB", "hot first screen fallback json (db not created)")
            return await loadHotLibraryFromJSON()
        }

        let total: Int? = await Task.detached(priority: .utility) {
            try? LibraryDB.count(topicId: nil)
        }.value

        guard let total = total, total > 0 else {
            CrashLog.write("DB", "hot first screen fallback json (db empty)")
            return await loadHotLibraryFromJSON()
        }

        guard let first = await readHotPage(offset: 0, limit: Self.hotFirstScreenSize), !first.isEmpty else {
            CrashLog.write("DB", "hot first screen fallback json (db unreadable)")
            return await loadHotLibraryFromJSON()
        }

        let builtAt: String? = await Task.detached(priority: .utility) {
            try? LibraryDB.meta(key: "snapshot.at")
        }.value

        hotBooks = first
        hotBookSource = .db
        hotTotal = total
        hotReachedEnd = first.count >= total
        CrashLog.write("DB", "hot first screen from db=\(first.count)")
        return hotSnapshotNeedsRebuild(builtAt)
    }

    /// 旧路径：整份 JSON decode。只用于回滚（flag off）与 DB 不可用/损坏。
    ///
    /// 【2026-12-09】decode 挪到后台线程：hot_index.json 装 41 万本 ≈ 217MB，
    /// 在主线程 decode 会冻结数秒（用户感知为「点开分类就卡死」）。
    /// 函数因此改成 async，状态赋值仍在 @MainActor（await 之后）。
    @MainActor
    private func loadHotLibraryFromJSON() async -> Bool {
        let snap = await Task.detached(priority: .utility) { HotLibraryStore.load() }.value
        hotBooks = snap?.books ?? []
        hotBookSource = .json
        hotReachedEnd = true
        guard let snap = snap else { return true }
        // 与 DB 路径同口径：系统时间被调回时 builtAt 会落在「未来」，按坏时间戳重建，
        // 否则 age 为负、缓存永远不过期。
        let age = Date().timeIntervalSince(snap.builtAt)
        if age < -3600 { return true }
        return age > 7 * 24 * 3600
    }

    /// 读一页（limit 由调用方定：首屏 60 / 全量页 200）；nil = 读失败（调用方回落 JSON）。
    private func readHotPage(offset: Int, limit: Int) async -> [SharedBridge.BookCard]? {
        return await Task.detached(priority: .utility) { () -> [SharedBridge.BookCard]? in
            do {
                return try LibraryDB.books(topicId: nil, limit: limit, offset: offset)
            } catch {
                CrashLog.write("DB", "hot read failed offset=\(offset): \(error)", level: .warn)
                return nil
            }
        }.value
    }

    /// 【未挂 UI，留给「查看全部」页】按 offset 再读 200 本；读失败/空页 → 回落 JSON 全量。
    /// 本轮热门区块只渲染 prefix 60，不调用它（避免把热门区变成无限加载的新交互）。
    @MainActor
    private func loadMoreHotBooks() async {
        guard hotBookSource == .db, !hotLoadingMore, !hotReachedEnd else { return }
        hotLoadingMore = true
        let offset = hotBooks.count
        let page = await readHotPage(offset: offset, limit: Self.hotPageSize)
        hotLoadingMore = false

        guard let page = page else {
            CrashLog.write("DB", "hot page fallback json (db read failed) offset=\(offset)")
            _ = await loadHotLibraryFromJSON()
            return
        }
        if page.isEmpty {
            if hotBooks.count >= hotTotal {
                hotReachedEnd = true
            } else {
                CrashLog.write("DB", "hot page fallback json (db page empty) offset=\(offset)")
                _ = await loadHotLibraryFromJSON()
            }
            return
        }
        hotBooks.append(contentsOf: page)
        if hotBooks.count >= hotTotal || page.count < Self.hotPageSize {
            hotReachedEnd = true
        }
    }

    /// DB 快照的年龄（meta 里存 epoch 秒）；缺 meta/格式坏 → 当作过期，重建一次。
    /// 用户把系统时间调回过去时，epoch 会落在「未来」；按坏时间戳处理，
    /// 否则 age 永远为负、快照会被判定「未过期」卡死。
    private func hotSnapshotNeedsRebuild(_ builtAt: String?) -> Bool {
        guard let builtAt = builtAt, let epoch = Double(builtAt) else { return true }
        let age = Date().timeIntervalSince1970 - epoch
        if age < -3600 { return true }
        return age > 7 * 24 * 3600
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
                        .fill(Color.secondary.opacity(0.06))
                )
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity)
    }

    // MARK: - L1 玻璃控件（规范 §2.1–2.3；LG1 的 DS.Glass 到位后把这里换成令牌即可）

    /// 分段控件的滑动透镜（切模式时在选中项后面滑过去）
    @Namespace private var modeLens

    /// L1 玻璃 chip：未选中 = 材质 + 顶部高光 + 上下渐亮描边；选中 = 主色实心（文字 onPrimary）。
    /// 高度 40（规范 §4 的 md 行高），外补 2pt 到 44 触控；同一行所有 chip 高度一致。
    /// 当前分类的二级细分标签；非喜马拉雅模式 / 没映射的分类为空（空 = 不显示这一行）
    /// 源 / 细分标签统一走 L1 玻璃 chip（规范 §2.1–2.3）：未选中是材质玻璃、选中是主色实心，
    /// 行高 40 + 外补 2pt 到 44 触控；行名（L0 文字）不加玻璃。
    /// 未选中 chip 的胶囊底：底 / 散射 / 描边 / 顶部高光全部取自 DS.Glass，本地不再有任何玻璃配方。
    /// 数值与之前逐项一致（fill 0.22/0.04、edge 0.55/0.08、specular 1pt/内缩 8）。
    @ViewBuilder
    private func chipBackground(selected: Bool) -> some View {
        if selected {
            Capsule(style: .continuous).fill(DS.Palette.primary)
        } else {
            ZStack {
                Capsule(style: .continuous).fill(DS.Glass.blur(.control))
                Capsule(style: .continuous).fill(DS.Glass.fill(material: .control))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(DS.Glass.edge(for: DS.Radius.full), lineWidth: 1)
            }
            .overlay(alignment: .top) {
                DS.Glass.specular(for: DS.Radius.full)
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

    /// 「排序 / 筛选」玻璃分段控件（规范 §9 的 lens 手法）：外层 L2 玻璃托底，
    /// 选中项后面一块 L1 玻璃透镜用 matchedGeometryEffect 滑过去 —— L2 包 L1，不算玻璃套玻璃。
    private var modeSegmented: some View {
        HStack(spacing: DS.Space.xs) {
            ForEach(CategoryBrowseMode.allCases) { m in
                let on = model.browseMode == m
                Button {
                    withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                        model.setBrowseMode(m)
                    }
                } label: {
                    Text(m.label)
                        .font(DS.Font.caption.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
                        .lineLimit(1)
                        .padding(.horizontal, DS.Space.l)
                        .frame(height: DS.Glass.Row.md)
                        .background {
                            if on {
                                // 选中项后面的玻璃透镜（L1）：同样只由 DS.Glass 组合，切模式时滑过去
                                ZStack {
                                    Capsule(style: .continuous).fill(DS.Glass.blur(.control))
                                    Capsule(style: .continuous).fill(DS.Glass.fill(material: .control))
                                }
                                .overlay {
                                    Capsule(style: .continuous)
                                        .strokeBorder(DS.Glass.edge(for: DS.Radius.full), lineWidth: 1)
                                }
                                .overlay(alignment: .top) {
                                    DS.Glass.specular(for: DS.Radius.full)
                                }
                                .matchedGeometryEffect(id: "browse-mode-lens", in: modeLens)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
            }
        }
        // 规范 §5：玻璃与玻璃之间 ≥8。这里是 L2 托底的内边距，也就是透镜（玻璃）到托底边缘的间隙，4 不够。
        // 40 透镜 + 8×2 = 56 托底，能放下，所以用 8 而不是退让的 6。
        .padding(DS.Space.s)
        // L2 托底（L2 > L1 透镜，不算玻璃套玻璃）：只用 DS.Glass 的材质 / 散射 / 描边，不加高光避免抢透镜
        .background {
            ZStack {
                Capsule(style: .continuous).fill(DS.Glass.blur(.container))
                Capsule(style: .continuous).fill(DS.Glass.fill(material: .container))
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(DS.Glass.edge(for: DS.Radius.full), lineWidth: 1)
            }
        }
        .animation(DS.Motion.adaptive(DS.Motion.smooth), value: model.browseMode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("筛选或排序方式")
    }

    /// 分类书单的工具条（section header，吸顶）。
    /// 两种模式互斥：筛选 = v2（排序只有 热门/播放最多），排序 = search（筛选只有 完结/付费）。
    /// 当前模式不支持的维度直接不渲染 —— 绝不出现点了没反应的按钮。
    /// 【task-20】筛选模式压成两行（排序三选一 + 筛选按钮 / 最热二级细分），完整维度进 filterSheet；
    /// 排序模式一行不多，保持原样。
    private var categoryToolsBar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            if model.browseMode == .filter {
                compactSortRow
                quickFacetRow
            } else {
                HStack(spacing: DS.Space.s) {
                    Text("方式")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .frame(width: 64, alignment: .leading)
                    modeSegmented
                    Spacer(minLength: 0)
                    if model.hasActiveFilter {
                        Button("清除") {
                            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                                model.clearFiltersAndReload()
                            }
                        }
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.primary)
                        // 视觉高度跟同行对齐（40），热区靠上下各 2pt 补到 44
                        .frame(height: DS.Glass.Row.md)
                        .padding(.vertical, DS.Space.xxs)
                        .contentShape(Rectangle())
                        .accessibilityLabel("清除筛选")
                    }
                }
                sortModeRows
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 吸顶后书单从它下面滚过去：底色必须不透明，否则两行 chip 会和书卡叠在一起
        .background(DS.Palette.surfaceDim)
    }

    /// 吸顶条第一行：排序三选一（综合 / 最新 / 最热）+ 右侧「筛选」按钮。
    /// 三个口径都落在现有模型状态上，没有新状态：
    ///   最热 = 筛选模式（v2）的热门序，进分类的默认口径；
    ///   综合 / 最新 = 排序模式（search）的「综合 / 最新发布」—— v2 只有 热门 / 播放最多 两个排序，
    ///   这两个只能走 search，点它们会切到排序模式（模型既有规则：切模式清掉另一侧的筛选）。
    private var compactSortRow: some View {
        HStack(spacing: DS.Space.s) {
            chip("综合", on: false) { quickSort(.comprehensive) }
                .accessibilityLabel("按综合排序")
            chip("最新", on: false) { quickSort(.newest) }
                .accessibilityLabel("按最新排序")
            chip("最热", on: model.filterSort == .hot) { quickSort(.hottest) }
                .accessibilityLabel("按最热排序")
            Spacer(minLength: 0)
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

    /// 快捷排序的三个口径
    private enum QuickSort {
        case hottest, comprehensive, newest
    }

    /// 快捷排序：跨模式时先切模式再设排序（两个 setter 各自会重取，generation 会把先发的那个丢掉）
    private func quickSort(_ which: QuickSort) {
        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
            switch which {
            case .hottest:
                if model.browseMode != .filter { model.setBrowseMode(.filter) }
                model.setFilterSort(.hot)
            case .comprehensive:
                if model.browseMode != .sort { model.setBrowseMode(.sort) }
                model.setSearchSort(.hot)
            case .newest:
                if model.browseMode != .sort { model.setBrowseMode(.sort) }
                model.setSearchSort(.newest)
            }
        }
    }

    /// 「筛选」按钮上的激活数：字典选中数 + 付费 + 完结（与 model.hasActiveFilter 同一套口径）
    private var activeFilterCount: Int {
        model.facetPicks.count + (model.paidOnly ? 1 : 0) + (model.finishedOnly ? 1 : 0)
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

    /// 吸顶条第二行：最热的前 8 个二级细分，横向单行。
    /// 选中态与抽屉里同一行一致（同一个 wireGroup），点击走 model.toggleFacet。
    @ViewBuilder
    private var quickFacetRow: some View {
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
    }

    /// 筛选抽屉：筛选模式的全部维度（排序行 + 字典所有组），底部「重置 / 完成」。
    /// 付费 / 完结在筛选模式下来自字典组（cat3 的 132 是否付费 / 131 是否完本），由 facetRow 渲染；
    /// model.paidOnly / finishedOnly 是排序模式（search）的参数，v2 请求不带，这里不放同名开关。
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

    /// 筛选模式：v2 的两个排序 + 字典动态渲染的维度（同组单选、组间 AND）
    @ViewBuilder
    private var filterModeRows: some View {
        chipRow("排序", options: Array(CategoryFilterSort.allCases),
                selected: model.filterSort, label: { $0.label }) { model.setFilterSort($0) }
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
                            chipLabel(label(opt), selected: on)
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

    private var endSearchBar: some View {
        Button {
            searchText = ""
            searchModeActive = false
            Task { await model.exitSearch() }
        } label: {
            Label("结束搜索，回到分类", systemImage: "xmark.circle")
                .font(.subheadline)
                .frame(minHeight: 44)
        }
        .padding(.horizontal, Layout.hPadding)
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
