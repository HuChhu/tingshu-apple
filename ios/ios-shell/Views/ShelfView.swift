import SwiftUI

/// 书架页：搜索（多源并发，按源分组）→ 专辑 → 曲目 → 播放。
/// 收藏 / 最近两个页签沿用原有逻辑。
/// 搜索的并发、代际、分页都在 MultiSourceSearch 里，这里只管画。
struct ShelfView: View {
    @State private var keyword = ""
    @State private var mode: Mode = .search
    @State private var favorites: [LocalStore.Favorite] = []
    @State private var recent: [LocalStore.Recent] = []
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
    /// 一个源默认露几本；再多就折叠成一行「展开全部 N 本」
    private let collapsedCount = 4

    enum Mode: String, CaseIterable { case search = "搜索", favorites = "收藏", recent = "最近" }

    var body: some View {
        GeometryReader { geo in
            shelfBody(width: geo.size.width)
        }
    }

    @ViewBuilder
    private func shelfBody(width: CGFloat) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)

                content(width: width)
            }
            .navigationTitle("书架")
            .searchable(text: $keyword, prompt: "书名、作者或专辑链接")
            .onSubmit(of: .search) { submitSearch() }
            .onAppear {
                allSources = SharedBridge.allSources()
                enabledCount = SourceSettings.enabled.count
                reloadLists()
            }
            // 切页签时重读收藏/最近（在专辑页收藏或取消后，回到收藏页签要看到最新状态）
            .onChange(of: mode) { _, _ in
                reloadLists()
            }
            // 切页签 / 离开页面不再作废搜索：用户从「收藏」切回来应该还看得到刚才的结果。
            // 旧请求靠代际自然丢弃，新搜索一开始就会换代。
            .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
                allSources = SharedBridge.allSources()
                enabledCount = SourceSettings.enabled.count
            }
            // 后台把收藏封面补上了（FavCoverFix）：重读收藏，列表换成新封面
            .onReceive(NotificationCenter.default.publisher(for: .favCoversUpdated)) { _ in
                reloadLists()
            }
        }
    }

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        switch mode {
        case .search:
            searchContent(width: width)
        case .favorites:
            Group {
                if favorites.isEmpty {
                    placeholder(icon: "heart", title: "还没有收藏", detail: "在专辑页右上角点心形收藏")
                } else {
                    List(favorites) { f in
                        NavigationLink {
                            AlbumView(
                                card: SharedBridge.BookCard(
                                    bookUrl: f.bookUrl, title: f.title, author: f.author,
                                    coverUrl: f.coverUrl, albumId: f.albumId,
                                    trackCount: 0, playCount: 0, isFinished: nil),
                                sourceId: f.sourceId)
                        } label: {
                            favRow(f, width: width)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            // 进收藏页就把封面空白的收藏后台补一遍；补完会收到 .favCoversUpdated 重读
            .onAppear {
                FavCoverFix.startIfNeeded()
            }
        case .recent:
            if recent.isEmpty {
                placeholder(icon: "clock", title: "还没有播放记录", detail: "点一集开始播放就会记录")
            } else {
                List(recent) { r in
                    // P2-3：点一条直接续播 —— 用记录里的 sourceId 取地址
                    Button {
                        playRecent(r)
                    } label: {
                        recentRow(r)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
    }

    // MARK: - 搜索页签

    @ViewBuilder
    private func searchContent(width: CGFloat) -> some View {
        if enabledCount == 0 {
            noSourcesView
        } else if !search.hasSearched {
            placeholder(icon: "books.vertical",
                        title: "输入关键词开始搜索",
                        detail: "所有启用的书源会同时搜索，结果按来源分组")
        } else {
            VStack(spacing: 0) {
                if search.isSearching {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(height: 2)
                        .padding(.horizontal)
                }
                if search.isEmptyResult {
                    emptyResultView
                } else {
                    // 有源出结果了才显示筛选条：只剩一个「全部」的空条子没意义
                    if !chipGroups.isEmpty {
                        sourceChips
                    }
                    resultList(width: width)
                }
            }
        }
    }

    // MARK: - 源筛选条

    /// 有结果的源（名称·数量），顺序和分组列表一致
    private var chipGroups: [MultiSourceSearch.SourceGroup] {
        search.groups.filter { !$0.books.isEmpty }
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
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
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
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Text("\(count)").monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(selected ? Theme.accent : Color.primary)
            .background(
                Capsule(style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.16) : Color.secondary.opacity(0.1))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(selected ? Theme.accent : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func isExpanded(_ id: String) -> Bool {
        expandedGroups.contains(id)
    }

    /// 这个源这一屏该露的书：展开后全给，否则只给前 collapsedCount 本
    private func shownBooks(_ group: MultiSourceSearch.SourceGroup) -> [SharedBridge.BookCard] {
        guard !isExpanded(group.id) else {
            return group.books
        }
        return Array(group.books.prefix(collapsedCount))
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
            .padding(.bottom, 24)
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

                Button {
                    searchAllSources(keyword.trimmingCharacters(in: .whitespacesAndNewlines))
                } label: {
                    Label("用其他源搜", systemImage: "square.stack.3d.up")
                }
                .buttonStyle(GlassButtonStyle())
            }
            .padding(.bottom, 24)
        }
    }

    private func resultList(width: CGFloat) -> some View {
        List {
            if !search.pinned.isEmpty {
                Section {
                    ForEach(search.pinned, id: \.bookUrl) { card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: sourceOf(card))
                        } label: {
                            row(card, width: width)
                        }
                    }
                } header: {
                    Text(sourceName(search.pinned[0].sourceId))
                } footer: {
                    if let hint = search.pinnedHint {
                        Text(hint)
                    }
                }
            }

            ForEach(shownGroups) { group in
                Section {
                    if group.books.isEmpty {
                        Text("\(group.name) 搜索中…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(shownBooks(group), id: \.bookUrl) { card in
                            NavigationLink {
                                AlbumView(card: card, sourceId: sourceOf(card))
                            } label: {
                                row(card, width: width)
                            }
                        }
                        // 默认只露前几本：一个源几十本会把别的源全顶出屏幕
                        if group.books.count > collapsedCount {
                            Button {
                                toggleExpanded(group.id)
                            } label: {
                                Text(isExpanded(group.id) ? "收起" : "展开全部 \(group.books.count) 本")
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
                                    .foregroundStyle(.secondary)
                                Spacer()
                            }
                        }
                    }
                } header: {
                    Text(group.books.isEmpty ? group.name : "\(group.name) · \(group.books.count) 本")
                }
            }

            // 没结果的源逐个 / 汇总列出；全是被跳过的也要显示那一句「已跳过 N 个书源」
            if !search.footerGroups.isEmpty || search.skippedCount > 0 {
                Section {
                    Text(search.footerText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // 还没出结果的模板站折叠成一行 + 「不等了」，不再每个源占一行「搜索中…」
            if !search.pendingTemplates.isEmpty {
                Section {
                    HStack {
                        Text(search.queuedSummary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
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
    }

    private func toggleExpanded(_ id: String) {
        if expandedGroups.contains(id) {
            expandedGroups.remove(id)
        } else {
            expandedGroups.insert(id)
        }
    }

    /// 喜马拉雅两路都不通时，去「浏览」用模板站 + 免登录源接着搜同一本书
    private func searchAllSources(_ kw: String) {
        // 通知不回放：分类页第一次才被创建时收不到，所以同时把关键词放进待办箱，它出现后自己来取
        BrowseInbox.pendingKeyword = kw
        NotificationCenter.default.post(name: .browseSearchKeyword, object: kw)
        TabRouter.switchTo(1)
    }

    /// 只在提交时触发一次多源搜索
    private func submitSearch() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        beginSearch()
    }

    /// 新一轮搜索：源筛选和展开状态都归零（上一轮选的源 / 展开的源在新一轮里可能没结果）
    private func beginSearch() {
        sourceFilter = nil
        expandedGroups.removeAll()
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

    private func row(_ c: SharedBridge.BookCard, width: CGFloat) -> some View {
        HStack(spacing: 12) {
            CoverImage(c.coverUrl, cornerRadius: Layout.radiusThumb)
                .frame(width: Layout.coverSize(width), height: Layout.coverSize(width))
            VStack(alignment: .leading, spacing: 4) {
                Text(c.title).font(.headline).lineLimit(2)
                HStack(spacing: 6) {
                    // 「这是喜马拉雅的」「这是 B 站的」—— 每条结果都标来源
                    SourceCapsule(name: sourceName(c.sourceId), kind: kindOf(c.sourceId))
                    Text(c.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 8) {
                    if c.trackCount > 0 { Text("\(c.trackCount) 集") }
                    if c.playCount > 0 { Text("\(fmt(c.playCount)) 播放") }
                    if c.isFinished == true { Text("已完结") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    /// 最近播放行：书名 + 集名 + 用的哪个源 + 点了就从那集续播
    private func recentRow(_ r: LocalStore.Recent) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "play.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 4) {
                Text(r.episodeTitle).font(.subheadline).lineLimit(1)
                Text(r.bookTitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(sourceName(r.sourceId)).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    /// 点最近记录 → 还原成 EpisodeRow 交给播放器，sourceId 用记录里那个
    private func playRecent(_ r: LocalStore.Recent) {
        Player.shared.playEpisode(LocalStore.recentEpisode(r),
                                  book: LocalStore.recentBook(r),
                                  sourceId: r.sourceId)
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

    private func favRow(_ f: LocalStore.Favorite, width: CGFloat) -> some View {
        HStack(spacing: 12) {
            CoverImage(f.coverUrl, cornerRadius: Layout.radiusThumb)
                .frame(width: Layout.coverSize(width) * 0.8,
                       height: Layout.coverSize(width) * 0.8)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.subheadline).lineLimit(2)
                Text(f.author).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func placeholder(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(.secondary)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func fmt(_ n: Int64) -> String {
        n >= 10_000 ? String(format: "%.1f万", Double(n) / 10_000) : "\(n)"
    }

    private func reloadLists() {
        favorites = LocalStore.loadFavorites()
        recent = LocalStore.loadRecent()
    }

}
