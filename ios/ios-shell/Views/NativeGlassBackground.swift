import SwiftUI
import UIKit

/// 把 `UIGlassEffect` 垫在内容后面的 SwiftUI 包装（iOS 26+）。
///
/// 注意（XMGO 踩过的坑，代码里也写了）：
///  · 父级 `.opacity()` / `.mask` / `.compositingGroup()` 会让 UIGlassEffect 失效 ——
///    自绘 dock 的迷你条用 0/1 两档 opacity 显隐，静止态是 0 或 1，不落在中间值，可以接受；
///  · 玻璃不要嵌套原生玻璃（`liquidGlass` 里用 Environment 标记阻断）；
///  · 「降低透明度」「提高对比度」都不走原生，交给上层分支。
struct NativeGlassBackground: UIViewRepresentable {
    let radius: CGFloat
    let tint: Color?
    let isInteractive: Bool

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView()
        // 纯装饰层：不吃触摸、不进无障碍树
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.clipsToBounds = true
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        if let effect = LiquidGlassNative.makeEffect() {
            view.effect = effect
        }
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        view.clipsToBounds = true
        if view.effect == nil, let effect = LiquidGlassNative.makeEffect() {
            view.effect = effect
        }
    }
}
