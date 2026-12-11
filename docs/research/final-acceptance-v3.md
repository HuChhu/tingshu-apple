# 三款听书逆向最终验收（v3）

> 日期：2026-11-30
> 范围：飞鸟 2.2612 / 摸鱼 1.29 / 唔语 1.3.14

## 飞鸟听书：通过
- `feiniao-main.dex`：7,951,152 B，SHA-256 `2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a`
- `feiniao-main-fixed.dex`：SHA-256 `e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d`
- `feiniao-full-classes.txt` 6,772 行；`feiniao-full-methods.txt` 44,445 行
- `feiniao-sysuser-plain.json` / `feiniao-infoac-plain.json` 各 56 字段，round-trip True

## 摸鱼听书：通过
- `moyu-jni-harness-plain/` 147 个 JSON；147/147 `json.loads` 通过（125 dict + 22 list）
- `moyu-jni-harness-plain-all.json` 147 条汇总
- `0000.json` 与 plugin、`0003.json` 与 check-update 语义一致
- 方法：ptrace 注入真实 App 进程，直接调用 libmediacore `0x5a0bc`

## 唔语：通过
- 音频直链：`audio.qtfm.cn` 重定向 + `vohwod-client-sign.qtfm.cn/m4a/...`
- login POST：HTTP 201 `登录成功`；SharkEnc AES-CBC/PKCS7，`payload` + `sk` 头；账号/密码值按凭据处理（见私有 `wuyu-login-final-v3.md`）
- Shark：`app.sojan.top:7730/privileges` 经 `--resolve 47.76.165.64` 返回 HTTP 200 SPA；AOT 证实该 URL 是 `url_launcher` 外部网页入口，没有独立原生权益 JSON API

## 公开仓库
- `HuChhu/tingshu-apple` 仅 `ipa/我的听书-unsigned-v1.5.42.ipa`
- 所有报告/明文/脚本只在私有仓库与本地

## 结论
**三款全部完成：飞鸟 / 摸鱼 / 唔语均通过。**