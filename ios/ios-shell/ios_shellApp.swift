import SwiftUI
import UIKit
import Kingfisher

/// 后台下载的 AppDelegate：只做两件事——
/// ① 接住系统送来的 background URLSession completionHandler；
/// ② 进程终止前尽力把活跃下载任务的 resumeData 落盘。
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// 与 DownloadSession.backgroundIdentifier 同一个值（后台 session 的唯一标识）
    static let backgroundSessionIdentifier = DownloadSession.backgroundIdentifier
    /// key = session identifier；URLSession 的完成事件可能晚于 AppDelegate 回调到达。
    private static var backgroundCompletionHandlers: [String: () -> Void] = [:]
    private static let completionLock = NSLock()

    static func storeBackgroundCompletionHandler(_ handler: @escaping () -> Void, for identifier: String) {
        completionLock.lock()
        backgroundCompletionHandlers[identifier] = handler
        completionLock.unlock()
    }

    /// 取一次即从字典移除：completionHandler 只能调用一次。
    static func takeBackgroundCompletionHandler(for identifier: String) -> (() -> Void)? {
        completionLock.lock()
        defer { completionLock.unlock() }
        return backgroundCompletionHandlers.removeValue(forKey: identifier)
    }

    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        Self.storeBackgroundCompletionHandler(completionHandler, for: identifier)
        CrashLog.write("DL", "background events session=\(identifier)")
        // 系统唤醒 App 处理后台事件：重新挂载系统任务，恢复队列状态。
        DownloadManager.shared.handleBackgroundEvents()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // 尽力而为：后台 session 不保证终止前能拿到 resumeData；方法内部失败只记日志。
        DownloadManager.shared.persistResumeDataForActiveTasks()
    }
}

@main
struct TingshuRootApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 最早时机装崩溃钩子：未捕获 NSException 会在进程退出前落盘
        CrashLog.installUncaughtHandler()
        CrashLog.write("BOOT", "app start v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")")
        // 进后台/退出时把缓冲日志刷盘（平时不做 fsync 省开销）
        CrashLog.installFlushObservers()
        // 【2026-11-26 修「海报要 3-4 秒才出来」】
        // URLSession.shared 的默认 URLCache 内存只有 512KB、磁盘 10MB，
        // 一张封面 200-400KB，翻两屏就被挤掉 —— 每次重建列表都重新下载。
        // 这里换成 64MB 内存 + 512MB 磁盘；配合 Layout.coverURL 的尺寸收敛，
        // 同一张图只会真正下载一次。
        URLCache.shared = URLCache(
            memoryCapacity: 64 * 1024 * 1024,
            diskCapacity: 512 * 1024 * 1024,
            diskPath: "tingshu-cover-cache"
        )
        // 【2026-12-08】Kingfisher 缓存上限显式化；【2026-12-11 包 G】按首屏 9~30 张封面的实际压力重定。
        // 内存默认 = physicalMemory/4（6GB 机器 ≈1.5GB、条数不限）；2100 张解码图会一路堆到撞 Jetsam
        // （表现是「滑到后面整屏卡一下然后闪退」），所以内存必须有上限。
        // 150MB / 250 条：240px 喜马缩略图 ≈230KB/张、360px 降采样图 ≈520KB/张，250 条封顶 ≈58~130MB，
        // 两条限制不会互相打架；比原来的 96MB 宽裕，又给老机型留出 Jetsam 余量。
        // 磁盘默认 0=不限、7 天过期，这里对齐 500MB / 14 天。
        // KingfisherManager.shared.cache 就是 ImageCache.default（shared 的 init 写死 .default），两者等价。
        let kfCache = ImageCache.default
        kfCache.memoryStorage.config.totalCostLimit = 150 * 1024 * 1024
        kfCache.memoryStorage.config.countLimit = 250
        kfCache.diskStorage.config.sizeLimit = 500 * 1024 * 1024
        kfCache.diskStorage.config.expiration = .days(14)
        // 【2026-12-11 包 G】下载侧：超时 15s → 20s（弱网下 15s 会把还能出来的图掐掉）；
        // 每 host 连接数以前没显式设过（下载器自带的是 URLSessionConfiguration.ephemeral 的默认值）→ 8。
        // 8.17.1 的 ImageDownloader **没有** maxConcurrentDownloads
        // （7.x 有，8.x 移除，全仓只在 ImagePrefetcher 实例上还有同名字段），
        // 真正决定并发的是 URLSession 的 httpMaximumConnectionsPerHost。
        // 配置沿用下载器自带的 ephemeral（无持久化 URLCache，磁盘缓存由 Kingfisher 自己管）。
        let kfDownloader = ImageDownloader.default
        kfDownloader.downloadTimeout = 20
        let kfSession = kfDownloader.sessionConfiguration
        kfSession.httpMaximumConnectionsPerHost = 8
        // 这条对封面下载实际不生效：ImageDownloader 建请求时写死 cachePolicy: .reloadIgnoringLocalCacheData
        // （ImageDownloader.swift 的 createDownloadContext）。按要求设上，语义留给将来非 Kingfisher 的请求。
        kfSession.requestCachePolicy = .returnCacheDataElseLoad
        // 没网时请求挂起等连接，而不是立刻失败 —— 断网后首屏封面会停在占位直到有网或被 cancelOnDisappear 收掉。
        kfSession.waitsForConnectivity = true
        kfDownloader.sessionConfiguration = kfSession   // 赋值会重建 URLSession（didSet），init 阶段无在途任务
        // 【2026-12-01 修「启动/框架加载 2–3 秒」】
        // SharedBridge.allSources() 第一次会构造 5 个原生源 + 32 个模板站（KMP 工厂），
        // 以前是分类页 onAppear 在主线程触发，冷启动就卡在那儿。
        // 这里在 init 里丢到 utility 队列预热，UI 先把首帧画出来；源表建好后走静态缓存。
        // 登录态回调只写一个 Kotlin 静态字段，微秒级；同步装好再预热，避免引擎先触发 need_login
        SharedBridge.installRefreshHookOnce()
        SharedBridge.prewarm()
        // 「永久记忆」v1：每次进后台写一份本地自动快照（10 分钟节流、保留 7 份）。
        // 误删/重装/换机前，记忆还能在；导出与恢复入口在「设置 → 备份与恢复」。
        BackupManager.installAutoSnapshotObserver()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .tint(Theme.accent)
                // Y2：根视图不透明底。交互式右滑返回时，整条层级链没有底色就会露出 SpringBoard 壁纸。
                .background(DS.Palette.surfaceDim.ignoresSafeArea())
                // 深链接（W3）：通知 / 分享 / Safari 点进来直达专辑、分类、搜索。
                // 解析在引擎（DeepLinkParser，有 jvmTest），这里只分发。
                .onOpenURL { url in
                    DeepLinkRouter.handle(url)
                }
                // [G2] 进后台不取消下载任务：下载交给 background URLSession 继续；
                // 真正的断点保存只在 applicationWillTerminate 尽力做（见 AppDelegate）。
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background {
                        CrashLog.write("DL", "scene background; keep background download")
                    }
                }
                // 120Hz（X1）：只打一条能力日志（SwiftUI 的帧率由系统调度，不需要探针）
                .proMotionDiagnostics()
        }
    }
}

/// 根容器：4 个 Tab + 底部播放层。
///
/// 底部栏三档（互斥，见 BottomDock.swift 顶部注释）：
///   ① 自绘 dock（iPhone 竖屏，要中间大播放键）→ 隐藏系统 TabBar + BottomDock
///   ② iOS 26+ 系统 TabView → tabViewBottomAccessory 挂迷你条
///   ③ iOS 17–25 → .safeAreaInset(edge: .bottom) 挂迷你条
///
/// 三种情况都**不再**手算 TabBar 高度：① 不需要（系统条已隐藏），②③ 由系统让位。
struct RootTabView: View {
    /// 当前页签。**不持久化**：每次冷启动都从首页开始（用户反馈「一进来停在分类页」——
    /// 之前用 @AppStorage 存了上次的页签，退出时在分类、下次打开就还在分类）。
    /// 跨页跳转（搜索失败 → 「用其他源搜」）走 TabRouter 通知，不再写 UserDefaults。
    @State private var tab = 0
    /// 必须订阅 Player，否则 showFullScreen 变化不会驱动 fullScreenCover
    @ObservedObject private var player = Player.shared
    /// 观察主题：切换配色后整棵树重算，Theme.accent 才会跟着变
    @ObservedObject private var themeStore = ThemeStore.shared
    /// iPhone 竖屏 = compact；iPad / 横屏 = regular → 走系统 TabView，不自绘
    @Environment(\.horizontalSizeClass) private var hSizeClass

    /// 是否自绘底部 dock。判定优先级：
    ///   1. 系统给了 regular（iPad / 横屏）→ 一律不自绘，避免窄条被拉成横跨整屏
    ///   2. nil（某些容器/预览里读不到）→ 当成 compact，保持视觉一致
    ///   3. 用户要求中间播放键 → 自绘
    private var useCustomDock: Bool {
        BottomBarStyle.usesCustomBar(regularWidth: hSizeClass == .regular)
    }

    var body: some View {
        Group {
            // #if 不能插在 if/else 链中间：Swift 在 release 工具链上直接报
            // 「unexpected 右花括号 in conditional compilation block」（实测 CI Xcode 16.x）。
            // 正确做法是让条件编译整个包住一个**完整的**分支，而不是拼接半个 else-if。
            // 低版本 SDK 时 pickSystemTabs() 里的 iOS 26 分支不存在，
            // 26 的 custom accessory API 也就不会进 AST。
            if useCustomDock {
                customDockLayout
            } else {
                systemTabsCompat
            }
        }
        // LG4 Z 轴下沉（spec §7 / continuity-craft 1.3）：进全屏播放页时底层页面轻微后退，
        // 形成「播放页浮起来」的 Z 轴层次。纯视觉 —— 不碰 showFullScreen 的 Binding/get/set。
        // 【2026-12-09 按 continuity-craft 1.3 修正压暗方式】
        // 规范要求「底层页面缩放至 0.94 并压暗 30%」。
        // · 缩放取 **0.96**（不用 0.94）：0.94 在 375pt 窄屏上位移感过强，像「页面缩错了」；
        // · 压暗改成**盖遮罩**（DS.Glass.depthDim = 0.30），不再给内容加 .opacity()。
        //   加透明度会让内容透出根背景 = 蒙灰雾，这正是旧注释里「0.7 变灰雾」的真正原因：
        //   问题不在数值，在方式。遮罩压暗不影响内容自身对比度。
        // 动效必须走 DS.Motion.adaptive(.smooth)：尊重系统「减弱动态效果」。
        // 挂载顺序：必须在 .fullScreenCover 之前 —— 否则缩放/遮罩会作用到 cover 本身。
        .scaleEffect(player.showFullScreen ? 0.96 : 1, anchor: .center)
        .overlay {
            DS.Palette.scrimDeep
                .opacity(player.showFullScreen ? DS.Glass.depthDim : 0)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .animation(DS.Motion.adaptive(DS.Motion.smooth), value: player.showFullScreen)
        // fullScreenCover 挂在这里，但**只有用户显式动作**才会把它打开：
        // 迷你条 / 底部 dock 播放键 / 首页「继续听」的播放键 / 播放历史行。
        // 切 Tab 不碰 showFullScreen —— 这一层不再有任何「跟着播放状态自己弹」的路径。
        .fullScreenCover(isPresented: Binding(
            get: { player.showFullScreen },
            set: {
                // 【2026-12-09】关闭回调也留一条：能区分「根本没呈现」和「呈现了又被立刻关掉」
                if player.showFullScreen != $0 {
                    CrashLog.write("PLAY", "cover set fullscreen=\(player.showFullScreen ? 1 : 0)->\($0 ? 1 : 0)")
                }
                player.showFullScreen = $0
            }
        )) {
            // 全屏页必须自带导航容器：PlayerView 顶层是 GeometryReader + VStack，
            // 它的 navigationTitle / toolbar 只有在 NavigationStack 里才渲染。
            NavigationStack {
                PlayerView()
                    // 【2026-12-09】「到底有没有呈现」的唯一硬证据：
                    // 入口那条 entry 之后有没有紧跟 cover appear；关得早就紧跟 disappear。
                    .onAppear {
                        CrashLog.write("PLAY", "cover appear state=\(player.state) fullscreen=\(player.showFullScreen ? 1 : 0)")
                    }
                    .onDisappear {
                        CrashLog.write("PLAY", "cover disappear state=\(player.state) fullscreen=\(player.showFullScreen ? 1 : 0)")
                    }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: TabRouter.switchTab)) { note in
            // 跨页跳转：只切当前这次运行的页签，写不到磁盘，冷启动仍是首页
            // 【BOOT1 状态机】object 是裸 Int，通知是开放通道（谁都能 post）。
            // 越界索引不会崩，但会让 TabView(selection:) 落到不存在的 tag —— 表现是
            // 「底部一个都不高亮、内容还停在上一页」，比崩更难查。这里夹住。
            if let idx = note.object as? Int {
                tab = min(max(0, idx), 3)   // 0 首页 / 1 分类 / 2 书架 / 3 我的
            }
        }
        .onAppear {
            CrashLog.write("UI", "root appear tab=\(tab) fullscreen=\(player.showFullScreen) dock=\(useCustomDock)")
            // 冷启动恢复「上次在听」的展示状态：否则 Player 的 state 是 .stopped、
            // nowPlaying 是空串，悬浮条永远不出现（用户反馈的「清后台重开就不见了」）。
            player.restoreLastPlaybackIfNeeded()
        }
        .onDisappear { CrashLog.write("UI", "root disappear tab=\(tab)") }
    }

    // MARK: - ① 自绘 dock（iPhone 竖屏）

    private var customDockLayout: some View {
        // 用**参数**告诉 tabContents 藏系统 TabBar，而不是静态变量。
        // 静态变量的坑：本档设成 true 之后没人改回去，用户转到 iPad/横屏（走系统档）时
        // tabContents() 读到的还是 true，系统档的 TabBar 也被一起藏掉，连切 Tab 都没了。
        // 参数随调用点取值，零跨分支状态。
        tabContents(hidesSystemTabBar: true)
            // 【v1.4.8 双栏修法（定稿）】
            //
            // 旧写法把 `.toolbar(.hidden, for: .tabBar)` 挂在 TabView 自己身上 ——
            // Apple 文档：「可见性偏好向上流向最近一个渲染栏的容器」，TabView 就是那个容器，
            // 挂在它身上等于没人接，系统 TabBar 照常渲染 → 底部两套导航栏重叠。
            //
            // 正确位置是每个 Tab 的**内容根**（文档示例写法），这里在 tabContents() 里
            // 对四个 Tab 各挂一次 `.toolbar(hidesSystemTabBar ? .hidden : .automatic, for: .tabBar)`。
            // 【v1.5.6】safeAreaInset 内容不再由 BottomDock 自己 ignoreSafeArea（会被容器裁掉），
            // 改成在 Root 这一层把负 inset 打进去：让 dock 直接吃到屏幕物理底边。
            // spacing: -1 让系统保留的那段 home indicator 不再额外撑高。
            // 【FJ 2026-12-07】纯浮层，**不预留任何高度**：
            // 底部留白只由每个 Tab 根上的 MiniBarSpacer 提供（BottomDock 自己的预留块已删）。
            // 以前这里用 safeAreaInset —— 如果 SwiftUI 真把它传播进 Tab 内容，就会和内层
            // MiniBarSpacer 叠成 56 + 130 = 186pt 空白；改成 overlay 后两种行为下都只有一份留白。
            .overlay(alignment: .bottom) {
                BottomDock(selection: $tab)
            }
            // 注意：不要再给自绘档加 `tabBarMinimizeBehavior`。
            // TabBarMinimizeBehavior 在 iOS 26 只有 .automatic / .onScrollDown / .onScrollUp
            // 三个值（Apple 文档），**没有 .never**；而"隐藏"已经由每个 Tab 的
            // `.toolbar(.hidden, for: .tabBar)` 完成，收缩逻辑对已隐藏的条不产生影响。
            // 之前那层 HiddenTabBarOnIOS26 是多余的防御，已删除。
    }

    // MARK: - ② iOS 26 系统 TabView + 底部配件

    /// 系统栏的兼容入口：有 26 SDK 就用 tabViewBottomAccessory（配件由系统托管），
    /// 否则退回 safeAreaInset。整段类型声明用 #if 包住，低版本工具链看不到 26 的 API。
    @ViewBuilder
    private var systemTabsCompat: some View {
#if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            systemTabsWithAccessory
        } else {
            systemTabsWithSafeAreaInset
        }
#else
        systemTabsWithSafeAreaInset
#endif
    }

#if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var systemTabsWithAccessory: some View {
        // 【FK】配件档的留白由系统 tabViewBottomAccessory 负责；
        // 页面级 MiniBarSpacerModifier 在这一档判定为 .none，不会重复。
        tabContents()
            // 配件由 TabView 托管：系统把它贴在悬浮 TabBar 上方，
            // TabBar 收缩时自动内联 —— 不依赖 `_UITabBarPlatterView` 这类私有结构。
            .tabViewBottomAccessory {
                // F5 F1-b：系统托盘本身就是 Liquid Glass，组件不能再画一层（会双层玻璃）
                MiniPlayerBar(drawsOwnGlass: false)
                    .padding(.horizontal, Layout.miniBarSideMargin)
            }
            // 滚动时收起 TabBar + 配件（Apple Music 同款），给内容让出高度
            .tabBarMinimizeBehavior(.onScrollDown)
    }
#endif

    // MARK: - ③ iOS 17–25 系统 TabView + safeAreaInset

    private var systemTabsWithSafeAreaInset: some View {
        // 【FK】这一档没有自绘 dock：页面级 spacer 会按 .barOnly 只补迷你条那一段，
        // 这里的 safeAreaInset 只负责把迷你条**画在 TabBar 上方**（不能改成 overlay，会盖住系统 TabBar）。
        tabContents()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // 只有真出现时才占位：条隐藏时不留下一条空白
                if !player.nowPlaying.isEmpty && player.state != .stopped {
                    // 【F1 低2】玻璃底 + 描边由 MiniPlayerBar 自己画（MiniPlayerBar.swift 顶部注释
                    // 也写明不要再叠一层）。这里只负责位置与转场，否则 iOS 17–25 会看到双层玻璃。
                    MiniPlayerBar()
                        .padding(.horizontal, Layout.miniBarSideMargin)
                        .padding(.bottom, Layout.miniBarGap)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            // 【F1 中2】令牌动画：减弱动态效果时直接跳变
            // 【2026-12-09 时序对齐】这一档的留白在 MiniBarSpacer 里走 DS.Motion.smooth，
            // 这里原来用 snappy —— 条和留白两条曲线不同 = 观众的「条先长出来/先缩回去」。
            // 统一成 smooth，与自绘 dock 档（keepsMounted）和 barOnly 档完全同源。
            .animation(DS.Motion.adaptive(DS.Motion.smooth), value: player.nowPlaying.isEmpty)
    }

    // MARK: - 内容（三档共用，Tab 结构一处维护）

    /// 三档共用的 TabView。
    /// 三档共用的 TabView（只维护一份 Tab 结构）。
    ///
    /// 【v1.4.8 双栏修法】把隐藏偏好挂在每个 Tab 的**内容根**上。
    /// Apple 文档：可见性偏好向上流向最近一个渲染栏的容器（TabView）；
    /// 挂在 TabView 自己身上等于没人接收，这就是之前底部出现两套导航栏的原因。
    /// - Parameter hidesSystemTabBar: 自绘 dock 档位传 true；系统两档不传。
    private func tabContents(hidesSystemTabBar: Bool = false) -> some View {
        // 【2026-12-09 触觉】切页签给一下最轻的「哒」。
        // 全仓此前 0 处触觉反馈（审计结论），这是手感里唯一完全空白的一项。
        // 挂在 TabView 上、trigger 用 tab —— 一处覆盖 5 格，且系统会做节流。
        TabView(selection: $tab) {
            // 每个 Tab 的内容根各挂一次：TabView 只读当前 Tab 的偏好，
            // 只挂一个的话切走再回来就失效。
            // 只在需要隐藏时挂 —— 显式写 .automatic 会把子页面自己的
            // 「隐藏 tabBar」请求一并顶掉（本项目暂无这种页面，但不留隐患）。
            // 【2026-12-07 FK】底部占位不再挂在这里：每个 Tab 的根都是 NavigationStack，
            // 挂在 Tab 根（NavigationStack 外面）和挂在 TabView 外面是同一类坑 —— 不一定传播进里面的滚动容器。
            // 现在改成**页面级**：各页面自己的 ScrollView / List 上挂 MiniBarSpacerModifier()。
            HomeView()
                .modifier(MaybeHideTabBar(hidden: hidesSystemTabBar))
                .tabItem { Label("首页", systemImage: "house.fill") }
                .tag(0)

            CategoryView()
                .modifier(MaybeHideTabBar(hidden: hidesSystemTabBar))
                .tabItem { Label("分类", systemImage: "square.grid.2x2.fill") }
                .tag(1)

            ShelfView()
                .modifier(MaybeHideTabBar(hidden: hidesSystemTabBar))
                // 书架是「我的内容」，不是「喜欢」
                .tabItem { Label("书架", systemImage: "books.vertical.fill") }
                .tag(2)

            MineView()
                .modifier(MaybeHideTabBar(hidden: hidesSystemTabBar))
                .tabItem { Label("我的", systemImage: "person.fill") }
                .tag(3)
        }
        .sensoryFeedback(DS.Haptic.select, trigger: tab)
    }
}

/// 按需隐藏系统 TabBar：挂在**每个 Tab 的内容根**上（唯一起作用的位置）。
/// hidden=false 时原样返回，不留任何 toolbar 偏好，避免顶掉子页面自己的设置。
private struct MaybeHideTabBar: ViewModifier {
    let hidden: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if hidden {
            content.toolbar(.hidden, for: .tabBar)
        } else {
            content
        }
    }
}
