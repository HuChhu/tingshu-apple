# 摸鱼听书 1.29 → iOS 1.5.42 差距分析

> 对比对象：摸鱼听书 V1.29（com.crawler.listener）逆向产物 vs 听书 iOS 1.5.42（shared/ + ios/ios-shell）
> 依据：docs/research/moyu-source-plugin-matrix.md、moyu-apk-deep-analysis.md、moyu-dynamic-capture.md、moyu-dynamic-plain-all.md、moyu-jni-harness-final.md、moyu-147-meta.tsv；shared/src/commonMain、ios/ios-shell 当前代码
> 结论口径：只比较可执行产品能力，不把对方广告/破解/付费绕过的实现搬进 iOS；敏感内容不进入公开仓库。

## 0. 结论摘要

| 项 | 结论 |
|---|---|
| 首页布局 | 已基本对齐：3 列、卡宽 88、封面 0.72、容器 328、间距 16、左右 16；当前 iOS 1.5.42 已有 3 列 328 容器实现 |
| 分类布局 | 一级图标网格已对齐：tile 104×84、图标 56、横 8、纵 16、容器 328；二级书单仍用 3 列小卡，摸鱼是大横卡 |
| 8 源插件矩阵 | 当前 iOS 是 5 原生源 + 32 个模板站（约 37 个源），不是 8 源插件模型；8 源中仅 Kuwo/Ximalaya/Bilibili 有直接对应，懒人/番茄/书音/听友/阿书没有对应适配器 |
| Source 能力 | 摸鱼 8 源每源实现约 24 个 SourcePlugin 方法（分类、榜单、详情、章节、音频、音频文本、缓存失效等）；iOS SourceActions 只有 search/bookDetail/audio + 少量可选能力，分类/榜单主要硬编码在 Ximalaya 分支 |
| 缓存 | iOS 已有 DetailCache（40 本/10 分钟/内存 LRU）、DiskCache、AudioCache、DiscoverFeedCache、搜索缓存；缺摸鱼式 per-source 分类/榜单快照缓存与 per-album 失效入口 |
| 动态明文接口 | 摸鱼自有后端有 11 个业务端点（plugin/card/notice/usage/ad/bookmarks 等）；iOS 无自有后端，只有 Ximalaya 官方接口与本地收藏，云端书签是唯一值得评估的用户级缺口 |
| 插件化架构 | 摸鱼可远程更新 8 个 source bundle（33.19out.jar，含 SourcePlugin 契约和 kill switch）；iOS 是静态编译源表，无远程插件加载、无 source kill switch |
| 建议优先级 | 先做 C1 Source 能力契约、C3 per-source 缓存、C4 非喜马主页源、C6 source health/kill switch、C9 模板站调度；C2 新增 5 个源适配器放 P2；C5/C7/C8 不建议近期做 |

## 1. 对照基线

### 1.1 摸鱼 1.29 结构

- 首页：5 个固定区块，每块 3×2、卡 88×122.25dp、间距 16、容器 328dp；区块顺序为总榜/新书/男生/女生等（XIAOLAN 四张榜：14685、14714、14717、14718）。
- 分类：4 个页签 + 3 列图标网格（tile 104×84、图标 56、横 8、纵 16、容器 328）；二级书单是大横卡。
- 书源：8 个 source plugin（XIAOLAN/XIAOFAN/XIAOKU/XIAOXI/ABI/SHUYIN/TINGYOU/ASHU），每源约 24 个统一方法，另有 SourceBundlePlugin、sourceKillSwitchMap、verifyHostSignature。
- 缓存：每源 XxxCacheRepository，覆盖 detail/chapters/rank/category 快照；有 clearAlbumCache、clearAllCache、invalidateDetailCache、invalidateChapterCache、getChapterSnapshot、getPageByTrackId。
- 动态接口：自有后端 11 个业务端点，147 条 data 已由 JNI harness 全部解出。

### 1.2 iOS 1.5.42 结构

- 源注册表：SourceRegistry 中 5 个原生源（ximalaya/kuwo/bilibili/qingting/netease）+ TemplateSites 32 个模板站；SourceInfo.kind 只有 native/template/login，没有 plugin/version/kill switch。
- SourceActions：search、bookDetail、audioExtractor、loginEntry、searchVerification、configItems；Capabilities 只有 searchable/discoverable/cacheable/needsWebView/searchVerifiable/needsLogin/multipleEpisodePages。
- 发现页：HomeSectionsModel 只有 4 个 slot（ranks/newBooks/guess/taste），taste 可产生 1–3 个标签块；非喜马拉雅主页源走 DiscoverFallback 的通用 blocks。
- 分类页：CategoryModel 有 ximalayaCategories/templateCategories/keywordPresets 三种模式；原生源（除喜马）没有真实分类接口，只能用 KeywordPresets 类型词。
- 缓存：DetailCache（详情头 + 完整章节，40 本、10 分钟、5000 集上限、内存 LRU）、DiskCache（通用）、AudioCache（音频）、DiscoverFeedCache、SharedBridge 搜索缓存。
- 动态接口：无摸鱼式自有后端，不接广告；VIP 用 VipStatusProbe 打开官方会员页读 DOM；收藏/最近播放只存本地。

## 2. 8 书源插件矩阵对照

| 摸鱼源 | 类数 | 内容平台/主要域名 | iOS 1.5.42 对应 | 差距 |
|---|---:|---|---|---|
| XIAOLAN | 84 | 懒人听书：shapi.mting.info、gzapi.mting.info、www.lanrentingshu.com、m.lrts.me、bookpic.lrts.me | 无直接适配器（现有模板站列表无 mting/lrts/lanrentingshu） | 缺源；其分类/榜单/加密（md5/calcSc）未接 |
| XIAOFAN | 43 | 番茄小说/番茄畅听：api5-sinfonlinea/c.novelfm.com、fanqienovel.com、appp.fdhtbz.cn | 无直接适配器 | 缺源；ABogus/字体映射/反爬成本高 |
| XIAOKU | 28 | 酷我：search.kuwo.cn、mobi.kuwo.cn | KuwoSource（原生） | 搜索/详情/取流有；缺分类、榜单、章节快照/缓存失效接口 |
| XIAOXI | 36 | 喜马：mobile.ximalaya.com、m.ximalaya.com | XimalayaOpenSource + SearchEngine（登录版） | 能力最接近；但 SourceActions 只暴露 3 个动作，分类/榜单在 SourceRegistry 特判，不是每源统一能力 |
| ABI | 36 | B站：api.bilibili.com、www.bilibili.com、search.bilibili.com | BilibiliSource（原生） | 搜索/详情/取流有；缺分类/榜单/音频文本 |
| SHUYIN | 19 | 书音FM：json.hgeuz.cn、file.hgeuz.cn、json.fmfm.pro | 无直接适配器 | 缺源 |
| TINGYOU | 25 | 听友：json.tingyou8.vip、file.tingyou8.vip、www.tingyou.fm、shapi.mting.info、gzapi.mting.info | 无直接适配器 | 缺源；AtingCryptoLayer（AES-GCM/XChaCha）与 payload 流程成本高 |
| ASHU | 26 | 阿书：m.mekui.com | 无直接适配器 | 缺源；AshuEncryptor/AshuDecryptor 未接 |

结论：8 源中只有 3 个（XIAOKU/XIAOXI/ABI）有直接原生对应；5 个（XIAOLAN/XIAOFAN/SHUYIN/TINGYOU/ASHU）没有对应适配器。当前 32 个模板站并不等于这 8 个源的矩阵，不能按“源数量多”视为已对齐。

## 3. 首页 / 分类布局对照

| 维度 | 摸鱼 1.29 | iOS 1.5.42 | 差距判断 |
|---|---|---|---|
| 首页区块 | 5 个固定区块，每块 3×2、最多 6 卡 | HomeSectionsModel 4 个 slot；taste 按偏好产生 1–3 个块；实际通常 4–6 个 | 结构接近；偏好为空时通常 5 块（总榜/新书/猜你喜欢/热血男频/甜蜜女频），但代码没有“固定 5 块”的硬约束 |
| 首页卡 | 88×122.25dp；容器 328；间距 16；左右 16 | SectionPosterCard 宽度随 3 列 flexible；封面 aspect 0.72；容器 maxWidth 328、padding 16、spacing 16 | 视觉接近；需实测确认小屏上每卡宽度约为 88 |
| 首页下拉 | 实测不刷新（只 overscroll） | 保留 refreshable；换一批/下拉均重算 seed | iOS 更好，不建议复制不刷新 |
| 分类一级 | 4 页签 + 3 列图标网格；tile 104×84、图标 56、横 8、纵 16、328 | CategoryTileGrid 精确采用 104×84/56/8/16/328；源选择用横向 chips，不是固定 4 页签 | 图标网格已对齐；4 页签不适用于每源分类体系，保持 chips 更合理 |
| 分类二级 | 大横卡 | BrowseView.bookGrid 使用 GridPosterCard 3 列小卡（88 宽） | 视觉差距：二级列表仍为 3 列小卡，不是大横卡；属低风险 UI 项 |
| 底部留白 | 迷你条 overlay，内容留白 90 | Home/Category 底部留白 90（miniBar 56 + gap 6 + dock 16 + 12） | 已对齐 |

## 4. 缓存策略对照

| 能力 | 摸鱼插件 | iOS 1.5.42 | 差距 |
|---|---|---|---|
| 详情缓存 | XxxCacheRepository.detail，按源/专辑 | DetailCache：40 本、5000 集、10 分钟 fresh、内存 LRU 6 本/20k 行 | iOS 已有且更系统；基本对齐 |
| 章节缓存 | chapters 目录 + page/meta 快照 | DetailCache 的完整 episodes；无独立章节快照 API | 有详情表，但无 per-chapter-page 快照 |
| 榜单缓存 | rank/categories、rank/list 快照 | RankBoardView 直接拉；DiscoverFeedCache 只缓存首页 feed | 缺榜单快照缓存 |
| 分类缓存 | categories/root、categories/sub 快照 | CategoryModel.tree 内存 1 小时；模板 categories 从 SourceRegistry 静态配置 | 缺磁盘分类快照；冷启动/切源会重拉 |
| 失效 | clearAlbumCache/clearAllCache/invalidateDetailCache/invalidateChapterCache/getChapterSnapshot/getPageByTrackId | DetailCache 有 legacy 清理、完整性校验、无公开 per-album invalidate；AudioCache 有清理；DiskCache 有 remove/clear namespace | 缺按源/专辑主动失效 API |
| 音频缓存 | 插件缓存策略 | AudioCache 自动缓存/每书上限/频率/WiFi/总上限/LRU | iOS 已较完整；无高优先级差距 |

优先缺口不是没有缓存，而是分类/榜单快照、按源/专辑失效、章节页级快照。

## 5. 动态明文接口 / 自有后端对照

摸鱼 1.29 的 147 条明文来自 11 个逻辑端点（148 条 API flow，1 条 401）：

| 端点 | 用户价值 | iOS 当前 | 建议 |
|---|---|---|---|
| /api/app/plugin/ | 远程 source bundle 清单/更新 | 无（静态源表） | 与 C1/C7 一起评估；不先做远程代码加载 |
| /api/app/check-update/ | 版本更新提示 | 无自有后端；App Store 更新机制替代 | 不移植 |
| /api/app/card/vip-status/、/card/download-info/ | 会员/下载信息 | VipStatusProbe 用官方会员页；无同款后端 | 不移植；保持官方登录态 |
| /api/app/ad/params/ | 广告参数 | 无广告 | 不移植 |
| /api/app/notice/v2/ | 公告 | 无 | 低优先级；可做本地公告位，不必接后端 |
| /api/app/usage-log-v2/ | 使用统计 | 无 | 不移植（隐私/无必要） |
| /api/app/auth/device-status/、/auth/nonce/ | 设备/盗版校验 | 无 | 不移植 |
| /api/app/bookmarks/info/、/bookmarks/download/ | 云端书签 | 仅 LocalStore 本地收藏/最近 | 唯一值得评估：云书签同步；但需要自有账号/后端，成本高 |

结论：不能把摸鱼 11 个端点当作 iOS 必做清单。除云书签外，其余多为插件/广告/破解防护/自有运营，和 iOS 的官方接口 + 本地产品定位不匹配。

## 6. 候选优化项打分

评分口径：

- 影响：1 = 纯视觉；2 = 局部体验；3 = 重要体验/覆盖；4 = 核心能力；5 = 用户主路径/战略能力
- 成本：1 = ≤0.5 天；2 = 1–2 天；3 = 3–5 天；4 = 1–2 周；5 = >2 周
- 风险：1 = 局部可回滚；2 = 有回归风险；3 = 跨源/跨层风险；4 = 反爬/上游变更风险；5 = 安全/审核/架构风险
- 优先级：P1 = 影响≥3 且成本≤3 且风险≤3；P2 = 影响≥3 但成本或风险≥4；P3 = 影响≤2 或投入产出比低

| ID | 候选优化 | 影响 | 成本 | 风险 | 优先级 | 说明 |
|---|---|---:|---:|---:|---|---|
| C1 | 扩展 Source 能力契约：为 SourceActions 增加可选 categories/rank/audioText/chapterSnapshot/cacheInvalidate，默认空实现 | 5 | 3 | 3 | P1 | 对齐摸鱼 24 方法矩阵；不要求所有 37 源一次实现，先让 Ximalaya/Kuwo/Bili/模板站可按能力暴露 |
| C2 | 新增 5 个 8 源适配器：XIAOLAN/XIAOFAN/SHUYIN/TINGYOU/ASHU | 4 | 4 | 4 | P2 | 覆盖与内容库提升大，但每源有独立反爬/加密/登录；建议按源分批，先 XIAOLAN 或 SHUYIN |
| C3 | per-source 分类/榜单快照 + 按专辑失效 | 3 | 2 | 2 | P1 | 复用 DiskCache/DetailCache；新增 namespace 与 invalidate(albumId/sourceId)，减少切源/冷启动等待 |
| C4 | 非喜马拉雅主页源的真实首页/分类 blocks | 3 | 3 | 2 | P1 | 当前只有 DiscoverFallback 通用 blocks；可按源接 rank/category 或至少把源首页 blocks 映射为 5 区块 |
| C5 | 分类二级书单改大横卡 | 2 | 2 | 1 | P3 | 与摸鱼视觉一致；当前 3 列小卡信息密度更高；建议 A/B 后再定 |
| C6 | source health / kill switch（远程配置） | 3 | 3 | 2 | P1 | 摸鱼有 sourceKillSwitchMap；iOS 可只做 JSON 配置开关 + 超时/降级，不做远程代码 |
| C7 | 完整 remote plugin runtime（加载 33.19out.jar） | 3 | 5 | 5 | P3 | 安全/App Store/审核风险高；不建议在 iOS 复制 Android 的远程代码加载 |
| C8 | 自有后端 + 云书签同步 | 2 | 4 | 4 | P3 | 只有云书签有用户价值；需要账号/后端/隐私设计，非本阶段 |
| C9 | 模板站调度与预热优化：SourceSpeed 预测、后台预热常用分类/详情 | 3 | 2 | 2 | P1 | 现有 600ms 间隔已缓解；加预取可改善 10–60s 慢站的感知 |
| C10 | 分类固定 4 页签 | 1 | 2 | 1 | P3 | 与“按源分类”冲突；不建议为视觉复制，保留源 chips |

## 7. 推荐执行顺序

1. **C1 Source 能力契约**：先加可选 capability，不破坏现有 37 源；把 Ximalaya 的 categories/ranks、模板站 categoryBooks 收进统一接口，Kuwo/Bili 暂时返回空能力。
2. **C3 缓存**：为 DiskCache 增加 rank/category namespace；DetailCache 增加 invalidate(sourceId:bookUrl:)、clear(sourceId:)；CategoryModel/RankBoardView 首次打开先读快照。
3. **C4 非喜马首页**：把 DiscoverFallback 的通用 blocks 改为源能力驱动；没有 rank/category 的源保留类型词 fallback，不强行伪造分类。
4. **C6 source kill switch**：只做本地/远程 JSON 的 enabled/disabled/requiresLogin 元数据，接到 SourceRegistry.list()；不加载远程代码。
5. **C9 性能**：用 SourceSpeed 已有的耗时统计预热模板站分类/详情；慢站不进入首页关键路径。
6. **C2 新源**：按成本从低到高；XIAOLAN/SHUYIN 优先于 TINGYOU/XIAOFAN（后者反爬/加密成本高）。
7. C5/C7/C8/C10 暂不做，保留为 backlog。

## 8. 不建议照搬的部分

- 不复制摸鱼的广告接口、usage-log、device-status、nonce 破解提示和自有后端；这些与 iOS 的官方接口/本地化定位冲突。
- 不复制“下拉不刷新”（摸鱼实测不刷新；iOS 保留 refreshable）。
- 不复制 33.19out.jar 远程插件加载；iOS 可做 source metadata 远程配置，但代码仍随 App 审核发布。
- 不把 8 源插件矩阵当作“必须 8 个全接”；先按用户内容覆盖和成本排序做 C2。

## 9. 证据与代码位置

- 摸鱼 8 源矩阵：docs/research/moyu-source-plugin-matrix.md
- 摸鱼首页/分类布局：docs/research/moyu-apk-analysis.md（5 区块、3×2、88×122.25、分类 4 页签/3 列图标网格）
- 摸鱼动态接口/147 明文：docs/research/moyu-dynamic-plain-all.md、moyu-147-meta.tsv、moyu-jni-harness-final.md
- iOS SourceActions：shared/src/commonMain/kotlin/com/local/audiobook/core/Contract.kt
- iOS SourceRegistry：shared/src/commonMain/kotlin/com/local/audiobook/core/SourceRegistry.kt
- iOS 源设置：ios/ios-shell/Storage/SourceSettings.swift、ios/ios-shell/Views/SourcesView.swift
- iOS 首页：ios/ios-shell/Views/HomeView.swift、HomeSections.swift
- iOS 分类：ios/ios-shell/Views/BrowseView.swift、CategoryTiles.swift、CategoryBrowse.swift
- iOS 缓存：ios/ios-shell/Storage/DetailCache.swift、DiskCache.swift、AudioCache.swift、Views/DiscoverFeed.swift
