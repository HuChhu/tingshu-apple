import SwiftUI

/// 底部占位（2026-12-07 FB）：**挂在每个 Tab 的内容根上**，把 ScrollView / List 顶上去。
///
/// 为什么不能只在 TabView 外面挂 safeAreaInset：
/// SwiftUI 的 TabView 会把挂在自己身上的 inset 吃掉 —— 各 Tab 的 ScrollView 不一定继承，
/// 内容照样滚到迷你条 + dock 胶囊后面（用户实测「很多地方仍被挡」）。
/// 和 MaybeHideTabBar 同一个道理：TabView 只读**当前 Tab** 的偏好/inset，所以要逐个 Tab 挂。
///
/// 取舍（按任务要求写进注释）：
/// 如果某个 iOS 版本外层 inset 确实也传播了，就会出现「外层胶囊 + 内层占位」重复，
/// 底部多一段空白。这是**有意选择**：宁可多留白，也不能让内容被迷你条挡住。
///
/// 高度口径：
///   · 有迷你条 = 条高（展开 60 / 收起 48）+ 条与 dock 的间隙 6 + dock 胶囊 56 + 8 呼吸
///   · 没有迷你条 = dock 胶囊 56 + 8 呼吸
/// 「有迷你条」的判据与 BottomDock.hasMiniPlayer / MiniPlayerBar.shouldShow 完全等价。
struct MiniBarSpacer: View {
    @ObservedObject private var player = Player.shared
    /// 与 MiniPlayerBar 读同一个 key：用户收起小胶囊后，占位要跟着矮 12pt
    @AppStorage("ting.minibar.collapsed.v1") private var collapsed = false

    private var hasMiniPlayer: Bool {
        !player.nowPlaying.isEmpty && player.state != .stopped
    }

    private var height: CGFloat {
        let dock = Layout.dockHeight + 8
        guard hasMiniPlayer else { return dock }
        let bar = collapsed ? MiniPlayerBar.collapsedHeight : MiniPlayerBar.barHeight
        return bar + Layout.miniBarGap + dock
    }

    var body: some View {
        Color.clear
            .frame(height: height)
            // 只占位，绝不拦截触摸（否则会重演「悬浮窗吃掉点击」）
            .allowsHitTesting(false)
            .animation(DS.Motion.adaptive(DS.Motion.smooth), value: hasMiniPlayer)
            .animation(DS.Motion.adaptive(DS.Motion.smooth), value: collapsed)
    }
}
