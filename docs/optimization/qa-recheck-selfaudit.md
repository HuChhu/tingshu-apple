# 复查G · 全量自查（task-94）：build196 缓存 / 健康度 / 去重 / 字段 / 导航 / 播放自查

> 任务：task-94（看板原描述；体验侧对照另见 qa-recheck-ux.md）
> 基线：工作区 2026-11-30 build196（ios/Tingshu.xcodeproj/project.pbxproj CURRENT_PROJECT_VERSION=196，MARKETING_VERSION=1.5.43）
> 性质：只读静态自查；不改 Swift/KMP/工程文件；只写 docs/optimization。
> 限制：本机无 macOS/Xcode/模拟器，无法执行 xcodebuild/真机；「已正确」指静态代码路径成立，不等于真机验收通过。

## 0. 结论速览

| 范围 | 状态 | 一句话 |
|---|---|---|
| 缓存真实下载 | **已正确** | AudioCache.cacheEpisode 已用 URLSession 下载、临时文件、魔数校验、原子 move |
| 9 集预取 | **已正确（静态）** | Player.cacheInBackground 按 maxEpisodesPerBook-1 预取；默认 9 |
| 下载串行 | **可疑** | 缓存内部 NSCondition 串行，但与 Player ResourceLoader 仍是两条连接 |
| 坏缓存清理 | **已正确** | playableCachedFile 识别 HTML/坏文件并删除，下载前也先走它 |
| 源健康度与冷却 | **可疑** | recordHealth/退避/徽标已有；isCoolingDown 只影响排序，不跳过请求 |
| 跨源去重 | **可疑** | KMP 有 workKey/editions 分组，但 Swift UI 完全未使用，仍按源分组显示重复书 |
| 元数据字段链 | **部分正确** | Book/BookCard/AlbumView 已通；Episode 的 pageNo/orderNo/bitrateOptions 无 UI 消费，paymentType 只有 vip/free |
| 记录中心 | **可疑** | 书架三页签可用；FavoritesPage/HistoryPage 是死代码；最近记录上限 20，无完整历史页 |
| 导航与返回 | **错误（静态）** | SettingsView/SourcesView 在已被 push 的 NavigationStack 内又包一层 NavigationStack |
| 深色模式 | **已正确（静态）** | AppTheme 四套自适应色 + 播放页强制深色；未发现非播放页硬编码白底黑字 |
| 后台播放 | **已正确** | Info.plist UIBackgroundModes=audio；BackgroundSession 设 category=.playback |
| 锁屏控制 | **已正确** | MPRemoteCommandCenter 播放/暂停/快进快退/拖拽；NowPlayingInfo 标题/封面/进度齐全 |
| 缓存页设置 | **可疑** | 自动缓存/每本上限/总上限/WiFi/频率都有；改小总上限不立即清理，旧设置无版本迁移 |

## 1. 缓存（真实下载 / 9 集 / 串行 / 坏缓存）

### 1.1 真实下载：已正确

证据：Storage/AudioCache.swift 的 cacheEpisode（约 234-293 行）：
- URLSessionConfiguration.ephemeral + session.download(for:) 真正落盘；
- 下载到临时文件，要求 HTTP 2xx、大小 ≥16KB、looksLikeAudio 魔数通过；
- 通过后原子 moveItem 到 AudioCache.file(bookUrl:trackId:)；
- 失败只写 CrashLog，不打断播放；
- Player.cacheInBackground（Engine/Actual/Player.swift:1494-1518）在起播后调用，先 playableCachedFile 判断，已有可播缓存不重复下。
结论：不是旧版「1 字节 Range 探测」的假缓存；CachePage 的「会把接下来几集存到本机」现在有实际行为支撑。

### 1.2 9 集预取：已正确（静态）

证据：Player.cacheInBackground 用 settings.maxEpisodesPerBook - 1 取当前集之后的 prefix；AudioCache.Settings 默认 maxEpisodesPerBook = 9（AudioCache.swift:25-26）；循环只处理 !ep.url.isEmpty && !isWebPageURL 的集。
边界：
- 如果当前集不在 currentEpisodes 中（例如手工传入单集），预取直接 return；
- 如果后续集没有直链（VIP/付费），实际缓存数会少于 9；
- autoCacheNext == false 时不进 cacheInBackground（Player.swift:1655 附近），符合设置。

### 1.3 下载串行：可疑

证据：AudioCache.downloadGate 是全局 NSCondition，beginDownload/endDownload 保证缓存下载一次只有一条；同集用 inFlight 去重。
但：Player 播放时 AVAssetResourceLoader/AVURLAsset 正在对同一个 URL 流式读取；AudioCache.cacheEpisode 用独立 URLSession，二者没有互斥（代码注释说「不会和正在播放的 ResourceLoader 抢出第二条并发连接」，但实现只限制 cache 下载之间，不限制播放器自己的连接）。弱网/模板站限 1 并发时，可能出现播放卡顿、缓存失败。
建议：缓存下载延迟到起播稳定（例如先等 2–3 秒或等首帧 ready）；或把 Player 的资源加载与缓存队列统一到一个 source limiter；至少不要在同一时刻对同一 host 开两条大文件连接。

### 1.4 坏缓存清理：已正确

证据：AudioCache.playableCachedFile（约 94-125 行）读取前 12 字节，只认 ID3/MPEG 帧/ftyp/OggS/fLaC/RIFF；大小 <16KB 或魔数不符会直接删除文件并返回 nil。cacheEpisode 开头就调用它，坏 HTML 不会阻止重新下载；Player 播放缓存也走该函数。
残余：只清理「已知的坏文件」；如果缓存文件是音频但内容错误（截断/静音），没有时长/校验和校验。

## 2. 源健康度与冷却

实现：Storage/SourceSpeed.swift：
- recordHealth(sourceId:ms:ok:) 记录 attempts/successes/failures/consecutiveFailures/lastMs；失败按 30s、60s、120s、240s、300s 封顶的指数退避写 cooldownUntil（min(300_000, 30_000 * (1 << min(4, consecutiveFailures-1)))）；
- healthLabel 给「健康/观察/冷却」；sortKey 把冷却源排最后。
使用：MultiSourceSearch.swift:225 用 sortKey 排序；SourcesView.swift:181 显示 healthLabel。
**可疑点**：isCoolingDown / cooldownUntil 没有在开始搜索前过滤或跳过源（只有 sortKey 把冷却源排最后），用户手动/自动搜索仍会给冷却源发请求；如果该源 10–60 秒超时，用户仍要等它，只是它排在后面。需要确认产品口径：
- 若「冷却」只用于自动起跑排序，应在 UI 文案写「排序参考」，不要叫冷却；
- 若要真冷却，应在 MultiSourceSearch 的自动/首屏路径跳过 isCoolingDown 的源，用户手动「重试/加载更多」时不跳过。

## 3. 跨源去重

实现：shared/src/commonMain/.../CrossSourceDedup.kt：
- workKey = normalizeTitle（去推广后缀、书名号、空白）+ normalizeAuthor（作者精确）；
- editionKey = sourceId:album:albumId 或 sourceId:url:bookUrl；
- groupByWork 返回 BookGroup(primary, editions)，作者为空/--/未知/佚名的书单独一组，不隐藏任何版本。
AggregateSearch.Aggregated.workGroups 已由 search() 填充（AggregateSearch.kt:125）。
**可疑点**：Swift 侧没有使用 workGroups/BookGroup（全仓 grep 仅 KMP test），MultiSourceSearch 只按源分组显示，同一本书会在多个源下重复出现；「其他版本/换源」入口没有 UI。
建议：搜索页增加「合并同作品」开关或结果行「N 个版本」；先做只读 editions 弹层，不自动删除版本。

## 4. 元数据字段链

- KMP Book：narrator/categories/latestChapter/paymentType（Contract.kt:89-100）；Episode：pageNo/orderNo/bitrateOptions（Contract.kt:111-127）。
- Swift BookCard：narrator/categories/latestChapter/paymentType（SharedBridge.swift:47-51）；card(from:) 映射完整（SharedBridge.swift:88-105）。
- AlbumView：narrator、categories、latestChapter、paymentType 的 vip/free 已展示（AlbumView.swift:289-334）。
- EpisodeRow：pageNo/orderNo/bitrateOptions 已从 KMP 映射并写入 DetailCache（SharedBridge.swift:188-200、DetailCache.swift:27-66）。
**残余**：
1. AlbumView 没有显示 pageNo/orderNo/bitrateOptions；多码率选项没有 UI，用户只能听默认码率；
2. paymentType 只判 vip/free，AlbumNormalizer 只写 vip 或空（review-swift-1.5.43 P2-3），paid 三态未完成；
3. narrator 与 author 对只给 nickname 的源会重复（review P2-4），AlbumView 用 narrator != author 去重只是显示层兜底；
4. 旧缓存 BookCard 字段 decodeIfPresent 已有（SharedBridge.swift:53-68），兼容性 PASS。

## 5. 记录中心

当前：
- ShelfView.Mode = 搜索 / 收藏 / 最近（ShelfView.swift:26）；收藏/最近均用 List + swipeActions 单删；
- LocalStore.maxRecent = 20（LocalStore.swift:92），pushRecent 只保留前 20；
- MineView 里 FavoritesPage（241-288）与 HistoryPage（290-338）没有任何引用，是死代码；
- MineView 首屏注释明确「收藏/历史已在书架，这里不重复」（MineView.swift:47）。
**可疑点**：用户没有「全部记录」入口，最近只有 20 条；若用户想找更早的播放记录或批量清理，只能一条条左滑。三款 App：飞鸟记录 tab 有历史/收藏/连载/完结/全部，唔语播放记录有管理、书架可清空。建议至少给最近页一个「查看全部」进入可滚动历史（需要 LocalStore 扩容或分页），并把死代码删除/启用二选一。

## 6. 导航与返回

**错误（静态结构性）**：
- MineView body 是 NavigationStack（MineView.swift:19）；账户卡 NavigationLink → SettingsView（MineView.swift:24-25）；SettingsView body 又包 NavigationStack（SettingsView.swift:23）。
- MineView「书源管理」NavigationLink → SourcesView（MineView.swift:63-65）；SourcesView body 又包 NavigationStack（SourcesView.swift:35）。
- ShelfView「去源管理」也 push SourcesView（ShelfView.swift:255），ShelfView 本身有 NavigationStack（ShelfView.swift:36）。
SwiftUI 的 NavigationStack 不应在另一个 NavigationStack 的 push destination 内再嵌套；运行时常见表现是双层导航栏、返回按钮消失/错位、push 动画异常。建议：去掉 SettingsView/SourcesView 内部的 NavigationStack；若是为了 preview/sheet 独立使用，在 sheet 调用处包一层而不是在页面内固定包。
其他导航检查：
- RankBoardView 明确不自带 NavigationStack（RankBoardView.swift:6-8），PASS；
- RecommendPrefsView 自带 NavigationStack 但以 sheet 打开（HomeView.swift:76-78），PASS；
- CategoryView 自带 NavigationStack 作为 tab 根（BrowseView.swift:15），PASS；CategoryPage 嵌入模式不包栈，注释正确。

## 7. 深色模式

- AppTheme 四套配色均提供 light/dark 两套 RGB，Theme.accent 是动态 UIColor（Storage/Layout.swift:199-232）；没有固定 Color.white 背景直接铺页面。
- PlayerView 固定 .preferredColorScheme(.dark)（PlayerView.swift:113），注释说明播放页强制深色，属于设计选择；播放页白字/黑底是有意为之。
- 非播放页硬编码颜色仅在渐变/黑色半透明角标（BottomDock、HomeSections 播放量胶囊），不影响主题切换。
结论：静态 PASS；仍需真机检查浅色模式下 Color.secondary/分隔线对比度与深色模式切换后是否整棵树刷新（ThemeStore @Published 已做根视图重算）。

## 8. 后台播放 / 锁屏

- Info.plist UIBackgroundModes 包含 audio（Info.plist:25-27）。
- BackgroundSession.activateForPlayback：AVAudioSession.setCategory(.playback) + setActive(true)；处理 interruptionNotification（began 暂停、ended 且 shouldResume 恢复）与 routeChange（拔耳机/新设备/routeConfigurationChange）；见 Engine/Actual/BackgroundSession.swift:20-130。
- Player.installRemoteCommands：play/pause/togglePlayPause/skipForward/skipBackward/changePlaybackPosition；updateNowPlayingInfo 写 title/artist/duration/elapsed/artwork；artwork 有进程内缓存避免锁屏主线程网络（Player.swift:503-620）。
结论：静态 PASS；真机需验证锁屏封面、后台切换、耳机拔出/来电恢复。

## 9. 缓存页设置

- CachePage（MineView.swift:354-438）提供：自动缓存开关、每本最多 N 集（1...50）、总上限（100...2000MB）、仅 WiFi、频率（省电/标准/激进）、按专辑删除、清除全部。
- 问题 1（可疑）：maxTotalMB 的 onChange 只 saveSettings，没有调用 AudioCache.autoTrimIfNeeded（MineView.swift:411-413）。调小上限后不会立即清理，只有下一次下载成功才收敛；用户看到占用超过上限会认为设置无效。
- 问题 2（可疑）：AudioCache.Settings 没有 settingsVersion；老用户 UserDefaults 中 maxEpisodesPerBook=3、maxTotalMB=500 会原样保留，和发布说明「默认 9/200」不一致（review-swift-1.5.43 P2-1）。
- 问题 3（体验）：CachePage 没有「正在缓存/失败」状态（详见 qa-recheck-ux.md G-03）；下载是静默的。
建议：onChange 立即 autoTrimIfNeeded(settings:) 并刷新 total；Settings 加 settingsVersion 做一次默认迁移；CachePage 增加下载任务 section 或至少「缓存中 N 集」。

## 10. 按严重度的修复建议

| 序号 | 严重度 | 问题 | 修复 |
|---:|---|---|---|
| 1 | P1/错误 | SettingsView/SourcesView 嵌套 NavigationStack | 删除内部 NavigationStack；sheet 场景外层包 |
| 2 | P1/可疑 | 缓存下载与 Player 同源并发 | 起播稳定后再启动缓存；统一 host 限速/互斥 |
| 3 | P1/可疑 | 冷却只排序不跳过 | 明确产品语义；自动路径跳过冷却源，手动路径不跳过 |
| 4 | P1/可疑 | 缓存页 maxTotalMB 不立即清理 / 旧设置无迁移 | onChange 立即 trim；Settings 加 version |
| 5 | P2/可疑 | 跨源 workGroups 未接 UI | 搜索页「N 个版本」/合并同作品开关 |
| 6 | P2/可疑 | 记录中心只有 20 条、死代码 | 增加全部历史页；删除/启用 FavoritesPage/HistoryPage |
| 7 | P2/可疑 | Episode pageNo/orderNo/bitrateOptions 无消费；paymentType 三态未完成 | 选集页显示多码率；补 paid 映射；保留字段 |
| 8 | P3/体验 | 缓存任务不可见 | 与 UX G-03 合并 |

## 11. 验证记录与边界

- 静态读取：AudioCache.swift、Player.swift、SourceSpeed.swift、MultiSourceSearch.swift、LocalStore.swift、MineView.swift、SettingsView.swift、SourcesView.swift、ShelfView.swift、SharedBridge.swift、Contract.kt、CrossSourceDedup.kt、AggregateSearch.kt、Info.plist、BackgroundSession.swift。
- 未运行：xcodebuild（本机无 macOS/Xcode）、真机、截图。
- 结论：缓存真实下载/9 集/坏缓存、后台播放、锁屏、深色主题静态 PASS；导航嵌套是明确结构错误；源健康度冷却、跨源 UI、记录中心、缓存页设置属于需要决断/补 UI 的可疑项，建议按上表排序处理。
