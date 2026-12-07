# 唔语最后闭环：login POST + Shark 权益

> **SUPERSEDED（历史快照）**：音频部分有效；login/Shark 旧 500 结论已被 `wuyu-login-final-v3.md` 与 `wuyu-login-shark-final.md` 覆盖。

> 任务：task-61（唔语最后闭环：login POST 成功请求 + Shark 权益接口）
> 样本：唔语 V1.3.14，包名 app.shengshe.top，UID 10459
> 设备：PJZ110，Android 16，KernelSU root
> 产出：docs/research/wuyu-final-closed.md

## 0. 结论

| 项 | 结果 |
|---|---|
| 登录态 | 从 FlutterSharedPreferences 恢复 flutter.token（JWT，HS256），claims: username=hu74820309、deviceId=b160a22717248811、loginTime=1789344124365、iat=1789344124；另有 flutter.bindInfoSharedKey（phone=15388094481）和 user/detail 的 xt/sk 加密头。 |
| login POST | /user/login、/user/loginCheck 用当前 token + username + deviceId 构造 form/json 均为 HTTP 500（{"statusCode":500,"message":"Internal server error"}）；未取得 200 登录响应，未破坏现有会话。 |
| Shark 域名 | app.sojan.top DNS NXDOMAIN；但用已知 API IP 做 --resolve 访问 **https://app.sojan.top:7730/privileges** 成功：HTTP 200，text/html，1606 bytes，React SPA（title=1.3.14）。46.76 等 IP 也可。 |
| Shark header | libapp AOT 存在 x-shark-key 字符串；前端静态 JS 未包含该 header 或真实权益 API 路径，/privileges 返回的是 SPA 壳，x-shark-key 可能只在 App 原生请求中用于后续 API。 |
| 音频 | 前 task-47 已恢复最终直链（audio.qtfm.cn/audiostream/redirect/455767/23555934、vohwod-client-sign.qtfm.cn/...m4a）；本任务不重复。 |

## 1. 登录态恢复

读取：
- /data/data/app.shengshe.top/shared_prefs/FlutterSharedPreferences.xml
- flutter.token：JWT，长度 212，header {"alg":"HS256","typ":"JWT"}
- payload：{"username":"hu74820309","deviceId":"b160a22717248811","loginTime":1789344124365,"iat":1789344124}
- flutter.bindInfoSharedKey：{"type":"xm","phone":"15388094481","isVip":false,"vipExpireTime":null, "ck":"<Ximalaya cookie>"}
- currentPlayingBookSnapshot：抗战之兵魂传说（455767），source_api=qt，sourceList[0].url=type=qt&trackId=455767&section=23555933

用户详情请求（历史抓包）：GET https://47.76.165.64:8899/user/detail 返回 {"crypted":"..."}；请求头带 xt、sk。因此登录态由 JWT + 设备指纹 + xt/sk 签名共同维持，不是单 token。

## 2. 登录 POST 尝试

目标：POST https://47.76.165.64:8899/user/login

尝试 A（form）：
Content-Type: application/x-www-form-urlencoded
body: token=<JWT>
→ HTTP/1.1 500 Internal Server Error
{"statusCode":500,"message":"Internal server error"}

尝试 B（json）：
{"token":"<JWT>"}
→ HTTP 500 同上。

尝试 C（补 username/deviceId）：
username=hu74820309&password=&deviceId=b160a22717248811&token=<JWT>
以及 JSON 同字段
→ HTTP 500 同上。

尝试 D：POST /user/loginCheck 同 body
→ HTTP 500 同上。

判断：/user/login 不是简单 token/表单接口，服务端可能要求加密封包/xt/sk 或仅用于特定客户端流程；当前服务端对该路径直接 500。报告保留失败样本，不伪造成成功登录。现有会话未退出，user/detail 仍正常。

## 3. Shark 权益接口

### 3.1 DNS 与实际地址

- app.sojan.top 在设备 DNS 返回 NXDOMAIN（223.6.6.6/resolve 返回空；标准 DNS NXDOMAIN）。
- 用已知 API IP 做 --resolve：
  - 47.76.165.64:7730 → 200
  - 47.239.185.176:7730 → 200
- 注意 7730 是 **HTTPS**：用 http:// 访问会返回 400 "plain HTTP request was sent to HTTPS port"。

### 3.2 /privileges 请求与响应

请求：
GET https://app.sojan.top:7730/privileges
Host: app.sojan.top
User-Agent: Dart/3.12 (dart:io)
x-shark-key: SHARK_KEY_PLACEHOLDER

实际：
curl -k --resolve app.sojan.top:7730:47.76.165.64 https://app.sojan.top:7730/privileges -H 'x-shark-key: SHARK_KEY_PLACEHOLDER'
→ HTTP/1.1 200 OK
Content-Type: text/html
Content-Length: 1606
ETag: "6b083349-646"
Last-Modified: Thu, 26 Nov 2026 13:25:29 GMT
body：React SPA HTML，title 1.3.14，资源 /static/js/551.955ef599.js、/static/js/index.defba854.js、/static/css/index.446578e5.css；页面提示"请点击右上角在浏览器中打开"。

### 3.3 x-shark-key 线索

libapp.so 中存在字符串 x-shark-key（offset 0x81820）以及 package:shengjian/controller/shark_controller.dart、package:shengjian/utils/shark_encrypt.dart。下载前端 JS 检查后：
- index.defba854.js / 551.955ef599.js 中未出现 x-shark-key 或实际权益接口路径；
- /privileges 只是 SPA 壳，权益数据应由 App 原生请求另一个 API 或 WebView JS 内部接口取得；当前没有可用的 x-shark-key 值，无法复现业务 API。保留该限制，不伪造权益结果。

## 4. 关键请求/响应样本

见 docs/research/wuyu-final-closed-samples.txt（token/签名值已脱敏）。

## 5. 收尾恢复（本次未改网络）

- settings get global http_proxy = :0
- adb forward/reverse = 空
- iptables -t nat -S OUTPUT = 仅原有 127.0.0.1:80 -> 127.0.0.1:12121
- 无 mitmdump/mitmproxy 进程，8081/8443 无监听
- 无 CA bind mount，CA hash c8750f0d 不在
- getenforce = Enforcing
- 未修改项目代码

## 6. 产物

| 产物 | 路径 |
|---|---|
| 本报告 | docs/research/wuyu-final-closed.md |
| 请求/响应样本 | docs/research/wuyu-final-closed-samples.txt |
| token/登录态来源 | FlutterSharedPreferences.xml（原始仅本机，不在仓库公开 token） |

---
*只读分析；JWT/phone/x-shark-key 原文均未在报告中保留。*
