import SwiftUI
import UIKit
import Kingfisher

/// 封面图（2026-12-08 换内核：自研缓存 → Kingfisher 8.17.1）
///
/// 换掉自研 CoverLoader 的理由（同一个轮子，别人造得更成熟）：
///   · 自研只有内存 NSCache，**没有磁盘缓存** —— 冷启动每张封面都要重新下载；
///   · 自研的在途去重、失败指数退避、并发闸门（limit 6 / 队列 24）都要自己维护，
///     Kingfisher 内建 request coalescing、retry、优先级、离屏降优先级；
///   · Kingfisher 还有预取（ImagePrefetcher）和渐进式解码，是我们完全没有的能力。
///
/// 对外签名保持不变（13 个调用点无需改动）：
///   CoverImage(_ raw: String, cornerRadius: CGFloat = Layout.radiusImage)
struct CoverImage: View {
    private let raw: String
    private let cornerRadius: CGFloat

    /// - Parameters:
    ///   - raw: 引擎给的原始封面地址（可以是 //imagev2.xmcdn.com/... 这种协议相对写法，空串也行）
    ///   - cornerRadius: 圆角，默认和图片统一圆角一致
    init(_ raw: String, cornerRadius: CGFloat = Layout.radiusImage) {
        self.raw = raw
        self.cornerRadius = cornerRadius
    }

    /// 归一后的地址。Layout.coverURL 已经对喜马拉雅图床请求 240px 缩略图，
    /// 所以这里**不需要再降采样处理器**（源图本身就不大）。
    private var url: URL? { Layout.coverURL(raw) }

    var body: some View {
        // 用 Color.clear 当尺寸底座（不是 ZStack）：ZStack 会被图片固有尺寸撑大，
        // clipShape 只能裁到那个尺寸，两列卡片会互相盖住。overlay 只负责绘制、不参与布局。
        Color.clear
            .overlay {
                KFImage(url)
                    .placeholder { Self.placeholder }
                    .fade(duration: 0.15)
                    // 离屏的图不再抢占带宽/解码（自研版靠队列上限硬丢，这里交给库调度）
                    .cancelOnDisappear(true)
                    .reducePriorityOnDisappear(true)
                    .resizable()
                    .scaledToFill()
            }
            .background(Layout.cardFill)
            // 先按矩形裁掉 scaledToFill 的溢出，再交给圆角裁形；两层都只作用于绘制，不影响布局
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    /// 占位：没有地址 / 还在下载 / 下载失败都是这一个（和换内核前一致）
    private static var placeholder: some View {
        Image(systemName: "book.closed")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

/// 兼容层：ShelfView 需要真正拿到 UIImage 才能判定「这张封面真的坏了」。
/// 直接走 Kingfisher 的统一管线（内存 + 磁盘缓存、在途去重都在库内）。
final class CoverLoader: @unchecked Sendable {
    static let shared = CoverLoader()

    private init() {}

    /// 取封面。拿不到返回 nil（界面显示占位书图标）。
    func image(_ raw: String) async -> UIImage? {
        guard let url = Layout.coverURL(raw) else { return nil }
        // backgroundDecode：解码放在后台线程，不阻塞主线程（自研版也是这么做的）
        let result = try? await KingfisherManager.shared
            .retrieveImage(with: url, options: [.backgroundDecode])
        return result?.image
    }
}
