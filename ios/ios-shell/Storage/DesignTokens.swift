import SwiftUI
import UIKit

/// 设计令牌（Design Tokens）
///
/// 依据两套规范合并：
/// · **Apple HIG**：默认字号 17pt、最小 11pt；触控热区 ≥44×44pt；
///   避免 Light/Thin 字重；用系统语义色以自动适配深色与高对比。
/// · **Material 3**：8dp 间距栅格；形状圆角分级（4/8/12/16/28/full）；
///   颜色按角色组织（primary / on-primary / container / surface / outline）；
///   色调表面（tonal surface）取代阴影表达层次；动效用弹簧物理而非固定时长。
///
/// 用法：字号走 `DS.Font.*`，间距走 `DS.Space.*`，圆角走 `DS.Radius.*`，
/// 颜色走 `DS.Palette.*`，动效走 `DS.Motion.*`。不要再写 `.font(.system(size: 13))`。
enum DS {

    // MARK: - 字号（HIG 默认 17 / 最小 11；M3 的 5 类 3 级压缩成 iOS 语义档）

    enum Font {
        /// 大标题：页面级主标题（HIG largeTitle 34 → 取 28，贴合中文阅读）
        /// 展示性大数字（倍速读数等），比 display 更大一档
        static let hero = SwiftUI.Font.system(size: 36, weight: .semibold)
        static let display = SwiftUI.Font.system(size: 28, weight: .bold)
        /// 分区标题（HIG title2 22）
        static let headline = SwiftUI.Font.system(size: 22, weight: .semibold)
        /// 卡片/列表组标题（HIG title3 20）
        static let title = SwiftUI.Font.system(size: 17, weight: .semibold)
        /// 正文（HIG body 17 —— 规范默认值）
        static let body = SwiftUI.Font.system(size: 17, weight: .regular)
        /// 次要正文（HIG callout 16）
        static let callout = SwiftUI.Font.system(size: 16, weight: .regular)
        /// 列表副标题 / 说明（HIG subheadline 15）
        static let subheadline = SwiftUI.Font.system(size: 15, weight: .regular)
        /// 辅助信息（HIG footnote 13）
        static let footnote = SwiftUI.Font.system(size: 13, weight: .regular)
        /// 标签 / 角标（HIG caption1 12，不得低于 11）
        static let caption = SwiftUI.Font.system(size: 12, weight: .medium)
        /// 最小可读（HIG minimum 11）
        static let minimum = SwiftUI.Font.system(size: 11, weight: .medium)

        /// 强调版（对应 M3 emphasized）：选中态、主操作、未读
        /// 数字对齐（进度、时长、码率）
        static func mono(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .monospaced)
        }
    }

    // MARK: - 间距（M3 8dp 栅格；4 是半格，用于紧凑内边距）

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        /// 6pt：迷你条与 dock 的间隙（DS.Space.gapBar，原 Layout.miniBarGap）
        static let gapBar: CGFloat = 6
        static let s: CGFloat = 8
        /// 10pt：分区标题与内容间距（DS.Space.gapTitle，原 Layout.titleGap）
        static let gapTitle: CGFloat = 10
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        /// 22pt：分区垂直间距（DS.Space.gapSection，原 Layout.sectionSpacing）
        static let gapSection: CGFloat = 22
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    // MARK: - 圆角（M3 shape scale）

    enum Radius {
        /// 【规范铁律 3 · 同心圆角】外圆角 = 内圆角 + 内边距。
        /// 胶囊/卡片错位十有八九是因为内外各写了一个半径，导致边缘不同心。
        static func concentric(inner: CGFloat, padding: CGFloat) -> CGFloat { inner + padding }

        static let xs: CGFloat = 4
        /// 6pt：列表缩略图（DS.Radius.thumb，原 Layout.radiusThumb）
        static let thumb: CGFloat = 6
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        /// 14pt：迷你条/浮层（DS.Radius.bar，原 Layout.radiusBar）。
        /// 必须保持 14 —— DS 现有 8/12/16/28 没有对应档，不能并到 12/16 改视觉。
        static let bar: CGFloat = 14
        static let l: CGFloat = 16
        static let xl: CGFloat = 28
        static let full: CGFloat = 9999
    }

    // MARK: - 颜色角色（M3 角色模型 + HIG 语义色）

    enum Palette {
        /// 主色：强调填充、可交互文字与图标
        static var primary: SwiftUI.Color { Theme.accent }
        /// 主色上的文字/图标
        static var onPrimary: SwiftUI.Color { .white }
        /// 主色容器：需要突出但不抢戏的填充（FAB、选中胶囊）
        static var primaryContainer: SwiftUI.Color { Theme.accent.opacity(0.14) }
        static var onPrimaryContainer: SwiftUI.Color { Theme.accent }

        /// 表面：卡片、列表行、弹层（HIG 语义色，自动适配深色/高对比）
        static var surface: SwiftUI.Color { Color(uiColor: .secondarySystemGroupedBackground) }
        static var surfaceDim: SwiftUI.Color { Color(uiColor: .systemGroupedBackground) }
        static var surfaceBright: SwiftUI.Color { Color(uiColor: .systemBackground) }

        /// 文字层级
        static var onSurface: SwiftUI.Color { .primary }
        /// 次级文字：**「提高对比度」下自动升到主文字色**（外观默认值不变）。
        /// 用动态 UIColor 而不是视图里加分支 —— 全站 30+ 处引用一次覆盖。
        static var onSurfaceVariant: SwiftUI.Color {
            Color(uiColor: UIColor { traits in
                traits.accessibilityContrast == .high ? .label : .secondaryLabel
            })
        }
        /// 细描边：默认 0.08（与之前完全一致）；提高对比度时 0.22，让卡片/玻璃边界看得见。
        static var outline: SwiftUI.Color {
            Color(uiColor: UIColor { traits in
                UIColor.label.withAlphaComponent(traits.accessibilityContrast == .high ? 0.22 : 0.08)
            })
        }
        /// 骨架屏占位色（原来散落在 Layout.skeletonFill）
        static var skeletonFill: SwiftUI.Color { Color.secondary.opacity(0.12) }
        /// 胶囊/标签底色
        static var pillFill: SwiftUI.Color { Color.secondary.opacity(0.14) }
        /// 压在彩色插画/封面上的文字与图标（永远是白，插画底本身是彩色渐变）
        static var onIllustration: SwiftUI.Color { .white }
        /// 插画层的大号水印图形（半透明白）
        static var watermark: SwiftUI.Color { Color.white.opacity(0.22) }
        /// 压在任意封面上的压暗底（播放量胶囊等）：语义色在深色模式会白底白字，所以固定用黑
        static var scrim: SwiftUI.Color { Color.black.opacity(0.55) }

        /// 状态色（HIG：同一颜色不要表达两种含义）
        static var error: SwiftUI.Color { Color(uiColor: .systemRed) }
        static var success: SwiftUI.Color { Color(uiColor: .systemGreen) }
        static var warning: SwiftUI.Color { Color(uiColor: .systemOrange) }

        // MARK: - 图像层固定色（W2：把 Views 里散落的 Color.x.opacity 收进来）
        //
        // 这一组压在全屏封面/插画上，**语义色在这里不适用**（深色模式下语义色会翻成白底黑字，
        // 压在封面上就糊了），所以固定黑白 + 固定透明度。数值与收敛前逐字一致，外观零变化。

        /// 详情页/播放页海报的投影（大圆角浮起的封面，不是玻璃阴影）
        static var contentShadow: SwiftUI.Color { Color.black.opacity(0.30) }
        /// 专辑页整页背景压暗（封面放大模糊之上那一层）
        static var pageScrim: SwiftUI.Color { Color.black.opacity(0.35) }

        // MARK: - Hero 区（封面模糊背景上）的文字色
        //
        // 为什么需要这一对：专辑页顶部是「封面放大 + 模糊 + 35% 黑遮罩」当背景。
        // 封面本身是深色（例如《遮天》）时，背景整体偏暗，用 onSurface（深色模式外是深字）
        // 就会糊成一片；封面是浅色时反过来。
        // 所以这里给一组**固定为亮色**的文字色，由调用方按封面亮度决定用哪一组 ——
        // 不压暗背景、不改原版观感，只在「背景暗」时把字换亮。
        static var onHeroStrong: SwiftUI.Color { Color.white }
        static var onHeroSoft: SwiftUI.Color { Color.white.opacity(0.78) }
        /// 暗背景上的强调色（主播名等）：用亮一点的品牌色，纯 primary 在深底上会发闷
        static var onHeroAccent: SwiftUI.Color { Color.white.opacity(0.92) }

        /// **亮背景上的固定墨色**。
        ///
        /// 为什么不能用 onSurface：onSurface 跟着**系统深浅色**走，而 hero 区的背景是**封面**。
        /// 「深色模式 + 浅色封面」时，onSurface 是白的，压在浅色模糊封面上 ≈ 1.5:1，直接糊掉。
        /// 所以亮底分支必须用固定墨色，不随系统翻转。
        static var onHeroInverse: SwiftUI.Color { Color(uiColor: UIColor(white: 0.10, alpha: 0.92)) }
        static var onHeroInverseSoft: SwiftUI.Color { Color(uiColor: UIColor(white: 0.16, alpha: 0.78)) }
        /// 播放页背景压暗：比通用 scrim（0.55）更深，保证白色字幕/控件可读
        static var scrimDeep: SwiftUI.Color { Color.black.opacity(0.62) }
        /// 迷你条封面 1pt 描边：让封面从玻璃上分出来（不是玻璃自身的 edge）
        static var coverRing: SwiftUI.Color { Color.white.opacity(0.2) }
        /// 主播头像 1pt 描边（值 0.25，与原来 AnchorProfilePage 内联值一致）
        static var avatarRing: SwiftUI.Color { Color.white.opacity(0.25) }
        /// dock 中间唱片：播放中=0.55 暗角，暂停=0.85（更暗，提示未播放）
        static func discVeil(dimmed: Bool) -> SwiftUI.Color {
            Color.black.opacity(dimmed ? 0.55 : 0.85)
        }
        /// dock 唱片外圈 3pt 白环（进度环的底座）
        static var discRing: SwiftUI.Color { Color.white.opacity(0.9) }
        /// 「已完结」胶囊底（绿 0.15）
        static var successSoft: SwiftUI.Color { Color.green.opacity(0.15) }
        /// 「连载中」胶囊底（橙 0.15）
        static var warningSoft: SwiftUI.Color { Color.orange.opacity(0.15) }
        /// 「近似参数」提示文字（橙 0.85）
        static var warningStrong: SwiftUI.Color { Color.orange.opacity(0.85) }
    }

    // MARK: - 触觉（2026-12-09 新增）

    // 审计发现：全仓 0 处触觉反馈 —— 没有 UIImpactFeedbackGenerator、没有 sensoryFeedback。
    // 这是「操作手感」里唯一完全空白的一项，也是 130 个术语里最划算的一条：
    // 改动只是加 modifier，不动任何布局。

    // 为什么用声明式 sensoryFeedback（iOS 17.0+）而不是手写 generator：
    //   · 由 SwiftUI 管理生命周期，不用 alloc/prepare/release；
    //   · 自带「同一时刻只触发一次」的节流，连点不会连震；
    //   · 系统设置里关掉触感时自动静音，不用自己判断。

    // 用法：sensoryFeedback(DS.Haptic.select, trigger: someValue)
    // 铁律：每个用户动作最多 1 次，动画中途不触发。
    enum Haptic {
        /// 切换 tab、选中筛选项 —— 最轻的一下「哒」
        static let select = SensoryFeedback.selection
        /// 轻：透镜落位、chip 吸附
        static let light = SensoryFeedback.impact(weight: .light, intensity: 0.7)
        /// 中：播放/暂停、下载入队
        static let medium = SensoryFeedback.impact(weight: .medium)
        /// 警告：滑动删除确认、不可逆操作
        static let warning = SensoryFeedback.warning
        /// 成功：下载完成、定时结束
        static let success = SensoryFeedback.success
    }

    // MARK: - 动效（M3 弹簧物理；HIG：动效要有目的、可中断、尊重「减弱动态效果」）

    enum Motion {
        /// 状态切换（播放/暂停、选中）—— 快、几乎无回弹
        static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.9)
        /// 面板出现/消失
        static let smooth = Animation.spring(response: 0.42, dampingFraction: 0.86)

        // MARK: - 连续性动效（参考 WoYun520/continuity-craft 规范 1.7 / 2.1 / 5.1）

        /// 【1.7 弹性共享 Tab 胶囊】前缘先走：阻尼低、带过冲，位移落在目标上会「咬一口再回弹」。
        /// 用于选中胶囊的**前缘**（正向位移那一侧）。
        static let capsuleLead = Animation.spring(response: 0.30, dampingFraction: 0.72)
        /// 【1.7】后缘跟进：比前缘慢约 40%，于是途中胶囊被水平拉伸、高度被压缩约 15%。
        static let capsuleTrail = Animation.spring(response: 0.44, dampingFraction: 0.84)
        /// 【2.1 自适应容器】抽屉 / 灵动岛式面板在展开收起时呼吸宽高与圆角。
        static let islandBreathe = Animation.spring(response: 0.38, dampingFraction: 0.80)
        /// 【1.3 迷你条景深展开】底层页面缩到 0.94 并压暗时用的慢速内收。
        static let depthIn = Animation.spring(response: 0.52, dampingFraction: 0.88)

        /// 【规范铁律 1】系统开启「减弱动态效果」时**不要硬切**：
        /// 统一降级为 150ms 淡入淡出（旧规范返回 nil = 瞬变，观感更差）。
        static let reduced = Animation.easeInOut(duration: 0.15)

        /// 需要表达「到达」的位移（迷你条展开、卡片入场）。
        /// 降级为目标淡入淡出而不是无动画。
        static func adaptive(_ a: Animation) -> Animation? {
            UIAccessibility.isReduceMotionEnabled ? reduced : a
        }

        /// 给「必须返回非可选」的调用点用（如 withAnimation(_:) 的直传）。
        static func adaptiveNonNil(_ a: Animation) -> Animation {
            UIAccessibility.isReduceMotionEnabled ? reduced : a
        }
    }

    // MARK: - 触控

    /// HIG：可点击元素热区至少 44×44pt
    static let hitTarget: CGFloat = 44

    // MARK: - 液态玻璃（docs/LIQUID-GLASS-SPEC.md · 全 App 玻璃唯一来源）

    /// 玻璃材质与光学几何令牌。
    ///
    /// 规范要点（详见 docs/LIQUID-GLASS-SPEC.md）：
    /// · 玻璃是「有厚度的光学元件」：底材质 + 内部散射渐变 + 菲涅尔描边 + 顶部高光弧线 + 双层阴影；
    /// · 只用于 L1 控件 / L2 容器，不要给列表行/卡片加玻璃（L0 永远不加）；
    /// · 同心圆角 outer = inner + padding；一行一高（32/40/48），玻璃间隙 ≥ 8；
    /// · 颜色全部自适应深色模式：底色/描边/高光各有一套暗色透明度。
    enum Glass {

        /// 【规范 1.3 景深压暗】进全屏播放页时底层页面「退后一层」的黑场浓度 = 30%。
        ///
        /// **实现方式很重要**：必须用「盖一层遮罩」而不是给内容加 `.opacity(0.85)`。
        /// 给内容加透明度会让它透出根背景，看起来像蒙了一层灰雾（这也是旧注释抱怨
        /// 「0.7 会把列表压成灰雾」的真正原因 —— 问题不在数值，在方式）；
        /// 盖遮罩才是真正的压暗，且不损失内容自身的对比度。
        static let depthDim: Double = 0.30

        /// 三层材质（Z 轴纪律）：
        /// · control  = L1 控件（按钮 / chip / Tab / 筛选条）
        /// · container = L2 容器（迷你条 / dock / 弹层）
        /// · elevated  = L2 强（需要更重存在的弹层）
        enum Material: CaseIterable {
            case control
            case container
            case elevated

            /// 对应 SwiftUI Material（系统材质自带深色模式适配）
            var swiftUI: SwiftUI.Material {
                switch self {
                case .control: return .ultraThinMaterial
                case .container: return .regularMaterial
                case .elevated: return .thickMaterial
                }
            }
        }

        /// 底材质模糊。例：DS.Glass.blur(.container)
        static func blur(_ material: Material = .control) -> SwiftUI.Material {
            material.swiftUI
        }

        /// 玻璃内散射渐变（规范 2.1）：顶部白色高光 → 中部极淡 → 底部透明。
        /// 浅色白 0.22/0.04；深色降到 0.10/0.02（动态色，静态 API 也能跟着系统模式变）。
        /// **提高对比度**：散射降到 0.10/0.06 —— 玻璃更「实」，不再是一层灰白蒙版。
        static func fill(material: Material = .control) -> LinearGradient {
            LinearGradient(
                colors: [adaptiveWhite(light: 0.22, dark: 0.10, highLight: 0.10, highDark: 0.06),
                         adaptiveWhite(light: 0.04, dark: 0.02, highLight: 0.02, highDark: 0.01),
                         .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 指定配色方案的版本（dsGlass 内部用；预览/快照也可直接指定）。
        /// contrast 默认 .standard：不传时与旧实现逐字等价（外观零变化）。
        static func fill(material: Material, scheme: ColorScheme,
                         contrast: ColorSchemeContrast = .standard) -> LinearGradient {
            let dark = scheme == .dark
            let high = contrast == .increased
            let top: Double = high ? (dark ? 0.06 : 0.10) : (dark ? 0.10 : 0.22)
            let mid: Double = high ? (dark ? 0.01 : 0.02) : (dark ? 0.02 : 0.04)
            return LinearGradient(
                colors: [Color.white.opacity(top),
                         Color.white.opacity(mid),
                         .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 1pt 菲涅尔描边（规范 2.1 ③）：上亮下暗。
        /// 浅色白 0.55 → 0.08；深色 0.40 → 0.06（暗色下白边过亮会显脏）。
        /// **提高对比度**：上沿 0.55→0.80（暗色 0.40→0.60），下沿不动 —— 边界更硬，默认外观不变。
        static func edge(for radius: CGFloat) -> LinearGradient {
            LinearGradient(
                colors: [adaptiveWhite(light: 0.55, dark: 0.40, highLight: 0.80, highDark: 0.60),
                         adaptiveWhite(light: 0.08, dark: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 指定配色方案的描边版本。contrast 默认 .standard：不传时与旧实现逐字等价。
        static func edge(for radius: CGFloat, scheme: ColorScheme,
                         contrast: ColorSchemeContrast = .standard) -> LinearGradient {
            let dark = scheme == .dark
            let high = contrast == .increased
            let top: Double = high ? (dark ? 0.60 : 0.80) : (dark ? 0.40 : 0.55)
            return LinearGradient(
                colors: [Color.white.opacity(top),
                         Color.white.opacity(dark ? 0.06 : 0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 顶部 1pt 高光弧线（规范 2.2）：液态感的来源。
        /// Capsule + 水平内缩 r*0.6，避免顶到圆角切点；offset y 1 让它贴在玻璃上沿内侧。
        static func specular(for radius: CGFloat) -> some View {
            specular(for: radius, scheme: nil)
        }

        /// 指定配色方案的高光版本（dsGlass 内部用）。
        /// **提高对比度**：0.5→0.65（暗色 0.32→0.45）；默认 .standard 与旧值逐字一致。
        static func specular(for radius: CGFloat, scheme: ColorScheme?,
                             contrast: ColorSchemeContrast = .standard) -> some View {
            let bright: Color
            let high = contrast == .increased
            if let scheme {
                let dark = scheme == .dark
                let a: Double = high ? (dark ? 0.45 : 0.65) : (dark ? 0.32 : 0.5)
                bright = Color.white.opacity(a)
            } else {
                // 没传 scheme 的调用点（分类页 chip / 分段托底）读不到环境：
                // 直接用动态色，让 traits 自己决定是否处于「提高对比度」。
                bright = adaptiveWhite(light: 0.5, dark: 0.32, highLight: 0.65, highDark: 0.45)
            }
            return Capsule(style: .continuous)
                .fill(bright)
                .frame(height: 1)
                .padding(.horizontal, specularInset(radius))
                .blur(radius: 0.5)
                .offset(y: 1)
                .allowsHitTesting(false)
        }

        /// 双层阴影的一条（规范 2.3）。
        /// 不要用 Color.gray.opacity(...) 当边框，也不要只给一层阴影。
        struct ShadowSpec {
            let color: Color
            let radius: CGFloat
            let y: CGFloat
        }

        /// 双层阴影（规范 2.3）：主投影 + 接触阴影。
        /// dsGlass 会两条一起套；需要自定义位置时可自己取用。
        static func shadow() -> (main: ShadowSpec, contact: ShadowSpec) {
            (main: ShadowSpec(color: .black.opacity(0.18), radius: 12, y: 6),
             contact: ShadowSpec(color: .black.opacity(0.08), radius: 2, y: 1))
        }

        /// 同心圆角（规范 3）：outerRadius = innerRadius + padding。
        /// 传容器外圆角与内边距，得到内层控件圆角：
        /// DS.Glass.radius(for: DS.Radius.xl, padding: DS.Space.s) == 20。
        static func radius(for containerRadius: CGFloat,
                           padding: CGFloat = DS.Space.s) -> CGFloat {
            max(0, containerRadius - padding)
        }

        /// 行高常量（规范 4）：同一行只能用一个高度，禁止 32/40/48 混排。
        enum Row {
            /// 内联 chip / 小按钮
            static let compact: CGFloat = 32
            /// 常规按钮 / Tab / 工具条（默认）
            static let md: CGFloat = 40
        }

        /// 玻璃与玻璃的最小间隙（规范 5）：小于 8 会「融化」在一起。

        /// 顶部高光的水平内缩：普通圆角按 r*0.6；胶囊（DS.Radius.full）或大圆角
        /// 的 r*0.6 会变成几千 pt 直接把高光挤没，统一退到 8pt。
        private static func specularInset(_ radius: CGFloat) -> CGFloat {
            // 【保持 0.6】Y1 曾把它改成 0.35 让实验玻璃边缘更锐利，
            // 但这是**全局令牌**，会影响全部 11 处 dsGlass 控件（chip/按钮/工具条/搜索框…），
            // 那些地方的高光会突然变长、贴边，属于用户没要求的视觉变更。
            // 已回退到 0.6；实验玻璃的锐利度靠 shader 里的 pow(edge, 2.2) 实现，不靠这个。
            radius >= 100 ? DS.Space.s : max(0, radius * 0.6)
        }

        /// 深/浅色自适应的白色透明度（动态 UIColor，跟随系统外观）。
        private static func adaptiveWhite(light: Double, dark: Double) -> Color {
            Color(uiColor: UIColor { traits in
                UIColor.white.withAlphaComponent(traits.userInterfaceStyle == .dark ? dark : light)
            })
        }

        /// 同上，外加「提高对比度」档（traits.accessibilityContrast == .high）。
        /// 不传 high* 时退回 light/dark —— 默认外观与旧实现逐字一致。
        private static func adaptiveWhite(light: Double, dark: Double,
                                          highLight: Double, highDark: Double) -> Color {
            Color(uiColor: UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                if traits.accessibilityContrast == .high {
                    return UIColor.white.withAlphaComponent(isDark ? highDark : highLight)
                }
                return UIColor.white.withAlphaComponent(isDark ? dark : light)
            })
        }
    }
}

// MARK: - 便捷修饰符

extension View {
    /// 卡片容器：色调表面 + 细描边（M3 用色调而非阴影表达层次）
    func dsCard(radius: CGFloat = DS.Radius.l) -> some View {
        self
            .background(DS.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(DS.Palette.outline, lineWidth: 0.5)
            )
    }

    /// 胶囊标签
    func dsChip(selected: Bool = false) -> some View {
        self
            .font(DS.Font.caption)
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.xs)
            .background(selected ? DS.Palette.primary : DS.Palette.primaryContainer)
            .foregroundStyle(selected ? DS.Palette.onPrimary : DS.Palette.onPrimaryContainer)
            .clipShape(Capsule())
    }

    /// 保证 44pt 热区（HIG）
    func dsHitTarget() -> some View {
        frame(minWidth: DS.hitTarget, minHeight: DS.hitTarget)
            .contentShape(Rectangle())
    }
}
// MARK: - 液态玻璃修饰符

/// 一次性套齐液态玻璃：底材质 + 内散射 + 菲涅尔描边 + 顶部高光 + 双层阴影。
/// 玻璃的唯一渲染入口；页面不要自己拼 material/gradient/stroke/shadow。
struct DSGlassModifier: ViewModifier {
    let material: DS.Glass.Material
    let radius: CGFloat
    /// 可选色调叠加（tinted 玻璃，如播放键）。默认 nil = 纯玻璃，不影响既有调用点。
    let tint: Color?
    @Environment(\.colorScheme) private var colorScheme
    /// 【S4】「降低透明度」：默认玻璃不能只靠系统 Material —— dsGlass 自绘的散射/描边仍在，
    /// 这里直接换成不透明语义底，保证文字/图标不糊在背景上（与实验玻璃的降级一致）。
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// 【W2】「提高对比度」（设置→辅助功能→显示与文字大小→提高对比度）：
    /// 只影响玻璃的光学参数（描边更硬、散射更实、高光更亮），默认 .standard 外观逐字不变。
    @Environment(\.colorSchemeContrast) private var colorContrast

    init(material: DS.Glass.Material, radius: CGFloat, tint: Color? = nil) {
        self.material = material
        self.radius = radius
        self.tint = tint
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    func body(content: Content) -> some View {
        let shadows = DS.Glass.shadow()
        return content
            .background {
                ZStack {
                    if reduceTransparency {
                        // 降透明度：不透明语义底 + 可选 tint；不再叠材质/散射渐变
                        shape.fill(DS.Palette.surface)
                        if let tint { shape.fill(tint) }
                    } else {
                        shape.fill(DS.Glass.blur(material))
                        // 色调层夹在材质与内散射之间：tinted 玻璃（默认 nil 时等同原实现）
                        if let tint { shape.fill(tint) }
                        shape.fill(DS.Glass.fill(material: material, scheme: colorScheme,
                                                 contrast: colorContrast))
                    }
                }
                .compositingGroup()
                .overlay {
                    shape.strokeBorder(DS.Glass.edge(for: radius, scheme: colorScheme,
                                                       contrast: colorContrast),
                                       lineWidth: 1)
                }
                .overlay(alignment: .top) {
                    DS.Glass.specular(for: radius, scheme: colorScheme, contrast: colorContrast)
                }
                .shadow(color: shadows.main.color, radius: shadows.main.radius, y: shadows.main.y)
                .shadow(color: shadows.contact.color, radius: shadows.contact.radius, y: shadows.contact.y)
            }
    }
}

extension View {
    /// 液态玻璃（全 App 唯一入口）。材质见 DS.Glass.Material，圆角走 DS.Radius。
    /// 例：Text("播放").padding(.horizontal, DS.Space.l).frame(height: DS.Glass.Row.md).dsGlass(.control)
    func dsGlass(_ material: DS.Glass.Material = .control,
                 radius: CGFloat = DS.Radius.l,
                 tint: Color? = nil) -> some View {
        modifier(DSGlassModifier(material: material, radius: radius, tint: tint))
    }

    /// 带标签的等价写法，方便阅读：dsGlass(material: .container, radius: DS.Radius.xl)
    func dsGlass(material: DS.Glass.Material,
                 radius: CGFloat = DS.Radius.l,
                 tint: Color? = nil) -> some View {
        dsGlass(material, radius: radius, tint: tint)
    }
}
