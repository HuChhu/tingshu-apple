# 复查 D：播放器章节目录下拉刷新（build196）

> 任务：task-91（复查用户反馈「播放器目录加载不了，得退回详情页下滑才能刷新」是否在 build196 解决）。
> 审计基线：HEAD 43b19f8（chore: build196）；CURRENT_PROJECT_VERSION=196；MARKETING_VERSION=1.5.43。
> 构建产物：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/我的听书-unsigned-v1.5.43.ipa
> 产物校验：2,793,907 B；SHA-256 80b7e849d4d49e4a6b2449872804622afe691762bf17aa5b9fbd3dcb5f5c098d；Info.plist CFBundleVersion=196、CFBundleShortVersionString=1.5.43。
> 性质：只读静态复核 + precheck/whitelist；未修改 Player.swift、PlayerView.swift 或任何仓库代码。

## 0. 结论先行

**build196 主路径已明显修好，但未判定用户反馈完全解决。** 逐条结果：

| # | 复查项 | 结论 |
|---|---|---|
| D1 | reloadEpisodesForCurrentBook 当前书/源双校验 | PASS（代码层） |
| D2 | ChapterSheet 改 @ObservedObject 后是否重绘（章节数/列表/滚动） | PASS（章节数/列表代码层）；滚动位置 WARN；排序按钮另有一个 P2 |
| D3 | loadEpisodesIfNeeded 的 wantKey 与 reload key 口径 | FAIL（build196 HEAD）：两处 key 不一致；工作区有一份未提交的 wantKey 修复，但不在此 build196 IPA 内 |
| D4 | 关闭面板/切书时旧请求取消 | FAIL：只在下一轮请求开始时 cancel，关闭面板/切书/换源没有显式 cancel |
| D5 | 空态下拉、失败提示 | PARTIAL：空态下拉 PASS；失败提示存在，但“正在加载”会被误报为“刷新失败” |
| D6 | 从最近/首页续播进入时章节自动补全 | PASS（代码路径）：playEpisode 空列表会触发 loadEpisodesIfNeeded，成功后有 objectWillChange；失败无自动重试 |

总判定：**有条件通过 / 仍有 P1 残留**。对于“从详情页进入播放器、打开面板手动下拉”的主路径，build196 已具备可用链路；对于“从最近/首页进入、自动补章节与下拉刷新并发”的路径，D3 的 key 口径仍会造成误判或竞态。D4 还会让关闭面板后的请求继续占用源限速队列。

## 1. 审计基线

### 1.1 build196 来源与工作区

- HEAD：43b19f8 chore: build196（仅把 CURRENT_PROJECT_VERSION 从 195 改为 196）。
- 章节相关功能代码实际来自 build195 的 6a1b2b2/7c15567 提交：loadEpisodesIfNeeded 的 sourceId 校验、reload 的 wantSourceId 校验和 ChapterSheet @ObservedObject 都在其中。
- 审计时工作区另有未提交改动：ios/ios-shell/Engine/Actual/Player.swift、Storage/LocalStore.swift、Views/MineView.swift（听书统计/搜索历史相关工作）。其中 Player.swift 的 8 行未提交改动恰好是把 reload 的 loadingEpisodesFor 从 bookUrl 改成 bookUrl|sourceId；该改动时间晚于 IPA 生成时间，不属于 build196 IPA。
- build196 IPA 生成于 12:35；Player.swift 工作区改动时间为 13:04，因此不应拿工作区 diff 当作 build196 的已发布实现。

### 1.2 用户反馈对应代码

- Player.reloadEpisodesForCurrentBook：ios/ios-shell/Engine/Actual/Player.swift 第 945–982 行（HEAD）。
- Player.loadEpisodesIfNeeded：同文件第 898–940 行（HEAD）。
- Player.currentEpisodes / loadingEpisodesFor / episodesCancel：同文件第 995–999 行附近。
- ChapterSheet：ios/ios-shell/Views/PlayerView.swift 第 923–1040 行（HEAD）。
- PlayerView 打开 sheet：同文件第 120–127 行（.sheet(item:)）；第 458–467 行（ChapterSheet(player: player...)）。
- 从最近/首页进入：HomeView.swift 第 210–214 行；ShelfView.swift 第 488–492 行；Player.playEpisode 第 1220–1245 行附近。

## 2. 逐条验证

### D1. reloadEpisodesForCurrentBook 的当前书/源双校验：PASS

HEAD 代码：

    let wantBookUrl = book.bookUrl
    let wantSourceId = currentSourceId
    ...
    guard let d = await SharedBridge.bookDetail(sourceId: wantSourceId,
                                                 bookUrl: wantBookUrl,
                                                 loadFullPages: true,
                                                 cancel: flag) else { ... }
    let rows = SharedBridge.rows(from: d)
    guard !rows.isEmpty,
          self.currentBook?.bookUrl == wantBookUrl,
          self.currentSourceId == wantSourceId else {
        CrashLog.write("PLAY", "chapter refresh stale (switched book/source)")
        return false
    }
    currentEpisodes = rows
    objectWillChange.send()

结论：书和源都做了双校验；请求期间换书/换源时旧响应不会写入 currentEpisodes。这次 build195 的修复在 build196 中保留。PASS（代码静态）。

限制：静态代码未覆盖“currentBook 在 await 期间被清空/替换为非同一对象但 bookUrl 相同”的极端情况；当前 Player 只按 bookUrl 作为书身份，sourceId 已补上。若未来有多版同名同源不同 albumId，建议再加 albumId。

### D2. ChapterSheet 改成 @ObservedObject 后刷新是否重绘：PASS（章节数/列表），滚动 WARN，排序按钮 P2

HEAD 代码：

    private struct ChapterSheet: View {
        @ObservedObject var player: Player
        ...
        private var chapters: [Player.ChapterSnapshot] { player.chapterSnapshots }
        private var ordered: [Player.ChapterSnapshot] { ... chapters.sorted ... }

        Text("目录 \(chapters.count)章")

- ChapterSheet 现在直接观察 Player；chapters 是计算属性，不是打开面板时冻结的数组。
- reloadEpisodesForCurrentBook 成功后执行 currentEpisodes = rows 和 objectWillChange.send()；loadEpisodesIfNeeded 成功后也执行同样两行。
- 因此章节数文本与 List(ordered) 会随 Player 的 objectWillChange 重新计算；这是 build195 P1-1 的实质修复。
- 滚动位置：List 没有 ScrollViewReader、scrollPosition 或显式 id 锚点；刷新把 currentEpisodes 整体替换为全量时，SwiftUI 只按 trackId 做 diff，未保证用户当前滚动行完全不动。代码层能证明“列表会重绘”，未证明“滚动位置完全保持”，需要真机验证。
- 排序按钮：Button 调 player.setReverseOrder(!player.isReverseOrder)，但 setReverseOrder 只 persistPlayback，不 objectWillChange.send()；isReverseOrder 是 effectivePlayback 的计算属性，不是 @Published。切换正序/倒序后，按钮标题和列表顺序可能要等下一次 Player state 更新才重绘。这不是本次刷新主链路的 P1，但属于面板 P2 缺陷。

结论：章节数/列表重绘 PASS；滚动位置 WARN（未实现显式锚定）；排序按钮 P2。

### D3. loadEpisodesIfNeeded 的 wantKey 与 reload key 口径：FAIL（build196 HEAD）

HEAD 两处 key：

    // loadEpisodesIfNeeded, Player.swift:902
    let wantKey = book.bookUrl + "|" + sourceId
    guard loadingEpisodesFor != wantKey else { return true }
    loadingEpisodesFor = wantKey

    // reloadEpisodesForCurrentBook, Player.swift:952
    loadingEpisodesFor = wantBookUrl   // 只有 bookUrl，没有 sourceId！
    ...
    defer {
        if loadingEpisodesFor == wantBookUrl { loadingEpisodesFor = nil }
    }

后果：
1. 自动补章节启动时 loadingEpisodesFor = url|src；下拉刷新启动时检查 loadingEpisodesFor != nil 会直接返回 false 并让 ChapterSheet 显示“刷新失败”，实际只是自动加载在跑。
2. reload 先启动时 loadingEpisodesFor = url；随后从最近/首页触发的 loadEpisodesIfNeeded 看到 loadingEpisodesFor != url|src，会再起一个请求并 cancel 上一轮，两个请求争同一本书的 currentEpisodes。
3. 两处 defer 的 key 不同，可能出现旧请求清掉新请求的 loading 状态，或者新请求不被旧 defer 清理；状态不干净。

工作区现状：当前 working tree 的 Player.swift 已有一份未提交修复，把 reload 改成 wantKey = wantBookUrl + "|" + wantSourceId 并同步 defer；但这不在 HEAD 43b19f8/build196 IPA 内。因此对 build196 的结论是 FAIL；若工作区修复打包进 build197，再做一次真机复测才是 PASS。

建议（不修改代码，仅建议）：把 key 统一抽成 episodeKey(bookUrl, sourceId) 纯函数，load/reload 共用；reload 遇到在跑的同 key 请求应返回“正在进行”而非 false；不同 key 的旧请求先 cancel 再起。

### D4. 关闭面板/切书/换源时旧请求取消：FAIL

现状：
- Player 只有 episodesCancel 私有变量（Player.swift:998 附近）。
- loadEpisodesIfNeeded 和 reloadEpisodesForCurrentBook 都会在新请求开始时 episodesCancel?.cancel()，但没有在以下时机取消：
  - ChapterSheet 关闭 / PlayerView .sheet onDismiss；
  - playEpisode 切到另一本书；
  - switchToSource 换源后 playEpisode；
  - 用户从最近/首页进入新书时旧请求仍在跑。
- reload 成功后 defer 只清 loadingEpisodesFor，没有把 episodesCancel 置 nil；旧 flag 会一直保留到下一次请求。
- loadEpisodesIfNeeded 的 sourceId/currentBook 双 guard 能防止旧响应覆盖新数据（数据安全 PASS），但旧请求会继续翻页、占全局 1 秒/次限速队列，导致新书章节/音频地址排队，用户感知为“切换后还是慢”。

结论：数据串源风险已被 D1/当前 source guard 降低，但“关闭面板/切书取消”未实现，FAIL（P2，资源与体验问题，不是数据污染）。

建议：新增 cancelEpisodeReload()（cancel + nil），在 ChapterSheet.onDisappear、PlayerView sheet dismiss、playEpisode 切书/换源前调用；defer 中以对象身份判断后清空 episodesCancel。


### D5. 空态下拉、失败提示：PARTIAL

空态：
- ChapterSheet chapters.isEmpty 分支是 List { Section { ... } }，并挂了 .refreshable { await refresh() }；同时有“加载全部章节”按钮。空态可下拉，PASS。
- 非空 List 也挂了 refreshable，PASS。

失败提示：
- refresh() 失败统一显示“刷新失败：换网络重试，或从专辑页进入”；用户能看到失败，不再是只转圈，PASS（基础）。
- 但 reloadEpisodesForCurrentBook 返回 false 的原因至少有三种：
  1. loadingEpisodesFor != nil（自动加载/另一刷新在跑）——实际是“正在加载”，却显示“刷新失败”；
  2. currentBook 为空/无 bookUrl——显示“刷新失败”；
  3. currentEpisodes 为空或 bookDetail 失败——失败提示合理。
- 没有“正在加载，请稍候”的分支，也没有 SharedBridge.lastDetailError 细节；D5 只能算 PARTIAL。

### D6. 从最近/首页续播进入时章节自动补全：PASS（代码路径），失败无自动重试

- HomeView.playRecent（HomeView.swift:210–214）和 ShelfView.playRecent（ShelfView.swift:488–492）调用 Player.shared.playEpisode(... book: ..., sourceId: ...)，不传 episodes。
- playEpisode（Player.swift:1220–1245）执行 currentEpisodes = episodes ?? []，随后 currentEpisodes.isEmpty 且 book 非空时调用 loadEpisodesIfNeeded。
- loadEpisodesIfNeeded 使用 sourceId 双 guard，成功写 currentEpisodes + objectWillChange；ChapterSheet 是 @ObservedObject，因此面板打开后会从 0 章更新到全量。
- 失败：loadEpisodesIfNeeded 只在有 awaitingAdvanceAfterLoad 时调用 episodesLoadGaveUp 报“章节列表没拉到…点重试或从专辑页进入”；普通打开章节面板没有错误提示，只能手动下拉重试。D6 主路径 PASS，异常路径 WARN。
- aroundTrackId 参数目前未使用（loadEpisodesIfNeeded 接收但未参与请求/选中）；不影响全量加载，但说明“围绕当前集加载”仍是 TODO。

## 3. 关键代码与行号索引

| 文件 | 行 | 内容 |
|---|---:|---|
| ios/ios-shell/Engine/Actual/Player.swift | 898–940 | loadEpisodesIfNeeded；wantKey=bookUrl+sourceId；成功 currentEpisodes=rows + objectWillChange |
| ios/ios-shell/Engine/Actual/Player.swift | 945–982 | reloadEpisodesForCurrentBook；wantBookUrl/wantSourceId 双校验；HEAD 的 loadingEpisodesFor 只用 wantBookUrl（D3） |
| ios/ios-shell/Engine/Actual/Player.swift | 995–999 | loadingEpisodesFor / episodesCancel 声明 |
| ios/ios-shell/Engine/Actual/Player.swift | 1220–1245 | playEpisode 清空/补章节入口 |
| ios/ios-shell/Views/PlayerView.swift | 120–127 | .sheet(item: $activeSheet) 打开面板 |
| ios/ios-shell/Views/PlayerView.swift | 458–467 | ChapterSheet(player: player...) |
| ios/ios-shell/Views/PlayerView.swift | 923–1040 | ChapterSheet @ObservedObject、chapters 计算属性、空态/非空 refreshable、refresh() |
| ios/ios-shell/Views/HomeView.swift | 210–214 | 最近/首页 playRecent 不带 episodes |
| ios/ios-shell/Views/ShelfView.swift | 488–492 | 书架最近 playRecent 不带 episodes |

## 4. 建议的验收矩阵

1. 从详情页进入播放器：章节面板显示 20 章，下拉刷新到全量，观察“目录 N 章”、列表新增、滚动位置是否保持。
2. 从最近/首页续播进入：打开章节面板时 0 章，自动补全后变 N 章；补全中下拉刷新不应显示“刷新失败”，应显示“正在加载”。
3. 刷新中关闭面板，再重新打开：不应出现旧请求覆盖；CrashLog 应有 cancel（当前 D4 未实现）。
4. 刷新中切书：新书章节不得被旧书覆盖；旧请求应在切书时取消（当前只靠 guard，未取消）。
5. 刷新中切源（同 bookUrl 不同 sourceId）：旧源响应不得写入；切源时应 cancel。
6. 断网/接口失败：面板显示可理解的失败提示，按钮可重试；自动补章节失败时也能在面板看到。
7. 空章节：下拉和按钮都能触发；不应只显示“下拉刷新”却没有下拉。
8. 800 集以上专辑：刷新仍不超过 800 集；UI 明确提示截断或支持继续加载（P3，build196 未变）。

## 5. 验证记录

- bash ios/precheck-swift.sh：PASS（仅 WebViewSniffer 既有 parens WARN）。
- bash ios/check-whitelist.sh：PASS（禁词0 / import合规 / Actual=5 / 三件套+后台模式在位）。
- git diff --check：通过。
- build196 IPA：存在，2,793,907 B；CFBundleVersion=196；CFBundleShortVersionString=1.5.43；SHA-256 80b7e849d4d49e4a6b2449872804622afe691762bf17aa5b9fbd3dcb5f5c098d。
- 未执行 Xcode/xcodebuild/模拟器（本机 Linux 无 Xcode）；以上为静态复核，不替代真机章节面板截图验收。

## 6. 最终判断

- 对用户主诉的“播放器目录加载不了、得退回详情页下拉”：
  - 从详情页进入的常规路径：build196 已有 ChapterSheet @ObservedObject + 非空/空态 refreshable + reload 全量，主路径 PASS。
  - 从最近/首页进入的自动补章节路径：D6 代码路径 PASS，但 D3 key 不一致会让“自动补章节”和“下拉刷新”互相误判，D4 不取消旧请求，未判定完全解决。
- 发布建议：以 **有条件通过** 进入 build197；至少修复 D3（统一 key）和 D4（关闭/切书 cancel），再补 D5 的“正在加载”文案；D2 滚动位置需真机复验。
- 本次只写报告，未改代码。

