import SwiftUI
import UIKit
import Kingfisher

/// 评论 / 评价正文里的官方表情（`[哈哈]` → 官方 GIF）。
///
/// 为什么不用自绘 FlowLayout：评论行现在依赖 `lineLimit` / `fixedSize` /
/// 动态字体 / 截断省略号，这些语义都长在 `Text` 上。换成自写 Layout 就要
/// 自己实现换行、截断与测量，本机没有 Swift 编译器，风险不可控。
/// 这里走 `Text + Text(Image)` 拼接：**排版语义与 Text 完全一致**，
/// 代价是 GIF 只显示首帧（静态）。动画要实现得换自绘布局，属于以后的事。
///
/// 图片走 Kingfisher（内存 + 磁盘缓存、在途去重都是库内的），
/// 加载失败 / 未登记的名字**原样显示 `[名字]`**，绝不吃用户正文。
struct EmojiText: View {
    /// 正文（可能含 `[表情名]`）
    let text: String
    /// 表情在行内的边长（pt）。默认 18：正文 13pt 时略高于字高，
    /// 再大就会把评论行撑得很松。
    var emojiPoints: CGFloat = 18

    /// 已经拿到的表情图（名字 → 已缩放 UIImage）。没拿到时渲染原文。
    @State private var images: [String: UIImage] = [:]

    /// 位置参数 init：调用点写 `EmojiText(comment.content)` 更贴近原来 `Text(...)` 的读法。
    /// 不加这个的话会走 memberwise `EmojiText(text:)`，两处调用点会报
    /// "missing argument label 'text:' in call"（CI 实测）。
    init(_ text: String, emojiPoints: CGFloat = 18) {
        self.text = text
        self.emojiPoints = emojiPoints
    }

    /// 全局缓存：列表滚动时同一张表情不重复解码/缩放。
    /// 键里带边长 —— 将来不同字号用不同尺寸，不能互相污染。
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        // 110 个表情 × 少量边长，200 条足够；给个上限免得长列表把内存吃满
        cache.countLimit = 200
        return cache
    }()

    var body: some View {
        composed
            .task(id: text) { await loadMissing() }
            // 【H7】表情是 `Text(Image(...))` 拼进去的，读屏会把图片段念成「图片」或直接跳过，
            // 正文因此断掉。这里统一把「[名字]」还原成纯文本标签（不带方括号），
            // 让 VoiceOver 念完整句子。
            .accessibilityLabel(Self.spokenText(text))
    }

    /// 把正文里的 `[表情名]` 换成可以直接朗读的形式：去掉方括号，保留名字。
    /// 不用图名（GIF 文件名）—— 用户听到的应该是「哈哈」而不是「haha」。
    static func spokenText(_ raw: String) -> String {
        var out = ""
        for token in EmojiMap.tokens(in: raw) {
            switch token {
            case .text(let plain):
                out += plain
            case .emoji(let name, _):
                out += name
            }
        }
        return out
    }

    /// 把 token 拼成一个 Text。没图的先按原文渲染，图到了下一帧自然替换。
    private var composed: Text {
        var out = Text("")
        for token in EmojiMap.tokens(in: text) {
            switch token {
            case .text(let plain):
                out = out + Text(plain)
            case .emoji(let name, let raw):
                if let image = images[name] {
                    out = out + Text(Image(uiImage: image))
                } else {
                    out = out + Text(raw)
                }
            }
        }
        return out
    }

    @MainActor
    private func loadMissing() async {
        // 只为本行真正用到、且还没有图的名字发请求
        var pending: [String] = []
        for token in EmojiMap.tokens(in: text) {
            guard case .emoji(let name, _) = token else { continue }
            if images[name] == nil, !pending.contains(name) { pending.append(name) }
        }
        guard !pending.isEmpty else { return }

        for name in pending {
            guard let url = EmojiMap.url(for: name) else { continue }
            let key = Self.cacheKey(name, emojiPoints) as NSString

            if let hit = Self.cache.object(forKey: key) {
                images[name] = hit
                continue
            }
            // backgroundDecode：GIF 解码不占主线程（与 CoverLoader 同一套选项）
            let result = try? await KingfisherManager.shared
                .retrieveImage(with: url, options: [.backgroundDecode])
            guard let source = result?.image else { continue }

            let scaled = Self.scaled(source, points: emojiPoints)
            Self.cache.setObject(scaled, forKey: key)
            images[name] = scaled
        }
    }

    /// 把原图缩到 emojiPoints × emojiPoints（点）。固定 3x 渲染：
    /// 3x 屏清晰，2x 屏只是超采样，不会糊。
    private static func scaled(_ image: UIImage, points: CGFloat) -> UIImage {
        let size = CGSize(width: points, height: points)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 3
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private static func cacheKey(_ name: String, _ points: CGFloat) -> String {
        name + "@" + String(format: "%.1f", points)
    }
}
