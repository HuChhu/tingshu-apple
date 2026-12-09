# UI 无障碍（VoiceOver）审计

审计日：2026-12-09 · 仓库：`/root/workspace/tingshu-apple` · 范围：`ios/ios-shell` 下全部 `.swift`（扫描时 71 个，并行开发中现为 80 个；新增文件按同一口径复核过）

方法：脚本化扫描（花括号配平解析 Button/label 块、链式修饰符、frame 数值、ProgressView/Slider、选中态三元表达式）+ 逐处人工读码确认。
基线：全仓已有 100 处 `accessibility*` 修饰符，**不是从零开始**；本报告只列仍然缺的。

结论：**没有「整屏不可读」级别的缺陷**，问题集中在三类——装饰图没隐藏、自绘控件的状态语义、少数小热区。下面每条都带 `文件:行号`。

---

## 1. 可点区域 < 44pt

扫描口径：交互块（`Button` / `onTapGesture`）内 `.frame(width:height:)` 双向 < 44，且未包 `DS.hitTarget`。

| # | 位置 | 当前尺寸 | 影响 | 建议 |
|---|---|---|---|---|
| 1 | `Views/ShelfView.swift:581` | 22×22（清除搜索历史的 `xmark`） | 手指要精准点到 22pt，误触上一条历史 | 保持视觉 22pt，把热区撑到 44：`.frame(width: DS.hitTarget, height: DS.hitTarget).contentShape(Rectangle())`（这段是 HStack 内布局，**未改**，仅记录） |
| 2 | `Views/BrowseView.swift:330` | 32×32（搜索框「清空」`xmark.circle.fill`） | 同上，且它在搜索态下是高频操作 | 外层已 `.contentShape(Rectangle())`；建议 `.frame(width: DS.hitTarget, height: DS.hitTarget)`（会把搜索框行高抬到 44，**影响布局，未改**） |

已达标、无需处理的对照项（避免误报）：
- `Views/MiniPlayerBar.swift:98/124/142/160`：图标 34/40/28pt，但外层均 `.frame(width: Layout.hitTarget, height: Layout.hitTarget)` + `contentShape` → 实际热区 44。
- `Views/AlbumView.swift:490`：「第 N 集评论」气泡 44×44。
- `Views/PlayerView.swift:2107`：倍速/音量加减键 44×44。
- `Views/PlayerView.swift:386`：播放主键 34pt 图标在 76pt 容器内。

---

## 2. 只有图标、没有 label 的按钮

扫描口径：`Button { } label: { Image(systemName:) }`，块内与链式修饰符都没有 `Text`/`Label`/`accessibilityLabel`。
**整套 71 个文件里只剩 2 处**（其余 73 处图标按钮都已有中文 label）：

| # | 位置 | 当前 | 建议 label |
|---|---|---|---|
| 1 | `Views/AlbumView.swift:253` | 收藏心形 `heart` / `heart.fill`（工具栏） | `收藏` / `取消收藏`，并补 `accessibilityValue(favorited ? "已收藏" : "未收藏")` |
| 2 | `Views/MineView.swift:490` | 日志页右上 `ellipsis.circle`（Menu 的 label） | `更多操作` |

附带一处**装饰图被当内容朗读**：
- `Views/CoverImage.swift:33`（`KFImage` 本体）：13 个调用点全靠它，VoiceOver 现在每张卡都会多读一句「图像」。建议在 CoverImage 内部统一 `.accessibilityHidden(true)`，标题/作者由卡片自己的 `Text` 承担。
- 空态/错误态图标：`Views/AlbumReviewsView.swift:201`（`text.bubble`）、`Views/TrackCommentsPanel.swift:103`（`text.bubble`）——旁边已有文字说明，图标应 `accessibilityHidden(true)`（已补）。
- 反例（**不是缺陷**）：`Views/HqBooksView.swift:98` 的错误态走的是共享组件 `SurfaceEmptyState`（`Views/SettingsView.swift:326`），内部用 `Label(title, systemImage:)`——图标和文字本来就是一个语义元素，不需要再隐藏。

---

## 3. 语义错误（选中态 / 进度值）

### 3.1 选中态只靠颜色

| # | 位置 | 现状 | 建议 |
|---|---|---|---|
| 1 | `Views/ShelfView.swift:222` `sourceChip` | `selected ? Theme.accent : ...` 改前景+描边+底色，**无 trait、无计数 label** | 补 `.accessibilityAddTraits(selected ? .isSelected : [])` 与 `.accessibilityLabel("\(title)，\(count) 本")` |
| 2 | `Views/AlbumView.swift:682` `orderChip` | label 里已有「（当前）」，但没有 `.isSelected` | 补 trait；VoiceOver 才能用「已选中」筛选 |
| 3 | `Views/PlayQueueSheet.swift:297` 队列行 | `isCurrent` 只做高亮块 + `disabled` | 补 `.accessibilityAddTraits(isCurrent ? .isSelected : [])`（label 已有「正在播放」） |
| 4 | `Views/AlbumReviewsView.swift:321` 星级 | 5 颗星靠 `filled` 变色 | 报告项：建议整体 `.accessibilityElement(children: .ignore)` + `accessibilityLabel("评分 \(score) 分")`（该行另有数字文本，风险中，未改） |

已达标对照：`BottomDock:477`、`BrowseView:587/629/756/810/823`、`PlayerView:1106/1213/1556`、`RankListView:193`、`AnchorProfilePage:342`、`RecommendPrefsView:151` 都已有 `.isSelected`。

### 3.2 自绘进度条没有 accessibilityValue

| # | 位置 | 现状 | 建议 |
|---|---|---|---|
| 1 | `Views/AlbumReviewsView.swift:122` `starBar` | GeometryReader + Capsule 自绘比例条，右侧只有 `Text("%.1f%%")`，整个组合没有语义 | `.accessibilityElement(children: .ignore)` + `.accessibilityLabel(label)` + `.accessibilityValue("\(Int(percent))%")` |
| 2 | `Views/HomeView.swift:233` `ProgressView(value: p.fraction)` | 系统控件自带值，但下方还有一行「已听 x%」，读屏会读两遍 | 报告项：给 ProgressView 加 `.accessibilityHidden(true)`，让「已听 x%」这行文本承担语义（改法简单但会动现有朗读内容，**未改**） |

已达标对照：`PlayerView:312` 播放进度 Slider 有 `accessibilityValue`；音量点阵 `PlayerView:2089` 已 `accessibilityHidden(true)` 且加减键各自有 label。

---

## 4. 动态字体（固定高度装文字）

| # | 位置 | 现状 | 风险 |
|---|---|---|---|
| 1 | `Views/MiniPlayerBar.swift:159` `.frame(height: Self.barHeight)`（60） | 条内标题/副标题两行文字 | 大字号（AX1+）两行标题会被裁；文件内**没有** `dynamicTypeSize` 限制。建议加 `.dynamicTypeSize(...DynamicTypeSize.accessibility1)` 或让高度随字号放开（布局改动，**未改**） |
| 2 | `Views/HomeSections.swift:658` `.frame(maxWidth: .infinity, minHeight: 34)` | 书名两行 | 用的是 `minHeight` 不是 `height`，大字号会自己撑高，**不是缺陷** |
| 3 | `Views/PlayerView.swift:660` `.frame(height: 24)`（工具抽屉图标） | 图标不是文字 | 无风险 |

已达标对照：`BottomDock:473` 用 `dynamicTypeSize.isAccessibilitySize ? nil : Layout.dockHeight` 主动放开；`PlayQueueSheet:144`、`PlayerView` 的 Sheet 容器都加了 `.dynamicTypeSize(...accessibility5)` 上限。

---

## 5. 朗读顺序（卡片是否该 combine）

现状：只有 6 个文件用了 `accessibilityElement(children:)`（`BottomDock` / `BrowseView` / `CategoryTiles` / `HomeView` / `MiniPlayerBar` / `PlayQueueSheet`）。

| 视图 | 位置 | 判定 |
|---|---|---|
| `SectionPosterCard` | `Views/HomeSections.swift:644` | 卡片本体只有 封面/书名/作者/播放量，**外层是 Button/NavigationLink**，SwiftUI 会把 label 合并成一个元素 → **不需要**再 combine，但封面要 `accessibilityHidden`（见 §2） |
| `PosterCard` | `Views/DiscoverFeed.swift:711` | 同上 |
| `GridPosterCard` | `Views/CategoryTiles.swift:278` | 该文件已有 combine，达标 |
| `BookRow` | `Views/BrowseView.swift:1054` | 行本身是整块可点，已有 combine，达标 |
| `BookDownloadCard` | `Views/DownloadView.swift:853` | 含进度 + 多个按钮，**不该** combine（合并后按钮点不到） |

结论：卡片层**不需要**大面积补 `combine`；真正缺的是「装饰封面被当内容朗读」，已在 CoverImage 一处统一修掉。

---

## 本次实际补丁（只加 accessibility*，零视觉/布局/逻辑改动）

| # | 文件:行 | 改动 | 类型 |
|---|---|---|---|
| 1 | `Views/CoverImage.swift:55` | 封面统一 `.accessibilityHidden(true)`（一处改，13 个调用点受益） | hidden ×1 |
| 2 | `Views/AlbumView.swift:262` | 收藏心形：label（收藏/取消收藏）+ value（已收藏/未收藏）+ `isSelected` | label+value+trait |
| 3 | `Views/AlbumView.swift:707` | 排序 chip 补 `isSelected` | trait |
| 4 | `Views/MineView.swift:491` | 日志页「更多」Menu 补 label「更多操作」 | label |
| 5 | `Views/ShelfView.swift:251` | 源筛选 chip：label「标题，N 本」+ `isSelected` | label+trait |
| 6 | `Views/PlayQueueSheet.swift:427` | 当前播放行补 `isSelected` | trait |
| 7 | `Views/AlbumReviewsView.swift:145` | `starBar`：`accessibilityElement(children:.ignore)` + label + value | element+label+value |
| 8 | `Views/AlbumReviewsView.swift:209` | 空态图标 `accessibilityHidden` | hidden |
| 9 | `Views/TrackCommentsPanel.swift:106` | 空态图标 `accessibilityHidden` | hidden |

**合计 13 处修饰符 / 7 个文件**：label 4、value 2、trait 4、hidden 3、`element(children:)` 1。全部只加 `accessibility*`，没有动任何视觉、布局、状态与业务逻辑。

未改（只报告，因为会动布局/视觉）：§1 的 2 个小热区（ShelfView 22pt / BrowseView 32pt）、§4 的 MiniPlayerBar 固定高度、§3.2 第 2 条（HomeView 双重朗读）。

验证：`bash ios/precheck-swift.sh` / `bash ios/check-whitelist.sh` / `python3 tools/check-token-drift.py` 三绿（见交付说明）。

---

## 发版前复查（2026-12-09 · MiniPlayerBar / MiniBarSpacer + 全局 a11y 复核）

### 迷你条高度链路（明确回答）

| 项 | 结论 |
|---|---|
| 常规字号（xSmall…xLarge，含默认 .large）`effectiveHeight` 是否恒等于 60 / 48 | **是**。`BottomDock.scale(for:)` 在这几档全是 1.0，60×1.0=60；收起分支现在直接返回 48 |
| 收起态要不要乘字号倍数 | **不要，已修**（`MiniPlayerBar.swift:60-67`）。collapsedPill 是写死的 `.frame(height: 48)`，里面只有封面和图标、没有文字，字号再大也不长；乘倍数只会凭空加留白（AX5：48×2.6=125 vs 实际 48 = **77pt 空白**） |
| dockRaise(10) / miniBarGap(6) 是否重复计 | **没有**。常规字号实测：实际占用 = dockRaise 10 + dock 56 + gap 6 + 条 60 = **132**；预留 = (60+6+8) + 56 + 10 = **140** → 余量 8pt。dockRaise 只在最外层出现一次（`BottomDock.swift:147`），条自身 offset 不含它 |
| 大字号 | dock 与条共用同一套 scale；但**条的实际高度是内容驱动**（两行文本），不是 scale 驱动 → AX5 预留 156 vs 实际约 81，多出 ~75pt 空白（安全侧：不裁、不盖）。根治要改成「量实际条高回写给 Spacer」 |
| 收起/展开切换会不会闪 | 两侧同触发点 + 同曲线（`DS.Motion.smooth`，都经 `DS.Motion.adaptive`）；条侧在 `withAnimation` 事务里，留白侧在 `.animation(value:)` 修饰符里。机制不同、曲线同源，代码层面不存在两套节奏。**无模拟器，实机未验** |
| 潜在漂移点 | `BottomDock.gapBetweenMiniBarAndDock = 6` 与 `Layout.miniBarGap = DS.Space.gapBar = 6` 是两处独立定义，改一个必须改另一个 |

### 搜索框清空按钮（32→44 热区）的前置条件

- 全文件 **0 处** `.clipped()` / `.clipShape()`；searchBar 挂在 `VStack` 里、在 `ScrollView` 之外（`BrowseView.swift:104`），不会被滚动容器裁剪。
- 行容器是 `.frame(height: DS.Glass.Row.md = 40)`，`.frame` 不裁剪 → 44 热区上下各溢出 2pt，落在 VStack 的 `.padding(.vertical)` 里。
- 负 padding 抢触摸：原写法左右对称 +6，向左压了 TextField 右缘 6pt。**已改为左 2 / 右 10**（仍是 44×44），只抢 2pt。

### 全局 a11y 复核结果（只报告，未改别人文件）

| 项 | 结果 |
|---|---|
| 热区 < 44×44 | 机器扫出 4 处，人工核对后**真问题只剩 1 处**：`Views/ShelfView.swift:616` 删除搜索历史 22×22（其余 3 处误报：BrowseView 已改 44；MineView:552 是行内色块、整行才是热区；MiniPlayerBar:134 图标 40 但外层已 44） |
| Image-only 按钮缺 label | 机器扫出 3 处（`PlayerView.swift:550/2139/2551`），人工核对**全是带 label 参数的辅助函数**（`.accessibilityLabel(label)` 挂在 Button 链上）→ 实际 0 处 |
| 重复朗读 | **1 处真问题**：`Views/HomeView.swift:273-277` —— `ProgressView(value:)` 自带百分比读数，相邻的「已听 x%」再读一遍。修法：给那行 Text 加 `.accessibilityHidden(true)` |
| 计算属性返回自己（本轮事故类型） | 全仓 76 文件机器扫 **0 处**；`heroSecondary` 现在 = `heroIsDark ? DS.Palette.onHeroSoft : Self.heroInkSoft`，正常 |
| try! / as! | 全仓 1 处：`Storage/EmojiMap.swift:147` `try! NSRegularExpression`（常量正则，模式已核有效）→ 低危 |
| 顶层类型名重复 | 0 处 |
