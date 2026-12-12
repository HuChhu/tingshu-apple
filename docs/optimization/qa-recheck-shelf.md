# 复查E：收藏/最近入口去重与书架体验（build 196）

> 复核基准：`/root/workspace/tingshu-apple`，HEAD `43b19f8`（chore: build196），分支 main。build196 提交本身只把 `CURRENT_PROJECT_VERSION` 195→196；收藏/最近相关的实际功能代码来自 build194 `e3ad3f3`（删除重复入口、书架封面行）和 build195 `6a1b2b2`（历史封面回填）。
> 构建证据：本机 `/tmp/b196.ipa`，2,793,907 B，md5 `e778be619a68ce4e3f2cd348d1bd9126`；包内 `Info.plist` 为 CFBundleVersion=196、CFBundleShortVersionString=1.5.43、CFBundleIdentifier=com.dsh.tingshu，最小 iOS 17.0。
> 复核时间：2026-11-30 13:25–13:45（Asia/Shanghai）
> 性质：只读代码复核；本机没有 build196 真机截图，不伪造视觉通过结论。
> 工作区说明：复核时 `Player.swift`/`LocalStore.swift`/`MineView.swift` 有其它成员未提交的听书统计清理改动，不属于 build196；本报告以 HEAD 43b19f8 的代码为准，未修改任何代码。

## 0. 结论

| 检查项 | 结论 | 一句话说明 |
|---|---|---|
| 1. MineView 重复 NavigationLink | **PASS（用户可见）** | 「我的」根列表已无「我的收藏/播放历史」入口，只剩听书统计、书源管理、缓存管理、播放设置、外观配色、运行日志；收藏/最近只在书架页签。 |
| 2. ShelfView 收藏/最近是否为海报行 | **PASS** | `recentRow`/`favRow` 都是 78×78 的 `CoverImage` 封面行；build196 的 ShelfView 改动只加了搜索历史，未改这两行。 |
| 3. 收藏封面回填覆盖旧记录 | **PASS（有边界）** | `FavCoverFix` 扫空 `coverUrl` 收藏，`backfillFavorite` 逐条补标题/作者/封面；只补空字段，不覆盖已有值；非空但坏 URL 不在覆盖范围。 |
| 4. 播放历史封面回填覆盖旧记录 | **PARTIAL** | 代码已加 `backfillRecentCover`（同一 bookUrl+sourceId 的全部空封面旧记录都会补），但 `FavCoverFix.startIfNeeded()` 只在「收藏」页签的 onAppear 调用；只进「最近」或首页不会触发。 |
| 5. 空态文案 | **PASS（有缺口）** | 收藏「还没有收藏 / 在专辑页右上角点心形收藏」、最近「还没有播放记录 / 点一集开始播放就会记录」均准确；收藏空态没有「去分类找书」行动按钮（死页面 FavoritesPage 反而有）。 |
| 6. 删除操作 | **FAIL / PARTIAL** | ShelfView 的收藏、最近 List 都没有 `.onDelete`/`.swipeActions`；`LocalStore.removeRecent` 只有不可达的 HistoryPage 在用，`clearRecent` 无入口。 |
| 7. 点击目标 | **PARTIAL** | 收藏 NavigationLink 整行、最近 Button 整行都可点；但最近行尾部 chevron 暗示进入详情、实际点击是续播；搜索历史删除按钮只有 22×22，小于 44pt 热区。 |
| 8. 静态自检 | **PASS** | `ios/precheck-swift.sh`、`ios/check-whitelist.sh`、`git diff --check` 全绿；仅 `WebViewSniffer.swift` 既有 parens WARN。 |

**总判定：build196 的「重复入口」和「书架封面行」可以签收；「收藏封面回填」基本可用；但「播放历史封面回填」少了触发入口，「书架删除操作」是明确缺口，书架体验尚不能算完整体验。**

## 1. 入口去重核对

### 1.1 MineView 根列表

- `ios/ios-shell/Views/MineView.swift:47` 的注释明确写「收藏/历史已在书架，这里不重复」。
- 当前 `MineView` 的「内容与服务」Section（`MineView.swift:62-77`）只有：
  - 书源管理（`SourcesView`）
  - 缓存管理（`CachePage`）
- 「偏好」Section（`MineView.swift:81-98`）只有播放设置、外观配色；「支持」只有运行日志。
- `grep -R -E "FavoritesPage|HistoryPage" ios/ios-shell` 只在 `MineView.swift:241/290` 找到两个 **struct 定义**，没有任何 `NavigationLink` 或其它引用。用户可见入口确实已删除。
- 底部 Tab 结构见 `ios/ios-shell/ios_shellApp.swift:198-217`：只有 首页 / 分类 / 书架 / 我的 四个 Tab，没有「记录」或「收藏」独立 Tab。

### 1.2 收藏/最近唯一入口

- `ShelfView.Mode` 定义在 `ShelfView.swift:26`：`search = "搜索", favorites = "收藏", recent = "最近"`。
- 唯一入口是 `ShelfView.swift:38-43` 的 `Picker`（segmented），位于「书架」Tab 内；没有其它 `NavigationLink` 指向 FavoritesPage/HistoryPage。
- 结论：**用户可见层 PASS**。但 `MineView.swift:241` 的 `FavoritesPage`、`MineView.swift:290` 的 `HistoryPage` 仍是死代码；`favCount`（`MineView.swift:11`，只在 122 行赋值）也是删除入口后的残留。建议下一轮清理，避免两个真源。

## 2. 书架收藏/最近行核对

### 2.1 最近播放行

`ShelfView.swift:464-485`：

- 78×78 `CoverImage(r.coverUrl, cornerRadius: Layout.radiusThumb)`（`468-469`）。
- 封面右下角叠加 `play.circle.fill` 播放徽标（`470-473`）。
- 标题、当前集、来源（`475-479`）。
- 尾部 chevron（`481`），整行通过 `contentShape(Rectangle())` 扩大点击区（`484`）。

结论：**是封面海报行**，不是旧版纯文本行；只是 78×78 方形缩略图，不是两列 `PosterCard` 的 0.72 大卡，这与 build194 设计一致。

### 2.2 收藏行

`ShelfView.swift:509-521`：

- 78×78 `CoverImage(f.coverUrl, cornerRadius: Layout.radiusThumb)`（`511-512`）。
- 标题两行、作者一行（`513-516`）。
- 尾部 chevron（`517-518`），整行由 `NavigationLink` 包住（`83-95`）。
- `favRow` 的 `width` 参数在 build194 改成固定 78 后已不再使用（`509`），属于残留参数，不影响运行。

### 2.3 CoverImage 底座

当前 `CoverImage.swift:24-50` 已使用 task-9 的 `Color.clear.overlay { ... }.clipShape(...)` 方案：`Color.clear` 接受外部 frame，图片在 overlay 内 `scaledToFill`，不会再把 480pt 原图尺寸带到布局。Shelf 的 78×78 固定 frame 因此是安全的。

## 3. 收藏封面回填核对

### 3.1 代码链路

1. `ShelfView.swift:99-101`：进入收藏页签时调用 `FavCoverFix.startIfNeeded()`。
2. `FavCoverFix.swift:63-73`：读取 `LocalStore.loadFavorites()`，筛出 `coverUrl.isEmpty` 且未被本进程 `tried` 标记的收藏。
3. `FavCoverFix.swift:111-129`：逐本调用 `SharedBridge.bookDetail(...loadFullPages:false, loadEpisodes:false)` 只取详情头部，不拉章节。
4. `LocalStore.swift:258-280`：`backfillFavorite` 按 bookUrl 或 sourceId+albumId 找到第一条收藏，只在标题/作者/封面为空时补值，不覆盖已有非空值；写盘后返回是否变化。
5. `FavCoverFix.swift:126-128`：每补上一本发一次 `.favCoversUpdated`；`ShelfView.swift:67-69` 收到后 `reloadLists()`，实现边补边显示。

### 3.2 覆盖范围与边界

- **旧记录封面为空**：覆盖。`Favorite` 的 `coverUrl` 是必填 String；从旧占位卡收藏时存空串，进入收藏页会补。
- **已有非空但坏 URL**：不覆盖。`backfillFavorite` 只补空字段；`Layout.coverURL` 只修 `imagev2.xmcdn.com/imagev2.xmcdn.com` 重复前缀这一种旧坏格式，其它坏 URL 仍会占位。建议不要把它当成万能修复。
- **只补第一条匹配**：`LocalStore.swift:263-267` 用 `firstIndex`；同一本书若在旧数据中有多条不同 bookKey 的收藏（理论上可能来自不同源），只有第一条被补。正常单源收藏不存在此问题。
- **非空封面卡收藏**：`AlbumView.applyDetail`（`AlbumView.swift:501-512`）还会在详情落地时调用一次 `LocalStore.backfillFavorite`，即使 FavCoverFix 没跑也能补（该路径不发 `.favCoversUpdated`，见 5.3 的刷新问题）。

结论：收藏封面回填 **PASS（空字段旧数据）**；对非空坏 URL、重复收藏记录有边界。

## 4. 播放历史封面回填核对

### 4.1 代码链路

- `LocalStore.swift:284-338` 的 `Recent` 结构有 `var coverUrl: String = ""`，旧 JSON 缺该字段时 `decodeIfPresent` 回落空串（`315`）。
- `FavCoverFix.swift:60-75`：同一轮回填同时收集 `LocalStore.loadRecent()` 中 `coverUrl.isEmpty` 的记录，按 `sourceId + ":" + bookUrl` 去重。
- `FavCoverFix.swift:84-86`：最近记录按源分组后取 `recents.prefix(maxPerRun)`（最多 8 个分组）。
- `FavCoverFix.swift:131-142`：`fixRecent` 取详情头部，调用 `LocalStore.backfillRecentCover`，补上就发 `.favCoversUpdated`。
- `LocalStore.swift:448-465`：`backfillRecentCover` 遍历**所有**满足 `bookUrl` 相同、`sourceId` 相同且 `coverUrl` 为空的历史记录，逐条写入同一个封面；不是只补第一条。因此「旧记录」覆盖范围是完整的（同一本书的多个章节历史都会刷新）。
- `Player.swift:1710-1717`：新播放记录写入时带 `currentBook?.coverUrl`，新数据正常情况下不会为空。

### 4.2 关键缺口：触发入口

`FavCoverFix.startIfNeeded()` 的全部调用点：

- `ShelfView.swift:99-101`：只在 `content(width:)` 的 `.favorites` 分支 `.onAppear` 调用。
- `MineView.swift:278-284`：死页面 `FavoritesPage.onAppear` 调用，但该页面无入口。

`.recent` 分支（`ShelfView.swift:102-116`）**没有** `FavCoverFix.startIfNeeded()`；`HomeView.swift:93-96` 只在 `onAppear` 执行 `recent = LocalStore.loadRecent()`，没有回填调用，也没有监听 `.favCoversUpdated`。

**后果**：用户如果从不点「收藏」页签，只打开「最近」或首页「继续收听」，旧记录的空白封面不会自动补；这些记录会一直显示 `book.closed` 占位。build195 只把「回填函数」扩展到了 recent，build196 没有把「触发入口」补到 recent/首页，属于 PARTIAL。

**建议**：
- 在 `ShelfView.shelfBody` 的根 `.onAppear` 调用 `FavCoverFix.startIfNeeded()`（不只是在 favorites 分支），或切到 `.recent` 时调用；
- `AlbumView.applyDetail` 落地详情时同时调用 `LocalStore.backfillRecentCover`（当前只调 `backfillFavorite`），这样从首页继续收听打开详情就能补；
- 或让 `Player.pushRecent` 在写入新记录前，用当前 `currentBook` 的非空封面更新同 bookUrl 的旧记录。

### 4.3 次要缺口：8 条上限与失败重试

- `FavCoverFix.swift:85`：`recents.prefix(maxPerRun)` 只取前 8 个去重后的 bookUrl+sourceId。
- `FavCoverFix.swift:132-142`：`fixRecent` 失败（详情取不到/无封面）不记录 `tried`；对比收藏路径 `fix` 失败会 `markTried`（`110-124`，`144-148`）。
- 后果：如果前 8 条旧记录的源都超时，它们会在每次进入收藏页时反复重试，且后面的记录永远轮不到；超过 8 本旧历史时回填进度会被卡住。
- 建议：为 recent 增加按 `sourceId:bookUrl` 的 `triedRecent` 集合（或失败冷却表），并允许按失败次数继续轮转。

### 4.4 并发风险

`LocalStore.backfillRecentCover`（`LocalStore.swift:452-465`）是「读整表 → 改 → 写整表」，没有锁；`pushRecent`（`441-446`）和 `removeRecent`（`475-480`）也没有锁。`FavCoverFix` 在后台 Task 中调用，可能和播放器主线程写最近记录并发，导致刚写入的一条历史被回填的旧快照覆盖。收藏表已有 `favoriteLock`（`200-202`），最近表没有对应锁。建议加 `recentLock` 或统一在主线程串行提交。

## 5. 空态、删除、点击目标核对

### 5.1 空态文案

- 收藏：`ShelfView.swift:80-81`：`"还没有收藏" / "在专辑页右上角点心形收藏"`。文案准确（`AlbumView.swift:3` 也写明右上角收藏），但没有行动按钮；死页面 `FavoritesPage` 的 `"去分类找书"`（`MineView.swift:253-254`）没有迁移过来。
- 最近：`ShelfView.swift:103-104`：`"还没有播放记录" / "点一集开始播放就会记录"`。准确。
- 结论：文案 PASS；收藏空态缺 CTA，建议补「去分类找书」（用 `TabRouter.switchTo(1)` 或 NavigationLink 到 `CategoryView`）。

### 5.2 删除操作（主要缺口）

- 收藏：`ShelfView.swift:83-95` 的 `List(favorites)` 没有 `.onDelete`，也没有 `.swipeActions`；用户只能点进专辑页再点右上角心形取消收藏（`AlbumView.swift:219-231` 有 toggle，且详情里取消时才会更新收藏）。
- 最近：`ShelfView.swift:106-116` 的 `List(recent)` 也没有 `.onDelete`/`.swipeActions`；`LocalStore.removeRecent(id:)`（`475-480`）只在死页面 `HistoryPage` 的 swipeActions 中调用（`MineView.swift:328-333`），当前用户无法在书架删除一条最近播放记录。
- 清空：`LocalStore.clearRecent()`（`473`）没有任何可达入口；没有「清空播放记录」菜单。
- 结论：**删除操作 PARTIAL/FAIL**。建议：
  - 收藏行加 `.swipeActions(edge: .trailing)`，用现有 `LocalStore.toggleFavorite(...)` 的完整字段取消收藏，或补一个按 `BookKey` 删除的 `removeFavorite`；
  - 最近行加 `.swipeActions` 调用 `LocalStore.removeRecent(id: r.id)`；
  - 若产品需要，在最近页签工具栏加「清空」调用 `LocalStore.clearRecent()`。

### 5.3 点击目标

| 位置 | 当前行为 | 评价 |
|---|---|---|
| 收藏行 | `NavigationLink` 整行 → `AlbumView`（`ShelfView.swift:83-95`） | PASS，符合「点海报进详情」 |
| 最近行 | 整行 `Button` → `playRecent` 续播（`106-113`，`488-493`） | 基本 PASS；但尾部 `chevron.right`（`481`）暗示「进入详情」，实际点击是播放，视觉语义不一致，建议去掉 chevron 或改成播放图标/加详情入口 |
| 空态 | 收藏/最近空态没有可点按钮；`placeholder` 只有文字和图标（`523-531`） | P3，收藏空态应补「去分类找书」 |
| 搜索历史删除 | `FlowChips` 的 xmark 只有 `22×22`（`ShelfView.swift:567-570`），小于 `Layout.hitTarget=44`（`Layout.swift:67`） | P3，触控热区偏小；若扩大，注意不要撑高 chip 行 |

### 5.4 搜索栏与页签的交互

`.searchable` 挂在 `ShelfView` 的 `NavigationStack` 根（`ShelfView.swift:48`），收藏/最近页签也显示搜索框。`submitSearch()`（`411-415`）只调用 `beginSearch()`，不会把 `mode` 切回 `.search`；用户在「收藏」或「最近」页签输入关键词提交后，搜索结果已经加载但界面仍停在收藏/最近列表，看起来像「搜索没反应」。建议搜索只在 `.search` 模式显示，或在 `submitSearch`/`beginSearch` 里先设 `mode = .search`。

## 6. 其它观察

1. **死代码/双实现**：`MineView.swift:241-287` `FavoritesPage` 与 `290-352` `HistoryPage` 无入口；前者空态有「去分类找书」按钮，后者有 swipe 删除，说明 build194 删入口时没把这两个行为迁移到 ShelfView。建议删除死页面，或改为只包一层跳转 ShelfView 的薄封装，避免未来重新接回时出现第二套行样式。
2. **favCount 残留**：`MineView.swift:11`/`122` 仍读取收藏数量但不展示，随死页面一并清理。
3. **收藏回填通知**：`AlbumView.applyDetail`（`501-512`）只调用 `backfillFavorite`，不发 `.favCoversUpdated`；如果收藏页在详情页下面，返回时可能需要 `ShelfView` 的 onAppear 再次重启 FavCoverFix 才能刷新。建议详情回填后也发通知，或让 ShelfView 在返回时重读。
4. `ShelfView.favRow` 的 `width` 参数（`509`）已未使用；不是 bug，顺手可删。

## 7. 自检与证据

| 检查 | 结果 |
|---|---|
| `cd /root/workspace/tingshu-apple && bash ios/precheck-swift.sh` | PASS（唯一 WARN：既有 `WebViewSniffer.swift` parens 179/186，与本次无关） |
| `sh ios/check-whitelist.sh` | PASS：禁词 0 / import 合规 / Actual=5 / 三件套+后台模式在位 |
| `git diff --check` | clean |
| build196 IPA | `/tmp/b196.ipa`，2,793,907 B，md5 `e778be619a68ce4e3f2cd348d1bd9126`；`/tmp/ipa196/Payload/Tingshu.app/Info.plist` CFBundleVersion=196、1.5.43、com.dsh.tingshu |
| build196 代码基线 | `git show 43b19f8 --stat`：只有 `ios/Tingshu.xcodeproj/project.pbxproj`（195→196）；功能改动见 `e3ad3f3`、`6a1b2b2`、`ad45bbf` |
| 真机截图 | **无 build196 真机截图**；本报告不据此给出像素级 PASS |

## 8. 最终判断

- **可以签收**：重复入口已从 MineView 根列表移除；收藏和最近在书架页签内各有唯一入口；两行均为 78×78 CoverImage 封面行；收藏空封面的旧记录在进入收藏页时可由 FavCoverFix 补齐。
- **不能签收（需下一轮修复）**：
  1. P1 `ShelfView` 最近/收藏没有删除手势（收藏只能进详情取消，最近完全删不了；clearRecent 无入口）。
  2. P1/P2 播放历史封面回填没有在「最近」/首页触发，只靠用户先进收藏页；近期旧记录仍可能长期空白。
  3. P2 recent 回填 8 条上限无失败记忆，前 8 条失败会饿死后续记录；`backfillRecentCover` 与 `pushRecent` 无锁并发风险。
- **建议 build197/下一轮优先**：先补删除操作和 recent 回填触发，再清理 FavoritesPage/HistoryPage 死代码；补完后再用真机截取书架收藏/最近、空态、左滑删除四组截图复验。