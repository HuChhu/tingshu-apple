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

    private var pageId = 1
    private let pageSize = 30
    private var tab: AnchorTab = .albums
    private var started = false

    init(uid: Int64, seedAlbumId: Int64 = 0) {
        self.uid = uid
        self.seedAlbumId = seedAlbumId
    }

    func start() async {
        guard !started else { return }
        started = true
        await reload(tab: .albums)
        // 资料与第一个页签并行；资料失败不影响列表
        if profile == nil { profile = await Self.fetchProfile(uid: uid) }
    }

    func switchTab(_ t: AnchorTab) async {
        guard t != tab else { return }
        tab = t
        await reload(tab: t)
    }

    func reload(tab newTab: AnchorTab) async {
        tab = newTab
        loading = true
        failed = false
        reachedEnd = false
        pageId = 1
        albums = []
        tracks = []
        await loadPage(first: true)
        loading = false
        // 【真机反馈 2026-12-12】以前只拉第 1 页（30 条），用户看到「才这么几本」。
        // 首屏出来后后台继续把剩余页翻完，边翻边刷 —— 喜马主播动辄几十上百个专辑。
        if newTab == .albums, !reachedEnd {
            Task { await fillAllAlbums() }
        }
    }

    /// 把剩下的专辑页翻完（并发 2，最多 20 页 = 600 本）。
    /// 每拿到一页就 merge 并发布，用户能看到列表慢慢变长，而不是等全部完成。
    private func fillAllAlbums() async {
        guard seedAlbumId >= 0 else { return }
        var next = pageId + 1
        let cap = 20
        var rounds = 0
        while !reachedEnd, rounds < cap {
            rounds += 1
            let p1 = next
            let p2 = next + 1
            async let a = Self.fetchAlbums(uid: uid, pageId: p1, pageSize: pageSize)
            async let b = Self.fetchAlbums(uid: uid, pageId: p2, pageSize: pageSize)
            let (pageA, pageB) = await (a, b)
            var got = 0
            for page in [pageA, pageB] {
                guard let page, !page.isEmpty else { continue }
                got += page.count
                await MainActor.run {
                    var seen = Set(albums.map { Self.albumKey($0) })
                    for item in page where seen.insert(Self.albumKey(item)).inserted {
                        albums.append(item)
                    }
                }
                if page.count < pageSize { await MainActor.run { reachedEnd = true } }
            }
            next += 2
            if got == 0 { break }
            if Task.isCancelled { break }
        }
    }

    func loadMoreIfNeeded(currentId: String) async {
        guard !loading, !loadingMore, !reachedEnd else { return }
        let isLast: Bool
        switch tab {
        case .albums: isLast = albums.last.map { Self.albumKey($0) == currentId } ?? false
        case .tracks: isLast = tracks.last?.id == currentId
        }
        guard isLast else { return }
        loadingMore = true
        pageId += 1
        await loadPage(first: false)
        loadingMore = false
    }

    private func loadPage(first: Bool) async {
        switch tab {
        case .albums:
            guard let page = await Self.fetchAlbums(uid: uid, pageId: pageId, pageSize: pageSize) else {
                handleLoadFailure(first: first)
                return
            }
            failed = false
            // 【真机反馈 2026-12-12】uid 通道空、但入口带了专辑 id → 用「同主播其他作品」兜底，
            // 否则主播页永远显示「这个主播还没有专辑」（专辑页底部明明有 4 本）。
            if page.isEmpty, first, seedAlbumId > 0 {
                let works = await SharedBridge.anchorOtherAlbums(albumId: seedAlbumId)
                if !works.isEmpty {
                    albums = works.filter { $0.albumId != seedAlbumId }
                    reachedEnd = true
                    return
                }
            }
            if page.isEmpty {
                reachedEnd = true
            } else {
                albums += page
                if page.count < pageSize { reachedEnd = true }
                // 【H1】打开主播页顺手记一次快照：这是「上次看到多少集」的基线。
                // 只在第一页记（后续页是同一批专辑的续页，重复写没有意义）。
                if first {
                    let snapshot = page.map {
                        (albumId: $0.albumId, title: $0.title, trackCount: Int($0.trackCount))
                    }
                    let anchorName = (profile?.name ?? "")
                    _ = LocalStore.recordAnchorSnapshot(uid: uid,
                                                       name: anchorName.isEmpty ? "主播" : anchorName,
                                                       albums: snapshot)
                }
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
        guard let pageData = await SharedBridge.anchorTracks(anchorId: uid, page: pageId, pageSize: pageSize),
              !pageData.failed else { return nil }
        return pageData.items.map { r in
            AnchorTrackItem(id: String(r.id),
                            title: r.title,
                            durationMs: r.durationSec * 1000,
                            playCount: r.playCount)
        }
    }

    /// 契约 4：专辑分页
    private static func fetchAlbums(uid: Int64, pageId: Int, pageSize: Int) async -> [SharedBridge.BookCard]? {
        // 【B1 对齐】方法名 anchorAlbums(anchorId:page:pageSize:)，返回 AnchorAlbumsPage?
        // AnchorAlbumItem 要转成 BookCard 才能复用 GridPosterCard / AlbumView
        guard let pageData = await SharedBridge.anchorAlbums(anchorId: uid, page: pageId, pageSize: pageSize),
              !pageData.failed else { return nil }
        return pageData.items.map { a in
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
    /// 资料还没回来时也能点：uid 是入口带进来的，名字用 fallbackName 兜底，
    /// 等资料到了再点一次会把昵称/头像补成真的（同名 uid 是同一行，不会重复）。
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
                .task { await model.loadMoreIfNeeded(currentId: AnchorProfileModel.albumKey(card)) }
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
