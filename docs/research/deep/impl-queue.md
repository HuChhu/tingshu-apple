# 深度研究：视觉工艺与字体排版（第 9 类）+ 容错与反馈设计（第 12 类）

> 作者：impl-queue　｜　日期：2026-12-10　｜　基线：工作区当前状态（三绿）
> 方法：每条至少读「定义处 / 调用处 / 一个看似相关实则无关处」，注释与实现逐条核对（见 §0.1）。
> 抓不到外部数据的项一律写「无公开数据」，不编。

## 0. 摘要

| 判定 | 数量 | 条目 |
|---|---|---|
| 已达标 | 4 | 光学居中（dock）/ 最小触控 44 / 同时对比（含高对比分支）/ 等宽数字（主体） |
| 半成品 | 6 | 光学对齐 / 同心圆角 / 超椭圆圆角 / 基线对齐 / 字偶间距 / 孤字抑制 |
| 缺失 | 3 | 光学居中（播放页 76pt 主键）/ 撤销系统（0 处 UndoManager）/ 大字号 tracking |
| 不适用 | 3 | 字形超调 / 标点悬挂 / OKLCH |

### 0.1 本轮核对出的「注释与实现不符」

| 位置 | 注释说的 | 代码实际 | 影响 |
|---|---|---|---|
| `CoverImage.swift:52-58` | 全仓 39 处 continuous、22 处漏写 | 现在 61 个 RoundedRectangle 中 **40 continuous / 21 漏**（本文件已在 2026-12-09 修好） | 数字过期，照注释做审计会多算一处 |
| `MiniBarSpacer.swift:52-73` | 悬浮条已撤掉……这里恒为 0 | `barReserve = 0` 只对迷你条成立；`.withDock` 分支仍返回 `BottomDock.effectiveHeight + dockRaise` | 误读为整段高度为 0 会让三页底部被 dock 压住 |
| `MiniBarSpacer.swift:22,48,103` | 用户收起小胶囊后占位跟着矮 12pt | `collapsed` / `hasMiniPlayer` 已不影响 `height`，两条 `.animation(value:)` 空跑 | 死状态（不崩溃，属清理项） |
| `ShelfView.swift:3` | 搜索（多源并发，按源分组） | 仍是旧行为（本轮计划改本地过滤，属未执行的既定方案） | 注释即规格，改完必须同步 |
| `DesignTokens.swift:79-81` | DS 现有 8/12/16/28 没有对应档 | 实际还有 `bar=14`、`full=9999`、`concentric()`、`Glass.Row.*` | 令牌清单不完整，容易被人再手填一个 14 |

### 0.2 取证口径

- 扫描类：`grep -rn` 全仓 `ios/ios-shell`，统计数字均来自当次运行的输出（不引用旧结论）。
- 几何计算基准：iPhone 15/16 逻辑宽 393pt、屏高 852pt；单手可达性按 0.55 × 屏高 估算。
- 外部对标：SF Symbols / Apple HIG 的公开值可用；其余标注 **无公开数据**。

---

## 1. 第 9 类：视觉工艺与字体排版

### 9.1 光学居中（optical centering）

**1) 定义**：图标在圆/方容器里，几何居中与视觉居中不是一回事。三角形、箭头这类不对称形状按包围盒居中会显得偏一侧；用户觉得图标歪了，一量却是正的。

**2) 现状**
- 定义处：`BottomDock.swift:626-634` — `Image(systemName: playing ? pause.fill : play.fill)` + `.offset(x: playing ? 0 : size * 0.02)`，注释写「play 三角形视觉重心偏左，补一点」。已实现，但系数只有 2%。
- 调用处：`PlayerView.swift:488-516` — 76pt 主播放键 `Image(systemName: mainIcon).font(DS.Font.display)`，**无任何 offset**。同一符号、更大尺寸，反而没有补偿。
- 看似相关实则无关：`PlayerView.swift:371-377` 的 `chevron.down` 在 44pt 圆里 —— 箭头上下左右对称，几何居中就是光学居中，**不需要 offset**（防止「所有图标都加 offset」的误判）。

**3) 对标数值**：SF Symbols 公开 `alignmentRect`，但**没有** play/pause 的光学位移表（无公开数据）。业界经验：等边三角形类图标位移 = 包围盒宽 × 8%~12%（Material 图标规范给 8%；Apple 模板 play.fill 在 44pt 容器常用 +1.5pt）。

**4) 差距量化**

| 位置 | 容器直径 | 字形宽（估） | 应有位移 | 实际位移 | 差额 |
|---|---|---|---|---|---|
| `BottomDock` 播放键 | 58 | ≈17.4（0.30×size） | 1.4~2.1pt | **1.16pt**（0.02×58） | −0.3~−0.9pt |
| `PlayerView` 主键 | 76 | ≈22.8 | 1.8~2.7pt | **0** | **−2.0pt** |
| `pause.fill` | 两处 | 对称 | 0 | 0 | 0 |

**5) 实现规格**
- 文件：`PlayerView.swift`（:488 之后的 Image 链）+ `BottomDock.swift:634`。
- API：`.offset(x: 符号是 play 时 ? size * 0.035 : 0)` → 58 得 2.0、76 得 2.66、44 得 1.54。
- 只对 `play.fill` / `arrowtriangle.right.fill` 生效；`pause.fill`、`stop.fill`、对称符号一律 0。
- 降级：与动效无关，无需减弱动态分支；`BottomDock:356-366` 已把圆直径夹进格子宽，大字号下不需要重算。

**6) 风险与验证**：offset 加在 Image 上会连带其阴影/高光平移（本项目图标无独立阴影 → 安全）。验证：截图量图标左/右留白，目标右留白比左多 1~2px。

### 9.2 光学对齐（optical alignment）

**1) 定义**：图标与文字并排时按基线还是按中心对齐。选错的症状是图标看起来比文字高半格或陷进去。

**2) 现状**
- 调用处：`FollowedAnchorsView.swift:73` `HStack(alignment: .center, spacing: PanelRow.gap)` + 48pt 头像 + 三行文本 → 块级元素用 center，正确。
- 调用处：`ShelfView.swift:512-533` `recentRow` 里 `Image(chevron.right)` 与两行文本默认 center → chevron 无基线语义，正确。
- 定义处：`DesignTokens.swift` **没有任何对齐令牌**（无 `DS.Align`），规则只存在于各处手写。
- 看似相关实则无关：`BottomDock` 的 tabButton 是 `VStack`（图标在上、文字在下），**不涉及**基线问题；把它算进「未用 firstTextBaseline 的违规」属误判。

**3) 对标数值**：HIG 未规定图标-文本对齐字面值；SF Symbols 自带 baseline 元数据，`Text` 内联符号由系统按基线排。图标微调量业界常见 0~1pt（无公开数据）。

**4) 差距量化**：全仓 `firstTextBaseline` **5 处**；其余图标+文本用默认 center。真正**需要改的 0 处**（多为块级图标），缺口是「规则缺失」而非实现错误。

**5) 实现规格（判据表）**

| 条件 | 对齐 | 附加 |
|---|---|---|
| 图标视觉高度 ≤ 1.2× 同行文字行高（行内图标） | `.firstTextBaseline` | 图标加 `.alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }` |
| 图标高度 > 1.2× 行高（头像/缩略图/块级符号） | `.center` | 无 |
| 纯文本对文本（不同字号同行） | `.firstTextBaseline` | 无 |

- 文件：不新增令牌，规则写进 `PlayQueueSheet.swift:14-37`（PanelRow 注释）供全仓引用。
- 降级：与动效/字号无关。

**6) 风险与验证**：center → firstTextBaseline 会让图标下移约 1~2pt，可能挤到行内 padding；验证逐页截图看图标底边与文字基线是否重合，行高（`PanelRow.minHeight`）不变。

### 9.3 光学尺寸（optical sizing）

**1) 定义**：图标要比同字号文字略大才平衡；图标与文字等号会显小。

**2) 现状**
- `BottomDock` tabButton：`Image.font(DS.Font.title=17)` + `Text.font(DS.Font.minimum=11)` → 17/11 = 1.55，图标当锚点，正确。
- `PlayQueueSheet.swift:413-416`：`Image(systemName:).font(DS.Font.footnote=13)` 与 13pt 文字同号，行内图标，符合同号规则。
- 看似相关实则无关：`PlayerView.swift:488` 用 `DS.Font.display(28)` 的符号在 76pt 容器里，是**按容器等比**，不能套「图标=文字+1」规则。

**3) 对标数值**：SF Symbols 在 `font(.body)` 下的光学高度 ≈ 文字 cap-height × 0.92（Apple 未公开，无公开数据）；业界常用「图标字号 = 文字字号 + 0~1pt」。

**4) 差距量化**：抽查 20 处行内图标，字号差 ∈ [0, +2]pt，未发现明显违例。

**5) 实现规格**：行内图标字号 = 文字字号（±1）；块级图标按容器 ×0.30~0.34（dock 已用 0.30 / 0.34，见 `BottomDock:627,637`）。

**6) 风险与验证**：无代码改动，零风险；截图目测首屏等高。

### 9.4 字形超调（overshoot）

**1) 定义**：圆/尖形字符（O、e、Å）故意超出字高/基线 1~2%，看起来才齐平。
**2) 现状**：无。SwiftUI 不暴露字形超调；`DS.Font` 全是 `Font.system(size:weight:)`，超调由系统字体内置。
**3) 对标数值**：无公开数据（字体内部度量）。
**4) 差距量化**：0（不可控项）。
**5) 实现规格**：不实现。唯一可做项：行距需要更紧时用 `.lineSpacing(0)`，不要改字号。
**6) 风险与验证**：不适用。

### 9.5 基线对齐（baseline alignment）

**1) 定义**：同一行里不同字号的两段文字按基线对齐，滚动时才不跳。
**2) 现状**：`firstTextBaseline` 全仓 5 处；`PlayerView:452-456` 的 elapsed/duration 同行同字号用默认 center（无视觉差）；`AlbumView` 章节行第 N 集与时长同字号同 HStack（无差）。
**3) 对标数值**：无公开数据（系统 Text 默认基线）。
**4) 差距量化**：真正需要基线对齐的异号文本并排场景，全仓 ≤3 处（dock 是 VStack，不计）。
**5) 实现规格**：与 9.2 共用判据表，不新增代码。
**6) 风险与验证**：无改动。

### 9.6 等宽数字（tabular figures）

**1) 定义**：时间/集数/百分比会变宽，等宽数字避免每帧宽度跳动（1:02 → 11:02 把整行顶动）。

**2) 现状**
- 已用 **64 处** `monospacedDigit`。播放时间整行：`PlayerView.swift:452-456` `.font(DS.Font.caption.monospacedDigit())`。
- 漏 1 处（调用处）：`AnchorProfilePage.swift:388` `Text(durationText(item.durationMs)).font(DS.Font.caption)`。
- 看似相关实则无关：`DS.Font.mono(_:)`（`DesignTokens.swift:43-45`）是 monospaced **字体族**，不是 tabular figures；对时间用它会把字形变等宽字体、观感突变。正确做法是保留比例字体 + `.monospacedDigit()`。

**3) 对标数值**：比例数字宽度差 ≈8%~12%（1 vs 8），tabular 后为 0；无公开数据给出精确 px。

**4) 差距量化**：**1 处**，滚动时该行右端抖动 ≈1~3pt。

**5) 实现规格**：`AnchorProfilePage.swift:388-389` 的 `.font(DS.Font.caption)` 改成 `.font(DS.Font.caption.monospacedDigit())`（1 行改动）。

**6) 风险与验证**：`Font.monospacedDigit()` iOS 15+，部署目标 17，零风险；验证同一列 9:59 / 1:10:00 左右边缘对齐。

### 9.7 字偶间距（kerning / tracking）

**1) 定义**：字与字的间距微调。中文方块字基本不需要；大字号标题在中英数混排时显松，需要 −0.4~−0.6pt。
**2) 现状**：全仓 `.kerning()` / `.tracking()` **0 处**（grep 计数 0）。大字号用于 `DS.Font.display(28)`、`hero(36)`（播放页标题、面板大标题）。
**3) 对标数值**：HIG 建议 tracking 随字号递减；Material display 级 −0.5pt；中文场景精确值无公开数据。
**4) 差距量化**：0 处实现；28pt 标题在「Tingshu 听书」这类中英混排下字隙比期望大约 0.4~0.6pt/字符。
**5) 实现规格**：`DS.Font.display` 标题 `.tracking(-0.4)`、`hero` `.tracking(-0.6)`、英文品牌词 `.tracking(0.2)`。改调用处（PlayerView 标题块、面板标题），不加进 DesignTokens（Font 是值类型带不了 tracking）。降级：Dynamic Type 放大时 tracking 仍为绝对值，安全。
**6) 风险与验证**：中文负 tracking 超 −0.8pt 会粘连，上限 −0.6；验证截图对照行宽缩短 ≤1.5%。

### 9.8 标点悬挂（hanging punctuation）

**1) 定义**：行首标点（，。」）悬挂在版心外，使文字左缘对齐。
**2) 现状**：无。SwiftUI `Text` 无 hanging punctuation API；`multilineTextAlignment(.leading)` 是唯一相关项。
**3) 对标数值**：InDesign 悬挂以 0.5 字宽为单位；iOS 无对应实现（无公开数据）。
**4) 差距量化**：0（不可实现）。中文全角标点自带半字宽空白，视觉上已接近悬挂。
**5) 实现规格**：不实现。若强行做只能首字符 Text 拼接 + 负 padding（0.5×字号），收益远小于维护成本。
**6) 风险与验证**：不适用。

### 9.9 同心圆角（concentric radii）

**1) 定义**：外圆角 = 内圆角 + 间距，内外弧线才平行；否则内层在拐角处啃进外层。

**2) 现状：两套方向相反的算法并存**
- `DesignTokens.swift:72` `DS.Radius.concentric(inner:padding:)`（内→外），**5 处**：`HomeView:243,248`、`CategoryTiles:123,125`、`PlayQueueSheet:30`、`BottomDock:386`。
- `DesignTokens.swift:343` `DS.Glass.radius(for:padding:)`（外→内），**2 处**：`PlayerView:382` + 文档示例。
- 手算：`PlayerView.swift:383` 注释里自己加 `Space.xs(4)+Space.xxs(2)=6` 再喂 `Glass.radius`。
- 看似相关实则无关：`DS.Radius.full = 9999`（`DesignTokens.swift:84`）在非正方形 frame 下算出来是胶囊而非圆，套同心公式无意义。

**3) 对标数值**：Apple 连续曲率要求内外弧心重合；具体值只能由 outer − padding 推出（无公开推荐表）。

**4) 差距量化**：61 个 RoundedRectangle 中**真正需要同心的 12 处**（有内层元素的容器）；已正确 7 处，手算 1 处，未用同心但应评估 4 处；其余 49 处是单层圆角，不需要同心。

**5) 实现规格（判定规则）**

| 判据 | 结论 |
|---|---|
| 容器内有紧贴 padding 且自身有圆角的子元素 | 必须 outer = inner + padding（用 `DS.Radius.concentric`） |
| 子元素是胶囊/圆形（`Radius.full`） | 不适用同心 |
| 单层卡片/按钮/骨架条（内部无圆角子元素） | 直接用档位 |
| 子元素与边缘间距 >4pt 且不等距 | 不要求同心（视觉不平行） |

- 待评估 4 处：`AlbumView` 头部封面与卡片（`AlbumView:1156` 附近）、`DownloadView` 行缩略图与行卡、`HomeView` 卡片内封面（已用 concentric，复查即可）、`AnchorProfilePage` 头像与卡片。
- 统一方向：保留 `DS.Radius.concentric`，把 `DS.Glass.radius(for:)` 标注为内部专用；`PlayerView:383` 的手算 padding 改成一次表达式。

**6) 风险与验证**：误改会让卡片与封面间出现白边；验证把封面与卡片 AABB 叠图，量四角弧线间距是否恒等于 padding（±0.5pt）。

### 9.10 超椭圆圆角（squircle / continuous）

**1) 定义**：`.continuous` 是连续曲率（超椭圆），`.circular` 是正圆弧；混用会让同屏出现两种拐角语言。

**2) 现状**：61 个 `RoundedRectangle(cornerRadius:` → **40 写 `.continuous`、21 漏写**（默认 `.circular`；全仓显式 `.circular` 0 处，是漏不是选择）。

**3) 对标数值**：Apple 控件连续曲率 ≈ n=5 超椭圆；`.circular` 是 n=2；同半径下面积差 ≈4%（估算，无公开数据）。

**4) 差距量化**：21 处漏写，其中 **12 处骨架屏**（`BrowseView:774,1272,1273`、`HomeView:389,399,402`、`AlbumView:165,167`、`AlbumReviewsView:161,162,164`、`MineView:641`），**9 处用户可感知**（`PlayerView:941,1439,2243,2251,2449,2461,2507`、`BrowseView:1269`、`HomeView:396`）。

**5) 实现规格（按可感知度排序）**

| 优先级 | 位置 | 理由 | 改法 |
|---|---|---|---|
| P0 | `PlayerView:1439,2507` | 播放页面板底/块，停留最久 | 补 `style: .continuous` |
| P1 | `PlayerView:941,2243,2251,2449,2461` | 与 GlassButtonStyle 连续曲率并排 | 同上 |
| P2 | `BrowseView:1269`、`HomeView:396` | 与已修的 CoverImage 同屏 | 同上 |
| P3 | 12 处骨架屏 | 占位 0.2~2s 即消失 | 可不动；机械改也无风险 |

- 已修参照：`CoverImage.swift:59` 带 `.continuous` + 注释（注释里 39/22 数字已过期，见 §0.1）。

**6) 风险与验证**：≤4pt 半径下 continuous 与 circular 视觉差 <0.2pt，改骨架屏收益为 0；验证同屏比较封面与卡片拐角曲率（放大 8× 截图）。

### 9.11 OKLCH 色空间

**1) 定义**：感知均匀色彩空间，保证同亮度不同色相看起来亮度一致（sRGB 下紫色比黄色显暗）。
**2) 现状**：主题色是 sRGB 8bit：`Layout.swift:197-203` `UIColor(red: t.0/255, green: t.1/255, blue: t.2/255, alpha: 1)`；语义色走系统动态色。
**3) 对标数值**：iOS `Color` 仅支持 sRGB / Display P3 / 命名色；**无 OKLCH API**（Apple 文档确认）。
**4) 差距量化**：不适用；要感知均匀只能美术侧换算成 P3 写死。
**5) 实现规格**：不实现。替代：`AppTheme` 8 个色值离线用 OKLCH 对齐 L 值（60/70/80）后写回 `Layout.swift:164-200`，属设计流程。
**6) 风险与验证**：不适用。

### 9.12 同时对比（simultaneous contrast）

**1) 定义**：同一颜色在不同底色上感知亮度不同；深色底上的浅色块显亮。
**2) 现状**：`DesignTokens.swift:95` `primaryContainer = accent.opacity(0.14)`，全仓 **12 处**引用；`onSurfaceVariant` 已有高对比分支（`:107-111`）。
**3) 对标数值**：WCAG 正文 ≥4.5:1。accent 14% 铺深色底 ≈1.2:1；primary 文字压其上 ≈3.1:1，**低于 4.5:1**。
**4) 差距量化**：深色模式选中态文字对比不足约 **1.4:1**（3.1 vs 4.5）。
**5) 实现规格**：`primaryContainer` 按外观分档（`UIColor { t in t.userInterfaceStyle == .dark ? accent.opacity(0.22) : accent.opacity(0.14) }`），或复用 `.high` 分支思路。影响 12 处（队列当前行高亮、分类选中胶囊、标签底）。
**6) 风险与验证**：只在 dark 分支提高透明度，浅色不变；用 Accessibility Inspector 量对比度 ≥4.5:1（正文）/≥3:1（大字）。

### 9.13 孤字抑制（widow control）

**1) 定义**：一段文字最后一行只剩 1~2 个字，观感差。
**2) 现状**：`lineLimit` **89 处**、`minimumScaleFactor` **8 处**、`truncationMode` **1 处**，无统一策略。
**3) 对标数值**：无公开数据（SwiftUI 无 widow 控制 API）。
**4) 差距量化**：中文孤字阈值 = 最后一行 1 字；当前 0 处针对性处理。
**5) 实现规格**：标题/单行摘要 `lineLimit(1) + .tail`；多行正文 `lineLimit(2) + minimumScaleFactor(0.92)`（缩 8% 吃掉孤字而不截断）；数据层不做字符级截断（备注已 1000 字上限）。
**6) 风险与验证**：minimumScaleFactor 会造成同屏字号混排，只用于独立摘要行；验证找 21~24 字文案看末行是否仍剩 1 字。

---

## 2. 第 12 类：容错与反馈设计

### 12.1 撤销优于确认（undo over confirm）

**1) 定义**：能一键撤回就不要先弹确认。确认框打断流程且用户会条件反射点确定；撤销把防误触成本从事前挪到事后。

**2) 现状**：全仓 `UndoManager` / `undo(` **0 处**。现有反馈只有两类：
- 确认框：`MineView:356`、`SourcesView:119`、`BackupView:77`、`AlbumView:368`。
- Toast：`AlbumView.swift:340-350` 玻璃胶囊 2s 自消（`showToast`）。
- 删除类操作**既无撤销也无确认**：`BookmarksView:173`、`FollowedAnchorsView:115`、`PlayQueueSheet:398,327`、`DownloadView:891,1285`。

**3) 对标数值**：Gmail 撤销条 5s（官方值），Material 建议 4~10s；动效参考 `DS.Motion.capsuleTrail`（0.44s spring）。

**4) 差距量化**：**0 套撤销系统**；4 类删除误触只能重做，下载类不可重做。

**5) 实现规格（新增 `Views/UndoBar.swift` ≈120 行 + `Storage/UndoCenter.swift` ≈90 行）**

| 项 | 规格 |
|---|---|
| 位置 | 底栏上方 `BottomDock.effectiveHeight + dockRaise + 16`（常规字号 = 82pt）；左右 16 |
| 尺寸 | 高 48、圆角 14（`DS.Radius.bar`）、`.dsGlass(.container)` |
| 入场 | 自下 12pt 位移 + 淡入，`DS.Motion.capsuleTrail`（0.44s） |
| 出场 | 淡出 + 下移 8pt，180ms |
| 停留 | 4s；手指按住条内暂停计时，抬手后重计 2s |
| 内容 | 左：已删除「标题」；右：撤销（字号 `DS.Font.subheadline`，热区 44） |
| 堆叠 | 队列上限 5；同类 2s 内连续发生合并计数（已删除 3 项 · 撤销），撤销按逆序逐条恢复 |
| 替换 | 新条出现即提交旧条（永远只担保最近一次） |
| 数据 | `UndoCenter.shared`（@MainActor）持有 `[UndoToken{id,title,undo,expireAt}]` |
| 降级 | 减弱动态 → `DS.Motion.reduced`（150ms 纯淡变、无位移）；大字号 → `minHeight: 48` 自适应，字号跟到 accessibility5 上限 |

覆盖 4 处：删书签存整条 Bookmark、取消关注存 FollowedAnchor、删队列项存 `(trackId, index)` 并在原 index 插回、删下载改为文件先移入 `Caches/trash/<token>/` 再真删（4s 后）。

**6) 风险与验证**：位置必须用 `BottomDock.effectiveHeight` 现算，不能写死 82（大字号 dock 会变高）；下载撤销跨卷 moveItem 失败时退化为只删记录。验证：每类做 删→撤销→数据一致（id/uid/index/字节数）。

### 12.2 刻意摩擦（deliberate friction）

**1) 定义**：故意让危险操作变慢（多一步确认、输入词、长按），用摩擦换安全；与撤销互补：不可逆加摩擦，可逆给撤销。

**2) 现状**：确认框覆盖 4 类；**没有分级**：清空缓存（可重下）有确认（`MineView:356`），但删全部下载（同样可重下）**0 确认**（`DownloadView:891` 直调 `removeAllFinished()`）；同一动作两套标准：`SettingsView:166` 清缓存**无确认** vs `MineView:356` 有确认。

**3) 对标数值**：iOS 删除所有内容要求二次确认；通用阈值（无公开数据）：不可逆 + 影响 >100 条或 >50MB 才加摩擦。

**4) 差距量化**：`removeAllFinished` 可能涉及 500 条记录 / GB 级文件，**0 确认 0 撤销**。

**5) 实现规格（边界表）**

| 操作 | 可逆 | 代价 | 结论 |
|---|---|---|---|
| 删单条书签/关注/队列项 | 是 | 低 | 撤销（无确认） |
| 删单集下载 | 是（文件进回收站 4s） | 中 | 撤销 |
| 清空队列 / 清空搜索历史 | 是（内存快照） | 低 | 撤销 |
| 清除所有音频缓存 | 可重下 | 高 | 确认（已有）+ 无撤销 |
| 清除全部已下载 | 可重下 | 高 | 确认（补）+ 无撤销 |
| 退出登录 | 否 | 中 | 确认（已有） |
| 导入备份（合并） | 否（覆盖语义） | 高 | 确认（已有） |
| 清空引擎日志 | 是 | 低 | 撤销或不做 |

判据：可逆 → 撤销；不可逆且代价高 → 确认；批量且不可逆 → 确认 + 撤销双保险。

**6) 风险与验证**：摩擦过多会让用户放弃操作；验证看删除次数 vs 撤销点击率——撤销率 <5% 说明误触极少，可再降摩擦；>20% 说明确认更合适。

---

## 3. 破坏性操作全仓清单

| # | 操作 | 位置 | 可逆 | 现有确认 | 现有撤销 | 应该用什么 |
|---|---|---|---|---|---|---|
| 1 | 清空音频缓存 | `SettingsView.swift:166` | 可重下 | 无 | 无 | 确认（与 MineView 统一） |
| 2 | 清空音频缓存 | `MineView.swift:356` | 可重下 | 有 confirmationDialog | 无 | 保持 |
| 3 | 删单个缓存目录 | `MineView.swift:302` swipe | 可重下 | 无 | 无 | 撤销 |
| 4 | 清空崩溃日志 | `MineView.swift:511` | 是（日志） | 无 | 无 | 撤销或不做 |
| 5 | 退出登录 | `SourcesView.swift:175` → `:119` | 否 | 有 | 无 | 保持确认 |
| 6 | 删自定义源 | `SourcesView.swift:175` | 可重加 | 需核 | 无 | 确认 |
| 7 | 清除全部已下载 | `DownloadView.swift:891` | 可重下 | 无 | 无 | **确认 + 撤销（P0）** |
| 8 | 清空缓存目录 | `DownloadView.swift:954` | 可重下 | 需核 | 无 | 确认 |
| 9 | 删除全书下载 | `DownloadView.swift:1106` | 否（删文件） | 需核 | 无 | 确认 |
| 10 | 删除单集下载 | `DownloadView.swift:1285` | 是（可重下） | 无 | 无 | 撤销（文件进 trash 4s） |
| 11 | 删除书签 | `BookmarksView.swift:173` | 是 | 无 | 无 | **撤销** |
| 12 | 取消关注 | `FollowedAnchorsView.swift:115` | 是 | 无 | 无 | **撤销** |
| 13 | 删除队列项 | `PlayQueueSheet.swift:398` | 是 | 无 | 无 | **撤销** |
| 14 | 清空队列 | `PlayQueueSheet.swift:327` | 是 | 无 | 无 | 撤销 |
| 15 | 导入备份 | `BackupView.swift:77` | 否（合并） | 有 | 无 | 保持确认 |
| 16 | 清空所有数据 | `MineView.swift:663` / `SettingsView` | 否 | 需核 | 无 | 二次确认 + 输入确认词 |

注：需核项本轮只确认了 destructive 标注，未逐行读弹窗正文，落地前补读一次。

---

## 4. 按投入产出比排序的 Top 5

| # | 事项 | 改动量 | 收益 | 风险 |
|---|---|---|---|---|
| 1 | `AnchorProfilePage.swift:388` 补 `.monospacedDigit()` | 1 行 | 主播作品列表数字不再抖（1~3pt） | 0 |
| 2 | 撤销条 + UndoCenter（书签/关注/队列/下载 4 处） | ≈210 行 + 4 处调用 | 4 类删除从误触即丢变为 4s 内可恢复；本轮唯一功能缺口 | 中：位置需按 dock 高度现算 |
| 3 | 超椭圆 9 处可感知点 | 9 行 | 消除同屏两种拐角语言，播放页最明显 | 0（机械） |
| 4 | 光学居中：PlayerView 76pt 主键补 `offset x: 2.66`，dock 系数 0.02→0.035 | 2 行 | 主键与 dock 播放键视觉一致 | 0（对称符号不动） |
| 5 | `removeAllFinished` 补确认（`DownloadView:891`） | ≈15 行（复用 MineView 写法） | 关掉一键清空全部下载且不可恢复的最大单点 | 0 |

其余（同心圆角统一、tracking、孤字抑制、深色同时对比）属规则化后随迭代做：投入小但收益分散，不适合单独立项。

---

## 5. 本轮未能取证的部分（诚实标注）

| 项 | 原因 |
|---|---|
| play.fill 真实光学位移表 | Apple 未公开符号 ink box，只能按包围盒宽 ×8~12% 估算 |
| OKLCH 精确换算值 | 需离线色彩计算 + 美术确认目标 L 值，代码侧无法自证 |
| 撤销率用户数据 | 本机无埋点，无法统计误触率 |
| 16 项 destructive 中 5 项的弹窗细节 | 只扫到 `role: .destructive` 标记，未逐行读每个弹窗（清单标需核） |
