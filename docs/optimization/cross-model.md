# 跨三款数据模型 / 书源抽象 / 评分体系优化建议

> 目标：将飞鸟听书（cn.longniu.pages）、摸鱼听书（com.crawler.listener）、唔语（app.shengshe.top）的逆向数据模型，
> 收敛为可落地到 KMP shared 的统一模型/接口/评分体系。
> 性质：设计建议；不修改现有 shared 源码、不修改任何 App 数据；仅产出 docs/optimization/。
> 依据：feiniao-data-model.md、moyu-dynamic-plain-all.md、wuyu-data-model.md、shared/src/commonMain/core/Contract.kt、AggregateSearch.kt、SourceRegistry.kt。

## 0. 结论先行

1. 三款 App 的底层数据模型差异很大，但核心实体可以归并为 Work（作品）/ Edition（版本）/ Chapter（章节）/ SourceRef（源引用）/ MediaAsset（媒体）/ PlaybackProgress（进度）六层。
2. 现有 shared 的 Book/Episode/SearchResult 可以作为兼容外壳；建议只追加有默认值的字段，不删除/保持原名，通过 adapter 将三款数据接入。
3. 现有 AggregateSearch.mergeDedup 的 sourceId+albumId 同源去重是对的，但缺少跨源“同作品不同版本”识别；建议增加 workKey/editionKey 两级去重与可解释的排序分。
4. 评分体系建议拆成 matchScore、sourceTrust、availabilityScore、popularityScore、ratingScore、freshnessScore 六项，默认权重 40/20/15/10/10/5；缺失评分用 null/Unknown，不以 0 冒充。
5. 源健康度建议独立为 SourceHealth 快照 + 熔断状态，按源而不是全局做限速和冷却；现有 SourceRegistry 的按源 throttle 思路保留并结构化。
6. 缓存建议统一为 CacheEntry + TTL 策略：搜索 5 分钟、详情 30 分钟、章节 10 分钟、音频地址 5 分钟、负缓存 30 秒；统一 SWR 与 key 命名空间。
7. 建议分四阶段迁移：模型/adapter → 聚合/评分 → 健康/缓存 → 测试/灰度；先兼容旧 Contract，后逐步引入 CatalogSource。

## 1. 三款现状对照

| 维度 | 飞鸟 | 摸鱼 | 唔语 |
|---|---|---|---|
| 业务存储 | DBHelper1 KeyVo 32 行 + DBHelper2 FileVo/ZhuanJiVo/SouSuoVo | 无本地业务 DB；HTTP 动态响应 + 插件 bundle | FlutterSharedPreferences XML（bookshelf/bookConfig/currentPlayingBookSnapshot/token） |
| 主键 | core + albumId + trackId；FileVo id 编码 | flow 级 URL/flow_id；插件 bundle_id/bundle_version | source_api + entityId；BookConfig 用 bookId/groupIndex/sourceIndex |
| 源标识 | XA / xiaoKu / xiaoFan / xiaoLan / xiaoTi | sources.core 插件包 + 具体插件 | xm / qt / lr / fq / ty |
| 搜索/排序 | SouSuoVo 快照；无统一评分 | 147 条 API flow；按接口返回顺序；无评分 | score/view/lick 字符串；首页推荐按源返回顺序 |
| 音频 | FileVo + files/huanting*；huanCun currentTime 毫秒 | data 响应（12B nonce + 流密文）；部分明文 | AudioBookModel；播放 URL/播放器直链；BookConfig 进度 |
| 账号 | KeyVo oaid/geo/user 文件；FileVo sysUserStr 加密 | 无账号样本；设备状态 | flutter.token JWT + bindInfoSharedKey（xm cookie/手机号） |
| 章节模型 | ZhuanJiVo 20 条/页；orderNo/pageNo/durationStr/playPath | 动态插件/接口返回；无固定本地章节表 | CurrentPlayingBookSnapshot.sourceList + groupList；groupIndex/sourceIndex |
| 特别之处 | 分页缓存、签名播放 URL、KeyVo 状态 | 流密码非标准、插件源、147 flow | 多源书架、进度坐标、多源音频直链 |

## 2. 目标统一模型（KMP shared）

### 2.1 实体与字段

建议新增以下 commonMain 数据类型；现有 Book/Episode 保留并增加默认字段，不破坏 Swift/K/N 桥接。

    data class SourceRef(
        val sourceId: String,          // canonical: ximalaya/kuwo/qingting/lanren/fanqie/ty/plugin:...
        val sourceItemId: String,      // 源内 albumId/entityId/bundleId，统一按 String 保存
        val bookUrl: String = "",      // 原站 URL 或模板站 URL；空表示纯 ID 源
        val rawType: String = "",      // feiniao core / wuyu source_api / moyu bundle
    )

    data class Work(
        val workId: String,            // 规范化标题+作者的稳定哈希
        val title: String,
        val titleNormalized: String,
        val authors: List<String> = emptyList(),
        val narrators: List<String> = emptyList(),
        val categories: List<String> = emptyList(),
        val tags: List<String> = emptyList(),
        val language: String = "",
        val intro: String = "",
        val firstPublishedAt: String = "",
        val updatedAt: String = "",
        val isFinished: Boolean? = null,
    )

    data class Edition(
        val editionId: String,         // sourceId:albumId/entityId 的稳定哈希
        val workId: String,
        val sourceRef: SourceRef,
        val title: String,
        val coverUrl: String = "",
        val totalChapters: Long = 0,
        val rating: Rating? = null,
        val popularity: Popularity? = null,
        val rights: Rights? = null,
        val quality: Quality? = null,
    )

    data class Chapter(
        val workId: String,
        val editionId: String,
        val sourceRef: SourceRef,
        val chapterId: String,         // trackId/entityId/sourceIndex
        val index: Int,                // 1-based order
        val title: String,
        val durationMs: Long = 0,
        val playable: Boolean = true,
        val hint: String = "",
    )

    data class MediaAsset(
        val url: String = "",
        val headers: Map<String, String> = emptyMap(),
        val expiresAtEpochMs: Long = 0,
        val codec: String = "",
        val bitrateKbps: Int = 0,
        val fileSizeBytes: Long = 0,
        val checksumSha256: String = "",
        val cacheable: Boolean = false,
        val localPath: String = "",
    )

    data class PlaybackProgress(
        val workId: String,
        val editionId: String,
        val chapterIndex: Int,
        val positionMs: Long,
        val updatedAtEpochMs: Long,
        val speed: Float = 1.0f,
        val order: String = "UP",
    )

### 2.2 评分/权益/质量子结构

    data class Rating(
        val score: Double?,            // 0..10；缺失必须 null
        val count: Long = 0,
        val source: String = "unknown",
        val confidence: Double = 0.0,   // 0..1
    )

    data class Popularity(
        val playCount: Long? = null,
        val likeCount: Long? = null,
        val trend7d: Double? = null,
        val percentile: Double? = null, // 同源同分类 0..1，避免跨源比 raw count
    )

    data class Rights(
        val vipTier: VipTier = VipTier.Unknown,
        val freeChapterCount: Int? = null,
        val region: String = "",
        val expiresAt: String = "",
    )

    data class Quality(
        val sourceTrust: Double = 0.5,   // 0..1
        val completeness: Double = 0.0,  // trackCount/expectedCount
        val hasCover: Boolean = false,
        val hasIntro: Boolean = false,
    )

### 2.3 现有 Contract 的兼容扩展

- Book 保留现有字段；追加 workId、editionId、rating、popularity、quality，都有默认值。
- Episode 保留现有字段；追加 chapterId、sourceRef、media，都有默认值。
- SearchResult 追加 nextPageToken、total、sourceStatus、rankExplanation；默认值保持旧 JSON 兼容。
- 所有新字段只在 commonMain adapter 中赋值；Swift 旧调用不受影响。

## 3. 字段映射（三款 → 统一模型）

| 统一字段 | 飞鸟来源 | 摸鱼来源 | 唔语来源 |
|---|---|---|---|
| SourceRef.sourceId | core：XA/xiaoKu/xiaoFan/xiaoLan/xiaoTi → ximalaya/kuwo/fanqie/lanren/other | sources.core/plugin id | source_api：xm→ximalaya、qt→qingting、lr→lanren、fq→fanqie、ty→tiangyi/local |
| SourceRef.sourceItemId | albumId（字符串） | bundle_id 或插件 source id | entityId（fq 19 位必须字符串） |
| Work.title | ZhuanJiVo 首集所属 album 标题 / KeyVo 历史 title | 插件返回 title | AudioBookModel.title |
| Work.authors | 无作者字段（空） | 插件/详情字段 | AudioBookModel.author（-- 归一为空） |
| Work.narrators | 章节 zhuBo / 主播 | 插件字段 | performer |
| Edition.totalChapters | tracks/专辑总集数 | 插件 item | AudioBookModel.total |
| Chapter.index | orderNo | 插件序号 | groupIndex*20+sourceIndex+1 |
| Chapter.chapterId | trackId | 插件 trackId | sourceList[].index / entityId |
| Chapter.durationMs | durationStr(mm:ss) | 接口 duration | 章节 duration（若有） |
| MediaAsset | FileVo.length/size + huanting 文件 | 解密后 audio URL | AudioBookModel/播放 URL |
| PlaybackProgress | huanCun currentTime + KeyVo albumVoStr | 无统一模型（插件可上报） | BookConfigInfo.groupIndex/sourceIndex/progress/doubleSpeed/orderType |
| Rating | 无 score 字段（null） | 无统一字段（null） | AudioBookModel.score（--→null） |
| Popularity | 无 playCount（null） | 接口无统一字段 | AudioBookModel.view/lick（--→null） |

注意：
- 飞鸟 albumId 是字符串，trackId 是字符串；不要强转 Long 后丢前导零/超大值。
- 唔语 entityId 可能是 19 位数字，必须按 String；BookConfigInfo 的 groupIndex/sourceIndex 是 0-based，转统一 Chapter.index 时要 +1 并注意分组每 20 集。
- 飞鸟 durationStr 是 mm:ss，统一毫秒；唔语 progress 已是毫秒，不要二次乘 1000。

## 4. 候选 API（KMP commonMain）

### 4.1 源接口：保留 SourceActions 兼容层，新增 CatalogSource

    interface CatalogSource {
        val id: String
        val displayName: String
        val capabilities: SourceCapabilities
        suspend fun search(request: SearchRequest): SourceSearchPage
        suspend fun work(ref: SourceRef): WorkDetail
        suspend fun chapters(ref: SourceRef, cursor: PageCursor?): ChapterPage
        suspend fun resolveAudio(chapter: ChapterRef): AudioResolution
        fun health(): SourceHealth
    }

    data class SourceCapabilities(
        val searchable: Boolean = true,
        val discoverable: Boolean = false,
        val cacheable: Boolean = false,
        val needsLogin: Boolean = false,
        val needsWebView: Boolean = false,
        val supportsRating: Boolean = false,
        val supportsPagination: Boolean = true,
        val maxPageSize: Int = 20,
    )

    data class SearchRequest(
        val query: String,
        val pageToken: String = "",
        val limit: Int = 20,
        val filters: Map<String, String> = emptyMap(),
        val sort: SearchSort = SearchSort.RELEVANCE,
        val deadlineMs: Long = 12_000,
    )

    data class SourceSearchPage(
        val books: List<Book>,
        val nextPageToken: String = "",
        val total: Long? = null,
        val health: SourceHealth? = null,
        val rawWarning: String? = null,
    )

    enum class SearchSort { RELEVANCE, POPULARITY, RATING, UPDATED, SOURCE_PRIORITY }

### 4.2 适配器

- SourceActions -> CatalogSourceAdapter：search 直接调用旧 search；bookDetail 转为 WorkDetail；audioExtractor 转为 resolveAudio。
- 旧 SourceRegistry.search/bookDetail/audio 保持原签名，内部改用 CatalogSourceCoordinator；Swift 层不需要一次性迁移。
- 模板站由 TemplateSiteCatalogSource 统一包装；插件源由 PluginCatalogSource 包装（read-only bundle metadata + response decoder）。
- 任何源都必须返回 SourceHealth，不得用空列表代替“源故障”。

### 4.3 聚合搜索 API

    suspend fun searchMulti(
        request: SearchRequest,
        sourceIds: List<String> = emptyList(), // 空 = 所有 searchable 源
        perSourceTimeoutMs: Long = 12_000,
        cancel: CancelToken = NeverCancelled,
    ): MultiSearchResult

    data class MultiSearchResult(
        val books: List<RankedBook>,
        val perSource: List<SourceResult>,
        val totalMs: Long,
        val warnings: List<String> = emptyList(),
    )

    data class RankedBook(
        val book: Book,
        val score: Double,             // 0..100，可解释
        val scoreBreakdown: ScoreBreakdown,
        val matchedEdition: Edition? = null,
        val alternatives: List<Edition> = emptyList(),
    )

    data class ScoreBreakdown(
        val match: Double,
        val sourceTrust: Double,
        val availability: Double,
        val popularity: Double,
        val rating: Double,
        val freshness: Double,
        val diversityPenalty: Double = 0.0,
        val reason: String = "",
    )

## 5. 搜索排序与评分体系

### 5.1 规范化与身份

1. 全部文本做 Unicode NFKC、trim、全角转半角、连续空白折叠；标题额外去书名号、副标题分隔符、常见推广后缀（“全站最热”“无删减”等）。
2. 作者/演播字段归一：空值、--、未知、佚名统一为空；多作者按分隔符拆分并排序。
3. workKey = sha256(normalizedTitle + "|" + sortedAuthors).take(32)；有明确“同名不同作者”时绝不合并。
4. editionKey = sha256(sourceId + "|" + sourceItemId).take(32)；同一源同一专辑稳定不变；sourceItemId 必须 String。
5. 同一 work 下可以有多个 edition；同一 edition 下章节按 sourceItemId 唯一。

### 5.2 评分公式（先离线可解释，后按 A/B 校准）

    matchScore     0..1  标题完全命中=1.0；规范化后完全=0.97；词集合 Jaccard>=0.8=0.85；作者精确命中加权 0.15
    sourceTrust    0..1  由 SourceHealth 的 successRate/latency/coverage 计算；未知默认 0.5，不宜默认 1
    availability   0..1  可播放章节比例、是否有直链、是否需登录、是否过期；播放失败=0
    popularity     0..1  log1p(playCount)/同源同分类 P95；跨源只比较 percentile，不比较 raw
    rating         0..1  Bayesian: (C*m + sum)/(C+n)，C=20、m=7.5；无评分时用 null，不作为 0 分参与
    freshness      0..1  exp(-ageDays/30)，用于“更新/新上架”
    diversity      惩罚   同 work 的后续 edition -8 分；同一 source 连续出现 -3 分

    finalScore = 100 * (
        0.40 * matchScore +
        0.20 * sourceTrust +
        0.15 * availability +
        0.10 * popularity +
        0.10 * rating +
        0.05 * freshness
    ) - diversityPenalty

排序默认按 finalScore 降序；同分时按 sourceTrust 降序、再按 book.title 排序，保证可复现。
每个 RankedBook 必须带 scoreBreakdown，UI/日志可解释“为什么这本书在前”。

### 5.3 评分字段的清洗规则

| 原始值 | 统一值 |
|---|---|
| 飞鸟无 score | Rating(score=null,count=0,source="unknown",confidence=0) |
| 唔语 score="--" 或 "" | null；不记录为 0.0 |
| 唔语 score="9.7" | 9.7，count 若未知=0，confidence=0.5 |
| 唔语 view="--" | playCount=null；不记录 0 |
| 唔语 view="1656092" | playCount=1656092，同时计算同源同分类 percentile |
| 多源同一作品 | rating 取 confidence 最高者；同时保留 editions[].rating 原始值 |



## 6. 去重/合并规则（可直接写单测）

### 6.1 判定顺序

1. 同源同 sourceItemId -> 同一 edition，保留信息更全的一条；不同书名但同 ID 视为改名，更新 title/updatedAt。
2. 跨源：先计算 workKey；workKey 相等 -> 放同一 work 下不同 editions，不直接把播放地址合并。
3. workKey 不等但 titleNormalized 相同：作者都非空且不相等 -> 不同 work；作者有空/相等且标题相同 -> 进入人工/模糊复核队列，默认不自动合并。
4. 标题模糊相似 >=0.92 且作者精确相等、且演播不冲突 -> 可合并为同一 work；否则保留分开。
5. 同名不同作者、同名不同演播、同名不同语言/地区 -> 永不自动合并。
6. 短标题（1-2 个汉字）不做模糊合并；只用精确 title+author。

### 6.2 合并输出

- Work: 多 editions；每个 edition 保存 sourceRef、sourceRating、sourcePopularity。
- 主 edition 选择：score 最高；若分数相同，按 sourceTrust、可播放章节数、更新时间排序。
- 合并后 Book 保留主 edition 的 cover/title/intro，但 alternatives 保存其他 edition；UI 提供“换源”而不是隐藏其他版本。
- 同一 work 的章节不强行合并：各 edition 的章节编号/时长可能不同；只在“换源”时按标题相似+index 映射。
- 去重日志：记录 workKey、editionKey、规则编号、被丢弃的 raw title/source，便于回滚。

### 6.3 测试用例（必须）

| 用例 | 输入 | 期望 |
|---|---|---|
| 同源同 ID 重复 | 同一 source/albumId 两条，一条有 cover/intro | 只保留一条，字段补全 |
| 跨源同作品 | 飞鸟 XA 77615573 + 唔语 xm 77615573，title/author 相同 | 同一 work，两个 editions |
| 同名不同作者 | 两个“在暴雪时分”作者不同 | 两个 work，不宜合并 |
| 同源 ID 不同 | 同一 title 两个 albumId | 两个 edition，按 workKey 再判 |
| 短标题 | “活着” 两条不同源 | 不模糊合并 |
| 标题推广后缀 | “修罗武神|全站最热” vs “修罗武神” | 规范化后同 work |
| 空作者 | 两条 title 相同、author=-- | 保留候选，人工复核；不自动合并 |

## 7. 源健康度与限速

### 7.1 SourceHealth

    data class SourceHealth(
        val sourceId: String,
        val state: SourceState,
        val successRate: Double,
        val latencyP50Ms: Long,
        val latencyP95Ms: Long,
        val errorRate: Double,
        val lastSuccessAtMs: Long,
        val lastError: String = "",
        val probeAtMs: Long = 0,
        val consecutiveFailures: Int = 0,
        val cooldownUntilMs: Long = 0,
        val capabilities: SourceCapabilities,
    )

healthScore = 100 * (0.40*successRate + 0.25*latencyScore + 0.20*coverage + 0.15*freshness)
latencyScore = clamp(1 - latencyP95Ms/10_000, 0, 1)
coverage = 有结果/请求数（按 capability）
freshness = exp(-ageMinutes/60)

### 7.2 熔断/限速

- 每个 sourceId 独立 RequestThrottle（沿用现有 SourceRegistry 的 source-specific 思路）；跨源并发不共享锁。
- 失败阈值：连续 5 次失败或 5 分钟内 errorRate>0.5 -> 进入 DEGRADED，冷却 60 秒；冷却后单请求 probe，成功恢复。
- 401/403/need_login -> AUTH_REQUIRED，不做普通重试；进入登录入口。
- 429/风控 -> RATE_LIMITED，指数退避 + jitter，最大等待 5 分钟；不自动换 IP 硬冲。
- 模板站/插件源：按 sourceId + host 分开统计；站点模板版本变化记为 CONFIG_CHANGED，不当作网络故障。
- UI 展示：源列表显示健康徽标；聚合搜索可把 DEGRADED 源排后，但用户手动选源仍可请求。

## 8. 缓存、播放、下载

### 8.1 CacheEntry 与 TTL

    data class CacheEntry<T>(
        val key: String,
        val value: T,
        val fetchedAtMs: Long,
        val ttlMs: Long,
        val etag: String = "",
        val checksum: String = "",
        val staleUntilMs: Long = fetchedAtMs + ttlMs,
    )

| 类型 | TTL | 负缓存 |
|---|---:|---:|
| 搜索页 | 5 分钟 | 30 秒 |
| 专辑详情 | 30 分钟 | 60 秒 |
| 章节目录 | 10 分钟 | 60 秒 |
| 音频地址 | 5 分钟（或 expiresAt-60s 更短者） | 30 秒 |
| 分类/榜单 | 15 分钟 | 60 秒 |
| 用户权益/VIP | 5 分钟 | 不缓存 401 |

规则：先返回 stale 再后台刷新（SWR）；同一 key 只允许一个 in-flight；取消必须释放锁；音频 URL 过期立即置失效，播放器失败触发一次强制刷新。

### 8.2 播放/下载

- MediaAsset 为唯一媒体描述；播放地址为空时由 resolveAudio 生成，不把网页 URL 当音频 URL（沿用现有 AudioUrlHeaders.requirePlayable 出口闸）。
- 下载缓存 key = editionKey + chapterId；文件校验 checksumSha256 + size；FileVo 的 length 字段可直接填 fileSizeBytes。
- 播放进度统一为 PlaybackProgress；飞鸟 huanCun currentTime 迁移到 positionMs；唔语 BookConfigInfo 的 groupIndex/sourceIndex 换成 chapterIndex（0-based 坐标转换在 adapter 内）。
- 下载任务状态：QUEUED / RUNNING / PAUSED / DONE / FAILED；失败原因分类与 SourceErrors 一致。

## 9. 账号与权益

- AccountRef: provider（local/xm/ty...）、accountId、displayName；token/cookie 只存 Keychain/EncryptedSharedPreferences，不进入 Book/Work/CacheEntry。
- VipStatus 保留现有 VipTier；Rights 统一映射：
  - 飞鸟 biaoJi/会员 -> Rights(vipTier=Normal/Unknown, freeChapterCount)
  - 摸鱼 VIP status -> Rights(vipTier=None/Normal, expiresAt)
  - 唔语 paymentType 0/2 -> Rights(free/vip)；2 不猜测具体等级，标 Unknown
- 会员状态未知时显示“未知/需登录”，不显示“可听会员内容”。


## 10. 迁移到 KMP shared 的落地路径

### Phase 1（低风险）
- 在 Contract.kt 追加字段（默认值）；新增 SourceRef/Work/Edition/Chapter/MediaAsset/PlaybackProgress 纯数据类。
- 新增 three adapters：FeiniaoAdapter、MoyuAdapter、WuyuAdapter，只做字段映射，不修改现有源实现。
- 现有 Book.sourceId/bookUrl/albumId 保留；旧 Swift 调用零改动。

### Phase 2（搜索/去重）
- 抽出 IdentityRules.normalize/titleKey/workKey/editionKey 纯函数；AggregateSearch.mergeDedup 改用 workKey+editionKey。
- 新增 ScoreBreakdown 和 ScoringPolicy；先 shadow 模式记录新旧排序差异，不立刻切换 UI。

### Phase 3（健康/缓存）
- SourceHealthStore + per-source circuit breaker；包装现有 RequestThrottle，保持 1 req/s。
- CacheStore 接口与 Memory/File 两实现；统一 TTL 和负缓存；先用于搜索/详情，再用于音频地址。

### Phase 4（灰度）
- 按 sourceId 灰度高德/喜马/酷我/模板站；保留旧路径回滚开关。
- 记录 rankExplain、health、cacheHit、fallback 到日志；用真实检索集评估 NDCG/点击率。

## 11. 测试建议

1. 纯函数单测：标题规范化、workKey/editionKey、mergeDedup、ScoreBreakdown、SourceHealth 公式、Cache TTL/负缓存、进度坐标转换。
2. Golden 测试：从三款样本各选 5 本（飞鸟 3 本、摸鱼 6 类、唔语 8 个源），构造统一 Book/Work JSON，断言字段映射与排序。
3. 属性测试：任意 title/author 规范化幂等；同源同 ID 去重幂等；重复合并保持 workId 不变。
4. 混沌测试：源超时、429、401、空列表、HTML 错误页、缓存过期、音频 URL 过期；断言 UI 仍可用且有健康状态。
5. 回归：现有 shared jvmTest 全跑；新增测试不依赖真实网络，使用 fixtures/三款离线样本。
6. 评分评估：人工标注 100 对 query/书，计算 NDCG@10、MRR、跨源重复率、work 合并错误率、源健康覆盖率。

## 12. 风险与决策

| 风险 | 处理 |
|---|---|
| 自动合并同名书导致串书 | 只对 title+author 精确/高阈值合并；短标题禁用模糊；人工复核队列 |
| 跨源 raw playCount 可比性差 | 只用同源同分类 percentile；不把 raw 数字直接加总 |
| 评分缺失被当 0 分 | Rating.score 可空；UI 显示“暂无评分”，排序权重降级 |
| 一个源故障拖慢全局 | 每源超时/熔断/独立 throttle；聚合只降级该源 |
| 缓存旧数据误导 | SWR + 负缓存 + updatedAt/etag；音频 URL 到期强制刷新 |
| 字段扩展破坏 Swift 桥 | 全部新增字段有默认值；先 adapter shadow，再灰度 |

## 13. 最小可落地清单

- 新增 IdentityRules.kt、ScoringPolicy.kt、SourceHealth.kt、CacheEntry.kt、Adapters.kt（commonMain，纯逻辑）。
- 修改 AggregateSearch.mergeDedup 为两级 key；保留原方法作为兼容 wrapper。
- 在 SourceRegistry 增加 health()、searchMulti()、invalidateCache()；保持现有 search/bookDetail/audio 签名。
- 新增 fixture：三款各 5 条统一 Book JSON + 2 条跨源重复 + 2 条同名不同作者。
- 验收指标：跨源重复率下降 >=30%，搜索 NDCG@10 不降，源故障时首屏可用率 >=95%，缓存命中率 >=60%。

> 本文是设计建议，不修改任何源码或数据；具体实现由 shared 任务拆分后落地。

