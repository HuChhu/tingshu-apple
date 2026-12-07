//
//  LiquidGlass.swift
//  真·液态玻璃的 SwiftUI 封装（Metal layerEffect）
//
//  ⚠️ 分层：layerEffect 作用于「这一层**之下**已渲染的内容」，所以玻璃必须盖在内容**上面**，
//     不能当背景用。设计规范里只有 L2（迷你条 / dock / 播放键）允许用它，同屏最多 2 个。
//
//  降级：
//    · iOS < 17 → .ultraThinMaterial 圆角底
//    · 辅助功能「降低透明度」→ isEnabled = false（回到不折射，仅保留圆角裁剪）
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
    @ViewBuilder
    func liquidGlass(radius: CGFloat = 22,
                     strength: CGFloat = 0.35,
                     dispersion: CGFloat = 0.12,
                     frost: CGFloat = 0.55,
                     tint: Color = .clear) -> some View {
        if #available(iOS 17.0, *) {
            self.modifier(
                LiquidGlassModifier(radius: radius,
                                    strength: strength,
                                    dispersion: dispersion,
                                    frost: frost,
                                    tint: tint)
            )
        } else {
            self.background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
        }
    }
}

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
