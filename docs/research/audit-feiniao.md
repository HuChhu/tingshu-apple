# 飞鸟听书 2.2612 全量复核审计

> **复审收口（2026-11-30 07:16）**：P0 已执行——团队子目录 `feiniao-dex-final.md` 已同步归档横幅；`feiniao-vmp-final/vmp-closed/sysuser-key-clues/jiagu-data-clues` 已加 SUPERSEDED；`feiniao-mainhead-attempt.dex` 已移入 `archive/` 并附 INVALID 说明；UI 计数改为 19 正式 + 2 临时，data-inventory 已注明 2 个 DB 侧车差异。

> 任务：task-69（只读/只写审计报告）
> 目标：cn.longniu.pages 2.2612（versionCode 22612）
> 范围：docs/research 与团队交付目录 飞鸟听书-2.2612
> 原则：不修改 DEX、DB、JSON 或原始样本；本文件只记录审计事实、矛盾和建议

## 0. 审计结论

**核心数据与主 DEX 产物通过；交付文档与旧稿存在一致性问题；总判定为有条件通过。**

| 审计项 | 结果 | 说明 |
|---|---|---|
| 主 DEX 原始/修复文件 | PASS | 原始 7,951,152 B，SHA-256 2b6ac891...；修复副本 7,951,152 B，SHA-256 e9f3c73a...；均可与报告对应 |
| 6,772 类 / 44,445 方法 | PASS | 修复 DEX 解析得到 6,772 classes、44,445 defined methods；full-classes 6,772 行、full-methods 44,445 行且各自唯一 |
| 576 个 cn.ms.pages 类 | PASS | DEX 解析与 dex-ptrace 报告一致 |
| 插件 DEX 110 类 / 922 方法 / 180 字段 | PASS | 与 plugin-analysis、apk-deep-analysis、jiggu-native 一致 |
| AesUtil 参数与明文 | PASS | AES/CBC/PKCS5Padding；两密文均 round-trip True；两份 JSON 各 56 字段，字段集合相同，仅 3 个字段不同 |
| 交付文件完整性 | WARN | 30 个 docs/research 文档名在团队子目录均存在，29 个字节相同；feiniao-dex-final.md 团队副本少 146 B 的“已归档”横幅 |
| 旧稿/报告一致性 | WARN | vmp-final、vmp-closed、sysuser-key-clues、jiagu-data-clues 的旧结论仍与最终报告冲突，未统一标记 superseded |
| 无效中间产物 | WARN | feiniao-mainhead-attempt.dex 是同大小但不可解析的尝试文件，团队目录仍保留，容易被误用 |
| UI/数据计数 | WARN | UI 报告写 19 张截图，实际 21 个文件（多 2 个 tmp_home）；full-data.tar 1,466 文件 vs inventory 1,464 文件，差 2 个侧车文件 |

## 1. 审计方法与可复现命令

- 文件哈希：sha256sum / Python hashlib
- DEX 解析：androguard DEX 直接读取 feiniao-main-fixed.dex；另用 baksmali 全量导出计数
- JSON：json.load；字段集合、字段数、差异键
- 密文：AES.new(key, AES.MODE_CBC, iv)，PKCS5 unpad / pad round-trip
- 交付：对 docs/research 与 团队-1.5.42/飞鸟听书-2.2612 按 basename 比对大小/哈希；feiniao-full-data.tar 用 tar -tvf 统计

## 2. 核心文件与哈希

| 文件 | 大小 | SHA-256 | 审计 |
|---|---:|---|---|
| /tmp/feiniao-main.dex；团队同文件 | 7,951,152 | 2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a | PASS，原始 ptrace dump |
| /tmp/feiniao-main-fixed.dex；团队同文件 | 7,951,152 | e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d | PASS，checksum 修复后可解析 |
| feiniao-plugin/classes.dex；团队 feiniao-33.19out-classes.dex | 580,152 | 5e7b99e8d7060a96fe6ee84f530a0f247bf993d578e02c355eb6a207ee6fa294 | PASS，110 类插件 DEX |
| 团队 classes.dex / feiniao-jiagu-shell-classes.dex | 12,801,752 | e9d19de116820b4cd2171ac724986c879aff8ea77e13bf3b2549cc6e43863404 | PASS，Jiagu shell DEX |
| feiniao-mainhead-attempt.dex | 7,951,152 | 7342db3ec446edec047723387e55ce8e61d4a18f398ec961f2f14b7b092985e2 | FAIL（作为 DEX）：header 长度猜测文件，不可解析；只能作证据 |
| feiniao-full-classes.txt | 279,635 | — | PASS：6,772 行 / 6,772 唯一类名 |
| feiniao-full-methods.txt | 3,829,485 | — | PASS：44,445 行 / 44,445 唯一方法签名 |

补充：feiniao-main.dex 在 ART 内存中被 quickening 修改，原始 Adler32 与 header 值不一致；feiniao-main-fixed.dex 重新计算 signature/checksum 后才可被 androguard 正常解析。报告 feiniao-dex-ptrace.md 对此已有说明，审计确认。

## 3. 类/方法计数核对

- feiniao-main-fixed.dex：6,772 classes；44,445 defined methods；6,604 个类至少有一个定义方法；576 个类前缀为 Lcn/ms/pages/。
- DEX header：string_ids_size=52,474；method_ids_size=60,001。这里的 60,001 是 method ID 总数（包含外部引用/未定义方法），44,445 是 class_defs 中实际定义方法数；两个数字不矛盾，报告中应继续区分“method_ids”与“定义方法数”。
- feiniao-full-classes.txt：6,772 行，全部唯一；与 DEX 类数一致。
- feiniao-full-methods.txt：44,445 行，全部唯一；与 DEX 定义方法数一致。
- feiniao-plugin-analysis.md：110 类 / 922 定义方法 / 180 定义字段 / 5,191 字符串；与插件 DEX 实际解析一致（header method_ids_size=1592 为总 method ID 数，不是 922 定义方法）。
- feiniao-class-methods.txt：670 行、80 个 cn.ms.pages 类的旧快照；只应作为历史 80 类清单，不能替代 full-classes/full-methods 的 6,772/44,445 口径。
- feiniao-classes.txt / feiniao-methods.txt：111 / 923 行，分别是插件 110 类/922 方法加表头的附录，不是主 DEX 全量清单；建议在文件名或首行明确“插件”以免误读。

## 4. AesUtil 与明文核对

### 4.1 参数

| 字段 | 值 | 审计 |
|---|---|---|
| Algorithm | AES | PASS |
| AlgorithmProvider | AES/CBC/PKCS5Padding | PASS；不要与请求侧 AESUtils 的 AES/ECB/PKCS5Padding 混淆 |
| iv | 8888833388888888 | PASS；16 字节 UTF-8 |
| passwordFeiYun | (feiYunApp12)1*! | PASS；sysUserStr/infoac 的实际 AES key |
| passwordBeDiDi | (benDiApp123)1*! | 作为默认 key 候选记录；不是 sysUserStr 实际 key |
| passwordCeShi | 初始 beiYonglbeiYong1，本样本运行时 beiYong1beiYong1 | PASS；来自 SysUserVo.getBeiYong1()，不可写死 |
| charToByte | 0123456789ABCDEF | PASS；hexStringToBytes 使用 |

### 4.2 密文、明文、round-trip

| 样本 | 密文大小 | 密文 SHA-256 | 明文大小 | 明文 SHA-256 | round-trip |
|---|---:|---|---:|---|---|
| sysUserStr | 35,536 | 115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551 | 35,532 | 05c66d1e35c2154598b92365fa94c0a678128bf03f7a9a5f1ee5639da1cc5faf | True |
| infoac | 35,536 | 4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835 | 35,533 | 696db9e945813bafda86ae602662e3d652fcbc9691d3e4e325438e677fb364ba | True |

- 两份明文均 json.load 成功，均为 56 个字段，字段集合完全相同。
- 差异字段仅 beiYong3、beiYong5、stscTimeZong；与 feiniao-aesutil-final.md 一致。
- 两份 JSON 的字段名哈希均 77a08f9035e0f745a4babe511dfb2357cf505c997452a2e035a08633ec780177。
- 结论：AesUtil 参数、解密、重新加密均闭环；明文文件不是伪造。

## 5. 报告矛盾与旧稿

| 报告 | 状态 | 具体问题 |
|---|---|---|
| feiniao-dex-ptrace.md | 最终主 DEX 报告（PASS） | 内容与审计一致：7,951,152 B、6,772 类、576 个 cn.ms.pages 类 |
| feiniao-aesutil-final.md | 最终 AesUtil/明文报告（PASS） | 参数/哈希/56 字段/round-trip 与审计一致 |
| feiniao-dex-final.md（docs/research 版本） | 已归档（PASS） | 顶部有“已归档”横幅，说明结论以 dex-ptrace 为准 |
| feiniao-dex-final.md（团队子目录版本） | WARN | 缺“已归档”横幅，正文仍陈述“完整 DEX 不可得 / AesUtil 未恢复”，与最终报告冲突；团队副本 4,990 B vs docs 5,136 B |
| feiniao-vmp-final.md | 旧稿，WARN | 仍以“80 个 cn.ms.pages 类”“完整 DEX 未恢复”为主结论，未标 superseded；不应作为最终全量数据 |
| feiniao-vmp-closed.md | 部分过期，WARN | 顶部有 task-54 更新横幅，但正文仍写 80 类、未获得完整 DEX、AesUtil 未恢复；需标“仅历史”或重写结论 |
| feiniao-sysuser-key-clues.md | 旧稿，WARN | 结论仍称 AesUtil class_def 不在可读 DEX、明文未解出；task-56 已由 feiniao-aesutil-final.md 覆盖 |
| feiniao-jiagu-data-clues.md | 数据侧旧稿，WARN | 结论仍称 AesUtil class_def 不在可读 DEX；同时 jarLengthTemp=353,763 与当前 jar 265,272 B 的差异只在该文说明，容易与 jiggu-native 混淆 |
| feiniao-plugin-analysis.md | PASS | 110/922/180/5,191 与插件 DEX 实际一致；AesUtilBase64/Base3/3Des 分工说明正确 |
| feiniao-apk-deep-analysis.md | PASS（附注） | 插件 110/922、主 shell 4 类、自有 API 与网络报告一致；第 226 行“请求加密 AES/ECB”描述的是 AESUtils 请求侧，不是 response AesUtil 的 AES/CBC，引用时需保留这一区分 |
| feiniao-data-inventory.md | PASS（核心） | DB 表/行数、sysUserStr 35,536 B、33.19out.jar 265,272 B 与实测一致；仅 full-data.tar 文件计数差 2 |
| feiniao-data-model.md | PASS（核心） | KeyVo 32 / FileVo 12 / ZhuanJiVo 24 / SouSuoVo 6 与 inventory 一致；sysUserStr 写作“推断加密”属于最终解密前的旧表述，已被 aesutil-final 覆盖 |
| feiniao-network.md | PASS | 81.70.179.142、/sysUserAction/infoac、infoac data 35,536 B、酷我音频链路与报告一致 |
| feiniao-ui-map.md | WARN（轻微） | 第 3 行写“19 张截图”；feiniao-screens 实际 21 个文件，多出 tmp_home.png、tmp_home2.png 两个过程截图，建议明确“19 张正式 + 2 张临时” |
| feiniao-dex-index.txt | 历史索引 | 31 DEX 中没有主业务 DEX 的结论只适用于当时导出集；不是最终主 DEX 报告，引用时需注明历史 |

## 6. 交付目录与缺失检查

团队子目录：/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/飞鸟听书-2.2612

- 30 个 docs/research 中 feiniao-* 文档名均能在团队子目录找到；29 个哈希相同。
- 唯一文档差异：feiniao-dex-final.md 团队副本缺“已归档”横幅（见第 5 节）。
- 核心二进制/数据在团队子目录均有：
  - feiniao-main.dex、feiniao-main-fixed.dex（哈希同第 2 节）
  - feiniao-33.19out-classes.dex、plugin-classes.dex（同 5e7b...）
  - feiniao-jiagu-shell-classes.dex、classes.dex（同 e9d19...）
  - feiniao-mainhead-attempt.dex（无效，见第 2 节）
  - feiniao-main-dexregion-2mb.bin（2,097,152 B 证据）
  - feiniao-sysUserStr.bin、infoac.resp、infoac.json、sysUserStr.hex
  - feiniao-sysuser-plain.json、feiniao-infoac-plain.json
  - feiniao-full-classes.txt、feiniao-full-methods.txt
  - 33.19out.jar、feiniao-flows.flows、2.2612.apk
- feiniao-full-data.tar：344,625,664 B；tar 列表 1,466 files + 347 dirs = 1,813 entries。data-inventory.md 写 1,464 普通文件 + 347 目录；差异 2 个文件可能是 DB WAL/SHM 侧车，核心 DB 存在（DBHelper1.db、DBHelper2.db 均在 tar 列表中）。
- 未发现核心文件缺失；若按 docs/research 的 30 个报告清单核对，团队目录没有缺报告文件。

## 7. 未验证或仍有边界的字段

1. AesUtilBase64 的独立 iv（StubApp.getString2(0x757)）没有独立实测值；AesUtilBase64 默认使用 passwordBeDiDi，非 sysUserStr 路径。
2. passwordBeDiDi 作为默认 key 的记录值为 (benDiApp123)1*!；未用 sysUserStr/infoac 直接验证（它们用 passwordFeiYun），只作为代码字段值记录。
3. passwordCeShi 是运行时从 SysUserVo.getBeiYong1() 取得，本样本 beiYong1beiYong1；换账号/服务端用户对象会变化，不能写成固定常量。
4. jarLengthTemp=353,763 与当前 33.19out.jar 265,272 B、内部 classes.dex 580,152 B 不一致；jiagu-data-clues.md 已说明其更像服务端旧包元数据，但仍属未验证字段。
5. assets/.jgapp 的 16 字节 token 与 .jiagu/.jiagu.lock 的绑定关系仍未完全恢复（VMP 加载层）；不影响 DEX/AesUtil 结果，但影响“完整加固链”结论。
6. infoac 请求的 value/bly/signTemp 语义与二次校验未在本次审计中重新验证；只验证了响应 data 的 AesUtil 解密。
7. feiniao-vmp-closed 正文仍保留旧“80 类/未恢复 AesUtil”结论，属于历史未清理内容，不是新数据错误。

## 8. 审计建议（按优先级）

P0：
- 把 docs/research/feiniao-dex-final.md（带已归档横幅的 5,136 B 版本）同步到团队子目录，避免交付副本仍声称完整 DEX 不可得。
- 给 feiniao-vmp-final.md、feiniao-vmp-closed.md、feiniao-sysuser-key-clues.md、feiniao-jiagu-data-clues.md 增加统一的 SUPERSEDED/历史快照横幅，明确最终结论分别以 feiniao-dex-ptrace.md 和 feiniao-aesutil-final.md 为准。

P1：
- 在交付说明中把 feiniao-mainhead-attempt.dex 标为“无效中间证据，不可当 DEX 使用”；不要让它与 feiniao-main.dex/fixed 并列。
- 统一文件名语义：feiniao-classes.txt/feiniao-methods.txt 是插件附录（110/922），feiniao-full-classes/full-methods 才是主 DEX 全量（6,772/44,445）；feiniao-class-methods.txt 是 80 类旧快照。
- 修正 feiniao-ui-map.md 的“19 张截图”为“19 张正式 + 2 张临时（tmp_home/tmp_home2）”，或删除两张临时图。
- 在 data-inventory.md 标注 full-data.tar 的 1,466 files 与 1,464 files 差异来自 DB WAL/SHM 侧车，避免验收按文件数误判。

P2：
- 在 feiniao-apk-deep-analysis.md 中把“请求加密 AES/ECB/PKCS5Padding”和“响应 AesUtil AES/CBC/PKCS5Padding”分栏说明，避免把 AESUtils 与 AesUtil 混用。
- 在 feiniao-dex-index.txt 开头加“历史导出集，非最终主 DEX”一行。

## 9. 最终审计判定

- **数据与核心逆向结论：PASS。** 主 DEX 原始/修复哈希、6,772 类、44,445 定义方法、576 个 cn.ms.pages 类、插件 110/922/180、AesUtil 参数、两份 56 字段 JSON、两份密文 round-trip 全部可复现。
- **交付完整性：WARN。** 核心二进制/数据齐全；团队副本 feiniao-dex-final.md 缺归档横幅，且旧报告没有统一 superseded 标记。
- **建议状态：有条件通过。** 先完成 P0 文档同步/标记，再进行最终签收；本审计不修改任何数据文件。
