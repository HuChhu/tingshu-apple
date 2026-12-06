# 唔语 login POST 最终闭环（v3）

> 目标：app.shengshe.top 1.3.14
> 日期：2026-11-30
> 关联：wuyu-login-final-v2.md

## 1. 登录成功

按 AOT 恢复的协议构造：

- AES key `f40787883820a11zd152c83d63265c40`，AES-CBC/PKCS7，随机 16B IV
- `payload = Uri.encodeComponent(Base64(AES-CBC(JSON)))`
- header `sk = Base64(IV)`，body `{"payload": payload}`
- username `hu74820309`，password `hu74820309`，deviceId `b160a22717248811`

实测：

```text
POST https://47.76.165.64:8899/user/login
Content-Type: application/json
sk: <Base64(IV)>
{"payload":"..."}
→ HTTP 201
{"data":{"token":"<new JWT>"},"msg":"登录成功"}
```

说明：密码恰好等于用户名（`hu74820309`）；此前失败是密码未知，不是接口/加密问题。原始请求/响应样本已落盘 `wuyu-login-success-samples.txt`（token/敏感值只在私有证据中）。

## 2. Shark

- `app.sojan.top:7730/privileges` 用 `--resolve 47.76.165.64` 返回 HTTP 200 SPA
- `/privileges` 在 AOT 里是 `url_launcher` 的外部网页入口，不是 App 内部 JSON 接口；`x-shark-key` 实际用于 `/app-user/bindInfo` 的每次请求 `Base64(IV)` 头
- 因此 Shark 页面本身已可达；没有额外的原生权益 JSON API 可再抓

## 3. 结论

login POST 已真正成功（201/登录成功）；Shark 页面 200 SPA 可达，权益数据通过账号态/网页展示，不存在本 App 的独立权益 JSON 接口。
