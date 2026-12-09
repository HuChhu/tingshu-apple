# 唔语 Flutter AOT 方法级恢复报告（task-37）

> 目标：/root/.dsh/attachments/v1/files/7a/7a6fb9078b72b26e7817207eb504ccbf6643467f09e99ed2593ae08c6fa6e031/唔语1.3.14.apk
> libapp.so：/tmp/wuyu-libapp.so（9,110,416 bytes，SHA-256 86b2e9b869c855e7849c29d4224328575abcd8c0252bc37e2d6351fc3159252e）
> libflutter.so：/tmp/wuyu-apk/lib/arm64-v8a/libflutter.so（Dart 3.12.2 stable，2026-06-09）
> 分析时间：2026-11-29 18:38–19:10（Asia/Shanghai）
> 性质：只读静态分析；Blutter 构建输出保留在 /tmp，报告只写 docs/research/。

## 0. 结论速览

| 项 | 结果 |
|---|---|
| Blutter 构建 | **成功**（Dart SDK 改从 Gitee 镜像 tag 3.12.2 获取；GitHub 直连失败已绕过） |
| 主产物 | /tmp/blutter-out-full/asm（77MB、1,181 个 .dart 汇编文件）、pp.txt（2.0MB / 46,144 行）、objs.txt（852KB / 42,730 行 / 3,286 个对象）、blutter_frida.js、ida_script |
| 全局恢复规模 | 4,496 个 class 声明、13,440 个方法签名（全局 asm 中） |
| shengjian 业务包 | 104 个 asm 文件、272 个类、1,013 个方法（全部有 addr + size） |
| 关键类 | UserController（54 方法）、MyAudioHandler（51）、PlayerController（50）、AdsController（31）、_AudioPlayerScreenState（28）、_AudioScreenState（27）、SharkToast（21）、_XMViewState（19）、RouterTable（12） |
| 路由 | RouterTable.getPages @0x675230；/LoginView、/AudioPlayerScreen、/adSetup、/404、/RegisterView、/setup、/playHistory、/audioDetail、/searchList |
| 网络基址 | ServerBaseUrl 对象：4 个 base URL + 端口 8899/8891（pp+0xed70） |
| 加密 | SharkEnc.enc @0x3f937c / dec @0x426320：AES + 固定 32 字符 key + 随机 IV + Base64/URI 编码；SharkCrypto.rsaEncrypt @0x5d6448：内嵌 RSA 公钥 |
| 已知限制 | 全量分析有一条非致命 handleOptionalNamedParameters 分析错误；FqApiService 类体为空；6 个源路径为 .g.dart/time_app/文件名伪影，没有独立 asm |

---

## 1. Blutter 构建修复记录

### 1.1 问题复现

原始 blutter.py 使用 GitHub Dart SDK：
- git clone -b 3.12.2 --depth 1 --filter=blob:none --sparse https://github.com/dart-lang/sdk.git
- 之后 git sparse-checkout set runtime tools third_party/double-conversion
- 实际失败：多次出现 RPC failed; curl 56 Recv failure: Software caused connection abort / early EOF，以及 sparse-checkout died with Signals.SIGPIPE: 13。

### 1.2 修复办法（已成功）

1. 使用可访问的 Gitee 镜像：https://gitee.com/mirrors/dart.git。确认 tag 3.12.2 存在（tag object 704629bc..., commit d684a576...）。
2. 重新克隆到 /tmp/blutter/dartsdk/v3.12.2：

    rm -rf /tmp/blutter/dartsdk/v3.12.2
    mkdir -p /tmp/blutter/dartsdk
    cd /tmp/blutter/dartsdk
    GIT_HTTP_VERSION=HTTP/1.1 git clone --depth 1 --branch 3.12.2 --single-branch --filter=blob:none --sparse https://gitee.com/mirrors/dart.git v3.12.2
    cd v3.12.2
    git sparse-checkout set runtime tools third_party/double-conversion

3. 生成 runtime/vm/version.cc（blutter 会以此文件判断 clone 完整，否则会删目录重克隆）：

    /opt/python/bin/python3 /tmp/blutter/scripts/dartvm_make_version.py /tmp/blutter/dartsdk/v3.12.2 ace654289f5abc240509fc941453ebc5

4. 直接用 /opt/python/bin/python3（它带 pyelftools 0.33；系统 python3 缺 elftools）：

    cd /tmp/blutter
    /opt/python/bin/python3 -u blutter.py /tmp/wuyu-apk/lib/arm64-v8a /tmp/blutter-out --no-analysis
    /opt/python/bin/python3 -u blutter.py /tmp/wuyu-apk/lib/arm64-v8a /tmp/blutter-out-full

### 1.3 构建产物

| 产物 | 路径 | 大小/说明 |
|---|---|---:|
| Dart VM 静态库 | /tmp/blutter/packages/lib/libdartvm3.12.2_android_arm64.a | 9.2MB |
| no-analysis 二进制 | /tmp/blutter/bin/blutter_dartvm3.12.2_android_arm64_no-analysis | 4.2MB |
| full analysis 二进制 | /tmp/blutter/bin/blutter_dartvm3.12.2_android_arm64 | 4.5MB |
| 方法级标记输出 | /tmp/blutter-out-full/asm | 77MB、1,181 个文件 |
| 对象池 | /tmp/blutter-out-full/pp.txt | 2.0MB / 46,144 行 |
| 对象 dump | /tmp/blutter-out-full/objs.txt | 852KB / 42,730 行 / 3,286 个对象 |
| Frida 模板 | /tmp/blutter-out-full/blutter_frida.js | 380KB |
| IDA 脚本 | /tmp/blutter-out-full/ida_script | 13MB |

Blutter 日志关键行：

    Dart version: 3.12.2, Snapshot: ace654289f5abc240509fc941453ebc5, Target: android arm64
    flags: product no-code_comments no-dwarf_stack_traces_mode dedup_instructions no-asan no-msan no-tsan no-shared_data arm64 android compressed-pointers
    libapp is loaded at 0x7ea1f8f000
    Dart heap at 0x7500000000
    Analyzing the application
    Analysis error at line 1510 void FunctionAnalyzer::handleOptionalNamedParameters(AsmIterator&, arm64_reg): nextParamAddr == 0 || insn.address() == nextParamAddr
    Dumping Object Pool
    Generating application assemblies
    Generating Frida script

> Analysis error 是单点非致命：输出仍完整生成 1,181 个 asm 文件；该错误可能使对应函数的 IL/伪代码分析不完整，但方法签名和入口地址仍保留。报告中所有函数地址均为 libapp.so 的 AOT code offset（不是运行时绝对地址）。

---

## 2. AOT 结构 / 输出统计

### 2.1 全局统计（/tmp/blutter-out-full）

| 指标 | 数值 |
|---|---:|
| asm 文件 | 1,181（按 Dart library 分文件，shengjian 104 个） |
| asm class 声明 | 4,496 |
| asm 方法签名（全局） | 13,440 |
| pp.txt 行 | 46,144 |
| pp.txt Field 条目 | 1,124 |
| objs.txt 行 | 42,730 |
| objs.txt 对象 dump | 3,286 |
| shengjian 类 | 272 |
| shengjian 方法 | 1,013（全部 addr/size 非空） |
| shengjian 内部调用边（asm 中 bl 到 package:shengjian） | 1,012 |

### 2.2 shengjian 方法最多的文件

| 方法数 | 文件 |
|---:|---|
| 66 | shengjian/views/login/UserController.dart |
| 57 | shengjian/views/audio/views/player/Player.dart |
| 53 | shengjian/views/audio/views/player/controller/player_controller.dart |
| 51 | shengjian/services/audio_handler.dart |
| 31 | shengjian/controller/ad_controller.dart |
| 28 | shengjian/views/audio/views/main/main.dart |
| 26 | shengjian/views/my/my.dart |
| 21 | shengjian/utils/toast.dart |
| 21 | shengjian/views/login/xm_view.dart |
| 20 | shengjian/views/audio/controllers/player_source_controller.dart |

> 完整 1,013 条方法清单（文件 / 类 / 签名 / addr / size）在 docs/research/wuyu-aot-methods.txt；全部 272 个类在 wuyu-aot-classes.txt；1,124 个字段名在 wuyu-aot-fields.txt；1,012 条内部调用边在 wuyu-aot-callgraph.txt。

---

## 3. 关键类与方法入口

以下 addr 是 AOT code offset，来自 /tmp/blutter-out-full/asm/shengjian；size 是该函数代码大小（十六进制）。

### 3.1 账号 / 用户（UserController 54 个方法）

| 方法 | addr | size |
|---|---:|---:|
| UserController.login | 0x5a4e80 | 0x218 |
| UserController.loginCheck | 0x5aaaac | 0x74 |
| UserController.initUserDetail | 0x598f84 | 0x29c |
| UserController.pickGift | 0x598ce0 | 0x2a4 |
| UserController.validCount | 0x5c4bf4 | 0x138 |
| UserController.checkXmCkKeepAlive | 0x5a59e0 | 0x204 |
| UserController._syncXmAccountToCloud | 0x5a7ea0 | 0xd0 |
| UserController._updateExpiredXmCk | 0x5a6a44 | 0x364 |
| UserController.unbindFromCloud | 0x5d39dc | 0xa8 |
| UserController.changeAdState | 0x77f7d4 | 0x234 |

关键调用链（来自 callgraph）：

- UserController.login → UserApiV2.login @0x5aa85c；→ SharedController.setToken @0x5aa7dc；→ initUserDetail @0x598f84；→ downloadInfo @0x5a9efc；→ checkXmCkKeepAlive @0x5a59e0。
- UserController.logout → SharedController.removeToken @0x3f47cc；→ OtherPlatformController.unbindFromLocal @0x3e16f0；→ ValidPlayCountController.resetList @0x3e0b00。

### 3.2 播放核心（PlayerController 50 / MyAudioHandler 51 / PlayerSourceController 10）

| 方法 | addr | size |
|---|---:|---:|
| PlayerController.initPlayer | 0x5ae9dc | 0x25c |
| PlayerController.play | 0x5b8c98 | 0x294 |
| PlayerController.pause | 0x5bfd30 | 0x134 |
| PlayerController._saveProgress | 0x5b8f64 | 0x380 |
| PlayerController._loadQueueSourceIfNeeded | 0x5bd6ac | 0x640 |
| PlayerController._buildMediaQueue | 0x5be6f4 | 0x130 |
| PlayerController._showAdDialog | 0x5c3c00 | 0x648 |
| PlayerController.restorePlayerFromCache | 0x6f6ba4 | 0x16c |
| MyAudioHandler._performLoadUrl | 0x5ba9f4 | 0xd3c |
| MyAudioHandler.createPlayUrl | 0x5bcdec | 0x2bc |
| MyAudioHandler.preloadNextUrl | 0x5c3410 | 0x2f4 |
| MyAudioHandler.seek | 0x60dd18 | 0x2d4 |
| PlayerSourceController.initBook | 0x5ae104 | 0x750 |
| PlayerSourceController.cacheCurrentPlayingSnapshot | 0x5ae854 | 0x17c |

关键调用链：

- PlayerController.initPlayer @0x5ae9dc → BookConfigController.getConfig @0x5c4d84；→ _buildMediaQueue @0x5be6f4；→ MyAudioHandler.initQuote @0x5be3ac；→ ValidPlayCountController.increaseOnce @0x5b7e2c；→ PlaybackResumePolicy.resolveInitialPosition @0x5bcdb0。
- MyAudioHandler._performLoadUrl @0x5ba9f4 → BookConfigController.getConfig @0x5c4d84；→ MyAudioHandler.createPlayUrl @0x5bcdec；→ PlaybackResumePolicy.resolveInitialPosition @0x5bcdb0；→ getFinalUrl @0x5bc578；→ updatePlackBackState @0x3f0bbc；→ _loadFailedToastMessage @0x5bb958。
- PlayerController._saveProgress @0x5b8f64 → MyAudioHandler.isCurrentMediaLoaded @0x5b931c；→ BookConfigController.updateConfig @0x5966e0。

### 3.3 书源 API（AggregationApi / Xm / Lr / Qt / Ty）

| 类/方法 | addr | size | 说明 |
|---|---:|---:|---:|
| AggregationApi.search | 0x390208 | 0x3d4 | 聚合搜索：并发调 Xm/Lr/Qt/Ty |
| AggregationApi.getBookInfo | 0x5c54a8 | 0x188 | 聚合书籍详情 |
| AggregationApi.sourceListDetail | 0x894b4c | 0x19c | 聚合章节目录 |
| XmApiService.search | 0x427c90 | 0x64 | 喜马搜索 |
| XmApiService.getBookInfo | 0x5c6714 | 0x8f4 | 喜马详情 |
| XmApiService.sourceListDetail | 0x895db8 | 0x3e0 | 喜马章节 |
| LrApiService.search | 0x423e60 | 0x4a4 | 懒人搜索 |
| LrApiService._getWithCookie | 0x424304 | 0x4ac | 懒人 Cookie 搜索 |
| LrApiService.getBookInfo | 0x5c5e5c | 0x8b8 | 懒人详情 |
| LrApiService.sourceListDetail | 0x8955e8 | 0x5b0 | 懒人章节 |
| QtApiService.search | 0x423230 | 0x358 | 蜻蜓搜索 |
| QtApiService.getBookInfo | 0x5c5770 | 0x6ec | 蜻蜓详情 |
| QtApiService.sourceListDetail | 0x8950b4 | 0x338 | 蜻蜓章节 |
| TyApiService.search | 0x390f7c | 0x20c | ty 书源搜索 |
| TyApiService.getBookInfo | 0x5c5630 | 0x140 | ty 详情 |
| TyApiService.sourceListDetail | 0x894ce8 | 0x238 | ty 章节 |
| FqApiService | — | — | 空类，无方法（179 bytes 的 asm 文件，只有类声明） |

AggregationApi.search 的静态调用边：

    AggregationApi::search (0x390208)
      → AuthNetwork::check (0x428cf4)
      → XmApiService::search (0x427c90)
      → LrApiService::search (0x423e60)
      → QtApiService::search (0x423230)
      → TyApiService::search (0x390f7c)

getBookInfo / sourceListDetail 同样按 xm/lr/qt/ty 四路分派。fq 在 1.3.14 的 asm 中是空实现，不能把“fq adapter 文件存在”当成可用书源。

### 3.4 请求层与服务器选择

| 类/方法 | addr | size |
|---|---:|---:|
| BaseApi.<init> | 0x3ca2a0 | 0x19c |
| BaseApi._init | 0x3ca50c | 0xa8 |
| BaseApi.addLineInterceptor | 0x3ca5b4 | 0x138 |
| BaseApi._retryWithNextLine | 0x3f4984 | 0x19c |
| BaseApi._shouldRetryWithNextLine | 0x3f4c80 | 0x1f8 |
| BaseApi.currentServerUrl | 0x3f5e00 | 0xa0 |
| NetworkLine.init | 0x3f5f20 | 0xac |
| NetworkLine.changeLine | 0x3f4c00 | 0x80 |

ServerBaseUrl 对象池实测（pp+0xed70）：

    Obj!ServerBaseUrl@954d91 : {
      Super!_Enum : { off_8: int(0x0), off_10: "jsServer" },
      off_14: "",
      off_18: List<String>(4) [
        "https://ap1.mobai12.top",
        "https://ap1.wuyti.top",
        "https://47.76.165.64",
        "https://47.239.185.176"
      ],
      off_1c: "8899",
      off_20: "8891"
    }

→ 4 个候选 base URL，端口 8899（off_1c）与 8891（off_20）。linePreferenceKey4 是 SharedPreferences 里的线路偏好键（pp+0xed60）。

### 3.5 加密（SharkEnc / SharkCrypto）

| 方法 | addr | size | 结论 |
|---|---:|---:|---|
| SharkEnc.enc | 0x3f937c | 0xf8 | AES 加密：Key("f40787883820a11zd152c83d63265c40")；SecureRandom 生成 IV；Encrypter.encrypt；Base64.encode；Uri.encodeComponent |
| SharkEnc.dec | 0x426320 | 0xd4 | Base64.decode → Encrypted → AES.decrypt → Uri.decodeComponent |
| XEncryptRes.xOption | 0x3f9304 | 0x78 | 返回 Map，key 为 "x-shark-key"，value 为请求加密结果 |
| SharkCrypto.rsaEncrypt | 0x5d6448 | 0xd8 | 内嵌 RSA 公钥（base64 PEM，约 450 字符，2048-bit），RSAKeyParser → Encrypter.encrypt → Base64 |

这是方法级确认（不是猜测）：SharkEnc.enc/dec 的 asm 明确出现固定 key 字符串与 AES 调用序列；SharkCrypto.rsaEncrypt 明确出现 -----BEGIN PUBLIC KEY----- 的 base64 PEM 与 RSAKeyParser。私钥不在 APK 内。

### 3.6 路由表（RouterTable 12 个方法）

| 方法 | addr | size |
|---|---:|---:|
| RouterTable.getPages | 0x675230 | 0x400 |
| RouterTable.audioPlayer | 0x5c86a0 | 0x30 |
| RouterTable.audioDetail | 0x5d4f8c | 0x30 |
| RouterTable.login | 0x5f2eac | 0x48 |
| RouterTable.adSetup | 0x67574c | 0x30 |
| RouterTable.notFoundPath | 0x67577c | 0x30 |
| RouterTable.register | 0x6757ac | 0x30 |
| RouterTable.setup | 0x6757dc | 0x30 |
| RouterTable.playHistory | 0x67580c | 0x30 |
| RouterTable.audioSearch | 0x67583c | 0x30 |
| RouterTable.splash | 0x675900 | 0x2c |

从 pp.txt 路由常量与 RouterModel.generateGetPage @0x675660 配对的路由：

| 路由字符串 | 页面类 |
|---|---|
| /LoginView | LoginView |
| /AudioPlayerScreen | AudioPlayerScreen |
| /adSetup | AdSetupView |
| /404 | 404 页面（Text "404页面"） |
| /RegisterView | RegisterView |
| /setup | Setup |
| /playHistory | PlayHistory |
| /audioDetail | AudioDetail |
| /searchList | SearchScreen |

RouterTable.getPages 中有 10 条 RouterModel.generateGetPage 调用，正好对应 10 个 RouterTable 静态字段（含 splash/notFoundPath）。

---

## 4. 模型 / 状态字段（方法级 asm 证据）

### 4.1 AudioBookModel（class id 346，size 0x44，field offset 0x8）

| 字段 | 类型 | 偏移 |
|---|---|---:|
| entityId | String | 0x8 |
| source_api | String | 0xc |
| id | String | 0x14 |
| title | String | 0x18 |
| category | String? | 0x24 |
| author | String? | 0x28 |
| performer | String? | 0x2c |
| score | String? | 0x30 |
| view | String? | 0x34 |
| lick | String? | 0x38 |
| total | int? | 0x3c |
| sourceList | List<AudioSourceModel>? | 0x40 |

方法：AudioBookModel.toJson @0x421ba8 (0x48)、AudioBookModel.sourceList @0x4225ec (0x38)、AudioBookModel.fromJson @0x422774 (0x130)。_$AudioBookModelToJson @0x421bd8 的 JSON key（15 个）：entityId、source_api、paymentType、id、title、cover、desc、category、author、performer、score、view、lick、total、sourceList。注意 paymentType/cover/desc 出现在 JSON 但不在上面的 12 个实例字段声明中（可能由父类/扩展/动态字段提供，未确认）。

### 4.2 AudioSourceModel（class id 345，size 0x1c）

| 字段 | 类型 | 偏移 |
|---|---|---:|
| url | String | 0x8 |
| title | String | 0xc |
| index | int | 0x10 |
| entityId | String | 0x14 |

方法：AudioSourceModel.toJson @0x4221a4 (0x48)。

### 4.3 BookConfigInfo（JSON 14 键）

_$BookConfigInfoToJson @0x3e1258 (0x1d0) / _$BookConfigInfoFromJson keys：

bookName、gradeName、cover、sourceApi、bookId、offset、index、groupIndex、sourceIndex、progress、skipHead、skipEnd、doubleSpeed、orderType。

方法：BookConfigInfo.toJson @0x3e1228 (0x48)；BookConfigInfo.duration @0x5c4d2c (0x58)（progress 以毫秒 → Duration 秒）。

### 4.4 AccountBindInfo（JSON 5 键）

type、ck、phone、isVip、vipExpireTime；_$AccountBindInfoToJson @0x599cc8，_$AccountBindInfoFromJson @0x893b18。

### 4.5 ValidCountInfo（JSON 3 键）

entityId、sourceApi、count；_$ValidCountInfoToJson @0x3e1508，_$ValidCountInfoFromJson。

### 4.6 CurrentPlayingSnapshot / GoToPlayParams

- CurrentPlayingSnapshot class 存在（class id 353，size 0x1c），有 toJson/fromJson/匿名闭包方法；与 PlayerSourceController.cacheCurrentPlayingSnapshot @0x5ae854 对应。
- GoToPlayParams（class id 339，size 0x30）字段：audioBookModel AudioBookModel @0x20、initWidthBookId bool @0x2c、entityId String @0x24、sourceApi String @0x28；init @0x5c5248、fetchAudioBookModel @0x5c52c0。

---

## 5. 方法级调用图（核心结论）

完整 1,012 条内部边见 docs/research/wuyu-aot-callgraph.txt。Top callee：

| 被调用 | 次数 |
|---|---:|
| SharkToast.show | 84 |
| BaseApi.BaseApi | 38 |
| MyAudioHandler.updatePlackBackState | 21 |
| UserController.token | 19 |
| SharkToast.loading1 | 19 |
| UserController.userLevel | 15 |
| UserController.initUserDetail | 14 |
| SharkEnc.enc | 10 |
| AudioBookModel.fromJson | 10 |
| ColorUtile.boxShadow | 10 |
| RouterModel.generateGetPage | 10 |

**能确认的调用语义：**

1. 搜索：AggregationApi.search @0x390208 先 AuthNetwork.check @0x428cf4，再同时调用 XmApiService.search @0x427c90、LrApiService.search @0x423e60、QtApiService.search @0x423230、TyApiService.search @0x390f7c；FqApiService 为空类，未参与。
2. 详情：AudioApi.getOtherBookInfo @0x5c5448 → AggregationApi.getBookInfo @0x5c54a8 → xm/lr/qt/ty 四个 getBookInfo；AudioApi.getAudioSourceList @0x894a54 → AggregationApi.sourceListDetail @0x894b4c。
3. 播放：PlayerController.initPlayer @0x5ae9dc 先读 BookConfigController.getConfig @0x5c4d84，构建 _buildMediaQueue @0x5be6f4，初始化 MyAudioHandler.initQuote @0x5be3ac，再 play @0x5b8c98；_saveProgress @0x5b8f64 调 BookConfigController.updateConfig @0x5966e0。
4. 加载 URL：MyAudioHandler._performLoadUrl @0x5ba9f4 是播放 URL 解析中心：BookConfigController.getConfig → createPlayUrl @0x5bcdec → PlaybackResumePolicy.resolveInitialPosition @0x5bcdb0 → getFinalUrl @0x5bc578 → updatePlackBackState → _loadFailedToastMessage/_loadFailedLogMessage。
5. 登录：UserController.login @0x5a4e80 → UserApiV2.login @0x5aa85c → SharedController.setToken @0x5aa7dc → initUserDetail @0x598f84 → downloadInfo @0x5a9efc。
6. 路由：RouterTable.getPages @0x675230 调用 RouterModel.generateGetPage @0x675660 10 次，覆盖所有页面路由。
7. 加密：SharkEnc.enc 被 10 个调用点使用，包括 AudioApi.getTyAudioSourceGroupList @0x6f76c4、UserApi.bindCk @0x5a5fe4、UserApiV2.getUserDetail @0x599d98、UserApiV2.login @0x5aa85c、UserApiV2.loginCheck @0x5aab20、LrCookieApi.fetch @0x425e48、TyApiService.search @0x390f7c 等。

---

## 6. 书源与 API 的 AOT 侧结论

### 6.1 书源

- api/bp/xm.dart：XmApiService 6 个方法，search/getBookInfo/sourceListDetail 齐全；XmSearch @0x428a74 是搜索实现。
- api/bp/lr.dart：LrApiService 9 个方法，含 _getWithCookie @0x424304、_cookieInvalid @0x424d98、_cookies @0x426a90、LrSearchCookieCache.get @0x4250e4；确认懒人走 Cookie/缓存。
- api/bp/qt.dart：QtApiService 7 个方法；generateRandomMobileUA @0x423720 表明请求需要随机移动 UA。
- api/bp/ty.dart：TyApiService 5 个方法；TyAudioApi 在 api/audio.dart 中有 getTyAudioSourceGroupList @0x6f76c4。
- api/bp/fq.dart：FqApiService extends BpApi {} 空实现（asm 179 bytes），1.3.14 不可用。
- api/bp/bp.dart：BpApi.generateRandomMobileUA @0x425078；api/bp/aggregation_api.dart 是四路聚合。

### 6.2 网络 API / base URL

- ServerBaseUrl 4 个候选 + 端口 8899/8891（第 3.4 节）。
- BaseApi 有线路切换（NetworkLine）和失败重试（_retryWithNextLine @0x3f4984、_shouldRetryWithNextLine @0x3f4c80）。
- 已确认 API 路径（来自 libapp 字符串 + 方法名）：/app-config、/app-config/ad、/app-config/checkVersion、/app-book/config、/app-book/getBookshelf、/app-book/sync、/app-book/syncBookshelf、/app-client/clearBookShelves、/app-user/bindInfo、/app-user/unbindInfo、/user/detail、/user/getQrcode、/user/ints、/user/login、/user/loginCheck、/user/register、/user/updateAdConfig、/flower/*、/gift/*、/rank/day、/book-feed-back/add、/bp/*、/ajax/*。完整列表见 task-33 的 wuyu-urls.txt。

---

## 7. 与 task-33 / task-35 的关系

- task-33（wuyu-static-analysis.md）完成 APK/DEX/资源/assets 的全景与字符串层；本报告在其基础上完成 libapp.so 的方法级符号与反汇编。
- task-35（wuyu-native-assets.md）完成 native/assets 取证；本报告直接使用其 assets/1561739095、zlsioh.dat、novel_reader_boot_classes.zip 结论，不重复展开。
- 本报告只新增 wuyu-aot-deep.md 与 4 个 AOT 提取附录，不改任何项目代码。

---

## 8. 证据文件与复现

### 8.1 原始产物（/tmp）

| 路径 | 说明 |
|---|---|
| /tmp/blutter-out-full/asm | 77MB，1,181 个 .dart 汇编（含 shengjian 104 个文件 / 1,013 方法） |
| /tmp/blutter-out-full/pp.txt | 2.0MB，46,144 行，1,124 Field 条目 |
| /tmp/blutter-out-full/objs.txt | 852KB，42,730 行，3,286 个对象 dump |
| /tmp/blutter-out-full/blutter_frida.js | Frida 模板 380KB |
| /tmp/blutter-out-full/ida_script | IDA 脚本 13MB |
| /tmp/blutter-out/asm | no-analysis 版本（6.4MB）作为方法签名对照 |

### 8.2 docs/research 附录

| 文件 | 内容 |
|---|---|
| wuyu-aot-methods.txt | 1,013 条 shengjian 方法（文件/类/签名/addr/size） |
| wuyu-aot-classes.txt | 272 个 shengjian 类（文件/类名） |
| wuyu-aot-fields.txt | 1,124 个 field 条目（从 pp.txt 提取） |
| wuyu-aot-callgraph.txt | 1,012 条 shengjian 内部调用边（含 caller/callee addr） |

### 8.3 复现命令

    rm -rf /tmp/blutter/dartsdk/v3.12.2
    mkdir -p /tmp/blutter/dartsdk
    cd /tmp/blutter/dartsdk
    GIT_HTTP_VERSION=HTTP/1.1 git clone --depth 1 --branch 3.12.2 --single-branch --filter=blob:none --sparse https://gitee.com/mirrors/dart.git v3.12.2
    cd v3.12.2
    git sparse-checkout set runtime tools third_party/double-conversion
    /opt/python/bin/python3 /tmp/blutter/scripts/dartvm_make_version.py /tmp/blutter/dartsdk/v3.12.2 ace654289f5abc240509fc941453ebc5
    cd /tmp/blutter
    /opt/python/bin/python3 -u blutter.py /tmp/wuyu-apk/lib/arm64-v8a /tmp/blutter-out --no-analysis
    /opt/python/bin/python3 -u blutter.py /tmp/wuyu-apk/lib/arm64-v8a /tmp/blutter-out-full

### 8.4 已知限制

1. **单点分析错误**：handleOptionalNamedParameters 报 nextParamAddr == 0 || ...，Blutter 继续输出，但该函数的 IL/伪代码可能不完整；不影响其它 1,180+ 个文件。
2. **FqApiService 为空**：说明 1.3.14 的 fq 书源没有方法实现（或未编译进 AOT），不应在动态分析中把它当作可用源。
3. **6 个源路径无独立 asm**：.g.dart 生成文件（音频/账号/配置模型）和 time_app/lib/main.dart 没有独立函数，属于生成代码/未使用模块；另有 4 个文件名在字符串池带尾字符（ad_controller.dartH、audio_source_model.dartr、xm_view.dart"、RankController.dartd），实际文件已生成。
4. **地址语义**：所有 addr 为 libapp.so AOT code offset；若要下断点/调用，需要加上运行时加载基址（本次运行日志 libapp is loaded at 0x7ea1f8f000，仅作示例，不是固定值）。
5. **方法名/字段名来自 AOT 符号恢复**，不是原始源码；变量名、局部变量语义仍需人工读汇编推断。

---

## 附录 A. 方法清单样例（完整见 wuyu-aot-methods.txt）

    file	class	method	addr	size
    shengjian/views/audio/models/audio_book_model.dart	AudioBookModel	AudioBookModel.toJson(AudioBookModel)	0x421ba8	0x48
    shengjian/views/audio/models/audio_book_model.dart	AudioBookModel	AudioBookModel.fromJson(/* No info */)	0x422774	0x130
    shengjian/api/audio.dart	AudioApi	getOtherBookInfo(/* No info */) async	0x5c5448	0x60
    shengjian/api/bp/aggregation_api.dart	AggregationApi	search(/* No info */) async	0x390208	0x3d4
    shengjian/views/audio/views/player/controller/player_controller.dart	PlayerController	initPlayer(/* No info */) async	0x5ae9dc	0x25c
    shengjian/views/audio/views/player/controller/player_controller.dart	PlayerController	_saveProgress(/* No info */) async	0x5b8f64	0x380
    shengjian/utils/shark_encrypt.dart	SharkEnc	enc(/* No info */)	0x3f937c	0xf8
    shengjian/utils/shark_encrypt.dart	SharkEnc	dec(/* No info */)	0x426320	0xd4

## 附录 B. 完整 method/class/field/callgraph 文件

- docs/research/wuyu-aot-methods.txt：1,013 行数据 + header。
- docs/research/wuyu-aot-classes.txt：272 个类 + header。
- docs/research/wuyu-aot-fields.txt：1,124 个字段名。
- docs/research/wuyu-aot-callgraph.txt：1,012 条内部调用边。
