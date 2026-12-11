# 补漏 + 验证：154-210 排版词典 / 21 处圆角 / 82 个图标

> 作者：impl-queue　｜　日期：2026-12-10　｜　补上一轮漏读的 `X-汇总-去重清单.md:154-210`，并给出两份完整清单。
> 语料引用格式：`@作者 status id`（`清单:行号`）；代码引用：`文件:行号`。

## 1. 154-210 行：UI 设计排版词典 —— 逐条概念表

这一节由 **6 位作者 / 8 条原帖** 组成，不是一份统一清单。按原作者分组，避免把 A 的规则记成 B 的。

### 1.1 @AdrianPunk115 视觉词典上篇 status 2084538166577602899（`清单:156-166`）

| # | 概念（中/英） | 原帖给的数值 | 我们 | 判定 |
|---|---|---|---|---|
| 1 | 侧边栏 Sidebar | 宽 260px | 无（iPhone 竖屏无侧栏；iPad 也未启用侧栏布局） | 不适用 |
| 2 | 轮播 Carousel | 1 主 + 1 预览、Previous/Next、**01/05 序号**、**默认不自动播放**、触摸+键盘、reduced-motion 取消滑动 | `ScrollView(.horizontal)` 6 处（`ShelfView.swift:231,604`、`BrowseView.swift:494,994,1049`、`AlbumView.swift:611`），全部 `showsIndicators: false`；无序号；**无自动播放**（全仓 Timer/autoplay grep 0） | 半成品：不自动播放 ✓ / 位置指示 ✗ |
| 3 | 弹窗 Modal | 焦点移入首个输入、关闭后归位、native dialog、Esc 关闭 | 系统 `.sheet`（`PlayerView.swift:1035`） | 不适用（iOS 由系统管焦点，无 Esc） |
| 4 | 抽屉 Drawer | 从左/右/底滑出，用于导航/筛选/设置/详情预览/购物车/通知 | 系统 `.sheet` + `presentationDetents([.medium,.large])` | 不适用（sheet 即移动端抽屉） |
| 5 | 卡片式布局 Card Layout | 6 卡、封面+名称+**两行简介**+技术标签+按钮；**桌面 3 列 / 平板 2 列 / 手机 1 列**；细边框、克制圆角、轻微阴影 | 网格**固定 3 列**：`HomeView.swift:227-231`、`BrowseView.swift:111,766`、`CategoryTiles.swift:76`、`AlbumView.swift:739`、`AnchorProfilePage.swift:412`；全仓 `horizontalSizeClass` 只出现在 3 个文件且都与网格无关 | **违反**：iPad 仍 3 列；细边框/克制圆角/轻微阴影 ✓（dsGlass 1pt + 双层阴影） |
| 6 | Bento Grid | 左大 Hero + 右侧大小模块 | 无 | 不适用（首页是横滑分区 + 3 列海报） |
| 7 | 页面要素套件 | Sticky Navbar / Hamburger / Breadcrumb / Anchor Links / Lightbox / **Toast** / Accordion / Command Palette | Toast ✓（`AlbumView.swift:340-350` 玻璃胶囊 2s）；其余无 | 部分不适用（Web 专属） |

### 1.2 @AdrianPunk115 下篇 status 2084932520953753985（`清单:168-170`）

| # | 概念 | 原帖数值 | 我们 | 判定 |
|---|---|---|---|---|
| 8 | 滚动显现 Scroll Reveal | 淡入 + **上移 16px**、**400–600ms**、同组轻微错峰、reduced-motion **取消位移只保留淡入** | 队列行 25ms 错峰**淡入**、**无位移**、时长 **0.22s**（`PlayQueueSheet.swift` appearAnimation） | **做错两处**：缺 16px 位移；0.22s 低于 400ms 下限 |
| 9 | 玻璃克制使用 | 局部用 Glassmorphism + 低饱和 Gradient Mesh，**不要把所有元素做成玻璃卡片** | `dsGlass` 15 处，全部是控件/容器（工具条、面板、播放键、面板头），列表行/卡片不用玻璃 | ✓ |
| 10 | 加载反馈三件套 | 骨架屏 / Loading Button / Empty State | 骨架屏 ✓（AlbumView/BrowseView/HomeView/AlbumReviewsView 共 13 处骨架圆角）；Loading Button ✓（`PlayerView.swift:485` 加载态原地换 ProgressView）；Empty State **分裂**（`PanelEmptyState` 3 处 vs `ContentUnavailableView` 6 文件） | 半成品 |

### 1.3 @AdrianPunk115 动效上/中篇（`清单:172-178`）

| # | 概念 | 原帖数值 | 我们 | 判定 |
|---|---|---|---|---|
| 11 | 触发方式 + 基础动效 | Hover / 滚动 / 点击 / 状态变化；Easing / Stagger / Fade / Slide / Clip-path / Line reveal | 点击/状态变化 ✓（`DS.Motion` 5 条 spring）；Stagger ✓（25ms）；Fade ✓；Slide ✓；Clip-path / Line reveal / Hover 无 | 部分不适用（移动端无 hover/clip-path 场景） |
| 12 | 字符级动画的纪律 | 只让主标题 4 个关键词做字符显现，**其他文字保持整行、快速完成**，正文不要逐字播放 | 全仓无字符级/打字机动画 | ✓（没有越界） |

### 1.4 @Morry4AI 设计词典三篇（`清单:186-189`）

| # | 概念 | 原帖数值 | 我们 | 判定 |
|---|---|---|---|---|
| 13 | 画面结构五维 | 画幅/构图/位置对齐/空间密度/层级重心；示例：左侧 40% 负空间、全部左对齐、主/第二/第三层级 | 列表左对齐 ✓（`PanelRow.leading=16` 三页一致）；层级靠字号 9 档 ✓；构图类（16:9、人物 1/3）不适用 | 部分适用 |
| 14 | 视觉五维 | 字体/颜色/形状/材质/风格；示例：**略微收紧 Tracking**、不新增颜色、**统一 Stroke Width**、轻微 Rounded Corners、Matte、轻微 Grain、Soft Light | Tracking **0 处**（全仓 `.tracking/.kerning` grep 0）；Stroke Width **2 种**（dsGlass 1pt vs `MineView.swift:571` 0.5pt）；无情色 Grain/Soft Light | 半成品（tracking 缺 / 线宽 2 种） |
| 15 | 设计边界 | 固定项/可变项/Only 限改范围/Avoid 禁项/一致性；禁项含「霓虹发光、赛博朋克、**玻璃拟态**、复杂 3D、过多图标、新颜色」 | 无霓虹 ✓、无 3D ✓；但**玻璃是本项目主线**（dsGlass 15 处）与 Morry 的禁项冲突 | **取舍冲突**：语料内部不一致（Morry 禁玻璃，Adrian/jakevin 主推玻璃）。我们选 Apple 语言，需在 DESIGN 文档写明 |

### 1.5 其余三条（`清单:191-208`）

| # | 概念 | 原帖数值 | 我们 | 判定 |
|---|---|---|---|---|
| 16 | 只用令牌 @Mnilax | use only the tokens；**不引入新颜色/圆角/字号**；未覆盖就停下问 | 违反：21 处非 continuous 圆角、**8 组系统语义字体 21 个图标**、6 处玻璃半径非令牌（22/26/38/29/24/24） | **违反** |
| 17 | 三步法 @PrajwalTomar_ | 挑 2–3 张截图定风格 → 指向真实组件库 → 调颜色/文案/间距 | 用 SF Symbols + 系统控件（真实组件库 ✓）；三步法属流程，代码层不适用 | 部分适用 |
| 18 | 设计系统 prompt @ZayvenKnox | typography **9 levels**、**12 列栅格**、**8px spacing**、30+ 组件带 states/anatomy/a11y | 9 levels ✓（`DesignTokens.swift:34-50`）；12 列不适用（单列手机）；8px → 实际 4pt 网格（`DesignTokens.swift:69` 注释已声明）；states 部分（loading/error 56 处） | 达标 2/3 |

> 小结：**18 个概念里 5 个达标（玻璃克制 / 错误态三件套的部分 / 无字符级越界 / 9 levels / Toast），7 个不适用，6 个未达标**（轮播序号、响应式列、Scroll Reveal 位移与时长、tracking、线宽统一、只用令牌）。

## 2. 21 处非 `.continuous` 圆角：完整清单

口径：`grep -rn 'RoundedRectangle(cornerRadius' | grep -v 'style: .continuous'`（`CoverImage.swift:59` 已于 2026-12-09 修好，故从 22 降到 21）。

| # | 位置 | 圆角值 | 骨架屏? | 用户可感知? | 说明 |
|---|---|---|---|---|---|
| 1 | `PlayerView.swift:943` | DS.Radius.m = 12 | 否 | **可** | 书签备注 TextField 底 |
| 2 | `PlayerView.swift:1441` | 12 | 否 | **可** | 面板信息行底（surface） |
| 3 | `PlayerView.swift:2245` | 12 | 否 | **强** | 集数胶囊底（`Color(.darkGray)`，44pt 高白字） |
| 4 | `PlayerView.swift:2253` | 12 | 否 | **强** | 「倒序」按钮底（44pt 高） |
| 5 | `PlayerView.swift:2451` | 12 | 否 | **强** | `SheetPrimaryButtonStyle` 渐变主按钮（48pt） |
| 6 | `PlayerView.swift:2463` | 12 | 否 | **强** | `SheetSecondaryButtonStyle`（48pt） |
| 7 | `PlayerView.swift:2509` | 12 | 否 | 弱 | 计时 stepper 行底（小控件） |
| 8 | `BrowseView.swift:774` | DS.Radius.xs = 4 | **是** | 否 | 分类骨架 56×12 |
| 9 | `BrowseView.swift:1269` | Layout.radiusImage = 6 | **是** | 否 | 海报骨架（aspect 0.72） |
| 10 | `BrowseView.swift:1272` | 4 | **是** | 否 | 骨架条 12pt |
| 11 | `BrowseView.swift:1273` | 4 | **是** | 否 | 骨架条 60×10 |
| 12 | `HomeView.swift:389` | 4 | **是** | 否 | 骨架条 |
| 13 | `HomeView.swift:396` | 6 | **是** | 否 | 海报骨架 |
| 14 | `HomeView.swift:399` | 4 | **是** | 否 | 骨架条 12pt |
| 15 | `HomeView.swift:402` | 4 | **是** | 否 | 骨架条 48×10 |
| 16 | `AlbumView.swift:165` | 4 | **是** | 否 | 专辑页骨架 26×12 |
| 17 | `AlbumView.swift:167` | 4 | **是** | 否 | 专辑页骨架条 |
| 18 | `AlbumReviewsView.swift:161` | 4 | **是** | 否 | 评价骨架 120×32 |
| 19 | `AlbumReviewsView.swift:162` | 4 | **是** | 否 | 评价骨架 180×12 |
| 20 | `AlbumReviewsView.swift:164` | 4 | **是** | 否 | 评价骨架 6pt 条 |
| 21 | `MineView.swift:641` | 4 | 否（柱状图） | 否 | 7 日柱状图柱条，4pt 半径在 2–90pt 高的柱子上看不出来 |

**判定**：
- **用户真能感知的只有 `PlayerView` 那 7 处**（其中 4 处是 44–48pt 高的实心按钮/胶囊，曲率差在拐角处约 0.5–1pt；同屏还有 `dsGlass` 的 continuous 胶囊与按钮并排 → 视觉不一致成立）。
- 13 处骨架屏（#8–#20）与 1 处柱状图（#21）**不可感知**：半径 4–6pt 时 circular 与 continuous 的轮廓差 < 0.2pt，且骨架 0.2–2s 即消失。
- 结论：把「21 处」说成 21 个问题会夸大。**应修 7 处，可不动 14 处**；若统一口径，按 #8–#21 机械补也零风险，但收益为 0。

## 3. 82 个图标 / 28 组字体表达式：完整清单与收敛映射

口径：脚本扫全部 `Image(systemName:`，取其后 6 行内第一个 `.font(...)`；无则记「未写 font」。

### 3.1 分组清单（组名 = 字体表达式）

| 组 | 数 | 使用点 |
|---|---|---|
| **（未写 font）** | 17 | `SourcesView:306,342`、`HomeView:110,116,122,363`、`MineView:518,578`、`AlbumView:285,304,329`、`CategoryTiles:219,227`、`DownloadView:1184`、`AlbumReviewsView:359`、`TrackCommentsPanel:218`、`CrashLog.swift:678` |
| **DS.Font.display** | 10 | `ShelfView:580`、`HomeView:302,422,445`、`MineView:28`、`AlbumView:200`、`AlbumReviewsView:200,214`、`TrackCommentsPanel:90,103` |
| **DS.Font.minimum** | 7 | `AlbumView:688,1234,1304,1479`、`CategoryTiles:392`、`AlbumReviewsView:334`、`FollowedAnchorsView:102` |
| **.caption** | 6 | `ShelfView:529,573`、`PlayerView:2311`、`CoverImage:65`、`HqBooksView:168,203` |
| **.title3** | 6 | `PlayerView:1277,1377,1381,1597,1729`、`HqBooksView:191` |
| **.subheadline** | 3 | `BrowseView:406,422,742` |
| **DS.Font.body.weight(.semibold)** | 3 | `PlayerView:340,355,371` |
| **DS.Font.caption** | 3 | `AlbumView:527,1216`、`BookmarksView:101` |
| **DS.Font.footnote** | 3 | `AlbumReviewsView:54`、`PlayQueueSheet:114,476` |
| **DS.Font.headline** | 3 | `ShelfView:517`、`PlayerView:745`、`SourcesView:159` |
| **.title3.weight(.semibold)** | 2 | `PlayerView:2142,2554` |
| **DS.Font.body** | 2 | `MiniPlayerBar:114,165`（迷你条已撤） |
| **DS.Font.footnote.weight(.semibold)** | 2 | `MiniPlayerBar:154,222`（已撤） |
| **.caption2** | 1 | `SourcesView:324` |
| **.caption2.weight(.semibold)** | 1 | `ShelfView:617` |
| **.footnote** | 1 | `PlayerView:1412` |
| **.headline** | 1 | `PlayerView:2430` |
| **.system(size: side * 0.4)** | 1 | `BottomDock:797` |
| **.system(size: size * 0.30, weight: .bold)** | 1 | `BottomDock:633` |
| **.system(size: size * 0.34, weight: .medium)** | 1 | `BottomDock:644` |
| **DS.Font.display.weight(.semibold)** | 1 | `PlayerView:488` |
| **DS.Font.headline.weight(.medium)** | 1 | `PlayerView:553` |
| **DS.Font.hero** | 1 | `PlayQueueSheet:240` |
| **DS.Font.minimum.weight(.bold)** | 1 | `PlayerView:711` |
| **DS.Font.minimum.weight(.semibold)** | 1 | `AlbumView:719` |
| **DS.Font.subheadline.weight(.semibold)** | 1 | `MiniPlayerBar:210`（已撤） |
| **DS.Font.title** | 1 | `MiniPlayerBar:128`（已撤） |
| **DS.Font.title.weight(on ? .semibold : .regular)** | 1 | `BottomDock:541` |

### 3.2 收敛映射表（2 条规则 → 每屏最多 2 个表达式）

**规则 A（inline）**：图标与文字并排 → 字号/字重 = **相邻文字**。 **规则 B（block）**：图标在按钮/圆/独立锚点 → 字号 = **容器边长 × 0.30**，字重固定 semibold。

| 现表达式 | 数 | 改成 | 理由 |
|---|---|---|---|
| （未写 font） | 17 | 显式写：行内 → 相邻文字档；块级 → `DS.Font.title`(18/semibold) | 「继承父容器」= 视觉不可控，换父容器即变 |
| .title3 / .title3.weight(.semibold) | 8 | `DS.Font.title`(18/semibold) | 系统 20pt → 令牌 18pt，差 2pt 可接受；进入令牌体系 |
| .caption | 6 | `DS.Font.caption`(13/medium) | 系统 12pt → 13pt，+1pt |
| .subheadline | 3 | `DS.Font.subheadline`(15) | 等值换令牌 |
| .caption2 / .caption2.weight(.semibold) | 2 | `DS.Font.minimum`(11/medium) / `.weight(.semibold)` | 系统 11pt → 11pt |
| .footnote | 1 | `DS.Font.footnote`(13) | 等值换令牌 |
| .headline | 1 | `DS.Font.title`(18/semibold) | 系统 17pt → 18pt |
| DS.Font.minimum.weight(.bold) | 1 | `DS.Font.minimum.weight(.semibold)` | 一屏 ≤2 字重（regular + semibold），bold 无第二处使用 |
| DS.Font.headline.weight(.medium) | 1 | `DS.Font.headline`(22/semibold) | medium 与 semibold 在 22pt 下差异被容器吃掉，统一 |
| .system(size: size×0.30/0.34 / side×0.4) | 3 | **保留**，抽成 `DS.Icon.block(in: containerSize)` | 容器等比不是字号体系，硬套令牌会破比例 |
| DS.Font.display / display.weight(.semibold) | 11 | 保留（block 大图标） | 空态/错误态主图标，28pt 是设计意图 |
| DS.Font.minimum / .minimum.weight(.semibold) | 8 | 保留（inline 小图标） | 11pt 行内小图标 |
| DS.Font.body.weight(.semibold) | 3 | 保留（inline） | 播放页工具条图标 = 18pt semibold，与文字同号 |
| DS.Font.caption / footnote / footnote.weight(.semibold) | 6 | 保留 | 已是令牌 |
| DS.Font.headline / hero / title / title.weight(on?) | 5 | 保留 | 已是令牌；dock tab 的选中字重变化是设计意图 |
| MiniPlayerBar 全部（body/footnote.weight/title/subheadline.weight，6 处） | 6 | **删除**（文件随迷你条废弃） | 本轮 2.1.0 已撤悬浮条 |

**收敛结果**：
- 系统语义字体 **8 组 / 21 处 → 0**；
- 「未写 font」**17 处 → 显式**；
- 容器等比 **3 处 → 1 个封装**；
- 表达式 **28 组 → 约 11 组**，但**规则只剩 2 条**，且每屏最多出现 2 个（一个 inline 档 + 一个 block 档）。

## 4. 只剩三件该做的事（其余都是「已达标 / 不适用」）

| # | 动作 | 改动量 | 依据 |
|---|---|---|---|
| 1 | `PlayerView` 7 处补 `style: .continuous`（骨架/柱状图 14 处不动） | 7 行 | `§2` 可感知判定 |
| 2 | 8 组系统语义字体 21 处换 DS 令牌 + 17 处无 font 显式化 | ~38 行 | `§3.2` 映射表 + @Mnilax（`清单:197`） |
| 3 | Scroll Reveal 补 16px 上移、时长 0.22s → 0.45s | 2 处（队列行 / 卡片入场） | @AdrianPunk115 下篇（`清单:170`） |

另有两项建议但优先级低：轮播加「1/6」位置指示（@AdrianPunk115 上篇 `清单:160`）、网格加 `horizontalSizeClass` 分支（iPad 3 列 → 4/5 列，`清单:163` 要求桌面 3/平板 2/手机 1 —— 对 iPad 应理解为更宽的多列）。
