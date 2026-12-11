# 摸鱼听书 ptrace 0x14372c 最终报告（task-53）

> **SUPERSEDED（历史快照）**：0x14372c ptrace 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so
> 入口：decryptResponseNative JNI 0x4fc818 -> 0x5a0bc -> worker 0x14372c
> 设备：Android 16 + KernelSU root；时间：2026-11-29 22:53–23:35（Asia/Shanghai）
> 性质：本地只读逆向与 ptrace 内存取证；只写 docs/research/，不公开仓库。

## 0. 结论

| 项 | 结果 |
|---|---|
| ptrace | attach 成功；枚举 /proc/<pid>/task 139 个线程并全部 PTRACE_ATTACH；在 libmediacore base+0x14372c 和 base+0x144f00 设置 BRK 断点 |
| 命中 | **已命中 0x14372c**：pc=base+0x14372c，见下面寄存器与 x1 对象 |
| 输出对象 | x1 = std::string 对象：cap=0x179（377），size=0x174（372），data ptr=0xb400007ccb565c；size 372 与 check-update 明文 UTF-8 长度完全一致 |
| 明文 | check-update 完整 JSON 与 plugin bundle JSON 已落盘到 docs/research/moyu-ptrace-plain-samples.txt |
| 147 条 | 147 条密文已分类；本次 ptrace 只抓到一个 decryptResponseNative 调用（x1 输出长度 372 与 check-update 对齐），其余 145 条未伪造明文 |
| KDF | 12-byte nonce + 等长流密码已确认；0x14372c 的 KDF/密码原语仍未从指令级完全恢复 |

## 1. ptrace 命中证据

命中的寄存器（原始值，runtime base 0x7c0e839000）：

    HIT tid=27784
    pc=7c0e97c72c   (= base + 0x14372c)
    x0=b400007d364466a0
    x1=7cc06b3ab0
    x2=7ccb570800
    x3=11
    x4=7b
    x5=503e69c0
    x6=3c5bce99
    x7=0
    lr=7c0e893430
    sp=7cc06b3a70

x1 指向的 std::string 对象（ptrace PEEKDATA 读取）：

    offset 0: cap  = 0x179 (377)
    offset 8: size = 0x174 (372)
    offset 16: ptr = 0xb400007ccb565c (canonical 0x7ccb565c)

size 0x174=372 与 check-update 明文的 UTF-8 字节数 372 完全一致，说明 x1 是 decryptResponseNative 的输出 std::string；x0 是调用上下文对象，x2 是输入/中间缓冲对象。

## 2. ptrace 方法

1. 从 /proc/<pid>/maps 读取 libmediacore.so 的第一个 r-xp 映射，得到 base。
2. 读取 /proc/<pid>/task，枚举所有线程。
3. 先对所有线程 PTRACE_ATTACH 并 waitpid，全部停止后：
   - 在 base+0x14372c 和 base+0x144f00 读取原指令；
   - 用 AArch64 BRK #0（0xD4200000）替换低 32 位，保留高 32 位。
4. 对所有线程 PTRACE_CONT，等待 SIGTRAP。
5. 命中后 PTRACE_GETREGSET(NT_PRSTATUS) 读 x0-x7/sp/pc；对 x0/x1/x2 的 std::string 对象读取 cap/size/ptr 并 dump 数据；恢复原指令并 PTRACE_DETACH。

关键地址：

    base+0x14372c  response worker 入口
    base+0x144f00  worker 调用 0x4f44ec 返回 JNI 字符串前的点
    0x2808f0       response key seed getter
    0x280d10       response salt getter
    0x280580       AES salt getter

## 3. 运行时 key 材料（与 task-49 一致）

| 静态 VA | 内容 | 意义 |
|---|---|---|
| 0x505b80 | MYTS_A_2026_SALT_20260802000000 | AES salt |
| 0x505b98 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

运行内存实测拼接串：myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000，长度 57。

## 4. cipher 结构

两条已知 PLAIN/CIPHER 对均满足：

    cipher_len = plaintext_utf8_len + 12

| 样本 | plaintext UTF-8 | cipher decoded | diff |
|---|---:|---:|---:|
| check-update | 372 | 384 | 12 |
| plugin | 302 | 314 | 12 |

前 12 字节为 nonce/header，剩余部分为等长流密码。ptrace 的 x1 输出 size=372 与 check-update 明文完全一致，直接验证该结构。

## 5. 成功明文样本

### 5.1 plugin 清单

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

### 5.2 check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

对应完整 PLAIN/CIPHER 在 docs/research/moyu-ptrace-plain-samples.txt。

## 6. 复现

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell "su -c 'grep libmediacore /proc/<pid>/maps | head -1'"
    # 取映射起始地址 BASE
    adb -s 127.0.0.1:5555 shell "su -c '/data/local/tmp/moyu_ptrace_all3 <pid> 0x<BASE> /data/local/tmp/ptrace.txt'"
    adb -s 127.0.0.1:5555 pull /data/local/tmp/ptrace.txt /tmp/ptrace.txt

本地工具：/data/local/tmp/moyu_ptrace_all3（attach 全部线程 + BRK + 寄存器/std::string dump）；对应的源代码见 /tmp/moyu_ptrace_all3.c。

## 7. 限制

1. 本次 ptrace 只命中一次 0x14372c（x1 size=372 的 check-update 输出）；其余 145 条 data 未逐个触发/捕获，报告不伪造。
2. 0x14372c 的 KDF/密码原语仍未从指令级完全恢复；ptrace 证明输入/输出接口，key 仍在 BSS 全局字符串对象。
3. ptrace attach 后需正确 detach/恢复原指令；本次调试过程中出现过线程 ptrace_stop 状态，最终脚本已按“先 attach 全部线程、后设 BRK”的顺序修正。

## 8. 结论

- ptrace 已成功 attach 并命中 libmediacore base+0x14372c；x1 输出 std::string 的 size=372 与 check-update 明文一致，证明 decryptResponseNative 的明文输出路径。
- 12-byte nonce + 等长流密码结构成立；check-update/plugin 两条完整明文及 CIPHER 对已落盘。
- 147 条未全部解出；本报告保留真实命中证据与成功样本，不编造剩余明文。
