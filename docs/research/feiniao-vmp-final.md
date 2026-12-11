# 飞鸟听书 2.2612：VMP 主 DEX / 类方法 / infoac 解密补全

> **SUPERSEDED（历史快照）**：本报告是 task-48 中间稿；最终主 DEX 以 `feiniao-dex-ptrace.md` 为准，AesUtil/用户数据以 `feiniao-aesutil-final.md` 为准。

> 任务：task-48（飞鸟 360 Jiagu VMP 主 DEX/类方法 + infoac/sysUserStr 解密）
> 目标：cn.longniu.pages 2.2612（versionCode 22612）
> 产出：docs/research/feiniao-vmp-final.md、docs/research/feiniao-class-methods.txt
> 日期：2026-11-29

## 0. 结论摘要

1. 已从 256MB 主内存快照 /tmp/fei-main.bin 的字符串层恢复 80 个 cn.ms.pages 主业务类名，并生成清单 docs/research/feiniao-class-methods.txt。
2. 主业务 DEX 的加载路径已确认：
   /data/data/cn.longniu.pages/.jiagu/classes.dex
   /data/data/cn.longniu.pages/.jiagu/classes.dex!classes2.dex ～ classes7.dex
   这是 Jiagu 从加密壳 DEX 尾部解出并组合的多 DEX 路径；文件当前已从磁盘消失，进程内仍有 CodeCache/类元数据。
3. process_vm_readv 扫描到主业务 DEX 的 DEX 037 头（例如 0x7d2acba8c0，file_size=7,951,152、class_defs=6,772；另有 5.54MB/6.36MB 等相邻 DEX 头），但该地址位于 2MB anon:libc_malloc 区域末端，只能读到 1.33MB 的头部/前缀；完整字节流被 Jiagu 的按页/分块映射截断，无法拼出完整 DEX。class_defs 表未能完整解析。
4. sysUserStr：FileVo 中为 71,072 hex 字符（35,536 bytes，熵 7.995），与 /sysUserAction/infoac 响应 JSON 的 data 字段同长度、不同内容；infoac 为 200 成功、timestamp 2026-11-29 21:19:35。
5. infoac 请求为 form-urlencoded：value=5ff982ee1f64fde4c67e529a5debe7d2f1b8f6ff446e4354f042333ffa053fd0（64 hex）、bly=178d1da7e51d09d500ce5c50b00e04639b36c0387f95b8fffd6be8fa384bc0001c3c5b1ed3233d838145e3840087658f（128 hex）、signTemp=d045aa52febd81818f6df7ed7ece09dd。响应 data 与 FileVo.sysUserStr 均为 71,072 hex 的高熵密文。
6. 解密尝试：已按 AesUtilBase64/AesUtilBase3/AesUtil3Des 的算法路径尝试 AES/ECB、AES/CBC、DESede/ECB、DESede/CBC，以及候选 key：qwertyuiop、qwertyuioplkjhgfdsamnbvcxz、qwertyasdfghjkl@（由 TsService 的 asdfghjkl@ 拼接规则推导）、12e3ffdb...a870、LVILIUAB、d045aa52... 及其 MD5/SHA256 派生，均未得到可读 JSON/UTF-8 明文。主因是 AesUtil 主类本体在主业务 DEX 内，随 VMP 加密不可用；现有 key 只是字符串候选，不能证明为 sysUserStr 的实际 key。

## 1. 恢复范围与方法

### 1.1 内存快照

- /tmp/fei-main.bin：268,435,456 bytes（256MB），来自运行中 cn.longniu.pages 进程的主堆区快照。
- /tmp/fei-main.strings：5,721,488 bytes，对上述快照执行可打印字符串提取。
- 另用自写 process_vm_readv 扫描器对 PID 11325 的 readable maps 扫描，发现 84 个 DEX 头/片段；主业务相关片段：
  - 0x7d2acba8c0: DEX 037, file_size=7,951,152, class_defs=6,772, string_ids=52,474, method_ids=60,001
  - 0x7d2acbaa10: DEX 037, file_size=5,540,396, class_defs=5,762
  - 0x7d2acbae00: DEX 037, file_size=6,359,288, class_defs=4,921
  - 0x7d2acbaee0: DEX 037, file_size=5,871,580, class_defs=6,605
  - 0x7d2acbb3b0: DEX 037, file_size=7,055,860, class_defs=5,776
  这些地址都落在 0x7d2ac00000-0x7d2ae00000 的 2MB anon:libc_malloc 区域；process_vm_readv 读取到区域边界即被截断，头部后的 data/class_data 不在同一可读映射，导致 DEX checksum 校验失败（不是 DEX 头伪造，而是取到的 DEX 前缀不完整）。
- dexscan 工具额外导出 34 个内存 DEX 文件（含广告 SDK），其中 dex_5/dex_6 有 14/67 个 cn.ms.pages 字符串片段；完整主业务 DEX 仍不在这些导出中。

### 1.2 80 个类

从 /tmp/fei-main.strings 的 cn.ms.pages.* 字符串按首次出现去重，去掉方法后缀 ActivityAiBoFang.onBackPressed 后得到 80 个类名，清单见 docs/research/feiniao-class-methods.txt。代表类：

~~~
cn.ms.pages.ActivityLaunch
cn.ms.pages.ActivityMain
cn.ms.pages.ActivitySheZhi
cn.ms.pages.ActivityZhuanJi
cn.ms.pages.ActivityAiBoFang
cn.ms.pages.ActivityXiaZaiGuanLi
cn.ms.pages.ActivityLingPai
cn.ms.pages.ActivityZhangHaoGuanLi
cn.ms.pages.ActivitySouSuo
cn.ms.pages.ActivityDengLu
cn.ms.pages.ActivityWangPan123
cn.ms.pages.ActivityDaoRuFile / ActivityDaoChuFile / ActivityDaoRuDb / ActivityDaoChuDb
cn.ms.pages.FrameShouYe / FrameJiLu / FrameZhangHao / FremeTuiJian
~~~

### 1.3 方法/字段

/tmp/fei-main.strings 可见的方法名（全局汇总，不是逐类精确签名）：

- Activity 生命周期/交互：onCreate、onStart、onResume、onPause、onStop、onDestroy、onBackPressed、onActivityResult、onClick；另见 onCreated/onResumed/onPaused/onDestroyed 监控日志标签。
- 通用 getter/setter：getBdToken、getAlToken、getBeiYong1/2/3/5/6、getBiaoShi、getDaoQiTime、getDiZhi、getId、getInsertTime、getLingPai、getOperateTime、getPackageName、getPhoneNum、getPzConfiglist、getRoleCode、getRoleName、getStscTimeZong、getTeDiQU、getUnionid、getUserName、getUserNo、getWp123List、getWxFlag、getXiaoXi、getYaoQingMa、getYouXiang、getYuE、getZjGgTime 及对应 set*。
- FileVo/KeyVo 字段与 SQL：id、value、orderNo、inserTime、sysUserStr、liShiListStr、sheZhiVoStr、shaiXuanFlag、jiLiQiDongTime、searchVoStr、albumVoStr、stscTimeZong、stscTimeJinRi、shouCangListStr。
- 由于主 DEX 的 class_defs/class_data 被截断，无法把上述方法名精确归属到每个类的完整描述符；清单中已明确标注“全局方法名，非完整签名”。

## 2. Jiagu VMP 链（与 task-45 衔接）

- APK 的 classes.dex 是 Jiagu stub：4 个类（com.stub.StubApp、com.tianyu.util.Configuration、com.tianyu.util.DtcLoader、com.tianyu.util.a），442 strings / 244 methods。
- 正常 DEX 数据结束于 0x4cc0，尾部 12,782,104 bytes 为高熵加密数据；Shell 内字符串显示：
  /data/data/cn.longniu.pages/.jiagu/classes.dex
  classes2.dex ～ classes7.dex
- libjiagu.so / libjiagu_a64.so：32-bit ARM / AArch64，导入 inflate、mprotect、dlopen、dlsym、mmap、prctl；字符串含 JIAGU_APP_NAME、JIAGU_ENCRYPTED_DEX_NAME、JIAGU_HASH_FILE_NAME、JIAGU_FILE_PATH、libjg_merge.so、libjiagu_vip。
- DtcLoader.init() 负责 libjgdtc.so 与 .jiagu 目录初始化；StubApp 的 attachBaseContext/onCreate 和 interface12(DexFile)/interface17/18/19/199 等接口完成真实 DEX 的内存加载。
- assets/.jgapp = 16 bytes ASCII c826a293e41d6386；.jiagu/.jiagu.lock 为 B66B62D68C8B63988E，两者不是同一 key，具体对应关系仍未恢复。

## 3. sysUserStr / infoac 数据

### 3.1 数据位置与长度

- DBHelper2.db -> FileVo -> id=sysUserStr，value 长度 71,072 字符，全部为 hex；解码后 35,536 bytes。
- infoac 响应 JSON：status=200, message=成功, timestamp=2026-11-29 21:19:35，data 长度 71,072 字符；FileVo.sysUserStr 与 response.data 不同（前 192 字符相同，随后分叉），但两者长度完全一致。
- 原始响应已保存 /tmp/infoac.resp（71,159 bytes）、/tmp/infoac.json；FileVo 值已保存 /tmp/sysUserStr.hex、/tmp/sysUserStr.bin。

### 3.2 infoac 请求

~~~
path: /sysUserAction/infoac
Content-Type: application/x-www-form-urlencoded

sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai
id=zfl8ydi1gxgb
anNiuBiaoZhi=tingShu
value=5ff982ee1f64fde4c67e529a5debe7d2f1b8f6ff446e4354f042333ffa053fd0
bly=178d1da7e51d09d500ce5c50b00e04639b36c0387f95b8fffd6be8fa384bc0001c3c5b1ed3233d838145e3840087658f
oaid=188B9F10C6D54D59A69DFF763EED68DEb88befd146ccb8b08036d135f711296b
signTemp=d045aa52febd81818f6df7ed7ece09dd
~~~

### 3.3 解密尝试

按现有插件代码：
- cn/ms/wai/util/AesUtilBase64：AES/CBC/NoPadding，IV = key 字段；
- cn/ms/wai/util/AesUtilBase3：DESede/CBC/PKCS5Padding，key 由 AesUtil.deCrypt("12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870", AesUtil.passwordCeShi) 生成；
- cn/ms/wai/util/AesUtil3Des：DES/ECB/PKCS5Padding，key 固定 LVILIUAB；
- TsService 的 key 拼接：asdfghjkl@ 长度 10，取 passwordCeShi.substring(0, 16-10) + asdfghjkl@，候选为 qwertyasdfghjkl@（假定 passwordCeShi=qwertyuiop）。

已尝试：
- AES-128/192/256，ECB/CBC，PKCS7/NoPadding，IV=zero/key/first16/1234567890abcdef；
- DESede 16/24-byte 派生 key，ECB/CBC；
- key 直接值、MD5 raw、MD5 hex、SHA256 raw、SHA256 hex、零填充；
- 输入整体、跳过前 16 bytes（IV）两种切分。

结果：没有出现可读 JSON/UTF-8 明文。sysUserStr 熵 7.995，符合 AES/DES 密文而非明文；AesUtil 主类未恢复，不能确认 passwordCeShi 实际值，也不能确认 enCrypt 是否使用 RSA 包装或额外 salt。当前结论是“算法类型高度疑似对称加密，key/IV 仍缺主 DEX 中的 AesUtil 常量”。

### 3.4 候选 key/线索

~~~
passwordCeShi 候选：
- qwertyuiop
- qwertyuioplkjhgfdsamnbvcxz
- qwertyasdfghjkl@  （由 TsService 的 asdfghjkl@ 拼接规则推导）
- 12e3ffdb05dec733f40a307e871e4e7772656607ec1808f0f8b19400f691a870（AesUtilBase3 的 keyTemp）
- LVILIUAB（AesUtil3Des 固定 key）
- d045aa52febd81818f6df7ed7ece09dd（signTemp/MD5 风格）
~~~

## 4. 产出

- docs/research/feiniao-vmp-final.md（本报告）
- docs/research/feiniao-class-methods.txt（80 个 cn.ms.pages 类 + 可读方法/字段清单）
- /tmp/sysUserStr.hex、/tmp/sysUserStr.bin（FileVo.sysUserStr 原始 hex/二进制）
- /tmp/infoac.resp、/tmp/infoac.json（infoac 原始响应/解析）
- /tmp/fei-main.bin、/tmp/fei-main.strings（主内存快照/字符串）

## 5. 未决与后续

1. 主业务 DEX 的真实完整字节仍缺：需要让 Jiagu 解密后的 DEX 以连续可读映射出现（或在 DexFile::Open 时 dump），当前 2MB 匿名区只能取到 DEX 头前缀。
2. AesUtil 主类（cn.ms.util.AesUtil）需要从主 DEX/内存类元数据中恢复其 passwordCeShi/passwordBeDiDi 常量和 enCrypt/deCrypt 实现；否则 sysUserStr/infoac 无法可靠解密。
3. infoac 的 value/bly 可能是二次校验或 RSA/证书相关字段，需结合 AesUtil 与请求构造代码确认。
4. 80 个类的方法/字段目前是 ART 字符串层清单；完整 per-class 签名待主 DEX 恢复后补全。
