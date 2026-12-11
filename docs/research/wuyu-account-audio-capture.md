# 唔语自有账号/会员接口 + 音频播放链路抓包报告

> **SUPERSEDED（历史快照）**：账号/音频中间稿；最终 login 201 以 `wuyu-login-final-v3.md` 为准。

> 任务：task-38（唔语深挖：自有账号/会员接口 + 音频播放链路抓包）
> 样本：唔语 V1.3.14，包名 `app.shengshe.top`，versionCode 2082，minSdk 24 / targetSdk 33
> 设备：真机 PJZ110，Android 16，KernelSU root；应用 UID 10459（u0_a459）
> 抓包：/tmp/wuyu-account2.flows（累计 121 条 flow，含重复启动）；/tmp/wuyu-account.flows（首轮 6 条 TLS 失败）
> 截图：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/wuyu-screens/

## 0. 结论

- **自有 API 已抓到**：`47.76.165.64:8899` 是本次实际命中的主 API（`ap1.wuyti.top`、`ap1.mobai12.top` 在首轮因自签名证书失败后被备用 IP 取代）；已覆盖 `app-config/info`、`app-config/checkVersion`、`user/detail`、`app-book/getBookshelf`、`app-book/syncBookshelf`、`flower/remain`、`flower/remain_time`、`gift/doublePickCount`、`gift/checkPick`、`bp/isD`、`bp/tyRecentUpdate`、`rank/day`、`user/ints`、`app-config/ad`。
- **音频播放链路只抓到前置元数据/会话 token，未拿到最终 audioUrl/playUrl**：播放器实际在播放（界面显示“第1集 子弹.mp3”，进度 03:37 / 15:51）；但 HTTP 抓包没有出现媒体文件请求。应用通过 IPv6 连接 `240e:f7:a096:209:8000:0:b00:21:443` 接收约 1.7MB 数据（ss 显示接收队列），而本机 ip6tables 没有 nat 表，无法把该 IPv6 流重定向到 mitmproxy；IPv4 侧还观察到 `47.76.165.64:5531` 返回 32 字节十六进制 token（疑似播放会话票据）。
- **登录接口没有实际 POST**：当前会话已登录（`user/detail` 返回加密 `crypted`，请求头带 `xt`/`sk`；`app-config/info` 显示 `canRegister:true`）。为避免退出登录破坏现有账号，未主动提交退出/重新登录；因此只验证了登录态的 user/detail，不是 /auth/login。

## 1. 抓包方法（Flutter 自签名服务）

1. 基线：`http_proxy=:0`；`adb forward/reverse` 为空；SELinux `Enforcing`；原 iptables NAT 只有 `127.0.0.1:80 -> 127.0.0.1:12121`。
2. 启动 `mitmdump --mode transparent -p 8081 --set block_global=false --set ssl_insecure=true`；将 mitmproxy CA bind mount 到 `/system/etc/security/cacerts`。
3. 对 UID 10459 加 NAT REDIRECT：`80、443、8899、7730、5531` → 8081（8899/7730 为任务指定自有 API 端口；5531 为实测出现的播放/票据端口）。
4. 首次未加 `ssl_insecure=true` 时，目标 API 是自签名证书，mitmproxy 报 `Certificate verify failed: self-signed certificate`，所有响应为空；加 `ssl_insecure=true` 后全部 200。
5. 触发页面：启动、我的、个人中心、播放记录、抽奖/可领取、打开书详情、开始播放/切集。

## 2. 自有账号/会员接口（去重）

| 方法 | Host | 路径 | 状态 | 响应/用途 |
|---|---|---|---|---|
| GET | 47.76.165.64:8899 | /app-config/ | 200 | 返回 `1` |
| GET | 47.76.165.64:8899 | /app-config/info?version=1.3.14 | 200 | JSON：`canRegister:true`、`notice`（app已关闭提示）、`openAd:true`、`enableXmCkCheck:true`、`enableXmLogin:true` |
| GET | 47.76.165.64:8899 | /app-config/checkVersion | 200 | `{"msg":"已经是最新版了","download":null,"web":null}`；请求头带 `version:1.3.14`、`buildnumber:2082`、`iosbuildconfig:jm` |
| GET | 47.76.165.64:8899 | /app-config/ad | 200 | 加密广告配置 `{"c":"...","x":"..."}` |
| GET | 47.76.165.64:8899 | /user/detail | 200 | `{"crypted":"..."}`；请求头 `xt`、`sk`（均加密/签名，报告中不保留原值） |
| GET | 47.76.165.64:8899 | /flower/remain | 200 | `3`（小红花剩余） |
| GET | 47.76.165.64:8899 | /flower/remain_time | 200 | `-40560216058`（时间/倒计时字段，原样记录） |
| GET | 47.76.165.64:8899 | /gift/doublePickCount | 200 | `{"data":0,"msg":""}` |
| GET | 47.76.165.64:8899 | /gift/checkPick | 200 | `{"data":true,"msg":"ok"}`（抽奖/领取检查） |
| GET | 47.76.165.64:8899 | /app-book/getBookshelf | 200 | `{"data":[...]}`；书籍字段 `entityId/source_api/title/cover/desc/category/author/performer/total` |
| POST | 47.76.165.64:8899 | /app-book/syncBookshelf | 201 | 请求体约 10KB `{"bookshelfList":[...]}`；同步本地书架 |
| GET | 47.76.165.64:8899 | /bp/isD/455767/3 | 200 | `false`（播放/下载状态探测） |
| GET | 47.76.165.64:8899 | /bp/tyRecentUpdate?isFull=false | 200 | 数组；最近更新书籍（`entityId/source_api/title/...`） |
| GET | 47.76.165.64:8899 | /rank/day?isFull=false | 200 | 日榜数组；书籍字段同上 |
| POST | 47.76.165.64:8899 | /user/ints | 201 | `false`（用户状态/上报，请求体为空） |
| GET | 47.76.165.64:5531 | / | 200 | `Content-Type: application/octet-stream`，32 字节十六进制 token（三次相同值，疑似播放/接口会话票据，不在报告写原值） |

**请求通用头**：`User-Agent: Dart/3.12 (dart:io)`；部分接口带 `platform: android_PJZ110_16.0.9.402(CN01)`；`user/detail`、`user/ints` 带 `xt`、`sk`；`checkVersion` 带 `version`、`buildnumber`、`iosbuildconfig`。没有明文 Authorization/Cookie token；登录态由 xt/sk 签名头维持。

## 3. 内容源接口（播放前置）

| 方法 | Host | 路径 | 响应要点 |
|---|---|---|---|
| GET | m.ximalaya.com | /m-revision/page/album/v2/queryAlbumPage/118142691?albumCounts=track | 200；`ret/data/albumDetailInfo`；专辑标题《我的饭馆通北宋…》 |
| GET | pc.ximalaya.com | /simple-revision-for-pc/album/v1/getTracksList?albumId=118142691&pageNum=1&pageSize=20&sort=0 | 200；`tracks[]`：`trackId/title/duration`（秒）/`url = "/sound/{trackId}"`/`isPaid`；**这里是 Web 相对路径，不是音频直链** |
| GET | app.qtfm.cn | /m-bff/v1/channel/455767 | 200；频道元数据 `id/title/description/podcasters/program_count` |
| GET | app.qtfm.cn | /m-bff/v2/channel/455767/programs?curpage=1&order=asc&pagesize=20 | 200；节目对象字段只有 `id/title/duration/isfree/actual_price/file_size/cover`，无 `play_url/audio_url` |

## 4. 音频播放链路结论（重点）

- 播放器 UI 已实际播放：打开《抗战之兵魂传说》→详情→开始播放，播放器标题显示 `第1集 子弹.mp3`，进度从 00:00 正常走到 03:37 / 15:51；截图 `14_player_current.png`。
- 抓包没有出现 `.mp3/.m4a` 的 GET；`app.qtfm.cn` 的节目响应没有音频字段；`pc.ximalaya.com` 的 `url` 只是网页相对路径 `/sound/118142691`（页面地址，不是媒体流）。
- 唯一与播放票据相关的是 `https://47.76.165.64:5531/`：返回 `Content-Length: 32`、`Content-Type: application/octet-stream` 的十六进制 token（3 次相同，疑似播放会话/签名 token）。
- 实际音频流：`ss -tnp` 显示 UID 10459 的 IPv6 连接 `[240e:f7:a096:209:8000:0:b00:21]:443` 接收队列约 1,739,445 字节；该 IPv6 连接在抓包期间持续增长，判定为音频 CDN 流。由于设备 `ip6tables` 无 `nat` 表（报 `Table does not exist`），无法把 IPv6 443 重定向到 mitmproxy；IPv4 的 5531 仅返回 token，未返回媒体内容。
- **结论：本轮没有拿到最终 audioUrl/playUrl**。下一步建议：使用 ip6tables TPROXY/mangle 策略路由接管 IPv6，或 hook Flutter `just_audio`/ExoPlayer 的 DataSource/HTTP 请求，读取实际媒体 URL；当前报告只给出 `47.76.165.64:5531` 的会话 token 证据和播放器元数据。

## 5. UI/账号页面（补充）

- 我的页：账号 `hu74820309`、`累计听书 188 小时`、数据卡 `畅听 0 / 免广告 无限制 / 小红花 7 / 超级用户`、`可领取`、`抽奖(已连抽 0 天)`；截图 `15b_my.png`。
- 抽奖/可领取：点击后出现“请使用微信扫一扫使用”小程序二维码 overlay，随后 toast `网络错误`；同时抓到 `gift/checkPick=true`、`gift/doublePickCount=0`；截图 `16_lottery.png`。
- 个人中心（task-36 已抓）：身份信息/奖励记录/修改密码/绑定三方账号/同步账号信息/上传进度记录/下载进度记录/退出登录；截图 `09b_usercenter.png`。
- 检查更新：`app-config/checkVersion` 返回“已经是最新版了”；设置页开关见 task-36 报告。

## 6. 没抓到什么

- 未实际发起登录 POST：当前已登录，未退出以免破坏现有账号会话；`/user/detail` 是现有登录态请求，不是登录流程。
- `ap1.wuyti.top:8899`、`ap1.mobai12.top:8899` 在首轮出现 TLS 自签名错误/备用 IP 切换；最终成功响应来自 `47.76.165.64:8899`，其它域名未得到完整业务响应。
- `Shark app.sojan.top:7730/privileges` 未在本次窗口触发（应用当前未调用 Shark 权益接口）。
- 音频最终 URL/媒体文件未抓到（原因见第 4 节，IPv6 无法 NAT 重定向）。

## 7. 收尾恢复（已复核）

- `settings put global http_proxy :0` → `:0`。
- `adb forward --list` / `adb reverse --list` → 均为空。
- 删除本任务新增的 IPv4 REDIRECT 规则（80/443/8899/7730/5531）；复核 `iptables -t nat -S OUTPUT` 只剩原有 `127.0.0.1:80 -> 127.0.0.1:12121`。
- 删除 IPv6 REJECT 测试规则；复核无 UID 10459 的 ip6tables 规则。
- 停止 mitmdump；复核无 mitmdump 且设备 8081 无监听。
- 卸载 `/system/etc/security/cacerts` bind mount 并删除 `/data/local/tmp/wuyu-cacerts` / CA；复核证书 hash `c8750f0d` 不在。
- SELinux 仍为 `Enforcing`。

## 8. 产物

| 产物 | 路径 |
|---|---|
| 抓包 flows（累计） | `/tmp/wuyu-account2.flows`（121 条）；首轮 `/tmp/wuyu-account.flows` |
| 抓包日志 | `/tmp/wuyu-account2.log` / `/tmp/wuyu-account-mitm.log` |
| 账号/抽奖截图 | `wuyu-screens/15b_my.png`、`16_lottery.png`、`14_player_current.png` |
| 本报告 | `docs/research/wuyu-account-audio-capture.md` |

---

*只读分析，未修改项目代码；cookie/token/xt/sk 均未在报告中保留原文。*
