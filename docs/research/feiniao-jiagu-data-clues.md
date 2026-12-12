# 飞鸟 .jiagu / KeyVo / DBHelper 数据侧对照

> **SUPERSEDED（历史快照）**：最终主 DEX 以 `feiniao-dex-ptrace.md` 为准；本文件仅保留 .jiagu/数据侧过程证据。

> 协助 task-52（方向 re-native）；只给数据侧证据和 inotify 方案，不生成 feiniao-dex-final.md 主报告。
> 样本：/tmp/feiniao-full/cn.longniu.pages；实时目录：/data/user/0/cn.longniu.pages。

## 一、结论

1. .jiagu 静态目录只有 libjiagu.so 898,284 B 和 libjiagu_64.so 1,109,680 B，.jiagu/oat/arm64 为空，没有 classes*.dex 落盘。
2. 实时进程 maps 有 /data/data/cn.longniu.pages/.jiagu/libjiagu_64.so 的多段映射，但没有 .jiagu/classes*.dex 文件映射，符合主 DEX 只在匿名内存/加固加载器内的判断。
3. files/oat/arm64 只有 2,888 B 的 32.81out.vdex 和 2,836 B 的 33.19out.vdex；files/33.19out.jar 265,272 B，内部 classes.dex 580,152 B，整包解压总量 586,591 B。
4. KeyVo 的 jarVersionTemp=33.19、jarLengthTemp=353763 与当前 33.19out.jar 的 265,272 B / classes.dex 580,152 B 对不上；jarLengthTemp 是服务端/旧包元数据，不宜作为当前 jar 实际长度。
5. KeyVo.userInfoTime=1795956955607（2026-11-29 20:55:55.607）与 FileVo.sysUserStr.inserTime=1795956955317（20:55:55.317）只差 290 ms，说明 sysUserStr 与用户信息更新同批写入；它与 infoac 响应同为 71,072 hex / 35,536 B（详见 feiniao-sysuser-key-clues.md）。
6. KeyVo.oaid、shared_prefs/jg_ids.xml 的 jg_oaid、infoac.req 的 oaid 三者一致（值省略）；这是设备身份，不是 AesUtil 密钥。
7. 设备可用 /system/bin/inotifyd，strace 未安装；静态目录观察 3 秒无事件；实际 force-stop + am start 也只捕获到 libjiagu 的 r/a/0/e 事件，没有 classes*.dex 的 n/m/w 事件。

## 二、.jiagu 目录实测

| 路径 | 类型/大小 | mtime | sha256 |
|---|---|---:|---|
| .jiagu/libjiagu.so | 898,284 B, mode 500 | 2026-11-29 19:59:37 | 5762f6530f3488b410881210f08ad521f65e73df01a4ae72957e85e00824bc85 |
| .jiagu/libjiagu_64.so | ELF64 AArch64, 1,109,680 B, mode 500 | 2026-11-29 19:59:37 | 0dc259a5662ccac7aa72d11be728dd035c4432eb16827874e784fa0281d516be |
| .jiagu/oat | 目录 | 2026-09-14 08:40 | — |
| .jiagu/oat/arm64 | 空目录 | 2026-09-14 08:40 | — |
| files/.jiagu.lock | 27 B（8 个 0 + 16 hex + NUL） | 2026-09-14 08:42 | — |
| .oabugaij/.fsgkea | 1 B，内容 # | 2026-09-14 08:40 | — |

libjiagu_64.so ELF：Class ELF64、Machine AArch64、Type DYN、entry 0x2760、10 个 program headers、4 个 section headers。字符串只有 JIAGU_ENCRYPTED_DEX_NAME、JIAGU_HASH_FILE_NAME、libjiagu_vip 等加载器标记，没有 Java 类名、AesUtil、passwordCeShi。

实时设备 .jiagu 的 libjiagu.so 898,284 B、libjiagu_64.so 1,109,680 B，mtime 19:59；oat/arm64 为空；实时 libjiagu_64.so sha256 与快照一致。

实时进程 maps（示例 PID 13369）：
- 7cda0b6000-7cda0b7000 r-xp 00004000 .../.jiagu/libjiagu_64.so
- 7cda0b7000-7cda0d3000 r-xp 00005000 .../.jiagu/libjiagu_64.so
- 7cda0e5000-7cda1bd000 rw-p 00023000 .../.jiagu/libjiagu_64.so
- 7cda3a2000-7cda3ab000 r-xp 000fc000 .../.jiagu/libjiagu_64.so
- 没有 .jiagu/classes*.dex 的文件映射。

## 三、files/oat 与 33.19out.jar

| 文件 | 大小 | sha256 | 说明 |
|---|---:|---|---|
| files/33.19out.jar | 265,272 | fd87a84b22b14edffd5cdd61c335034668f287a37c6e90a6ba8d40f6b2ffff45 | 33 entries；classes.dex 580,152 B，压缩 258,932 B；解压总量 586,591 B |
| files/oat/arm64/33.19out.vdex | 2,836 | b75d63028702c4225d0fe96e8af864aeadd295c2146b0b60f543d88f7f16d4f3 | 仅 oat 产物，无业务类 |
| files/oat/arm64/32.81out.vdex | 2,888 | d9e6daede80dfe2260c23dbb2c22baf3cacae9489dd98087c7ddd88403a58b22 | 旧版 32.81 的 oat 产物 |
| files/33.19out.jar.cur.prof | 0 | — | 空 profile |

33.19out.jar 的 MANIFEST：Dex-Location: classes.dex、Created-By: Apache Maven 3.3.9 + dx 1.16、Built-Jdk 1.8.0_131。jar 内没有 cn/ms/util/AesUtil 的 class_def，只有字符串/字段引用（见 feiniao-sysuser-key-clues.md）。

## 四、KeyVo / DBHelper 对照

设备实际包：cn.longniu.pages versionName=2.2612 / versionCode=22612 / arm64-v8a；shared_prefs/tbs_download_config.xml 的 app_versionname=2.2609 / 22609 是旧缓存/迁移残留，不宜作为当前版本判据。

KeyVo 32 键中与 jar/加固有关的只有：
- jarVersionTemp=33.19
- jarLengthTemp=353763

当前 jar 实际 265,272 B；内部 classes.dex 580,152 B；整包解压 586,591 B；三者都不等于 353,763。因此 jarLengthTemp 不宜作为当前文件校验值，可能是服务端旧包长度或加密前长度。其余 jieKouDate 是专辑接口缓存日期，与 jar 无关。

用户/设备侧：
- FileVo.sysUserStr：orderNo=0、inserTime=1795956955317（20:55:55.317）、value 长 71,072 hex 字符、解码 35,536 B。
- KeyVo.userInfoTime=1795956955607（20:55:55.607），比 FileVo 写入晚 290 ms。
- KeyVo.chaPingTime=1795956956536（20:55:56.536）、bo2TongZhiTime=1795956973091（20:56:13.091）。
- 说明 sysUserStr 是 App 启动/用户信息更新时同批写入，不是孤立旧数据；infoac 响应 data 与它同为 71,072 hex（详见 feiniao-sysuser-key-clues.md）。
- KeyVo.oaid 64 hex；jg_ids.xml 的 jg_oaid 同值；infoac.req 的 oaid 同值（原值省略）。
- KeyVo.LianLuStr=logUrl=http://81.70.179.142；infoac/fnts.top 属于更新/接口域名体系。
- KeyVo 没有 passwordCeShi、AesUtil、classes.dex、libjiagu 字段；这些属于代码/加固层。

DBHelper2 表：FileVo 12 行（sysUserStr + tingXxlClickCiShu + 10 个 huanting 音频）、ZhuanJiVo 24 行/467 条、SouSuoVo 6 组、KanShuVo/ShouCangVo 为空。它们只能作为运行时序/用户状态参照，不宜直接提供 .jiagu 解包文件。

快照 DBHelper1.db 28,672 B / DBHelper2.db 307,200 B；实时 DBHelper1.db 28,672 B / DBHelper2.db 348,160 B（22:54）。快照后 App 仍有 DB 写入或 WAL/checkpoint，数据侧对照以 /tmp 快照为准，实时库只用于时序核对。

## 五、.jiagu inotify 方案

工具事实：
- Android /system/bin/inotifyd 存在（Toybox 0.8.12-android），支持 a/c/e/w/r/D/M/0/u/o/x 和目录 m/y/n/d 事件。
- 设备没有 strace；宿主也没有 inotifywait/strace。不宜假设 strace 可用。
- root_exec 可写 /data/local/tmp 日志。

基线观察：
    rm -f /data/local/tmp/jiagu-watch.log
    inotifyd - /data/user/0/cn.longniu.pages/.jiagu /data/user/0/cn.longniu.pages/.jiagu/oat/arm64 > /data/local/tmp/jiagu-watch.log 2>&1 &
    p=$!; sleep 3; kill $p
结果：日志为空；目录仍只有 libjiagu*.so 和空 oat/arm64。at-rest 不产生 classes*.dex，必须在 force-stop/启动瞬间抓。

2026-11-29 22:59 前后实际做了一次 force-stop + am start 捕获，inotifyd 日志（/data/local/tmp/jiagu-watch.log）显示：
- 0 /data/user/0/cn.longniu.pages/.jiagu libjiagu_64.so
- r /data/user/0/cn.longniu.pages/.jiagu libjiagu.so
- a、0、e 同目录 libjiagu.so
- r、a、0、e 同目录 libjiagu_64.so
- r /data/user/0/cn.longniu.pages/.jiagu/oat/arm64，随后 0 同目录
没有任何 n（create）/m（moved in）/w（close writable）事件；.jiagu/oat/arm64 仍为空。说明本次启动只打开了两个 libjiagu 库，没有把 classes*.dex 写到 .jiagu；主 DEX 若存在，仍在匿名内存或 DexFile 内部。

force-stop / am start 捕获流程：
1. 确认包名/Activity：cn.longniu.pages / cn.ms.pages.ActivityLaunch（dumpsys 已确认）。
2. 后台启动 inotifyd 监视 .jiagu 与 .jiagu/oat/arm64，日志写 /data/local/tmp/jiagu-watch.log。
3. am force-stop cn.longniu.pages，等待 1~2 秒；再 am start -n cn.longniu.pages/cn.ms.pages.ActivityLaunch。
4. 日志里出现 n（create）/m（moved in）/w（close writable）事件时，立刻复制 classes*.dex 到 /data/local/tmp/ 并记录 sha256、ls -l。
5. 如果文件出现后瞬间消失，用 inotifyd 的 w 事件触发复制，不要轮询。
6. 同时保留 dmesg | grep -i jiagu 与 logcat -d | grep -iE 'jiagu|dex|DtcLoader'。

备选（inotify 无文件落地）：
- 看 /proc/<pid>/maps 的 libjiagu_64.so 与匿名 rw-p 2MB 区域；
- hook DexFile::Open / DtcLoader（re-native 主任务）；
- 不要只盯 .jiagu/classes*.dex：实际 maps 没有该文件映射，主 DEX 可能只在内存 buffer。

## 六、给 re-native

1. .jiagu 静态目录无 classes*.dex，只有 libjiagu.so / libjiagu_64.so 和空 oat；实时 maps 只有 libjiagu 映射，符合 DEX 在匿名内存的判断。
2. KeyVo 的 jarVersionTemp/jarLengthTemp 不宜作为当前 jar 实际校验值；当前 jar 265,272 B，内部 classes.dex 580,152 B。
3. sysUserStr 与 userInfoTime 同批写入（20:55:55.3~.6），sysUserStr 与 infoac 响应同长 71,072 hex；AesUtil 明文线索见 feiniao-sysuser-key-clues.md（CIPHER_AES2→dingHao-disk-app、CIPHER_AES2_IZ→lanZouY-disk-app、MG_PKEY2 为 RSA 公钥；AesUtil class_def 不在可读 DEX）。
4. 优先在 force-stop/am start 时用 inotifyd 抓 .jiagu 与 .jiagu/oat/arm64 的 n/w 事件；若 3~5 秒内无文件，直接转 hook DexFile::Open/DtcLoader。

> 本文件只做数据侧证据与捕获方案，不生成 feiniao-dex-final.md 主报告。
