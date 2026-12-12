# 唔语 1.3.14 → iOS 1.5.42 差距分析

> 对比：唔语 Android 1.3.14（docs/research/wuyu-*.md）与当前 iOS 1.5.42（shared/ + ios/ios-shell/）
> 目标：候选优化项 + 影响/成本/风险评分 + 建议优先级
> 原则：只比较能力，不把 Android 广告/账号体系硬搬到 iOS

## 0. 结论摘要

- 不建议整体移植唔语。iOS 当前在书源数量、多源搜索、播放器、缓存、UI、登录/VIP 上都更完整；唔语的独特价值主要是书目元数据字段、懒人/番茄等垂直书源、书架批量管理、搜索历史、听书统计。
- 音频直链已覆盖：iOS QingtingSource.audioExtractor() 已实现 audio.qtfm.cn HMAC-MD5 签名（shared/src/commonMain/kotlin/com/local/audiobook/core/engine/QingtingSource.kt:473-507），唔语内存里的 audio.qtfm.cn/audiostream/redirect/455767/23555934 与 vohwod-client-sign.qtfm.cn/m4a/... 可作为回归测试 fixture，不需要新功能。
- login/VIP/Shark 不直接移植：唔语 flutter.token JWT、/user/login、SharkEnc/app.sojan.top:7730/privileges 属于唔语自有后端/账号体系；iOS 使用喜马拉雅官方 WebView 登录 + VipStatusProbe，两者账号/Cookie/权益模型不同。AOT 方法只作逆向参考，不进入 iOS 运行时。
- 最高性价比：先做书目元数据补全（P1，低成本）、详情页换源入口（P2）、书架批量管理/搜索历史（P2）；懒人/番茄/本地文件源收益大但成本/风险高，放 P2/P3。

## 1. 打分方法

- 影响 I（1-5）：5 = 直接解决缺失内容/播放；3 = 明显改善体验；1 = 纯装饰。
- 成本 C（1-5）：5 = 新书源/新后端/跨模块；3 = 多文件；1 = 改文案/单点 UI。
- 风险 R（1-5）：5 = 反爬/登录/版权/服务端依赖高；3 = 第三方接口可能改版；1 = 本地/纯 UI。
- 综合分 = I×2 − C − R；P0 >=6；P1 4-5；P2 2-3；P3 <=1。分值是指南，不是自动决策。

## 2. 总差距矩阵

| 能力 | 唔语 1.3.14 | iOS 1.5.42 现状 | 差距判断 | I | C | R | 分数 | 优先级 |
|---|---|---|---|---:|---:|---:|---:|---|
| 音频直链（蜻蜓） | audio.qtfm.cn/audiostream/redirect/... + vohwod-client-sign m4a | QingtingSource.audioExtractor() 已用 HMAC-MD5 生成同域签名 URL | 已覆盖；可加 fixture | 2 | 1 | 1 | 2 | P2 |
| 音频直链（喜马） | mobwsa/自建接口 | XimalayaAudioExtractor + 登录 Cookie | 已覆盖 | 2 | 1 | 1 | 2 | P2 |
| 登录 | 自建 JWT /user/login、/user/loginCheck | 喜马拉雅 WebView 登录 + Cookie 同步 | 体系不同，不移植 | 1 | 5 | 5 | -8 | P3/N/A |
| VIP/Shark | SharkEnc、app.sojan.top:7730/privileges、x-shark-key | VipStatusProbe + SharedBridge.vipStatus() 已覆盖喜马 VIP | 不移植；页面型入口不属于核心 | 2 | 4 | 4 | -4 | P3/N/A |
| AOT 方法 | UserApiV2.login 0x5aa85c、SharkEnc.enc 0x3f937c | 已有 XmSignEngine、XimalayaAudioExtractor | 仅作参考，不进入 iOS | 1 | 1 | 1 | 0 | P3 |
| 书目字段 | performer/category/score/view/lick/paymentType | Book 只有 author/cover/intro/playCount；BookCard 无 performer/category/score | 真实缺口 | 4 | 2 | 1 | 5 | P1 |
| 详情换源 | SourceList 支持按来源切换 | 播放器 sourceSwitcher 可换源；详情页无直接入口 | 小缺口 | 3 | 2 | 2 | 2 | P2 |
| 书架管理 | 编辑/单本删除/清空书架 | 收藏/最近可删单条；无批量编辑/清空 | 小缺口 | 3 | 2 | 1 | 3 | P2 |
| 搜索历史 | 本地保存搜索历史 | ShelfView 无搜索历史 | 小缺口 | 2 | 1 | 1 | 2 | P2 |
| 懒人听书 | lr 源（m.lrts.me/ajax/searchBook） | 无原生 lr 源；模板站不覆盖 lrts.me | 中等缺口 | 4 | 3 | 3 | 2 | P2 |
| 番茄畅听 | fq 源，19 位 entityId | 无原生 fq 源 | 中等缺口，API 少 | 4 | 4 | 4 | 0 | P3 |
| 本地文件/ty | ty 本地文件源；书架 3 本 | iOS 无本地音频导入/播放；只有在线源 | 产品级缺口 | 4 | 4 | 2 | 2 | P2 |
| 付费/VIP 集标识 | paymentType、sourceList[].payTag | Episode.playable/hint 已能说明不可播；无付费标签 | 小缺口 | 3 | 2 | 1 | 3 | P2 |
| 听书统计/小红花 | 累计听书、畅听、红花、抽奖 | iOS 无统计页 | 非核心 | 2 | 3 | 2 | -1 | P3 |
| 书架云同步 | /app-book/syncBookshelf 等 | 仅本地 UserDefaults，无 iCloud/远端同步 | 可做，但非阻塞 | 3 | 4 | 3 | -1 | P3 |
| 插件化书源 | plugin/?bundleId=sources.core | SourceRegistry 静态 5 原生 + 模板站 | 架构收益低、成本高 | 2 | 5 | 4 | -5 | P3 |
| 播放器列表/队列 | 播放列表、定时、倍速、片头尾 | PlayerView 有章节/定时/倍速/片头尾/音量/换源 | 已覆盖 | 2 | 1 | 1 | 2 | P2 |
| 下载/缓存 | 只有缓存开关/下载进度记录 | CachePage 有缓存列表/单删/全清 | iOS 更完整 | 1 | 1 | 1 | 1 | N/A |

## 3. 候选优化项

### P1-1 书目元数据补全（I4/C2/R1，分数 5）

- 现状：shared/.../Contract.kt 的 Book 只有 sourceId/bookUrl/title/author/coverUrl/intro/albumId/trackCount/playCount/isFinished；SharedBridge.BookCard 也缺 performer/category/score/lick/paymentType。
- 唔语：AudioBookModel 含 performer/category/score/view/lick/paymentType/sourceList，详情页展示评分/演播/分类；BookConfigInfo 还保存 sourceApi/groupIndex/sourceIndex/doubleSpeed/skipHead/skipEnd。
- 做法：在 Book/BookCard 增加可选字段（默认空/0，兼容旧缓存），从现有源解析；AlbumView 展示演播/分类/评分/播放/点赞，paymentType 决定付费/VIP 徽标；不改变播放链路。
- 风险：旧 Codable 缓存需要 decodeIfPresent；各源字段缺失时留空，不能造假。

### P2-1 详情页换源入口（I3/C2/R2，分数 2）

- 现状：PlayerView 的 sourceSwitcher 已能按书名跨源搜索并换源；AlbumView 没有按钮。
- 做法：把 PlayerView.switchToSource 提取为共享 SourceSwitcher 服务/协议，详情页右上角加入换源；复用现有 SharedBridge.search/bookDetail，不新写网络。
- 风险：同名书匹配可能错书；保持标题匹配 + 用户确认而不是自动切。

### P2-2 书架批量管理（I3/C2/R1，分数 3）

- 现状：ShelfView 有收藏/最近，单条删除；无编辑模式/清空。
- 唔语：书架编辑模式支持单本删除、清空书架。
- 做法：LocalStore 增加 removeFavorites(ids)、clearFavorites()；ShelfView 收藏页加 EditButton/多选；Recent 同样支持清空。
- 风险：清空需要二次确认；不要误删 progress（进度可按 bookUrl 保留或一并清）。

### P2-3 搜索历史（I2/C1/R1，分数 2）

- 现状：ShelfView 没有搜索历史；LocalStore 没有 searchHistory key。
- 做法：LocalStore 增加 searchHistory: [String]（最多 20 条，去重）；搜索提交时写入，书架搜索框聚焦时展示 chips，可单删/清空。
- 风险：用户隐私；提供清除按钮，不跨设备同步。

### P2-4 懒人听书 LrSource（I4/C3/R3，分数 2）

- 唔语证据：source_api=lr、m.lrts.me/ajax/searchBook?keyWord=&pageSize=30&pageNum=1、m.lrts.me/book/、bookpic.lrts.me 封面；lr_cookie_api.dart/lr_search_cookie.dart。
- 现状：SourceRegistry 原生源只有 ximalaya/kuwo/bilibili/qingting/netease；26 个模板站中没有 lrts.me。
- 做法：新增 LrSource（搜索/详情/音频提取），先走匿名接口，登录墙/分页/章节解析按 wuyu 报告补齐；SourceSettings.defaultEnabled 可选加入但不要默认开启。
- 风险：懒人接口可能要求 Cookie/反爬；音频可能加密或需会员；先做搜索+详情可读，音频失败给明确 playable=false/hint，不硬解。

### P2-5 本地文件/ty 源（I4/C4/R2，分数 2）

- 唔语：ty 模块（type=ty&entityId=）实际内存有 3 本；本地文件/本地音乐入口在唔语 UI 存在。
- 现状：iOS 只能从在线源搜索，无 UIDocumentPicker/安全作用域书签导入。
- 做法：新增 LocalFileSource：UIDocumentPicker 选文件夹 → 安全作用域书签 → 递归扫描 mp3/m4a/flac → 按文件夹归书 → 生成本地 Book/Episode；播放用 AVAudioPlayer/现有 Player 的本地 URL 分支。
- 风险：iOS 沙盒/书签失效、iCloud 文件下载、文件名乱码；不做音频转码。

### P2-6 付费/VIP 标签（I3/C2/R1，分数 3）

- 唔语 paymentType（null/0/2）与 payTag（1/4）已有观测；iOS Episode.playable/hint 已能说明不可播，但 UI 没有付费/VIP 徽标。
- 做法：Episode 增加 payTag: Int?（可选），AlbumView 在集数旁显示 VIP/付费，点击仍走原有 hint 弹窗；不改变权限判断。
- 风险：字段含义未最终确认（wuyu 报告标注推测），先只展示不参与决策。

### P3-1 番茄畅听 FqSource（I4/C4/R4，分数 0）

- 唔语：source_api=fq，19 位 7493377599729896510，bp/fq.dart，经 /bp/* 聚合接口。
- 现状：无 FQ 源；番茄接口/签名未完整还原，且 19 位 ID 不能用 Long 精度（wuyu 明确按 string 保存）。
- 建议：暂不做；如要做，先补 /bp/* 端点和 19 位 ID 的字符串契约，做只读搜索/详情，音频不在第一版承诺。

### P3-2 听书统计/小红花（I2/C3/R2，分数 -1）

- 唔语有累计听书 187 小时、畅听/免广告/小红花/抽奖；iOS 无统计页。与听书核心弱相关，且会引入账号/运营逻辑，建议不做或只做本地本周已听小统计。

### P3-3 书架云同步（I3/C4/R3，分数 -1）

- 唔语 /app-book/getBookshelf、/app-book/syncBookshelf；iOS 只有 UserDefaults。
- 可做 iCloud CloudKit 或本地备份导入导出；但需要账号/冲突合并，先不做。

## 4. 明确不移植的项

1. 唔语自建账号/JWT：iOS 用喜马拉雅登录，flutter.token//user/login 没有对应后端；移植会制造第二套账号。
2. Shark 权益页：app.sojan.top:7730/privileges 是唔语会员 WebView，iOS 的 VipStatusProbe 已覆盖喜马会员；不要为它引入外部依赖。
3. AOT 方法级代码：UserApiV2.login、SharkEnc.enc、XEncryptRes.xOption 是唔语自有 API 的协议；只作参考，iOS 不调用。
4. 广告开关/免广告 token/抽奖：iOS 无广告，不上广告 SDK，避免把广告逻辑带入。
5. 插件化源架构：当前 SourceRegistry 静态 5 原生 + 26 模板已足够；插件运行时收益低、成本/维护风险高。

## 5. 建议实施顺序

1. P1-1 书目元数据（1-2 天）：模型 + 3 个源解析 + 详情 UI；不改变网络。
2. P2-2/P2-3 书架批量/搜索历史（1 天）：纯本地、可独立回归。
3. P2-1 详情换源（1-2 天）：抽公共 SourceSwitcher，复用播放器已有逻辑。
4. P2-4 懒人源（3-5 天）：先搜索/详情，音频按章节可播状态返回；先灰度开关。
5. P2-5 本地文件（5-8 天）：产品级，需要单独验收文件权限/后台播放。
6. P3 项按用户反馈再做，不进入本迭代。

## 6. 证据索引

- 唔语功能/字段：docs/research/wuyu-apk-deep-analysis.md 第 4.4/4.5/4.7 节；wuyu-data-model.md 第 3/4/5 节。
- 音频直链：docs/research/wuyu-final-gaps.md 第 1 节；iOS shared/src/commonMain/kotlin/com/local/audiobook/core/engine/QingtingSource.kt:473-507。
- 登录/VIP：docs/research/wuyu-login-final-v3.md；iOS ios/ios-shell/Views/VipStatusProbe.swift、MineView.swift。
- 书源：shared/src/commonMain/kotlin/com/local/audiobook/core/SourceRegistry.kt:150-154；TemplateSites.kt。
- 书目字段：shared/src/commonMain/kotlin/com/local/audiobook/core/Contract.kt:89-92；ios/ios-shell/Shared/SharedBridge.swift:23-41。
- 播放器能力：ios/ios-shell/Views/PlayerView.swift:22-31（章节/定时/倍速/音量/换源/登录/设置）。

---
*本报告只做差距分析，不改共享核心或 iOS 壳代码；分值基于现有报告与源码可见能力，不把未验证的唔语接口当已实现。*
