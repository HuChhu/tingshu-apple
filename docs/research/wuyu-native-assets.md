# 唔语 1.3.14 Native/Assets 逆向分析报告

> 任务：task-35（唔语 native/assets：libapp、1561739095、zlsioh、reader zip）
> 目标 APK：/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk
> 样本解包目录：/tmp/wuyu-libapp.so、/tmp/wuyu-assets/、/tmp/wuyu-dex/、/tmp/wuyu-data/
> 产出日期：2026-11-29

## 0. 结论摘要

1. **唔语是 Flutter App，主业务代码在 libapp.so 的 Dart AOT 快照中**，不是 DEX。
   - APK 包名 app.shengshe.top，应用名「唔语」，versionName 1.3.14 / versionCode 2082，minSdk 24，targetSdk 33。
   - libflutter.so 字符串里有 **Dart VM 3.12.2 (stable) (Tue Jun 9 01:11:39 2026 -0700) on "android_arm64"**。
   - libapp.so 是 ELF64 AArch64 AOT 快照，Dart 快照 build id ace654289f5abc240509fc941453ebc5，编译特征为
     product no-code_comments no-dwarf_stack_traces_mode dedup_instructions ... arm64 android compressed-pointers。
   - 从 .rodata / Dart isolate 快照可直接提取 26,000+ 条可读字符串，包含 **110 个 package:shengjian/... 源文件路径**，
     说明 App 的 Dart 源码包名为 shengjian，业务模块主要在 views/audio、api、request、services。
2. **assets/1561739095 不是加密 DEX，而是一个完整 ZIP/APK**：
   - 有效 ZIP，216 个条目，含 AndroidManifest.xml、resources.arsc、classes.dex、assets/mapnaveinfoox111.dex。
   - 包名 com.byted.pangle，版本 6.4.1.5（versionCode 6415），是 **Pangle/字节广告 SDK APK**。
   - classes.dex 7,512,100 bytes、7,269 个类，可直接解析；不是加密 DEX。
   - 任务描述里的“头 classes.dex, 后二进制”实际是 ZIP 本地文件头中的文件名 classes.dex 后紧接第一个压缩字节 0x2c（逗号字节），不是分隔符/魔法。
3. **assets/zlsioh.dat 是自定义容器**：
   - 56,524 bytes；前 0x60 字节为自定义头，后面有 **zlib 流**：
     - 0x60 起：压缩长度 4,728 (0x1278)，解压 12,160 bytes（未知二进制资源）；
     - 0x76cc 起：压缩长度 26,111 (0x65ff)，解压 194,298 bytes，内容是 **Jetifier 映射文本**
       （android.support.*;#androidx.*;，1,936 行 / 3,872 个类名）。
   - 中间 0x12d8 起还有 25,587 bytes 未识别段（不是 zlib，按头字段可能对应 66,956 bytes 解压数据）。
   - 不是 DEX/ZIP/明文配置；没有发现加密 DEX 或插件。
4. **assets/novel_reader_boot_classes.zip 是明文 ZIP**：
   - 3,083 bytes，只有 1 个 novel_reader_boot_classes.txt（38,401 bytes，820 行 / 437 个唯一类名）。
   - 内容是百度阅读器/FBReader 的类名清单（org.geometerplus 672 条、com.baidu.android.readersdk 148 条），不是加密文件。
5. **assets/supplierconfig.json** 是明文 JSON，只包含 supplier.vivo.appid=100215079，无密钥。
6. 5 个 native 库职责见第 5 节：libnative（SealH WAP SDK）、libane（JD 广告 AES/MD5）、libsecsdk（自定义 native 安全/解释器）、libzeus_direct_dex（Volcengine Zeus/Pangle DirectDex 加载器）、libapp（Flutter AOT 业务代码）。

## 1. 样本、哈希与环境

### 1.1 APK

| 项 | 值 |
|---|---|
| 文件 | 唔语1.3.14.apk |
| 大小 | 59,062,504 bytes |
| SHA-256 | 7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031 |
| 包名 | app.shengshe.top |
| versionName / versionCode | 1.3.14 / 2082 |
| minSdk / targetSdk | 24 / 33 |
| 应用名 | 唔语 |
| MainActivity | app.shengshe.top.MainActivity |
| 签名 | v2；证书 CN=xin，SHA-256 3caee1b350f8151c485397e9ca41870409cc5cca0a98f864569c7b9b6f77ab6d |
| ZIP 条目数 | 4,782 |

### 1.2 主要 native 文件哈希

| 文件 | 大小 | SHA-256 |
|---|---:|---|
| libapp.so | 9,110,416 | 86b2e9b869c855e7849c29d4224328575abcd8c0252bc37e2d6351fc3159252e |
| libflutter.so | 11,580,816 | bc65ea22533619373528334ecab818f8220f2f1136cd09c44fb141d7377f93b2 |
| libnative.so | 633,152 | 058ad4e652ae110aefebacf5f4b3be06b22348a7867c59983266c41923dd42cf |
| libane.so | 104,392 | 425e12824cd0b419fd7aeb5d0da70383ea036b623c4c7f58f211de87891e7124 |
| libsecsdk.so | 349,040 | 104672f1eb99be54be6e44e9ea2f22504ab02d56412a59512841e9c27a0878be |
| libzeus_direct_dex.so | 14,160 | 307385bcd8bdcf6314cc4d41eb72976a3b6cbc2569aaabe02fb59237da35a9d4 |

## 2. Flutter：libapp.so 与 libflutter.so

### 2.1 libapp.so 的 ELF/快照结构

libapp.so 是 AOT 快照 ELF（ELF64 AArch64 DYN），无可执行 JNI 导出，只有 Dart 快照符号：

~~~
nm -D -S --defined-only /tmp/wuyu-libapp.so | grep _kDart
00000000000045c0 0000000000356ea0 R _kDartIsolateSnapshotData
0000000000376a80 000000000052caf0 T _kDartIsolateSnapshotInstructions
00000000000001c8 0000000000000020 R _kDartSnapshotBuildId
0000000000000340 0000000000004250 R _kDartVmSnapshotData
0000000000360000 0000000000016a60 T _kDartVmSnapshotInstructions
~~~

| 项 | 值 |
|---|---|
| _kDartVmSnapshotData | offset 0x340，大小 16,976 bytes |
| _kDartIsolateSnapshotData | offset 0x45c0，大小 3,501,728 bytes |
| _kDartVmSnapshotInstructions | offset 0x360000，大小 92,768 bytes |
| _kDartIsolateSnapshotInstructions | offset 0x376a80，大小 5,425,904 bytes |
| ELF build-id | b718850988dfb527f90d3cfa43b04811 |
| Dart 快照 build id | ace654289f5abc240509fc941453ebc5 |
| Snapshot magic | f5 f5 dc dc（data 段开头） |
| Snapshot flags | product no-code_comments no-dwarf_stack_traces_mode dedup_instructions no-asan no-msan no-tsan no-shared_data arm64 android compressed-pointers |

快照 data 头部（VM 与 isolate 两份相同模式）：

~~~
offset 0x00: f5 f5 dc dc           # snapshot magic
offset 0x04: <u32 length>           # VM: 0x3c77；isolate: 0x2be532
offset 0x08: 00 00 00 00
offset 0x0c: 03 00 00 00
offset 0x10: 00 00 00 00
offset 0x14: ace654289f5abc240509fc941453ebc5   # 32-byte build id ASCII
之后: product no-code_comments no-dwarf_stack_traces_mode ... 的 flags 字符串
~~~

上述 offsets/sizes 可直接喂给 Blutter 或自写 Dart AOT 解析器。

### 2.2 libflutter.so 版本

~~~
strings -a /tmp/wuyu-libflutter.so | grep '3.12.2'
# 3.12.2 (stable) (Tue Jun 9 01:11:39 2026 -0700) on "android_arm64"
~~~

- 这是 **Dart VM/Flutter engine 内置的 Dart 版本行**。
- libflutter.so 是标准 Flutter Engine 二进制，导出 JNI_OnLoad（0x4c7b4c）。
- 字符串中可见 Impeller、Skia、Vulkan/GL 等引擎组件；没有单独可读的 “Flutter 3.x” framework 版本号，能稳定确认的是 Dart 3.12.2。

### 2.3 Dart 字符串池提取（自写方式）

本机没有 blutter、dart、flutter 命令（which 全部为空），所以没有运行 Blutter；
改用 ELF 符号定位 + strings 扫 AOT 快照的字符串。得到：

| 统计 | 值 |
|---|---:|
| strings -a -n 5 扫描结果 | 26,133 条可打印字符串（出现次数） |
| package: 引用 | 1,282 条 |
| dart: 引用 | 233 条 |
| package:shengjian 唯一路径 | 110 条 |
| 唯一 package 前缀 | 75 个 |

Top package prefix（按出现次数）：

~~~
421 flutter
164 pointycastle
152 lottie
110 shengjian
44 get
23 asn1lib
21 dio, rxdart, flutter_cache_manager
17 sqflite_common
16 material_color_utilities, intl, archive
...
~~~

业务代码文件（package:shengjian/...）110 个，目录分布：

| 子目录 | 数量 |
|---|---:|
| views | 57 |
| api | 22 |
| utils | 4 |
| controller | 4 |
| services | 3 |
| request | 3 |
| ads | 1 |

关键业务文件示例：

~~~
package:shengjian/main.dart
package:shengjian/api/crypto.dart
package:shengjian/utils/shark_encrypt.dart
package:shengjian/api/bp/bp.dart / xm.dart / lr.dart / ty.dart / fq.dart / qt.dart
package:shengjian/api/audio.dart
package:shengjian/api/xm_parser.dart / xm_search.dart
package:shengjian/request/base_api.dart / request.dart
package:shengjian/services/audio_handler.dart / net_access.dart / playback_resume_policy.dart
package:shengjian/views/audio/...（播放器、详情、书架）
package:shengjian/views/rank/...
package:shengjian/views/login/...
~~~

从 libapp.so 还能直接读到 App 的 API/资源线索：

~~~
http://app.sojan.top:7730/privileges
https://47.239.185.176
https://47.76.165.64
https://ap1.mobai12.top
https://ap1.wuyti.top
https://app.qtfm.cn/m-bff/v1/channel/
https://app.qtfm.cn/m-bff/v2/channel/
https://m.lrts.me/book/
https://m.lrts.me/search
https://m.ximalaya.com/m-revision/page/album/v2/queryAlbumPage/
https://passport.ximalaya.com/page/m/login
https://pc.ximalaya.com/simple-revision-for-pc/album/v1/getTracksList
https://search.qtfm.cn/v3/search?include=channel_ondemand&k=
https://www.ximalaya.com/revision/main/getCurrentUser
~~~

libapp.so 还内嵌了一个 base64 编码的 **RSA 公钥**（PEM BEGIN PUBLIC KEY，约 650 bytes，明文在文件 offset 0x7be2b 附近），配合 package:pointycastle 的 AES/RSA 实现以及 SharkCrypto/SharkEnc 字符串，说明 App 的 Dart 层有 AES/RSA 加解密与签名逻辑；私钥不在 APK 中。

### 2.4 Blutter / 代码提取方案

- Blutter 需要匹配的 Flutter/Dart 引擎版本；本机没有安装。若在外部环境安装：
  ~~~
  blutter --no-analysis --output /tmp/wuyu-blutter /tmp/wuyu-libapp.so
  ~~~
  还需要把 libflutter.so 放到同目录（或指定 engine）。Blutter 会读取 _kDartVmSnapshotData / _kDartIsolateSnapshotData 并输出 Dart 类/函数/对象池。
- 本机已完成的是“可读字符串池 + 快照头/符号”这一层；Dart AOT 的指令流没有反编译。结论是：**不用 DEX 反编译也能先从 libapp 拿到完整源码文件路径、API 名称和业务字符串**，但方法级逻辑要 Blutter 或 IDA/Ghidra 处理 AOT 指令。

## 3. assets 文件分析

### 3.1 assets/1561739095

| 项 | 值 |
|---|---|
| 大小 | 6,568,123 bytes |
| 文件类型 | **有效 ZIP/APK**（PK\x03\x04） |
| ZIP 条目 | 216 |
| 内含 | AndroidManifest.xml（8,656 bytes）、resources.arsc（45,896）、classes.dex（7,512,100）、assets/mapnaveinfoox111.dex（47,836）、20 个 lib/* |
| 包名 | com.byted.pangle |
| 版本 | 6.4.1.5 / versionCode 6415 |
| minSdk / targetSdk | 21 / 30 |
| Application | com.bytedance.sdk.openadsdk.core.TTApplication |
| classes.dex | 7,269 classes；DEX 035；SHA-256 f7b69e8baedc0f56faff98652b227c95b3be85710d4d366aa3e6bd232437fb31 |

判断：这是 **Pangle（字节跳动广告 SDK）的完整 APK/插件包**，不是“加密 DEX”或单纯的资源文件。
将其解包到 /tmp/wuyu-156/classes.dex 后，Androguard 可正常列出 7,269 个类，头几个类为
Lcom/bykv/ay/v/v/v/ay...、Lcom/bykv/vk/component/ttvideo/...，与 Pangle/ByteDance 广告 SDK 一致。
classes.dex 的“逗号”只是本地文件头后第一个压缩字节 0x2c，不是自定义分隔符。

### 3.2 assets/zlsioh.dat

| 项 | 值 |
|---|---|
| 大小 | 56,524 bytes |
| 前 16 bytes | 01 06 03 00 17 00 00 00 50 92 57 e1 9f f0 17 6c |
| 格式 | 自定义 0x60 字节头 + 多段数据 |
| 段 1 | offset 0x60，压缩长度 4,728 (0x1278)，zlib 解压 12,160 bytes |
| 段 2 | offset 0x76cc，压缩长度 26,111 (0x65ff)，zlib 解压 194,298 bytes |
| 中间段 | offset 0x12d8，长度 25,587 (0x63f3)，非 zlib（未识别） |

已提取：
- /tmp/wuyu-zlsioh.dec：段 1，12,160 bytes，SHA-256 ffc7f4bae6ad3610b0445df327500c43f6d53d29bd5d3ecf1c2a724cddd9764a；
- /tmp/wuyu-zlsioh-2.dec：段 2，194,298 bytes，SHA-256 78110975fabe9b8b845cdc6ef040415e70a67174d07884acb47182ba7cbd604e。

段 2 是 **Jetifier 迁移映射**：共 1,936 行、3,872 个类名对，格式：

~~~
Landroid/support/v17/leanback/app/SearchFragment;#Landroidx/leanback/app/SearchFragment;
Landroid/support/v7/widget/helper/ItemTouchHelper;#Landroidx/recyclerview/widget/ItemTouchHelper;
...
~~~

段 1 首 4 字节为 8a 00 00 00，后续为无字符串的结构化二进制（可能是资源索引/FlatBuffer 风格数据，未识别具体 schema），不是 DEX/ZIP/JSON。
中间段 25,587 bytes 不是 zlib；按头部字段其解压目标可能是 66,956 bytes，但未确认压缩算法。

结论：**zlsioh.dat 不是加密 DEX，也不是插件包**；它是一个自定义分段容器（至少两段 zlib），
段 2 可明确判定为 Jetifier 类名映射，段 1 是未知二进制配置/资源。

### 3.3 assets/novel_reader_boot_classes.zip

| 项 | 值 |
|---|---|
| 大小 | 3,083 bytes |
| 文件类型 | 有效 ZIP |
| 条目 | novel_reader_boot_classes.txt 38,401 bytes |
| 内容 | 820 行、437 个唯一类名（672 个 org.geometerplus + 148 个 com.baidu.android.readersdk） |
| SHA-256 | 955bc9fbdb466f634215bcd87d82007ca968d16a084566bc3c46dd36ed1c139a |

内容示例：org.geometerplus.android.fbreader.FBReader、com.baidu.android.readersdk.ReaderManager、org.geometerplus.zlibrary...
这是 **百度阅读 SDK / FBReader 的启动类清单**，明文可直接读取，不是加密文件。

### 3.4 assets/supplierconfig.json

~~~
{
  "supplier": {
    "vivo": {
      "appid": "100215079"
    },
    "xiaomi": {},
    "huawei": {},
    "oppo": {}
  }
}
~~~

明文配置，仅含 vivo 广告/渠道 appid；无密钥。

### 3.5 其它 assets

- assets/data.json：4,709 bytes，Lottie 5.1.12 动画 JSON（"v":"5.1.12"），不是配置/加密。
- assets/test.html：5,863 bytes，模板 HTML（带 {{set spm...}}），不是业务代码。
- assets/flutter_assets/...：Flutter 资源（图标、字体、Lottie、shader）；其中 NativeAssetsManifest.json 仅 45 bytes。

## 4. APK 结构：5 个 DEX

| DEX | 大小 | 类数 | DEX 版本 | 主要包/角色 |
|---|---:|---:|---|---|
| classes.dex | 8,582,784 | 8,430 | 037 | 含 app.shengshe.top.MainActivity、cn.sealh.wapsdk 56 个、Kwai 209 个；SealH/主入口壳 |
| classes2.dex | 7,998,656 | 7,597 | 037 | ByteDance/Pangle（com.bytedance.sdk.openadsdk、com.bytedance.pangle.wrapper）、Baidu 33 个 |
| classes3.dex | 7,391,180 | 10,162 | 037 | JD 广告 SDK（com.jd.ad.sdk 701 个） |
| classes4.dex | 8,999,416 | 9,242 | 037 | Kwai 广告（com.kwad.sdk 1,520 个）、Baidu Mobads、SealH 少量 |
| classes5.dex | 8,072,500 | 10,790 | 037 | Flutter embedding/plugins、Pangle/Kwai 适配层、io.flutter.* |

所有 DEX 的 checksum_ok=true，均为可解析 DEX，无加壳 DEX 头异常（主 APK 的 DEX 是明文的；真正的 Flutter 业务逻辑在 libapp.so）。

## 5. Native 库职责

### 5.1 libapp.so

- 9,110,416 bytes；ELF64 AArch64 AOT；Dart 快照编译为 product、compressed-pointers、android、arm64。
- 不含 JNI 导出；由 libflutter.so 按 Dart snapshot 符号加载。
- 业务包：package:shengjian/...（Dart 源码），110 个源文件路径，覆盖 API、播放器、登录、书架、榜单等。

### 5.2 libflutter.so

- 11,580,816 bytes；标准 Flutter Engine；JNI_OnLoad @ 0x4c7b4c。
- Dart 版本字符串：3.12.2 (stable) (Tue Jun 9 01:11:39 2026 -0700) on "android_arm64"。
- 包含 Impeller/Skia/Vulkan/GL 渲染与平台通道；不是业务代码。

### 5.3 libnative.so（SealH WAP SDK）

| 项 | 值 |
|---|---|
| 大小 | 633,152 bytes |
| NEEDED | liblog/libm/libstdc++/libdl/libc |
| JNI 导出 | Java_cn_sealh_wapsdk_network_base_utils_NetUtils_getSign、getUrl、getWebUrl、getErrorUrl、getErrorReportUrl |
| 其它导出 | _Z3md5Ss（MD5）、_Z8geneSignP7_JNIEnvP8_jstring（sign） |
| 端点 | http://sdk-dfp.brily.cn、http://sdk-err.brily.cn、https://sdk-fc.brily.cn/fc?et=、https://api-sdk.brily.cn；/api/urlReport/save、/api/urlReport/check |
| 判断 | **SealH WAP SDK 的网络 URL/签名/MD5 辅助库**（对应 classes.dex 的 cn.sealh.wapsdk） |

### 5.4 libane.so（JD 广告 SDK）

| 项 | 值 |
|---|---|
| 大小 | 104,392 bytes |
| NEEDED | libm/liblog/libc/libstdc++/libdl |
| 导出 | AES_CBC_PKCS7_Encrypt/Decrypt、AES_CBC_encrypt/decrypt、AES_ECB_PKCS7_Encrypt/Decrypt、Java_com_jd_ad_sdk_fdt_utils_ANE_a/b/c/d、MD5/Base64 相关 |
| 判断 | **JD 广告 SDK 的 AES/MD5/Base64 加密库**（对应 classes3.dex 的 com.jd.ad.sdk） |

### 5.5 libsecsdk.so

| 项 | 值 |
|---|---|
| 大小 | 349,040 bytes |
| NEEDED | liblog/libz/libdl/libc/libm/libstdc++ |
| 导出 | JNI_OnLoad @ 0xb1b0；294 个导出，其中 19 个 .cd<数字> 符号（如 .cd13533415097611056694） |
| 关键字符串 | NativeMethodParser、InterpretInternal、dvmAddToReferenceTable、ReferenceTable |
| 判断 | **自定义 native 安全/解释器加固 SDK**：JNI_OnLoad + 大量混淆的 .cd* 导出 + DEX 方法表/引用表解析逻辑；不是普通广告 SDK。具体厂商归属未在字符串中明示（与百度阅读器/广告 SDK 同 APK，可能是其安全组件）。 |

### 5.6 libzeus_direct_dex.so（Volcengine Zeus）

| 项 | 值 |
|---|---|
| 大小 | 14,160 bytes |
| NEEDED | libz/liblog/libm/libstdc++/libdl/libc |
| 导出 | JNI_OnLoad @ 0x1650、LoadDirectDex(JNIEnv*, jobject, jstring)、Init、LOG |
| 关键字符串 | com/volcengine/zeus/dex/DirectDex、native_init、native_load_direct_dex、dalvik/system/DexFile、dvm_dalvik_system_DexFile、openDexFile、mCookie |
| 判断 | **Volcengine Zeus / Pangle 的 DirectDex 加载器**：直接把 DEX 字节映射为 DexFile，用于加载 assets 内的插件 DEX（如 1561739095 内的 mapnaveinfoox111.dex）；classes2.dex 有 302 个 zeus 字符串，匹配 Pangle/ByteDance 代码。 |

## 6. 资产与代码的对应关系

1. 1561739095 是 Pangle SDK 的完整 APK，不是主 App 的业务插件；主 App 只是把它作为 Pangle 广告 SDK 的资源/插件。
2. zlsioh.dat 中的 Jetifier 映射说明有组件在做 android.support.* → androidx.* 的类名重写（常见于插件化/广告 SDK 的 DEX 加载），但它本身不是 DEX。
3. novel_reader_boot_classes.zip 是百度阅读 SDK 的启动类清单，用于 DEX 预加载/类校验；与 libsecsdk 的“词法/引用表”能力可能相关（未证实）。
4. Flutter 业务代码的 API 层（package:shengjian/api/bp/*）可见：
   - bp.dart/xm.dart/lr.dart/ty.dart/fq.dart/qt.dart 对应多个书源（喜马拉雅、懒人、蜻蜓等）；
   - api/crypto.dart + utils/shark_encrypt.dart + pointycastle 说明 App 层有 AES/RSA 加密；
   - libapp.so 内嵌 RSA 公钥（PEM BEGIN PUBLIC KEY，base64 约 650 bytes，offset 0x7be2b），私钥不在 APK。
5. 结论：**唔语的主业务加密/网络逻辑不在 DEX，也不在这几个 native 广告库里，而在 Dart AOT 的 libapp.so**；DEX 主要是 Android 壳、Flutter embedding 和广告 SDK。

## 7. 复现命令

~~~
# APK / manifest
python3 - <<'PY'
import zipfile
z=zipfile.ZipFile('/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk')
print(z.read('assets/supplierconfig.json').decode())
PY

# libapp 快照符号
nm -D -S --defined-only /tmp/wuyu-libapp.so | grep _kDart
readelf -n /tmp/wuyu-libapp.so | grep -A2 'Build ID'
strings -a /tmp/wuyu-libapp.so | grep '^package:shengjian' | sort -u

# Dart 版本
strings -a /tmp/wuyu-libflutter.so | grep '3.12.2'

# 1561739095 解包（它是 ZIP/APK，不是加密 DEX）
python3 -c "import zipfile; z=zipfile.ZipFile('/tmp/wuyu-assets/1561739095'); open('/tmp/wuyu-156-classes.dex','wb').write(z.read('classes.dex'))"

# zlsioh 两段 zlib
python3 - <<'PY'
import zlib
d=open('/tmp/wuyu-assets/zlsioh.dat','rb').read()
open('/tmp/wuyu-zlsioh.dec','wb').write(zlib.decompress(d[0x60:]))
open('/tmp/wuyu-zlsioh-2.dec','wb').write(zlib.decompress(d[0x76cc:]))
PY

# 5 个 DEX 类数/包
python3 - <<'PY'
from androguard.core.dex import DEX
import glob
for p in sorted(glob.glob('/tmp/wuyu-dex/classes*.dex')):
    d=DEX(open(p,'rb').read())
    print(p, len(d.get_classes()))
PY
~~~

## 8. 产出与可复制产物

已生成：
- /tmp/wuyu-zlsioh.dec：zlsioh 第一段解压（12,160 bytes）
- /tmp/wuyu-zlsioh-2.dec：Jetifier 映射文本（194,298 bytes）
- /tmp/wuyu-156/classes.dex：Pangle APK 的 classes.dex（7,512,100 bytes，可被 JADX/MT 打开）
- /tmp/wuyu-novel-reader-boot-classes.txt：从 novel_reader_boot_classes.zip 解出的 38,401 bytes 类名清单
- /tmp/wuyu-libapp-strings.txt：libapp 全量 strings（45,677 行）
- /tmp/wuyu-libapp-shengjian-paths.txt：110 个 package:shengjian 源路径
- /tmp/wuyu-libapp-urls.txt：libapp 可见 URL（26 条）

建议复制到团队目录：
/sdcard/Download/DSH-Go/我的听书/团队-1.5.42/（若团队目录不同，以 lead 指定为准）。

## 9. 未决/后续

1. libapp.so 的 Dart AOT 方法级反编译：需要 Blutter/Dart SDK 或匹配的 Flutter engine；本机没有，当前只完成快照结构 + 字符串池级提取。
2. libapp 内嵌 RSA 公钥对应的服务端/API 加密流程未展开；可结合 package:shengjian/api/crypto.dart、utils/shark_encrypt.dart 的字符串与动态抓包继续分析。
3. zlsioh.dat 第一段 12,160 bytes 未知二进制格式（首 u32 0x8a，可能是自定义资源索引/FlatBuffer-like），无 schema；中间 25,587 bytes 压缩算法未识别。
4. libsecsdk.so 的具体厂商/用途只从符号与字符串判断为安全/解释器加固 SDK；如需 DEX 方法映射，需进一步追踪 JNI_OnLoad 与 .cd* 导出调用方。
