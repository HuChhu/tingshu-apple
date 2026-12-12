# 1.5.43 Swift 代码复核：缓存/健康度/BookCard/UI

> **工作区补丁（2026-11-30 08:40）**：已补 Episode 字段链、坏缓存用 `playableCachedFile` 识别删除、frequency 作为下载延迟、缓存按 `maxEpisodesPerBook` 预取并用 NSCondition 串行下载；`SourceSpeed.isCoolingDown` 目前只影响排序/徽标，未静默跳过用户请求（保留可用性）。

> 任务：task-78（按 lead 指定口径：复核 commit a293dab 的 Swift 改动）
> 复核范围：ios/ios-shell/Storage/AudioCache.swift、Engine/Actual/Player.swift、Storage/SourceSpeed.swift、Shared/SharedBridge.swift、Views/AlbumView.swift、Views/MineView.swift、Views/MultiSourceSearch.swift、Views/SourcesView.swift、Tingshu.xcodeproj/project.pbxproj
> 复核日期：2026-11-30 08:15–08:35（Asia/Shanghai）
> 性质：只读静态复核；未改 Swift/KMP/工程文件；只写 docs/optimization。

## 0. 结论

**结构上通过，存在 P1 级行为问题，建议“可合并、暂不直接发版”。**

| 项 | 结果 |
|---|---|
| Swift 语法/白名单 | 本机 ios/check-whitelist.sh PASS；无 swiftc/xcodebuild，未能真正编译 Swift |
| 版本号 | project.pbxproj 已将 CURRENT_PROJECT_VERSION 192→193、MARKETING_VERSION 1.5.42→1.5.43，Debug/Release 两处一致 |
| AudioCache 真正落盘 | 结构正确：临时文件 + 音频魔数校验 + 原子 move；这是本轮最重要的修复 |
| 缓存行为 | 只缓存当前播放集，不会预取“接下来 9 集”；播放器与下载器仍会各拉一条同源连接 |
| 缓存设置 | maxTotalMB/wifiOnly/frequency 已显示；frequency 没有任何实际消费者；旧用户默认值不迁移 |
| SourceSpeed 健康度 | 有记录/展示/排序，但 isCoolingDown 未接入 start/dequeue；冷却源仍会被请求，健康度目前只影响排序和文案 |
| BookCard/UI | Book 新字段已接入 BookCard 并由 AlbumView 展示；paymentType 未使用；Episode 的 3 个新字段没有进入 EpisodeRow/DetailCache |
| 既有调用兼容 | BookCard 新参数都有默认值；旧缓存 decodeIfPresent；现有 BookCard(...) 调用点均未破坏 |
| 新增单测 | 未发现针对 AudioCache、SourceSpeed、BookCard 新字段的 Swift 单测 |

## 1. 改动清单与静态结论

### 1.1 AudioCache.swift

- Settings 默认值：maxEpisodesPerBook 3→9，maxTotalMB 500→200。
- 新增 cacheEpisode(url:headers:bookUrl:trackId:)：
  - 以 stableName(bookUrl)+trackId 为 inFlight 键，NSLock 保护；
  - Task.detached(priority: .utility)；
  - URLSessionConfiguration.ephemeral，allowsCellularAccess = !wifiOnly；
  - download(for:) 到临时文件；HTTP 2xx + 16KB + looksLikeAudio 校验；
  - 失败删除临时文件；成功 move 到 AudioCache.file；
  - 之后 trimBook + autoTrimIfNeeded。
- 结论：结构上是对的，但行为边界见第 2 节。

### 1.2 Player.swift

- cacheInBackground 从“1 字节 Range 预检”改为调用 AudioCache.cacheEpisode。
- 仍只在 via.hasPrefix("remote") 且 autoCacheNext 时调用。
- 结论：调用点对；但 cacheInBackground 只在 beginPlayback 时对当前集调用一次，没有队列预取。

### 1.3 SourceSpeed.swift

- 新增 Health(attempts/successes/failures/consecutiveFailures/lastMs/cooldownUntil)。
- recordHealth：失败按 30s～5min 指数退避写 cooldownUntil。
- successRate、isCoolingDown、healthLabel、sortKey。
- 结论：数据模型完整；isCoolingDown 未在 MultiSourceSearch 使用（见 2.4）。

### 1.4 SharedBridge.swift

- BookCard 新增 narrator/categories/latestChapter/paymentType，均 decodeIfPresent + 空串。
- card(from:) 映射 KMP Book 新字段。
- 结论：旧缓存/旧 JSON 解码安全；但需用 1.5.43 的 KMP framework 重新 link。

### 1.5 Views

- AlbumView：展示演播、分类、最新章节；narrator == author 时隐藏演播，避免重复。
- MineView：内容与服务增加“我的收藏/播放历史”入口；CachePage 增加总上限/WiFi/频率。
- MultiSourceSearch：模板站按 cooling/success/lastMs 排序，搜索后记录健康度。
- SourcesView：显示健康徽标。
- 结论：UI 接入方向正确；与缓存/健康度实际行为的偏差见第 2 节。

## 2. P1 问题

### P1-1 自动缓存只缓存“当前集”，不缓存“接下来几集”

- Player.cacheInBackground 只在 beginPlayback 时针对 current 调用一次；没有对 episodes 中后续 N 集排入队列。
- AudioCache.cacheEpisode 也只是单集下载。
- 但 CachePage 文案写“播放时开启『自动缓存』会把接下来几集存到本机”，与实际行为不一致。
- 影响：用户听到第 4 集时，第 5 集很可能尚未缓存；离线/地铁场景仍会失败。
- 建议：在 Player.beginPlayback 后按 maxEpisodesPerBook 预取后续集，队列并发=1；或者把 CachePage 文案改成“当前集”。

### P1-2 播放器与缓存下载器会同时向同源发起两条连接

- Player 正在通过 AVAssetResourceLoader/AVURLAsset 流式读取同一 URL；cacheEpisode 又用独立 URLSession 下载同一 URL。
- commit 前的注释明确写过：“同一 URL 两条连接同时拉，源站（模板站尤其）通常按 UA+IP 限 1 并发，谁先到把另一条掐掉——被掐的恰恰是要出声的那条 AVURLAsset。”
- 新实现说“不占用播放器 ResourceLoader 连接”，但“独立连接”不等于“不会触发源站 1 并发限制”；对模板站仍是真实回归风险。
- 影响：播放卡顿、“操作已停止”、缓存失败三者互相放大。
- 建议：
  - 下载队列串行化，且与 Player 当前请求做互斥/延迟（起播稳定后再开始）；
  - 或利用播放器已有数据流落盘，而不是第二次 GET；
  - 至少先对模板站禁用 cacheEpisode，原生源再逐步开启。

### P1-3 frequency 设置没有消费者

- AudioCache.Settings.frequency（0=省电/1=标准/2=激进）从旧版本就有，但本轮没有新增任何读取点。
- MineView 新增“缓存频率”Picker 并写盘，但 AudioCache.cacheEpisode、Player、trim/autoTrim 都没有读取 frequency。
- 影响：用户改设置无效果，属于“假设置”。
- 建议：要么实现 frequency（例如控制预取集数/并发/延迟），要么从 CachePage 移除该 Picker，并在 Settings 注释标 reserved。

### P1-4 健康度“冷却”只是排序，不阻止请求

- SourceSpeed.isCoolingDown 已定义，但 MultiSourceSearch 的 start/dequeue 没有调用；templateDelays 只用 sortKey 排序。
- 结果：健康徽标显示“冷却中”的源仍会按原计划起跑并发出请求，健康度没有熔断效果。
- 影响：用户看到“冷却中”但网络仍被慢源占用；与“连续失败按 30s～5min 冷却”的注释不一致。
- 建议：在 start 前判断 isCoolingDown，冷却中的模板源直接置 skipped/note，不发起请求；或改文案为“排序靠后”，不要称冷却。

### P1-5 Episode 三个新字段未接入 Swift

- KMP Episode 新增 pageNo/orderNo/bitrateOptions；但 SharedBridge.EpisodeRow 只有旧 8 个字段，row(from:) 不读取新字段；DetailCache.Episode 也不包含它们。
- 影响：KMP 已解析出的字段在 Swift/磁盘缓存中断链；如果 1.5.43 发布说明声称“Episode 元数据已接入”，这是不成立的。
- 建议：
  - 若本轮不使用：在 Contract 注释标 reserved，发布说明不要宣称已接入；
  - 若要使用：补 EpisodeRow + DetailCache.Episode + row(from:) 的 Codable 兼容字段（decodeIfPresent）。

### P1-6 坏缓存会阻止重新下载

- AudioCache.cacheEpisode 开头用 cachedFile(...) == nil 判断；cachedFile 只判断文件存在，不判断音频魔数。
- 历史版本曾把 HTML 错误页写进缓存；如果这种文件存在，cacheEpisode 会直接 return，永远不会用新下载替换它。
- Player 播放时用 playableCachedFile 会删除坏文件并走网络，但下载入口已经被 cachedFile 挡住。
- 建议：改用 playableCachedFile（或先检查 looksLikeAudio，失败删除）再决定是否下载；同时补一个“坏缓存修复”测试。

## 3. P2 问题

### P2-1 旧用户的缓存默认值不会迁移

- Settings 默认值改为 9/200 只影响新安装；老用户 UserDefaults 中已有 maxEpisodesPerBook=3、maxTotalMB=500，Codable 直接读旧值。
- 结果：升级到 1.5.43 的老用户仍看到 3 集/500MB，与发布说明“默认 9/200”不一致。
- 建议：加 settingsVersion，旧版本读到时按新默认重写，或明确在升级提示中说明保留用户设置。

### P2-2 降低 maxTotalMB 不会立即清理

- CachePage 修改 maxTotalMB 只写 Settings；autoTrimIfNeeded 只在 cacheEpisode 下载成功后调用。
- 用户把 2000 改到 100 后，缓存仍可能超过 100MB，直到下次下载才收敛。
- 建议：onChange 时调用 AudioCache.autoTrimIfNeeded(settings: newSettings)，并在 CachePage 刷新 total。

### P2-3 paymentType 语义与 UI 都未完成

- KMP 注释写 vip/paid/free/空；AlbumNormalizer 只写 "vip" 或空串。
- BookCard 有 paymentType，但 AlbumView/其他 UI 没有展示。
- 建议：补 paid/free 三态映射；如果本轮不用，标 reserved 并从发布说明移除。

### P2-4 BookCard 的 narrator 与 author 可能重复

- AlbumNormalizer.author 的回退链含 nickname/anchorName/albumUserNickName；narrator 也含这些键。
- 对于只给 nickname 的源，两字段相同；AlbumView 已用 narrator != author 去重，显示层OK，但数据层会多存一份相同字符串。
- 建议：Normalizer 对 narrator 使用更专用的 key 优先（announcerName），找不到再回退；或在 BookCard 侧做一次归一。

### P2-5 记录中心出现两个入口

- MineView 新增“我的收藏/播放历史”，而 ShelfView 已有收藏/最近两个页签；同一个内容有两个入口。
- 不是功能错误，但用户会疑惑“书架和我的收藏有什么区别”。建议明确信息架构：ShelfView 保留快速切换，Mine 只做管理入口，或删掉其中一个。
- HistoryPage 目前最多展示 LocalStore.Recent 20 条，没有分页；如果作为正式记录页，需要补分页/清空策略。

### P2-6 新增逻辑没有 Swift 测试

- AudioCache 的下载分支、SourceSpeed 的冷却分支、BookCard 旧 JSON 解码都没有测试。
- 建议至少补：
  - BookCard 旧 JSON（不含新字段）decode + 新字段 decode 两个测试；
  - AudioCache 缓存命中/坏文件/超过上限的纯逻辑测试（可注入 URLSession/FileManager）；
  - SourceSpeed recordHealth→successRate/healthLabel 的纯函数测试（可注入 clock/UserDefaults）。

## 4. 既有调用兼容性

### 4.1 BookCard 调用点

现有调用点：
- ShelfView.swift:83
- MineView.swift:252
- MultiSourceSearch.swift:410
- Player.swift:757
- SharedBridge.swift:88/351
- LocalStore.swift:383

这些调用都使用旧参数或默认参数；新字段均为尾部默认值，源码级不会因新增参数编译失败。BookCard 的自定义 init(from:) 对四个新字段使用 decodeIfPresent，旧 DetailCache/LocalStore 数据可解码。

### 4.2 KMP framework

Book/Episode 新增字段会改变 Kotlin/Native 导出的 Objective-C/Swift header。1.5.43 Swift 必须用当前 shared 源码重新 link framework；不能拿 1.5.42 的旧 framework 配 1.5.43 的 Swift 源码，否则 b.narrator 等属性不存在，编译失败。本机没有 macOS/Xcode，iOS framework link 未运行；这是发布前必须由 CI macOS job 验证的阻塞项。

### 4.3 线程/ARC

- AudioCache.cacheEpisode 在 Task.detached 中执行，不阻塞主线程；NSLock 保护 inFlight；URLSession 是局部强引用，defer finishTasksAndInvalidate 正确。
- 但每个 cacheEpisode 各自创建 URLSession，多个不同集同时播放/重试时没有全局并发上限；建议用单一串行队列或共享 URLSession。
- SourceSpeed 的 healthTable/table 都受同一 NSLock 保护；recordHealth 在后台 Task 调用、health 在主线程调用，锁路径一致。
- BookCard/AlbumView 新增字段均为值类型 String，无额外 ARC 风险。

## 5. 验证记录

| 检查 | 结果 |
|---|---|
| ios/check-whitelist.sh | PASS：禁词 0 / import 合规 / Actual=5 / 后台音频在位 |
| git diff --check（Swift/KMP） | PASS（无空白错误） |
| shared jvmTest（现有结果） | 29 个测试类 / 238 tests / 0 failures / 0 errors；但属于 KMP 测试，不覆盖 Swift |
| Swift 编译 | 本机无 swiftc/xcodebuild，未执行；需 macOS CI archive-ipa |
| iOS framework link | 本机 Linux 无 Apple linker，未执行；需 CI macOS |

## 6. 建议发布结论

**建议状态：有条件通过（merge 可作为 1.5.43 候选，但不要直接对外发版）。**

先处理以下 P1 再签收：
1. 下载队列与播放器的同源连接互斥/延迟；
2. 明确“自动缓存”只缓存当前集还是预取后续集，并统一文案与实现；
3. frequency 实现或移除；
4. isCoolingDown 接入 start/dequeue，或把健康度文案降级为“排序参考”；
5. 决定 Episode 三字段是否本轮接入；若接入，补 EpisodeRow/DetailCache。

P2 可在 1.5.44 跟进：设置迁移、maxTotalMB 立即清理、paymentType 三态、记录中心去重、Swift 单测。

## 7. 复核结论一句话

本轮把“假缓存”从 1 字节探测升级为真实下载，方向正确且结构完整；但下载与播放抢同源连接、只缓存当前集、健康度不熔断、frequency 无消费者、Episode 字段断链，使 1.5.43 还不能按“缓存/健康度全面落地”对外宣称。完成上述 P1 后再发版。
