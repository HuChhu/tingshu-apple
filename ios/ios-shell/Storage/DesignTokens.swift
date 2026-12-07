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
        static let titleEmphasized = SwiftUI.Font.system(size: 17, weight: .bold)
        static let captionEmphasized = SwiftUI.Font.system(size: 12, weight: .bold)
        /// 数字对齐（进度、时长、码率）
        static func mono(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .monospaced)
        }
    }

    // MARK: - 间距（M3 8dp 栅格；4 是半格，用于紧凑内边距）

    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 48
    }

    // MARK: - 圆角（M3 shape scale）

    enum Radius {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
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
        static var onSurfaceVariant: SwiftUI.Color { .secondary }
        static var outline: SwiftUI.Color { Color.primary.opacity(0.08) }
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
    }

    // MARK: - 动效（M3 弹簧物理；HIG：动效要有目的、可中断、尊重「减弱动态效果」）

    enum Motion {
        /// 状态切换（播放/暂停、选中）—— 快、几乎无回弹
        static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.9)
        /// 面板出现/消失
        static let smooth = Animation.spring(response: 0.42, dampingFraction: 0.86)
        /// 需要表达「到达」的位移（迷你条展开、卡片入场）
        static let bouncy = Animation.spring(response: 0.5, dampingFraction: 0.72)
        /// 尊重系统「减弱动态效果」：返回 nil 即无动画
        static func adaptive(_ a: Animation) -> Animation? {
            UIAccessibility.isReduceMotionEnabled ? nil : a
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
        static func fill(material: Material = .control) -> LinearGradient {
            LinearGradient(
                colors: [adaptiveWhite(light: 0.22, dark: 0.10),
                         adaptiveWhite(light: 0.04, dark: 0.02),
                         .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 指定配色方案的版本（dsGlass 内部用；预览/快照也可直接指定）。
        static func fill(material: Material, scheme: ColorScheme) -> LinearGradient {
            let dark = scheme == .dark
            return LinearGradient(
                colors: [Color.white.opacity(dark ? 0.10 : 0.22),
                         Color.white.opacity(dark ? 0.02 : 0.04),
                         .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 1pt 菲涅尔描边（规范 2.1 ③）：上亮下暗。
        /// 浅色白 0.55 → 0.08；深色 0.40 → 0.06（暗色下白边过亮会显脏）。
        static func edge(for radius: CGFloat) -> LinearGradient {
            LinearGradient(
                colors: [adaptiveWhite(light: 0.55, dark: 0.40),
                         adaptiveWhite(light: 0.08, dark: 0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// 指定配色方案的描边版本。
        static func edge(for radius: CGFloat, scheme: ColorScheme) -> LinearGradient {
            let dark = scheme == .dark
            return LinearGradient(
                colors: [Color.white.opacity(dark ? 0.40 : 0.55),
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
        static func specular(for radius: CGFloat, scheme: ColorScheme?) -> some View {
            let bright: Color
            if let scheme {
                bright = Color.white.opacity(scheme == .dark ? 0.32 : 0.5)
            } else {
                bright = adaptiveWhite(light: 0.5, dark: 0.32)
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
            /// 主操作 / 搜索框 / Select
            static let lg: CGFloat = 48
        }

        /// 玻璃与玻璃的最小间隙（规范 5）：小于 8 会「融化」在一起。
        static let gap: CGFloat = DS.Space.s

        /// 顶部高光的水平内缩：普通圆角按 r*0.6；胶囊（DS.Radius.full）或大圆角
        /// 的 r*0.6 会变成几千 pt 直接把高光挤没，统一退到 8pt。
        private static func specularInset(_ radius: CGFloat) -> CGFloat {
            radius >= 100 ? DS.Space.s : max(0, radius * 0.6)
        }

        /// 深/浅色自适应的白色透明度（动态 UIColor，跟随系统外观）。
        private static func adaptiveWhite(light: Double, dark: Double) -> Color {
            Color(uiColor: UIColor { traits in
                UIColor.white.withAlphaComponent(traits.userInterfaceStyle == .dark ? dark : light)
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
                        shape.fill(DS.Glass.fill(material: material, scheme: colorScheme))
                    }
                }
                .compositingGroup()
                .overlay {
                    shape.strokeBorder(DS.Glass.edge(for: radius, scheme: colorScheme),
                                       lineWidth: 1)
                }
                .overlay(alignment: .top) {
                    DS.Glass.specular(for: radius, scheme: colorScheme)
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
