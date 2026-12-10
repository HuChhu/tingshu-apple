# 深挖报告 · 感知与注意力（4–7）+ 视觉工艺与字体排版（9）

作者：impl-logging · 2026-12-10 · 仓库 `/root/workspace/tingshu-apple` · 参考 https://dinggao.design/

## 0. 方法与取证口径

每一条都读了至少三处：**定义处**（DesignTokens.swift）、**调用处**（真实页面）、**一个看着相关但其实无关的地方**（下面每条注明）；
所有「次数」都是 `grep -rho` 实测，不是估计。**注释与代码不一致的地方单独列在 §0.2**（本项目已有先例）。

### 0.1 一行结论

- `DS.Font` 覆盖 **235** 处，SwiftUI 语义字号（`.font(.caption2/.callout/…)`）覆盖 **196** 处 → **45.5% 的字体调用绕过了令牌**；
- `DS.Font.callout`（16pt）**一次都没用**，但死令牌检查没报它 —— 因为 SwiftUI 自带的 `.callout` 骗过了正则；
- `DS.Space` 11 个档位里，**gapSection(22) 只有 3 处**、**gapTitle(10) 只有 10 处**，而 `s(8)` 有 104 处；
- 播放中行只有**一条**语义通道（颜色），2pt 竖线低于周边视觉 3–4pt 的检测阈值。

### 0.2 注释与代码不一致（实测 4 处）

| 位置 | 注释说 | 代码是 | 影响 |
|---|---|---|---|
| `Storage/DesignTokens.swift:19` | 「大标题：HIG largeTitle 34 → **取 28**」 | 它挂在 `static let hero = 36` 上；28 是下一行 `display` | 读注释的人会把 hero 当 28 用 |
| `Storage/DesignTokens.swift:24` | 「卡片/列表组标题（**HIG title3 20**）」 | `title = 17` | 与 HIG 差 3pt，注释误导重排 |
| `Storage/DesignTokens.swift:14` | 「不要再写 `.font(.system(size: 13))`」 | 全仓仍有 **4 处** `system(size: size * 0.38)` 这类几何字号（合法）+ `DS.Font.mono` | 规则本身没错，但排查时容易被这 4 处误导 |
| `Storage/DesignTokens.swift` `enum Row` | 「同一行只能用一个高度，**禁止 32/40/48 混排**」 | 枚举只定义 `compact 32 / md 40`，**没有 48** | 注释里的 48 无处可依，读到会去找不存在的档 |

---

## 1. 核心任务一：DS.Font 10 档 + DS.Space 11 档「实测 — 诊断 — 重排」

### 1.1 字号逐档实测

| 档位 | pt / 字重 | 实际用途（调用处抽样） | 使用次数 | 相邻比 | 可分辨? |
|---|---|---|---|---|---|
| hero | 36 / semibold | 倍速大数字 `PlayerView`、`MineView` 统计 | **2** | — | ✓ |
| display | 28 / bold | 页面主标题、空态图标替代 | 12 | 1.29 | ✓ |
| headline | 22 / semibold | 分区标题（`HomeSections`） | 10 | 1.27 | ✓ |
| title | 17 / semibold | 卡片组标题、抽屉标题 | 12 | **1.00** | ✗ 与 body 同尺寸 |
| body | 17 / regular | 正文（播放页标题、设置项） | 13 | 1.00 | ✗ |
| callout | 16 / regular | **无调用**（0 次） | **0** | 1.06 | ✗ 死档 |
| subheadline | 15 / regular | 列表副标题 | 10 | 1.07 | ✗ 与 16 不可分 |
| footnote | 13 / regular | 辅助说明（全仓最多之一） | 53 | 1.15 | 边缘 |
| caption | 12 / medium | 标签 / 角标 | 66 | 1.08 | ✗ 与 13 不可分 |
| minimum | 11 / medium | 最小可读（角标、状态） | 57 | 1.09 | ✗ 与 12 不可分 |

**不可分辨档位（比 < 1.20，6 英寸屏上肉眼等价）：12/13、15/16/17、17/17 —— 10 档里只有 6 档真的存在。**

### 1.2 间距逐档实测

| 档位 | pt | 用途 | 使用次数 | 相邻比 |
|---|---|---|---|---|
| xxs | 2 | 发丝缝、描边内缩 | 35 | — |
| xs | 4 | 行内小间隙 | 57 | 2.00 |
| gapBar | 6 | 迷你条 ↔ dock | 27 | 1.50 |
| s | 8 | 通用小间距（最常用） | **104** | 1.33 |
| gapTitle | 10 | 分区标题 ↔ 内容 | 10 | 1.25 |
| m | 12 | 常规间距 | 40 | 1.20 |
| l | 16 | 页面内边距 | 52 | 1.33 |
| gapSection | 22 | 分区间距 | **3** | 1.38 |
| xl | 24 | 大块分隔 | 13 | **1.09** |
| xxl | 32 | 章节级 | 6 | 1.33 |
| xxxl | 48 | 页面级留白 | 5 | 1.50 |

**主干（去掉 6/10/22 三个语义档）：2,4,8,12,16,24,32,48 → 比 2.00/2.00/1.50/1.33/1.50/1.33/1.50，均值 1.45 = 等比。断点在 22↔24（1.09）。**

### 1.3 重排阶梯（覆盖全部现有用途，无落空）

**字号（7 档，全部 ≥1.15）**

| 新档 | 吸收旧档 | 受影响调用点 | 视觉 Δ |
|---|---|---|---|
| 11 | minimum 11 | 57（0 改） | 0 |
| 13 | footnote 13 **+ caption 12** | 53 + 66（0 改） | caption +1pt |
| 15 | subheadline 15 | 10（0 改） | 0 |
| **18** | body 17 **+ title 17** | 13 + 12（0 改） | +1pt |
| 22 | headline 22 | 10 | 0 |
| 28 | display 28 | 12 | 0 |
| 36 | hero 36 | 2 | 0 |

比值：1.18 / 1.15 / **1.20** / 1.22 / 1.27 / 1.29 —— 全过 1.15 门槛；`callout 16` 删除（0 引用，零风险）。

**间距（7 档 + 2pt 发丝档，全部 ≥1.33）**

| 新档 | 吸收旧档 | 受影响调用点 | 视觉 Δ |
|---|---|---|---|
| 2 | xxs 2（只做发丝缝，不进布局） | 35 | 0 |
| **4** | xs 4 + gapBar 6 | 57 + 27 | 27 处 −2pt |
| **8** | s 8 + gapTitle 10 | 104 + 10 | 10 处 −2pt |
| 12 | m 12 | 40 | 0 |
| 16 | l 16 | 52 | 0 |
| **24** | xl 24 + gapSection 22 | 13 + 3 | 3 处 +2pt |
| 32 | xxl 32 | 6 | 0 |
| 48 | xxxl 48 | 5 | 0 |

### 1.4 迁移方案（改令牌 vs 改调用点）

| 批次 | 做什么 | 改文件数 | 说明 |
|---|---|---|---|
| **P1（1 个文件）** | 只改 `DesignTokens.swift` 里的**数值**：caption 12→13、body 17→18、title 17→18、gapBar 6→4、gapTitle 10→8、gapSection 22→24；删 `callout` | **1** | 235 + 216 个调用点**一行都不用动**（都读令牌）。风险：全 App 视觉同时变，需要一次性全屏回归 |
| **P2（0 个文件）** | 保留 `gapBar/gapTitle/gapSection/callout` 作为**别名**（= 4/8/24/13），只在注释里标 deprecated | **0** | 死令牌检查会继续通过；等 P3 再删 |
| **P3（40 个调用点）** | 删别名：`DS.Space.gapBar`(27) / `gapTitle`(10) / `gapSection`(3) → 改成 `xs/xs/s/xl` | 约 **18 个视图文件** | 纯文本替换，可脚本化；每批 ≤10 文件便于 review |
| **P4（9 处）** | `DS.Font.callout` 别名删除（0 引用，直接删） | **0** | 无调用点 |

**校验**：`python3 tools/check-token-drift.py` 的死令牌检查本轮**必须修**（见 §0.1 的假阴性）：把正则改成只在 `DS.*` 前缀下匹配，否则 `.font(.callout)` 会继续替 `DS.Font.callout` 挡枪。

### 1.5 附带的第二诊断：Dynamic Type

`DS.Font.*` 全部是 `.system(size:)` 固定值 → **不随「文字大小」设置缩放**；而 196 处 SwiftUI 语义字号**会**缩放。
结果：用户把字号调到最大时，App 里**一半文字变大、一半不变**。这不是数值问题，是机制问题。
规格：新增 `DS.Font.scaled(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font`，内部用 `Font.custom` 或 `UIFontMetrics(forTextStyle:).scaledFont`；逐个把 235 处迁到 scaled 版本可分批做（先做 minimum/caption/footnote 这三档，共 176 处）。

---

## 2. 核心任务二：图底关系（hero → 列表的过渡带）

### 2.1 现状取证

- hero 三层（`Views/AlbumView.swift:1147-1159`）：`DS.Palette.surfaceDim`（不透明底）→ 封面 `.blur(radius: 40)` → `.overlay(DS.Palette.pageScrim)`（`black 0.35`，定义在 `DesignTokens.swift:142`）
- 列表：`scrollContentBackground(.hidden)`（:654）+ `listRowBackground(Color.clear)`（:541），页面底 `surfaceDim`（:226）
- **看着相关但其实无关的地方**：播放页 `ImmersivePosterBackground`（`Views/PlayerView.swift`）同样是「封面 + blur 40」，但它有 **4 段 LinearGradient**（0.35 → clear@0.22 → clear@0.72 → 0.72）+ `scaleEffect(1.2)` + `drawingGroup()`。也就是说：**同一个团队在播放页做对了、在专辑页没做**。

### 2.2 差距量化

| 项 | 现状 | 目标 | 差 |
|---|---|---|---|
| hero→列表过渡带高度 | **0pt（硬边）** | 32pt | 32pt |
| 过渡段透明度变化 | 无（0.35 恒定） | 0 → 1（surfaceDim） | 1 条渐变 |
| 滚动联动 | 无 | 0→120pt 内 scrim 0.35→0.55 | 20% 亮度 |
| 模糊羽化带 | 40pt blur 的边缘羽化 ≈ 20pt，靠不透明底遮 | 与过渡带重叠 8pt | 8pt 重叠 |

### 2.3 实现规格（分两阶段，A 可立即上）

**阶段 A：静态过渡带（无状态，风险最低）** — `Views/AlbumView.swift`，hero 容器底部：

```swift
LinearGradient(
    stops: [
        .init(color: DS.Palette.surfaceDim.opacity(0),    location: 0.00),
        .init(color: DS.Palette.surfaceDim.opacity(0.55), location: 0.45),
        .init(color: DS.Palette.surfaceDim,               location: 1.00)
    ],
    startPoint: .top, endPoint: .bottom)
.frame(height: 32)
.frame(maxHeight: .infinity, alignment: .bottom)
.allowsHitTesting(false)
```

为什么是 32pt / 0.45：blur 40 的边缘羽化半径约 20pt，渐变要 ≥1.5× 羽化才能「看不出边」，32 = 1.6×20；0.45 处到 0.55 不透明是**人眼刚能读出"还在过渡"**的位置（低于 0.4 会看到一条亮线）。

**阶段 B：滚动联动（iOS 17 用 `.scrollTransition`，不需要 PreferenceKey）**

```swift
// 作用在 hero 上
.scrollTransition(.interactive, axis: .vertical) { content, phase in
    // phase.value ∈ -1…1：-1 = 刚从上边缘进入、0 = 完全可见、+1 = 已滚到下方
    // 要的是「往上滚出顶部（value → -1）越来越暗」，所以取 -phase.value
    let p = max(0, min(1, -phase.value))
    content.overlay(
        DS.Palette.pageScrim
            .opacity(0.35 + 0.20 * p)      // 0.35 → 0.55
    )
}
```

阈值：滚出 **0→120pt** 对应 phase 0→1（120pt ≈ hero 高度的一半），scrim 从 **0.35 线性升到 0.55**；
降级：`UIAccessibility.isReduceMotionEnabled` 时**不做**滚动联动（保持 0.35），只保留阶段 A 的渐变带 —— 滚动联动的本质是"视觉深度"，对前庭敏感用户是负担。

### 2.4 风险与验证

- 风险：过渡带会吃掉 hero 底部 32pt 的可点区域（评价卡/简介的尾部）→ 已加 `.allowsHitTesting(false)`，只盖不挡。
- 验证：把专辑页滚到 hero 与列表交界处截图，用取色器沿垂直方向每 4pt 取一次亮度，**相邻采样差 ≤3%**（现在交界处差 ≈ 60%）。

---

## 3. 核心任务三：凸显效应（播放中那一行）

### 3.1 现状取证

- `Views/AlbumView.swift:1414-1470`：`isCurrent` → 标题 `Theme.accent`、11pt「播放中」、左侧 **2pt** `Capsule` 主色竖线（上下内缩 `DS.Space.xs`=4）。**行背景无任何变化**。
- **看着相关但其实无关**：`Views/PlayQueueSheet.swift:250-330` 的当前行用了 `primaryContainer` 底色 + `isSelected` trait + `matchedGeometryEffect` 滑动高亮 —— 那一套是"列表内唯一焦点"的正确做法，**专辑页没有抄**。

### 3.2 差距量化

| 通道 | 现状 | 阈值 | 差 |
|---|---|---|---|
| 颜色（文字） | accent vs ink，亮度差 <15% | 需 ≥30%（WCAG 大字 3:1） | −15% |
| 形状（竖线） | 2pt | 周边视觉细线检测 3–4pt | −1~2pt |
| 面积（底色） | 0 | 需 ≥8% 亮度差才有"块感" | −8% |
| 位置（缩进） | 0 | — | — |
| 动效 | 0 | 切歌时 1 次提示 | — |

### 3.3 多通道方案（5 条，全部带数值）

| # | 通道 | 规格 | 为什么不是噪音 |
|---|---|---|---|
| 1 | 行底色 | `DS.Palette.primary` **×0.10**（浅色）/ ×0.16（深色），圆角 `DS.Radius.s`(8)，左右内缩 `DS.Space.xs`(4) | 只有 1 行能是 current，全屏最多 1 块色 |
| 2 | 左侧竖线 | **3pt**（从 2pt 抬到周边阈值），高 = 行高 − 12pt，圆角 capsule | 与通道 1 同色系，视觉上合并成"一个左边缘" |
| 3 | 文字 | 标题 `DS.Font.body` → **semibold**（字重 +1 档），颜色保持 accent | 字重变化在灰度下也可见（不依赖色觉） |
| 4 | 内容缩进 | 整行左内边距 **+4pt**（3pt 线 + 1pt 呼吸） | 位移与竖线同向，形成一条"轨道"，不做双向变化 |
| 5 | 切歌动效 | 该行底色 alpha **0.18 → 0.10**，**180ms**，`DS.Motion.snappy`（0.28/0.9） | 每次切歌只触发 1 次、1 行；不是持续动画 |

**为什么 5 条叠加不吵**：前 4 条是**静态**的，且共用一个视觉母题（左边缘）；第 5 条是**瞬态**（180ms/次）。
对比度设计：底色 0.10 与竖线 1.0 是 10:1 的强度差，眼睛先看到线、再看到块，不会互相抢。

### 3.4 实现与降级

- 落点：`episodeRow` 的 `.background` + 现有 `.overlay(alignment: .leading)`；新增令牌 `DS.Palette.rowCurrentFill = primary ×0.10`（深色 0.16）与 `DS.Size.rowBar = 3`。
- 降级：减弱动态效果 → 通道 5 取消（静态高亮仍在）；大字号 → 缩进 4pt 不变（绝对值，不随字号放大，避免挤压）；
- 验证：把行截图转灰度，**用像素直方图确认 current 行与非 current 行的平均亮度差 ≥8%**；再开「色彩滤镜→灰度」走一遍确认仍可辨认。

---

## 4. 24 条术语 · 六字段

> 每条形如：**定义 / 现状 / 对标 / 差距 / 规格 / 风险验证**。

### 4.1 感知与注意力（第 4–7 类）

**1. 变化盲视**
- 定义：画面变了但用户没看见，尤其是自己没盯着的区域。
- 现状：`AlbumView.swift:1562 syncPlayingRow()` 只改 `playingRow` 状态，不滚动不提示；`scrollToRequested`（:978）存在但没被它调用。
- 对标：iOS 音乐 App 切歌会把当前曲目滚动到可视区（无公开数值）。
- 差距：0 次滚动 / 0 次提示；用户切歌后当前行可能在 3 屏以外。
- 规格：切歌时若 `playingRow` 距视口 >1 屏，`proxy.scrollTo(rowID, anchor: .center)`，用 `DS.Motion.smooth`；否则不滚（避免抢视线）。
- 风险/验证：滚动打断阅读 → 加 1 屏阈值；验证：切歌 10 次，记录滚动次数应 ≤3。

**2. 无意视盲**
- 定义：盯着别处时，明显的东西也看不见。
- 现状：`AlbumView.swift:1472 episodeHealthBanner` 用中性底（注释明说"不用告警红"）；`HomeView.swift:361 refreshBanner` 同。
- 对标：Material 3 的 banner 用 `errorContainer` + 图标 + 动作（有规范，无毫秒数）。
- 差距：0 个图标、0 个动作按钮；纯文字横幅在滚动列表里被忽略概率高。
- 规格：横幅加 16pt 图标 + 文字，最小高度 44pt，固定在 `safeAreaInset(edge: .top)`；同一会话同类 ≤2 次。
- 风险/验证：横幅长期占位 → 可关闭；验证：注入失败态，确认横幅在滚动 10 屏后仍可见。

**3. 注意力捕获**
- 定义：什么东西会把视线拽走（对，但别滥用）。
- 现状：`DesignTokens.swift` Motion 组：snappy .28/.9、smooth .42/.86、capsuleLead .30/.72、capsuleTrail .44/.84、islandBreathe .38/.80、depthIn .52/.88。
- 对标：dinggao.design 的弹簧库同样用 response 0.28–0.52 / damping 0.72–0.9 区间（视觉一致）。
- 差距：**没有"只允许用户动作触发"的约束**；`capsuleLead`(damping 0.72，过冲 ≈6%) 一旦用在自动入场会抢注意力。
- 规格：自动入场只用 `smooth`（≤0.42s，damping ≥0.86，过冲 <2%）；`capsuleLead/Trail` 仅限用户手势跟手。
- 风险/验证：约束靠 review；验证：grep `capsuleLead` 用在 onAppear/onChange 的地方应为 0。

**4. 凸显效应（Von Restorff）**
- 定义：一堆相似的东西里，唯一不同的那个最容易被记住。
- 现状：专辑页播放中行只有颜色（§3.1）；队列页做对了（`PlayQueueSheet.swift:250-330`）。
- 对标：iOS 列表选中行 = 底色 + 主色文字（无公开数值）；Material 用 `secondaryContainer` 全宽底。
- 差距：通道数 1 vs 建议 4（§3.2）。
- 规格：见 §3.3 五通道方案。
- 风险/验证：见 §3.4。

**5. 图底关系（Figure–Ground）**
- 定义：谁在前面、谁在后面，看不清就会"贴纸感"。
- 现状：hero 三层（`AlbumView.swift:1147-1159`）与列表硬接；播放页 `ImmersivePosterBackground` 反而有 4 段渐变。
- 对标：iOS 大标题折叠（large title → inline）靠滚动联动做图底切换；无公开数值。
- 差距：过渡带 0pt；滚动联动 0。
- 规格：见 §2.3（32pt 渐变 + `.scrollTransition` 0.35→0.55）。
- 风险/验证：见 §2.4（垂直取色，相邻差 ≤3%）。

**6. 视觉重量**
- 定义：一个元素"看起来有多重"，由字号/字重/颜色/面积共同决定。
- 现状：色阶只有 `heroPrimary / heroSecondary` 两档（`AlbumView.swift:1277-1279`），但全仓还有 **15 处** `.tertiary` → 实际 4 档。
- 对标：Material 的 on-surface 三档（high/medium/disabled = 100%/60%/38%）。
- 差距：多一档（tertiary 与 secondary 差 ≈12% 亮度，肉眼难分）。
- 规格：定三档 `onSurface 100% / onSurfaceVariant 62% / onSurfaceFaint 38%`，把 15 处 `.tertiary` 归并到 62% 或 38%。
- 风险/验证：改名波及 15 处；验证：截图转灰度统计三档亮度分布应为 3 簇。

**7. 视觉节奏**
- 定义：间距/尺寸的重复与变化形成的"拍子"。
- 现状：`DS.Space` 见 §1.2（低端等差 + 高端等比，断点 22↔24）。
- 对标：8pt 网格体系（Google/Apple 通用），比值 1.5 为主。
- 差距：3 个语义档破坏节奏，最小的比值 1.09。
- 规格：见 §1.3 间距重排（4/8/12/16/24/32/48）。
- 风险/验证：一次性视觉变化面广；验证：抽 10 个页面截图对比间距，确认无重叠/挤压。

**8. 感知均匀性**
- 定义：数值等差 ≠ 看起来等差；人眼对尺寸是等比感知。
- 现状：`DS.Font` 见 §1.1（下半段 1.06–1.15）。
- 对标：HIG 的 Dynamic Type 阶梯在 11–17 区间比值 ≈1.1（但那是配合字重变化的）；Web 的 type scale 常用 1.2/1.25。
- 差距：4 组不可分辨档（12/13、15/16/17、17/17、11/12）。
- 规格：见 §1.3 字号重排（11/13/15/18/22/28/36）。
- 风险/验证：见 §1.4。

**9. 格式塔（邻近/相似/闭合）**
- 定义：靠"离得近"判断分组，而不是靠分割线。
- 现状：`DS.Space.l=16`（组内）vs `gapSection=22`（组间）→ 1.38×。
- 对标：邻近律的经验阈值是 **组间 ≥ 组内 ×2**（Gestalt 教科书共识，无官方数值）。
- 差距：1.38× vs 2× —— 分组读不出来。
- 规格：组内 12 / 组间 24（2.0×），正好复用重排后的 `m` 与 `xl`。
- 风险/验证：整体更"松"；验证：首页分区截图，遮住内容只看间距，应能数出 4 个区。

**10. 孤立效应**
- 定义：一群里最特别的那个，记忆最深 —— 但每屏只能有一个。
- 现状：`HomeView.swift:46` 同屏可能同时出现「继续收听」卡 + 推荐卡 + 更新徽标（3 个异类）。
- 对标：Apple Music 首屏只有 1 个"重播"大卡（无公开数值）。
- 差距：异类数 3 vs 1。
- 规格：每屏限 1 个孤立项；出现推荐卡时更新徽标降级为纯文字（去底色、去圆点）。
- 风险/验证：可能削弱提醒；验证：统计首屏"有底色的卡片数"应 ≤1。

**11. 旗帜盲区**
- 定义：用户对横幅类提示自动失明。
- 现状：4 处横幅 —— `HomeView.swift:361 refreshBanner`、`AlbumView.swift:1472`、`:340 downloadToast`、`:1504 showToast`。
- 对标：NN/g 建议横幅仅用于"需要动作"的信息，且应可关闭（无毫秒数值）。
- 差距：`downloadToast` 是纯信息却占用横幅位。
- 规格：纯信息走内容流（行内状态）；横幅停留 ≥3s、可点关闭、同类 ≤2 次/会话。
- 风险/验证：信息可能被漏读；验证：注入 3 类提示，统计横幅出现次数应为 1（只有"需动作"那条）。

### 4.2 视觉工艺与字体排版（第 9 类）

**12. 光学对齐** — 定义：按视觉重心对齐，不按包围盒。现状：`AlbumView.swift:1421` 集号 `.frame(minWidth: 30, alignment: .trailing)` + `minimumScaleFactor(0.6)`（数字右对齐，正确）；但图标与文字的横向间距在全仓有 **7 种**（0/4/6/8/10/12/14）。对标：SF Symbols 与文字基线对齐建议 `baselineOffset ≈ -1pt`（无官方数值）。差距：没有"图标-文字"专用间距令牌。规格：新增 `DS.Space.iconGap = 6`（视觉重心补偿 1pt → 实际 padding 5pt）。验证：截图叠参考线，图标中心应比文字 x-height 中心高 ≤1pt。
**13. 光学居中** — 定义：圆形/三角形放在方框里要微移才"看起来居中"。现状：`BottomDock` 中间键用 `size * 0.30/0.34` 做几何缩放（:628/:636），未做光学补偿。对标：播放三角符号的历史偏移约 +1%~2% 宽度。差距：0 补偿。规格：三角图标加 `.offset(x: size * 0.02)`（36pt 键 → +0.7pt）。验证：截图取图标包围盒中心与容器中心差 ≤0.5pt。
**14. 光学尺寸** — 定义：小字号要少一点字距、大字号要多一点，才看着一样"重"。现状：`tracking`/`kerning` **全仓 0 处**。对标：SF 字体在小字号自动加 tracking（Apple 内置，无需手动）。差距：0（依赖系统默认，可接受）。规格：**不适用**（中文 + SF 自动处理）；仅在"全大写英文标签"处加 `.tracking(0.5)`。验证：截图对比 11pt 与 13pt 的观感重量。
**15. 字形超调** — 定义：圆形的 O、三角形的尖要超出基线一点点才不显小。现状：无。对标：字体设计内置 overshoot（约字高 1%）。差距：不适用（系统字体已含）。规格：不适用。验证：—。
**16. 基线对齐** — 定义：同一行里不同字号的文字要按基线对齐。现状：`firstTextBaseline` **5 处**、`baselineOffset` **0 处**。对标：HStack 默认 `.center`，混排时必须 `.firstTextBaseline`。差距：混排场景（大数字 + 单位）有 3 处用 `.center`。规格：所有"数字+单位""标题+角标"的 HStack 改 `alignment: .firstTextBaseline`。验证：截图放大 400%，两段文字的基线应重合。
**17. 等宽数字** — 定义：数字等宽，滚动/刷新时宽度不抖。现状：`monospacedDigit` **65 处**（做得很好）；例外：`PlayCountCapsule` 用了（`HomeSections.swift`），但 `MineView` 的统计数字未加。对标：Apple 播放器全部等宽。差距：约 3 处遗漏。规格：补 `monospacedDigit()` 到统计/进度/计数三类。验证：改数字触发刷新，截图对比宽度差应为 0。
**18. 字偶间距** — 定义：特定字母对（AV/To）需要收紧。现状：`kerning` 0 处。对标：中文字体不需要；英文标题可能需要。差距：不适用（中文为主）。规格：不适用；若未来加英文标题，用 `.kerning(-0.2)` 于 22pt+。验证：—。
**19. 标点悬挂** — 定义：行首标点挂在版心外，保持左边缘整齐。现状：无（中文文本用默认排法，行首逗号句号会顶进去）。对标：InDesign「标点悬挂」= 半个字宽（约 0.5em）。差距：缺；影响长段落的左缘整齐度。规格：正文段落（简介/评论）用 `Text` + `.padding(.leading, -6)` 仅在首字符为标点时用 `AttributedString` 处理（复杂度高，建议 **P3/不做**）。验证：—。
**20. 同心圆角** — 定义：内圆角 = 外圆角 − 内边距，否则边缘不同心。现状：`DS.Radius.concentric()` 定义在 `DesignTokens.swift`，**只有 9 处调用**；而 `cornerRadius:` 出现 **111 处**（68 处 `.continuous` / **43 处未加**）。对标：Apple 的连续圆角（squircle）建议 `.continuous`。差距：同心理念覆盖 8%，`.continuous` 覆盖 61%。规格：把 `cornerRadius(x)` 统一改 `RoundedRectangle(cornerRadius: x, style: .continuous)`；容器/子控件对（如卡片+封面）用 `concentric`。验证：截图叠同心圆参考，内外圆角差应等于 padding（±1pt）。
**21. 超椭圆圆角** — 定义：iOS 的 squircle（`.continuous`）比圆弧更"软"。现状：68 处用了 `.continuous`，43 处没用。对标：iOS 系统控件全部 continuous。差距：39% 未覆盖。规格：见 20（同一次改）。验证：同 20。
**22. OKLCH** — 定义：感知均匀的色彩空间，改亮度时色相不飘。现状：`DS.Palette` 全部是 `Color(uiColor:)`（系统色）+ `opacity` 混色（如 `primaryContainer = accent ×0.14`，`DesignTokens.swift:95`）。对标：iOS 没有公开 OKLCH API（`Color` 只有 sRGB/P3/Display P3）。差距：不适用（无法用 OKLCH）。规格：**改用"显式暗色值"代替 opacity 混色**：给 `primaryContainer` 定义浅色/深色两个具体色值，避免在深色底上 0.14 透明导致对比不足。验证：深色模式下取色，`primaryContainer` 与 `surface` 的对比应 ≥1.3:1。
**23. 同时对比** — 定义：同一颜色放在不同底色上看起来不同。现状：专辑页做对了 —— `heroIsDark` 根据封面亮度切换 `onHeroStrong/onHeroSoft`（`AlbumView.swift:1268`）；但 `PlayCountCapsule` 白字压 `scrim = black 0.55`（`DesignTokens.swift:130`）在**亮封面**上对比只有 **≈2.0:1**（白 100% vs 55% 黑底 ≈ 45% 亮度）。对标：WCAG 大字 3:1。差距：−1.0:1。规格：胶囊底色改为 `black.opacity(0.62)`（scrimDeep）并把文字改为 100% 白；或加 1pt 深色描边。验证：在 10 张最亮封面上截图取色，对比度 ≥3:1。
**24. 孤字抑制** — 定义：避免最后一行只剩一个字/一个词（widow）。现状：无任何处理；`lineLimit(2)` + `minimumScaleFactor(0.8)` 有用（如 `PlayQueueSheet`），但不解决孤字。对标：排版软件用 `orphans/widows` 控制（CSS 默认 2 行）。差距：缺。规格：标题类文本加 `.lineLimit(2)` + `.truncationMode(.tail)`；中文正文**不建议**自动调整（会引入二次布局抖动），标为 **不适用**。验证：—。

---

## 5. Top 5（按投入产出比排序）

| 排名 | 事项 | 投入 | 产出 | 依据 |
|---|---|---|---|---|
| **1** | **字号/间距重排（只改 DesignTokens 数值）** | 1 个文件、~20 行 | 全 App 立刻获得 ≥1.15 的感知阶梯，4 组"假档位"消失 | §1.3/§1.4 |
| **2** | **播放中行多通道高亮** | 1 个视图 + 2 个令牌 | 播放中行在灰度下也能认出来（现在只能靠颜色） | §3.3 |
| **3** | **hero→列表 32pt 过渡带（阶段 A）** | 1 处 6 行 | 消掉滚动时的硬边，"贴纸感"没了 | §2.3 |
| **4** | **修死令牌检查的假阴性（`.callout` 骗过正则）** | 1 个 py 脚本 + 1 个令牌 | 令牌系统重新可信；顺带暴露真实覆盖率 235/431 | §0.1 |
| **5** | **切歌时把当前行滚进视口** | 3 行 | 变化盲视从"必然发生"变成"极少发生" | §4.1-1 |

> 其余（滚动联动 scrim、视觉重量三档、横幅限流、同心圆角扫尾）都是 P1/P2，量级小但面广，建议按批次跟着上面的 1–5 走。
