# 飞鸟听书 2.2612：VMP 主 DEX / infoac / sysUserStr 收尾

> **SUPERSEDED（历史快照）**：本报告是 task-50 中间稿；最终主 DEX 以 `feiniao-dex-ptrace.md` 为准，AesUtil/用户数据以 `feiniao-aesutil-final.md` 为准。

> **更新（task-54）**：ptrace 已在 `DexFileLoader::OpenCommon` 捕获完整主 DEX（7,951,152B / 6,772 类 / 576 个 cn.ms.pages 类）。本报告“未拿到完整 DEX”的结论已被 `feiniao-dex-ptrace.md` 覆盖；AesUtil 字段值/`StubApp.getString2` 仍待补。

> 任务：task-50（飞鸟 VMP 主 DEX 字节 + infoac/sysUserStr 解密）
> 目标：cn.longniu.pages 2.2612（versionCode 22612）
> 产出：docs/research/feiniao-vmp-closed.md
> 关联：docs/research/feiniao-class-methods.txt（80 个 cn.ms.pages 类与可读方法/字段）
> 日期：2026-11-29

## 0. 结论摘要

1. 已确认主业务 DEX 的候选头：2MB 区域文件 /tmp/fei-dexregion.bin 的偏移 0x1038c0，DEX magic=dex\n037，file_size=7,951,152，class_defs=6,772，string_ids=52,474，method_ids=60,001；该区域在进程 maps 中对应 0x7d2ac00000-0x7d2ae00000（anon:libc_malloc）。
2. 跨分块拼接未得到可解析的完整 DEX。0x1038c0 头位于 2MB 区域末端，DEX 的 class_defs_off=0x12aa90、data_off=0x15f910 都超出该 2MB 映射；process_vm_readv 只能取到区域边界，后续虚拟页不是同一可读映射（相邻为 guard / stack / 其他 so），无法用简单连续 iovec 拼出 7.95MB 字节流。生成物 /tmp/fei-dex-mainhead.dex 只是按 header 长度填充的尝试文件，含多个重复 dex magic，Adler32 校验失败，不能作为真实 DEX 使用。
3. 已从 /tmp/fei-main.bin（256MB 主内存快照）/tmp/fei-main.strings 恢复 80 个 cn.ms.pages 类名（详见清单）；主 DEX 的完整字符串表/class_data 未恢复。
4. sysUserStr：DBHelper2.FileVo 值长度 71,072 hex（35,536 bytes，熵 7.995）；infoac 响应 JSON 的 data 同为 71,072 hex，但二者内容不同：前 192 hex 相同，之后分叉。infoac 为 status=200/message=成功/timestamp=2026-11-29 21:19:35。
5. infoac 请求包含 value=5ff982ee1f64fde4c67e529a5debe7d2f1b8f6ff446e4354f042333ffa053fd0（64 hex）、bly=178d1da7e51d09d500ce5c50b00e04639b36c0387f95b8fffd6be8fa384bc0001c3c5b1ed3233d838145e3840087658f（128 hex）、signTemp=d045aa52febd81818f6df7ed7ece09dd。
6. 解密尝试未成功：按 AesUtilBase64/AesUtilBase3/AesUtil3Des 代码，尝试 AES/ECB、AES/CBC、DESede/ECB、DESede/CBC 以及候选 key qwertyuiop、qwertyuioplkjhgfdsamnbvcxz、qwertyasdfghjkl@（TsService 的 asdfghjkl@ 拼接推导）、12e3ffdb...a870、LVILIUAB、d045aa52... 及 MD5/SHA256 派生，均未得到可读 JSON/UTF-8 明文。AesUtil 主类仍未被完整恢复，passwordCeShi 实际值和 IV 无法确认。

## 1. 主 DEX 字节尝试

### 1.1 候选头部

| 项 | 值 |
|---|---|
| 区域文件 | /tmp/fei-dexregion.bin（2,097,152 bytes，来自 0x7d2ac00000） |
| DEX 头偏移 | 0x1038c0 |
| 虚拟地址 | 0x7d2ac00000 + 0x1038c0 = 0x7d2ad038c0 |
| magic | dex\n037 |
| file_size | 7,951,152 (0x795330) |
| header_size | 0x70 |
| string_ids | 52,474 (0xccfa) |
| class_defs | 6,772 (0x1a74) |
| class_defs_off | 0x12aa90 |
| data_off / data_size | 0x15f910 / 0x62f020 |
| method_ids | 60,001 (0xea61) |

同区域还出现 file_size=5,540,396 / class_defs=5,762、6,359,288 / 4,921、5,871,580 / 6,605、7,055,860 / 5,776 等 DEX 037 头，说明这是一个包含多个主 DEX 头的加载区域；它们均在 2MB 映射内只能取到头部/前缀。

### 1.2 为什么没拼出完整 DEX

- /tmp/fei-dexregion.bin 是 0x7d2ac00000-0x7d2ae00000 的 2MB 原始区域；DEX 头在 0x1038c0，距离区域末尾仅约 1.0MB。
- DEX 的 class_defs 表在文件偏移 0x12aa90（1.22MB），data 段在 0x15f910（1.43MB），均已超出该 2MB 映射；后续虚拟地址不是连续的匿名可读页（相邻为 guard page、stack、so 等）。
- process_vm_readv 对整个 7.95MB 的 iovec 只能读到区域边界；读取到的前缀 Adler32 checksum 不匹配，说明截断而非完整 DEX。
- 已尝试用 /tmp/fei-dexregion.bin、/tmp/fei-mapfiles/fei_a.bin、/tmp/fei-main.bin 进行拼接；/tmp/fei-dex-mainhead.dex 为按 header 长度生成的尝试文件（7,951,152 bytes），含 9 个重复 dex magic，校验失败，不可作为 DEX 使用。
- dexscan 工具在 PID 31068 上导出 34 个 DEX，未发现完整主 DEX；只有 dex_5/dex_6 含 14/67 个 cn.ms.pages 字符串片段，属于主 DEX 的碎片。

### 1.3 可确认的主业务类

- 80 个 cn.ms.pages 类名已从 /tmp/fei-main.strings 恢复，清单见 docs/research/feiniao-class-methods.txt。
- 代表类：ActivityLaunch、ActivityMain、ActivitySheZhi、ActivityZhuanJi、ActivityAiBoFang、ActivityXiaZaiGuanLi、ActivityLingPai、ActivityZhangHaoGuanLi、ActivitySouSuo、ActivityDengLu、FrameShouYe、FrameJiLu、FrameZhangHao、FremeTuiJian。
- 方法/字段为同一快照的字符串层汇总：Activity 生命周期（onCreate/onResume/onPause/onDestroy/onBackPressed/onActivityResult/onClick）、通用 get*/set* 方法名、FileVo/KeyVo 字段（sysUserStr、liShiListStr、sheZhiVoStr、shaiXuanFlag、jiLiQiDongTime、searchVoStr、albumVoStr、stscTimeZong、stscTimeJinRi、shouCangListStr 等）。这些不是逐类完整签名，原因同上：主 DEX class_defs/class_data 被截断。

## 2. Jiagu / DtcLoader VMP 链

- APK 的 classes.dex 是 4 类 stub：com.stub.StubApp、com.tianyu.util.Configuration、com.tianyu.util.DtcLoader、com.tianyu.util.a；442 strings / 244 methods。
- 正常 DEX 数据结束于 0x4cc0，尾部 12,782,104 bytes 为高熵加密数据；壳字符串包含：
  /data/data/cn.longniu.pages/.jiagu/classes.dex
  /data/data/cn.longniu.pages/.jiagu/classes.dex!classes2.dex ～ classes7.dex
- libjiagu.so（32-bit ARM）/ libjiagu_a64.so（AArch64）含 JIAGU_APP_NAME、JIAGU_ENCRYPTED_DEX_NAME、JIAGU_HASH_FILE_NAME、JIAGU_FILE_PATH、libjg_merge.so、libjiagu_vip；导入 inflate、mprotect、dlopen、dlsym、mmap、prctl。
- DtcLoader.init() 负责 .jiagu/libjgdtc.so 和 libjiagu 初始化；StubApp 的 attachBaseContext/onCreate 与 interface12(DexFile)/interface17/18/19/199 完成真实 DEX 内存加载。
- assets/.jgapp=16 bytes ASCII c826a293e41d6386；.jiagu/.jiagu.lock=B66B62D68C8B63988E。两者不是同一个 key，具体绑定关系尚未恢复。

## 3. sysUserStr / infoac

### 3.1 数据库与响应

- /tmp/feiniao-full/cn.longniu.pages/databases/DBHelper2.db -> FileVo id=sysUserStr 长度 71,072 字符，hex 解码 35,536 bytes，熵 7.995。
- /sysUserAction/infoac 响应 JSON：status=200、message=成功、timestamp=2026-11-29 21:19:35；data 长度 71,072 字符。
- FileVo.sysUserStr 与 response.data 不同（前 192 hex 相同后分叉），但长度相同；可能是不同时间/用户的同一接口响应，或两次加密使用相同前缀/固定 IV。
- 已保存：/tmp/sysUserStr.hex、/tmp/sysUserStr.bin、/tmp/infoac.resp、/tmp/infoac.json。

### 3.2 请求

~~~
POST /sysUserAction/infoac
Content-Type: application/x-www-form-urlencoded

sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai
id=zfl8ydi1gxgb
anNiuBiaoZhi=tingShu
value=5ff982ee1f64fde4c67e529a5debe7d2f1b8f6ff446e4354f042333ffa053fd0
bly=178d1da7e51d09d500ce5c50b00e04639b36c0387f95b8fffd6be8fa384bc0001c3c5b1ed3233d838145e3840087658f
oaid=188B9F10C6D54D59A69DFF763EED68DEb88befd146ccb8b08036d135f711296b
signTemp=d045aa52febd81818f6df7ed7ece09dd
~~~

### 3.3 解密代码线索

- cn/ms/wai/util/AesUtilBase64：AES/CBC/NoPadding，IV=key 字段。
- cn/ms/wai/util/AesUtilBase3：DESede/CBC/PKCS5Padding；key = AesUtil.deCrypt("12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870", AesUtil.passwordCeShi)。
- cn/ms/wai/util/AesUtil3Des：DES/ECB/PKCS5Padding，固定 key LVILIUAB。
- TsService 构造 md5qwe 时：asdfghjkl@ 长度 10，取 passwordCeShi.substring(0, 16-10) + asdfghjkl@，候选 key 为 qwertyasdfghjkl@（若 passwordCeShi=qwertyuiop）。
- 主内存字符串中还出现 qwertyuiop、qwertyuioplkjhgfdsamnbvcxz、d045aa52febd81818f6df7ed7ece09dd 等候选，但 AesUtil 类本体未恢复，不能确认。
- 数据侧线索（re-wuyu-data）：AESUtils.CIPHER_AES2 解密得到 dingHao-disk-app，CIPHER_AES2_IZ 解密得到 lanZouY-disk-app，MG_KEY=4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e；AESUtils.encrypt2Hex 的默认分支使用 CIPHER_AES0=dingHao-disk-app，AES/ECB/PKCS5 + hex 输出。以上候选已尝试，未解出 UTF-8/JSON。

### 3.4 密文结构与对照

- FileVo.sysUserStr：71,072 hex 字符 → 35,536 bytes，2,221 个 16-byte 块；SHA-256=115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551；首块 aa872195fcb9aad212b64e3cfe73e264。
- infoac data：同样 35,536 bytes；SHA-256=4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835；首块与 sysUserStr 相同。
- 两者前 6 个块（前 96 bytes）完全一致，第 6 块后开始分叉；说明是同一用户对象的两次快照/同一密钥体系，前 96 bytes 可作为候选 key/模式的 oracle：正确解密应使两边前 96 bytes 得到同一可读 JSON 头。
- DBHelper1.KeyVo 32 个键中没有 passwordCeShi/AesUtil 明文字段；AesUtil class_def 不在 31 个可读 DEX 和 33.19out.jar 中，只有引用。passwordCeShi 仍需主业务 DEX/VMP 或 hook AesUtil.deCrypt/enCrypt 取实参。

### 3.5 尝试结果

已覆盖：
- AES-128/192/256，ECB/CBC，PKCS7/NoPadding；IV=zero/key/first16/1234567890abcdef；
- DESede 16/24-byte 派生 key，ECB/CBC；
- 直接 key、MD5(raw)、MD5(hex)、SHA256(raw)、SHA256(hex)、零填充；
- 输入整体、跳过前 16 bytes（IV）两种切分。

结果均无可读 JSON/UTF-8 明文。sysUserStr 熵 7.995，符合对称加密密文；当前缺少 AesUtil 的 passwordCeShi 常量、IV 规则和可能的二次编码，不能宣称已解密。

## 4. 产出

- docs/research/feiniao-vmp-closed.md（本报告）
- docs/research/feiniao-class-methods.txt（80 个 cn.ms.pages 类 + 可读方法/字段）
- /tmp/fei-dexregion.bin（2MB 主 DEX 区域）
- /tmp/fei-dex-mainhead.dex（按 header 长度尝试文件，校验失败，仅作证据）
- /tmp/sysUserStr.hex、/tmp/sysUserStr.bin（FileVo.sysUserStr）
- /tmp/infoac.resp、/tmp/infoac.json（infoac 响应/解析）

## 5. 未决

1. 完整主 DEX 字节：需要按 DexFile 的 2MB 分块映射关系找到后续块（当前只找到第一块 0x7d2ac00000 与头部；后续块不是连续虚拟地址），或 hook DexFile::Open 抓取完整 buffer；当前 /tmp/fei-dex-mainhead.dex 不能解析。
2. AesUtil 主类/常量：需要从主 DEX 或 ART Class 元数据恢复 passwordCeShi、passwordBeDiDi 与 enCrypt/deCrypt 实现。
3. infoac 的 value/bly 可能是二次校验或 RSA/证书封装，需结合 AesUtil 与请求构造代码确认。
