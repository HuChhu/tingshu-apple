import SwiftUI
import UIKit

/// 分类页运营位（T3）：匿名 queryCategoryPageData 的 cardId=138（headerFocus）。
///
/// 数据只走引擎（T1）：
///   SharedBridge.categoryBanners(categoryId:) → [CategoryBannerItem]
/// 引擎侧构造 138 的 query 时必须带 device=android&version=9.5.31.3，
/// 否则 cover 字段全空（已踩过的坑，封在引擎 URL 里，这里不重复拼）。
///
/// 组件契约（T3 硬约束）：
///   struct CategoryBannerView: View { let categoryId: Int64 }
/// 空数据时整个组件高度为 0：不留白、不占位。
struct CategoryBannerItem: Identifiable, Equatable {
    /// 引擎侧 banner 的稳定 id（landingPage/albumId 组合或原始 id）
    let id: Int64
    let title: String
    let subtitle: String
    let imageUrl: String
    let landingPage: String
}

struct CategoryBannerView: View {
    let categoryId: Int64

    /// T3 硬约束：唯一入口就是 CategoryBannerView(categoryId:)
    init(categoryId: Int64) {
        self.categoryId = categoryId
    }

    @State private var items: [CategoryBannerItem] = []
    @State private var pushCard: SharedBridge.BookCard?
    @State private var pushAlbum = false

    /// 横幅尺寸：运营图按 2.3:1 出，横向轮播；间距/圆角走设计令牌
    private enum Metrics {
        static let cardWidth: CGFloat = 248
        static let cardHeight: CGFloat = 108
    }

    var body: some View {
        Group {
            if !items.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DS.Space.m) {
                        ForEach(items) { item in
                            Button {
                                open(item)
                            } label: {
                                bannerCard(item)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.subtitle.isEmpty
                                                ? item.title
                                                : item.title + "，" + item.subtitle)
                        }
                    }
            // [2026-12-10 滚动吸附] chips 此前自由滑动：滑到一半松手就停，chip 被屏幕边切成半截。
            // viewAligned 让它按整格停靠（iOS 17+）；scrollTargetLayout 标在 HStack 上让每个 chip 成为独立目标。
            .scrollTargetLayout()
                    .padding(.horizontal, DS.Space.l)
                }
                .scrollTargetBehavior(.viewAligned)
            }
        }
        // 空 / 加载中都保持 0 高度；只有真的拿到 banner 才占位
        .task(id: categoryId) {
            await load()
        }
        .navigationDestination(isPresented: $pushAlbum) {
            if let card = pushCard {
                AlbumView(card: card, sourceId: card.sourceId.isEmpty ? "ximalaya" : card.sourceId)
            }
        }
    }

    @MainActor
    private func load() async {
        let got = await SharedBridge.categoryBanners(categoryId: categoryId)
        guard !Task.isCancelled else { return }
        items = got
    }

    private func bannerCard(_ item: CategoryBannerItem) -> some View {
        CoverImage(item.imageUrl, cornerRadius: DS.Radius.l)
            .frame(width: Metrics.cardWidth, height: Metrics.cardHeight)
            // 文字压在图上：底部渐变遮罩（黑 0→0.5）保证可读 —— L0 的合法处理，不是玻璃
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.5)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: DS.Space.xxxl)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomLeading) {
                if !item.title.isEmpty {
                    Text(item.title)
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, DS.Space.s)
                        .padding(.vertical, DS.Space.xs)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // 圆角同心：卡片自身无外层容器/padding，内圆角 = DS.Radius.l（§3）
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
    }

    /// landingPage 跳转：优先解析出 albumId 进详情；https 直接开；iting:// 解析不到专辑就忽略。
    private func open(_ item: CategoryBannerItem) {
        let link = item.landingPage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }
        if let albumId = Self.albumId(from: link), albumId > 0 {
            pushCard = SharedBridge.BookCard(
                bookUrl: "https://www.ximalaya.com/album/\(albumId)",
                title: item.title,
                author: "",
                coverUrl: item.imageUrl,
                albumId: albumId,
                trackCount: 0,
                playCount: 0,
                isFinished: nil,
                sourceId: "ximalaya")
            pushAlbum = true
            return
        }
        guard let url = URL(string: link),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return }
        UIApplication.shared.open(url)
    }

    /// 从 iting:// 或 https 链接里取 albumId（albumId= / album_id= / /album/ 三种形态）。
    private static func albumId(from link: String) -> Int64? {
        let patterns = ["/album/(\\d+)", "albumId=(\\d+)", "album_id=(\\d+)"]
        for pattern in patterns {
            guard let range = link.range(of: pattern, options: .regularExpression) else { continue }
            let digits = link[range].filter { $0.isNumber }
            if let id = Int64(digits) { return id }
        }
        return nil
    }
}
