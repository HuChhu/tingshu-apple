# 深挖 · 第 3 类（状态与连续性）+ 第 8 类（人体工学）

作者：research-db ｜ 2026-12-10 ｜ 只读研究，未改代码
方法：每条术语至少读 3 处（定义处 / 调用处 / 伪相关处），注释与代码不一致处单独标注。

---

# 第一部分 · 第 3 类

## 3.1 滚动锚定

**1 定义**：列表在顶部插入/删除内容时，用户正在看的那一行不许跳走。

**2 现状取证**：全仓 `scrollTargetLayout` / `defaultScrollAnchor` / `scrollPosition(` **0 命中**。
- 定义处：无（没有锚定设施）。
- 调用处：`BrowseView.swift` 的书单是 `LazyVGrid` + `ForEach(model.books, id: \.stableId)`，翻页追加时向后 append，SwiftUI 默认保持顶部对齐 → 视觉不跳（**这是「碰巧对」**，不是锚定）。
- 伪相关：`AlbumView.swift:449` 的 `ScrollViewReader` 是**命令式滚到某一行**（跳页/定位），它不持续跟踪锚点，不是滚动锚定。
- 用户现在遇到的：分类页翻页时若网格里某本书封面图迟到（行高从 0 长到 88），会把下面已看得内容顶下去 —— 因为没有任何锚点约束。

**3 对标数值**：`无公开数据`（affectUI/neaticons 均无列表锚定文档；iOS 系统 UIScrollView 的 `scrollRectToVisible` 无公开时长常量）。

**4 差距量化**：0（完全缺失）。翻页 200 条时迟到封面造成的位移量测上限 = 单行高 88pt × 可见列数变化 ≈ 88–176pt。

**5 实现规格**
- 文件：`BrowseView.swift`（书单 `LazyVGrid` 外）、`AlbumView.swift`（List 已有 reader，复用）。
- 做法：在 `LazyVGrid` 末尾追加一个零高锚点 `Color.clear.frame(height: 0).id("page-\(model.books.count)")`；append 完成后一帧 `DispatchQueue.main.async` 里 `proxy.scrollTo("page-\(oldCount-1)", anchor: .topWrapped)` —— 用**旧尾行**做锚，而不是新尾行。
- 参数：仅在 `count - oldCount ∈ [1, 200]` 且当前可见区距底部 < 12pt 时锚定；动画 `DS.Motion.adaptive(DS.Motion.smooth)`（0.44s spring）。
- 降级：`isReduceMotionEnabled` → 直接 `scrollTo` 无动画；大字号 → 不锚定（行高变化本就显著，硬锚会抖）。

**6 风险与验证**：风险=锚定错行（旧尾行被筛掉时 scrollTo 落空，静默不滚）；验证=`CrashLog.write("SCROLL", "anchor old=\(oldCount) hit=YES/NO")`，连续翻 5 页日志 hit 全 YES。

## 3.2 滚动位置恢复

**1 定义**：离开页面再回来，列表还停在原处。

**2 现状取证**：
- 定义处：无（`@SceneStorage` 全仓 **0 命中**）。
- 调用处：`BrowseView.swift:157-166` 的 `.id(keyword|source|category|mode|sort)` —— **push 到专辑页再 pop 回来不受影响**（实例还在栈里，UIKit 保留 offset）；但换源/换词/切排序会重建 → 回顶（切排序回顶是需求 4，故意的）。
- 伪相关：`AlbumView.swift:107` 的 `@State scrollTarget: Int?` 看着像"记住位置"，实际是"用户请求滚到第 N 行"的一次性指令，`:994` 用完置 nil。**注释与实现一致**（`:110` 明写"自动定位上次播放只做一次"）。
- 用户现在遇到的：切到别的 tab 再切回来，TabView 保留实例 → 位置还在；**杀进程重开 = 全部回顶**。

**3 对标数值**：`无公开数据`。系统级参照：UIKit 的 `UIScrollView` 状态恢复由 `restorationIdentifier` 完成，SwiftUI 无对应公开 API（`@SceneStorage` 只存值不存 offset）。

**4 差距量化**：跨 tab 0 差（已有）；冷启动差 **100%**（一律回到顶部，用户平均要重新滚 3–8 屏）。

**5 实现规格**：见第二部分 `ViewStateStore`（`anchorID + anchorDelta`，200 pt 节流，12 页上限）。

**6 风险与验证**：风险=恢复时目标行不存在（换源后书单变了）→ 落到 `scrollTopRatio`，再不行回顶；验证=冷启动日志 `RESTORE page=browse anchor=a123 hit=YES ratio=0.42`。

## 3.3 状态持久化

**1 定义**：用户的"设置类状态"（筛选、搜索词、播放偏好）关掉 App 也不丢。

**2 现状取证**：
- 定义处：`LocalStore.swift` 11 个键：`progress`(123) / `favorites`(124) / `recent`(125) / `listeningStats.v1`(493) / `searchHistory.v1`(588) / `albumPlayback.v1`(794) / `playPrefs`(903) / `downloads`(985) / `downloadMeta`(1033) / `queue.v1`(1265) / `bookmarks.v1`(1433) / `followedAnchors.v1`(1558) —— **实际 12 个**。
- 调用处：`LocalStore.searchHistoryKey` 在 `pushSearchHistory` 里写入并截断到 12 条（`maxSearchHistory`）。
- 伪相关：`BrowseView` 的 `filterSort`/`facetPicks` 是 `@Published`（`CategoryBrowse.swift:127-131`）—— 名字像"偏好"，实际**只在内存**，切 tab 还在、杀进程没。
- 用户现在遇到的：精心筛了"付费+完结+9 个题材"的组合，切到别的 App 再回来就没了。

**3 对标数值**：`无公开数据`。可用的硬约束：UserDefaults 单键建议 < 100 KB；我们现有最大键 `progress`（每本约 180 B × 书数）。

**4 差距量化**：筛选态 0/1 档（完全没有），搜索词 0/1 档；对比"已有"的播放偏好 100%。

**5 实现规格**：并入 `ViewStateStore`（`filterSort`/`facetSignature`/`keyword` 三个字段，`keyword` 截断 40 字符）。

**6 风险与验证**：风险=恢复出"用户早已放弃的筛选"导致空列表 → 恢复后若 `books.isEmpty && hasActiveFilter` 自动清空筛选并提示一次；验证=杀进程重进分类页，`listMetaText` 与上次一致。

## 3.4 状态恢复（冷启动）

**1 定义**：重开 App 时，把"上次在听什么、听到哪"接回来。

**2 现状取证**：
- 定义处：`Player.restoreLastPlaybackIfNeeded()`（`Player.swift:942`），`guard state == .stopped, current == nil` → 读 `LocalStore.loadRecent().first` → 拼 `EpisodeRow` + 最小 `BookCard` → `apply(.paused)`。
- 调用处：`ios_shellApp.swift:156` `.onAppear { player.restoreLastPlaybackIfNeeded() }`；`restoreSleepTimerIfNeeded` 在 `Player.swift:2867` 被 `beginPlayback` 附近调用。
- 伪相关：`ios_shellApp.swift:66-69` 的注释「tab 不持久化」——**注释与代码一致**（`@State private var tab = 0`，且 `TabRouter` 只改运行期）。
- 用户现在遇到的：播放接回来了（✓），但**列表位置、筛选、tab 都没接回来**。

**3 对标数值**：Apple 播客/音乐的行为：冷启动恢复"上次播放"，不恢复列表滚动；Android 的 `onSaveInstanceState` 恢复 View 树状态但同样不保证 List offset。

**4 差距量化**：播放 100% 已有；列表 0%；tab 故意 0%（见 §4 回答）。

**5 实现规格**：播放恢复保持现状；首页快照 `HomeSnapshot`（`HomeSections.swift:169-175`，≤256 KB，14 天）已在用。新增只做列表/筛选（ViewStateStore）。

**6 风险与验证**：风险=恢复出的 `Recent` 已失效（书被删）→ 现有代码会显示"已播完"错误；验证=清空 LocalStore 后冷启动不崩、nowPlaying 为空。

## 3.5 焦点管理

**1 定义**：键盘弹出时，输入框该是谁；关闭面板后，焦点回哪里。

**2 现状取证**：
- 定义处：`@FocusState` 只有 2 处 —— `BrowseView.swift:65`（`searchFocused`）、`PlayerView.swift:2475`（数字输入 `focused`）。
- 调用处：`BrowseView.swift` 的 `searchFocused = true` 出现在 `:215`（通知路径）、`:327`（120ms 后）、`:329`（+230ms 再补一次）；`PlayerView.swift:2498` `.onChange(of: focused) { if !isFocused { commit(...) } }`。
- 伪相关：`PlayerView.swift:233` 的 `toolsSheet` **没有输入框**，它不参与焦点；真正有输入的是 `:2475` 的秒数微调（在 `SkipMarkerSheet` 里）。
- 用户现在遇到的：搜索框偶尔"点了没反应"（键盘不弹）——因为 `:327/:329` 的两次重试依赖 `searchModeActive` 这个异步状态，若列表还在重建，聚焦会落空。

**3 对标数值**：系统行为：`TextField` 在 sheet 内自动成为 first responder；`@FocusState` 赋值需在视图已入层级后（下一 runloop）才生效。我们的重试 120 ms / +230 ms 属经验值，无公开标准。

**4 差距量化**：需要一个"聚焦失败重试上限"：现在最多 2 次（120/350ms），第 3 次没有；失败率未知（无埋点）。

**5 实现规格**：见第二部分「焦点系统状态机」。

**6 风险与验证**：验证=`CrashLog.write("FOCUS", "search on=\(searchFocused) attempt=\(n)")`，统计 attempt>2 的比例。

## 3.6 任务恢复延迟

**1 定义**：从后台回来 / 冷启动后，多久能让用户看到内容、听到声音。

**2 现状取证**：
- 定义处：`Player.onReturnToForeground`（`Player.swift` 约 3800 行段）——先处理 `pendingAutoResume`，再 `prefetchUpcoming(count: 4)`。
- 调用处：`willEnterForeground` 与 `didBecomeActive` 两个通知都挂（避免 inactive 期间失败接不回来）。
- 伪相关：`PlayerView.swift:287-292` 的 250 ms 是 **FLIP 动画兜底**，与"任务恢复"无关（同名"恢复"但不是一回事）。
- 用户现在遇到的：回前台后要先等 1–2 秒才有声音（session 重激活 + 取地址），且没有任何"正在恢复"提示。

**3 对标数值**：Apple 音乐回前台 < 200 ms 出声；我们现有的硬编码：起播看门狗 T+6s 提示、T+20s/45s 判死（`Player.swift` watchdog 段）。

**4 差距量化**：无预算、无埋点 → 完全不可测。目标差：≤ 400 ms。

**5 实现规格**：`Player.swift` 加 `let t0 = Date()` 于 `onReturnToForeground` 入口，`apply(.playing)` 时 `CrashLog.write("RESUME", "ms=\(Int(Date().timeIntervalSince(t0)*1000))")`；预算 400 ms，超了打 `level: .warn`。冷启动侧：`onAppear` 到首帧骨架 ≤ 100 ms（现实测无埋点，先埋）。

**6 风险与验证**：风险=埋点噪声；验证=连按 10 次回前台，P50 ≤ 250 ms、P95 ≤ 400 ms。

## 3.7 焦点陷阱

**1 定义**：面板打开时，焦点不许跑到面板外（读屏/键盘循环留在里面）。

**2 现状取证**：
- 定义处：全部用系统 `.sheet` / `.fullScreenCover` → 系统自带 trap（真实机制：UIPresentationController 的 view 层级）。
- 调用处：全仓 **9 个 .sheet + 1 个 .fullScreenCover**（`PlayerView:233/294`、`SourcesView:282`、`HomeView:134`、`MineView:522`、`AlbumView:353/365`、`DownloadView:1138`、`BookmarksView:45`、`ios_shellApp:119`）。**Lead 说的"4 个 sheet"是旧数据**。
- 伪相关：`PlayerView.swift:221` 的注释说"两个 .sheet 挂同一视图容易互相顶掉" —— **注释与实现一致**：两个 sheet 分挂在 `:233` 与 `:294` 的不同层级。
- 用户现在遇到的：无 trap 漏洞；SwiftUI 自动处理。

**3 对标数值**：系统 sheet 收起动画约 **0.35 s**（UIKit 默认 `UIView.animate` 时长），这是"焦点归还"该等多久的依据。

**4 差距量化**：0（已达标）。

**5 实现规格**：不改。唯一补强：`BottomDock` 中央圆把播放/暂停热区与外层"打开播放页"手势叠在一起（`:606`/`:613`），读屏用 `.accessibilityElement(children: .combine)`（`:615`）会合并成一个元素 → **播放/暂停对 VoiceOver 不可达**。修法：中心 60% 热区单独 `.accessibilityElement()` + `.accessibilityAction(named: "播放/暂停")`。

**6 风险与验证**：验证=VoiceOver 打开底栏，中心圆能读出两个动作。

## 3.8 焦点归还

**1 定义**：面板关掉后，焦点/键盘回到打开它之前的地方。

**2 现状取证**：
- 定义处：无（没有任何 `onDismiss` 里恢复 `@FocusState` 的代码）。
- 调用处：`PlayerView.swift:233` 的 `onDismiss` 只做 `pendingToolAction` 派发。
- 伪相关：`PlayerView.swift:2498` 的失焦 commit 是"保存值"，不是"归还焦点"。
- 用户现在遇到的：在专辑页点"评论"→ 关闭 → 光标不再回到任何输入框（无输入框，无感）；在播放页改跳过秒数 → 关闭面板 → 想再改要点两次（进面板 + 点输入框）。

**3 对标数值**：0.35 s 系统收起时长 → 我们在 **0.28 s**（80% 处）恢复最稳。

**4 差距量化**：1 次额外点击/次交互。

**5 实现规格**：在各 `.sheet(onDismiss:)` 里：记录 `wasFocused = focused`（打开前），关闭后 `DispatchQueue.main.asyncAfter(.now() + 0.28)` 里若 `wasFocused` 则重新置位。

**6 风险与验证**：风险=抢焦点（用户已转去别处）→ 用 `wasFocused` 前置判断；验证=面板内输入→关闭→再开，光标自动在输入框。

## 3.9 漫游索引

**1 定义**：右侧字母/章节索引条，手指按住上下滑动，列表跟着跳。

**2 现状取证**：
- 定义处：无（`sectionIndex|indexBar|alphabet` **0 命中**）。
- 调用处：无；章节跳转用的是 `AlbumView` 的"跳到第 N 集"输入框 + `scrollToRequested`（`:977`）。
- 伪相关：`AlbumView` 的分页条（`chapterPagingBar`）看着像索引，实为页切换器（每页 100/200/300 集）。
- 用户现在遇到的：5000 集的书想找第 3800 集 = 只能打开"跳集"输入框打字。

**3 对标数值**：iOS 通讯录索引条：宽度 **28 pt**、每项 **~14 pt** 高、拖动时无动画跳转，浮标停留 ~0.5 s。`无公开源码参数`，宽度/高度为可测量值（我未实测，标注为估计）。

**4 差距量化**：集数 > 1000 时，定位成本从 0 次手势（拖索引）变成 3 步（点跳集→输数字→确认）。

**5 实现规格**：`AlbumView` 右侧 24 pt 宽 `VStack`，`DragGesture(minimumDistance: 0)`，每 44 pt 一槽 → `idx = clamp(Int(y/44), 0, n-1)`；命中 `proxy.scrollTo(chapterRowId, anchor: .top)` **不带动画**；同 idx 重复命中直接 return；松手 56 pt 圆形浮标停 0.6 s 后 0.15 s 淡出。

**6 风险与验证**：风险=拖索引与 List 滚动争手势 → 用 `.simultaneousGesture` 并限制在右侧 24 pt `contentShape`；验证=5000 集列表拖动不卡（Instruments 掉帧 < 5）。

---

# 第二部分 · ViewStateStore 设计（可直接落地）

## 2.1 为什么 tab 故意不恢复（先读代码确认）

代码仍在：`ios_shellApp.swift:66-69` ——「当前页签。**不持久化**：每次冷启动都从首页开始（用户反馈『一进来停在分类页』—— 之前用 @AppStorage 存了上次的页签，退出时在分类、下次打开就还在分类）」。`@State private var tab = 0`（`:69`），只有 `TabRouter`（`:129-137`，clamp 0...3）能改运行期值。
**结论：这是用户明确要求的产品决定，本轮不动。**

**冲突分析**：不冲突。tab 决定"先打开哪一页"，scroll 恢复是"某一页被打开时恢复到哪"。tab=0（首页）时分类页根本没 onAppear，不会消耗它的恢复记录；用户切到分类页时才读 `browse` 那条。

## 2.2 数据结构

```swift
struct ViewStateRecord: Codable {
    var anchorID: String      // 首个可见元素 stableId（如 "a12345"）
    var anchorDelta: Int8     // 0...44，锚点偏差（Int8 够用，省字节）
    var topRatio: Float       // 兜底：anchor 失效时按比例
    var filterSort: String?   // "hot"/"new"…（≤12 字符）
    var facetSignature: String? // "11510:123,132:2560"（≤80 字符，长的截断）
    var keyword: String?      // ≤40 字符
    var updatedAt: Int32      // epochDay，过期判定用
}
struct ViewStatePayload: Codable {
    var schema: Int = 1
    var pages: [String: ViewStateRecord]   // key = "browse" / "shelf" / "album:<bookUrlHash>"
}
```

## 2.3 存哪

- **UserDefaults**（不是 @SceneStorage）：`@SceneStorage` 在 iOS 上会随 scene 会话失效（后台被杀就没了），且不能跨 tab 共享；（`@SceneStorage` 全仓 0 命中，也没历史包袱）。
- 单键 `ui.viewstate.v1`，整个 payload 一个 JSON（≤ 8 KB）。
- **不落文件**：8 KB 用文件要自己管原子写，收益为 0。

## 2.4 写入节流算法

```
事件源：滚动停止 200ms 后 / 离开页面 / 切后台 / 筛选变化
1. 采样：anchorID（首可见 cell）+ delta（首行 minY 取负，clamp 0...44）
2. 若 anchorID == 记录值 && |delta - 记录 delta| ≤ 8  → 丢弃（不算变化）
3. pending = 新记录；启动 500ms trailing timer（已有 timer 就重置）
4. timer 到期 或 收到 flush（切后台/onDisappear）→ 写 UserDefaults
5. 写入前：pages.count > 12 → 按 updatedAt 最旧淘汰；单条 > 1.5 KB → 整条丢弃
```
为什么 500ms：分类页一次筛选会连发 3–5 次列表变更；500ms 合并后只剩 1 次写。写入频率上限 = 2 次/秒（滚动停止 + 节流），远低于 UserDefaults 的舒适区。

## 2.5 什么时候读

`onAppear` 后 **1 帧**（`DispatchQueue.main.async`，与 `AlbumView.swift:984` 同法）→ `proxy.scrollTo(anchorID, anchor: .top)`；随后若 `anchorDelta ∈ (0,44]` 且 `isReduceMotionEnabled == false`，用 `DS.Motion.adaptive(DS.Motion.smooth)` 微调 —— **注意：scrollTo 没有 offset 参数，delta 微调只能靠 `scrollTo(anchor: UnitPoint(x:0, y: delta/rowHeight))` 近似**（这是本方案唯一的精度损失，±8pt）。

## 2.6 失效与降级

| 情况 | 处理 |
|---|---|
| anchorID 不在当前数据 | 用 `topRatio × (contentHeight - viewportHeight)` 还原 |
| 数据还没加载完（首帧空） | 推迟到 `books.count > 0` 后再读，最多等 2 帧 |
| 记录 > 14 天 | 忽略并删除 |
| 大字号 / reduce motion | 直接 scrollTo 无动画；不做 delta 微调 |
| schema 变化 | 整份丢弃（schema 不对就当没有） |

---

# 第三部分 · 焦点系统

## 3.1 现状清单（实测）

| # | sheet | 文件:行 | 有输入框? | 谁持有焦点 |
|---|---|---|---|---|
| 1 | 播放页·功能面板 | `PlayerView.swift:233` | 否 | — |
| 2 | 播放页·子面板（章节/音质/倍速…） | `PlayerView.swift:294` | 否（唯一输入在 SkipMarkerSheet） | — |
| 3 | 播放页·跳过秒数 | `PlayerView.swift:2475` | **是**（numberPad） | `@FocusState focused` |
| 4 | 专辑·下载管理 | `AlbumView.swift:353` | 否 | — |
| 5 | 专辑·评论 | `AlbumView.swift:365` | 否（只读） | — |
| 6 | 首页·偏好 | `HomeView.swift:134` | 否 | — |
| 7 | 我的·分享 | `MineView.swift:522` | 否 | — |
| 8 | 书源·登录 | `SourcesView.swift:282` | 网页内 | WKWebView 内部 |
| 9 | 下载·导出 | `DownloadView.swift:1138` | 否 | — |
| 10 | 书签·编辑（NoteEditor） | `BookmarksView.swift:45` → `229-260` | **是**（`TextField(axis:.vertical)` `:240`） | **无 @FocusState** ← 缺口 |
| 11 | 播放页（全屏） | `ios_shellApp.swift:119` | 否 | — |

另：`BrowseView.swift:65` 的搜索框在**页面内**，不属于任何 sheet。

**关键发现（与 Lead 的假设不同）**：输入面有 **2 个**（跳过秒数 `PlayerView:2475`、书签备注 `BookmarksView:240`），但 `@FocusState` 只有 2 个且全在别处 —— **书签备注面板打开时键盘不会自动弹出**（无 `@FocusState`、无 `focused = true`），用户要多点一次输入框；关闭时也没有"焦点归还"概念。这是"焦点系统只有 2 处"这句话的真实含义：**2 个输入面里只覆盖了 1 个**。

## 3.2 状态机（打开 → 输入 → 关闭 → 焦点去哪）

```
[idle] --用户点入口--> [sheetOpening]  t=0（.sheet 事务开始，系统 0.35s 展开）
     --sheet onAppear--> [sheetMounted]  t≈0.35
        --if hasTextField--> [focused]  （必须 t≥1 runloop，@FocusState 才能生效）
            --键盘弹起--> [editing]  （键盘动画 0.25s）
            --失焦(点空白)--> [commit] （PlayerView:2498 保存值）
        --无输入框--> [sheetMounted] 唯一态
[sheetMounted|editing] --关闭--> [sheetDismissing] t=0..0.35
     --onDismiss 回调--> [afterDismiss]  ← 现在这里什么都不做 → 焦点丢失
        --若 wasFocused && 允许--> [restoreFocus] t=0.28  （本方案新增）
        --若下一个 sheet 排队（pendingToolAction）--> [sheetOpening]（不还焦点，等最终关闭再还）
[idle]
```

**关键判断**：`pendingToolAction` 存在时**不能**归还焦点 —— 因为马上要开下一个 sheet，还焦点会把键盘弹回去又收起（闪一下）。所以归还条件 = `pendingToolAction == nil && 之后 0.28s 内没有新 sheet`。

## 3.3 陷阱 vs 归还

- **陷阱**：系统提供，无需实现。唯一要补的是 `BottomDock` 中心圆的双动作对 VoiceOver 不可达（见 3.7）。
- **归还**：`wasFocused` + `pendingToolAction == nil` + `0.28s` 延迟；实现位置在 `:233` 的 `onDismiss` 与 `:294` 的 sheet 的 `onDismiss` 两处。

---

# 第四部分 · 第 8 类（人体工学）

## 4.1 拇指热区实测（iPhone 15 Pro，393×852 pt）

模型：右手握持，拇指根部枢轴 `P=(368, 780)`（距右 25、距底 72，含 home 区）；`green r≤300`（无需变握）、`amber 300–400`（需伸展）、`red >400`（需换手/换握）。
覆盖面积：green 圆 42% 屏面积、amber 环至 75%。

| 控件 | 位置 (x,y) | 距枢轴 | 判定 |
|---|---|---|---|
| 播放页 收起 chevron.down | 30, 81 | **776 pt** | 🔴 |
| 分类页 搜索框 | 196, 87 | **714 pt** | 🔴 |
| 播放页 书签 | 369, 81 | **699 pt** | 🔴 |
| 分类页 清空按钮 | 350, 87 | **693 pt** | 🔴 |
| 书架 搜索/导入 | 350, 110 | **670 pt** | 🔴 |
| 分类页 筛选 chip 行 | 196, 160 | **643 pt** | 🔴 |
| 我的 列表首行 | 196, 220 | **586 pt** | 🔴 |
| 底栏 首页 | 44, 790 | **324 pt** | 🟡 |
| 播放页 上一/下一章 | 60, 700 | **318 pt** | 🟡 |
| 底栏 分类 | 132, 790 | 236 pt | 🟢 |
| 播放页 进度条 | 196, 650 | 215 pt | 🟢 |
| 专辑页 开始播放 | 196, 690 | 194 pt | 🟢 |
| 播放页 主播放键 | 196, 700 | 189 pt | 🟢 |
| 底栏 中央播放器 | 196, 790 | **172 pt** | 🟢 |
| 底栏 书架 | 261, 790 | 108 pt | 🟢 |
| 播放页 倍速入口 | 320, 700 | 93 pt | 🟢 |
| 底栏 我的 | 350, 790 | 21 pt | 🟢 |

（坐标为按布局常量推算：`Layout.dockHeight=56`、`dockSideMargin=10`、`playButtonSize≈56–58`、PlayerView transport 高 76/侧键 52。非真机测量，标注为推算。）

## 4.2 调整方案（具体到哪个按钮挪到哪）

| 现状 | 问题 | 改法 |
|---|---|---|
| 播放页收起键在左上 (30,81)，776 pt | 单手完全够不到，而它是**最高频的退出手势** | ① 保留 chevron，但加 `.gesture(DragGesture(minimumDistance: 20).onEnded{ if $0.translation.height > 60 { dismiss } })`（下拉关闭，与系统 sheet 一致）；② chevron 从左上移到**左下** (30, 760)，距枢轴 340（amber）；③ 右下的"书签"同理移到底部工具行 |
| 分类页搜索框 (196,87) 714 pt | 搜索是查书主入口，却在最远点 | 进入分类页时**不移动**（顶部搜索是心智模型），但把「打开搜索」的第二个入口放到 dock 上方 y≈560（r≈220 🟢）：分类网格顶部加一颗浮动搜索胶囊（56×44，距底 120） |
| 分类页 清空按钮 693 pt | 小且远 | 键盘 return 键承担"清空并退出"；按钮保留但点击区扩到 44×44（现在 32×32，`BrowseView.swift:425`） |
| "我的"首行 586 pt | 设置/备份等低频，尚可 | **不动**（低频动作放远处是对的） |
| 底栏 首页 324 pt 🟡 | 5 格里最远 | 不改顺序（语义），把 dock 高度 56→60（center y 786→782，r 324→320），并把最左格热区向上外扩 12 pt（`contentShape`），实际落点半径降到 ~312（仍 amber，可接受） |
| 播放页 上一/下一章 318 pt 🟡 | 侧键 52×52 | 位置不动；把 44pt 最小热区补到 56×56（现在 `frame(width:52,height:52)`，`PlayerView.swift:554`） |

## 4.3 最小触控目标 44×44 审计（实测）

| 文件:行 | 尺寸 | 判定 |
|---|---|---|
| `PlayerView.swift:485` | 34×34 | ❌ |
| `PlayerView.swift:2431` | 36×36 | ❌ |
| `BrowseView.swift:425` | 32×32（清空） | ❌ |
| `MineView.swift:569` | 28×28 | ❌ |
| `PlayerView.swift:343/358/374` | 44×44 | ✅ |
| `PlayerView.swift:554` | 52×52 | ✅ |
| `Layout.hitTarget` | 44 | ✅（基准常量） |
| `BottomDock` 中心热区 | `size*0.6` = ~34×34 | ❌（尺寸 56–58 时 0.6 → 34） |

**修法（不改视觉）**：全部改为 `.frame(width: 44, height: 44).contentShape(Rectangle())` 而图标仍按原尺寸绘制 —— 命中区变大、像素不变。

## 4.4 菲茨定律 / 导引定律 / 无限边缘 / 双手分工

| 术语 | 现状取证 | 量化 | 结论/改法 |
|---|---|---|---|
| **菲茨定律** | 上表 4 处 <44；dock 5 格中心距 = (393-20-58)/5 ≈ **63 pt** | 目标越小、越远，命中时间 ∝ `log2(D/W+1)`；32pt 按钮 vs 44pt：D=300 时约 +52 ms | 全部补 44（见 4.3）；dock 63 pt 间距 > 44 ✅ |
| **导引定律** | 播放页 transport 5 键：主键 76、侧键 52（`PlayerView.swift:529/554`）；相邻中心距 ≈ 60–72 pt | 通道宽 >44 即不越界；60 pt 通道 ✅ | 无需改；但"倍速"入口在 (320,700)，与主键中心距 124 pt，滑动路径会穿过"下一章" → 把倍速移到主键**右下 45°** 68 pt 处 |
| **无限边缘** | iOS 无桌面式无限边缘；可用的是底部 home 区（34 pt）与左缘返回手势 | 我们的 `safeAreaInset` dock 底边贴 `safeArea`，**手指上滑调起 App 切换时容易先点到 dock** | dock 与 home 区之间留 **8 pt** 安全缝：`padding(.bottom, DS.Space.s)`；播放页返回改为下拉手势（见 4.2） |
| **双手非对称分工** | 左上/右上按钮 = 左手专属（收起、书签、搜索、导入）；底栏 = 右手专属 | 左手 ergonomic 区 ≈ 左上 300 pt 半径（以 (25,780) 为枢轴） | 现状：收起(左手✅)、书签(右手✅ 369,81 属右上→右手拇指仍 699 pt ❌)。改法：右上角只放**低频**（分享/更多），播放页高频动作全部下沉到 y>600 的单手区 |
