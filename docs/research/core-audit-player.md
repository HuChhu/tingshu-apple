# 核心层体检 · Player.swift（播放引擎）（2026-12-09 09:10 CST）

范围：`Engine/Actual/Player.swift`（4371 行，含 `ResourceLoaderDelegate` 与 `ShufflePicker`）
三绿：`precheck-swift.sh` PASS / `check-whitelist.sh` PASS / `check-token-drift.py` PASS
本轮只改这一个文件，共 **8 处**（4 个真 bug + 4 处 NaN 兜底）。

---

## 0. 两个必须回答的问题

### 进度写盘频率

| 路径 | 频率 | 说明 |
|---|---|---|
| 常规 tick | **最多 5 秒一次** | 1Hz `addPeriodicTimeObserver`（`Player.swift:4089/4114`）→ `saveProgress(force: false)`，被 `abs(nowMs - lastSavedMs) < 5_000` 节流（`Player.swift:4217`）。**不是 0.1s**，不磨盘 |
| 强制落盘 | 每次必写 | 切章 `beginRequest`、暂停、停止、拖动、进后台、失活、`willTerminate` |
| **听书统计（另一条路径）** | **1 秒一次** | `recordListeningTick` → `LocalStore.addListeningTime`：每秒一次 **UserDefaults 全量 decode + encode**，且 `dayKey` 每次 new 一个 `DateFormatter`（`LocalStore.swift:509-525`）。**这是真·每秒写盘**，见 §4 会卡 |

### 崩溃时进度会不会丢

| 场景 | 结果 |
|---|---|
| 切章 / 暂停 / 停止 / 拖动 | **不丢**（force 落盘） |
| 进后台 / 下拉通知中心 / 来电 | **不丢**（`didEnterBackground` / `willResignActive` 都 force） |
| 正常退出（`willTerminate`） | 不丢，但系统**不保证投递**该通知 |
| **硬崩溃（SIGSEGV / jetsam / 上滑杀后台且没通知）** | **最多丢 5 秒**（最后一条 5 秒窗口内的进度） |
| deinit 兜底 | **无效**：它写的 `lastPlayback_<bookUrl>` 这个 key **全仓没有读取方**（`Player.swift:2443` 是唯一出现处），救不了进度 |

结论：**常规使用不丢；硬崩溃丢 ≤5 秒**。要再缩短只能把节流窗口从 5 秒降到 2 秒（写盘量 ×2.5，收益有限，不建议）。

---

## 1. 状态迁移图（修后）

```
                        apply(.loading)          ┌──────────┐
        ┌───────────────────────────────────────►│ .loading │
        │                                        └────┬──┬──┘
        │                                    .playing  │  │ .error
        │                       ┌──────────────────────┘  │
        │                       ▼                         ▼
   ┌─────────┐           ┌──────────┐  .loading   ┌────────┐
   │ .stopped│           │ .playing │◄───────────►│ .error │
   └────┬────┘           └────┬─────┘  (缓冲/重试) └───┬────┘
        │  .paused             │ .paused                │ .stopped
        │  （本次新增）         ▼                        ▼
        │                ┌──────────┐            ┌─────────┐
        └───────────────►│ .paused  │───────────►│ .stopped│
                         └──────────┘  .stopped  └─────────┘
                            ▲    │
                            └────┘ .playing（resume / 打断恢复）
```

**合法迁移表**（`Player.swift:594-605`，单一入口 `apply()`）：

| from \ to | loading | playing | paused | error | stopped |
|---|---|---|---|---|---|
| stopped | ✅ | ✗ | **✅（本次修）** | ✗ | ✅(no-op) |
| loading | ✗ | ✅ | ✅ | ✅ | ✅ |
| playing | ✅ | ✗ | ✅ | ✅ | ✅ |
| paused | ✅ | ✅ | ✗ | ✅ | ✅ |
| error | ✅ | ✗ | ✗ | ✅(no-op) | ✅ |

- **不可达但代码允许**：`stopped→stopped`、`error→error` 两条被入口的 `guard next != state` 吃掉，属无害冗余。
- **曾不可达但代码需要**：`stopped→paused` —— 冷启动恢复唯一入口，原来被静默拒绝（见 §3 第 1 条）。

---

## 2. 会崩（2 处，均已修）

| 文件:行号 | 问题 | 已修/未修 | 修法 |
|---|---|---|---|
| `Player.swift:4094/4096`（实例 1Hz observer） | `Int64(t.seconds * 1000)` —— item 时间轴无效时 `t.seconds` 是 **NaN**，`Int64(NaN)` 直接 trap（闪退，不是弹错误页） | **已修** | 判断加 `t.isNumeric` |
| `Player.swift:4121/4123`（item 1Hz observer） | 同上 | **已修** | 同上 |
| `Player.swift:4209-4210`（`saveProgress`） | `Int64(queue.currentTime().seconds * 1000)` 同样可能 NaN | **已修** | 先取 `CMTime` 判 `isNumeric` |
| `Player.swift:2441-2443`（`deinit`） | nonisolated 上下文里的同一个换算 | **已修** | 加 `currentTime().isNumeric` 条件 |

其余：`guard d.isNumeric` 已覆盖 duration 侧（`Player.swift:4012/4216`），无遗漏。

---

## 3. 会错（5 处：4 已修 / 1 未修）

| 文件:行号 | 问题 | 已修/未修 | 修法 |
|---|---|---|---|
| **`Player.swift:601`** | **状态机漏 `stopped→paused`**：`restoreLastPlaybackIfNeeded()` 冷启动恢复调用 `apply(.paused)` 被静默拒绝，state 停在 `.stopped`。连带 `PlayerView.swift:530` 播放键 `.disabled(state == .stopped)`、`MiniPlayerBar.swift:289` / `BottomDock.swift:669` 判定 `state != .stopped` → **播放页点不动、迷你条整条消失**。这就是用户说的「清后台重开状态错乱/进度丢了」 | **已修** | `allowed[.stopped]` 增加 `.paused`（唯一入口，语义正确） |
| **`Player.swift:4129-4135`** | **片尾跳过无上界**：`outro > 0, d.seconds - t.seconds <= outro` 在 `outro >= 整集时长` 时从第 0 秒起就成立 → `handleItemDidEnd` **每秒推进一集**，整本书 1 集/秒 被跳完（耗电 + 进度乱跳）。`handleItemDidEnd` 的去重键是 item 身份，换集后就是新 key，拦不住 | **已修** | 条件加 `d.seconds > outro`（片尾必须短于整集） |
| **`Player.swift:2671-2676`** | 旧 2 参重载 `playEpisode(_:book:)` 硬写 `currentSourceId = "ximalaya"`：进度键含 sourceId，任何人误用就**把进度写到错的源**（表现为进度丢失）。当前全仓无调用方（ShelfView/HomeView 走的是 4 参版本） | **已修** | 删掉这行覆盖，复用调用方已设的 `currentSourceId` |
| **`Player.swift:4212-4215`** | `saveProgress` 的 `guard nowMs > 0`：把进度拖回 **0:00** 再暂停时写入被丢弃，下次续播从旧位置（如 12:00）开始 | **已修** | 改 `>= 0`（队列有 item 且不在取地址期时 0 是合法位置） |
| `Player.swift:1489 / 3088 / 3249` | `endHandledItem` 用 `ObjectIdentifier(item)`（= 对象地址）做去重键，且**只在单集循环 seek 完成时清空**。AVPlayerItem 释放后地址会被复用 → 极低概率把「新 item」认成「已处理过的旧 item」，自动连播漏一集 | 未修 | 建议换成 `item + trackId` 复合键，或 `attachItem` 里显式清 `endHandledItem`（改 `attachItem` 会影响所有换集路径，需带真机回归，本轮不动） |

---

## 4. 会卡（1 处，未修 —— 不属本文件）

| 文件:行号 | 问题 | 已修/未修 | 修法 |
|---|---|---|---|
| `Storage/LocalStore.swift:509-525`（由 `Player.swift:4157 recordListeningTick` 每秒调用） | 听书统计**每秒**一次：`loadListeningStats()` 全量 decode → 改 → 全量 encode → `UserDefaults.set`；`dayKey` 每次 `DateFormatter()`（贵）。长时间播放 = 每秒一次 JSON + 每秒一个 Formatter | 未修（不在我的文件） | ① `dayKey` 的 Formatter 改 `static let`；② 统计改**内存累加 + 每 15 秒（或暂停/切章/进后台时）批量落盘**。进度那条 5 秒节流是正确的，别一起改 |

---

## 5. 线程安全（g）逐条

| 项 | 结论 |
|---|---|
| `Player` 隔离 | `@MainActor`（`Player.swift:522`），所有 `@Published` 写入都在主线程 ✓ |
| KVO / 通知回调 | 全部 `Task { @MainActor in … }` 跳回主 actor（`3338/3352/3364/3378/3389` 等），无越界写 ✓ |
| 两个 `addPeriodicTimeObserver` | 都是 `queue: .main` ✓，且 `t.isNumeric` 现在也补齐了 |
| `ResourceLoaderDelegate` | `URLSession(delegateQueue: .main)` + `setDelegate(_, queue: .main)` 同域（`Player.swift:61-75`），`tasks`/`pendingRequests`/`redirectHops` 全在主线程 ✓（注释里写明了为什么必须 .main） |
| **`deinit`（`2441`）** | 非 isolated 上下文直接读 `currentBook/current/queue`（主 actor 隔离状态）→ 若真的存在第二个 Player 实例，可能跨线程读。**未修**：`Player.shared` 是单例，deinit 实际不触发；要根治得把这几行搬进一个 `nonisolated` 快照，收益为零 |
| `AudioEffects`（跨文件） | `final class`（非 `@MainActor`），`preset` 在 Player 主线程读写、tap 在音频线程跑 —— 属**另一个文件**，本轮只标注:回调里没有碰 `@Published`/UI（已 grep 确认），但 `preset` 的跨线程读写建议 @MainActor 负责人复核 |

## 6. 资源泄漏（h）

| 项 | 结论 |
|---|---|
| `timeObserver` / `itemObserver` | 成对：`installTimeObserver` 有 `guard timeObserver == nil`；`removeItemTimeObserver` 在 `detachItem` 里调用 ✓ |
| `endObserver` / `itemNotificationTokens` | 逐个 `removeObserver`（`3400/3406` 附近）✓ |
| `pendingSeekDurationObs` / `itemObservation` | 都有 `invalidate()` ✓ |
| `sleepTimer` | `invalidate()` 三处（`898/912` + 取消）✓ |
| 看门狗 Task | `startWatchdog`/`progressWatchdog` 每次 arm 先 cancel 旧的，循环内 `Task.isCancelled` 检查 ✓ |
| **生命周期通知 token** | `wireLifecycle()` 里 6 个 `addObserver(forName:…)` 的返回值**全部丢弃**（`3845/3856/3866/3874/3885/3895`），`deinit` 的 `removeObserver(self)` 对闭包式观察者**无效**。单例 → 有界，不会增长；但注释「token 已由系统回收」是错的。**未修**（无害，改了要动 deinit） |
| `handleStalled` 的 8 秒 Task（`3585`） | 未保存句柄、不可取消；靠 `gen == requestGeneration` 自我作废。stalled 通知连发时会堆几个短命 Task，8 秒后自然退出，不泄漏 |

## 7. 状态机漏洞（i）· 快速连点 / 重试上限

| 项 | 结论 |
|---|---|
| `.loading` 下连点上一集/下一集 | `beginRequest` 里 `requestGeneration &+= 1`，每个在途 Task 都 `guard gen == self.requestGeneration else { return }` → **旧响应必被丢弃**，不会「后到覆盖先到」✓ |
| 暂停打断在途请求 | `pause()` 里 `requestGeneration &+= 1; requestingEpisode = false`（`3903-3906`）→ 地址回来后 `beginPlayback` 不会把暂停盖掉 ✓ |
| 自动重试次数 | 不可播集：`advanceAfterEnding` 的 `guard skipped < 2`（连跳 3 集）→ 有上限 ✓；地址降级：`fallbackTriedTrack` 每集只试一次 ✓ |
| `nowPlaying`/`currentTrackId`/`playQueue` 三者 | 三者都由 `current`/`queuedTrack` 单一来源派生：`beginRequest` **先** `saveProgress(force:true)`（写旧集）**再** `queuedTrack = nil` + 改 `current` → 不存在「一个变两个没变」的窗口；请求期 `requestingEpisode=true` 直接挡住 saveProgress 写脏 ✓ |

## 8. 六类常规检查（Player.swift）

| 类 | 结果 |
|---|---|
| a) 计算属性返回自己 | **未发现** |
| b) 强制解包 | 3 处：`Player.swift:2270/2299 sourceId!`（三元条件已判非 nil）、`IRStore` 式 `baseAddress!` 无。均有守卫 |
| c) 数组下标 | 全部有界：`episodes[target]` 前有 `target >= 0, target < count`（`3292`）；`history[cursor]` 前有 `cursor + 1 < history.count`；`parts[0..1]` 前有 `guard parts.count == 2` |
| d) API 签名误用 | 未发现：`AVQueuePlayer.removeTimeObserver` 有 `safeRemoveInstanceObserver` 防御式包一层（`4172`）；`CMTime.isNumeric` 用法与系统一致 |
| e) 顶格重复类型 | 未发现（`Player`/`PlayerState`/`StartStage`/`ResourceLoaderDelegate`/`ShufflePicker` 各一份） |
| f) while 无出口 / 递归无 base case | 未发现：两个看门狗的 `while !Task.isCancelled` 都有 `return`；`advanceAfterEnding` 递归有 `guard skipped < 2` |

---

## 9. 未修清单（给 Lead 决策）

1. `Storage/LocalStore.swift:509-525` 每秒写 UserDefaults（见 §4）—— 收益最高，属 LocalStore 负责人。
2. `Player.swift:1489/3088` `endHandledItem` 用对象地址做去重键（见 §3 末条）—— 需真机回归，本轮不动。
3. `Player.swift:3845-3900` 生命周期 observer token 丢弃（见 §6）—— 单例有界，注释需更正。
4. `Player.swift:2441` deinit 跨 actor 读（见 §5）—— 单例不触发，收益为零。
5. `AudioEffects.preset` 跨线程读写（跨文件）—— 建议 @MainActor 负责人复核。
