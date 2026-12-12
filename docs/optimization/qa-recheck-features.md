# build196 复查 F：听书统计与搜索历史

> 复核基准：工作区 `/root/workspace/tingshu-apple`，HEAD `43b19f8 chore: build196`，`CURRENT_PROJECT_VERSION = 196`（1.5.43）；功能区 commit `ad45bbf feat: 听书统计 + 搜索历史（借鉴三款 App）`
> 复核时间：2026-11-30 13:00–13:30（Asia/Shanghai）
> 性质：**只读静态复核**；不改 Swift/KMP/工程文件；只写 docs/optimization
> 工作区说明：当前工作区有未提交的 `LocalStore.clearListeningStats` / `MineView` 调用（统计清理 API），以及 `Player.loadEpisodes` 的 key 修复（与统计无关）。本报告按当前工作区实际代码核对；未把工作区临时修改算作 build196 已提交内容。
> 验证限制：本机无 Swift 编译器、无 build196 IPA/模拟器，本报告不冒充真机或编译验收。

## 0. 结论

**听书统计的存储、入口和页面主路径可用，但统计口径存在 P1/P2 准确性问题；搜索历史主路径可用，只有去重口径和“搜索后回不到历史”两个 WARN。建议先修统计口径，再做 build196 发布验收。**

| 复查项 | 结论 |
|---|---|
| LocalStore.ListeningStats 写入/读取/todayMs | PASS（静态） |
| 400 天清理 | PASS（逻辑正确；仅超过 400 条时裁剪） |
| dayKey 时区/跨日 | PASS（本地时区 yyyy-MM-dd） |
| Player.recordListeningTick 挂起保护 | PASS（wall > 3 秒跳过、单 tick 2 秒上限） |
| pause / stop / 自然播完重置 | PASS（3 个入口均调 resetListeningTick） |
| 手动切集 / 失败重来重置 | **P2 WARN**：beginRequest / resetPipeline 未重置基准点 |
| rate > 0 条件 | PASS（guard 中有 `queue.rate > 0`） |
| 倍速统计口径 | **P1 FAIL**：用媒体秒差，0.5x 少记、>2x 多记；应按墙钟陪伴时长 |
| 拖动/快进快退边界 | **P2 WARN**：skip/seek 后下一次 tick 可补记最多 2 秒假时长 |
| MineView 入口 + 今日时长 | PASS（静态） |
| ListeningStatsPage 累计/今日/7 日柱状图 | PASS（静态布局） |
| 清空听书统计 | PASS（当前工作区走 `LocalStore.clearListeningStats()`；build196 提交版本是直接删 key，也生效） |
| LocalStore 搜索历史 12 条/去重/删除/清空 | PASS（12 条上限与置顶逻辑正确；去重为精确匹配，见 WARN） |
| submitSearch/beginSearch 记录时机 | PASS（两条提交流程都进 beginSearch；chips 走 submitSearch） |
| ShelfView 历史 chips 点击重搜/删除/清空 | PASS（静态） |
| 搜索后再次查看历史 | **WARN**：`search.hasSearched` 没有复位入口，搜索后历史分支不会再出现 |
| 功能自动化测试 | WARN：无 stats/searchHistory 单测；本机未跑真机 |

## 1. 听书统计

### 1.1 LocalStore：数据结构与读写

位置：`ios/ios-shell/Storage/LocalStore.swift:340-405`

- `ListeningStats`（343-352）：`totalMs: Int64`、`dailyMs: [String: Int64]`、`lastPlayedAt: Date?`；`todayMs` 用 `LocalStore.dayKey(for: Date())` 取今日累计。数据模型与页面读取一致。
- `listeningStatsKey = "dsh.tingshu.listeningStats.v1"`（354），`loadListeningStats()`（365-371）用 JSONDecoder 解码；失败回退空结构，不会崩。
- `dayKey(for:)`（356-363）：Gregorian + `en_US_POSIX` + `timeZone = .current` + `yyyy-MM-dd`。按本地时区分日正确；跨零点不同 tick 会落到不同 key，符合设计口径。
- `addListeningTime(seconds:at:)`（373-390）：
  - 单次钳到 `0...2.0` 秒，`delta = Int64(clamped * 1000)`；
  - 累加 `totalMs`、当前 `dailyMs[key]`、更新 `lastPlayedAt`；
  - **400 天清理**：`dailyMs.count > 400` 时按 `yyyy-MM-dd` 字典序排序取最后 400 个，逻辑覆盖“只留最近 400 天”；日期 key 为零填充格式，字典序即日期序，正确。
- `last7Days`（393-401）：以当前日历逐日回退 7 天，缺失补 0；与 `dayKey` 同一个本地时区口径。
- WARN（兼容性，非本次 P1）：`ListeningStats` 没有 `version` 字段，且合成 Decodable 对缺字段会整体解码失败 → 返回空统计；build196 是首个版本，当前无旧数据，但以后加字段要留意。
- WARN（性能，非阻塞）：`addListeningTime` 每秒 tick 都可能对最多 400 个 key 排序；400 条规模很小，当前可接受，若后面扩大保留天数再优化。

### 1.2 Player：recordListeningTick 与重置点

位置：`ios/ios-shell/Engine/Actual/Player.swift:2479-2512`

- 调用点：item 级 1Hz observer 中先 `recordListeningTick(at: t.seconds)`，再 `saveProgress(force: false)`（2479-2481）。
- `recordListeningTick`（2494-2506）：
  - `guard state == .playing, queue.rate > 0`：暂停、loading、error、rate=0 时不记；PASS。
  - 使用 `media = seconds - lastPos`（媒体时间差）和 `wall = now - lastAt`；`wall <= 3.0` 防挂起；`media > 0` 防缓冲；`addListeningTime` 再钳 2 秒；PASS 的挂起保护和单 tick 上限成立。
- 重置入口：`handleItemDidEnd`（1729-1730）、`pause`（2325-2326）、`stop`（2373-2374）都调用 `resetListeningTick()`；这三条主动路径 PASS。
- **P1 倍速口径错误（重要）**：统计的是媒体时间差，不是陪伴墙钟时间。设计口径（`docs/optimization/essence-top3.md` 1.3 节）明确“3 倍速听 60 秒仍记 60 秒”。实际：
  - 0.5x：每次约 1 秒墙钟只前进 0.5 媒体秒 → 少记一半；
  - 2x：约 1 秒墙钟前进 2 媒体秒 → 刚好 2 秒上限；
  - 3x：1 秒墙钟前进 3 媒体秒，但被 2 秒钳 → 记 2 秒，约为真实陪伴 2 倍；
  - 任何非 1x 倍速都会系统性偏差，且“2 秒上限”掩盖了倍速问题。
  - 建议：在确认 `media > 0`（真的在前进）后，按 `min(2.0, wall)` 记墙钟秒；或把媒体差除以 `queue.rate` 再钳制。需要补 0.5x/1x/2x/3x 单测。
- **P2 手动切集没有重置基准点**：`beginRequest`（1445-1478）被两个 `playEpisode`、`goToChapter`、`playChapter` 共用，只 `saveProgress`，没有 `resetListeningTick()`；旧集的 `lastStatsPositionSec` 会在新集第一 tick 与新位置比较，可能多记一次（尤其新集从较大续播位置开始）。
- **P2 失败重来没有重置**：`failAddress`（460-472）、`failPlayback`（476-493）最终走 `resetPipeline`（2532-2537），只清队列/item，没有清统计基准点；失败后换一集可继承旧基准。
- **P2 拖动/快进快退边界**：`skip`（2392-2403）和 `seek(toFraction:)`（2406-2412）直接改 `queue.currentTime`，未 reset；下一次 tick 的 `media` 会突增，可能补记最多 2 秒假时长。
- **P3 guard 失败不清基准**：`recordListeningTick` 的 guard 在 `defer` 之前；state/rate 不满足时直接返回，不会清空旧基准。当前 pause/stop/end 主路径会清，但失败态、异常状态切换可能留下旧基准，建议在 guard else 里也 reset 或让所有状态切换统一清。

### 1.3 MineView：入口、页面、清空

位置：`ios/ios-shell/Views/MineView.swift:48-60、640-707`

- `MineView` 有 `Section("听书统计")`，NavigationLink 到 `ListeningStatsPage`；右侧显示 `LocalStore.humanDuration(listeningStats.todayMs)`；`onAppear` 重新读 stats（123 行）；入口 PASS。
- `ListeningStatsPage`：
  - 顶部累计/今日两块；使用 `humanDuration` 格式化；PASS。
  - “最近 7 天”用 `LocalStore.last7Days(stats)`，7 个柱形，柱高按当日最大值归一，0 保留 2pt；PASS（静态布局；未真机验收字号/窄屏拥挤）。
  - 最近一次播放时间条件显示；PASS。
  - 清空按钮调用 `LocalStore.clearListeningStats()` 后重新 load（694-700，当前工作区代码）；PASS。备注：build196 功能提交里原本是直接 `UserDefaults.standard.removeObject(forKey: "dsh.tingshu.listeningStats.v1")`，效果相同但易和 key 漂移；当前工作区封装更好。
- WARN：页面只在 `onAppear` 读一次 stats；如果用户停留在统计页时继续播放，页面上的累计/今日不会实时跳动（需要离开再回来）。产品若要“打开页面就看当前值”可以接受；若要实时需要订阅 stats 更新通知。

### 1.4 统计验证建议

- 增加纯逻辑/假数据测试：0.5x/1x/2x/3x 各 60 秒墙钟；暂停 30 分钟不计；wall 跨 3 秒跳过；跨日拆分；400 天裁剪。
- 增加 Player 状态测试：pause/stop/handleItemDidEnd/manual beginRequest/skip/seek/failAddress 后的第一 tick 不应产生假时长。

## 2. 搜索历史

### 2.1 LocalStore：12 条、去重、删除、清空

位置：`ios/ios-shell/Storage/LocalStore.swift:417-443`

- key：`searchHistory.v1`（419）；`maxSearchHistory = 12`（420），符合本次复查要求的 12 条。
- `loadSearchHistory()`（422-424）：`UserDefaults.stringArray` 读取；无数据返回空数组，PASS。
- `pushSearchHistory(_ kw:)`（427-434）：
  - trim 空白；空白不记；超过 60 字不记（防止长文/链接撑爆 UI）；
  - 以 `$0 != t` 精确去重后插到最前；
  - 超过 12 条截断；PASS（12 条上限）。
  - WARN：设计参考（`essence-top3.md`）原本建议 `caseInsensitiveCompare`；当前精确匹配会把 “ABC”/“abc” 当成两条，英文搜索词会出现近重复。中文场景影响小；若要严格按设计，改成忽略大小写并同步 remove。
- `removeSearchHistory(_ kw:)`（436-439）精确删除并写回；`clearSearchHistory()`（441-443）删 key；PASS。
- WARN：`loadSearchHistory` 不主动裁剪历史数据；如果 UserDefaults 里已有超过 12 条（旧版本/手工写入），UI 会先显示全部，直到下一次 push 才裁到 12。属于边界防御，不是当前主路径。

### 2.2 ShelfView：记录时机与 chips

位置：`ios/ios-shell/Views/ShelfView.swift:135-152、410-427、545-582`

- 读取：`onAppear` 设 `searchHistory = LocalStore.loadSearchHistory()`（53 行附近，当前文件 onAppear 在 50-55）；PASS。
- 展示：`!search.hasSearched` 空态分支显示“最近搜索”，有清空按钮和 `FlowChips`；PASS。
- 记录时机：
  - `submitSearch()`（411-415）trim 非空后调用 `beginSearch()`；
  - `beginSearch()`（418-427）先清 `sourceFilter`/`expandedGroups`，再 `LocalStore.pushSearchHistory(kw)`、重读历史，最后 `search.search(keyword)`；
  - 没有其它直接调用 `search.search` 的 UI 入口（全仓库只有 ShelfView 426 这一处）；PASS。
  - 小 WARN：`beginSearch` 记录的是 trim 后的 `kw`，但传给 `search.search(keyword)` 的是未写回的 `keyword`；`MultiSourceSearch.search` 内部也会 trim，所以实际搜索词正确，只是输入框保留原空白，不影响功能。
- chips：
  - `FlowChips` `onTap` 设置 `keyword = kw` 后 `submitSearch()`，所以点击历史词会重搜并把该词再次置顶；PASS。
  - `onDelete` 调 `LocalStore.removeSearchHistory(kw)` 并重新 load；PASS。
- 清空：按钮调 `LocalStore.clearSearchHistory()` 并 `searchHistory = []`；PASS。
- **WARN（可达性）**：`MultiSourceSearch.hasSearched` 一旦为 true 就没有复位路径（`grep` 只有设为 true，没有设 false）；搜索过一次后，即使用户清空输入框/返回，`searchContent` 不会回到历史分支，历史只能重进书架页或后续扩展清空搜索状态才能看到。若产品要求“搜索历史随时可再次使用”，需要增加返回初始态/清空结果入口；当前不算阻断但可感知。

### 2.3 搜索历史验证建议

- 断言 `pushSearchHistory` 12 条上限、置顶、空/超长过滤、删除/清空、重进页面读取。
- 手动 UI 测试：输入搜索 → 返回书架 tab → 搜索历史是否仍可显示；点击 chips 是否重搜并置顶；删除单条/清空是否立即反映。
- 若保留精确去重，建议在文档里明确大小写敏感，否则按设计改 `caseInsensitiveCompare`。

## 3. 验证记录

| 检查 | 结果 |
|---|---|
| `bash ios/precheck-swift.sh` | PASS（仅 WebViewSniffer.swift 既有 parens WARN） |
| `sh ios/check-whitelist.sh` | PASS（禁词 0 / import 合规 / Actual=5 / 三件套 + 后台音频在位） |
| tree-sitter Swift 语法解析（LocalStore/Player/MineView/ShelfView） | 全部 OK（仅语法，不等于 Xcode 类型检查） |
| build196 真机/模拟器 | 未执行；本机无 Swift 编译器 |
| build196 IPA | 工作区未找到 build196 专属 IPA；不要用旧 IPA 的截图冒充本版验证 |
| 功能单测 | 未发现 ListeningStats / searchHistory 相关新增单测 |

## 4. 建议优先级

1. **P1（统计准确性）**：修 `recordListeningTick` 的倍速口径；这是用户会直接感知的“累计听书时长不对”。
2. **P1/P2（统计边界）**：在 `beginRequest`（手动切集）、`skip`、`seek`、`failAddress`/`failPlayback`/`resetPipeline` 统一重置 `lastStatsPositionSec` / `lastStatsWallClock`；否则拖动和切集会产生假时长。
3. **P2（搜索历史体验）**：明确大小写去重口径；若需要搜索后仍能查看历史，补一个清空搜索/返回初始态入口。
4. **P2（可验证性）**：给统计规则和搜索历史写纯函数/假数据单测；当前 build196 只有 UI 和存储静态可读，没有回归测试。

## 5. 结论一句话

**听书统计：UI/存储/400 天清理可用，倍速与切集/拖动边界统计不准，需修后再验收。搜索历史：12 条、删除、清空、chips 重搜主路径可用，只有去重口径与历史回看入口两个 WARN。**
