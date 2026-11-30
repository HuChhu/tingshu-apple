import SwiftUI
import UIKit

/// 封面图（2026-11-29）：全站封面统一走这一个组件。
///
/// 以前各页各写一份 AsyncImage，有三个问题：
///   ① AsyncImage 只认 URLCache，没有内存缓存 —— 列表一滑回来又重新解码，滚动发顿；
///   ② 同一张封面一屏出现几次就下载几次（在途请求不去重）；
///   ③ 加载失败的图每次出现都重打一遍，坏图越多越卡。
/// 现在：内存缓存 + 在途去重 + 失败 10 秒内不重试 + 按缩略图解码（原图再大也只解到 480px）。
struct CoverImage: View {
    private let raw: String
    private let cornerRadius: CGFloat
    @State private var image: UIImage?

    /// - Parameters:
    ///   - raw: 引擎给的原始封面地址（可以是 //imagev2.xmcdn.com/... 这种协议相对写法，空串也行）
    ///   - cornerRadius: 圆角，默认和图片统一圆角一致
    init(_ raw: String, cornerRadius: CGFloat = Layout.radiusImage) {
        self.raw = raw
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        // 2026-11-29 修复海报重叠：以前用 ZStack，ZStack 会被 Image 的固有尺寸（解码上限 480pt）
        // 撑大，clipShape 只能裁到 480pt，分类页/发现页两列卡片就互相盖住。
        // 现在用 Color.clear 当尺寸底座，它无条件接受调用方给的 frame / aspectRatio；
        // 图片放进 overlay 只负责绘制、不参与布局（overlay 永远跟随底座尺寸）。
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "book.closed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .background(Layout.cardFill)
            // 先按矩形裁掉 scaledToFill 的溢出，再交给圆角裁形；两层都只作用于绘制，不影响布局
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .task(id: raw) {
                guard image == nil else { return }
                let img = await CoverLoader.shared.image(raw)
                if !Task.isCancelled { image = img }
            }
    }
}

/// 封面加载器：内存缓存 + 在途请求去重。
final class CoverLoader: @unchecked Sendable {
    static let shared = CoverLoader()

    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    /// 同一个地址正在等图的所有调用方（先到的先发起，后到的只等结果）
    private var waiters: [String: [CheckedContinuation<UIImage?, Never>]] = [:]
    /// 最近一次失败的时间：10 秒内不再重试
    private var failedAt: [String: Date] = [:]
    /// 10 秒：网络抖动一次不该让这一屏海报一直占位；再短又会对着必挂的地址反复打
    private static let retryAfter: TimeInterval = 10

    private init() {
        memory.countLimit = 800
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.memory.removeAllObjects() }
    }

    /// 取封面。拿不到返回 nil（界面显示占位书图标）。
    func image(_ raw: String) async -> UIImage? {
        guard let url = Layout.coverURL(raw) else { return nil }
        let key = url.absoluteString
        if let hit = memory.object(forKey: key as NSString) { return hit }

        lock.lock()
        if let t = failedAt[key], Date().timeIntervalSince(t) < Self.retryAfter {
            lock.unlock()
            return nil
        }
        lock.unlock()

        return await withCheckedContinuation { (cont: CheckedContinuation<UIImage?, Never>) in
            lock.lock()
            if var list = waiters[key] {
                list.append(cont)
                waiters[key] = list
                lock.unlock()
                return
            }
            waiters[key] = [cont]
            lock.unlock()
            Task.detached(priority: .utility) { [self] in
                let img = await Self.download(url)
                if let img {
                    memory.setObject(img, forKey: key as NSString)
                } else {
                    lock.lock()
                    failedAt[key] = Date()
                    lock.unlock()
                }
                finish(key, img)
            }
        }
    }

    private func finish(_ key: String, _ image: UIImage?) {
        lock.lock()
        let list = waiters.removeValue(forKey: key) ?? []
        lock.unlock()
        for c in list { c.resume(returning: image) }
    }

    private static func download(_ url: URL) async -> UIImage? {
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let pair = try? await URLSession.shared.data(for: req) else { return nil }
        // 返回的是不带标签的元组 (Data, URLResponse)：写 pair.data / pair.response 编不过（CI 实测）
        guard (pair.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return await decode(pair.0, maxPixel: 480)
    }

    /// 按缩略图解码：原图 1000px 也只解到 maxPixel，列表里几十张同时驻留也不占内存
    private static func decode(_ data: Data, maxPixel: Int) async -> UIImage? {
        guard let full = UIImage(data: data) else { return nil }
        let side = CGFloat(maxPixel)
        return await full.byPreparingThumbnail(ofSize: CGSize(width: side, height: side)) ?? full
    }
}
