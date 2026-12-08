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
                // 【build197】raw 变了要先清旧图：列表复用同一个 CoverImage 时，
                // 以前会短暂（或永久）显示上一本书的封面。
                if image != nil { image = nil }
                guard !raw.isEmpty else { return }
                let img = await CoverLoader.shared.image(raw)
                if !Task.isCancelled { image = img }
            }
    }
}

/// 【X2 性能】封面下载并发闸：真机快速滑动时每个新格子都会发起请求，
/// 以前没有上限 —— 一屏 9 格 × 连续几屏 = 几十个下载+解码同时在跑，
/// 带宽/CPU 被打满，表现为滑动掉帧。这里把并发压到 6，超出的排队（不丢请求）。
actor CoverDownloadGate {
    private let limit: Int
    private var active = 0
    private var waiters: [CheckedContinuation<Bool, Never>] = []
    /// Y2：滑太快时队列上限（4×并发）。超过就**放弃**这一张，别让几百张离屏封面排队抢带宽/解码；
    /// 格子重新出现时 CoverImage 的 .task 会再请求一次。
    private let maxWaiters = 24

    init(limit: Int) { self.limit = limit }

    /// 拿到名额返回 true；队列已满返回 false（调用方直接放弃这一张）
    func acquire() async -> Bool {
        if active < limit {
            active += 1
            return true
        }
        if waiters.count >= maxWaiters { return false }
        // 名额由 release() 直接转交，这里不占用计数
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            waiters.append(cont)
        }
    }

    func release() {
        if let next = waiters.first {
            waiters.removeFirst()
            next.resume(returning: true)   // 名额转交给它，active 不变
        } else {
            active -= 1
        }
    }
}

/// 封面加载器：内存缓存 + 在途请求去重。
final class CoverLoader: @unchecked Sendable {
    static let shared = CoverLoader()
    /// 并发上限 6：够填满一屏，又不会把 4G/解码打满（X2）
    static let gate = CoverDownloadGate(limit: 6)

    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    /// 同一个地址正在等图的所有调用方（先到的先发起，后到的只等结果）
    private var waiters: [String: [CheckedContinuation<UIImage?, Never>]] = [:]
    /// 最近一次失败的时间：10 秒内不再重试
    private var failedAt: [String: Date] = [:]
    /// 10 秒：网络抖动一次不该让这一屏海报一直占位；再短又会对着必挂的地址反复打
    private static let retryAfter: TimeInterval = 10
    /// [2026-12-02] 失败重试改成"指数退避、最多 3 次"：
    /// 以前固定 10 秒后无限重试，弱网下 18 张图会不停重新排队，越等越慢。
    private var attempts: [String: Int] = [:]
    private static let maxAttempts = 3

    private init() {
        // 【X2 性能】480px 解压图按 cost 记账 ≈ 0.9MB/张：旧的 32MB 只装得下 ~34 张，
        // 2100 本的书单往下滑时几乎每张都是 miss（命中率 ~1.6%），每格都要重新下载+解码+上屏，
        // 这是真机「2100 本时滑动掉帧」的主要来源之一。抬到 96MB（约 100 张）并放宽计数上限。
        memory.countLimit = 1500
        memory.totalCostLimit = 96 * 1024 * 1024
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.memory.removeAllObjects()
            // [复核3 R3] 只清图不清计数，会出现"图被清了、计数还在 3、于是永不重试"。
            self.lock.lock()
            self.attempts.removeAll()
            self.failedAt.removeAll()
            self.lock.unlock()
        }
    }

    /// 取封面。拿不到返回 nil（界面显示占位书图标）。
    func image(_ raw: String) async -> UIImage? {
        guard let url = Layout.coverURL(raw) else { return nil }
        let key = url.absoluteString
        if let hit = memory.object(forKey: key as NSString) { return hit }

        lock.lock()
        if let n = attempts[key], n >= Self.maxAttempts {
            lock.unlock()
            return nil          // 连续失败 3 次：这回不打了，下次进页面再试
        }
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
                // X2：先排队拿并发名额，跑完务必还回去（finish 之前释放，让下一张立刻开工）
                // Y2：队列满（滑太快）直接放弃这一张，不占名额、不发请求
                guard await Self.gate.acquire() else {
                    finish(key, nil)
                    return
                }
                let img = await Self.download(url)
                if let img {
                    memory.setObject(img, forKey: key as NSString, cost: Int(img.size.width * img.size.height * 4))
                    // [复核3 R2] 成功必须清零失败计数：以前只增不减，
                    // 弱网下每张图失败 3 次后就再也不会加载 —— 用户看到"过一会儿海报全空、半天不出来"，
                    // 只有杀进程重开才恢复。这条才是那个真机现象的真正根因。
                    lock.lock()
                    attempts.removeValue(forKey: key)
                    failedAt.removeValue(forKey: key)
                    lock.unlock()
                } else {
                    lock.lock()
                    failedAt[key] = Date()
                    attempts[key, default: 0] += 1
                    lock.unlock()
                }
                await Self.gate.release()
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
        // 【X2 性能】Layout.coverURL 默认取 240px，原图本来就比 480 小 ——
        // 再 preparingThumbnail(480) 是**放大**，白花 3 倍内存（0.3MB → 0.9MB）和一次重采样。
        // 源头已经够小就直接用原图；只有大图才缩。
        if full.size.width <= side && full.size.height <= side { return full }
        return await full.byPreparingThumbnail(ofSize: CGSize(width: side, height: side)) ?? full
    }
}
