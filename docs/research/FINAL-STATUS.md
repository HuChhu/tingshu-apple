# 听书三款逆向最终状态索引

> 本文件是唯一权威状态页。旧报告若与此冲突，以本页及 `final-acceptance-v3.md` 为准。
> 日期：2026-11-30

## 飞鸟 2.2612：完成

- 主 DEX：`feiniao-main.dex` 7,951,152 B，SHA-256 `2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a`
- 修复 DEX：`feiniao-main-fixed.dex`，SHA-256 `e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d`
- 类/方法：6,772 类 / 44,445 方法
- 用户数据：`feiniao-sysuser-plain.json`、`feiniao-infoac-plain.json`，各 56 字段，AesUtil `AES/CBC/PKCS5Padding` / iv `8888833388888888` / key `(feiYunApp12)1*!`

权威报告：`feiniao-dex-ptrace.md`、`feiniao-aesutil-final.md`

## 摸鱼 1.29：完成

- `moyu-jni-harness-plain/`：147 个 JSON，147/147 `json.loads` 通过（125 dict + 22 list）
- `moyu-jni-harness-plain-all.json`：147 条汇总
- 方法：ptrace 注入真实 `com.crawler.listener` 进程，直接调用 libmediacore `0x5a0bc`，`NewStringUTF` 传入 Base64 `data`
- 说明：`0x43480` 是错误消息构造，不是 KDF；旧报告里的 `0x43480 XOR-ARX` 结论已作废

权威报告：`moyu-ptrace-inject-final.md`、`moyu-jni-harness-final.md`（task-68 版）

## 唔语 1.3.14：完成

- 音频：`audio.qtfm.cn/audiostream/redirect/455767/23555934`、`vohwod-client-sign.qtfm.cn/m4a/...`
- login：`POST /user/login` HTTP 201 `登录成功`；AES-CBC/PKCS7，`payload` + `sk` header；账号/密码值按凭据处理（见私有 `wuyu-login-final-v3.md`）
- Shark：`app.sojan.top:7730/privileges` 经 `--resolve 47.76.165.64` 返回 HTTP 200 SPA；AOT 证明它是 `url_launcher` 外部网页入口，不存在独立原生权益 JSON API

权威报告：`wuyu-login-final-v3.md`（login）、`wuyu-final-closed.md`（音频）、`wuyu-login-shark-final.md`（Shark）；`wuyu-final-gaps.md` 仅历史快照

## 旧报告归档提示

以下旧报告保留作过程证据，结论已过期，不应作为当前状态：
`final-acceptance.md`、`moyu-apk-deep-analysis.md` 的未完成段、`moyu-response-deep.md`、`moyu-response-closed.md`、`moyu-kdf-final.md`、`moyu-plugin-decrypt-final.md`、`moyu-actual-kdf-final.md`、`moyu-xor-arx-final.md`、`feiniao-vmp-final.md`、`feiniao-vmp-closed.md`、`feiniao-dex-final.md`、`feiniao-sysuser-key-clues.md`、`wuyu-final-gaps.md`、`wuyu-login-shark-final.md`。

## 仓库

- 私有：`/root/workspace/tingshu-apple`，最新提交 `59381ee` + 本页提交
- 公开：`HuChhu/tingshu-apple` 仅 `ipa/我的听书-unsigned-v1.5.42.ipa`，工作树 clean
