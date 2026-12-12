//
//  LiquidGlass.swift
//  真·液态玻璃的 SwiftUI 封装（Metal layerEffect）
//
//  ⚠️ 事实校正（2.7.1 P0）：SwiftUI 的 layerEffect 只光栅化**被修饰视图自身**，
//     SwiftUI::Layer 里没有「视图底下滚过的页面背景」。挂在全透明形状上时采到的全是 (0,0,0,0)，
//     旧 shader 会把它画成 rgba(0,0,0,0.90) 的黑块。所以 iOS 17–25 不再自动走 Metal：
//     统一回退与全站一致的合成光学玻璃 dsGlass(.container)。
//
//  降级：
//    · 辅助功能「降低透明度」→ 原生分支关闭，同样回退 dsGlass（它自带不透明语义底）
//

import SwiftUI

public extension View {

    /// 真·液态玻璃：Metal 采样背景层，做圆角 SDF 折射 + RGB 色散 + 菲涅尔 + 模糊
    ///
    /// - Parameters:
    ///   - radius: 圆角（同时用于裁剪，避免折射溢出圆角）
    ///   - strength: 折射强度（0 = 只模糊不折射；0.3~0.5 比较自然）
    ///   - dispersion: 色散强度（0 = 无色散；0.12 接近 liquid-glass 默认）
    ///   - frost: 磨砂程度（0 = 完全透明，1 = 全模糊）
    ///   - tint: 玻璃着色。**默认 .clear**（不染色）——
    ///     以前默认 .white 又被乘了 0.18，整块玻璃会发白发灰，正是规范判定的失败态；
    ///     需要强调时传极淡主色（如 DS.Palette.primaryContainer），不要传纯白。
    /// 三路径玻璃（2.7.1 修正后只剩两条）：
    ///  1) iOS 26+ 且运行时真的有 UIGlassEffect、未开「降低透明度」→ **Apple 官方原生玻璃**（垫在内容后面）
    ///  2) 其余（iOS 17–25 / 降低透明度）→ 合成光学玻璃 dsGlass(.container)，零 GPU
    ///  Metal shader 路径（LiquidGlassModifier）不再被自动调度：layerEffect 只光栅化被修饰视图自身，
    ///  挂在全透明形状上采到的是空层，旧实现把它画成 90% 纯黑块。
    ///  strength / dispersion / frost 三个参数现在只对 Metal 路径有意义，回退路径不读它们。
    func liquidGlass(radius: CGFloat = 22,
                     strength: CGFloat = 0.35,
                     dispersion: CGFloat = 0.12,
                     frost: CGFloat = 0.55,
                     tint: Color = .clear) -> some View {
        modifier(LiquidGlassDispatch(radius: radius,
                                     strength: strength,
                                     dispersion: dispersion,
                                     frost: frost,
                                     tint: tint))
    }
}

// MARK: - 三路径调度（A2）

private struct LiquidGlassDispatch: ViewModifier {
    let radius: CGFloat
    let strength: CGFloat
    let dispersion: CGFloat
    let frost: CGFloat
    let tint: Color

    // 【A2 修复】SwiftUI 的 EnvironmentValues 里这个键叫 `colorSchemeContrast`，
    // 不是 `accessibilityContrast`（后者是 UIKit 的 UITraitCollection 属性）。
    // 之前写成 accessibilityContrast → 编译器报「cannot infer key path type from context」。
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency: Bool
    @Environment(\.colorSchemeContrast) private var contrast: ColorSchemeContrast
    @Environment(\.colorScheme) private var colorScheme: ColorScheme

    /// 原生路径的准入条件：系统支持 + 两个辅助功能开关都没开。
    /// （不做嵌套阻断：本项目只有 dock / 迷你条两处玻璃调用，天然不嵌套；
    ///   Environment 那套在 Swift 里推断不出 keyPath 类型，已移除。）
    /// 【2026-12-08】去掉 contrast != .increased 这一条：原生玻璃会自动适配「增强对比度」，
    /// 把它关掉反而退回没做无障碍适配的自绘 shader = 退化。
    private var useNative: Bool {
        LiquidGlassNative.isSupported && !reduceTransparency
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if useNative {
            content
                // 原生玻璃垫在内容**后面**（UIVisualEffectView 只画材质，不参与布局）
                .background(NativeGlassBackground(radius: radius,
                                                  tint: tint,
                                                  isInteractive: false))
                // 【2026-12-08】这里**不能**再加 .clipShape：圆角已由 UIVisualEffectView
                // 自己的 layer.cornerRadius 裁掉。在父视图上再套一层等于给玻璃加 mask，
                // Apple 明说会导致效果失效甚至抛异常。

                .task { GlassPathLog.writeOnce(path: "native") }
        } else {
            // 【2.7.1 P0】iOS 17–25（以及「降低透明度」下的 iOS 26）不再走 LiquidGlassModifier：
            // layerEffect 只光栅化被修饰视图自身，挂在全透明形状上时 shader 采到的全是空层，
            // 旧实现直接画出一块 rgba(0,0,0,0.90) 的黑块。统一回退全站一致的合成光学玻璃。
            content
                .dsGlass(.container, radius: radius)
                .task { GlassPathLog.writeOnce(path: "dsglass") }
        }
    }
}

/// 真机验证用：只记一次，别刷日志。
enum GlassPathLog {
    private static var logged = false

    /// - Parameter path: "native"（iOS 26 原生玻璃）/ "dsglass"（合成光学玻璃回退）
    static func writeOnce(path: String) {
        guard !logged else { return }
        logged = true
        let ios = ProcessInfo.processInfo.operatingSystemVersionString
        CrashLog.write("GLASS", "path=\(path) ios=\(ios)")
    }
}

/// Metal layerEffect 路径。**2.7.1 起没有任何自动分支会走这里**（见 LiquidGlassDispatch.body）。
/// 留着它是因为它仍是 LiquidGlass.metal 的唯一 Swift 调用方：将来若要再做 Metal 实验，
/// 只能挂在**自身有内容**的视图上 —— 挂在全透明形状上采到的是空层，
/// shader 侧已有空层防御（采样 alpha 全 0 → 输出全透明），不会再出黑块。
@available(iOS 17.0, *)
private struct LiquidGlassModifier: ViewModifier {
    let radius: CGFloat
    let strength: CGFloat
    let dispersion: CGFloat
    let frost: CGFloat
    let tint: Color

    /// 「降低透明度」打开时不做折射（辅助功能优先）
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    /// maxSampleOffset 必须 >= 最大折射偏移，否则边缘会被裁掉（宁大勿小）
    private var maxSampleOffset: CGFloat {
        let band = max(8.0, radius * 0.9)
        let maxRefract = band * strength * (1.0 + dispersion)
        // 再叠一层 9tap 模糊半径，取两者之和并留 2pt 余量
        return maxRefract + frost * 5.0 + 2.0   // 【P1】与 shader 的 5-tap 同步
    }

    func body(content: Content) -> some View {
        let effectiveTint: Color = colorScheme == .dark
            ? tint.opacity(0.10)
            : tint.opacity(0.18)

        content
            // 【V6 高2】关闭折射（「降低透明度」）时不能只剩一块全透明的底板 ——
            // 那样 dock 只剩图标浮着、迷你条只剩文字。降级要的是「不折射」，不是「没玻璃」：
            // 这里补一层近乎不透明的语义底（深色/浅色自适应），视觉上仍是玻璃面板。
            .background {
                if reduceTransparency {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(DS.Palette.surface)
                }
            }
            .visualEffect { view, proxy in
                view.layerEffect(
                    ShaderLibrary.liquidGlass(
                        // 用两个 float 显式构造 float2，避免 .float2(CGSize) 重载在不同 SDK 上不一致
                        .float2(Float(proxy.size.width), Float(proxy.size.height)),
                        .float(Float(radius)),
                        .float(Float(strength)),
                        .float(Float(dispersion)),
                        .float(Float(frost)),
                        .color(effectiveTint)
                    ),
                    maxSampleOffset: CGSize(width: maxSampleOffset, height: maxSampleOffset),
                    isEnabled: !reduceTransparency
                )
            }
            // 折射采样可能越出圆角，裁一刀保证视觉边界干净
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
