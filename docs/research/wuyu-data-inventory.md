# 唔语 应用数据清单（root 取证）

> 样本：`唔语1.3.14.apk`（59,062,504 B；SHA-256 `7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031`）
> 数据：`/tmp/wuyu-data/app.shengshe.top`（原 uid `u0_a459`；342 files / 110 dirs / 26,438,773 B）
> 采集时间：2026-11-29 ｜ 性质：只读解析，未改项目代码
> 脱敏：token、cookie、手机号、OAID/VAID/MDID、android_id、Firebase 安装 token 等只记录字段/结构/长度，不记录原值。

## 一、样本元信息

| 项 | 值 |
|---|---|
| APK | `唔语1.3.14.apk` |
| 大小 / SHA-256 | 59,062,504 B / `7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031` |
| package / label | `app.shengshe.top` / 唔语 |
| versionName / versionCode | 1.3.14 / 2082 |
| minSdk / targetSdk | 24 / 33 |
| DEX | 5 个（classes.dex ~ classes5.dex），46,221 个类 |
| Flutter AOT | `lib/arm64-v8a/libapp.so` 9,110,416 B；Dart 包名 `shengjian` |
| 数据快照 | 342 个文件、110 个目录、26,438,773 B |

## 二、顶层目录结构

```text
app.shengshe.top/
├── shared_prefs/        46 files / 79,008 B     ← 业务状态 + 广告 SDK 配置
├── databases/            9 files / 200,704 B    ← 全部为广告/测量/Weapon 数据库
├── files/              148 files / 5,723,534 B  ← 插件、广告素材、Firebase、空离线包
│   ├── .2/                          快手 Weapon 6.5.0 插件
│   ├── .tmp/                        2-6.5.0.zip
│   ├── ksadsdk/                     136 个广告素材/JS
│   ├── offlinepackage/              packageIndex.json（0 B）
│   ├── filedownloader/              .old_file_converted（0 B）
│   ├── phenotype*/                  Firebase 安装测量
│   └── libCachedImageData.db        86,016 B（空表）
├── app_sodler/          15 files / 15,020,410 B ← 快手广告 SDK 插件（3 组）
├── app_e_qq_com_plugin_*/ 6 files / 2,034,925 B ← 腾讯优量汇 GDT 插件
├── app_e_qq_com_dex_*/    0 files / 0 B        ← 空 dex 缓存
├── app_flutter/           0 files / 0 B        ← 空目录
├── app_textures/          0 files / 0 B        ← 空目录
├── app_webview/          33 files / 113,502 B  ← WebView 配置/缓存索引
├── cache/                22 files / 2,721,860 B
├── code_cache/            1 file  / 290,878 B   ← Flutter Impeller 缓存
├── ks_union/             62 files / 253,952 B   ← 快手广告 KV 存储（31 对）
├── ksad_dynamic/          0 files / 0 B        ← 空
├── kwad_ex/               0 files / 0 B        ← 空（java_crash/anr_log/native_crash_log 目录）
└── no_backup/             0 files / 0 B        ← 空（.webview 目录）
```

## 三、shared_prefs 详细清单

**合计 46 个 XML、474 个键。** 业务数据只在 `FlutterSharedPreferences.xml`；其余为播放通知、广告 SDK、Firebase/GMS。

### 3.1 文件总表

| 文件 | 大小(B) | 键数 | 归属 / 用途 |
|---|---:|---:|---|
| `FlutterSharedPreferences.xml` | 29,964 | 17 | **应用业务状态（核心）** |
| `audio_service_preferences.xml` | 839 | 12 | audio_service 后台播放通知 |
| `HZ_SJM_Config.xml` | 8,554 | 13 | SJM 广告聚合 SDK 配置 |
| `re_po_rt.xml` | 4,721 | 101 | 快手 Weapon 反作弊 SDK 运行状态 |
| `ksadsdk_config.xml` | 25,900 | 263 | 快手广告 SDK 配置字典 |
| `ksadsdk_idc.xml` | 1,408 | 2 | 快手广告 IDC 调度 |
| `ksadsdk_pref.xml` | 753 | 4 | 快手广告设备信息/UA |
| `ksadsdk_perf.xml` | 318 | 5 | 图片加载性能计数 |
| `ksadsdk_kv_perf.xml` | 202 | 3 | KV 性能标记 |
| `ksadsdk_config_request.xml` | 123 | 1 | 配置请求失败标记 |
| `ksadsdk_gidExpireTimeMs.xml` | 121 | 1 | EGID 过期时间 |
| `ksadsdk_model.xml` | 113 | 1 | 设备型号缓存（空串） |
| `ksadsdk_rep.xml` | 120 | 1 | 批量上报缓存类型 |
| `ksadsdk_seq.xml` | 104 | 1 | 序列号 |
| `ksadsdk_so_load_times.xml` | 116 | 1 | TK SO 加载次数 |
| `kssdk_api_pref.xml` | 773 | 9 | 快手 SDK API 版本/配置 |
| `kssdk_kv_mode.xml` | 104 | 1 | KV 模式 |
| `WindAdSettings.xml` | 816 | 11 | Wind/Sigmob 广告设置 |
| `com.sigmob.Settings.xml` | 550 | 4 | Sigmob 设备标识/UA |
| `acbd.xml` | 201 | 3 | 广告 SDK 私有开关（classes3.dex） |
| `WebViewChromiumPrefs.xml` | 298 | 4 | WebView 版本标记 |
| `FirebaseHeartBeatW0RFRkFVTFRd+...xml` | 623 | 4 | Firebase HeartBeat |
| `com.google.android.gms.measurement.prefs.xml` | 792 | 12 | Google Analytics 本地测量 |
| 其余 23 个 `ksadsdk_*.xml` | 65 | 0 | 空占位（只有 `<map/>`） |

> 23 个空占位为：`ksadsdk_JS_CONFIG`、`ksadsdk_api_path`、`ksadsdk_data_flow_auto_start`、`ksadsdk_device_sig`、`ksadsdk_download_package_length`、`ksadsdk_download_package_md5`、`ksadsdk_egid`、`ksadsdk_fullscreen_local_ad_count`、`ksadsdk_interstitial_aggregate_daily_show_count`、`ksadsdk_interstitial_daily_show_count`、`ksadsdk_local_ad_force_active`、`ksadsdk_local_ad_force_active_data`、`ksadsdk_local_ad_task_info`、`ksadsdk_mplogseq`、`ksadsdk_notification_download_complete`、`ksadsdk_reward_auto_call_app_card_show_count`、`ksadsdk_reward_full_ad_jump_direct`、`ksadsdk_reward_reflow_config`、`ksadsdk_solder`、`ksadsdk_splash_daily_show_count`、`ksadsdk_splash_local_rotate_active_count`、`ksadsdk_splash_preload_id_list`、`ksadsdk_wallpaper_path`。

### 3.2 FlutterSharedPreferences.xml（17 键，业务核心）

| 键 | 类型 | 值/字节 | 含义 |
|---|---|---|---|
| `flutter.linePreferenceKey4` | long | 2 | 书架布局/行偏好 |
| `flutter.columnCount` | long | 3 | 书架网格列数 |
| `flutter.bookshelf` | string | 13,823 B（13 条） | **书架 AudioBookModel[]（Java 序列化 List）** |
| `flutter.bookConfig` | string | 5,779 B（10 条） | **播放进度 BookConfigInfo[]** |
| `flutter.hadShowSplashPopupTip1` | boolean | true | 启动弹窗已展示 |
| `flutter.token` | string | 212 B | **应用账号 JWT（HS256）** |
| `flutter.xm_search_cookie` | string | 97 B | 喜马拉雅 iOS 搜索 cookie（原值省略） |
| `flutter.activeBookType` | string | `xm` | 当前播放源 |
| `flutter.xmCkKeepAliveDateKey` | string | `2026-11-29` | 喜马拉雅 cookie 保活日期 |
| `flutter.bindInfoSharedKey` | string | 691 B | **绑定账号 AccountBindInfo（type/ck/phone/isVip/vipExpireTime）** |
| `flutter.currentPlayingBookSnapshot` | string | 4,309 B | **当前播放快照（AudioBookModel + groupList + 20 集）** |
| `flutter.ValidPlayCountList` | string | 198 B（1 条） | **有效播放计数 ValidCountInfo[]** |
| `flutter.xm_search_version` | string | `9.1.51` | 伪装客户端版本 |
| `flutter.xm_search_phone_version` | string | `iPhone13,4` | 伪装机型 |
| `flutter.xm_search_ios_version` | string | `17.0` | 伪装 iOS 版本 |
| `flutter.activeBookId` | string | `118142691` | 当前播放书 ID |
| `flutter.validPlayCountUpdateTimeKey` | long | 1795938581073 | 有效播放计数更新时间（ms） |

### 3.3 audio_service_preferences.xml（12 键）

| 键 | 类型 | 值 | 含义 |
|---|---|---|---|
| `androidNotificationOngoing` | boolean | false | 通知是否为常驻 |
| `androidNotificationChannelName` | string | 唔语 | 通知渠道名 |
| `androidNotificationIcon` | string | mipmap/ic_launcher | 通知图标 |
| `androidShowNotificationBadge` | boolean | true | 显示角标 |
| `notificationColor` | int | -1 | 通知颜色 |
| `androidStopForegroundOnPause` | boolean | false | 暂停时不退出前台 |
| `androidNotificationChannelId` | string | top.wuyu.app.channel.audio | 通知渠道 ID |
| `activityClassName` | string | app.shengshe.top.MainActivity | 点击打开的 Activity |
| `artDownscaleHeight` | int | -1 | 封面下采样高 |
| `androidNotificationClickStartsActivity` | boolean | true | 点击启动 Activity |
| `artDownscaleWidth` | int | -1 | 封面下采样宽 |
| `androidResumeOnClick` | boolean | true | 点击恢复播放 |

### 3.4 HZ_SJM_Config.xml（13 键，SJM 广告聚合）

| 键 | 类型 | 结构/值（敏感值掩码） |
|---|---|---|
| `mdId` | string | 36 字符 UUID；与 `files/INSTALLATION` 一致（掩码 `4c46****-****-****-****-****ba8b`） |
| `hasMdIdLoad` | boolean | true |
| `platforms` | string(JSON) | 3 个平台：ks(appId 1312400046)、gdt(1210794696)、sigbd(56637)，均 is_enable=1 |
| `ads` | string(JSON) | 5 类广告位：SplashAD、InterstitialAd、rewardVideo、NativeExpress、FullScreenVideoAd |
| `1207d10006311` | string(JSON) | SplashAD 广告位列表（ks + gdt） |
| `1207d10006312` | string(JSON) | rewardVideo 广告位列表（sigbd + gdt + ks） |
| `1207d10006313` | string(JSON) | NativeExpress 广告位列表（ks + gdt） |
| `1207d10006314` | string(JSON) | FullScreenVideoAd 广告位列表（sigbd + gdt + ks） |
| `1207d10006315` | string(JSON) | InterstitialAd 广告位列表（sigbd + gdt + ks） |
| `vaId` | string | 短设备标识（掩码 `d23****`） |
| `aaId` | string | 短设备标识（掩码 `23d****`） |
| `oaId` | string | 64 位十六进制 OAID（原值省略） |
| `sjm_init_date` | long | 1795938578161（2026-11-29 07:49:38 UTC） |

嵌套结构：

```json
// platforms[]
{ "appId": "…", "platform": "ks|gdt|sigbd", "is_enable": 1, "appName": "ss" }

// ads[]
{
  "zj_adID": "1207d100063xx",
  "type": "SplashAD|InterstitialAd|rewardVideo|NativeExpress|FullScreenVideoAd",
  "items": [
    { "adId": "…", "platform": "ks|gdt|sigbd", "is_enable": 1,
      "params": { "weight": 999, "show_count": 81,
                  "children_id": [ { "adId": "…", "platform": "gdt" } ] } }
  ],
  "items_biding": [ { "adId": "…", "platform": "ks|gdt|sigbd", "is_enable": 1,
                      "params": { "show_count": 81 } } ]
}
```

### 3.5 re_po_rt.xml（101 键，快手 Weapon SDK）

按前缀分组：`plc001_*` 81 个、`plc002_*` 14 个、`a1_*` 3 个、`wp_ks_*` 2 个、`es_a1_*` 1 个。

关键值：

| 键 | 值/结构 | 含义 |
|---|---|---|
| `plc001_v` | 2.3.1 | plc001 模块版本 |
| `plc001_b_v` | 2.0.3 | 基础库版本 |
| `plc001_c_v` | 1.0.5 | C 模块版本 |
| `plc001_act_v` | 2.0.1 | act 模块版本 |
| `plc001_hac_v` | 2.0.1 | HAC 模块版本 |
| `plc001_al_v` | 2.0.4 | al 模块版本 |
| `plc002_pp_v` | 2.0.4 | plc002 pp 模块版本 |
| `plc002_soc_v` | 2.0.4 | plc002 soc 模块版本 |
| `plc001_lss_v_s` | 6.5.0 | 关联 Weapon 6.5.0 |
| `plc001_f_dir` | /vendor/lib64 | 库扫描目录 |
| `plc001_f_is` | 11\|12\|17\|19\|18\|20\|21\|22 | 文件扫描索引 |
| `wp_ks_uuid` | 88 字符 | 加密设备 UUID（原值省略） |
| `wp_ks_td` | 88 字符 | 加密设备 token（原值省略） |
| `a1_1_upl_time` | 1795938579862 | 上报时间 |
| `es_a1_1_upl_time` | 1795938579778 | 事件上报时间 |
| `a1_l_p_i_t` | 1795938579371 | 初始化时间 |

其余 90 余项为 `plc001_/plc002_` 的 0/1 开关与计数（电池、屏幕、传感器、进程、网络、存储、版本采集等）。全键名见附录 A。

### 3.6 其它广告/系统 prefs

| 文件 | 键 | 说明 |
|---|---|---|
| `WindAdSettings.xml` | init_status、splash_num、sdkConfigVer、reward_num、banner_num、native_num、age_restricted_status、gdpr_region、user_age、consent_status、interstitial_num | Sigmob/Wind 广告展示计数与合规状态 |
| `com.sigmob.Settings.xml` | install_time、sig_UDID、user-agent-cache、oaid_aes_gcm | Sigmob 设备标识（UUID/OAID 加密） |
| `acbd.xml` | wiipaot、W_S_V、wlpauct2 | 广告 SDK 私有开关（classes3.dex） |
| `WebViewChromiumPrefs.xml` | lastVersionCodeUsed、CachedFlagsEnabled、CachedFlagsDisabled、CachedParams | WebView Chromium 标记 |
| `FirebaseHeartBeat...xml` | fire-count、last-used-date、fire-global、android-min-sdk… | Firebase HeartBeat |
| `com.google.android.gms.measurement.prefs.xml` | first_open_time、gmp_app_id、previous_os_version、app_instance_id、has_been_opened、session_id、health_monitor:start、allow_remote_dynamite、use_service、last_pause_time、start_new_session、deferred_analytics_collection | GA 本地测量（app_instance_id 原值省略） |
| `kssdk_api_pref.xml` | curversion、sdkconfig、newversion、initFail、autoRevert、apiversion、interval、useContextClassLoader、lastUpdateTime | 快手 SDK API 版本/配置（sdkconfig 199 B） |
| `kssdk_kv_mode.xml` | mode | KV 存储模式 |
| `ksadsdk_idc.xml` | idc_current、idc_data | IDC 调度缓存（idc_data 756 B） |
| `ksadsdk_pref.xml` | webview_ua、android_id、config_data_transfer、key_couponActiveData | 设备信息；android_id 原值省略 |
| `ksadsdk_perf.xml` | image_load_failed、image_load_complete_total、image_load_total、image_load_complete_count、image_load_suc | 图片加载计数 |
| `ksadsdk_kv_perf.xml` | KEY_SDK_DEVICE_SIG、idc_current、KEY_SDK_MODEL | KV 性能标记 |
| `ksadsdk_config_request.xml` | KEY_CONFIG_REQUEST_FAIL | 配置请求失败 |
| `ksadsdk_gidExpireTimeMs.xml` | KEY_SDK_EGID | EGID 过期 |
| `ksadsdk_model.xml` | KEY_SDK_MODEL | 设备型号（空） |
| `ksadsdk_rep.xml` | batchReportCacheType | 批量上报缓存 |
| `ksadsdk_seq.xml` | seq | 序列号 |
| `ksadsdk_so_load_times.xml` | tk_so_load_times | SO 加载次数 |

### 3.7 ksadsdk_config.xml（263 键）

快手广告 SDK 的开关/阈值字典，键分七类：

1. **开屏**：splash*（TimerTips、CropNew、DailyShowCount、PreloadIdList、MaterialDownloadTime 等）
2. **插屏**：interstitial*（SkipCloseArea、ActivityOpt、AutoStart、CycleAggregateMaxCount 等）
3. **激励视频**：reward*（SkipType、AutoCallAppCard、VideoPreCache、ActiveAppTask 等）
4. **信息流/原生**：feed*、native*、adFeedWidthMinPercent、feedTKLoadTimeOut 等
5. **下载/安装**：install*、download*、wifiResumeDownload、lpAutoDownloadApkSwitch 等
6. **日志/上报**：commercialLog*、reportItems、crashUploadRate、adTraceReportRate 等
7. **性能/线程/实验**：threadPoolParams、perfMonitorV2、TKSwitch、adTKGrayConfig 等

值多为 int 0/1、boolean、少量 JSON/字符串；大字段：`pkgNameList` 5,708 B（包名名单）、`hostList` 1,232 B、`commercialLogRatioConfig` 1,249 B、`sdkPackInfo` 736 B、`nativeAndAnrDynamic` 640 B。全键名见附录 B。

## 四、databases（9 个文件，全部非业务）

| 文件 | 大小(B) | 表 / 关键列 | 行数 | 归属 |
|---|---:|---|---:|---|
| `google_app_measurement_local.db` | 24,576 | android_metadata、messages(type,entry,app_version,…)、sqlite_stat* | messages 0 | Firebase/GMS 本地测量队列 |
| `ksad_file_download.db` | 24,576 | ksad_file_download(url,path,status,sofar,total,…)、ksad_file_download_connection | 0 / 0 | 快手广告下载记录 |
| `ksadrep.db` | 28,672 | ksad_actions(actionId,aLog) | 4 | 快手广告 action 日志 |
| `sigmob_mta.db` | 36,864 | point(point_id,item,encryption) | 0 | Sigmob 埋点 |
| `sigmob_track.db` | 28,672 | tracks(id,retryNum,source,event,request_id,url,timestamp,extInfo,messageType) | 0 | Sigmob 跟踪 |
| `w.db` | 28,672 | wp(…) | 1 | 快手 Weapon 插件注册表 |
| `wm_frequency.db` | 28,672 | table_frequency(_id,channelId,tbPlacementId,placementId,month,day,hour,tameStamp) | 0 | Wind 广告频次 |
| `ksadrep.db-journal` | 0 | — | — | 空 journal |
| `ksad_file_download.db-journal` | 0 | — | — | 空 journal |

### 4.1 w.db 的 wp 行（Weapon 插件加载记录）

| 列 | 值 |
|---|---|
| `k` | 2 |
| `p` | com.kuaishou.weapon.p0.v8 |
| `v` | 6.5.0 |
| `n` | 1 |
| `pcn` | com.kuaishou.weapon.p0.v8.MyApplication |
| `pst` | 1795938578932（2026-11-29 07:49:38.9 UTC） |
| `dm` | 999aedc2ab3df2bfecf3f63c5f059790（MD5） |
| `l` | /data/data/app.shengshe.top/files/.2/lib/6.5.0/-604162284/arm64-v8a:/system/lib64:/system_ext/lib64 |
| `a` | /data/user/0/app.shengshe.top/files/.tmp/2-6.5.0.zip |
| `cbl` / `u` / `aps` / `pc` / `rm` | 1 / 0 / 1 / 1 / 0 |

`ksadrep.db` 的 4 条 aLog 都是广告 SDK 启动/APM 记录（actionType 8、10220、12200），sessionId 一致，时间戳 1795938578198~1795938580296；内容含权限状态列表、SDK 版本 3.3.69 等，无业务数据。

## 五、files/ 目录（148 files / 5,723,534 B）

### 5.1 files/.2（Weapon 6.5.0）

```text
files/.2/
├── dex/apkDex/                                  （空）
└── lib/6.5.0/-604162284/arm64-v8a/libweapon650.so   751,504 B
```

`files/.tmp/2-6.5.0.zip`（341,009 B）内容：

| 条目 | 大小(B) |
|---|---:|
| AndroidManifest.xml | 1,028 |
| META-INF/MANIFEST.MF / CERT.SF / CERT.RSA | 438 / 481 / 1,295 |
| assets/b.png | 2,193 |
| assets/weapon.c | 541 |
| lib/arm64-v8a/libweapon.so | 751,504 |
| resources.arsc | 564 |

zip 内 AndroidManifest 的 package = `com.kuaishou.weapon.p0`，versionName = 6.5.0，versionCode = 1。`.2` 是解压后的运行时路径，`w.db` 记录了它。

### 5.2 files/offlinepackage

| 文件 | 大小 | 结论 |
|---|---:|---|
| packageIndex.json | 0 B | 离线包索引为空，未下载任何离线内容 |

### 5.3 app_flutter / app_textures / no_backup

均为空目录（app_flutter 是 Flutter 的默认应用支持目录；app_textures、no_backup/.webview 同样无文件）。

### 5.4 files/ksadsdk（136 files / 4,500,654 B）

| 子项 | 内容 |
|---|---|
| ksad/download/js/ksad-interstitial-card/ksad-interstitial-card.1590.js | 1,390,533 B，插屏广告卡片 JS |
| ksad/download/js/ksad-live-video-card/ksad-live-video-card.1908.js | 2,304,591 B，直播视频卡片 JS |
| 其余 133 个 | 广告卡片图片（BubbleRainResources、GiftBox、ksad-video-image、scan_aggregation 等），单文件 100 B~100 KB |
| ksad-pre-landingpage-card | 0 B 占位 |

### 5.5 files 其它条目

| 文件/目录 | 大小 | 说明 |
|---|---:|---|
| `files/libCachedImageData.db` | 86,016 B | 只有 `android_metadata(locale=zh_CN_#Hans)`，无图片索引表 |
| `files/ksadsdk_sdk_config_data` | 27,192 B | JSON {result,errorMsg,data}，data 为加密 base64，快手广告配置 |
| `files/INSTALLATION` | 36 B | UUID，与 HZ_SJM_Config.mdId 相同（原值省略） |
| `files/PersistedInstallation.W0R…json` | 568 B | Firebase Installation：Fid/Status/AuthToken/RefreshToken/过期时间（token 原值省略） |
| `files/profileInstalled` | 24 B | 二进制 profile 安装标记 |
| `files/generatefid.lock` | 16,384 B | Firebase FID 锁文件 |
| `files/filedownloader/.old_file_converted` | 0 B | 文件下载器迁移标记 |
| `files/phenotype/shared/…pb` | 6 B | Firebase 测量 |
| `files/phenotype_storage_info/shared/storage-info.pb` | 141 B | Firebase 测量存储信息 |

## 六、插件目录

### 6.1 app_sodler（快手广告插件，15 files / 15,020,410 B）

| 子目录 | package / 版本 | 文件数 | 大小 | 作用 |
|---|---|---:|---:|---|
| `com.kwad.components.tachikoma/3.3.71` | com.kwad.components.tachikoma / 3.3.71 | 2 | 1,480,509 B | TK 渲染组件 APK；lib、code-cache 为空 |
| `exception-v8a/3.3.67` | com.kwad.so.exception / 3.3.67 | 7 | 2,292,527 B | 崩溃/异常捕获：libexception-handler、libcrash_dump、libplt-unwind、libti-monitor 等 |
| `sotk-v8a-lite/3.3.60-lite` | com.kwad.so.tachikoma / 3.3.57 | 6 | 11,247,374 B | TK 运行时 lite：libkwai-v8-lite.so 5,903,352 B、libkwad-fb.so 936,304 B 等 |

### 6.2 app_e_qq_com_plugin（腾讯优量汇 GDT 插件，6 files / 2,034,925 B）

| 文件 | 大小 | 说明 |
|---|---:|---|
| gdt_plugin.jar | 1,978,763 B | classes.dex 2,633,648 B（未压缩）+ assets/yaq.sec/yaq2.sec/yaq3_0.sec + libyaqbasic/libyaqpro/libturingau（arm64/armeabi） |
| gdt_plugin.jar.sig | 181 B | 插件签名 |
| oat/arm64/gdt_plugin.vdex | 55,972 B | 预编译 vdex |
| stub_ver | 5 B | 4.610 |
| update_lc | 4 B | “%ock” |
| oat/gdt_plugin.jar.cur.prof | 0 B | 空 profile |

包前缀统计：`com/qq` 2464 个、`com/tencent` 235 个、`com/android/gdt`（OAID 适配）若干；确认是 GDT/优量汇插件。

### 6.3 ks_union（62 files / 253,952 B）

31 组 `ksadsdk_*.kva` + `.kvb` 双文件，每个 4,096 B；对应 `ksadsdk_*` SharedPreferences 的 KV 镜像。键空间：JS_CONFIG、api_path、config_request、data_flow_auto_start、device_sig、download_package_length、download_package_md5、egid、fullscreen_local_ad_count、gidExpireTimeMs、idc、interstitial_aggregate_daily_show_count、interstitial_daily_show_count、local_ad_force_active、local_ad_force_active_data、local_ad_task_info、model、mplogseq、notification_download_complete、pref、rep、reward_auto_call_app_card_show_count、reward_full_ad_jump_direct、reward_reflow_config、seq、so_load_times、solder、splash_daily_show_count、splash_local_rotate_active_count、splash_preload_id_list、wallpaper_path。

## 七、cache / app_webview / code_cache

### 7.1 cache（22 files / 2,721,860 B）

| 项 | 内容 |
|---|---|
| `cache/libCachedImageData/` | 13 张封面缓存（webp/jpg/png，UUID 命名，最大 1,996,500 B）+ 1 个 JSON 错误响应（7,655 B，含一次“img validate code”验证图，非业务数据） |
| `cache/windmill/tb_config` | 559 B，Sigmob 配置 protobuf；可见端点 dc.sigmob.cn / tm.sigmob.cn，内嵌 JWT（原值省略） |
| `cache/WebView/Default/HTTP Cache/Code Cache` | 仅 js/wasm 的 index 文件（24/48 B），无实际缓存体 |
| `cache/WebView/font_unique_name_table.pb` | 24,416 B，WebView 字体表 |
| `cache/oat_primary/arm64/base.art` | 318,384 B，OAT 编译缓存 |
| `cache/Crash Reports/ANR Variations/…` | 74 B，ANR 标记 |

### 7.2 app_webview（33 files / 113,502 B）

| 项 | 内容 |
|---|---|
| Default/Local Storage/leveldb | 000003.log 144 B（仅 VERSION）、CURRENT/MANIFEST/LOG 等 |
| Default/Shared Dictionary/db | 49,152 B，WebView 共享字典 |
| Default/declarative_performance_observer.db | 36,864 B，性能观察器 |
| Default/shared_proto_db* | 302~534 B 的 LevelDB 元数据 |
| variations_seed / variations_seed_new | 12,650 / 11,204 B，Chromium 实验种子 |
| pref_store / last-exit-info | 413 / 81 B |
| 其余 | LOCK/LOG 空文件 |

### 7.3 code_cache

`code_cache/flutter.impeller.vkcache` 290,878 B，Flutter Impeller Vulkan 管线缓存；无业务内容。

## 八、业务数据 vs SDK 数据分类

| 数据域 | 位置 | 说明 |
|---|---|---|
| **业务核心** | `shared_prefs/FlutterSharedPreferences.xml` | 书架、播放进度、当前快照、账号、有效播放计数、UI 偏好 |
| 播放通知 | `shared_prefs/audio_service_preferences.xml` | audio_service 插件配置，不含书内容 |
| 快手广告 | `app_sodler/`、`ks_union/`、`shared_prefs/ksadsdk_*`、`files/ksadsdk*`、`databases/ksad*`、`databases/wm_frequency.db` | 广告插件、素材、配置、下载/频次 |
| 快手 Weapon | `files/.2/`、`files/.tmp/2-6.5.0.zip`、`shared_prefs/re_po_rt.xml`、`databases/w.db` | 反作弊/设备标识插件 |
| 腾讯优量汇 | `app_e_qq_com_plugin_*/`、`app_e_qq_com_dex_*/`（空） | GDT 插件 |
| Sigmob/Wind | `shared_prefs/com.sigmob.Settings.xml`、`WindAdSettings.xml`、`databases/sigmob_*`、`cache/windmill/tb_config` | 广告 SDK |
| SJM 聚合 | `shared_prefs/HZ_SJM_Config.xml` | 广告聚合配置 |
| Firebase/GMS | `shared_prefs/Firebase*/GMS*`、`databases/google_app_measurement_local.db`、`files/PersistedInstallation*`、`files/phenotype*` | 安装/分析 |
| 框架缓存 | `app_webview/`、`code_cache/`、`cache/WebView/`、`cache/oat_primary/` | 运行时缓存 |
| 空目录 | `app_flutter/`、`app_textures/`、`no_backup/`、`ksad_dynamic/`、`kwad_ex/`、`app_e_qq_com_dex_*` | 未使用 |

**结论**：做数据迁移/备份时只需处理 `FlutterSharedPreferences.xml` 的 17 个键和 `audio_service_preferences.xml` 的 12 个播放通知键；其余 40 余个 XML 与所有数据库都属于广告/测量/框架层。

## 九、解析方法与完整性核对

### 9.1 通用读取

```bash
# 1) SharedPreferences 键表
python3 - <<'PY'
import xml.etree.ElementTree as ET, glob, os
for p in sorted(glob.glob('/tmp/wuyu-data/app.shengshe.top/shared_prefs/*.xml')):
    root = ET.parse(p).getroot()
    print(os.path.basename(p), [(e.attrib['name'], e.tag) for e in root.findall('*')])
PY

# 2) SQLite schema / 行数
python3 - <<'PY'
import sqlite3, glob
for p in sorted(glob.glob('/tmp/wuyu-data/app.shengshe.top/databases/*.db')):
    con = sqlite3.connect(f'file:{p}?mode=ro', uri=True)
    print(p, con.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall())
PY
```

### 9.2 Flutter List 解码

按 `wuyu-data-model.md` `2.2` 的格式：整段 base64 解码 → 去掉 30 字节前缀 → 检查 `AC ED 00 05` → 找 `77 04` 块读取元素数 → 逐个读取 `74` 字符串 → `json.loads`。本清单的 3 个键均解码成功：bookshelf 13、bookConfig 10、ValidPlayCountList 1。

### 9.3 核对结果

| 核对项 | 结果 |
|---|---|
| 文件总数 / 目录数 / 字节数 | 342 / 110 / 26,438,773（与任务给的 27MB/342 文件一致） |
| APK SHA-256 | 与附件路径中的哈希一致 |
| shared_prefs XML | 46 个全部可解析，474 个键 |
| Flutter 三个 List | 13 / 10 / 1 条，JSON 全部有效，0 个解析错误 |
| databases | 7 个 .db + 2 个 journal，schema 全部读取成功 |
| app_sodler APK | 3 个全部可读 package/version |

## 附录 A：re_po_rt.xml 全键名（101）

`plc001_f_dir, plc001_r_i, plc001_b_v, plc001_r_c, plc001_b_s, plc001_r_b, plc001_r_o, plc001_c_ccl_wi, plc001_r_v, plc002_soc_c, plc001_r_rcl_sc, plc001_r_s, plc001_blpc, plc002_pp_i, plc002_soc_i, plc002_pp_pcl_pam, plc002_pp_c, plc001_r_rcl_rcd, plc001_f_ii, plc001_b_bcl_l, plc002_soc_s, plc001_b_bcl_r, plc001_b_bcl_line, plc001_b_bcl_s, plc001_act_s, plc001_b_bcl_u, plc001_b_bcl_n, plc001_v, plc002_soc_v, plc002_pp_pcl_pke, plc001_act_v, plc001_f_is, plc001_b_bcl_w, plc001_scc, plc001_f_act, plc001_act_i, a1_1_upl_time, wp_ks_uuid, plc001_c_ccl_mc, plc001_r_rcl_hk, plc001_hlbr_s, plc002_pp_pcl_gc, wp_ks_td, plc001_c_ccl_ll, plc001_b_bcl_mc, plc001_al_i, plc001_al_m, plc001_al_b, plc002_pp_v, a1_p_s_p_s, plc002_pp_s, plc001_b_bcl_btm, plc001_b_bcl_tc, plc001_r_rcl_re, plc001_al_v, plc001_al_s, plc001_t_d, plc001_r_rcl_vp, es_a1_1_upl_time, plc001_b_bcl_rp, plc001_r_rcl_fr, plc001_lss_v_s, plc001_b_pti, plc001_c_ccl_btm, plc001_b_bcl_ie, plc001_b_bcl_ic, plc001_b_bcl_il, plc001_b_bcl_is, plc001_c_c, plc001_lps_t_p0, plc001_c_b, plc001_c_ccl_is, plc001_c_ccl_ie, plc001_r_rcl_xp, plc001_c_i, plc001_r_rcl_li, plc001_r_rcl_da, plc001_c_v, plc001_c_s, plc002_pp_pcl_cp, plc001_c_ccl_ic, plc001_a_aor, plc002_soc_sna_s, plc001_hac_v, plc001_hac_s, plc001_r_rcl_ud, plc001_c_ccl_d, plc001_b_bcl_c, plc001_b_bcl_d, plc001_r_rcl_dv, plc001_bwc, plc001_r_rcl_mc, plc001_b_bcl_a, plc001_hac_i, plc001_hsdc_s, plc001_r_rcl_em, plc001_b_i, plc001_b_c, plc002_pp_pcl_pds, a1_l_p_i_t, plc001_r_rcl_vl`

## 附录 B：ksadsdk_config.xml 全键名（263）

`dynamicPicAdRewardSwitch, tipsInfo, fullScreenShakeMaxCount, didCopySwitch, slideCoverSwitch, splashTimerTips, biddingLogSwitch, idMapping, appStatusSoVersion, drawAdPlayEndToWebPage, reduceDeviceSigSwitch, commercialLoggerDeviceSwitch, tkSoUrlV7a, interstitialAdSkipCloseArea, reEnterItemContentPos, patchAdCarouselSwitch, kvModeV2, deeplinkWindowSwitch, appStatusSoUrlV7a, appStatusSoUrlV8a, dpSchemeFlags, kwaiLogoUrl, stayShowInterval, watermarkKwaiIdSwitch, personalRecommend, clientProofreadTimeErrorRangeHours, mobileNetTipSwitch, appInstallNoticeSecond, adFeedWidthMinPercent, drawAdPlayEndToNextVideo, likeButtonSwitch, shieldAuthorSwitch, enableInitStartMode, ecInterstitialAdOrderSwitch, interstitialAdActivityOpt, speedLimitThreshold, tkReportInfoSwitch, sdkPackInfo, idcRollbackInterval, ecExtInfoSwitch, adRequestNum, remindInstallActivateSwitch, formAdLeftSlideSwitch, entrySwipeInteraction, homePlayCompleteType, replayTubeEpisode, pkgNameList, forceActivate, splashAdLoadProcessChange, enableHookPluginResource, convertEnableStrongPatch, commercialLoggerSwitch, adCacheCode, autoShowActivityMiddlePage, authorProfileSwitch, forceActivateAfterInstalled, hostList, apmToRECommercialRatio, rewardSkipType, useTKSoAll, interstitialAutoCallAppCountDaily, tkSoUrlV8a, toolbarSwitch, rewardSkipTips, entryConvButtonAnimSwitch, relatedTitle, hybridEnable, forceGetAudioFocus, bannerAdShowCount, interstitialAutoStartSwitch, backRefreshSwitch, batchReportSkipJSONParseEnable, guideShowTime, backPatchIntervalMills, enableRewardLayoutOptimise, enableHodor, relatedRequestTimes, videoPerfMonitor, stayPlayNextPhoto, deviceInfoDisableConfig, usePolicy64LevelDisable, preloadMemCacheTemplateIds, videoCacheErrorCallbackSwitch, avatarGuiderConfig, horizontalAutoPlayEnable, profileAdSwitch, ecRewardAdOrderSwitch, llsidDisplaySwitch, catchExceptionReportSwitch, splashCropNewSwitch, interstitialAdBackPressSwitch, logCommandSwitch, feedTKLoadTimeOut, feedAdForceGetAudioFocus, fullscreenSkipShowTime, fullscreenSkipType, stayBackShowSwitch, nativeAdSlideClickDisable, useTKAdBrowse, fullscreenSkipTips, eplCommandSwitch, videoCacheSwitch, remindOpen, feedLoadOptimizeExternalEnable, dispatch_temp_detach, foldItemContent, TKSwitchExtra, homePlaySpeedTime, moreButtonSwitch, eplV1, enableFullscreenLayoutOptimise, exceptionCollectorSwitch, mediaShareButton, ranger, avatarGuiderSwitch, spliceVideoInteractionType, interactionTimeInRewardedVideo, tabRefresh, ksNativeAdCustomSwitch, adTKGrayConfig, enableMediaGetAdInfo, buyNowTips, couponActiveEnable, interstitialAdClickShutDown, viewLandingPageTaskDuration, entrySwipeStyle, autoJumpInRewardedVideo, kwaiAppVersionSwitch, stayTabShowSwitch, ecRewardAdKwaishopStyle, bannerAdGapTime, videoLaunchOptimiseSwitch, reportItems, dataFlowAutoStartSwitch, showBlurBackground, playableAutoPlayEnable, neoVideoAdaptStrategy, relatedClickJumpMode, forceActiveInterval, advanceJumpDirectDeliveryMaxCount, installTipsPositiveActionDesc, installTipsContentDesc, adExposureAreaPercent, tubeRenderType, refreshEntryPhotoSwitch, interstitialCycleAggregateMaxCount, mediaControlPlaySwitch, soLoadMaxRetryCount, threadOptEnable, slideLeftSwitch, preloadVideoCache, batchReportCatchLimit, insertScreenAutoPlaySwitch, mediaShareButtonSwitch, viewHomeTips, tipsSwitch, appMonitorSwitch, drawAdPlayEndToNextVideoFirst, simCardInfoEnable, splashTimeOutMilliSecond, adTraceReportRate, guideStyle, videoCacheOpt, homePlaySpeed, trackBlackUrlConfig, shortVideoFollowRewardPlayStyle, mediaPlayerLogReport, enableHookWrapperContext, enableAdTrackLog, adLogRetryConfig, TKSwitch, ipPreferEnable, xdtCouponShowDuration, compoAndSoThreadPoolCoreSize, patchAdCarouselCount, adLiveSwitch, realtimeReportActions, attentionTips, interstitialAdLoadProcessChange, insertScreenV2ShowConfig, obiwanLogFilesDiskQuota, insertShowPercent, commentButtonSwitch, speedLimitSwitch, feedNativeRenderSwitch, interstitialAdFullClick, dynamicEnable, feedAdClickGuideSwitch, forceActiveThreshold, baseStationEnable, strongStyleStrategy, userAgent, preloadSwitch, fitNavigationBarSwitch, soDownloadBreakpointContinuation, advanceJumpDirectDeliverySwitch, playerEnable, entrySwipeJumpIndex, adImageLoaderCacheLimitSize, rewardContentDetainType, packageInfoLimiter, splashMaterialDownloadTimeMs, horizontalAutoPlayNextEnable, remindInstallStyle, preloadPhotoShareSwitch, optimizeProgressMethod, localLogConfig, netMonitorSwitch, adExposureTime, adLeaveConfirmSwitch, interstitialPlayableTime, adCacheOptEnable, feedAdBgTransparentSwitch, entryCoverConvertSwitch, sensorEventEnable2, appInAdExposureBlacklist, threadPoolParams, jinniuCloseDialogStyle, entryGifFullShowAnimation, feedAdWebviewOptimize, currentServerTimeMs, wifiResumeDownload, remindInstallTime, showAdComment, insertScreenV2Switch, adTraceRepeatEnable, stayRealShowCount, showOptimizedProgress, insertScreenAdType, tkMemCacheSize, refreshEntryLimit, kGeoInfoConfig, crashUploadRate, logRecordAllSwitch, validClickConvertTime, feedLoadOptimizeType, installActivateReminderConfig, formAdExitInterceptSwitch, environmentDetectEnable, lpAutoDownloadApkSwitch, TKJsonSubThread, ipDirectEnable, installFloatingLayerPostion, rewardAdVideoPreCacheSize, threadPoolPerfMonitor, tkErrorDetailCount, relatedSwitch, autoDownloadUrlSwitch, splashBtnText, emotionEnable, appHeartBeatInterval, rewardActiveAppTaskMinSecond, perfMonitorV2, ecRewardAdFanSwitch, enableMultiVideoCoding, commercialLogRatioConfig, installTipsNegativeActionDesc, viewVisibleCheckLegacy, deeplinkCheckSwitch, weaponSwitch, nativeAndAnrDynamic, carouselInterval, interstitialAdSkipCloseType`
