# 飞鸟听书 V2.2612 深度逆向报告

> 样本：`2.2612.apk`，包名 `cn.longniu.pages`，versionCode 22612，versionName 2.2612
> 大小 28,732,547 bytes；SHA-256 `93138ed6d097411cd3ca028ef42c13576b399f060290b9e3cd49b659cddca70e`
> 分析日期：2026-11-29；分析环境：Android 16 真机、KernelSU root（CapEff=0x1ffffffffff）、Android proot Ubuntu
> 性质：本地只读逆向分析；敏感 token/cookie/手机号按字段结构处理，原值不写进报告

## 0. 结论速览

| 项 | 结果 |
|---|---|
| 应用形态 | Android 原生壳 + 360 Jiagu/加固 + 运行时下载业务插件 DEX |
| 主 DEX | `classes.dex` 12,801,752 B，实际仅 4 个 shell 类（StubApp/DtcLoader/Configuration/a） |
| 业务插件 | `files/33.19out.jar` 内 `classes.dex` 580,152 B，110 类 / 922 方法，真实业务在 `cn.ms.wai.*` |
| 书源 | 20+ 个源服务：酷我小库、喜马拉雅、懒人、番茄、蜻蜓、听友、书音、阅听吧、爱书、看书、听书网等 |
| 自有 API | `http://81.70.179.142`（KeyVo `LianLuStr`/`logUrl`）；插件 `TsService` 走 `/TsApi/*`、`/KsApi/*` |
| 本地数据 | 332 MB / 1,466 文件；DBHelper1/2 业务库、10 个音频缓存、H5/WebView 缓存、广告 SDK 数据 |
| 书架/历史 | 3 本历史（在暴雪时分/雪中悍刀行/修罗武神），24 个专辑分页、467 集章节对象 |
| 加固 | `assets/libjiagu.so` / `libjiagu_a64.so`、`assets/.jgapp` 16 字节 ID、`.jiagu` 目录、`libjgdtc.so` |

---

## 1. APK 基本档案

| 字段 | 值 |
|---|---|
| 包名 | `cn.longniu.pages` |
| 应用名 | 飞鸟听书 |
| versionCode / versionName | 22612 / 2.2612 |
| minSdk / targetSdk / compileSdk | 24 / 30 / 30 |
| APK 大小 | 28,732,547 B |
| ZIP 条目 | 1,546 |
| 签名证书 | CN=1, OU=1, O=1, L=1, ST=1, C=1 |
| 证书 SHA-256 | `b3d6dfc7c60e0198012092cff84249e9061a03f44a751848269683c105840812` |
| 启动 Activity | `cn.ms.pages.ActivityLaunch` |
| DEX | 仅 `classes.dex`（12,801,752 B；class_defs_size=4） |

权限覆盖存储、网络、WIFI、蓝牙、定位、相机、安装包、系统悬浮窗、查询全部应用等；targetSdk 30，兼容旧式存储。

### 1.1 主要 assets / libs

| 文件 | 说明 |
|---|---|
| `assets/.jgapp` | 16 B，内容 `c826a293e41d6386`（Jiagu app id/标记） |
| `assets/libjiagu.so` / `libjiagu_a64.so` | 360 Jiagu 加固运行时 |
| `assets/zlsioh.dat` | 56,524 B，自定义分段容器（广告 SDK 资源） |
| `assets/na.czl` | 2,094 B，加密分段数据 |
| `lib/arm64-v8a/libjgdtc.so` | Jiagu DTC 解密/加载组件（shell strings 引用） |
| `libX86Bridge.so` | 壳与插件桥接 |
| `libPglbizssdk_ml.so`、`libpanglearmor.so`、`libttmplayer_lite.so` 等 | 字节/穿山甲广告 SDK |
| `libsecsdk.so`、`libsgcore.so`、`libti-monitor.so`、`libtobEmbedEncrypt.so` | 安全/监控/Turing/设备指纹 SDK |
| `libBugly.so`、`libmaparmor.so` | Bugly / 地图保护 |

---

## 2. 加固与插件架构

### 2.1 外壳

- 主 `classes.dex` 头：`string_ids_size=442, type_ids_size=71, class_defs_size=4, method_ids_size=244`。
- 仅 4 个真实类：
  - `com.stub.StubApp`
  - `com.tianyu.util.Configuration`
  - `com.tianyu.util.DtcLoader`
  - `com.tianyu.util.a`
- 主 DEX 仍有 12.8 MB，说明大部分是加固器附加的加密载荷/资源索引，不是普通业务代码。
- 运行时关键路径：`/data/data/cn.longniu.pages/lib/libjgdtc.so`、`/data/data/cn.longniu.pages/files/.jiagu.lock`、`files/.jglogs/.jg.*`。
- 业务插件从应用私有目录 `files/33.19out.jar` 加载；KeyVo 记录 `jarVersionTemp=33.19`、`jarLengthTemp=353763`。

### 2.2 业务插件 `33.19out.jar`

| 项 | 值 |
|---|---:|
| ZIP 内 `classes.dex` | 580,152 B |
| class_defs | 110 |
| 方法 | 922 |
| 字段 | 180 |
| 源文件名 | 110 个 Java 源文件（`cn/ms/wai/...`） |
| 外置依赖 | `cn.ms.util.AesUtil/GlobalData/Base64Util/FileUtil/DateUtil...`（由壳/基础 DEX 提供） |

插件 = **业务层**，不是单纯广告：书源搜索、详情、章节、播放地址、TTS、阅读、网盘、下载、上报都在这里。

---

## 3. 业务插件类地图

### 3.1 书源服务（`cn.ms.wai.ting`）

| 类 | 方法数 | 主要站点/API |
|---|---:|---|
| `XiaoKuService` | 20 | `search.kuwo.cn`、`tingshu.kuwo.cn`、`mobi.kuwo.cn` |
| `XAService` / `XaSouSuo` | 18 / 6 | `m.ximalaya.com`、`mobile.ximalaya.com`、`imagev2.xmcdn.com` |
| `XiaoLanService` / `XiaoLanErService` / `LanRenTingService` | 20 / 8 / — | `m.lrts.me`、`lrts.me`、`lanrentingshu.com` |
| `XiaoFanService` | 19 | `fanqienovel.com`、`api-sinfonlinea.fanqiesdk.com` |
| `XiaoQingService` | 11 | `webapi.qtfm.cn`、`i.qtfm.cn` |
| `XiaoTiService` | 8 | `azybk.tingyou8.vip`、`json.fmfm.pro` |
| `XiaoGouService` | 21 | `gateway.kugou.com`、`mobilecdn.kugou.com`、`lyrics.kugou.com` |
| `XiaoShiService` / `XiaoShi2Service` / `XiaoShi3Service` | 11 / 10 / 10 | `m.ting13.cc`、`m.itingshu.net`、`m.ysts.cc` |
| `XiaoBoService` | 13 | `api.bookan.com.cn`、`es.bookan.com.cn` |
| `XiaoYinService` | 9 | `m.mekui.com`、`m.shuyinfm.com` |
| `XiaoYue2Service` | 11 | `www.yuetingba.cn` |
| `XiaoBaiService` | 5 | 喜马拉雅图片/资源 |
| `ShouYinJiService` | 12 | `live.ximalaya.com` |
| `ZhuBoService` / `ZhuBoLanService` | 7 / 6 | 喜马拉雅/懒人主播 |
| `BdWangPanService` | 9 | 百度网盘 xpan |
| `SanMaoTingService` | 20 | `api-bc.wtzw.com`、`api-ks.wtzw.com` |
| `XiaoErService` | 1 | 空壳/预留 |

### 3.2 阅读/其它服务（`cn.ms.wai.kan`、`ying`、`bizhi`）

- 阅读源：`LingDianService`、`MaYiService`、`MiDuService`、`QieZiService`、`QieZiAppService`、`SanMaoService`、`XiaoBaiKanService`、`XiaoDengService`、`XiaoDianService`、`XiaoJiangService`、`XiaoJingService`、`KanShuService/2`、`KanShuBdEpub/Pdf`。
- 壁纸：`BiZhiService`。
- 影音：`ErSanSiWuService`、`XiaoGouService`（`cn.ms.wai.ying`）。
- TTS：`WebSocketService`、`WrService`、`TtsApi`、`TtsUtil`。
- 公共：`TsApi`、`TsService`、`LanZouService`、`Wp123FenXiangService`、`XiaoFeiJiServie`。

### 3.3 插件通用 API

`TsService` 路由常量：

```text
/TsApi/neiRong
/TsApi/zhuanJi
/TsApi/souSuo
/TsApi/souSuoSb
/TsApi/shangBao
/TsApi/yanZheng
/TsApi/delete
/KsApi/neiRong
/KsApi/zhuanJi
```

`TsApi` 的类方法：`dengLu`（登录）、`zhuanJi`（专辑）、`neiRong`（内容/章节）、`souSuo`（搜索）、`souSuoTiShi`（搜索提示）、`erJiFenLei`/`fenLeiLieBiao`（分类）、`shangBao`（上报）、`ziMu`（字幕）、`getHeader`/`getAbcHeader`（签名头）、`getJarVersionNeiBu`/`getJarVersionNeiBu2`（插件版本 31.9）。

### 3.4 加密/签名组件

| 类/字段 | 说明 |
|---|---|
| `cn.ms.wai.util.AESUtils.CIPHER_AES` | `AES/ECB/PKCS5Padding` |
| `AESUtils.MG_KEY` | `4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e`（32 字节固定 key） |
| `AESUtils.MG_PKEY2` | 长 Base64 密文，运行时由 MG_KEY 解出 MG_PKEY |
| `AesUtil3Des` / `AesUtilBase3` / `AesUtilBase64` | 3DES/Base64 辅助 |
| `cn.ms.wai.ting.xiaoti.TingyouDecrypt` | ChaCha20-Poly1305 / XChaCha20-Poly1305（听友源解密） |
| `cn.ms.wai.ting.xiaoFan.ABogusUtil` | 番茄 ABogus 签名 |
| `cn.ms.wai.ting.xiaoFan.FanQieFontUtil` / `FanQieFontUtil2` | 番茄字体混淆/映射 |
| `cn.ms.wai.util.okhttp.DnsCustom` | 自定义 DNS（DoH/HTTP DNS，阿里/360/223.5.5.5） |
| `TrustAllManager` / `TrustAllHostnameVerifier` | 信任所有证书（插件侧） |

---

## 4. 本地数据资产

完整数据：`/data/user/0/cn.longniu.pages`，332 MB / 1,466 文件。

### 4.1 数据库

| 文件 | 表 | 行数 | 说明 |
|---|---|---:|---|
| `DBHelper1.db` | `KeyVo` | 32 | 全局配置/当前播放/历史/线路/版本 |
| `DBHelper2.db` | `ZhuanJiVo` | 24 | 专辑分页缓存（每页 20 集，最后页不等） |
| `DBHelper2.db` | `FileVo` | 12 | 下载记录/音频缓存索引（含 `sysUserStr` 密文） |
| `DBHelper2.db` | `SouSuoVo` | 6 | 搜索缓存（推荐页 + 4 个书源的《在暴雪时分》缓存） |
| `DBHelper2.db` | `KanShuVo` / `ShouCangVo` | 0 | 阅读/收藏为空 |
| `w.db` | `wp` | 1 | 快手 weapon 插件记录 |

### 4.2 KeyVo 关键字段

| key | 值/结构 |
|---|---|
| `LianLuStr` / `logUrl` | `http://81.70.179.142` |
| `tuiJianBiaoShi` | `tingShu-xiaoKu`（默认推荐/书源 xiaoKu） |
| `jarVersionTemp` / `jarLengthTemp` | `33.19` / `353763` |
| `liShiListStr` | 3 本历史：在暴雪时分（XA/77615573）、雪中悍刀行（xiaoKu/14593455）、修罗武神（xiaoKu/8641760） |
| `albumVoStr` | 当前播放《在暴雪时分》第 20 集，含 `playPathAacv164`/`playPathAacv224` 签名 URL |
| `searchVoStr` | 当前搜索/选中书籍对象 |
| `weiZhiZuoBiao` / `diZhiStr` | 浙江/电信/经纬度/IP 归类 |
| `oaid` | 设备 OAID（不展开原值） |
| `pz168tingShu` | “小凡资源已修复，请知晓” |
| `stscTimeJinRi` / `stscTimeZong` | `509_2026-11-29` / `180848` 秒 |

### 4.3 专辑/章节缓存

- `FileVo.sysUserStr`：71,072 个十六进制字符 / 35,536 B；已用 AesUtil（AES/CBC/PKCS5Padding，key `(feiYunApp12)1*!`，iv `8888833388888888`）解出 56 字段用户 JSON，见 `feiniao-sysuser-plain.json`；`tingXxlClickCiShu=0`。
- `ZhuanJiVo` 24 个 key：`8641760AlbumxiaoKu1..10`（修罗武神 200 集）、`14593455AlbumxiaoKu1..10`（雪中悍刀行 200 集）、`77615573AlbumXA1..4`（在暴雪时分 67 集）。
- 合计 **467 个章节对象**（含预告/第 1 集等），每条含 `albumId/core/durationStr/orderNo/pageNo/title/trackId`。
- `SouSuoVo` 6 条：两个推荐页（每页 20 本酷我书）+ 《在暴雪时分》的 XA/懒人/听友/番茄四源缓存。

### 4.4 音频缓存（实际下载文件）

`files/huanting8641760xiaoKu*` 共 10 个，全部为《修罗武神》，格式/大小/ID3 标题：

| 文件 | 字节 | 格式 | 标题 | 时长 |
|---|---:|---|---|---:|
| `...199564424` | 15,451,741 | MP3 | 修罗武神0004 | 965.7s |
| `...199564585` | 15,494,372 | MP3 | 修罗武神0009 | 968.4s |
| `...199564610` | 5,918,453 | M4A | 修罗武神0002 | 974.9s |
| `...199582221` | 8,880,576 | OGG | （无 ID3） | 975.9s |
| `...199582338` | 5,904,140 | M4A | 修罗武神0006 | 972.5s |
| `...199590341` | 5,916,423 | M4A | 修罗武神0003 | 975.6s |
| `...199605437` | 15,612,237 | MP3 | 修罗武神0005 | 975.7s |
| `...199605491` | 5,854,411 | M4A | 修罗武神0008 | 965.7s |
| `...199659018` | 22,381,557 | OGG | （无 ID3） | 965.9s |
| `...205695884` | 704,766 | OGG | 预告 | 60.0s |

`FileVo` 与这 10 个文件一一对应；`huanCun/currentTime*.da` 记录三个专辑的当前播放位置。

### 4.5 WebView/广告数据

- `app_webview` 只有广告/系统 WebView 数据；Local Storage 仅 480 B，无业务 H5 前端包。
- `shared_prefs/lcdpr.xml` 保存 6 组 DNS/CDN IP（阿里/腾讯/网宿等，含 IPv6）。
- `shared_prefs` 共 192 个文件，绝大多数是穿山甲/优量汇/快手广告 SDK；业务配置集中在 `KeyVo`/DBHelper。
- `files/pangle_p/` 下有穿山甲 59 MB 内嵌 APK、直播 SDK；`app_sodler` 有快手广告 SDK。

---

## 5. 自有 API 与书源协议

### 5.1 后台

| 项 | 值 |
|---|---|
| 主 API | `http://81.70.179.142`（KeyVo `LianLuStr`/`logUrl`） |
| 备用 IP | `81.70.182.29`（插件字符串） |
| 官网 | `www.fnts.top`（TsApi 构造） |
| 插件版本 | KeyVo `33.19`；TsApi 内置版本常量 `31.9` |
| 请求加密 | AES/ECB/PKCS5Padding（AESUtils）；请求头/响应由 `AesUtil` 加解密 |
| 签名 | `TsApi.getHeader` / `getAbcHeader`；`TsService.getMd5abc` / `setSign` |

`TsService` 的 9 条主路由见 3.3；`TsApi` 还封装 `dengLu`、`souSuoTiShi`、`erJiFenLei`、`fenLeiLieBiao`、`zhuanJi`、`neiRong`、`shangBao`。

### 5.2 书源协议（详细 URL 见 `feiniao-urls.txt`）

- **酷我小库**：`tingshu.kuwo.cn/tingshu/api/search/Search`、`search.kuwo.cn/r.s`、`mobi.kuwo.cn/mobi.s`（convert_url_with_sign）。
- **喜马拉雅**：`m.ximalaya.com/m-revision/page/search`、`queryCategoryPage`、`mobile.ximalaya.com`、`imagev2.xmcdn.com`。
- **懒人**：`m.lrts.me/ajax/searchBook`、`getPlayPath`、`getResourceList`、`lanrentingshu.com/api/book/resource`。
- **番茄**：`fanqienovel.com/api/author/search/search_book/v1`、`api-sinfonlinea.fanqiesdk.com`、`api5-normal-sinfonlinea.fqnovel.com`；带 ABogus 签名/字体混淆。
- **蜻蜓**：`webapi.qtfm.cn/api/mobile/search/keyword`、`i.qtfm.cn/capi/channel-filter`。
- **听友**：`azybk.tingyou8.vip/apk/search`、`json.fmfm.pro/azybk/json_v1/album_chapters/`；ChaCha20-Poly1305 解密。
- **酷狗**：`gateway.kugou.com`、`mobilecdn.kugou.com/api/v3/search/album`、歌词 API。
- **看书/阅读**：`api.bookan.com.cn`、`api.midureader.com`、`book.midureader.com`、`api-bc.wtzw.com`、`api-ks.wtzw.com`。
- **网盘/分享**：百度 xpan、123pan、123912、feijipan、蓝奏等（插件有对应 Service/Util）。

---

## 6. UI / 功能地图

实测 UI（uiautomator XML，android 16；应用主界面是原生 UI，不是 H5）：

### 6.1 主导航（4 个 tab）

```text
首页    听推    记录    账号
```

### 6.2 首页（`feiniao_ui_home.xml`）

- 顶部：搜索框「搜书名/主播」。
- 横向入口：`音乐推荐`、`茄子看书推荐`、`三毛看书推荐`、`米读看书推荐`、`小中听书推荐`、`小兔听书推荐`、`小兰听书推荐`、`小蜻听书推荐`、`小狗听书推荐`、`小博听书推荐`、`小凡听书推荐`。
- 工具入口：`收音机`、`百度网盘`、`本地音乐`、`本地看书`、`小工具`。
- 说明：首页把「听书/看书/音乐/收音机/网盘」聚合到同一入口；书源名以「小X听书」展示。

### 6.3 听推（`feiniao_ui_feed.xml`）

- 顶部频道：`有声小说`、`音乐`、`相声评书`、`历史`、`影视原声`、`玄幻奇幻`、`武侠仙侠`、`穿越架空`、`都市传说`。
- 书籍卡片字段：标题、集数（如「3332集-」）、状态（连载/完结）、主播/制作方、简介；示例《剑来》《修罗武神》《雪中悍刀行》《斗罗大陆》《九星霸体诀》《吞噬星空》。
- 卡片点击进入详情/选集/播放；支持搜索。

### 6.4 记录（`feiniao_ui_history.xml`）

- 顶部：`历史（3）`、`收藏（0）`、`收音机`、`听书`、`看书`、`连载`、`完结`、`全部`。
- 历史 3 本：
  - 【高甜剧场】在暴雪时分（XA 听书，67 集，记录序号 65）
  - 雪中悍刀行（小中听书，388 集，记录序号 3、时间 02:39）
  - 修罗武神（小中听书，3332 集，记录序号 2、时间 00:31）
- 记录页支持「追更」：收藏记录每日刷新，设置里「追更设置-数量」默认 2。

### 6.5 账号（`feiniao_ui_account.xml`）

- 账号：`edm6aip4`（本机实测值，报告外不展开）
- 状态：已激活；公告显示「一.遇到不能听的，请看搜索教程，换下资源。二.在看书里面，是可以用AI朗读的…三.屏幕关闭后听书总是暂停或闪退的，请看后台教程…」
- 数据卡：令牌、听书时长、分享App、下载管理、缓存管理、资源管理、背景颜色、软件设置、软件说明、检查更新26、app下载、更新日志、账号管理、网盘绑定、同步数据、教程、联系客服、退出登录。

### 6.6 设置（`feiniao_ui_settings.xml`）

- 通用设置：后台权限设置、下载删除开关、竖屏开关。
- 听书设置：听书缓存开关（默认打开，每本书自动缓存后面 9 集）、缓存空间大小（200）、追更设置-数量（2）、同时听、同时听-增强、蓝牙断开自动暂停。
- 其它：播放器/下载/资源管理入口在账号页/播放器内。

### 6.7 搜索/详情/播放器（补充）

- 搜索页：输入书名/主播后显示聚合结果；实测搜索「六至道尊」进入详情（`feiniao_ui_detail.xml`）。
- 详情页：`六至道尊|单播|超长连载`、`小中听书2.2612--完结`、作者/主播「回家说事」、更新目录、下载、简介、正序/倒序、选集(4103)、章节列表带时长。
- 播放器：详情页点「开始播放」进入；播放器支持选集/下载/收藏/定时/倍速/上下集等（截图 `12_player.png`）。
- 账号/设置/下载/缓存/令牌/账号管理均有实测截图；共 19 张。

### 6.8 UI/技术边界

- UI 由原生 Activity/Compose 风格控件构成，不是 Flutter、不是 React Native、不是纯 H5；业务插件 `cn.ms.wai.*` 是 Java 层，广告 WebView 只承载广告/落地页。
- 应用 targetSdk 30、旧式存储权限；实际 root 数据目录 332MB，音频缓存和插件都在私有 files 下。
- 播放器实测：从记录/详情进入，支持选集、播放、缓存、下载删除；实际缓存 10 个《修罗武神》音频文件（见 4.4）。

---

## 7. 动态抓包 / 运行时

### 7.1 已抓到的自有 API（真实 root，UID 10460，iptables REDIRECT + mitmproxy）

当前 `/tmp/feiniao.flows` 已记录 74 条 flow（抓包进行到 21:37；含自有 API、Kuwo 搜索/音频、广告/统计）：

| 方法 | URL | 状态 | 响应 |
|---|---|---|---|
| POST | `http://81.70.179.142/sysUserAction/infoac` | 200 | 71,072 字符加密 data；envelope `{data,message:"成功",path:"",status:200,timestamp}` |
| POST | `http://fei.erjinzhi.top/LianLuApi/select789` | 200 | 加密 data（线路选择） |
| GET | `http://223.6.6.6/resolve?name=fei.erjinzhi.top&type=1&short=true` | 200 | DNS over HTTP 结果 |
| GET | `http://tingshu.kuwo.cn/v2/api/search/filter/albums?...` | 200 | 酷我分类列表（10-11KB） |
| GET | `http://img4.kuwo.cn/star/albumcover/...` | 200 | 封面 |
| POST | `http://81.70.179.142/XiaJiaApi/selectXin` | 200 | 5,576 B 明文：zhuBoList + albumIdList（xiaoQing* 列表） |
| POST | `http://81.70.179.142/TsApi/yanZheng` | 200 | 105 B：`{"data":{"jarVersionXin":""},"message":"成功"}`；请求含 core/trackId/md5qwe/beiYong3/stscTimeZong |
| POST | `http://81.70.179.142/TongJiApi/a` | 200 | 89 B 成功；core=tingXxlCiShu 点击统计 |
| GET | `https://mobi.kuwo.cn/mobi.s?...type=convert_url_with_sign&rid=...` | 200 | 返回 Kuwo 音频签名地址 |
| GET | `http://car-er.kuwo.cn/.../trackmedia/...m4a` / `car-bj` / `car-lv` / `car-lw` | 200 | **真实音频文件流**（2.4-6.6 MB） |

`infoac` 请求参数（已脱敏）：`sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai`、`id=zfl8ydi1gxgb`、`anNiuBiaoZhi=tingShu`、`value=<sha256>`、`bly=<sha256>`、`oaid=<redacted>`、`signTemp=d045aa52febd81818f6df7ed7ece09dd`（signTemp 与 APK 证书 MD5 一致）。

### 7.2 分析

- 自有 API 走 **HTTP 明文**（81.70.179.142 / fei.erjinzhi.top），不是 TLS；业务响应 body 的 `data` 是十六进制大密文（AES/服务端加密）。
- `select789` 和 `infoac` 是启动/换线/用户初始化核心接口；`infoac` 返回 71KB 密文，已用同一 AesUtil 参数解出 56 字段用户 JSON（与 sysUserStr 仅 beiYong3/beiYong5/stscTimeZong 不同），见 `feiniao-infoac-plain.json`。
- 书源接口如酷我直接明文 HTTP，可看到分类、专辑、封面；喜马拉雅/番茄等为 HTTPS。
- 抓包收尾（task-44 完成时）：http_proxy=:0、SELinux Enforcing、iptables UID 10460 REDIRECT 删除、mitmdump 停止、CA 卸载。

---

## 8. 加固 / Native / 运行时 DEX

- **360 Jiagu 壳**：`classes.dex` 仅 4 类（`com.stub.StubApp`、`com.tianyu.util.Configuration`、`DtcLoader`、`a`），442 strings / 244 methods；正常 DEX 数据结束于 `0x4cc0`，尾部 **12,782,104 bytes 高熵加密负载**（非 DEX/ZIP/明文）。
- `assets/libjiagu.so`（32-bit ARM，898,284 B）与 `assets/libjiagu_a64.so`（AArch64，1,109,680 B）包含 `JIAGU_APP_NAME`/`JIAGU_ENCRYPTED_DEX_NAME`/`JIAGU_FILE_PATH`/`libjg_merge.so`/`libjiagu_vip` 等标记，导入 `inflate/mprotect/dlopen/dlsym`；`assets/.jgapp` 为 16 B ASCII `c826a293e41d6386`；`.jiagu/.jiagu.lock` 为 `B66B62D68C8B63988E`（静态不能证明是 DEX key）。
- **内存 DEX**：root 扫描 dump 31 个 DEX（193 MB）；`dex_18/23` 是壳 DEX 副本，`dex_20` 是 APK 内存镜像，`dex_27` 是 110 类 `33.19out.jar` 插件 DEX；其余主要是 Pangle/ByteDance、Kwai、GDT、TQ Gateway 广告/SDK DEX 或碎片。task-48 进一步在 `0x7d2ac00000-0x7d2ae00000` 的 `anon:libc_malloc` 区发现 **84 个 DEX 头**（如 0x1038c0：file_size 7,951,152 / class_defs 6,772 / method_ids 60,001），但 DEX 数据被 Jiagu 分页/分块映射截断，无法拼出完整字节码；详情见 `feiniao-vmp-final.md`。
- **完整主 DEX 已由 ptrace 捕获**：在 libdexfile `DexFileLoader::OpenCommon` 命中，x1=0x7ccf0d0000 / x2=0x795330（7,951,152 B），dump 得 `feiniao-main.dex`；修复校验后 `feiniao-main-fixed.dex` 可解析 **6,772 类 / 576 个 cn.ms.pages 类**。全量类清单 `feiniao-full-classes.txt`（6,772 类）与 `feiniao-full-methods.txt`（44,445 方法）已生成。
- **AesUtil 已解出**：`Lcn/ms/util/AesUtil;`，Algorithm=`AES`，AlgorithmProvider=`AES/CBC/PKCS5Padding`，iv=`8888833388888888`，passwordFeiYun=`(feiYunApp12)1*!`，passwordBeDiDi候选=`(benDiApp123)1*!`，passwordCeShi=运行时 `SysUserVo.getBeiYong1()`（本样本 `beiYong1beiYong1`）。sysUserStr/infoac 均已解出并 round-trip 验证。
- 早期 31 个 DEX/内存扫描仅恢复 80 个类名的阶段已过；完整主 DEX 见 `feiniao-dex-ptrace.md`。
- `files/33.19out.jar`：265,272 B、33 entries、classes.dex 580,152 B / 110 类；Maven `feiYunWaiBu:1.2`（2026-11-14），包 `cn.ms.wai.*`。`KeyVo.jarVersionTemp=33.19`、`jarLengthTemp=353763` 与本地 265,272 不一致。
- 另一更新包 `files/.tmp/2-6.5.0.zip` 是 **Kuaishou Weapon 6.5.0**（`com.kuaishou.weapon.p0`，libweapon.so 751,504 B），不是业务插件。
- native 另有 Bugly / Pangle / 快手广告 / secsdk / sgcore / tt mplayer 等库。

---

## 9. 复现命令（摘要）

```bash
# APK 基本信息
aapt dump badging 2.2612.apk
apksigner verify --print-certs 2.2612.apk

# 业务插件
unzip -p 2.2612.apk classes.dex > classes.dex
# 运行后从 /data/user/0/cn.longniu.pages/files/33.19out.jar 取插件
unzip -p 33.19out.jar classes.dex > plugin.dex
baksmali d plugin.dex -o smali

# 应用数据（root）
adb shell su -c 'tar -cf /sdcard/Download/feiniao-full.tar -C /data/user/0 cn.longniu.pages'
```

---

## 10. 附件

- `feiniao-plugin-classes.txt`：110 类 / 180 字段 / 922 方法
- `feiniao-urls.txt`：插件 URL 全量
- `feiniao-keyvo.txt`：KeyVo 配置摘要（敏感字段已 redact）
- `feiniao-plugin-analysis.md`：192 行，110 类/922 方法/书源矩阵/加密
- `feiniao-classes.txt` / `feiniao-methods.txt` / `feiniao-fields.txt` / `feiniao-strings.txt`：插件全量类/方法/字段/字符串
- `feiniao-data-model.md`：254 行，KeyVo/FileVo/ZhuanJiVo/SouSuoVo 全字段
- `feiniao-data-inventory.md`：285 行，192 个 shared_prefs/全部数据文件
- `feiniao-audio-index.txt`：42 行，10 个本地音频 + 20 条在线签名 URL
- `feiniao-jiggu-native.md`：Jiagu 外壳/native/DEX dump 报告
- `feiniao-dex-index.txt`：31 个内存 DEX 索引
- `feiniao-memory-classes.txt`：80 个 `cn.ms.pages.*` 内存类名
- `feiniao-vmp-final.md` / `feiniao-vmp-closed.md`：VMP/DEX 候选头 84 个、类/方法清单、sysUserStr/infoac 尝试
- `feiniao-dex-ptrace.md`：ptrace 捕获完整主 DEX 与 AesUtil
- `feiniao-aesutil-final.md`：AesUtil 参数与 sysUserStr/infoac 解密闭环
- `feiniao-sysuser-plain.json` / `feiniao-infoac-plain.json`：56 字段用户 JSON 明文
- `feiniao-main.dex` / `feiniao-main-fixed.dex`：完整主 DEX（7,951,152 B，6,772 类）
- `feiniao-full-classes.txt`：6,772 类全量
- `feiniao-full-methods.txt`：44,445 方法全量
- `feiniao-class-methods.txt`：80 个主业务类 + 可读方法/字段
- `sysUserStr.bin` / `sysUserStr.hex` / `infoac.resp` / `infoac.json`：用户数据密文与原始响应
- `feiniao-screens/`：19 张实测截图（首页/听推/记录/账号/设置/下载/缓存/令牌/账号管理/搜索/详情/播放器/听书时长/背景色/关于/更新/更新日志/资源/缓存页）
- `feiniao-network.md`：74 条抓包与 API 表
- `feiniao-ui-map.md`：UI 页面树/功能/截图清单
