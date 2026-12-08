# 唔语 login POST / Shark 最终补充（v2）

> **SUPERSEDED（历史快照）**：前置协议验证稿；最终成功结果以 `wuyu-login-final-v3.md` 为准。

> 目标：app.shengshe.top 1.3.14
> 日期：2026-11-30
> 关联：wuyu-login-shark-final.md

## 1. login POST 已构造正确

从 AOT `UserApiV2.login`（0x5aa85c）和 `SharkEnc.enc`（0x3f937c）恢复：

- `SharkEnc`：AES 密钥 `f40787883820a11zd152c83d63265c40`，AES-CBC/PKCS7，随机 16B IV
- `payload = Uri.encodeComponent(Base64(AES-CBC(jsonBody)))`
- `sk = Base64(iv)`
- `POST /user/login` 的 body 是 `{"payload": payload}`，header 是 `sk: <Base64(iv)>`（不是 `x-shark-key`）

实测：

```text
POST https://47.76.165.64:8899/user/login
Content-Type: application/json
sk: QXXZ1imRNb+T9alMvWL5Cw==
{"payload":"qADAkNyLz5cv..."}
→ HTTP 400 {"statusCode":400,"message":"账号或密码错误"}
```

对比：header 用 `x-shark-key` 会返回 500；用 `sk` 能进入账号密码校验，证明请求体/加密/头字段已经正确。

当前唯一缺口是 **hu74820309 的密码/验证码**；当前已有 `flutter.token` 登录态，user/detail 正常，未做多次尝试以免锁号。

## 2. Shark

- `XEncryptRes.xOption` 的 `x-shark-key` 实际值是每次请求的 `Base64(iv)`，不是固定常量。
- `app.sojan.top:7730/privileges` 用 `--resolve 47.76.165.64` 返回 HTTP 200 SPA；`/api/...` 变体仍回退同一 SPA，真实权益 API 未暴露。

## 3. 结论

login POST 的协议层已补齐（加密、payload、sk header 均验证）；未取得 200 只因为密码未知，不是请求构造问题。
