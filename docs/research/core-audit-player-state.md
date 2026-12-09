# 核心层体检 · Player.swift 状态机 + 播放/暂停调用契约（2026-12-09 20:45 CST）

范围：`Engine/Actual/Player.swift`
验证：`swiftc -parse` **exit=0**（/tmp/swift-tc Swift 6.2）+ 三绿（precheck / whitelist / token-drift 全 PASS）
本轮改动：**1 处新增**（`Player.togglePlayPause()`，契约单一入口），未改任何既有行为。

---

## 逐条回答（对应 Lead 的 6 问）

### 1. resume() 在 .stopped 时做什么？没 nowPlaying 会崩还是静默失败

`Player.swift:3987`

| 情况 | 行为 |
|---|---|
| `current == nil`（从未播过） | `guard current != nil else { return }` → **静默返回，不崩** |
| `current != nil`，队列已空（stop 过 / 冷启动 restore 过） | `guard queue.currentItem != nil else { retry(); return }` → retry → playEpisode → `apply(.loading)`（stopped→loading 合法）→ 正常起播 |
| `current != nil`，队列里是别的集 | `retry()` 重新解析 ✓ |

**不崩**。唯一的静默失败是「从没播过任何东西」，而这时底栏 `hasTrack == false`，圆钮中心热区根本不挂 toggle 手势（`BottomDock.swift:601-612`），所以用户碰不到这条路径。

### 2. retry() 在 .error 时做什么？没有可重试 item 呢

`Player.swift:661-664`：`guard let ep = current else { return }` → **静默返回，不崩**；有 current 则重走 `playEpisode`，`beginRequest` 里先 `if state == .error { apply(.stopped) }`（:2766）再 `apply(.loading)` —— **error 必须先退 stopped** 这条硬约束代码遵守了。

缺口（**未修**，在别人文件）：`.error` 且 `canRetry == false` 时底栏仍会调 retry() → 点了没反应。canRetry 由 `failAddress/failPlayback` 按 `current != nil` 决定；播放页会隐藏重试按钮，底栏不会。

### 3. pause() 在 .playing 且音频会话被打断时会不会错乱

**不会。** 链路是完整的：

1. `pause()`（:3925）→ `BackgroundSession.noteUserPaused()` 清 `interruptionBeganActive`，再 `apply(.paused)`；
2. 打断 .began：`interruptionBeganActive = (state == .playing)`，然后 `pauseForRouteChange()`；
3. 打断 .ended：只有 `canResume && interruptionBeganActive` 才 `resumeAfterInterruption()` → 用户主动暂停过就**不会被复活**。

**一个行为缺口**（非错乱，未修）：打断开始时若 state 是 `.loading`（正在起播），`wasPlaying = (state == .playing)` = false → 通话结束后**不自动续播**，停在 .paused。建议 Lead 决定要不要把 `.loading` 也算 `wasPlaying`（改 `BackgroundSession`，不属我文件）。

### 4. 上一轮修的状态机还有没有别的洞

`apply()`（:594）五态允许表 + 全部调用点枚举后：**只剩 `.stopped → .playing` 不在允许集合，而它不可达**（`.stopped` 只由 `stop()` 产生，`stop()` 已 `resetPipeline()` 清空队列 → resume 必走 retry）。

仍存在的两处「静默」都不是非法迁移，是「点了没反应」：
- `.error` + `canRetry == false` → retry() 空转（见第 2 条）；
- `current == nil` → resume() 空转（见第 1 条，实际碰不到）。

冗余项（无害）：`stopped→stopped`、`error→error` 被入口 `guard next != state` 吃掉。

**本轮新增防回归措施**：`Player.togglePlayPause()`（:3974）—— 把「playing→pause / paused·stopped→resume / loading→no-op / error→retry」收进 Player。底栏和播放页各自 switch 一遍正是上一轮漏迁移的土壤。

### 5. 1 秒内连点 10 次会不会进非法组合

**不会进非法组合**：全部在主 actor 同步完成，每次点击都是完整迁移；异步部分只有 `playEpisode` 的 Task，它只做 `generation += 1` + `apply(.loading)`，而 `.loading` 期间 toggle 是 no-op。

**但会放大取地址请求**：`pause()` 会 `requestGeneration &+= 1; requestingEpisode = false`（杀掉在途请求），随后 `resume()` 见队列空 → `retry()` → 新请求。**10 连点 ≈ 5 次新请求**，引擎侧 1 req/s 串行 → 后面几秒都在排队，表现就是「点了没反应」。

修法（未修，建议做在 dock 侧）：toggle 加 250ms 防抖。**我没有**在 `resume()` 里加 `guard !requestingEpisode` —— 那会让「请求卡住（要看门狗 20s 才判死）时用户点播放没反应」变得更糟。

### 6. showFullScreen 在 .stopped 设 true 会怎样

`Player.swift:540`（`@Published var showFullScreen`）无守卫，`BottomDock.openPlayer()` 也无守卫。

- **不崩**：PlayerView 有空态 —— `PlayerView.swift:405`「未选择曲目」、`:1190`「当前没有播放中的章节」、`:2188` placeholder 渐变。
- **但是死胡同**：`PlayerView.swift:530` `.disabled(player.state == .stopped)` → 空页播放键是灰的；更糟的是「按过停止、current 还在」时，播放页也点不动，而底栏圆钮这时**能**播（dock 直接 resume()）。用户会看到「底栏能播，进播放页反而不行」。
- 建议（不属我文件，未改）：`.disabled(player.state == .stopped && player.currentTrackId == nil)`。

---

## 六类常规检查

| 类 | 结果 |
|---|---|
| a) 自引用计算属性 | **未发现** |
| b) 强制解包 | 3 处（`:2270/2299 sourceId!` 三元已判非 nil），无新增 |
| c) 数组下标 | 全部有界（`episodes[target]` 前有 `target >= 0 && target < count`；`history[cursor]` 前有 `cursor + 1 < count`） |
| d) API 误用 | **未发现**（`swiftc -parse` exit=0） |
| e) 顶格重复类型 | **未发现** |
| f) 死循环/递归 | **未发现**（两处 `while !Task.isCancelled` 都有 return；`advanceAfterEnding` 有 `guard skipped < 2`） |
| g) 线程安全 | `@MainActor` + 所有回调 `Task { @MainActor }` 跳回；本轮新增方法同样在主 actor 内，无越界 |
| h) 资源泄漏 | 无新增；上轮记录的 `wireLifecycle` token 丢弃仍在（单例有界） |
| i) 状态机漏洞 | 见第 4 条：允许表已闭合，剩两处「静默无反应」 |
| j) 数据一致性 | 见第 5 条：只有请求放大，无进度写坏 |

---

## 本轮改动（唯一一处）

| 文件:行号 | 内容 | 说明 |
|---|---|---|
| `Player.swift:3974-3985` | 新增 `func togglePlayPause()` | 契约单一入口，纯 switch 转发到既有 pause/resume/retry；无新状态、无新写入。**建议**把 `BottomDock.swift:622` 的私有 switch 改为 `player.togglePlayPause()`（改完两处逻辑就只剩一份） |

上一轮的 8 处修复（状态机 `stopped→paused`、片尾 outtro 上界、硬编码 sourceId、`nowMs >= 0`、4 处 NaN 转 Int64）仍在树里，本轮未回退。
