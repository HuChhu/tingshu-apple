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
            content
        }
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
                        Text(group.title)
                            .lineLimit(1)
                            .dsChip(selected: group.id == model.selectedId)
                            .frame(minHeight: DS.hitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.loading && group.id != model.selectedId)
                    .accessibilityAddTraits(group.id == model.selectedId
                                            ? AccessibilityTraits.isSelected : [])
                }
            }
            .padding(.horizontal, DS.Space.l)
        }
        .padding(.bottom, DS.Space.s)
    }

    @ViewBuilder
    private var content: some View {
        if model.loading && model.books.isEmpty {
            ProgressView("榜单加载中…")
                .font(DS.Font.footnote)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = model.errorText, model.books.isEmpty {
            VStack(spacing: DS.Space.m) {
                Text(err)
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    Task { await model.reload() }
                }
                .font(DS.Font.footnote.weight(.semibold))
                .foregroundStyle(DS.Palette.primary)
                .frame(minHeight: DS.hitTarget)
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if model.books.isEmpty {
            Text("这个榜暂时没有内容")
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.books.indices, id: \.self) { idx in
                        let card = model.books[idx]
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
                .foregroundStyle(index < 3 ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
                .frame(width: 26, alignment: .trailing)
            CoverImage(card.coverUrl, cornerRadius: DS.Radius.s)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(card.title)
                    .font(DS.Font.subheadline)
                    .foregroundStyle(DS.Palette.onSurface)
                    .lineLimit(1)
                HStack(spacing: DS.Space.xs) {
                    // v2 的 nickname 优先；老数据回落 author
                    Text(displayName(of: card).isEmpty ? " " : displayName(of: card))
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(1)
                    if trackCount(of: card) > 0 {
                        Text("\(trackCount(of: card)) 集")
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                    badges(for: card)
                }
            }
            Spacer(minLength: 0)
            if card.playCount > 0 {
                Text(CountFmt.play(card.playCount))
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.vertical, DS.Space.s)
        .frame(minHeight: DS.hitTarget)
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
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .padding(.vertical, DS.Space.m)
        }
    }
}
