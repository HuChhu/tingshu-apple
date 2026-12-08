import SwiftUI
import UIKit

/// 把 UIGlassEffect 垫在内容后面的 SwiftUI 包装（iOS 26+）。
///
/// 坑（已按 Apple 文档核实）：
///  · 父级 .opacity()（中间值）/ .mask / .compositingGroup() 会让玻璃失效；
///    Apple 原文：mask 加在 UIVisualEffectView 的**父视图**上会抛异常。
///  · 圆角必须由 effect view **自己**裁（layer.cornerRadius + clipsToBounds），
///    外层不要再 .clipShape —— 那等于给父视图加 mask。
///  · 改 tintColor 后必须换一个**新的** effect 重新赋值才刷新（FabBar 实证）。
struct NativeGlassBackground: UIViewRepresentable {
    let radius: CGFloat
    let tint: Color?
    let isInteractive: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var appliedTintAlpha: CGFloat = -1
        var appliedInteractive = false
    }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView()
        // 纯装饰层：不吃触摸、不进无障碍树
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        apply(to: view, context: context, forceEffect: true)
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        apply(to: view, context: context, forceEffect: false)
    }

    private func apply(to view: UIVisualEffectView,
                       context: Context,
                       forceEffect: Bool) {
        let r = max(0, radius)
        if view.layer.cornerRadius != r {
            view.layer.cornerRadius = r
            view.layer.cornerCurve = .continuous
            view.clipsToBounds = true
        }

        let alpha = tint.map { UIColor($0).cgColor.alpha } ?? 0
        let needsNewEffect = forceEffect
            || view.effect == nil
            || context.coordinator.appliedTintAlpha != alpha
            || context.coordinator.appliedInteractive != isInteractive
        guard needsNewEffect else { return }

        // 不支持时 makeEffect 返回 nil：保留 nil effect，由上层 LiquidGlass.swift 回退，不在这里兜底
        view.effect = LiquidGlassNative.makeEffect(tint: tint, isInteractive: isInteractive)
        context.coordinator.appliedTintAlpha = alpha
        context.coordinator.appliedInteractive = isInteractive
    }
}
