import SwiftUI
import UIKit

/// 撤销条 + 长按确认（2026-12-10）。
///
/// 两件事放在一个文件，因为它们是同一类问题的两面：
///  · **可撤销**的删除 → 先删再给 5 秒反悔（`undo-bar`）；
///  · **不可逆**的破坏性操作 → 长按 1.2 秒代替弹窗确认（`hold-confirm`）。
///
/// 参数来源：dinggao.design 的 `undo-bar` / `hold-confirm` + 项目令牌。
/// 设计约束：
///  · 位置 = 底栏之上 16pt（`BottomDock.effectiveHeight + 16`）；
///  · 高 48、圆角 14（`DS.Radius.bar`；注意 `DS.Radius.l` 是 16，不是 14）；
///  · 底走 `dsGlass(.elevated, radius: 14)`，与所有玻璃面板同一入口；
///  · 撤销按钮热区 44×44（`DS.hitTarget`）；
///  · 倒计时环：线宽 2pt，从 12 点顺时针减少，环长 = 周长 × 剩余比例；
///  · 停留 5.0s（VoiceOver 下 8.0s）；横滑 12pt 且速度 > 120pt/s 立即关闭；
///  · 入场/出场都走 `DS.Motion.curveShort`（300ms）；
///  · 2 秒内同类操作合并计数（「已删除 3 条书签」）。

// MARK: - 撤销中心

/// 一条待撤销的操作。
struct UndoTask: Identifiable {
    let id = UUID()
    /// 合并用的同类键（"bookmark" / "follow" / "queue" / "download"）
    let kind: String
    /// 展示用名词（"书签" / "主播" / "队列项" / "下载记录"）
    let noun: String
    /// 归属页面标识（"home" / "bookmarks" / "downloads" / "followed-anchors" / "play-queue"）。
    /// `""` = 不限定页面（旧调用点兼容；对应 UndoBar 的 `owner == nil`）。
    var owner: String = ""
    /// 自定义文案：非「删除」语义的操作（例如「不感兴趣」= 已隐藏这本书）用它，
    /// nil 时保持原来的「已删除 N 条X / 已删除X」。默认 nil → 现有调用点零改动。
    var title: String? = nil
    /// 已经发生的"逻辑删除"的提交动作：撤销条过期或用户划过关闭时才真正落盘
    var commits: [() -> Void] = []
    /// 撤销动作：把 UI（以及被推迟的落盘）还原
    var undos: [() -> Void] = []
    var shownAt = Date()

    var count: Int { commits.count }
}

/// 全局唯一撤销中心。页面只管 `show(...)`，条的显示/倒计时/合并都在这里。
@MainActor
final class UndoCenter: ObservableObject {
    static let shared = UndoCenter()

    /// 当前要显示的那一条（nil = 不显示）
    @Published private(set) var task: UndoTask?
    /// 倒计时环的剩余比例（1 → 0），由 `UndoBar` 读取
    @Published private(set) var remaining: Double = 1

    /// 合并窗口：2 秒内同 kind 的操作合并计数
    private let mergeWindow: TimeInterval = 2.0
    /// 停留时长：VoiceOver 用户看得慢，延长到 8s
    private var dwell: TimeInterval { UIAccessibility.isVoiceOverRunning ? 8.0 : 5.0 }

    private var expireTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?

    private init() {}

    /// 记一次"已删除"。
    /// - Parameters:
    ///   - kind: 合并键；同 kind 且距上次 2s 内 → 合并计数
    ///   - noun: 展示名词（「书签」「主播」…）
    ///   - owner: 归属页面；`""` = 不限定（旧调用点兼容）。合并只发生在同一 owner 内
    ///   - title: 自定义文案（非删除语义用，如「已隐藏这本书」）；nil = 走「已删除…」
    ///   - commit: 真正落盘（过期/划走时执行）
    ///   - undo: 还原 UI（点撤销时执行）
    func show(kind: String, noun: String, owner: String = "", title: String? = nil,
              commit: @escaping () -> Void, undo: @escaping () -> Void) {
        if var cur = task, cur.kind == kind, cur.owner == owner,
           Date().timeIntervalSince(cur.shownAt) <= mergeWindow {
            // 合并：同一次展示里累计条数，把新的提交/撤销追加进去
            cur.commits.append(commit)
            cur.undos.append(undo)
            // 合并后仍以最新一次给的文案为准；没给就沿用上一条的
            cur.title = title ?? cur.title
            cur.shownAt = Date()
            task = cur
        } else {
            // 换了一条：上一条还没结算 → 先结算（用户没撤销 = 接受删除）
            settleCurrent()
            task = UndoTask(kind: kind, noun: noun, owner: owner, title: title,
                            commits: [commit], undos: [undo])
        }
        restartCountdown()
    }

    /// 用户点「撤销」：倒序执行还原，不落盘
    func undo() {
        guard let cur = task else { return }
        expireTask?.cancel(); tickTask?.cancel()
        task = nil
        remaining = 1
        for u in cur.undos.reversed() { u() }
    }

    /// 倒计时到点 / 用户横滑关闭：真正落盘
    func settle() {
        expireTask?.cancel(); tickTask?.cancel()
        settleCurrent()
        task = nil
        remaining = 1
    }

    /// 页面消失时调用：把没结算的落盘（离开页面 = 接受删除），避免"视图没了但数据还在"
    func flush() {
        if task != nil { settle() }
    }

    private func settleCurrent() {
        guard let cur = task else { return }
        for c in cur.commits { c() }
    }

    private func restartCountdown() {
        expireTask?.cancel(); tickTask?.cancel()
        let total = dwell
        remaining = 1
        let started = Date()
        // 环：线性从 1 减到 0（与真实计时同源，不用动画近似）
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let left = 1 - Date().timeIntervalSince(started) / total
                self?.remaining = max(0, left)
                if left <= 0 { return }
                try? await Task.sleep(nanoseconds: 33_000_000)   // ≈30fps 足够，省 GPU
            }
        }
        // 到点结算
        expireTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(total * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }
}

// MARK: - 撤销条本体

struct UndoBar: View {
    @ObservedObject var center: UndoCenter = .shared
    /// 底边距：默认贴在底栏之上 16pt；面板里（sheet）由调用方传更小的值
    var bottomInset: CGFloat? = nil
    /// 只显示属于这个页面的任务；nil = 不限定（显示任意页面的任务）
    var owner: String? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 横滑起点时间（算速度用；DragGesture 不给速度，只能自己算）
    @State private var dragStartedAt: Date?

    private var resolvedBottom: CGFloat {
        if let bottomInset { return bottomInset }
        return BottomDock.effectiveHeight(for: dynamicTypeSize) + DS.Space.l
    }

    var body: some View {
        Group {
            if let task = center.task, isVisible(task) {
                bar(task)
                    .padding(.bottom, resolvedBottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(DS.Motion.adaptive(DS.Motion.curveShort), value: center.task?.id)
    }

    /// 只渲染本页发起的任务；未指定 owner 的条（nil）保持旧行为，任何任务都显示。
    private func isVisible(_ task: UndoTask) -> Bool {
        guard let owner else { return true }
        return task.owner == owner
    }

    private func bar(_ task: UndoTask) -> some View {
        HStack(spacing: DS.Space.m) {
            Text(caption(task))
                .font(DS.Font.subheadline)
                .foregroundStyle(DS.Palette.onSurface)
                .lineLimit(1)
            undoButton
        }
        .padding(.leading, DS.Space.l)
        .padding(.trailing, DS.Space.xs)
        // 【P2-13 2026-12-11】height → minHeight：常规字号下文字 + 44 热区矮于 48，布局逐字不变；
        // 无障碍大字号下文字长高时条跟着长，不再削字。
        .frame(minHeight: 48)
        .dsGlass(.elevated, radius: DS.Radius.bar)
        // 【G-02 2026-12-11】不要再叠第三层手写阴影：dsGlass 已经套了 DS.Glass.shadow() 的双层
        // （0.12/15/10 + 0.06/2/1）。这里原来的 0.18/12/6 正是令牌里被否决的旧值，
        // 令牌改轻时漏了这一处，结果撤销条比 dock 更黑更紧，深色下最容易发脏。
        // minimumDistance 12：小于 12pt 的触摸交给里面的「撤销」按钮，不抢点击
        .gesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in if dragStartedAt == nil { dragStartedAt = value.time } }
                .onEnded { value in
                    let started = dragStartedAt ?? value.time
                    dragStartedAt = nil
                    // 速度 = 位移 / 实际拖动时长（下限 30ms，防除零放大）
                    let dt = max(0.03, value.time.timeIntervalSince(started))
                    let velocity = abs(value.translation.width) / dt
                    // 横滑轻扫关闭：位移 > 12pt 且速度 > 120pt/s
                    if abs(value.translation.width) > 12, velocity > 120 {
                        center.settle()
                    }
                }
        )
        .accessibilityElement(children: .contain)
    }

    /// 条上那行文字。
    /// 给了 `title` 就用它（「已隐藏这本书」这类非删除语义）；【P1-9】合并计数 > 1 时补上「（共 N 本）」，
    /// 否则 2 秒内连隐藏两本仍写「这本书」。`count == 1` 时一字不变。
    /// 没给 `title` 就保持改造前的「已删除 N 条X / 已删除X」，四个旧入口的观感一个字都没变。
    private func caption(_ task: UndoTask) -> String {
        if let title = task.title {
            return task.count > 1 ? "\(title)（共 \(task.count) 本）" : title
        }
        return task.count > 1 ? "已删除 \(task.count) 条\(task.noun)" : "已删除\(task.noun)"
    }

    /// 撤销按钮：44×44 热区 + 外围倒计时细环（12 点起顺时针减少）
    private var undoButton: some View {
        Button {
            center.undo()
        } label: {
            ZStack {
                Circle()
                    .trim(from: 0, to: center.remaining)
                    .stroke(DS.Palette.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))          // 12 点起
                    .frame(width: 30, height: 30)
                Text("撤销")
                    .font(DS.Font.footnote.weight(.semibold))
                    .foregroundStyle(DS.Palette.primary)
            }
            .frame(width: DS.hitTarget, height: DS.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("撤销")
    }
}

// MARK: - 挂载修饰符

extension View {
    /// 在页面底部挂一条撤销条。四个删除入口各挂一次。
    /// `owner` 传页面 id：只显示该页面自己发起的任务，避免首页隐藏的书在书签页弹「已隐藏这本书」。
    func undoBar(bottomInset: CGFloat? = nil, owner: String? = nil) -> some View {
        overlay(alignment: .bottom) { UndoBar(bottomInset: bottomInset, owner: owner) }
    }
}

// MARK: - 长按确认（不可逆操作用）

/// 长按 1.2 秒才触发，代替破坏性操作的确认弹窗。
///
/// 行为（dinggao `hold-confirm`）：
///  · 按住后光环 `trim 0→1` 线性增长，线宽 3pt、颜色 `Theme.accent`；
///  · 满 100%：`impact(.medium)` + 0.18s 缩放到 0.94 再回 1.0，然后执行动作；
///  · 未满松手：光环 0.15s 收回，不执行；
///  · 热区恒 ≥ 44（`DS.hitTarget`）。
struct HoldConfirmButton<Label: View>: View {
    var duration: Double = 1.2
    var action: () -> Void
    @ViewBuilder var label: Label

    @State private var progress: Double = 0
    @State private var pressing = false
    @State private var scale: CGFloat = 1
    @State private var holdTask: Task<Void, Never>?
    @State private var fired = false

    var body: some View {
        Button(action: {}) {
            label
                .frame(minWidth: DS.hitTarget, minHeight: DS.hitTarget)
                .overlay {
                    // 光环画在内容外围，不遮挡文字
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .scaleEffect(scale)
                        .opacity(progress > 0 ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // VoiceOver 没法"按住 1.2 秒"：读屏双击直接执行（等价于长按完成）
        .accessibilityHint("需要长按 1.2 秒才会执行；使用旁白时双击即执行")
        .accessibilityAction { action() }
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !pressing { begin() } }
                .onEnded { _ in cancelHold() }
        )
    }

    private func begin() {
        guard !pressing, !fired else { return }
        pressing = true
        progress = 0
        let started = Date()
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            while !Task.isCancelled {
                let p = Date().timeIntervalSince(started) / duration
                progress = min(1, p)
                if p >= 1 { fire(); return }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        pressing = false
        guard !fired else { return }
        withAnimation(.easeOut(duration: 0.15)) { progress = 0 }
    }

    private func fire() {
        fired = true
        pressing = false
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        // 0.18s 的「按下-回弹」：先 0.10 压到 0.94，再 0.08 回 1.0
        withAnimation(.easeIn(duration: 0.10)) { scale = 0.94 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 100_000_000)
            withAnimation(.easeOut(duration: 0.08)) { scale = 1 }
            try? await Task.sleep(nanoseconds: 80_000_000)
            action()
            progress = 0
            fired = false
        }
    }

}
