# 飞鸟听书 2.2612：ptrace 捕获完整主 DEX 与 AesUtil

> 任务：task-54（DexFile::Open/DtcLoader ptrace 抓完整主 DEX）
> 目标：cn.longniu.pages 2.2612
> 产出：docs/research/feiniao-dex-ptrace.md
> 日期：2026-11-29

## 0. 结论摘要

1. **已捕获完整主 DEX**：ptrace 在 libdexfile.so 的 DexFileLoader::OpenCommon（base+0x1ebb0）命中，寄存器 x1=0x7ccf0d0000、x2=0x795330（7,951,152）；已 dump 得到完整 7,951,152 bytes DEX，magic=dex\n037、class_defs=6,772、包含 576 个 cn.ms.pages 类。
2. DEX 文件 SHA-256：2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a；因 ART 运行时对部分字节做了 quickening/内存改写，原始文件的 Adler32 与 header 存储值不一致（stored 0x8d59c24d，计算 0x1cdc1159）。已生成校验修复副本 feiniao-main-fixed.dex（重算 signature/checksum，SHA-256 e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d），androguard 可正常解析 6,772 类。
3. AesUtil 类已在完整 DEX 中确认：
   - 字段：Algorithm、AlgorithmProvider、iv、passwordBeDiDi、passwordCeShi、passwordFeiYun
   - 方法：<clinit>、deCrypt(String)、deCrypt(String,String)、decrypt(String,[B)、enCrypt(String)、enCrypt(String,String)、encrypt(String,[B)、getIv、hexStringToBytes、byteToHexString、charToByte
   - <clinit> 的字段值来自 StubApp.getString2(30/31/1872/1873/1874/1875)；这些是运行时 native 字符串，不在 DEX 明文字符串池中。
4. sysUserStr 与 infoac.data 仍是同一密文体系的 71,072 hex / 35,536 bytes（2,221 个 16 字节块）；前 96 bytes 一致、第 6 块后分叉，SHA-256 分别 115d669b…7551 与 4239831d…3ef8。
5. 由于 StubApp.getString2 的值来自 libjiagu/运行时字符串 map，尚未解出 passwordCeShi 的实际值；但完整 DEX 已拿到，AesUtil 的算法/字段/方法可静态确认，下一步只需 hook StubApp.getString2 或运行 AesUtil 取字段即可完成明文解密。

## 1. ptrace 捕获过程

### 1.1 方法

- 目标：飞鸟 2.2612，进程 cn.longniu.pages。
- 工具：静态 C ptrace tracer；watch libdexfile.so 映射，找到基址后设置两个断点：
  - DexFileLoader::OpenCommon 第一重载：base + 0x1ebb0
  - DexFileLoader::OpenCommon 第二重载：base + 0x206ec
- force-stop 后等待新 PID，attch 主线程，设置断点，继续运行；命中时读取 x0-x7。
- 本机实际命中：
  PID=8032
  libdexfile base=7d9b9c2000
  bp0=7d9b9e0bb0 ok=1
  bp1=7d9b9e26ec ok=1
  HIT tid=8032 pc=7d9b9e0bb0
  x0=7fdbb13898 x1=7ccf0d0000 x2=795330 x3=7fdbb13960
  x4=18d59c24d x5=0 x6=0 x7=0
- x1 是 DEX 数据指针，x2 是 7,951,152 bytes（与候选 file_size 完全一致），dump 成功。

### 1.2 结果

- 原始 DEX：/tmp/feiniao-main.dex，7,951,152 bytes，SHA-256 2b6ac891b357df873753cd19d19ee35cdeefeb31bfb0cd3ecf76310f274f1e8a。
- 解析修复副本：/tmp/feiniao-main-fixed.dex，7,951,152 bytes，SHA-256 e9f3c73a790a0b795ba2e6524c0d925f4b0922dc6b65610e27931ade669a846d。
- 头部：magic dex\n037，file_size 0x795330，class_defs 6,772，string_ids 52,474，method_ids 60,001。
- 类统计：6,772 类；cn.ms.pages 前缀 576 个类（完整主业务远多于此前从内存字符串恢复的 80 个）。

## 2. AesUtil 静态结构

在 feiniao-main-fixed.dex 中找到 Lcn/ms/util/AesUtil;：

字段：
Algorithm Ljava/lang/String;
AlgorithmProvider Ljava/lang/String;
iv Ljava/lang/String;
passwordBeDiDi Ljava/lang/String;
passwordCeShi Ljava/lang/String;
passwordFeiYun Ljava/lang/String;

方法：
<clinit>()V
deCrypt(Ljava/lang/String;)Ljava/lang/String;
deCrypt(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;
decrypt(Ljava/lang/String;[B)[B
enCrypt(Ljava/lang/String;)Ljava/lang/String;
enCrypt(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;
encrypt(Ljava/lang/String;[B)[B
getIv()Ljavax/crypto/spec/IvParameterSpec;
hexStringToBytes(Ljava/lang/String;)[B
byteToHexString([B)Ljava/lang/String;
charToByte(C)B

关键实现（来自 DEX 字节码）：

- <clinit>：
  Algorithm = StubApp.getString2(30)
  AlgorithmProvider = StubApp.getString2(31)
  iv = StubApp.getString2(1872)
  passwordBeDiDi = StubApp.getString2(1873)
  passwordCeShi = StubApp.getString2(1874)
  passwordFeiYun = StubApp.getString2(1875)
- deCrypt(String) 默认使用 passwordBeDiDi。
- deCrypt(String,String)：先 password.getBytes(getString2(388))，再 decrypt(hexString, keyBytes)。
- enCrypt(String,String)：先 password.getBytes("utf-8")，再 encrypt(plain, keyBytes)，最后 byteToHexString。
- encrypt/decrypt：
  SecretKeySpec(keyBytes, Algorithm)
  getIv() 使用 iv 字段
  Cipher.getInstance(AlgorithmProvider)
  encrypt 使用 Cipher.ENCRYPT_MODE，decrypt 使用 DECRYPT_MODE
- hexStringToBytes 将 hex 字符转字节；byteToHexString 输出 hex。

因此 AesUtil 的实际 key/IV 全部由 StubApp.getString2(1872-1875) 决定；这些值不在 DEX 字符串池，必须从运行时 String 表或 hook StubApp.getString2 取。

## 3. sysUserStr / infoac

- DBHelper2.FileVo id=sysUserStr：71,072 hex → 35,536 bytes；SHA-256 115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551；首 16 bytes aa872195fcb9aad212b64e3cfe73e264。
- infoac.data：同为 35,536 bytes；SHA-256 4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835；首 16 bytes 相同。
- 两者前 6 个 16-byte 块（96 bytes）完全一致，第 6 块后分叉；可作为 AesUtil 解码的 oracle：正确 key/IV 应让两边前 96 bytes 解出相同 JSON 头。
- 数据侧线索：AESUtils.CIPHER_AES2 -> dingHao-disk-app；CIPHER_AES2_IZ -> lanZouY-disk-app；MG_KEY=4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e。已试这些候选的 AES/ECB、AES/CBC 及 MD5/SHA256 派生，均无可读 UTF-8/JSON。

## 4. 产出

- docs/research/feiniao-dex-ptrace.md（本报告）
- /tmp/feiniao-main.dex（ptrace 原始完整 DEX，7,951,152 bytes）
- /tmp/feiniao-main-fixed.dex（校验修复副本，可解析 6,772 类）
- /tmp/feiniao-dex-ptrace.log（ptrace 命中日志，若需）
- 团队目录副本：feiniao-main.dex、feiniao-main-fixed.dex、feiniao-dex-ptrace.md

## 5. 未决

1. StubApp.getString2(1872-1875) 的实际字符串尚未从运行时取到；可直接 hook StubApp.getString2 打印返回值，或在应用进程加载 AesUtil 后用反射读静态字段。
2. 取到 passwordCeShi/iv 后，按 AesUtil.deCrypt 的 hexStringToBytes + Cipher 路径即可解 sysUserStr/infoac；注意 AlgorithmProvider 的实际值可能为 AES/CBC/PKCS5Padding、AES/CTR/NoPadding 或 AES/ECB/NoPadding，以 StubApp.getString2(31) 为准。
3. 完整 DEX 已捕获，后续也可直接静态分析 576 个 cn.ms.pages 类的方法/字段，不再受 2MB 匿名区截断限制。
