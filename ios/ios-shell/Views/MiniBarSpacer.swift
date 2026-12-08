import SwiftUI
import UIKit

/// 底部占位（2026-12-07 FB/FJ/FK）：挂在**页面自己的滚动容器**上，把内容顶到迷你条上方。
///
/// 为什么不是挂在 TabView / NavigationStack 外面：
///   SwiftUI 的容器（TabView、NavigationStack）会把挂在自己身上的 safeAreaInset 吃掉，
///   里面的 ScrollView / List 不一定继承 —— 内容照样滚到迷你条与 dock 胶囊后面（用户实测）。
///   所以占位必须挂在**真正滚动的那一层**上，一层都不能少。
///
/// 三种形态由环境里的宽度类 + 系统版本决定（与 RootTabView 的档位判定一致）：
///   · .withDock —— 自绘 dock 档（compact）：条高 + 间隙 + dock 胶囊 + 8
///   · .barOnly  —— iOS17–25 的 regular 档：只有迷你条，没有自绘 dock
///   · .none     —— iOS 26 配件档：留白由系统 tabViewBottomAccessory 负责，页面不再挂
///
/// 取舍：如果某个系统版本其实会传播外层 inset，就会多一段空白。这是**有意选择**：
/// 宁可多留白，也不能让内容被迷你条挡住。
struct MiniBarSpacer: View {
    enum Mode {
        case none
        /// iOS17–25 + regular：只有迷你条，没有自绘 dock
        case barOnly
        /// 自绘 dock 档：迷你条 + dock 胶囊
        case withDock
    }

    var mode: Mode = .withDock

    @ObservedObject private var player = Player.shared
    /// 【U2】辅助功能大字号下 dock 会变高，预留也必须跟着变（否则最后一行被盖住）
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 与 MiniPlayerBar 读同一个 key：用户收起小胶囊后，占位要跟着矮 12pt
    @AppStorage("ting.minibar.collapsed.v1") private var collapsed = false
    /// 底部安全区（P3）：静态读 key window 在冷启动首帧可能拿到 0 → 最后几行被 dock 盖。
    /// 初值取一次，onAppear / 旋转时再读（和 BottomDock 同一节奏），进帧循环的只有状态。
    @State private var bottomInset: CGFloat = MiniBarSpacer.bottomSafeInset

    /// 与 BottomDock.hasMiniPlayer / MiniPlayerBar.shouldShow 完全等价
    private var hasMiniPlayer: Bool {
        !player.nowPlaying.isEmpty && player.state != .stopped
    }

    /// 【V6 中3】只有**真在播**时才给迷你条留位置：
    /// 以前不播放也照样留 130pt（多 74pt 空白），用户对底部大片空白很敏感。
    /// dock 胶囊始终存在，所以 dock 那 56 一直保留。
    private var height: CGFloat {
        // 大字号下条会长高（frame(minHeight:)），预留必须同步，否则最后一行被盖住。
        // 常规字号 effectiveHeight 恒等于 barHeight / collapsedHeight，占位不变。
        let barPart = MiniPlayerBar.effectiveHeight(for: dynamicTypeSize, collapsed: collapsed)
            + Layout.miniBarGap + 8
        let barReserve = hasMiniPlayer ? barPart : 0
        switch mode {
        case .none:
            return 0
        case .barOnly:
            return barReserve
        case .withDock:
            // 【U2】dock 高度不再恒为 56：辅助功能大字号下它会变高，
            // 所以必须问 BottomDock.effectiveHeight —— 单一真相来源，不在这里另算一套。
            // 【2026-12-08】不再加整段安全区（34pt）：那是用户抱怨的「下面很空旷」。
            // 【Y1】但 dock 现在整体上移了 BottomDock.dockRaise（10pt），这里必须同补，
            // 否则胶囊会压住最后一行。
            return barReserve + BottomDock.effectiveHeight(for: dynamicTypeSize) + BottomDock.dockRaise
        }
    }

    var body: some View {
        Color.clear
            .frame(height: height)
            // 只占位，绝不拦截触摸（否则会重演「悬浮窗吃掉点击」）
            .allowsHitTesting(false)
            .animation(DS.Motion.adaptive(DS.Motion.smooth), value: hasMiniPlayer)
            .animation(DS.Motion.adaptive(DS.Motion.smooth), value: collapsed)
            .onAppear { bottomInset = Self.bottomSafeInset }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                bottomInset = Self.bottomSafeInset
            }
    }
}

extension MiniBarSpacer {
    /// 与 BottomDock.windowBottomInset 同源（Home indicator ≈ 34pt）
    static var bottomSafeInset: CGFloat { BottomDock.windowBottomInset }

    /// 与 RootTabView 的档位判定同源：iOS 26 + regular = 系统配件档（系统给留白）；
    /// 其余组合都要页面自己挂（compact 走自绘 dock，iOS17–25 regular 走系统 TabBar + 迷你条）。
    static func mode(regularWidth: Bool) -> Mode {
        if #available(iOS 26.0, *) {
            return regularWidth ? .none : .withDock
        }
        return regularWidth ? .barOnly : .withDock
    }
}

/// 挂在**每个页面自己的滚动容器**上（不是 Tab 根、不是 NavigationStack 外面）。
/// 开关与档位判定同源：配件档不挂（系统负责），其余档都挂。
struct MiniBarSpacerModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var hSizeClass

    func body(content: Content) -> some View {
        let mode = MiniBarSpacer.mode(regularWidth: hSizeClass == .regular)
        if mode == .none {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                MiniBarSpacer(mode: mode)
            }
        }
    }
}
