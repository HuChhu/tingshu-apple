# 唔语运行时内存分析（78MB strings + interesting 子集）

> 数据源 1：/tmp/wuyu-memstrings.txt（3,376,816 行 / 78,143,701 B，唔语进程可打印字符串全量）
> 数据源 2：/tmp/wuyu-mem-interesting.txt（6,195 行 / 654,257 B，关键词过滤子集）
> 样本：唔语 1.3.14（package app.shengshe.top，versionCode 2082）
> 方法：逐行扫描 + URL/路径正则 + 连续行拼接 + JSON 解析；token/cookie/手机号/设备标识只保留字段结构，原值省略。
> 行号均为 wuyu-memstrings.txt 的 1-based 行号；wuyu-mem-interesting.txt 中同一字符串为子集副本。

## 一、结论速览

1. **业务主域候选**：ap1.wuyti.top（2 行）、ap1.mobai12.top（9 行，其中 ap1.mobai12.top:8899 7 行）。本机解析 ap1.wuyti.top → 47.76.165.64；ap1.mobai12.top 当前 DNS 无记录，但其 :8899 形式在内存堆区与 SharedPreferences 键值同页反复出现，判定为本次运行的**当前 API 基址候选**。
2. **图片/封面双通道**：47.76.165.64:8899 与 47.239.185.176:8899 都承载 /bp/img_source/t_img?cover=…；47.76.165.64:8899 捕获到真实请求头 user-agent: Dart/3.12 (dart:io)、host: 47.76.165.64:8899 与 Express 404 响应。
3. **授权/会员服务**：http://app.sojan.top:7730/privileges（2 行）单独存在，属于账号权益/授权查询端点。
4. **本地文件/静态源**：http://119.23.235.134:5244/d/tianyi1/shark_static/logo.png（4 行）为 AList/OpenList 风格静态文件服务；同路径族对应 ty 源书架实体路径（见第四节）。
5. **API 路由 40+ 条**：集中在 app-config、app-book、app-user、app-client、user、flower、gift、rank、bp、ajax 十组；另有 9 个 Flutter 页面路由（/searchList、/audioDetail、/AudioPlayerScreen 等）。
6. **playUrl/audioUrl/trackUrlList/createPlayUrl**：createPlayUrl 是应用侧方法（L106894、L842436）；playUrl/playUrls/audioUrl/trackUrlList 在本次内存中只以 SDK/播放器符号或字段名出现，**没有捕获到对应的实际 HTTP 音频地址**。应用侧可复原的是 type=<source>&trackId/entityId=… 伪 URL（见第五节）。
7. **实际 JSON 片段**：可复原 3 条 ValidPlayCountList、3 本 ty 源书架、1 段喜马拉雅章节响应、1 段搜索/专辑字段、2 类 HTTP 错误 envelope；详见第六节与 wuyu-memory-json.txt。

## 二、数据概况与可信度

| 文件 | 行数 | 字节 | 说明 |
|---|---:|---:|---|
| wuyu-memstrings.txt | 3,376,816 | 78,143,701 | 全量可打印字符串；含大量 SDK/DEX/系统库/字体符号 |
| wuyu-mem-interesting.txt | 6,195 | 654,257 | 关键词过滤子集，重复值多；用于快速定位，不替代全量 |

- 同一段内容常在两个地址区重复（例如 JWT 在 L95179 与 L110582、bindInfo 在 L95218 与 L1943177）；本报告只保留一组主引用。
- strings 以 ASCII 为主，中文内容经 JSON/Base64 片段可读；压缩的 gzip 响应体未能直接还原，实际音频 URL 可能不在可见字符串中。
- 内存包含大量广告 SDK 日志（快手、Sigmob、优量汇）、系统 WebView、Chromium、字体与证书噪声；本报告仅保留与业务相关的域名、路径、JSON 字段。

### 2.1 interesting 子集核对

- `wuyu-mem-interesting.txt` 的 6,195 行是 `wuyu-memstrings.txt` 的关键词过滤副本：同一 URL 在 interesting 的 L211/L1752（ap1.wuyti.top）、L286/L1826（ap1.mobai12.top）、L300-L322（ap1.mobai12.top:8899）、L252/L284（47.76.165.64）、L228（47.239.185.176）等位置重复出现。
- interesting 里没有发现全量文件之外的业务 JSON 或 API 路由；本报告以全量文件的上下文窗口为准，interesting 只用于确认目标字符串确实被召回。

## 三、主机、端口与角色

### 3.1 目标主机出现次数

| 主机 | 出现行数 | 代表行 | 角色判定 |
|---|---:|---|---|
| ap1.wuyti.top | 2 | L88113、L823701 | 默认/备用 API 域；本机 DNS → 47.76.165.64 |
| ap1.mobai12.top | 9 | L105727、L110602、L112893、L113027-L113031、L841269 | 备用/当前 API 域；:8899 形式在运行堆区重复出现 |
| 47.76.165.64 | 38 | L95206、L105341、L110724、L113065、L121277、L212896 | 图片/封面直连 IP；同 ap1.wuyti.top 解析目标 |
| 47.239.185.176 | 3 | L90951、L212755、L826539 | 第二图片/封面 IP；长封面 URL 重复串 |
| app.sojan.top | 2 | L95626、L831161 | 权益/授权服务 http://app.sojan.top:7730/privileges |
| 119.23.235.134 | 4 | L113232、L113256、L113257、L212770 | AList/OpenList 静态文件源，/d/tianyi1/shark_static/ |

> 注：`ap1.wuyti.top:8899` 直接形式在内存中 0 行；只有 `ap1.wuyti.top` 无端口常量（L88113/L823701），以及 `ap1.mobai12.top:8899` 7 行。需要端口化地址时以 `ap1.mobai12.top:8899` 为准。

### 3.2 运行时基址判定

- ap1.mobai12.top:8899 在 L110602 紧邻 Dart/Flutter 运行版本、应用数据库目录；在 L112893 与 SharedPreferences 键（bookConfig/bookshelf/XM 搜索参数）同页；L113027-L113031 连续 5 次出现。高置信判定：**本次运行的 ServerBaseUrl 取值之一为 https://ap1.mobai12.top:8899**。
- ap1.wuyti.top 只出现在 AOT 字符串常量表（L88113/L823701），且本机解析到 47.76.165.64。判定：**编译期默认基址/回退基址**。
- 47.76.165.64:8899 实际收到的是 GET /bp/img_source/t_img?cover=… HTTP/1.1，并返回 Express 404（对其它路由）。它更像图片/CDN 边缘，而不是完整业务 API。
- 47.239.185.176:8899 只出现图片 URL（一次为 832 B 超长重复串），按第二图片源处理。

> DNS 解析结果来自当前分析环境（getent ahosts ap1.wuyti.top → 47.76.165.64）；ap1.mobai12.top 与 app.sojan.top 当前无解析记录，可能依赖应用运行网络的私有 DNS/代理。

## 四、API 路由与参数

### 4.1 应用自有 API（按业务域）

| 分组 | 路径 | 典型用途 |
|---|---|---|
| 配置 | /app-config | 应用配置入口 |
| 配置 | /app-config/ad | 广告配置 |
| 配置 | /app-config/checkVersion | 版本检查 |
| 配置 | /app-config/info?version= | 按 versionCode 拉应用信息/基址 |
| 书架 | /app-book/getBookshelf | 拉取书架 |
| 书架 | /app-book/syncBookshelf | 同步书架 |
| 书架 | /app-book/sync | 通用同步 |
| 书架 | /app-book/config | 播放配置/进度 |
| 书架 | /app-client/clearBookShelves | 客户端清空书架 |
| 账号 | /app-user/bindInfo | 查询第三方绑定 |
| 账号 | /app-user/unbindInfo | 解绑第三方账号 |
| 用户 | /user/login | 登录 |
| 用户 | /user/loginCheck | 登录态检查 |
| 用户 | /user/register | 注册 |
| 用户 | /user/detail | 用户详情（仅路径常量 L91219/L826807，未捕获响应 JSON/字段） |
| 用户 | /user/getQrcode | 二维码 |
| 用户 | /user/ints | 用户统计/积分（推断） |
| 用户 | /user/updateAdConfig | 更新广告配置 |
| 花朵 | /flower/get、/flower/exchange、/flower/remain、/flower/remain_time、/flower/start_time | 花朵积分/兑换/剩余时长 |
| 礼物 | /gift/checkPick、/gift/doublePickCount | 礼物/双倍领取 |
| 榜单 | /rank/day | 日榜 |
| 书源适配 | /bp/get_source_list | 取书源列表 |
| 书源适配 | /bp/get_book_info | 取书详情 |
| 书源适配 | /bp/search2 | 搜索 |
| 书源适配 | /bp/get_group_source_list | 分组书源列表 |
| 书源适配 | /bp/tyRecentUpdate | ty 源最近更新 |
| 书源适配 | /bp/url2/ | URL 解析/代理（推断） |
| 书源适配 | /bp/isD/ | 源可用性/ID 检查（推断） |
| 书源适配 | /bp/lr/search-cookie | 懒人搜索 cookie |
| 旧接口 | /ajax/getBookInfo、/ajax/getBookMenu、/ajax/searchBook | 旧版详情/目录/搜索 |

### 4.2 Flutter 页面路由（非 API）

^/searchList/?$、^/audioDetail/?$、^/AudioPlayerScreen/?$、^/playHistory/?$、^/setup/?$、^/LoginView/?$、^/RegisterView/?$、^/404/?$、^/adSetup/?$（L110540-L110548，正则路由表）。

### 4.3 书源站接口（外部）

| 源 | URL / 路径 | 说明 |
|---|---|---|
| xm | https://www.ximalaya.com、https://www.ximalaya.com/、https://passport.ximalaya.com/page/m/login、https://www.ximalaya.com/revision/main/getCurrentUser | 主站/登录/当前用户 |
| xm | https://m.ximalaya.com/m-revision/page/album/v2/queryAlbumPage/ | 移动端专辑分页 |
| xm | http://m.ximalaya.com/business-content-sort-mobile-web/sortrule/507/contents/pagination/ts- | 分类内容分页 |
| xm | https://pc.ximalaya.com/simple-revision-for-pc/album/v1/getTracksList | 曲目列表 |
| xm | https://imagev2.xmcdn.com/ | 封面 CDN |
| qt | https://app.qtfm.cn/m-bff/v1/channel/、https://app.qtfm.cn/m-bff/v2/channel/、https://search.qtfm.cn/v3/search?include=channel_ondemand&k=、https://pic.qtfm.cn/ | 蜻蜓频道/搜索/图片 |
| lr | https://m.lrts.me/search、https://m.lrts.me/book/、https://bookpic.lrts.me/ | 懒人搜索/详情/封面 |
| fq | https://i.snssdk.com/（关联） | 字节系接口域名；未捕获 fq 业务路径 |
| ty | http://119.23.235.134:5244/d/tianyi1/shark_static/ | 本地 AList 静态目录；ty 书路径同族 |

### 4.4 请求头与参数（实际捕获与静态常量）

**实际 HTTP 请求块（L121277-L121280）**

```text
GET /bp/img_source/t_img?cover=JV0yMpI8tBNtPIa1vJbKjczPkx5NSqKxDjqfpDpAfZtQQbKppRbydo0WajAsYMDh_3Q36FWn41znCHUEmPHIAgQTR0-lYcFCfFNgXvajltNOE7d_ctZc-UjDW5wDr4Jv3KL8NB01Mpzh90DkRBgT9clBKjPUQq4T7hQaoZezMZCZz3kSUp1xFU-pzg0qCLGJ9JbusBYfQEe-ckRMnP4I0r0aY1g-DodX-gazlkUKj4gNMAYtZzdlL4H_VuUzfy3ACs7hFBxvkpVtKuP6_r2Hc8aZxKvT1fy2s4wGkIba3BBxPVuwt0gIepGC6xEFQVPVWdxAR1yQ72-r-bC1bRc5eg HTTP/1.1
user-agent: Dart/3.12 (dart:io)
accept-encoding: gzip
host: 47.76.165.64:8899
```

**实际响应头/错误 envelope（L236814-L236823，另在 L114482-L114501 重复）**

```text
HTTP/1.1 404 Not Found
Server: nginx/1.20.1
Content-Type: application/json; charset=utf-8
Content-Length: 31
Connection: keep-alive
X-Powered-By: Express
Access-Control-Allow-Origin: *
ETag: W/"1f-WangoSw9912yaa8FtEQuZWDVaMU"

{"statusCode":404,"message":""}
```

**请求参数/请求头清单**

| 位置 | 字段 | 值/结构 | 依据 |
|---|---|---|---|
| 图片接口 | cover | Base64URL 字符串（394 字符级） | L121277、L110724 |
| 应用配置 | version | 应用 versionCode（2082） | /app-config/info?version= |
| track 伪 URL | type | xm / qt / lr / ty（fq 未捕获） | L113263-L113323、libapp 格式串 |
| track 伪 URL | trackId | 源侧音轨 ID（xm 为纯数字） | 章节 URL |
| track 伪 URL | entityId | 书 ID / ty 的路径实体 | 章节 URL |
| track 伪 URL | title | URL 编码章节名 | 章节 URL |
| 蜻蜓搜索 | include / k | channel_ondemand / 关键词 | search.qtfm.cn URL |
| 请求头 | Authorization + Bearer | 应用账号 token（结构见第六节） | libapp 字符串 L17604/L23745 |
| 请求头 | x-shark-key | 应用签名头（值由 SharkEnc 生成，未捕获） | libapp 字符串 L15211；SharkEnc |
| 请求头 | X-Requested-With | WebView/接口通用标记 | libapp 字符串 L19119 |
| 请求头 | user-agent / accept-encoding | Dart/3.12 (dart:io) / gzip | 实际图片请求 L121278-L121279 |

> 请求方法、请求体、签名算法细节在本内存快照中没有成对出现；上表归属按路径语义标注为推断，需以动态抓包复核。

## 五、playUrl / audioUrl / trackUrlList / createPlayUrl

### 5.1 原词出现位置（全量）

| 关键词 | 全量行数 | 代表性行 | 语境/归属 |
|---|---:|---|---|
| createPlayUrl | 2 | L106894、L842436 | 应用 AOT 字符串；无返回值/参数文本 |
| playUrl | 5 | L173461、L182413、L182414、L1187617、L1187618 | 前两处为 SDK 符号表；L1187618 为 playUrl==null 断言 |
| playUrls | 2 | L182414、L1187618 附近 | 播放器/广告 SDK 符号 |
| audioUrl | 1 | L171013 | 仅符号名；附近为 audioBitrate/audioBuffer 等 SDK 音频字段 |
| trackUrlList | 1 | L1194496 | 紧邻 trackUrl request success actionType:、trackUrlType；广告 SDK 埋点语境 |
| play_url | 3 | L182418、L1187638、L1162606 | SDK/播放器字段与错误常量 PLAY_URL_ILLEGAL |
| track_url | 2 | L1249815、L1208337 | SDK 下载/埋点字段 |
| getPlayUrl / getPlayUrls | 3 / 1 | L1064719、L1064720、L175946 | getPlayUrl mHttpProxyCacheServer 属 AndroidVideoCache/广告 SDK |

**结论**：本次 78MB dump 里没有捕获到应用书本章节的 HTTP 音频地址；上述 playUrl/audioUrl/trackUrlList 均不是“唔语播放接口返回的字段值”。createPlayUrl 为应用方法名，真实返回值未直接出现。

### 5.2 应用实际播放标识：track 伪 URL

内存键 `currentPlayingBookSnapshot` 出现在 L102033、L112914、L837573，但未捕获到完整 JSON 对象；其 `sourceList` 章节数据以连续伪 URL 形式落在 L113263-L113323（共 20 条），全部落在 xm/72412455：

```text
type=xm&trackId=586729286&title=板栗&entityId=72412455
type=xm&trackId=586729181&title=醒狮酥&entityId=72412455
type=xm&trackId=586729019&title=菊花豆腐&entityId=72412455
type=xm&trackId=586728043&title=非遗绒花&entityId=72412455
type=xm&trackId=587048653&title=水果千层&entityId=72412455
type=xm&trackId=586731788&title=还原荔枝酒&entityId=72412455
type=xm&trackId=586731663&title=茶百戏&entityId=72412455
type=xm&trackId=586731576&title=荔枝香&entityId=72412455
type=xm&trackId=586731436&title=蜂蜜手工皂&entityId=72412455
type=xm&trackId=586731268&title=水扇子&entityId=72412455
type=xm&trackId=586731142&title=非遗灌蛋&entityId=72412455
type=xm&trackId=586730960&title=七夕限定巧果&entityId=72412455
type=xm&trackId=586730699&title=莲房鱼包&entityId=72412455
type=xm&trackId=586730527&title=文思豆腐&entityId=72412455
type=xm&trackId=586730434&title=南翔请吃饭|琥珀糖&entityId=72412455
type=xm&trackId=586730249&title=魔芋爽&entityId=72412455
type=xm&trackId=586730120&title=鸡米头&entityId=72412455
type=xm&trackId=586729955&title=吃螃蟹&entityId=72412455
type=xm&trackId=586729571&title=银杏果&entityId=72412455
type=xm&trackId=586729379&title=荷花酥&entityId=72412455
```

**格式常量（libapp.so 静态字符串，和内存格式一致）**：type=qt&trackId=、type=xm&trackId=、type=lr&trackId=、type=ty&entityId=。  
因此 createPlayUrl 的结构可确定为：

```text
type=<source_api>&trackId=<track_id>&title=<urlencoded_title>&entityId=<book_id>   // xm / qt / lr
type=ty&entityId=<base64url(path)>                                                   // ty
```

- 对 ty：书架里的 entityId 是 Base64URL(percent-encoded path)，解码示例见第六节；其播放入口直接使用 type=ty&entityId=…，不经过 trackId。
- 对 fq：本内存没有捕获 type=fq… 格式串，fq 可能走直连接口，需动态抓包补全。

### 5.3 实际音频 URL 的观测状态

- 全量字符串里没有 .m4a 音频 URL；.mp3 只命中原生解码器/包名/资源名；.m3u8 只有 ExoPlayer 的解析错误文案。
- 说明：抓取时应用处于列表/详情/缓存加载态；播放地址可能来自未解压的 gzip HTTP body 或 Dart 堆中的非 ASCII 片段，本次 dump 未保留。
- 可用的“播放实际值”只有 currentPlayingBookSnapshot.sourceList[].url 的伪 URL 与 ty 的 entityId 路径；真实 CDN 音频地址留待 task-36 动态抓包补充。
- `playUrl`/`audioUrl` 更接近播放器/SDK 字段名而非应用模型字段；实际播放链路为 `createPlayUrl` 产出 `type=<source>&trackId/entityId=…`，再交由对应书源接口解析出音频流。

## 六、账号、会员、设备字段

### 6.1 应用账号 JWT（L95179 / L110582）

```text
header  = {"alg":"HS256","typ":"JWT"}
payload = {"username":"hu7482****","deviceId":"b160a2****","loginTime":1789344124365,"iat":1789344124}
token   = <212 字符，三段式，签名段 43 字符；原值省略>
```

- claim 类型：username string（10 字符）、deviceId string（16 字符）、loginTime 13 位毫秒时间戳（2026-09-14 00:02:04 UTC）、iat 10 位秒时间戳；无 exp。
- 与 shared_prefs 中的 flutter.token 完全同源；JWT 是应用自建账号凭证，不是喜马拉雅 cookie。

### 6.2 第三方绑定账号（L95218 / L1943177）

```text
{
  "type": "xm",
  "ck": "<611 字符 cookie bundle>",
  "phone": "<11 位手机号>",
  "isVip": false,
  "vipExpireTime": null
}
```

ck 的 11 个 cookie 段名：channel、1&_device、trackType、x_xmly_traffic、impl、1&remember_me、1_l_flag、login_type、_xmLog、xm-page-viewid、1&_token。其中 1_l_flag/1&_token 是登录凭证段；值省略。  
会员字段：isVip=false、vipExpireTime=null；绑定平台仅 xm。

### 6.3 设备/客户端字段

| 字段 | 位置/来源 | 值形态 |
|---|---|---|
| deviceId（JWT claim） | L95179 payload | 16 字符；掩码 b160a2**** |
| deviceId（广告 payload） | L1985406 等 | ANDROID_<16 hex> 形态 |
| deviceModel / osVersion | L1985406 等 | PJZ110 / 16（Android 16） |
| eGid | L241446 / L1985406 | 64 位十六进制（广告设备标识，原值省略） |
| oaid | L190001 / L213010 | 64 位十六进制（广告 SDK，原值省略） |
| vaId / aaId | HZ_SJM_Config（内存 XML 片段 L229926） | vaId=d2323****、aaId=23d**** |
| mdId | L229912 附近 XML | UUID（与 files/INSTALLATION 同源） |
| wp_ks_uuid / wp_ks_td | re_po_rt（文件侧） | 88 字符加密标识 |
| android_id | ksadsdk_pref（文件侧） | 原值省略 |

### 6.4 账号相关接口字段

- /app-user/bindInfo → 返回/提交 type/ck/phone/isVip/vipExpireTime（与 bindInfoSharedKey 同构）。
- /app-user/unbindInfo → 清空绑定。
- /user/login → 返回应用 JWT（claims 如上）。
- /user/detail、/user/ints → 用户资料/积分（字段未捕获）。
- app.sojan.top:7730/privileges → 权益/VIP 校验端点（响应字段未捕获）。

## 七、JSON 响应片段

### 7.1 完整可解析片段

| 片段 | 行号 | 结构 |
|---|---|---|
| ValidPlayCountList 3 条 | L112928-L112930 | {"entityId","sourceApi","count"} |
| ty 源书架 3 本 | L213377-L213392 | AudioBookModel：entityId/source_api/id/desc/cover/author/score/title/category/performer/total/lick/view/sourceList |
| bindInfoSharedKey | L95218/L1943177 | type/ck/phone/isVip/vipExpireTime |
| Cookie cache object | L110763 | cookie/acquiredAt/expiresAt/invalid |
| JWT | L95179/L110582 | 三段式，claims 见 6.1 节 |
| 图片缓存 JSON | L212752-L212797 | 每条 url + key + relativePath + md5（图片缓存记录） |

### 7.2 喜马拉雅章节响应片段（L1965871-L1965873）

```json
{"videoCover":"storages/6bd8-audiofreehighqps/0C/D4/GKwRIJIHRkSVAAE26AHJ72PF.jpg",
 "isVipFirst":false,"breakSecond":0,"length":172,
 "albumId":72412455,"albumTitle":"…",
 "albumCoverPath":"storages/4e87-audiofreehighqps/86/11/GKwRIDoHRNUQAAERZgHJEyUe.jpg",
 "anchorId":222056442,"anchorName":"Bahati","ximiVipFreeType":0,"joinXimi":false,
 "pageNum":1,"pageSize":20,"superior":[],"lastPlayTrackId":0}
```

- 关键字段：length（时长秒）、albumId（书 ID）、albumTitle、albumCoverPath、anchorId/anchorName、ximiVipFreeType、lastPlayTrackId。
- 书名/专辑名在 strings 边界处被截断，只保留字段结构。

### 7.3 喜马拉雅搜索/专辑字段片段（L1942848-L1942873）

可见字段：track_at_hour、is_v、recallSrc、activity_ids、subjectLabel4、price_type_id、isSampleAlbumTimeLimited、isVipFree、price、vipFreeType、isNoCopyright、comments_count、highLightTitle/highLightTitle2type、is_vip、_keyword_score2、searchId、avatar、albumId、albumTitle、albumCoverPath、anchorId、anchorName、ximiVipFreeType、joinXimi、pageNum、pageSize、lastPlayTrackId。  
- price=0.20、isVipFree=false、vipFreeType=1 等为实际值（L1942851-L1942852）。该片段是搜索/专辑列表响应，不是播放地址响应。

### 7.4 ty 源书架（L213377-L213392）

| # | entityId（Base64URL）解码路径 | title | total | 字段状态 |
|---:|---|---|---:|---|
| 1 | /tianyi1/shark/剑来(下) | 空 | 3138 | desc/author/performer/category 空 |
| 2 | /tianyi1/shark/我的老千江湖 | 1a | 325 | 同上 |
| 3 | /wuyu/shark/剑来下 | 空 | 3138 | 同上 |

- entityId 同时等于 id；值不是数字，而是 Base64URL(percent-encoded path)。这是 ty 源与其它四源（数字 ID）最大的结构差异。
- cover 是相对路径 /img_source/t_img?cover=…，需拼接 47.76.165.64:8899 或 47.239.185.176:8899。
- 这 3 本在磁盘 FlutterSharedPreferences 快照中不存在，说明内存抓取时运行态比 15:49 的磁盘快照更新，或 ty 数据只存在运行时缓存。

### 7.5 错误/空响应

```json
{"statusCode":404,"message":""}                 // L114491/L114501/L114807/L236823/L236835
{"code":400,"msg":"Filename is illegal."}        // L1956017
{"code":500,"message":"failed link: storage not init: need img validate code: <img data:image/png;base64,…>"} // L1962659/L1963214
```

- 404 来自 nginx/1.20.1 + Express 的默认 JSON，说明图片代理/业务路由未命中；同一 ETag 出现多次。
- 500 是图片验证码/存储未初始化错误，正文含内嵌验证码 PNG。
- SDK 成功 envelope：{"result":1,"errorMsg":"OK","data":"<加密base64>","llsid":0}（L209444/L241446/L1985028）与广告配置有关，不是业务接口。

## 八、与磁盘数据快照的差异（重要）

| 项 | 磁盘快照（15:49） | 内存快照（18:34） |
|---|---|---|
| Bookshelf | 13 本，无 ty | 至少 3 本 ty（剑来下 / 我的老千江湖 / 剑来下） |
| ValidPlayCountList | 1 条（118142691 count 1） | 3 条（118142691 count 1、97588365 count 1、72412455 count 10） |
| activeBookId | 118142691 | 72412455 |
| currentPlaying 章节 | 118142691 的 20 集 | 72412455 的 20 集（板栗/醒狮酥/…/荷花酥） |
| 主 API 域候选 | 未出现 | ap1.mobai12.top:8899 在堆区重复出现 |

因此：内存分析必须视为**运行态增量**，不宜只用磁盘 SharedPreferences 推断；尤其 ty 源、当前书、有效播放计数会随用户操作变化。

## 九、方法与限制

1. 扫描方式：逐行读取 3.37M 行；URL 正则提取 3,610 个 URL 串/341 个主机；路径过滤排除 /data、/system、/vendor 等系统噪声；JSON 先按单行 json.loads，失败时按连续行窗口拼接。
2. 可靠性：目标主机行号、API 路径、JWT/绑定 JSON、ValidPlayCount、ty 书架、HTTP 请求/响应均有明确行引用；playUrl/audioUrl/trackUrlList 的“无实际值”结论来自全量 grep（含大小写变体）。
3. 限制：strings 只保留可打印 ASCII 串；gzip 响应体、UTF-16 字符串、Dart 对象内联小字符串可能缺失；部分 JSON 在内存页边界被截断；广告 SDK 日志占大量篇幅，真实业务响应体可能被稀释。
4. 建议：播放地址用动态抓包（task-36）验证；API 基址切换逻辑用 /app-config/info?version= 响应 + ServerBaseUrl 内存对象交叉确认；ty 源用 /bp/tyRecentUpdate 与 119.23.235.134:5244 目录联调。

## 附录：关键行号速查

| 项目 | 行号 |
|---|---|
| JWT（两处） | L95179、L110582 |
| bindInfoSharedKey | L95218、L1943177 |
| ValidPlayCountList | L112928-L112930 |
| activeBookId/activeBookType | L112925-L112926 |
| currentPlayingBookSnapshot 键 | L102033、L112914、L837573 |
| ap1.mobai12.top:8899 | L110602、L112893、L113027-L113031 |
| ap1.wuyti.top | L88113、L823701 |
| 47.76.165.64 请求块 | L121277-L121280、L236836-L236839 |
| 47.76.165.64 404 响应块 | L114482-L114501、L236814-L236823 |
| 47.239.185.176 图片 URL | L212755 |
| app.sojan.top/privileges | L95626、L831161 |
| 119.23.235.134 静态 logo | L113232、L113256-L113257、L212770 |
| createPlayUrl | L106894、L842436 |
| playUrl / playUrl==null | L182413-L182414、L1187617-L1187618 |
| audioUrl | L171013 |
| trackUrlList | L1194496 |
| 章节伪 URL | L113263-L113323 |
| ty 书架 JSON | L213377-L213392 |
| 喜马拉雅章节响应 | L1965871-L1965873 |
| 喜马拉雅搜索字段 | L1942848-L1942873 |
| 404/400/500 envelope | L114491、L1956017、L1962659 |

> 完整过滤输出：wuyu-memory-urls.txt（URL/路由/track 伪 URL）、wuyu-memory-json.txt（JSON 片段与脱敏结构）。
