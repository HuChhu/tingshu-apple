# 播放器章节面板复核（build 195）

> 任务：task-87（build195 复核播放器章节面板）
> 对照：task-84 报告 docs/optimization/player-chapters-build194.md
> 目标：iOS 1.5.43 / CURRENT_PROJECT_VERSION=195（工作区未提交）
> 范围：Player.reloadEpisodesForCurrentBook、PlayerView.ChapterSheet、loadEpisodesIfNeeded
> 性质：静态复核 + ios/precheck-swift.sh + git diff --check；未改代码

## 0. 结论

build195 针对 task-84 的 P1-1/P1-2 做了实质修复，空态和失败提示也补上了；当前可评为“主要问题已修，仍有一个 P1 残留和一个 P2 部分残留”。

| task-84 项 | build195 状态 | 说明 |
|---|---|---|
| P1-1 ChapterSheet 只传快照，不观察 Player | 已修 | ChapterSheet 改为 @ObservedObject var player，内部读 player.chapterSnapshots |
| P1-2 reload 只校验 bookUrl | 已修（reload 路径） | 捕获 wantBookUrl + wantSourceId，完成后双条件核对 |
| P2-1 空态不能下拉 | 已修 | 空态改为 List + .refreshable + 加载按钮 |
| P2-2 刷新失败无提示 | 已修 | 新增 refreshMessage；成功显示“已更新/已是最新”，失败显示原因 |
| P2-3 关闭面板不取消请求 | 部分修复 | 新一轮刷新会 cancel 上一轮，但关闭面板/切书/切源没有显式 cancel |
| P3 800 集上限 | 未变 | 仍注释为最多 800 集，未提示截断 |
| 新的 P1 | 存在 | loadEpisodesIfNeeded 仍只校验 bookUrl，换源时初始加载仍可能串源 |

## 1. build195 实际改动

### 1.1 Player.swift

reloadEpisodesForCurrentBook（约 938-968 行）变化：

- 捕获 wantBookUrl = book.bookUrl；wantSourceId = currentSourceId；
- loadingEpisodesFor 记录 wantBookUrl；
- 新请求前执行 episodesCancel?.cancel()；
- bookDetail 使用 wantSourceId + wantBookUrl；
- 完成后 guard：rows 非空、currentBook.bookUrl == wantBookUrl、currentSourceId == wantSourceId；
- stale 时写 CrashLog “chapter refresh stale (switched book/source)”并返回 false。

### 1.2 PlayerView.swift

ChapterSheet（约 921-1040 行）变化：

- 由传 chapters/currentTrackId/isReverse/onReverse/onRefresh 改为 @ObservedObject var player: Player + onSelect；
- chapters/currentTrackId/ordered 改为从 player 实时计算；
- 排序按钮直接调用 player.setReverseOrder；
- 空态改为 List + Section + 加载全部章节按钮 + .refreshable；
- 非空 List 也保留 .refreshable；
- 新增 refreshMessage；refresh() 统一处理 refreshing、before/after 数量、成功/失败文案。

## 2. task-84 问题逐项复核

### 2.1 P1-1 已修

ChapterSheet 现在直接持有 @ObservedObject Player，刷新完成 objectWillChange 会驱动它重建；chapters 不再是打开面板时冻结的数组。这个修复方向正确，解决了“刷新转完但目录还是 20 章”的主要风险。

### 2.2 P1-2 reload 路径已修，但 loadEpisodesIfNeeded 仍残留

reloadEpisodesForCurrentBook 的 wantSourceId 双条件核对是正确的：

    guard self.currentBook?.bookUrl == wantBookUrl,
          self.currentSourceId == wantSourceId else { ... }

但 loadEpisodesIfNeeded（约 895-933 行）仍是旧模式：

    guard self.currentBook?.bookUrl == book.bookUrl else { return }

它没有比较 sourceId。若用户在“从最近/首页进入播放页”触发的初始章节补拉期间换源，旧源 rows 仍可能写进 currentEpisodes，造成串源。task-84 报告已点名“loadEpisodesIfNeeded 同样应加 sourceId”；build195 没有修，属于 P1 残留。

建议：把 loadEpisodesIfNeeded 参数中的 sourceId 也捕获为 wantSourceId，写入前同时比较 currentSourceId；或者在 playEpisode/切源时先 cancel episodesCancel 并清空 currentEpisodes。

### 2.3 P2-1 已修

空态已经不是纯 VStack，而是 List + Section + .refreshable；按钮和下拉都可触发 refresh()。文案“这个来源还没返回章节目录”与操作一致。

### 2.4 P2-2 已修

refresh() 现在会显示：
- 成功且数量增加：“已更新：before → after 章”；
- 成功但未增加：“已是最新（N 章）”；
- 失败：“刷新失败：换网络重试，或从专辑页进入”。

这是可见的改善。唯一小问题是 reload 因 loadingEpisodesFor != nil 返回 false 时也会显示“刷新失败”，实际可能只是后台正在自动加载；可细分为“正在加载，请稍候”。

### 2.5 P2-3 部分修复

reload 开始时会 episodesCancel?.cancel()，可以取消上一轮章节刷新；但：
- ChapterSheet 关闭时没有 onDisappear -> cancel；
- 用户切书/切源时没有显式 cancel（只在下一轮 reload 开始才取消）；
- loadEpisodesIfNeeded 启动的 flag 仍可能与 reload 的 flag 互相覆盖。

建议增加 Player.cancelEpisodeReload()，在 ChapterSheet.onDisappear、PlayerView.sheet(onDismiss)、playEpisode 切书/切源时调用；并在 reload 的 defer 中把 episodesCancel 清空（前提是仍是本轮 flag）。

### 2.6 P3 未变

reload 注释仍写“最多 800 集”。Unchanged from build194；UI 没有“已加载前 800 集”提示。对超长专辑仍不完整。

## 3. 新发现的问题

1. loadEpisodesIfNeeded 的 sourceId 竞态（P1，上面 2.2）。
2. refresh() 把“后台自动加载中”误报为“刷新失败”（P2 体验）。
3. 关闭章节面板没有取消请求（P2，同上）。
4. episodesCancel 在成功/失败后没有清空；下一次 reload 会 cancel 旧 flag（无害），但状态不干净。
5. build195 当前是未提交工作区：CURRENT_PROJECT_VERSION=195，但 git show HEAD 仍为 e3ad3f3/build194；没有 commit、没有 CI run、没有 IPA。复核只能算本地静态复核。
6. 本机无 Xcode/macOS，无法执行 xcodebuild/模拟器；ios/precheck-swift.sh 只能证明静态预检全绿（本机结果 PASS，WebViewSniffer 的括号 WARN 与本改动无关），不能证明 SwiftUI 运行行为。

## 4. 验证记录

- ios/precheck-swift.sh：PASS；仅 WARN WebViewSniffer.swift parens 179/186（可能是字符串内容）。
- git diff --check：无空白错误。
- 版本：ios/Tingshu.xcodeproj/project.pbxproj 的 CURRENT_PROJECT_VERSION=195；MARKETING_VERSION=1.5.43。
- 工作区：Player.swift/PlayerView.swift 等为未提交修改；没有 build195 的 commit、CI 或 IPA。
- 未执行 Xcode archive（Linux 无 macOS/Xcode）。

## 5. 建议结论

build195 相比 build194 是正确方向，P1-1/P1-2（reload 路径）、P2-1/P2-2 已落地。合并前建议再做三件事：

1. 修 loadEpisodesIfNeeded 的 sourceId 比较（P1 残留）；
2. 增加关闭面板/切书/切源的 cancelEpisodeReload（P2-3 完整化）；
3. 把“最多 800 集”在 UI 明确为截断提示，或将刷新改成分页加载（P3）。

验收至少覆盖：最近播放 20 集→章节面板刷新到全量；刷新中换源/换书不串；关闭面板不再占用限速队列；失败提示可见；800+ 集提示准确。

---
*只读复核；未修改 Player.swift/PlayerView.swift；未运行 Xcode。*
