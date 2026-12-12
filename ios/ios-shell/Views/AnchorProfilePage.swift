import SwiftUI

/// 主播主页（B2）。数据来自 B1 的四个契约点，全部集中在 AnchorProfileModel 里：
///   1) SharedBridge.anchorUidOf(albumId:)          —— 专辑 → 主播 uid（入口用）
///   2) SharedBridge.anchorProfile(uid:)            —— 主播资料
///   3) SharedBridge.anchorTracks(uid:pageId:pageSize:) —— 声音分页
///   4) SharedBridge.anchorAlbums(uid:pageId:pageSize:) —— 专辑分页
///
/// 硬规则：**不显示「共 N 个」**（只显示分页内容）；粉丝数可以显示。

// MARK: - 页面内的轻量模型

struct AnchorProfileInfo: Equatable {
    let uid: Int64
    let name: String
    let avatarUrl: String
    let signature: String
    let followers: Int64
    let region: String
    let isVip: Bool
}

struct AnchorTrackItem: Identifiable, Equatable {
    let id: String
    let title: String
    let durationMs: Int64
    /// 0 = 不显示
    let playCount: Int64
}

enum AnchorTab: String, CaseIterable, Identifiable {
    case albums = "专辑"
    case tracks = "声音"
    var id: String { rawValue }
}

// MARK: - 数据模型

@MainActor
final class AnchorProfileModel: ObservableObject {
    let uid: Int64
    /// 入口专辑 id：`anchorAlbums` 返回空时用它走 `anchorOtherAlbums` 兜底（0 = 没有入口专辑）
    let seedAlbumId: Int64

    @Published private(set) var profile: AnchorProfileInfo?
    @Published private(set) var albums: [SharedBridge.BookCard] = []
    @Published private(set) var tracks: [AnchorTrackItem] = []
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    @Published private(set) var reachedEnd = false
    @Published private(set) var failed = false
    /// 【B2】后台全量翻页失败（不是「没有更多」）：列表保留，给重试入口
    @Published private(set) var fillFailed = false
    /// 正在后台翻页（此时滚动补页不参与，避免两个 owner 抢同一页）
    @Published private(set) var filling = false

    private var pageId = 1
    private let pageSize = 30
    private var tab: AnchorTab = .albums
    private var started = false
    /// 【B2】代次：reload / 切页签 / 离开页面都会 +1，旧任务回来不得写状态
    private var generation = 0
    private var fillTask: Task<Void, Never>?
    /// 专辑分页的唯一游标（后台翻页与「加载更多」都用它）
    private var albumsNextPage = 2
    private var albumsTotal: Int64 = 0

    init(uid: Int64, seedAlbumId: Int64 = 0) {
        self.uid = uid
        self.seedAlbumId = seedAlbumId
    }

    func start() async {
        guard !started else { return }
        started = true
        // 【B2】资料与首屏并行：以前是「先等首页（含可能的 seed 兜底）再取资料」，
        // 列表慢会把头像/粉丝一起拖住。
        async let p: AnchorProfileInfo? = Self.fetchProfile(uid: uid)
        await reload(tab: .albums)
        // 无论走没走 if 分支都要 await（async let 不允许悬空到作用域结束）
        let fetched = await p
        if profile == nil { profile = fetched }
    }

    func switchTab(_ t: AnchorTab) async {
        guard t != tab else { return }
        await reload(tab: t)
    }

    func reload(tab newTab: AnchorTab) async {
        generation += 1
        let gen = generation
        cancelFill()
        tab = newTab
        loading = true
        failed = false
        fillFailed = false
        reachedEnd = false
        pageId = 1
        albumsNextPage = 2
        albumsTotal = 0
        albums = []
        tracks = []
        await loadPage(first: true)
        guard gen == generation else { return }
        loading = false
        if newTab == .albums, !reachedEnd, !failed {
            filling = true
            fillTask = Task { [weak self] in await self?.fillAllAlbums(gen: gen) }
        }
        // 资料失败后重试列表时也要重取资料（原来只刷列表，profile 会一直是 nil）
        if profile == nil { profile = await Self.fetchProfile(uid: uid) }
    }

    /// 离开页面 / 重新加载时停掉后台翻页
    func cancelFill() {
        fillTask?.cancel()
        fillTask = nil
        filling = false
    }

    /// 把剩下的专辑页翻完（单 owner、顺序翻、失败不推进）。
    /// 每拿到一页就 merge 并发布，用户能看到列表慢慢变长。
    private func fillAllAlbums(gen: Int) async {
        defer { if gen == generation { filling = false; fillTask = nil } }
        let maxPages = 20          // 按页计数（不是按轮）：30 × 20 = 600 本
        var fetched = 0
        while !reachedEnd, fetched < maxPages {
            if Task.isCancelled || gen != generation { return }
            let page = albumsNextPage
            guard let res = await Self.fetchAlbumsPage(uid: uid, pageId: page, pageSize: pageSize) else {
                // 失败 ≠ 空页：停在当前页，不推进游标，留重试入口
                guard gen == generation else { return }
                fillFailed = true
                return
            }
            guard !Task.isCancelled, gen == generation else { return }
            fetched += 1
            albumsNextPage = page + 1
            albumsTotal = max(albumsTotal, res.total)
            if res.items.isEmpty { reachedEnd = true; break }
            appendAlbums(res.items)
            if res.items.count < pageSize { reachedEnd = true }
            if albumsTotal > 0, Int64(albums.count) >= albumsTotal { reachedEnd = true }
        }
        guard gen == generation else { return }
        recordSnapshot()
    }

    /// 统一按 albumId 去重追加（bookUrl 为空的兜底用 albumId 字符串）
    private func appendAlbums(_ items: [SharedBridge.BookCard]) {
        var seen = Set(albums.map { Self.albumKey($0) })
        for item in items where seen.insert(Self.albumKey(item)).inserted {
            albums.append(item)
        }
    }

    private func recordSnapshot() {
        guard !albums.isEmpty else { return }
        let snapshot = albums.map {
            (albumId: $0.albumId, title: $0.title, trackCount: Int($0.trackCount))
        }
        let anchorName = profile?.name ?? ""
        _ = LocalStore.recordAnchorSnapshot(uid: uid,
                                            name: anchorName.isEmpty ? "主播" : anchorName,
                                            albums: snapshot)
    }

    func loadMoreIfNeeded(currentId: String) async {
        guard !loading, !loadingMore, !reachedEnd else { return }
        // 专辑由 fillAllAlbums 单 owner 翻页；这里只管声音
        guard tab == .tracks else { return }
        let isLast = tracks.last?.id == currentId
        guard isLast else { return }
        loadingMore = true
        pageId += 1
        await loadPage(first: false)
        loadingMore = false
    }

    /// 专辑「加载更多」（后台翻页已停且还有下一页时用）
    func loadMoreAlbums() async {
        guard tab == .albums, !loading, !loadingMore, !filling, !reachedEnd else { return }
        loadingMore = true
        defer { loadingMore = false }
        let page = albumsNextPage
        guard let res = await Self.fetchAlbumsPage(uid: uid, pageId: page, pageSize: pageSize) else {
            fillFailed = true
            return
        }
        fillFailed = false
        albumsNextPage = page + 1
        albumsTotal = max(albumsTotal, res.total)
        if res.items.isEmpty { reachedEnd = true; return }
        appendAlbums(res.items)
        if res.items.count < pageSize { reachedEnd = true }
        if albumsTotal > 0, Int64(albums.count) >= albumsTotal { reachedEnd = true }
    }

    private func loadPage(first: Bool) async {
        switch tab {
        case .albums:
            guard let res = await Self.fetchAlbumsPage(uid: uid, pageId: pageId, pageSize: pageSize) else {
                handleLoadFailure(first: first)
                return
            }
            failed = false
            albumsTotal = max(albumsTotal, res.total)
            // 【真机反馈 2026-12-12】uid 通道空、但入口带了专辑 id → 用「同主播其他作品」兜底。
            // 【B2】保留入口专辑（以前会把它过滤掉，结果只返回它时整页变空）；
            // 这是「相似推荐」子集，不是全量，所以直接收口、不再翻页。
            if res.items.isEmpty, first, seedAlbumId > 0 {
                let works = await SharedBridge.anchorOtherAlbums(albumId: seedAlbumId)
                if !works.isEmpty {
                    appendAlbums(works)
                    reachedEnd = true
                    recordSnapshot()
                    return
                }
            }
            if res.items.isEmpty {
                reachedEnd = true
            } else {
                appendAlbums(res.items)
                albumsNextPage = pageId + 1
                if res.items.count < pageSize { reachedEnd = true }
                if albumsTotal > 0, Int64(albums.count) >= albumsTotal { reachedEnd = true }
                // 【H1】首屏记一次快照（基线）；全量翻完后 fillAllAlbums 会再记一次完整的
                if first { recordSnapshot() }
            }
        case .tracks:
            guard let page = await Self.fetchTracks(uid: uid, pageId: pageId, pageSize: pageSize) else {
                handleLoadFailure(first: first)
                return
            }
            failed = false
            if page.isEmpty {
                reachedEnd = true
            } else {
                tracks += page
                if page.count < pageSize { reachedEnd = true }
            }
        }
    }

    /// 请求失败 / 超时：只在这里置 failed。空列表是「这个主播没有内容」，不是失败。
    private func handleLoadFailure(first: Bool) {
        if first {
            failed = true
            reachedEnd = true
        } else {
            // 续页失败不覆盖已加载内容：回退页码，滚动哨兵下次还重试这一页
            pageId = max(1, pageId - 1)
        }
    }

    static func albumKey(_ c: SharedBridge.BookCard) -> String {
        c.bookUrl.isEmpty ? String(c.albumId) : c.bookUrl
    }

    // MARK: - 契约点（B1 落地后只需改这四处映射）

    /// 契约 2：主播资料
    private static func fetchProfile(uid: Int64) async -> AnchorProfileInfo? {
        guard let p = await SharedBridge.anchorProfile(uid: uid) else { return nil }
        // 【B1 对齐】AnchorProfileCard 的字段名：nickName / coverUrl / fansCount / province + city
        let region = [p.province, p.city].filter { !$0.isEmpty }.joined(separator: " · ")
        return AnchorProfileInfo(uid: p.uid,
                                 name: p.nickName,
                                 avatarUrl: p.coverUrl,
                                 signature: p.signature,
                                 followers: p.fansCount,
                                 region: region,
                                 isVip: p.isVip)
    }

    /// 契约 3：声音分页
    private static func fetchTracks(uid: Int64, pageId: Int, pageSize: Int) async -> [AnchorTrackItem]? {
        // 【B1 对齐】方法名 anchorTracks(anchorId:page:pageSize:)，返回 AnchorTracksPage?
        // 【B4】failed 现在是真实值：失败必须当失败，不能当「没有声音」
        guard let pageData = await SharedBridge.anchorTracks(anchorId: uid, page: pageId, pageSize: pageSize),
              !pageData.failed else { return nil }
        return pageData.items.map { r in
            AnchorTrackItem(id: String(r.id),
                            title: r.title,
                            durationMs: r.durationSec * 1000,
                            playCount: r.playCount)
        }
    }

    /// 契约 4：专辑分页（带 totalCount：以前丢掉它，只能靠「满页就继续」盲翻）
    private static func fetchAlbumsPage(uid: Int64, pageId: Int, pageSize: Int) async -> (items: [SharedBridge.BookCard], total: Int64)? {
        guard let pageData = await SharedBridge.anchorAlbums(anchorId: uid, page: pageId, pageSize: pageSize),
              !pageData.failed else { return nil }
        let items = pageData.items.map { a in
            SharedBridge.BookCard(
                bookUrl: "https://www.ximalaya.com/album/\(a.id)",
                title: a.title,
                author: "",
                coverUrl: a.coverUrl,
                albumId: a.id,
                trackCount: a.trackCount,
                playCount: a.playCount,
                isFinished: a.isFinished,
                intro: a.intro,
                sourceId: "ximalaya"
            )
        }
        return (items, pageData.totalCount)
    }
}

extension AnchorProfilePage {
    /// 契约 1：专辑 → 主播 uid（入口用）。0 = 拿不到，调用方保持纯文本。
    static func uid(forAlbum albumId: Int64) async -> Int64 {
        guard albumId > 0 else { return 0 }
        return await SharedBridge.anchorUidOfAlbum(albumId: albumId)
    }
}

// MARK: - 页面

struct AnchorProfilePage: View {
    let uid: Int64
    let fallbackName: String

    @StateObject private var model: AnchorProfileModel
    @State private var tab: AnchorTab = .albums
    /// 关注状态：纯本地（LocalStore），进页面读一次，点一下翻转
    @State private var following = false

    init(uid: Int64, fallbackName: String = "", seedAlbumId: Int64 = 0) {
        self.uid = uid
        self.fallbackName = fallbackName
        // 【真机反馈 2026-12-12】从专辑页进来时把当前专辑 id 带进来：
        // anchorAlbums(uid) 对部分主播会返回空（老接口只认 uid，主播页就空成「还没有专辑」），
        // 而 albumOtherAlbums(albumId) 是同一批数据且实测可用 —— 空时用它兜底。
        _model = StateObject(wrappedValue: AnchorProfileModel(uid: uid, seedAlbumId: seedAlbumId))
    }

    private var name: String {
        let n = model.profile?.name ?? ""
        return n.isEmpty ? fallbackName : n
    }

    var body: some View {
        ScrollView {
            VStack(spacing: DS.Space.l) {
                header
                segmented
                content
            }
            .padding(.top, DS.Space.l)
        }
        .background(backdrop)
        .modifier(MiniBarSpacerModifier())
        .navigationTitle(name.isEmpty ? "主播" : name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
        .onAppear { following = LocalStore.isFollowingAnchor(uid) }
        .onDisappear { model.cancelFill() }
        // 【B2】资料回来后补全已关注记录（只更新资料，不翻转关注状态）
        .onChange(of: model.profile) { _, p in
            guard let p, following else { return }
            LocalStore.updateFollowedAnchorProfile(uid: p.uid, name: p.name, avatarUrl: p.avatarUrl,
                                                   signature: p.signature, followers: p.followers,
                                                   region: p.region)
        }
    }

    // MARK: 背景（模糊 + 暗色遮罩）

    private var backdrop: some View {
        ZStack {
            DS.Palette.surface
            CoverImage(model.profile?.avatarUrl ?? "", cornerRadius: 0)
                .scaledToFill()
                .blur(radius: 40, opaque: true)
                .opacity(0.55)
            DS.Palette.pageScrim
        }
        .ignoresSafeArea()
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: DS.Space.m) {
            CoverImage(model.profile?.avatarUrl ?? "", cornerRadius: DS.Radius.full)
                .frame(width: 76, height: 76)
                .overlay(Circle().strokeBorder(DS.Palette.avatarRing, lineWidth: 1))
            HStack(spacing: DS.Space.s) {
                Text(name.isEmpty ? "主播" : name)
                    .font(DS.Font.headline)
                    .foregroundStyle(DS.Palette.onSurface)
                if model.profile?.isVip == true {
                    Text("VIP")
                        .font(DS.Font.caption.weight(.semibold))
                        .foregroundStyle(DS.Palette.onPrimaryContainer)
                        .padding(.horizontal, DS.Space.s)
                        .padding(.vertical, DS.Space.xxs)
                        .background(Capsule().fill(DS.Palette.primaryContainer))
                }
            }
            if let p = model.profile {
                if !p.signature.isEmpty {
                    Text(p.signature)
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DS.Space.xl)
                }
                HStack(spacing: DS.Space.l) {
                    if p.followers > 0 {
                        meta("粉丝", CountFmt.play(p.followers))
                    }
                    if !p.region.isEmpty {
                        meta("地区", p.region)
                    }
                }
            }
            followButton
        }
        .padding(.horizontal, DS.Space.l)
    }

    /// 关注按钮：**纯本地关注**（不上报、不依赖登录，换机不同步）。
    /// 资料还没回来时也能点：uid 是入口带进来的，名字用 fallbackName 兜底；
    /// 资料到达后由 `.onChange(of: model.profile)` 自动补全，不需要再点一次。
    private var followButton: some View {
        Button {
            let p = model.profile
            following = LocalStore.toggleFollowAnchor(
                uid: uid,
                name: p?.name ?? fallbackName,
                avatarUrl: p?.avatarUrl ?? "",
                signature: p?.signature ?? "",
                followers: p?.followers ?? 0,
                region: p?.region ?? ""
            )
        } label: {
            Text(following ? "已关注" : "+ 关注")
                .font(DS.Font.caption.weight(.semibold))
                .foregroundStyle(following ? DS.Palette.primary : DS.Palette.onPrimary)
                .padding(.horizontal, DS.Space.l)
                .frame(minHeight: DS.Glass.Row.md)
                .background {
                    if following {
                        Capsule().strokeBorder(DS.Palette.primary.opacity(0.6), lineWidth: 1)
                    } else {
                        Capsule().fill(DS.Palette.primary)
                    }
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(following ? "取消关注" : "关注")
    }

    private func meta(_ title: String, _ value: String) -> some View {
        VStack(spacing: DS.Space.xxs) {
            Text(value).font(DS.Font.subheadline.weight(.semibold))
                .foregroundStyle(DS.Palette.onSurface)
            Text(title).font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
        }
    }

    // MARK: 分段

    private var segmented: some View {
        HStack(spacing: DS.Space.xs) {
            ForEach(AnchorTab.allCases) { t in
                let on = tab == t
                Button {
                    withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { tab = t }
                    Task { await model.switchTab(t) }
                } label: {
                    Text(t.rawValue)
                        .font(DS.Font.caption.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
                        .padding(.horizontal, DS.Space.l)
                        // 【P2-13 2026-12-11】height → minHeight：常规字号下 chip 文字远矮于 40，布局逐字不变；
                        // 无障碍大字号下文字长高时 chip 跟着长，不再削字（与 :296 的关注按钮同口径）。
                        .frame(minHeight: DS.Glass.Row.md)
                        .background {
                            // 【G-01a】选中 chip 只留「填充 + 顶部高光」。
                            // 外层 :346 已经是 .dsGlass(.container)，这里再套一次 dsGlass 就是玻璃叠玻璃
                            // （DESIGN.md:305「玻璃不叠玻璃」/ :388「禁止再加一层光/阴影/渐变解决层次」）。
                            // 高光直接取 DS.Glass.specular 令牌，不自己拼 material/fill/shadow。
                            if on {
                                Capsule(style: .continuous)
                                    .fill(DS.Palette.primaryContainer)
                                    .overlay(alignment: .top) { DS.Glass.specular(for: DS.Radius.full) }
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? AccessibilityTraits.isSelected : [])
            }
        }
        .padding(DS.Space.xs)
        .dsGlass(.container, radius: DS.Radius.full)
    }

    // MARK: 列表

    @ViewBuilder
    private var content: some View {
        if model.failed && currentListIsEmpty {
            SurfaceEmptyState(icon: "exclamationmark.triangle",
                              title: "加载失败",
                              detail: "网络异常或请求超时，请稍后再试",
                              actionTitle: "重试") {
                Task { await model.reload(tab: tab) }
            }
            .padding(.top, DS.Space.xxl)
        } else if model.loading && currentListIsEmpty {
            ProgressView().padding(.top, DS.Space.xxl)
        } else if currentListIsEmpty {
            if tab == .albums {
                SurfaceEmptyState(icon: "square.stack",
                                  title: "这个主播还没有专辑",
                                  detail: "换个主播看看，或稍后再来")
            } else {
                SurfaceEmptyState(icon: "waveform",
                                  title: "这个主播还没有声音",
                                  detail: "换个主播看看，或稍后再来")
            }
        } else if tab == .albums {
            albumsList
        } else {
            tracksList
        }
    }

    private var currentListIsEmpty: Bool {
        tab == .albums ? model.albums.isEmpty : model.tracks.isEmpty
    }

    private var albumsList: some View {
        LazyVGrid(columns: gridColumns, spacing: DS.Space.l) {
            ForEach(model.albums, id: \.stableId) { card in
                NavigationLink {
                    AlbumView(card: card, sourceId: card.sourceId)
                } label: {
                    GridPosterCard(card: card)
                }
                .buttonStyle(.plain)
            }
            // 【B2】后台翻页失败 ≠ 没有更多：给重试；翻页停了但还有下一页：给「加载更多」
            if model.fillFailed {
                Button("加载失败，点这里重试") {
                    Task { await model.reload(tab: .albums) }
                }
                .font(DS.Font.caption)
                .frame(minHeight: DS.hitTarget)
                .gridCellColumns(3)
            } else if !model.filling, !model.reachedEnd, !model.albums.isEmpty {
                Button("加载更多") {
                    Task { await model.loadMoreAlbums() }
                }
                .font(DS.Font.caption)
                .frame(minHeight: DS.hitTarget)
                .gridCellColumns(3)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .padding(.bottom, DS.Space.xl)
    }

    private var tracksList: some View {
        LazyVStack(spacing: 0) {
            ForEach(model.tracks) { item in
                HStack(spacing: DS.Space.m) {
                    VStack(alignment: .leading, spacing: DS.Space.xxs) {
                        Text(item.title)
                            .font(DS.Font.subheadline)
                            .foregroundStyle(DS.Palette.onSurface)
                            .lineLimit(2)
                        if item.durationMs > 0 {
                            Text(durationText(item.durationMs))
                                .font(DS.Font.caption)
                                // 等宽数字：滚动时「12:34」不会因为数字宽度不同而左右跳
                                .monospacedDigit()
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                    }
                    Spacer(minLength: DS.Space.s)
                    if item.playCount > 0 {
                        Text(CountFmt.play(item.playCount))
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                .padding(.horizontal, Layout.hPadding)
                .padding(.vertical, DS.Space.m)
                .task { await model.loadMoreIfNeeded(currentId: item.id) }
                Divider().padding(.leading, Layout.hPadding)
            }
        }
        .padding(.bottom, DS.Space.xl)
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: GridPosterCard.columnSpacing), count: 3)
    }

    private func durationText(_ ms: Int64) -> String {
        let s = ms / 1000
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
