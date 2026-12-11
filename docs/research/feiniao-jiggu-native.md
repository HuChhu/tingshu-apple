# 飞鸟听书 2.2612：Jiagu 外壳 / 真实 DEX / native 分析

> 任务：task-45（飞鸟听书 Jiagu 外壳/真实 DEX/native）
> 目标 APK：/root/.dsh/attachments/v1/files/93/93138ed6d097411cd3ca028ef42c13576b399f060290b9e3cd49b659cddca70e/2.2612.apk
> 内存 DEX 目录：/tmp/feiniao-dex（31 个文件）
> 产出日期：2026-11-29
> 配套索引：docs/research/feiniao-dex-index.txt

## 0. 结论摘要

1. **APK 是 360 Jiagu 加固壳**：
   - 包名 cn.longniu.pages，应用名「飞鸟听书」，versionName 2.2612 / versionCode 22612，minSdk 24 / targetSdk 30。
   - APK 的 classes.dex 只有 **4 个类 / 442 个字符串 / 244 个方法**，是典型 Jiagu stub：
     com.stub.StubApp、com.tianyu.util.Configuration、com.tianyu.util.DtcLoader、com.tianyu.util.a。
   - classes.dex 头部声明 file_size=12,801,752；正常 DEX 数据在 data_off=0x18d4、data_size=13,292 处结束于 0x4cc0；从 0x4cc0 到文件尾有 **12,782,104 bytes 高熵数据（7.91～8.0 bit/byte）**，开头 71 68 00 01 ...，不是 DEX/ZIP/明文；这是 Jiagu 加密的真实业务负载。
2. **壳加载链**：
   - Manifest 的 application 是 com.stub.StubApp，主 Activity 是 cn.ms.pages.ActivityLaunch（193 个 activity 声明）。
   - StubApp 内含 attachBaseContext、onCreate、ChangeTopApplication、getSoPath1/2、interface12(DexFile)、interface17/18/19/199 等大量 native 转发方法；DtcLoader.init() 负责 .jiagu/libjgdtc.so 初始化。
   - assets/libjiagu.so（898,284 bytes，32-bit ARM）与 assets/libjiagu_a64.so（1,109,680 bytes，AArch64）是壳本体；应用私有目录 .jiagu/libjiagu.so、.jiagu/libjiagu_64.so 是运行时副本。
   - libjiagu 字符串包含 JIAGU_APP_NAME、JIAGU_SO_BASE_NAME、JIAGU_ENCRYPTED_DEX_NAME、JIAGU_HASH_FILE_NAME、JIAGU_FILE_PATH、com/stub/StubApp、libjg_merge.so、libjiagu_vip；导入 inflate/inflateInit_/inflateEnd、mprotect、dlopen/dlsym、mmap、prctl、inotify_init 等，符合“解压+解密+内存加载 DEX”的壳行为。
   - assets/.jgapp 是 16 字节 ASCII token：c826a293e41d6386；与包名/版本/文件哈希均不对应，具体作为 Jiagu app token 使用，未在静态层证明是 DEX key。
3. **31 个内存 DEX 中没有真实业务 DEX**：
   - 全部 31 个文件搜索 Lcn/ms/pages、cn.ms.pages、ActivityLaunch 均为 **0 命中**。
   - 其中 dex_18、dex_23 是 Jiagu shell classes.dex 副本；dex_20 是 APK 内存镜像（前 12,801,752 B 为 shell DEX，尾部是 ZIP）；dex_27 是 33.19out.jar 插件 DEX；其余主要是 ByteDance/Pangle、Kwai、Tencent GDT、TQ Gateway 等广告/SDK DEX，以及若干内存碎片。
   - 结论：**真实 cn.ms.pages 业务 DEX 未被这 31 个内存 dump 捕获**；业务类很可能被 Jiagu 加密/虚拟化（Dex2C/VMP）或以非普通 DEX 形式加载。不能从该 dump 恢复 App 的主界面 class/method。
4. **33.19out.jar 是独立的源插件更新包，不是主 App DEX**：
   - 文件 files/33.19out.jar 265,272 bytes，33 个 ZIP 条目，classes.dex 580,152 bytes / 110 个类。
   - Maven 元数据：groupId/artifactId feiYunWaiBu，version 1.2，构建日期 Sat Nov 14 19:48:46 CST 2026；Manifest 声明 Dex-Location: classes.dex。
   - 插件类为 cn.ms.wai.*（小凡/小库/小蓝等书源服务，含 TingyouDecrypt 的 XChaCha20/Poly1305 响应解密），不是 cn.ms.pages 主业务。
   - DBHelper1.db 的 KeyVo 记录 jarVersionTemp=33.19、jarLengthTemp=353763、zhuiGengDate=2026-11-29；本地实际 jar 大小 265,272，jarLengthTemp 与本地文件大小不一致，说明它是服务器侧/旧版本的长度记录，不能直接当本地 jar 长度。
   - files/oat/arm64/33.19out.vdex 2,836 bytes，另有上一版本 32.81out.vdex 2,888 bytes，说明插件 jar 由 ART 编译/优化缓存；files/.tmp/2-6.5.0.zip 是另一个 Kuaishou Weapon 6.5.0 插件包（com.kuaishou.weapon.p0），不要与 33.19 源插件混淆。
5. Native 侧除 Jiagu 外还包含 Pangle/ByteDance、Kwai、Tencent GDT 等广告与安全 SDK；完整列表见第 5 节。

## 1. 样本信息与哈希

### 1.1 APK

| 项 | 值 |
|---|---|
| 文件 | 2.2612.apk |
| 大小 | 28,732,547 bytes |
| SHA-256 | 93138ed6d097411cd3ca028ef42c13576b399f060290b9e3cd49b659cddca70e |
| 包名 | cn.longniu.pages |
| 应用名 | 飞鸟听书 |
| versionName / versionCode | 2.2612 / 22612 |
| minSdk / targetSdk | 24 / 30 |
| Application | com.stub.StubApp |
| MainActivity | cn.ms.pages.ActivityLaunch |
| Activity 数 | 193 |
| ZIP 条目数 | 1,546 |

### 1.2 关键文件

| 文件 | 大小 | SHA-256 |
|---|---:|---|
| classes.dex | 12,801,752 | e9d19de116820b4cd2171ac724986c879aff8ea77e13bf3b2549cc6e43863404 |
| assets/libjiagu.so | 898,284 | 5762f6530f3488b410881210f08ad521f65e73df01a4ae72957e85e00824bc85 |
| assets/libjiagu_a64.so | 1,109,680 | 0dc259a5662ccac7aa72d11be728dd035c4432eb16827874e784fa0281d516be |
| assets/.jgapp | 16 | 9276b4078f048e1acb3f741ddcc7406c5c2ad95a144bde6af2293aa541759bd5 |
| assets/zlsioh.dat | 56,524 | 6dbf4e0c5d63848f6e884b06943ce1e40b3e867a76e43c0ed97e743dbf4b5b61 |
| assets/supplierconfig.json | 213 | 8741f9cbe3659a1e5840cd0a99c64ad095fd79019af39cbb866894daa62907d9 |
| files/33.19out.jar | 265,272 | fd87a84b22b14edffd5cdd61c335034668f287a37c6e90a6ba8d40f6b2ffff45 |
| files/.tmp/2-6.5.0.zip | 341,009 | e4d39680a5101c98e2d236bae9eeb2956d7ad6e671972f096d1842d58f27a68b |

## 2. Jiagu 外壳分析

### 2.1 classes.dex 结构

classes.dex 文件头：

~~~
magic              dex\n035
file_size          0x00c356d8 = 12,801,752
header_size        0x70
string_ids_size    442
type_ids_size      71
proto_ids_size     160
field_ids_size     24
method_ids_size    244
class_defs_size    4
data_size          0x33ec = 13,292
data_off           0x18d4
data_end           0x18d4 + 0x33ec = 0x4cc0
~~~

从 0x4cc0 到文件尾：12,782,104 bytes，首 64 bytes：

~~~
71 68 00 01 0e 0a c3 00 bf 10 0e 00 d6 ed c6 c6
c0 c6 c6 c6 b6 c6 c6 c6 07 f6 f6 0d 03 ff e5 9e
94 90 e7 94 9f 95 e3 92 97 e2 90 95 9e 90 d6 ed
c6 c6 ca c6 c6 c6 bc c6 c6 c6 e7 e5 d2 ef d0 ef
~~~

熵值：0x4cc0 约 7.918，后续 1MB 块为 8.0；整个尾段不是 DEX/ZIP/明文，判断为 Jiagu 加密负载。classes.dex 的 4 个壳类为：

~~~
Lcom/stub/StubApp;
Lcom/tianyu/util/Configuration;
Lcom/tianyu/util/DtcLoader;
Lcom/tianyu/util/a;
~~~

StubApp 关键方法与字段（节选）：

~~~
attachBaseContext(Landroid/content/Context;)V
onCreate()V
ChangeTopApplication()V
getSoPath1()Ljava/lang/String;
getSoPath2()Ljava/lang/String;
interface12(Ldalvik/system/DexFile;)Ljava/util/Enumeration;
interface17(Landroid/content/res/AssetManager;Ljava/lang/String;)Landroid/content/res/AssetFileDescriptor;
interface18(Ljava/lang/Class;Ljava/lang/String;)Ljava/io/InputStream;
interface19(Ljava/lang/ClassLoader;Ljava/lang/String;)Ljava/io/InputStream;
interface199(Landroid/content/res/AssetManager;Ljava/lang/String;)Ljava/io/InputStream;
n0110()V ... n1113333(...) ...
fields: loadFromLib, needX86Bridge, strEntryApplication, isIsolated ...
~~~

DtcLoader 有 a()Ljava/lang/String; 与 init()V；Configuration 只有 ENABLE_CRASH_REPORT、ENABLE_PT 两个开关。
classes.dex 字符串还包含：

~~~
/.jiagu
/data/data/cn.longniu.pages/lib/libjgdtc.so
/libjgdtc.so
jiagu
jiagu_x86
libjiagu
~~~

### 2.2 Jiagu native 库

| 项 | libjiagu.so | libjiagu_a64.so |
|---|---|---|
| 架构 | ELF32 ARM | ELF64 AArch64 |
| 大小 | 898,284 | 1,109,680 |
| SONAME | libjiagu.so | libjiagu.so |
| 依赖 | liblog/libz/libstdc++/libc/libm/libdl | 同左 |
| 入口/JNI 相关字符串 | JNI_OoLoad、_Z9__arm_a_1P7_JavaVMP7_JNIEnvPvRi、JNI_OnLoad | 同左 |
| 配置字符串 | JIAGU_APP_NAME、JIAGU_SO_BASE_NAME、JIAGU_ENCRYPTED_DEX_NAME、JIAGU_HASH_FILE_NAME、JIAGU_FILE_PATH、libjg_merge.so、libjiagu_vip、libjiagu_vip_enc.so、libijmDataEncryption | 同左 |

libjiagu 的导入/字符串还出现 inflate、inflateInit_、inflateEnd、mprotect、dlopen、dlsym、mmap、prctl、inotify_init，以及 C++ 的 DynCryptor、__arm_c 等名字，说明它不是普通 JNI 业务库，而是带解压、内存改权限、动态加载和反调试/保护逻辑的壳。

### 2.3 加载链（推断）

1. Android 启动时加载 Manifest 指定的 com.stub.StubApp；StubApp.attachBaseContext/onCreate 先于真实 Application 执行。
2. StubApp 通过 DtcLoader.init() 准备 /data/data/cn.longniu.pages/lib/libjgdtc.so，并从 assets / .jiagu 复制 libjiagu*.so；运行目录 .jiagu 中实际存在 libjiagu.so 与 libjiagu_64.so。
3. libjiagu 读取 classes.dex 尾部的 12.78MB 加密负载（也可能通过 assets/.jgapp 的 16 字节 token 绑定 App），用 inflate/DynCryptor 类逻辑解密解压，再用 mprotect/dlopen/DexFile 接口把真实 DEX 映射进进程。
4. StubApp.interface12 返回 DexFile 枚举，interface17/18/19/199 代理 AssetManager/ClassLoader 读取，n011... 方法族是壳对 Activity/Application 生命周期的 native 转发；真实 cn.ms.pages 类由壳在运行时接管。
5. .jiagu/.jiagu.lock 27 bytes：前 8 个 NUL + ASCII B66B62D68C8B63988E + NUL，像是运行时的锁/校验 token；assets/.jgapp 的 c826a293e41d6386 与它不同，不能把两者当同一密钥。

由于 libjiagu 已 strip、核心逻辑在加密/混淆 native 代码中，静态层只能确认上述路径和常量；未直接还原出 DEX 解密算法/key/IV。

## 3. 31 个内存 DEX 的结果

完整逐文件索引见 docs/research/feiniao-dex-index.txt。这里给出结论和代表项：

| 文件 | 大小 | 主要包 | 结论 |
|---|---:|---|---|
| dex_18 / dex_23 | 12,805,016 | com/tianyu/util | Jiagu 壳 classes.dex 副本；前 12,801,752 B 与 /tmp/feiniao/classes.dex 完全相同 |
| dex_20 | 24,822,680 | com/tianyu/util + ZIP | APK 内存镜像；前 12,801,752 B 是壳 DEX，尾部是 ZIP（AndroidManifest/resources/classes.dex），不是独立 DEX |
| dex_27 | 581,632 | cn/ms/wai | 33.19out.jar 插件 classes.dex（110 类） |
| dex_15 | 8,228,864 | com/byaztp | ByteDance/Pangle 广告混淆层（TTBaseVideoActivity 等，8507 classlike） |
| dex_0/1/5/7/8/10 | 9.9–12.5MB | com/bytedance / com/lynx | ByteDance/Pangle 广告 SDK |
| dex_13/25 | 7.1MB / 348KB | com/kwad | Kwai 广告 SDK |
| dex_12 | 16MB（含两段 DEX） | com/qq/e + com/android/gdt | Tencent GDT 广告；第二段 DEX @0xc37000，3,572 类 |
| dex_19/22 | 0.99MB / 1.59MB | com/tq/gateway 为主 | TQ Gateway/内存碎片；22 的 header 异常但 strings 有 8,085 个 gateway classlike |
| dex_29/30 | 19KB / 3.7MB | 无有效业务包 | 失效 header / 内存碎片；dex_30 的 38 个 dex magic 是噪声假阳 |

业务类检索结果（31 个文件全部）：

~~~
Lcn/ms/pages      0
cn.ms.pages       0
ActivityLaunch    0
~~~

说明：
- 没有任何内存 DEX 含 cn.ms.pages 主业务类；ActivityLaunch 只在 AndroidManifest/壳的代理声明中出现，不在这些 DEX 的 class_defs/字符串中。
- 因此这 31 个 dump 不足以恢复飞鸟主 App 的 class/method。它们主要是壳、广告 SDK、插件和内存碎片；真实业务 DEX 很可能被 Jiagu 以 Dex2C/VM 方式保护，或没有被当前 dump 工具捕获。
- VDEX 侧同样没有主业务：仅有 files/oat/arm64/33.19out.vdex（2,836 bytes）与旧 32.81out.vdex（2,888 bytes），属于插件优化缓存；cache/oat_primary/arm64/base.art 只有 16,512 bytes，未发现 base.vdex 或主业务 VDEX。
- dex_14/15 的 com/byaztp 不是主业务包：其中能看到 TTBaseVideoActivity、Pangle 广告字段等，归为 ByteDance/Pangle 混淆层。

## 4. 插件更新机制：33.19out.jar

### 4.1 jar 内容

| 项 | 值 |
|---|---|
| 路径 | files/33.19out.jar |
| 大小 | 265,272 bytes |
| ZIP 条目 | 33 |
| classes.dex | 580,152 bytes（ZIP 内压缩 258,932） |
| 类数 | 110 |
| Maven 坐标 | feiYunWaiBu:feiYunWaiBu:1.2 |
| 构建时间 | Sat Nov 14 19:48:46 CST 2026 |
| Manifest | Dex-Location: classes.dex；Created-By: Apache Maven 3.3.9 + dx 1.16 |
| 主要包 | cn.ms.wai.*（小凡/小库/小蓝等源服务；TingyouDecrypt 内含 XChaCha20/Poly1305） |

33.19out.jar 是“源插件”jar，不是主 App 的 classes.dex。其中的 cn.ms.wai.ting.xiaoti.TingyouDecrypt 方法包括 decryptResponse(String,String)、chachaBlock、hchacha20、chachaCipher、incrementCounter，说明插件本身带一套听书源响应解密实现。

### 4.2 版本/长度记录

DBHelper1.db 的 KeyVo 表（id/value 两列）中可直接读到：

~~~
jarVersionTemp = 33.19
jarLengthTemp  = 353763
zhuiGengDate   = 2026-11-29
~~~

- files/33.19out.jar 实际大小 265,272，与 jarLengthTemp=353763 不一致；jarLengthTemp 可能是服务端下载记录/旧版本/解密前的长度，不能把它当成本地 jar 的当前文件长度。
- files/oat/arm64/33.19out.vdex 2,836 bytes（上一版本 32.81out.vdex 2,888 bytes）说明插件 jar 被 ART 编译/优化缓存。
- files/oat/33.19out.jar.cur.prof 为 0 bytes，说明当前 profile 尚未生成或没有采样。

### 4.3 更新推断

1. 更新器从服务端获取 33.19 版本的 jar，落盘为 files/33.19out.jar，并把 jarVersionTemp、jarLengthTemp、zhuiGengDate 写入 DBHelper1.KeyVo。
2. 通过 DexClassLoader/ART 对 jar 的 classes.dex 做加载与 vdex 优化；files/oat/arm64/33.19out.vdex 是这一过程的产物，旧 32.81out.vdex 作为上一版本缓存保留。
3. 插件为 cn.ms.wai.* 源服务集合，不是主 App 主业务；主 App 的 cn.ms.pages 仍由 Jiagu 壳加载。
4. files/.tmp/2-6.5.0.zip 是另一条更新链：有效 APK，包名 com.kuaishou.weapon.p0、versionName 6.5.0、versionCode 1，含 lib/arm64-v8a/libweapon.so 751,504 bytes（Kuaishou Weapon 安全/反作弊 SDK），不是 33.19out.jar 本体。

## 5. Native 库清单与职责

APK lib/arm64-v8a 主要文件：

| 库 | 大小 | 推断职责 |
|---|---:|---|
| libjiagu_a64.so | 1,109,680 | 360 Jiagu 64-bit 壳本体 |
| libX86Bridge.so | 67,072 | Jiagu x86 桥接 |
| libBugly.so | 190,656 | 腾讯 Bugly 崩溃上报 |
| libPglbizssdk_ml.so | 1,120,656 | Pangle 广告 SDK |
| libavmdl_lite.so | 747,584 | ByteDance 音视频/模型轻量库 |
| libmaparmor.so | 5,824 | Pangle/地图保护小库 |
| libpanglearmor.so | 264,720 | Pangle 加固/反调试 |
| libpangleflipped.so | 7,384 | Pangle flipped 插件 |
| libplt-base.so | 376,632 | Pangle/TikTok base 库 |
| libsecsdk.so | 349,040 | 安全/解释器加固 SDK（JNI_OnLoad + .cd* 导出） |
| libsgcore.so | 88,264 | 安全/监控核心（名称推断） |
| libti-monitor.so | 115,872 | 监控/埋点库（名称推断） |
| libtobEmbedEncrypt.so | 51,576 | 字节系 embed 加密 |
| libtt_ugen_layout.so | 440,672 | Pangle UGen 布局 |
| libttmplayer_lite.so | 1,502,480 | Pangle 轻量播放器 |

此外 APK assets 里有 assets/libjiagu.so（32-bit）和 assets/libjiagu_a64.so（64-bit），应用私有 .jiagu 目录下为 libjiagu.so / libjiagu_64.so 运行时副本。

## 6. 复现命令

~~~bash
# APK 基本信息
python3 - <<'PY'
from androguard.core.apk import APK
a=APK('/root/.dsh/attachments/v1/files/93/93138ed6d097411cd3ca028ef42c13576b399f060290b9e3cd49b659cddca70e/2.2612.apk')
print(a.get_package(),a.get_app_name(),a.get_androidversion_name(),a.get_androidversion_code())
print('application',a.get_attribute_value('application','name'),'main',a.get_main_activity())
PY

# 壳 DEX 结构
python3 - <<'PY'
import struct
d=open('/tmp/feiniao/classes.dex','rb').read()
print('file_size',struct.unpack_from('<I',d,0x20)[0])
print('data_size',struct.unpack_from('<I',d,0x68)[0],'data_off',hex(struct.unpack_from('<I',d,0x6c)[0]))
print('payload_start',hex(struct.unpack_from('<I',d,0x6c)[0]+struct.unpack_from('<I',d,0x68)[0]))
print('payload_len',len(d)-(struct.unpack_from('<I',d,0x6c)[0]+struct.unpack_from('<I',d,0x68)[0]))
PY

# Jiagu 关键字符串
strings -a /tmp/feiniao/libjiagu_a64.so | grep -E 'JIAGU|libjg|StubApp|inflate|DynCryptor'
strings -a /tmp/feiniao/classes.dex | grep -E 'jiagu|StubApp|DtcLoader|libjgdtc'

# 插件 jar
python3 - <<'PY'
import zipfile
z=zipfile.ZipFile('/tmp/feiniao-data/cn.longniu.pages/files/33.19out.jar')
print(len(z.namelist()),z.getinfo('classes.dex').file_size)
print(z.read('META-INF/MANIFEST.MF').decode())
PY

# DEX 索引
cat docs/research/feiniao-dex-index.txt
~~~

## 7. 产出与未决

已生成：
- docs/research/feiniao-jiggu-native.md（本报告）
- docs/research/feiniao-dex-index.txt（31 个内存 DEX 的完整索引）
- /tmp/feiniao-dex-index.txt（同索引临时副本）
- /tmp/feiniao-plugin/classes.dex（33.19out.jar 插件 DEX，110 类）

未决：
1. classes.dex 尾部 12.78MB 加密负载的真实 DEX 解密算法/key 未恢复；libjiagu strip + 核心逻辑混淆，静态层只能确认壳加载链。
2. 31 个内存 DEX 中没有 cn.ms.pages 业务类；若要恢复主 App class/method，需要继续在目标进程加载完成后做更精确的 JNI/DexFile 内存捕获，或针对 libjiagu 做动态脱壳。
3. jarLengthTemp=353763 与实际 265,272 不一致，需结合服务端/历史版本确认其含义；33.19out.jar 的 JarUtil 只有字符串残留，未在 110 类中找到实际类定义。
4. assets/.jgapp 的 16 字节 token 与 .jiagu.lock 的 B66B62D68C8B63988E 关系未确认，不能当作已恢复的 DEX key。
