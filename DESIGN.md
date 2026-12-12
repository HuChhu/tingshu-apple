---
version: alpha
name: 听书 Tingshu
description: "iOS 17+ SwiftUI audiobook app. Token values extracted from DesignTokens.swift."
colors:
  primary: "Theme.accent"
  on-primary: "#FFFFFF"
  primary-container: "Theme.accent @ 14%"
  on-primary-container: "Theme.accent"
  surface: "system.secondarySystemGroupedBackground"
  surface-dim: "system.systemGroupedBackground"
  surface-bright: "system.systemBackground"
  on-surface: "system.label"
  on-surface-variant: "system.secondaryLabel (high contrast: label)"
  outline: "label @ 8% (high contrast: 22%)"
  skeleton-fill: "onSurfaceVariant.opacity(0.12)"
  pill-fill: "onSurfaceVariant.opacity(0.14)"
  on-illustration: "#FFFFFF"
  watermark: "#FFFFFF @ 22%"
  scrim: "#000000 @ 55%"
  error: "system.systemRed"
  success: "system.systemGreen"
  warning: "system.systemOrange"
  content-shadow: "#000000 @ 12%"
  page-scrim: "#000000 @ 35%"
  on-hero-strong: "#FFFFFF"
  on-hero-soft: "#FFFFFF @ 78%"
  on-hero-accent: "#FFFFFF @ 92%"
  on-hero-inverse: "rgb(10% white) @ 92%"
  on-hero-inverse-soft: "rgb(16% white) @ 78%"
  scrim-deep: "#000000 @ 62%"
  cover-ring: "#FFFFFF @ 20%"
  avatar-ring: "#FFFFFF @ 25%"
  disc-ring: "#FFFFFF @ 90%"
  success-soft: "system.green @ 15%"
  warning-soft: "system.orange @ 15%"
  warning-strong: "system.orange @ 85%"
typography:
  hero:
    fontFamily: SF Pro
    fontSize: 34px
    fontWeight: 600
    fontFeature: "SwiftUI .largeTitle"
  display:
    fontFamily: SF Pro
    fontSize: 28px
    fontWeight: 700
    fontFeature: "SwiftUI .title"
  headline:
    fontFamily: SF Pro
    fontSize: 22px
    fontWeight: 600
    fontFeature: "SwiftUI .title2"
  title:
    fontFamily: SF Pro
    fontSize: 17px
    fontWeight: 600
    fontFeature: "SwiftUI .body"
  body:
    fontFamily: SF Pro
    fontSize: 17px
    fontWeight: 400
    fontFeature: "SwiftUI .body"
  subheadline:
    fontFamily: SF Pro
    fontSize: 15px
    fontWeight: 400
    fontFeature: "SwiftUI .subheadline"
  footnote:
    fontFamily: SF Pro
    fontSize: 13px
    fontWeight: 400
    fontFeature: "SwiftUI .footnote"
  caption:
    fontFamily: SF Pro
    fontSize: 13px
    fontWeight: 500
    fontFeature: "SwiftUI .footnote"
  minimum:
    fontFamily: SF Pro
    fontSize: 11px
    fontWeight: 500
    fontFeature: "SwiftUI .caption2"
rounded:
  xs: 4px
  thumb: 6px
  s: 8px
  m: 12px
  bar: 14px
  l: 16px
  xl: 28px
  full: 9999px
spacing:
  xxs: 2px
  xs: 4px
  gap-bar: 4px
  s: 8px
  gap-title: 8px
  m: 12px
  l: 16px
  gap-section: 24px
  xl: 24px
  xxl: 32px
  xxxl: 48px
motion:
  snappy:
    duration: 290ms
    timingFunction: "spring(response: 0.29, dampingFraction: 0.9)"
    x-response: 0.29
    x-damping: 0.9
    x-overshoot: 0.15%
  smooth:
    duration: 410ms
    timingFunction: "spring(response: 0.41, dampingFraction: 0.86)"
    x-response: 0.41
    x-damping: 0.86
    x-overshoot: 0.5%
  capsule-lead:
    duration: 300ms
    timingFunction: "spring(response: 0.3, dampingFraction: 0.751)"
    x-response: 0.3
    x-damping: 0.751
    x-overshoot: 2.81%
  depth-in:
    duration: 420ms
    timingFunction: "spring(response: 0.42, dampingFraction: 0.88)"
    x-response: 0.42
    x-damping: 0.88
    x-overshoot: 0.3%
  reduced:
    duration: 150ms
    timingFunction: ease-in-out
  curve-short:
    duration: 300ms
    timingFunction: "cubic-bezier(0.22, 1, 0.36, 1)"
    x-control-points: [0.22, 1, 0.36, 1]
  curve-base:
    duration: 300ms
    timingFunction: "cubic-bezier(0.22, 1, 0.36, 1)"
    x-control-points: [0.22, 1, 0.36, 1]
x-glass:
  depth-dim: 0.3
  row-compact: 32px
  row-md: 40px
  fill-direct-top: "light 0.16 / dark 0.10; high-contrast 0.10/0.06"
  fill-scheme-top: "high: dark 0.06 / light 0.08; standard: dark 0.10 / light 0.16"
  shadow-main: "black 0.12 / radius 15 / y 10"
x-hit-target: 44px
x-haptic:
  select: "SensoryFeedback.selection"
  light: "SensoryFeedback.impact(weight: .light, intensity: 0.7)"
  medium: "SensoryFeedback.impact(weight: .medium)"
  warning: "SensoryFeedback.warning"
  success: "SensoryFeedback.success"
components:
  bottom-dock:
    backgroundColor: "{x-glass.fill-scheme-top}"
    rounded: "{rounded.full}"
    height: 56px
  mini-player:
    backgroundColor: "{x-glass.fill-scheme-top}"
    rounded: "{rounded.bar}"
    height: 60px
  glass-control:
    backgroundColor: "{x-glass.fill-scheme-top}"
    rounded: "{rounded.l}"
    height: 40px
    padding: 16px
  list-row:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.on-surface}"
    height: 48px
    padding: 16px
---

# 听书 · DESIGN.md

> 这是 AI/人改本仓库 UI 前的**唯一前置读物**。与本文冲突的改动，先改本文再改代码。
> 平台：iOS 17.0+ / SwiftUI / Xcode 26.6 / SWIFT_VERSION 5.0。
> **令牌真值**：ios/ios-shell/Storage/DesignTokens.swift。本文 YAML 与下表由 tools/design-token-sync.py 从该文件抽取生成，禁止手改数值。
> 生成命令：python3 tools/design-token-sync.py --render DESIGN.md；校验：python3 tools/design-token-sync.py --check DESIGN.md。

## Overview

信息优先、材质克制、动效可解释。听书 App 的核心是「找到书 → 连续听 → 不丢进度」，所有视觉与动效都必须服务这条链路。

**它不是什么**：
1. 不是 Web Liquid Glass 的移植。React/WebGL/GLSL 组件不进入 SwiftUI；Metal 玻璃只用于 L2（dock / 迷你条）两处，默认关闭。
2. 不是动效秀。每个动画必须能回答「它表达了什么状态变化」；不能回答就不加。
3. 不是组件库展览。新增组件前先证明现有 DS 组件做不到。

**三个硬边界**：帧预算 16.67ms（60fps）/ 8.33ms（120fps ProMotion）；iOS 17 兼容；Dynamic Type / 减弱动态 / 降低透明度必须可用。

## Colors

颜色全部是 SwiftUI 语义角色，不是固定 hex。除 onPrimary/onIllustration 这类「压在彩色内容上的固定白」外，禁止把语义色拍平成 hex，否则深色模式与提高对比度会失效。

| Token | Swift value | Role |
|---|---|---|
| DS.Palette.primary | Theme.accent | color role |
| DS.Palette.onPrimary | #FFFFFF | color role |
| DS.Palette.primaryContainer | Theme.accent @ 14% | color role |
| DS.Palette.onPrimaryContainer | Theme.accent | color role |
| DS.Palette.surface | system.secondarySystemGroupedBackground | color role |
| DS.Palette.surfaceDim | system.systemGroupedBackground | color role |
| DS.Palette.surfaceBright | system.systemBackground | color role |
| DS.Palette.onSurface | system.label | color role |
| DS.Palette.onSurfaceVariant | system.secondaryLabel (high contrast: label) | color role |
| DS.Palette.outline | label @ 8% (high contrast: 22%) | color role |
| DS.Palette.skeletonFill | onSurfaceVariant.opacity(0.12) | color role |
| DS.Palette.pillFill | onSurfaceVariant.opacity(0.14) | color role |
| DS.Palette.onIllustration | #FFFFFF | color role |
| DS.Palette.watermark | #FFFFFF @ 22% | color role |
| DS.Palette.scrim | #000000 @ 55% | color role |
| DS.Palette.error | system.systemRed | color role |
| DS.Palette.success | system.systemGreen | color role |
| DS.Palette.warning | system.systemOrange | color role |
| DS.Palette.contentShadow | #000000 @ 12% | color role |
| DS.Palette.pageScrim | #000000 @ 35% | color role |
| DS.Palette.onHeroStrong | #FFFFFF | color role |
| DS.Palette.onHeroSoft | #FFFFFF @ 78% | color role |
| DS.Palette.onHeroAccent | #FFFFFF @ 92% | color role |
| DS.Palette.onHeroInverse | rgb(10% white) @ 92% | color role |
| DS.Palette.onHeroInverseSoft | rgb(16% white) @ 78% | color role |
| DS.Palette.scrimDeep | #000000 @ 62% | color role |
| DS.Palette.coverRing | #FFFFFF @ 20% | color role |
| DS.Palette.avatarRing | #FFFFFF @ 25% | color role |
| DS.Palette.discRing | #FFFFFF @ 90% | color role |
| DS.Palette.successSoft | system.green @ 15% | color role |
| DS.Palette.warningSoft | system.orange @ 15% | color role |
| DS.Palette.warningStrong | system.orange @ 85% | color role |

**用法**：
- primary 只用于强调填充、可交互文字/图标；不做大面积背景。
- surface / surfaceDim / surfaceBright 三档分别对应卡片、页面底、亮底；不要用 Color(uiColor:) 另开一套。
- onSurface 是主文字；onSurfaceVariant 是次级文字（提高对比度时自动升到 label）；第三级目前用系统 .tertiary，尚未 token 化，新增前先讨论是否补 onSurfaceTertiary。
- error/success/warning 必须同时有图标或文字，不能只靠颜色；正文对比度 ≥4.5:1，大字 ≥3:1。
- 封面/插画上的固定色只允许 onIllustration、watermark、scrim、onHero*；禁止把系统语义色压在封面上（深色模式会翻白底黑字）。

## Typography

全部使用 SwiftUI 语义字体，跟随 Dynamic Type；基础点数只是 Large 档的参考，不是固定值。

| Token | SwiftUI semantic style | Base pt | Weight | Dynamic Type |
|---|---|---|---|---|
| DS.Font.hero | largeTitle | 34 | semibold | yes |
| DS.Font.display | title | 28 | bold | yes |
| DS.Font.headline | title2 | 22 | semibold | yes |
| DS.Font.title | body | 17 | semibold | yes |
| DS.Font.body | body | 17 | regular | yes |
| DS.Font.subheadline | subheadline | 15 | regular | yes |
| DS.Font.footnote | footnote | 13 | regular | yes |
| DS.Font.caption | footnote | 13 | medium | yes |
| DS.Font.minimum | caption2 | 11 | medium | yes |

**规则**：
- 只允许 DS.Font.*；禁止 .font(.system(size:))（DesignTokens.swift 内部除外）。
- 最小 11pt；正文 17pt；标题与正文同号时靠字重区分（title semibold / body regular）。
- 内容标题在 accessibility 字号下允许 2 行：.lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)。
- 纯 chrome（dock 标签、筛选 chip、角标）可夹到 .accessibility3；正文页不许夹。
- 禁止用 minimumScaleFactor 缩小无障碍文字；用换行或增高容器。

## Layout

| Token | pt | Use |
|---|---|---|
| DS.Space.xxs | 2.0 | layout |
| DS.Space.xs | 4.0 | layout |
| DS.Space.gapBar | 4.0 | layout |
| DS.Space.s | 8.0 | layout |
| DS.Space.gapTitle | 8.0 | layout |
| DS.Space.m | 12.0 | layout |
| DS.Space.l | 16.0 | layout |
| DS.Space.gapSection | 24.0 | layout |
| DS.Space.xl | 24.0 | layout |
| DS.Space.xxl | 32.0 | layout |
| DS.Space.xxxl | 48.0 | layout |

**规则**：
- 只允许表内值；2pt 只用于 1px 级分隔线/光学微调，不参与常规布局。
- 页面左右边距 16；卡片内边距 12；分组间距 ≥ 组内间距。
- 可点击元素 ≥44×44pt（DS.hitTarget）；图标按钮必须有 accessibilityLabel。
- 文字容器用 minHeight，不用固定 height；纯图形/进度/骨架才可固定。

## Elevation & Depth

玻璃是「有厚度的光学元件」，不是毛玻璃贴纸。只有两层允许玻璃：L1 控件、L2 容器（dock / 迷你条 / 弹层）。列表行、卡片、内容层永远不用玻璃。

| Token | Value | Note |
|---|---|---|
| DS.Glass.depthDim | 0.3 | depth dim |
| DS.Glass.Row.compact | 32.0 | row height |
| DS.Glass.Row.md | 40.0 | row height |
| DS.Glass.fill(material:) | 0.16 / 0.10 / 0.10 / 0.06 | direct white top/mid high |
| DS.Glass.fill(material:scheme:contrast:) | 0.06 / 0.08 / 0.10 / 0.16 | scheme top values (high/standard, dark/light) |
| DS.Glass.shadow().main | 0.12 / 15 / 10 | opacity / radius / y |

**规则**：
- 唯一入口 View.dsGlass(material:radius:tint:)；禁止在视图里自写 material/fill/edge/specular 组合。
- 同子树 dsGlass 深度 ≤1；玻璃不叠玻璃；玻璃与玻璃间隙 ≥8pt。
- 每屏 blur/mask ≤2 处；Metal liquidGlass 只允许 L2，同屏 ≤2 个，且默认关闭（设置里 ting.glass.experimental.v1）。
- 行高只两档：DS.Glass.Row.compact 32 / .md 40；不要再写 48。
- tint：目标值浅色 0.16 / 深色 0.10 —— **代码已到位**（`DesignTokens.swift` 的 fill 路径 0.16、`dsGlass` scheme 路径按 colorScheme 取 0.16 / 0.10）。下面「已知差异」那条已经过期，2026-12-11 核过。
- 主投影：黑 0.12 / radius 15 / y 10（对应 CSS 0 10 30 12%，SwiftUI radius = CSS blur/2）；接触层黑 0.06 / r2 / y1。
- 禁止 neon glow、厚阴影、彩色发光边、玻璃上再加玻璃。

## Shapes

| Token | pt | Use |
|---|---|---|
| DS.Radius.xs | 4.0 | shape |
| DS.Radius.thumb | 6.0 | shape |
| DS.Radius.s | 8.0 | shape |
| DS.Radius.m | 12.0 | shape |
| DS.Radius.bar | 14.0 | shape |
| DS.Radius.l | 16.0 | shape |
| DS.Radius.xl | 28.0 | shape |
| DS.Radius.full | 9999.0 | shape |

**规则**：
- 只允许表内值；同心圆角 outer = inner + padding，误差 ≤1pt（DS.Radius.concentric）。
- 胶囊用 full（9999）；不要写 999/100。
- 卡片 12/16；缩略图 6；迷你条/浮层 14；大浮层 28。

## Motion & Micro-interaction

| Token | Spec | Overshoot | Use |
|---|---|---|---|
| DS.Motion.snappy | spring 0.29s / damping 0.900 | 0.15% | motion |
| DS.Motion.smooth | spring 0.41s / damping 0.860 | 0.5% | motion |
| DS.Motion.capsuleLead | spring 0.30s / damping 0.751 | 2.81% | motion |
| DS.Motion.depthIn | spring 0.42s / damping 0.880 | 0.3% | motion |
| DS.Motion.reduced | easeInOut 150ms | - | motion |
| DS.Motion.curveShort | cubic-bezier(0.22,1,0.36,1) 300ms | - | motion |
| DS.Motion.curveBase | cubic-bezier(0.22,1,0.36,1) 300ms | - | motion |

**规则**：
- 所有动画必须走 DS.Motion.adaptive / adaptiveNonNil；裸 withAnimation 0 处。
- 弹簧过冲 ≤3%（capsuleLead 2.81% 是唯一明显过冲）；标准状态切换 200–300ms；减弱动态统一 150ms easeInOut，不硬切。
- 只动画 transform/opacity；不做 width/height 逐帧布局动画；不做 crossfade 表达连续性（用形变/共享元素）。
- 可中断：所有 spring 天然可中断；禁止 DispatchQueue.main.asyncAfter 串动画。
- 手势必须继承初速度（predictedEndTranslation / velSpring）；上限 3.0 归一化速度。
- 触觉每个用户动作最多 1 次；动画中途不触发。

## Voice & Content Strategy

- 标题说「是什么」，副标题说「为什么/下一步」，按钮说「会发生什么」。
- 错误文案必须给原因和下一步；禁止「加载失败」「未知错误」单独出现。
- 禁止设计说明式文案（「这里用了玻璃材质」）；禁止 emoji 当图标。
- 数字等宽（.monospacedDigit()）；时间格式统一 mm:ss / h:mm:ss。

## Components

**新增/修改组件必须填满以下 11 项，缺一项不进入代码评审**：
1. 名称与层级（L0 内容 / L1 控件 / L2 容器）
2. 尺寸：高/宽/内边距/圆角（引用令牌）
3. 颜色：背景/文字/描边/状态色（引用令牌）
4. 字体：DS.Font 档位 + Dynamic Type 策略
5. 玻璃：material/tint/是否 shader（默认否）
6. 动效：进入/退出/状态切换/手势，引用 DS.Motion
7. 状态：default / loading / empty / error / disabled / focus
8. 无障碍：44pt、label、动态字号、减弱动态、降低透明度
9. 内容契约：数据从哪来、失败怎么回落
10. 复用证明：为什么现有组件做不到
11. 文件与行号：实现/调用/测试

**核心组件规格**：
- **BottomDock**：L2；高 56，水平边距 10，胶囊 full；中央播放键直径 **48**（由 `min(cap + 8, max(44, cap − 8))` 推出，cap = 胶囊高 56；热区 ≥44）；播放/暂停只走 Player.togglePlayPause()；同屏只允许这 1 个常驻 L2 玻璃 + 迷你条 1 个。
- **MiniPlayerBar**：L2；高 60（collapsed 48，无文字），圆角 **28**（`DS.Radius.xl`；收起态 24 = xl − 4）；标题/副标题各 1 行，accessibility 字号可到 2 行；点击整条进播放页，按钮只切播放。
- **PlayerView transport**：主键 76，侧键 52，相邻中心距 60–72；进入用 fullScreenCover；底层 scaleEffect 0.96 + scrimDeep 0.30 遮罩，不给内容加 opacity。
- **List row / PanelRow**：L0；minHeight 64，缩略图 48，内边距 8/16；不用玻璃、不用 1px 灰线；数字等宽。
- **dsGlass control**：L1；行高 40（compact 32），圆角 16，1pt edge + 顶部 specular + 双层阴影；tint 按上面规则。
- **Book card**：L0；封面 2:3，圆角 6/12，标题 2 行，副标题 1 行；不做玻璃、不做彩色发光。

## Do's and Don'ts

**禁止清单（带阈值）**：
1. 禁止 .font(.system(size:)) 出现在 DesignTokens.swift 之外：允许 0 处；最小字号 11pt。
2. 禁止裸色值/裸透明度组合：允许 0 处；新增颜色必须先加 DS.Palette（或说明为何不能）。
3. 禁止表外间距：允许 0 处；1px 边框/分割线例外，2pt 只做发丝级。
4. 禁止表外圆角：允许 0 处；同心圆角误差 ≤1pt。
5. 禁止列表/卡片用玻璃：允许 0 处；玻璃嵌套深度 ≤1；同屏 shader 玻璃 ≤2。
6. 禁止裸 withAnimation：允许 0 处；过冲 >3% 禁止；标准时长 <200ms 或 >300ms 需说明。
7. 禁止动画 width/height；禁止 DispatchQueue 串动画；禁止 crossfade 表达连续性。
8. 禁止 <44×44 热区：允许 0 处；图标按钮无 accessibilityLabel 禁止。
9. 禁止内容标题无条件 lineLimit(1)：accessibility 字号下必须 2 行；chrome 夹到 AX3 除外。
10. 禁止 WebGL/React/GLSL 直接移植；禁止新增运行时依赖；禁止 AI 改 pbxproj（只输出需要加的文件）。
11. 禁止「再加一层光/阴影/渐变」解决层次；先删廉价装饰，再调令牌。
12. 禁止 emoji、generic gradient、neon、彩色发光边、非语义 hex。

**改 UI 前自检 5 条**：
- 这个值来自 DESIGN.md 哪个 token？
- 这个动效能回答什么状态变化？
- 大字号/减弱动态/降低透明度下还成立吗？
- 有没有玻璃叠玻璃、超过 2 处 blur？
- 新增组件为什么现有做不到？

### Token maintenance

- 改 DesignTokens.swift 后必须跑：python3 tools/design-token-sync.py --render DESIGN.md；python3 tools/design-token-sync.py --check DESIGN.md。
- YAML 与下表是生成物；手改会在 check 时报 diff。
- 已知差异（已过期，2026-12-11 核过）：两条 tint 路径现在都是 0.16 / 0.10，不再有 0.22；见 docs/research/x4/token-sync.md。
