import SwiftUI

/// 榜单分组（T3）：rankGroup/categories 的 rankingLists[]。
/// 数据来源（引擎 T1）：SharedBridge.rankGroups(categoryId:)
///   热播榜 432 / 畅销榜 488 / 口碑榜 534（displayName/rankingRule 原样来自接口）。
struct RankGroupItem: Identifiable, Equatable {
    let id: Int64
    let title: String
    let rule: String
}

/// 榜单专辑页（T3）：rankingList/album 的 totalCount + 专辑列表。
/// 数据来源（引擎 T1）：SharedBridge.rankAlbums(rankingListId:page:pageSize:)
struct RankAlbumPage {
    let total: Int
    let books: [SharedBridge.BookCard]
}

/// 一个榜单的翻页状态机：切 Tab 换代重取，续页去重，最多 5 页（totalCount=100 / 20）。
@MainActor
final class RankListModel: ObservableObject {
    let categoryId: Int64
    private let focusTitle: String
    private let pageSize = 20
    /// 官方榜单 totalCount=100，pageSize 20 → 5 页；多一页也不取
    private let maxPages = 5

    @Published private(set) var groups: [RankGroupItem] = []
    @Published private(set) var selectedId: Int64 = 0
    @Published private(set) var books: [SharedBridge.BookCard] = []
    @Published private(set) var total = 0
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    @Published private(set) var loadMoreFailed = false
    @Published private(set) var reachedEnd = false
    @Published private(set) var errorText: String?

    private var page = 0
    private var generation = 0
    private var started = false

    init(categoryId: Int64, focusTitle: String = "") {
        self.categoryId = categoryId
        self.focusTitle = focusTitle
    }

    var currentGroup: RankGroupItem? {
        groups.first { $0.id == selectedId }
    }

    var canLoadMore: Bool {
        !loading && !loadingMore && !loadMoreFailed && !reachedEnd && !books.isEmpty
    }

    func start() async {
        guard !started else { return }
        started = true
        loading = true
        errorText = nil
        let got = await SharedBridge.rankGroups(categoryId: categoryId)
        groups = got
        guard !got.isEmpty else {
            loading = false
            errorText = "榜单暂时取不到，请检查网络后重试。"
            return
        }
        if !focusTitle.isEmpty, let hit = got.first(where: { $0.title == focusTitle }) {
            selectedId = hit.id
        } else {
            selectedId = got[0].id
        }
        await loadPage(reset: true)
    }

    func reload() async {
        started = false
        groups = []
        books = []
        total = 0
        selectedId = 0
        await start()
    }

    func select(_ id: Int64) async {
        guard id != selectedId else { return }
        selectedId = id
        await loadPage(reset: true)
    }

    func loadMore() {
        guard canLoadMore else { return }
        Task { await loadPage(reset: false) }
    }

    func retryMore() {
        loadMoreFailed = false
        loadMore()
    }

    private func loadPage(reset: Bool) async {
        generation += 1
        let gen = generation
        if reset {
            page = 0
            books = []
            total = 0
            reachedEnd = false
            loadMoreFailed = false
            loading = true
        } else {
            loadingMore = true
        }
        errorText = nil
        let next = page + 1
        let got = await SharedBridge.rankAlbums(rankingListId: selectedId,
                                                page: next, pageSize: pageSize)
        // 切 Tab / 重试时旧请求回来不能碰新一轮
        guard gen == generation else { return }
        loading = false
        loadingMore = false
        guard let got else {
            if reset {
                errorText = "榜单详情取不到，请稍后重试。"
            } else {
                loadMoreFailed = true
            }
            return
        }
        page = next
        total = got.total
        let seen = Set(books.map { $0.bookUrl })
        let fresh = got.books.filter { !seen.contains($0.bookUrl) }
        books = reset ? got.books : books + fresh
        let pagesByTotal = got.total > 0 ? (got.total + pageSize - 1) / pageSize : maxPages
        reachedEnd = page >= min(maxPages, max(1, pagesByTotal))
            || (got.total > 0 && books.count >= got.total)
            || got.books.isEmpty
    }
}

/// 排行榜页（T3）：入口是分类页 139 的「排行榜」；也可被旧 RankBoardView 壳复用。
/// 不自带 NavigationStack —— 由调用方所在的栈 push 进来。
struct RankListView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let categoryId: Int64
    var focusTitle: String = ""

    @StateObject private var model: RankListModel

    init(categoryId: Int64, focusTitle: String = "") {
        self.categoryId = categoryId
        self.focusTitle = focusTitle
        _model = StateObject(wrappedValue: RankListModel(categoryId: categoryId, focusTitle: focusTitle))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !model.groups.isEmpty {
                tabBar
                if let rule = model.currentGroup?.rule, !rule.isEmpty {
                    Text(rule)
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.Space.l)
                        .padding(.bottom, DS.Space.s)
                }
            }
            // 【规则 1】换榜 = 换内容身份：旧的整块移除、新的整块插入。
            // id 用 selectedId（不是 books）—— 续页只是 books 变多，不该重放转场；
            // .transition 描述进出场，.animation 提供事务，两者缺一不可。
            content
                .id(model.selectedId)
                .transition(RankCrossfade.content)
        }
        // 事务必须挂在外层容器上：.id 一变，带 .animation 的那层视图本身也会被替换，
        // 挂在里面等于每次换榜都换掉驱动者 —— 只有父容器（不随 id 重建）能提供这一轮事务。
        .animation(RankCrossfade.driver, value: model.selectedId)
        .navigationTitle("排行榜")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
    }

    /// 三个榜的 Tab（热播/畅销/口碑），用设计令牌 chip
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s) {
                ForEach(model.groups) { group in
                    Button {
                        Task { await model.select(group.id) }
                    } label: {
                        tabChip(group.title, selected: group.id == model.selectedId)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.loading && group.id != model.selectedId)
                    .accessibilityAddTraits(group.id == model.selectedId
                                            ? AccessibilityTraits.isSelected : [])
                }
            }
            // [2026-12-10 滚动吸附] chips 此前自由滑动：滑到一半松手就停，chip 被屏幕边切成半截。
            // viewAligned 让它按整格停靠（iOS 17+）；scrollTargetLayout 标在 HStack 上让每个 chip 成为独立目标。
            .scrollTargetLayout()
            .padding(.horizontal, DS.Space.l)
        }
        .scrollTargetBehavior(.viewAligned)
        .padding(.bottom, DS.Space.s)
    }

    /// 单个榜 Tab：对齐 BrowseView 的 chip 规格 —— caption 字号 + 12pt 横内边距 +
    /// 40pt 行高（DS.Glass.Row.md）+ 胶囊底；外补 2pt 到 44 触控。
    /// 以前是 21pt 的 dsChip 套一个 44pt 空热区：视觉小、点击范围大得没边。
    private func tabChip(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(DS.Font.caption)
            .foregroundStyle(selected ? DS.Palette.onPrimary : DS.Palette.onPrimaryContainer)
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)
            .padding(.horizontal, DS.Space.m)
            .frame(minHeight: DS.Glass.Row.md)
            .background {
                Capsule(style: .continuous)
                    .fill(selected ? DS.Palette.primary : DS.Palette.primaryContainer)
            }
            .contentShape(Capsule(style: .continuous))
            .padding(.vertical, DS.Space.xxs)
    }

    @ViewBuilder
    private var content: some View {
        if model.loading && model.books.isEmpty {
            ProgressView("榜单加载中…")
                .font(DS.Font.footnote)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = model.errorText, model.books.isEmpty {
            // 统一空态（规则 3）：原来这里的"文案 + 重试"是手写的，和书单页各写一套
            SurfaceEmptyState(icon: "exclamationmark.triangle",
                              title: "榜单加载失败",
                              detail: err,
                              actionTitle: "重试") {
                Task { await model.reload() }
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.books.isEmpty {
            SurfaceEmptyState(icon: "list.number", title: "这个榜暂时没有内容")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    // 【体检修】books 会被异步翻页 / 切榜 / 重试改写，而 LazyVStack 的行是
                    // "滚到才构建"：直接写 model.books[idx]，在改表之后才构建的行会下标越界闪退。
                    // 先取一份快照，行内下标只在这份快照上算。
                    let books = model.books
                    ForEach(books.indices, id: \.self) { idx in
                        let card = books[idx]
                        NavigationLink {
                            AlbumView(card: card,
                                      sourceId: card.sourceId.isEmpty ? "ximalaya" : card.sourceId)
                        } label: {
                            rankRow(index: idx, card: card)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                    footer
                }
            }
            // 【V6 中4】占位挂在 ScrollView 上（以前挂页面根 VStack，不保证传进来）
            .modifier(MiniBarSpacerModifier())
        }
    }

    /// 榜单行：名次 + 封面 48 + 标题/昵称/集数/角标 + 播放量
    private func rankRow(index: Int, card: SharedBridge.BookCard) -> some View {
        HStack(alignment: .center, spacing: DS.Space.m) {
            Text("\(index + 1)")
                .font(DS.Font.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(index < 3 ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
                .frame(width: 26, alignment: .trailing)
            CoverImage(card.coverUrl, cornerRadius: PanelRow.inner)
                .frame(width: PanelRow.thumb, height: PanelRow.thumb)
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(card.title)
                    .font(DS.Font.title)
                    .foregroundStyle(DS.Palette.onSurface)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                HStack(spacing: DS.Space.xs) {
                    // v2 的 nickname 优先；老数据回落 author
                    Text(displayName(of: card).isEmpty ? " " : displayName(of: card))
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    if trackCount(of: card) > 0 {
                        Text("\(trackCount(of: card)) 集")
                            .font(DS.Font.caption)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                    badges(for: card)
                }
            }
            Spacer(minLength: 0)
            if card.playCount > 0 {
                Text(CountFmt.play(card.playCount))
                    .font(DS.Font.caption)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
        .padding(.horizontal, PanelRow.leading)
        .padding(.vertical, PanelRow.vertical)
        .frame(minHeight: PanelRow.minHeight)
        .contentShape(Rectangle())
    }

    /// v2 的 nickname 优先；老数据回落 author
    private func displayName(of card: SharedBridge.BookCard) -> String {
        card.nickname.isEmpty ? card.author : card.nickname
    }

    /// v2 的 tracks 优先；老数据回落 trackCount
    private func trackCount(of card: SharedBridge.BookCard) -> Int {
        card.tracks > 0 ? card.tracks : Int(card.trackCount)
    }

    @ViewBuilder
    private func badges(for card: SharedBridge.BookCard) -> some View {
        // 角标口径（T3/T1 契约）：albumSubscriptValue 2=VIP / 4=付费 / 0=无；
        // vipFreeType 1=VIP免费；serialState 2=完结；score 0–10（0=无评分，不显示）。
        // 老数据（subscript/serialState 为 0）回落 paymentType/isFinished，避免老榜单丢角标。
        if card.albumSubscriptValue == 2 {
            badgeText("VIP", emphasis: true)
        } else if card.albumSubscriptValue == 4 {
            badgeText("付费", emphasis: true)
        } else if card.paymentType == "vip" {
            badgeText("VIP", emphasis: true)
        } else if card.paymentType == "paid" {
            badgeText("付费", emphasis: true)
        }
        if card.vipFreeType == 1 {
            badgeText("VIP免费", emphasis: false)
        }
        if card.serialState == 2 || (card.serialState == 0 && card.isFinished == true) {
            badgeText("完结", emphasis: false)
        }
        if card.score > 0 {
            badgeText(String(format: "%.1f 分", card.score), emphasis: false)
        }
    }

    private func badgeText(_ text: String, emphasis: Bool) -> some View {
        Text(text)
            .font(DS.Font.minimum)
            .monospacedDigit()   // 「9.2 分」这类数字等宽，横向比较不抖
            .foregroundStyle(emphasis ? DS.Palette.onPrimary : DS.Palette.onSurfaceVariant)
            .padding(.horizontal, DS.Space.xs)
            .padding(.vertical, DS.Space.xxs)
            .background(emphasis ? DS.Palette.primary : DS.Palette.pillFill, in: Capsule())
    }

    @ViewBuilder
    private var footer: some View {
        if model.loadingMore {
            ProgressView()
                .padding(.vertical, DS.Space.m)
        } else if model.loadMoreFailed {
            Button("加载失败，点这里重试") { model.retryMore() }
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.primary)
                .frame(minHeight: DS.hitTarget)
        } else if model.canLoadMore {
            // id 跟着已加载数走：每追加一页就重新武装一次哨兵，否则第一页之后不再自动续
            Color.clear
                .frame(height: 1)
                .task(id: model.books.count) { model.loadMore() }
        } else {
            Text(model.total > 0 ? "已全部加载（共 \(model.total) 期）" : "已全部加载")
                .font(DS.Font.caption)
                .monospacedDigit()
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .padding(.vertical, DS.Space.m)
        }
    }
}

// MARK: - 换榜交叉淡入（规则 1）

/// 本文件私有的内容替换转场：旧内容 0.6T 淡出、新内容 0.5T 后才开始淡入（T = 0.32s）。
///
/// 为什么私有：跨文件共用一个 transition 类型，任何一方改签名都会连锁编译失败；
/// 首页那份 DSCrossfade 归 HomeSections 维护，这里不引它。
///
/// 时长为什么还写在本地：DS.Motion 目前只有曲线令牌（smooth/reduced/capsuleLead…），
/// 没有「内容替换总时长」这一档；等令牌补齐后把 `total` 换成 DS.Motion 的时长档。
/// 减弱动态效果由 DS.Motion.adaptiveNonNil 统一降级成 150ms 淡入淡出（不保留 30/50 相位）。
private enum RankCrossfade {
    static let total: Double = 0.32

    /// 容器级事务：驱动 .id 变化引起的一轮插入/移除
    static var driver: Animation {
        DS.Motion.adaptiveNonNil(.easeInOut(duration: total))
    }

    static var content: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(
                DS.Motion.adaptiveNonNil(.easeIn(duration: total * 0.5).delay(total * 0.5))),
            removal: .opacity.animation(
                DS.Motion.adaptiveNonNil(.easeOut(duration: total * 0.6)))
        )
    }
}
