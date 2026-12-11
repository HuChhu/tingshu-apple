# 复查G · 交叉自查（体验侧）：三款 App 交互 / 页面结构对照与仍缺体验点

> 任务：task-94（lead 消息指定输出本文件；task-94 看板原描述另见 qa-recheck-selfaudit.md）
> 基线：工作区 2026-11-30 13:00 build196（ios/Tingshu.xcodeproj/project.pbxproj CURRENT_PROJECT_VERSION=196，MARKETING_VERSION=1.5.43）
> 性质：只读静态自查 + 三款 App 逆向资料对照；不改 Swift/KMP/工程文件；只写 docs/optimization。
> 三款参考资料：feiniao-ui-map.md、moyu-apk-analysis.md、wuyu-dynamic-ui-network.md、三份 gap 文档；当前 iOS 以 Views/*.swift 为准。
> 限制：本机无 macOS/Xcode/模拟器，无法真机截图；文中「PASS/可疑」均为静态证据，视觉项需 build196 真机复验。

## 0. 结论

**骨架已对齐，剩余问题集中在「入口、下载、记录、详情首屏、导航」五类。**

| 维度 | 结论 |
|---|---|
| 底部导航 | 与摸鱼同为 4 tab：首页 / 分类 / 书架 / 我的；飞鸟多一个「听推/记录」，唔语只有 2 tab。我们 4 tab 符合当前产品定位，不建议为追飞鸟再加 tab |
| 首页 | 3 列、容器 328、间距 16、3×2 卡、5 类分区（总榜/新书/猜你喜欢/口味）已对齐摸鱼；缺**首页搜索入口**与刷新后的「已是最新」反馈 |
| 分类 | 一级 tile 104×84/图标 56/间距 8×16 已对齐摸鱼；二级书单仍是 3 列 88 小卡，不是摸鱼 328×144 大横卡 |
| 书架/记录 | 搜索/收藏/最近三页签 + 搜索历史已具备；缺**批量编辑/清空**、**记录中心聚合**，且旧 FavoritesPage/HistoryPage 是死代码 |
| 详情 | 信息卡/简介展开/章节分页/收藏已有；缺**开始播放/继续播放主 CTA**、**加入书架文字入口**、**下载/更新目录** |
| 播放器 | 章节/定时/倍速/音量/片头尾/换源/收藏已覆盖；缺**下载/缓存本集**入口与缓存任务状态 |
| 我的/设置 | 听书统计、书源管理、缓存管理、播放设置、外观、日志已有；缺**下载管理**、**备份导出**，且播放设置/缓存存在重复入口 |
| 下载/缓存 | AudioCache 已真实落盘、默认 9 集预取、串行、坏缓存魔数清理；但 CachePage 只有「已缓存结果」，没有队列/进行中/失败/暂停，用户无法感知「正在缓存」 |
| 导航 | SettingsView、SourcesView 各自再包 NavigationStack，却被 MineView/ShelfView 的 NavigationStack push，存在双层导航/返回异常风险 |
| 深色/后台/锁屏 | 静态 PASS：自适应主题、播放页强制深色、UIBackgroundModes=audio、MPRemoteCommandCenter/NowPlayingInfo 均已实现 |

## 1. 三款 App 的页面结构对照

| 页面/交互 | 飞鸟 2.2612 | 摸鱼 1.29 | 唔语 1.3.14 | 我们当前（build196） |
|---|---|---|---|---|
| 底部导航 | 4 tab：首页 / 听推 / 记录 / 账号 | 4 tab：主页 / 分类 / 书架 / 我的 | 2 tab：书架 / 我的 | 4 tab：首页 / 分类 / 书架 / 我的 |
| 首页顶部 | 搜索框「搜书名/主播」+ 推荐入口 + 工具入口（收音机/百度网盘/本地音乐/本地看书/小工具） | 顶部搜索入口 + 5 个固定区块（最近收听/总榜/新书精选/热血男频/甜蜜女频） | 书架顶部搜索条（支持搜书/分类/演播者） | 发现页只有推荐偏好/换一批两个按钮，**没有搜索入口**；无工具入口 |
| 分类 | ——（听推频道为主） | 4 页签（男生/女生/相声评书/畅销书）+ 3 列图标网格 + 二级大横卡 | 无独立分类页 | 源 chips（仅多源时）+ 3 列图标网格 + 二级 3 列 88 小卡 + 子标签 chips + 排序 |
| 记录/书架 | 记录 tab：历史/收藏/收音机/听书/看书/连载/完结/全部；账号页有下载管理/缓存管理/资源管理 | 书架 tab（我的书架）；主页最近收听 hero | 书架页编辑/单本删除/清空；我的→播放记录（管理、进度） | 书架 3 页签（搜索/收藏/最近）；收藏/最近左滑删除；**无编辑/清空**；无独立记录 tab |
| 详情 | 更新目录、下载、简介、正序/倒序、选集(4103) | 大横卡详情（gap 文档：二级书单 328×144） | 添加至书架、评分/播放/收藏、开始播放、选集 | 收藏心形、信息卡、简介更多、节目列表分页；**无开始播放 CTA、无下载、无更新目录** |
| 播放器 | 选集/下载/收藏/定时/倍速/上下集/进度 | 章节列表/定时/倍速/音量/设置/收藏；进度条；15s 快进快退 | 每日抽奖/定时/列表/倍速/片头尾；15s 快进快退 | 章节/定时/倍速/音量/片头尾/换源/收藏；无下载；无每日抽奖（不适用） |
| 我的/设置 | 令牌、听书时长、下载管理、缓存管理、资源管理、背景颜色、软件设置、说明、检查更新、更新日志 | 我的（gap 文档未展开） | 抽奖、设置、累计听书、播放记录、用户中心、官方发布、检查更新 | 听书统计、书源管理、缓存管理、播放设置、外观配色、运行日志；无下载管理/更新日志/关于入口 |
| 批量/换机 | 下载删除开关、缓存空间、追更数量；KeyVo/FileVo 全量状态 | 每源缓存快照；cloud bookmarks（自有后端） | 书架编辑/清空；本地 prefs，无云同步 | 仅左滑单删；无批量/清空/导出；无云同步 |

## 2. 仍缺体验点（按优先级）

### G-01 P1：首页没有搜索入口（三款 App 都有）

**现象**：HomeView.swift 的 toolbar 只有「推荐偏好」「换一批」两个按钮（HomeView.swift:53-68），首页没有搜索框/搜索按钮；用户必须切到「书架」tab 才能用 .searchable。

**对照**：飞鸟首页顶部搜索「搜书名/主播」；摸鱼首页顶部有搜索入口；唔语书架顶部搜索条。三款都把「找书」放在第一屏。

**建议**：HomeView 右上角加 magnifyingglass 按钮 → TabRouter.switchTab(2) 并在 ShelfView 自动聚焦搜索框；或在首页顶部放一个不可编辑的搜索条（点击跳书架搜索）。成本 0.5–1 天，不影响现有搜索状态机。

### G-02 P1：详情页没有「开始播放 / 继续播放」主 CTA，收藏只有心形

**现象**：AlbumView 打开后直接是 List + albumHeader +「节目列表」（AlbumView.swift:155-198），没有首屏主按钮；用户只能点某一集开始。toolbar 只有心形收藏（AlbumView.swift:202-231），没有「加入书架」文字。

**对照**：唔语详情有「开始播放」「选集」「添加至书架」；飞鸟详情有更新目录/下载/简介/正序倒序/选集。我们比它们少「下一步做什么」的明确引导，新用户会犹豫「点哪里开始听」。

**建议**：在 albumHeader 底部加两枚主按钮：继续播放（第 N 集，读 LocalStore 进度，无进度则第 1 集）+ 加入书架（复用收藏，图标改 books.vertical.badge.plus）；下载/更新目录放「更多」菜单。成本 0.5–1 天。

### G-03 P1：缓存有「结果」，没有「下载任务中心」

**现象**：CachePage（MineView.swift:354-438）只有总览/按专辑已缓存大小/自动缓存设置/清除；AudioCache.cacheEpisode 是后台异步（AudioCache.swift:234-293），但 UI 没有「正在缓存 / 等待中 / 失败 / 暂停 / 进度」。用户点播放后不知道缓存是否真的在下载；弱网失败也只能看运行日志。飞鸟有独立「下载管理」，支持每本缓存后续 9 集、缓存空间、听完删除；我们的设置项齐了但任务不可见。

**建议**：CachePage 增加「正在缓存」section：从 AudioCache 暴露 inFlight/队列快照（bookUrl/trackId/状态/字节），行内显示进度或「等待/失败重试」；或在详情页/播放器加「缓存本集/本专辑」按钮并显示转圈。不要新增第二套下载器，复用现有 AudioCache.cacheEpisode 与 downloadGate。

### G-04 P1：SettingsView / SourcesView 的 NavigationStack 嵌套，导航与返回有结构风险

**现象**：
- MineView 自己用 NavigationStack（MineView.swift:19），账户卡 NavigationLink { SettingsView() }（MineView.swift:24-25）；SettingsView 内部又包 NavigationStack（SettingsView.swift:23），且有自己的 .navigationTitle("设置")（:144）。
- MineView 的「书源管理」NavigationLink { SourcesView() }（MineView.swift:63-65）；SourcesView 内部也包 NavigationStack（SourcesView.swift:35）。
- ShelfView 的「去源管理」同样 push SourcesView（ShelfView.swift:255），ShelfView 自身也有 NavigationStack（ShelfView.swift:36）。

**影响**：被 push 的页面再自带导航栈，iPhone 上可能出现双层导航栏、返回按钮位置异常、push 动画卡顿；这是体验侧「用户可能再碰到」的典型坑。

**建议**：SettingsView/SourcesView 去掉内部 NavigationStack，只保留 List + .navigationTitle，由调用方导航栈负责；若某个页面要从 sheet 独立打开，再在 sheet 外层包一层。

### G-05 P2：书架收藏/最近没有编辑模式、批量删除、清空

**现象**：ShelfView 的收藏/最近只支持左滑单条删除（ShelfView.swift:83-115 等），没有「编辑/完成/清空」；最近记录最多 20 条（LocalStore.swift:92 maxRecent = 20），没有历史全量页。

**对照**：唔语书架有编辑模式、单本删除、清空书架；飞鸟记录页有历史/收藏/连载/完结/全部 + 管理。我们的「我的收藏/播放历史」页面只剩死代码（MineView.swift:241-338，无任何引用），与现有 ShelfView 重复，说明信息架构没有收口。

**建议**：ShelfView 收藏/最近加 EditButton（多选删除、清空需二次确认）；把 HistoryPage/FavoritesPage 死代码删除或在 Mine 里作为「记录中心」入口二选一。注意 removeRecent/clearRecent 已在 LocalStore 有实现（LocalStore.swift:477-489），只做 UI 接线即可。

### G-06 P2：设置入口重复（播放设置/缓存）

**现象**：MineView 首屏有「播放设置」→ PlaybackSettingsPage（MineView.swift:82-85）和「缓存管理」→ CachePage（MineView.swift:68-74）；同时 SettingsView 内又有「播放设置」Section（SettingsView.swift:84-109）与「缓存」Section（SettingsView.swift:111-123）。用户从「我的→账号卡→设置」和「我的→播放设置/缓存管理」能看到同一组设置。

**建议**：SettingsView 只保留账号/风控/关于；播放设置与缓存统一走 Mine 的两个独立入口，或反过来把 SettingsView 改为「账号与通用」并删掉重复 Section。信息架构先定性，再做视觉。

### G-07 P2：跨源同作品/多版本没有在 UI 呈现

**现象**：KMP 已有 CrossSourceDedup.groupByWork / BookGroup.editions（CrossSourceDedup.kt:59-78），AggregateSearch.Aggregated.workGroups 也返回分组（AggregateSearch.kt:55/125）；但 Swift 侧 MultiSourceSearch 只按源分组展示（source-group），全仓没有 workGroups/BookGroup 的 Swift 使用点（grep 仅 KMP test）。用户在同一关键词下会在多个源看到同一本书，但没有「其他版本/换源」聚合入口。

**建议**：搜索页在「按源分组」之外增加一个「同作品合并」视图开关，或结果行显示「N 个版本」按钮；点击弹出 editions 列表并复用详情换源逻辑。先在 P2 做只读展示，不自动合并隐藏。

### G-08 P2：详情/设置缺少「下载/缓存本专辑」入口

**现象**：AlbumView/PlayerView 都没有下载按钮；CachePage 自动缓存只有开关。飞鸟详情有「下载」，播放器有下载；唔语有下载进度记录但无独立页；我们目前只能依赖自动缓存「下一集」。

**建议**：与 G-03 合并：详情页右上「更多」菜单加「缓存本专辑（前 N 集）」，播放器章节行加缓存状态；先不做独立下载队列页面，避免 UI 膨胀。

### G-09 P2：分类二级书单仍是 3 列小卡，不是摸鱼大横卡

**现象**：BrowseView 的二级书单使用 GridPosterCard 3 列固定 88 宽（BrowseView 注释与 gap 文档均提到）；摸鱼二级书单是 328×144 大横卡（封面 90×120、标题 18–20sp、作者/播放量 14sp）。当前对信息密度友好，但对「选集/演播/简介」显示少。

**建议**：如果产品偏好「列表可读性」，保留 3 列；如果要追摸鱼，改成单列大横卡（封面 90×120 + 标题/演播/播放量 + 集数），只在 CategoryPage 二级书单使用。成本 1 天，属视觉项，不阻塞功能。

### G-10 P2：备份/恢复/换机迁移缺失

**现象**：LocalStore 只有 progress/favorites/recent/albumPlayback/playPrefs（LocalStore.swift 关键区）；全仓无 export/import、无分享备份、无 iCloud/CloudKit。飞鸟有 KeyVo/FileVo 全量状态，唔语有书架/进度本地持久化，摸鱼有 cloud bookmarks；用户换机/重装会丢收藏、进度、搜索历史、听书统计。

**建议**：先做「设置→备份与恢复」：导出 JSON（favorites/recent/progress/searchHistory/listeningStats/playPrefs）通过 ShareLink 分享，导入时校验版本并合并（不覆盖较新进度）。成本 1–2 天，纯本地，无后端。

### G-11 P2：首页刷新没有「已是最新」/防重复刷新反馈

**现象**：HomeView .refreshable 直接 model.reload()；若总榜只有 1 个榜且 6 本、无偏好/无历史时，seed 变化可能返回同一批书（visual-build194.md 已记录边界）；用户会觉得「下拉没反应」。HomeSectionsModel.reload() 也没有 loading 防抖（discover-shelf-build195 D2）。

**建议**：reload() 入口加 if loading return；刷新后对比 section 首卡 id，若未变化显示轻量「已是最新」toast/Snackbar；比强行换数据更诚实。

### G-12 P3：我的页缺「关于/版本/更新日志/意见反馈」

**现象**：MineView 只有听书统计/内容与服务/偏好/支持（运行日志）；无关于、版本号、更新日志、意见反馈。飞鸟账号页有软件说明/检查更新/更新日志/联系客服；唔语有官方发布/检查更新。

**建议**：Mine 底部加「关于」一行（版本、构建号、开源致谢、反馈邮箱），更新日志放二级页；不引入账号体系。P3，发布前可做。

### G-13 P3：首页工具入口（收音机/本地音乐/本地看书/网盘）不移植

**现象**：飞鸟首页有收音机/百度网盘/本地音乐/本地看书/小工具；我们只有在线听书推荐。这些是飞鸟的「多内容入口」，不属于当前产品范围（在线多源听书 + 本地导入尚未做）。

**建议**：不照搬。若后续做本地文件导入，可单开「本地」入口，不要和在线推荐混排；当前保持单目标更清晰。

## 3. 已对齐 / 已完成的体验点（避免误报）

| 项 | 证据 |
|---|---|
| 首页 3 列/328 容器/16 间距/3×2 卡 | HomeView gridColumns / .frame(maxWidth: 328) / SectionPosterCard；与摸鱼一致 |
| 首页 5 类分区 | HomeSectionsModel slots = ranks/newBooks/guess/taste；taste 可多块，实际 4–6 块 |
| 分类一级图标网格 | CategoryTiles 104×84、图标 56、横 8/纵 16、328 容器 |
| 搜索历史 | ShelfView「最近搜索」chips，LocalStore searchHistory.v1，支持单删/清空 |
| 听书统计 | MineView → ListeningStatsPage，Player.recordListeningTick 按真实媒体时间累计 |
| 播放器能力 | 章节列表（可刷新/正倒序）、定时（按时长/按章）、倍速、音量、跳过片头尾、换源、收藏 |
| 缓存真实落盘 | AudioCache.cacheEpisode URLSession download + 魔数校验 + 临时文件 + trimBook/autoTrim；Player.cacheInBackground 默认预取 9 集 |
| 后台/锁屏 | Info.plist UIBackgroundModes audio；BackgroundSession category .playback + 打断/拔出恢复；Player MPRemoteCommandCenter + NowPlayingInfo |
| 深色模式 | AppTheme 四套自适应色 + Player 强制深色；非播放页未发现固定白底/黑字硬编码 |

## 4. 建议顺序

1. **P1（发布前/下一 build）**：G-04 嵌套导航（结构错误）→ G-01 首页搜索 → G-02 详情主 CTA → G-03 下载任务可见性。
2. **P2（1.5.44）**：G-05 书架编辑/清空 → G-06 设置去重 → G-07 跨源 editions → G-10 备份恢复 → G-11 刷新反馈。
3. **P3（有余力/产品确认）**：G-08 详情下载入口（与 G-03 合并）→ G-09 二级大横卡 → G-12 关于页；G-13 不移植。

## 5. 验证边界

- 本文是静态代码 + 逆向资料复核，不替代 build196 真机截图；所有「可疑」需在 macOS CI/真机复验。
- 旧 FavoritesPage/HistoryPage 是死代码（grep 无引用），不代表当前用户有重复入口；但代码维护上应删除或启用。
- SettingsView/SourcesView 的嵌套 NavigationStack 是静态结构问题；运行时表现可能是双导航栏或返回异常，需真机确认。
- 三款 App 的页面结构只作为参考，不照搬其账号/广告/抽奖/网盘/工具入口。
