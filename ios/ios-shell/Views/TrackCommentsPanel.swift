import SwiftUI
import Foundation

/// 单集评论面板（A3）：从专辑章节行的评论图标进入。
/// 数据来自 A1 的桥接 SharedBridge.trackComments(trackId:pageId:)。
/// 四态：加载中 / 失败（可重试）/ 空 / 有数据；分页按 maxPageId 收口。
struct TrackCommentsPanel: View {
    let trackId: Int64
    let episodeTitle: String

    @StateObject private var model: TrackCommentsModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.dismiss) private var dismiss

    init(trackId: Int64, episodeTitle: String = "") {
        self.trackId = trackId
        self.episodeTitle = episodeTitle
        _model = StateObject(wrappedValue: TrackCommentsModel(trackId: trackId))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider().overlay(DS.Palette.outline)
                content
            }
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .frame(minHeight: DS.hitTarget)
                        .accessibilityLabel("关闭评论")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await model.start() }
    }

    // MARK: - 头部（标题 + 总数）

    private var header: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                // 标题在导航栏已经有「评论」；这里主行给总数（3 万条），没回来时回退成标题
                if model.totalCount > 0 {
                    Text(CountFmt.play(model.totalCount) + "条")
                        .font(DS.Font.headline)
                        .foregroundStyle(DS.Palette.onSurface)
                        .monospacedDigit()
                } else {
                    Text("评论")
                        .font(DS.Font.headline)
                        .foregroundStyle(DS.Palette.onSurface)
                }
                Spacer()
            }
            if !episodeTitle.isEmpty {
                Text(episodeTitle)
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
        }
        .padding(.horizontal, Layout.hPadding)
        .padding(.vertical, DS.Space.m)
    }

    // MARK: - 内容四态

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ScrollView {
                VStack(spacing: DS.Space.m) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .fill(DS.Palette.skeletonFill)
                            .frame(height: 76)
                    }
                }
                .padding(Layout.hPadding)
            }
        case .failed:
            VStack(spacing: DS.Space.m) {
                Image(systemName: "exclamationmark.bubble")
                    .font(DS.Font.display)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Text("评论加载失败")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Button("重试") { Task { await model.reload() } }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: DS.hitTarget)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            VStack(spacing: DS.Space.s) {
                Image(systemName: "text.bubble")
                    .font(DS.Font.display)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .accessibilityHidden(true)   // 纯装饰：下面的文字已经说明白了
                Text("还没有评论")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded:
            List {
                ForEach(model.comments) { comment in
                    CommentRow(comment: comment)
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(DS.Palette.outline)
                }
                footer
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if model.loadingMore {
            HStack(spacing: DS.Space.s) {
                Spacer()
                ProgressView().controlSize(.small)
                Text("加载中…").font(DS.Font.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                Spacer()
            }
            .frame(minHeight: DS.hitTarget)
        } else if model.loadMoreFailed {
            Button("加载失败，点这里重试") { Task { await model.loadMore() } }
                .font(DS.Font.footnote)
                .frame(maxWidth: .infinity, minHeight: DS.hitTarget)
        } else if !model.reachedEnd {
            Color.clear
                .frame(height: 1)
                .task(id: model.pagingToken) { await model.loadMore() }
        }
    }
}

// MARK: - 行

private struct CommentRow: View {
    let comment: SharedBridge.TrackCommentItem
    @State private var expanded = false

    private var needsCollapse: Bool { comment.content.count > 140 }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                CommentAvatar(url: comment.avatarUrl, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(comment.nickname.isEmpty ? "听友" : comment.nickname)
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurface)
                        .lineLimit(1)
                    Text(CommentFormat.time(comment.createdAtMs))
                        .font(DS.Font.minimum)
                        .monospacedDigit()   // 时间戳是数字：等宽后列表右端不会逐行错位
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Spacer(minLength: 0)
            }

            // 官方表情 [哈哈] → 图片（EmojiText）。未登记的名字原样显示，不吃正文。
            // 字体/颜色/行数仍由外层环境决定，和原来的 Text 完全一致。
            EmojiText(comment.content)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurface)
                .lineLimit(expanded ? nil : 5)
                .fixedSize(horizontal: false, vertical: true)

            if needsCollapse {
                Button(expanded ? "收起" : "展开") { expanded.toggle() }
                    .font(DS.Font.minimum)
                    .frame(minHeight: DS.hitTarget, alignment: .leading)
            }

            HStack(spacing: DS.Space.l) {
                Label(CountFmt.play(comment.likes), systemImage: "hand.thumbsup")
                Label(CountFmt.play(comment.replyCount), systemImage: "bubble.left")
                Spacer()
            }
            .font(DS.Font.minimum)
            .foregroundStyle(DS.Palette.onSurfaceVariant)
            .monospacedDigit()
        }
        .padding(.vertical, DS.Space.s)
    }
}

private struct CommentAvatar: View {
    let url: String
    let size: CGFloat

    private var parsed: URL? {
        guard !url.isEmpty else { return nil }
        if url.hasPrefix("//") { return URL(string: "https:" + url) }
        return URL(string: url)
    }

    var body: some View {
        AsyncImage(url: parsed) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            default:
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .padding(DS.Space.xxs)
            }
        }
        .frame(width: size, height: size)
        .background(DS.Palette.pillFill)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

private enum CommentFormat {
    static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func time(_ ms: Int64) -> String {
        guard ms > 0 else { return "" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000)
        let days = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if days <= 0 { return "今天" }
        if days == 1 { return "昨天" }
        if days < 30 { return "\(days) 天前" }
        return day.string(from: date)
    }
}

// MARK: - Model

@MainActor
final class TrackCommentsModel: ObservableObject {
    enum Phase { case loading, failed, empty, loaded }

    @Published private(set) var comments: [SharedBridge.TrackCommentItem] = []
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var totalCount: Int64 = 0
    @Published private(set) var loadingMore = false
    @Published private(set) var loadMoreFailed = false
    @Published private(set) var reachedEnd = false

    private let trackId: Int64
    private var page = 0
    private var maxPageId = 0
    private var generation = 0
    /// 【B4】每成功落一页 +1：footer 哨兵按它触发
    @Published private(set) var pagingToken = 0
    private var duplicatePages = 0
    private var started = false

    init(trackId: Int64) { self.trackId = trackId }

    func start() async {
        guard !started else { return }
        started = true
        await reload()
    }

    func reload() async {
        generation += 1
        let gen = generation
        phase = .loading
        comments = []
        page = 0
        totalCount = 0
        maxPageId = 0
        duplicatePages = 0
        reachedEnd = false
        loadMoreFailed = false
        loadingMore = false

        guard let p = await SharedBridge.trackComments(trackId: trackId, pageId: 1) else {
            guard gen == generation else { return }
            phase = .failed
            return
        }
        guard gen == generation else { return }
        apply(p)
    }

    func loadMore() async {
        guard phase == .loaded, !loadingMore, !reachedEnd, !loadMoreFailed else { return }
        loadingMore = true
        defer { loadingMore = false }
        let gen = generation
        let next = page + 1
        guard let p = await SharedBridge.trackComments(trackId: trackId, pageId: next) else {
            guard gen == generation else { return }
            loadMoreFailed = true
            return
        }
        guard gen == generation else { return }
        if p.failed { loadMoreFailed = true; return }
        if p.comments.isEmpty { reachedEnd = true; return }
        apply(p)
    }

    private func apply(_ p: SharedBridge.TrackCommentPage) {
        if p.failed { phase = .failed; return }
        totalCount = p.totalCount
        page = p.page
        maxPageId = p.maxPageId
        // 【B4】哨兵改按「页」驱动；整页重复不再直接当到底
        pagingToken &+= 1
        let existing = Set(comments.map { $0.id })
        let before = comments.count
        comments.append(contentsOf: p.comments.filter { !existing.contains($0.id) })
        if p.comments.isEmpty {
            reachedEnd = true
        } else if comments.count == before, p.page > 1 {
            duplicatePages += 1
            if duplicatePages >= 3 { reachedEnd = true }
        } else {
            duplicatePages = 0
        }
        if maxPageId > 0, page >= maxPageId { reachedEnd = true }
        phase = comments.isEmpty ? .empty : .loaded
        if comments.isEmpty { reachedEnd = true }
    }
}
