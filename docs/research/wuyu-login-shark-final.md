# 唔语 login 与 Shark 权益最终闭环报告

> **更新（v3）**：login 已真实成功（HTTP 201「登录成功」），以 `wuyu-login-final-v3.md` 为准；本报告里的 500 是密码未知时的旧结果。

任务：task-64（唔语 login 成功与 Shark 权益 API 闭环）
样本：唔语 V1.3.14，包名 app.shengshe.top，UID 10459
设备：PJZ110，Android 16，KernelSU root
产出：docs/research/wuyu-login-shark-final.md

## 0. 结论

- 登录态材料已恢复：FlutterSharedPreferences 的 flutter.token 是 HS256 JWT，claims 为 username=hu74820309、deviceId=b160a22717248811、loginTime=1789344124365、iat=1789344124；历史 /user/detail 请求头带 Authorization: Bearer（JWT）、xt、sk、platform。
- /user/login 与 /user/loginCheck 使用当前 Bearer + xt/sk + username/deviceId，form、json、空 body 均返回 HTTP 500 {"statusCode":500,"message":"Internal server error"}；47.76.165.64、47.239.185.176、ap1.wuyti.top 三个 Host 结果相同。没有伪造 200 成功响应。
- Shark：app.sojan.top DNS NXDOMAIN，但 --resolve app.sojan.top:7730:47.76.165.64 或 :47.239.185.176 访问 https://app.sojan.top:7730/privileges 成功，HTTP 200 text/html 1606B，是 React SPA（title 1.3.14，static/js/index.defba854.js 等）。
- /api/privileges、/api/privilege、/privilege、/api/v1/privileges、/api/shark/privileges 全部返回同一 1606B SPA HTML，是 nginx history fallback，不是权益 JSON。libapp.so 有 x-shark-key、shark_controller.dart、shark_encrypt.dart；下载的 JS 没有 x-shark-key 或真实权益 API 路径，x-shark-key 真实值未取得。

## 1. 登录字段与 token

- shared_prefs/FlutterSharedPreferences.xml:
  flutter.token JWT（HS256，212 字符）; payload: {"username":"hu74820309","deviceId":"b160a22717248811","loginTime":1789344124365,"iat":1789344124}
  flutter.bindInfoSharedKey: {"type":"xm","phone":"<redacted>","isVip":false,"vipExpireTime":null,"ck":"<Ximalaya cookie redacted>"}
- /user/detail 抓包头：Authorization: Bearer <JWT redacted>; xt: zvkJelerg2Fpk7BrFo%2F4t74iV0F05mJJsEd2Ghic9kk%3D; sk: iNMchFvTwOe5qnUbOoqYnA==; platform: android_PJZ110_16.0.9.402(CN01)
- user/detail 返回 {"crypted":"..."}，说明现有 Bearer/xt/sk 登录态有效。

## 2. login POST 结果

请求样例（脱敏）:
POST https://47.76.165.64:8899/user/login
Authorization: Bearer <JWT redacted>
xt: <redacted>
sk: <redacted>
Content-Type: application/x-www-form-urlencoded
body: username=hu74820309&password=test&deviceId=b160a22717248811
响应: HTTP/1.1 500 Internal Server Error, Content-Type application/json; charset=utf-8, {"statusCode":500,"message":"Internal server error"}

同样字段 JSON、空 body、/user/loginCheck、Host ap1.wuyti.top、47.239.185.176 均为 HTTP 500。结论：服务端 login 路由本身报错，当前 schema/签名无法得到 200；现有 user/detail 会话仍正常，未退出，不伪造成功。

## 3. Shark 权益

3.1 DNS: app.sojan.top 标准 DNS NXDOMAIN；223.6.6.6/resolve?name=app.sojan.top 返回 []。
3.2 备用 IP: 47.76.165.64:7730、47.239.185.176:7730 通过 --resolve 访问 HTTPS 7730 成功；http:// 访问返回 400 "plain HTTP request was sent to HTTPS port"。
3.3 /privileges 请求:
GET https://app.sojan.top:7730/privileges
Host: app.sojan.top
User-Agent: Dart/3.12 (dart:io)
x-shark-key: <placeholder>
响应: HTTP 200 OK; Content-Type text/html; Content-Length 1606; ETag "6b083349-646"; Last-Modified Thu, 26 Nov 2026 13:25:29 GMT; React SPA HTML, title 1.3.14, JS /static/js/551.955ef599.js 与 /static/js/index.defba854.js。
3.4 API 边界: 上述常见 /api/... 路径全部返回同一 SPA HTML，不是 JSON 权益数据；JS 中无 x-shark-key。真实 x-shark-key 与业务 API 需后续从 App 原生内存/WebView 运行时抓取。

## 4. 收尾

settings http_proxy=:0；adb forward/reverse 空；iptables 仅原有 127.0.0.1:80->127.0.0.1:12121；无 mitmdump/8081/8443；无 CA bind mount（hash c8750f0d 不在）；getenforce=Enforcing；未改项目代码。

## 5. 产物

- docs/research/wuyu-login-shark-final.md（本报告）
- docs/research/wuyu-login-shark-samples.txt（请求/响应样本，脱敏）
- /tmp/sharkindex.defba854.js、/tmp/shark551.955ef599.js（Shark SPA JS）
