import SwiftUI
import UIKit

/// 错误反馈组件（2026-12-10）
///
/// 参数来源：transitions.dev 的 `12-error-state-shake`（skills/transitions-dev/12-error-state-shake.md）
/// 实测默认值：`--shake-distance 6px / --shake-overshoot 4px / --shake-dur-a 80ms / --shake-dur-b 60ms /
/// --revert-hold 3000ms / --revert-dur 280ms`，曲线 `cubic-bezier(0.22, 1, 0.36, 1)`
/// —— 那条曲线与我们已有的 `DS.Motion.curveShort` **完全同参**，所以直接复用，不新增令牌。
///
/// 为什么不用 `.alert`：系统弹窗打断一切、要点一下才消失；而登录失败/下载失败/取地址失败
/// 都是「就地可以再试一次」的错误，抖一下 + 边框变红 + 3 秒自恢复更轻。
enum DSErrorShake {
    /// 首段位移（pt）
    static let first: CGFloat = 6
    /// 回程过冲（pt）
    static let overshoot: CGFloat = 4
    /// 去程时长（秒）
    static let durA: Double = 0.08
    /// 回程时长（秒）
    static let durB: Double = 0.06
    /// 错误态保持多久后自动恢复（秒）
    static let revertHold: Double = 3.0
    /// 恢复淡出时长（秒）
    static let revertDur: Double = 0.28
    /// 边框变色时长（秒）—— transitions.dev 的 150ms ease-out
    static let borderDur: Double = 0.15
}

/// 水平抖动修饰符：`trigger` 每变化一次抖一次（不循环、不叠加）。
///
/// 三段位移：`0 → +6 → -4 → 0`（去 80ms、回 60ms、落位 60ms）。
/// **减弱动态效果下完全不抖**（只保留边框/文字的变化），符合 `DS.Motion.reduced` 的降级精神：
/// 抖动是纯装饰，没有信息量，去掉不损失可读性。
private struct DSErrorShakeModifier: ViewModifier {
    let trigger: Int
    @State private var dx: CGFloat = 0
    /// 正在抖动时的令牌：新一次触发会让旧的 Task 失效，避免两次抖动叠加
    @State private var run = 0

    func body(content: Content) -> some View {
        content
            .offset(x: dx)
            .onChange(of: trigger) { _, _ in fire() }
    }

    private func fire() {
        guard trigger > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        run &+= 1
        let myRun = run
        dx = 0
        // 去程
        withAnimation(DS.Motion.curveShort) { dx = DSErrorShake.first }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(DSErrorShake.durA * 1_000_000_000))
            guard run == myRun else { return }
            withAnimation(DS.Motion.curveShort) { dx = -DSErrorShake.overshoot }
            try? await Task.sleep(nanoseconds: UInt64(DSErrorShake.durB * 1_000_000_000))
            guard run == myRun else { return }
            withAnimation(DS.Motion.curveShort) { dx = 0 }
        }
    }
}

/// 错误态外壳：抖动 + 边框变色 + 保持 3s 自动恢复。
///
/// 现有四处调用（2026-12-11 接入）：
/// · 播放页取地址失败块 —— `.dsError(true, shakeOnAppear: true)`：出错才插进来，靠 onAppear 抖
/// · 专辑详情错误页 —— `.dsError(true, shakeOnAppear: true, border: false)`：已有错误语气，不再套红框
/// · 下载失败行 —— `.dsError(rec.state == .failed, border: false)`：状态翻成 failed 那一刻抖
/// · 换源失败文案 —— `.dsShake(switchErrTick)`：文案被替换也算一次新失败
/// 恢复时不抖，只把边框与文字淡回中性（280ms）。
private struct DSErrorShell: ViewModifier {
    let isError: Bool
    let cornerRadius: CGFloat
    /// 错误视图是「出错那一刻被插进来」的（播放错误块、专辑错误页）时置 true：
    /// onChange 只在**已经在屏上**的值变化时触发，插进来时初始值就是 true，不 onAppear 就永远不抖。
    let shakeOnAppear: Bool
    /// 错误页/失败行已经有红色文案，再套一圈红框是双重编码 —— 这些位置传 false。
    let showsBorder: Bool
    @State private var shakeTick = 0
    @State private var held = false

    func body(content: Content) -> some View {
        content
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(showsBorder && held ? DS.Palette.error : .clear, lineWidth: 1)
            )
            .modifier(DSErrorShakeModifier(trigger: shakeTick))
            .onAppear { if isError && shakeOnAppear { activate() } }
            .onChange(of: isError) { _, now in
                if now {
                    activate()
                } else {
                    withAnimation(.easeOut(duration: DSErrorShake.revertDur)) { held = false }
                }
            }
    }

    /// 抖一下 + 需要时点亮边框；3s 后边框自动淡回。
    private func activate() {
        shakeTick &+= 1
        guard showsBorder else { return }
        withAnimation(.easeOut(duration: DSErrorShake.borderDur)) { held = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(DSErrorShake.revertHold * 1_000_000_000))
            guard isError else { return }
            withAnimation(.easeOut(duration: DSErrorShake.revertDur)) { held = false }
        }
    }
}

extension View {
    /// 抖一下（不带动边框/保持逻辑）
    func dsShake(_ trigger: Int) -> some View {
        modifier(DSErrorShakeModifier(trigger: trigger))
    }

    /// 完整错误态：抖动 + 红边框 + 3s 自动恢复
    /// - shakeOnAppear: 错误视图是出错瞬间插进来的（onChange 抓不到），传 true 才会抖
    /// - border: 已经有红色文案的位置传 false，避免双重编码
    func dsError(_ isError: Bool,
                 cornerRadius: CGFloat = DS.Radius.m,
                 shakeOnAppear: Bool = false,
                 border: Bool = true) -> some View {
        modifier(DSErrorShell(isError: isError, cornerRadius: cornerRadius,
                              shakeOnAppear: shakeOnAppear, showsBorder: border))
    }
}