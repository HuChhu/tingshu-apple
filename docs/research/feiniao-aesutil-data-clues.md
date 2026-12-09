# 飞鸟 AesUtil / StubApp.getString2 数据侧线索

> 协助 task-56（owner re-native）；只给数据/密钥线索，不生成 feiniao-aesutil-final.md 主报告。
> 输入：/tmp/feiniao-main.dex（7,951,152 B）、/tmp/feiniao-main-smali（6,772 类）、/tmp/feiniao-shell-smali/com/stub/StubApp.smali、/tmp/fei-main.strings（内存字符串）、/tmp/sysUserStr.bin、/tmp/infoac.bin、/tmp/feiniao-full DBHelper1/2。
> 时间：2026-11-29 23:20 后继续分析。

## 一、结论

AesUtil 的加密参数已经可以由主 DEX 代码与内存字符串交叉确定，并用实际 sysUserStr/infoac 密文验证：

- Algorithm = AES
- AlgorithmProvider = AES/CBC/PKCS5Padding
- iv = 8888833388888888
- passwordFeiYun 的有效 AES key = (feiYunApp12)1*!
- passwordCeShi 来自用户对象 getBeiYong1()，本样本为 beiYong1beiYong1（不是固定硬编码）
- passwordBeDiDi 的候选为 (benDiApp123)1*!（内存串带一个前导括号，按 16 字节有效 key 截取）
- charToByte 表 = 0123456789ABCDEF

用 passwordFeiYun + iv + AES/CBC/PKCS5Padding 对 sysUserStr.bin 与 infoac.bin 解密，均得到完整 UTF-8 JSON，且重新加密后逐字节等于原密文（round-trip True）。明文样本已写入 docs/research/feiniao-sysuser-plain.json 与 docs/research/feiniao-infoac-plain.json。

## 二、AesUtil 主 DEX 证据

文件：/tmp/feiniao-main-smali/cn/ms/util/AesUtil.smali

静态字段：
- Algorithm: String
- AlgorithmProvider: String
- iv: String
- passwordBeDiDi: String
- passwordCeShi: String
- passwordFeiYun: String

<clinit> 调用 StubApp.getString2：
- 0x1e（30）→ Algorithm
- 0x1f（31）→ AlgorithmProvider
- 0x750（1872）→ iv
- 0x751（1873）→ passwordBeDiDi
- 0x752（1874）→ passwordCeShi
- 0x753（1875）→ passwordFeiYun

deCrypt(String info, String password) 的逻辑：
1. password.getBytes("UTF-8")
2. new SecretKeySpec(keyBytes, Algorithm)
3. getIv()：new IvParameterSpec(iv.getBytes("UTF-8"))
4. Cipher.getInstance(AlgorithmProvider)
5. cipher.init(DECRYPT_MODE, key, iv)
6. hexStringToBytes(info)
7. doFinal → new String(UTF-8)

encrypt 使用同一 Algorithm/AlgorithmProvider/iv；输出由 byteToHexString 转成十六进制（AesUtil.enCrypt 返回 hex，不是 Base64）。

CommonUtil.setSysUserVo（/tmp/feiniao-main-smali/cn/ms/util/CommonUtil.smali 约 3576-3590）：
- JSON.toJSONString(GlobalData.sysUserVo)
- AesUtil.enCrypt(json, AesUtil.passwordFeiYun)
- FileUtil.saveFile(StubApp.getString2(0x782), cipher)
StubApp.getString2(0x782) 对应文件名 sysUserStr（DBHelper2.FileVo 的 id）。

CommonUtil 约 5438 行：
- AesUtil.passwordCeShi = GlobalData.sysUserVo.getBeiYong1()
说明 passwordCeShi 是动态用户字段，不是常量。

## 三、StubApp.getString2 与内存串候选

/tmp/fei-main.strings 中紧邻 AES 常量的内存串（行号为文件行号）：

- 801: AES/CBC/PKCS5Padding
- 802: 8888833388888888
- 803: )(benDiApp123)1*!
- 804: beiYonglbeiYong1
- 805: 1.[@(feiYunApp12)1*!
- 806: utf-8
- 807: 0123456789ABCDEF

字段对应候选：

| 字段 | ID | 候选/实测值 | 依据 |
|---|---:|---|---|
| Algorithm | 30 | AES | AesUtil 使用 SecretKeySpec；主 DEX 字符串含 AES |
| AlgorithmProvider | 31 | AES/CBC/PKCS5Padding | 内存行 801；解密成功 |
| iv | 1872 | 8888833388888888 | 内存行 802；解密成功 |
| passwordBeDiDi | 1873 | (benDiApp123)1*!（内存块显示 )(benDiApp123)1*!，有效 key 取后 16 字节） | 内存行 803；候选 |
| passwordCeShi | 1874 | 初始值候选 beiYonglbeiYong1（内存行 804）；运行时被 CommonUtil 5438 覆盖为 beiYong1beiYong1（解密 JSON 的 getBeiYong1；内存行 23481；可解 12e3ff…a870） | 初始常量 + 用户对象动态值 |
| passwordFeiYun | 1875 | (feiYunApp12)1*!（内存块显示 1.[@(feiYunApp12)1*!，有效 key 取后 16 字节） | 内存行 805；sysUserStr/infoac 解密成功 |
| charToByte | 1876 | 0123456789ABCDEF | 内存行 807 |

补充：
- 内存行 23481 附近还有 beiYong1beiYong1 / 08c58e… / 1e57e… / beiYonglbeiYong1 / feiyun / zfl8ydi1gxgb，与解密出的 SysUserVo 字段完全对应；说明该区域是 SysUserVo 明文字段的内存副本。
- AesUtilBase64 的 iv 是 getString2(0x757)，本次未取到独立值；AesUtilBase64 默认使用 passwordBeDiDi。
- AesUtilBase3 固定 IV 01234567，key = AesUtil.deCrypt("12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870", passwordCeShi)；用 passwordCeShi=beiYong1beiYong1 解出 24 字节串 ZKYm5vSUhvcG9IbXNZTG1pb2（DESede key 候选）。
- AesUtil3Des 固定 key LVILIUAB，算法 DES/ECB/PKCS5Padding，Base64 输入；与 sysUserStr hex 格式不匹配。

## 四、sysUserStr / infoac 解密实测

密文：
- /tmp/sysUserStr.bin：35,536 B；sha256 115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551
- /tmp/infoac.bin：35,536 B；sha256 4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835

参数：
- key = (feiYunApp12)1*!（UTF-8 16 字节）
- iv = 8888833388888888（UTF-8 16 字节）
- AES/CBC/PKCS5Padding

结果：
- sysUserStr 明文 35,532 B；sha256 05c66d1e35c2154598b92365fa94c0a678128bf03f7a9a5f1ee5639da1cc5faf
- infoac 明文 35,533 B；sha256 696db9e945813bafda86ae602662e3d652fcbc9691d3e4e325438e677fb364ba
- 两者重新加密均逐字节等于原密文（round-trip True）；padding 分别为 4、3 字节。

明文样本：
- docs/research/feiniao-sysuser-plain.json
- docs/research/feiniao-infoac-plain.json

## 五、明文结构（56 个字段）

两份 JSON 字段集合相同，均为 56 个字段。差异只有 3 个：
| 字段 | sysUserStr | infoac |
|---|---|---|
| beiYong3 | 51deb57b29c4b1ceff5ecf5f79f595e7 | 08c58e025affaab41fb56d3e6476a383 |
| beiYong5 | ef42e1de494f304a12f179d67581cc91 | 1e57e188bbab6021e774bb3419415a5a |
| stscTimeZong | 60078 | 180848 |

主要字段（两份相同）：
- id=zfl8ydi1gxgb
- userNo=edm6aip4
- packageName=cn.longniu.pages
- biaoShi=feiyun
- biaoShiQiTa 空
- roleCode=2
- roleName=已激活
- status=1
- beiYong1=beiYong1beiYong1
- beiYong2=1
- beiYong6=beiYonglbeiYong1
- daoQiTime=2026-09-14 03:01:39
- insertTime=2026-09-14 03:01:39
- jiHuoTime=2026-09-14 03:01:39
- diZhi=中国-浙江-null-电信,ip=36.21.140.157
- sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai
- phoneNum / lingPai / alToken / bdToken / unionid / userName / youXiang / yaoQingMa / xiaoXi / tsd / wxFlag 等为空
- yuE=0
- pzConfiglist 为配置数组（含 docs.qq.com 链接等，见明文样本）

## 六、KeyVo / DBHelper 交叉核对

- KeyVo.stscTimeZong = 180848，与 infoac 明文的 180848 完全一致；sysUserStr 明文的 60078 是本地旧计数。说明 infoac 是服务端当前用户对象，sysUserStr 是本地缓存快照（同结构、不同同步进度）。
- KeyVo.userInfoTime=1795956955607（20:55:55.607）与 FileVo.sysUserStr.inserTime=1795956955317（20:55:55.317）相差 290ms，说明 sysUserStr 是同一轮用户信息刷新写入。
- KeyVo.oaid 与 infoac.req.oaid、shared_prefs/jg_ids.xml jg_oaid 一致（原值省略）；明文 SysUserVo.sheBeiId 与 infoac.req.sheBeiId 完全一致。
- KeyVo 没有 passwordCeShi/iv/AlgorithmProvider 字段；这几个值只在代码/内存/用户对象中。
- KeyVo.jarVersionTemp=33.19、jarLengthTemp=353763 与当前 33.19out.jar 265,272 B 不一致；jarLengthTemp 不是当前文件长度（见 feiniao-jiagu-data-clues.md）。

## 七、给 re-native 的优先动作

1. 若还要 hook StubApp.getString2，只需验证 6 个 ID：30、31、1872、1873、1874、1875；本文件已给出内存候选和实测解密结果，可直接作为 hook 预期值。
2. passwordCeShi 不是固定常量：CommonUtil 5438 行从 SysUserVo.getBeiYong1() 赋值，本样本为 beiYong1beiYong1；换账号/服务端返回会变化，不宜写死。
3. 要复现 sysUserStr：JSON.toJSONString(SysUserVo) → AesUtil.enCrypt(json, passwordFeiYun) → hex；key 取 passwordFeiYun 的后 16 字节 (feiYunApp12)1*!。
4. infoac 与 sysUserStr 明文只差 beiYong3/beiYong5/stscTimeZong；infoac 是更新后的服务端状态。
5. AesUtilBase64/AesUtilBase3/AesUtil3Des 的输入分别是 Base64/Base64/Base64，不是 sysUserStr 的 hex；不要把 12e3ff… 与 sysUserStr 混用。

> 本文件只做数据侧证据，不生成 feiniao-aesutil-final.md 主报告。
