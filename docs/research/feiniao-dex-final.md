# 飞鸟听书 2.2612：主 DEX 最终捕获 / AesUtil 收尾

> **SUPERSEDED（历史快照）**：已归档：task-52 中间稿；完整 DEX 以 `feiniao-dex-ptrace.md` 为准。

> **已归档**：本报告是 task-52 的中间稿；task-54 已通过 ptrace 捕获完整主 DEX，结论以 `feiniao-dex-ptrace.md` 为准。

> 任务：task-52（飞鸟完整主 DEX + AesUtil）
> 目标：cn.longniu.pages 2.2612
> 产出：docs/research/feiniao-dex-final.md
> 关联：docs/research/feiniao-class-methods.txt

## 0. 结论

1. 已部署 inotify watcher 监视 /data/user/0/cn.longniu.pages/.jiagu，并 force-stop、清理 .jiagu.lock/oat 后重启。监视结果只有 libjiagu.so、libjiagu_64.so 事件，没有捕获 classes*.dex 的 create/close_write/moved_to；.jiagu 目录仍只有 libjiagu.so、libjiagu_64.so、oat/arm64。说明 Jiagu 在本机不把主 DEX 落盘，而是匿名内存解密/加载。
2. 主 DEX 候选头仍在 /tmp/fei-dexregion.bin 的 0x1038c0：DEX 037、file_size=7,951,152、class_defs=6,772、string_ids=52,474、method_ids=60,001；对应 0x7d2ac00000-0x7d2ae00000 的 2MB anon:libc_malloc。头位于区域末端，class_defs_off=0x12aa90、data_off=0x15f910 超出映射，process_vm_readv 跨块拼接仍无法得到完整 7.95MB DEX。
3. /tmp/fei-dex-mainhead.dex 是按 header 长度生成的尝试文件（7,951,152 bytes，含 9 个 dex magic，Adler32 失败），不能作为 DEX。
4. 应用进程当前 map 中无 classes*.dex / .jiagu 文件路径，只有 libdexfile.so、libjiagu 和匿名 libc_malloc；完整 DEX 需要 DexFile::Open/DtcLoader/libjiagu 运行时 hook。
5. Lcn/ms/util/AesUtil 的 class_def 不在 31 个可读 DEX、33.19out.jar 或 33.19out 110 类中，只有引用。DBHelper1.KeyVo 无 passwordCeShi/AesUtil 明文字段；AesUtil.passwordCeShi 仍未恢复。
6. sysUserStr 与 infoac.data 均为 71,072 hex 字符（35,536 bytes，2,221 个 16-byte 块）；前 6 块相同、第 6 块后分叉。SHA-256 分别 115d669b…7551、4239831d…3ef8。已按 AESUtils 的 dingHao-disk-app、lanZouY-disk-app、MG_KEY、12e3ffdb…、LVILIUAB 等候选测试 AES/ECB、AES/CBC，并用前 96 bytes oracle，均未得到 UTF-8/JSON。

## 1. inotify 实验

- watcher 日志：WATCH /data/user/0/cn.longniu.pages/.jiagu -> /data/local/tmp/fei-watch；仅 EV 8 00000004 libjiagu.so、libjiagu_64.so。
- force-stop/清理/重启后 /data/user/0/cn.longniu.pages/.jiagu 仍只有 libjiagu.so、libjiagu_64.so、oat/arm64（空）；没有 classes.dex 或 classes2..7.dex。
- 结论：文件不落盘，inotify 不能捕获；需 ptrace/hook DexFile::Open 或 libjiagu/DtcLoader。

## 2. 主 DEX 跨块结果

- /tmp/fei-dexregion.bin 2,097,152 bytes，区域基址 0x7d2ac00000；0x1038c0 处 DEX 头：
  magic dex\n037
  file_size 0x795330 = 7,951,152
  header_size 0x70
  string_ids_size 52,474
  class_defs_size 6,772
  class_defs_off 0x12aa90
  data_off 0x15f910
  data_size 0x62f020
  method_ids_size 60,001
- 同区域另有 file_size 5,540,396/class_defs 5,762、6,359,288/4,921、5,871,580/6,605 等 DEX 037 头。
- dexscan 在 PID 31068 导出 34 个 DEX，无完整主 DEX；dex_5/dex_6 仅 14/67 个 cn.ms.pages 字符串片段。
- 0x1038c0 距 2MB 区域末尾约 1.0MB；class_defs table 1.22MB、data 段 1.43MB 均超出映射；相邻是 guard/stack/so，process_vm_readv 读取到边界即结束。

## 3. 密文与 key 线索

- FileVo.sysUserStr：35,536 bytes；SHA-256 115d669bcafdf281a1cef003601cb2cb3377df498b5bc2f4bd50724330375551；首块 aa872195fcb9aad212b64e3cfe73e264。
- infoac.data：35,536 bytes；SHA-256 4239831d9732703b5006f462e49186da11fd07cfbb600ab15abc40423b3ef835；首块相同。
- 前 96 bytes 相同，第 6 块后分叉；可用作 key/模式 oracle。
- AESUtils 线索：CIPHER_AES2 -> dingHao-disk-app；CIPHER_AES2_IZ -> lanZouY-disk-app；MG_KEY=4ea5c508a6566e76240543f8feb06fd457777be39549c4016436afda65d2330e；AESUtils.encrypt2Hex 默认 CIPHER_AES0=dingHao-disk-app，AES/ECB/PKCS5。
- AesUtilBase64：AES/CBC/NoPadding+Base64；AesUtilBase3：DESede/CBC/PKCS5、IV 01234567、key 由 AesUtil.deCrypt("12e3ffdb…a870", passwordCeShi) 派生；AesUtil3Des：DES/ECB/PKCS5、LVILIUAB。
- 已测试 dingHao-disk-app、lanZouY-disk-app、MG_KEY、12e3ffdb…、LVILIUAB 及 MD5/SHA256 派生的 AES/ECB、AES/CBC，并用前 96B oracle；无 UTF-8/JSON。

## 4. 产出

- docs/research/feiniao-dex-final.md（本报告）
- docs/research/feiniao-class-methods.txt（80 个 cn.ms.pages 类 + 可读方法/字段）
- /tmp/fei-dexregion.bin（2MB 主 DEX 区域）
- /tmp/fei-dex-mainhead.dex（尝试文件，不可解析，仅证据）
- /tmp/feiniao-jwatch.log、/sdcard/Download/feiniao-jwatch.log（inotify 日志）
- /tmp/sysUserStr.hex、/tmp/sysUserStr.bin、/tmp/infoac.resp、/tmp/infoac.json

## 5. 未决

1. 完整主 DEX：需要 DexFile::Open/DtcLoader/libjiagu hook 或按匿名 2MB 分块对象关系抓取；inotify 已证明文件不落盘。
2. AesUtil 的 passwordCeShi/passwordBeDiDi 常量与 enCrypt/deCrypt 实现仍未恢复；需主 DEX 恢复后直接 dump，或运行时 hook 取实参。
3. sysUserStr/infoac 目前只有密文结构、SHA-256、key 候选和 oracle，尚无合法明文。
