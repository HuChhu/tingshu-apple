# 摸鱼听书 0x5a0bc / 0x720f0 实际 KDF 收口

> **SUPERSEDED（历史快照）**：KDF 路径中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 任务：task-65
> 目标：com.crawler.listener V1.29

## 结论

0x5a0bc 是 JNI decryptResponseNative 入口。0x720f0 是 JNI/字符串转换辅助，不是 KDF/key schedule。真正 response worker 是 0x14372c。0x43480 已在 task-60 排除为错误消息路径。

**追加证据（本轮）**：libmediacore 字符串中 `decryptResponseNative` 紧邻签名 `(Landroid/content/Context;)Z`，提示它可能不是 `(String)String` 的响应数据解密；插件 `SourceResponseDecryptor.decryptDataField` 实际调用 `PluginEnv.decryptData(String)`。因此 task-66 转向 PluginEnv 实现与响应密钥，避免继续在错误 JNI 入口上耗时。

## 0x5a0bc 调用链

5a340 调用 0x6a458；5a374 调用 0x4d4dc8；5a384 调用 0x4d6fd0；5a3e4 调用 0x720f0；5a42c 调用 0x14372c；5a6dc 调用 0x4f44ec 返回 JNI 字符串。

## 0x720f0 静态结论

0x720f0 序言保存 x19=x2、x20=x1、x21=x0；0x72c78 / 0x72e7c 是 blr x8 间接调用；0x72b74 调用 0x153cbb8。窗口内没有 0x503000 key 引用、没有 ldrb/strb 字节循环或 AES/ChaCha 常量。它是 JNI/字符串转换辅助，不是 KDF。

## ptrace

0x14372c 命中：x1 std::string cap=0x179、size=0x174=372，恰为 check-update 明文长度。x0/x2/栈见 docs/research/moyu-ptrace-raw.txt。
0x5a0bc/0x720f0 直接启动断点尝试：ptrace9 只有多个 exit status=9；moyu_entry_main 目标进程 status=b 退出，无有效 HIT，说明这两个入口上直接 BRK 不稳定。

## 响应格式

check-update 372 -> 384 bytes，plugin 302 -> 314 bytes，均为 12-byte header + 等长流密码。nonce 分别为 2d5660901912c54a52bc5e6e 和 8039eb290e5c6071cd23610d。KS = C[12:] XOR P；SHA-256 分别 93f1245a... 和 7bc916c5...。

## 147 条

/tmp/moyu.flows 有 233 条 flow / 148 条 API / 147 条 data。task-58 已建立 148 行 flow_id/url 映射，11 个唯一端点，6 类 inner-json；其余保留 raw 信封。147 条未全量解出，不用 0x720f0 或 0x43480 伪造明文。

## 脚本

docs/research/moyu_actual_kdf_check.py 运行输出：
check-update: plain=372 cipher=384 header=12 nonce=2d5660901912c54a52bc5e6e ks_sha256=93f1245a...
plugin: plain=302 cipher=314 header=12 nonce=8039eb290e5c6071cd23610d ks_sha256=7bc916c5...
PLAIN/CIPHER FORMAT OK

## 最终判断

0x5a0bc -> 0x720f0 -> 0x14372c 已定位；0x720f0 不是 KDF。实际 key/IV 派生仍在 0x14372c 的 OLLVM 数据流，ptrace 只能稳定观察 x1 输出 std::string，无法从 0x720f0 取 32B key/IV。147 条全量明文未完成，本报告保留真实样本与失败边界，不伪造。
