import SwiftUI
import UIKit
import Kingfisher

/// 封面管线三边（显示 / 预取 / 亮度采样）共用的 options 工厂。
///
/// 【2026-12-11 包 G】三边必须走同一个函数：Kingfisher 的 processor identifier 会进 cacheKey
/// （`ImageCache.swift` 的 `key.computedKey(with:)` → `key@<processor.identifier>`），
/// 同一张图挂了 processor 和没挂是两条缓存。显示侧挂、预取侧不挂 = 预取白下、显示再下一遍。
enum CoverPipeline {
    /// 非喜马图床统一降采样到这个尺寸：3 列网格一格约 110pt，@3x ≈ 330px，360 留一点余量。
    /// 源图可能是 1024×1024（解码后 4MB/张），降到 360×360 是 0.5MB/张 —— 内存和解码都省一个量级。
    static let downsampling = DownsamplingImageProcessor(size: CGSize(width: 360, height: 360))

    /// 喜马拉雅图床：Layout.coverURL 已经把地址收敛到 240px 缩略图，源图本来就小，
    /// 再挂降采样是白做一次重采样，所以这两个形态都不挂 processor。
    static func isXmcdn(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "xmcdn.com" || host.hasSuffix(".xmcdn.com")
    }

    /// 给定地址的 options：非喜马图床追加降采样 processor（喜马图床原样返回）。
    /// - Parameter base: 调用方自己的 options（三边各自的基础项）
    static func options(for url: URL, base: KingfisherOptionsInfo) -> KingfisherOptionsInfo {
        guard !isXmcdn(url) else { return base }
        var options = base
        options.append(.processor(downsampling))
        return options
    }
}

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

    /// 归一后的地址。喜马拉雅图床已经在 Layout.coverURL 里收敛成 240px 缩略图；
    /// 其它源（B站 / 酷我 / 模板站）地址带签名 query 不能改，原图可能是 1024×1024，
    /// 所以在下面按 host 挂降采样 processor —— 判断和 processor 都在 CoverPipeline 里，
    /// 预取 / 亮度采样走同一份 options，cacheKey 才一致。
    private var url: URL? { Layout.coverURL(raw) }

    var body: some View {
        // 用 Color.clear 当尺寸底座（不是 ZStack）：ZStack 会被图片固有尺寸撑大，
        // clipShape 只能裁到那个尺寸，两列卡片会互相盖住。overlay 只负责绘制、不参与布局。
        Color.clear
            .overlay {
                cover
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

    /// 封面本体。两条分支只差一个降采样 processor（改的是解码尺寸，不改下载地址）。
    /// SwiftUI 侧的 modifier 叫 `setProcessor`（`KFOptionSetter`），不是 UIKit 侧的 `.processor(...)`。
    @ViewBuilder
    private var cover: some View {
        let base = KFImage(url)
            .placeholder { Self.placeholder }
            .fade(duration: 0.15)
            // 离屏的图不再抢占带宽/解码（自研版靠队列上限硬丢，这里交给库调度）
            .cancelOnDisappear(true)
            .reducePriorityOnDisappear(true)
            // 【2026-12-08 性能】KFImage 默认 **同步**读磁盘（ImageContext 的 defaultOptions
            // 带 .loadDiskFileSynchronously）。2100 本里每个新出现的格子只要内存没命中，
            // 就在主线程吃一次 I/O —— 这是「滑到后面一顿」的主因之一。
            .loadDiskFileSynchronously(false)
        if let url, !CoverPipeline.isXmcdn(url) {
            base
                .setProcessor(CoverPipeline.downsampling)
                .resizable()
                .scaledToFill()
        } else {
            base
                .resizable()
                .scaledToFill()
        }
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
        // 和显示侧同源 options：非喜马图床带降采样 processor，cacheKey 才是同一条
        guard let image = try? await KingfisherManager.shared
            .retrieveImage(with: url, options: CoverPipeline.options(for: url, base: [.backgroundDecode])).image,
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
        // 【2026-12-11 包 G】非喜马图床和显示侧挂同一个降采样 processor —— 书架这边拿到的
        // 是一张 360×360 的缩略图（显示格远小于这个尺寸），换来的是和 CoverImage 命中同一条缓存。
        let result = try? await KingfisherManager.shared
            .retrieveImage(with: url, options: CoverPipeline.options(for: url, base: [.backgroundDecode]))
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
    private let batchLimit = 60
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

        // 【2026-12-11 包 G】processor 的 identifier 进 cacheKey，所以按 host 分两批发：
        // 喜马图床不带 processor，非喜马图床带降采样 —— 两批各自和显示侧命中同一条缓存。
        let plainURLs = urls.filter { CoverPipeline.isXmcdn($0) }
        let downsampledURLs = urls.filter { !CoverPipeline.isXmcdn($0) }

        // .backgroundDecode：解码离开主线程；.downloadPriority(0.8)：预取排在正在显示的图后面，
        // 但不排到队尾饿死（默认 0.5）。两批并行跑，各自一个 ImagePrefetcher 实例。
        let task = Task { [weak self] in
            async let plain: Void = Self.prefetch(plainURLs, options: [
                .backgroundDecode,
                .downloadPriority(0.8)
            ])
            async let downsampled: Void = Self.prefetch(downsampledURLs, options: [
                .backgroundDecode,
                .downloadPriority(0.8),
                .processor(CoverPipeline.downsampling)
            ])
            _ = await plain
            _ = await downsampled
            self?.reap()
        }

        lock.lock()
        tasks.append(task)
        if tasks.count > 8 { tasks.removeFirst(tasks.count - 8) }
        lock.unlock()
    }

    /// 跑一批预取（空批直接返回）。失败吞掉：预取只是加速手段，失败由显示侧自己再试。
    private static func prefetch(_ urls: [URL], options: KingfisherOptionsInfo) async {
        guard !urls.isEmpty else { return }
        _ = try? await ImagePrefetcher.prefetch(urls: urls, options: options)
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

