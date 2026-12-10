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
                    // 【2026-12-08 性能】KFImage 默认 **同步**读磁盘（ImageContext 的 defaultOptions
                    // 带 .loadDiskFileSynchronously）。2100 本里每个新出现的格子只要内存没命中，
                    // 就在主线程吃一次 I/O —— 这是「滑到后面一顿」的主因之一。
                    .loadDiskFileSynchronously(false)
                    .resizable()
                    .scaledToFill()
            }
            .background(Layout.cardFill)
            // scaledToFill 的溢出用 clipShape 一次裁掉（原来 .clipped() + .clipShape 各裁一次）
            // 【2026-12-09 超椭圆】必须显式 .continuous。
            // RoundedRectangle 默认是 .circular（正圆弧），而卡片/胶囊用的是 .continuous
            // （苹果的连续曲率，转折处没有"突然开始弯"的那一下）。
            // 全仓 39 处写了 .continuous、22 处漏写 —— 这一处最关键：
            // 它决定全 App 每一个封面缩略图的圆角语言，漏了就是「封面正圆角、卡片超椭圆」两种语言并存。
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            // 【无障碍 2026-12-09】封面是纯装饰：这张图本身没有可朗读的信息
            // （标题/作者由卡片里的 Text 承担），不隐藏的话 VoiceOver 每张卡都会多读一句「图像」。
            // 在这里统一处理，13 个调用点一次受益，也不用各页各写一遍。
            .accessibilityHidden(true)
    }

    /// 占位：没有地址 / 还在下载 / 下载失败都是这一个（和换内核前一致）
    private static var placeholder: some View {
        Image(systemName: "book.closed")
            .font(.caption)
            .foregroundStyle(DS.Palette.onSurfaceVariant)
    }
}

/// 兼容层：ShelfView 需要真正拿到 UIImage 才能判定「这张封面真的坏了」。
/// 直接走 Kingfisher 的统一管线（内存 + 磁盘缓存、在途去重都在库内）。
final class CoverLoader: @unchecked Sendable {
    static let shared = CoverLoader()

    private init() {}

    /// 封面平均亮度（0 = 全黑，1 = 全白）。拿不到返回 nil。
    ///
    /// 用途：专辑页 hero 区压在「封面模糊 + 35% 黑遮罩」上，文字色必须跟着背景明暗走，
    /// 否则深色封面（《遮天》那种）上深字会糊、浅色封面上白字会糊。
    /// 做法是把图缩到 1×1 像素读平均色 —— O(1)，不解码全图尺寸，也不在主线程。
    func averageLuminance(_ raw: String) async -> Double? {
        guard let url = Layout.coverURL(raw) else { return nil }
        guard let image = try? await KingfisherManager.shared
            .retrieveImage(with: url, options: [.backgroundDecode]).image,
              let cg = image.cgImage else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &pixel,
                                  width: 1, height: 1,
                                  bitsPerComponent: 8, bytesPerRow: 4,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // 必须是 .high：降采样到 1×1 时，.low 只取最近邻像素，不是面积平均 ——
        // 深色封面上恰好取到一块亮区就会把整本书判成「浅色封面」，文字色抖错。
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        let r = Double(pixel[0]) / 255
        let g = Double(pixel[1]) / 255
        let b = Double(pixel[2]) / 255
        // Rec.709 亮度权重
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// 取封面。拿不到返回 nil（界面显示占位书图标）。
    func image(_ raw: String) async -> UIImage? {
        guard let url = Layout.coverURL(raw) else { return nil }
        // backgroundDecode：解码放在后台线程，不阻塞主线程（自研版也是这么做的）
        let result = try? await KingfisherManager.shared
            .retrieveImage(with: url, options: [.backgroundDecode])
        return result?.image
    }
}


// MARK: - 封面预取（2026-12-08）

/// 为什么必须自己写：LazyVGrid 没有 UICollectionView 的 prefetchDataSource，
/// 系统只在 cell 即将出现时才创建 KFImage —— 那一刻才开始下载。
/// 2100 本滑到页尾的表现就是「第一排占位书 → 图陆续冒出来 → 掉帧」。
/// 这里在**数据到达时**就把这一页最靠前的封面塞进缓存，滚动时只剩内存命中。
///
/// 与 Nuke 的 ImagePrefetcher 差异：Kingfisher 的实例一次性、不可重启
/// （源码 start() 里 assertionFailure("You can not restart the same prefetcher")），
/// 所以每批新建实例；用 8.17 的 async 静态入口，天然可取消。
final class CoverPrefetcher: @unchecked Sendable {
    static let shared = CoverPrefetcher()
    private init() {}

    /// 单批上限：一页 100 本只预热最先会被看到的这些
    private let batchLimit = 30
    /// 记住多少个地址（≈ 20 页），超出按插入顺序淘汰，防止长列表把 Set 撑成泄漏
    private let memoryCap = 2000

    private let lock = NSLock()
    private var seen: Set<String> = []
    private var seenOrder: [String] = []
    private var tasks: [Task<Void, Never>] = []

    /// 传**原始封面串**（和 CoverImage(raw:) 同一份数据），内部走 Layout.coverURL 归一 ——
    /// 预取和显示必须是同一个 URL，key 不一致等于下两次。
    func prefetch(_ raws: [String], limit: Int? = nil) {
        let cap = limit ?? batchLimit
        guard cap > 0, !raws.isEmpty else { return }

        var urls: [URL] = []
        urls.reserveCapacity(cap)

        lock.lock()
        for raw in raws where urls.count < cap {
            guard let url = Layout.coverURL(raw) else { continue }
            let key = url.absoluteString
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            seenOrder.append(key)
            urls.append(url)
        }
        if seenOrder.count > memoryCap {
            let drop = seenOrder.count - memoryCap
            for k in seenOrder[0..<drop] { seen.remove(k) }
            seenOrder.removeFirst(drop)
        }
        lock.unlock()

        guard !urls.isEmpty else { return }

        // .backgroundDecode：解码离开主线程；该选项不进 cacheKey，与显示侧 key 仍然一致
        let task = Task { [weak self] in
            _ = try? await ImagePrefetcher.prefetch(urls: urls, options: [.backgroundDecode])
            self?.reap()
        }

        lock.lock()
        tasks.append(task)
        if tasks.count > 8 { tasks.removeFirst(tasks.count - 8) }
        lock.unlock()
    }

    /// 列表追加了一页：预热这一页**最靠前**的那几本（用户是从新页顶部往下看的）
    func prefetchNewlyAppended(_ cards: [SharedBridge.BookCard], from oldCount: Int) {
        guard oldCount >= 0, cards.count > oldCount else { return }
        let slice = cards[oldCount..<cards.count].prefix(batchLimit)
        prefetch(slice.map(\.coverUrl))
    }

    /// 离开列表页时收手（只在页面根容器上调用）
    func cancelAll() {
        lock.lock()
        let running = tasks
        tasks.removeAll()
        lock.unlock()
        for t in running { t.cancel() }
    }

    private func reap() {
        lock.lock()
        if tasks.count > 8 { tasks.removeFirst(tasks.count - 8) }
        lock.unlock()
    }
}

