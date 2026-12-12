# 液态玻璃一致性审计（2026-12-11）

仓库：`/root/workspace/tingshu-apple`　范围：`ios/ios-shell/**/*.swift` + `Shaders/LiquidGlass.metal` + `DESIGN.md` / `HANDOFF.md`
性质：**只读审计**。本文件是唯一写入物；未改任何 `.swift` / `.metal`，未改版本号，未跑 `git` / CI。
前置依据：`HANDOFF.md` 29.4（已吸收）、第 31 章（不采用）、31.1（shader 最后结论）、20.8；`DESIGN.md` Elevation & Depth（:285-305）。

> 行号口径：取 **2026-12-11 03:57 工作区状态**，公共前缀 `ios/ios-shell/` 一律省略。
> 审计期间 `Storage/DesignTokens.swift`（672 → 734 行，新增 `DSRevealModifier`）与 `Views/PlayerView.swift`（03:57 有写入）
> 被并行任务改动过，玻璃段行号已按新文件重算；落地前请再 `grep -n` 一次。
> **未做真机验证**：所有结论来自代码事实（调用点、令牌值、分支条件）。凡是需要看渲染结果的判断，都放在表 3 或真机检查表，
> 不写成「已确认」。

---

## 0. 结论摘要

1. **玻璃入口收敛是成功的，例外是 5 组手写配方。** 17 处 `.dsGlass(` 全部走 `DSGlassModifier`（`Storage/DesignTokens.swift:692-745`），
   但 `BrowseView.swift:810/811/815/818`、`:867/868/872/875`、`:892/893/897`、`BottomDock.swift:159-160`、
   `RecommendPrefsView.swift:101` 绕过入口自取 `DS.Glass.blur/fill/edge/specular`。后果不是造型，而是**它们不响应「降低透明度」**——
   `dsGlass` 在该开关下换成不透明 `DS.Palette.surface`（`DesignTokens.swift:720-723`），这 5 组仍留半透明材质。
2. **每屏 `layerEffect` 红线（≤2）当前不可能被突破，最坏是 1。** 三个底部档位互斥：自绘 dock 档只有 dock 胶囊一颗，
   iOS 17–25 系统档只有迷你条一颗，iOS 26 配件档 `drawsOwnGlass: false` 一颗都没有，且全部以 `ting.glass.experimental.v1` 为前提。
   被突破的是另一条红线：**「玻璃不叠玻璃」共 4 处**（表 2 G-01）。
3. **`HANDOFF.md` 31.1 的结论被代码遵守了**：shader 物理参数近两周零改动，`strength/dispersion/frost` 在两条调用点上完全一致
   （`MiniPlayerBar.swift:254`、`BottomDock.swift:1088` 都是 `0.5 / 0.12 / 0.12`）。本审计**不建议再动物理参数**。
4. **文档漂移 4 条，全在玻璃语义上**：tint 0.22 已过时（代码 0.16，`DesignTokens.swift:429`，`HANDOFF.md:1497` 也已写 0.16，只有 `DESIGN.md` 没跟上）、
   迷你条圆角文档 14 / 代码 28 与 24、中央播放键文档 58 / 代码 48、代码注释里的调用点数（18 / 11）也过时。
5. **最该先修的一条：`UndoBar.swift:169` 那层手写阴影。** 它只是一行删除，但删掉的是整个玻璃体系里
   唯一一处「令牌改过、调用点没跟着改」的旧数值（0.18/12/6 vs 令牌 0.12/15/10），且它在深色模式下最显脏。

---

## 1. 计数口径（自检基线）

```bash
cd ios/ios-shell
grep -rn '\.dsGlass('  --include=*.swift . | wc -l   # 18
grep -rn '\.dsGlass('  --include=*.swift . | grep -c '///'   # 1（DesignTokens.swift:749 文档注释）
grep -rn '\.liquidGlass(' --include=*.swift . | wc -l # 3（2 处调用 + LiquidGlass.swift:148 的 ShaderLibrary 引用）
```

| 项 | 任务书口径 | 实测 | 说明 |
|---|---|---|---|
| `.dsGlass(` | 18 | **17 处代码调用 + 1 行注释 = 18 个 grep 命中** | 任务书的 18 把注释行算进去了 |
| `.liquidGlass(` | 2 | **2 处调用**（`MiniPlayerBar.swift:254`、`BottomDock.swift:1088`） | 第 3 个命中是 `ShaderLibrary.liquidGlass` |
| `.layerEffect(` | — | **1 处**（`LiquidGlass.swift:147`），仅经 `LiquidGlassModifier` 可达 | 两个 wrapper 都受实验开关控制 |
| 玻璃入口合计 | 20 | **19**（17 + 2） | 差 1 = 注释行 |

`DSGlassModifier` 定义：`Storage/DesignTokens.swift:692-745`；`dsGlass` 简写：`:750`（带标签重载 `:757`）。

---

## 2. 逐屏 layerEffect / dsGlass 层数

| 屏 / 档位 | 结构来源 | layerEffect（实验开 / 关） | dsGlass 层数 | 判定 |
|---|---|---|---|---|
| iPhone 竖屏，自绘 dock 档 | `ios_shellApp.swift:184-185` → `BottomDock.swift:503/506/526/754` | **1 / 0** | **3**（胶囊 1 + 透镜 + 播放键） | layerEffect ✓；**深度 2 ✗** |
| iOS 17–25 系统 Tab 档，迷你条展开 | `ios_shellApp.swift:231-245`（`safeAreaInset` 分支，`:240` 挂条）→ `MiniPlayerBar.swift:89/133` | **1 / 0** | **2**（底板 + 播放键） | layerEffect ✓；**深度 2 ✗** |
| iOS 17–25 系统 Tab 档，迷你条收起 | `MiniPlayerBar.swift:204` | 1 / 0 | 1 | ✓ |
| iOS 26 配件档 | `ios_shellApp.swift:219-225`，`drawsOwnGlass: false` | **0 / 0** | 0 | ✓（系统托盘自带玻璃） |
| 全屏播放页 | `PlayerView.swift` 7 处 | 0 / 0 | 7（全部 L1 兄弟，深度 1） | ✓ |
| Bookmarks / Download / FollowedAnchors / PlayQueueSheet | 上述档位 + `UndoBar.swift:168`（`.undoBar()` 挂载在 `UndoBar.swift:216-217`） | 1 / 0 | **4**（dock 3 + 撤销条 1） | layerEffect ✓；L2 常驻数到 3（见表 3 T-05） |

**结论**：`DESIGN.md:301`「Metal liquidGlass 只允许 L2，同屏 ≤2 个」**成立**；
`DESIGN.md:300`「同子树 dsGlass 深度 ≤1；玻璃不叠玻璃」**在 4 处被违反**（表 2 G-01）。

---

## 3. 表 1 · 调用点清单（19 条，逐条 `grep -n` + 上下文 5 行核对）

| # | 位置 | 控件 / 用途 | material | radius | tint | 降级路径 | 风险 |
|---|---|---|---|---|---|---|---|
| 1 | `Views/PlayerView.swift:377` | 顶栏「功能」44×44 | `.control` | `DS.hitTarget/2` = 22 | nil | dsGlass 自带 reduce→surface | 与 #2 同值不同写法 |
| 2 | `Views/PlayerView.swift:392` | 书签 44×44 | `.control` | `22` 字面量 | nil | 同上 | 字面量 22 非令牌（圆，见 §7.1） |
| 3 | `Views/PlayerView.swift:408` | 收起 44×44 | `.control` | `22` | nil | 同上 | 同上 |
| 4 | `Views/PlayerView.swift:569` | A-B 复读 44×44 | `.control` | `DS.hitTarget/2` | nil | 同上 | — |
| 5 | `Views/PlayerView.swift:815` | **主播放键 76** | `.control` | `38` | **无 tint**，主色靠 `:816 .background(Circle…)` 垫在玻璃后 | reduce 时底色被不透明面盖住 | **G-03：降透明度丢主色** |
| 6 | `Views/PlayerView.swift:855` | 侧键 ×2，52×52 | `.control` | `26` | nil | dsGlass | ✓ |
| 7 | `Views/SourcesView.swift:332` | 主页源 Menu label | `.control` | `Layout.radiusImage` = 8 | nil | dsGlass | ✓ |
| 8 | `Views/MiniPlayerBar.swift:14`（`MiniGlass` 封装，实际用在 `:133` 播放键 40×40） | 迷你条播放键 | `.control` | `DS.Radius.full` | `DS.Palette.primaryContainer` | 展开态叠在 `:89` 底板上 | **G-01(d)** |
| 9 | `Views/MiniPlayerBar.swift:256` | 迷你条底板（默认路径） | `.container` | 展开 28（`:89` 传 `DS.Radius.xl`）/ 收起 24（`:66`） | nil | 实验开走 `:254` liquidGlass | 与 `DESIGN.md:369`「14」不符（G-05） |
| 10 | `Views/BottomDock.swift:526` | 选中透镜 | `.control` | `lensRadius` = lensH/2 | `DS.Palette.primaryContainer` | dsGlass | **G-01(b)** |
| 11 | `Views/BottomDock.swift:754` | 中央播放键 48 | `.elevated` | `size/2` = 24 | nil | dsGlass | **G-01(c)** |
| 12 | `Views/BottomDock.swift:1090`（`DockGlassStyle`，实际用在 `:506`） | dock 胶囊（默认路径） | `.container` | `glassRadius` = dockH/2 = 28 | nil | 实验开走 `:1088` liquidGlass | ✓ |
| 13 | `Views/AlbumView.swift:352` | 下载 toast（临时 L2） | `.container` | `DS.Radius.full` | nil | dsGlass | 与 dock/撤销条同屏时 L2 到 3（T-05） |
| 14 | `Views/MultiSourceSearch.swift:459` | `GlassButtonStyle` chip | `.control` | `Layout.radiusImage` = 8 | nil | dsGlass | 按压 `opacity 0.75` 把阴影一起淡出（T-03） |
| 15 | `Views/AnchorProfilePage.swift:336` | 分段控件**选中** chip | `.control` | `DS.Radius.full` | nil | dsGlass | **G-01(a)** |
| 16 | `Views/AnchorProfilePage.swift:346` | 分段控件托底 | `.container` | `DS.Radius.full` | nil | dsGlass | 同心 ✓（内 full / 外 full） |
| 17 | `Views/UndoBar.swift:168` | 撤销条 48 | `.elevated` | `DS.Radius.bar` = 14 | nil | dsGlass | **G-02：外面又叠一层旧阴影** |
| 18 | `Views/MiniPlayerBar.swift:254` | 实验真玻璃（底板） | liquidGlass | 同上 | `.clear` | iOS26→Native / <17→ultraThin / reduce→surface | 默认关 ✓ |
| 19 | `Views/BottomDock.swift:1088` | 实验真玻璃（胶囊） | liquidGlass | 同上 | `.clear` | 同上 | 默认关 ✓ |

三条与入口同源但**不经 dsGlass** 的玻璃：`BrowseView.swift:810/811/815/818`、`:867/868/872/875`、`:892/893/897`（G-04）、
`BottomDock.swift:159-160`（G-06）、`RecommendPrefsView.swift:101`（G-04）。

---

## 4. 表 2 · 确认缺陷（代码事实，非猜测）

### G-01 玻璃套玻璃 ×4（违反 `DESIGN.md:300`）

| 子项 | 内层 | 外层 | 证据 |
|---|---|---|---|
| a | `AnchorProfilePage.swift:336` `.dsGlass(.control)` | `:346` `.dsGlass(.container)` | 同一个 `segmented` 视图体内，`:325-347` |
| b | `BottomDock.swift:526` `.dsGlass(.control, tint:)` | `:506` `.modifier(DockGlassStyle)` → 实验开时是 **layerEffect** | 同一个 `ZStack`，`:503-527` |
| c | `BottomDock.swift:754` `.dsGlass(.elevated)` | 同上 `:506` | `centerPlayButton` 叠加在胶囊上，`:748-755` |
| d | `MiniPlayerBar.swift:133` `MiniGlass(enabled: drawsOwnGlass)` | `:89` `glassBackdrop` | 同一 `ZStack`，`:88-90`；`drawsOwnGlass` 默认 true（`:43`），系统档才传 false |

d 的讽刺点：文件自己在 `:37` 写了「drawsOwnGlass: false 关掉组件自己的底，否则会叠成两层玻璃」，
但那只挡住了「底板叠底板」，没挡住「播放键叠底板」。

**最小补丁（不改令牌，只删第二层配方）**

```swift
// a) AnchorProfilePage.swift:335-338 —— 选中 chip 只保留「填充 + 顶部高光」
.background {
    if on {
        Capsule(style: .continuous)
            .fill(DS.Palette.primaryContainer)
            .overlay(alignment: .top) { DS.Glass.specular(for: DS.Radius.full) }
    }
}

// b) BottomDock.swift:526-527 —— 透镜同样降为「填充 + 高光」，主色描边保留（:527-533 不动）
Capsule(style: .continuous)
    .fill(DS.Palette.primaryContainer)
    .frame(width: lensWidth, height: lensH)
    .overlay(alignment: .top) { DS.Glass.specular(for: lensRadius) }

// c) BottomDock.swift:751-754 —— 播放键改实心面，凸起靠直径 + 已有阴影？不：圆内不放阴影，
//    靠 :756 起的封面与 :769 起的暗压层建立存在感
Circle()
    .fill(DS.Palette.surface)
    .frame(width: size, height: size)
    .overlay(alignment: .top) { DS.Glass.specular(for: size / 2) }

// d) MiniPlayerBar.swift:133-140 —— 删掉 MiniGlass，统一成配件档已有的写法
.background { Circle().fill(DS.Palette.primaryContainer) }
```

注意 b/c 的取舍：透镜和播放键失去 dsGlass 的双层阴影后，「浮起」感会降一档。这是**规范内的代价**——
`DESIGN.md:305`「禁止玻璃上再加玻璃」，`:388`「禁止再加一层光/阴影/渐变解决层次」。
若真机上凸起感不够，正确做法是调直径/主色浓度，不是把 dsGlass 加回去。

### G-02 撤销条第三层手写阴影，且是旧数值（`UndoBar.swift:169`）

- 事实：`:168` `.dsGlass(.elevated, radius: DS.Radius.bar)` 已经套了 `DS.Glass.shadow()` 的双层阴影（`DesignTokens.swift:741-742`），
  紧接着 `:169` 又 `.shadow(color: .black.opacity(0.18), radius: 12, y: 6)`。
- 旧数值证据：`DesignTokens.swift:510` 注释原文「原来 0.18/12/6 又黑又紧，是『投影』不是『接触阴影』」——
  `:169` 用的正是这套被否决的值，令牌改成 `0.12/15/10 + 0.06/2/1`（`:513-514`）时漏了这里。
- 影响：撤销条是同屏第二块浮层，阴影比 dock 重一档；深色模式下与 `scrimDeep` 叠加最容易发脏。

```swift
// 最小补丁：删掉 UndoBar.swift:169 这一行，什么都不用加
.frame(height: 48)
.dsGlass(.elevated, radius: DS.Radius.bar)
```

### G-03 主播放键在「降低透明度」下丢主色（`PlayerView.swift:815-816`）

- 事实：主色是垫在玻璃**后面**的 `:816 .background(Circle().fill(DS.Palette.primary.opacity(0.38)))`；
  `DSGlassModifier` 在 `reduceTransparency` 时把形状填成不透明 `DS.Palette.surface`（`DesignTokens.swift:720-723`），
  这层不透明面会把 `:816` 的主色圆完全盖住 → 主键从「主色玻璃键」变成「中性面键」。
- 对照：迷你条播放键（`MiniPlayerBar.swift:135`）和 dock 透镜（`BottomDock.swift:526`）走的是 `tint:` 参数，
  reduce 分支里 `if let tint { shape.fill(tint) }`（`DesignTokens.swift:723`）——**同一意图，两套降级结果**。

```swift
// 最小补丁（1 行）：走 tint 参数，删掉垫在后面的主色圆
.dsGlass(.control, radius: 38, tint: DS.Palette.primary)
// 删掉：.background(Circle().fill(DS.Palette.primary.opacity(0.38)))
```

副作用要说清：`tint` 层画在材质**之上**（`DesignTokens.swift:727`），正常模式下主键会比现在更「实」，
需真机对照一次。若要求正常模式零差异，替代方案是把主色圆移进 `ZStack` 内容层（玻璃之前），
两条路径都能保住颜色，但同样会改变正常模式的叠加位置——**没有既零差异又修好降级的改法**，这是「色垫在玻璃后」这个模式的固有代价。

### G-04 5 组手写玻璃配方绕过唯一入口（违反 `DESIGN.md:299`）

| 位置 | 拼了什么 | 少了什么 |
|---|---|---|
| `BrowseView.swift:810-811` + `:815` + `:818` | `blur(.control)` + `fill(.control)` + `edge(.full)` + `specular(.full)` | **没有 reduceTransparency 分支**、没有阴影、不受令牌后续改动影响 |
| `BrowseView.swift:867-868` + `:872` + `:875` | 同上（模式透镜） | 同上 |
| `BrowseView.swift:892-893` + `:897` | `blur(.container)` + `fill(.container)` + `edge(.full)` | 同上（`:889` 注释已说明「不加高光避免抢透镜」） |
| `BottomDock.swift:159-160` | `Rectangle().fill(DS.Glass.blur(.container))` | 同上（见 G-06） |
| `RecommendPrefsView.swift:101` | `.background(DS.Glass.blur(.container))` | 同上 |

后果是具体的、不是审美的：开启「降低透明度」后，同一屏里 dsGlass 的 chip 变成不透明面，
而 BrowseView 的 chip 仍是毛玻璃 → **同一个 App 两套无障碍表现**。

```swift
// BrowseView.swift:805-821 —— 未选中 chip 整体换成唯一入口
private func chipBackground(selected: Bool) -> some View {
    Capsule(style: .continuous)
        .fill(selected ? AnyShapeStyle(DS.Palette.primary)
                       : AnyShapeStyle(Color.clear))
        .modifier(GlassChipIfNeeded(selected: selected))   // 见下，或直接：
}
// 更小的一步（不动函数签名）：把 :815-818 三个 overlay/ZStack 换成
Color.clear.dsGlass(.control, radius: DS.Radius.full)
```

`AnyShapeStyle` 只是为了让三元表达式类型一致；若嫌重，写成 `if selected { … } else { … }` 更直白。

### G-05 文档 ↔ 代码漂移（玻璃语义 4 条）

| # | 文档说法 | 代码事实 | 处置 |
|---|---|---|---|
| 1 | `DESIGN.md:303`、`:402`「dsGlass scheme 浅色 0.22 … 目标 0.16，修之前以实际渲染路径为准」 | `DesignTokens.swift:429` 已是 **0.16**，两个重载都改了（`:411` / `:429`）；`HANDOFF.md:1497` 也写「浅色 tint 当前是 0.16」 | 删掉这两句「待修」表述 |
| 2 | `DESIGN.md:369`「MiniPlayerBar … 圆角 14」 | `MiniPlayerBar.swift:89` 传 `DS.Radius.xl` = **28**（展开），`:66` `collapsedRadius = DS.Radius.xl - 4` = **24**（收起）。`DS.Radius.bar` = 14 只在撤销条用（`UndoBar.swift:168`） | 文档改成 28 / 24，或代码改回 14——二选一，别一边一半 |
| 3 | `DESIGN.md:368`「中央播放键直径 58」 | `BottomDock.swift:461-467`：`min(cap + 8, max(44, cap - 8))`，`cap = 56` → **48**；`:465` 注释也写 48 | 文档改 48（58 是已被替换的旧值） |
| 4 | 代码注释「18 个调用点」（`DesignTokens.swift:512`）、「11 处 dsGlass 控件」（`:539`） | 实测 **17** 处 | 注释跟着改数字，否则下一轮审计又要重算 |

改文档不违反本轮约束（只写这一个 md），但**不能顺手改 DESIGN.md**——它由 `tools/design-token-sync.py` 管
（`DESIGN.md:400-402`），手改会在 `--check` 时报 diff。建议单开一个「文档校准」任务，跑
`python3 tools/design-token-sync.py --render DESIGN.md` 后再补 2/3/4 这三条人工口径。

### G-06 dock 底部补片与胶囊降级不同源（`BottomDock.swift:159-160` vs `:506/1088`）

- 事实：胶囊走 `DockGlassStyle`（实验开 = shader，关 = dsGlass，reduce 时 dsGlass 会变不透明）；
  补片固定 `DS.Glass.blur(.container)`（`:160`），**不读 `glassExperimental`，也不读 `reduceTransparency`**。
- 观感后果：`reduceTransparency` 打开时，胶囊变成不透明 `surface`、补片仍是半透明材质 → home indicator 那一段与胶囊之间出现一道分界；
  实验玻璃打开时，胶囊是折射、补片是模糊 → 同一条带子两种材质。
- 这一条我标「确认」是因为**两条分支的条件不同源**是代码事实；分界看不看得出来要真机（检查表 #7）。

```swift
// BottomDock.swift 内（补片所在 view）
@Environment(\.accessibilityReduceTransparency) private var reduceTransparency
…
Rectangle()
    .fill(reduceTransparency ? AnyShapeStyle(DS.Palette.surface)
                             : AnyShapeStyle(DS.Glass.blur(.container)))
```

若还想让实验档也一致：补片改 `liquidGlass(radius: 0, …)`，代价是该屏 layerEffect 从 1 变 2——
**仍在红线（≤2）内**，但会重新吃到 P1 性能回退的原始问题（`MiniPlayerBar.swift:246-248` 记录「用户反馈非常卡」），不建议默认开。

---

## 5. 表 3 · 疑似但未证实（写清还缺什么证据）

| # | 疑点 | 代码事实 | 缺的证据 |
|---|---|---|---|
| T-01 | `maxSampleOffset` 与 shader 用了**两套 band 公式** | `LiquidGlass.swift:125` `band = max(8.0, radius*0.9)`；`LiquidGlass.metal:78` `band = clamp(minSide*0.15, 4, 24)`。dock（56 高、r=28）上 SwiftUI 预留 ≈16.7pt，shader 实际只需要 ≈4.7pt | 帧时间 / GPU 计数器对比。结论大概率只是「多采样、不裁边」，但没测过就不写成缺陷 |
| T-02 | iOS 26 原生路径的 tint 未按 0.10 / 0.18 缩放 | shader 路径 `LiquidGlass.swift:132-134` 把 tint 乘 0.10/0.18；原生路径 `NativeGlassBackground.swift:55` 原样传 | 现在两处调用都传 `.clear`（`:254` / `:1088`），**当前无影响**；将来谁给 glass 传 tint，两条路径会立刻分叉 |
| T-03 | 按压态把阴影一起淡出 | `MultiSourceSearch.swift:459-462`：`.dsGlass(...)` → `.opacity(0.75)` → `.scaleEffect(1.06)` | 需要真机慢动作对比「按下时玻璃阴影是否跟着消失」。若消失，圆钮会有「陷进背景」的错觉 |
| T-04 | 全屏播放页打开时，底层 dock 的实验 layerEffect 是否仍在每帧采样 | `ios_shellApp.swift:119-127` 用 `fullScreenCover` + 底层 `scaleEffect(0.96)`（`:108`），底层视图未被移除 | Instruments / `GLASS` 日志（`LiquidGlass.swift:100-109`）只记路径不记帧率，需要加一次性帧时间打点才能判断 |
| T-05 | 同屏 L2 玻璃可以到 3 个 | `AlbumView.swift:352` 的 toast 与 `UndoBar.swift:168` 的撤销条都可能与 dock 同屏；`DESIGN.md:368` 只写了「1 个常驻 L2 + 迷你条 1 个」，没覆盖**临时**浮层 | 需要产品/设计口径：临时浮层算不算第 3 个 L2。这是规格空白，不是代码 bug |
| T-06 | `DS.Glass.edge(for:)` / `edge(for:scheme:)` 的 `radius` 参数从未使用 | `DesignTokens.swift:443-450`、`:453-464` 函数体只读 `scheme` / `contrast` | 无害（1pt 描边本来就跟半径无关）。**建议保持**，删参数会波及 17 个调用点 |
| T-07 | `specular` 在 `DS.Radius.full` 下内缩退到 8pt | `DesignTokens.swift:537-543`：`radius >= 100 ? DS.Space.s : radius*0.6` | 分段控件的胶囊（`:336/346`）高光长度是否与 dock 透镜（`lensRadius` ≈ 16）视觉一致，需并排截图 |

---

## 6. 不要改清单（本轮明确不建议动的）

按 `HANDOFF.md` 29.4 / 第 31 章 / 31.1 逐条对齐，**提建议时不要碰这些**：

1. **shader 物理参数全部保持**：`band = clamp(minSide*0.15, 4, 24)`（`LiquidGlass.metal:77-78`）、
   折射拆「整体 0.11 + 边缘 0.89」与 `pow(edge, 2.6f)`（`:94`）、色散方向 R < G < B（`:108-110`）、
   rim `pow(edge, 2.2)`（`:136`）、双层描边 1.5pt / 1.5–5pt（`:143-147`）、alpha `0.90 + 0.10*edge`（`:150`）。
   理由：`HANDOFF.md:2040-2057` 已列 5 条已完成的物理修正，再调属于重做。
2. **实验玻璃默认关**：`SettingsView.swift:23-24`、`MiniPlayerBar.swift:72-73`、`BottomDock.swift:1081`，
   共用 key `ting.glass.experimental.v1`。`HANDOFF.md:2035`「再做一个全局玻璃实验开关并默认打开」明确不采用。
3. **不做全屏折射 / 逐卡折射 / 27 种 WebGL 效果**：`HANDOFF.md:2026-2027`；会打破每屏 ≤2 与帧预算。
4. **不在 iOS 17–25 假装有 `UIGlassEffect`**：`HANDOFF.md:2033`；旧系统继续走 dsGlass 材质降级。
5. **不给原生玻璃的父视图加 `mask` / `opacity` / `clipShape`**：`NativeGlassBackground.swift:6-10`、
   `LiquidGlass.swift:77-79`（Apple 明说会失效甚至抛异常）。
6. **不改 `DS.Glass.shadow()` 的 0.12/15/10 + 0.06/2/1**：`DesignTokens.swift:507-514` 已是规范值，
   一处改动 17 个调用点受益；要修的是 `UndoBar.swift:169` 那层**旧的**，不是令牌。
7. **不改 `specularInset` 的 0.6**：`DesignTokens.swift:537-543` 记录了 Y1 把它改成 0.35 又回退的经过。
8. **不动 `DS.Glass.Row` 32 / 40**：`DesignTokens.swift:526-531`，`DESIGN.md:302`。
9. **不把 dsGlass 换成 Metal**：`HANDOFF.md:31.1`「不建议继续把主要时间花在玻璃物理上」；
   默认路径必须是零 GPU（`BottomDock.swift:1077-1080` 的开关理由就是掉帧）。
10. **不给 `liquidGlass` 传非 `.clear` 的 tint**：`LiquidGlass.swift:24-26` 明确「不要传纯白」，`.white` 会立刻发白。

---

## 7. 看起来像问题、其实是规范要求（别「修」）

1. **22 / 24 / 26 / 38 这些「表外圆角」不是违规。** 它们全是**圆的 `h/2`**：44/2、48/2、52/2、76/2
   （`PlayerView.swift:377/392/408/569/815/855`、`BottomDock.swift:754`）。圆必须 `r = d/2`，
   `DESIGN.md:381`「禁止表外圆角」管的是圆角矩形与卡片，不管圆钮。改成 16 反而会把圆切成圆角方块。
   真正该统一的是**写法**：`:392/:408` 写 `22`，`:377/:569` 写 `DS.hitTarget / 2` —— 同一个值两种写法，改常量时容易漏一处。
2. **`tint: .clear`（`MiniPlayerBar.swift:254`、`BottomDock.swift:1088`）不是「忘了设色」。** `LiquidGlass.swift:24-26`
   的注释就是这条结论：以前默认 `.white` 又乘 0.18，整块发白，正是规范判定的失败态。
3. **`dsGlass` 没有可调 blur 半径不是缺失。** 它走系统 `Material`（`DesignTokens.swift:389-395`），
   `DESIGN.md:301` 的「每屏 blur/mask ≤2」指的是 `.blur()` / `.mask()` 修饰符；全仓只有 3 处 `.blur(radius: 40)`，
   都是封面背景（`PlayerView.swift:2499`、`AlbumView.swift:1162`、`AnchorProfilePage.swift:228`），每屏各 1 处，**不超标**。
4. **iOS < 17 回退到 `.ultraThinMaterial`（`LiquidGlass.swift:91-94`）不是「绕过唯一入口」。** 它是版本回退，
   且 `DSGlassModifier` 本身在 iOS 17 之前也能用——这条分支只负责「真玻璃不可用时不消失」。
5. **原生路径不加 `.clipShape`（`LiquidGlass.swift:77-79`）不是漏了圆角。** 圆角由 `UIVisualEffectView.layer.cornerRadius`
   自己裁（`NativeGlassBackground.swift:40-45`），外层再加等于给父视图加 mask。
6. **全屏播放页 7 处 dsGlass 不是「玻璃泛滥」。** 7 处全是 L1 兄弟控件，深度 1，互不嵌套；
   `DESIGN.md:287` 允许 L1 用玻璃。
7. **iOS 26 配件档 `drawsOwnGlass: false` 不是「少画一层」。** 系统 `tabViewBottomAccessory` 本身就是玻璃
   （`ios_shellApp.swift:219-221`、`MiniPlayerBar.swift:37`），再画一层才是双层玻璃。
8. **`DS.Glass.depthDim = 0.30`（`DesignTokens.swift:377`）用在遮罩而不是 `.opacity()` 上，是对的**——
   `ios_shellApp.swift:100-107` 的注释解释了「加透明度会蒙灰雾」，遮罩本体在 `:109-112`。

---

## 8. 真机检查表（按顺序做，每项给判据）

前置：`设置 → 实验性功能 → 真液态玻璃` 开 / 关各跑一遍；机型至少覆盖 **A14 及以下（旧 Metal）+ A15 及以上**、
**iOS 17/18** 与 **iOS 26** 各一台。

| # | 检查项 | 怎么操作 | 通过判据 | 失败判据 |
|---|---|---|---|---|
| 1 | 玻璃是否发灰 | 浅色模式，首页滚动彩色封面到 dock 下方 | 玻璃后能分辨封面色相，边缘有色带弯折感 | 一片均匀灰白雾 = tint 又跑回 0.22 以上 |
| 2 | 边缘高光 | 侧光角度斜看任一 44pt 圆钮 | 顶部 1pt 高光弧线可见、下沿描边更淡 | 高光断在圆角切点 / 整圈一样亮 |
| 3 | 深浅色 | 切换外观，看 dock + 撤销条 | 深色下描边 0.40→0.06 更含蓄，不发脏 | 深色下白边过亮、玻璃「浮」起来 |
| 4 | 降低透明度 | 辅助功能 → 显示与文字大小 → 降低透明度 **开** | 所有玻璃变成不透明语义底，文字对比度提升；**BrowseView 的 chip 也一起变不透明** | BrowseView chip 仍半透明（G-04 未修）、主播放键丢主色（G-03 未修） |
| 5 | 提高对比度 | 同上页 → 提高对比度 **开** | 描边更硬（0.55→0.80）、散射更实（0.16→0.08）、高光更亮（0.5→0.65） | 与「降低透明度」同时开时出现纯黑边或双描边 |
| 6 | iOS26 原生 vs Metal 一致性 | 同一张界面在 iOS 26 与 iOS 18 各截一张，叠起来看 | 圆角半径一致（28）、边界位置一致、内容不位移 | 原生档内容被 effect 顶下去 / 圆角不一致 |
| 7 | dock 底部补片断层 | 观察胶囊底缘到屏幕底边那一段（G-06） | 与胶囊同一材质、无缝 | 出现一道横向分界（reduce 或实验玻璃下最容易看到） |
| 8 | 玻璃套玻璃 | 看 dock（透镜 + 播放键）、迷你条展开态、主播页分段控件 | 内层只有「填充 + 高光」，不再有第二层模糊 | 内层边缘出现「双描边」或颜色被压两层（G-01 未修） |
| 9 | 撤销条阴影 | 书架连续删 2 条，看撤销条与 dock 并排 | 两者阴影浓度接近 | 撤销条明显更黑更紧（G-02 未修） |
| 10 | 实验玻璃帧时间 | 开实验玻璃，在首页长列表快速滚动 30s | 无掉帧感、不发热骤升 | 掉帧 → 关回去，**不要**改 shader 参数（31.1） |
| 11 | Metal 采样坐标口径 | 实验玻璃开，dock 后面放高对比彩色封面 | 玻璃内看到的是**紧邻**背景，不是左上角一小片 | 整块玻璃像在采样左上角 → `LiquidGlass.metal:27` 的 `kLgSampleNormalized` 该翻成 1（这是唯一允许动的开关，且属于验证而非调参） |
| 12 | 玻璃日志 | 触发一次 dock 出现 | `CrashLog` 里有且只有一条 `GLASS path=…`（`LiquidGlass.swift:100-109`） | 刷屏 = `logged` 静态量没生效（多进程/重建） |

---

## 9. 自检（抽查 5 条，与源码逐字核对）

| 抽查项 | 复核命令 | 结果 |
|---|---|---|
| 表 1 #17 撤销条 | `grep -n 'dsGlass\|\.shadow(color: .black' Views/UndoBar.swift` | `168: .dsGlass(.elevated, radius: DS.Radius.bar)`、`169: .shadow(color: .black.opacity(0.18), radius: 12, y: 6)` ✓ |
| 表 1 #10 透镜 | `sed -n '526p' Views/BottomDock.swift` | `.dsGlass(.control, radius: lensRadius, tint: DS.Palette.primaryContainer)` ✓ |
| 表 2 G-01d | `sed -n '89p;133,136p' Views/MiniPlayerBar.swift` | `:89 glassBackdrop(radius: DS.Radius.xl)`、`:133 .modifier(MiniGlass(enabled: drawsOwnGlass,` ✓ |
| G-03 降级分支 | `sed -n '692,695p' Storage/DesignTokens.swift` | `if reduceTransparency {` / `shape.fill(DS.Palette.surface)` / `if let tint { shape.fill(tint) }` ✓ |
| G-05-1 tint 0.16 | `sed -n '429p' Storage/DesignTokens.swift` | `let top: Double = high ? (dark ? 0.06 : 0.08) : (dark ? 0.10 : 0.16)` ✓ |

计数自检：`17` 处 `.dsGlass(` + `2` 处 `.liquidGlass(` = **19** 个玻璃入口，与表 1 的 19 行一一对应；
`grep` 命中数 18 / 3 的差额已在本文件 §1 说明（注释行与 `ShaderLibrary` 引用）。

**本轮没有做的事**：未编译、未真机、未跑 `design-token-sync.py`（它会写 `DESIGN.md`，属于另一个写入域）、未改任何源码。
