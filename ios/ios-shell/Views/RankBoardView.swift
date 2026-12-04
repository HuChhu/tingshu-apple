import SwiftUI

// ============================================================
// 官方榜单页（2026-11-29）
// 从首页榜单块的「看更多」推进来：顶部一行榜名胶囊可切换，下面是当前榜的前 10 名。
// 本页不自带 NavigationStack —— 它是 HomeView 的 NavigationStack 推进来的（再套一层会把返回键和标题弄乱）。
// ============================================================

/// 榜单的一行：序号 + 48pt 封面 + 标题 + 主播 + 播放量（前三名序号用强调色）。
/// 首页榜单块和官方榜单页共用，两边长得一样。
struct RankRow: View {
    let index: Int
    let card: SharedBridge.BookCard
    /// 这本书属于哪个源。行本身不画它，由外面的 NavigationLink 决定进哪个 AlbumView；跟着卡片一起传，调用处不用再算一遍
    let sourceId: String

    var body: some View {
        HStack(spacing: 12) {
            Text("\(index + 1)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(index < 3 ? Theme.accent : Color.secondary)
                .frame(width: 22)
            CoverImage(card.coverUrl)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.title).font(.subheadline).lineLimit(1)
                Text(card.author.isEmpty ? " " : card.author)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if card.playCount > 0 {
                Text(CountFmt.play(card.playCount) + " 播放")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// 榜单页的数据：一次拉全部官方榜，切榜不再请求（数据都在手上）。
@MainActor
final class RankBoardModel: ObservableObject {
    @Published private(set) var ranks: [SharedBridge.RankList] = []
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published var selectedId: Int64 = 0
    /// 进页面只取一次；下拉 / 重试走 reload
    private var started = false
    /// 从首页某块推进来时记下榜名：首次取到后优先选中同名榜，用过就清空
    ///（之后用户切了别的榜再下拉刷新，不会被拽回去）
    var focusTitle: String = ""

    func start() async {
        guard !started else { return }
        started = true
        loading = true
        let got = await SharedBridge.discoverRanks()
        loading = false
        // 桥接层失败也回空数组（不抛、不回 nil）：一律按「没取到」处理
        guard !got.isEmpty else {
            errorText = "榜单暂时取不到，请检查网络后重试"
            return
        }
        ranks = got
        if !focusTitle.isEmpty, let hit = got.first(where: { $0.title == focusTitle }) {
            selectedId = hit.id
            focusTitle = ""
        } else if !got.contains(where: { $0.id == selectedId }) {
            selectedId = got[0].id
        }
    }

    func reload() async {
        started = false
        errorText = nil
        await start()
    }
}

/// 官方榜单页
struct RankBoardView: View {
    /// 首页那块榜单的标题：能对上同名榜就先选中它
    var focusTitle: String = ""
    @StateObject private var model = RankBoardModel()

    /// 当前选中的榜
    private var current: SharedBridge.RankList? {
        model.ranks.first { $0.id == model.selectedId }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // 刷新失败时 ranks 还是上一份：这时不画榜名胶囊，只给错误块（否则旧榜名和错误同屏）
                if !model.ranks.isEmpty, model.errorText == nil {
                    boardChips
                }
                if let err = model.errorText {
                    errorUnit(err)
                } else if let board = current {
                    ForEach(Array(board.books.enumerated()), id: \.offset) { idx, card in
                        NavigationLink {
                            AlbumView(card: card, sourceId: card.sourceId.isEmpty ? "ximalaya" : card.sourceId)
                        } label: {
                            RankRow(index: idx, card: card, sourceId: card.sourceId)
                        }
                        .buttonStyle(.plain)
                        if idx < board.books.count - 1 {
                            Divider().padding(.leading, Layout.hPadding)
                        }
                    }
                    Text("榜单每天更新，官方只公开每榜前 10 名")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, Layout.hPadding)
                        .padding(.vertical, 12)
                } else if model.loading {
                    ProgressView("正在取榜单…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    Text("暂无榜单")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
                // 底部留白：和首页同一套 90pt（迷你条 overlay 56+6 + 基线16 + 呼吸12），避免最后一行被盖
                Color.clear.frame(height: Layout.miniBarHeight + Layout.miniBarGap + Layout.dockBaseline + 12)
            }
            .padding(.top, 8)
        }
        .navigationTitle("官方榜单")
        .task {
            // 首页是按块标题推进来的：只在第一次取数前记下要选哪个榜。
            // 从专辑页返回时 .task 会重跑，这时不能再写回 —— 否则下拉刷新会跳回最初的榜
            if model.ranks.isEmpty {
                model.focusTitle = focusTitle
            }
            await model.start()
        }
        .refreshable { await model.reload() }
    }

    /// 顶部榜名胶囊：选中用强调色，其余次要色
    private var boardChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.ranks, id: \.id) { rank in
                    Button(rank.title) {
                        model.selectedId = rank.id
                    }
                    .buttonStyle(.bordered)
                    .tint(rank.id == model.selectedId ? Theme.accent : Color.secondary)
                    .font(.footnote)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, Layout.hPadding)
            .padding(.vertical, 8)
        }
    }

    /// 没取到榜单：文案 + 重新加载
    private func errorUnit(_ err: String) -> some View {
        return VStack(spacing: 10) {
            Text(err).font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重新加载") {
                Task { await model.reload() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
