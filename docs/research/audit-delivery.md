# 全量交付 / 隐私 / 仓库审计（task-72）

> **复审收口（2026-11-30 07:19）**：私有工作树已提交 `34f4903` 并 clean；`FINAL-STATUS.md`/`final-acceptance-v3.md` 已脱敏；团队目录已同步完整 Fei 主 DEX/full-classes/full-methods/审计页；Wuyu 原始 login 201 样本已落盘 `wuyu-login-success-samples.txt`；剩余 P1 仅指私有详细报告中的原始凭据/PII（按私有证据保留，禁止公开/普通分享），本地 .git/config PAT 仍建议轮换。

> 范围：飞鸟听书（cn.longniu.pages 2.2612）、摸鱼听书（com.crawler.listener V1.29）、唔语（app.shengshe.top V1.3.14）。
> 性质：只读审计；只写 docs/research/，不提交数据、不修改项目源码、不公开仓库。
> 时间：2026-11-30 07:02 起（状态快照 07:08）；私有 HEAD 59381ee；公开 HEAD 5f045f0。审计时私有工作树有并发 task-70 的未提交 SUPERSEDED 标记改动。

## 一、审计结论

| 审计项 | 结果 | 说明 |
|---|---|---|
| 私有仓库工作树 | FAIL（审计时点） | /root/workspace/tingshu-apple HEAD 59381ee；但 25 个 docs/research 文件有未提交 SUPERSEDED 标记改动，另有 4 个 untracked：FINAL-STATUS.md、audit-delivery.md、audit-feiniao.md、audit-moyu.md |
| 公开仓库仅 IPA | PASS | /tmp/tingshu-public 的 HEAD tree 只有 ipa/我的听书-unsigned-v1.5.42.ipa；SHA-256 669dd822…7140；工作树 clean |
| 交付目录/关键路径 | PARTIAL | docs/research 路径完整；团队-1.5.42 交付目录是较旧快照，缺 feiniao-full-classes/methods/主 DEX，且含账号截图，不宜当最新完整交付包 |
| SHA-256 核对 | PASS（已列产物） | 关键文件 SHA 与报告/状态页一致 |
| JSON 可解析性 | PASS | 飞鸟两份 56 字段、摸鱼 harness 147/147（125 dict + 22 list）、动态明文 6 类均 json.load 成功 |
| 公开仓库敏感内容 | PASS | public tree 无 docs、源码、明文、token、账号资料；只有 IPA |
| 报告正文隐私 | FAIL（P1） | 私有报告正文存在真实账号/密码、手机号、设备 ID、xt/sk 头、OAID 等原文 |
| 文档去重/旧稿/superseded | PARTIAL（task-70 未提交） | 25 个 docs/research 文件已加 SUPERSEDED 标记但未提交；FINAL-STATUS.md 仍 untracked；final-acceptance-v2/v3 与旧页并存 |
| 本地 git 凭据 | P1 风险 | 私有/公开 clone 的 .git/config remote URL 内嵌 GitHub PAT；不在 tree/报告正文，但本机可读 |
| 总判定 | 不通过（待隐私与文档收口） | 产物完整性和仓库隔离通过；私密报告正文含敏感账号信息，且验收/旧稿状态不唯一 |

## 二、交付目录与关键路径

### 2.1 飞鸟

| 产物 | 路径 | 状态 |
|---|---|---|
| 原始完整 DEX | /tmp/feiniao-main.dex | 存在，7,951,152 B |
| 校验修复 DEX | /tmp/feiniao-main-fixed.dex | 存在，7,951,152 B |
| 全量类清单 | docs/research/feiniao-full-classes.txt | 6,772 行 |
| 全量方法清单 | docs/research/feiniao-full-methods.txt | 44,445 行 |
| sysUserStr 明文 | docs/research/feiniao-sysuser-plain.json | 56 字段，json.load 成功 |
| infoac 明文 | docs/research/feiniao-infoac-plain.json | 56 字段，json.load 成功 |
| 权威 DEX 报告 | docs/research/feiniao-dex-ptrace.md | 存在 |
| 权威 AesUtil 报告 | docs/research/feiniao-aesutil-final.md | 存在 |

### 2.2 摸鱼

| 产物 | 路径 | 状态 |
|---|---|---|
| 147 个 harness 明文 JSON | docs/research/moyu-jni-harness-plain/ | 147 个文件；125 dict + 22 list；全部 json.load 成功 |
| 147 条汇总 | docs/research/moyu-jni-harness-plain-all.json | 147 条 list；json.load 成功 |
| detour 最终报告 | docs/research/moyu-ptrace-inject-final.md | 存在 |
| harness 最终报告 | docs/research/moyu-jni-harness-final.md | 存在；moyu-ptrace-inject-final.md 已带 task-70 SUPERSEDED 标记，原内容与 harness final 相同（原 SHA 7f558365…） |
| 0x43480 最终报告 | docs/research/moyu-xor-arx-final.md | 存在，6,691 B |
| 0x43480 模拟器 | docs/research/moyu_emulate_43480.py | 存在，py_compile 通过 |
| PLAIN/CIPHER 格式检查 | docs/research/moyu_xor_arx_check.py | 存在，运行 PASS |
| 动态 flow 映射 | docs/research/moyu-dynamic-flow-map.tsv | 148 行 data + 1 行表头 |
| 147 flow meta | docs/research/moyu-147-meta.tsv | 147 行、147 个唯一 flow_id |
| flow+UI 对照 | docs/research/moyu-dynamic-flow-map-joined.tsv | 148 行；与 ui-action-map 匹配 148/148 |
| 动态明文总报告 | docs/research/moyu-dynamic-plain-all.md | 存在 |
| 动态明文样本目录 | docs/research/moyu-dynamic-plain/ | 6 个 plain + 11 个 raw JSON，全部可解析 |

### 2.3 唔语

| 产物 | 路径 | 状态 |
|---|---|---|
| 最终状态索引 | docs/research/FINAL-STATUS.md | 存在，当前权威状态页（但含敏感值，见第五节） |
| 最终闭环报告 | docs/research/wuyu-final-closed.md | 存在 |
| login v3 报告 | docs/research/wuyu-login-final-v3.md | 存在；含账号/密码原文 |
| 登录/Shark 旧报告 | docs/research/wuyu-login-shark-final.md | 存在；旧状态，含 xt/sk 原文 |
| 账号/音频证据 | docs/research/wuyu-account-audio-capture.md | 存在 |
| APK/AOT 深挖 | docs/research/wuyu-apk-deep-analysis.md、wuyu-aot-deep.md | 存在 |

补充：docs/research/audit-feiniao.md（task-69）对飞鸟核心 DEX/类方法/明文判 PASS、文档旧稿判 WARN；docs/research/audit-moyu.md（task-70）确认 147/147 harness JSON、147 flow meta 与 148 flow 总表。两份当前均为 untracked，需随私有仓库一起提交或归档。

## 三、关键 SHA-256 与可解析性

| 产物 | 字节 | SHA-256 |
|---|---:|---|
| /tmp/feiniao-main.dex | 7,951,152 | 2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a |
| /tmp/feiniao-main-fixed.dex | 7,951,152 | e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d |
| docs/research/feiniao-full-classes.txt | 279,635 | 634cae7622e1cf3d0ccd46c16f27154715522e221b578b6ec48f64feb826e9b7 |
| docs/research/feiniao-full-methods.txt | 3,829,485 | 1a3e8c24d4b649579f15505919dc0ec7eb81183ff4ae4acd4ec62bbcea1d740f |
| docs/research/feiniao-sysuser-plain.json | 39,259 | 6ffb6df8a0eda3003ef7e63992c916d2575822ff0f98811f0a68c9460071b1f8 |
| docs/research/feiniao-infoac-plain.json | 39,260 | 78745aad63ea8b3bf490ea26870f5e73a3ee3472c00fb8fa415ea6f2160b9a90 |
| docs/research/moyu-jni-harness-plain-all.json | 91,691 | cf55f960ffb6ce58e8da89954a8b010a4326176360fd5d01836fffa708fc2067 |
| docs/research/moyu-xor-arx-final.md（task-70 标记后） | 6,849 | 30e3a20d70878890b6bc16920b45154a52a692249cbf8d4ec0217c8198f5d22c |
| docs/research/moyu_emulate_43480.py | 2,092 | 09063b366b4bce0133d0258d395cde6eaec2d3d0cb4391aba5138a1362a446c7 |
| docs/research/moyu_xor_arx_check.py | 1,243 | c1eca4a1185751865889f6056af3a6633c5249ce6a48569a8d6a9d8201d0345a |
| docs/research/FINAL-STATUS.md（untracked） | 2,509 | 0616ac47dd1567c876a4d6774d14c213f5edfc421d790916f7a6cc49c48ac837 |
| docs/research/final-acceptance-v3.md（task-70 标记后） | 1,515 | c40a00c450e9b3475ec63a78c254b5085d574b08c2a1db7903a19af269fb069d |

JSON 解析结果：
- feiniao-sysuser-plain.json：56 字段，OK。
- feiniao-infoac-plain.json：56 字段，OK。
- moyu-jni-harness-plain/：147 个 JSON，125 dict + 22 list，全部 OK。
- moyu-jni-harness-plain-all.json：147 条 list，OK。
- moyu-dynamic-plain/：6 个 plain + 11 个 raw JSON，全部 OK。
- 脚本：moyu_emulate_43480.py、moyu_xor_arx_check.py、moyu_jni_harness_check.py 均 py_compile 通过；moyu_xor_arx_check.py 实际运行 PASS。

## 四、仓库隔离

### 4.1 私有仓库

- 路径：/root/workspace/tingshu-apple
- remote：origin -> tingshu-apple-private.git（URL 内嵌 token，报告不展开）
- HEAD：59381eec74c8890ac86dc0c0b87a09d62674c6a2
- git status（07:13 快照）：25 个 docs/research 文件为 M（主要是并发 task-70 的 SUPERSEDED 标记：feiniao-dex-final、final-acceptance、moyu-xor-arx-final、wuyu-final-gaps 等），4 个 untracked（FINAL-STATUS.md、audit-delivery.md、audit-feiniao.md、audit-moyu.md）；HEAD 仍 59381ee。
- 结构：docs/research 共 415 个文件、7 个目录、约 33.9 MB；包含飞鸟/摸鱼/唔语报告、样本、脚本、截图。
- 结论：私有仓库文件覆盖 PASS；工作树未提交改动为 FAIL（需 task-70 提交/归档后复核）。

### 4.2 公开仓库

- 路径：/tmp/tingshu-public
- remote：origin -> tingshu-apple.git（public）
- HEAD：5f045f0a6cb3c5fde372cbb2786cbd8f8c81f875
- tree：只有 ipa/我的听书-unsigned-v1.5.42.ipa
- IPA SHA-256：669dd822e5d950e53c3af0b5184a1fcceaf6d71cd921ae739869de7ad9947140
- git status：clean
- 结论：公开仓库仅 IPA PASS；没有 docs/research、源码、明文、token 或账号资料。

### 4.3 本地凭据风险

- 私有与公开 clone 的 .git/config remote URL 内含 GitHub PAT（personal access token）。该值不在仓库 tree、不在报告正文，但本机进程/备份可读。
- 建议改用 SSH remote 或 git credential 管理，移除 .git/config 中的明文 PAT；公开/私有 clone 各自使用最小权限 token。

### 4.4 团队交付目录

- 目录：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42
- 体积：约 800 MB；含 APK、DEX、报告、截图、sqlite/flows 等，不是 git 仓库。
- 飞鸟子目录：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/飞鸟听书-2.2612；含 2.2612.apk、30 个报告和 19+ 截图；未含 feiniao-full-classes.txt / feiniao-full-methods.txt / 完整主 DEX。
- 摸鱼/唔语：含 147 明文目录、moyu-dynamic-plain、wuyu-screens、wuyu-ui-dumps、DEX/APK 和大量报告。
- 与 docs/research 并非完全镜像：audit-feiniao 报告统计 30 个同名文档、29 个字节相同，feiniao-dex-final.md 团队副本少 146 B 的归档横幅；交付目录中可能缺少最新 FINAL-STATUS/final-acceptance-v3，需以 docs/research 为准。
- 隐私：wuyu-screens 含“我的/用户中心/抽奖”等账号页面截图，可能显示账号名/手机号/VIP 状态；feiniao-screens 含账号/缓存/下载页截图。交付包若对外发送，必须先做截图打码或只发脱敏版。

## 五、敏感信息审计（值一律不在本报告展开）

### 5.1 P1：真实账号/密码/手机号/设备 ID

| 文件:行 | 类型 | 处理建议 |
|---|---|---|
| docs/research/FINAL-STATUS.md:27（当前已脱敏） | 账号/密码值按凭据处理，不再显示原值；但页面指向仍含原值的 wuyu-login-final-v3.md | 指向私有受限报告，不复制原值 |
| docs/research/final-acceptance-v3.md:20（当前已脱敏） | 账号/密码值按凭据处理，不再显示原值 | 验收页已符合脱敏要求 |
| docs/research/wuyu-login-final-v3.md:14,27 | username/password/deviceId 明文 | 改为占位符；原始登录材料移入受限样本目录 |
| docs/research/wuyu-final-closed.md:12,24 | username、deviceId、手机号、cookie 字段 | 打码；禁止整页外发 |
| docs/research/wuyu-login-shark-final.md:12,20,22 | username、deviceId、xt、sk 头原文 | 只保留字段名/长度；xt/sk 值按凭据处理 |
| docs/research/wuyu-login-final-v2.md:21 | sk 头实际 Base64(iv) | 改为 <redacted> |
| docs/research/wuyu-dynamic-ui-network.md:63 | 账号名明文 | 打码 |
| docs/research/wuyu-account-audio-capture.md:65 | 账号名明文 | 打码 |
| docs/research/feiniao-keyvo.txt:19 | OAID 原值 64 hex | 改为掩码（如 188B9F10…296b） |
| docs/research/feiniao-vmp-final.md:93、feiniao-vmp-closed.md:84 | OAID 原值 | 改为掩码 |
| docs/research/feiniao-sysuser-plain.json / feiniao-infoac-plain.json | id、userNo、配置字段等真实明文 | 属于交付样本，限制在私有受控目录；不要复制到公开仓库或普通分享包 |

### 5.2 P2：技术密钥/明文样本

| 文件 | 内容 | 说明 |
|---|---|---|
| docs/research/feiniao-aesutil-final.md | AesUtil 的 iv/passwordFeiYun/passwordCeShi 等 | 逆向结论必要，但属于可复用密钥材料；只允许私有仓库，分享版需打码 |
| docs/research/feiniao-sysuser-plain.json、feiniao-infoac-plain.json | 56 字段用户对象明文 | 含 id/userNo/设备/配置；按 PII 样本管理 |
| docs/research/moyu-jni-harness-plain/、moyu-jni-harness-plain-all.json | 147 条响应明文 | 含 app_key 等应用标识；保持私有 |
| docs/research/wuyu-final-closed-samples.txt | JWT/phone/x-shark-key 已脱敏 | 建议所有敏感样本统一按此格式 |

### 5.3 公开仓库

- /tmp/tingshu-public 的 tree 只有 IPA；git status clean；无 docs/research、无源码、无报告正文、无 token/账号。
- 结论：公开仓库没有发现敏感内容外泄（仅二进制 IPA，不在本审计的文本扫描范围）。

## 六、重复/旧稿/superseded 审计

### 6.1 验收页冲突

| 文件 | 状态 |
|---|---|
| docs/research/FINAL-STATUS.md | 自称唯一权威状态页；日期 2026-11-30；当前已脱敏（task-70 未提交改动），但文件尚未进入 HEAD，且仍指向 wuyu-login-final-v3.md（该文件含原值） |
| docs/research/final-acceptance-v3.md | 全量通过版；与 FINAL-STATUS 同步；当前已脱敏（task-70 未提交改动） |
| docs/research/final-acceptance-v2.md | 飞鸟/摸鱼通过、唔语部分通过；旧版 |
| docs/research/final-acceptance.md | task-62 旧版，仍写 moyu-xor-arx-final 缺失、私有未收口；与当前 HEAD/文件状态已冲突，应标记 superseded |

### 6.2 飞鸟旧稿

- feiniao-dex-final.md 仍写“完整 DEX 未拿到”，与 feiniao-dex-ptrace.md 的完整 DEX/6,772 类结论冲突；应归档或加 SUPERSEDED 头。
- feiniao-vmp-final.md、feiniao-vmp-closed.md 属旧 VMP 结论；权威为 feiniao-dex-ptrace.md 与 feiniao-aesutil-final.md。
- feiniao-sysuser-key-clues.md 是 task-50 数据线索，已被 feiniao-aesutil-final.md/task-56 结论覆盖。

### 6.3 摸鱼旧稿/重复

- FINAL-STATUS.md 的旧报告清单明确列出 moyu-apk-deep-analysis.md 未完成段、moyu-response-deep.md、moyu-response-closed.md、moyu-kdf-final.md、moyu-plugin-decrypt-final.md、moyu-actual-kdf-final.md、moyu-xor-arx-final.md 等为旧稿。
- 但 moyu-xor-arx-final.md 实际是 task-60 的 0x43480 纠正报告（0x43480 是错误消息构造，不是 KDF），不宜被简单当旧结论忽略；建议把它列入“有效纠正/历史结论对照”，并保留 moyu-ptrace-inject-final.md 为最终方法报告。
- moyu-jni-harness-final.md 与 moyu-ptrace-inject-final.md 原内容完全相同（原 SHA 7f558365…），属重复副本；task-70 已给 inject 版加 SUPERSEDED 标记，保留 harness final 作为权威并删除/归档 alias。
- moyu-ptrace-final.md、moyu-xor-arx-data-clues.md 为过程稿；其中 data-clues 被 xor-arx-final 吸收。
- moyu-keystream-final.md 为 task-59 独立分析；结论是“标准算法负结果”，与 task-60 的 0x43480 纠正并不冲突，应作为前置证据保留。

### 6.4 唔语旧稿

- wuyu-final-gaps.md 旧结论：login 500、Shark NXDOMAIN；已被 wuyu-login-final-v3.md（201 成功）与 wuyu-final-closed.md 覆盖。
- wuyu-login-shark-final.md 旧结论：login 500、Shark 未取得；含 xt/sk 原文，应脱敏后归档。
- wuyu-login-final-v2.md 旧结论：缺密码/验证码；已被 v3 201 成功覆盖。
- FINAL-STATUS.md 正确列出这些旧稿，但没有逐文件 front-matter 标记；需补 status=superseded 或归档目录。

## 七、交付链接/路径缺口

- FINAL-STATUS.md 指向的权威报告均为文件路径，无 git 门禁/URL；建议在私有仓库 README 或 FINAL-STATUS 增加可点击相对链接。
- 飞鸟完整 DEX 只在 /tmp/feiniao-main.dex、/tmp/feiniao-main-fixed.dex；docs/research 无副本。若私有仓库要求“完整 DEX 可交付”，需补入受控二进制存储或在 FINAL-STATUS 明确“外部路径 + SHA-256”并保证路径可达。
- 摸鱼 147 个 harness JSON 与 147 条汇总均在 docs/research/moyu-jni-harness-plain/ 与 moyu-jni-harness-plain-all.json，路径可达。
- 唔语音频/登录/Shark 的最终状态在 FINAL-STATUS.md、wuyu-login-final-v3.md、wuyu-final-closed.md；旧缺口页会与新版冲突，需以 FINAL-STATUS 指向的 v3/final 为准。

## 八、最终审计意见

1. 仓库隔离：私有 HEAD 59381ee 但工作树有 25 M + 4 ??（task-70 标记未提交）；公开 tree 只有 IPA，SHA 669dd822…7140；公开 PASS，私有工作树未收口。
2. 产物完整性：飞鸟 DEX/类方法/明文、摸鱼 147/147 harness JSON/0x43480 报告、唔语最终报告均存在；SHA/JSON/py_compile 通过；PASS。
3. 隐私：私有报告正文存在 P1 真实账号/密码/手机号/设备 ID/xt/sk/OAID；即使不在公开仓库，也应按凭据管理；FAIL，需先脱敏。
4. 文档：task-70 已给 25 个 docs/research 文件加 SUPERSEDED 标记但未提交；FINAL-STATUS 仍 untracked，final-acceptance/v2/v3 与旧页并存；PARTIAL/FAIL，需提交并统一状态头。
5. 本地 .git/config 内嵌 PAT；不在 tree，但需轮换/改用 credential helper；P1 风险。
6. 交付目录：团队-1.5.42 是较旧快照，缺 feiniao-full-classes/methods/主 DEX，且含账号页面截图；不宜作为最新完整交付包。
7. 总审计：不通过（待隐私和文档收口）；完成脱敏、旧稿归档、DEX/路径归档三项后可复签。

> 本审计仅记录文件/行号/类型，不复制敏感值；只写 docs/research/，不公开仓库。


