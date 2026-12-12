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
    // 【2026-12-09 删除死状态】原来这里有个 @State bottomInset，在 onAppear / 旋转时赋值，
    // 但 height 从来没有读过它（高度全部由 BottomDock.effectiveHeight + dockRaise 决定）。
    // 写而不读 = 每次旋转白跑一次通知订阅，删掉。

    /// 与 BottomDock.hasMiniPlayer / MiniPlayerBar.shouldShow 完全等价
    private var hasMiniPlayer: Bool {
        !player.nowPlaying.isEmpty && player.state != .stopped
    }

    /// 【V6 中3】只有**真在播**时才给迷你条留位置：
    /// 以前不播放也照样留 130pt（多 74pt 空白），用户对底部大片空白很敏感。
    /// dock 胶囊始终存在，所以 dock 那 56 一直保留。
    private var height: CGFloat {
        switch mode {
        case .none:
            // iOS 26 regular：系统 tabViewBottomAccessory 负责留白，页面不挂 spacer。
            return 0
        case .barOnly:
            // iOS 17–25 regular：迷你条挂在 RootTabView 的 safeAreaInset 上。
            // 【2026-12-09】2.1.0 撤掉的是「自绘 dock 里的悬浮条」，这一档的条还在！
            // 容器会把外层 inset 吃掉（本文件开头注释），页面必须自己补：条高 + 调用点同源的间隙，
            // 否则最后一行会被迷你条盖住。不播放时 0，不制造空白。
            guard hasMiniPlayer else { return 0 }
            return MiniPlayerBar.effectiveHeight(for: dynamicTypeSize, collapsed: collapsed)
                + Layout.miniBarGap
        case .withDock:
            // 2.1.0：悬浮迷你条已撤（播放键移进 dock 中间），dock 档只需要 dock 高度 + 上移量。
            // 【U2】dock 高度随辅助功能字号变化，必须问 BottomDock.effectiveHeight —— 单一真相来源。
            // 【2026-12-08】不再加整段安全区（34pt）：那是用户抱怨的「下面很空旷」。
            // 【Y1】dock 整体上移了 BottomDock.dockRaise（10pt），这里必须同补，否则胶囊压最后一行。
            return BottomDock.effectiveHeight(for: dynamicTypeSize) + BottomDock.dockRaise
        }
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
