import SwiftUI
import Foundation

/// 专辑评价页（A3）。
///
/// 数据来自 A1 的桥接：
///   SharedBridge.albumReviewSummary(albumId:)
///   SharedBridge.albumReviews(albumId:pageId:newest:)
/// 这里只做展示与分页；四态：加载中 / 失败（可重试）/ 空 / 有数据。
struct AlbumReviewsView: View {
    let albumId: Int64

    @StateObject private var model: AlbumReviewsModel
    /// 【B5】短评被登录闸挡住时，弹真实登录页（登录成功自动重拉）
    @State private var showLogin = false

    init(albumId: Int64, initialSummary: SharedBridge.ReviewSummary? = nil) {
        self.albumId = albumId
        _model = StateObject(wrappedValue: AlbumReviewsModel(albumId: albumId, summary: initialSummary))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DS.Space.l) {
                summarySection
                sortBar
                reviewsSection
            }
            .padding(.horizontal, Layout.hPadding)
            .padding(.top, DS.Space.m)
            .padding(.bottom, DS.Space.xxl)
        }
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("评价")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.start() }
        .sheet(isPresented: $showLogin) {
            WebViewContainer(
                urls: LoginEndpoints.candidates,
                onLoggedIn: {
                    SharedBridge.invalidateSession()
                    NotificationCenter.default.post(name: .loginStateChanged, object: nil)
                    showLogin = false
                    Task { await model.reloadReviews() }
                },
                onCancel: { showLogin = false }
            )
        }
    }

    // MARK: - 评分卡

    /// 三张评分卡（summary / scoreCard / skeleton）共用同一个外圆角。
    ///
    /// 为什么这里不是 `DS.Radius.concentric(inner:padding:)`：卡内唯一的圆角子元素是胶囊
    /// （Capsule 的半径恒等于高度/2，不吃档位）和圆形头像，没有「内圆角档位」可推 ——
    /// 同心律在叶子层退化成档位本身。真正的漂移源不是公式，是「三张卡各写一次」，
    /// 所以收敛成一个常量：改这里，三张卡一起动。
    private static let cardRadius = DS.Radius.l

    @ViewBuilder
    private var summarySection: some View {
        if let s = model.summary {
            scoreCard(s)
        } else if model.summaryFailed {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "star.slash")
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Text("评分暂时取不到")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Spacer()
                Button("重试") { Task { await model.reloadSummary() } }
                    .font(DS.Font.footnote)
                    .frame(minHeight: DS.hitTarget)
            }
            .padding(DS.Space.m)
            .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        } else {
            scoreSkeleton
        }
    }

    private func scoreCard(_ s: SharedBridge.ReviewSummary) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                Text(ReviewFormat.score(s.score))
                    .font(DS.Font.display)
                    .foregroundStyle(DS.Palette.onSurface)
                    .monospacedDigit()
                Text("分")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Spacer()
                if !s.label.isEmpty {
                    Text(s.label)
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onPrimary)
                        .padding(.horizontal, DS.Space.s)
                        .padding(.vertical, DS.Space.xs)
                        .background(DS.Palette.primary, in: Capsule())
                }
            }
            Text("\(CountFmt.play(s.totalNum)) 人评分")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .monospacedDigit()

            VStack(spacing: DS.Space.xs) {
                starBar("5 星", s.fiveStar)
                starBar("4 星", s.fourStar)
                starBar("3 星", s.threeStar)
                starBar("2 星", s.twoStar)
                starBar("1 星", s.oneStar)
            }

            if !s.tags.isEmpty {
                TagFlow(spacing: DS.Space.s, lineSpacing: DS.Space.s) {
                    ForEach(s.tags) { tag in
                        HStack(spacing: DS.Space.xxs) {
                            Text(tag.tag)
                            Text(CountFmt.play(tag.count))
                                .monospacedDigit()
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                        .font(DS.Font.minimum)
                        .padding(.horizontal, DS.Space.s)
                        .padding(.vertical, DS.Space.xs)
                        .background(DS.Palette.pillFill, in: Capsule())
                        .foregroundStyle(DS.Palette.onSurface)
                    }
                }
            }
        }
        .padding(DS.Space.l)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                .strokeBorder(DS.Palette.outline, lineWidth: 1)
        )
    }

    private func starBar(_ label: String, _ percent: Double) -> some View {
        HStack(spacing: DS.Space.s) {
            Text(label)
                .font(DS.Font.minimum)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .frame(width: 32, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Palette.pillFill)
                    Capsule()
                        .fill(DS.Palette.primary)
                        .frame(width: max(0, geo.size.width * CGFloat(max(0, min(100, percent)) / 100)))
                }
            }
            .frame(height: 6)
            Text(String(format: "%.1f%%", percent))
                .font(DS.Font.minimum)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .monospacedDigit()
                .frame(width: 48, alignment: .trailing)
        }
        .frame(minHeight: 16)
        // 【无障碍 2026-12-09】这是 GeometryReader 自绘的比例条，没有任何系统语义：
        // 不合成的话 VoiceOver 只会把左边标签、右边百分比读成两个孤立元素。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(percent))%")
    }

    private var scoreSkeleton: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            RoundedRectangle(cornerRadius: DS.Radius.xs).fill(DS.Palette.skeletonFill).frame(width: 120, height: 32)
            RoundedRectangle(cornerRadius: DS.Radius.xs).fill(DS.Palette.skeletonFill).frame(width: 180, height: 12)
            ForEach(0..<5, id: \.self) { _ in
                RoundedRectangle(cornerRadius: DS.Radius.xs).fill(DS.Palette.skeletonFill).frame(height: 6)
            }
        }
        .padding(DS.Space.l)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
    }

    // MARK: - 排序

    private var sortBar: some View {
        HStack(spacing: DS.Space.s) {
            Button("最热") { Task { await model.setSort(newest: false) } }
                .buttonStyle(.plain)
                .dsChip(selected: !model.newest)
            Button("最新") { Task { await model.setSort(newest: true) } }
                .buttonStyle(.plain)
                .dsChip(selected: model.newest)
            Spacer()
        }
    }

    // MARK: - 评论列表

    @ViewBuilder
    private var reviewsSection: some View {
        switch model.phase {
        case .loading:
            VStack(spacing: DS.Space.m) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                        .fill(DS.Palette.skeletonFill)
                        .frame(height: 88)
                }
            }
        case .failed:
            VStack(spacing: DS.Space.m) {
                Image(systemName: "exclamationmark.bubble")
                    .font(DS.Font.display)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Text("评论加载失败")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Button("重试") { Task { await model.reloadReviews() } }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: DS.hitTarget)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.xxl)
        case .empty:
            // 【真机反馈 2026-12-12】评分分布有（9.4 / 3 万人评过），明细却是空。
            // 那多半不是「没人评价」，而是短评接口没给（未登录 / 风控）。旧文案「还没有评价」
            // 会误导用户以为这书真没人评，所以这里改成按事实分两种说法，并给重试与登录入口。
            let hasRating = (model.summary?.totalNum ?? 0) > 0
            let needLogin = model.loginRequired
            VStack(spacing: DS.Space.s) {
                Image(systemName: needLogin ? "person.badge.key" : "text.bubble")
                    .font(DS.Font.display)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .accessibilityHidden(true)   // 纯装饰：下面的文字已经说明白了
                Text(needLogin ? "登录后查看短评"
                     : (hasRating ? "评价明细暂时取不到" : "还没有评价"))
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                if needLogin {
                    // 【B5】这是接口给的确切结论（入口接口 ret=50），不是猜的
                    Text("这本专辑有 \(CountFmt.play(model.summary?.totalNum ?? 0)) 人评过分，短评列表需要登录喜马拉雅账号")
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DS.Space.l)
                    Button { showLogin = true } label: {
                        Label("去登录", systemImage: "person.badge.key")
                            .font(DS.Font.caption)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: DS.hitTarget)
                } else if hasRating {
                    Text("已有 \(CountFmt.play(model.summary?.totalNum ?? 0)) 人评过分，短评列表这次没有返回")
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, DS.Space.l)
                    Button {
                        Task { await model.reloadReviews() }
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                            .font(DS.Font.caption)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: DS.hitTarget)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.xxl)
        case .loaded:
            LazyVStack(alignment: .leading, spacing: DS.Space.m) {
                ForEach(model.reviews) { review in
                    ReviewRow(review: review)
                    if review.id != model.reviews.last?.id {
                        Divider().overlay(DS.Palette.outline)
                    }
                }
                footer
            }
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

private struct ReviewRow: View {
    let review: SharedBridge.ReviewItem
    @State private var expanded = false

    private var needsCollapse: Bool { review.content.count > 120 }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                ReviewAvatar(url: review.avatarUrl, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.Space.xs) {
                        Text(review.nickname.isEmpty ? "听友" : review.nickname)
                            .font(DS.Font.footnote)
                            .foregroundStyle(DS.Palette.onSurface)
                            .lineLimit(1)
                        if review.isHighQuality {
                            Text("优质")
                                .font(DS.Font.minimum)
                                .foregroundStyle(DS.Palette.onPrimary)
                                .padding(.horizontal, DS.Space.xs)
                                .padding(.vertical, DS.Space.xxs)
                                .background(DS.Palette.primary, in: Capsule())
                        }
                    }
                    HStack(spacing: DS.Space.xs) {
                        StarRow(score: review.score)
                        Text(ReviewFormat.time(review.createdAtMs))
                            .font(DS.Font.minimum)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 0)
            }

            // 官方表情 [哈哈] → 图片（EmojiText）。评价正文和单集评论共用同一套渲染。
            EmojiText(review.content)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurface)
                .lineLimit(expanded ? nil : 4)
                .fixedSize(horizontal: false, vertical: true)

            if needsCollapse {
                Button(expanded ? "收起" : "展开") { expanded.toggle() }
                    .font(DS.Font.minimum)
                    .frame(minHeight: DS.hitTarget, alignment: .leading)
            }

            HStack(spacing: DS.Space.l) {
                Label(CountFmt.play(review.likes), systemImage: "hand.thumbsup")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Label(CountFmt.play(review.replyCount), systemImage: "bubble.left")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Spacer()
            }
            .monospacedDigit()
        }
        .padding(.vertical, DS.Space.s)
    }
}

// MARK: - 小组件

private struct StarRow: View {
    let score: Int   // 1...10
    private var filled: Int { max(0, min(5, Int((Double(score) / 2.0).rounded()))) }

    var body: some View {
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                Image(systemName: i < filled ? "star.fill" : "star")
                    .font(DS.Font.minimum)
                    .foregroundStyle(i < filled ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
            }
        }
        .accessibilityLabel("评分 \(score) 分")
    }
}

private struct ReviewAvatar: View {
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
                    .padding(DS.Space.xs)
            }
        }
        .frame(width: size, height: size)
        .background(DS.Palette.pillFill)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// 标签云：自动换行（iOS 16+ Layout）。
private struct TagFlow: SwiftUI.Layout {
    var spacing: CGFloat = DS.Space.s
    var lineSpacing: CGFloat = DS.Space.s

    func sizeThatFits(proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: SwiftUI.Layout.Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, lineHeight: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

private enum ReviewFormat {
    static func score(_ raw: Double) -> String {
        String(format: "%.1f", raw * 10)
    }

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
final class AlbumReviewsModel: ObservableObject {
    enum Phase { case loading, failed, empty, loaded }

    @Published private(set) var summary: SharedBridge.ReviewSummary?
    @Published private(set) var summaryFailed = false
    @Published private(set) var reviews: [SharedBridge.ReviewItem] = []
    @Published private(set) var phase: Phase = .loading
    @Published private(set) var newest = false
    @Published private(set) var loadingMore = false
    @Published private(set) var loadMoreFailed = false
    @Published private(set) var reachedEnd = false

    private let albumId: Int64
    private var page = 0
    private var generation = 0
    /// 【B4】每成功落一页 +1：页脚哨兵按它触发（见 apply）
    @Published private(set) var pagingToken = 0
    /// 【B5】短评被登录闸挡住（入口接口 ret=50）
    @Published private(set) var loginRequired = false
    private var duplicatePages = 0
    private var started = false

    init(albumId: Int64, summary: SharedBridge.ReviewSummary?) {
        self.albumId = albumId
        self.summary = summary
    }

    func start() async {
        guard !started else { return }
        started = true
        if summary == nil { await reloadSummary() }
        await reloadReviews()
    }

    func reloadSummary() async {
        summaryFailed = false
        let s = await SharedBridge.albumReviewSummary(albumId: albumId)
        guard !Task.isCancelled else { return }
        summary = s
        summaryFailed = (s == nil)
    }

    func setSort(newest: Bool) async {
        guard newest != self.newest else { return }
        self.newest = newest
        await reloadReviews()
    }

    func reloadReviews() async {
        generation += 1
        let gen = generation
        phase = .loading
        reviews = []
        page = 0
        duplicatePages = 0
        loginRequired = false
        reachedEnd = false
        loadMoreFailed = false
        loadingMore = false

        guard let p = await SharedBridge.albumReviews(albumId: albumId, pageId: 1, newest: newest) else {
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
        guard let p = await SharedBridge.albumReviews(albumId: albumId, pageId: next, newest: newest) else {
            guard gen == generation else { return }
            loadMoreFailed = true
            return
        }
        guard gen == generation else { return }
        if p.failed { loadMoreFailed = true; return }
        if p.reviews.isEmpty { reachedEnd = true; return }
        apply(p)
    }

    private func apply(_ p: SharedBridge.ReviewPage) {
        if p.failed { phase = .failed; return }
        loginRequired = p.loginRequired
        page = p.page
        // 【B4】页脚哨兵改成按「页」驱动：整页重复时评论数不变也能继续翻，
        // 旧写法用 reviews.count 当 id，一页重复就再也触发不了下一次请求。
        pagingToken &+= 1
        // 去重：服务端翻页偶发重复
        let existing = Set(reviews.map { $0.id })
        let before = reviews.count
        reviews.append(contentsOf: p.reviews.filter { !existing.contains($0.id) })
        if p.reviews.isEmpty {
            reachedEnd = true                       // 真正的末页：服务端明确给了空页
        } else if reviews.count == before, p.page > 1 {
            duplicatePages += 1
            // 一页重复不等于到底；连续 3 页全重复才收口，避免无限翻
            if duplicatePages >= 3 { reachedEnd = true }
        } else {
            duplicatePages = 0
        }
        if p.maxPageId > 0, p.page >= p.maxPageId { reachedEnd = true }
        phase = reviews.isEmpty ? .empty : .loaded
        if reviews.isEmpty { reachedEnd = true }
    }
}
