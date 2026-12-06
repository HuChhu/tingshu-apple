# 飞鸟听书 2.2612：AesUtil 参数与 sysUserStr/infoac 明文

> 任务：task-56（StubApp.getString2/AesUtil 字段与明文）
> 目标：cn.longniu.pages 2.2612
> 产出：docs/research/feiniao-aesutil-final.md + 明文样本
> 关联：docs/research/feiniao-dex-ptrace.md、docs/research/feiniao-main.dex

## 0. 结论

AesUtil 的 6 个关键值已确定，sysUserStr 与 infoac 均已成功解密并完成 round-trip 验证：

| 字段 | 值 | 说明 |
|---|---|---|
| Algorithm | AES | SecretKeySpec 的算法 |
| AlgorithmProvider | AES/CBC/PKCS5Padding | Cipher 完整变换 |
| iv | 8888833388888888 | IvParameterSpec，16 字符 |
| passwordFeiYun | (feiYunApp12)1*! | 16 字符 AES key，sysUserStr/infoac 实际使用 |
| passwordCeShi | 初始 beiYonglbeiYong1；本样本运行时 beiYong1beiYong1 | CommonUtil 从 SysUserVo.getBeiYong1() 覆盖 |
| passwordBeDiDi | (benDiApp123)1*! | 16 字符，默认 deCrypt/enCrypt 使用 |
| charToByte | 0123456789ABCDEF | AesUtil.hexStringToBytes 的字符表 |

解密参数：key=(feiYunApp12)1*!，iv=8888833388888888，AES/CBC/PKCS5Padding，输入为 hex。

实测结果：

- sysUserStr：35,536 bytes 密文 -> 35,532 bytes 明文，SHA-256 05c66d1e35c2154598b92365fa94c0a678128bf03f7a9a5f1ee5639da1cc5faf，padding 4 字节，round-trip True。
- infoac：35,536 bytes 密文 -> 35,533 bytes 明文，SHA-256 696db9e945813bafda86ae602662e3d652fcbc9691d3e4e325438e677fb364ba，padding 3 字节，round-trip True。
- 两份明文均为 JSON，各 56 个字段；只有 beiYong3、beiYong5、stscTimeZong 不同。

## 1. StubApp.getString2 与字段来源

AesUtil.<clinit> 从 StubApp.getString2 取 6 个值：

- getString2(30) -> Algorithm
- getString2(31) -> AlgorithmProvider
- getString2(1872) -> iv
- getString2(1873) -> passwordBeDiDi
- getString2(1874) -> passwordCeShi
- getString2(1875) -> passwordFeiYun

内存候选与实测对应：

- 30 = AES
- 31 = AES/CBC/PKCS5Padding
- 1872 = 8888833388888888
- 1873 = (benDiApp123)1*!（内存块显示 )(benDiApp123)1*!，取后 16 字节）
- 1874 = beiYonglbeiYong1（初始值）；CommonUtil 第 5438 行左右从 SysUserVo.getBeiYong1() 覆盖，本样本实际为 beiYong1beiYong1
- 1875 = (feiYunApp12)1*!（内存块显示 1.[@(feiYunApp12)1*!，取后 16 字节）
- 1876 = 0123456789ABCDEF（charToByte）

## 2. AesUtil 代码行为

来自完整主 DEX 的 AesUtil 字节码：

- deCrypt(String info, String password)：
  password.getBytes("UTF-8") -> SecretKeySpec(keyBytes, Algorithm) -> getIv()（iv.getBytes("UTF-8")）-> Cipher.getInstance(AlgorithmProvider) -> init(DECRYPT_MODE) -> hexStringToBytes(info) -> doFinal -> new String(UTF-8)。
- enCrypt(String plain, String password)：同一 key/iv/AlgorithmProvider；plain.getBytes("UTF-8") -> encrypt -> byteToHexString，返回 hex。
- hexStringToBytes 使用 charToByte 表 0123456789ABCDEF；不是 Base64。
- deCrypt(String) 默认 passwordBeDiDi；AesUtilBase64 使用 passwordBeDiDi；AesUtilBase3 使用 passwordCeShi 派生 DESede key。

## 3. sysUserStr / infoac 解密验证

密文：

- /tmp/sysUserStr.bin：35,536 B，SHA-256 115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551。
- /tmp/infoac.bin：35,536 B，SHA-256 4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835。

解密代码：

- key = b"(feiYunApp12)1*!"
- iv = b"8888833388888888"
- AES/CBC/PKCS5Padding，先 unpad，再 JSON 解析。

验证结果：

- sysUserStr 明文长度 35,532，SHA-256 05c66d1e35c2154598b92365fa94c0a678128bf03f7a9a5f1ee5639da1cc5faf。
- infoac 明文长度 35,533，SHA-256 696db9e945813bafda86ae602662e3d652fcbc9691d3e4e325438e677fb364ba。
- 两者重新加密后逐字节等于原密文（round-trip True）；padding 分别为 4、3。
- 明文样本：docs/research/feiniao-sysuser-plain.json、docs/research/feiniao-infoac-plain.json。

## 4. 明文结构

两份 JSON 都是 56 个字段，字段集合相同。差异只有：

| 字段 | sysUserStr | infoac |
|---|---|---|
| beiYong3 | 51deb57b29c4b1ceff5ecf5f79f595e7 | 08c58e025affaab41fb56d3e6476a383 |
| beiYong5 | ef42e1de494f304a12f179d67581cc91 | 1e57e188bbab6021e774bb3419415a5a |
| stscTimeZong | 60078 | 180848 |

主要公共字段：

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
- daoQiTime / insertTime / jiHuoTime = 2026-09-14 03:01:39
- diZhi=中国-浙江-null-电信,ip=36.21.140.157
- sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai
- phoneNum、lingPai、alToken、bdToken、unionid、userName、youXiang、yaoQingMa、xiaoXi、tsd、wxFlag 等为空
- yuE=0
- pzConfiglist 为配置数组（见明文样本）

KeyVo.stscTimeZong=180848，与 infoac 完全一致；sysUserStr 的 60078 是本地旧计数。说明 infoac 是服务端当前用户对象，sysUserStr 是本地缓存快照。

## 5. AesUtilBase3 交叉验证

用 passwordCeShi=beiYong1beiYong1 对 12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870 做 AesUtil.deCrypt：

- AES/CBC/PKCS5Padding（key=beiYong1beiYong1，iv=8888833388888888）解出 32 bytes，去 8 字节 PKCS5 padding 后为 24 bytes：
  ZKYm5vSUhvcG9IbXNZTG1pb2
- 与数据侧线索一致，可作为 AesUtil 参数正确性的独立交叉验证。

## 6. 产出

- docs/research/feiniao-aesutil-final.md（本报告）
- docs/research/feiniao-sysuser-plain.json（sysUserStr 明文，39 KB）
- docs/research/feiniao-infoac-plain.json（infoac 明文，39 KB）
- /tmp/feiniao-main.dex（完整主 DEX，7,951,152 B）
- /tmp/feiniao-main-fixed.dex（校验修复副本，可解析 6,772 类）
- /tmp/feiniao-main-smali（完整主 DEX 的 Smali 导出）
- 团队目录副本：feiniao-aesutil-final.md、feiniao-sysuser-plain.json、feiniao-infoac-plain.json、feiniao-main.dex、feiniao-main-fixed.dex

## 7. 备注

- passwordCeShi 不是固定常量：本样本从 SysUserVo.getBeiYong1() 得到 beiYong1beiYong1；换账号/服务端返回会变化，复现时不要写死初始值 beiYonglbeiYong1。
- sysUserStr 由 CommonUtil.setSysUserVo 执行 JSON.toJSONString(SysUserVo) -> AesUtil.enCrypt(json, passwordFeiYun) -> hex -> FileVo 保存；infoac 是服务端返回的同结构用户对象。
- AesUtil 的 hex 输入/输出与 AesUtilBase64/AesUtilBase3/AesUtil3Des 的 Base64 输入不是同一路径，不能混用。
