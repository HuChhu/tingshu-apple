---
{{YAML}}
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

{{COLORS}}

**用法**：
- primary 只用于强调填充、可交互文字/图标；不做大面积背景。
- surface / surfaceDim / surfaceBright 三档分别对应卡片、页面底、亮底；不要用 Color(uiColor:) 另开一套。
- onSurface 是主文字；onSurfaceVariant 是次级文字（提高对比度时自动升到 label）；第三级目前用系统 .tertiary，尚未 token 化，新增前先讨论是否补 onSurfaceTertiary。
- error/success/warning 必须同时有图标或文字，不能只靠颜色；正文对比度 ≥4.5:1，大字 ≥3:1。
- 封面/插画上的固定色只允许 onIllustration、watermark、scrim、onHero*；禁止把系统语义色压在封面上（深色模式会翻白底黑字）。

## Typography

全部使用 SwiftUI 语义字体，跟随 Dynamic Type；基础点数只是 Large 档的参考，不是固定值。

{{FONTS}}

**规则**：
- 只允许 DS.Font.*；禁止 .font(.system(size:))（DesignTokens.swift 内部除外）。
- 最小 11pt；正文 17pt；标题与正文同号时靠字重区分（title semibold / body regular）。
- 内容标题在 accessibility 字号下允许 2 行：.lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)。
- 纯 chrome（dock 标签、筛选 chip、角标）可夹到 .accessibility3；正文页不许夹。
- 禁止用 minimumScaleFactor 缩小无障碍文字；用换行或增高容器。

## Layout

{{SPACE}}

**规则**：
- 只允许表内值；2pt 只用于 1px 级分隔线/光学微调，不参与常规布局。
- 页面左右边距 16；卡片内边距 12；分组间距 ≥ 组内间距。
- 可点击元素 ≥44×44pt（DS.hitTarget）；图标按钮必须有 accessibilityLabel。
- 文字容器用 minHeight，不用固定 height；纯图形/进度/骨架才可固定。

## Elevation & Depth

玻璃是「有厚度的光学元件」，不是毛玻璃贴纸。只有两层允许玻璃：L1 控件、L2 容器（dock / 迷你条 / 弹层）。列表行、卡片、内容层永远不用玻璃。

{{GLASS}}

**规则**：
- 唯一入口 View.dsGlass(material:radius:tint:)；禁止在视图里自写 material/fill/edge/specular 组合。
- 同子树 dsGlass 深度 ≤1；玻璃不叠玻璃；玻璃与玻璃间隙 ≥8pt。
- 每屏 blur/mask ≤2 处；Metal liquidGlass 只允许 L2，同屏 ≤2 个，且默认关闭（设置里 ting.glass.experimental.v1）。
- 行高只两档：DS.Glass.Row.compact 32 / .md 40；不要再写 48。
- tint：代码现状是「直接 fill 浅色 0.16 / dsGlass scheme 浅色 0.22」两条路径不一致；目标值 0.16/0.10，修之前以实际渲染路径为准，见 docs/research/x2/impl-grdb.md。
- 主投影：黑 0.12 / radius 15 / y 10（对应 CSS 0 10 30 12%，SwiftUI radius = CSS blur/2）；接触层黑 0.06 / r2 / y1。
- 禁止 neon glow、厚阴影、彩色发光边、玻璃上再加玻璃。

## Shapes

{{RADIUS}}

**规则**：
- 只允许表内值；同心圆角 outer = inner + padding，误差 ≤1pt（DS.Radius.concentric）。
- 胶囊用 full（9999）；不要写 999/100。
- 卡片 12/16；缩略图 6；迷你条/浮层 14；大浮层 28。

## Motion & Micro-interaction

{{MOTION}}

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
- **BottomDock**：L2；高 56，水平边距 10，胶囊 full；中央播放键直径 58（热区 ≥44）；播放/暂停只走 Player.togglePlayPause()；同屏只允许这 1 个常驻 L2 玻璃 + 迷你条 1 个。
- **MiniPlayerBar**：L2；高 60（collapsed 48，无文字），圆角 14；标题/副标题各 1 行，accessibility 字号可到 2 行；点击整条进播放页，按钮只切播放。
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
- 已知差异：dsGlass scheme tint 0.22 vs 直接 fill 0.16；见 docs/research/x4/token-sync.md。
