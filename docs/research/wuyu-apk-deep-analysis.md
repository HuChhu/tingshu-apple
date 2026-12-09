# 唔语 1.3.14 深度逆向分析报告（完整版）

> **SUPERSEDED（历史快照）**：唔语早期静态分析；最终 login/Shark/音频以 `wuyu-login-final-v3.md`、`wuyu-final-closed.md`、`wuyu-login-shark-final.md` 为准。

> 目标：/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk
> 大小：59,062,504 bytes；SHA-256：7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031
> 包名：app.shengshe.top；应用名：唔语；版本：1.3.14 / versionCode 2082
> 分析时间：2026-11-29 15:51–17:00（Asia/Shanghai）
> 方法：aapt/apksigner/unzip + Craft Android 工具 + Flutter/Dart AOT 结构分析 + 真机 root 应用数据取证 + 无障碍 UI 树 + 静态字符串全量提取。
> 说明：token、cookie、手机号、设备标识只记录字段名和结构，正文不展开原值。

## 0. 结论速览

| 项 | 结论 |
|---|---|
| 技术栈 | Flutter（Dart 3.12.2 / libapp.so AOT）+ Android 5 DEX 原生插件层 |
| 主业务位置 | libapp.so 的 Dart AOT 快照；DEX 里没有 app.shengshe.top 业务类（只有 MainActivity/R） |
| 加固/壳 | 没有整体加固壳；5 个 DEX 均正常可读；libsecsdk 是安全/解释器加固，libzeus_direct_dex 是 Pangle DirectDex |
| DEX | 5 个，46,221 个类、318,507 个方法；主要来自广告/阅读器/Flutter embedding |
| Flutter 包 | package:shengjian，110 个源文件路径：views 57、api 22、controllers/services 7、models 7 |
| 业务模型 | 自建账号 JWT + 4 个书源 xm/qt/lr/fq（另有 ty 模块未出现在数据中） |
| 书架 | 13 本 / 14,706 集；xm 8 / qt 2 / lr 2 / fq 1 |
| 播放入口 | groupIndex + sourceIndex + progress（毫秒）；章节按 20 集一组 |
| 后端 | API 端口 8899：ap1.wuyti.top、ap1.mobai12.top、47.239.185.176、47.76.165.64；播放 URL 端口 8891；Shark 权限域 app.sojan.top:7730/privileges |
| 特色 | 书架/搜索/榜单/详情/播放器/后台播放/倍速/跳片头片尾/定时关闭/第三方账号绑定/小红花/抽奖/免广告/VIP/多广告 SDK |
| 音频/账号 | 已抓到 qtfm 真实 m4a 直链（vohwod-client-sign.qtfm.cn，见 wuyu-final-gaps.md）；user/detail 与 app-config/ad 已用 SharkEnc key 解出字段（敏感值不展开）；/user/login POST 与 app.sojan 权益接口仍未触发 |

---

## 1. 样本与方法

### 1.1 静态
- aapt dump badging：minSdk 24 / targetSdk 33 / compileSdk 35，38 个权限，256 个组件（198 activity + 2 alias + 26 service + 8 receiver + 22 provider）。
- apksigner：仅 v2 签名；证书 CN=xin，SHA-256 3caee1b350f8151c485397e9ca41870409cc5cca0a98f864569c7b9b6f77ab6d；v1/v3/v4 false。
- unzip：4,782 个条目，96 个 assets，5 个 classes*.dex，18 个 arm64-v8a native 库。
- Craft：DEX 逐文件类数 8,430 / 7,597 / 10,162 / 9,242 / 10,790；总 46,221 类；方法 318,507。
- Flutter 识别：libapp.so 9,110,416 bytes，snapshot hash ace654289f5abc240509fc941453ebc5；libflutter.so 11,580,816 bytes，Dart VM 3.12.2 (stable) android_arm64。
- Dart 字符串：libapp.so 提取 26,133 条可读字符串、110 个 package:shengjian 源文件路径、26 个 URL。

### 1.2 真机 root 取证
- 真机安装包已存在：app.shengshe.top，uid u0_a459（appId 10459），版本 1.3.14/2082。
- /data/data/app.shengshe.top 受 FBE 保护，root 直接读被拒；以应用 UID su 10459 打包，得到 26,894,848 bytes tar、27MB、342 个文件。
- 业务数据全部在 shared_prefs/FlutterSharedPreferences.xml；databases 里 7 个 .db 全是广告/测量/Weapon SDK。

### 1.3 动态 UI
- 真机 adb uiautomator/无障碍树可读 Flutter 语义节点，文案完整；已确认书架页、我的页、设置页结构。
- 书架：顶部搜索框；我的书架；编辑/提示/清空书架；3 列书卡；底部书架/我的两个 tab。
- 我的：抽奖、设置、账号/累计听书/畅听无限制/免广告/超级用户、7 小红花兑、播放记录、用户中心、官方发布、检查更新。
- 设置：打断提醒/提醒更新/展示热榜、后台优化策略、广告启用设置（开屏/暂停弹窗/播放页封面）。

---

## 2. APK、签名与组件

| 项 | 值 |
|---|---|
| 包名 | app.shengshe.top |
| 应用名 | 唔语 |
| versionName / Code | 1.3.14 / 2082 |
| minSdk / targetSdk / compileSdk | 24 / 33 / 35 |
| 签名 | v2 only；CN=xin；SHA-256 3caee1b350f8151c485397e9ca41870409cc5cca0a98f864569c7b9b6f77ab6d |
| 权限 | 38 个（INTERNET、FOREGROUND_SERVICE_MEDIA_PLAYBACK、POST_NOTIFICATIONS、READ_MEDIA_AUDIO、REQUEST_INSTALL_PACKAGES、SYSTEM_ALERT_WINDOW、QUERY_ALL_PACKAGES、RECORD_AUDIO、LOCATION、READ_PHONE_STATE 等） |
| 组件 | 198 activity + 2 activity-alias + 26 service + 8 receiver + 22 provider = 256 |
| Application | android.app.Application；usesCleartextTraffic=true；allowBackup=false；extractNativeLibs=false |
| 入口 | app.shengshe.top.MainActivity |

组件绝大多数来自广告 SDK 与 Flutter 插件（Pangle、快手、百度 Mobads、优量汇、Sigmob、倍孜、MBridge、Windmill、SealH 等），不是自研业务页面。

---

## 3. 应用架构

### 3.1 Flutter 侧（真正业务）

libapp.so 内可读的 package:shengjian/... 源文件路径 110 个，结构如下：

- 启动/导航：main.dart、splash_page.dart、home_screen.dart、router/router_main.dart、router/router_middle.dart；状态/路由使用 GetX（package:get）。
- 页面（views/）：
  - audio/views/main：音频主页面
  - audio/views/audio_detail：DetailContent、PanelHeader、PanelDrawUp、SourceList、detailHeader、detailScore、HorseRaceLamp、player_binding
  - audio/views/player：Player、DoubleSpeed、SkipBeginAndEnd、clock、play_list、common
  - audio/views/playerOverlay：播放悬浮层
  - audio/views/search/search_list：搜索
  - rank/Rank、RankDetail + RankController/RankDetailController：榜单
  - login/LoginView、RegisterView、RegisterController、UserController、other_plant_controller、xm_view：账号/注册/第三方绑定
  - my/my、play_history、flower_exchange、user_center、setup/Setup、setup/AdSetup：我的/历史/小红花/用户中心/设置/广告设置
  - audio/views/updatePopup/UpdatePopup：更新弹窗
- API（api/，22 个文件）：
  - audio.dart、auth_network.dart、crypto.dart、flower_api.dart、hot_top.dart、other_platform_api.dart、update.dart、user_api.dart、user_api_v2.dart、xm_parser.dart、xm_search.dart
  - bp/：bp.dart、aggregation_api.dart、fq.dart、lr.dart、lr_cookie_api.dart、lr_search_cookie.dart、qt.dart、ty.dart、xm.dart
  - sj_nest/：feedback_manage_api.dart、setup_api.dart
- 控制器（controller/）：ad_controller、player_history_controller、shark_controller、valid_play_count_controller
- 服务（services/）：audio_handler、net_access、playback_resume_policy
- 模型（models/ + views/audio/models）：AudioBookModel、AudioSourceModel、BookConfigInfo、AccountBindInfo、ValidCountInfo（全部带 .g.dart 序列化）
- **AOT 方法级（Blutter）**：Dart SDK 3.12.2 从 Gitee 镜像构建成功；全量 asm 77MB / 1,181 文件 / 4,496 class / 13,440 方法签名；package:shengjian 104 文件 / 272 类 / 1,013 方法（全部有 addr/size）。关键入口：UserController.login@0x5a4e80、PlayerController.initPlayer@0x5ae9dc、MyAudioHandler._performLoadUrl@0x5ba9f4、AggregationApi.search@0x390208、RouterTable.getPages@0x675230。

### 3.2 Android/DEX 侧

- classes.dex：App 入口 + SealH WAP + 快手
- classes2.dex：ByteDance/Pangle
- classes3.dex：京东广告
- classes4.dex：快手 + 百度 Mobads
- classes5.dex：Flutter embedding + 插件
- 主要包：com/kwad 132、com/mbridge 54、com/baidu 46、com/bytedance 37、com/sigmob 27、com/beizi 21、com/sjm 21、com/xlx 23、com/windmill 31、androidx/media3 69、io/flutter 31、com/ryanheise 7。
- 结论：DEX 主要是广告/阅读器/Flutter 插件层，业务页面与状态在 Flutter AOT 中。资源表 14,604 条、1,370 个 string 名、1,129 个 layout 名（主要来自 SDK 资源）。

### 3.3 Native 库职责

| 库 | 作用 |
|---|---|
| libapp.so | Flutter AOT 业务代码（9.1MB） |
| libflutter.so | Flutter Engine / Dart VM 3.12.2（11.6MB） |
| libnative.so | SealH WAP SDK（NetUtils getSign/getUrl/MD5） |
| libane.so | 京东广告 AES/MD5/Base64 |
| libsecsdk.so | 自定义安全/解释器加固（JNI_OnLoad + 19 个 .cd* 导出） |
| libzeus_direct_dex.so | Volcengine Zeus/Pangle DirectDex 加载器 |
| libpangleflipped.so / libplt-base.so / libsgcore.so / libtanx.so / libti-monitor.so | Pangle/广告 SDK 配套 |
---

## 4. 功能地图

### 4.1 首页/书架
- 2 个底栏 tab：书架、我的。
- 书架顶部有搜索框：点击搜索，支持搜书、分类、演播者等。
- 书架标题「我的书架」，右侧「编辑」「提示」「清空书架」。
- 3 列网格（flutter.columnCount=3），卡片为封面 + 书名；实测 13 本，点击进入详情。
- 书架编辑模式可批量管理；清空书架有二次确认。

### 4.2 搜索
- search_list.dart + SearchController；接口 /searchList。
- 支持搜书、分类、演播者；搜索由多源聚合，结果列表按书名呈现（截图未见来源标签，具体排序/合并规则待动态确认）。
- 搜索历史本地保存；搜索结果可加入书架、进入详情。

### 4.3 榜单
- 源码有 Rank.dart / RankDetail.dart + RankController，接口 /rank/day；RankEnum 枚举。
- 但实测 1.3.14 的 UI 未发现独立分类/榜单入口（首页只有书架/我的两个 tab，搜索页也未发现分类/榜单 tab）；该功能可能是隐藏/未启用，入口待确认。

### 4.4 书籍详情
- DetailContent、PanelHeader、PanelDrawUp、SourceList、detailHeader、detailScore、HorseRaceLamp。
- 展示封面、书名、作者/演播、简介、评分、来源列表、章节列表；支持切换来源、加入书架、播放；实测底部有「开始播放 / 添加至书架 / 详情 / 选集」，评分 10.0，付费书显示购买须知。
- AudioBookModel 字段：entityId/source_api/paymentType/id/title/cover/desc/category/author/performer/score/view/lick/total/sourceList。

### 4.5 播放器
- Player.dart、DoubleSpeed.dart、SkipBeginAndEnd.dart、clock.dart、play_list.dart、player_overlay.dart。
- 功能：播放/暂停、上一集/下一集、播放列表、倍速、跳过片头/片尾、定时关闭/睡眠定时、后台播放（audio_service + just_audio）、通知栏控制、播放历史、播放进度恢复；实测播放器底部工具条为「每日抽奖 / 定时 / 列表 / 倍速 / 片头片尾」，进度条两侧有 ±15 秒。
- BookConfigInfo 保存：bookName、gradeName、cover、sourceApi、bookId、groupIndex、sourceIndex、progress(ms)、skipHead、skipEnd、doubleSpeed、orderType。
- 播放快照 currentPlayingBookSnapshot：当前书 + groupList（每 20 集一组）+ sourceList（20 集）+ groupIndex。
- playback_resume_policy.dart 负责续播策略。

### 4.6 我的/账号
- 我的页显示：账号、累计听书 187 小时（样本）、畅听无限制/免广告/超级用户、7 小红花、播放记录、用户中心、官方发布、检查更新。
- LoginView/RegisterView：自建账号登录/注册；/user/login、/user/loginCheck、/user/register、/user/getQrcode、/user/detail。
- 第三方账号绑定：other_plant_controller + xm_view；/app-user/bindInfo、/app-user/unbindInfo；本样本绑定喜马拉雅 xm（cookie + 手机号 + isVip）。
- 用户中心实测项：身份信息（超级用户）、奖励记录、修改密码、绑定三方账号、同步账号信息、上传进度记录、下载进度记录、退出登录。
- 播放记录：playHistory + /playHistory；实测列表显示书名/章节/进度，可管理。

### 4.7 小红花/抽奖/会员
- 小红花：FlowerController、flower_exchange.dart；接口 /flower/get、/flower/exchange、/flower/remain、/flower/remain_time、/flower/start_time。
- 抽奖/礼物：/gift/checkPick、/gift/doublePickCount；我的页显示「抽奖(已连抽 0 天)」。
- 会员/超级用户：SharkController、SharkCrypto、x-shark-key、http://app.sojan.top:7730/privileges；本地 vipExpireTime、isVip、vipFreeType。
- 广告开关：我的→设置→广告启用设置；/app-config/ad、/user/updateAdConfig。

### 4.8 设置
- 打断提醒（提醒更新/展示热榜）、后台优化策略（可选《无限制》）、广告启用设置（开屏广告/暂停弹窗广告/播放页封面广告）、检查更新。
- /app-config、/app-config/checkVersion、/app-config/ad。

### 4.9 更新
- UpdatePopup.dart + update.dart；/app-config/checkVersion；强制/普通更新、下载 APK、安装。

### 4.10 反馈/其他
- /book-feed-back/add；sj_nest/feedback_manage_api、setup_api。
- 官方发布、用户协议/隐私政策等（我的页）。

---

## 5. 数据模型（真机取证）

业务数据全部在 shared_prefs/FlutterSharedPreferences.xml，共 17 个键；没有业务 SQLite/Hive。

### 5.1 书架 flutter.bookshelf
- 13 本，编码为 "This is the prefix for a list." + Java ArrayList 序列化后 base64；每项是 AudioBookModel JSON。
- source_api 统计：xm 8、qt 2、lr 2、fq 1；合计 14,706 集。
- 字段：entityId、source_api、paymentType、id、title、cover、desc、category、author、performer、score、view、lick、total、sourceList。
- 重要：lick 就是点赞字段（不是 like）；fq 的 19 位 entityId 必须按字符串处理。

### 5.2 播放配置 flutter.bookConfig
- 10 条；xm 6、qt 2、lr 1、fq 1。
- 与书架交集 7 条；3 条只在播放配置（18109726/77615573/3161070），6 本只在书架。
- 字段：bookName、gradeName、cover、sourceApi、bookId、offset、index、groupIndex、sourceIndex、progress(ms)、skipHead、skipEnd、doubleSpeed、orderType。
- 当前样本 doubleSpeed 全 1.0、orderType 全 UP；progress 1,137–450,815ms。

### 5.3 当前播放快照
- flutter.currentPlayingBookSnapshot：audioBookModel + groupIndex=0 + groupList（1~20…301~320，共 16 组）+ sourceList（20 条）。
- 当前书 xm/118142691《我的饭馆通北宋》；sourceList[1] 是 0002 集；与 bookConfig 第 10 条一致。
- 章节 URL 是伪 URL：type=xm&trackId=...&title=...&entityId=...；index 为源侧 trackId；payTag 1/4（推测免费/付费）。

### 5.4 账号与登录态
- flutter.token：自建账号 JWT（HS256，username/deviceId/loginTime/iat，无 exp）。
- flutter.bindInfoSharedKey：第三方绑定 JSON（type=xm、ck 11 个 cookie 字段、phone、isVip、vipExpireTime）。
- flutter.xm_search_cookie / xm_search_version / xm_search_phone_version / xm_search_ios_version：喜马拉雅搜索伪装参数（iOS 9.1.51）。
- flutter.activeBookType=xm、activeBookId=118142691。
- flutter.ValidPlayCountList：有效播放计数（entityId/sourceApi/count），当前 1 条。

### 5.5 其他键
- flutter.linePreferenceKey4=2、flutter.columnCount=3（书架 3 列）。
- flutter.hadShowSplashPopupTip1=true（启动提示）。
- flutter.xmCkKeepAliveDateKey=2026-11-29（cookie 保活日期）。

---

## 6. 网络与 API

### 6.1 候选服务端
- 主 API：https://ap1.wuyti.top:8899；备用：https://ap1.mobai12.top:8899
- 直连 IP：https://47.239.185.176:8899、https://47.76.165.64:8899（内存字符串还出现 host: 47.76.165.64:8899、ssh: 47.76.165.64:8899）
- Shark 权限/会员：http://app.sojan.top:7730/privileges（x-shark-key）；静态资源 http://119.23.235.134:5244/d/tianyi1/shark_static/logo.png
- 以上端口/主机来自唔语进程内存扫描（78MB 可打印字符串）：ap1.wuyti.top 为编译期默认/回退（DNS→47.76.165.64），ap1.mobai12.top:8899 在运行堆区与 SharedPreferences 同页重复出现，判为当前 API 基址；47.76.165.64:8899 实测收到 Dart/3.12 的封面请求。
- **播放 URL 专用端口 8891**：AOT createPlayUrl 的常量表为 [https://ap1.mobai12.top, https://ap1.wuyti.top, https://47.76.165.64, https://47.239.185.176]，统一拼接 “:8891”；非 ty 源还会调用 `_enc` 加密查询参数（AES key 与 SharkEnc 相同）。这解释了音频请求为何不走 8899，也解释了抓包只看到前置元数据、没看到明文 media URL。
- 直连内容源（动态抓包实测）：
  - 喜马拉雅：m.ximalaya.com/m-revision/page/album/v2/queryAlbumPage/{albumId}（专辑详情）、pc.ximalaya.com/simple-revision-for-pc/album/v1/getTracksList（章节，pageNum/pageSize/sort）、search.ximalaya.com/hub/front/v1（POST 搜索，JSON 316B）、passport.ximalaya.com/page/m/login
  - 蜻蜓 FM：search.qtfm.cn/v3/search?include=channel_ondemand&k=（page/pagesize）、app.qtfm.cn/m-bff/v1/channel/、v2/channel/
  - 懒人：m.lrts.me/ajax/searchBook?keyWord=&pageSize=30&pageNum=1、m.lrts.me/book/
  - 番茄/听友：经 /bp/* 聚合接口

### 6.2 已确认 API 路径（libapp 字符串）
| 路径 | 用途推断 |
|---|---|
| /app-book/config | 书籍配置/播放配置 |
| /app-book/getBookshelf | 拉取书架 |
| /app-book/sync | 同步书架 |
| /app-book/syncBookshelf | 书架批量同步 |
| /app-client/clearBookShelves | 清空云端书架 |
| /app-config | 客户端配置 |
| /app-config/ad | 广告配置 |
| /app-config/checkVersion | 检查更新 |
| /app-user/bindInfo、/app-user/unbindInfo | 第三方账号绑定/解绑 |
| /audioDetail | 音频详情 |
| /book-feed-back/add | 书籍反馈 |
| /bp/get_book_info、/bp/get_group_source_list、/bp/get_source_list、/bp/search2、/bp/tyRecentUpdate、/bp/url2/、/bp/lr/search-cookie | 多书源聚合/搜索/换源/最近更新 |
| /flower/get、/flower/exchange、/flower/remain、/flower/remain_time、/flower/start_time | 小红花 |
| /gift/checkPick、/gift/doublePickCount | 抽奖/礼物 |
| /rank/day | 日榜 |
| /searchList、/playHistory、/setup | 搜索/历史/设置 |
| /user/detail、/user/getQrcode、/user/ints、/user/login、/user/loginCheck、/user/register、/user/updateAdConfig | 账号/登录/二维码/广告 |
| /gatekeeper/business-vip-presale-new | 会员预购/广告门控（第三方 SDK） |
| /ajax/getBookInfo、/ajax/getBookMenu、/ajax/searchBook | 阅读器 SDK 内部接口（百度/FBReader 层） |
| /page/m/login | 喜马拉雅网页登录 |

### 6.3 模型与协议
- AudioBookModel：entityId、source_api、paymentType、id、title、cover、desc、category、author、performer、score、view、lick、total、sourceList。
- BookConfigInfo：bookName、gradeName、cover、sourceApi、bookId、offset、index、groupIndex、sourceIndex、progress、skipHead、skipEnd、doubleSpeed、orderType。
- AccountBindInfo：type、ck、phone、isVip、vipExpireTime。
- ValidCountInfo：entityId、sourceApi、count。
- HTTP 客户端：Dio（Dart）+ 自定义 request.dart/base_api.dart/net_access.dart；请求头包含 token、设备信息、source 版本等。
- 认证：自建账号 JWT；第三方内容源绑定 cookie（喜马拉雅）；Shark 用 x-shark-key 做会员/权限。
- 加密：shark_encrypt.dart、api/crypto.dart；libapp 内嵌 RSA 公钥；具体请求体加密算法待动态验证。

### 6.4 动态抓包实测（iptables UID 10459 透明代理）
- Flutter 忽略 Android 全局 HTTP 代理；最终用 root + iptables UID 10459 REDIRECT 80/443 到 mitmproxy + 系统 CA bind mount，抓到 11 条 flow，覆盖 5 个 API/搜索端点 + 6 个封面 CDN。
- 已捕获：
  - GET m.ximalaya.com/m-revision/page/album/v2/queryAlbumPage/72412455?albumCounts=track&v=...（200，ret/data/albumDetailInfo）
  - GET pc.ximalaya.com/simple-revision-for-pc/album/v1/getTracksList?albumId=72412455&pageNum=1&pageSize=20&sort=0（200，trackId/title/duration/url/playCount）
  - GET search.qtfm.cn/v3/search?include=channel_ondemand&k=a&page=1&pagesize=10（200，QingTing-iOS UA，errcode/errmsg/data）
  - POST search.ximalaya.com/hub/front/v1（200，JSON：search_version 6.1、kw、page、rows、core=album、searchId 等）
  - GET m.lrts.me/ajax/searchBook?keyWord=a&pageSize=30&pageNum=1（200，apiStatus/count/hasNext/list）
  - 6 个 imagev2.xmcdn.com / bookpic.lrts.me 封面（UA Dart/3.12 dart:io，证明 Flutter 网络栈）
- **自有 API 进一步抓到（wuyu-account2.flows，核心 29 条；后续累计 72 条含广告事件）**：
  - GET /app-config/info?version=1.3.14 → {canRegister, notice, openAd, enableXmCkCheck, enableXmLogin}
  - GET /user/detail → {crypted:"..."}（用户详情为加密串，未明文）
  - GET /app-book/getBookshelf → 10,146 bytes 书架 JSON
  - POST /app-book/syncBookshelf → 201
  - GET /app-config/checkVersion → {"msg":"已经是最新版了"}
  - GET /app-config/ad → {c:"...", x:"..."}（广告配置密文）
  - GET /flower/remain → 3；GET /gift/checkPick → {data:true}；GET /gift/doublePickCount → {data:0}
  - GET /bp/isD/{albumId}/{source} → false（判断是否已下载/有效）
  - GET /bp/tyRecentUpdate → 返回 ty 源书籍列表（确认 ty 源实际在线）
- 已捕获：qtfm 真实音频直链（vohwod-client-sign.qtfm.cn/m4a/...，见 wuyu-final-gaps.md）；此前 IPv6 443 是广告/另一条 CDN 流。仍缺 /user/login POST 与 app.sojan 权益接口；广告 SDK TLS 噪声未纳入。
- 收尾已复核：http_proxy=:0、adb forward/reverse 空、UID 10459 的 REDIRECT 规则已删、mitmdump 已停、CA bind mount 已卸载、SELinux Enforcing。

---

## 7. 书源引擎

### 7.1 源枚举
| source_api | 平台 | 识别证据 |
|---|---|---|
| xm | 喜马拉雅 | imagev2.xmcdn.com、passport.ximalaya.com、xm_search_cookie、bp/xm.dart |
| qt | 蜻蜓 FM | app.qtfm.cn、search.qtfm.cn、bp/qt.dart |
| lr | 懒人听书 | bookpic.lrts.me、m.lrts.me、bp/lr.dart、lr_cookie_api.dart |
| fq | 番茄畅听 | 番茄演播方、19 位 ID、bp/fq.dart |
| ty | 听友系（模块存在，本样本无数据） | bp/ty.dart、getTyAudioSourceGroupList、tyRecentUpdate |

### 7.2 源码结构
- api/bp/aggregation_api.dart：聚合多源（get_group_source_list / get_source_list / search2 / url2）。
- 单源适配器：fq.dart、lr.dart、qt.dart、ty.dart、xm.dart，各自封装搜索/详情/章节/音频 URL。
- xm_search.dart / xm_parser.dart：喜马拉雅搜索伪装、解析。
- lr_cookie_api.dart / lr_search_cookie.dart：懒人 cookie/搜索 cookie。
- auth_network.dart：登录/绑定网络层；other_platform_controller：其他平台绑定。
- audio.dart：音频 URL/播放；player_source_controller.dart：当前源的章节切换。

---

## 8. 会员、广告与商业化

- 会员/超级用户：SharkController + app.sojan.top:7730/privileges，x-shark-key；本地 vipExpireTime/isVip/vipFreeType；我的页显示「畅听 无限制 免广告 超级用户」。
- 小红花：积分/兑换/剩余/开始时间；我的页「7 小红花 兑」。
- 抽奖/礼物：/gift/checkPick、/gift/doublePickCount，我的页「抽奖(已连抽 0 天)」。
- 广告 SDK：Pangle、快手、百度 Mobads、优量汇、Sigmob、倍孜、MBridge、Windmill、SealH、SJM、GTAds；Pangle 以 assets/1561739095 内嵌 APK（6.4.1.5，7,269 类）。
- 广告开关：设置页「开屏广告/暂停弹窗广告/播放页封面广告」；app-config/ad、user/updateAdConfig；HZ_SJM_Config.xml 存广告位 ID。
- 阅读器层：assets/novel_reader_boot_classes.zip 是百度阅读器/FBReader 类清单（820 行/437 类）；DEX 有 com.baidu.android.readersdk、org.geometerplus，属于 SDK/广告配套，Flutter 业务页面未发现小说阅读入口。

---

## 9. 安全与反分析

- 无整体加固：没有 360/乐固/梆梆壳，5 个 DEX 均可直接解析；主要保护是 Flutter AOT + libsecsdk。
- libsecsdk：JNI_OnLoad + 19 个 .cd* 导出，自定义安全/解释器加固；具体保护点待 native 深入。
- Shark：shark_encrypt.dart、SharkCrypto、x-shark-key、app.sojan.top:7730/privileges，用于会员/权限。AOT 方法级已还原 SharkEnc.enc/dec：AES-CBC + 固定 32 字符 key（f40787883820a11zd152c83d63265c40）+ 随机 IV + Base64/URI 编码；SharkCrypto.rsaEncrypt 使用内嵌 RSA 公钥。已用该 key 解出 user/detail：username、token、isBindCk、isLuckyUser、ck、isVip、vipExpireTime、ckPhone、isValid、ad、hear、totalListenTime、flowerCount、splashAd、insertAd、drawAd（敏感值不展开）；也解出 app-config/ad 的 probability/mode 配置。
- Dart AOT：product 模式、symbol 去除（no-code_comments、dedup_instructions、compressed-pointers），字符串/方法名已混淆；但 package:shengjian 源文件路径和大量类/字段名仍可见。
- libapp 内嵌 RSA 公钥（/tmp/wuyu-libapp-public.pem），用于请求签名/加密；具体使用位置与 shark_encrypt 的关系待动态确认。
- 证书：仅 v2 签名，CN=xin；没有 v3 密钥轮换。
- 权限风险点：QUERY_ALL_PACKAGES、SYSTEM_ALERT_WINDOW、REQUEST_INSTALL_PACKAGES、RECORD_AUDIO、位置/电话状态、READ_MEDIA_AUDIO。
- 反分析现状：没有发现 root/模拟器检测字符串；可正常在真机/模拟器启动。

---

## 10. 与「我的听书」的可借鉴点

### 可直接借鉴
- 多源聚合模型：xm/qt/lr/fq 四类实际源（ty 模块预留），source_api 统一字段；一套 UI 适配所有源。
- 书架/播放/快照三份状态：bookshelf、bookConfig、currentPlayingBookSnapshot 分层；本地秒开、断网可恢复。
- 章节窗口：每 20 集一组，groupIndex + sourceIndex + progress 定位；比一次性加载全部章节更适合大书。
- 账号体系：自建账号 JWT + 第三方内容源绑定；把账号与内容源分开。
- 播放器功能清单：倍速、跳片头片尾、定时关闭、后台播放、播放历史、播放列表、悬浮层。
- 商业化：小红花/抽奖/会员/广告开关。

### 不借鉴
- 广告 SDK 过多、包体 59MB（Pangle 内嵌 APK、快手/百度/优量汇等）。
- 没有统一的分类/榜单数据规范，主要靠各源/聚合接口。

---

## 11. 局限与未完成

1. Flutter AOT 方法级已恢复：Blutter 使用 Gitee 镜像 Dart SDK 3.12.2 构建成功，输出 1,181 个 asm 文件、4,496 个 class、13,440 个方法签名；package:shengjian 272 类/1,013 方法全部有 addr/size。仍有 1 个非致命 handleOptionalNamedParameters 分析错误，FqApiService 类体为空。
2. 动态 API 抓包已完成：用 iptables UID 10459 透明重定向抓到 5 个内容 API + 29 条自有 API（app-config/info、user/detail、app-book/getBookshelf、syncBookshelf、flower、gift、bp/isD、bp/tyRecentUpdate 等）；user/detail 与 app-config/ad 已用 SharkEnc key 解出字段；音频播放地址尚未捕获（IPv6 443 媒体流未接管）。
3. API body 加密/签名：shark_encrypt/api/crypto.dart 已定位，具体算法/密钥未还原。
4. 5 个 DEX 的业务价值有限（主要是广告/阅读器/Flutter 插件），没有继续做全量方法级反编译。
5. 本报告只针对 1.3.14；后续版本可能改 API/源。

## 12. 附录文件

- docs/research/wuyu-data-model.md（300 行，完整数据模型）
- docs/research/wuyu-data-inventory.md（428 行，46 个 prefs/9 个 DB/插件清单）
- docs/research/wuyu-native-assets.md（421 行，libapp/Flutter/Pangle/zlsioh/reader）
- docs/research/wuyu-api-paths.txt（45 个 API 路径）
- docs/research/wuyu-shengjian-files.txt（110 个 Dart 源文件）
- docs/research/wuyu-libapp-strings.txt（26,133 条 Dart 字符串）
- docs/research/wuyu-libapp-urls.txt（26 个 URL）
- docs/research/wuyu-libapp-shengjian-paths.txt（110 条路径）
- docs/research/wuyu-novel-reader-boot-classes.txt（820 行/437 类）
- docs/research/wuyu-1561739095-classes.dex（Pangle 内嵌 APK 的 classes.dex）
- docs/research/wuyu-zlsioh-jetifier.txt（zlsioh 解压的 Jetifier 映射）
- docs/research/wuyu-dex-classes.txt（5 DEX 的 47,629 个类描述符）
- docs/research/wuyu-dex-packages.txt（5 DEX 的 6,848 个包/计数）
- docs/research/wuyu-static-analysis.md（441 行，DEX/资源/Manifest/路由全量静态分析）
- docs/research/wuyu-classes.txt（5 DEX 全部 46,221 类）
- docs/research/wuyu-urls.txt（DEX 173 URL + libapp 38 URL/域名 + 46 路由/API）
- docs/research/wuyu-strings.txt（libapp 26,412 printable + DEX 中文 2,396 + 资源中文 998 + libapp 中文启发式 583）
- docs/research/wuyu-dynamic-ui-network.md（动态 UI 地图 + 11 条抓包）
- docs/research/wuyu-account-audio-capture.md（自有 API + 音频链路）
- docs/research/wuyu-audio-ipv6-capture.md（IPv6 音频流尝试与限制）
- docs/research/wuyu-aot-deep.md（452 行，Blutter AOT 方法级恢复）
- docs/research/wuyu-aot-methods.txt（1,013 条 shengjian 方法）
- docs/research/wuyu-aot-classes.txt（272 类）
- docs/research/wuyu-aot-fields.txt（1,124 字段）
- docs/research/wuyu-aot-callgraph.txt（1,012 调用边）
- docs/research/wuyu-memory-analysis.md（371 行，78MB 内存字符串/API/播放字段）
- docs/research/wuyu-memory-urls.txt（231 行 URL/路由）
- docs/research/wuyu-memory-json.txt（249 行 JSON 片段）
- wuyu-account2.flows（29 条核心自有 API；后续累计 72 条含广告事件）
- wuyu-screens/（20 张实测截图 + 11 个 UI XML：主页/搜索/详情/播放器/我的/设置/用户中心/历史等）
- wuyu-memstrings-full.txt（进程内存 78MB 可打印字符串）
- wuyu-mem-interesting.txt（筛出的 API/域名/播放字段 654KB）

---

