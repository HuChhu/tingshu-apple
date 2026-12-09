# 唔语最终缺口补全报告（音频直链 / 登录 POST / Shark 权益）

> **SUPERSEDED（历史快照）**：唔语旧缺口报告；login 已在 `wuyu-login-final-v3.md` 成功（201），Shark 页面 200 SPA 已由 `wuyu-login-shark-final.md` 记录。

> 任务：task-47（唔语最终音频直链 + 登录 POST + Shark 权益）
> 样本：唔语 V1.3.14，包名 app.shengshe.top，UID 10459
> 设备：PJZ110，Android 16，KernelSU root（全 caps）
> 产出：docs/research/wuyu-final-gaps.md

## 1. 结论摘要

- 音频直链已拿到（process_vm_readv）：播放《抗战之兵魂传说》第1集时，扫描进程内存得到：
  - https://audio.qtfm.cn/audiostream/redirect/455767/23555934?access_token=<redacted>&device_id=MOBILESITE&qingting_id=<redacted>&t=<timestamp>&sign=<redacted>
  - https://vohwod-client-sign.qtfm.cn/m4a/63a215684eb37f6c8103e7a1_24815931_24.m4a?auth_key=<redacted>
  两条都是播放器实际使用的最终媒体地址；第一条是重定向/签名入口，第二条是签名后的 m4a 文件。token/签名参数在报告中脱敏，路径和参数名保留。
- 登录 POST 未在 App UI 真实触发：当前会话已登录，未主动退出；直接对 /user/login、/user/loginCheck 发送测试表单均返回 HTTP 500 {"statusCode":500,"message":"Internal server error"}。路径已从 libapp.so 字符串确认，但未拿到有效登录请求体/成功响应。
- Shark 权益接口不可达：libapp.so 内含 http://app.sojan.top:7730/privileges 和 x-shark-key；设备 DNS 对 app.sojan.top 返回 NXDOMAIN（应用自己的 DNS API 223.6.6.6/resolve 也返回空/NXDOMAIN），因此无法发送有效请求；报告中记录该限制。

## 2. 音频直链：process_vm_readv 结果

### 2.1 工具

编写静态 ARM64 工具 /data/local/tmp/pvscan：读取 /proc/<pid>/maps 的可读匿名/应用内存，使用 process_vm_readv(pid, local_iov, 1, remote_iov, 1, 0) 分 4MB 读取，扫描 ASCII http(s)://，过滤含 m4a/mp3/qtfm/audio/240e/5531/m3u8 的字符串。本次扫描：播放器进程 PID；1693 个可读区域；命中 URL 40 条（含大量封面图）。

### 2.2 关键 URL（token 已脱敏）

1. 音频重定向/签名入口（audio.qtfm.cn）：
https://audio.qtfm.cn/audiostream/redirect/455767/23555934?access_token=<redacted>&device_id=MOBILESITE&qingting_id=<redacted>&t=<timestamp>&sign=<redacted>
- 455767 = 书籍/频道 ID；23555934 = 第1集 section；23555933 = 第0集片花，23555935 = 第2集（播放器当前集为第1集时，内存同时保留前后 section 地址）
2. 签名 m4a 文件（vohwod-client-sign.qtfm.cn）：
https://vohwod-client-sign.qtfm.cn/m4a/63a215684eb37f6c8103e7a1_24815931_24.m4a?auth_key=<redacted>
- 该地址在内存中出现于 HTTP 302 Location 字符串与 ExoPlayer 播放器字段，确认为最终媒体文件；响应不在本次 HTTP 抓包中（播放器使用 native DataSource/IPv6）。

### 2.3 复现

adb shell su -c '/data/local/tmp/pvscan <pid>'，在播放《抗战之兵魂传说》第1集后执行。扫描结果还包含 http://pic.qtfm.cn/... 封面 URL 和 https://audio.qtfm.cn/ 基础域名，证明命中的是播放器堆而非静态 APK 字符串。

## 3. 登录接口

libapp.so 字符串：user/login、user/loginCheck、package:shengjian/views/login/UserController.dart、package:shengjian/views/login/other_plant_controller.dart。

设备直连测试（未带有效账号凭据）：
POST https://47.76.165.64:8899/user/login，Content-Type: application/x-www-form-urlencoded，body account=test&password=test
→ HTTP 500 {"statusCode":500,"message":"Internal server error"}
POST https://47.76.165.64:8899/user/loginCheck，body account=test
→ 同样 HTTP 500。

说明：应用当前已登录（user/detail 正常），未执行退出登录以避免破坏会话；登录 POST 的真实字段签名/设备指纹未取得。报告中只记录端点和探测失败，不把 500 当成成功登录。

## 4. Shark 权益

libapp.so 字符串：http://app.sojan.top:7730/privileges、x-shark-key、package:shengjian/utils/shark_encrypt.dart、package:shengjian/controller/shark_controller.dart。

请求尝试：GET http://app.sojan.top:7730/privileges + x-shark-key: SHARK_KEY_PLACEHOLDER
→ curl: (6) Could not resolve host: app.sojan.top；设备 DNS 查询 223.6.6.6/resolve?name=app.sojan.top 返回 []，标准 DNS 返回 NXDOMAIN。当前网络环境无法解析该域名，因此没有发出有效请求。需要可用的内部 DNS/hosts 映射或应用当前配置中的 Shark 网关 IP 才能继续。

## 5. 收尾恢复（已复核）

- settings get global http_proxy → :0
- adb forward --list / adb reverse --list → 均空
- iptables -t nat -S OUTPUT → 仅原有 127.0.0.1:80 -> 127.0.0.1:12121，无 UID 10459/10460 REDIRECT
- 无 mitmdump/mitmproxy 进程；8081/8443 无监听
- 无 /system/etc/security/cacerts bind mount；CA hash c8750f0d 不在
- getenforce → Enforcing
- 未改动项目代码；仅生成此文档和 /tmp 临时工具/日志

## 6. 产物

| 产物 | 路径 |
|---|---|
| process_vm_readv 扫描器 | /data/local/tmp/pvscan（源 /tmp/pvscan.c） |
| 本报告 | docs/research/wuyu-final-gaps.md |
| 历史截图引用 | wuyu-screens/14_player_current.png、17_current.png |

---
*只读分析；token/auth_key/access_token 均未在报告中保留原文。*
