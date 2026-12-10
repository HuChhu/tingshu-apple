# 唔语 1.3.14 静态分析报告（task-33）

> 调研时间：2026-11-29 15:55–17:25（Asia/Shanghai）
> 执行：re-moyu（逆向小组）
> 目标 APK：/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk
> APK 大小：59,062,504 bytes；SHA-256：7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031
> 解包目录：/tmp/wuyu-dex/、/tmp/wuyu-assets/、/tmp/wuyu-libapp.so、/tmp/wuyu-apk/lib/arm64-v8a/
> 性质：只读静态分析，不改项目代码，不安装额外软件（blutter 为临时工具，构建失败已停止）。
> 关联报告：同目录 wuyu-native-assets.md（task-35）已给出 native/assets 的独立结论，本报告引用其证据并在第 5 节独立复核。

## 0. 结论速览

1. **唔语是 Flutter App，不是 DEX 业务 App。** 5 个 DEX 都能正常解析（46,221 个类、276,616 个字符串，全部 checksum_ok），但 app.shengshe.top 只有 5 个类（MainActivity + 4 个 R 类）。真正的业务代码在 lib/arm64-v8a/libapp.so 的 Dart AOT 快照。
2. **Flutter 版本：Dart 3.12.2 (stable) (Tue Jun 9 01:11:39 2026 -0700) on "android_arm64"**；libapp.so 的 Dart snapshot build id = ace654289f5abc240509fc941453ebc5，FullAOT，压缩指针，product/no-code-comments。
3. **libapp 可读字符串约 2.6 万条**：本机 strings -a -n 5 得到 26,412 条；task-35 记录 26,133 条（统计口径差异）。其中 package: 引用 1,282 条、package:shengjian 唯一源文件 110 条，业务包名是 shengjian，覆盖 api、views、controller、services、request、models、router 等。
4. **DEX 主要是壳、Flutter embedding 和广告 SDK**：主要第三方为快手广告、Mintegral/MBridge、Google AdMob/Firebase、百度、倍孜、Sigmob、京东、阿里 Tanx、字节/Pangle、Vlion、com.xlx、SMJ 等；详细类清单见 wuyu-classes.txt。
5. **Manifest 256 个组件、38 个权限**：198 activity、26 service、22 provider、8 receiver、2 activity-alias；8 个 exported；含 REQUEST_INSTALL_PACKAGES、QUERY_ALL_PACKAGES、SYSTEM_ALERT_WINDOW、READ_PHONE_STATE、位置、录音等广告/统计常见权限，以及一个拼写错误的 android.permissio.WRITE_EXTERNAL_STORAGE。
6. **assets/1561739095 是完整 Pangle/字节广告插件 APK**（com.byted.pangle 6.4.1.5，216 entries，classes.dex 7,512,100 bytes / 7,269 类）；不是加密 DEX。
7. **assets/zlsioh.dat 是自定义分段容器**（0x60 字节头 + 至少两段 zlib；第二段解压为 Jetifier 映射 194,298 bytes）；**novel_reader_boot_classes.zip 是百度阅读器/FBReader 启动类清单**（38,401 bytes / 820 行 / 437 唯一类）；**supplierconfig.json 只有 vivo appid**。
8. **Dart 层已能看到页面、路由、状态模型、书源适配器和 API 路径**：页面包括主/首页、音频主页、音频详情、播放器、播放器悬浮层、搜索、排行榜、登录/注册、我的、播放历史、设置、广告设置、个人中心；GetX 路由与 API 路径见第 4 节，完整列表见 wuyu-urls.txt。

---

## 1. APK 总览与签名

| 项 | 值 | 证据 |
|---|---|---|
| 文件 | 唔语1.3.14.apk | 附件路径 |
| 大小 | 59,062,504 bytes | ls -la |
| SHA-256 | 7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031 | sha256sum |
| package | app.shengshe.top | aapt dump badging |
| versionName / versionCode | 1.3.14 / 2082 | aapt、craft |
| minSdk / targetSdk / compileSdk | 24 / 33 / 35 | aapt badging |
| application label | 唔语 | aapt |
| application class | android.app.Application | craft manifest |
| allowBackup / extractNativeLibs | false / false | craft manifest |
| usesCleartextTraffic | true | craft manifest |
| ZIP 条目数 | 4,782 | task-35 / unzip |
| DEX | classes.dex … classes5.dex（5 个） | unzip -l |
| 签名 | v2；CN=xin；SHA-256 3caee1b350f8151c485397e9ca41870409cc5cca0a98f864569c7b9b6f77ab6d | apksigner verify --print-certs |
| 证书有效期 | 2024-06-03 → 2270-11-01（UTC） | craft signing |

> 注：证书 subject 各字段为 Unknown，签名 scheme 只有 v2；这是常见二次打包/自签名发行形态，不代表 APK 不可信，只说明与官方商店签名链路不同。

---

## 2. 5 个 DEX 全量结构

### 2.1 DEX 统计（自写 DEX 解析器；class_defs + type_ids）

| DEX | 文件大小 | 类数 | 字符串数 | 主要包/角色（Top 前缀） |
|---|---:|---:|---:|---|
| classes.dex | 8,582,784 | 8,430 | 64,154 | androidx.media3 2533、androidx.core 1317、androidx.datastore 457、aegon.chrome 451、com.kwad 441、androidx.appcompat 407、androidx.window 268、androidx.novel 231；含 app.shengshe.top.MainActivity |
| classes2.dex | 7,998,656 | 7,597 | 60,243 | com.beizi 1310、com.baidu 1307、com.alimm 1202、com.bytedance 891、cn.vlion 782、com.bumptech 559、com.czhj 551、com.kwad 431、com.ss 369 |
| classes3.dex | 7,391,180 | 10,162 | 42,463 | com.kwad 4284、com.google 3613、com.jd 1226、com.kuaishou 232 |
| classes4.dex | 8,999,416 | 9,242 | 60,564 | com.mbridge 3785、com.kwad 2353、com.sigmob 1283、com.kwai 398、com.sjm 306、com.qq 162、com.liulishuo 83、com.ryanheise 83 |
| classes5.dex | 8,072,500 | 10,790 | 49,192 | io.flutter 1006、com.windmill 873、kotlinx.coroutines 739、com.xlx 715、com.ss 473、org.checkerframework 366、单一字符混淆包 312、com.baidu 167、okhttp3 129、kotlin 95 |
| **合计** | **40,324,536** | **46,221** | **276,616** | 5 个 DEX 的 DEX version 均为 037，checksum_ok=true |

> 证据：/tmp/wuyu-dex/classes*.dex；附录 wuyu-classes.txt 是 46,221 行完整类名（每行格式为 DEX 文件名 + TAB + 类描述符）。所有 DEX 均未加壳，可直接用 DEX 解析器读取 class_defs；这与主业务逻辑在 Flutter libapp.so 的事实一致。

### 2.2 app.shengshe.top 的类（全量 5 个）

| 类 | 角色 |
|---|---|
| app.shengshe.top.MainActivity | 唯一启动 Activity；superclass 为 com.ryanheise.audioservice.AudioServiceActivity（Flutter audio_service 插件） |
| app.shengshe.top.R$drawable | 资源 ID 类 |
| app.shengshe.top.R$mipmap | 资源 ID 类 |
| app.shengshe.top.R$string | 资源 ID 类 |
| app.shengshe.top.R$style | 资源 ID 类 |

结论：DEX 中没有业务逻辑类，MainActivity 只负责 FlutterEngine 宿主与 audio_service 接入；业务在 libapp.so。

### 2.3 第三方 SDK 明细（按类名前缀计数）

| SDK / 包前缀 | 类数 | 判断依据 |
|---|---:|---|
| com.kwad.* | 7,509 | 快手广告 SDK（KsAd） |
| com.mbridge.* | 3,785 | Mintegral / MBridge |
| com.google.* | 3,613 | Google AdMob + Firebase / Play Services |
| androidx.media3.* | 2,533 | Media3 / ExoPlayer |
| com.baidu.* | 1,474 | 百度 Mobads + 百度阅读 SDK |
| com.beizi.* | 1,310 | 倍孜广告 |
| com.sigmob.* | 1,283 | Sigmob 广告 |
| com.jd.* | 1,226 | 京东广告 SDK（含 libane.so） |
| com.alimm.* | 1,202 | 阿里 Tanx 广告 |
| io.flutter.* | 1,006 | Flutter embedding / plugin |
| com.bytedance.* | 891 | 字节 / Pangle / 穿山甲 |
| com.windmill.* | 873 | Mintegral 相关（windmill） |
| com.ss.* | 847 | 字节系 SDK 公共库 |
| cn.vlion.* | 782 | Vlion 广告 |
| kotlinx.coroutines.* | 739 | Kotlin 协程 |
| com.xlx.* | 715 | 第三方 SDK（具体厂商未确认；类名均为 com.xlx） |
| kotlin.* | 1,322 | Kotlin 标准库 |
| com.bumptech.* | 559 | Glide 图片加载 |
| com.czhj.* | 551 | 广告/工具 SDK（未确认具体产品） |
| com.ryanheise.* | 83 | audio_service Flutter 插件 |
| cn.sealh.* | 71 | SealH WAP SDK |
| com.sjm.* | 306 | SMJ 广告 SDK（与 assets/sjmconfig 对应） |

> 以上是类名前缀统计，不是 SDK 价值判断。DEX 中大量单字符混淆包（如 ᐝ.ᐝ 312 个）是广告 SDK 的 R8/ProGuard 产物。

### 2.4 DEX 中的 URL（173 条唯一，详见 wuyu-urls.txt）

DEX 的 URL 绝大多数是 SDK 配置/广告/媒体地址，不代表唔语业务接口。Top host：

| Host | 次数 | 归属 |
|---|---:|---|
| wise-novel-authority-logo.cdn.bcebos.com | 20 | 百度小说封面 CDN |
| p1-lm.adkwai.com | 15 | 快手广告 |
| static.yximgs.com | 15 | 快手 CDN |
| adservice.sigmob.cn | 5 | Sigmob 广告 |
| novelapi.baidu.com | 4 | 百度小说 API |
| videoproxy.tanx.com | 4 | 阿里 Tanx |
| boxnovel.baidu.com | 3 | 百度小说 |
| api-v3.mentamob.com / api-gray-v3.mentamob.com | 2+1 | Mentamob 广告配置 |
| api.spstmind.com | 1 | SMJ/广告配置 |
| sdk.hzsanjiaomao.com / changemaker.hzsanjiaomao.com | 1+1 | 广告 SDK 配置 |

完整 173 条（含 adkwai、sigmob、tanx、百度、Google/Firebase 等 SDK 文档地址）见 wuyu-urls.txt 的 DEX URL 段。

### 2.5 DEX 资源表

| 项 | 值 |
|---|---:|
| aapt dump --values resources 行数 | 80,601 |
| 资源类型数 | 17 |
| 资源条目总数（各 type entryCount 之和） | 14,604 |
| string 资源名（唯一） | 1,370 |
| layout 资源名（唯一） | 1,129 |
| 资源中文值（含 CJK 行） | 1,211 行 / 去重 998 条 |
| 业务专属 layout（app 命名） | 0；layout 均来自 SDK/百度阅读器（activity_beizi_*、aw_*、oct_*、oset_* 等） |

资源表里的中文多数来自百度阅读 SDK/广告 SDK（如阅读设置、字号、翻页、章节等），不是 Flutter 的 UI 文案；Flutter 业务文案在 libapp.so 字符串池，见第 4 节。

---

## 3. Manifest 组件与权限

### 3.1 组件统计（craft android_package_show）

| kind | 数量 |
|---|---:|
| activity | 198 |
| service | 26 |
| provider | 22 |
| receiver | 8 |
| activity-alias | 2 |
| **合计** | **256** |

包前缀 Top（按组件名）：

| 前缀 | 组件数 | 说明 |
|---|---:|---|
| com.baidu.* | 51 | 百度广告/阅读 SDK |
| com.xlx.* | 44 | XLX SDK |
| com.kwad.* | 35 | 快手广告 |
| com.byted.* / com.bytedance.* | 28+16 | 字节/Pangle |
| com.ss.* | 14 | 字节公共库 |
| com.qq.* | 8 | 腾讯优量汇 |
| com.sjm.* | 7 | SMJ |
| com.sigmob.* | 7 | Sigmob |
| cn.vlion.* | 7 | Vlion |
| com.google.* | 6 | AdMob/Firebase |
| com.mbridge.* / com.windmill.* | 6+5 | Mintegral |
| com.beizi.* | 5 | 倍孜 |
| com.alimm.* | 4 | 阿里 Tanx |
| com.ryanheise.* | 2 | audio_service |
| app.shengshe.top | 1 | MainActivity |

### 3.2 8 个 exported 组件

1. app.shengshe.top.MainActivity（activity，MAIN/LAUNCHER）
2. com.ryanheise.audioservice.AudioService（service）
3. com.ryanheise.audioservice.MediaButtonReceiver（receiver）
4. androidx.profileinstaller.ProfileInstallReceiver（receiver，DUMP）
5. com.kwad.sdk.api.proxy.VideoWallpaperService（service，BIND_WALLPAPER）
6. com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityProxy（activity）
7. com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityLiveProcessProxy（activity）
8. com.google.android.exoplayer2.scheduler.PlatformScheduler$PlatformSchedulerService（service，BIND_JOB_SERVICE）

### 3.3 权限（38 个）

REQUEST_IGNORE_BATTERY_OPTIMIZATIONS、INTERNET、ACCESS_NETWORK_STATE、WAKE_LOCK、FOREGROUND_SERVICE、POST_NOTIFICATIONS、FOREGROUND_SERVICE_MEDIA_PLAYBACK、READ_MEDIA_AUDIO、WRITE_EXTERNAL_STORAGE、READ_EXTERNAL_STORAGE、com.google.android.finsky.permission.BIND_GET_INSTALL_REFERRER_SERVICE、com.google.android.gms.permission.AD_ID、ACCESS_ADSERVICES_ATTRIBUTION、ACCESS_ADSERVICES_AD_ID、app.shengshe.top.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION、READ_PHONE_STATE、ACCESS_WIFI_STATE、REQUEST_INSTALL_PACKAGES、SET_WALLPAPER、ACCESS_COARSE_LOCATION、BLUETOOTH、VIBRATE、CHANGE_NETWORK_STATE、QUERY_ALL_PACKAGES、REORDER_TASKS、com.asus.msa.SupplementaryDID.ACCESS、freemme.permission.msa、app.shengshe.top.openadsdk.permission.TT_PANGOLIN、SYSTEM_ALERT_WINDOW、CHANGE_WIFI_STATE、android.permissio.WRITE_EXTERNAL_STORAGE（原文拼写错误，缺 n）、GET_TASKS、ACCESS_FINE_LOCATION、app.shengshe.top.permission.KW_SDK_BROADCAST、READ_PRIVILEGED_PHONE_STATE、LOCAL_MAC_ADDRESS、RECEIVE_BOOT_COMPLETED、RECORD_AUDIO。

> 这些权限主要是广告 SDK（安装包、设备标识、位置、悬浮窗、自启动）与 Flutter 播放/录音插件（READ_MEDIA_AUDIO、RECORD_AUDIO）的组合；没有 READ_CONTACTS / READ_SMS。

---

## 4. Flutter AOT（libapp.so）分析

### 4.1 identify / snapshot 基本信息

| 项 | 值 |
|---|---|
| 文件 | /tmp/wuyu-libapp.so（来自 APK lib/arm64-v8a/libapp.so） |
| 大小 | 9,110,416 bytes；SHA-256 86b2e9b869c855e7849c29d4224328575abcd8c0252bc37e2d6351fc3159252e |
| ELF | ELF64 AArch64 DYN，build-id b718850988dfb527f90d3cfa43b04811 |
| Flutter / Dart | Dart 3.12.2 (stable) (Tue Jun 9 01:11:39 2026 -0700) on "android_arm64"（libflutter.so 内字符串；libflutter 11,580,816 bytes，SHA-256 bc65ea22533619373528334ecab818f8220f2f1136cd09c44fb141d7377f93b2） |
| Snapshot hash | ace654289f5abc240509fc941453ebc5 |
| Snapshot 类型 | FullAOT (kind 3)，VM data 0x340/16,976 bytes；isolate data 0x45c0/3,501,728 bytes；VM instructions 0x360000/92,768 bytes；isolate instructions 0x376a80/5,425,904 bytes |
| 编译特征 | product no-code_comments no-dwarf_stack_traces_mode dedup_instructions no-asan no-msan no-tsan no-shared_data arm64 android compressed-pointers |

### 4.2 字符串池 / 包结构（task-35 的 26,133 与本机复测）

- 本机 strings -a -n 5 /tmp/wuyu-libapp.so = 26,412 条可打印字符串；task-35 报告为 26,133 条（差异来自 strings 版本/统计口径，二者均约 2.6 万条）。
- package: 引用 1,282 条；dart: 引用 233 条；package:shengjian 唯一源文件 110 条。
- package 顶层前缀（出现次数）：flutter 421、pointycastle 164、lottie 152、shengjian 110、get 44、asn1lib 23、dio 21、flutter_cache_manager 21、rxdart 21、sqflite_common 17、archive 16、intl 16、material_color_utilities 16、webview_flutter_platform_interface 12、file 12、http 11、webview_flutter_android 10、firebase_core_platform_interface 10、path 10、source_span 9、qr 9、vector_math 8、encrypt 7、reorderables 7、collection 6、permission_handler_platform_interface 6、crypto 6、flutter_localizations 6、qr_flutter 5、internet_connection_checker 5。
- shengjian 目录分布：views 57、api 22、widgets 7、controller 4、utils 4、根目录 3（main.dart/home_screen.dart/splash_page.dart）、request 3、services 3、models 2、router 2、ads 1、logger 1、time_app 1。

关键业务源文件（110 个完整列表见附录 wuyu-classes.txt 中 package:shengjian 的上下文；报告只列代表）：

| 目录 | 代表文件 |
|---|---|
| 入口 | main.dart、home_screen.dart、splash_page.dart、time_app/lib/main.dart |
| API | api/audio.dart、api/auth_network.dart、api/crypto.dart、api/flower_api.dart、api/hot_top.dart、api/other_platform_api.dart、api/update.dart、api/user_api.dart、api/user_api_v2.dart、api/xm_parser.dart、api/xm_search.dart、api/sj_nest/feedback_manage_api.dart、api/sj_nest/setup_api.dart |
| 书源 | api/bp/aggregation_api.dart、api/bp/bp.dart、api/bp/fq.dart、api/bp/lr.dart、api/bp/lr_cookie_api.dart、api/bp/lr_search_cookie.dart、api/bp/qt.dart、api/bp/ty.dart、api/bp/xm.dart |
| 请求 | request/base_api.dart、request/net_check.dart、request/request.dart |
| 服务 | services/audio_handler.dart、services/net_access.dart、services/playback_resume_policy.dart |
| 控制器 | controller/ad_controller.dart、controller/player_history_controller.dart、controller/shark_controller.dart、controller/valid_play_count_controller.dart |
| 页面 | views/audio/views/main/main.dart、views/audio/views/audio_detail/main.dart、views/audio/views/player/Player.dart、views/audio/views/playerOverlay/view/player_overlay.dart、views/audio/views/search/search_list.dart、views/rank/Rank.dart、views/rank/RankDetail.dart、views/login/LoginView.dart、views/login/RegisterView.dart、views/login/xm_view.dart、views/my/my.dart、views/my/play_history.dart、views/my/flower_exchange.dart、views/my/setup/Setup.dart、views/my/setup/AdSetup.dart、views/my/user_center/user_center_view.dart、views/audio/views/updatePopup/UpdatePopup.dart |
| 模型 | views/audio/models/audio_book_model.dart（+ .g.dart）、audio_source_model.dart（+ .g.dart）、book_config_info_model.dart（+ .g.dart）、account_bind_info_model.dart（+ .g.dart）、models/valid_count_info_model.dart（+ .g.dart） |
| 路由 | router/router_main.dart、router/router_middle.dart |

### 4.3 页面与路由

**页面（按源文件/模块）**：主界面 home_screen.dart；启动页 splash_page.dart；音频主页 views/audio/views/main/main.dart；音频详情 views/audio/views/audio_detail/main.dart；播放器 views/audio/views/player/Player.dart；播放器悬浮层 playerOverlay/view/player_overlay.dart；搜索页 search/search_list.dart；排行榜 views/rank/Rank.dart + RankDetail.dart；登录 LoginView.dart / 注册 RegisterView.dart / 喜马登录 xm_view.dart；我的 my.dart；播放历史 play_history.dart；鲜花兑换 flower_exchange.dart；设置 Setup.dart + 广告设置 AdSetup.dart；个人中心 user_center_view.dart；更新弹窗 UpdatePopup.dart。

**GetX 路由（从字符串池精确匹配到的页面 route）**：

| Route | 用途（按命名） |
|---|---|
| /AudioPlayerScreen | 全屏播放器 |
| /audioDetail | 音频详情 |
| /LoginView | 登录页 |
| /RegisterView | 注册页 |
| /searchList | 搜索列表 |
| /rank/day | 日榜（Rank 页面/接口） |
| /playHistory | 播放历史 |
| /setup | 设置 |
| /adSetup | 广告设置 |

> GetMaterialApp、GetPage、GetPageRoute、GetxController、Bindings、GetView 等字符串都存在，确认路由框架是 GetX（GetX 的 bindings 模式）；router/router_main.dart 与 router/router_middle.dart 是路由表文件，方法级路由映射未由 Blutter 还原（见 4.8）。

### 4.4 状态模型与候选字段

已确认存在的模型类（字符串池中的类名/fromJson 方法）：

| 模型文件 | 字符串证据 |
|---|---|
| views/audio/models/audio_book_model.dart | AudioBookModel、AudioBookModel.fromJson、_AudioBookModelFromJson、_AudioBookModelToJson、audioBookModel、fetchAudioBookModel |
| views/audio/models/audio_source_model.dart | AudioSourceModel、AudioSourceModel.fromJson、_AudioSourceModelFromJson、_AudioSourceModelToJson、_audioSourceModel2MediaItem |
| views/audio/models/book_config_info_model.dart | package:shengjian/views/audio/models/book_config_info_model.dart |
| views/audio/models/account_bind_info_model.dart | package:shengjian/views/audio/models/account_bind_info_model.dart |
| models/valid_count_info_model.dart | package:shengjian/models/valid_count_info_model.dart |

候选状态字段（从 libapp 可读字符串中检索到的 camelCase 标识符，未经对象池/类结构确认，标注“未确认”）：

- 书籍/专辑：bookId、bookName、albumId、sourceId、sourceIndex、sourceApi、sourceUrl、audioSourceModel、sourceList、sourceListDetail、sourceResult、sourceTimeStamp、playUrl、audioUrl、cover、author、announcer、isVip、isVipFree
- 用户/网络：userId、token、_token、baseUrl、ServerBaseUrl、clientToken
- 控制/状态：activeBookId、initWidthBookId、setActiveBookId、getAudioSourceList、updateSourceList、initPlaySource、onSourceListReady

> 这些是字符串级候选字段，不是从 Dart 对象池/类表逐字段解析出来的；用于后续写解析器时定位 JSON key，不应直接当作 API schema。

### 4.5 网络 API 与基础地址

**libapp 内明文域名/基址候选（全部来自字符串池；未做运行时抓包，不确认哪一个是当前生效主域）：**

| 候选 | 字符串 |
|---|---|
| 主 API 候选 1 | https://ap1.mobai12.top |
| 主 API 候选 2 | https://ap1.wuyti.top |
| 备用 IP 1 | https://47.239.185.176 |
| 备用 IP 2 | https://47.76.165.64 |
| 特权/活动 | http://app.sojan.top:7730/privileges |
| 喜马 | https://www.ximalaya.com、https://m.ximalaya.com、https://passport.ximalaya.com、https://pc.ximalaya.com、https://m.ximalaya.com/m-revision/page/album/v2/queryAlbumPage/、https://pc.ximalaya.com/simple-revision-for-pc/album/v1/getTracksList |
| 懒人 | https://m.lrts.me/book/、https://m.lrts.me/search |
| 蜻蜓 | https://app.qtfm.cn/m-bff/v1/channel/、https://app.qtfm.cn/m-bff/v2/channel/、https://search.qtfm.cn/v3/search?include=channel_ondemand&k= |
| 图片 | https://imagev2.xmcdn.com/（喜马拉雅封面 CDN） |

**业务 API 路径（libapp 字符串池精确匹配；共 46 条，完整见 wuyu-urls.txt）：**

| 分组 | 路径 |
|---|---|
| 配置/版本 | /app-config、/app-config/ad、/app-config/checkVersion |
| 书籍/书架 | /app-book/config、/app-book/getBookshelf、/app-book/sync、/app-book/syncBookshelf、/app-client/clearBookShelves、/book-feed-back/add |
| 用户 | /app-user/bindInfo、/app-user/unbindInfo、/user/detail、/user/getQrcode、/user/ints、/user/login、/user/loginCheck、/user/register、/user/updateAdConfig |
| 花/礼/会员 | /flower/exchange、/flower/get、/flower/remain、/flower/remain_time、/flower/start_time、/gift/checkPick、/gift/doublePickCount、/gatekeeper/business-vip-presale-new |
| 榜单/内容 | /rank/day、/bp/get_book_info、/bp/get_group_source_list、/bp/get_source_list、/bp/search2、/bp/url2/、/bp/isD/、/bp/lr/search-cookie、/bp/tyRecentUpdate |
| 懒人旧接口 | /ajax/getBookInfo、/ajax/getBookMenu、/ajax/searchBook |

**判断：**

- /app-*、/user/*、/flower/*、/gift/*、/rank/day、/bp/* 是唔语自有服务接口；/ajax/* 是懒人网页站接口；/page/m/login 是喜马登录页。
- ServerBaseUrl、baseUrl、set:baseUrl、_baseUrl@241184022 等标识符存在，说明 Dart 层有统一的 base URL setter；但字符串池没有把“哪个 URL 对应 _baseUrl”绑定出来——未确认。
- 本报告不对候选主域做连通性测试；task-33 只做静态分析，避免对第三方站点产生请求。

### 4.6 书源枚举（api/bp 目录）

| 文件 | 推断书源 | 证据 |
|---|---|---|
| api/bp/xm.dart、xm_parser.dart、xm_search.dart | 喜马拉雅（Ximalaya） | 域名 ximalaya.com、m.ximalaya.com、passport.ximalaya.com、xmcdn.com；字符串 xm_search/xm_parser |
| api/bp/lr.dart、lr_cookie_api.dart、lr_search_cookie.dart | 懒人听书（LRTS） | 域名 m.lrts.me、m.lrts.me/book、m.lrts.me/search；/ajax/getBookInfo、/ajax/getBookMenu、/ajax/searchBook；路径 /bp/lr/search-cookie |
| api/bp/qt.dart | 蜻蜓 FM（Qingting） | 域名 app.qtfm.cn、search.qtfm.cn；接口 /m-bff/v1/channel/、/m-bff/v2/channel/、/v3/search |
| api/bp/bp.dart、aggregation_api.dart | 聚合/书源基类（BP） | /bp/get_source_list、/bp/get_group_source_list、/bp/get_book_info、/bp/search2、/bp/url2/ |
| api/bp/fq.dart | 番茄（推测，未确认） | 文件命名 fq；未找到域名/接口证据，标未确认 |
| api/bp/ty.dart | 天翼/ty 书源（推测，未确认） | 文件命名 ty；/bp/tyRecentUpdate 只说明有 ty 接口，站点全称未确认 |
| api/other_platform_api.dart | 第三方平台账号（微信/QQ/其他） | 文件命名与登录/绑定逻辑；未展开方法级 |
| api/hot_top.dart | 热门榜/热搜 | 文件命名 |

> 结论：唔语的多书源是 Dart 层的 6 个 adapter 文件（bp/fq/lr/qt/ty/xm）+ aggregation 基类；DEX 不包含书源实现。完整站点/枚举值需要 Blutter 或运行时抓包才能确认（本次未完成）。

### 4.7 加密与安全线索

- package:shengjian/utils/shark_encrypt.dart、api/crypto.dart、controller/shark_controller.dart；字符串含 SharkCrypto、SharkEnc、SharkController、x-shark-key、dio、pointycastle、crypto、encrypt、asn1lib。
- libapp.so 内嵌 base64 PEM BEGIN PUBLIC KEY（约 650 bytes，task-35 定位文件 offset 0x7be2b），配合 pointycastle 的 AES/RSA 实现；私钥不在 APK。
- 结论：Dart 层有自有的 SharkCrypto/SharkEnc 请求签名/加密封装；具体算法（AES 模式、RSA padding、签名头）需对象池/方法级解析，当前只确认库与字符串线索，不冒充已还原算法。

### 4.8 Blutter / 自写解析进展与限制（诚实记录）

- 本机 /tmp/blutter 已克隆（worawit/blutter）；运行 /opt/python/bin/python3 blutter.py /tmp/wuyu-apk/lib/arm64-v8a /tmp/wuyu-blutter --no-analysis：
  - 成功识别 Dart 3.12.2、snapshot ace654...、arm64 android；
  - 进入 dartsdk v3.12.2 sparse-checkout 后 git fetch 报 RPC failed; curl 56 Recv failure / early EOF，Dart SDK 源码未完整拉取，构建停止（未生成 blutter_frida.js/asm/objs.txt）。
- 已尝试的替代：自写 Dart snapshot 头解析（ELF symbol + 快照头 + string 池扫描）已能确认 110 个 shengjian 源文件、1,282 个 package 引用、26,412 条可打印字符串；但 Dart AOT 的类表/方法/对象池未完整解码，报告中的“状态字段/路由映射/加密算法”均标注为字符串级或未确认。
- 复核建议：在 x86_64 机器上安装 cmake/ninja + pyelftools，用 blutter 对 Dart 3.12.2 构建；或使用 reFlutter/IDA 的 Dart AOT 插件；不要把本报告的字符串候选当方法级事实。

---

## 5. assets 检查

### 5.1 assets/flutter_assets（Flutter 资源）

- 目录：assets/flutter_assets/；AssetManifest.bin 935 bytes、FontManifest.json 208 bytes、NativeAssetsManifest.json 45 bytes、NOTICES.Z 118,381 bytes。
- AssetManifest 仅包含：assets/audio/msg.mp3、assets/icons/flower.png、go.png、io.png、noLike.png、wuyu-night.png、wuyu.png、wx.png、assets/lottiefiles/92624-rocket.json、playing.json、packages/cupertino_icons/assets/CupertinoIcons.ttf、packages/fluttertoast/assets/toastify.css/js。
- FontManifest：MaterialIcons-Regular.otf + CupertinoIcons.ttf；NativeAssetsManifest 的 native-assets 为空对象。
- 判断：纯 Flutter UI 资源（图标/提示音/Lottie/字体/Toast CSS），没有业务 JSON、书源配置或加密数据。

### 5.2 assets/1561739095（Pangle 插件 APK）

| 项 | 值 |
|---|---|
| 大小 | 6,568,123 bytes |
| 类型 | 有效 ZIP/APK（PK 03 04） |
| 条目 | 216 |
| 包名 | com.byted.pangle |
| versionName / versionCode | 6.4.1.5 / 6415 |
| minSdk / targetSdk | 21 / 30 |
| application label | keva |
| classes.dex | 7,512,100 bytes；7,269 个类（task-35 用 androguard 复核） |
| 关键 assets | pangle_vp_config.db、csj_armor.config、mapnaveinfoox111.dex、tt_nd、tt_* 图标/lottie |
| 判断 | Pangle/字节广告 SDK 的完整插件 APK；不是加密 DEX，也不是唔语业务插件。classes.dex 后出现的 0x2c 只是 ZIP 本地文件头后的首个压缩字节（逗号） |

> 复核命令：cp /tmp/wuyu-assets/assets/1561739095 /tmp/wuyu-156.apk; aapt dump badging /tmp/wuyu-156.apk 输出 package com.byted.pangle。

### 5.3 assets/novel_reader_boot_classes.zip（百度阅读器启动类清单）

| 项 | 值 |
|---|---|
| 大小 | 3,083 bytes |
| 类型 | 有效 ZIP，1 个条目 novel_reader_boot_classes.txt |
| 文本大小 | 38,401 bytes，820 行，437 个唯一类名 |
| 内容构成 | 672 个 org.geometerplus.*（FBReader）+ 148 个 com.baidu.android.readersdk.* |
| 判断 | 百度阅读 SDK / FBReader 的启动类清单（明文）；用于阅读器 DEX 预加载/类校验，不是加密文件 |

### 5.4 assets/zlsioh.dat（自定义分段容器）

| 项 | 值 |
|---|---|
| 大小 | 56,524 bytes |
| 前 16 bytes | 01 06 03 00 17 00 00 00 50 92 57 e1 9f f0 17 6c |
| 格式 | 自定义 0x60 字节头 + 多段数据（task-35 已解） |
| 段 1 | offset 0x60：压缩长度 4,728（0x1278），zlib 解压 12,160 bytes（未知结构化二进制） |
| 段 2 | offset 0x76cc：压缩长度 26,111（0x65ff），zlib 解压 194,298 bytes —— Jetifier 映射（1,936 行 / 3,872 个 androidx 类名对） |
| 中间段 | offset 0x12d8，长度 25,587 bytes，非 zlib（未识别压缩算法） |
| 判断 | 不是 DEX/ZIP/明文 JSON，也不是插件包；是广告/插件化 SDK 的 Jetifier 映射 + 未知二进制配置容器。归属具体 SDK 未确认（与 Pangle/广告插件同批 assets） |

### 5.5 assets/supplierconfig.json

明文 JSON，仅：

    {"supplier":{"vivo":{"appid":"100215079"},"xiaomi":{},"huawei":{},"oppo":{}}}

判断：渠道/广告供应商的 vivo appid 配置，无密钥。

### 5.6 其它

- assets/data.json：4,709 bytes，Lottie 5.1.12 动画 JSON。
- assets/test.html：5,863 bytes，模板 HTML（带 {{set spm...}}），不是业务代码。
- assets/flutter_assets/shaders/*.frag：Flutter 内置 shader；packages/fluttertoast 为 Toast 依赖资源。

---

## 6. 结论与后续建议

1. **静态可达边界**：DEX 全量可解析但只有壳/广告；Flutter AOT 才是业务核心。要还原方法级逻辑，必须使用 Blutter/IDA/Ghidra 或运行时 Frida；本报告已完成到“26k 字符串 + 110 源文件 + 页面/路由/API/模型候选”的层。
2. **业务 API 主域**：libapp 里存在 5 个候选 base host，未做请求验证；后续静态/动态任务应先确认 ServerBaseUrl 的实际值与 /app-config 的响应。
3. **书源**：6 个 adapter 文件（bp/fq/lr/qt/ty/xm）对应多书源；xm/lr/qt 有明确域名，fq/ty/bp 的全称/站点未确认；书源枚举值还需要对象池或抓包。
4. **安全**：SharkCrypto/SharkEnc + pointycastle + RSA 公钥；后续如做接口分析应使用正常客户端抓包，不伪造请求。
5. **DEX/资源**：DEX 的 URL/中文/类清单均已落盘到附录，可直接给后续 SDK 清理、广告合规、类冲突排查使用。

---

## 附录 A. wuyu-classes.txt

- 路径：docs/research/wuyu-classes.txt
- 内容：5 个 DEX 的全部 46,221 个类，每行 DEX<TAB>类描述符；按类名排序，重复类保留各 DEX 记录。
- 统计：classes.dex 8,430、classes2.dex 7,597、classes3.dex 10,162、classes4.dex 9,242、classes5.dex 10,790。
- app.shengshe.top 的 5 个类在该文件开头（以 app/shengshe/top 搜索）。

## 附录 B. wuyu-urls.txt

- 路径：docs/research/wuyu-urls.txt
- DEX URL：173 条唯一（source_dex + URL）。
- libapp URL/域名：38 条唯一（含 HTTP/HTTPS、腾讯/喜马/懒人/蜻蜓域名、Flutter 插件通道）。
- libapp 页面/API 路径：46 条（GetX 路由 + /app-* + /bp/* + /ajax/* + 用户/花/礼接口）。

## 附录 C. wuyu-strings.txt

- 路径：docs/research/wuyu-strings.txt
- 第一部分：libapp.so 全部可打印字符串（strings -a -n 5，26,412 条，行宽≤2,000）。
- 第二部分：DEX 中文文案（2,396 条唯一，按 DEX 标注）。
- 第三部分：资源表中文文案（998 条唯一）。
- 第四部分：libapp 中文启发式清单（583 条，含少量二进制噪声，已在标题标注“启发式”）。

## 附录 D. 证据与复现

| 证据 | 路径/命令 |
|---|---|
| APK 信息 | aapt dump badging 唔语1.3.14.apk；craft android_package_show |
| 签名 | apksigner verify --print-certs 唔语1.3.14.apk |
| 5 个 DEX | /tmp/wuyu-dex/classes.dex … classes5.dex；自写 DEX parser（class_defs/type_ids/string_ids） |
| DEX 类清单 | docs/research/wuyu-classes.txt |
| libapp.so | /tmp/wuyu-libapp.so；nm -D -S --defined-only /tmp/wuyu-libapp.so | grep _kDart；readelf -n |
| libflutter 版本 | strings -a /tmp/wuyu-apk/lib/arm64-v8a/libflutter.so | grep '3.12.2' |
| Flutter 字符串 | strings -a -n 5 /tmp/wuyu-libapp.so > /tmp/wuyu-libapp-all.txt |
| 资源表 | aapt dump --values resources 唔语1.3.14.apk > /tmp/wuyu-res-values.txt |
| Pangle 插件 | cp /tmp/wuyu-assets/assets/1561739095 /tmp/wuyu-156.apk; aapt dump badging /tmp/wuyu-156.apk |
| zlsioh | python3 zlib 解段 0x60 / 0x76cc（task-35 wuyu-native-assets.md §3.2） |
| 阅读器类清单 | unzip -p /tmp/wuyu-assets/assets/novel_reader_boot_classes.zip novel_reader_boot_classes.txt |
| Blutter | /tmp/blutter/blutter.py ...（Dart 3.12.2 识别成功；dartsdk sparse-checkout 因 git RPC 失败未完成） |
| 关联报告 | docs/research/wuyu-native-assets.md（task-35，native/assets 详细证据） |
