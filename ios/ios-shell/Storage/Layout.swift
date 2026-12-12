import SwiftUI

/// 屏幕尺寸与布局常量。
///
/// 两条纪律：
///   ① 不用 UIScreen.main（iOS 26 起已标记废弃，多窗口/外接屏下语义不明确）
///   ② 只 import SwiftUI（壳侧白名单限制），所以不直接用 UIApplication.shared
///
/// 取尺寸的做法：SwiftUI 环境里的 GeometryReader 由视图层喂进来，
/// 这里只提供基于宽度的断点判断，避免任何对 UIKit 单例的依赖。
enum Layout {
    /// 宽度 >= 430pt 视为大屏（Pro Max / Plus / iPad）
    static func isLarge(_ width: CGFloat) -> Bool { width >= 430 }

    /// 宽度 >= 700pt 视为 iPad 级（含横屏 iPad）
    static func isPad(_ width: CGFloat) -> Bool { width >= 700 }

    /// 封面尺寸：随可用宽度线性放大，钳在 44...80
    static func coverSize(_ width: CGFloat) -> CGFloat {
        min(80, max(44, width * 0.13))
    }

    /// 播放页主图标：随宽度放大，钳在 72...112
    static func heroIcon(_ width: CGFloat) -> CGFloat {
        min(112, max(72, width * 0.17))
    }

    /// 播放主按钮：随宽度放大，钳在 64...92
    static func mainButton(_ width: CGFloat) -> CGFloat {
        min(92, max(64, width * 0.15))
    }

    // MARK: - v1.4.0 统一视觉常量（R3 收口）
    // 之前各 View 各写各的魔数：圆角 6/8/12/14/16 混用、缩略图 38/48/52 混用、
    // 骨架色一处 .12 一处 .10、迷你条底部留白手写 49+max(16, inset)。
    // 统一收到这里，改一处全站生效。

    /// 内容左右边距（方案 §二：390pt 屏 16pt）→ DS.Space.l（16）
    static let hPadding: CGFloat = DS.Space.l
    /// 分区垂直间距 → DS.Space.gapSection（22）
    static let sectionSpacing: CGFloat = DS.Space.gapSection
    /// 分区标题与内容间距 → DS.Space.gapTitle（10）
    static let titleGap: CGFloat = DS.Space.gapTitle
    /// 卡片间距 → DS.Space.m（12）
    static let cardSpacing: CGFloat = DS.Space.m

    /// 圆角：列表缩略图 6 / 图片 8 / 卡片 12 / 迷你条与浮层 14
    static let radiusThumb: CGFloat = DS.Radius.thumb
    static let radiusImage: CGFloat = DS.Radius.s
    static let radiusCard: CGFloat = DS.Radius.m
    static let radiusBar: CGFloat = DS.Radius.bar

    /// 缩略图尺寸：列表行 48 / 继续收听 64 / 详情头 96 / 横滑卡 116
    static let thumbRow: CGFloat = 48
    static let thumbContinue: CGFloat = 64
    static let thumbHeader: CGFloat = 96
    static let thumbCard: CGFloat = 116

    /// 迷你条：条高统一以 MiniPlayerBar.barHeight（60）为唯一来源，
    /// 这里只留「条与 dock 的间隙」和左右外边距（F1 低4：不再维护第二套条高）。
    static let miniBarGap: CGFloat = DS.Space.gapBar
    static let miniBarSideMargin: CGFloat = 8
    /// 封面尺寸（迷你条内）
    static let miniBarCover: CGFloat = 40

    /// 点按热区下限（方案 §二：所有可点控件 44×44）
    static let hitTarget: CGFloat = 44

    /// 骨架屏统一底色（浅色/深色由语义色自动适配，不写死灰度）
    static var skeletonFill: Color { DS.Palette.skeletonFill }
    /// 卡片底（推荐卡、继续听）
    static var cardFill: Color { DS.Palette.surface }
    /// 胶囊底（状态标签、倍速按钮）
    static var pillFill: Color { DS.Palette.pillFill }

    // MARK: - 底部留白（v1.4.1 改语义）
    //
    // 旧实现 bottomInset(miniBarVisible:safeArea:) 是「手算迷你条 + TabBar + 安全区」，
    // 要求调用方自己知道 TabBar 多高 —— 这正是 iOS 26 悬浮胶囊上出现空隙的原因。
    //
    // 现在底部让位交给系统：
    //   - iOS 26+      tabViewBottomAccessory：配件由 TabView 托管，内容区 safe area 已包含
    //   - iOS 17–25    .safeAreaInset(edge: .bottom)：系统自动把内容区抬高
    // 所以页面**只能**再加「自绘 dock（iOS 26 兜底模式）」或「迷你条本体」这一截，
    // 绝不能再加 TabBar/安全区，否则就是重复让位。

    /// 自绘 dock：条高 56 / 外侧边距 10 / 中间播放键直径 58（比条高 2，微微凸出）
    static let dockHeight: CGFloat = 56
    static let dockSideMargin: CGFloat = 10
    static let dockPlayKey: CGFloat = 58

    /// 封面 URL 归一化：喜马拉雅封面带 `!op_type=3&columns=140&rows=140` 这类参数，
    /// 去掉之后拿原图会慢；但更重要的是 **同一张图不同尺寸会重复下载**。
    /// 这里统一收敛到 240px，配合下面的 URLCache 才能真正命中缓存。
    /// 只接受绝对 http(s) 地址：相对地址交给 URLSession 只会白等 15 秒再失败（ui-detail 应修-2）
    private static func absoluteURL(_ s: String) -> URL? {
        guard let u = URL(string: s),
              let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = u.host, !host.isEmpty else { return nil }
        return u
    }

    static func coverURL(_ raw: String, side: Int = 240) -> URL? {
        // 统一入口 trim：列表组件各自 trim 会出现「列表有图、详情没图」（ui-detail 复查建议-4）
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var s = trimmed
        // 【2026-12-01】判「有没有 scheme」必须看开头，不能看整串：
        // query 里带 http:// 的无协议封面会被误判成已有 scheme，最后生成相对 URL（ui-detail 应修-2）。
        // 协议相对写法（//imagev2.xmcdn.com/...）补 https；无协议但像 host/path 的补 https://。
        let hasScheme = s.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil
        // 不做全局 http→https：本工程 ATS 允许 http（Info.plist NSAllowsArbitraryLoads），
        // 强制升级会让只支持 http 的模板站封面 TLS 失败（review task-12 #2）。
        if s.hasPrefix("//") {
            s = "https:" + s
        } else if !hasScheme {
            let head = s.split(separator: "/").first.map { String($0) } ?? ""
            if head.contains(".") { s = "https://" + s }
        }
        // 兼容旧数据里已经写坏的重复图床前缀：imagev2.xmcdn.com/imagev2.xmcdn.com/...
        if s.contains("imagev2.xmcdn.com/imagev2.xmcdn.com/") {
            s = s.replacingOccurrences(of: "imagev2.xmcdn.com/imagev2.xmcdn.com/",
                                      with: "imagev2.xmcdn.com/")
        }
        // 模板站的封面地址常带中文或空格，URLComponents 直接解析会得 nil：先做一次百分号编码再试
        // 已编码过的地址（含 %）只把空格换成 %20：整体再编码会把 %E4 变成 %25E4
        let encoded = s.contains("%")
            ? s.replacingOccurrences(of: " ", with: "%20")
            : (s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s)
        guard let base = URLComponents(string: s) ?? URLComponents(string: encoded),
              let host = base.host?.lowercased() else { return absoluteURL(encoded) }
        // 【2026-11-29 修封面不出来】以前对所有地址都把 query 整个替换成缩略参数 ——
        // 别的源的封面地址常常带签名 query（B站/蜻蜓/模板站），一换就 403，界面只剩占位书。
        // 现在只有喜马拉雅图床做缩略归一，其它地址原样返回。
        // 【2026-12-11 包 G】原样返回的其它源可能是 1024×1024 原图：显示 / 预取 / 亮度采样三边
        // 统一在 CoverImage.swift 的 CoverPipeline 里按 host 挂降采样 processor —— 这里一个字都不能改，
        // 一改 query 签名就失效。
        guard host == "xmcdn.com" || host.hasSuffix(".xmcdn.com") else { return absoluteURL(s) ?? absoluteURL(encoded) }
        // 去掉已有的图片处理参数（以 ! 开头的部分，以及 ? 后面的 query）
        let path = (s.components(separatedBy: "!").first ?? s).components(separatedBy: "?").first ?? s
        // 【2026-11-29 实测】缩略参数**必须用 ! 接在路径后面**。以前用 ? 当 query 追加，
        // 图床直接忽略 —— 每张封面都在拉 1024×1024 的原图（242–365KB），
        // 正确写法只有 13.5KB，差 18 倍。这就是「海报出来得慢」的原因之一。
        return absoluteURL(path + "!op_type=3&columns=\(side)&rows=\(side)")
    }

    /// 固定底部栏的底线留白（自绘 dock / 迷你条二选一，不会同时出现）
    static let dockBaseline: CGFloat = 16
    /// 页面用：内容底部还需要自己补多少。
    /// - Parameter bottomBar: 当前是否有一个**自绘的**底部栏占位（dock 或兜底迷你条）。
    ///   走系统方案时传 false —— 系统已经让位，页面再加就是重复。
    ///
    /// 【F1 低5】全仓已无调用点（三处手写留白已删，以后也不该再加），
    /// 但 ios/precheck-swift.sh 要求它与 PlaybackTests 的 Layout 副本公式一致，
    /// 而那份文件不在本轮授权范围 —— 保留并标注为废弃，等有人同步测试副本时一起删。
    static func contentBottomPadding(customBottomBar: Bool, barHeight: CGFloat = dockHeight) -> CGFloat {
        customBottomBar ? barHeight + 24 : dockBaseline
    }

}

// MARK: - 主题配色（2026-11-28）

/// 四套配色，全部是「深色下自动变浅」的自适应色 ——
/// 播放页强制深色，如果只给一个固定色，深色背景上的图标会糊掉。
enum AppTheme: String, CaseIterable, Identifiable {
    case graphite, slate, walnut, teal

    var id: String { rawValue }

    var name: String {
        switch self {
        case .graphite: return "石墨黑"
        case .slate:    return "石墨蓝"
        case .walnut:   return "暖棕"
        case .teal:     return "深青"
        }
    }

    var subtitle: String {
        switch self {
        case .graphite: return "黑白配，最克制"
        case .slate:    return "冷调偏蓝，稳重"
        case .walnut:   return "像纸质书，温和"
        case .teal:     return "安静偏绿，不刺眼"
        }
    }

    /// 浅色 / 深色两套 RGB（0-255），交给动态色生成
    var rgb: (light: (Int, Int, Int), dark: (Int, Int, Int)) {
        switch self {
        case .graphite: return ((28, 28, 30),   (242, 242, 247))
        case .slate:    return ((58, 74, 90),   (159, 179, 200))
        case .walnut:   return ((107, 79, 58),  (211, 180, 154))
        case .teal:     return ((47, 93, 90),   (134, 197, 190))
        }
    }

    var color: Color {
        Color(uiColor: UIColor { trait in
            let t = trait.userInterfaceStyle == .dark ? rgb.dark : rgb.light
            return UIColor(red: CGFloat(t.0) / 255, green: CGFloat(t.1) / 255,
                           blue: CGFloat(t.2) / 255, alpha: 1)
        })
    }

    /// 【2026-12-10 新增】压在「主色淡底容器」上的文字/图标色。
    ///
    /// 为什么不能直接用 `color`（accent 本身）：容器是 `accent @ 0.22`，文字又是 accent，
    /// 两者同色相 —— 容器越浓，文字越糊。实测四主题 × 明暗 8 组，
    /// accent 压在自己的淡底上只有 **3.08 ~ 5.25:1**，其中 iOS 蓝浅色模式 **3.08:1 低于 4.5**。
    ///
    /// 修法不是调容器透明度（那会让文字更糊：0.14→3.08，0.22→2.78），而是**把文字拉开**：
    ///   · 浅色模式：按 0.7 倍压暗 → 5.53 ~ 8.56:1 ✓
    ///   · 深色模式：按 1.6 倍提亮 → 4.84 ~ 8.14:1 ✓
    /// 两个系数是按四种主题实测取的最小安全值，不是拍脑袋。
    var onContainer: Color {
        Color(uiColor: UIColor { trait in
            let dark = trait.userInterfaceStyle == .dark
            let t = dark ? rgb.dark : rgb.light
            let k: CGFloat = dark ? 1.6 : 0.7
            return UIColor(red: min(1, CGFloat(t.0) / 255 * k),
                           green: min(1, CGFloat(t.1) / 255 * k),
                           blue: min(1, CGFloat(t.2) / 255 * k),
                           alpha: 1)
        })
    }
}

/// 主题存取：切换后靠 @Published 让根视图重算，子视图跟着刷新
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    private static let key = "appThemeKey"

    @Published var key_: String {
        didSet { UserDefaults.standard.set(key_, forKey: Self.key) }
    }

    init() {
        key_ = UserDefaults.standard.string(forKey: Self.key) ?? AppTheme.graphite.rawValue
    }

    var theme: AppTheme { AppTheme(rawValue: key_) ?? .graphite }
}

/// 全局取色入口。视图里用 `Theme.accent`，不要再写 Color.accentColor ——
/// 那样写死之后用户在设置里换方案是不生效的。
enum Theme {
    static var accent: Color { ThemeStore.shared.theme.color }
    static var current: AppTheme { ThemeStore.shared.theme }
}
