# 摸鱼听书 PluginEnv.decryptData 与响应密钥最终报告

> **SUPERSEDED（历史快照）**：PluginEnv/KDF 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 任务：task-66；目标 com.crawler.listener V1.29；libmediacore.so SHA-256 9ecb40f4a7dac0a18d459fbea6c0d1bba73d4492d4ad11968f40d62537f7e6f2
> 时间：2026-11-30 00:26–00:50（Asia/Shanghai）
> 性质：只读 APK/DEX/JNI 静态分析 + 既有 ptrace 样本复核；只写 docs/research/

## 0. 结论

1. “decryptResponseNative 邻接签名 (Context)Z”是误读。decryptResponseNative 的 JNI name 是 0xc2a7，signature 是 0xba64 = (Ljava/lang/String;)Ljava/lang/String;，function 0x5a0bc。0xc2bd 的 (Landroid/content/Context;)Z 属于 initCoreRuntimeNative（name 0xcd2d），是另一个 JNI 表项。
2. 插件 SourceResponseDecryptor.decryptDataField 确实调用 PluginEnv.decryptData(String, Continuation)：smali 第 1292 行；第 457 行是盗版提示的同类调用。插件仅解析 code/message/data/notice_type，没有 key/IV/nonce 或 AES/ChaCha 实现。
3. PluginEnv 是插件契约接口，HostPluginEnv 是宿主实现。APK 的 classes.dex 只有 334 个 class_defs；HostPluginEnv 仅作为字符串/源文件名出现在字符串池，baksmali 没有生成 HostPluginEnv.smali。主 DEX 无法恢复该方法体。
4. base.vdex 内嵌 DEX 也是 110,840,296 B / 334 class_defs，无额外业务 DEX；libmediacore JNI 表没有 decryptData，只有 decryptResponseNative、encryptANative、decryptPluginDatNative、checkSignatureNative、initCoreRuntimeNative。HostPluginEnv.decryptData 很可能是 360 隐藏 DEX 里的 Kotlin 包装，最终走 decryptResponseNative，但当前没有类体可证明。
5. 没有新响应 key/IV：SourceSecurityUtils.JKEY=myts2026j20260709201238 是签名 JKEY，不是 data key；插件 SourceResponseDecryptor 内无 key。运行时仍只有 seed myts2026skihy87hwfo5o69、response salt MYTS_RESP_2026_SALT_20261115000000、AES salt MYTS_A_2026_SALT_20260802000000。
6. PLAIN/CIPHER 仍只证明 12-byte header + 等长流：check-update 372->384，plugin 302->314。147 条 data 未全解，不伪造明文。

## 1. JNI 表核对

| 表项 | name | signature | function |
|---:|---|---|---:|
| 0x4fc818 | decryptResponseNative (0xc2a7) | (Ljava/lang/String;)Ljava/lang/String; (0xba64) | 0x5a0bc |
| 0x4fc860 | initCoreRuntimeNative (0xcd2d) | (Landroid/content/Context;)Z (0xc2bd) | 0x5af4c |

(Context)Z 是 initCoreRuntimeNative 的签名；decryptResponseNative 仍是字符串输入/字符串输出的 native 数据解密入口。

## 2. 插件调用链

SourceResponseDecryptor.decryptDataField：
- 读取外层 JSON 的 code、message、data、notice_type；
- code != 200 走异常/盗版提示；
- code == 200 且 data 非空时调用 PluginEnv.decryptData(data, continuation)；
- 返回值再做 JSON 检查。

smali：
    line 1292: invoke-interface {v2, v11, v8}, Lcom/crawler/listener/plugins/contract/PluginEnv;->decryptData(Ljava/lang/String;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;
    line 457:  invoke-interface {v0, v4, v9}, ...->decryptData(...)

插件 DEX 中无 crypto/key 常量；SourceResponseDecryptor 没有实际解密循环。

## 3. HostPluginEnv 可恢复性

- /tmp/moyu/classes.dex: DEX magic dex\n039，class_defs_size=334；HostPluginEnv 字符串存在，但 baksmali 输出 334 个类，无 HostPluginEnv.smali。
- /tmp/base.vdex: vdex027，内嵌 DEX 同为 110,840,296 B / 334 class_defs；无额外业务 DEX。
- HostPluginEnv.kt、HostPluginEnv$decryptData$2 等只在字符串池；真实类体在 360 加固隐藏 DEX，当前 APK/主 DEX 无法恢复。
- libmediacore JNI 表没有 decryptData，说明它不是 JNI 注册方法；它是隐藏 Kotlin 类，可能调用 native decryptResponseNative。

## 4. 运行时 key 材料

| 静态 VA | 内容 | 作用 |
|---|---|---|
| 0x505b80 | MYTS_A_2026_SALT_20260802000000 | AES salt |
| 0x505b98 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

SourceSecurityUtils.JKEY=myts2026j20260709201238 是签名 JKEY，不是响应 data key。

## 5. PLAIN/CIPHER 与 147

- check-update: 372 -> 384，nonce 2d5660901912c54a52bc5e6e
- plugin: 302 -> 314，nonce 8039eb290e5c6071cd23610d
- KS = C[12:] XOR P；SHA-256 分别 93f1245a... 和 7bc916c5...
- 147 条 data 未全量解出；未把候选 key/伪造明文写入样本。

## 6. 脚本与产出

- docs/research/moyu_plugin_decrypt_check.py：检查 PluginEnv 调用行、DEX class_defs、JNI name/signature。
- 实际输出：
    PluginEnv.decryptData call lines: [457, 1292]
    main DEX class_defs_size=334
    HostPluginEnv string present=True
    decryptResponseNative signature = (Ljava/lang/String;)Ljava/lang/String;
    initCoreRuntimeNative signature = (Landroid/content/Context;)Z

## 7. 最终判断

PluginEnv.decryptData 是宿主侧接口；插件只负责解析信封并调用。decryptResponseNative 的 JNI 签名仍是 (String)String，不是 (Context)Z。现有 APK 只有 334 类壳 DEX，HostPluginEnv 真实类体不在其中；响应 key/IV 未恢复，147 条未全解。报告保留真实证据和边界，不伪造明文。
