import SwiftUI

/// 书架页：「我攒的东西」都放在这一页 —— 收藏 / 最近 / 下载 / 书签 / 搜索 五个页签。
/// 搜索（多源并发，按源分组）→ 专辑 → 曲目 → 播放。
/// 下载、书签是直接嵌进来的现成页面（DownloadView / BookmarksView），这里不重写它们的行。
/// 搜索的并发、代际、分页都在 MultiSourceSearch 里，这里只管画。
struct ShelfView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var keyword = ""
    /// 搜索栏是否处于激活态（弹键盘）。只在「从首页/分类页点放大镜进来」时置 true，
    /// 不默认 true：取消后搜索栏照常收起，书架下拉一下还能再打开。
    @State private var searchPresented = false
    /// 搜索历史：没搜过时展示，点一下直接重搜
    @State private var searchHistory: [String] = []
    /// 默认落在「收藏」：用户点底栏「书架」最想看的是自己攒的书，不是空白搜索页
    @State private var mode: Mode = .favorites
    @State private var favorites: [LocalStore.Favorite] = []
    @State private var recent: [LocalStore.Recent] = []
    /// 左滑删除/取消收藏后先从这里过滤掉，落盘要等 5 秒撤销条过期。
    /// 不能直接从 favorites / recent 数组删：.favCoversUpdated、切页签、playRecent 都会 reloadLists()，
    /// 从存储重读会把还没落盘的行又画回来（BookmarksView 没有这类重读所以没这个问题）。
    @State private var removedRecentIds: Set<String> = []
    @State private var removedFavoriteIds: Set<String> = []
    /// 「清空最近播放」二次确认
    @State private var showClearRecentConfirm = false
    /// 源清单缓存：来源胶囊的类型色 / 源名查这个，不在每行里重新拉
    @State private var allSources: [SharedBridge.SourceItem] = []
    /// 当前启用的源数量（0 = 显示「没有启用的书源」）；只读 UserDefaults，不在构造时拉源清单
    @State private var enabledCount: Int = SourceSettings.enabled.count
    /// 多源聚合搜索状态机
    @StateObject private var search = MultiSourceSearch()
    /// 源筛选：nil = 全部（分组列表），否则只看这一个源。id 对应 MultiSourceSearch.SourceGroup.id
    @State private var sourceFilter: String?
    /// 已点「展开全部」的源；没在里面的默认只露前 collapsedCount 本。搜索模型不碰这个，纯视图状态
    @State private var expandedGroups: Set<String> = []
    /// 【H3】搜索结果筛选（可组合，空集 = 不筛）。只影响本次搜索的展示，不持久化。
    @State private var searchFilters: Set<SearchFilter> = []
    /// 【H3】搜索结果排序。只作用单源组内与展开后的列表，不跨源合并。
    @State private var searchSort: SearchSort = .relevance
    /// 【H3】筛选用的三张集合：一次性读盘，避免每行各查一遍 LocalStore / DownloadManager。
    @State private var favoriteUrls: Set<String> = []
    @State private var downloadedUrls: Set<String> = []
    @State private var heardUrls: Set<String> = []
    /// 一个源默认露几本；再多就折叠成一行「展开全部 N 本」
    private let collapsedCount = 4

    /// 页签顺序 = allCases 顺序 = Picker 里从左到右。五个都是两字，375pt 宽下每段约 68pt，
    /// 13pt 字号的两字约 27pt，不会截断。
    enum Mode: String, CaseIterable {
        case favorites = "收藏", recent = "最近", downloads = "下载", bookmarks = "书签", search = "搜索"
    }

    var body: some View {
        shelfBody()
            // 书架的最近删除 / 取消收藏共用一条撤销条；owner 只认书架发起的任务
            .undoBar(owner: "shelf")
    }

    @ViewBuilder
    private func shelfBody() -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, DS.Space.s)

                content()
            }
            // 【S1】占位从 VStack 挪到 content 的 List 上：safeAreaInset 必须挂在**真正滚动的那一层**，
            // 挂在 VStack 上时 List 不继承，最后几行会被迷你条/ dock 盖住（和其余 14 处保持一致）。
            .navigationTitle("书架")
            // 「最近」页签顶部：清空全部播放记录。列表为空时不占位置。
            .toolbar {
                if mode == .recent && !visibleRecent.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空") { showClearRecentConfirm = true }
                            .accessibilityLabel("清空最近播放")
                    }
                }
            }
            // Y2：Tab 根不透明底
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .searchable(text: $keyword, isPresented: $searchPresented, prompt: "书名、作者或专辑链接")
            // 清空是批量不可逆操作：先二次确认，再落盘 + 重读
            .confirmationDialog(
                "清空最近播放？",
                isPresented: $showClearRecentConfirm,
                titleVisibility: .visible,
                presenting: recent.count
            ) { _ in
                Button("清空全部", role: .destructive) { clearRecentRecords() }
                Button("取消", role: .cancel) {}
            } message: { count in
                Text("将删除全部 \(count) 条播放记录，删除后无法恢复。")
            }
            .onSubmit(of: .search) { submitSearch() }
            // 【P3 2026-12-11】搜索框被清空 / 取消后，收掉上一轮结果、回到「最近搜索」。
            // 以前 hasSearched 一旦为 true 就没有回落路径：搜索框空了、下面还挂着上次结果
            // （零结果时更怪：空搜索框 +「这次没搜到」），整个会话再也见不到「最近搜索」。
            //
            // 判据仍只用「词变空」这一个信号：系统「取消」本身会清词，清词就会命中下面这条；
            // 而「提交」只会把词变成非空（onSubmit 不清 text），永远进不来 —— 提交不会被误判成取消。
            // searchPresented（.searchable 的 isPresented）只管「点放大镜进来时直接弹键盘」，
            // 不参与回落判定；置 true 的只有两处：收到 .openGlobalSearch、
            // consumePendingSearch() 消费到「打开搜索」待办。
            .onChange(of: keyword) { _, newValue in
                guard newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                backToHistoryEntry()
            }
            .task {
                if allSources.isEmpty {
                    allSources = await Task.detached { SharedBridge.allSources() }.value
                }
            }
            .onAppear {
                allSources = SharedBridge.sourcesIfReady ?? []
                enabledCount = SourceSettings.enabled.count
                searchHistory = LocalStore.loadSearchHistory()
                reloadLists()
                // 【task-21 补】书架第一次挂载时消费「还没订阅时发来的」全局搜索意图
                consumePendingSearch()
            }
            // 切页签时重读收藏/最近（在专辑页收藏或取消后，回到收藏页签要看到最新状态）
            .onChange(of: mode) { _, _ in
                reloadLists()
            }
            // 切页签 / 离开页面不再作废搜索：用户从「收藏」切回来应该还看得到刚才的结果。
            // 旧请求靠代际自然丢弃，新搜索一开始就会换代。
            .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
                allSources = SharedBridge.sourcesIfReady ?? []
                enabledCount = SourceSettings.enabled.count
            }
            // 后台把收藏封面补上了（FavCoverFix）：重读收藏，列表换成新封面
            .onReceive(NotificationCenter.default.publisher(for: .favCoversUpdated)) { _ in
                reloadLists()
            }
            // 【task-21】首页放大镜：全局搜索统一落到书架的搜索页签。
            // 第一行先清待办箱：书架已经挂载过时通知会走到这里，随后切 tab 的 onAppear
            // 还会再跑一遍 consumePendingSearch —— 不清箱就是两轮。
            // 清空上一轮的词（onChange 会把上一轮结果收掉、回到「最近搜索」），历史重读一遍。
            .onReceive(NotificationCenter.default.publisher(for: .openGlobalSearch)) { _ in
                clearSearchInbox()
                mode = .search
                keyword = ""
                searchPresented = true
                searchHistory = LocalStore.loadSearchHistory()
            }
            // 【task-21】深链 tingshu://search?q=：关键词直接开搜（submitSearch 里切到搜索页签）。
            // 同样先清待办箱：否则 onAppear 的 consumePendingSearch 会把同一个词再搜一遍。
            .onReceive(NotificationCenter.default.publisher(for: .shelfSearchKeyword)) { note in
                clearSearchInbox()
                guard let kw = note.object as? String, !kw.isEmpty else { return }
                keyword = kw
                submitSearch()
            }
        }
    }

    @ViewBuilder
    private func content() -> some View {
        switch mode {
        case .search:
            searchContent()
        case .favorites:
            Group {
                if visibleFavorites.isEmpty {
                    placeholder(icon: "heart", title: "还没有收藏", detail: "在专辑页右上角点心形收藏")
                } else {
                    List(visibleFavorites) { f in
                        NavigationLink {
                            AlbumView(
                                card: SharedBridge.BookCard(
                                    bookUrl: f.bookUrl, title: f.title, author: f.author,
                                    coverUrl: f.coverUrl, albumId: f.albumId,
                                    trackCount: 0, playCount: 0, isFinished: nil),
                                sourceId: f.sourceId)
                        } label: {
                            favRow(f)
                        }
                        .listRowInsets(PanelRow.insets)
                        // 左滑取消收藏；全滑关闭，避免误触直接进 5 秒撤销窗口
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                unfavorite(f)
                            } label: {
                                Label("取消收藏", systemImage: "heart.slash")
                            }
                        }
                    }
                    .listStyle(.plain)
                    .modifier(MiniBarSpacerModifier())
                    // 别处（专辑页 / 备份恢复）改了收藏后手动下拉重读
                    .refreshable { reloadLists() }
                }
            }
            // 进收藏页就把封面空白的收藏后台补一遍；补完会收到 .favCoversUpdated 重读
            .onAppear {
                FavCoverFix.startIfNeeded()
            }
        case .recent:
            if visibleRecent.isEmpty {
                placeholder(icon: "clock", title: "还没有播放记录", detail: "点一集开始播放就会记录")
            } else {
                List(visibleRecent) { r in
                    // P2-3：点一条直接续播 —— 用记录里的 sourceId 取地址
                    Button {
                        playRecent(r)
                    } label: {
                        recentRow(r)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(PanelRow.insets)
                    // 左滑删除这一本书的最近记录；全滑关闭，删除走 5 秒撤销条
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleteRecent(r)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                .listStyle(.plain)
                .modifier(MiniBarSpacerModifier())
                // 别处（播放器 / 备份恢复）改了播放记录后手动下拉重读
                .refreshable { reloadLists() }
                // 进「最近」也跑一轮封面回填：老记录 coverUrl 是空串，不补就一直是占位书壳
                //（以前只有收藏页签触发，只进最近的人永远等不到图）
                .onAppear { FavCoverFix.startIfNeeded() }
            }
        case .downloads:
            // 下载 / 书签直接嵌现成页面：两者都不自带 NavigationStack，
            // 里面的 NavigationLink（下载的书详情、书签跳播放）走书架这一层，底部占位它们自己带。
            //
            // 导航标题由 embeddedInShelf 接管：嵌进来时它们**不设** .navigationTitle /
            // .navigationBarTitleDisplayMode，书架外层的 .navigationTitle("书架") 是这一段唯一的标题。
            //（以前靠「外层压内层」的假设 + 在调用点硬掰 .large，子视图的标题很可能把「书架」顶掉。）
            DownloadView(embeddedInShelf: true)
        case .bookmarks:
            BookmarksView(embeddedInShelf: true)
        }
    }

    // MARK: - 搜索页签

    @ViewBuilder
    private func searchContent() -> some View {
        if enabledCount == 0 {
            noSourcesView
        } else if !search.hasSearched {
            // 没搜过时给搜索历史（三款参考 App 都这么做）：点一下直接重搜，省得再打字
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    placeholder(icon: "books.vertical",
                                title: "输入关键词开始搜索",
                                detail: "所有启用的书源会同时搜索，结果按来源分组")
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 180)
                    if !searchHistory.isEmpty {
                        HStack {
                            Text("最近搜索").font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("清空") {
                                LocalStore.clearSearchHistory()
                                searchHistory = []
                            }
                            .font(.caption)
                        }
                        .padding(.horizontal)
                        FlowChips(items: searchHistory) { kw in
                            keyword = kw
                            submitSearch()
                        } onDelete: { kw in
                            LocalStore.removeSearchHistory(kw)
                            searchHistory = LocalStore.loadSearchHistory()
                        }
                    }
                }
            }
            .modifier(MiniBarSpacerModifier())
        } else {
            VStack(spacing: 0) {
                // 【不位移】搜索进度条：固定 2pt 槽位 + **容器内条件渲染**。
                // 外层 ZStack 高度恒定 → 列表起点永远不动；ProgressView 只在搜索时存在 →
                // 不搜索时没有 indeterminate 动画在后台跑（常驻版本会一直吃 CPU/电）。
                ZStack {
                    if search.isSearching {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .frame(height: DS.Space.xxs)
                            .transition(.opacity)
                    }
                }
                .frame(height: DS.Space.xxs)
                .padding(.horizontal)
                // 减弱动态：adaptiveNonNil 统一降级成 DS.Motion.reduced（150ms 淡变），不硬切
                .animation(DS.Motion.adaptiveNonNil(DS.Motion.snappy), value: search.isSearching)
                if search.isEmptyResult {
                    emptyResultView
                } else {
                    // 【不位移】筛选条常驻固定槽位（DS.Glass.Row.md = 40），
                    // 出现/消失只切 opacity + 4pt 上移，列表起点永远不动。
                    // 以前按 if 插入：第一个源回包时整张列表被推下去约 40pt，用户正在看的位置直接跳走。
                    sourceChips
                        .opacity(chipsVisible ? 1 : 0)
                        .offset(y: chipsVisible ? 0 : -DS.Space.xs)
                        .allowsHitTesting(chipsVisible)
                        .accessibilityHidden(!chipsVisible)
                        // 【P2-13 2026-12-11】height → minHeight 并去掉 .clipped()：
                        // 常规字号下槽位仍是 40pt、布局不变；无障碍大字号下 chips 会长高，
                        // 写死 40 + clipped 会把「全部 12」上下削掉半个字。
                        // 代价：过渡期的 -4pt offset 不再被裁，会短暂画到 2pt 进度条上（只有 150ms 淡变）。
                        .frame(minHeight: DS.Glass.Row.md)
                        .animation(DS.Motion.adaptiveNonNil(DS.Motion.snappy), value: chipsVisible)
                    // 【H3】筛选/排序条：没结果时不出现（只有「搜索中」时也不出现，避免空条）
                    if !search.groups.filter({ !$0.books.isEmpty }).isEmpty {
                        searchFilterBar
                    }
                    resultList()
                }
            }
        }
    }

    // MARK: - 源筛选条

    /// 有结果的源（名称·数量），顺序和分组列表一致
    private var chipGroups: [MultiSourceSearch.SourceGroup] {
        search.groups.filter { !$0.books.isEmpty }
    }

    /// 有源出结果才露筛选条。槽位始终占位（见 searchContent），这里只决定透明度。
    private var chipsVisible: Bool { !chipGroups.isEmpty }

    /// 【搜索审计 #7】跨源前 3：**真轮询**（round-robin）—— 第 1 轮每个有结果的源各取第 1 本
    /// （喜马 #1、B 站 #1、酷我 #1），不足 3 本再走第 2 轮各取第 2 本；bookUrl 去重后取前 3 本。
    /// 跟着源筛选走（筛选到单源时自然为空）。
    /// 旧写法是「喜马前 2 → B 站前 2 → 满 3 就 return」，酷我永远排不到（除非喜马或 B 站空）。
    private var crossSourceTop: [SharedBridge.BookCard] {
        let withBooks = shownGroups.filter { !$0.books.isEmpty }
        guard withBooks.count >= 2 else { return [] }
        var seen = Set<String>()
        var out: [SharedBridge.BookCard] = []
        for round in 0..<2 {
            for group in withBooks {
                let books = arranged(group.books)
                guard books.count > round else { continue }
                let card = books[round]
                if seen.insert(card.bookUrl).inserted {
                    out.append(card)
                    if out.count == 3 { return out }
                }
            }
        }
        return out
    }

    /// 当前该画的分组：选了某个源就只看它；那个源在新一轮里已经没结果时退回全部
    private var shownGroups: [MultiSourceSearch.SourceGroup] {
        guard let picked = sourceFilter else {
            return search.visibleGroups
        }
        let only = search.visibleGroups.filter { $0.id == picked }
        return only.isEmpty ? search.visibleGroups : only
    }

    /// 横向 chips：全部 + 每个有结果的源。点哪个只显示那个源
    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                sourceChip(title: "全部", count: search.total, id: nil)
                ForEach(chipGroups) { group in
                    sourceChip(title: group.name, count: group.books.count, id: group.id)
                }
            }
            // [2026-12-10 滚动吸附] chips 此前自由滑动：滑到一半松手就停，chip 被屏幕边切成半截。
            // viewAligned 让它按整格停靠（iOS 17+）；scrollTargetLayout 标在 HStack 上让每个 chip 成为独立目标。
            .scrollTargetLayout()
            .padding(.horizontal)
            .padding(.vertical, DS.Space.gapBar)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    private func sourceChip(title: String, count: Int, id: String?) -> some View {
        let selected = sourceFilter == id
        return Button {
            sourceFilter = id
            // 切到某个源 = 想看这个源的全部结果，默认全部展开（「全部」不动已有的展开状态）
            if let id = id {
                expandedGroups.insert(id)
            }
        } label: {
            HStack(spacing: DS.Space.xs) {
                Text(title).lineLimit(1)
                Text("\(count)").monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .padding(.horizontal, DS.Space.gapTitle)
            .padding(.vertical, 5)  // 微调，非尺度档位
            .foregroundStyle(selected ? Theme.accent : Color.primary)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.16) : DS.Palette.onSurfaceVariant.opacity(0.1))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(selected ? Theme.accent : Color.clear, lineWidth: 1)
            )
            // 视觉仍是 ~26pt 的小胶囊，热区补到 44（HIG）：胶囊底画在原位置，点击范围吃满整行。
            .frame(minHeight: DS.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 【无障碍 2026-12-09】选中只体现在颜色/描边上，读屏听不出来；
        // 顺带把「本数」并进 label —— 否则 VoiceOver 会把标题和数字读成两个元素。
        .accessibilityLabel("\(title)，\(count) 本")
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
    }

    private func isExpanded(_ id: String) -> Bool {
        expandedGroups.contains(id)
    }

    /// 这个源这一屏该露的书：展开后全给，否则只给前 collapsedCount 本。
    /// 【2026-12-11 去重】未展开且「跨源前 3」非空时，折叠窗口里已经在置顶段出现过的那几本
    /// 按 bookUrl 过滤掉 —— 同一屏同一本书不上下画两遍。
    /// 点「展开全部」（本组进 expandedGroups）或用源筛选 chip 选中某个源
    /// （该组同样进 expandedGroups，且单源时 crossSourceTop 自然为空）时仍给全量。
    private func shownBooks(_ group: MultiSourceSearch.SourceGroup) -> [SharedBridge.BookCard] {
        // 【H3】先过滤再排序，折叠窗口也从「筛选后的结果」里取前 N 本，
        // 否则筛掉前 4 本后这一组会显示成「空」。
        let books = arranged(group.books)
        guard !isExpanded(group.id) else {
            return books
        }
        let collapsed = Array(books.prefix(collapsedCount))
        let top = crossSourceTop
        guard !top.isEmpty else { return collapsed }
        let pinned = Set(top.map(\.bookUrl))
        return collapsed.filter { !pinned.contains($0.bookUrl) }
    }

    // MARK: - 搜索筛选（H3）

    /// 一次搜索内只读一次盘：收藏 / 已下载 / 听过的 bookUrl 集合。
    /// 挂在筛选条的 `.task(id:)` 上，结果集变化时重读。
    private func reloadFilterSets() {
        favoriteUrls = Set(LocalStore.loadFavorites().map(\.bookUrl))
        downloadedUrls = Set(
            DownloadManager.shared.records
                .filter { $0.state == .done }
                .map(\.bookUrl)
        )
        heardUrls = Set(LocalStore.loadRecent().map(\.bookUrl))
    }

    /// 按当前筛选 + 排序整理一组书。
    /// 筛选：多选是「与」（同时满足），全不选 = 不筛。
    private func arranged(_ books: [SharedBridge.BookCard]) -> [SharedBridge.BookCard] {
        var out = books
        for filter in searchFilters {
            switch filter {
            case .favorite:
                out = out.filter { favoriteUrls.contains($0.bookUrl) }
            case .downloaded:
                out = out.filter { downloadedUrls.contains($0.bookUrl) }
            case .unheard:
                out = out.filter { !heardUrls.contains($0.bookUrl) }
            }
        }
        switch searchSort {
        case .relevance:
            break            // 后端 rank 原序就是「相关度」，不动
        case .episodes:
            out.sort { ($0.trackCount, $0.title) > ($1.trackCount, $1.title) }
        case .title:
            out.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        return out
    }

    /// 筛选 / 排序条：一行 chips + 一个排序菜单。选中态用主色 15% 底 + 主色字。
    private var searchFilterBar: some View {
        VStack(spacing: DS.Space.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s) {
                    ForEach(SearchFilter.allCases) { filter in
                        let on = searchFilters.contains(filter)
                        Button {
                            if on { searchFilters.remove(filter) } else { searchFilters.insert(filter) }
                        } label: {
                            Text(filter.title)
                                .font(DS.Font.caption)
                                .foregroundStyle(on ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
                                .padding(.horizontal, DS.Space.m)
                                .frame(minHeight: DS.Glass.Row.md)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(on ? DS.Palette.primary.opacity(0.15) : DS.Palette.pillFill)
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(on ? DS.Palette.primary.opacity(0.45) : .clear,
                                                      lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .frame(minHeight: DS.hitTarget)
                        .contentShape(Rectangle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if !searchFilters.isEmpty {
                        Button("清除筛选") { searchFilters.removeAll() }
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .frame(minHeight: DS.hitTarget)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Picker("排序", selection: $searchSort) {
                            ForEach(SearchSort.allCases) { s in
                                Text(s.title).tag(s)
                            }
                        }
                    } label: {
                        HStack(spacing: DS.Space.xxs) {
                            Image(systemName: "arrow.up.arrow.down")
                            Text(searchSort.title)
                        }
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .frame(minHeight: DS.Glass.Row.md)
                    }
                    .frame(minHeight: DS.hitTarget)
                }
                .padding(.horizontal)
            }
            if searchFilters.isEmpty == false, groupsToRender.allSatisfy({ arranged($0.books).isEmpty && !$0.books.isEmpty }) {
                SurfaceEmptyState(icon: "line.3.horizontal.decrease.circle",
                                  title: "没有符合筛选的书",
                                  detail: "换一组筛选条件，或清除筛选看全部结果",
                                  actionTitle: "清除筛选") {
                    searchFilters.removeAll()
                }
            }
        }
        .task(id: search.groups.count) { reloadFilterSets() }
    }

    /// 分组列表实际要画的那些：折叠窗口里的书全被「跨源前 3」带走时，
    /// 整组只剩一个空标题（书已经在上面那一段里），这一节直接不画。
    /// 还在搜索中（books 为空，原样显示「搜索中…」）、已展开、有可画的书：照常画。
    private var groupsToRender: [MultiSourceSearch.SourceGroup] {
        shownGroups.filter { group in
            group.books.isEmpty || isExpanded(group.id) || !shownBooks(group).isEmpty
        }
    }

    /// 一个源都没启用：空态 + 去源管理（和「我的」页同一个 NavigationLink 推入方式）
    private var noSourcesView: some View {
        VStack(spacing: 16) {
            placeholder(icon: "antenna.radiowaves.left.and.right",
                        title: "没有启用的书源",
                        detail: "至少打开一个源才能搜索")
            NavigationLink {
                SourcesView()
            } label: {
                Label("去源管理", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(GlassButtonStyle(prominent: true))
            .padding(.bottom, DS.Space.xl)
        }
    }

    /// 全部源都没结果：页脚小字 + 再搜一次
    private var emptyResultView: some View {
        VStack(spacing: 16) {
            placeholder(icon: "books.vertical",
                        title: "这次没搜到",
                        detail: search.footerText.isEmpty ? "换个关键词再试试" : search.footerText)
            HStack(spacing: 12) {
                Button {
                    beginSearch()
                } label: {
                    Label("再搜一次", systemImage: "arrow.clockwise")
                }
                .buttonStyle(GlassButtonStyle())
            }
            .padding(.bottom, DS.Space.xl)
        }
    }

    private func resultList() -> some View {
        List {
            if !search.pinned.isEmpty {
                Section {
                    ForEach(search.pinned, id: \.bookUrl) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: sourceOf(card))
                        } label: {
                            row(card)
                        }
                        .listRowInsets(PanelRow.insets)
                    }
                } header: {
                    Text(sourceName(search.pinned.first?.sourceId ?? ""))
                } footer: {
                    if let hint = search.pinnedHint {
                        Text(hint)
                    }
                }
            }

            // 【搜索审计 #7】跨源前 3 置顶：分组顺序 = 源顺序（喜马固定第一），组内才是引擎 rank，
            // 「最像的那本」如果来自 B 站 / 酷我会被压到首屏下方。
            // 做法：每个源**轮流**各取 1 本（轮询）、去重、取前 3 本放在分组之前；不改排序引擎、不动分组语义。
            // 只有「至少两个源出了结果」才出这一段（单源时它和第一组的前几本完全一样，纯重复）。
            if !crossSourceTop.isEmpty {
                Section {
                    ForEach(crossSourceTop, id: \.bookUrl) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: sourceOf(card))
                        } label: {
                            row(card)
                        }
                        .listRowInsets(PanelRow.insets)
                    }
                } header: {
                    Text("最相关（跨源）")
                } footer: {
                    Text("每个源轮流各取 1 本，去重后取前 3 本；下面按源分组")
                }
            }

            ForEach(groupsToRender) { group in
                Section {
                    if group.books.isEmpty {
                        Text("\(group.name) 搜索中…")
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    } else {
                        ForEach(shownBooks(group), id: \.bookUrl) { card in
                            NavigationLink {
                                AlbumView(card: card, sourceId: sourceOf(card))
                            } label: {
                                row(card)
                            }
                            .listRowInsets(PanelRow.insets)
                        }
                        // 默认只露前几本：一个源几十本会把别的源全顶出屏幕
                        if group.books.count > collapsedCount {
                            Button {
                                toggleExpanded(group.id)
                            } label: {
                                Text(isExpanded(group.id) ? "收起" : "展开全部 \(group.books.count) 本").monospacedDigit()
                                    .font(.footnote)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                        // 分源翻页：这个源还有下一页才显示，点一下只给它查下一页
                        if group.canLoadMore {
                            Button {
                                search.loadMore(sourceId: group.id)
                            } label: {
                                Label("加载更多", systemImage: "arrow.down.circle")
                                    .font(.footnote)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                        // 翻页中：canLoadMore 已经变 false、按钮消失，这里给个「在加载」的提示
                        if group.phase == .searching && group.page > 1 {
                            HStack(spacing: 6) {
                                Spacer()
                                ProgressView()
                                    .controlSize(.small)
                                Text("加载中…")
                                    .font(.caption)
                                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                                Spacer()
                            }
                        }
                    }
                } header: {
                    Text(group.books.isEmpty ? group.name : "\(group.name) · \(group.books.count) 本")
                        .monospacedDigit()
                }
            }

            // 没结果的源逐个列出，每行可点重试（P4）；全是被跳过的也要显示那一句「已跳过 N 个书源」
            if !search.footerGroups.isEmpty || search.skippedCount > 0 {
                Section {
                    // 一行一个失败源：左边「源名：原因」，右边「重试」。
                    // 点下去只重发这一个源（MultiSourceSearch.retry），该组 phase 回到 .searching，
                    // footerGroups 立刻不再包含它 —— 它自己从这一节消失，别处不用另写状态。
                    ForEach(search.footerGroups) { group in
                        Button {
                            search.retry(sourceId: group.id)
                        } label: {
                            HStack(spacing: DS.Space.s) {
                                Text("\(group.name)：\(group.note ?? "没搜到")")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                                    .lineLimit(2)
                                Spacer(minLength: DS.Space.s)
                                Text("重试")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.accent)
                            }
                            // 整行都是热区：44pt 是按钮底线，行宽铺满才不用瞄准
                            .frame(maxWidth: .infinity, minHeight: DS.hitTarget, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // 读屏要把「哪个源 + 为什么失败」一起读出来：只读「重试」等于丢了一半信息
                        .accessibilityLabel("重试 \(group.name)，\(group.note ?? "没搜到")")
                        .accessibilityHint("只重试这一个书源，其它源的结果不变")
                    }
                    if search.skippedCount > 0 {
                        Text("已跳过 \(search.skippedCount) 个书源")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
            }

            // 还没出结果的模板站折叠成一行 + 「不等了」，不再每个源占一行「搜索中…」
            if !search.pendingTemplates.isEmpty {
                Section {
                    HStack {
                        Text(search.queuedSummary)
                            .font(.caption2)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                        Spacer()
                        // 只对还没轮到的模板站有用：全都已在飞时不显示（点了没反应的按钮比没有更糟）
                        if search.hasQueued {
                            Button("不等了") {
                                search.skipPending()
                            }
                            .font(.caption2)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .modifier(MiniBarSpacerModifier())
    }

    private func toggleExpanded(_ id: String) {
        if expandedGroups.contains(id) {
            expandedGroups.remove(id)
        } else {
            expandedGroups.insert(id)
        }
    }

    /// 搜索框空了 / 被取消：收掉上一轮结果，回到「最近搜索」空态。
    /// 只在真搜过一轮时动作：没搜过时点开搜索框再取消，不该白白换代（showHistoryEntry 会 generation += 1）。
    private func backToHistoryEntry() {
        guard search.hasSearched else { return }
        search.showHistoryEntry()
        sourceFilter = nil
        expandedGroups.removeAll()
        // 回空态时重读一次历史：深链开搜（.shelfSearchKeyword）也会写历史，
        // 否则这里显示的还是本页 onAppear 那一刻的旧 chip
        searchHistory = LocalStore.loadSearchHistory()
    }

    /// 清空全局搜索待办箱。两个 .onReceive 与 onAppear 的 consumePendingSearch 共用这一把「清箱」动作：
    /// 书架已经挂载过时，通知先到 .onReceive（真搜一轮），切 tab 后 onAppear 又跑一遍
    /// consumePendingSearch —— 不清箱就是两轮三源并发（深链 tingshu://search?q= 原来会发两轮）。
    private func clearSearchInbox() {
        ShelfSearchInbox.pendingOpen = false
        ShelfSearchInbox.pendingKeyword = nil
    }

    /// 消费待办箱：深链关键词优先，其次是「打开搜索页签」。
    private func consumePendingSearch() {
        let kw = ShelfSearchInbox.pendingKeyword
        let open = ShelfSearchInbox.pendingOpen
        clearSearchInbox()
        if let kw = kw, !kw.isEmpty {
            keyword = kw
            submitSearch()
            return
        }
        guard open else { return }
        mode = .search
        keyword = ""
        searchPresented = true
        searchHistory = LocalStore.loadSearchHistory()
    }

    /// 只在提交时触发一次多源搜索
    private func submitSearch() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        // 【搜索 bug 2026-12-11】搜索栏在五个页签都可见，
        // 但 submitSearch 以前不切 mode：在收藏页签提交时搜索真跑了，界面却还停在收藏列表，
        // 用户看到的是「搜了没反应」。提交即切到结果页。
        mode = .search
        beginSearch()
    }

    /// 新一轮搜索：源筛选和展开状态都归零（上一轮选的源 / 展开的源在新一轮里可能没结果）
    private func beginSearch() {
        sourceFilter = nil
        expandedGroups.removeAll()
        // 【H3】筛选与排序不跨轮次：上一轮「仅已收藏」带过来会让新搜索看起来没结果。
        searchFilters.removeAll()
        searchSort = .relevance
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kw.isEmpty {
            LocalStore.pushSearchHistory(kw)
            searchHistory = LocalStore.loadSearchHistory()
        }
        search.search(keyword)
    }

    // MARK: - 行

    /// 这条搜索结果该用哪个源去拿详情和播放地址。
    ///
    /// 【P0 v1.4.7】以前是无条件猜「登录了就是 ximalaya」，等于把搜索结果的来源信息扔了。
    /// 现在 BookCard 自带 sourceId（Kotlin 侧每条结果都填了），直接用；
    /// 只有旧缓存里没有这个字段时才回退到原来的猜测。
    private func sourceOf(_ c: SharedBridge.BookCard) -> String {
        if !c.sourceId.isEmpty { return c.sourceId }
        return SharedBridge.loggedIn ? "ximalaya" : "ximalaya-open"
    }

    /// 行度量与队列页同源（PanelRow）：首列 48、间距 12、行高 ≥64、左边缘 16。
    /// 以前首列用 Layout.coverSize(width) 随屏宽缩放，和队列/下载页的 48 对不齐。
    private func row(_ c: SharedBridge.BookCard) -> some View {
        HStack(spacing: PanelRow.gap) {
            CoverImage(c.coverUrl, cornerRadius: PanelRow.inner)
                .frame(width: PanelRow.thumb, height: PanelRow.thumb)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(c.title).font(DS.Font.title).lineLimit(2)
                HStack(spacing: DS.Space.gapBar) {
                    // 「这是喜马拉雅的」「这是 B 站的」—— 每条结果都标来源
                    SourceCapsule(name: sourceName(c.sourceId), kind: kindOf(c.sourceId))
                    Text(c.author).font(.subheadline).foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .layoutPriority(1)
                }
                HStack(spacing: DS.Space.s) {
                    if c.trackCount > 0 { Text("\(c.trackCount) 集").monospacedDigit() }
                    if c.playCount > 0 { Text("\(CountFmt.play(c.playCount)) 播放").monospacedDigit() }
                    if c.isFinished == true { Text("已完结") }
                }
                .font(.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
        .frame(minHeight: PanelRow.minHeight, alignment: .leading)
    }

    /// 最近播放行：大封面 + 书名 + 当前集 + 来源；点整行从那集续播。
    /// 存储层已按书去重（同一 sourceId + bookUrl 只留最近播的那一集），这里不再过滤一遍；
    /// 行文案照旧是记录的 episodeTitle（「第 N 集 标题」）。
    private func recentRow(_ r: LocalStore.Recent) -> some View {
        HStack(spacing: PanelRow.gap) {
            ZStack(alignment: .bottomTrailing) {
                PosterThumb(url: r.coverUrl, title: r.bookTitle,
                            size: PanelRow.thumb, cornerRadius: PanelRow.inner)
                Image(systemName: "play.circle.fill")
                    .font(DS.Font.headline)
                    .foregroundStyle(.white, Theme.accent)
                    .padding(3)  // 微调，非尺度档位
            }
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(r.bookTitle).font(DS.Font.title)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Text(r.episodeTitle).font(.subheadline)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                Text(sourceName(r.sourceId)).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: DS.Space.s)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(minHeight: PanelRow.minHeight)
        .contentShape(Rectangle())
    }

    /// 点最近记录 → 还原成 EpisodeRow 交给播放器，sourceId 用记录里那个
    private func playRecent(_ r: LocalStore.Recent) {
        Player.shared.playEpisode(LocalStore.recentEpisode(r),
                                  book: LocalStore.recentBook(r),
                                  sourceId: r.sourceId)
        // 【2026-12-09】点最近/收藏行 = 直接进播放页（用户要求：任何入口都要能进播放器）
        CrashLog.playerEntry("shelf.recent", state: "\(Player.shared.state)",
                             from: Player.shared.showFullScreen, to: true)
        Player.shared.showFullScreen = true
        reloadLists()
    }

    private func sourceName(_ id: String) -> String {
        // 【2026-11-28】历史记录里存的是旧 sourceId（ximalaya-open），
        // 而源列表已经合并成单个 ximalaya —— 归一化后再查表，查不到就显示中文兜底。
        let norm = SourceSettings.normalize(id)
        if let hit = allSources.first(where: { $0.id == norm }) { return hit.name }
        if norm.hasPrefix("ximalaya") { return "喜马拉雅" }
        return id
    }

    private func kindOf(_ id: String) -> String {
        let norm = SourceSettings.normalize(id)
        return allSources.first(where: { $0.id == norm })?.kind ?? ""
    }

    private func favRow(_ f: LocalStore.Favorite) -> some View {
        HStack(spacing: PanelRow.gap) {
            PosterThumb(url: f.coverUrl, title: f.title,
                        size: PanelRow.thumb, cornerRadius: PanelRow.inner) {
                FavCoverFix.repairOnLoadFailure(f)
            }
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(f.title).font(DS.Font.title).lineLimit(2)
                Text(f.author).font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
            Spacer(minLength: DS.Space.s)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(minHeight: PanelRow.minHeight, alignment: .leading)
    }

    // MARK: - 最近 / 收藏的删除（5 秒撤销）

    /// 「最近」左滑删除：先从可见列表隐去，撤销条过期才调 LocalStore.removeRecent(id:)
    private func deleteRecent(_ r: LocalStore.Recent) {
        guard let idx = recent.firstIndex(where: { $0.id == r.id }) else { return }
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
            _ = removedRecentIds.insert(r.id)
        }
        UndoCenter.shared.show(
            kind: "recent", noun: "播放记录", owner: "shelf",
            commit: {
                LocalStore.removeRecent(id: r.id)
                reloadLists()
                _ = removedRecentIds.remove(r.id)
                // 首页「继续收听」监听的就是这条（它收到后重读 loadRecent）
                NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
            },
            undo: {
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                    _ = removedRecentIds.remove(r.id)
                    // playRecent 里的 reloadLists 可能已经把这条读回来了，别插重复
                    if !recent.contains(where: { $0.id == r.id }) {
                        recent.insert(r, at: min(idx, recent.count))
                    }
                }
                NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
            })
    }

    /// 「清空最近播放」：确认后落盘，并先结算还在撤销窗口里的单条删除，避免清空后还能「撤销」回一行幽灵记录。
    private func clearRecentRecords() {
        if UndoCenter.shared.task?.kind == "recent" {
            UndoCenter.shared.flush()
        }
        LocalStore.clearRecent()
        removedRecentIds.removeAll()
        reloadLists()
        NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
    }

    /// 收藏左滑取消：先从可见列表隐去，撤销条过期才落盘；
    /// 撤销把原记录（含原 addedAt，保持原排序）插回原位置。
    private func unfavorite(_ f: LocalStore.Favorite) {
        guard let idx = favorites.firstIndex(where: { $0.id == f.id }) else { return }
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
            _ = removedFavoriteIds.insert(f.id)
        }
        UndoCenter.shared.show(
            kind: "favorite", noun: "收藏", owner: "shelf", title: "已取消收藏",
            commit: {
                LocalStore.removeFavorite(bookUrl: f.bookUrl, albumId: f.albumId, sourceId: f.sourceId)
                reloadLists()
                _ = removedFavoriteIds.remove(f.id)
                NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
                TagStore.notifyTasteChanged()
            },
            undo: {
                LocalStore.restoreFavorite(f, at: idx)
                reloadLists()
                _ = removedFavoriteIds.remove(f.id)
                NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
                TagStore.notifyTasteChanged()
            })
    }

    /// 正在 5 秒撤销窗口里的行不参与渲染（存储里还在，commit 后才真正消失）
    private var visibleFavorites: [LocalStore.Favorite] {
        favorites.filter { !removedFavoriteIds.contains($0.id) }
    }

    private var visibleRecent: [LocalStore.Recent] {
        recent.filter { !removedRecentIds.contains($0.id) }
    }

    private func placeholder(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(DS.Font.display).foregroundStyle(DS.Palette.onSurfaceVariant)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(detail).font(.footnote).foregroundStyle(DS.Palette.onSurfaceVariant).multilineTextAlignment(.center)
        }
        .padding(DS.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func reloadLists() {
        favorites = LocalStore.loadFavorites()
        recent = LocalStore.loadRecent()
        // 存储里已经不存在（已被别处删掉 / 已结算）的行，从「待撤销隐藏集合」里清掉，防止集合越长越大
        removedFavoriteIds.formIntersection(Set(favorites.map(\.id)))
        removedRecentIds.formIntersection(Set(recent.map(\.id)))
    }

}


/// 搜索历史胶囊条：横向滚动，点词重搜，点 × 删这一条。
/// 用横向滚动而不是自动换行：结果稳定，不会被长词把整页撑高。
struct FlowChips: View {
    let items: [String]
    let onTap: (String) -> Void
    let onDelete: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { kw in
                    HStack(spacing: 6) {
                        Button {
                            onTap(kw)
                        } label: {
                            Text(kw).font(.subheadline).lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        Button {
                            onDelete(kw)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                                .frame(width: 22, height: 22)
                                // 热区 22 → 44（无障碍底线）：先撑开、让 contentShape 认下、再收回布局足迹。
                                // 视觉尺寸和行内排布都不变，只有可点区域变大。
                                .padding(11)
                                .contentShape(Rectangle())
                                .padding(-11)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除搜索记录 \(kw)")
                    }
                    .padding(.leading, DS.Space.m)
                    .padding(.trailing, DS.Space.gapBar)
                    .padding(.vertical, 7)  // 微调，非尺度档位
                    .background(Capsule().fill(DS.Palette.skeletonFill))
                }
            }
            .padding(.horizontal)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }
}


/// 书架/收藏用的小海报：图片拿到就显示；拿不到（空串、404、加载中）显示「书名首字 + 渐变底」，
/// 不再是一块白板。用户反馈「收藏里只有点进详情才看得到海报」，除了修回填链路，
/// 列表本身也要有像样的兜底，弱网时一眼能认出是哪本书。
struct PosterThumb: View {
    let url: String
    let title: String
    let size: CGFloat
    /// 圆角：默认沿用全局缩略图档；书架行传 PanelRow.inner（与队列页首列同源）
    var cornerRadius: CGFloat = Layout.radiusThumb
    /// 真实加载失败时回调（不是「地址看起来坏」，是 CoverLoader 真的拿不到图）。
    /// 收藏行用它触发详情接口回修，解决「地址合法但 404」的封面永远补不上。
    var onLoadFailed: (() -> Void)? = nil
    @State private var image: UIImage?

    private var hue: Double {
        let sum = title.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return Double(sum % 360) / 360.0
    }

    /// 首字兜底：跳过「【」「《」这类标点，取书名里第一个字母 / 数字 / 汉字。
    /// 以前直接 prefix(1)，《【高甜剧场】在暴雪时分》显示成一个「【」。
    private var monogram: String {
        if let c = title.first(where: { $0.isLetter || $0.isNumber }) {
            return String(c)
        }
        return "书"
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [
                Color(hue: hue, saturation: 0.42, brightness: 0.82),
                Color(hue: hue, saturation: 0.55, brightness: 0.58)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(monogram)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))  // 按容器尺寸计算，非固定档位
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .frame(width: size, height: size)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: url) {
            image = nil
            // 不再在 UI 层用 isCoverUsable 挡一道：无协议 / 协议相对 / 带中文的模板站地址
            // 统一交给 CoverLoader → Layout.coverURL 归一。这里判坏等于收藏页永远不加载。
            let raw = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let img = await CoverLoader.shared.image(raw)
            if !Task.isCancelled {
                image = img
                if img == nil { onLoadFailed?() }
            }
        }
    }
}

extension Notification.Name {
    /// 【task-21】深链 tingshu://search?q= → 书架搜索页签直接开搜（object = 关键词 String）
    static let shelfSearchKeyword = Notification.Name("tingshu.shelfSearchKeyword")
}

/// 全局搜索的跨 Tab 待办箱。
///
/// 系统 TabView 是懒加载的：书架页签本次会话第一次被打开前，ShelfView 的 body 还没求值，
/// `.onReceive` 还没订阅 —— 首页放大镜 / 深链在同一 runloop 里发的通知会直接丢掉
/// （表现：第一次点放大镜只切到书架、停在「收藏」页签；冷启动深链的关键词丢失）。
/// 与原来分类页的 `BrowseSearchInbox` 同一套思路，只是跟着搜索搬到了书架。
enum ShelfSearchInbox {
    /// 要打开搜索页签（首页放大镜）
    static var pendingOpen = false
    /// 要直接开搜的词（深链 tingshu://search?q=）
    static var pendingKeyword: String?
}

/// 【H3】搜索结果筛选维度。多选是「与」关系。
private enum SearchFilter: String, CaseIterable, Identifiable {
    case favorite
    case downloaded
    case unheard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .favorite: return "仅已收藏"
        case .downloaded: return "仅已下载"
        case .unheard: return "仅未听过"
        }
    }
}

/// 【H3】搜索结果排序。只作用单源组内，不跨源合并。
private enum SearchSort: String, CaseIterable, Identifiable {
    case relevance
    case episodes
    case title

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relevance: return "相关度"
        case .episodes: return "集数"
        case .title: return "书名"
        }
    }
}
