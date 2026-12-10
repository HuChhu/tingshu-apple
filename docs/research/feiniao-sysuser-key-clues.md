# 飞鸟听书 infoac / sysUserStr 解密线索（数据侧）

> **SUPERSEDED（历史快照）**：AesUtil 参数与两份明文已在 `feiniao-aesutil-final.md` 闭环；本文件仅保留数据侧过程证据。

> 协助 task-50（owner: re-native）；本文件只提供数据侧线索，不替代主报告，不生成 feiniao-vmp-closed.md。
> 来源：/tmp/feiniao-full/cn.longniu.pages 的 DBHelper1/2、/tmp/infoac.req、/tmp/infoac.resp、/tmp/infoac.json、/tmp/sysUserStr.hex、/tmp/sysUserStr.bin，以及 /tmp/feiniao-dex27、/tmp/feiniao-plugin、/tmp/feiniao-strings.txt、/tmp/feiniao_conststrings.out 的静态线索。
> 时间：2026-11-29 22:37 后继续分析。

## 一、结论摘要

1. 密文结构一致：FileVo.sysUserStr 与 infoac.resp.data 都是 71,072 个 ASCII hex 字符 = 35,536 字节，均为 16 字节对齐（2,221 个 AES 块）；前 6 个块（前 96 字节）完全相同，第 96 字节开始不同。说明二者是同一明文结构/同一密钥体系下的两次密文，或同一用户对象的 server 响应与本地缓存；并非随机流。
2. DBHelper2/KeyVo 中没有 passwordCeShi 或 AesUtil 的明文字段：KeyVo 32 个键只有业务状态、track、历史、搜索、设备/地理、时间和提示语；sysUserStr 只在 FileVo 中作为 71,072 hex 大字段出现。
3. 可以确定的一组 key 派生来自 cn/ms/wai/util/AESUtils：
   - CIPHER_AES2 解密 → 明文 dingHao-disk-app
   - CIPHER_AES2_IZ 解密 → 明文 lanZouY-disk-app
   - MG_PKEY2 解密 → RSA 公钥文本（MIGfMA0…），不是 AES 数据密钥
4. AesUtil 类体本身不在可访问的 DEX 中：/tmp/feiniao-dex 的 31 个 DEX、/tmp/feiniao-dex27 的 110 类、33.19out.jar 的 110 类都只有 Lcn/ms/util/AesUtil; 的引用/字段名，没有 class_def；需要 re-native 的主业务 DEX/VMP 恢复 passwordCeShi 的 static 初始化值。
5. 当前未解出明文：以 dingHao-disk-app、lanZouY-disk-app、4ea5c508a6566e76、12e3ffdb05dec733、LVILIUAB 等候选做 AES/ECB、AES/CBC 试验，均未得到 UTF-8/JSON；其中 sysUserStr 很可能不是 AESUtils.encrypt2Hex 的输出，而是 AesUtil.deCrypt（另一个自定义格式）或带额外 hex→bytes 处理的 AES 流。

## 二、FileVo.sysUserStr 与 infoac 的结构

### 2.1 FileVo 行

DBHelper2.FileVo 的 sysUserStr：
- id=sysUserStr；orderNo=0；inserTime=1795956955317
- value 长度 71,072 字符（全部为十六进制字符）
- 解码为 35,536 字节
- SHA-256：115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551
- 首 16 字节：aa 87 21 95 fc b9 aa d2 12 b6 4e 3c fe 73 e2 64
- 末 16 字节：e4 79 09 61 6a 3d d5 ca 24 89 0c 41 aa db d3 fe

### 2.2 infoac 响应

/tmp/infoac.json（/tmp/infoac.resp 的 JSON 解析）：
- 顶层只有 data 字段（值为 71,072 hex 字符）
- data 解码 35,536 字节；SHA-256：4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835
- 首 16 字节同为 aa87195…；末 16 字节 6f4a4365b51ac5083f96a657cab708ec
- 与 sysUserStr 的相同块：块号 0,1,2,3,4,5（字节偏移 0~95）；第一个不同块为块 6（偏移 96）；共 2,221 个完整 AES 块（35,536/16）。

### 2.3 infoac 请求参数（/tmp/infoac.req，URL-encoded）

| 参数 | 长度 | 值摘要/类型 |
|---|---:|---|
| sheBeiId | 75 | OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai |
| id | 12 | zfl8ydi1gxgb（用户/会话标识） |
| anNiuBiaoZhi | 7 | tingShu |
| value | 64 | hex；请求校验值（可能是 MD5/HMAC，非密文本体） |
| bly | 96 | hex；设备/签名辅助串 |
| oaid | 64 | OAID（与 jg_ids 中值一致；原值省略） |
| signTemp | 32 | hex；请求签名 |

请求没有直接携带 passwordCeShi；value/bly/signTemp 都需要进一步看 AesUtil/TsApi 的生成逻辑。

## 三、静态 key 线索（AESUtils / AesUtil 系列）

### 3.1 AESUtils.smali（cn.ms.wai.util.AESUtils）

常量：

- CIPHER_AES = AES/ECB/PKCS5Padding
- CIPHER_AES2 = YbQHZqK/PdQql2+7ATcPQHREAxt0Hn0Ob9v317QirZM=
- CIPHER_AES2_IZ = 1uQFS3sNeHd/bCrmrQpflXREAxt0Hn0Ob9v317QirZM=
- MG_KEY = 4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e
- MG_PKEY2 = D8jg+H2iNX94zvHhRLnSM3oy59dH2QQjxQ0GgKJSL+mJclbCcItjV3AmkPY6WcbV4hNQk5+hN2J1eTrxPQqF4p28e3FTsGRCXVN80CLS+XqpFNY/9xuyf2bvbeq5JJU1IBCXgSZmEo8zu0/VGS3YNeDsHtjg92QSrRY8i4A+shihZBSz0/0KOL1VPd/K4tAYvsI9YjVFOI7z9mJJ8Ek8rVUplurJyGkjevRfvReN7xQ67PR+yZovk72yTZKlHDz5jVpLGLOy2iwTTSTbTvtnOi9TSE6sSPtRHv16cxZYZQY=

generateKey(keyString) 的行为（smali L339-L365）：
- 取 keyString.substring(0,16) 的 UTF-8 字节 → SecretKeySpec(AES)
- 即只使用前 16 个字符作为 AES key。

decryptByBase64AES(encrypted, keyString)：
- Base64 解码 → AES/ECB/PKCS5Padding → UTF-8。

### 3.2 已实测的 key 派生（Python/PyCryptodome）

| 输入 | key（按 generateKey 取前16） | 解密结果 |
|---|---|---|
| CIPHER_AES2 | AES/ECB/PKCS5Pad | dingHao-disk-app（PKCS5 去填充后 16 字节） |
| CIPHER_AES2_IZ | AES/ECB/PKCS5Pad | lanZouY-disk-app |
| MG_PKEY2 | YbQHZqK/PdQql2+7 | RSA 公钥 PEM/MIGfMA0… 文本（PKCS5 去填充后） |

结论：dingHao-disk-app、lanZouY-disk-app 是真实可用的 AES 口令候选；但它们不是 passwordCeShi，也不一定用于 sysUserStr；AESUtils.encrypt2Hex 若走默认分支会使用 CIPHER_AES0（=dingHao-disk-app）作为 AES/ECB 密钥并输出 hex。

### 3.3 AesUtilBase64 / AesUtilBase3 / AesUtil3Des

- AesUtilBase64.deCrypt(info, password)：
  - AES/CBC/NoPadding
  - Base64.decode(info, 2)
  - key = password.getBytes("utf-8")
  - IV = AesUtilBase64.key（在该类里 iv = key；key 是外部赋值字段）
  - 适合 Base64 密文，不是当前 sysUserStr 的 hex 格式（除非先做 hex→base64 包装）
- AesUtilBase3.decode(info)：
  - DESede/CBC/PKCS5Padding
  - Base64.decode(info, 2)
  - IV = 01234567
  - key = AesUtil.deCrypt("12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870", AesUtil.passwordCeShi)
- AesUtil3Des.decode(info)：
  - DES/ECB/PKCS5Padding
  - Base64.decode(info, 2)
  - 固定 key = LVILIUAB
- 三者均要求 Base64 输入；sysUserStr/infoac.data 是 hex，不宜直接套用，除非 AesUtil.deCrypt 先做 hexToBytes。

### 3.4 passwordCeShi / passwordBeDiDi 引用

grep 结果（/tmp/feiniao-dex27-all 与 /tmp/feiniao-plugin 的 smali）：
- Lcn/ms/util/AesUtil;->passwordCeShi:Ljava/lang/String; 在 TsApi、TsService、Wp123FenXiangService、XAService、XiaoFanService、XiaoTiService、HttpUtilFun、AesUtilBase3、KanShuBdEpubService$1 等 20+ 处被读取。
- 典型用法：
  - TsService 用 AesUtil.passwordCeShi 做 AesUtil.enCrypt(json, passwordCeShi) / deCrypt(result, passwordCeShi)。
  - AesUtilBase3 用 AesUtil.deCrypt("12e3ffdb…a870", passwordCeShi) 派生 DESede key。
  - HttpUtilFun 用 AesUtil.passwordBeDiDi 解密 4647f0528479e58b9d8c1e805a83be1bf5bc57f31bd254a2ed5316cfae6f9dc7 得到 DNS 主机名。
- 但 AesUtil class_def 不在当前可读 31 DEX/33.19out.jar 中：dex_27 只有 Lcn/ms/util/AesUtil; 字符串/字段引用；/tmp/feiniao-dex27-all 的 110 个 smali 类没有 cn/ms/util/AesUtil.smali；/tmp/dex30_prefix.dex 同样只有引用。

## 四、已知 key 尝试结果（数据侧）

试验 1：按 AESUtils 默认路径
- 把 sysUserStr 当 AES/ECB/PKCS5Padding 密文；
- key = dingHao-disk-app（CIPHER_AES0）、lanZouY-disk-app（CIPHER_AES0_IZ）、4ea5c508a6566e76（MG_KEY 前16）等；
- 结果：解密块可读出但均非 UTF-8/JSON，开头为随机字节；不是有效明文。

试验 2：AES/CBC
- key 候选：dingHao-disk-app、lanZouY-disk-app、4ea5…、12e3ffdb…、5ff982ee…、178d1da7…；
- IV 候选：全 0、同 key、01234567、YbQHZqK/PdQql2+7 等；
- 结果：没有出现 {/[ /UTF-8 JSON，最大可打印率低。

试验 3：请求字段派生
- value（64 hex）、bly（96 hex）、signTemp（32 hex）分别取前 16 字符作为 key，并尝试 AES/ECB、AES/CBC（0 IV）；
- 结果：均未得到有效 UTF-8。

试验 4：与 infoac 的对比
- 直接比较 sysUserStr 与 infoac.data：前 96 字节（6 个 AES 块）完全相等，说明两者至少共享同一 96 字节明文头部/同一密钥+IV 前段；
- 第 96 字节后分叉；总块数 2,221。建议以第一块/前 6 块相同作为密钥/模式验证的 oracle：如果候选解密在两边前 96 字节都得到同一可读 JSON 头，则密钥方向正确。

## 五、建议 re-native 优先恢复点

1. 主业务 DEX 中 Lcn/ms/util/AesUtil; 的 <clinit> 和 passwordCeShi 静态字段：VMP DEX 恢复后直接 dump 字符串；当前所有可读 DEX 只有引用。
2. Hook AesUtil.deCrypt / enCrypt 的输入输出：在 infoac 请求前抓 passwordCeShi 实参，或让 App 自行解密后 dump sysUserStr 明文。
3. 优先验证 AesUtilBase64 路径：AES/CBC/NoPadding + Base64；如果 AesUtil.deCrypt 是 hex→bytes 后的同款 CBC，需要它的 key（IV）字段。
4. AesUtilBase3 路径：DESede/CBC/PKCS5 + IV 01234567，key 用 AesUtil.deCrypt("12e3ffdb…a870", passwordCeShi)；若 passwordCeShi 是 16 字符，可派生 24 字节 DESede key（需确认补位）。
5. AesUtil3Des 路径：DES/ECB/PKCS5 + 固定 LVILIUAB；只适用于 Base64 输入。
6. 对比 oracle：解密后若前 96 字节两边相同，且第 7 个块开始分叉，说明解密方向正确；sysUserStr/infoac 可能是同一用户对象的两次快照，1,000 字节后的差异来自时间/字段变化。

## 六、数据侧证据文件

- DBHelper1: /tmp/feiniao-full/cn.longniu.pages/databases/DBHelper1.db → KeyVo 32 行（无 passwordCeShi 字段）
- DBHelper2: /tmp/feiniao-full/cn.longniu.pages/databases/DBHelper2.db → FileVo sysUserStr 1 行
- 请求/响应：/tmp/infoac.req、/tmp/infoac.resp、/tmp/infoac.json
- 二进制：/tmp/sysUserStr.hex、/tmp/sysUserStr.bin
- 静态：/tmp/feiniao-dex27/smali/cn/ms/wai/util/AESUtils.smali、AesUtilBase64.smali、AesUtilBase3.smali、AesUtil3Des.smali；/tmp/feiniao-plugin/smali 同源副本
- 索引：/tmp/feiniao-dex-index.txt（31 个 DEX；主业务类不在可解析 DEX 中）

> 本文件只给数据/密钥线索；不生成 feiniao-vmp-closed.md，不做主报告结论。
