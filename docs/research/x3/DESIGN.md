# DESIGN.md（草案 v0 · 2026-12-10）

> 本文件是 AI/人改本 App 前的**唯一前置读物**。任何与本文冲突的改动，先改本文再改代码。
> 目标平台：iOS 17.0+ / SwiftUI / Xcode 26.6 / `SWIFT_VERSION = 5.0`。
> **本机没有 Swift 编译器**：所有验证只能靠 `bash ios/precheck-swift.sh` + `bash ios/check-whitelist.sh` + `python3 tools/check-token-drift.py` + `swiftc -parse`（/tmp/swift-tc）+ CI。

## 0. 一句话原则

**信息优先、材质克制、动效可解释。** 玻璃只用于 L1/L2 控件与容器，列表与卡片永远不用玻璃。

**What it is not**（三条，来自 @Av1dlive 的做法）：
1. 不是 Web 版 Liquid Glass 的移植——我们不做 shader 折射、色散、WebGL；
2. 不是「动效秀」——每个动画必须能回答"它表达了什么状态变化"；
3. 不是组件库展览——新增组件前必须先证明现有 DS 组件做不到。

## 1. 令牌（唯一真值：`ios/ios-shell/Storage/DesignTokens.swift`）

### 间距（8 档，4pt 栅格）
| 令牌 | 值 | 用途 |
|---|---|---|
| `DS.Space.xxs` | 2 | 发丝级（分隔线、光学微调） |
| `DS.Space.xs` / `gapBar` | 4 | 紧凑间隙 |
| `DS.Space.s` / `gapTitle` | 8 | 标题与内容、行内间距 |
| `DS.Space.m` | 12 | 卡片内边距 |
| `DS.Space.l` | 16 | 页面左右边距（`Layout.hPadding`） |
| `DS.Space.gapSection` / `xl` | 24 | 分区垂直间距 |
| `DS.Space.xxl` | 32 | 大分区 |
| `DS.Space.xxxl` | 48 | 页面级留白 |

**禁止**：任何不在表内的值（4/8/12/16/24/32/48）；2 只用于 1px 级微调。

### 圆角
`DS.Radius.xs/s/m/l/xl/full` + `DS.Radius.concentric(inner:padding:)`（**同心律**：outer = inner + padding，误差 ≤1pt）。

### 字号
`DS.Font.hero 36 / display 28 / headline 22 / title 17 / body 17 / callout 16 / subheadline 15 / footnote 13 / caption 12 / minimum 11`。
**禁止** `.font(.system(size:))`；语义字号（`.headline` 等）只允许出现在本来就跟随 Dynamic Type 的正文里。

### 动效（弹簧，全部走 `adaptive`）
| 令牌 | response / damping | 过冲 | 用在哪 |
|---|---|---|---|
| `snappy` | 0.28 / 0.90 | 0.15% | 按下、chip 选中、tab 切换 |
| `smooth` | 0.42 / 0.86 | 0.50% | 面板展开、列表布局变化 |
| `capsuleLead` | 0.30 / 0.751 | 2.81% | Z 轴引导、进入 |
| `depthIn` | 0.52 / 0.88 | 0.30% | 全屏播放页 FLIP 最慢层 |
| `reduced` | easeInOut 0.15 | — | 减弱动态效果统一降级 |

**硬规则**：过冲 ≤3%（`OS = exp(-πζ/√(1-ζ²))`）；所有动画必须 `DS.Motion.adaptive(...)` 包裹。

### 玻璃（唯一入口 `View.dsGlass(_:radius:tint:)`）
- 三层：`DS.Glass.blur(material)` + `fill` + `edge(for:)` + `specular`；
- 行高只两档：`DS.Glass.Row.compact = 32`、`.md = 40`（**没有 48**）；
- 玻璃与玻璃间隙 ≥ 8pt；**玻璃不叠玻璃**（同子树内 `dsGlass` 深度 ≤1）；
- tint：浅色 0.22 / 深色 0.10（对比度提高时 0.10/0.06）。

## 2. 组件规格（改动前必读对应节）

### BottomDock（5 格：首页 / 分类 / 中央播放器 / 书架 / 我的）
- 胶囊高 `Layout.dockHeight = 56`，水平边距 `dockSideMargin = 10`，圆角 full；
- 中央键直径 = `min(cap + 8, max(44, cap - 8))`，**热区 ≥44×44**（当前 0.6×size ≈ 34 → 待修）；
- 播放/暂停只走契约入口 `Player.togglePlayPause()`，禁止在视图里再写 switch。

### PlayerView（全屏播放页）
- 进入：`showFullScreen = true`（唯一入口在 root 的 `.fullScreenCover`）；
- Z 轴：底层 `scaleEffect(0.96)` + `DS.Palette.scrimDeep` 0.30 遮罩（**不是 opacity**）；
- transport：主键高 76 / 侧键 52，相邻中心距 60–72（>44 通道宽）；
- 焦点：面板打开不抢输入框；关闭后 0.28s 归还原焦点。

### 列表 / 卡片
- 行高 `Layout.thumbRow = 48` 或 `DS.Space.xxxl = 48`；卡片不用玻璃、不用 1px 灰线；
- 数字一律 `.monospacedDigit()`；进度条 4pt 圆角。

## 3. 动效清单（格式取自 PROMPT 6，值取我们的令牌）

| 交互类 | 规格 |
|---|---|
| 页面加载 | 骨架→内容：`smooth`；骨架 shimmer 2.0s/轮；等待 <300ms 不显示骨架 |
| 滚动 | 不做视差、不做 pin；吸顶仅分页条；滚动恢复见 ViewStateStore |
| 悬停 | 无（触屏）；iPad 指针用系统 `.hoverEffect()` 默认值，不自绘 |
| 点击转场 | push 用系统；播放页用 `fullScreenCover` 默认；列表→专辑 `smooth` |
| 手势 | 下拉关闭播放页（阈值 60pt）；左滑删除用系统 `.swipeActions`；不做自定义 pinch |
| 时长口径 | 150 / 280 / 420 / 520 ms 四档（= reduced / snappy / smooth / depthIn） |
| 可中断 | 所有 spring 天然可中断；禁止 `DispatchQueue.main.asyncAfter` 串动画 |

## 4. 硬约束（10 条，来自 OpenGlass 约束结构的本地化）

1. 只允许 `import` 白名单：Foundation SwiftUI UIKit Combine AVFoundation MediaPlayer WebKit os AudioToolbox MediaToolbox UniformTypeIdentifiers Kingfisher GRDB；
2. 玻璃只有一个入口 `dsGlass`，禁止自写 material/fill/edge/specular 组合；
3. 颜色/字号/间距/圆角只走 `DS.*`，禁止裸值（CI 已查 Color.opacity 与 .system(size:)）；
4. 优先用现有组件，新组件必须写明"为什么现有做不到"；
5. 每个可交互元素 ≥44×44 热区，图标按钮必须有 `.accessibilityLabel`；
6. 所有动画 `DS.Motion.adaptive`；`isReduceMotionEnabled` 时降级 150ms；
7. 不做 Metal/shader/layerEffect；每屏 blur/mask ≤2 处；
8. 无随机、无时间依赖的布局（保证快照可复现）；
9. 不改 pbxproj 由 AI 代做——只输出"需要加什么"，由 Lead 统一改；
10. 每次改动必须三绿（precheck / whitelist / token-drift）+ `swiftc -parse`。

## 5. 禁令（反 AI 味七条 · @viktoroddy 的本地化）

1. **先给令牌再生成**：任何任务开头先贴本文件 §1，禁止"照感觉做个玻璃卡片"；
2. **给真实资产，不给形容词**：封面/背景给确切 URL 与尺寸，不给"高级感的图"；
3. **锁死字体与微动效**：只用 `DS.Font.*` 与 `DS.Motion.*`，不自造 clamp/tracking；
4. **按版块列顺序**：先列 Section 1..N 再动手，禁止边写边想布局；
5. **写死风格边界**：`No generic gradients. No glass on lists. No neon. No emoji.`（浅色/深色都支持，但禁止"只做深色电影感"——我们是工具类 App）；
6. **只做视觉参照式迭代**：截图 → 指出差异 → 保留设计系统；
7. **换掉默认占位**：不用 SF Symbols 默认灰、不用系统 placeholder 图当成品。

## 6. 验收

- 自动：三绿 + `swiftc -parse` + 过冲算式 ≤3% + 间距档位白名单；
- 人工 5 条：① 玻璃是否叠玻璃 ② 44×44 ③ 减弱动态 ④ 文案有没有"设计说明式"句子 ⑤ 数字是否等宽。

## 7. Prompt 模板（给 AI 的六段）

```
<role>   你是本仓库的 iOS UI 工程师，只改被指定的文件。
<inputs> 设备 393×852；iOS 17；令牌见 DESIGN.md §1；禁令见 §5；当前文件：<path>
<direction> 只改外观不改行为；不新增依赖；不改 pbxproj；Glass 只走 dsGlass。
<structure> 逐段说明：改哪个文件 → 改哪几行 → 新值是多少（数值必须来自 §1）
<build>  给出完整文件内容或精确 diff，不要省略
<Banned> 裸色值/裸字号/裸圆角；玻璃叠玻璃；layerEffect>2；动画不包 adaptive；emoji；自造组件
```
