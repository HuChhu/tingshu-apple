# 液态玻璃术语对照：§5.1 材质与光学 + §5.3 交互与可用性

作者：impl-logging · 2026-12-10 · 语料：`docs/research/x-corpus/X-合集-液态玻璃AI-UI.md`（逐行读完 §5.1 行 104–120、§5.3 行 136–147）

判定口径：**已有**＝有能力且参数可调；**半成品**＝有骨架缺一档；**缺失**＝没有；**不适用**＝iPhone 竖屏/无 hover 等场景不存在。

---

## 一、§5.1 材质与光学（语料行 106–119，12 个术语）

| 术语 | 定义（语料行号） | 我们现状（file:line） | 判定 | 修法（带参数） |
|---|---|---|---|---|
| **液态玻璃 ≠ 毛玻璃** | 行 108：强调「折射 + 边缘弯曲 + 动态高光」，不是只加模糊 | **两条路径都有**：真折射在 `Shaders/LiquidGlass.metal:1`（SDF + 沿法线折射 + RGB 色散 + 双向菲涅尔）；合成玻璃 `Storage/DesignTokens.swift:366`；调度 `Views/LiquidGlass.swift:25-40`（iOS26 原生 / iOS17-25 Metal / 降级三档） | **已有** | 无需改。默认关真折射是性能决策（`Views/MiniPlayerBar.swift:246` 注释），不是能力缺失 |
| **背景模糊 + 提饱和** | 行 109：`backdrop-filter: blur(20px) saturate(180%)`，「必须与折射一起用」 | 模糊：`LiquidGlass.metal:92-102`（5-tap 十字核，半径 `frost*5`；`frost` 默认 **0.55** → 2.75px）；`dsGlass` 走系统材质（`DesignTokens.swift:349-356`：ultraThin/regular/thick）。**饱和：无**（全仓 `.saturation(` 仅 1 处） | **半成品（缺饱和）** | `dsGlass` 链上加 `.saturation(1.12)`（+12%，别到语料的 1.8——iOS 材质本身已带饱和）；Metal 路径在 `col` 后加 `col = mix(half3(dot(col, half3(0.2126,0.7152,0.0722))), col, half(1.12))` |
| **折射** | 行 110：折射定律，边缘把背后内容掰弯 | `LiquidGlass.metal:73-78`：`refractOffset = grad * (edge * band * strength)`，`band = max(8, r*0.9)`，`strength` 默认 **0.35**（`Views/LiquidGlass.swift:32`） | **已有** | 可调：`strength` 0.25–0.45；`baseUV` 已 clamp，不会出黑边 |
| **色散 / 彩虹边** | 行 111：边缘淡淡彩虹，「别铺满整个面」 | `LiquidGlass.metal:81-89`：RGB 三通道折射系数 **1.12 / 1.00 / 0.88**（× `dispersion`，默认 **0.12**，`LiquidGlass.swift:34`） | **已有** | 语料警告「别铺满」：`dispersion` 上限建议 **0.15**，且只作用在 `edge` band 内（现状已是） |
| **边缘高光** | 行 112：一圈亮边，随光源方向移动 | `LiquidGlass.metal:105-108`：`rim = pow(edge, 2.2)`，`rimAmount = rim * (0.30 + 0.18 * topBias)`（topBias = 上亮下暗） | **已有（光源固定）** | 「随光源移动」= 语料的动态高光；我们固定自上而下。若要动态，把 `topBias` 基点做成参数（1 行 uniform），代价极小 |
| **厚度 / 斜角** | 行 113：`bevelDepth/bevelWidth/thickness map`，「决定玻璃有多厚」 | 部分模拟：`LiquidGlass.metal:111-116` 双层描边（外 **1.5pt** 亮 `+0.42`、内 **1.5–5pt** 压暗 `×0.78`）；**没有几何厚度/斜角参数** | **半成品** | 把 `0.42`/`0.22`/`1.5`/`5.0` 提成 uniform（`bevelDepth`、`bevelWidth`），默认值不变；语料级「厚度贴图」不做（SDF 已够） |
| **磨砂** | 行 114：磨砂只作用于背景，文字保持锐利 | `LiquidGlass.metal:92-102`：模糊只混进玻璃自身的 `col`，**上层文字不是 layer 内容**，天然锐利 | **已有** | 无需改 |
| **染色** | 行 115：少量色调，别糊成彩色 | `Views/LiquidGlass.swift:131-133`：深色 `tint×0.10` / 浅色 `×0.18`；`DesignTokens.swift:366` 的 `fill` 另有 16%/10% 白 | **已有** | 语料「少量」与我们 0.10–0.18 一致；保持 ≤0.20 |
| **位移贴图 / 高光贴图** | 行 116：`feDisplacementMap`，贴图描述玻璃形状、与背景解耦 | **无贴图**：我们用 **SDF 隐式形状**（`LiquidGlass.metal:18-21` `lgSdRoundedBox`），形状即代码 | **不适用（更优解）** | 只有做「异形玻璃」才需要贴图；SDF 更省且可参数化 |
| **超椭圆圆角** | 行 117：squircle / SDF，连续曲率 | **不一致**：Metal 用**圆弧** SDF，Swift 裁切用 `.continuous`（`LiquidGlass.swift:172`）→ 最外 1–2pt 形状对不上 | **半成品（有误差）** | 把 SDF 换成超椭圆：`pow(|x|/a, n) + pow(|y|/b, n) = 1`，**n≈5**；约 20 行 Metal，法线仍用前向差分 |
| **弹簧物理** | 行 118：`spring(stiffness, damping, mass)`，「不要用 ease-in-out 假装」 | `DesignTokens.swift:239-264`：`snappy = spring(0.28, 0.9)`、`smooth = spring(0.42, 0.86)`、`capsuleLead(0.30,0.72)`、`depthIn(0.52,0.88)` —— 全是 spring，**降级才用 easeInOut(0.15)** | **已有** | 无需改；语料的 stiffness/mass 与 SwiftUI 的 response/damping 可换算 |
| **静止零功耗** | 行 119：静态画面停渲染 | 默认关 layerEffect（`MiniPlayerBar.swift:246`）；开启时 SwiftUI 只在内容变化时重绘，静止不产生帧 | **已有** | 无需改；若将来默认开启，加「静止 1s 后 `isEnabled=false`」的开关（1 个 state） |

**小结**：12 个术语 **7 个已有、3 个半成品（饱和/厚度参数/超椭圆一致性）、1 个已有但光源固定、1 个不适用**。

---

## 二、§5.3 交互与可用性（语料行 138–146，19 个术语）

| 术语 | 定义（语料行号） | 我们现状（file:line） | 判定 | 修法（带参数） |
|---|---|---|---|---|
| 同心圆角 | 行 139 | `DesignTokens.swift:93` 有 `concentric()`，全仓仅 **9 处**调用 | **半成品** | 卡片+封面、sheet+内容两类容器改用 `concentric(inner:padding:)`；落差 ≥1pt 才有感知 |
| 等宽数字 tabular-nums | 行 139 | `monospacedDigit` **65 处** | **已有** | 无需改 |
| 可中断动画 | 行 139 | `withAnimation` + `@State`，SwiftUI 从当前值接管 | **已有** | 无需改；注意别用 `.animation(_:)` 覆盖整容器（会打断） |
| 安全三角 | 行 139 | **无**（无 hover 菜单） | **不适用** | iPad + 鼠标场景再补（射线检测 + 200ms 宽限） |
| 早奖励晚惩罚 | 行 139 | **无**：所有面板同一 spring 进出（`DesignTokens.swift:239/241`） | **缺失** | 入场 **0.15s easeOut**、出场 **0.25s easeIn**：`.transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration:0.15)), removal: .opacity.animation(.easeIn(duration:0.25))))`；先用在高频提示类 |
| 防闪烁加载 300ms | 行 139 | `AlbumView.swift:39/161` 有 **200ms** 延迟骨架 | **部分（值不同）** | 200ms 比 300ms 体感更好；建议**统一**成 `DS.Motion.skeletonDelay = 0.20`，别留魔数 |
| 光学对齐 | 行 139 | 无专门处理（图标-文字间距 7 种：0/4/6/8/10/12/14） | **缺失** | 定 `DS.Space.iconGap = 6`，图标视觉重心补偿 1pt（实际 padding 5pt）；数字右对齐已有先例（`AlbumView.swift:1421`） |
| 热区扩展 44×44 | 行 139 | `DS.hitTarget = 44`（`DesignTokens.swift:202`），前几轮已补 5 处 | **已有** | 无需改 |
| 撤销优于确认 | 行 139 | **无撤销**；删除类走 `.confirmationDialog`（3 处：`SourcesView.swift:119`、`MineView.swift:356`、`BackupView.swift:77`） | **缺失** | 「先执行 + **3.0s** 撤销 toast」（语料行 142 用 5s，取 3s 更贴 iOS 习惯）；代价：1 个 toast 组件 + 3 处调用 |
| swipe-to-dismiss | 行 142 | `PlayQueueSheet.swift:143` `DragGesture(minimumDistance: 12)` | **已有** | 无需改 |
| 左滑关闭 + 5 秒撤销 | 行 142 | `swipeActions` 4 处，**无撤销窗口** | **半成品** | 与「撤销优于确认」同一套组件 |
| bottom sheet detents | 行 143 | `PlayerView.swift:1015-1027` 三类分档 + `:1037` 应用 | **已有** | 仅需修上轮指出的 4 个成员（effects/bookmark/sleep/volume） |
| drawer | 行 143 | **无**（入口已改原生 sheet，`PlayerView.swift:40`） | **不适用** | 与系统右滑返回冲突 |
| pull-to-refresh | 行 143 | `.refreshable` 4 处 | **已有** | 无需改 |
| long-press context menu | 行 144 | `.contextMenu` 2 处（`AlbumView.swift:542`、`BookmarksView.swift:68`） | **已有（覆盖少）** | 章节行/书卡再加 2 处 |
| haptic feedback | 行 144 | `DS.Haptic`（`DesignTokens.swift:222`）+ `sensoryFeedback` 2 处（`BottomDock.swift:675`、`ios_shellApp.swift:295`） | **已有（覆盖少）** | 补 3 类触点：拖拽吸附（select）、撤销（warning）、到达边界（rigid） |
| focus-visible ring | 行 144 | **无自定义**；依赖系统无障碍焦点框 | **不适用** | iOS 无键盘 Tab 焦点环概念 |
| 乐观 UI | 行 145 | **无**（收藏/加队列等网络返回） | **缺失** | 本地先改 + 失败回滚；收藏（`AlbumView.swift:253`）、加入队列（`AlbumView.swift:548`）两处收益最大 |
| Coyote Time | 行 145 | **无** | **缺失** | 拖拽松手后 **120ms** 内仍接受续拖；用在队列排序与标签栏拖动（`BottomDock.swift:277`） |
| reduced motion / transparency / forced colors | 行 146 | `DS.Motion.adaptive`（`DesignTokens.swift:305`）+ `accessibilityReduceTransparency` + `colorSchemeContrast`，全仓 **8 处** | **已有** | `forced colors` 是 Web 概念，iOS 无对应 |

**小结**：19 个术语 **9 个已有、3 个半成品、5 个缺失（早奖励晚惩罚 / 光学对齐 / 撤销 / 乐观 UI / Coyote Time）、2 个不适用**。

---

## 三、最该补的 3 个能力（感知收益 ÷ 代价）

### 1. 超椭圆 SDF 与裁切对齐（§5.1 行 117）
**为什么是它**：这是我们唯一一处「实现正确但形状不一致」的硬伤 —— shader 按圆弧算折射/高光，裁切按 squircle，最外 1–2pt 的亮边会错位，而那圈亮边正是液态玻璃最贵的细节（`LiquidGlass.metal:105-116`）。
**代价**：Metal 里换 SDF，`pow(|x|/a, n) + pow(|y|/b, n) = 1`，**n = 5**；法线继续前向差分（eps 0.75 够用）。约 **20 行**，性能同级。
**验证**：4 个圆角 400% 放大，亮边与裁切边误差 ≤0.5pt。

### 2. 撤销优于确认（§5.3 行 139）
**为什么是它**：语料行 139/142 两次点名；我们有 **3 处**确认框，每次删除多一次点击 + 一次决策，且用户会盲点「确认」。改成「先删 + 3s 撤销」把两步变一步，更不容易误删。
**代价**：1 个 `DSToast`（0.28s 进出 / 停留 3.0s）+ 3 处改调用 —— 与上轮「Toast 统一组件」是同一件事，合并做最划算。
**验证**：删除后 3s 内点撤销能恢复；3s 后自动消失且不可恢复。

### 3. 早奖励晚惩罚（§5.3 行 139）
**为什么是它**：所有面板/提示共用同一 spring（0.42/0.86），**进出一样慢**，用户觉得「弹出来有点肉」。语料规则是入场快、出场慢，成本每个 transition 2 行。
**代价**：先在 3 类最高频表面用（toast、sheet 内容、错误横幅）：入场 `easeOut(0.15)`、出场 `easeIn(0.25)`；**不动** `DS.Motion` 全局。
**验证**：录屏逐帧数，出现 ≈9 帧（150ms@60fps），消失 15 帧（250ms）。

> 备选第 4：`saturate` 提升 —— 1 行，但收益在「质感」不在可用性，排在可用性三项之后。
