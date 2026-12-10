# 飞鸟听书（cn.longniu.pages）应用数据清单

> 数据根：/tmp/feiniao-full/cn.longniu.pages
> 体积/数量：实测 1,464 个普通文件、347 个目录、342,157,981 B；任务口径 1,466 文件，差 2 个为 DB WAL/SHM 侧车文件（按解包时点/目录项统计）
> 包名：cn.longniu.pages；应用名：飞鸟听书（H5 标题确认）
> 版本线索：shared_prefs/tbs_download_config.xml app_versionname=2.2609 / app_versioncode=22609；H5 更新接口返回 2.2612。
> 隐私处理：token、cookie、手机号、OAID、android_id、设备 UUID 等只列字段/长度，原值省略。

## 一、顶层目录

| 目录 | 文件数 | 字节 | 说明 |
|---|---:|---:|---|
| files/ | 801 | 222,898,778 | 音频缓存 + 广告插件/素材 + 外部 jar |
| app_tt_pangle_bykv_file/ | 4 | 53,859,758 | Pangle 插件 APK |
| app_sodler/ | 21 | 21,986,563 | 快手广告插件 |
| app_adnet/ | 44 | 11,938,258 | 广告网络插件 |
| cache/ | 189 | 7,642,064 | WebView/图片/广告缓存 |
| ksad_dynamic/ | 5 | 5,621,101 | 快手广告动态包 |
| no_backup/ | 1 | 4,194,304 | WebView 备份 |
| app_e_qq_com_onlp_*/ | 4 | 3,386,199 | 优量汇 onlp 插件 |
| app_e_qq_com_plugin_*/ | 14 | 3,357,137 | 优量汇插件 |
| databases/ | 47 | 2,587,368 | 业务 DB + 广告 DB |
| shared_prefs/ | 192 | 2,205,674 | 业务配置 + 广告 SDK |
| .jiagu/ | 2 | 2,007,964 | 加固壳数据 |
| ks_union/ | 70 | 286,720 | 快手广告 KV |
| app_webview/ | 40 | 125,691 | WebView 配置/cookies/cache |
| app_e_qq_com_setting_*/ | 7 | 24,990 | 优量汇设置 |
| app_turingfd/ | 3 | 1,924 | 设备指纹 |
| pangle_com.byted.live.lite/ | 5 | 394 | Pangle 配置 |
| app_turingdfp/ | 3 | 216 | 设备指纹 |
| app_crashrecord/ | 1 | 58 | 崩溃记录 |
| app_tbs_64/ | 3 | 36 | TBS/X5 WebView 空配置 |
| huanCun/ | 3 | 15 | 播放进度文件 |
| .oabugaij/ | 1 | 1 | 加固标记 |
| 其余空目录 | — | — | app_bugly、app_tbs_64 子目录等 |

## 二、核心数据库

### 2.1 DBHelper1.db（28,672 B）

表 KeyVo：32 行；表结构 id VARCHAR(60) 主键、value VARCHAR(999999)。  
表 android_metadata：1 行（zh_CN_#Hans）；sqlite_stat1/4 为 SQLite 统计。

KeyVo 的 32 个键：

- 专辑排序：14593455orderNo=3、77615573orderNo=2、8641760orderNo=2
- 业务线路：LianLuStr=http://81.70.179.142、logUrl=http://81.70.179.142
- 当前播放：albumVoStr=单条 Track JSON（albumId 77615573 / trackId 665497021 / orderNo 2 / 第1集 / 13:24 / playPathAacv164/224）
- 历史：liShiListStr=3 条专辑 JSON（77615573、14593455、8641760）
- 搜索：searchVoStr=最近选中专辑 77615573
- 时间/统计：bo2TongZhiTime=1795956973091、chaPingTime=1795956956536、getDiZhiTime=1795953511978、getLianLuTime=1795956956954、userInfoTime=1795956955607、stscTimeJinRi=509_2026-11-29、stscTimeZong=180848、xxlTime/zhuiGengDate=2026-11-29
- 设备/地理：oaid=64 位（掩码）、diZhiStr=中国-浙江-null-电信、weiZhiZuoBiao={country,zone_id,country_code,province,isp,latitude,addr,longitude}
- 配置：jarLengthTemp=353763、jarVersionTemp=33.19、yinSiXieYi=1、tuiJianBiaoShi=tingShu-xiaoKu、pz168/pz168tingShu 提示语
- 空值：xiaZaiFileName、xiaZaiGongJuFilePath

### 2.2 DBHelper2.db（307,200 B）

| 表 | 行数 | 结构/说明 |
|---|---:|---|
| FileVo | 12 | id/value/orderNo/inserTime；10 个 huanting 音频元数据 + sysUserStr + tingXxlClickCiShu |
| ZhuanJiVo | 24 | id/value；3 张专辑 × 分页章节数组（20 条/页） |
| SouSuoVo | 6 | id/searchVoStr/value/updateTime/biaoZhi；6 组搜索/推荐缓存 |
| KanShuVo | 0 | id/value；看书表为空 |
| ShouCangVo | 0 | id/value/updateTime；收藏表为空 |
| android_metadata | 1 | zh_CN_#Hans |

FileVo 12 条：

| id | orderNo | title | length 字节 | size 显示 |
|---|---:|---|---:|---|
| sysUserStr | 0 | —（加密用户 blob，71,072 hex 字符） | 35,536（解码） | — |
| tingXxlClickCiShu | 0 | —（值 0） | 1 | — |
| huanting8641760xiaoKu205695884 | 1 | 破亿点击No.1|热血爽文 —极速听《修罗武神》 | 704,766 | 688.2KB |
| huanting8641760xiaoKu199659018 | 2 | 修罗武神-第0001集 | 22,381,557 | 21.3MB |
| huanting8641760xiaoKu199564610 | 3 | 修罗武神-第0002集 | 5,918,453 | 5.6MB |
| huanting8641760xiaoKu199590341 | 4 | 修罗武神-第0003集 | 5,916,423 | 5.6MB |
| huanting8641760xiaoKu199564424 | 5 | 修罗武神-第0004集 | 15,451,741 | 14.7MB |
| huanting8641760xiaoKu199605437 | 6 | 修罗武神-第0005集 | 15,612,237 | 14.8MB |
| huanting8641760xiaoKu199582338 | 7 | 修罗武神-第0006集 | 5,904,140 | 5.6MB |
| huanting8641760xiaoKu199582221 | 8 | 修罗武神-第0007集 | 8,880,576 | 8.4MB |
| huanting8641760xiaoKu199605491 | 9 | 修罗武神-第0008集 | 5,854,411 | 5.5MB |
| huanting8641760xiaoKu199564585 | 10 | 修罗武神-第0009集 | 15,494,372 | 14.7MB |

ZhuanJiVo 24 行分页：

| 专辑 | core | 行数 | 每行条数 | 总条数 | orderNo 范围 |
|---|---|---|---:|---:|---|
| 14593455 雪中悍刀行 | xiaoKu | 10（page1~10） | 20 | 200 | 1~200 |
| 77615573 在暴雪时分 | XA | 4（page1~4；末页7） | 20/20/20/7 | 67 | 1~67 |
| 8641760 修罗武神 | xiaoKu | 10（page1~10） | 20 | 200 | 1~200 |

SouSuoVo 6 行：

| id | biaoZhi | core | data 条数 | 首条 |
|---|---|---|---:|---|
| tingShuXA在暴雪时分 | neiBu | XA | 12 | 《在暴雪时分》｜墨宝非宝作品 |
| tingShuxiaoFan在暴雪时分 | neiBu | xiaoFanSouSuo | 10 | 在暴雪时分同人文 |
| tingShuxiaoKu2441 | tuiJianSea | xiaoKu | 20 | 剑来｜多播剧… |
| tingShuxiaoKu2481 | tuiJianSea | xiaoKu | 20 | 六至道尊｜单播… |
| tingShuxiaoLan在暴雪时分 | neiBu | xiaoLan | 2 | 在 暴 雪 时分 || 影视剧原著 |
| tingShuxiaoTi在暴雪时分 | neiBu | xiaoTi | 5 | 在暴雪时分|马正阳&伤洛… |

### 2.3 其他数据库（广告/统计，非业务）

| 文件 | 大小 | 主要表/行数 |
|---|---:|---|
| bugly_db_ | 61,440 | t_ui 12、t_lr 3；其余空 |
| ksadcache.db | 45,056 | ksad_ad_cache 1、ksad_ad_cache_strategy 3 |
| ksadrep.db | 45,056 | ksad_actions 21（广告 action 日志） |
| pangle_com.byted.live.lite_352969@bd_tea_agent.db | 45,056 | eventv3 5、launch 1 |
| pangle_com.byted.live.lite_downloader.db | 24,576 | downloader 2 |
| pangle_com.byted.live.lite_verifystorage.db | 28,672 | h5_storage 1（Pangle H5 settings） |
| pangle_com.byted.pangle_bd_embed_tea_agent.db | 40,960 | launch 3、page 21 |
| pangle_com.byted.pangle_bd_embed_tea_agent_pl.db | 40,960 | launch 2、page 13 |
| pangle_com.byted.pangle_tt_mediation_open_sdk*.db | 49~258KB | adevent_applog 4/36 |
| pangle_com.byted.pangle_ttopensdk*.db | 40~102KB | sdk_launch 6/1、logstatsbatch/template_diff_new 等 |
| w.db | 20,480 | wp 1（快手 Weapon 插件加载） |
| 其余 pangle_* | 20~262KB | 均为空或广告监控/下载表 |

## 三、shared_prefs（192 个文件）

### 3.1 分组

| 组 | 文件数 | 说明 |
|---|---:|---|
| pangle_com.byted.pangle_* | 95 | Pangle 广告 SDK 配置/策略 |
| pangle_com.byted.live.lite_* | 28 | Pangle Live SDK |
| ksadsdk_* | 42 | 快手广告 SDK |
| com.qq.e.* | 5 | 优量汇 GDT |
| kssdk_* | 2 | 快手 SDK 核心 |
| Bugly* / BUGLY* | 2 | Bugly 崩溃 SDK |
| app/other | 18 | 业务配置 + 加固/设备/线路（见 3.2） |

### 3.2 app/other 18 个文件

| 文件 | 大小 | 键/值摘要 |
|---|---:|---|
| cookieStore.xml | 463 | http://gdt.qq.com/|snsuid：Java 序列化 SerializableHttpCookie（ad SDK） |
| AwOriginVisitLoggerPrefs.xml | 440 | sites_visited_weekly_time=1795953544039、origins_visited_date=11/29/26、两组 origin/site set |
| jg_ids.xml | 309 | jg_vaid 空、jg_aaid（32 hex，掩码）、jg_oaid（64 hex，掩码） |
| lcdpr.xml | 875 | 6 个哈希键 → IPv4/IPv6 列表（CDN/DNS 线路） |
| tbs_download_config.xml | 672 | app_versioncode=22609、app_versionname=2.2609、device_cpuabi=aarch64、tbs 下载状态 |
| tt_state_config.xml | 1,480 | Pangle TNC 网络调度 JSON（抖音域名/IP） |
| turingfd_conf_105498_au.xml | 4,044 | 设备指纹加密参数（101/102/201…键） |
| tmf_turingfd_shark_105498_au.xml | 133 | g=030292…（设备指纹） |
| ksad_sig_info_pref.xml | 135 | sp_key_app_sign_md5_reported=true |
| kscfg_outdfp.xml | 270 | kwtk 加密串（广告设备指纹） |
| acbd.xml | 201 | W_S_V、wiipaot=true、wlpauct2=1795953579189（广告 SDK） |
| re_po_rt.xml | 4,721 | 101 个键；快手 Weapon 2.3.1/6.5.0 运行状态（plc001/plc002 开关） |
| crashrecord.xml | 128 | 1004_cn.longniu.pages=true |
| BUGLY_COMMON_VALUES.xml | 125 | androidid（16 hex，掩码） |
| BuglySdkInfos.xml | 120 | 4.680.1582（Bugly 版本） |
| WebViewChromiumPrefs.xml | 361 | WebView Chromium 版本标记 |
| uifa.xml / sai.xml | 111/109 | model/bmo=PJZ110（设备型号） |
| tsui.xml | 144 | tsui=D31D13FA…（设备/会话标识，掩码） |
| 3687895362eff697723e1121c5aa9355.xml | 65 | 空 map |

> re_po_rt.xml 与快手 Weapon 的 101 键结构在 wuyu 数据文档中已有同类模型；本清单只记录飞鸟实例的版本/键值存在。

## 四、files/ 目录

### 4.1 音频缓存（核心）

files/huanting* 共 10 个，合计 97.39MB；文件名 huanting<albumId><core><trackId>：

| 文件 | 字节 | 格式/编码 | 时长(s) | FileVo title |
|---|---:|---|---:|---|
| huanting8641760xiaoKu205695884 | 704,766 | Ogg/Vorbis, 44.1k, 2ch | 60.02 | 破亿点击No.1|热血爽文 —极速听《修罗武神》 |
| huanting8641760xiaoKu199659018 | 22,381,557 | Ogg/Vorbis, 44.1k, 1ch | 965.85 | 修罗武神-第0001集 |
| huanting8641760xiaoKu199564610 | 5,918,453 | MP4/AAC, 44.1k, 2ch | 974.91 | 修罗武神-第0002集 |
| huanting8641760xiaoKu199590341 | 5,916,423 | MP4/AAC, 44.1k, 2ch | 975.56 | 修罗武神-第0003集 |
| huanting8641760xiaoKu199564424 | 15,451,741 | MP3 128k, 44.1k, 2ch | 965.69 | 修罗武神-第0004集 |
| huanting8641760xiaoKu199605437 | 15,612,237 | MP3 128k, 44.1k, 2ch | 975.73 | 修罗武神-第0005集 |
| huanting8641760xiaoKu199582338 | 5,904,140 | MP4/AAC, 44.1k, 2ch | 972.45 | 修罗武神-第0006集 |
| huanting8641760xiaoKu199582221 | 8,880,576 | Ogg/Vorbis, 44.1k, 2ch | 975.87 | 修罗武神-第0007集 |
| huanting8641760xiaoKu199605491 | 5,854,411 | MP4/AAC, 44.1k, 2ch | 965.72 | 修罗武神-第0008集 |
| huanting8641760xiaoKu199564585 | 15,494,372 | MP3 128k, 44.1k, 2ch | 968.36 | 修罗武神-第0009集 |

完整 sha256/ffprobe 明细见 docs/research/feiniao-audio-index.txt。

### 4.2 huanCun 播放进度

| 文件 | 内容（毫秒） | 对应 |
|---|---:|---|
| currentTime14593455xiaoKu.da | 159175 | 14593455 雪中悍刀行 |
| currentTime77615573XA.da | 8396 | 77615573 在暴雪时分 |
| currentTime8641760xiaoKu.da | 31745 | 8641760 修罗武神 |

### 4.3 files 其他

| 路径 | 文件数/大小 | 说明 |
|---|---|---|
| files/pangle_p/ | 67 files / 100,748,951 B | Pangle 插件 APK/so（com.byted.live.lite version-211456、com.byted.pangle version-7908） |
| files/ksadsdk/ | 660 files / 18,276,255 B | 快手广告 JS/图片素材 |
| files/pangle_com.byted.live.lite/ | 34 files / 265,136 B | Pangle 配置/日志 |
| files/gdt_database/ | 6 files / 77,824 B | GDT 优量汇数据库 |
| files/oat/ | 3 files / 5,724 B | ODEX/profile |
| files/pangle_com.byted.pangle/ | 10 files / 2,715 B | Pangle 进程配置 |
| files/offlinepackage/packageIndex.json | 0 B | 离线包索引为空 |
| files/33.19out.jar | 265,272 B | 飞云外部模块 jar（classes.dex 580,152 B；Maven feiYunWaiBu） |
| files/.2 | 1 file / 751,504 B | 快手 Weapon 6.5.0 libweapon650.so |
| files/.tmp/2-6.5.0.zip | 341,009 B | Weapon 插件包 |
| files/.bak | 16,384 B | 旧 SQLite 页（空结构） |
| files/.jglogs | 4 files | 加固运行日志（二进制/短文本） |
| files/ksdsdk_ziptmp/ | 0 files | 空 |
| files/huanting* | 10 files / 97.39MB | 核心音频缓存 |

## 五、app_webview 与 H5

### 5.1 app_webview

| 项 | 内容 |
|---|---|
| Default/Cookies | 2 行：host_key=.snssdk.com，name=install_id（value 长 16）、ttreq（value 长 42）；encrypted_value 长度 0；均为 Pangle 广告 cookie，不含业务登录 |
| Default/Local Storage/leveldb | 000003.log 480 B：G_https://sf3-fe-tos.pglstatp-toutiao.com → SLARDARunion_style_dynamic_h5；Value 为 Base64 JSON {userId,deviceId,expires} |
| Default/Session Storage | 000003.log 49 B，仅 version；无业务 |
| Default/IndexedDB | 目录不存在 |
| Default/Shared Dictionary | db 49,152 B；cache index 24/48 B，无业务 |
| Default/declarative_performance_observer.db | 36,864 B；WebView 性能观察器 |
| variations_seed/_new | 11,204/12,650 B；Chromium 实验 |
| pref_store/last-exit-info | 415/80 B |

### 5.2 H5 HTTP Cache（cache/WebView/Default/HTTP Cache）

| 文件 | 大小 | URL/内容 |
|---|---:|---|
| 19f88c66e633d902_0 | 9,663 B | http://fnts.top/ 下载落地页，标题“飞鸟听书”，按钮“线路一/线路二：高速下载”；JS 调 /FileApi/getDowloadUrl，请求头 biaoShi: feiyun |
| 67a2269afa20b70f_0 | 443 B | http://fnts.top/AppApi/a?key=feiniaoApp&time=... → {data:null,message:"成功",path:"",status:200,timestamp:"2026-11-29 19:59:06"} |
| ef83ba52f1f1daec_0 | 920 B | http://fnts.top/FileApi/getDowloadUrl?1=null&sysId=null&time=... → aList 两条 2.2612 APK：h1064.lanosso.com/...apk?fn=feiniao_2.2612_niu.apk；dl-e.feejii.com/...gz?...download_name=feiniao_2.2612_niu.apk |
| 073dd75a3fb8a4e2_0 | 4,673 B | http://fnts.top/favicon.ico（HTTP 200，image/x-icon，103.43.8.21） |
| 4a64ae0a16e87b20_0 | 60,264 B | http://fnts.top/home/static/feiniao/下载按钮.jpg |
| 04403ba2adcfb007_0 | 37,437 B | https://h1064.lanosso.com/...apk?fn=feiniao_2.2612_niu.apk（APK 内容缓存） |
| 0ba239f9957975c6_0 / fc6e7819fb505eb6_0 | 21,384 / 14,964 B | lf3-short.ibytedapm.com/slardar/...（Pangle 监控 JS） |
| 7d3873e35816fb66_0 | 6,629 B | sf3-fe-tos.pglstatp-toutiao.com/.../index.html?sdkVersion=7908（Pangle H5 模板） |
| eccc49c36ad8b798_0 | 6,926 B | mon.zijieapi.com/monitor_web/settings/browser-settings（Pangle 监控） |
| 其余 Cache_Data | 0.9~33KB | Pangle 广告图片/JS/favicon |

结论：WebView 只缓存了 fnts.top 的更新下载页和 Pangle 广告 H5，**没有书籍阅读 H5/正文缓存**。

## 六、广告/插件目录（噪声，非业务）

| 目录 | 文件数/字节 | 说明 |
|---|---|---|
| app_sodler/com.kwad.components.adLive/4.8.13 | 2 / 4,237,222 | 快手直播广告插件 |
| app_sodler/com.kwad.components.adWaynePlayer/5.4.10.1 | 2 / 1,435,301 | 快手播放器插件 |
| app_sodler/com.kwad.components.ksdp/1.0.0 | 2 / 451,577 | 快手 DSP |
| app_sodler/com.kwad.components.tachikoma/5.6.10.1 | 2 / 2,322,562 | TK 渲染 |
| app_sodler/exception-v8a/3.3.67 | 7 / 2,292,527 | 崩溃捕获 |
| app_sodler/sotk-v8a-lite/3.3.60-lite | 6 / 11,247,374 | TK runtime |
| app_tt_pangle_bykv_file/pangle_com.byted.pangle | 4 / 53,859,758 | Pangle 插件 APK |
| app_e_qq_com_plugin_* | 14 / 3,357,137 | 优量汇插件 |
| app_e_qq_com_onlp_* | 4 / 3,386,199 | 优量汇 onlp |
| ks_union | 70 / 286,720 | 快手 KV 对（35 对） |

## 七、缓存/图片

- cache/ 189 files / 7,642,064 B：cache/image_manager_disk_cache 19 files / 1,911,959 B（17 张 JPEG + 1 PNG，封面/图片缓存）；cache/GDTDOWNLOAD 广告图；cache/WebView 见第五节；cache/oat_primary/arm64/base.art 318,384 B；cache/Crash Reports 目录。
- no_backup/ 4,194,304 B：WebView 备份目录。
- app_tbs_64/core_private：3 个 0~36 B 配置/锁文件，无 TBS 核心。

## 八、数据分类与迁移建议

| 类别 | 内容 | 位置 |
|---|---|---|
| 业务核心 | KeyVo 32 行、FileVo 12 行、ZhuanJiVo 24 行、SouSuoVo 6 行 | databases/DBHelper1.db、DBHelper2.db |
| 本地音频 | 10 个 huanting 文件 | files/huanting* |
| 播放进度 | 3 个 currentTime*.da | huanCun/ |
| 封面/图片 | image_manager_disk_cache 19 files | cache/image_manager_disk_cache |
| H5 更新页 | fnts.top 下载页 + FileApi/AppApi | cache/WebView/HTTP Cache |
| 广告/统计 | pangle、ksadsdk、gdt、bugly、turing、加固、adnet、app_sodler | shared_prefs 174 文件、databases 广告库、cache 大部分、app_* 插件目录 |
| 外部模块 | 33.19out.jar、.jiagu、.jglogs | files/ |

迁移/备份只需：
1. 完整复制 DBHelper1.db/DBHelper2.db（含 WAL 时先 checkpoint）；
2. 复制 files/huanting* 与 huanCun/currentTime*.da；
3. 如需保留封面，复制 cache/image_manager_disk_cache；
4. 其余 174 个 shared_prefs 和广告 DB 均可不迁移。

## 九、解析方法与核对

- SQLite：Python sqlite3 只读连接；DBHelper1 3 张有效表、DBHelper2 5 张有效表全部读 schema/行数；广告库只统计表/行数。
- 音频：Python 读取文件头分类（ID3/MP4/Ogg），ffprobe 读取 duration/codec/bitrate/sample_rate/channels，sha256 见 feiniao-audio-index.txt。
- XML：ElementTree 解析 192 个 shared_prefs；按前缀分组统计。
- H5：从 Cache_Data 文件中提取 URL、HTTP 头、响应体；对 fnts.top 页面 UTF-8 解码；对 67a/ef83 的 JSON 直接解析。
- 核对：任务口径 1,466 文件/332MB；本次实测 1,464 普通文件、347 目录、342,157,981 B；核心 DB 行数与任务给的 KeyVo 32/ZhuanJiVo 24/FileVo 12/SouSuoVo 6 完全一致。
