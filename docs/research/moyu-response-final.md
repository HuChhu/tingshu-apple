# 摸鱼听书响应解密最终报告（task-63）

> **SUPERSEDED（历史快照）**：响应路径中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so
> 路径：decryptResponseNative JNI 0x4fc818 -> 0x5a0bc -> 0x720f0 -> 0x14372c
> 时间：2026-11-30 00:06–00:30（Asia/Shanghai）
> 性质：本地只读逆向 + root ptrace；只写 docs/research/，不公开仓库。

## 0. 结果

| 项 | 结果 |
|---|---|
| 0x5a0bc | JNI 入口：x0=JNIEnv，x1=jobject，x2=jstring 输入；随后转 std::string 并调用 0x720f0 与 0x14372c |
| 0x720f0 | JNI/字符串转换辅助：序言 x19=x2、x20=x1、x21=x0；0x72b0c/0x72c78/0x72e7c 为 blr x8 间接调用；不是 key schedule |
| ptrace 命中 | 在 0x14372c 命中，x1=std::string cap=0x179 size=0x174（372B），ptr=0xb400007ccb565c |
| cipher 格式 | 12-byte nonce/header + 等长流密码；check-update 372→384，plugin 302→314 |
| 明文样本 | plugin、check-update 完整 JSON 已落盘 docs/research/moyu-ptrace-plain-samples.txt |
| 147 条 | 未全量解出；本报告不伪造剩余明文 |

## 1. 0x720f0 静态结论

0x720f0 序言：

    720f0: stp x29,x30,...
    72104: mov x19,x2
    72108: mov x20,x1
    7210c: mov x21,x0
    72110: mrs x8,TPIDR_EL0
    ...
    72b0c: blr x8
    72b74: bl 0x153cbb8
    72c78: blr x8
    72e7c: blr x8
    72e94: bl __stack_chk_fail

判断：0x720f0 是 **JNI/字符串转换辅助**（保存 x0/x1/x2、间接调用 JNI/虚函数），不是 AES key schedule，也不包含可直接读取的 32-byte key/IV 常量。

0x5a0bc 调用顺序：

    5a340: bl 0x6a458   std::string 构造
    5a374: bl 0x4d4dc8
    5a3e4: bl 0x720f0   JNI/字符串转换
    5a42c: bl 0x14372c  response worker
    5a46c: bl 0x19e844
    5a6dc: bl 0x4f44ec  JNI 返回

## 2. ptrace 证据（0x14372c）

命中：

    HIT tid=27784
    pc=7c0e97c72c  (base+0x14372c)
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

x1 std::string：

    cap = 0x179 (377)
    size = 0x174 (372)
    ptr = 0xb400007ccb565c

size 372 与 check-update 明文 UTF-8 长度完全一致，故 x1 是 decryptResponseNative 输出。x0/x2/栈原始 hex 见 docs/research/moyu-ptrace-raw.txt。

补充尝试：把 BRK 直接设在 0x5a0bc/0x720f0 时，App 线程出现 status=9 退出且无有效命中；0x14372c 断点稳定命中，是当前最可靠的观察点。

## 3. 已知明文/密文与 keystream

| 样本 | plaintext UTF-8 | cipher decoded | diff |
|---|---:|---:|---:|
| check-update | 372 | 384 | 12 |
| plugin | 302 | 314 | 12 |

KS = C[12:] XOR P；keystream 前 64B：

    check-update:
    f0bacd08e43f49e44307291eb57398ead5eb6d2f53140d151877a97901cc9c4a
    c70531e7dedc6235182ff2d66d456baf261a0674944fbbfbc0259c62693ad38b

    plugin:
    b69dc594e7d5df10bf4c4dbde452f4dc32380fbd565d895b97c7e6f575e9835b
    972627fdc10229e15541238ad4370680e812d38138485a9c1eefb59499538824

无周期/无重复，排除固定 XOR；cipher 结构为 12-byte nonce/header + 等长流密码。

## 4. 运行时 key 材料

| 静态 VA | 内容 | 作用 |
|---|---|---|
| 0x505b80 | MYTS_A_2026_SALT_20260802000000 | AES salt |
| 0x505b98 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

拼接串实测：myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000（57 字节）。

## 5. 成功明文

### check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

### plugin

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

完整 PLAIN/CIPHER：docs/research/moyu-ptrace-plain-samples.txt。

## 6. 复现

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell "su -c 'grep libmediacore /proc/<pid>/maps | head -1'"
    adb -s 127.0.0.1:5555 shell "su -c '/data/local/tmp/moyu_ptrace_all2 <pid> 0x<BASE> /data/local/tmp/ptrace.txt'"
    adb -s 127.0.0.1:5555 pull /data/local/tmp/ptrace.txt /tmp/ptrace.txt

## 7. 结论与限制

- 0x5a0bc 是 JNI 入口，0x720f0 是 JNI/字符串转换辅助，真正解密 worker 是 0x14372c；0x14372c 的 x1 输出 std::string size=372 与 check-update 明文完全一致。
- 0x720f0 的间接 blr 调用未暴露 KDF key/IV；x0/x2/栈也不含可直接复制的 32-byte key。
- 147 条未全解；报告保留真实 0x14372c 命中证据、两条完整 PLAIN/CIPHER、keystream 和运行时 key 材料，不伪造剩余明文。
