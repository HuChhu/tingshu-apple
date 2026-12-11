# 三款听书逆向最终验收（v2）

> **SUPERSEDED（历史快照）**：旧验收（2/3）；已被 `final-acceptance-v3.md` 取代。

> 日期：2026-11-30
> 范围：飞鸟 2.2612 / 摸鱼 1.29 / 唔语 1.3.14

## 通过项

### 飞鸟听书：完全通过
- `feiniao-main.dex` 7,951,152 B，SHA-256 `2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a`
- `feiniao-main-fixed.dex` SHA-256 `e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d`
- `feiniao-full-classes.txt` 6,772 行；`feiniao-full-methods.txt` 44,445 行
- `feiniao-sysuser-plain.json` / `feiniao-infoac-plain.json` 各 56 字段，round-trip True

### 摸鱼听书：完全通过
- `moyu-jni-harness-plain/` 147 个 JSON，147/147 `json.loads` 通过（125 dict + 22 list）
- `moyu-jni-harness-plain-all.json` 147 条汇总
- plugin `0000.json` 与 task-58 `plain-plugin.json` 语义一致；check-update `0003.json` 与 `plain-check-update.json` 语义一致
- 方法：ptrace 注入真实 App 进程，直接调用 libmediacore `0x5a0bc`；147/147 全部落盘

### 唔语：部分通过
- 音频直链已拿到（`audio.qtfm.cn` / `vohwod-client-sign.qtfm.cn`）
- `app.sojan.top:7730/privileges` 用 `--resolve 47.76.165.64` 返回 HTTP 200 SPA
- `/user/login`、`/user/loginCheck` 仍 HTTP 500；真实 `x-shark-key` 与权益 API 未取得

## 公开仓库
- `HuChhu/tingshu-apple` 仅 IPA；tree 仅 `ipa/我的听书-unsigned-v1.5.42.ipa`
- 所有逆向报告/明文/脚本只在私有仓库与本地

## 结论
- 飞鸟：通过
- 摸鱼：通过（147/147 明文）
- 唔语：音频/Shark 域名通过，login 与 Shark 权益 API 未闭环
