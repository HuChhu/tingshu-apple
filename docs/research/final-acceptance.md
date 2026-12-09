# 三款听书逆向交付总验收（task-62）

> **SUPERSEDED（历史快照）**：旧验收（有条件通过）；已被 `final-acceptance-v3.md` 取代。

> 目标：飞鸟听书 cn.longniu.pages 2.2612、摸鱼听书 com.crawler.listener V1.29、唔语 app.shengshe.top V1.3.14。
> 方法：只读核对工作区文件、SHA-256、JSON 可解析性、私有/公开仓库状态。
> 时间：2026-11-29 23:55–00:10（Asia/Shanghai）。只写 docs/research/，不公开仓库。

## 一、验收结论

| 验收项 | 结果 | 说明 |
|---|---|---|
| 飞鸟完整 DEX / AesUtil / sysUserStr / infoac | PASS（文件级） | 两个 DEX 文件、6,772 类清单、44,445 条方法行、两份 56 字段明文 JSON 均存在且可解析；SHA-256 与报告一致 |
| 飞鸟全量类方法 | PASS | feiniao-full-classes.txt 6,772 行；feiniao-full-methods.txt 44,445 行 |
| 摸鱼动态明文 / 147 条 flow 映射 | PASS（数据侧） | 148 行 flow map、11 个唯一端点、6 类 inner-json、2 条 ptrace PLAIN/CIPHER 对、147/148 条 flow 映射均存在 |
| 摸鱼 0x43480 最终收口 | FAIL/未完成 | moyu-xor-arx-final.md 不存在；moyu-xor-arx-data-clues.md 只有 2.5KB 的初步核对，moyu_emulate_43480.py 未落盘 |
| 唔语 audio/login/Shark | PARTIAL | audio 有直链证据但 token 脱敏；login POST 未真实触发/返回 500；Shark 域名 NXDOMAIN，未拿到权益响应 |
| 私有仓库报告一致性 | FAIL（当前工作树） | 9 个文件未提交/未跟踪；moyu-ptrace-final.md 不在 HEAD；moyu-xor-arx-final.md 缺失 |
| 公开仓库仅 IPA | PASS | /tmp/tingshu-public 的 HEAD tree 只有 ipa/我的听书-unsigned-v1.5.42.ipa；SHA-256 669dd822…7140 |
| 路径 / SHA / JSON 可解析 | PASS（已列文件） | 关键产物 SHA-256 列表见第二节；飞鸟和摸鱼 6 类 plain JSON 全部 json.load 成功 |

**总判定：有条件验收。** 飞鸟产物、摸鱼动态数据、唔语已取得的静态/动态证据可以验收；摸鱼 0x43480 最终报告缺失、唔语 login/Shark 未闭环、私有仓库工作树未收口，三项使总验收不宜标记为完全通过。

## 二、关键产物路径与 SHA-256

| 产物 | 路径 | 字节 | SHA-256 |
|---|---|---:|---|
| 飞鸟原始完整 DEX | /tmp/feiniao-main.dex | 7,951,152 | 2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a |
| 飞鸟校验修复 DEX | /tmp/feiniao-main-fixed.dex | 7,951,152 | e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d |
| 飞鸟全量类清单 | docs/research/feiniao-full-classes.txt | 279,635 | 634cae7622e1cf3d0ccd46c16f27154715522e221b578b6ec48f64feb826e9b7 |
| 飞鸟全量方法 | docs/research/feiniao-full-methods.txt | 3,829,485 | 1a3e8c24d4b649579f15505919dc0ec7eb81183ff4ae4acd4ec62bbcea1d740f |
| 飞鸟 sysUserStr 明文 | docs/research/feiniao-sysuser-plain.json | 39,259 | 6ffb6df8a0eda3003ef7e63992c916d2575822ff0f98811f0a68c9460071b1f8 |
| 飞鸟 infoac 明文 | docs/research/feiniao-infoac-plain.json | 39,260 | 78745aad63ea8b3bf490ea26870f5e73a3ee3472c00fb8fa415ea6f2160b9a90 |
| 飞鸟 DEX ptrace 报告 | docs/research/feiniao-dex-ptrace.md | 6,826 | 8a335b140ee455a47127d2151c62f71c70c483a68398177645441092ca307638 |
| 飞鸟 AesUtil 最终报告 | docs/research/feiniao-aesutil-final.md | 6,517 | 13646d3ce8a1ece8d9114d7304ee7e709e45f997347a1e7813dab53ab2f19a36 |
| 摸鱼 ptrace PLAIN/CIPHER 对 | docs/research/moyu-ptrace-plain-samples.txt | 1,841 | af46e508829cfa6a02e267b21d4dd9676f129ff2912305146d8e2fa9fe04de62 |
| 摸鱼 flow 映射 | docs/research/moyu-dynamic-flow-map.tsv | 23,100 | a9640407b7a0f638d6ae44280e7b69df4412e36f45cae2b26ca4c5853fdc3982 |
| 摸鱼动态明文总报告 | docs/research/moyu-dynamic-plain-all.md | 7,386 | 23e93bd53a2ac4b5edf5a21a6ce3dee3b1bbb1461d55b4bd39b055efaff4a822 |
| 摸鱼 keystream 报告 | docs/research/moyu-keystream-final.md | 10,907 | 75f342518c00d4d8a441f20a2a5c026684fd6aee6ed96c06d1e72ad87d93ffc1 |
| 摸鱼 0x43480 数据线索 | docs/research/moyu-xor-arx-data-clues.md | 2,493 | 943bfe528845fc61ca0bc6b81deb400efb8494c8df1900ea241d679312fc4cd5 |
| 摸鱼 0x43480 最终报告 | docs/research/moyu-xor-arx-final.md | MISSING | — |
| 唔语最终缺口报告 | docs/research/wuyu-final-gaps.md | 5,155 | 865c373bb8fff9f84f73643a5d1874b2579dc9972d30c7868034db340a640357 |
| 唔语 APK 深度分析 | docs/research/wuyu-apk-deep-analysis.md | 29,517 | 7b03d2bb09d72474b7019b6d9773177f01a47ed398a7bb94e4a458d0bfb62d58 |
| 唔语 AOT 深挖 | docs/research/wuyu-aot-deep.md | 24,931 | 2a08726c4994d5f3924cda71c894ccd9694c1370dd104d4675a8a6c162122df6 |

## 三、飞鸟核验

### 3.1 DEX 与类方法

- /tmp/feiniao-main.dex：7,951,152 B，magic dex 037，class_defs 6,772；sha256 2b6ac891…1e8a。
- /tmp/feiniao-main-fixed.dex：7,951,152 B，校验修复副本；sha256 e9f3c73a…a846d；报告称 androguard 可解析 6,772 类。
- feiniao-full-classes.txt：6,772 行，与 DEX class_defs 数一致。
- feiniao-full-methods.txt：44,445 行；为 class->method 签名清单。
- 两个 DEX 目前在 /tmp，不在私有仓库工作树；报告中的“团队目录副本”未在 docs/research 找到，需在交付/归档时补路径或复制。

### 3.2 AesUtil / 明文

- feiniao-aesutil-final.md 明确：Algorithm=AES，AlgorithmProvider=AES/CBC/PKCS5Padding，iv=8888833388888888，passwordFeiYun=(feiYunApp12)1*!，passwordCeShi 初始/运行时值，passwordBeDiDi=(benDiApp123)1*!。
- feiniao-sysuser-plain.json：39,259 B，json.load 成功，56 字段。
- feiniao-infoac-plain.json：39,260 B，json.load 成功，56 字段。
- 报告中的明文哈希：sysUserStr 05c66d1e…5faf；infoac 696db9e9…4ba；与 task-56 数据侧一致。

### 3.3 文档一致性警告

- feiniao-dex-final.md（2.5KB，未跟踪）是 task-52 的中间稿，仍写“完整 DEX 未拿到”，与 feiniao-dex-ptrace.md 的完整 DEX 结论冲突；应移入 archive 或明确标记 superseded。
- feiniao-vmp-closed.md 顶部有 task-54 更新说明，但正文仍保留旧“未拿到完整 DEX”结论；最终验收应以 feiniao-dex-ptrace.md 为准。

## 四、摸鱼核验

### 4.1 动态明文/147 flow

- moyu-ptrace-plain-samples.txt：2 条完整 PLAIN/CIPHER 对（check-update、plugin），1,841 B；含 nonce 长度差 12 的完整样本。
- moyu-dynamic-flow-map.tsv：149 行 = 表头 + 148 条 flow；148 个唯一 flow_id，12 个唯一 URL；inner-json 122 条、outer-envelope 26 条。
- moyu-dynamic-plain-all.md：6 类 inner-json 明文（plugin、check-update、VIP、download-info、ad-params、device-status）；11 个唯一端点；148 条重复 flow。
- moyu-dynamic-plain/：6 个 plain JSON + 11 个 raw JSON，全部 json.load 成功。
- moyu-ptrace-final.md：2 条 ptrace 命中/明文的最终说明，但当前为未跟踪文件，未进入私有仓库 HEAD。

### 4.2 keystream/0x43480

- moyu-keystream-final.md：task-59 独立分析，判断 12B nonce + 等长流密文，标准 AES/ChaCha/Salsa/RC4 候选负结果。
- moyu-xor-arx-data-clues.md：task-60 数据侧初步核对，指出 0x43480 实际是错误消息构造路径（Unicorn 模拟输出“A 层加密被拒…（错误提示字符串）”），不是 key schedule；该文件仅 2,493 B，是未完成稿。
- moyu-xor-arx-final.md：**缺失**，task-60 主报告未产出，未能完成“0x43480 key schedule/轮函数/147 全量明文”验收。

## 五、唔语核验

| 子项 | 状态 | 证据 |
|---|---|---|
| 音频直链 | PASS（证据存在，URL token 脱敏） | wuyu-final-gaps.md 记录 audio.qtfm.cn 重定向入口 + vohwod-client-sign.qtfm.cn m4a 直链；两条均 process_vm_readv 实际命中 |
| 登录 POST | PARTIAL | UserController.login/UserApiV2.login 方法级已定位；真实 UI 登录未触发，测试 POST /user/login、/user/loginCheck 均返回 500；无有效请求体/成功响应 |
| Shark 权益 | PARTIAL/BLOCKED | SharkEnc.enc/dec 方法级与固定 key 已还原；x-shark-key、app.sojan.top:7730/privileges 存在；DNS NXDOMAIN，未发出有效请求 |
| 账号/书架/播放元数据 | PASS（证据） | wuyu-account-audio-capture.md：user/detail、getBookshelf、syncBookshelf、flower/gift、bp/rank 等接口抓到；SharkEnc key 解出 user/detail 字段 |
| 最终 audioUrl/playUrl | PASS（later report） | wuyu-final-gaps.md 已补 audio.qtfm.cn 重定向与 vohwod m4a 直链；token 脱敏，不作为可重放凭据 |

结论：唔语不是“全闭环”状态；audio 有实际证据，login 和 Shark 仍是明确缺口，验收应按 PARTIAL 记录，不应写成全部成功。

## 六、私有/公开仓库核验

### 6.1 私有仓库

- 工作树：/root/workspace/tingshu-apple
- origin remote：tingshu-apple-private.git（凭据不入报告）
- HEAD：757fd16cdf3c4bd7d1b6f7f25f95d72719b23029，“docs: 摸鱼动态明文/keystream/XOR-ARX 证据”
- 当前 git status 有 9 项未收口：
  - M docs/research/moyu-dynamic-plain-all.md（+7 行）
  - ?? docs/research/feiniao-dex-final.md
  - ?? docs/research/feiniao-jiagu-data-clues.md
  - ?? docs/research/moyu-kdf-final.md
  - ?? docs/research/moyu-ptrace-final.md
  - ?? docs/research/moyu-ptrace-plain-samples.txt
  - ?? docs/research/moyu-ui-action-map.tsv
  - ?? docs/research/moyu-ui-trigger-map.md
  - ?? docs/research/moyu-xor-arx-data-clues.md
- 关键缺口：moyu-ptrace-final.md 不在 HEAD；moyu-xor-arx-final.md 缺失；feiniao-dex-final.md 是未跟踪的旧稿。
- 结论：报告文件多数在私有工作区，但“所有报告在私有仓库”按 HEAD 严格核验为 FAIL；需要提交或明确归档后再签收。

### 6.2 公开仓库

- 独立 clone：/tmp/tingshu-public
- origin remote：tingshu-apple.git（public）
- HEAD：5f045f0a6cb3c5fde372cbb2786cbd8f8c81f875，“release: 我的听书 1.5.42 IPA”
- tree 仅：ipa/我的听书-unsigned-v1.5.42.ipa
- IPA SHA-256：669dd822e5d950e53c3af0b5184a1fcceaf6d71cd921ae739869de7ad9947140
- git status clean；无 README、无源码、无 docs/research、无其他文件。
- 结论：公开仓库“仅 IPA”PASS。

## 七、可复现校验命令

    cd /root/workspace/tingshu-apple
    sha256sum /tmp/feiniao-main.dex /tmp/feiniao-main-fixed.dex
    wc -l docs/research/feiniao-full-classes.txt docs/research/feiniao-full-methods.txt
    python3 -c "import json; [json.load(open(p)) for p in ['docs/research/feiniao-sysuser-plain.json','docs/research/feiniao-infoac-plain.json']]"
    python3 -c "import glob,json; [json.load(open(p)) for p in glob.glob('docs/research/moyu-dynamic-plain/*.json')]"
    wc -l docs/research/moyu-dynamic-flow-map.tsv
    cd /tmp/tingshu-public && git ls-tree -r --name-only HEAD && sha256sum ipa/*.ipa

## 八、总验收意见

1. 飞鸟：DEX/AesUtil/明文/类方法文件级通过；但 DEX 文件仍在 /tmp，未进私有仓库，旧稿 feiniao-dex-final.md 需归档或标记 superseded。
2. 摸鱼：动态 147 flow mapping、6 类 inner-json、2 条 ptrace 对通过；0x43480 最终报告缺失，task-60 不宜签收。
3. 唔语：audio 有实际证据；login/Shark 仍为 PARTIAL，需在验收单写明缺口。
4. 私有仓库：当前 9 项变更未收口，严格验收不通过；公开仓库仅 IPA 通过。
5. 最终状态：**有条件验收**。完成以下三项后可签“完全通过”：补齐 moyu-xor-arx-final.md/脚本与 0x43480 结论；提交/归档当前 9 项私有仓库变更；将飞鸟 DEX 或 DEX 归档路径补入私有仓库交付清单。

> 本文件只做总验收，不修改项目源码，不公开仓库。
