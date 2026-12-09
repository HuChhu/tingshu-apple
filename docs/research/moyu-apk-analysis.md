# 摸鱼听书 V1.29 APK 逆向分析报告（task-25）

> 调研时间：2026-11-29 10:56–11:40（Asia/Shanghai）
> 执行：re-moyu（逆向小组）
> 性质：只读逆向与 UI 尺寸采集，不改项目代码、不安装额外软件。
> 目标 APK：/sdcard/Download/DSH-Go/摸鱼听书-V1.29.apk（58,217,070 bytes，MD5 362872e18312603fde5e1bc6972b0991，SHA-256 abef01e82d0846309c46a0497c46e3d14c8aca974c6cb8f9052423909a7a5595）
> 设备基线：emulator-5554，1440×3168 px，density 640（4×），Android 16；本报告所有 px→dp 均为 bounds px ÷ 4。
> 采集方法：aapt / apksigner / unzip + craft android_package_show + MT Manager MCP（mt_apk_*）+ adb uiautomator dump + screencap。uiautomator 不暴露 Compose textSize，字号为「字宽/字形高度反推」，误差约 ±2sp。

## 0. 结论速览

| 项 | 结论 |
|---|---|
| 包名 / 版本 | com.crawler.listener / versionName 1.29 / versionCode 29 |
| minSdk / targetSdk / compileSdk | 28 / 34 / 37（aapt badging） |
| 应用名 | 摸鱼听书 |
| 加固 | 360 SecShell（乐固）：application=com.SecShell.SecShell.AW，含 libSecShell.so、libSecShell-x86.so、assets/libSecShell32；DEX 只有 334 个壳类，真实业务代码运行时解密 |
| UI 技术栈 | Jetpack Compose（每页根节点为 androidx.compose.ui.platform.ComposeView），业务 XML 布局 0 个；业务文案不在 res/values（strings 资源全是 SDK） |
| 首页结构 | 5 个区块：最近收听 / 总榜 (Top 6) / 新书精选 / 热血男频 / 甜蜜女频；除最近收听为 1 张 hero 卡外，每块 3 列 × 2 行 = 6 本 |
| 首页滚动 | 内容总高 9,959px≈2,489.75dp，可滚动 6,791px≈1,697.75dp；5 个内容区块 / 5 次有效滑动到底（3168px 物理屏约 3.1 屏） |
| 下拉刷新 | 未观察到下拉刷新：下拉只有 overscroll，无 spinner；刷新前后 26 个文本节点 100% 一致，y≥1500px 区域像素差 0%；首页实际是缓存 + 静默刷新榜单 |
| 分类页 | 顶部 4 个页签（男生/女生/相声评书/畅销书）+ 3 列图标网格；tile 104×84dp、横向间距 8dp、纵向 16dp、图标 56dp、标签约 15sp |
| 二级书单 | 横向大卡 328×144dp，封面 90×120dp，卡片间距 16dp |
| 底部 dock | 白色悬浮胶囊可见部分 256.5×64dp，4 个 tab；悬浮在列表之上，滚动中会遮挡内容；最后一行预留 48dp 安全距离 |
| 迷你条 | 64×64dp 圆形悬浮按钮（含 60dp 进度环），位于 dock 右侧；绘制层级在 dock 之上，会遮挡右侧列卡片 |
| 推荐机制 | 首页本质是「榜单驱动」的静态推荐：字符串池有 rank_total/rank_new/rank_male/rank_female 等字段，榜单页 4 个页签正好对应总榜/新书榜/男生榜/女生榜。未发现「猜你喜欢」「偏好」文案或字段；没有个性化推荐开关的证据 |

---

## 1. 包信息（manifest / 签名 / 加固 / 组件）

### 1.1 基本信息（来源：aapt dump badging + craft android_package_show）

| 项 | 值 |
|---|---|
| 文件 | 摸鱼听书-V1.29.apk |
| 大小 | 58,217,070 bytes（约 55.5 MiB） |
| package | com.crawler.listener |
| versionName | 1.29 |
| versionCode | 29 |
| minSdkVersion | 28 |
| targetSdkVersion | 34 |
| compileSdkVersion | 37（platformBuildVersionName=17） |
| application class | com.SecShell.SecShell.AW |
| app label | 摸鱼听书 |
| usesCleartextTraffic | true |
| networkSecurityConfig | @0x7f14000a |
| 权限数 | 27 |
| 组件数 | 232（180 activity + 1 activity-alias + 20 service + 3 receiver + 28 provider） |

### 1.2 签名证书（apksigner verify --print-certs；schemes v1/v2/v3）

| 项 | 值 |
|---|---|
| Subject | CN=Pan |
| SHA-256 | c116a7867a7534e6a0dbe9a0c7c8eded224f6605e09d5b2676c4d384d2082006 |
| SHA-1 | ac693065e27bf19c746362445da3f155c115e5aa |
| MD5 | e31542147e80e1da773036a62b493548 |
| 有效期 | 2026-03-17 19:43:26 → 2052-03-10 19:43:26（UTC） |
| 签名方案 | V1 + V2 + V3，三处证书一致 |

### 1.3 加固方式（360 SecShell / 乐固）

| 证据 | 实测值 |
|---|---|
| application 类 | com.SecShell.SecShell.AW |
| 壳 native lib（arm64-v8a） | libSecShell.so 1,204,237 bytes（压缩后）、libSecShell-x86.so 1,367,629 bytes |
| 壳 assets | assets/libSecShell32 694,048 bytes（ELF 32-bit 头 7f 45 4c 46 01） |
| DEX 文件 | classes.dex 110,840,296 bytes，但 DEX header 的 data_size=1,048,724、data_off=129,332，前 1.18MB 之外是附加区；附加区熵≈8.0（加密数据），说明真实业务代码被加密打包在 DEX 尾部 |
| DEX 类数 | 334 个：androidx 247、com 87（全部为 fastjson/广告 SDK 等支持类），App 自身业务类 0 个（mt_apk_dex_list_classes 按 com.crawler.listener 前缀返回 0） |
| 资源混淆 | res/ 下大量资源文件名被压成 res/-2.xml、res/01.xml 等短名（典型资源混淆/加固特征） |

> 说明：本报告后续「DEX 字符串」来自对 classes.dex 全文的二进制扫描。壳 DEX 公开 string table 有 7,475 条（全部 ASCII，无中文）；但文件偏移约 73.6–74.05MB 的附加区存在明文 UTF-8 字符串池（4,326 条可读字符串，含业务 UI 文案、日志、字段名），可佐证界面与数据层。真实代码段仍加密，具体类/方法归属未能静态确认。

### 1.4 核心组件（应用自身与导出组件）

应用自身 3 个组件：

| kind | name | exported | 备注 |
|---|---|---:|---|
| activity | com.crawler.listener.MainActivity | true | 唯一启动 Activity，MAIN/LAUNCHER |
| service | com.crawler.listener.utils.service.PlaybackService | false | androidx.media3.session.MediaSessionService action |
| activity-alias | com.crawler.listener.kwad.KwadHandlerActivity | true | 广告 SDK 路由别名 |

全部 9 个 exported 组件：

1. com.crawler.listener.MainActivity（activity）
2. androidx.media3.session.BluetoothValidationActivity（activity，BLUETOOTH_PRIVILEGED）
3. androidx.profileinstaller.ProfileInstallReceiver（receiver，DUMP）
4. com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityProxy（activity）
5. com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityLiveProcessProxy（activity）
6. com.kwad.auth.login.KwadRouteHandlerActivity（activity）
7. com.crawler.listener.kwad.KwadHandlerActivity（activity-alias）
8. com.huawei.openalliance.ad.activity.PPSLauncherActivity（activity）
9. com.huawei.openalliance.ad.provider.PPSECProvider（provider）

组件包前缀统计（完整 232 个组件）：

| 包前缀 | 组件数 |
|---|---:|
| com.kwad.sdk | 54 |
| com.byted.live | 27 |
| com.bytedance.sdk | 11 |
| com.huawei.openalliance | 10 |
| com.kc.openset | 9 |
| com.sigmob.sdk | 9 |
| com.kc.aw | 8 |
| com.kc.cw | 8 |
| com.qq.e | 8 |
| com.bytedance.android | 8 |
| com.beizi.ad | 8 |
| com.octopus.ad | 8 |
| com.byazt.fk | 7 |
| com.beizi.fusion | 7 |
| com.kc.bw | 4 |
| com.alimm.tanx | 4 |
| com.baidu.mobads | 4 |
| com.crawler.listener（应用自身） | 3 |
| androidx.* | 3 |
| com.ss.android | 3 |
| com.byazt.yk | 3 |
| com.hailiang.advlib | 3 |
| com.byazt.ni | 2 |
| com.byazt.sa | 2 |
| com.byazt.wp | 2 |
| com.bytedance.msdk | 2 |
| com.aliyun.sls | 1 |
| com.byazt.iv | 1 |
| com.byazt.q | 1 |
| com.byazt.z | 1 |
| com.byazt.dp | 1 |
| com.byazt.li | 1 |
| com.byazt.au | 1 |
| com.byazt.pjz | 1 |
| com.byazt.fd | 1 |
| com.byazt.kc | 1 |
| com.byazt.yt | 1 |
| com.byazt.ye | 1 |
| com.baidu.oauth | 1 |
| com.kwad.auth | 1 |
| com.SecShell.SecShell | 1 |

> 结论：232 个组件里只有 3 个是业务组件，其余 229 个几乎全是广告 SDK（穿山甲/优量汇/快手/百度/华为/BeiZi/Sigmob/Octopus/Tanx 等）与 Media3。组件清单的「大头」是广告，不是业务功能。

### 1.5 权限清单（27 个）

INTERNET, ACCESS_NETWORK_STATE, WAKE_LOCK, FOREGROUND_SERVICE, FOREGROUND_SERVICE_MEDIA_PLAYBACK, POST_NOTIFICATIONS, ACCESS_WIFI_STATE, CHANGE_WIFI_STATE, READ_PHONE_STATE, ACCESS_FINE_LOCATION, ACCESS_COARSE_LOCATION, REQUEST_INSTALL_PACKAGES, VIBRATE, FOREGROUND_SERVICE_DATA_SYNC, READ_EXTERNAL_STORAGE, WRITE_EXTERNAL_STORAGE, com.crawler.listener.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION, com.asus.msa.SupplementaryDID.ACCESS, CHANGE_NETWORK_STATE, com.crawler.listener.openadsdk.permission.TT_PANGOLIN, QUERY_ALL_PACKAGES, REORDER_TASKS, BROADCAST_STICKY, freemme.permission.msa, com.hihonor.permission.MANAGE_FOLD_SCREEN, com.hihonor.permission.MANAGE_FOLD_SCREEN_PRIVILEGED, com.crawler.listener.com.huawei.openaliance.ad.app.ins

---

## 2. 技术栈判断

| 判断 | 证据（实测） |
|---|---|
| Jetpack Compose | 所有页面 uiautomator 根节点均为 androidx.compose.ui.platform.ComposeView，bounds [0,0][1440,3168]（home_0.xml / cat0.xml / rank0.xml / player0 截图） |
| 无业务 XML 布局 | unzip -l 中 res/layout* 直接目录 0 个；资源表 570 个 layout 全部是第三方 SDK 的 abc_/material_/aw_/oct_/oset_ 等，未发现业务布局 |
| 业务文案不在资源表 | mt_apk_resource_list typeName=string：428 个 string 资源名、26,467 个本地化值，全部是 SDK（abc_/exo_/bd_oauth_ 等）；资源值搜「推荐/榜单/猜你喜欢/新书/男频/女频/偏好」均 0 命中（「设置」只命中 SDK 文案）。业务文案全部硬编码在加密 DEX 中 |
| DEX 壳类 334 | craft android_package_show：1 个 classes.dex，classes=334、methods=3992、fields=4977、strings=7475；按包前缀 androidx 247、com 87（fastjson 等） |
| 资源量 | aapt dump --values resources 共 83,306 行；其中含 resource 的记录 34,160 条（任务书「34160 strings」的口径）；资源表实际 7,206 个 resource ID、1,994 个资源文件、1,353 个 XML 条目 |
| Kotlin + 协程 | APK 根有 kotlin/ 目录与 kotlin-tooling-metadata.json；附加字符串池含 kotlinx.coroutines、FlowKt__MergeKt 等 |
| Media3 / ExoPlayer | manifest：com.crawler.listener.utils.service.PlaybackService 声明 androidx.media3.session.MediaSessionService；androidx.media3.session.BluetoothValidationActivity；native libmediacore.so、libssplayer.so |
| 网络/序列化 | APK 根有 okhttp3/ 目录；DEX 壳含 com.alibaba.fastjson 全套类；字符串池含 GlideSourceCodeImageLoader（Glide 图片加载） |
| 广告 SDK | 见 1.4 组件统计；另有 assets/gdt_plugin/gdtadv2.jar、assets/bdxadsdk.jar、assets/kcbw7.18.20 等 |

结论：摸鱼听书 = Kotlin + Jetpack Compose + Media3 播放 + 大量广告 SDK + 360 SecShell 加固的「榜单型」听书 App。业务 UI 全部 Composable，没有可读的业务 XML；静态能拿到的只有壳 DEX 与加密附加区里的明文字符串池。

---

## 3. 首页逐帧（1440×3168 @ density 640；所有 bounds 为 uiautomator 原始 px）

### 3.1 采集与滚动总览

- 采集文件：/tmp/home_0.xml 到 /tmp/home_6.xml（大步长，每步 1800px 滑动）；/tmp/fine_0.xml 到 /tmp/fine_12.xml（细步长，每步 800px，用于精确拼页）。
- 绝对坐标计算：相邻 dump 用共同文本节点中位位移求滚动偏移；fine_1=+1276px、fine_2=+2579px、fine_3=+3867px、fine_4=+5163px、fine_5=+6439px、fine_6=+6791px（到底）。
- 内容总高 = 6791 + 3168 = 9,959px = 2,489.75dp；视口 3,168px=792dp。从顶部到底部累计滚动 6,791px = 1,697.75dp，约为 2.14 个视口 / 3.14 个物理屏；按每次约 320dp 的内容位移计，正好是 5 次有效滑动 + 1 次回弹确认（任务书「5 屏左右」与 5 个内容区块的实际体感一致）。

| 帧（滚动偏移） | 屏幕内可见内容 |
|---|---|
| 0（0） | 顶部问候/搜索/榜单 + 最近收听 + 总榜标题 + 总榜第一行 |
| 1（+1276px） | 总榜第二行 + 新书精选标题 + 新书第一行 |
| 2（+2579px） | 新书第二行 + 热血男频标题 |
| 3（+3867px） | 热血第一/二行 + 甜蜜女频标题 |
| 4（+5163px） | 甜蜜第一行 + 第二行开始 |
| 5（+6439px） | 甜蜜第二行（底部） |
| 6（+6791px） | 到底，继续上滑无位移（第 7–12 帧完全一致） |

### 3.2 各区块坐标总表（绝对页面坐标，px）

| 区块 | 标题 bounds（px） | 标题绝对 Y | 白色容器 bounds（px） | 容器尺寸（dp） | 卡片数 | 排列 |
|---|---|---|---:|---|---:|---|
| 最近收听 | [96,704][427,832] | 704–832 | [64,928][1376,1871] | 328×235.75 | 1 | 1 张 hero |
| 总榜 (Top 6) | [96,1967][550,2095] | 1967–2095 | [64,2175][1376,3791] | 328×404 | 6 | 3×2 |
| 新书精选 | [96,3871][427,3999] | 3871–3999 | [64,4079][1376,5695] | 328×404 | 6 | 3×2 |
| 热血男频 | [96,5775][427,5903] | 5775–5903 | [64,5983][1376,7599] | 328×404 | 6 | 3×2 |
| 甜蜜女频 | [96,7679][427,7807] | 7679–7807 | [64,7887][1376,9503] | 328×404 | 6 | 3×2 |

> 说明：标题宽 331px（4 字）→82.75dp；标题左缩进 96px=24dp；容器左右各 64px=16dp。区块之间的白卡间距为 288px=72dp（其中标题占 128px=32dp，上下各 80px=20dp）。最近收听卡片底部到总榜标题为 96px=24dp。

### 3.3 卡片规格（总榜/新书/热血/甜蜜通用）

| 项 | px | dp | 来源 |
|---|---:|---:|---|
| 单元格宽（封面） | 352 | 88.0 | [128,2239][480,2728] |
| 封面高 | 489 | 122.25 | 同上 |
| 封面比例 | — | 约 1:1.39（≈5:7） | 352:489 |
| 横向间距 | 64 | 16.0 | 544-480=64 |
| 行间距（相邻封面 top 差） | 776 | 194.0 | 行1 top 2239 → 行2 top 3015 |
| 卡片文字区（书名 2 行位） | 128 | 32.0 | [180,1484][429,1612] |
| 作者行高 | 47 | 11.75 | [128,1612][480,1659] |
| 角标（播放量）高 | 42 | 10.5 | [338,2271][436,2313] |
| 评分高 | 47 | 11.75 | [168,2649][233,2696] |
| 白色容器内边距 | 64 | 16.0 | 容器 [64,2175] → 首列 [128,2239] |
| 3 列总宽 | 1,184 | 296.0 | 3×352 + 2×64 |

### 3.4 最近收听 hero 卡

| 元素 | bounds（px） | 尺寸 / 备注 |
|---|---|---|
| 白卡容器 | [64,928][1376,1871] | 328×235.75dp |
| 书名（道士不好惹） | [128,992][1312,1086] | 节点高 94px=23.5dp，约 28–30sp 粗体 |
| 标签胶囊 | [128,1118][1066,1206] | 234.5×22dp，文字 16dp 行高 ≈12sp |
| 当前集（002 陈家祖训） | [128,1270][1312,1336] | 高 66px=16.5dp，约 14sp |
| 进度条 | [88,1384][1352,1512] | 316×32dp |
| 起止时间 | [176,1512][296,1559] / [1143,1512][1264,1559] | 高 47px=11.75dp，约 10sp |
| 上一集/播放/下一集/收藏按钮 | 各 192×192 / 208×208 | 48×48dp / 52×52dp |
| AL听书胶囊 | [128,1672][338,1735] | 52.5×15.75dp |

### 3.5 字号实测/估算（uiautomator 不提供 textSize；按字形像素反推 ±2sp）

| 文本 | 节点高（px→dp） | 估算字号 |
|---|---:|---:|
| 顶部问候「脑袋空空被迫开工」 | 144→36dp | 约 28sp |
| 搜一搜 | 64→16dp | 约 14sp |
| 区块标题（最近收听/总榜/新书精选/热血男频/甜蜜女频） | 128→32dp（字宽 331px/4 字=82.75dp） | 约 22sp（行高 32dp） |
| 最近收听大卡书名 | 94→23.5dp | 约 28–30sp |
| 最近收听标签 | 64→16dp | 约 12sp |
| 集名/剧集标题 | 66→16.5dp | 约 14sp |
| 时间 | 47→11.75dp | 约 10sp |
| 商品卡书名（2 行预留） | 128→32dp（字宽 249px/5 字≈12.45dp/字） | 约 13sp（行高 16dp） |
| 商品卡作者/播放量 | 47→11.75dp | 约 10sp |
| 角标（6.4亿） | 42→10.5dp | 约 9sp |
| 评分（9.7） | 47→11.75dp | 约 10sp |

### 3.6 各区块书目（逐帧实测）

| 区块 | 第一行（3 本） | 第二行（3 本） |
|---|---|---|
| 总榜 (Top 6) | 道士不好惹 / 北派盗墓笔记 / 青山 | 重回小渔村 / 灵境行者 / 剑来 |
| 新书精选 | 武道！/ 我当方士那些年 / 末世降临先杀圣母 | 盛世医妃 / 原来我才是妖魔啊 / 茅山鬼捕 |
| 热血男频 | 第九特区 / 凡人修仙，我靠小树苗逆仙途 / 武道！ | 持械入宋 / 我当方士那些年 / 我在西游当群演 |
| 甜蜜女频 | 凤池生春 / 盛世医妃 / 重生八零：拒婚后转嫁高冷军少 | 村姑孕肚随军，高冷军官夜夜红温 / 嫡谋 / 夺凤台 |

### 3.7 下拉刷新见证（重要）

- 操作：首页顶部 adb shell input swipe 720 900 720 2300 800（下拉 1400px，800ms），中间截图 /tmp/refresh_mid.png，4 秒后 dump。
- 结果：
  - 刷新前后文本节点 26 个，集合 100% 相同：头部问候、最近收听、总榜 6 本书、时间、底部主页全部一致；
  - 截图像素对比：y≥1500px 区域差异像素 0 个（0.0%）；仅顶部问候/动画区域有约 1.5% 差异（云朵/表情动效）；
  - 下拉过程中无刷新指示器、无 loading、无「已刷新」提示，只有 overscroll 回弹。
- 结论：该版本首页没有用户可见的 pull-to-refresh，或下拉刷新只触发内部缓存/静默刷新，不会改变当前推荐内容。字符串池也支持这一判断：首页榜单数据尚在有效期内、正在静默拉取推荐榜单 [、首页榜单静默刷新异常、开始执行榜单全量静默更新...。

---

## 4. 分类页逐帧

### 4.1 一级分类页（作品分类）

页面根仍是 ComposeView；布局（截图为 /tmp/cat0.png）：

- 页面标题「作品分类」：[64,256][324,352]，高 96px=24dp，估算约 16–18sp 粗体；距左 16dp。
- 右上「AL听书」胶囊：[1001,208][1376,400] = 93.75×48dp；旁边「切换书源」图标 [1248,268][1320,340]=18×18dp。
- 顶部页签条：[64,448][1376,672] = 328×56dp，圆角胶囊；4 个页签：
  - 男生 [112,464][322,656]（210×192px=52.5×48dp），文字 [160,520][274,600] 高 80px=20dp，约 15–16sp
  - 女生 [338,464][548,656]
  - 相声评书 [564,464][887,656]
  - 畅销书 [903,464][1169,656]
  - 右侧展开分类 [1184,464][1376,656]（chevron [1232,512][1328,608]）
- 「男生」分区标题：[64,800][194,896] = 32.5×24dp，估算约 18–20sp 粗体。
- 网格白卡：[64,960][1376,3168]（328dp 宽，圆角背景）。
- tile 规格：[64,1072][480,1408] = 416×336px = 104×84dp；3 列，横向间距 512-480=32px=8dp，纵向间距 1472-1408=64px=16dp；tile 内图标 [160,1072][384,1296] = 224×224px=56×56dp；文字「重生」[215,1328][329,1408] 高 80px=20dp，约 15sp。
- 网格首行 top=1072；分区标题底 896 → 首行 176px=44dp。
- 滚动实测：连续 4 次 1100px 滑动后仍未到「男生」分区末尾（已见 55 个分类 tile），第 4 次滑动后底部出现「女生」分区标题。分类名称按行是：重生/盗墓/异界、扮猪吃虎/系统流/兵王、官场商战/历史幻想/强者归来、热血军事/玄幻+/都市、网游竞技/争霸/末日……（子类很多）。
- 字号：页签约 15–16sp，分区标题约 18–20sp，tile 标签约 15sp（按字宽 114px/2 字=28.5dp）。

### 4.2 二级书单页（点「重生」后）

截图 /tmp/cat1.png；入口：adb shell input tap 272 1200（重生 tile 中心）。

| 元素 | bounds（px） | 尺寸 / 推断 |
|---|---|---|
| 顶部返回按钮 | [48,208][240,400] | 48×48dp 圆形 |
| 页面标题「男频」 | [655,256][785,352] | 高 96px=24dp，约 20sp 粗体 |
| 顶部页签条 | [64,448][1376,672] | 328×56dp；页签「争霸流/赛博朋克/重生/爽文/玄幻奇幻」 |
| 「筛选」栏 | [64,736][1376,928] | 328×48dp；文字高 80px=20dp ≈16sp |
| 书单卡片 | [64,1024][1376,1600] | 328×144dp，间距 64px=16dp（下一张 top=1664） |
| 封面 | [112,1072][472,1552] | 90×120dp，左/上内边距各 48px=12dp |
| 书名 | [520,1072][1328,1152] | 高 80px=20dp，约 18–20sp |
| 作者 | [520,1317][805,1383] | 高 66px=16.5dp，约 14sp |
| 播放量 | [520,1391][943,1457] | 高 66px=16.5dp，约 14sp |
| AL听书 胶囊 | [520,1489][730,1552] | 52.5×15.75dp，约 10sp |

二级书单卡片结构：横向「封面 90×120 + 右侧信息列（书名 / 作者 / 播放量 / AL听书标签）」；首屏 3 张完整卡 + 1 张半卡。排行榜页（/tmp/rank0.png）同版式，但右侧多一个金色名次数字（01/02/03，字高 80px=20dp，约 20sp）。

### 4.3 榜单页（补充证据，用于第 5 节）

首页「榜单」按钮 [904,376][1344,568]（110×48dp）可进入排行榜页：顶部 4 个页签 总榜 / 新书榜 / 男生榜 / 女生榜（[160,520][274,600] 等，页签条同 328×56dp）。这 4 个页签与第 5 节的 rank_total/rank_new/rank_male/rank_female 字段名一一对应。

---

## 5. 首页推荐机制线索（DEX 字符串池）

### 5.1 提取方法与限制（先说明）

1. 用 MT Manager MCP 的 mt_apk_search target=dex_strings 搜索「推荐/榜单/猜你喜欢/新书/男频/女频/偏好/设置」→ 8 个词全部 0 命中（因为壳 DEX 只包含 334 个库类，业务代码在加密附加区）。
2. 改为对 classes.dex（110,840,296 bytes）全文做 UTF-8 扫描：壳 DEX 公开 string table 7,475 条（0 中文）；附加区偏移约 73.6–74.05MB 有明文 UTF-8 字符串池（4,326 条可读字符串）。这些字符串按字母序排列，无法直接映射到类/方法，因此下表按「文案语义」分类；属于内部日志/字段名的会标注「未确认具体归属」。
3. 广告 SDK 字符串区在 61.87MB / 100.79MB，与业务字符串区分离，避免把广告文案误当业务文案。

### 5.2 关键词命中明细

| 关键词 | 命中数 | 代表字符串（文件偏移） | 判断 |
|---|---:|---|---|
| 推荐 | 6（业务区仅 2） | 将跳转至推荐页面(73,990,891)、正在静默拉取推荐榜单 [(74,001,777) | 前者是错误兜底提示；后者是内部拉取日志。业务区没有「为您推荐/今日推荐」之类可见标题；其余 4 处在广告 SDK 区（如 允许使用个性化推荐, 初始化OAID...、为了...广告），不是业务推荐 |
| 榜单 | 29 | 全部榜单、榜单、获取榜单、加载榜单列表失败:、首页榜单静默刷新异常:、正在静默拉取推荐榜单 [、首页榜单数据尚在有效期内、榜单书籍快照已更新 [、榜单分类快照已更新: count=、开始执行榜单全量静默更新...、检测到核心榜单 [、[引擎就绪] 自动触发首页榜单刷新 | 前半是 UI 文案；后半是内部缓存/静默刷新日志，可确认首页榜单走「缓存 + 静默更新」 |
| 猜你喜欢 | 0 | — | 该版本没有此文案/字段；不能据此断言没有个性化算法（未确认） |
| 新书 | 3 | 新书(73,998,726)、新书精选(73,998,734)、[加载策略] 检测到新书籍元数据缺失(73,967,493) | 前两个是首页区块文案（与 UI 一致）；第三个是数据加载内部日志 |
| 男频 | 1 | 热血男频(74,002,899) | 首页区块 UI 文案；同时字符串池有字段 rank_male |
| 女频 | 1 | 甜蜜女频(74,003,173) | 首页区块 UI 文案；同时字符串池有字段 rank_female |
| 偏好 | 0 | — | 无「偏好」文案/字段；设置相关只有播放设置/书籍设置（见下） |
| 设置 | 73（业务区约 10） | 业务区：播放设置、完成设置、设置、设置置顶、[保存设置] skipIntro=、[书籍设置] 已保存单本倍速:、[书籍设置] 已保存单本跳过时长:、正在使用全局设置 | 设置项集中在播放/书籍；其余 60+ 条是广告 SDK 的「设置监听/设置参数」等 |

### 5.3 可确认 / 未确认的推荐机制

确认（UI + 字符串双重一致）：

- 首页 5 个区块就是：最近收听 / 总榜 (Top 6) / 新书精选 / 热血男频 / 甜蜜女频；字符串池分别有 最近收听(73,999,508)、新书精选(73,998,734)、热血男频(74,002,899)、甜蜜女频(74,003,173)。
- 榜单页 4 个页签 总榜 / 新书榜 / 男生榜 / 女生榜 与首页 4 个榜单区块一一对应（截图实测）。

强证据（标识符，来自字符串池，具体类归属未确认）：

- 字段/键名：rank、rankData、rankItems、rankMap、rankRequestToken、rankSourceIds、rank_female、rank_load_more_footer、rank_male、rank_new、rank_storage_prefs、rank_total（文件偏移 73,770,292–73,770,438）。
- 方法名：getRankCategories、getRankList、getRankSubCategories（偏移 73,624,075–73,624,205）。
- 日志里的仓库名：RankRepository 初始化、CategoryRepository 初始化、ChapterRepository 初始化完成、FavoriteRepository 初始化完成、AudioRepository 初始化完成、Wp123Repository 初始化完成, 加载账号数:（偏移 74,010,507–74,010,816）。
- 缓存偏好文件名：data_cache_prefs、rank_storage_prefs、app_time_prefs。

能确认的机制描述（保守）：

1. 首页是榜单驱动的静态推荐流，不是「猜你喜欢」式个性化：4 个榜单区块 key 为 rank_total/rank_new/rank_male/rank_female，与榜单页 4 个页签吻合；rank 系列字段说明有榜单数据模型、请求 token、来源 id、分页 footer 和本地缓存。
2. 首页榜单走缓存优先 + 静默刷新：日志明确有「首页榜单数据尚在有效期内」「榜单页已加载缓存分类及首个分类的书籍」「正在静默拉取推荐榜单」「开始执行榜单全量静默更新...」「榜单全量静默更新完成」「榜单书籍快照已更新」「榜单分类快照已更新: count=」「[引擎就绪] 自动触发首页榜单刷新」。
3. 榜单数据支持插件书源透传：日志含 [插件榜单分类透传]、[插件榜单列表透传]、[插件榜单子分类透传] 的契约 ABI 错误处理，说明榜单不是写死，而是可由插件/书源提供。
4. 二级分类同样缓存：二级分类数据尚在有效期内、[手动刷新] 强制覆盖二级分类与书籍列表；分类页有「切换书源」按钮，说明多书源存在。

未确认（不要当结论）：

- 推荐权重/排序算法（DEX 加密，未见算法实现）——未确认。
- rank_total/rank_new/rank_male/rank_female 与具体区块的代码绑定关系——未确认（命名高度对应，但无类/方法映射）。
- http://47.103.62.118/api/（字符串池中的明文 HTTP 基址）是否为当前线上接口——未确认，建议运行时抓包验证。
- subCategoryDetail/{parentId}?pt={pt}&title={title}&source={source}、player/{albumId}/{trackId}?source={source}&title={title}&page={page}&entityType={entityType} 等路由模板——未确认是否当前版本使用，仅作为线索保留。
- 「猜你喜欢」「偏好」不存在于字符串池，不能据此说没有偏好算法；只能说当前版本没有这两个文案/字段。

---

## 6. 播放 / 迷你条 / 底部 dock

### 6.1 底部 dock（来自 home_0.xml，px→dp ÷4）

| 项 | 值 |
|---|---|
| 可见白色胶囊 | [47,2824][1073,3080] = 1,026×256px = 256.5×64dp |
| 左/右/底边距 | 左 47px=11.75dp；右（到屏幕）47px=11.75dp；底 88px=22dp |
| 外阴影/触控容器 | [47,2752][1393,3168] = 336.5×104dp |
| tab 数量 | 4（主页/分类/书架/我的） |
| 选中 tab（主页） | [95,2824][417,3080] = 80.5×64dp；图标 22×22dp；文字「主页」高 80px=20dp≈14sp |
| 未选中 tab | 192×256px = 48×64dp（图标 22×22dp） |
| 圆角 | 视觉为全圆角（半径≈32dp） |

### 6.2 迷你条（圆形悬浮播放器）

| 项 | 值 |
|---|---|
| 外框 | [1137,2824][1393,3080] = 256×256px = 64×64dp |
| 进度环 | [1145,2832][1385,3072] = 240×240px = 60×60dp |
| 位置 | 右侧距屏幕 47px=11.75dp，底部距屏幕 88px=22dp；与 dock 右缘间距 64px=16dp |
| 点击 | 点击 1265,2952 可进入全屏播放页（见 6.3） |

### 6.3 全屏播放页（截图 /tmp/player0.png）

- 打开方式：点迷你条 → 全屏深色渐变播放页。
- 结构（截图估算，px→dp）：
  - 中央方形封面卡约 1,010×1,010px ≈ 252×252dp（视觉约 264dp，含圆角/阴影）；
  - 书名「道士不好惹」约 24sp；标签行 3 个胶囊（困的睡不着 / 萌鹿剧场 / 骨头-萌鹿剧场）；集名「002 陈家祖训」；
  - 右中「跟读」开关；
  - 进度条为整屏宽约 3/4（截图实测）；左下 01:21 / 右下 09:49；
  - 底部控制：上一集 / 快退 15s / 播放暂停 76dp / 快进 15s / 下一集；最底部 6 个功能图标（章节列表/定时/倍速 1.00x/音量/设置/收藏）。
  - 播放页 uiautomator dump 在播放中会报 ERROR: could not get idle state（持续动画导致），已用截图记录；停止播放/强制重启后可正常 dump 其他页面。

### 6.4 层级与遮挡（我们遇到的问题）

- 层级：uiautomator 节点顺序（后出现者绘制在上）为：滚动内容 → dock 容器 [47,2752] → 迷你条 [1137,2824]。因此 dock 与迷你条都是 overlay，迷你条在 dock 之上，均不随内容滚动。
- dock 遮挡列表：dock 可见胶囊覆盖屏幕底部 64dp 高的矩形；页面内容在其下方继续滚动。实测首页第 0 帧时，总榜第二行封面 top=3015px（753.75dp），正被 dock 顶边 2824px（706dp）覆盖到 3080px——第一屏时总榜第二行上方 65px（16.25dp）被 dock 遮住，需上滑才能看全。
- 迷你条遮挡：64×64dp 圆在右下角，覆盖右侧列（x=1137–1312 与第三列 960–1312 重叠 175px=43.75dp；y=2824–3080 与卡片 top 3015 重叠 65px=16.25dp）。滚动时右侧列卡片从它下方穿过，会遮住卡片封面/文字。
- 底部安全距离：滚到底时最后一行作者底边 abs y=9,423px，局部 y=9,423-6,791=2,632px；dock 顶边局部 2,824px → 有 192px=48dp 空档，说明业务上给底部列表留了约 48dp 的 bottom padding，最后一行不会永久被盖住；但滚动过程中的中间行会被遮挡，迷你条是主要问题。

---

## 7. 可直接借鉴清单 vs 不借鉴清单

> 前提：用户明确说「不要完全借鉴」；以下按「布局参数可照搬、产品行为不照搬」分开。

### 7.1 建议照搬的布局参数

| # | 参数 | 来源（实测） | 用途 |
|---:|---|---|---|
| 1 | 页面左右边距 16dp；区块白卡宽 328dp（内容宽 296dp） | [64..1376]×4 | 360dp 屏幕通用栏宽 |
| 2 | 区块标题左缩进 24dp；标题行高 32dp，字号约 22sp 粗体；标题到白卡 20dp | [96,704]、[96,1967] | 层级清楚、不拥挤 |
| 3 | 白卡圆角 + 16dp 内边距；区块间白卡间距 72dp（标题上下各 20dp） | [64,2175][1376,3791] 等 | 大区块呼吸感 |
| 4 | 3 列网格：封面 88×122.25dp（≈5:7），列间距 16dp，行 pitch 194dp；书名 13sp 两行位 32dp；作者 10sp | 总榜/新书/热血/甜蜜 | 榜单/推荐密集展示 |
| 5 | 最近收听 hero：328×235.75dp；内边距 16dp；标题约 28sp、标签 12sp、集名 14sp、时间 10sp；进度条高 32dp、按钮 48–52dp | [64,928][1376,1871] | 首页「继续听」入口 |
| 6 | 分类页页签条 328×56dp；页签文字约 15–16sp；分类 tile 104×84dp、图标 56dp、标签约 15sp；3 列、横间距 8dp、纵间距 16dp | [64,448][1376,672]、[64,1072][480,1408] | 分类页高密度网格 |
| 7 | 二级书单卡 328×144dp；封面 90×120dp；左/上内边距 12dp；标题 18–20sp、作者/播放量 14sp；卡间距 16dp | [64,1024][1376,1600] | 搜索结果/分类书单 |
| 8 | 榜单卡右侧名次 20sp（01/02/03 金色/灰色） | [1255,1184][1328,1264] | 排行榜 |
| 9 | 底部 dock 可见胶囊 256.5×64dp、底边距 22dp；选中 tab 80.5dp、未选中 48dp、图标 22dp、文字 14sp | [47,2824][1073,3080] | 底部导航参考（但见 7.3） |

### 7.2 建议保留我们自己的做法（不照搬）

| # | 我们的做法 | 理由（摸鱼实测） |
|---:|---|---|
| 1 | 保留下拉刷新（有明确 spinner / 刷新时间 / 失败提示） | 摸鱼首页没有可见下拉刷新：下拉 1400px 无 loading、26 个文本节点完全不变、y≥1500px 像素差 0%；它用「缓存 + 静默刷新」。我们不应把这种「无反馈刷新」抄过来，用户会以为没刷新 |
| 2 | 保留偏好设置（音质/倍速/跳过片头/主题/推荐偏好） | 摸鱼字符串池里「偏好」0 命中，只有「播放设置」「书籍设置」「正在使用全局设置」；设置入口很薄。我们自己的 PlayerPrefs/DataStore 设置要保留 |
| 3 | 保留我们自己的多书源实现 | 摸鱼确实有「切换书源」和 [插件榜单...透传]，但它是插件 ABI + 榜单透传的复杂耦合；我们已有自己的多源架构，不要为了照搬 UI 引入它的插件协议 |
| 4 | 保留本地推荐（RecommenderRules，零网络） | 摸鱼首页是 rank_* 榜单驱动（rank_total/rank_new/rank_male/rank_female），榜单来自插件书源；我们项目明确「全程零网络」，应继续用本地收听统计推荐，不抄它的榜单/插件推荐模型 |
| 5 | 保留底部 90dp 内容留白 + 全宽迷你条 | 摸鱼 dock+迷你条是悬浮 overlay，滚动中会挡住卡片（6.4 已量化）；我们的 MiniPlayerBar 方案是底部 64dp 条、列表底部预留 90dp，视线更干净 |
| 6 | 保留 2 列书架海报墙 | 摸鱼 3 列 88dp 封面偏小（适合榜单密集浏览），我们书架是 2 列大封面（10.6 节：2 列、间距 14dp、底部 90dp），更适合自用书库 |

### 7.3 不建议照搬的（负面清单）

1. 浮动 dock + 圆形迷你条的组合：两者叠加在列表上，滚动时必然遮挡（问题在我们 App 已踩过；建议用固定底栏或全宽迷你条 + 底部 inset）。
2. 无反馈的静默刷新：用户下拉看不到 spinner/时间，容易误判死数据；我们保留显式下拉刷新。
3. rank_total/rank_new/rank_male/rank_female 的硬编码 4 榜单首页：信息架构固定，不适合我们「本地书库 + 多源」的产品；可作为「榜单块」组件借鉴，不作为首页唯一模型。
4. 360 SecShell 加固与 229 个广告 SDK 组件：这是发行/变现包袱，不是 UI 参考；我们 App 自用、无广告、零账号，不应引入。
5. 业务文案硬编码在加密 DEX：不可维护；我们继续用资源/常量管理文案。
6. 第一屏底部第二行被 dock 覆盖：如果照搬 3 列白卡，必须给列表底部加 64dp+ 的 bottom inset；摸鱼自己第一屏也出现遮挡（第 0 帧总榜第二行被 dock 盖住 16.25dp）。

---

## 附录 A. 证据与复现命令

### A.1 关键原始文件

| 文件 | 说明 |
|---|---|
| /sdcard/Download/DSH-Go/摸鱼听书-V1.29.apk | 目标 APK（58,217,070 bytes） |
| /tmp/home_0.xml … /tmp/home_6.xml | 首页大步长 uiautomator dump（0/1/2/3 帧可见 5 区块） |
| /tmp/fine_0.xml … /tmp/fine_12.xml | 首页 800px 步长 dump（用于求绝对滚动偏移） |
| /tmp/cat0.xml / /tmp/cat1.xml / /tmp/rank0.xml | 分类页 / 二级书单 / 排行榜 dump |
| /tmp/refresh_before.xml / refresh_after.xml / refresh_mid.png | 下拉刷新前后证据 |
| /tmp/player0.png | 全屏播放页截图（播放中 uiautomator 不能 idle） |

### A.2 复现命令

    APK='/sdcard/Download/DSH-Go/摸鱼听书-V1.29.apk'
    aapt dump badging "$APK" | head -5
    apksigner verify --print-certs "$APK"
    aapt dump --values resources "$APK" > /tmp/res_values.txt
    unzip -l "$APK" | grep -E 'res/layout|libSecShell|classes.dex'
    # 首页 dump（需先 force-stop 再启动，避免播放动画导致 uiautomator 不能 idle）
    adb -s emulator-5554 shell am force-stop com.crawler.listener
    adb -s emulator-5554 shell am start -W -n com.crawler.listener/.MainActivity
    adb -s emulator-5554 shell uiautomator dump /sdcard/home_0.xml
    adb -s emulator-5554 pull /sdcard/home_0.xml /tmp/home_0.xml
    # 滚动并连续 dump
    adb -s emulator-5554 shell input swipe 720 2300 720 1500 250
    # 下拉刷新见证
    adb -s emulator-5554 shell input swipe 720 900 720 2300 800

### A.3 DEX 字符串池提取（Python 片段）

    import re
    buf = open('/tmp/apk/classes.dex','rb').read()
    pat = re.compile(rb'(?:[\x20-\x7E]|[\xE4-\xE9][\x80-\xBF]{2})+')
    for m in pat.finditer(buf, 73_600_000, 74_050_000):
        s = m.group().decode('utf-8','replace')
        if any(k in s for k in ['推荐','榜单','新书','男频','女频','偏好','设置']):
            print(m.start(), s)

> 为什么用偏移 73.6–74.05MB：壳 DEX 头部声明 data_size=1,048,724，前 1.18MB 是壳类；其后附加区在约 73.6MB 处出现连续的明文 UTF-8 字符串池（相邻字符串按字母序），这是本报告全部「DEX 字符串」的依据。真实代码段仍加密，本报告不把字符串池的相邻关系当作代码上下文。

### A.4 关键差异/限制

- 加固：360 SecShell 使静态阅读业务代码不可行；所有「推荐算法/接口」结论只能到字符串/日志层，不能到实现层。
- 字号：uiautomator 无 textSize，本报告字号为「字宽/字形高度反推」，±2sp；精确值需抓 Compose semantics（未做，不臆测）。
- 下拉刷新：本机实测下拉只 overscroll；如果后续版本有刷新逻辑，需以新 APK 复测。
- 播放页：播放中 uiautomator 报 could not get idle state，播放页尺寸来自截图估算，不用于精确布局。

---

## 附录 B. 完整组件名单（备查，来自 manifest）

> 共 232 个。按 kind 列出全部类名（去重）；应用自身 3 个已在上文单列。

**activity（180）**：com.crawler.listener.MainActivity、androidx.media3.session.BluetoothValidationActivity、com.kc.openset.activity.OSETNativeViewAdAppInfoWebViewActivity、com.kc.openset.activity.OSETWebViewActivity、com.kc.openset.sdk.apiad.OSETAPIRewardADActivity、com.kc.openset.sdk.apiad.OSETAPIInterstitialAdActivity、com.kc.openset.sdk.apiad.OSETDownloadActivity、com.kc.openset.activity.EmptyActivity、com.kc.openset.activity.OSETDpRelayActivity、com.kc.openset.activity.OSETDpRelayActivityIsolated、com.kc.aw.activity.PtgWebActivity、com.kc.aw.activity.PtgRewardVideoPortraitActivity、com.kc.aw.activity.PtgRewardVideoLandscapeActivity、com.kc.aw.activity.PtgInteractionPortraitActivity、com.kc.aw.activity.PtgInteractionLandscapeActivity、com.kc.aw.activity.PtgLaunchActivity、com.kc.bw.appsdkdex.WMPortraitActivity、com.kc.bw.appsdkdex.WMLandscapeActivity、com.kc.cw.ad.AdActivity、com.kc.cw.ad.internal.activity.BrowserAdActivity、com.kc.cw.ad.internal.activity.DownloadDialogActivity、com.kc.cw.ad.internal.activity.StopoverDialogActivity、com.kc.cw.ad.internal.activity.EndingPageActivity、com.kc.cw.ad.TransparentActivity、com.alimm.tanx.core.ad.browser.TanxBrowserActivity、com.alimm.tanx.core.ad.ad.template.rendering.reward.RewardVideoPortraitActivity、com.alimm.tanx.core.ad.ad.template.rendering.reward.RewardPortraitActivity、com.alimm.tanx.core.ad.ad.template.rendering.table.screen.TableScreenPortraitActivity、com.ss.android.downloadlib.activity.TTDelegateActivity、com.byazt.q.JumpKllkActivity、com.ss.android.socialbase.appdownloader.view.DownloadHandleNotificationActivity、com.ss.android.socialbase.appdownloader.view.DownloadTaskDeleteActivity、com.byazt.dp.JumpUnknownSourceActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTNativePageActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTWebPageActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTSevenScreenWebPageActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTVideoWebPageActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTVideoScrollWebPageActivity、com.bytedance.sdk.openadsdk.core.activity.base.TTDelegateActivity、com.bytedance.sdk.openadsdk.core.component.reward.activity.TTRewardVideoActivity、com.bytedance.sdk.openadsdk.core.component.reward.activity.TTFullScreenVideoActivity、com.bytedance.sdk.openadsdk.core.component.reward.activity.TTRewardVideoLandscapeActivity、com.bytedance.sdk.openadsdk.core.component.reward.activity.TTFullScreenVideoLandscapeActivity、com.byazt.fk.Stub_Standard_Activity、com.byazt.fk.Stub_Standard_Portrait_Activity、com.byazt.fk.Stub_Standard_Activity_T、com.byazt.fk.Stub_Standard_Landscape_Activity、com.byazt.fk.Stub_Activity、com.byazt.fk.Stub_SingleTask_Activity_T、com.byazt.fk.Stub_SingleTask_Activity、com.byazt.wp.ApiDownloadHandleNotificationActivity、com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityProxy、com.bytedance.android.openliveplugin.stub.activity.DouyinAuthorizeActivityLiveProcessProxy、com.bytedance.android.openliveplugin.stub.activity.StubActivity$Activity_Portrait、com.bytedance.android.openliveplugin.stub.activity.StubActivity$Activity_Portrait2、com.bytedance.android.openliveplugin.stub.activity.StubActivity$Activity_Portrait3、com.bytedance.android.openliveplugin.stub.activity.StubActivity$Activity_Portrait4、com.bytedance.android.openliveplugin.stub.activity.StubActivity$Activity_Portrait5、com.byted.live.lite.Activity_bytelive_singleTask4、com.byted.live.lite.Activity_bytelive_singleTop3、com.byted.live.lite.Activity_bytelive_singleTop2、com.byted.live.lite.Activity_bytelive_singleTop5、com.byted.live.lite.Activity_bytelive_singleTop4、com.byted.live.lite.Activity_bytelive_standard、com.byted.live.lite.Activity_bytelive_singleTop1、com.byted.live.lite.Activity_bytelive_singleTask1、com.byted.live.lite.Activity_bytelive_singleTop6、com.byted.live.lite.Activity_bytelive_singleTask2、com.byted.live.lite.Activity_bytelive_singleTask3、com.byted.live.lite.Activity_main_singleTask1、com.byted.live.lite.Activity_main_singleTask2、com.byted.live.lite.Activity_main_singleTask3、com.byted.live.lite.Activity_main_singleTask4、com.byted.live.lite.Activity_main_standard、com.byted.live.lite.Activity_main_singleTop1、com.byted.live.lite.Activity_main_singleTop2、com.byted.live.lite.Activity_main_singleInstance1、com.byted.live.lite.Activity_main_singleTop5、com.byted.live.lite.Activity_main_singleTop6、com.byted.live.lite.Activity_main_singleTop3、com.byted.live.lite.Activity_main_singleTop4、com.byted.live.lite.Activity_bytelive_singleInstance1、com.bytedance.msdk.api.activity.TTDelegateActivity、com.bytedance.msdk.api.activity.TTTransparentActivity、com.sigmob.sdk.base.common.TransparentAdActivity、com.sigmob.sdk.base.common.AdActivity、com.sigmob.sdk.base.common.PortraitAdActivity、com.sigmob.sdk.base.common.LandscapeAdActivity、com.sigmob.sdk.base.common.PortraitTransparentAdActivity、com.sigmob.sdk.base.common.LandscapeTransparentAdActivity、com.sigmob.sdk.nova.ui.reward.QuickRewardVideoActivity、com.baidu.mobads.sdk.api.AppActivity、com.baidu.oauth.sdkbqt.view.WebViewActivity、com.baidu.mobads.sdk.api.MobRewardVideoActivity、com.baidu.mobads.sdk.api.BdShellActivity、com.kwad.sdk.api.proxy.app.AdWebViewActivity、com.kwad.sdk.api.proxy.app.KsFullScreenVideoActivity、com.kwad.sdk.api.proxy.app.KsFullScreenLandScapeVideoActivity、com.kwad.sdk.api.proxy.app.KsRewardVideoActivity、com.kwad.sdk.api.proxy.app.KSRewardLandScapeVideoActivity、com.kwad.sdk.api.proxy.app.FeedDownloadActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$KsTrendsActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$ProfileHomeActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$ProfileVideoDetailActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$TubeProfileActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$ChannelDetailActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$TubeDetailActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$EpisodeDetailActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$RequestInstallPermissionActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$GoodsPlayBackActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity2、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity3、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity4、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity5、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity6、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity7、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity8、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity9、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity10、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity11、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity12、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity13、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity14、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity15、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity16、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity17、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivity18、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleTop1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleTop2、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleTop3、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleInstance1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleInstance2、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$FragmentActivitySingleInstance3、com.kwad.auth.login.KwadRouteHandlerActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$DeveloperConfigActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivity、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleTop1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleTop2、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleTask1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleTask2、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleInstance1、com.kwad.sdk.api.proxy.app.BaseFragmentActivity$LandscapeFragmentActivitySingleInstance2、com.kwad.sdk.api.proxy.app.WebPageActivity、com.kwad.sdk.api.proxy.app.PayResultActivity、com.qq.e.ads.ADActivity、com.qq.e.ads.PortraitADActivity、com.qq.e.ads.LandscapeADActivity、com.qq.e.ads.RewardvideoPortraitADActivity、com.qq.e.ads.RewardvideoLandscapeADActivity、com.qq.e.ads.DialogActivity、com.beizi.ad.v2.activity.BeiZiNewInterstitialActivity、com.beizi.ad.v2.activity.BeiZiNewRewardVideoActivity、com.beizi.ad.internal.activity.DownloadAppInfoActivity、com.beizi.ad.internal.activity.BeiZiDownloadDialogActivity、com.beizi.ad.v2.activity.BeiZiLandingPageActivity、com.beizi.ad.v2.activity.BeiZiNewLandingPageActivity、com.beizi.ad.v2.activity.BeiZiLandingActivity、com.beizi.fusion.asnp.adn.ad.widget.activity.ASNPDownloadPromptActivity、com.beizi.fusion.asnp.adn.ad.widget.activity.ASNPDlInfoDetailActivity、com.beizi.fusion.asnp.adn.ad.widget.activity.ASNPAdActivity、com.beizi.fusion.asnp.adn.ad.widget.activity.ASNPLandingPageActivity、com.beizi.fusion.asnp.adn.ad.widget.activity.ASNPRewardVideoActivity、com.hailiang.advlib.ui.front.InciteADActivity、com.hailiang.advlib.ui.front.ADBrowser、com.octopus.ad.AdActivity、com.octopus.ad.internal.activity.BrowserAdActivity、com.octopus.ad.internal.activity.DownloadDialogActivity、com.octopus.ad.internal.activity.StopoverDialogActivity、com.octopus.ad.internal.activity.EndingPageActivity、com.octopus.ad.TransparentActivity、com.huawei.openalliance.ad.activity.FeedbackActivity、com.huawei.openalliance.ad.activity.PPSLauncherActivity、com.huawei.openalliance.ad.activity.PPSBridgeActivity、com.huawei.openalliance.ad.activity.PPSNotificationActivity、com.huawei.openalliance.ad.activity.AgProtocolActivity、com.huawei.openalliance.ad.activity.TemplateStubActivity、com.huawei.openalliance.ad.activity.UiengineStubActivity、com.huawei.openalliance.ad.activity.ComplianceActivity、com.huawei.openalliance.ad.activity.PPSShareActivity

**activity-alias（1）**：com.crawler.listener.kwad.KwadHandlerActivity

**service（20）**：com.crawler.listener.utils.service.PlaybackService、com.kc.aw.download.DownloadService、com.kc.cw.ad.DownloadService、com.byazt.ni.DownloadHandlerService、com.byazt.ni.RetryJobSchedulerService、com.byazt.li.DownloadNotificationService、com.byazt.yk.CSJDownloadService、com.byazt.au.DownloadHandleService、com.byazt.yk.SqlDownloadCacheService、com.byazt.yk.CSJIndependentProcessDownloadService、com.byazt.pjz.BinderPoolService、com.byazt.wp.ApiDownloadHandlerService、com.kwad.sdk.api.proxy.app.FileDownloadService$SharedMainProcessService、com.kwad.sdk.api.proxy.app.FileDownloadService$SeparateProcessService、com.kwad.sdk.api.proxy.app.DownloadService、com.kwad.sdk.api.proxy.app.ServiceProxyRemote、com.qq.e.comm.DownloadService、com.beizi.ad.DownloadService、com.beizi.fusion.asnp.adn.ad.download.service.DownloadService、com.octopus.ad.DownloadService

**receiver（3）**：androidx.profileinstaller.ProfileInstallReceiver、com.byazt.iv.Collector、com.byazt.z.DownloadReceiver

**provider（28）**：com.kc.openset.util.OSETFileProvider、com.kc.aw.lib.provider.PtgFileProvider、com.kc.bw.appsdkdex.provider.WMLifecycleProvider、com.kc.bw.appsdkdex.WMFileProvider、com.kc.cw.ad.SSAdProvider、androidx.startup.InitializationProvider、com.aliyun.sls.android.producer.provider.SLSContentProvider、com.bytedance.sdk.openadsdk.TTFileProvider、com.sigmob.sdk.SigmobFileV4Provider、com.qq.e.comm.GDTFileProvider、com.byazt.sa.DownloaderServerManager、com.byazt.sa.MainServerManager、com.byazt.fd.TTMultiProvider、com.byazt.kc.MainServerManager、com.byazt.yt.MainProcessProviderProxy、com.byazt.ye.FileProvider、com.bytedance.android.openliveplugin.process.server.LiveServerManager、com.byted.live.lite.ServerManager_bytelive、com.byted.live.lite.ServerManager_push、com.byted.live.lite.ServerManager_downloader、com.sigmob.sdk.SigmobFileProvider、com.baidu.mobads.sdk.api.BdFileProvider、com.kwad.sdk.api.proxy.app.AdSdkFileProvider、com.beizi.fusion.provider.BZFileProvider、com.hailiang.advlib.core.CPCFileProvider、com.octopus.ad.OctopusProvider、com.huawei.openalliance.ad.provider.PPSECProvider、com.SecShell.SecShell.CP
