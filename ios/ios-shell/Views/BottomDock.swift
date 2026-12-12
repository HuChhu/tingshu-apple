import Foundation
import SwiftUI
import UIKit

// MARK: - 底部栏的三种形态（谁来决定用哪个）

/// 底部栏样式判定。三种形态互斥，任一时刻只会渲染其中一种：
///
///   `.systemAccessory` —— iOS 26+：迷你条交给 `tabViewBottomAccessory`，
///       系统把配件贴在悬浮 TabBar 正上方（TabBar 收缩时自动内联），
///       不需要知道 TabBar 多高 —— 这正是 iOS 26 空隙问题的正解。
///   `.systemSafeAreaInset` —— iOS 17–25：`.safeAreaInset(edge: .bottom)`，
///       系统给的 bottom safe area 本来就 = TabBar + Home 指示条。
///   `.customDock` —— 需要"中间大播放键"时自绘：隐藏系统 TabBar，画 4 个导航键 + 中间圆键。
///
/// 自绘只在 `horizontalSizeClass == .compact`（iPhone 竖屏）时启用：
/// iPad / 横屏会切成 `.sidebarAdaptable` 侧栏，自绘 HStack 会横跨整屏变得难看，
/// 那些尺寸下退回系统 TabView（见 `BottomDock.shouldUseSystemTabs`）。
enum BottomBarStyle {

    /// 用户想要中间播放键（本次交付 → true）
    static let wantsCenterPlayKey = true

    /// 系统是否支持 tabViewBottomAccessory（iOS 26.0+）。
    /// 用 stored property 在类型加载时算一次：`#available` 在静态属性里是合法表达式。
    /// 真正的分支仍然在 RootTabView 的 body 里用 `if #available` 写死，
    /// 因为 SwiftUI 的视图构建需要编译器看得见的 unavailable 分支。
    static let systemSupportsBottomAccessory: Bool = {
        if #available(iOS 26.0, *) { return true }
        return false
    }()

    /// 是否自绘 dock（隐藏系统 TabBar）。
    /// 尺寸判定不在这里：`horizontalSizeClass` 只有 View 环境能读，
    /// 由 RootTabView 的 `useCustomDock` 组合（compact && wantsCenterPlayKey）。
    /// 这里只回答"用户要不要中间键"。
    static var wantsCustomDock: Bool { wantsCenterPlayKey }

    /// 当前设备是不是「真会画自绘栏」——尺寸和系统能力一起判。
    /// 和 RootTabView.useCustomDock 必须同源，否则页面留白与底部栏会各算各的：
    /// 栏用系统方案而页面按自绘条加 80pt，底部就多出一大块空白。
    static func usesCustomBar(regularWidth: Bool) -> Bool {
        wantsCenterPlayKey && !regularWidth
    }
}

// MARK: - 自绘底部 dock

/// 自绘底部栏：首页 / 分类 —— 中间播放键 —— 书架 / 我的
///
/// 为什么不直接用 TabView 的 5 个 Tab：
///   iOS 26 SDK 没有"TabBar 中间插自定义按钮"的公开 API。
///   `TabRole` 在 iOS 18 只有 `.search`（会被拎到右侧独立成圆钮，语义是搜索）；
///   `role: .prominent` 要 iOS 27。所以"中间大播放键"只能自绘。
///
/// 为什么内容仍然是 TabView（见 RootTabView）：
///   保留系统容器，`onAppear` / `.task` / 切页转场 / 内存回收都和原来一致；
///   这里只是把系统 TabBar 用 `.toolbar(.hidden, for: .tabBar)` 藏起来，再画一条视觉替身。
struct BottomDock: View {
    @Binding var selection: Int
    @ObservedObject private var player = Player.shared
    /// 旋转时钟：独立 ObservableObject，避免 TimelineView 每帧改 @State 重建整棵 dock
    @StateObject private var vinyl = CoverRotationClock()

    /// 无内容时点播放键的提示
    @State private var showEmptyHint = false
    /// 【R6/B14】提示条 2 秒自动消失的计时任务：连点时先取消旧任务，避免旧任务提前把新提示关掉。
    @State private var emptyHintTask: Task<Void, Never>?
    /// 【R6/G4】圆盘按压态。@GestureState：手势被系统打断时自动归零，不会留下卡住的放大态。
    @GestureState private var playPressing = false
    /// 【2.7.1】长按圆盘触发快捷暂停/续播的计数：sensoryFeedback 只认这个 trigger，
    /// 一次长按震一次（不再跟 player.state 的每次变化走）。
    @State private var longPressTick = 0
    /// U1：动态字体放大时放开 dock 的固定高度，避免 tab 文字被裁
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 【LG9】减弱动态效果：唱片停转。全仓已有多处同款用法（PlayerView.swift:9），不新造机制。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 【G-04/G-06】「降低透明度」：手写玻璃配方（补片）也要跟着降级，否则全 App 两套表现
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// 【R6/G1-C7】深浅色各一条 gooey blur 半径（5–8pt）。Gooey 的阈值对模糊半径敏感，深色底要更糊一点。
    @Environment(\.colorScheme) private var colorScheme
    /// 【R6/G1-C3】iOS 26 GlassEffectContainer 的透镜身份命名空间。
    @Namespace private var dockNS
    // 【FB】本视图不再自己算底部留白：留白由每个 Tab 根上的 MiniBarSpacer 负责
    // （TabView 会吃掉挂在自己身上的 safeAreaInset）。收起状态的高度切换也在那里处理。
    /// 封面只加载一次，Timeline 每帧复用它 —— 避免逐帧重建 AsyncImage 造成闪变
    @State private var coverImage: Image?

    /// 左二 + 右二；中间播放键单画
    private static let leftTabs: [(id: Int, title: String, icon: String)] = [
        (0, "首页", "house.fill"),
        (1, "分类", "square.grid.2x2.fill"),
    ]
    private static let rightTabs: [(id: Int, title: String, icon: String)] = [
        (2, "书架", "books.vertical.fill"),
        (3, "我的", "person.fill"),
    ]

    var body: some View {
        // 【v1.4.9-B 收口：dock 绝对不动，迷你条 overlay 在其上方】
        //
        // 前两版都错在同一件事上：把「迷你条占多少高度」塞进了底部 safeAreaInset，
        // 于是 dock 自身位置随迷你条显隐移动（一版会跳、一版永久留白），
        // 而 dock 是导航锚点，它动一下整个 App 都在抖。
        //
        // 现在拆成两层：
        //   · 布局层（参与 safeAreaInset 高度）：只有 dockCapsule 本身。
        //     迷你条**完全不占布局**，所以 dock 的垂直位置恒定，页面内容也不因迷你条显隐而跳动。
        //   · 装饰层（overlay，不参与布局）：迷你条画在 dock 上方
        //     —— .overlay(alignment: .bottom) { 偏移 miniBarOffsetUp }，向上溢出绘制区。
        //     溢出部分不占位、不吃 safeArea，只是"画"上去。
        //
        // 代价（明确写出来）：迷你条偶尔会盖住列表最后一两行。
        // 这比「dock 位置漂移」和「永久留白」都轻 —— 而且用户可以上滑看全，
        // 内容在迷你条下方的可点性不受影响（dock 区域才是不可穿透的）。
        // 【v1.5.1 修「导航栏下边一直有空隙」】
        // 旧版给这块加 .padding(.bottom, 8)，于是 safeAreaInset 的高度里
        // 永远含着 8pt 死白 —— 胶囊底下跟屏幕底边之间就有一道缝，怎么调都不严丝合缝。
        // 而且那 8pt 是写死的，在带 Home 指示条的机型上还叠加了系统安全区，缝隙更明显。
        // 现在：胶囊**贴到 safeAreaInset 的边界**，底部留白交给系统安全区统一处理 ——
        // 有 Home 条就自动让出来，没有 Home 条（老机型 / 已被 safeAreaInset 吃掉）就紧贴屏幕底。
        //
        // 【2026-12-05 用户反馈：悬浮窗盖住下面内容、点不到】
        // 以前迷你条是纯 overlay，不占布局 —— 代价是列表最后几行会被它盖住，
        // 而且条本身 .contentShape(Rectangle()) + onTapGesture 会把那一块的点击全吃掉，
        // 用户根本点不到下面的行（真机视频为证）。
        // 现在在胶囊**上方**预留一段透明占位：胶囊仍然贴底（dock 位置不变、不抖），
        // 但页面内容会停在迷你条上方，既不被盖住也不会被挡点击。
        VStack(spacing: 0) {
            // 【FB 2026-12-07】预留块已交出去：TabView 会吃掉挂在自己身上的 safeAreaInset，
            // 留白必须挂在**每个 Tab 的内容根**上（MiniBarSpacer）。这里只保留胶囊与迷你条 overlay。
            dockCapsule()
            // 【R6/B14】空内容提示：画在胶囊上方，不参与布局、不吃触摸。
            .overlay(alignment: .top) {
                if showEmptyHint {
                    emptyHintBanner.offset(y: -DS.Space.xxxl)
                }
            }
            .padding(.horizontal, Layout.dockSideMargin)
            // 【2026-12-08 用户拍板：撤掉 P1 的上移】
            // 上一版为了避开 Home indicator 把胶囊整体上移了一个安全区高度（34pt），
            // 结果胶囊底下露出一条 34pt 的白缝 —— 用户明确反馈「下面很空旷、很难看」，
            // 并给出取舍：「就算有时候会误触，也总比下面空旷好看」。
            // 现在胶囊贴到 safeAreaInset 的边界（系统会自己给 home indicator 留位），
            // 视觉上紧贴屏幕底，没有缝。代价：点最底边那条横线附近时系统手势优先。
            // 注意：MiniBarSpacer 里也同步不再加 bottomInset，否则内容会多留白。
            // 【2026-12-09 用户要求】撤掉悬浮迷你条 —— 原话「太碍眼了」。
            // 播放/暂停/进播放页全部收进 dock 中间的圆形播放键（centerPlayButton）。
            // 连带效果：MiniBarSpacer 的 barPart 归零，页面内容能一直铺到胶囊上方，
            // 底部那段「空旷」也一起消失（用户之前抱怨过「下面很空旷」）。
            // 【Y1】比贴底稍微高一点点（用户：「比小白条稍微高一点就可以」）：
            // 10pt 视觉上移 —— 不再留 34pt 大白缝，也不至于和 Home indicator 完全重叠。
            // 用 offset（不参与布局），留白由 MiniBarSpacer 同步补同样的 10pt。
            .offset(y: -Self.dockRaise)
            // 【v1.5.6 第三次修缝隙 —— 前两次都没修在点上，这次说清楚】
            //
            // 事实：这块是 `safeAreaInset(edge: .bottom, spacing: 0)` 的内容。
            // 系统给 safeAreaInset 内容的布局高度 = 内容自身高度，**然后**再在屏幕底部
            // 额外保留 home indicator 的那一段（34pt 左右）。也就是说：
            //   屏幕底 ↑34pt  [系统保留区，透明]  ← 用户看到的就是"缝"
            //   再往上        [dockCapsule]
            // v1.5.1 删了 .padding(.bottom, 8)，缝还在；
            // v1.5.3 加 .ignoresSafeArea(edges: .bottom)，被 safeAreaInset 的容器裁掉，也没生效。
            //
            // 正确做法：把 home indicator 那一段**自己画掉**。
            //   · 外层用 safeAreaInset 给的常规布局（胶囊位置不动）
            //   · 里面套一层 background，背景材质向下延伸到物理屏幕底边
            // 这样胶囊下方那段不再是"透出页面底色"，而是与胶囊同材质的一片，视觉上严丝合缝。
            // 胶囊自身下沉吃掉 home indicator 那一段：负 bottom padding 把布局高度
            // 往外扩，胶囊跟着下移到屏幕物理底边；同时在胶囊内部留 12pt，避免圆角贴边难看。
            .padding(.bottom, -Self.homeIndicatorSlot)
            .background(alignment: .bottom) {
                // 【2.7.1】实验玻璃真走 iOS 26 原生玻璃时不画这块补片：
                // 胶囊是系统悬浮玻璃，底下再拖一条矩形毛玻璃只会变成裙边。
                // 其余情况（实验玻璃关 / iOS 17–25 回退 dsGlass）保持现状。
                if !nativeGlassActive {
                    // 光靠下沉还不够：safeAreaInset 容器会把内容裁回安全区。
                    // 所以再铺一层同材质，向下盖住那段被裁掉的区域。
                    // 高度给足，多出来的部分被屏幕自然裁掉，不写死 34（不同机型不一样）。
                    // 【LG6 结构补丁】这层是「把 home indicator 那一段画掉」的矩形补片，不是圆角玻璃控件：
                    // 只取 DS.Glass 的材质档（blur(.container)），**不套 dsGlass**、不加高光/描边/阴影。
                    // 【G-06】「降低透明度」下胶囊会换成不透明语义底，这层补片原来仍是材质 blur，
                    // home indicator 那一段会和胶囊出现分界。跟着降级成同一个语义底。
                    // 注意：Color 与 Material 都是 ShapeStyle 但类型不同，不能塞进同一个 `?:`，
                    // 所以用 if/else 分支（CI 报过 mismatching types 'Color' and 'Material'）。
                    Group {
                        if reduceTransparency {
                            Rectangle().fill(DS.Palette.surface)
                        } else {
                            Rectangle().fill(DS.Glass.blur(.container))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
                    .allowsHitTesting(false)
                    .padding(.bottom, -120)
                }
            }
        }
        // 封面下载挂在**稳定的最外层**，不在 vinylDisc 内部：
        // vinylDisc 的形态随状态（空/加载/播放/暂停/失败）变化，视图身份一变 task 就被取消重跑，
        // 表现为盘面每换一次状态就重新下一遍图 —— 这也是「盘面闪变」的一条来源。
        .task(id: player.currentCoverUrl) { await loadCover() }
        .accessibilityElement(children: .contain)
        .onAppear {
            bottomSafeInset = Self.windowBottomInset
            // 【R6/C1】自绘 dock 没有迷你条的标题槽：清掉可能残留的 .title 幽灵锚点
            // （横屏/系统栏档挂过 MiniPlayerBar 后再转回竖屏，静态字典不会自己清）。
            PlayerFlipAnchor.update(.title, .zero)
            CrashLog.write("UI", "dock appear inset=\(bottomSafeInset)")
        }
        .onDisappear {
            emptyHintTask?.cancel()
            showEmptyHint = false   // 任务被取消时不会再执行收尾，消失时必须自己复位
        }
        // 旋转/分屏后安全区会变，重新读一次（只在布局变化时触发，不影响滚动帧率）
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            bottomSafeInset = Self.windowBottomInset
        }
    }


    /// 中间键轻微凸出条面的高度（58 直径 + 12 热区 = 70，条面 56，露 8）。
    private static let playKeyOverhang: CGFloat = 8
    // 迷你条不再参与布局（v1.4.9-B 改成 overlay），旧槽位常量已删除。
    // 迷你条尺寸唯一来源 = MiniPlayerBar.barHeight。
    /// 迷你条底边到胶囊顶边的可见空隙（不含播放键凸出的那 8pt）。
    /// 与 Layout.miniBarGap 必须同值（MiniBarSpacer 的预留用的是后者）。
    /// 以前这里独立写死 6，改一处忘另一处就会出现「条和预留差 6pt」的静默错位。
    private static let gapBetweenMiniBarAndDock: CGFloat = Layout.miniBarGap
    /// home indicator 预留段（iOS 全系都是 34pt；下沉这么多让胶囊贴到物理底边）
    private static let homeIndicatorSlot: CGFloat = 34

    /// 【U2】dock 在当前字号下的**实际高度** —— 全 App 唯一真相来源。
    /// MiniBarSpacer 必须调它，不许自己再算一套（否则以后必然漂移、又出现遮挡）。
    ///
    /// 规则：常规字号锁一行一高 56；辅助功能字号不锁高度（文字自己撑开），
    /// 预留按经验倍数放大 —— **宁可多留**：多留只是空白，少留就是遮挡。
    static func effectiveHeight(for size: DynamicTypeSize) -> CGFloat {
        (Layout.dockHeight * scale(for: size)).rounded(.up)
    }

    /// 字号 → 高度倍数。xxLarge 起才放大（xLarge 及以下文字还是单行高度）。
    static func scale(for size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall, .small, .medium, .large, .xLarge: return 1.0
        case .xxLarge: return 1.15
        case .xxxLarge: return 1.25
        case .accessibility1: return 1.45
        case .accessibility2: return 1.7
        case .accessibility3: return 2.0
        case .accessibility4: return 2.3
        case .accessibility5: return 2.6
        @unknown default: return 1.0
        }
    }

    /// 当前窗口底部安全区。dock 在 overlay 里，自己的 safeAreaInsets 拿不到系统值，
    /// 只能从 key window 读（onAppear / 旋转时读一次，不进帧循环）。
    static var windowBottomInset: CGFloat {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }?
            .safeAreaInsets.bottom ?? 0
    }

    // 【P1 2026-12-07】实验性真液态玻璃开关在下面的 DockGlassStyle 里读（同一个 key）
    /// 【2.7.1】安全区补片也要读同一个 key：原生悬浮玻璃胶囊底下不该拖一块矩形毛玻璃裙边。
    @AppStorage("ting.glass.experimental.v1") private var glassExperimental = false

    /// 【2.7.1】实验玻璃是否**真的**走 iOS 26 原生玻璃 —— 与 LiquidGlassDispatch.useNative 同一组条件。
    /// 只有这种情况下胶囊是系统悬浮玻璃，底下不该再画矩形毛玻璃补片。
    /// iOS 17–25 即使这个 key 是 true（备份恢复带过来的）也只回退 dsGlass，补片必须照旧，
    /// 否则 home indicator 那一段会透出页面底色、和胶囊裂开。
    private var nativeGlassActive: Bool {
        glassExperimental && LiquidGlassNative.isSupported && !reduceTransparency
    }

    /// 系统底部安全区（Home indicator ≈ 34pt）。
    /// 【P1】dock 胶囊原来贴着物理底边，四个 Tab 按钮和 Home indicator 的横条**垂直重叠** ——
    /// 点「分类/书架」时系统手势优先，Tab 收不到点击（用户图 4 的黑圈）。
    /// 现在胶囊整体视觉上移一个安全区高度（offset 不参与布局，不会把页面顶出多余留白），
    /// 内容那侧的留白由 MiniBarSpacer 补（它也加了同样的 safe bottom）。
    @State private var bottomSafeInset: CGFloat = 0
    /// 【LG7】实测底盘尺寸：玻璃圆角 / 透镜槽宽都从这一份读数来，不再用名义常量。
    @State private var dockSize: CGSize = .zero
    /// 【LG7】icon+文字 VStack 的实测高度：透镜高度 = 它 + 上下内边距。
    @State private var tabLabelHeight: CGFloat = 0
    /// 【LG7】拖动中透镜相对当前选中格的位移（@GestureState：手势被系统打断会自动归零，
    /// 不会像 @State 那样留下脏值把指示器卡在半路）。
    @GestureState private var dragOffset: CGFloat = 0
    /// 【P1#9 2026-12-11】松手速度继承：把 DragGesture 的松手速度归一化成
    /// `DS.Motion.velSpring` 需要的「动画距离/秒」初速。
    /// 写入点只有一个 —— tabDragGesture.onEnded 在改 selection **之前**写；
    /// 消费点只有一个 —— .onChange(of: selection) 读取后立刻清零。
    /// 点按 tabButton / TabRouter 程序切页都不会写它，保持 0 = 走原来的 capsuleLead。
    @State private var releaseVelocity: Double = 0
    /// 后缘延迟块（27ms）的代数：每切一次 +1，醒来时对不上就丢弃（防极快连点写回旧目标）
    @State private var trailToken = 0

    // MARK: - 【LG14 · dinggao motion-gooey-tabbar】液态桥的两个位移量

    /// 前缘位置（槽坐标系，不含拖动偏移）。切 Tab 时立刻出发。
    @State private var leadX: CGFloat = 0
    /// 后缘位置。比前缘**滞后 9% 相位**（27ms），途中两者拉开 = 一枚被拽长的液态胶囊。
    @State private var trailX: CGFloat = 0

    // MARK: - 【LG8 · 规范 1.7】弹性共享胶囊的形变量

    /// 水平伸展系数（喂给 scaleEffect.x）。**纯 transform，不动 frame** —— 改 frame 会重排整条 dock。
    /// 取值 1.09：规范 1.7 说的是「水平伸展」，没给数字；Lead 给的区间是 1.06–1.10。
    /// 取偏上是因为 dock 胶囊本身只有几十 pt 宽，1.06 在 60Hz 下只有 2~3 帧能看出来，1.09 才看得出「拉长」。
    @State private var capsuleStretch: CGFloat = 1.0
    /// 垂直压缩系数（喂给 scaleEffect.y）。规范 1.7 原文「最长处高度压缩约 15%」→ 1 - 0.15 = 0.85。
    @State private var capsuleSquash: CGFloat = 1.0

    /// 【Y1】dock 比贴底高出的距离。用户要「比小白条稍微高一点」，取 10pt（不是原来 34pt 的安全区）：
    /// 既消除「下面很空旷」的观感，又不至于让整条悬在半空。
    /// MiniBarSpacer 会同步加这个值，保证内容不被抬高后的胶囊盖住。
    static let dockRaise: CGFloat = 10

    // MARK: - 水平拖动切 Tab（LG7 重写）

    /// 【LG7】水平拖动切 Tab —— 重写原因（原来那三条都是乱跳的来源）：
    ///
    ///  1. **拖动中改 selection**：每跨过 32pt（64/2）就写一次 selection，
    ///     手指在阈值附近抖动 → selection 在 0↔1 之间反复横跳，配上 .animation 就是肉眼可见的乱跳。
    ///     现在拖动期间**只动透镜、绝不改 selection**，selection 只在松手那一帧写一次。
    ///  2. **simultaneousGesture**：它和 Button 自己的手势并行。松手时若手指还落在某个 tab 上，
    ///     Button 的 action 也会把 selection 写成那个 tab —— 和拖动的结果互相覆盖，
    ///     表现就是「拖过去了又被拽回来」。现在改 highPriorityGesture：位移超阈值后
    ///     Button 的按压被取消，只有一个手势在写 selection。
    ///  3. **写死 64pt 换一格**：iPhone SE 上单格只有 ~78pt，64 的阈值意味着拖半格就跳；
    ///     现在用**实测槽宽** dockSlotWidth（= dockSize.width / tabCount）判定「跨了几格」，
    ///     任何屏宽都按实际格子吸附。
    ///
    /// - minimumDistance 10：小于 10pt 当点击，不抢 Button
    /// - 拖动中：透镜跟手（clampedDragOffset 夹住两端，第一格不能再往左、最后一格不能再往右）
    /// - 松手：round(translation / slot) 吸附到最近一格，再 withAnimation 弹到位
    private var tabDragGesture: some Gesture {
        DragGesture(minimumDistance: Self.tabDragMinDistance, coordinateSpace: .local)
            .updating($dragOffset) { value, state, _ in
                // 【2026-12-09 轴向锁定】补上方向判定 —— 以前这里只看 width，
                // 竖着滑 10pt 也会进入「拖动」状态（视觉没位移，但 Button 的按压被取消，
                // 表现为「点了没反应」）。判据与队列行统一：横向要比纵向多 4pt。
                guard abs(value.translation.width) > abs(value.translation.height) + 4 else {
                    state = 0
                    return
                }
                state = clampedDragOffset(value.translation.width)
            }
            .onEnded { value in
                let slot = dockSlotWidth
                // 槽宽还没量出来（首帧）就不做吸附，避免除零后跳到第 0 格
                guard slot > 0 else { return }
                // 【LG13 单位统一】旧写法 `steps = round(dx / slot)` 之后直接 `selection + steps`：
                // 前者是**槽位移**、后者是**tab 索引**，5 格布局里两者差着一整个「播放键槽」。
                // 实测：从「分类」(槽 1) 向右拖 1 格 → steps=1 → selection 变 2（书架，槽 3）——
                // 手指只走一格，选中却跳了两格。
                // 现在先在槽位空间里算目标槽，再映射回 tab 索引。
                let curSlot = CGFloat(slotIndex(for: selection))
                // 【P1#9 2026-12-11】松手判据从「只看位移」改成「位移 + 速度」三档，
                // 仍然只在**槽位空间**算：这里只产出槽号（0…4，含播放键槽 2），
                // tab 映射照旧交给 tabIndex(forSlot:movingRight:)，「槽 2 是播放键」的规则没被绕过。
                let snappedSlot = Self.releaseSlot(
                    curSlot: curSlot,
                    slot: slot,
                    translation: value.translation.width,
                    predicted: value.predictedEndTranslation.width,
                    velocity: value.velocity.width
                )
                // 方向取「落点相对当前槽」的方向，不再用 translation 的正负：
                // 快甩时手指位移可能已经反向，落点却由速度方向决定。
                // 这个方向只有落在播放键槽（2）时才会被 tabIndex 用到 —— 向右进书架、向左回分类。
                let target = tabIndex(forSlot: snappedSlot,
                                      movingRight: CGFloat(snappedSlot) >= curSlot)
                // 【P1#9】速度交给 .onChange(of: selection) 里的前缘曲线：
                // 慢放写 0（沿用 capsuleLead），快甩/猛甩写归一化初速（velSpring）。
                // 必须在改 selection **之前**写 —— onChange 里读到的才是这一甩的值。
                let releaseSpeed = target != selection
                    ? Self.normalizedReleaseVelocity(value.velocity.width)
                    : 0
                releaseVelocity = releaseSpeed
                // 【LG8】松手吸附走前缘曲线；【P1#9】有速度时换成继承手速的 velSpring。
                // 真正看得见的位移（leadX）在 .onChange(of: selection) 里按同一条曲线提交。
                let settle: Animation = releaseSpeed > 0
                    ? DS.Motion.velSpring(initialVelocity: releaseSpeed)
                    : DS.Motion.capsuleLead
                withAnimation(DS.Motion.adaptive(settle)) {
                    if target != selection { selection = target }
                }
            }
    }

    /// 一个 tab 占的实测宽度（= 底盘宽 / tab 数）。0 表示还没量到。
    private var dockSlotWidth: CGFloat {
        dockSize.width > 0 ? dockSize.width / CGFloat(Self.tabCount) : 0
    }

    /// tab 索引（0…3）→ 槽位索引（0,1,3,4）。槽 2 是中间播放键，不是 tab。
    private func slotIndex(for selection: Int) -> Int {
        selection < Self.playSlot ? selection : selection + 1
    }

    /// 【LG13】槽位吸附 → tab 索引。
    /// 单独抽出来是因为 5 格布局里「槽」和「tab」是两个不同的数：槽位移不能直接加在 tab 索引上。
    /// 落在播放键那格（槽 2）时**按拖动方向**取相邻 tab，而不是原地不动 ——
    /// 原地不动会让用户觉得「拖了没反应」。
    private func tabIndex(forSlot slotIdx: Int, movingRight: Bool) -> Int {
        if slotIdx == Self.playSlot {
            // 向右 → 书架(tab 2, 槽 3)；向左 → 分类(tab 1, 槽 1)
            return movingRight ? Self.playSlot : Self.playSlot - 1
        }
        return slotIdx < Self.playSlot ? slotIdx : slotIdx - 1
    }

    /// 把拖动位移夹在「槽 0 … 槽 4」之间，避免透镜滑出底盘。
    private func clampedDragOffset(_ dx: CGFloat) -> CGFloat {
        let slot = dockSlotWidth
        guard slot > 0 else { return 0 }
        // 【LG13】同样改到槽位空间。旧写法 `-selection * slot` / `(tabCount-1-selection) * slot`
        // 用的 selection 是 tab 索引（0…3），和槽位差一格 —— 右侧会多放出一整格。
        let curSlot = CGFloat(slotIndex(for: selection))
        let minDx = -curSlot * slot
        let maxDx = CGFloat(Self.tabCount - 1) * slot - curSlot * slot
        return min(max(dx, minDx), maxDx)
    }

    // MARK: - 【P1#9 · 2026-12-11】松手速度判据（HANDOFF 第 7 章 P1#9 / 第 22 章阶段 C3）

    /// 松手落点（**槽位空间**：0…4，槽 2 是播放键、不是 tab）。
    ///
    /// 三档判据（速度取绝对值，单位 pt/s）—— 阈值来自任务判决，不是手感调参：
    ///   · < 300      慢放：沿用旧行为，按位移四舍五入到最近槽（可以反悔回原位）；
    ///   · 300…1200   快甩：按**速度方向**至少走 1 格、最多 2 格；
    ///                1 还是 2 由 predictedEndTranslation 的投影位移四舍五入决定，再夹进 [1, 2]；
    ///   · ≥ 1200     猛甩：按 predictedEndTranslation 的投影落点，跨距钳在 3 格以内。
    ///
    /// 纯函数（只吃入参 + 静态常量），不读 selection / dockSize，便于按数值逐条核对。
    private static func releaseSlot(
        curSlot: CGFloat,
        slot: CGFloat,
        translation: CGFloat,
        predicted: CGFloat,
        velocity: CGFloat
    ) -> Int {
        guard slot > 0, curSlot.isFinite, translation.isFinite, predicted.isFinite else {
            return Int(curSlot.rounded())
        }
        let speed = abs(velocity)
        // 速度符号优先；velocity 为 0（模拟器 / 某些外接输入）时退回位移方向
        let direction: CGFloat = velocity > 0 ? 1 : (velocity < 0 ? -1 : (translation >= 0 ? 1 : -1))
        // 【P2-11 2026-12-11】位移口径的落点（档①的算法）。下面两处用它消除两个反直觉：
        //   ① 300pt/s 悬崖：3.4 格的长拖在 299pt/s 走 3 格、到 300pt/s 反而被钳成 2 格；
        //   ② 反向甩：拖过去 1 格多、松手瞬间手指抖出反向速度，按速度方向会「逆着位移跳回去」。
        let dispSteps = (translation / slot).rounded()
        let reversed = dispSteps != 0 && (velocity > 0) != (translation > 0)
        let rawSlot: CGFloat
        if speed < Self.flickSlowVelocity {
            rawSlot = curSlot + translation / slot
        } else if speed < Self.flickFastVelocity {
            if reversed, abs(translation) >= slot * 0.5 {
                // 已经拖过半格又抖出反向速度：用户的手势意图是「拖到那边」，按位移算
                rawSlot = curSlot + dispSteps
            } else {
                // 同向：投影与位移取大者，至少 1 格、最多 3 格（与档③同上限，不再在 300 处掉档）
                let projectedSteps = abs(predicted / slot).rounded()
                let steps = min(CGFloat(Self.throwMaxSteps),
                                max(1, max(projectedSteps, abs(dispSteps))))
                rawSlot = curSlot + direction * steps
            }
        } else {
            let projectedSlot = curSlot + predicted / slot
            let slip = min(CGFloat(Self.throwMaxSteps),
                           max(-CGFloat(Self.throwMaxSteps), (projectedSlot - curSlot).rounded()))
            rawSlot = curSlot + slip
        }
        // 先夹进一个安全区间再转 Int：手势数值异常大时 Int(rounded()) 会直接 trap
        let bounded = min(CGFloat(Self.tabCount), max(-1, rawSlot))
        return min(Self.tabCount - 1, max(0, Int(bounded.rounded())))
    }

    /// 松手速度 → `DS.Motion.velSpring` 的初速倍数（0 = 不走弹簧，仍用 capsuleLead）。
    /// 归一化基准：1200 pt/s ↔ 令牌上限 3.0，于是 300 / 600 / 900 / 1200 → 0.75 / 1.5 / 2.25 / 3.0。
    /// 不按「本次剩余位移」归一化 —— 剩余位移经常只有几 pt，会把每一甩都顶到 3.0，
    /// 300 与 1100 的手感就变得一模一样；按固定基准才能让「甩得越快、咬得越深」单调成立。
    private static func normalizedReleaseVelocity(_ pointsPerSecond: CGFloat) -> Double {
        let speed = abs(pointsPerSecond)
        guard speed.isFinite, speed >= Self.flickSlowVelocity else { return 0 }
        return min(3.0, Double(speed / Self.velSpringReference) * 3.0)
    }

    /// 拖动一格的最小位移（低于它一律当点击）。不再有「一格 = 64pt」这种写死的换算。
    private static let tabDragMinDistance: CGFloat = 10

    /// 【P1#9】慢放 / 快甩分界：低于它不再看速度，按位移 round（= 2.4.x 的旧行为）。
    private static let flickSlowVelocity: CGFloat = 300
    /// 【P1#9】快甩 / 猛甩分界：达到它就允许用 predictedEndTranslation 直接落点。
    private static let flickFastVelocity: CGFloat = 1200
    /// 【P1#9】快甩最多跨几格。
    private static let flickMaxSteps: Int = 2
    /// 【P1#9】猛甩跨距上限（钳 3）。
    private static let throwMaxSteps: Int = 3
    /// 【P1#9】`DS.Motion.velSpring` 初速归一化基准。必须与 flickFastVelocity 同值：
    /// 速度到 1200 时初速正好顶到令牌的 3.0 上限，再快也还是 3.0（令牌自己也会钳一次）。
    private static let velSpringReference: CGFloat = 1200

    // MARK: - 【LG8】弹性胶囊的峰值形变

    /// 水平伸展峰值 1.09（Lead 给的区间 1.06–1.10，取偏上：胶囊只有几十 pt 宽，
    /// 6% 在 60Hz 下只剩 2~3 帧可见，9% 才看得出「拉长」）。
    private static let capsuleStretchPeak: CGFloat = 1.09
    /// 垂直压缩峰值 0.85 = 规范 1.7 原文「最长处高度压缩约 15%」的 1 - 0.15。
    /// 取 0.85 不取 0.86：规范给的是 15%，且 x 拉伸 / y 压缩的比值更接近真实拉伸形变。
    private static let capsuleSquashPeak: CGFloat = 0.85
    /// Tab 数量（边界 clamp 用）。**含中间播放键占的那一格** —— 见 centerPlayButton。
    private static let tabCount: Int = 5

    /// 中间播放键在 5 格里的索引（左二 0/1、播放 2、右二 3/4）。
    private static let playSlot: Int = 2

    /// 中间播放键的直径。比导航图标高，形成「凸起」的视觉锚点，
    /// 但不超出胶囊高度 —— 超出就要给胶囊让位，会破坏「胶囊贴底」这条已有约束。
    private var playButtonSize: CGFloat {
        // 【2026-12-09 用户要求】「把下面导航栏的播放器适当调大一点」。
        // 胶囊高 56，原来减 2×gapBar(6) = 44 —— 和 4 个 tab 的图标同高，看不出是主角。
        // 现在减 2×DS.Space.xs(4) = 48，并且**允许略微超出胶囊上下沿**（凸起感），
        // 上限取胶囊高 + 8：再大就会压到 dock 上方的列表内容。
        let cap = Self.effectiveHeight(for: dynamicTypeSize)
        let fromHeight = min(cap + DS.Space.s, max(DS.hitTarget, cap - DS.Space.xs * 2))
        // 【LG13】光看高度不够：AX5 下 cap = 146，圆会横向盖住左右两个 tab 的图标
        // （tab 是 ~82pt 宽、图标居中）。所以直径还要夹进「一格宽 - 2pt」，下限仍是 44。
        guard dockSize.width > 0 else { return fromHeight }
        let slot = dockSize.width / CGFloat(Self.tabCount)
        return min(fromHeight, max(DS.hitTarget, slot - DS.Space.xxs * 2))
    }

    /// 唯一一层玻璃：胶囊本体。中间键画在它上面，凸出部分露在胶囊上沿之外。
    private func dockCapsule() -> some View {
        let h = Self.effectiveHeight(for: dynamicTypeSize)   // 【U2】大字号下胶囊跟着变高
        // 【LG8 · 铁律 3 同心圆角】三层（底盘 / 选中胶囊 / 玻璃）现在是同一个推导：
        //   内圆角（选中胶囊）  lensRadius  = lensHeight / 2        —— 胶囊形
        //   内边距              lensInset   = (dockH - lensHeight) / 2
        //   外圆角（底盘=玻璃） glassRadius = DS.Radius.concentric(inner: lensRadius, padding: lensInset)
        // concentric 的定义就是 inner + padding，所以它恒等于 dockH / 2 —— 但它是**推导**出来的，
        // 不是另写一个 dockH/2。以后谁来改胶囊高度，底盘半径自动跟着变，不可能再不同心。
        // （旧写法底盘用 dockSize.height/2、胶囊用 DS.Radius.full，两个半径各算各的。）
        let dockH = dockSize.height > 0 ? dockSize.height : h
        let measuredLabel = tabLabelHeight > 0 ? tabLabelHeight + DS.Space.xxs * 2 : 0
        let fallbackLabel = max(0, dockH - DS.Space.s * 2)
        let lensHeight = min(max(measuredLabel, fallbackLabel), dockH)
        let lensRadius = lensHeight / 2
        let lensInset = max(0, (dockH - lensHeight) / 2)
        let glassRadius = DS.Radius.concentric(inner: lensRadius, padding: lensInset)
        return ZStack(alignment: .top) {
            dockGlassLayer(capsuleHeight: h, dockH: dockH, lensHeight: lensHeight, glassRadius: glassRadius)

            HStack(spacing: 0) {
                ForEach(Self.leftTabs, id: \.id) { tabButton($0) }
                // 【2026-12-09 用户要求】底部导航中间放圆形播放器（喜马拉雅那种），
                // 同时**撤掉悬浮迷你条**（用户原话：「太碍眼了」）。
                // 这个位置 2026-11-26 曾经有播放键，当时因为「和悬浮条重复」被删；
                // 现在悬浮条撤了，它重新成为唯一的播放入口。
                // 【LG13 布局一致性】必须给 maxWidth: .infinity，让它和 4 个 tab 一样是**弹性等分**的一格。
                // 原写法 centerPlayButton 自带 .frame(width: playButtonSize)（固定 44），HStack 会先把
                // 44 分给它、再把剩下的均分给 4 个 tab —— 于是真实格子是「4 个 82pt + 1 个 44pt」，
                // 而 lensTargetX 一直按「width/5 等分」算。实测偏差：中间两格各偏 ~11pt，
                // 表现就是「胶囊不在图标正下方」。改成 5 个等分后两边同一个几何。
                centerPlayButton
                    .frame(maxWidth: .infinity)
                ForEach(Self.rightTabs, id: \.id) { tabButton($0) }
            }
            .frame(minHeight: h)
            // 【LG7】highPriorityGesture 而不是 simultaneousGesture：
            // 位移超过 10pt 后 Button 的按压会被取消，松手时不再额外写一次 selection
            // （那是「乱跳」的第二条来源：拖动结果被 Button action 覆盖）。
            // 阈值内仍是普通点击，Button 照常响应。
            .highPriorityGesture(tabDragGesture)

        }
        .frame(minHeight: h)
        // 【LG14】首帧同步：dockSize 量出来后把两缘对齐到当前选中格（否则冷启动会从 x=0 掉过来）。
        .onChange(of: dockSize) { _, size in
            let slot = size.width / CGFloat(Self.tabCount)
            guard slot > 0, leadX == 0, trailX == 0 else { return }
            let x = lensTargetX(slot: slot)
            leadX = x
            trailX = x
        }
        // 【LG8 · 规范 1.7 / 铁律 1】后缘弹簧的落点。
        // 为什么必须分成两个事务：SwiftUI 一个事务只能挂一条动画曲线，想在「同一次切 Tab」里
        // 同时要 capsuleLead（位移）和后缘曲线（回弹）就只能分两拍提交 ——
        //   第 1 拍（本 onChange）：无动画直接切到峰值形变（1.09 / 0.85）；
        //   第 2 拍（下一 runloop）：用后缘曲线把形变收回 1.0。
        // 形变比位移慢一截 = 后缘跟进；两次都是弹簧，中途再切 Tab 会从当前值继续，天然可打断。
        .onChange(of: selection) { oldValue, newValue in
            guard oldValue != newValue else { return }
            // 【LG14】液态桥的两拍提交：
            //   第 1 拍：前缘立刻落目标（capsuleLead，0.30 / 0.72，过冲 2.84%）；
            //   第 2 拍：后缘滞后 27ms 后落目标 —— 27ms 恰好是 capsuleLead response 的 9%。
            // 两拍之间 lead 已走过一段、trail 还没动 → 差值就是那根「桥」。
            // 为什么用 asyncAfter 而不是同一个 withAnimation：SwiftUI 一个事务只认一条曲线，
            // 想让两个量错相位只能分成两次提交。
            let targetX = lensTargetX(slot: dockSlotWidth)
            // 【P1#9 2026-12-11】前缘曲线两种来源：
            //   · releaseVelocity > 0 → 这一甩的手速（velSpring，继承初速度，过冲随速度线性增长）；
            //   · 0 → 点按 / 程序切 Tab / 慢放（capsuleLead，原来的手感）。
            // adaptive 把两条都降级成 DS.Motion.reduced（150ms 淡变）——
            // 减弱动态效果下不会多出一次弹跳，也不会拆相位。
            let leadCurve: Animation = releaseVelocity > 0
                ? DS.Motion.velSpring(initialVelocity: releaseVelocity)
                : DS.Motion.capsuleLead
            // 只消费一次：下一次 selection 变化必须回到 capsuleLead，不能复用上一甩的速度。
            releaseVelocity = 0
            withAnimation(DS.Motion.adaptive(leadCurve)) { leadX = targetX }
            // 【P2-11 2026-12-11】延迟块加代数 token：极快连点两个 tab 时（<27ms），
            // 旧闭包会在新闭包之后醒来、把后缘写回**上一次**的目标，表现是「胶囊尾巴停在旧页」。
            trailToken &+= 1
            let myToken = trailToken
            if UIAccessibility.isReduceMotionEnabled {
                // 【铁律 1】减弱动态：**不拆分相位**，两缘同一拍落位（否则会看到一条被拉长的条）。
                withAnimation(DS.Motion.adaptive(DS.Motion.capsuleLead)) { trailX = targetX }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.trailPhaseLag) {
                    guard trailToken == myToken else { return }
                    withAnimation(DS.Motion.adaptive(DS.Motion.capsuleLead)) { trailX = targetX }
                }
            }
            // 【铁律 1】减弱动态效果：形变本身就是「动」，直接跳过；
            // 位移那条走 DS.Motion.adaptive → 自动降级成 DS.Motion.reduced（150ms 淡入淡出），不硬切。
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            withAnimation(nil) {
                capsuleStretch = Self.capsuleStretchPeak
                capsuleSquash = Self.capsuleSquashPeak
            }
            DispatchQueue.main.async {
                withAnimation(DS.Motion.adaptive(DS.Motion.smooth)) {
                    capsuleStretch = 1.0
                    capsuleSquash = 1.0
                }
            }
        }
        // 【LG7】实测底盘尺寸：玻璃圆角、透镜槽宽、吸附步长三处都读这一份，保证同一套来源。
        // 用 background + GeometryReader + onChange 读实测尺寸（仓库里 onChange 到处都是，
        // onPreferenceChange 反而一处没有 —— 不在这里引入没被验证过的构造）。
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { dockSize = g.size }
                    .onChange(of: g.size) { _, newSize in
                        if abs(newSize.height - dockSize.height) > 0.5
                            || abs(newSize.width - dockSize.width) > 0.5 {
                            dockSize = newSize
                        }
                    }
            }
        }
    }

    // MARK: - 【R6/G1-C3/C7】dock 玻璃容器与 metaball 液桥

    /// 玻璃层总入口：
    /// · iOS 26 + 实验玻璃开 + 未降低透明度 → `GlassEffectContainer` 把底盘与透镜放进同一容器融合；
    /// · 其它情况 → 原来的「dsGlass 底盘 + 主色透镜」路径，逐字保留。
    @ViewBuilder
    private func dockGlassLayer(capsuleHeight: CGFloat,
                                dockH: CGFloat,
                                lensHeight: CGFloat,
                                glassRadius: CGFloat) -> some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, *), nativeGlassActive {
            dockGlassContainer(capsuleHeight: capsuleHeight, dockH: dockH, lensHeight: lensHeight)
        } else {
            dockClassicGlass(capsuleHeight: capsuleHeight, lensHeight: lensHeight, glassRadius: glassRadius)
        }
#else
        dockClassicGlass(capsuleHeight: capsuleHeight, lensHeight: lensHeight, glassRadius: glassRadius)
#endif
    }

    /// 非 iOS 26（或实验开关关闭）的原有玻璃：dsGlass 底盘 + 主色透镜。
    @ViewBuilder
    private func dockClassicGlass(capsuleHeight: CGFloat,
                                  lensHeight: CGFloat,
                                  glassRadius: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(Color.clear)
            .frame(height: capsuleHeight)
            .modifier(DockGlassStyle(radius: glassRadius))
        dockPrimaryLens(capsuleHeight: capsuleHeight, lensHeight: lensHeight)
    }

    /// 【R6/G1-C3】iOS 26 原生玻璃容器。底盘的 `Capsule` 与透镜的 `Capsule` 都是
    /// `glassEffect` 的直接子节点 —— 只有同一 `GlassEffectContainer` 内的玻璃才会互相融合。
    /// 圆角由 `.capsule` 形状交给系统 effect 裁，外层不再 `.clipShape`（Apple 明确禁止父级 mask）。
#if compiler(>=6.2)
    @available(iOS 26.0, *)
    @ViewBuilder
    private func dockGlassContainer(capsuleHeight: CGFloat,
                                    dockH: CGFloat,
                                    lensHeight: CGFloat) -> some View {
        GlassEffectContainer(spacing: 0) {
            ZStack(alignment: .topLeading) {
                Capsule(style: .continuous)
                    .fill(Color.clear)
                    .frame(maxWidth: .infinity)
                    .frame(height: capsuleHeight)
                    .glassEffect(.regular, in: Capsule(style: .continuous))

                GeometryReader { geo in
                    let slot = geo.size.width / CGFloat(Self.tabCount)
                    let lensWidth = max(0, slot - DS.Space.s * 2)
                    let lensH = min(lensHeight, max(0, geo.size.height))
                    if lensWidth > 0, lensH > 0 {
                        Capsule(style: .continuous)
                            .fill(Color.clear)
                            .frame(width: lensWidth, height: lensH)
                            .glassEffect(.regular.tint(Theme.accent.opacity(0.35)), in: Capsule(style: .continuous))
                            .glassEffectID("dockLens", in: dockNS)
                            .offset(x: bridgeLeftX, y: max(0, (geo.size.height - lensH) / 2))
                            .allowsHitTesting(false)
                    }
                }
                .frame(height: dockH)
                .allowsHitTesting(false)
            }
        }
    }
#endif

    /// 非 iOS 26 路径：沿用「主色填充 + 顶部高光 + 描边」的透镜；
    /// 只有前缘/后缘真的分离时才切 metaball，静止时回到原来的 scaleEffect 路径。
    private func dockPrimaryLens(capsuleHeight: CGFloat, lensHeight: CGFloat) -> some View {
        GeometryReader { geo in
            let slot = geo.size.width / CGFloat(Self.tabCount)
            let lensWidth = max(0, slot - DS.Space.s * 2)
            let lensH = min(lensHeight, max(0, geo.size.height))
            if lensWidth > 0, lensH > 0 {
                if isLensBridgeMoving {
                    gooeyLens(container: geo.size, lensWidth: lensWidth,
                              lensHeight: lensH,
                              y: max(0, (geo.size.height - lensH) / 2))
                } else {
                    Capsule(style: .continuous)
                        .fill(DS.Palette.primaryContainer)
                        .frame(width: lensWidth, height: lensH)
                        .overlay(alignment: .top) { DS.Glass.specular(for: lensHeight / 2) }
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(DS.Palette.primary.opacity(0.42), lineWidth: 1)
                        )
                        .scaleEffect(x: bridgeScaleX(lensWidth: lensWidth),
                                     y: capsuleSquash,
                                     anchor: bridgeAnchor)
                        .offset(x: bridgeLeftX,
                                y: max(0, (geo.size.height - lensH) / 2))
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: capsuleHeight)
        .allowsHitTesting(false)
    }

    /// 【R6/G1-C7】真正的 metaball：前缘、后缘各一枚实心胶囊 → blur → 白底 multiply →
    /// alphaThreshold 把模糊边缘切成「黏连体」。只在 lead/trail 分离 >0.5pt 时进树；
    /// 过渡结束（差值归零）这个分支整体移除，不常驻离屏层。
    private func gooeyLens(container: CGSize,
                           lensWidth: CGFloat,
                           lensHeight: CGFloat,
                           y: CGFloat) -> some View {
        let fill = Theme.accent.opacity(colorScheme == .dark ? 0.62 : 0.48)
        // 【CI 修 2026-12-12】`View.alphaThreshold` 在 SwiftUI 里不存在（那是 GraphicsContext 的
        // Filter）。改回文档内的 `Canvas` + `GraphicsContext.Filter.alphaThreshold`：
        // 模糊后的两枚胶囊在 Canvas 里先 blur 再切 alpha，边缘自然黏成 metaball。
        let blurRadius: CGFloat = colorScheme == .dark ? 7 : 5.5
        let corner = CGSize(width: lensHeight / 2, height: lensHeight / 2)
        return Canvas { ctx, _ in
            ctx.addFilter(.blur(radius: blurRadius))
            ctx.addFilter(.alphaThreshold(min: 0.5))
            var path = Path()
            path.addRoundedRect(in: CGRect(x: renderedLeadX, y: y,
                                           width: lensWidth, height: lensHeight),
                                cornerSize: corner)
            path.addRoundedRect(in: CGRect(x: renderedTrailX, y: y,
                                           width: lensWidth, height: lensHeight),
                                cornerSize: corner)
            ctx.fill(path, with: .color(fill))
        }
        .frame(width: container.width, height: container.height)
        .allowsHitTesting(false)
    }

    private var isLensBridgeMoving: Bool {
        abs(renderedLeadX - renderedTrailX) > 0.5
    }

    /// 【LG7】透镜左边距：选中格 × 实测槽宽 + 拖动位移，夹在两端后再补一个 DS.Space.s 内缩。
    private func lensTargetX(slot: CGFloat) -> CGFloat {
        guard slot > 0 else { return DS.Space.s }
        // 【2026-12-09】5 格布局：selection 0/1 → 槽 0/1，selection 2/3 → 槽 3/4。
        // 槽 2 是中间播放键，透镜永远不停在那里（它不是 tab，没有「选中」概念）。
        // 【LG14】这里返回的是**两缘共同的目标**；前缘先到、后缘 27ms 后到。
        let slotIdx = slotIndex(for: selection)
        return CGFloat(slotIdx) * slot + DS.Space.s
    }

    /// 【LG14】后缘相位滞后 = capsuleLead 的 response **0.30s × 9% = 27ms**。
    /// 数值来自 dinggao motion-gooey-tabbar 的原文「trailing droplet lags by ~9% phase」。
    private static let trailPhaseLag: TimeInterval = 0.027

    /// 含拖动偏移的两缘。拖动时两者**同步**跟手（都加同一个 dragOffset）→ 不产生桥；
    /// 桥只出现在「松手落位」和「点按切 Tab」这两条路径上。
    private var renderedLeadX: CGFloat { leadX + dragOffset }
    private var renderedTrailX: CGFloat { trailX + dragOffset }

    /// 桥的左边界 = 两缘更靠左的那个（胶囊从这里开始画）。
    private var bridgeLeftX: CGFloat { min(renderedLeadX, renderedTrailX) }

    /// 桥的横向缩放 = (固定宽度 + 两缘差值) / 固定宽度 × 落位脉冲拉伸。
    /// 只改 transform，不改 frame —— HStack 与四个按钮不参与这次形变。
    private func bridgeScaleX(lensWidth: CGFloat) -> CGFloat {
        guard lensWidth > 1 else { return capsuleStretch }
        let bridge = abs(renderedLeadX - renderedTrailX)
        return (lensWidth + bridge) / lensWidth * capsuleStretch
    }

    /// 拉伸锚点：向右走锚在左边（右缘继续往右长），向左走锚在右边。
    private var bridgeAnchor: UnitPoint { renderedLeadX >= renderedTrailX ? .leading : .trailing }

    // MARK: 导航键

    private func tabButton(_ t: (id: Int, title: String, icon: String)) -> some View {
        let on = selection == t.id
        return Button {
            guard selection != t.id else { return }
            // 用 withAnimation 而不是直接赋值：TabView(selection:) 的切换交给系统做转场，
            // 我们只负责高亮变化不做额外位移，避免内容"跳一下"
            selection = t.id
        } label: {
            VStack(spacing: 3) {
                Image(systemName: t.icon)
                    .font(DS.Font.title.weight(on ? .semibold : .regular))
                    .symbolVariant(.fill)
                Text(t.title)
                    .font(DS.Font.minimum.weight(on ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            // 【LG7】把「图标+文字」的真实高度报上去，透镜高度 = 它 + 上下内边距。
            // 这一句是「胶囊与内容共用同一套尺寸」的关键：透镜不再猜内容多高，而是量出来的。
            .background {
                GeometryReader { g in
                    Color.clear
                        .onAppear { tabLabelHeight = max(tabLabelHeight, g.size.height) }
                        .onChange(of: g.size.height) { _, newHeight in
                            if newHeight > tabLabelHeight { tabLabelHeight = newHeight }
                        }
                }
            }
            .foregroundStyle(on ? Theme.accent : DS.Palette.onSurfaceVariant)
            .frame(maxWidth: .infinity)
            // U1：常规字号保持 dock 一行一高；辅助功能大字号下不锁死，让文字自己撑开
            .frame(minHeight: Layout.dockHeight)
            // 常规字号锁一行高（与 effectiveHeight 的 1.0 倍一致）；辅助功能字号让文字自己撑开
            .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : Layout.dockHeight)
            .contentShape(Rectangle())
        }
        // 【R6/G4】按压反馈：玻璃上的 tab 按下膨胀 6% + 提亮，与分类 tile 同一配方。
        .buttonStyle(GlassPressStyle())
        .accessibilityLabel(t.title)
        // 系统 TabBar 自带选中 trait，自绘必须自己补，否则 VoiceOver 听不出当前页
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: 中间播放键（2026-12-09 重新启用）

    /// 底栏正中的圆形播放器 —— 替代原来的悬浮迷你条。
    ///
    /// 为什么这么设计（用户要求 + 三条约束）：
    ///   1. 用户明确说悬浮条「太碍眼了」，要「导航栏中间塞一个圆圈播放器」；
    ///   2. 悬浮条撤掉后，页面不再需要为它预留 60pt 空白 —— MiniBarSpacer 的 barPart 归零，
    ///      内容能一直铺到 dock 上方，底部那一段空荡也一起消失；
    ///   3. 播放/暂停/进播放页三个动作全在这一个圆里（2.7.1 起按**时长**分）：
    ///      单击圆盘任意位置 = 进播放页；长按 0.25 秒 = 不进播放页的快捷暂停/续播。
    ///
    /// 三种状态：
    ///   · 没在播（nowPlaying 空 或 stopped）→ 灰色唱片图标，点了进播放页（若也没有可恢复的，提示）
    ///   · 在播 → 显示封面（圆形裁切）+ 一圈细进度弧；图标在封面中心
    ///   · 加载中 → 图标换成 ProgressView
    private var centerPlayButton: some View {
        let size = playButtonSize
        let playing = player.state == .playing
        let loading = player.state == .loading
        let hasTrack = !player.nowPlaying.isEmpty && player.state != .stopped

        return ZStack {
            // 【G-01c】底盘：主色容器实心圆 + 顶部高光。
            // 以前这里再叠一层 `.dsGlass(.elevated)`，压在胶囊玻璃上就是**玻璃套玻璃**
            // （DESIGN.md:305 禁止；实验玻璃开时同屏离屏合成翻倍）。
            // 胶囊本身已经是玻璃，播放键靠「主色 + 直径」就能立住，不需要第二层材质。
            // 图标配色跟着走：有封面时封面盖住整个圆（白色 + 压暗层不变）；
            // 没封面时用 onPrimaryContainer（与 primaryContainer 配对，对比度达标）。
            Circle()
                .fill(DS.Palette.primaryContainer)
                .frame(width: size, height: size)
                .overlay(alignment: .top) { DS.Glass.specular(for: size / 2) }
                // 【R6/C1】FLIP 首帧：圆盘封面（自绘 dock 档没有 MiniPlayerBar，这是唯一来源）。
                .background(DockFlipAnchor(slot: .cover))

            if hasTrack, let img = coverImage {
                img
                    .resizable()
                    .scaledToFill()
                    .frame(width: size - DS.Space.gapBar, height: size - DS.Space.gapBar)
                    .clipShape(Circle())
                    .overlay {
                        // 压一层暗，保证白色图标在亮封面上也看得清。
                        // 用 scrimDeep 令牌（black 0.62）乘系数，而不是裸 Color.black.opacity ——
                        // 令牌是唯一的暗色来源，以后调全局遮罩浓度时这里会跟着走。
                        Circle().fill(DS.Palette.scrimDeep.opacity(0.45))
                    }
            }

            // 进度弧：只画有内容时，1.5pt 细环，从 12 点方向顺时针
            if hasTrack, progress > 0 {
                Circle()
                    .trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size, height: size)
                    .allowsHitTesting(false)
            }

            // 中心图标：加载中转圈，否则播放/暂停/唱片
            Group {
                if loading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(DS.Palette.onPrimaryContainer)
                        .scaleEffect(0.85)
                } else if hasTrack {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        // 按圆直径等比，不是排版字号
                        .font(.system(size: size * 0.30, weight: .bold))   // 几何尺寸，非字号档位
                        // 封面还没加载出来时底盘是主色容器（不是封面），白色图标对比度不够 → 换配对色
                        .foregroundStyle(coverImage == nil ? DS.Palette.onPrimaryContainer
                                                           : DS.Palette.onPrimary)
                        // 符号切换用 replace，不是硬切
                        .contentTransition(.symbolEffect(.replace))
                        // 【2026-12-09 光学居中】play 三角形的「墨水重心」比它的几何外框偏左约 3.5%，
                        // 因为在圆里几何居中时，右侧的尖端让人眼觉得整体偏左。
                        // 系数从 0.02 提到 0.035（58pt 圆 → 补 2.03pt），与播放页 76pt 主键同一公式。
                        .offset(x: playing ? 0 : size * 0.035)
                } else {
                    Image(systemName: "opticaldisc")
                        // 按圆直径等比，不是排版字号
                        .font(.system(size: size * 0.34, weight: .medium))   // 几何尺寸，非字号档位
                        .foregroundStyle(DS.Palette.onPrimaryContainer)
                }
            }
            .allowsHitTesting(false)
            // 【R6/C1】FLIP 首帧：中心播放图标组。
            .background(DockFlipAnchor(slot: .play))
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        // 【2.7.1 P0】手势分工改成「时长区分」，整块圆盘只有一套命中区：
        //   · 单击任意位置 = 进播放页（含 .loading 态 —— 用户最想进去看状态/换源的时候）
        //   · 长按 ≥ 0.25s = 不进播放页的快捷暂停/续播（.loading / 无内容时什么都不做）
        // 旧版把中心 60% 划成透明的暂停热区，拇指几乎必中：点一下书停了、再点一下又播了，
        // 就是打不开播放页；.loading 下那个热区还是空操作，表现为「点转圈的圆盘完全没反应」。
        // 用 exclusively：长按一旦成立，TapGesture 就不再识别，不会「长按完又进一次播放页」。
        .gesture(
            LongPressGesture(minimumDuration: 0.25)
                .exclusively(before: TapGesture())
                .onEnded { result in
                    switch result {
                    case .first(true):
                        // 长按成立。.loading 下 togglePlayPause() 本来就是空操作，
                        // 这里直接不调、不震 —— 不给假反馈。
                        guard hasTrack, !loading else { return }
                        togglePlayPause()
                        longPressTick &+= 1
                    case .second:
                        openPlayer()
                    case .first(false):
                        break
                    }
                }
        )
        // 【R6/G4】按压反馈用 simultaneousGesture：只负责放大 4%，
        // 不参与点击/长按判定 —— 2.7.2 的「单击=打开播放页 / 长按 0.25s=播放暂停」原样保留。
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($playPressing) { _, state, _ in state = true }
        )
        .scaleEffect(playPressing ? 1.04 : 1)
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.curveShort), value: playPressing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(hasTrack ? "播放器：\(player.nowPlaying)" : "播放器")
        .accessibilityHint("打开播放页")
        .accessibilityAddTraits(.isButton)
        // VoiceOver：主激活（双击）仍是打开播放页；「播放/暂停」作为具名动作挂在动作菜单里。
        .accessibilityAction(named: Text("播放/暂停")) { togglePlayPause() }
        // 【2.7.1 触觉】只跟长按走，一次长按一次 DS.Haptic.medium。
        // 旧版 trigger 是 player.state：换集（playing→loading→playing）、出错都会自己震，
        // 长按再叠一下就是两次，违反「每个用户动作最多 1 次」。
        .sensoryFeedback(DS.Haptic.medium, trigger: longPressTick)
    }

    private func togglePlayPause() {
        CrashLog.write("UI", "dock play toggle state=\(player.state)")
        // 【2026-12-09 契约收口】以前这里自己写了一份 switch，和播放页各写一遍 ——
        // 正是上轮「状态机漏了 stopped→paused」能藏住的原因。现在统一走 Player.togglePlayPause()，
        // 契约只有一份，将来状态机再变也不会两处不同步。
        player.togglePlayPause()
    }

    private func openPlayer() {
        CrashLog.write("UI", "dock open player nowPlaying=\(player.nowPlaying)")
        // 【R6/B14】没有可播放内容时不再打开空播放页：给一条 2 秒提示。
        guard hasTrack else {
            showEmptyHintForAWhile()
            return
        }
        CrashLog.playerEntry("dock.open", state: "\(player.state)",
                             from: player.showFullScreen, to: true)
        player.showFullScreen = true
    }

    /// 【R6/B14】提示条 2 秒自动消失。任务可取消：连点圆盘会重置计时，不会出现叠影或提前消失。
    private func showEmptyHintForAWhile() {
        emptyHintTask?.cancel()
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.curveShort)) { showEmptyHint = true }
        emptyHintTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.curveShort)) { showEmptyHint = false }
        }
    }

    /// 【R6/B14】dock 上方的空内容提示条。
    private var emptyHintBanner: some View {
        Text("还没有播放内容，先选一本书")
            .font(DS.Font.footnote)
            .foregroundStyle(DS.Palette.onSurface)
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.s)
            .background(DS.Palette.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Palette.outline, lineWidth: 0.5))
            .shadow(color: DS.Palette.contentShadow, radius: 12, y: 4)
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
    }

    // MARK: 唱片（供 MiniPlayerBar 之外的封面旋转使用）
    //
    // 历史：2026-11-26 这里曾经是 dock 中间的轮盘，因「和悬浮条重复」被移除；
    // 2026-12-09 悬浮条撤掉后，中间位置由 centerPlayButton 接管，本函数只保留画唱片的能力。
    private func vinylDisc(size: CGFloat, spinning: Bool, dimmed: Bool = false) -> some View {
        let coverSide = max(0, size - 6)      // 3pt 白边左右各一
        // 【LG9】减弱动态效果下唱片要「真的停」：
        //   ① 角度固定 0°（正立），不是冻在随机角度；
        //   ② TimelineView 用同一个条件 paused —— 只把角度写 0 而让 Timeline 继续跑，
        //      等于每帧还在 layout + 重绘，白耗电，而且是「看起来停了其实在动」。
        let rotating = spinning && !reduceMotion
        return ZStack {
            Circle().fill(DS.Palette.discVeil(dimmed: dimmed))

            // 【v1.4.6 真修「重影」】
            // 上一版把 coverFace 写在 TimelineView 闭包里 —— 名字叫「外面加载一次」，
            // 实际每帧仍在闭包里重建 AsyncImage。录屏帧分析显示盘面每 0.7~1.2 秒
            // 突然亮到暗再恢复，就是封面被反复重建。
            // 现在改成「Image 只在外面加载一次 → 存进 @State → Timeline 只做 rotationEffect」。
            if let img = coverImage {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !rotating)) { ctx in
                    img
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: coverSide, height: coverSide)
                        .clipShape(Circle())
                        .overlay(alignment: .center) {
                            Circle()
                                .fill(Color.black)
                                .frame(width: coverSide * 0.16, height: coverSide * 0.16)
                        }
                        .rotationEffect(.degrees(rotating ? vinyl.angle(at: ctx.date) : 0))
                }
                .frame(width: coverSide, height: coverSide)
            } else {
                coverPlaceholder(side: coverSide)
                    .frame(width: coverSide, height: coverSide)
                    .clipShape(Circle())
            }

            // 3pt 白描边 + 外圈进度环（不参与旋转）
            Circle()
                .strokeBorder(DS.Palette.discRing, lineWidth: 3)
                .frame(width: size, height: size)
            Circle()
                .trim(from: 0, to: CGFloat(progress))
                .stroke(Theme.accent,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: size + 5, height: size + 5)
                .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .saturation(dimmed ? 0 : 1)
        .opacity(dimmed ? 0.65 : 1)
        .onChange(of: spinSignature) { _, _ in pushSpinState() }
        .onAppear { pushSpinState() }
        .task(id: spinSignature) { pushSpinState() }
    }

    /// 封面只在这里下载一次，下载完存成 Image；Timeline 每帧只改角度。
    private func loadCover() async {
        let want = player.currentCoverUrl
        // 换书：立刻清掉上一本的封面，不要「先显示旧书、下载完再突变」
        coverImage = nil
        // 和播放页/锁屏统一：无协议、协议相对、带空格中文都由 Layout.coverURL 归一（ui-detail 应修-5）
        guard !want.isEmpty, let u = Layout.coverURL(want) else { return }
        var req = URLRequest(url: u)
        req.timeoutInterval = 15
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode < 400 else { return }
            // 下载期间用户可能又换了一本：只接受当前 URL 的结果
            guard want == player.currentCoverUrl else { return }
            // 预先按目标像素解码，交给 Timeline 的只是一张已解码小图
            let side = max(1, Layout.dockPlayKey)
            guard let img = downscale(data: data, side: side) else { return }
            coverImage = img
        } catch {
            // 失败就保持占位，不抛
        }
    }

    /// 把封面解码并缩到 dock 键尺寸，避免每帧在 Timeline 里对原图做 fill 布局。
    private func downscale(data: Data, side: CGFloat) -> Image? {
        guard let src = UIImage(data: data) else { return nil }
        let target = CGSize(width: side * 3, height: side * 3)   // 3x 供 Retina
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: fmt)
        let out = renderer.image { _ in
            let scale = max(target.width / src.size.width, target.height / src.size.height)
            let w = src.size.width * scale
            let h = src.size.height * scale
            src.draw(in: CGRect(x: (target.width - w) / 2, y: (target.height - h) / 2,
                                width: w, height: h))
        }
        return Image(uiImage: out)
    }

    private func coverPlaceholder(side: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [Theme.accent, Color.black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "music.note")
                .font(.system(size: side * 0.4))  // 按容器尺寸计算，非固定档位
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    /// 影响旋转的输入签名（播放态 + 倍速 + 曲目）。
    private var spinSignature: String {
        let s = state
        let playing = (s == .playing)
        return "\(playing)-\(player.currentSpeed)-\(player.currentBookUrl)-\(player.nowPlaying)"
    }

    private func pushSpinState() {
        // 【LG9】reduce-motion 当「没在播」传给时钟：让它 settle 后角速度归零、角度冻结，
        // 而不是继续在后台累计角度（关掉该设置时唱片会瞬间跳一个角度）。
        vinyl.sync(playing: state == .playing && !reduceMotion,
                   rate: player.currentSpeed,
                   trackKey: player.currentBookUrl + "#" + player.nowPlaying)
    }

    private func playCircle<C: View>(size: CGFloat, fill: Color, foreground: Color,
                                     @ViewBuilder content: () -> C) -> some View {
        Circle()
            .fill(fill)
            .frame(width: size, height: size)
            .overlay(content().foregroundStyle(foreground))
    }

    // MARK: 状态

    /// 五种状态 → 五种视觉：空 / 加载中 / 播放中（含进度环）/ 已暂停 / 失败（红点）
    private enum KeyState { case empty, loading, playing, paused, failed }

    private var state: KeyState {
        guard hasContent else { return .empty }
        switch player.state {
        case .playing: return .playing
        case .loading: return .loading
        case .error: return .failed
        case .paused: return .paused
        case .stopped: return .empty
        }
    }

    /// 有当前集才算"有内容"（nowPlaying 是标题，空标题时也不能当成有）
    private var hasMiniPlayer: Bool {
        !player.nowPlaying.isEmpty && player.state != .stopped
    }

    private var hasContent: Bool {
        !player.nowPlaying.isEmpty && player.state != .stopped
    }

    /// 【R6/B14】dock 圆盘的「有内容」判据：与 centerPlayButton 里的局部 hasTrack 同源，
    /// 也供 openPlayer() 的 guard 使用。
    private var hasTrack: Bool { hasContent }

    private var progress: Double {
        let p = player.position
        return p.isFinite ? min(1, max(0, p)) : 0
    }

    // 【2026-12-09 删除】这里原来有个 @available(*, deprecated) 的 handlePlayTap()，
    // 标着「中间键已移除」却还写着 showFullScreen = true —— 全仓零调用点，纯死代码。
    // 留着最坏的影响是：以后有人搜「哪个函数负责进播放页」会搜到它，改错地方。
    // 现役入口是 openPlayer()（单击中间圆盘）。
}

// MARK: - 旋转时钟（中间键的海报转圈）

/// 累加角度时钟。
///
/// 为什么不能用 `withAnimation(.linear.repeatForever(autoreverses: false))`：
/// 那是「一次性动画」——暂停 = 移除动画，恢复 = 从头再播一遍，角度必然跳回 0。
/// 用户明确要求「暂停停在当前角度，恢复从该角度继续」，所以只能自己累加。
///
/// 做法：
///   · 观察 Player 的播放状态/倍速/曲目，状态变化时把「之前的累计角度」结算进
///     `baseAngle`，然后换新的角速度继续跑；
///   · 视图侧用 `TimelineView(.animation)` 每帧取 `angle(at:)`，没有任何 @State 变更，
///     所以不会因为旋转触发 body 重建（这是它必须独立成 ObservableObject 的原因）。
@MainActor
final class CoverRotationClock: ObservableObject {

    /// 基准：1.0 倍速下 20 秒转一圈 → 每秒 18°
    static let degreesPerSecondAt1x: Double = 360.0 / 20.0

    /// 上一次结算的时刻（也是当前分段的起点）
    private var segmentStart = Date()
    /// 已经走完的角度（跨倍速/暂停结算后的累计值）
    private var baseAngle: Double = 0
    /// 当前角速度（度/秒）；0 = 不转
    private var speed: Double = 0



    /// 由 BottomDock 在 body 求值时调用（幂等：参数没变就什么都不做）。
    func sync(playing: Bool, rate: Double, trackKey: String) {
        // 换曲：角度归零（新唱片从正面开始）
        if trackKey != lastTrackKey {
            lastTrackKey = trackKey
            baseAngle = 0
            segmentStart = Date()
        }
        let target = playing ? Self.degreesPerSecondAt1x * (rate.isFinite ? max(0.25, rate) : 1) : 0
        settle(at: Date())
        if target != speed {
            // 只改角速度，绝不重置 baseAngle —— 倍速变化时角度必须连续
            speed = target
        }
    }

    /// 当前角度（度）。TimelineView 每帧调用。
    func angle(at date: Date) -> Double {
        let elapsed = max(0, date.timeIntervalSince(segmentStart))
        return (baseAngle + speed * elapsed).truncatingRemainder(dividingBy: 360)
    }

    /// 把「已走过的角度」写进 baseAngle，并把新分段的起点设为 now。
    private func settle(at now: Date) {
        let elapsed = max(0, now.timeIntervalSince(segmentStart))
        baseAngle = (baseAngle + speed * elapsed).truncatingRemainder(dividingBy: 360)
        segmentStart = now
    }

    private var lastTrackKey: String = ""
}

/// dock 胶囊的玻璃：默认 dsGlass（零 GPU）；设置里打开实验开关才走真液态玻璃。
/// 为什么要开关：layerEffect 每帧做多次纹理采样，迷你条 + dock 常驻底部时滚动掉帧（用户反馈「非常卡」）。
private struct DockGlassStyle: ViewModifier {
    let radius: CGFloat
    @AppStorage("ting.glass.experimental.v1") private var glassExperimental = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if glassExperimental {
            // 【Y1】真玻璃要"看得出折射"：strength 0.15→0.5、frost 0.30→0.12
            // （frost 高会把折射糊掉，看起来像磨砂塑料；低 frost 才能看到边缘弯折）
            content.liquidGlass(radius: radius, strength: 0.5, dispersion: 0.12, frost: 0.12, tint: .clear)
        } else {
            content.dsGlass(.container, radius: radius)
        }
    }
}

/// 【R6/C1】`PlayerFlipAnchor` 的 remove(slot) 等价实现。
///
/// `frames` 的 setter 是 `private(set)`（定义在 MiniPlayerBar.swift，不在本包 5 文件白名单内），
/// 外部无法删键。这里写入 `.zero` 哨兵，播放页 `flipAnchor(_:)` 把宽高 ≤1 的矩形视同不存在。
extension PlayerFlipAnchor {
    static func remove(_ slot: PlayerFlipSlot) {
        update(slot, .zero)
    }
}

/// 【R6/C1】自绘 dock 的 FLIP 首帧读取器：消失时清掉锚点，
/// 修掉「横屏转过迷你条后，播放页从幽灵位置起飞」。
private struct DockFlipAnchor: View {
    let slot: PlayerFlipSlot

    var body: some View {
        FlipAnchorReader(slot: slot)
            .onDisappear { PlayerFlipAnchor.remove(slot) }
    }
}
