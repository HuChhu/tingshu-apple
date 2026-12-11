# 设计审计 · 第 3 类：状态管理与体验连续性（2026-12-10 01:10 CST）

范围：全仓只读审计（重点 `Player.swift` / `LocalStore.swift` / `AlbumView` / `BrowseView` / `PlayerView` / `ios_shellApp`）
本轮**未改代码**；`swiftc -parse Player.swift` exit=0；三绿 PASS。

术语文本在「漫游索引」处被截断，第 10 行「返回栈位置还原」是同类补位（用户 3 个重点问题都落在它上面）。

---

## 总表

| 术语 | 我们的现状（文件:行号或「无」） | 判定 | 具体做法（数值） |
|---|---|---|---|
| **滚动锚定** | 无任何锚点 API（全仓 `scrollTargetLayout`/`defaultScrollAnchor`/`scrollPosition(` **0 命中**）；翻页追加时靠 SwiftUI 默认 | **缺失** | 分页 append 时在"旧尾行"上打 `.id("page-\(idx)-tail")`，append 后一帧（`DispatchQueue.main.async`，同 `AlbumView:984` 手法）执行 `proxy.scrollTo(tail, anchor: .top)`，用 `DS.Motion.adaptive(DS.Motion.smooth)`（0.44s spring）；只有"用户距离底部 > 0 且 < 12pt"时才锚定（超过 12pt 说明用户已手动离开，不拽回） |
| **滚动位置恢复** | `AlbumView:449` 有 `ScrollViewReader`，但 `scrollTarget` 是一次性（`:994` 消费后置 nil）；列表页无 offset 记录 | **半成品** | ① push/pop 已天然保留（不用做）；② 冷启动/换 tab：加 `PreferenceKey` 采样首行 `.minY`，**200ms 节流**写 `@SceneStorage("scroll.<page>") = "stableId|deltaPx"`；回场后一帧 `proxy.scrollTo(stableId, anchor: .top)`，若 `|deltaPx| ≤ 44` 直接不滚（避免 1px 抖动重排）；锚点书已被筛掉 → 清空不滚 |
| **状态持久化** | `LocalStore`：收藏/进度/最近/搜索历史/播放偏好/听书统计 ✓；**筛选·排序·滚动·tab 全不持久化**（`CategoryModel` 无落盘）；tab 明确不存（`ios_shellApp:66-68`） | **半成品** | 新增 `ViewStateStore`（UserDefaults key `ui.viewstate.v1`）：`sourceId / browseMode / filterSort / facetSignature / scrollAnchor`，**每页 ≤ 4 KB、最多 12 页 LRU**，写入**节流 500ms**（切 chip 会连发，必须防每帧写盘） |
| **状态恢复（冷启动）** | 播放：`Player.restoreLastPlaybackIfNeeded()`（`Player.swift:942`，root `.onAppear` 调用 `ios_shellApp:142`）✓；睡眠定时：`restoreSleepTimerIfNeeded`（`Player.swift:2867`）✓；首页：`HomeSnapshot` 首帧吃快照（`HomeSections.swift:169-175`）✓ | **已有/半成品** | 已有部分保持；补「列表位置 + 筛选态」= 上行 `ViewStateStore`。恢复预算：`onAppear` 后 **100ms 内**完成 Player 恢复（当前同步，实测 << 1ms）；首页快照 ≤ 256 KB 解码，实测 < 8ms，无需异步 |
| **焦点管理** | 全仓只有 2 处 `@FocusState`：`BrowseView:65`（搜索，两次重试 `:327` 120ms / `:329` +230ms）、`PlayerView:2475`（数字输入，`:2498` 失焦即 commit） | **半成品** | 保留 120/230ms 双段重试；补：`onChange(of: searchModeActive)` 只在 true 时聚焦一次（现在两段都可能抢焦点）；键盘下滑（`scrollDismissesKeyboard(.interactively)` `BrowseView:149`）时同步 `searchFocused = false`，避免"键盘收了但焦点还在" |
| **任务恢复延迟** | 回前台：`onReturnToForeground`（pendingAutoResume 续播 + `prefetchUpcoming(4)`）；播放页 FLIP 兜底 250ms（`PlayerView:287-292`）；专辑滚动一帧（`AlbumView:984`） | **半成品** | 定预算并写进注释：回前台→出声 **≤ 400ms**（session 激活 ≤120ms + `queue.play()` 同步 + 首帧 ≤200ms）；冷启动骨架→真内容 **≤ 600ms**（`DSCrossfade.skeleton` 已 0.42s）；超过即打 `CrashLog` \
| **焦点陷阱** | 全用系统 `.sheet`/`.fullScreenCover`（系统自带 trap）；双 sheet 手递：`PlayerView:233 onDismiss` + `pendingToolAction`（`:605` 注释） | **已有** | 不改。唯一缺口：底栏中心 60% 热区（`BottomDock:606`）与外层 `onTapGesture{openPlayer}`（`:613`）叠加，且整块 `.accessibilityElement(children: .combine)`（`:615`）→ 读屏下「播放/暂停」不可达。做法：给中心热区单独 `.accessibilityElement()` + `.accessibilityAction(named: "播放/暂停")` |
| **焦点归还** | sheet 关闭后不恢复任何焦点；数字输入靠系统 resign 触发 commit（`PlayerView:2498`） | **半成品** | `.sheet(onDismiss:)` 里 `DispatchQueue.main.asyncAfter(.now() + 0.28)`（= 系统 sheet 收起 0.35s 的 80%）恢复 `@FocusState`；**仅在打开 sheet 前该焦点为 true 时**恢复（先存 `wasFocused`），否则会把用户从别处抢回来 |
| **漫游索引** | **无**（`sectionIndex/indexBar/alphabet` 全仓 0 命中） | **缺失** | 右侧 **24pt** 宽索引条，`DragGesture(minimumDistance: 0)`（必须 Drag 才能漫游），每 **44pt** 一个槽位，`idx = clamp(Int(y/44), 0, n-1)`；命中即 `proxy.scrollTo(sectionId, anchor: .top)` 且 **不加动画**（拖动中排队动画必卡）；同 section 重复命中直接 return（`lastSectionId` 比对）；松手显示 56pt 圆形字母浮标，停留 **0.6s** 后 0.15s（`DS.Motion.reduced`）淡出 |
| **返回栈位置还原**（补位） | push/pop 保留（NavigationStack 原生）；但 `BrowseView:157-166` 的 `.id()` 在换源/换词/换排序时重建滚动视图 = 有意回顶 | **已有（push/pop）/ 缺失（跨 tab、冷启动）** | push/pop 不动；跨 tab 用 `ViewStateStore`（见「状态持久化」）；**保留**排序重建回顶（需求 4），但把"筛选"排除在 id 外（上一轮已做，`BrowseView:161-166`） |

---

## 三个重点问题的直接回答

### 1. 从专辑页返回列表，能回到原来的位置吗？

**能——但那是系统白送的，不是我们做的。**

- 列表用 `NavigationLink` push 到 `AlbumView`（`BrowseView:1064` / `HomeView` / `ShelfView` 同构），push 后列表实例仍在栈里，UIKit 保留 `contentOffset` → pop 回来原位；
- 一旦列表的 `.id()` 变化（换源 / 换关键词 / 切排序，`BrowseView:157-166`），实例被销毁 → **回顶**（切排序回顶是需求 4，故意的）；
- **冷启动 / 杀进程后**：无任何 offset 记录（`@SceneStorage` 0 命中）→ **丢失**；
- AlbumView 内部：`ScrollViewReader` 只服务「切排序 / 跳页 / 定位上次播放」，且 `scrollTarget` 用一次就置 nil（`:994`），注释写明「否则切 Tab/返回时 List.onAppear 会再次把用户拽回这一行」——这条纪律是对的。

### 2. 冷启动能不能回到上次的 tab / 列表位置 / 播放？

| 项 | 结果 | 依据 |
|---|---|---|
| **播放** | ✅ 能 | `Player.restoreLastPlaybackIfNeeded`（`Player.swift:942`）+ root `.onAppear`（`ios_shellApp:142`）；恢复成 `.paused` 且带进度比例 |
| **tab** | ❌ 故意不能 | `ios_shellApp:66-68`「不持久化：每次冷启动都从首页开始（用户反馈『一进来停在分类页』）」 |
| **列表位置** | ❌ 不能 | 无 offset 记录；`@SceneStorage` 全仓 0 命中 |
| **筛选/排序** | ❌ 不能 | `CategoryModel` 的 `filterSort/facetPicks` 无落盘 |
| 首页内容 | ✅ 快照 | `HomeSnapshot`（≤256 KB，14 天过期）+ 后台刷新 |

### 3. 播放页两个 sheet 连续打开，焦点会不会乱？

**不会丢 presentation，但不会归还焦点。**

- 已有：`toolsSheet` 与 `activeSheet` **挂在不同层级**（`PlayerView:233` 与 `:294`），且"点入口 → 挂起 `pendingToolAction` → 关面板 → `onDismiss` 执行"的串行化（`:233-240`），三种关闭方式（点入口 / 下滑拖走 / 系统关）都有覆盖 —— 这是本项目做得最扎实的一处焦点/呈现管理；
- 缺：两个 sheet 都关掉后，**没有人恢复 `@FocusState`**（数字输入框只是靠系统 resign 触发 commit，`PlayerView:2498`）；如果以后在面板里加输入框，会出现"关掉面板后键盘不再出现"；
- 补法：见总表「焦点归还」（0.28s 延迟 + `wasFocused` 前置判断）。

---

## 附：与 dinggao.design 风格的差距（本类相关）

用户提到的 motion-gravity-lensing / fluid-toggle 那一类是"形变即状态"；本类里能对上的只有一个：**漫游索引的拖动手感**（连续、无跳变）。其余 8 条是"不出错"型体验，不属于视觉借鉴范围 —— 别为了风格给它们加动画（会变成"滚动时每帧都在动"的廉价感）。
