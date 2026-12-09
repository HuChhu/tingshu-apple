# X3 语料：§5.4 排版与布局 逐条对照 + §八 索引核对

> 作者：impl-queue　｜　日期：2026-12-10　｜　语料：`docs/research/x-corpus/X-合集-液态玻璃AI-UI.md`（471 行）
> 读法：§5.4 = 148-151 行（规则全在第 **150** 行，共 8 条）；§八 = 312-452 行（141 行，**132 条**帖子）。
> 引用：语料 `行号`；代码 `文件:行号`。方案全部带数值。

## 1. §5.4 排版与布局：8 条硬规则逐条对照

原文（第 150 行，一行内含 8 个规则，用 `·` 分隔）：

```
clamp() 流体字号 · tracking: -0.02em 标题收紧 · 8pt 网格 · 基线网格 ·
单栏阅读宽度 60–75ch · 视觉层级靠透明度与高度（elevation）而非堆颜色 ·
font-feature-settings: 'tnum' 表格数字对齐 · 光学对齐（图标视觉重心而非包围盒）
```

| # | 规则 | 我们（file:line） | 判定 |
|---|---|---|---|
| 1 | `clamp()` 流体字号 | `DS.Font` 9 档全是**固定 pt**（`DesignTokens.swift:34-50`）；`@ScaledMetric` **0 处**；`.dynamicTypeSize` 只有 2 处**钳制**（`PlayerView.swift:2443`、`PlayQueueSheet.swift:311`）；同时 186 处文本用语义字体（会自动缩放） | **做错**：两套缩放行为并存（233 处固定 vs 186 处可缩放） |
| 2 | `tracking: -0.02em` 标题收紧 | 全仓 `.tracking/.kerning` **0 处** | **缺失** |
| 3 | 8pt 网格 | 8 档值 2/4/8/12/16/24/32/48（`DesignTokens.swift:70-88`），注释已声明 4pt 网格 | **偏离但合理**（12 不是 8 的倍数） |
| 4 | 基线网格 | 无基线节拍；行高 = `PanelRow.minHeight=64` + 文字自然行高（`PlayQueueSheet.swift:23`） | **缺失**（中文影响小） |
| 5 | 单栏阅读宽度 60–75ch | 唯一长文 = 专辑简介，`lineLimit(3)`（`AlbumView.swift:1387`）；行宽 361pt ÷ 15pt ≈ **24 字/行** | **不适用**（无长文阅读页） |
| 6 | 层级靠透明度与 elevation，而非堆颜色 | elevation ✓ 双层阴影（`DesignTokens.swift:451-452`）+ 二级文字色；但 `primaryContainer`（accent 0.14）**12 处**当选色块用 | **基本做对** |
| 7 | `tnum` 表格数字 | `.monospacedDigit()` **64 处**；漏 **1 处**（`AnchorProfilePage.swift:388`） | **做对（漏 1）** |
| 8 | 光学对齐（视觉重心而非包围盒） | dock 播放键有 `size*0.02`（`BottomDock.swift:633` 附近）；**76pt 主键无 offset**（`PlayerView.swift:488` 附近） | **半成品** |

### 1.1 逐条展开（方案带参数）

**规则 1 · 流体字号 → 我们有「两套字号」**
- 现状取证：`DS.Font` 全部 `Font.system(size: N, weight:)`，是**固定字号**，不随「设置→显示→文字大小」变化；而 186 处文本用 `.caption/.footnote/.subheadline/.headline/.title3/.body`（语义字体，会自动缩放）。同一页里，用 DS.Font 的标题纹丝不动、用 `.caption` 的副标题却在变大。
- 差距量化：7 个字号档位（36/28/22/18/15/13/11）在 AX5 超大字号下**全部保持不变**；语义字体的 186 处在 AX5 下会放大到约 1.7–2.3×。
- 方案（两选一）：
  - **A（推荐，改动集中）**：把 4 个高频档换成语义字体 —— `body(18)→.body(17)`、`title(18)→.headline(17)`、`subheadline(15)→.subheadline(15)`、`footnote(13)→.footnote(13)`；`display/hero/headline` 保持固定（大标题不缩放更稳）。落点：`DesignTokens.swift:34-50` 改 4 行，233 处调用零改动。
  - **B（更彻底但需尺寸表）**：给 `DS.Font` 加 `dynamic(_ base: TextStyle)` 变体，用 `@ScaledMetric(relativeTo:)` 在 View 层取值。
- 降级：语义字体自带 Dynamic Type；`PlayerView`/`PlayQueueSheet` 已有的 `.dynamicTypeSize(...accessibility5)` 钳制继续生效（防面板撑爆）。
- 验证：设置里把字号调到 AX5，同页 DS.Font 标题与语义副标题应**同步变大**；对比截图高度差 ≤5%。

**规则 2 · 标题 tracking -0.02em**
- 现状：0 处。语料给 -0.02em（相对字号），换算：**28pt × -0.02 = -0.56pt**；**36pt → -0.72pt**；22pt → -0.44pt。
- 方案：只上大标题三档：`display(28)` 加 `.tracking(-0.56)`、`hero(36)` 加 `.tracking(-0.72)`、`headline(22)` 加 `.tracking(-0.44)`。落点：`PlayerView` 标题块、`PanelEmptyState` 标题（`PlayQueueSheet.swift:180` 附近）、`AlbumView` 专辑名。
- 不适合：正文/11–15pt 不加（中文在此字号加负 tracking 会粘连）。
- 验证：截图量中英混排标题行宽，缩短应在 1.5%~3%。

**规则 3 · 8pt 网格**
- 现状：2/4/8/12/16/24/32/48 —— **12 破了 8pt**，其余是 8 或 4 的倍数。
- 判定：**不建议改数值**。Material 也用 4pt；把 12 改成 8/16 会波及 `PanelRow.gap`（14 处）与 `DS.Space.m` 数十处调用，回归风险远大于收益。
- 方案：口径改为「**4pt 网格 + 12 作为行内半格**」，在 `DesignTokens.swift:69` 注释上补一句「12 仅用于行内元素间距，不用于分区间距」。

**规则 4 · 基线网格**
- 现状：无。列表行靠 `PanelRow.minHeight=64` 与 `.center` 对齐，同一列表内文字首行 y 一致；但**跨组件**（18pt 标题与 15pt 正文）没有共享基线节拍。
- 方案：**不做完整基线网格**（中文没有 x-height/descender 的拉丁节拍，做了会得到 22.4、26.8 这类非整数行高）。只保留一条：同一 `VStack` 内行距只用 `DS.Space.xxs/xs/s`（2/4/8）。当前违规（共 6 处）：`HomeView.swift:395` `spacing: 6`、`MineView.swift:620/626/639` `spacing: 6`、`PlayerView.swift:804/2511` `spacing: 10`。
- 验证：`grep -n 'spacing: [0-9]*'` 结果里不应出现 6/10/14。

**规则 5 · 单栏 60–75ch**
- 现状：唯一长文是专辑简介（`AlbumView.swift:1385-1387`，`lineLimit(3)`），行宽 = 393 − 32 = 361pt，15pt 中文 ≈ **24 字/行**。
- 判定：**当前不适用**（3 行摘要不是阅读）。若将来做「简介全文」页：中文按 60–75ch 折算 **30–38 字/行** = 450–570pt，需居中留白（iPhone 上左右各留 30–50pt）。

**规则 6 · 层级靠透明度与 elevation**
- 现状：双层阴影 elevation ✓（0.18/r12/y6 + 0.08/r2/y1，`DesignTokens.swift:451-452`）；二级文字用动态 `.secondaryLabel`（`:107-111`）。但 `primaryContainer` 12 处用颜色块表达选中。
- 方案：选中态优先级改为「elevation（+1 层阴影）→ 1pt 描边 → 字重」；颜色块只留给「当前播放行」1 处/屏（`PlayQueueSheet` 已用，保留）。分类选中胶囊改描边+字重。
- 验证：截图转灰度，选中态仍能分辨（说明层级不只靠颜色）。

**规则 7 · tnum**
- 现状：`.monospacedDigit()` 64 处 ✓（等价 `font-feature-settings: 'tnum'`）。漏 1 处：`AnchorProfilePage.swift:388` 集时长。
- 方案：补 1 行；顺带把「集数/播放量」拼接统一到 `CountFmt`。

**规则 8 · 光学对齐**
- 现状：dock 播放键 `offset(x: playing ? 0 : size * 0.02)`（`BottomDock.swift:633` 附近）；`PlayerView` 76pt 主键**无 offset**（`:488` 附近）。
- 方案：系数统一 **0.035**（58→2.0pt、76→2.66pt、44→1.54pt）；只对 `play.fill` 生效，`pause.fill` 与对称符号保持 0。

## 2. §八 索引核对

| 项 | 结果 |
|---|---|
| 条目数 | **132 条**（§八 占 141 行 = 标题 + 表头 + 分隔 + 132 行 + 空行） |
| 时间跨度 | **2026-01-17 → 2026-12-09**（约 10 个月 23 天）；最老一条 @github_skydoves Cloudy 0.5.0（KMP 液态玻璃），最新一批 12-09 共 21 条 |
| 作者数 | **113 个不同账号** |
| 出现最多 | **@grok 9 次**（全是问答形态）；其次 @viktoroddy 3；@ggboy16888 / @himanshubuildss / @awefar_ai / @Chenfacai0 各 2 |
| 链接完整性 | **132/132 行都有 status id + x.com 链接**，0 缺失 |
| 正文引用形态 | 正文（1-311 行）**0 个 status id**，只用 @账号 引用 → 「正文提了但索引漏」只能在账号级核对 |

### 2.1 差异清单：正文引用了、索引没收的账号（18 个真实 X 账号）

正文出现 36 个账号，其中 **21 个不在索引**；剔除 3 个误命中（`@glass` / `@ui` / `@property`，来自英文与 URL）和 1 个 GitHub 用户名（`@varadaraj772`）后，真正漏收 **18 个**：

`@AnthonyHan_`（§5.3 词条作者）、`@SmmQian`（§5.5 动效五法则）、`@LexnLin`（§6-11 企业级落地页）、`@Suryanshti777`、`@Shruti_0810`（§6-5 截图还原）、`@showheyohtaki`（§4 动效 264 词库）、`@YousufSoomroDev`、`@ZhengHaoQVQ`、`@akhil_r777`、`@kagantemizkan`、`@naughtyduk`、`@plugfox`、`@refilkae`、`@skydoves`、`@vista8`、`@0kzh`、`@0xtrou`、`@kitesmotion`（索引有 1 条，正文另引 2 条）

其中 **3 个直接落在我负责的范围**：`@SmmQian`（动效五法则 200–300ms）、`@showheyohtaki`（264 词动效/运镜词库）、`@AnthonyHan_`（「值钱的词让你想到没问过的问题」）。建议补进索引。

反向：索引 113 个账号里约 **98 个正文完全没提** —— 全量索引的正常形态（索引=发现清单，正文=精选），不算错误，但建议在文档开头写明，否则读者会以为索引是「正文的引用表」。

## 3. 索引里正文没提、值得单独看的帖子

| 帖子 | 为什么值得看（与我的范围相关度） |
|---|---|
| **@ashishkakkad8**（2026-12-09）AKLiquidGlassText 1.0.0 — **SwiftUI 原生**液态玻璃文字，可设字体与 tint、regular/clear 两档 | 同栈；iOS 26 API 虽用不了，但 tint 分层思路可借到 `dsGlass(tint:)` |
| **@laomaidev**（2026-12-09）**DESIGN.md**（Google Labs，2.3 万星）：YAML 写死颜色/字体/间距令牌 + Markdown 写理由 | 正好补我们「令牌有、理由散落」的缺口；`docs/AGENTS.md` 可照此结构升级 |
| **@facaishijia / @webtkdev**（2026-12-07~08）**Apple Design Skill（123 页 HIG 封装）** | §5.4 这组规则的权威出处，可用于校验我们的令牌 |
| **@weiwei2018831**（2026-08-30）**Beans Music：纯 SwiftUI 的 iOS 26 液态玻璃音乐播放器** | 同栈同形态（播放器），排版/底栏可对照 |
| **@rit3zh**（2026-06-10）Curved liquid-glass tab bar（expo） | 与我们 5 格底栏同形态，可看曲率与选中态 |
| **@kewangx / @HeLi8866 / @vikingmute**（2026-12-05~07）Glisse 1.0 反编译 macOS Metal 着色器，23 组件 120fps | 反证「真折射必须上 shader」，支持我们不做折射的决定 |
| **@palamut62**（2026-12-09）UI Design Skills Pack v0.2.0（19→33 套设计系统） | 设计系统清单，可挑 1 套对照我们的 9 档字号 |
| **@kagaaannn**（2026-09-11）Expo Module：Jetpack Compose 原生玻璃 | 跨端玻璃实现参考（安卓侧） |

## 4. 索引质量问题（供你判断）

132 条里约 **10 条与液态玻璃/UI 无关**：行号 `383`（@jawadjalal 销售话术）、`386`（@henrik404 功能实现 prompt）、`393`（@akiraxtwo 4-bot 内容团队）、`381`（@this_is_tasnim 网站清单）、`409`（@balance0014 每日新仓）、`412`（@WindowsLatest）、`422`（@timexiaomi HyperOS）、`430`（@KirkDBorne 书）、`431`（@0xjimumu 交易策略）、`443`（@RahulKrishnaa28 RAG 幻灯片）。
建议：标注「外围」或剔除，否则索引密度被稀释（真正与液态玻璃相关的约 122 条）。

## 5. 落到我们身上的 Top 5

| # | 动作 | 改动量 | 依据 |
|---|---|---|---|
| 1 | **字号接 Dynamic Type**：`DS.Font` 的 body/title/subheadline/footnote 四档换语义字体（18→17、18→17、15→15、13→13） | 4 行 + 0 调用点改动 | 第 150 行 `clamp()`；现状 `@ScaledMetric` 0 处、233 固定 vs 186 可缩放 |
| 2 | **大标题 tracking**：28pt→-0.56、36pt→-0.72、22pt→-0.44 | 3 处 | 第 150 行 `tracking: -0.02em` |
| 3 | **补 tnum 漏点** `AnchorProfilePage.swift:388` | 1 行 | 第 150 行 `tnum` |
| 4 | **光学对齐统一 0.035**：dock 0.02→0.035，PlayerView 76pt 补 2.66pt | 2 处 | 第 150 行「视觉重心而非包围盒」 |
| 5 | **清掉非 4 倍数的行距**（`HomeView:395`、`MineView:620/626/639` 的 6；`PlayerView:804/2511` 的 10） | 6 处 | 第 150 行 8pt 网格 + 我们的 4pt 口径 |

> 不建议做：完整基线网格（中文无拉丁节拍，会得到非整数行高）、60–75ch 阅读宽度（当前无长文页）、把 12 改成 8/16（波及 14+ 处，收益为负）。
