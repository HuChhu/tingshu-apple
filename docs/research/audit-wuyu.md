# 唔语 1.3.14 全量复核审计

> **复审收口（2026-11-30 07:19）**：`wuyu-final-gaps.md` 的 23555934 已修正为第1集（23555933=片花、23555935=第2集）；原始 login 201 请求/响应已落盘 `wuyu-login-success-samples.txt`；旧 Wuyu 报告/samples 已加 SUPERSEDED；`FINAL-STATUS` 的权威报告已改为 v3 + 音频 final + Shark 报告。

> 任务：task-71（只读审计）
> 范围：音频、login、Shark、AOT 方法、旧报告一致性

## 0. 结论

**核心功能 PASS；旧报告与敏感信息管理需要收口。**

| 项 | 结果 | 说明 |
|---|---|---|
| 音频直链 | PASS | `audio.qtfm.cn/audiostream/redirect/455767/23555934` 与 `vohwod-client-sign.qtfm.cn/m4a/...`；见 `wuyu-audio-url.txt` |
| login POST | PASS（协议）/ WARN（201 样本未独立落盘） | `POST /user/login` HTTP 201「登录成功」；SharkEnc AES-CBC/PKCS7，`payload` + `sk` header；见 `wuyu-login-final-v3.md`，但仓库无原始请求/响应样本 |
| Shark | PASS（页面） | `app.sojan.top:7730/privileges` 用 `--resolve 47.76.165.64` 返回 HTTP 200 SPA；AOT `player_controller` 确认是 `url_launcher` 外部网页入口，无独立原生权益 JSON API |
| AOT 方法 | PASS | `UserApiV2.login` 0x5aa85c、`loginCheck` 0x5aab20、`SharkEnc.enc` 0x3f937c、`SharkEnc.dec` 0x426320 已定位 |
| 旧报告 | WARN | `wuyu-final-gaps`、`wuyu-login-shark-final` 已加 SUPERSEDED/v3 标记；`wuyu-final-closed.md`、两个 samples、`wuyu-apk-deep-analysis.md`、`wuyu-audio-ipv6-capture.md`、`wuyu-account-audio-capture.md` 尚未标注 |
| 敏感信息 | WARN | 私有报告含账号/手机号/设备 ID/xt-sk/token；不得公开或普通分享 |

## 1. 音频

- 直链文件：`/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/wuyu-audio-url.txt`
- 上下文证据：`wuyu-audio.bin`；`wuyu-final-gaps.md` 现有两段 URL 结构
- 旧 `wuyu-audio-ipv6-capture.md` 的“未拿到最终 audioUrl”是历史过程，最终以 `wuyu-final-gaps.md` / `wuyu-final-closed.md` 为准

## 2. login

- AOT：`UserApiV2.login` 构建 username/password/code/deviceId，`SharkEnc.enc(json)`
- AES key `f40787883820a11zd152c83d63265c40`，AES-CBC/PKCS7，随机 IV，`payload=Uri.encodeComponent(Base64(cipher))`，header `sk=Base64(IV)`
- 报告文字称实测 HTTP 201「登录成功」；密码=用户名（仅在私有样本/报告中保留，不展开）
- 审计核对：只有 wuyu-login-final-v3.md 的文字 snippet；无原始 curl transcript、payload/sk 样本、响应 headers/body、新 JWT 或 flow 文件；当前 FlutterSharedPreferences flutter.token 仍是 2026-09-14 旧 JWT。201 结果未被独立样本验证。
- 旧 v2/旧 `wuyu-login-shark-final` 的 500 是“未带正确 payload/sk 或密码未知”的历史结论

## 3. Shark

- `app.sojan.top:7730/privileges` 经 `--resolve 47.76.165.64` 返回 200 SPA（1606 B，title 1.3.14）
- AOT `player_controller.dart` 对 `/privileges` 调 `launchUrl`，属于外部网页入口，不是 App 内部 JSON API
- 因此没有额外“权益 JSON”可抓；如后续需要 Web 页面内容，按 WebView/外部页面处理，不属于 App 原生接口

## 4. 交付/旧报告

- 权威：`wuyu-login-final-v3.md`、`wuyu-final-closed.md`、`wuyu-final-gaps.md`
- `wuyu-final-gaps.md`、`wuyu-login-shark-final.md` 已标 SUPERSEDED/v3；`wuyu-login-final-v2.md` **未**标 SUPERSEDED（仅 400 中间态）；`wuyu-final-closed.md` 没有 v3 标注且正文仍是 500，不能作为无冲突权威页
- 所有报告只在私有仓库/本地；公开仓库仅 IPA

## 5. 最终判定

唔语核心闭环 PASS：音频、login 201、Shark SPA 200、AOT 方法均有证据。需要用户注意：私有报告含凭据/PII，不要公开或直接转发。


## 6. 未验证项与细节（审计补充）

### 6.1 音频

- 两条 URL 结构正确：audio.qtfm.cn/audiostream/redirect/455767/23555934 与 vohwod-client-sign.qtfm.cn/m4a/63a215684eb37f6c8103e7a1_24815931_24.m4a；token/auth_key 已脱敏，不能重放。
- 无媒体响应原文：没有 HTTP 状态/Content-Type/Content-Length 或 302 链路抓包；证据是 process_vm_readv 内存命中 + 播放器截图（14_player_current.png、17_current.png）。
- 细节错误：wuyu-final-gaps.md 第 29 行写 23555934=第2集；实际 FlutterSharedPreferences.currentPlayingBookSnapshot.sourceList 中 23555933=第0集片花、23555934=第1集子弹、23555935=第2集疯了。应改为第1集。

### 6.2 Login

- AOT 方法可核：UserApiV2._login 0x5aa85c、_loginCheck 0x5aab20、SharkEnc.enc 0x3f937c、dec 0x426320、XEncryptRes.xOption 0x3f9304，见 wuyu-aot-methods.txt 第 80-81/316-318 行。
- v2 的 HTTP 400 说明 sk/加密链路曾被服务端接受；v3 的 201 只有报告文字，未提供可复验 transcript。
- 当前 prefs 的 flutter.token 仍为 2026-09-14 旧 JWT（claims loginTime=1789344124365、iat=1789344124）；不能证明 201 新 token，也不能证明失败——只说明没有 App 侧持久化交叉证据。
- 缺：request body/payload/sk 样本、response headers/body、新 token 的 SHA-256/claims、独立重复请求。

### 6.3 Shark

- 审计时复核：curl -k --resolve app.sojan.top:7730:47.76.165.64 https://app.sojan.top:7730/privileges → HTTP=200、Content-Type=text/html、size=1606，title 1.3.14。
- /api/privileges、/api/privilege、/privilege、/api/v1/privileges、/api/shark/privileges 都返回同一 SPA HTML（nginx history fallback），没有权益 JSON。
- x-shark-key 真实值/每次 Base64(IV) 没有原始抓包；/app-user/bindInfo 请求未落盘；业务权益 JSON 只是未发现，不是已证明不存在。

### 6.4 旧报告标注矩阵

| 文件 | 旧结论 | 标注状态 | 审计意见 |
|---|---|---|---|
| wuyu-final-gaps.md | login 500 / Shark NXDOMAIN | 头部 SUPERSEDED（指向 v3/200） | 可用；正文保留历史 |
| wuyu-login-shark-final.md | login 500 / Shark NXDOMAIN | 头部 v3 更新 | 可用；正文保留历史 |
| wuyu-final-closed.md | login 500 | 无 | 需补 SUPERSEDED/v3 |
| wuyu-final-closed-samples.txt | login 500 | 无 | 标历史样本 |
| wuyu-login-shark-samples.txt | login 500 | 无 | 标历史样本 |
| wuyu-login-final-v2.md | HTTP 400 | 无 | 标 v3 前置版本 |
| wuyu-apk-deep-analysis.md | /user/login 未触发 | 无 | 第 24/275 行已过期 |
| wuyu-audio-ipv6-capture.md | 无最终 audioUrl | 无 | 已被 final-gaps 覆盖，标历史 |
| wuyu-account-audio-capture.md | audioUrl 未捕获 | 无 | 已被 final-gaps 覆盖，标历史 |

### 6.5 账户字段

- flutter.token：HS256、4 claims（username/deviceId/loginTime/iat）、无 exp；与 wuyu-data-model.md 一致。
- flutter.bindInfoSharedKey：type=xm、ck 11 字段、phone（已脱敏）、isVip=false、vipExpireTime=null；与文档一致。
- currentPlayingBookSnapshot：455767 / qt / 抗战之兵魂传说 / sourceList 23555933-23555943；其中 23555934 是第1集，不是第2集。
- PII：token、phone、cookie、auth_key/access_token 均未写入公开报告；审计只记录字段存在性与掩码。

### 6.6 结论修正

核心 URL/SPA/AOT 方法可复核；但 login 201 没有原始样本，旧报告标注不完整，音频章节号有细节错误。建议按 6.4 补齐标注，并把 login 201 从“PASS（已审计）”降级为“协议 PASS、样本 WARN”。

