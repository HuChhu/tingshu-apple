# 摸鱼听书 V1.29 深度逆向分析报告（完整版）

> **SUPERSEDED（历史快照）**：本报告是摸鱼早期静态分析；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环，旧“未完成”段不再代表当前状态。

> 目标：/sdcard/Download/DSH-Go/摸鱼听书-V1.29.apk（58,217,070 bytes）
> SHA-256：abef01e82d0846309c46a0497c46e3d14c8aca974c6cb8f9052423909a7a5595
> 分析时间：2026-11-29 10:56–15:20（Asia/Shanghai）
> 方法：aapt/apksigner/unzip + Craft Android 工具 + MT Manager MCP + 真机 root 数据取证 + 模拟器动态 UI + OkHttp 缓存取证 + DEX 字符串池全量提取。
> 说明：本报告对用户自己的 App 做安全研究；所有 token、设备号、账号标识在正文中均不展开，只描述结构。

## 0. 结论速览

| 项 | 结论 |
|---|---|
| 包名 / 版本 | com.crawler.listener / 1.29 (versionCode 29) |
| 应用名 | 摸鱼听书 |
| 加固 | 360 SecShell（乐固）：application=com.SecShell.SecShell.AW，libSecShell.so / libSecShell-x86.so / assets/libSecShell32 |
| UI 技术栈 | Kotlin + Jetpack Compose（每个页面根节点 ComposeView，XML 布局 0 个，业务文案硬编码在 DEX） |
| DEX | 1 个 classes.dex，110,840,296 bytes；class_def 只有 334 个壳类，但字符串池含 565,534 个字符串、1,115 个 com.crawler.listener 类描述符 |
| 真实架构 | 301 个 UI 类、255 个 network 类、179 个 manager 类、106 个 repository 类、104 个 viewmodel 类、80 个 plugins 类、68 个 plugin 类 |
| 核心业务 | 8 书源聚合（XIAOLAN/懒人、XIAOFAN/番茄、XIAOKU/酷我、XIAOXI/喜马拉雅、ABI/B站、SHUYIN/书音、TINGYOU/听友、ASHU/阿书）+ 榜单/分类/搜索/详情/章节 + 播放器 + 收藏云同步 + 下载 + 123网盘 + 卡密/VIP + 广告奖励 |
| 首页机制 | 不是猜你喜欢，而是榜单驱动：rank_total / rank_new / rank_male / rank_female 四张榜各取前 6 |
| 网络 | 自有后端 http://47.103.62.118/api/app/；响应统一 {code,message,data}，data 为加密串（BodyCryptoEnvelope.encData） |
| 书源 | 插件化：sources.core v35（已完整解密：ChaCha20-Poly1305，361 类 DEX），entry_class=com.crawler.listener.plugins.SourceBundlePlugin；内部 8 个 SourcePlugin，缓存目录 sources.core/XIAOLAN/* |
| 数据保护 | FBE 下 root 直接读 /data/data 也被拒；需切到应用 UID（su 10518）才能取证；prefs/插件缓存可完整落盘 |
| 未完成项 | HTTP body 加密算法与密钥未完全逆出；MYTSDC01 只是 dirscan 缓存容器，不影响插件源码 |

---

## 1. 样本与方法

### 1.1 静态
- aapt dump badging：minSdk 28 / targetSdk 34 / compileSdk 37，27 个权限，232 个组件（180 activity + 1 alias + 20 service + 3 receiver + 28 provider）。
- apksigner verify --print-certs：v1/v2/v3 三套签名，证书 SHA-256 c116a7867a7534e6a0dbe9a0c7c8eded224f6605e09d5b2676c4d384d2082006。
- unzip：2,285 个条目，45 个 assets，1 个 classes.dex，30 个 arm64-v8a native lib。
- Craft android_package_show / android_resources_read：资源表 34,160 条资源记录；业务 strings 资源为 0（全在 DEX）。
- DEX 字符串池全量提取：565,534 条，其中中文 UI 文案 5,565 条；类描述符 1,115 个。

### 1.2 动态 UI
- 模拟器 emulator-5554，Android 16，1440×3168，density 640（4x），adb uiautomator dump + screencap。
- 首页实测 5 个区块；分类页实测 4 页签 + 3 列图标网格；滚动 6,791px ≈ 5 次有效滑动到底；下拉刷新前后 26 个文本节点 100% 一致、y≥1500px 像素差 0%。

### 1.3 Root 取证
- 真机 KernelSU root（uid=0，ksu domain）；/data/data/com.crawler.listener 受 FBE 保护，root 直接 cp 报 Permission denied。
- 切到应用 UID（su 10518）后可读；tar 打包 29MB、662 个文件：shared_prefs 26 个 XML、databases、files/plugin_cache、files/.cache/meta、cache/management_http_cache、app_sodler 等。

### 1.4 网络
- OkHttp 磁盘缓存里有 10 个完整请求 URL 与响应头/加密体；App 自有后端为明文 HTTP，因此无需装证书即可抓路径（本次抓包工具在模拟器代理上未拿到流量，改用缓存取证，结论等价）。
- 插件数据全部走本地 plugin_cache（请求由插件运行时完成），缓存文件可直接读。

---

## 2. 包、签名与加固

| 项 | 值 |
|---|---|
| application class | com.SecShell.SecShell.AW |
| 加固库 | libSecShell.so（arm64）、libSecShell-x86.so、assets/libSecShell32 |
| DEX 壳类 | 334 个 class_def（androidx.constraintlayout 等壳/残留），真实业务类不在 class_def |
| 已恢复的业务类描述符 | 1,115 个 com.crawler.listener.*（来自 DEX 字符串池的 L...; 描述符与 Kotlin 源文件名） |
| Kotlin 源文件名 | 546 个（含 Compose/Ktor/Media3 等库名，业务文件可从包结构筛出） |
| 关键类加载入口 | MainActivity、MytsApplication、com.crawler.listener.plugins.SourceBundlePlugin |

结论：APK 是壳 + 运行时解密结构；静态只能拿到资源、字符串池和类名。业务 DEX 不在 APK 里，由 SecShell 在运行时解密/加载。

---

## 3. 应用架构（从类名与包结构还原）

### 3.1 包统计（com.crawler.listener 下）

| 包 | 类数 | 职责 |
|---|---:|---|
| ui | 301 | Compose 页面、组件、全局拦截器 |
| network | 255 | 自有 API、Ktor、请求/响应加密、模型 |
| manager | 179 | 应用初始化、播放、下载、收藏、配额、安全、更新、广告 |
| repository | 106 | 详情、章节、搜索、榜单、收藏、网盘、公告、更新、额度 |
| viewmodel | 104 | 首页、详情、分类、收藏、播放、榜单、用户 |
| plugins | 80 | 书源插件契约与运行时 |
| plugin | 68 | 插件加载、代理、数据源 |
| utils | 11 | 设备信息、日志、PlaybackService |

### 3.2 页面（ui/screens）

- Home：HomeHeaderKt、HomeViewModel
- AlbumDetailsScreenKt（专辑详情）、DownloadBottomSheetKt、InteractiveHeaderInfoKt
- AlbumSearchScreenKt（搜索）
- AllCategoryScreenKt（全部分类）、SubCategoryDetailScreenKt（二级分类书单）
- FavoritesScreenKt、SyncDialogKt（收藏/云同步）
- PlayerDetailsScreenKt + AudioTextFollowPanelKt（逐句文本）、PlaybackSettingsDialogContentKt、SleepTimerWheelContentKt、SpeedAdjustDialogContentKt、VolumeEnhanceDialogContentKt
- RankScreenKt（榜单）
- UserScreenKt、LoginBottomSheetContentKt、SecurityCenterSheetContentKt（账号/安全中心）
- DownloadManagementScreenKt、DownloadItemState
- Wp123ManagementScreenKt（123网盘管理）

### 3.3 Manager / Repository / ViewModel

Manager（36 个顶层）：AppInitManager、DownloadManager、GlobalWindowManager、LibraryManager、NoticeManager、QuotaManager、SearchManager、SecurityManager、ServerStatusManager、UpdateManager、UserManager、PlaybackManager（Action/Connection/Control/Data/Session/Timer 六个 handler）、AdManager（AdRewardSubmitter/AdSdkCallbacks/AdSdkInitializer/AdSdkPlayer/CardActivateSubmitter）。

Repository（业务 35 个）：AlbumDetailRepository/Handler、ChapterRepository/FetchHandler/PagingHandler、SearchRepository/FetchHandler/SearchHistoryHandler、RankRepository、PluginRepository/SourceSnapshotStore/PluginLoadHandler、Favorites 模型、Wp123Repository/LoginHandler、NoticeRepository、UpdateRepository、HealthRepository、QuotaRepository。

ViewModel（19 个）：Home、AlbumDetail、AlbumList、Category、SubCategory、Favorites、Rank、Player、User、MainActivity、Wp123。

### 3.4 插件运行时

- plugin/manager/SourceManager
- plugin/provider/BuiltInSourcePluginProvider、RemoteSourcePluginProvider
- plugin/runtime/PluginUpdateManager、HostPluginCacheStore、HostPluginEnv
- plugin/adapter/PluginMediaSourceAdapter
- plugin/datasource/ConditionalCacheDataSource、PluginSignDataSourceFactory
- plugins/contract 36 个契约类：SourcePlugin、CategoryApi、CacheApi、RankListResponse、AlbumDetailResponse、ChapterResponse、AudioInfo、AudioTextInfo/AudioTextSegment、FilterGroup/FilterItem、PluginManifest/PluginConfig/PluginEnv/PluginKVStore/PluginCacheStore、PiracyNotice/PiracyBlockedException、PluginQuotaException 等。

---

## 4. 功能地图

### 4.1 首页
- 5 个区块：最近收听 / 总榜 (Top 6) / 新书精选 / 热血男频 / 甜蜜女频。
- 每块 3 列 × 2 行，卡 88×122.25dp，卡间距 16dp，容器 328dp，内边距 16dp。
- 首页由 RankRepository.refreshAll 静默拉榜单；DEX 字符串键：rank_total、rank_new、rank_male、rank_female、rankMap、rankRequestToken、rankSourceIds、rank_storage_prefs、rank_load_more_footer。
- 没有「猜你喜欢」「个性化推荐」实现；只有广告 SDK 的个性化广告开关文案。

### 4.2 榜单
- 16 个榜：总榜、新书榜、男生榜、女生榜、玄幻榜、都市榜、仙侠榜、悬疑榜、穿越榜、古言榜、历史榜、现言榜、系统榜、洪荒榜、灵异榜、年代榜。
- 榜单页支持分类、子分类、加载更多；快照缓存 + 静默更新。

### 4.3 分类
- 4 个页签：男生 / 女生 / 相声评书 / 畅销书。
- 3 列图标网格，tile 104×84dp、图标 56dp、横 8dp、纵 16dp；217 个分类、13 个组：
  - 男生 50：德云社、重生、盗墓、异界、扮猪吃虎、系统流、兵王、官场商战、历史幻想、强者归来、热血军事、玄幻+、都市、争霸、末日、网游竞技、大神作品、科幻空间、仙侠、国漫、废柴逆袭、赘婿、修真、探险、校花、脑洞、天才、灵宠、无限流、斗罗大陆……
  - 女生 50：穿越、医女、甜宠、总裁、女强、逆袭、宅斗、虐恋、快穿、年代、复仇打脸、仙侠奇缘、校园、古言、言情、大神经典、现言、影视原著、重生文、种田、空间、先婚后爱、萌宝、女扮男装、庶女、嫡女、女帝、皇后、公主、王妃……
  - 相声评书 12、畅销书 11、人文 22、历史 18、个人成长 14、情感 10、健康 8、财经 6、生活 6、播客 5、外语 5。

### 4.4 搜索
- 单源/多源搜索（字段：single source、search history、search dispatch）。
- 搜索词必须大于两个字；搜索历史可清空；搜索超时/异常有独立处理。

### 4.5 专辑详情 / 章节
- 详情字段：id/title/author/announcers/coverPath/desc/htmlDesc/status/finishStatus/source/extras/rating/playCount/updateTime/labels。
- 章节接口分页：page_1/page_2…；meta 记录 total/fullList/pages/trackPages/generation。
- 实测「道士不好惹」4,845 集，插件可翻页；App 端 UI 按需加载。

### 4.6 播放器
- PlaybackManager + 6 个 handler；播放状态、播放列表、章节窗口、定时器。
- 功能：睡眠定时（SleepTimerWheelContent、定时停止播放/关闭定时）、倍速（SpeedAdjustDialogContent、全局/单本倍速）、音量增强（VolumeEnhanceDialogContent）、跳过片头/片尾（全局/单本）、反向播放、超强音频保活、音频焦点处理、逐句文本（AudioTextFollowPanel）、智能播放（PlaybackControlHandler.intelligentPlay）。
- prefs：playback_settings（is_reverse_playback、auto_sleep_timer_enabled、is_global_skip_enabled、playback_speed、skip_outro、last_sleep_timer_chapters、global_volume_level、skip_intro、is_global_speed_enabled、last_sleep_timer_minutes、is_global_volume_enabled、super_keep_alive）。

### 4.7 收藏 / 同步 / 云
- FavoritesScreen + SyncDialog；云端模型 CloudAlbum/CloudBookmark/CloudChapter/CloudSession/SyncInfo。
- 字符串：上传收藏同步、下载云端收藏、导入/导出收藏、备份书架、多端同步、冲突合并保留双方。
- 本地 unified_library_prefs 存完整书架（album 元数据、isFavorite、favoriteTime、isPinned、lastViewTime、trackCount、latestTrackTitle、appVersion、volumeLevel、skipIntro/skipOutro、playbackSpeed、session.lastChapter/lastPosition/lastDuration/totalChapters）。

### 4.8 下载
- DownloadManagementScreen、DownloadManager、DownloadItemState；支持云端下载、通知栏进度、暂停/取消、下载后安装、物理校验、断点/缓存。
- 字符串：下载中可在通知栏暂停或取消、下载失败重试、下载完成是否立即安装。

### 4.9 123 网盘
- Wp123ManagementScreen、Wp123Repository、Wp123LoginHandler、Wp123Account。
- 用于解析网盘音频：需添加 123 网盘账号；有当月流量限制、账号过期/失效提示。
- 卡密「聆听卡」可从网盘领取：card_cloud_name=摸鱼听书最新正版安装包、card_cloud_url=https://link3.cc/wamoyu。

### 4.10 卡密 / VIP / 配额
- 卡密预校验 → 看广告 → 正式激活；卡密激活模式跳过今日次数检查。
- 免费章节数默认 5；每天重置；VIP 时长奖励（看广告）；membership/额度校验。
- 字符串：卡密激活成功、卡密校验、VIP 状态、看广告免费领取 VIP 时长、恭喜获得 VIP 时长奖励。

### 4.11 公告 / 更新 / 反馈
- NoticeManager/NoticeRepository；系统公告、已读指纹、展示日期；强制更新/静默更新/插件强制更新。
- 用户反馈、隐私协议、关于、检查更新。

### 4.12 广告与商业化
- AdManager + 多广告 SDK：优量汇(gromore)、穿山甲(pangolin)、快手、百度、tanx、sigmob、华为、广点通、hailiang、zhangyu、taku 等（日志中 20+ adapter）。
- 广告位：开屏、激励视频、插屏、信息流、Banner、全屏视频；奖励发放与卡密激活绑定。
- 字符串：看广告免费领取 VIP 时长、广告未完成观看卡密激活失败、奖励发放中。

### 4.13 账号与安全中心
- 登录/注册/找回密码/修改密码/密保问题/验证码；设备库（登录设备列表、设备上限、强制下线/注销设备）；安全中心。
- API 模型：AuthRequestData/AuthResponse/CaptchaResponse/ChangePasswordRequest/ChangeSecurityQuestionRequest/ResetPasswordRequest/SecurityQuestionRequest/SecurityQuestionResponse/LoginDeviceItem/LogoutDeviceRequest/DeviceStatusResponse/UserResponseData。

---

## 5. 书源插件体系（重点）

### 5.1 插件包 sources.core（已完整解密）
- 配置：files/.cache/meta/cfg_35.dat
- 字段：bundle_id=sources.core、bundle_version=35、min_version_code=28、max_version_code=29、entry_class=com.crawler.listener.plugins.SourceBundlePlugin、sha256=2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c、url=/api/app/plugin/40/download/。
- 下载缓存：cache/management_http_cache/6062a7d85503e0cd1918f80604a7f70d.1，259,466 bytes，application/octet-stream，X-Encrypted: 1，Content-Disposition: filename="res_35.dat"。
- 本地文件：files/.cache/meta/res_35.dat（259,466 bytes，与 HTTP 缓存一致）。
- **加密方案（已逆出并验证）**：ChaCha20-Poly1305，32 字节 key = myts2026jarkey32j7mqdichws7melrd；文件布局 nonce[12] || ciphertext || tag[16]。
- **解密结果**：259,438 字节 ZIP，仅含 classes.dex（659,692 bytes，DEX 039，361 个类），SHA-256 与 cfg_35.sha256 完全一致（2b171e4d…90c6c）；连续 4 次重新下载均得到同一明文 ZIP（每次 nonce 不同）。
- 解密实现：libmediacore.so 的 JNI decryptPluginDatNative([B)[B，JNI 表 0x4fc830 → 函数 0x5a6e4 → worker 0x49a038 → 核心 0x49ac5c；运行时全局 key 对象位于 libmediacore base + 0x505bc8。
- 说明：libcodecutils.so 的 MYTSDC01 与插件无关，是 no_backup/.myts_dirscan/slot_*.dat 的目录扫描缓存容器（20 字节头：magic/version/type/index/len），解析函数 libcodecutils+0x5d5fa4。

### 5.2 插件缓存（已解出，sources.core/XIAOLAN）
目录树（缩进表示层级）：
    sources.core/XIAOLAN/
      categories/root.json               217 个分类（13 组）
      categories/sub/9011_11257.json     二级分类示例
      rank/categories.json               16 个榜单
      rank/list/14685%3A6/page_1.json    总榜 100 条
      rank/list/14714%3A6/page_1.json    新书榜 100 条
      rank/list/14717%3A6/page_1.json    男生榜 100 条
      rank/list/14718%3A6/page_1.json    女生榜 100 条
      detail/94326793.json               专辑详情（含 htmlDesc/labels/rating/playCount）
      chapters/94326793/g1_/page_1.json  第 1 页章节
      chapters/94326793/g1_/page_2.json  第 2 页章节
      chapters/94326793/meta.json        total=4845 / pages / trackPages / generation
- 缓存外层：{schema:2, updatedAt, data:"<JSON 字符串>"}；实际业务 JSON 在 data 内。
- 榜单 ID 与名称完全对应首页四个区块：14685=总榜、14714=新书榜、14717=男生榜、14718=女生榜；HomeViewModel 使用 rank_total/rank_new/rank_male/rank_female 键，结论：首页 = 这四张榜的前 6 条。
- 书源内容来自懒人听书：封面域 bookpic.lrts.me，详情字段 albumId/title/announcers/coverPath/desc/labels/rating/playCount 与懒人接口一致。
- 插件还支持：搜索、分类、榜单、详情、章节、音频、音频文本；CacheApi 用于详情/章节/榜单快照；PluginKVStore 存本地 KV。

### 5.3 插件协议（从 contract 类名还原）
- SourcePlugin（入口）
- CategoryApi（分类/子分类/分类书籍）
- CacheApi（详情/章节/榜单缓存）
- 响应：AlbumDetailResponse、ChapterResponse、RankListResponse、SearchResponse、ApiResponse
- 数据：AlbumItem、ChapterItem、AudioInfo、AudioTextInfo、AudioTextSegment、Category、RankCategory、FilterGroup/FilterItem、LatestChapterInfo、MediaSource
- 异常：PluginAuthException、PluginNetworkException、PluginParseException、PluginQuotaException、PluginNotFoundException、ServerBusyException、PiracyBlockedException、PiracyNotice
- 环境：PluginManifest、PluginConfig、PluginEnv、PluginKVStore、PluginCacheStore、PluginLogger

### 5.4 解密后的插件：8 个书源（这是“摸鱼听书”真正的底牌）

解密 DEX 共 361 个类，入口 SourceBundlePlugin.createSources 会实例化 8 个书源，全部实现同一套 SourcePlugin 接口（search/getRootCategories/getSubCategories/getCategoryAlbums/getRankCategories/getRankList/getRankSubCategories/getDetail/getChapters/getLatestChapters/getAudioUrl/getAudioText/getChapterSnapshot/getPageByTrackId/clearAlbumCache/clearAllCache/invalidateDetailCache/invalidateChapterCache/getTagColorHex/getTagShortName）。

| 源 ID | 类名 | App 内显示名 | 内容平台 | 主要 API 域名 |
|---|---|---|---|---|
| XIAOLAN | XiaoLanSource | AL听书 | 懒人听书 | shapi.mting.info、gzapi.mting.info、www.lanrentingshu.com、m.lrts.me、bookpic.lrts.me |
| XIAOFAN | XiaoFanSource | AF听书 | 番茄小说/番茄畅听 | api5-sinfonlinea.novelfm.com、api5-sinfonlinec.novelfm.com、fanqienovel.com、appp.fdhtbz.cn |
| XIAOKU | XiaoKuSource | AK听书 | 酷我音乐/酷我听书 | search.kuwo.cn、mobi.kuwo.cn |
| XIAOXI | XiaoXiSource | AX听书 | 喜马拉雅 | mobile.ximalaya.com、m.ximalaya.com |
| ABI | AbiSource | AB听书 | B站 | api.bilibili.com、www.bilibili.com、search.bilibili.com |
| SHUYIN | XiaoYinSource | SY听书 | 书音FM | json.hgeuz.cn、file.hgeuz.cn、json.fmfm.pro |
| TINGYOU | AtingSource | TY听书 | 听友FM | json.tingyou8.vip、file.tingyou8.vip、www.tingyou.fm、shapi.mting.info、gzapi.mting.info |
| ASHU | AshuSource | 阿书 | 阿书 | m.mekui.com |

补充：
- XIAOLAN 的 XiaoLanConfig 内置 9 组公共 Header / 设备参数（token、imei、lrid、duId、userMode、nwt、q、mode、Host、User-Agent、Referer、Clientversion），以及两套 API base（shapi/gzapi.mting.info）和网页 base www.lanrentingshu.com；XiaoLanEncrypt 提供 md5/calcSc 签名；封面/详情数据来自懒人（bookpic.lrts.me）。
- XIAOFAN 的 XiaoFanSearchConfig 内置多组“搜索游客/普通账号”的完整 URL 参数、Cookie、User-Agent（含 sid_guard/sessionid 等），并支持 A/B 两条 host（api5-sinfonlinea / api5-sinfonlinec）。
- TINGYOU 的 AtingApiConstants 字段显示它使用 AES-GCM（IV/tag 长度）与 XChaCha20-Poly1305（nonce 24、tag 16）、payload key hex/KV 缓存、guest/payload/play token 等，说明每个源有自己的加密协议。
- 所有源的实现类都包含缓存仓库（XiaoXCacheRepository）与 API 层（XiaoXApiLayer/BaseApi/SearchApi/DetailApi/ChaptersApi/AudioApi/AudioTextApi/CategoryApi/RankApi）。
- 插件 DEX 内还可见 SourceSecurityUtils.calculateSign2、generateSecurityCookies、getStandardAudioHeaders、SourceResponseDecryptor.decryptDataField、NonceGateKt.performNonceGate/performV2TokenVerify，说明插件侧也做宿主签名校验、nonce 门控、响应解密和防盗版异常映射。
- 结论：摸鱼听书不是单一懒人源，而是 **8 源聚合客户端**；首页四张榜只取 XIAOLAN 源（默认当前源），搜索可以跨源（8 个 SourcePlugin 统一调度）。

---

## 6. 网络协议（自有后端）

### 6.1 基址与已确认端点（来自 OkHttp 缓存）
Base: http://47.103.62.118/api/app/

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | /api/app/source/audio/?source_type=alan&book_id=…&chapter_id=…&section=2&entityType=1&pt=0&physical_section=2&tme_id=…&audio_meta=…&sign2=…&time=… | 取音频直链（响应 data 加密） |
| GET | /api/app/check-update/ | 版本更新 |
| GET | /api/app/plugin/?bundleId=sources.core | 插件清单 |
| GET | /api/app/plugin/40/download/ | 插件包下载（binary） |
| GET | /api/app/ad/params/?ad_type=jlgg | 广告参数 |
| POST/GET | /api/app/usage-log-v2/ | 使用记录 |
| GET | /api/app/card/download-info/ | 卡密下载信息 |
| GET | /api/app/card/vip-status/ | VIP 状态 |
| GET | /api/app/notice/v2/?type=system | 系统公告 |
| GET | /api/app/auth/device-status/ | 设备状态校验 |

### 6.2 统一响应与加密
- 所有 JSON 响应外层：{code:200, message:"...", data:"<base64-like 密文>"}。
- DEX 类：BodyCryptoModule、BodyCryptoModule.BodyCryptoEnvelope(encData=...)、ResponseProcessorModule、RequestExecutorModule、PathRouterModule、RetryModule、AuthHeaderModule、TokenModule、TokenStore。
- Token 流程：NonceFetchData(nonce=...) → TokenApplyRequest(sign=...) → TokenApplyData(token=...)/TokenApplyResult；TokenStore 持久化。
- 请求侧：RequestBodyEncryptException、AES/ECB/CBC/GCM 算法字符串齐全；原生侧实际入口是 libmediacore.so 的 decryptResponseNative(String)Ljava/lang/String（JNI 0x4fc818 → 0x5a0bc），以及 encryptANative([BLjava/lang/String;)Ljava/lang/String;（0x4fc800 → 0x43480）；mytsDex20260724CipherKey01234567 只与 MYTSDC01 dirscan 容器有关，不是 HTTP body 密钥。
- 动态抓包（mitmproxy 系统代理 127.0.0.1:8081）：233 条 flow，148 条对 47.103.62.118 的 API 调用，覆盖 plugin/check-update/card(vip-status、download-info)/auth(device-status)/notice/usage/bookmarks(info)/ad；请求头包含 time、cookie(uuid+oaid)、version-name、source-version、sv、pkg-id、User-Agent: ktor-client。
- 动态抓包得到的响应 data 长度 166–384B，全部 Base64 密文；AES/ChaCha20/XChaCha20 静态 key 尝试均失败，明文 JSON 未恢复。
- 结论：API 协议已还原到路径+参数+信封结构+token/nonce 模块层级；body 的具体密钥仍在 libmediacore.so 的 native key 对象中，需运行时 hook（见 §11）。

### 6.3 API 模型清单（52 个）
- 广告：AdParamsData/Response、AdRewardData/Response、AdSdkConfigData/Response、AdTodayCountData/Response、AdPositionParam、AdPreReportRequest。
- 账号/安全：AuthRequestData、AuthResponse、CaptchaResponse/Data、ChangePasswordRequest、ChangeSecurityQuestionRequest、ResetPasswordRequest、SecurityQuestionRequest/Response/Data、LoginDeviceItem、LogoutDeviceRequest、DeviceStatusResponse/Data、UserResponseData。
- 卡密/VIP：CardActivateRequest/Data/Response、CardActivateAdRequiredConfig、CardConfirmActivateRequest、CardDownloadData/Response、CardPreliminaryCardInfo、CardPreliminaryValidateRequest/Data/Response、VipAcquireAdReward、VipAcquireConfig、VipStatusData/Response。
- 书库/同步：CloudAlbum、CloudBookmark、CloudChapter、CloudSession、SyncInfo、SyncResponse、BookmarkRequest、UploadRequest。
- 其它：NoticeRequest/Data/Response、PluginRequest、UpdateRequest/Data/Response、HealthRequest/Data/Response、UsageLogRequest、CommonResponse、PiracyPopupData、DirectDownloadInfo、DownloadData。

---

## 7. 数据存储与用户数据模型

### 7.1 SharedPreferences（26 个 XML）
| 文件 | 关键键 | 说明 |
|---|---|---|
| unified_library_prefs.xml | unified_book_list、last_favorites_update_time、migration_done_v19_to_v110、migration_done_source_v19 | 书架/收藏/进度大 JSON：album 元数据 + isFavorite + favoriteTime + isPinned + lastViewTime + trackCount + latestTrackTitle + playbackSpeed + session（lastChapter/lastPosition/lastDuration/totalChapters） |
| playback_settings.xml | playback_speed、skip_intro、skip_outro、is_reverse_playback、auto_sleep_timer_enabled、is_global_skip_enabled、global_volume_level、super_keep_alive 等 12 项 | 全局/单本播放设置 |
| playback_buffer_prefs.xml | book_session_XIAOLAN_94326793、playback_session_v2 | 播放会话/缓冲位置 |
| myts_v2_token_store.xml | v2_token、v2_expires_at_ms、v2_uuid、v2_device_id | v2 token（加密串，不展开） |
| quota_prefs.xml | card_expire_time、daily_consumed_ids、free_chapter_count、last_reset_day、is_permanent、card_cloud_name、card_cloud_url | 卡密/免费章节额度（默认 5） |
| plugin_storage_sources.core.xml | entity_type_* ×451 | 插件实体类型映射（book → entityType） |
| sskj.preferences.xml | app_config_snapshot、private_info_snapshot | 已安装应用检查 bundle 列表（含京东/淘宝/拼多多/美团/支付宝/抖音/快手/小红书/通义/优酷/夸克/百度网盘等） |
| sskj_ext_config.preferences.xml | full_scan_cache、mediation_config_snapshot、observed_all_path_* | 全量已安装包扫描 + 广告聚合配置 |
| app_time_prefs.xml | first_install_time | 首次安装时间 |
| data_cache_prefs.xml | uuid、username | 本地标识（不展开） |
| com.crawler.listener_SP.xml | launch_times、first_launch_time、forbid_times、last_forbid_day | 启动/封禁计数 |
| notice_cache_prefs.xml | last_read_notice_id、last_shown_date_10、last_read_notice_fingerprint | 公告已读 |
| adset_init_info.xml / ad_sdk_config_prefs.xml / ksadsdk_* | app_key、ad_pos_id、platform_code 等 | 广告 SDK 配置（含 appId） |

### 7.2 数据库与缓存
- databases/exoplayer_internal.db：播放器内部缓存（90KB）。
- files/plugin_cache/sources.core/XIAOLAN/*：书源响应缓存（538KB，10 个 JSON）。
- files/.cache/meta/res_35.dat：插件包（259,466 bytes，加密容器）。
- files/.cache/meta/cfg_35.dat：插件清单（明文 JSON，见 §5.1）。
- cache/management_http_cache：10 个 API 请求 + 响应（含加密 body）。
- cache/coil3_disk_cache：封面图片缓存（Coil 3）。
- files/Logs：广告 SDK 埋点（应用/设备/广告 SDK 版本）。

---

## 8. 安全、反调试与反破解

### 8.1 已确认的防护点
- 安装包签名校验：字符串「安装包签名校验失败」「安装包权限校验失败」「完整性校验失败」「无签名注入」。
- 破解检测：字符串「检测到破解版应用」「触发盗版」「音频解析返回盗版」「盗版音频」。
- 模拟器/多开检测：字符串「检测到模拟器环境」「环境风险预检命中模拟器（mask…）」「应用多开环境」「检测到未知安全威胁，请尝试在真机环境中重新启动」；文件检查路径包括 /system/app/Superuser.apk、/system/app/bluestacksHome.apk、/sys/module/goldfish_sync、/sdcard/.imei.txt、/sdcard/key.txt。
- VPN/代理检测：字符串「检测到VPN连接」「是否设置了代理」。
- 风险环境熔断：「业务熔断：检测到环境安全风险」「后台业务初始化挂起：检测到风险环境」「检测到安全拦截异常，立即熔断不再重试」。
- 设备库：启动设备状态校验、登录设备上限、注销设备；DeviceStatusResponse/LoginDeviceItem。
- 网络请求签名：GlobalSecurityInterceptor、PluginSignDataSourceFactory、Nonce + TokenApply(sign=...)、BodyCryptoEnvelope。
- 插件签名：ApkSignatureVerify verify plugin signature、PluginSignDataSource。
- 代码容器：MYTSDC01（libcodecutils.so），插件 res_35.dat 加密；360 SecShell 保护主 DEX。

### 8.2 取证影响
- 真机 root 也无法直接读 /data/data（FBE），必须切到应用 UID；app 检测到模拟器/风险环境会挂起后台初始化，但不影响已缓存页面。
- 这解释了为什么第一次进入 App 时会有「后台业务初始化」「环境检测」等日志。

---

## 9. Native 与资源

### 9.1 arm64-v8a 主要库（30 个）
- 360 壳：libSecShell.so、libSecShell-x86.so
- 自研：libcodecutils.so（11MB，含 MYTSDC01 容器 magic）、libaudiosupport.so（11MB，音频解码/播放）、libmediacore.so（5.2MB）、libavmdl_lite.so、libssplayer.so
- 广告 SDK：libOSETSDKProtected、libPglbizssdk_ml、libkcbwAliAgainstId、liboctopus、libpanglearmor、libqmcheat、libsgcore、libshenshi、libtanx、libti-monitor、libtobEmbedEncrypt、libtt_ugen_layout、libttmplayer_lite 等
- 其它：libandroidx.graphics.path、libdatastore_shared_counter

### 9.2 Assets
- assets/meta-data/manifest.mf：41KB，加密/签名清单（非明文）
- assets/*.dat：44KB ×2（广告/配置）
- assets/hailiang：944KB（广告 SDK）
- assets/lottie_json/*、assets/dark/*、assets/saio_res/*（图标）
- assets/vconsole.min.js、assets/test.html、assets/mama.js：调试/遗留文件（vConsole 是 H5 调试器）

---

## 10. 与「我的听书」的对照（借鉴/不借鉴）

### 建议借鉴（已落地 1.5.42）
- 首页 5 区块顺序：最近收听 → 总榜 → 新书 → 男生 → 女生。
- 每块 3 列 × 2 行、卡 88×122.25dp、间距 16dp、容器 328dp、5:7 封面、右上角播放量。
- 分类页 4 页签 + 3 列图标网格（tile 104×84、图标 56、横 8/纵 16），二级书单三列小卡。
- 首页内容「榜单驱动」：总榜/新书/男生/女生；我们已用官方榜 + 新书 + 猜你喜欢 + 口味分区替代（不直接抄它的固定四榜）。

### 不借鉴
- 下拉不刷新（实测 0 变化）；我们保留下拉/换一批。
- 没有个性化设置/猜你喜欢；我们保留偏好设置 + 本地播放/收藏口味。
- 固定 5 块、不无限续页；我们保留部分分区 + 兜底源。

### 可继续借鉴（下一版）
- 榜单总数 16 个（总榜/新书/男生/女生/玄幻/都市/仙侠/悬疑/穿越/古言/历史/现言/系统/洪荒/灵异/年代）——我们的榜单页可扩成同样分类。
- 分类 217 个（13 组）比我们 18 个顶层分类更细；可参考其组名与子分类词表。
- 播放器：睡眠定时轮盘、倍速调节、音量增强、逐句文本、反向播放、超强保活。
- 收藏云同步/导入导出、123 网盘解析、卡密/VIP 体系（产品层面参考）。

---

## 11. 局限与未完成

1. 主 DEX 被 360 SecShell 保护，静态只能恢复类名/字符串，不能恢复主业务方法字节码；主 DEX 方法级伪代码未还原。插件 DEX 已完整解密（361 类），可直接反编译。
2. HTTP 响应 data 加密：已确认 BodyCryptoEnvelope/nonce/token 模块与 libmediacore.decryptResponseNative（0x5a0bc）入口，但 AES key/IV 未恢复；API 响应明文未全量取得（只拿到了加密信封、请求头、路径、参数）。
3. Frida 动态：设备 frida-server 17.25.0 可枚举进程，但默认名称/端口被 360 SecShell 检测导致 30–60 秒内 SIGSEGV；改名 .fsd + 27043 仍无法 attach/spawn，frida-dexdump 无产出。root 内存扫描 1,800 个区域未发现标准 DEX magic；base.vdex 只有 334 个壳类。
4. MYTSDC01 仅用于 no_backup/.myts_dirscan 缓存容器，不是插件容器；其 payload key/IV 未恢复，但不影响插件源码（res_35 已用 ChaCha20-Poly1305 解密）。
5. 插件 DEX 的内容已解出（8 个源、361 类、全部 API 域名和大部分常量）；部分源（XIAOFAN）内置搜索账号/Cookie 属于敏感凭据，本报告只说明存在，不展开值。
6. 本报告只针对用户提供的 V1.29 APK；不同版本可能改 key/接口（插件 key 与版本相关）。

## 12. 附录文件

- docs/research/moyu-apk-analysis.md（首版布局逆向，508 行）
- docs/research/moyu-classes.txt（1,115 个业务类描述符）
- docs/research/moyu-ui-strings.txt（5,565 条中文 UI 文案）
- docs/research/moyu-api-endpoints.txt（10 个已确认 API URL）
- docs/research/moyu-api-models.txt（52 个 API 模型类）
- docs/research/moyu-plugin-xiaolan.md（XIAOLAN 榜单/分类/缓存摘要）
- docs/research/moyu-data-inventory.md（26 个 SharedPreferences 全键名、目录树、>1KB 文件清单）
- docs/research/moyu-native-crypto.md（ChaCha20-Poly1305、libmediacore JNI、MYTSDC01 更正）
- docs/research/moyu-dynamic-capture.md（mitmproxy 148 条 API、Frida 失败记录、内存扫描）
- docs/research/moyu-source-plugin-matrix.md（8 源类/域名/能力矩阵）
