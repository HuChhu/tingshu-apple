import SwiftUI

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
