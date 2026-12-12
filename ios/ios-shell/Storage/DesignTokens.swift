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
        // 【2026-12-09 字号阶梯重排：10 档 → 7 档】
        //
        // 问题（实测）：原阶梯 11/12/13/15/16/17/17/22/28/36 里，
        //   · 12→13 = 1.08、15→16 = 1.07、16→17 = 1.06、17→17 = 1.00
        // 人眼在小字号要分辨差异需要 **≥1.2**（视网膜分辨极限 + 6 英寸屏观看距离），
        // 所以这 4 组等于同一档 —— **10 个档位实际只有 6 个可感知**，白占 4 个名字。
        //
        // 重排为 11 / 13 / 15 / 18 / 22 / 28 / 36，相邻比 1.18 / 1.15 / 1.20 / 1.22 / 1.27 / 1.29，
        // **全部 ≥1.15**，每一档都能被眼睛区分。
        //
        // 迁移成本：**只改这个文件的数值，0 个调用点要动**（235 处都读令牌）。
        // 唯一被删的 callout(16) 只有 1 处使用，已改 subheadline。

        // 【2026-12-09 接上 Dynamic Type —— 这是唯一一个无障碍硬失败项】
        //
        // 审计发现：DS.Font 的 9 档**全部**是 Font.system(size:) 固定值，被 232 处使用；
        // @ScaledMetric 0 处。而同一页里还有 186 处用 SwiftUI 语义字体（.caption/.title3…），
        // 那些**会**跟随系统字号放大。
        // 结果：用户把系统字号调大时，一个页面里**一半字变大、一半不变** ——
        // 不是「不放大」，是「放大得不一致」，比完全不放大更难看。
        //
        // 现在全部换成语义字体：既拿到 Dynamic Type，又保持档位关系。
        // 尺寸变化（Apple 语义字体的默认值）：body 18→17、title 18→17、hero 36→34、caption 13→13。
        // 17pt 正是 HIG 的 body 基准值，比 18 更标准。
        //
        // 代价：63 处 lineLimit(1) 在大字号下会截断。这是支持 Dynamic Type 的必然代价，
        // 后续按「标题放开 2 行 / chrome 夹到 AX3」分批处理，但不能因此不接。

        /// 展示性大数字（倍速读数、超大标题）
        static let hero = SwiftUI.Font.largeTitle.weight(.semibold)
        /// 页面级主标题
        static let display = SwiftUI.Font.title.weight(.bold)
        /// 分区标题
        static let headline = SwiftUI.Font.title2.weight(.semibold)
        /// 卡片/列表组标题（与 body 同号、靠字重区分：semibold vs regular）
        static let title = SwiftUI.Font.body.weight(.semibold)
        /// 正文
        static let body = SwiftUI.Font.body
        /// 列表副标题 / 说明
        static let subheadline = SwiftUI.Font.subheadline
        /// 辅助信息
        static let footnote = SwiftUI.Font.footnote
        /// 标签 / 角标（与 footnote 同号，靠字重区分）
        static let caption = SwiftUI.Font.footnote.weight(.medium)
        /// 最小可读
        static let minimum = SwiftUI.Font.caption2.weight(.medium)

        /// 强调版（对应 M3 emphasized）：选中态、主操作、未读
        /// 数字对齐（进度、时长、码率）
        static func mono(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .monospaced)
        }
    }

    // MARK: - 间距（M3 8dp 栅格；4 是半格，用于紧凑内边距）

    // 【2026-12-09 间距重排：11 档 → 8 档】
    //
    // 问题（实测）：原阶梯 2/4/6/8/10/12/16/22/24/32/48 里，
    //   · 22 与 24 比值 **1.09** —— 两档肉眼几乎一样，等于同一档占了两名字；
    //   · 6 与 8、10 与 12 也一样挤（1.33 / 1.20，勉强）；
    //   · 低端 2/4/6 是等差（+2），高端却是等比 —— 节奏在两段之间断掉。
    //
    // 重排为 2 / 4 / 8 / 12 / 16 / 24 / 32 / 48（末档之后每档 ≥1.33）。
    // 2 保留为「发丝级」（分隔线、1px 级微调），其余全部落在 4pt 网格上。
    enum Space {
        /// 发丝级：分隔线、光学微调。不参与常规布局节奏。
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        /// 紧凑间隙（原 6pt，并入 4）
        static let gapBar: CGFloat = 4
        static let s: CGFloat = 8
        /// 分区标题与内容间距（原 10pt，并入 8）
        static let gapTitle: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        /// 分区垂直间距（原 22pt，并入 24）
        static let gapSection: CGFloat = 24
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
        /// 主色容器：accent 的淡底（chip / 高亮行 / 凹槽）。
        ///
        /// 【2026-12-10 对比度复核】0.14 → 0.22。实测（sRGB 合成 + WCAG 相对亮度，
        /// 底色取 surface = 纯白/纯黑，四种主题 × 两种模式共 8 组）：
        ///
        ///   α=0.14：onPrimaryContainer(=accent) 压在合成底上 → 5.98 ~ 12.77:1
        ///   α=0.22：同上 → 5.25 ~ 10.71:1（最差仍是 teal 浅色 5.25）
        ///
        /// 也就是说**文字这一对从来都过 4.5:1**；0.22 让容器本身与 surface 的明度差
        /// 从 ΔL≈0.05 提到 ≈0.08，容器能被看见，同时文字对比仍 ≥5.2。
        /// 报障里说的 3.1:1 在「accent 文字 × 纯 surface 容器」这条路径上复现不出来；
        /// 最接近的复现是**玻璃 tint 路径**（MiniPlayerBar:136 / BottomDock:428 把本令牌当
        /// dsGlass tint 传入），那里底色是模糊封面而不是 surface —— 这条要单独治（见报告）。
        static var primaryContainer: SwiftUI.Color { Theme.accent.opacity(0.22) }
        /// 【2026-12-10】原本是 `Theme.accent`（和容器同色相），实测压在 primaryContainer 上
        /// 只有 3.08~5.25:1，iOS 蓝浅色模式 3.08:1 低于 WCAG 正文 4.5。
        /// 改用 `ThemeStore.shared.theme.onContainer`：浅色压暗 0.7 倍、深色提亮 1.6 倍，
        /// 四主题 × 明暗 8 组全部 ≥4.84:1。推导过程见 Layout.swift 的 `onContainer`。
        static var onPrimaryContainer: SwiftUI.Color { ThemeStore.shared.theme.onContainer }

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
        /// 【P2-12 2026-12-11】裸 `.secondary` → onSurfaceVariant：默认同为 secondaryLabel，
        /// 「提高对比度」下自动升到 label（与全站次级文字同一条路径）。
        static var skeletonFill: SwiftUI.Color { onSurfaceVariant.opacity(0.12) }
        /// 胶囊/标签底色
        static var pillFill: SwiftUI.Color { onSurfaceVariant.opacity(0.14) }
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
        // 【2026-12-09 按 Liquid Glass 规范改轻】原 0.30。
        // 规范：Soft contact shadow 0 10 30 at 12% black。
        // 这是内容层投影（封面、海报），比玻璃的接触阴影可以稍重，
        // 但 0.30 是 12% 的 2.5 倍 —— 和刚调轻的 Glass.shadow 并排时会显得「一个轻一个重」。
        // 取 0.12 与玻璃统一；靠半径而不是浓度表达层次。
        static var contentShadow: SwiftUI.Color { Color.black.opacity(0.12) }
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
        // 【2026-12-09 收进 200–300ms】原 0.28 → 稳态 194ms，低于下限 6ms。
        // 依据 @SmmQian 动效五法则第 1 条「统一 200–300ms 缓动」（X-合集:152-161）。
        // 0.29 → 201ms，刚好进窗口。
        static let snappy = Animation.spring(response: 0.29, dampingFraction: 0.9)
        /// 面板出现/消失
        // 【2026-12-09】原 0.42 → 304ms，超上限 4ms。改 0.41 → 297ms。
        static let smooth = Animation.spring(response: 0.41, dampingFraction: 0.86)

        // MARK: - 连续性动效（参考 WoYun520/continuity-craft 规范 1.7 / 2.1 / 5.1）

        /// 【1.7 弹性共享 Tab 胶囊】前缘先走：阻尼低、带过冲，位移落在目标上会「咬一口再回弹」。
        /// 用于选中胶囊的**前缘**（正向位移那一侧）。
        /// **唯一带明显过冲的令牌** —— 删掉它，整个「弹性语言」就没了。
        /// 【2026-12-09 压到规范线内】原 0.72 → 过冲 3.84%，而规范写着 Overshoot at most 3%。
        /// 提阻尼到 0.751 → 过冲 2.84%（留 0.16pp 余量，浮点不会破线），稳态 232ms（比原来还快 27ms）。
        /// 不用 0.745：那正好是 3.00%，浮点误差会让它偶尔显示 3.01%。
        static let capsuleLead = Animation.spring(response: 0.30, dampingFraction: 0.751)
        // 【2026-12-09 弹簧收敛 7 → 5】
        // 实测（由 response/dampingFraction 反推）：capsuleTrail 326ms / islandBreathe 296ms /
        // smooth 304ms。按时间知觉的韦伯分数（~8% 可辨阈）：
        //   · 296 vs 304 = 差 2.7% —— 不可辨，纯粹是同一档换了名字
        //   · 326 vs 304 = 差 7.3% —— 卡在阈值上，且它从不与 capsuleLead 同时刻配对，看不出「拉伸」
        // 两条都是「多一个名字，不多一分手感」，删掉，调用点映射到 smooth。
        // 保留 capsuleLead（唯一 3.84% 过冲）和 depthIn（FLIP 三层的最慢层，删了三层速度差塌成一层）。
        /// 【1.3 迷你条景深展开】底层页面缩到 0.94 并压暗时用的慢速内收。
        // 【2026-12-09】原 0.52 → 368ms，超上限 68ms。改 0.42 → 297ms。
        // 原来靠「更慢」表达景深层次；现在改成靠 delay（FLIP 三层依次启动），
        // 而不是靠时长 —— 时长拉出窗口会让整页观感「拖沓」。
        static let depthIn = Animation.spring(response: 0.42, dampingFraction: 0.88)

        /// 【规范铁律 1】系统开启「减弱动态效果」时**不要硬切**：
        /// 统一降级为 150ms 淡入淡出（旧规范返回 nil = 瞬变，观感更差）。
        static let reduced = Animation.easeInOut(duration: 0.15)

        /// 【2026-12-09 取自 scrolltide.co 实测】
        /// 那个站全站只用了**一条**缓动曲线：cubic-bezier(0.22, 1, 0.36, 1)，
        /// 时长只有 300 / 500 / 700 三档（Tailwind duration-300/500/700，无自定义值）。
        ///
        /// 这条曲线的特征：起步极快（0.22 就完成了 x 轴的大半）、尾部极慢地贴住 1，
        /// 视觉上是「唰一下到位、最后轻轻贴上去」—— 这正是我们希望非弹簧类转场（淡入、位移）
        /// 拥有的手感，而且它比 easeOut 更「有终点感」。
        ///
        /// 用在哪：不能用弹簧的场合（颜色渐变、透明度、渐变带）。
        /// 能弹的（位移、缩放、形变）继续用 DS.Motion 里的弹簧，不要混。
        static func curve(_ duration: Double = 0.5) -> Animation {
            .timingCurve(0.22, 1, 0.36, 1, duration: duration)
        }
        /// 标准档（500ms）：大面积淡入、渐变带
        // 【2026-12-09】原 0.50 → 500ms，超上限 200ms。改 300ms（窗口上沿）。
        static let curveBase = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.30)
        /// 短档（300ms）：小面积颜色/透明度变化。
        /// 【R6】与 `curveBase` 同源同值 —— 直接引用同一常量，不再维护两份完全相同的曲线。
        /// 保留这个名字是因为全仓 8 处调用点读的是「短档」语义，改名只会制造无意义 diff。
        static let curveShort = curveBase

        // MARK: - 速度连续性（2026-12-09 新增）

        // 全仓此前 predictedEndTranslation / initialVelocity / interpolatingSpring 都是 0 命中，
        // 所有手势（左滑删除、dock 拖动）松手后都用固定曲线回到位，手指甩得再快也一样 ——
        // 手感像「塑料」，因为动画没有继承手的初速度。
        //
        // 参数推导（不是拍脑袋）：
        //   · stiffness 320 → ω₀ = √320 = 17.89 rad/s → response = 2π/ω₀ ≈ 0.351s
        //   · damping 28 → ζ = 28 / (2√320) = 0.783 → 过冲 e^(−πζ/√(1−ζ²)) ≈ 1.93%
        //   · 1.93% 过冲是「有一点点回弹但不显得轻浮」的甜点区（<1% 像缓出、>4% 像玩具）
        //
        // initialVelocity 是**归一化倍数/秒**（不是 pt/s），所以要除本次位移：
        //   v = (predictedEndTranslation - translation) / 本次位移 / dt
        // 上限 3.0：再高会甩出可视区。
        static func velSpring(initialVelocity v: Double) -> Animation {
            .interpolatingSpring(stiffness: 320, damping: 28,
                                 initialVelocity: min(3.0, max(0, v)))
        }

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
                // 【2026-12-09 收进规范区间】浅色 0.22 → 0.16。
                // 规范：Light frosting and 10-16% white tint。0.22 超上限 6 个点，
                // 表现为浅色模式下玻璃「发灰、发白蒙蒙」，看不出是透镜。
                colors: [adaptiveWhite(light: 0.16, dark: 0.10, highLight: 0.10, highDark: 0.06),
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
            // 【2026-12-09 修正上一版漏改】这是 dsGlass 实际调用的重载（带 scheme），
            // 上一版只改了不带 scheme 的那个 fill(material:)，把 0.22 改成了 0.16 ——
            // 但主渲染路径走的是这里，所以浅色模式实际仍是 0.22，改动没生效。
            // 现在统一：浅色 0.16（规范 10-16% 的上沿）、深色 0.10、高对比度各降一档。
            let top: Double = high ? (dark ? 0.06 : 0.08) : (dark ? 0.10 : 0.16)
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
            // 【2026-12-09 按 Liquid Glass 规范改轻】规范：Soft contact shadow 0 10 30 at 12% black.
            // CSS 0 10px 30px rgba(0,0,0,.12) → SwiftUI：opacity 0.12、radius = 30/2 = 15、y = 10。
            // （SwiftUI 的 radius 只有 CSS blur 的一半，这是两套 API 的定义差异）
            // 原来 0.18/12/6 又黑又紧，是「投影」不是「接触阴影」，
            // 所以玻璃看起来像浮在页面上方的贴纸，而不是压在背景上。
            // 一处改动，全部 dsGlass 调用点（2026-12-11 实测 15 处）受益。
            (main: ShadowSpec(color: .black.opacity(0.12), radius: 15, y: 10),
             contact: ShadowSpec(color: .black.opacity(0.06), radius: 2, y: 1))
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
            // 但这是**全局令牌**，会影响全部 dsGlass 控件（chip/按钮/工具条/搜索框…，2026-12-11 实测 15 处调用点），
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

// MARK: - 滚动入场（Scroll Reveal · 语料 §7）

/// 进视口时淡入 + 上移 16pt，同类按 index 轻微错峰。
///
/// 参数（语料 §7：16px、400–600ms、同类错峰 30–80ms、减弱动态取消位移）：
/// · 位移 16pt；时长 **0.42s**，走 `DS.Motion.curve(0.42)` —— 和 `curveBase` 是同一根
///   cubic-bezier(0.22,1,0.36,1)，只是 `curveBase` 已被收到 0.30s（低于 400ms 下限），
///   所以这里用工厂的时长参数，**不新增令牌、不动令牌数值**。
/// · 错峰 `min(index, 6) × 0.04s`（每档 40ms，末位封顶 0.24s）。
/// · 减弱动态：位移置 0、延迟置 0，动画降级为 `DS.Motion.reduced`（150ms 淡入淡出）——
///   即「不位移、不延迟，只留极短淡入」。
/// · 只动 opacity / offset。offset 是渲染变换，不参与布局：LazyVStack 的测量与回收、
///   滚动位置、`.id(model.batch)` 换身份、下拉刷新都不受影响。
/// · **同一个 key 只入场一次**（`DSRevealMemo`）：滚出回收再滚回来直接呈现，不重复淡入；
///   换一批时 section.id 没变，也不会叠在 batch 的 crossfade 上再演一遍。
struct DSRevealModifier: ViewModifier {
    let index: Int
    /// 分组的稳定身份（HomeView 用 section.id）。
    /// 没有它的话，LazyVStack 把滚出屏幕的分组回收后，再滚回来 `@State` 重置 → **每次进出都淡入一次**，
    /// 快速上下滑就是一片闪烁。用进程内一张「已入场」表，保证每个分组一辈子只入场一次。
    let key: String

    /// 读环境值而不是 `UIAccessibility.isReduceMotionEnabled` 静态值：系统里改开关，这里当轮重算。
    /// （实际降级曲线仍走 `DS.Motion.adaptiveNonNil`，两处口径一致。）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    // 参数只在这里出现一次；是实例常量而非 `static let`，不参与令牌表、不触发死令牌检查。
    private let rise: CGFloat = 16
    private let duration: Double = 0.42
    private let stagger: Double = 0.04
    private let staggerCap = 6

    init(index: Int, key: String) {
        self.index = index
        self.key = key
    }

    private var delay: Double {
        reduceMotion ? 0 : Double(min(max(index, 0), staggerCap)) * stagger
    }

    /// 减弱动态下连初态都不位移，避免「先错位 16pt 再归位」的瞬跳。
    private var offsetY: CGFloat {
        (reduceMotion || shown) ? 0 : rise
    }

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: offsetY)
            .onAppear {
                guard !shown else { return }
                // 见过就不再做入场动画：直接呈现（回收后滚回来不会二次淡入）
                guard DSRevealMemo.shared.firstTime(key) else {
                    shown = true
                    return
                }
                if reduceMotion {
                    withAnimation(DS.Motion.reduced) { shown = true }
                } else {
                    let settle = DS.Motion.adaptiveNonNil(DS.Motion.curve(duration))
                    withAnimation(settle.delay(delay)) { shown = true }
                }
            }
    }
}

/// 骨架呼吸：0.55 ↔ 1.0 的透明度循环。
/// 用 `@State + repeatForever` 而不是 TimelineView：骨架只在加载期存在，重复动画随视图移除一起停。
struct DSSkeletonPulseModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 1 : (dim ? 0.55 : 1))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
                    dim = true
                }
            }
    }
}

/// 进程内「这个分组已经入过场」的记录。只增不删（一屏几十个 key，量级可忽略）。
/// 用 NSLock 而不是 actor：onAppear 里直接同步调用，避免为了一个 Set 引入 async 时序。
private final class DSRevealMemo {
    static let shared = DSRevealMemo()
    private let lock = NSLock()
    private var seen: Set<String> = []

    /// true = 第一次见到（该播入场动画）
    func firstTime(_ key: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if seen.contains(key) { return false }
        seen.insert(key)
        return true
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

    /// 骨架呼吸：加载占位轻微明暗循环（1.1s 一个来回），减弱动态效果下完全静止。
    /// 只动 opacity，不改布局、不加 layerEffect —— 骨架屏最便宜也最有效的「活着」信号。
    func dsSkeletonPulse() -> some View {
        modifier(DSSkeletonPulseModifier())
    }

    /// 滚动入场：进视口淡入 + 上移 16pt，按 index 轻微错峰；同一个 key 只入场一次。
    /// 例：ForEach(rows) { row in sectionView(row.section).dsReveal(index: row.index, key: row.id) }
    func dsReveal(index: Int, key: String) -> some View {
        modifier(DSRevealModifier(index: index, key: key))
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
    /// 【R6/G2】是否绘制双层阴影。默认 true = 所有既有调用点行为逐字不变。
    /// 播放页 9 枚玻璃钮压在 `scrimDeep` 0.62 深底上，两层阴影完全不可见，
    /// 却仍各走一次离屏合成 —— 这些点传 false 直接跳过两条 `.shadow`。
    let shadow: Bool
    @Environment(\.colorScheme) private var colorScheme
    /// 【S4】「降低透明度」：默认玻璃不能只靠系统 Material —— dsGlass 自绘的散射/描边仍在，
    /// 这里直接换成不透明语义底，保证文字/图标不糊在背景上（与实验玻璃的降级一致）。
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// 【W2】「提高对比度」（设置→辅助功能→显示与文字大小→提高对比度）：
    /// 只影响玻璃的光学参数（描边更硬、散射更实、高光更亮），默认 .standard 外观逐字不变。
    @Environment(\.colorSchemeContrast) private var colorContrast

    init(material: DS.Glass.Material, radius: CGFloat, tint: Color? = nil, shadow: Bool = true) {
        self.material = material
        self.radius = radius
        self.tint = tint
        self.shadow = shadow
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .background {
                if shadow {
                    withGlassShadow(glassBase)
                } else {
                    glassBase
                }
            }
    }

    /// 玻璃本体（材质 + tint + 描边 + 高光），阴影在外层按需挂。
    private var glassBase: some View {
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
    }

    private func withGlassShadow<V: View>(_ view: V) -> some View {
        let shadows = DS.Glass.shadow()
        return view
            .shadow(color: shadows.main.color, radius: shadows.main.radius, y: shadows.main.y)
            .shadow(color: shadows.contact.color, radius: shadows.contact.radius, y: shadows.contact.y)
    }
}

/// 【R6/G4】通用玻璃按压反馈：按下膨胀 6% + 亮度 +0.06，减弱动态效果自动降级 150ms。
/// 与 CategoryTiles 的 TilePressStyle 同一配方（TilePressStyle 是 private，不能跨文件复用）。
struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 1.06 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(DS.Motion.adaptiveNonNil(DS.Motion.curveShort), value: configuration.isPressed)
    }
}

extension View {
    /// 液态玻璃（全 App 唯一入口）。材质见 DS.Glass.Material，圆角走 DS.Radius。
    /// 例：Text("播放").padding(.horizontal, DS.Space.l).frame(height: DS.Glass.Row.md).dsGlass(.control)
    func dsGlass(_ material: DS.Glass.Material = .control,
                 radius: CGFloat = DS.Radius.l,
                 tint: Color? = nil,
                 shadow: Bool = true) -> some View {
        modifier(DSGlassModifier(material: material, radius: radius, tint: tint, shadow: shadow))
    }

    /// 带标签的等价写法，方便阅读：dsGlass(material: .container, radius: DS.Radius.xl)
    func dsGlass(material: DS.Glass.Material,
                 radius: CGFloat = DS.Radius.l,
                 tint: Color? = nil,
                 shadow: Bool = true) -> some View {
        dsGlass(material, radius: radius, tint: tint, shadow: shadow)
    }
}
