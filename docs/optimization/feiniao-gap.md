# 飞鸟听书 2.2612 → iOS 1.5.42 差距分析

> 任务：task-73
> 目标：从飞鸟 2.2612 逆向产物中提取可复用精华，逐项对照 shared/ 与 ios/ios-shell 当前能力，给出影响/成本/风险评分和建议优先级。
> 性质：只读分析；不改 shared、ios 或任何 App 数据；只写 docs/optimization/。
> 参考：feiniao-plugin-analysis.md、feiniao-data-model.md、feiniao-ui-map.md、feiniao-network.md、feiniao-aesutil-final.md；cross-model.md 仅作为相邻的数据模型设计输入，不重复其全文。

## 0. 结论先行

1. **当前 iOS 的核心链路是完整的**：多源搜索、详情分页、播放地址解析、AVQueuePlayer 后台播放、锁屏控制、睡眠定时、倍速、跳过片头尾、详情缓存、封面缓存和 Ximalaya 风控签名都已存在；飞鸟的大部分“听书主干”在 iOS 已经有对应实现。
2. **最大的真实差距不是“书源数量”，而是四类能力**：
   - **离线缓存名不副实**：AudioCache 有完整的缓存目录/设置/清理 UI，但 Player.cacheInBackground 只做 1 字节 Range 预检，实际不写文件；CachePage 却告诉用户“会把接下来几集存到本机”。这是功能缺口，不只是优化项。
   - **书源矩阵“有数量、缺质量”**：iOS 实际是 5 个原生源 + 32 个模板站（SourceRegistry 注释仍写 26 个模板站），但默认只启用 5 个原生源；模板站 10–60 秒、失败/存活未知，飞鸟的 22 个 ting 服务、30 个 kan 阅读源并未按服务级适配。
   - **数据字段不完整**：iOS 的 Book/Episode 缺少飞鸟的 VIP 标记、连载/最新章节、pageNo/orderNo、播放地址多码率等字段，导致卡片、追更、选集和换源能力受限。
   - **产品外围能力缺失**：TTS/AI 朗读、听书统计、下载管理器、收藏/历史备份、书签、首页工具入口（收音机/本地音乐/本地看书/网盘）在 iOS 没有对应实现。

3. **优先级判断**：先修“假缓存”和缓存设置（P0，1–3 天），再做源健康度、跨源去重、字段补齐、统计/备份（P1，1–2 周）；20+ 书源适配、每源签名、TTS、下载管理器属于 P2 战略项（2–4 周），不要在 P0 阶段同时铺开。
4. **重要产品/合规前提**：当前 iOS 实际已有 32 个第三方模板站，这与 docs/苹果化-最终方案v1.4.md 的“聚合小站功能不带”旧红线不一致。扩书源前必须先明确当前产品口径；飞鸟的源码、密钥、Cookie、硬编码 token 不应直接复制，只应复用行为/字段/协议思想并做 clean-room 重建。

## 1. 审计基线

### 1.1 飞鸟 2.2612 可复用资产

| 资产 | 飞鸟事实 | 可复用价值 |
|---|---|---|
| 业务插件 | 33.19out.jar：110 类 / 922 方法 / 180 字段 / 5,191 字符串 | 书源服务接口、请求/响应模型、错误文案 |
| 听书源矩阵 | cn.ms.wai.ting.* 共 22 个 Service：酷我、喜马、懒人 3 个、番茄、听友、蜻蜓、酷狗、博看、书音、阅听吧、听书网 3 个、主播/收音机、百度网盘、三毛等 | 20+ 书源的 search/detail/chapter/play 语义 |
| 阅读源矩阵 | cn.ms.wai.kan.* 约 30 个阅读/看书 Service | 看书 + TTS 的上游文本能力 |
| 数据模型 | KeyVo 32 项、FileVo 12 行、ZhuanJiVo 24 行/467 章、SouSuoVo 6 行；core+albumId+trackId；pageNo/orderNo/durationStr/playPath | 分页缓存、历史/收藏/进度、字段映射 |
| 缓存/下载 | 10 个本地音频文件 97.39MB；每本缓存后续 9 集、缓存空间 200MB、听完自动删除 | 缓存策略、下载管理、离线体验 |
| UI | 首页/听推/记录/账号 4 tab；首页工具入口；详情下载/选集；播放器收藏/定时/倍速/上下集；听书时长/背景色 | 信息架构、详情页操作、设置项 |
| 风控/签名 | AESUtils、AesUtil3Des/Base3/Base64、Tingyou XChaCha20-Poly1305、ABogus SM3+RC4、FanQieFont、PTCMS Cookie/headerMap | 每源签名/解密适配层、源级请求头策略 |
| 用户/统计 | sysUserStr 56 字段、infoac 56 字段；stscTimeJinRi/stscTimeZong；tingXxlClickCiShu | 账号/权益、听书统计、点击计数 |

### 1.2 iOS 1.5.42 当前能力

| 能力 | 当前实现 | 结论 |
|---|---|---|
| 多源搜索 | MultiSourceSearch：所有启用源并发，结果按源分组，支持筛选/折叠/分源加载更多 | 强，保留 |
| 源管理 | SourcesView + SourceSettings：启用多个源、主页源单选、原生/模板/登录分类 | 强，保留 |
| 搜索/详情字段 | BookCard：bookUrl/title/author/coverUrl/albumId/trackCount/playCount/isFinished/intro/sourceId；EpisodeRow：title/trackId/index/durationMs/coverUrl/url/playable/hint | 主干够用，扩展字段缺 |
| 详情 | AlbumView：全量章节、分页、加载更多、不可播提示、收藏、封面回填 | 强，保留 |
| 详情缓存 | DetailCache：40 本/5000 集/10 分钟过期/内存 LRU/预取 | 强，保留 |
| 播放 | AVQueuePlayer：后台/锁屏、远程控制、倍速、睡眠定时、片头片尾、倒序、音量、打断恢复、自动连播 | 强，保留 |
| 音频缓存 | AudioCache：目录/设置/LRU/按专辑统计/清空 UI 都有；但实际无下载写入，见 2.2 | 名义存在，实际缺口 |
| 封面/网络缓存 | URLCache 64MB 内存 + 512MB 磁盘；CoverImage 有请求去重/失败退避 | 强，保留 |
| 下载管理 | 无独立下载队列/暂停恢复/离线任务；CachePage 明确是“缓存管理（原下载管理占位页）” | 缺 |
| TTS/看书 | 无 AVSpeechSynthesizer、无阅读器文本管线 | 缺 |
| 听书统计 | 无每日/累计时长、无统计卡片 | 缺 |
| 收藏/历史/进度 | LocalStore：favorites/recent/progress + 专辑级播放偏好；HistoryPage 实际未挂入口 | 基本有，外围缺 |
| 风控/签名 | XmSignEngine（MD5/HMAC-SHA1）、RequestThrottle 1rps、WebSearchBudget 3 次/30 秒、VerificationRecovery | Ximalaya 强；第三方源缺 |
| 源健康度 | SourceSpeed 只记录上次耗时；无成功率/失败率/熔断/自动降级 | 部分 |
| 跨源去重 | AggregateSearch.mergeDedup 仅 sourceId+albumId/url 同源去重；MultiSourceSearch 按源分组展示，无跨源 work/edition 合并 | 缺 |
| UI 骨架 | 4 tab：首页/分类/书架/我的；底部中间播放键；主题/玻璃 | 与飞鸟 4 tab 结构不同但可用 |
| 详情/播放器下载入口 | AlbumView 无下载按钮；PlayerView 无下载按钮 | 缺 |

## 2. 关键差距证据

### 2.1 书源矩阵：数量够，质量/覆盖不够

- iOS 实际模板站：TemplateSites.all 有 32 个 SiteConfig（AiNaiCha、AiSongLi、DengDeng、DndQ888、EBiaoYan、EShengDa、GuShiYa、HongMuJie、IHongHai、ILeHao、InetOver、KMBas、MalaXiu、MiMiTing、Music189、PicFxApp、Qmtsw、TianXiaTingShu、Ting78、Ting85、Ting954、TingDaDa、TingShuW、TingWorld、YiTingShu、Aj006、Jiongzei、Leting8、Yuetingba、Ting15、VBUS、Ytysxs）。SourceRegistry 的类注释仍写“26 个模板站”，是旧注释，不是实际数量。
- iOS 原生源：ximalaya、kuwo、bilibili、qingting、netease，共 5 个；SourceSettings.defaultEnabled 默认只启用这 5 个，32 个模板站默认关闭。
- 飞鸟听书源：22 个 cn.ms.wai.ting.* 服务，覆盖酷我、喜马、懒人三套、番茄、听友、蜻蜓、酷狗、博看、书音、阅听吧、听书网三套、主播/收音机、百度网盘、三毛等；与 iOS 直接重叠的只有酷我、喜马、蜻蜓等少数。
- 结论：iOS 缺的不是“再加 20 个域名”，而是：
  1. 对飞鸟高价值源做服务级适配（懒人、番茄、听友、酷狗、博看、书音、三毛、听书网）；
  2. 模板站存活/延迟/成功率评估，避免“32 个都开着但多数 10–60 秒无结果”；
  3. 默认源预设（快速源默认，慢源手动开启），而不是只按 kind 区分快慢。

### 2.2 音频缓存是“假缓存”

这是本次审计最重要的功能性发现。

- AudioCache.swift 定义了缓存目录、Settings（autoCacheNext/maxEpisodesPerBook/frequency/wifiOnly/maxTotalMB）、cachedFile/playableCachedFile/listDirs/clearAll，看起来完整。
- Player.swift 的 cacheInBackground 注释明确写：“以前是 URLSession.shared.download(for:) 整集下载……现在只做标头预检：一个 HTTP HEAD（不支持就 GET Range: bytes=0-0），判 2xx + Content-Type 是音频。不占音频带宽……真正落盘交给以后接 AVAudioSession 后台下载时再开”。
- 全仓没有任何 AudioCache 文件写入点：Search 范围只有 AudioCache.cachedFile 的读取和 cacheInBackground 的 Range 探测；没有 URLSessionDownloadTask、没有 write(to: AudioCache.file)、没有 ensureDir 调用。
- 因此 CachePage 的文案“播放时开启自动缓存会把接下来几集存到本机”与实际行为不一致；AudioCache 列表在有历史文件时能显示，但当前版本不会新增文件，离线播放没有保障。
- 影响：用户最常抱怨的“离线听/地铁听/省流”直接失效；这不是性能优化，是 P0 功能修复。

### 2.3 数据/字段差距

iOS Contract.kt 当前字段：

- Book：sourceId/bookUrl/title/author/coverUrl/intro/albumId/trackCount/playCount/isFinished。
- Episode：title/url/trackId/index/durationMs/coverUrl/playable/hint。

飞鸟数据模型中的可用增量：

| 飞鸟字段 | 语义 | iOS 现状 | 建议 |
|---|---|---|---|
| biaoJi | 会员/免费标记 | 无 | Book 增加 vipFlag 或 isVip（Boolean?） |
| isSerial | 是否连载 | 只有 isFinished | 增加 isSerial 或反推 |
| xinZhangJie | 最新章节/更新提示 | 无 | 增加 latestChapterText |
| maxPageId/pageNo/paiXu/fangFa | 分页/排序方式 | 仅 trackCount 推导 | 增加 pageMode/maxPageId/order 可选字段 |
| webViewNrFlag | 需 WebView/原生阅读 | 无 | 增加 needsWebView 或阅读器入口 |
| beiYong6 | 备用业务字段 | 无 | 不进入主模型，保留 rawExtra |
| playPathAacv164/224 | 两档 AAC 播放地址 | Ximalaya extractor 会选一个，但不进 Contract | Episode 增加 qualityOptions 或 alternativeUrls |
| pageNo/orderNo | 章节页号/序号 | index 可近似，pageNo 无 | Episode 增加 sourcePageNo/orderNo |
| beiYong1 | XA 条目 bool | 无 | 可映射为 vip/试听标记 |

建议全部作为“有默认值的尾部字段”追加，不删除/不改名；Swift 端用 decodeIfPresent 兜底，避免破坏旧缓存和 K/N 桥接。

### 2.4 UI/信息架构差距

- 飞鸟：首页（搜索 + 推荐入口 + 收音机/百度网盘/本地音乐/本地看书/小工具）、听推（频道 + 推荐流）、记录（历史/收藏/收音机/听书/看书/连载/完结）、账号（令牌/听书时长/下载/缓存/资源/更新）。
- iOS：首页（发现/推荐分区）、分类、书架（搜索/收藏/最近）、我的（账号/源管理/缓存/设置/外观/日志）。
- 已有优势：iOS 的详情/播放/源管理比飞鸟的对应页面更现代；底部中间播放键、锁屏、播放设置、详情缓存做得比飞鸟完整。
- 主要差距：
  1. 没有“听推”式频道/推荐中心；HomeSections 是官方推荐分区，DiscoverFeed 是旧兜底，两者没有统一成飞鸟的“频道 + 推荐流”。
  2. 没有一级“记录”入口；HistoryPage 和 FavoritesPage 已存在但没有 NavigationLink 可达（ShelfView 自己实现了收藏/最近页签，HistoryPage 是死页面）。
  3. 没有下载管理入口；CachePage 是缓存管理，不是下载任务管理。
  4. 没有听书统计/每日累计。
  5. 没有 TTS/AI 朗读入口；飞鸟有看书 + AI 朗读。
  6. 没有首页工具入口（收音机/本地音乐/本地看书/百度网盘等）；这些是飞鸟的产品广度，不一定要全部搬。

### 2.5 风控/签名差距

- iOS 已有 XmSignEngine（MD5+HAMC-SHA1）、按源 RequestThrottle、WebSearchBudget、VerificationRecovery、ErrorClassifier；Ximalaya 链路足够强。
- 飞鸟插件把每个源的请求特征拆成服务级实现：AESUtils/AesUtil3Des/AesUtilBase3/AesUtilBase64；听友的 XChaCha20-Poly1305；番茄 ABogus（SM3+RC4+自定义 Base64）；FanQieFont 字体混淆；PTCMS cookie/headerMap。
- iOS TemplateTingSite 只有通用 HTML/JSON/正则抓取和简单 headers，没有 per-source RequestSigner/ResponseDecoder；当前 32 个模板站遇到加密接口只能靠 WebView 或失败。
- 结论：要把飞鸟的 20+ 源矩阵真正落地，必须先做“源适配器 + 签名/解密钩子”这一层；否则只是增加 URL 配置，不增加可用源。

### 2.6 性能/健康度差距

- iOS 强项：DetailCache 40 本/5000 集/10 分钟；URLCache 64MB+512MB；每源独立 RequestThrottle；模板站按 SourceSpeed 排序、600ms 间隔起跑；首页和详情有预取。
- 缺口：SourceSpeed 只记录“上次耗时”，没有 successRate/failureRate/consecutiveFailures/cooldown；MultiSourceSearch 没有“源健康度”展示，也没有把 DEGRADED 源自动排后/熔断。
- 当前 32 个模板站若全部启用，最慢起跑等待约 21.6 秒（每个 600ms），再叠加每源 9 秒硬超时；飞鸟的 20+ 源矩阵如果没有源级质量分层，用户会感知为“搜一次等很久”。
- 建议把源健康度做成独立小模块（类似 cross-model.md 的 SourceHealth 定义），先记录、再展示、最后才做自动熔断，避免一开始就复杂化。

## 3. 候选优化项与评分

评分口径：Impact 1–5（用户价值/覆盖范围，5=核心体验）；Cost 1–5（工程/联调/上线成本，5=>2 周）；Risk 1–5（合规/审核/回归/维护风险，5=高）。优先级分 P = 2*Impact - Cost - Risk，分数越高越先做。
分级：P0 为 P>=4 且 Cost<=2；P1 为 P>=2；P2 为 -1<=P<2；P3 为 P<=-2。

| ID | 候选优化项 | 维度 | I | C | R | P | 优先级 |
|---|---|---|---:|---:|---:|---:|---|
| G1 | 修复自动缓存真正落盘：下载/原子写/音频校验/失败清理 | 数据/缓存 | 5 | 2 | 2 | 6 | P0 |
| G2 | 缓存设置对齐飞鸟：默认 9 集/200MB，暴露 WiFi/频率/听完自动删除 | 数据/缓存 | 3 | 1 | 1 | 4 | P0 |
| G3 | 源健康度：成功率/延迟/连续失败/熔断 + 源列表健康徽标 | 书源/性能 | 3 | 2 | 1 | 3 | P1 |
| G4 | 跨源同作品/版本去重与可解释排序（workKey/editionKey） | 搜索/数据 | 4 | 3 | 2 | 3 | P1 |
| G5 | Episode/Book 字段补齐：VIP/连载/最新章节/pageNo/orderNo/多码率 | 接口/数据 | 3 | 2 | 1 | 3 | P1 |
| G6 | 听书统计：今日/累计/连续天数 + 记录页展示 | 数据/UI | 3 | 2 | 1 | 3 | P1 |
| G7 | 收藏/历史/进度导出导入（JSON 文件分享/恢复） | 数据 | 3 | 2 | 2 | 2 | P1 |
| G8 | 记录中心：历史/收藏/最近统一入口；清理不可达的 HistoryPage/FavoritesPage | UI | 3 | 2 | 2 | 2 | P1 |
| G9 | 搜索历史/结果缓存（对应飞鸟 SouSuoVo），冷启动回填 | 数据/缓存 | 2 | 1 | 1 | 2 | P1 |
| G10 | 完整下载管理器：选集/队列/暂停恢复/存储上限/自动删除 | 数据/下载 | 4 | 4 | 3 | 1 | P2 |
| G11 | 精选 6–8 个飞鸟高价值听书源适配（懒人/番茄/听友/酷狗/博看/书音/三毛/听书网） | 书源 | 4 | 5 | 4 | -1 | P2 |
| G12 | 每源签名/解密适配层：XChaCha20-Poly1305/ABogus/AES/3DES/字体映射 | 书源/风控 | 4 | 5 | 4 | -1 | P2 |
| G13 | TTS/AI 朗读：AVSpeechSynthesizer + 文本清洗/分段 | 能力/UI | 4 | 4 | 3 | 1 | P2 |
| G14 | 首页工具入口：收音机/本地音乐/本地看书/网盘（先做入口，不先做全功能） | UI | 3 | 4 | 3 | -1 | P2 |
| G15 | 书签：按集/时间点标记、列表、跳转 | UI/数据 | 2 | 2 | 1 | 1 | P2 |
| G16 | 账号/跨设备同步：飞鸟 token/账号体系 | 数据/账号 | 2 | 4 | 3 | -3 | P3 |

补充：G11 与 G12 是依赖关系，G12 先行；G10 是 G1 的产品化延伸，不要用 G10 替代 G1 的紧急修复。

## 4. 建议路线图

### P0（1–3 天，先做）

1. **G1 修复 AudioCache 真实写入**
   - 在 Player.cacheInBackground 中用 URLSessionDownloadTask 或 data(for:) 下载完整音频到临时文件；用 AudioCache.file(bookUrl:trackId:) 最终路径；校验 looksLikeAudio 后原子 move；失败删除临时文件。
   - 保留现有“不与主播放抢连接”的原则：限制并发 1、使用后台 URLSession、缓存任务延迟到播放稳定后启动。
   - 验收：播放 3 集后 CachePage 出现文件；飞行模式可播放下一集；损坏文件不会命中（playableCachedFile 逻辑保留）。
2. **G2 缓存设置对齐**
   - CachePage 暴露 maxTotalMB/wifiOnly/frequency/autoDeleteAfterListen；默认 maxEpisodesPerBook=9、maxTotalMB=200，与飞鸟设置页一致。
   - 在播放完成/切换集时调用 AudioCache.autoTrimIfNeeded；AudioCache.Settings 已支持这些字段，主要是 UI 和调用点。

### P1（1–2 周）

1. **G3 源健康度**：先做 SourceHealthStore（successRate、lastMs、consecutiveFailures、cooldownUntil），SourceSpeed 保留为延迟估计；SourcesView 显示健康徽标；MultiSourceSearch 对 DEGRADED 源排后，但用户手动选择仍可请求。
2. **G4 跨源去重/排序**：按 cross-model.md 的 workKey/editionKey 规范做兼容层；先做 title+author 规范化与同源去重，跨源只合并“作者精确相同”的候选，避免误合并；UI 显示“换源”而不是隐藏。
3. **G5 字段补齐**：给 Contract.Book/Episode 追加有默认值的可选字段；Swift 使用 decodeIfPresent；先从 AlbumView 的 VIP/连载/最新章节/多码率展示开始。
4. **G6 统计**：LocalStore 新增 ListeningStats（每日秒数、累计秒数、最后日期），Player 每 5 秒进度写回时累加“真正播放”的秒数；MineView 增加统计卡。
5. **G7 备份**：导出 {favorites, recent, progress, playPrefs} JSON；用系统分享面板选择保存位置；导入时做版本号+去重，不覆盖比本地更新的记录。
6. **G8 记录中心**：将不可达的 HistoryPage/FavoritesPage 接入“记录”入口，或合并进 ShelfView；清理死代码，避免两个真源。
7. **G9 搜索缓存**：保存最近搜索关键词/结果摘要（对应 SouSuoVo），只做本地回填，不缓存过期音频地址。

### P2（2–4 周，战略项）

1. **G12 签名/解密适配层**：定义 SourceRequestBuilder/RequestSigner/ResponseDecoder 接口；先支持听友 XChaCha20-Poly1305、番茄 ABogus、AESUtils 三类，所有密钥走配置/安全存储，不硬编码在源码。
2. **G11 精选书源**：只选 6–8 个高价值听书源做 smoke 验证，不追求 22 个全接；先懒人、番茄、听友、酷狗、博看、书音、三毛、听书网。每源必须有 search/detail/chapter/audio 四动作验收。
3. **G10 下载管理器**：在 G1 基础上增加选集、队列、暂停恢复、进度显示、WiFi-only、自动删除；iOS 后台下载要单独评估 App 生命周期与存储上限。
4. **G13 TTS/AI 朗读**：先做 AVSpeechSynthesizer 的“本地朗读当前章节文本”最小闭环；文本来自阅读源，音频会话与现有 Player 互斥切换；不要与后台播放同时占音频会话。
5. **G14 首页工具入口 / G15 书签**：前者做入口和路由占位，不先搬全部功能；后者复用 LocalStore 增加 Bookmark 表。

### P3（暂缓）

- **G16 账号/跨设备同步**：当前 iOS 是自用/单机路线，Ximalaya Cookie 已足够；飞鸟 token/账号体系需要服务端和隐私设计，回报低、风险高，暂不进入路线图。

## 5. 不建议做的事

1. **不要直接复制飞鸟插件源码/密钥/Cookie/PTCMS token**：只复用数据字段、接口形态、错误文案和交互；clean-room 边界必须保留。
2. **不要为了“20+ 书源”一次性打开 32 个模板站**：会放大 10–60 秒等待和失败率；先做源健康度、精选源、默认预设。
3. **不要把“缓存管理”继续叫作“下载管理”**：当前 CachePage 已诚实改名，这是正确的；在 G1 修复前不要再向用户承诺离线缓存。
4. **不要用同一音频会话同时做 TTS 和播放**：会互相打断；TTS 应作为独立播放模式，进入前暂停 Player。
5. **不要跨源直接合并播放地址**：同一作品不同 edition 的章节序号/时长可能不同，只能“换源”，不能拼接章节列表。

## 6. 验收指标

| 候选 | 验收指标 |
|---|---|
| G1/G10 缓存下载 | 播放 3 集后 CachePage 有对应文件；飞行模式可播已缓存集；损坏文件自动删除并回退网络 |
| G2 缓存设置 | 默认 9 集/200MB；WiFi-only 生效；超限自动清理最旧文件 |
| G3 源健康度 | SourcesView 显示成功率/延迟/健康状态；连续失败源不再阻塞默认搜索 |
| G4 去重 | 同一作品跨两个源只展示一个主卡 + “换源”；同名不同作者不合并 |
| G5 字段 | 详情页可显示 VIP/连载/最新章节；多码率可选/可回退 |
| G6 统计 | 今日/累计时长与真实播放秒数一致；暂停/缓冲不计 |
| G7 备份 | 导出后可恢复收藏/历史/进度；旧版本文件可导入 |
| G11/G12 书源 | 6–8 个源各通过 search/detail/chapter/audio 四动作 smoke；失败有明确原因 |
| G13 TTS | 当前章节可朗读；暂停/继续/退出不破坏 Player 状态 |

## 7. 最终判断

飞鸟 2.2612 的可复用精华主要集中在：**书源服务矩阵、分页/章节数据模型、下载缓存策略、听书统计、TTS/看书外围**。iOS 1.5.42 已经具备比飞鸟更现代的主干（多源搜索、详情缓存、播放器、源管理、Ximalaya 风控），因此不应“重写飞鸟”，而应按以下顺序补齐：

1. 先修 **G1 假缓存** 与 **G2 缓存设置**（用户可感知的离线能力）；
2. 再做 **G3 源健康度、G4 跨源去重、G5 字段、G6 统计、G7 备份、G8 记录中心、G9 搜索缓存**；
3. 最后评估 **G10 下载管理器、G11/G12 精选书源与签名层、G13 TTS、G14 首页工具**。

本报告只给出优化候选和评分，不改任何 shared/ios 代码；实际落地前应按 P0 → P1 → P2 的闸口逐项验收。
