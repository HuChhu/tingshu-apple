# UI 视觉一致性审计（只读）

> 时间：2026-12-09 02:18:41 快照 ｜ 性质：只读静态审计，未改任何 .swift / pbxproj（只新增本文件）
> 范围：`ios/ios-shell` 下 71 个 .swift；令牌定义 `Storage/DesignTokens.swift`(495 行)、`Storage/Layout.swift`(227 行)
> 口径：本地无 Swift 编译器，全部结论是**静态取值**（文件:行 + 实际值 + 代码锚点），渲染观感未真机核对
> ⚠️ **审计期间有并发改写**：`PlayerView / ShelfView / AlbumView / BrowseView / HomeView / DownloadView / HqBooksView / RankListView / MineView / MiniPlayerBar / SettingsView / SourcesView` 在 02:07–02:17 之间被其他工作重写过（含新增 `PanelRow` 令牌、HomeView 改同心圆角）。**下表行号只对 02:18:41 快照成立**，重构后请按「锚点」文本定位；快照文件的 sha256 前 12 位见 §八。
> 三绿基线（审计时跑过）：precheck PASS / 白名单 PASS / 令牌漂移 PASS（仅 4 个死令牌）

## 一、结论速览

1. **卡片圆角现在是 6 种取值**：`DS.Radius.l`(16)、`DS.Radius.m`(12)、`PanelRow.corner`(12)、HomeView 自算的 24 / 18（同心圆角，合理但没进 DS）、以及 1 处裸 `9`（PlayerView:2504）。同一层级的「卡片底」横跨 9/12/16/18/24。
2. **间距 padding 已收口、stack spacing 没收口**：`.padding` 令牌 207 : 字面量 52；但 `HStack/VStack/LazyVStack/Grid(spacing:)` **令牌 104 : 字面量 165（61% 裸数字）**，且 `VStack` 行内间距有 1/2/3/4/5/6/8/10/12/14/16/18 十二档在用。
3. **字体是两套语言**：`DS.Font.` **199** 处 vs 系统文本样式 **226** 处（.caption 69 / .caption2 59 / .subheadline 22 / .footnote 23 / .headline 13 / .title3 6 / .callout 5 …）。逐页彻底分裂：DownloadView 0:20、ShelfView 2:24、MineView 3:19 是系统页；AlbumReviewsView 23:0、PlayQueueSheet 16:0、TrackCommentsPanel 14:0、BookmarksView 10:0 是纯 DS 页。同一条「列表行标题」有 **5 种字号字重**。
4. **颜色一半走令牌**：`.foregroundStyle(.secondary)` **104** vs `DS.Palette.onSurfaceVariant` **95**；`.tertiary` 16 处 DS 里没有对应档；裸 `Color.*` 共 96 处（`Color.secondary` 25、`Color.clear` 23、`Color.white` 12、`Color.black` 8、`Color.orange` 7、`Color.primary` 6、`Color.green` 5 …），其中 1 处 `Color(uiColor: .darkGray)`（PlayerView:2230）在任何深浅色下都不变。
5. **列表首列竖线仍是两条**：16（`PanelRow.leading` / `Layout.hPadding` / `DS.Space.l` / `.plain` List）与 **20**（未指定 listStyle 的 `List`：MineView 4 处、SourcesView:139，以及 SettingsView:53 的 `Form`）。首列尺寸 **44/48/51/52/56/64/96/120/132** 九种。
6. **有人已经在修这个问题（重要）**：`PlayQueueSheet.swift:14` 新定义了 `PanelRow`（leading=16、thumb=48、gap=12、corner=12、minHeight=64、insets），已被 PlayQueueSheet / FollowedAnchorsView / BookmarksView 三页使用，注释明确写「本轮不动别人的文件」。**这是全站对齐现状最接近答案的东西** —— 建议把这个局部令牌提升进 `DesignTokens.swift`，其余 5 个列表页接上，一次解决 §6 的竖线与 §2 的首列尺寸。

> 事实校正：任务里写的 `DS.Shadow.shadow()` 在代码里叫 `DS.Glass.shadow()`（DesignTokens:335，返回 `(main: ShadowSpec, contact: ShadowSpec)`）；没有 `DS.Shadow` 命名空间。`DS.Radius.concentric` 已存在且已被 8 处使用（DesignTokens:72）。

---

## 二、圆角不一致

### 2.1 同一层级「卡片/面板底」的 6 种取值

| 位置（快照行号） | 实际值 | 锚点 |
|---|---|---|
| AlbumReviewsView.swift:57 / 115 / 160 | `DS.Radius.l` = **16** | `.background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.l` |
| HqBooksView.swift:216 | `DS.Radius.l` = **16** | `.clipShape(RoundedRectangle(cornerRadius: DS.Radius.l` |
| CategoryTiles.swift:125 / 136 / 138 | `DS.Radius.l` = **16** | 分类磁贴 |
| CategoryBanner.swift:102 | `DS.Radius.l` = **16** | 分类 banner |
| **BrowseView.swift:348 / 352 / 366** | `DS.Radius.m` = **12** | 搜索页卡片 |
| **TrackCommentsPanel.swift:81** | `DS.Radius.m` = **12** | 评论条目卡 |
| **PlayerView.swift:943 / 1436 / 2237 / 2433 / 2445 / 2491** | `DS.Radius.m` = **12** | 面板分组块 |
| **PlayerView.swift:2230** | `DS.Radius.m` = 12 | 但底色是 `Color(uiColor: .darkGray)`（见 §5.2） |
| **PlayQueueSheet.swift:56 / 113 / 428、BookmarksView.swift:140** | `PanelRow.corner` → `DS.Radius.m` = **12** | 队列/书签行卡片 |
| **HomeView.swift:208–210** `sectionRadius` | `concentric(inner: 8, padding: 16)` = **24** | 分区卡；注释写「以前写死 16，四角偏心」 |
| **HomeView.swift:213–215** `continueRadius` | `concentric(inner: 6, padding: 12)` = **18** | 继续收听卡 |
| **PlayerView.swift:2504** | **裸 9** | 倍速快捷值按钮底（38×30） |
| AlbumView.swift:1848 | `DS.Radius.m` = 12 | 120×120 封面卡 |

要点：16 与 12 仍是两套并行主半径（HomeView 曾是「一页两种」的典型，现已被改成 24/18 的同心值）。**24 与 18 是正确的（同心），但它们不在 `DS.Radius` 阶梯里，只能由每个页面自己算** —— 这就是下次漂移的入口。
建议：把这两个推导值登记成令牌，页面只引用不再自算：
```swift
static let cardSection = concentric(inner: s,  padding: Space.l)   // 24
static let cardRow     = concentric(inner: thumb, padding: Space.m) // 18
```
并且：**卡片底一律 `DS.Radius.l`(16)**；若要同心，选「内 12 / padding 4 / 外 16」或「内 8 / padding 8 / 外 16」，不要再引入第三种组合。PlayerView:2504 的 9 改 `DS.Radius.s`(8)。

### 2.2 行首缩略图：半径 6/8/12 三种

| 位置 | 半径 | 尺寸 |
|---|---|---|
| ShelfView.swift:463 / HqBooksView.swift:145 / DownloadView.swift:858、1001 / TagStore.swift:112 / MiniPlayerBar.swift:236、239 | `Layout.radiusThumb` = **6** | coverSize(≈51) / 64 / 56·64 / 132 / 44 |
| **RankListView.swift:250** | `DS.Radius.s` = **8** | 48 |
| **BrowseView.swift:1071** | 默认 `Layout.radiusImage` = **8** | 52 |
| **AlbumView.swift:1848** | `DS.Radius.m` = **12** | 120（大卡片封面，按 2.1 应与卡片同档） |

「行首小封面」的正确档位是 `DS.Radius.thumb`(6)（DesignTokens:76 注释即「列表缩略图」）→ RankListView:250、BrowseView:1071 建议统一到 6。

### 2.3 玻璃控件：圆形规则自洽

- 圆形玻璃一律 `size/2`（**合规，不算漂移**）：PlayerView.swift:283、299 = `22`（frame 44）、:433 = `38`（frame 76）、:473 = `26`（frame 52）、:531 = 22、:583 = `concentric(inner: DS.hitTarget/2, …)`。
- 非圆形玻璃：`DS.Radius.full`（AlbumView:322、AnchorProfilePage:336/346）、`Layout.radiusImage`（MultiSourceSearch:459、SourcesView:317）、`radius` 透传（BottomDock:384/763、MiniPlayerBar:14/228）。`dsGlass` 现共 **20** 处。
- 建议：把「圆形 = size/2」写成 `DS.Radius.circle(size:)`，否则下一次有人写 22/26/38 就又分叉。

### 2.4 输入框与按钮：系统样式与自绘混跑

| 位置 | 实际值 | 说明 |
|---|---|---|
| BrowseView.swift 搜索框容器 | `DS.Radius.m` = 12 | 文件内注释仍写「圆角 14」，**注释与实现已漂移** |
| PlayerView.swift:943 区域（备注输入框） | `DS.Radius.m` = 12 | — |
| **AlbumView.swift 跳集输入框** | `.textFieldStyle(.roundedBorder)` = 系统≈5pt | 全 App 唯一系统圆角输入框 |
| 12 处 `.buttonStyle(.bordered/.borderedProminent)` | 系统自带宽高与圆角 | HomeView（2 处）、AlbumView（2 处）、PlayerView（2 处）、RecommendPrefsView、HqBooksView、AlbumReviewsView、TrackCommentsPanel、BackupView 等 |

同一页两套按钮体例（系统 bordered + 玻璃/胶囊）是最容易「不像一个 App」的一条。建议：禁用 `.bordered*/.roundedBorder`，统一 `dsGlass(radius:)` 或 `dsChip`。

### 2.5 已核查、判定为「不算问题」（避免误改）

| 位置 | 值 | 为什么不算 |
|---|---|---|
| AnchorProfilePage.swift:226 | `cornerRadius: 0` | `backdrop` 里铺满全屏的**模糊头像底**（blur(40)+opacity(0.55)+pageScrim），0 是对的；同一个头像在 :239 是 `DS.Radius.full` 圆形 |
| PlayerView.swift:283/299/433/473/531 | 22/22/38/26/22 | 圆形玻璃，radius ≡ 边长一半 |
| CoverImage.swift:22 | 默认 8 | 行内调用点几乎都显式传了半径；默认值实际只被 BrowseView:1071 用到 |

---

## 三、间距节奏

### 3.1 总账（排除 DesignTokens / Layout 自身）

| 项 | 令牌 | 裸数字 |
|---|---|---|
| `.padding(...)` | 207 | 52 |
| `(HStack/VStack/LazyVStack/Grid)(spacing:)` | 104 | **165** |

### 3.2 行内间距：十二档在用

| 容器 | 取值分布（次数） |
|---|---|
| `VStack(spacing:)` | 0×14、2×17、3×6、4×8、5×3、6×9、8×5、10×4、12×4、14×1、16×4、18×3、`PanelRow.gap`×1 |
| `HStack(spacing:)` | 0×7、1×1、4×5、5×1、6×7、8×17、10×8、12×21、14×4、24×4、`PanelRow.gap`×3 |
| `LazyVStack` | 0×2、12×1、`PanelRow.gap`×2 |

同一「行内 标题/副标题/第三行」结构目前是：`4`（ShelfView / HqBooksView:147 / DownloadView 行内）、`3`（DownloadView / BrowseView / ShelfView）、`DS.Space.xxs=2`（RankListView:255、FollowedAnchorsView、PlayerView 多处）、`6`（TagStore）。
建议：标题↔副标题 `DS.Space.xs`(4)；副标题↔第三行 `DS.Space.xxs`(2)；行内元素横距 `DS.Space.m`(12)（`PanelRow.gap` 已就是这个值）。

### 3.3 分区块间距：22 只被 5 处使用

- `DS.Space.gapSection`(22)：HomeView（2 处）、BrowseView（3 处）
- HqBooksView: `LazyVStack(spacing: 12)`；RankListView: `LazyVStack(spacing: 0)`；ShelfView 曾有 `VStack(spacing: 18)`

### 3.4 页级左右内边距：16 为主，20 有两条漏网

| 容器 | 页级内边距 | 页面 |
|---|---|---|
| `PanelRow.leading`(16) | 16 | PlayQueueSheet、FollowedAnchorsView:35 区、BookmarksView:58 区 |
| `Layout.hPadding`(16) | 16 | BrowseView(18 处)、HomeView(8 处)、HqBooksView、AlbumReviewsView 等 |
| `DS.Space.l`(16) | 16 | RankListView、RecommendPrefsView、TagStore |
| `.listStyle(.plain)`（系统 16） | 16 | ShelfView:410、AlbumView:179/619、PlayQueueSheet |
| `.listRowInsets(leading: 16)` | 16 | DownloadView:743 |
| **未指定 listStyle 的 `List`** | **20**（insetGrouped 默认） | **MineView:21/268/531/582（4 个 List）、SourcesView:139** |
| **`Form`** | **20** | **SettingsView:53、MineView:389** |
| `listRowInsets(EdgeInsets())`=0 + 内部补 | 等效 16 | AlbumView:155/430/592/612 |

→ 切 Tab 时左边缘跳 4pt（书架 16 → 我的/设置 20）。建议：所有 `List` 显式 `.listStyle(.plain)` + `PanelRow.insets`，`Form` 页要么也改成 List(plain)，要么将其它页统一到 20（**只能选一个方向**）。

### 3.5 PlayerView 仍自带一套独立刻度

20/22/28/18 无任何令牌对应：`PlayerView.swift` 内 `.padding(.top, 20)`、`(.top, 22)`、`(.bottom, 28)`、`(.bottom, 18)` 各 1 处，`.padding(.horizontal, 20)` 4 处（快照内 8/10/12/16/24/32 可映射 `s/gapTitle/m/l/xl/xxl`）。

---

## 四、字重与字号

### 4.1 两套字体语言

| 来源 | 次数 |
|---|---|
| `DS.Font.*` | **199** |
| `.caption` 系 | 69（+ `.caption.weight(...)` 3、`.monospacedDigit()` 2） |
| `.caption2` 系 | 59（+ `.weight(...)` 4） |
| `.footnote` 系 | 23（+ `.weight(...)` 2） |
| `.subheadline` 系 | 22（+ `.weight(...)` 6、`.monospacedDigit()` 1） |
| `.headline` | 13 |
| `.title3` 系 | 6（+ `.weight(.semibold)` 5、`.monospacedDigit()` 1） |
| `.callout` / `.body` / `.title2` | 5 / 3 / 2 |

同一语义取值不同：`DS.Font.caption` = 12/**medium** vs 系统 `.caption` = 12/regular；`DS.Font.footnote` = 13/regular vs `.caption2` = 11/regular。**且 DS.Font 全是固定 `system(size:)`，不随动态字体缩放；系统样式会缩放** → 用户调大「文字大小」时一半界面变大、一半不动。

逐页分裂（DS : SYS）：

| 页面 | DS | SYS | 判读 |
|---|---|---|---|
| PlayerView | 26 | **61** | 系统为主 |
| AlbumView | 9 | **37** | 系统为主 |
| ShelfView | 2 | **24** | 几乎全系统 |
| DownloadView | **0** | 20 | 全系统 |
| MineView | 3 | 19 | 系统为主 |
| BrowseView | 19 | 18 | 五五开 |
| AlbumReviewsView | 23 | 0 | 纯 DS |
| PlayQueueSheet | 16 | 0 | 纯 DS |
| TrackCommentsPanel / AnchorProfilePage / BookmarksView / RankListView | 14 / 10 / 10 / 10 | 0 | 纯 DS |

### 4.2 同一条「列表行标题」5 种写法

| 位置 | 实际值 | 折合 |
|---|---|---|
| ShelfView.swift:466 `Text(c.title)` | `.font(.headline)` | 17 / semibold |
| BrowseView.swift:1075 `Text(card.title)` | `.font(.body)` | 17 / regular |
| HqBooksView.swift:149 `Text(book.title)` | `DS.Font.subheadline.weight(.medium)` | 15 / medium |
| RankListView.swift:253 `Text(card.title)` | `DS.Font.subheadline` | 15 / regular |
| DownloadView.swift:862（同 `BookDownloadCard` 标题） | `.font(.subheadline.weight(.semibold))` | 15 / semibold |
| DownloadView.swift:1004 | `.font(.headline)` | 17 / semibold |

建议：行标题统一 `DS.Font.title`(17/semibold)，副标题 `DS.Font.footnote`(13)。

### 4.3 分区/页面标题 4 种

| 位置 | 实际值 |
|---|---|
| HomeView.swift:151（「为你推荐」说明上方的标题） | `DS.Font.headline` = 22/semibold |
| BrowseView 分类名 | `.font(.title2.bold())` = 22/**bold** |
| PlayerView 面板标题 | `.font(.title3.weight(.semibold))` = 20/semibold |
| 「继续收听」类小分区标题 | `.font(.headline)` = 17/semibold |

### 4.4 图标笔触 vs 文字字重

- **chevron（同一种「进入/收起」指示）现在 7 种设置**：`DS.Font.minimum`(11/medium，AlbumView:1202、PlayerView:563、FollowedAnchorsView:102)、`DS.Font.caption`(12/medium，AlbumView:1241)、`.caption2`(11/regular，HqBooksView:164、SourcesView:309)、`.caption`(12/regular，PlayerView:2295)、`.subheadline`(15/regular，BrowseView:511)、`DS.Font.footnote.weight(.semibold)`(13/sb，MiniPlayerBar:137/198)、`DS.Font.body.weight(.semibold)`(17/sb，PlayerView:295)；另有 ShelfView:500/538、HqBooksView:212 三处**无字体**（默认 17/regular）。
- **15 处 `Image(systemName:)` 完全没有字体**（默认 body 17/regular，落在 11–13pt 文字旁）：AlbumReviewsView:350、AlbumView:256/275/300、CategoryTiles:194/202、DownloadView:1037、HomeView:82/88/322、MineView:490/550、SourcesView:291/327、TrackCommentsPanel:217。
- **大图标压在细文字上**：空态/错误态用 `DS.Font.display`(28/bold) 配 11–15/regular 正文（HomeView、HqBooksView 的 `SurfaceEmptyState`、ShelfView 空态）。建议图标与首行文字同档：图标用 1.4–1.6× 首行字号 + 同字重，例如 15/semibold 文字配 `DS.Font.headline`(22/semibold) 图标，而不是 28/bold 配 15/regular。

---

## 五、颜色越界

### 5.1 语义色两套并行（提高对比度只生效一半）

`DS.Palette.onSurfaceVariant`（DesignTokens:107–111）是动态色，系统「提高对比度」时自动升到 `.label`；注释写「全站 30+ 处引用一次覆盖」，实际：

| 机制 | 次数 | 响应提高对比度 |
|---|---|---|
| `DS.Palette.onSurfaceVariant` | **95** | ✅ |
| `.foregroundStyle(.secondary)` | **104** | ❌ |
| `.foregroundStyle(.tertiary)` | 16 | ❌（且 DS 无对应档） |
| `Color.secondary` | 25 | ❌ |

建议：104 处 `.secondary` → `DS.Palette.onSurfaceVariant`；新增 `onSurfaceTertiary` 令牌覆盖 16 处 `.tertiary`。

### 5.2 裸色清单（绕过 Palette，值/语义与令牌不等）

| 位置 | 实际值 | DS 对应物 |
|---|---|---|
| **PlayerView.swift:2230** | `Color(uiColor: .darkGray)` | ❌ 无（深浅色都不变） |
| PlayerView.swift（封面渐变） | `Color.indigo` | ❌ 无 |
| BrowseView / PlayerView / SourcesView 等共 6 处 | `Color(uiColor: .systemBackground)` | ✅ `DS.Palette.surfaceBright` |
| BrowseView 2 处 | `Color(uiColor: .secondarySystemGroupedBackground)` | ✅ `surface` |
| BrowseView 2 处 | `Color(uiColor: .systemGroupedBackground)` | ✅ `surfaceDim` |
| 7 处 | `Color.orange` | ✅ `DS.Palette.warning` |
| 5 处 | `Color.green` | ✅ `DS.Palette.success` |
| 2 处 `.foregroundStyle(.red)` | 系统红 | ✅ `DS.Palette.error` |
| 6 处 | `Color.primary` | ✅ `onSurface` |
| BrowseView 描边 | `Color.primary.opacity(0.06)` | ✅ `DS.Palette.outline`（0.08，对比度档 0.22） |

### 5.3 透明度档位漂移

`Color.secondary.opacity(` 出现 0.06 / 0.10 / 0.18 / 0.25 / **0.6**（0.6 还被当**文字色**用），而令牌只有 `skeletonFill`(0.12)、`pillFill`(0.14)。建议收成两档：填充 `mutedFill`(0.12)、文字 `onSurfaceVariant`。

### 5.4 词表分裂

`Theme.accent` **58** 处直接引用 vs `DS.Palette.primary` 45 处（后者就是前者）→ 禁改主色时必漏。`Layout.cardFill`/`skeletonFill` 亦为颜色别名，建议 Layout 只保留尺寸。

---

## 六、对齐（列表首列竖线）

### 6.1 两条左基线：16 与 20

- **16**：`PanelRow.leading`（PlayQueueSheet/FollowedAnchorsView/BookmarksView）、`Layout.hPadding`、`DS.Space.l`、`.plain` List、`listRowInsets(leading:16)`（DownloadView:743）
- **20**：**MineView:21/268/531/582（4 个 List 未指定 listStyle）+ SourcesView:139 + Form 页（SettingsView:53、MineView:389）**

### 6.2 首列不是封面时，标题竖线在 76–114 之间跳

| 页面 | 计算 | 标题列起点 |
|---|---|---|
| FollowedAnchorsView:73/75（`PanelRow`） | 16 + 48 + 12 | **76** |
| BrowseView:1071 | 16 + 52 + 12 | **80** |
| DownloadView:858 | 16 + 56 + 12 | **84** |
| HqBooksView:145 | 16 + 64 + 12 | **92** |
| ShelfView:463（coverSize≈51@393pt） | 16 + 51 + 12 | **≈79** |
| RankListView:250–253 | 16 + **名次列 26** + 12 + 48 + 12 | **114** |

### 6.3 首列尺寸九种

| 尺寸 | 位置 | 令牌 |
|---|---|---|
| 44 | MiniPlayerBar.swift:14/236 | ❌ 无（`thumbRow` 是 48） |
| 48 | RankListView:250、FollowedAnchorsView:75、PlayQueueSheet:431 | ✅ `Layout.thumbRow` |
| ≈51（44–80 连续） | ShelfView:463 `Layout.coverSize(width)` | ⚠️ 与其他固定值天然不等 |
| 52 | BrowseView:1071 | ❌ 无 |
| 56 | DownloadView:858 | ❌ 无 |
| 64 | HqBooksView:145、DownloadView:1001、HomeView 续播卡 | ✅ `Layout.thumbContinue` |
| 96 | AlbumView:1225 | ✅ `Layout.thumbHeader` |
| 120 | AlbumView:1848 | ❌ 无 |
| 132 | TagStore:112 | ❌ 无 |

**PlayQueueSheet 的注释写「与书架/下载页缩略图同一档（Layout.thumbRow = 48）」，但书架实际是 coverSize≈51、下载页是 56** —— 这句话在实现上不成立。建议：行首列统一 48；续播卡 64；书墙 116（`thumbCard`）；书架行取消连续公式。

---

## 七、修复优先级

| 级别 | 问题 | 影响面 | 动作 |
|---|---|---|---|
| P0 | 行标题 5 种 + 分区标题 4 种 | 全部列表页 | 行标题 `DS.Font.title`；副标题 `DS.Font.footnote`；分区标题 `DS.Font.headline` |
| P0 | 卡片半径 9/12/16/18/24 并存 | 6 页 | 卡片 `DS.Radius.l`；同心值进 DS（`concentric` 两档） |
| P0 | 首列竖线 16 vs 20 | 切 Tab 即见 | 全 `List` 显式 `.plain` + `PanelRow.insets`；`Form` 页统一方向 |
| P0 | **把 `PanelRow` 提升进 DesignTokens** | 已 3 页在用 | 命名 `DS.PanelRow`，其余 5 页接上（首列/圆角/竖线一次收敛） |
| P1 | `.secondary` 104 处不响应提高对比度 | 全站辅助文字 | 换 `onSurfaceVariant`；新增 `onSurfaceTertiary` |
| P1 | 12 处系统 `.bordered*/.roundedBorder` | 12 文件 | 换 `dsGlass`/`dsChip` |
| P1 | chevron 7 种（含 3 处无字体） | 8 文件 | 行尾统一 `DS.Font.caption` + `onSurfaceVariant` |
| P2 | stack spacing 61% 裸数字（165 处） | 全站 | 4→`xs`、2→`xxs`、12→`m`、16→`l`；20/22/28 要么归到邻近档，要么登记新档 |
| P2 | 缩略图 44/51/52/56/96/120/132 | 9 页 | 48 / 64 / 116 三档，删连续公式 |
| P2 | 透明度 5 档 | 8 处 | `mutedFill`(0.12) 单一档 |
| P3 | `Theme.accent` 58 处绕过 `Palette.primary` | 全站 | 逐步换名 |
| P3 | `Color(uiColor: .darkGray)`（PlayerView:2230） | 1 处 | 换语义色或 `Palette.surfaceDim` |

---

## 八、方法与快照

- 扫描方式：遍历 71 个 .swift，正则抽取 `cornerRadius:`、`.padding(`、`(HStack|VStack|LazyVStack|Grid)(spacing:)`、`.font(`、`foregroundStyle/foregroundColor/Color.*`、`Image(systemName:)` 与其后 3 行字体、`dsGlass(radius:)`、`listStyle/listRowInsets`。注释行（`//`、`///`）全部排除；`DesignTokens.swift`/`Layout.swift` 不计入使用量。
- 快照 sha256（前 12 位，用于对齐版本）：PlayerView `3b9a3ea666b9`、ShelfView `33eccf458356`、AlbumView `f5bcd735f8e5`、BrowseView `2c3272c8bf7d`、HomeView `0674cb4999ef`、DownloadView `2980ea3b7ffa`、HqBooksView `829230d2e69d`、RankListView `7d62be4e7a14`、MineView `bec91469218f`、SettingsView `de376eb6a8bb`、SourcesView `82b24c786138`、MiniPlayerBar `9c9ca3a878a4`、PlayQueueSheet `48cc6203acea`、BookmarksView `b6da12f7ae29`、FollowedAnchorsView `dd37b60a6eaa`、AlbumReviewsView `f803f375e4ef`、TrackCommentsPanel `59212575d22e`、TagStore `c19055901e69`、CoverImage `5fd8f99d77df`、MultiSourceSearch `17da4cf75b77`。
- 需要复跑时：`python3` 脚本逻辑见本节描述（无外部依赖，纯正则+hashlib）。**若文件在阅读时已被改动，请以锚点文本为准重新定位。**
- 唯一需要真机核对的一类结论：系统默认值（insetGrouped 的 20pt、`.roundedBorder` 的约 5pt、`.bordered` 的圆角）。
- 未做：任何文件修改、任何代码落地。
