# 播放器章节刷新复核（build 194）

> 任务：task-84（复核播放器章节刷新）
> 目标：iOS 1.5.43 / CURRENT_PROJECT_VERSION=194，commit e3ad3f3（fix: 1.5.43 海报/分类/刷新/目录/重复入口修复）
> 范围：Player.reloadEpisodesForCurrentBook、PlayerView.ChapterSheet、loadEpisodesIfNeeded 的刷新联动
> 性质：静态代码复核 + ios/precheck-swift.sh；未改代码

## 0. 结论

build 194 的章节刷新有入口、有请求、有日志，但存在 1 个 P1 状态传播风险 + 1 个 P1 并发竞态 + 若干 P2 UX 缺口。建议先修 P1 再宣布完成。

| 级别 | 问题 | 影响 |
|---|---|---|
| P1 | ChapterSheet 只接收 chapters 快照，不观察 Player；刷新完成后面板很可能仍显示旧的 20 章 | 用户看到刷新完成但目录不变 |
| P1 | reloadEpisodesForCurrentBook 只校验 bookUrl，不校验 sourceId；请求期间换源会把旧源章节写进新源 | 章节列表串源/播放错集 |
| P2 | 空目录分支没有 refreshable，但文案写“下拉刷新” | 空态无法下拉，只能点按钮 |
| P2 | onRefresh 失败时只停 spinner，无错误提示 | 用户不知道刷新失败 |
| P2 | 刷新请求没有在关闭面板/切书时取消，旧请求继续占用限速队列 | 后续取章节/播放地址可能排队 |
| P3 | 全量刷新最多 800 集，超出部分仍不可见 | 超长专辑仍不完整 |

## 1. build 194 实际改动

commit e3ad3f3 在 Player.swift / PlayerView.swift 增加：

- Player.loadEpisodesIfNeeded：在 currentEpisodes = rows 后补 objectWillChange.send()；原实现只改非 @Published 的 currentEpisodes，UI 不刷新。
- Player.reloadEpisodesForCurrentBook()：
  - 以 currentBook.bookUrl 为 key，loadFullPages=true 调 SharedBridge.bookDetail；
  - 用 SharedBridge.rows(from:) 替换 currentEpisodes；
  - 完成后 objectWillChange.send()，返回 Bool；
  - 有 loadingEpisodesFor 防重入。
- PlayerView 传入 onRefresh = { await player.reloadEpisodesForCurrentBook() }。
- ChapterSheet 新增 onRefresh: () async -> Bool、@State refreshing；空态增加“加载全部章节”按钮；非空 List 增加 .refreshable。

## 2. 重点问题

### P1-1：ChapterSheet 不观察 Player，刷新结果可能不重绘

现状：

- PlayerView 是 @ObservedObject player。
- 打开章节面板时 ChapterSheet(chapters: player.chapterSnapshots, ...) 传的是值类型数组快照。
- ChapterSheet 内部没有 @ObservedObject / @Binding，只有 local @State refreshing。
- Player.reloadEpisodesForCurrentBook 更新的是 Player.currentEpisodes（private var），再 objectWillChange.send()。
- .sheet(item:) 的 content 是 PlayerView 闭包；ChapterSheet 本身不依赖 Player，刷新完成后已呈现的 sheet 内容是否重新拿到新的 chapters 没有保证。

风险：用户下拉刷新，spinner 转完，但“目录 20章”和列表仍是旧的；CrashLog 显示 chapter refreshed n=300，UI 不变。

建议（二选一）：

1. ChapterSheet 改为接收 @ObservedObject var player: Player，内部直接读 player.chapterSnapshots；PlayerView 只传 player 和回调。
2. 或 ChapterSheet 增加 @Binding var chapters，或使用 .id(player.chapterSnapshots.count) 强制重建；不推荐仅依赖 objectWillChange。

验收：刷新前后章节数从 20 到 N，面板数字、列表、滚动位置都要立即更新；不能只看 CrashLog。

### P1-2：sourceId 竞态

reloadEpisodesForCurrentBook 当前的 guard：

    guard let book = currentBook, !book.bookUrl.isEmpty else { return false }
    ...
    guard let d = await SharedBridge.bookDetail(sourceId: currentSourceId, ...)
    ...
    guard !rows.isEmpty, self.currentBook?.bookUrl == book.bookUrl else { return false }
    currentEpisodes = rows

它只比较 bookUrl。若同一本书在请求期间通过播放器换源（sourceSwitcher）切换了 currentSourceId，而 bookUrl 不变，旧源的响应会通过 guard，覆盖新源的 currentEpisodes，导致章节/播放地址串源。

建议：

    let sourceId = currentSourceId
    ...
    guard let d = await SharedBridge.bookDetail(sourceId: sourceId, ...)
    ...
    guard self.currentBook?.bookUrl == book.bookUrl,
          self.currentSourceId == sourceId else { return false }

同时 loadEpisodesIfNeeded 的 guard 也应加 sourceId 比较；这是相同模式的既有隐患，build 194 没有修。

### P2-1：空态没有下拉刷新

ChapterSheet 的空目录分支是 VStack + Spacer + Button，没有 List/ScrollView，因此没有 .refreshable；文案却写“下拉刷新或从专辑详情页进入”。实际只能点“加载全部章节”。

建议：把空态包进 ScrollView 并挂 .refreshable，或把文案改成“点下方按钮加载全部章节”。后者最省事且不误导。

### P2-2：刷新失败无 UI 反馈

onRefresh 返回 Bool，但两个调用点都忽略结果；失败只写 CrashLog。用户看到 spinner 消失，不知道是成功还是失败。

建议：ChapterSheet 增加 @State refreshError: String?；onRefresh 返回 false 时显示“章节刷新失败，请检查网络后重试”；成功时清空。若 SharedBridge.lastDetailError 有值，可直接展示。

### P2-3：请求没有在关闭面板/切书时取消

reloadEpisodesForCurrentBook 创建 SharedBridge.CancelFlag 并赋给 episodesCancel，但没有在 sheet dismiss、切书、切源时调用 flag.cancel()。若请求正在翻 40 页，用户关闭面板后它继续占用全局 1 秒/次限速队列；下一次播放取地址会排队。

建议：
- Player 增加 cancelEpisodeReload()：episodesCancel?.cancel(); episodesCancel = nil；
- ChapterSheet.onDisappear 或 PlayerView sheet dismiss 调用；
- reload 的 defer 里若 episodesCancel === flag 则置 nil（Swift 对象身份比较）。

### P3：800 集上限

reload 的注释写“最多 800 集”。如果某专辑超过 800 集，刷新后仍只有前 800 集；用户会以为“全量刷新”完成。建议在 UI 显示“已加载前 800 集”，或按需分页加载后续页。

## 3. 正面确认

- currentEpisodes 不是 @Published，build 194 在 loadEpisodesIfNeeded 和 reload 后调用 objectWillChange.send() 是必要修复；否则章节数不会变化。
- 以 bookUrl 为 key 的 guard 能挡住“切书后旧响应覆盖新书”的主路径；只差 sourceId。
- ChapterSheet 为空时提供“加载全部章节”按钮，非空提供 List.refreshable，交互入口齐全。
- 加载中 refreshing 有 spinner，按钮点击和下拉不会同时发起（loadingEpisodesFor 防重入）。
- ios/precheck-swift.sh 结果：PASS（仅 WebViewSniffer 括号计数 WARN，与本改动无关）。
- 本机无 Xcode/macOS，无法运行 xcodebuild/模拟器；上述结论是静态复核，P1-1 需要在真机/模拟器上做一次“刷新后立即看章节数”的验收。

## 4. 建议测试矩阵

1. 从“最近播放”进入播放页（currentEpisodes 只有 20 条）→ 打开章节 → 下拉刷新 → 观察“目录 20章”是否变为 N、列表是否新增。
2. 刷新进行中关闭章节面板 → 再打开 → 不应有旧请求覆盖；CrashLog 有 cancel。
3. 刷新进行中切换播放源（同 bookUrl 不同 sourceId）→ 旧源响应不得写入。
4. 刷新进行中切到另一本书 → 旧响应不得写入。
5. 断网/接口失败 → 面板显示失败提示，按钮可重试。
6. 空章节 → 按钮和文案一致；如果保留“下拉”文案，空态必须可下拉。
7. 800 集以上专辑 → 明确显示截断或支持继续加载。

## 5. 复核结论

build 194 的改动方向正确，解决了 currentEpisodes 非 @Published 导致 UI 不刷新的一半问题；但 ChapterSheet 仍是值快照，刷新结果很可能不显示，且 sourceId 竞态会污染章节列表。建议在 1.5.43 后续 build 中至少修 P1-1/P1-2，再补空态文案和失败提示。

---
*只读复核；未修改 Player.swift/PlayerView.swift，未运行 Xcode（Linux 无 macOS 工具链）。*
