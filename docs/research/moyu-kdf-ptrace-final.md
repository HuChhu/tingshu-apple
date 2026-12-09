# 摸鱼听书 0x14372c 静态 + ptrace KDF 还原报告（task-57）

> **SUPERSEDED（历史快照）**：KDF/ptrace 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so decryptResponseNative
> 入口：JNI 0x4fc818 -> 0x5a0bc -> 0x14372c
> 时间：2026-11-29 23:38–23:58（Asia/Shanghai）
> 性质：本地只读逆向 + root ptrace；只写 docs/research/，不公开仓库。

## 0. 结论

| 项 | 结果 |
|---|---|
| ptrace 命中 | **已命中** libmediacore base+0x14372c（pid 14101，tid 27784） |
| x1 输出对象 | std::string：cap=0x179（377）、size=0x174（372）、data ptr=0xb400007ccb565c |
| 明文验证 | 372 字节与 check-update 明文 UTF-8 长度完全一致，x1 是解密输出 |
| x0/x2/栈 | 已 dump 原始 hex（见第 1 节和 docs/research/moyu-ptrace-raw.txt） |
| 静态路径 | 0x14372c 调用 0xb6180、0x1681c8、0x168300、0x168694；0x144f00 返回 JNI 字符串 |
| KDF 材料 | seed=myts2026skihy87hwfo5o69；salt=MYTS_RESP_2026_SALT_20261115000000；AES salt=MYTS_A_2026_SALT_20260802000000 |
| 算法 | 12-byte nonce/header + 等长流密码已确认；具体 KDF/密码原语仍未完全恢复 |
| 147 条 | 本次仍只拿到 check-update/plugin 两条明文样本；报告不伪造剩余明文 |

## 1. ptrace 命中原始记录

    HIT tid=27784
    pc=7c0e97c72c  (libmediacore base 0x7c0e839000 + 0x14372c)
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

### x1 std::string（输出）

    cap  = 0x179 (377)
    size = 0x174 (372)
    ptr  = 0xb400007ccb565c (canonical 0x7ccb565c)

x1 对象前 96 字节（qword）：

    0x0: 0x179
    0x8: 0x174
    0x10: 0xb400007ccb565c00
    0x18: 0xb400007ccb5618d0
    0x20: 0x5ffe
    0x28: 0xb400007ccb561800
    0x30: 0xb400007ccb47bd00

### x0 对象前 96 字节（qword）

    0x0: 0x7d97e545e0
    0x8: 0xb400007ccb561800
    0x10: 0xb400007d9e06d6c0
    0x18: 0x0
    0x20: 0xfffffffc00000080
    0x28: 0x7e4ca66000
    0x30: 0x0

x0 是调用上下文/缓冲结构（包含多个堆指针），不是可直接读的 null-terminated key 字符串。

### x2 对象前 96 字节（qword）

    0x0: 0x7ccb58b800
    0x8: 0x7ccb5e1000
    0x10: 0x0
    0x18: 0xe40000006c
    0x20: 0xc
    0x28: 0x2c
    0x30: 0x1ffffffff
    0x38: 0x3
    0x40: 0x7ccb570d88

x2 呈 begin/end 指针加多个整数域，判断为 vector/缓冲对象（输入/中间缓冲区），不是 std::string。

### 栈前 96 字节（qword）

    0x0: 0x7cc06b3ac0
    0x8: 0xaa5f6674
    0x10: 0xa8520e28
    0x18: 0xf0576afe3794b656
    0x20: 0x209
    0x28: 0x200
    0x30: 0xb400007ccb47bf80
    0x38: 0xb400007ccb561800
    0x40: 0x179
    0x48: 0x174
    0x50: 0xb400007ccb565c00
    0x58: 0xb400007ccb5618d0

栈中 0x179/0x174 与 x1 的 cap/size 一致，进一步证明 x1 是本次 decryptResponseNative 的输出对象。

完整原始 stdout/stderr：docs/research/moyu-ptrace-raw.txt。

## 2. 静态路径

0x5a0bc 的关键序列：

    5a340: bl 0x6a458   std::string 构造
    5a374: bl 0x4d4dc8
    5a3e4: bl 0x720f0
    5a42c: bl 0x14372c  response worker
    5a46c: bl 0x19e844
    5a6dc: bl 0x4f44ec  JNI 返回

0x14372c worker 内部调用：

    14384c: bl 0xb6180   全局 key/字符串辅助
    143868: bl 0x1a79c4
    1438e4: bl 0x1a79c8
    1439c0: bl 0x1681c8
    143a0c: bl 0x168300
    143bbc: bl 0x168694
    144554: bl 0x168694
    144754: bl 0x168694
    144888: bl 0x168694

0x14372c 是高度 OLLVM 扁平化函数；x0/x2 的结构表明 key 不是通过 x0/x1 直接传入的 null-terminated 字符串，而是来自 BSS 全局对象/内部上下文。

## 3. 运行时 key 材料

| 静态 VA | 内容 | 作用 |
|---|---|---|
| 0x505b80 | MYTS_A_2026_SALT_20260802000000 | AES salt |
| 0x505b98 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

拼接串实测：myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000（57 字节）。

## 4. 已知 keystream 与密码格式

|cipher 长度 = plaintext + 12|check-update: 372 -> 384；plugin: 302 -> 314|
|---|---|

KS = C[12:] XOR P；两条 keystream 前 64B：

    check-update:
    f0bacd08e43f49e44307291eb57398ead5eb6d2f53140d151877a97901cc9c4a
    c70531e7dedc6235182ff2d66d456baf261a0674944fbbfbc0259c62693ad38b

    plugin:
    b69dc594e7d5df10bf4c4dbde452f4dc32380fbd565d895b97c7e6f575e9835b
    972627fdc10229e15541238ad4370680e812d38138485a9c1eefb59499538824

KS 无 1/2/4/8/16/32 周期，排除固定 XOR key；cipher 结构为 12-byte nonce/header + 等长流密码。

## 5. 候选枚举结果

已测试：RC4、ChaCha20（nonce 8/12/24）、Salsa20（nonce 8）、AES-CTR/CFB/OFB（nonce 12/16、counter 0/1）、seed/salt/组合的 MD5/SHA1/SHA256/HMAC/PBKDF2 派生；均未得到与已知 keystream 前 16B 完全一致的候选。

结论：KDF 的最终派生 key/IV 未在本次时限内由候选枚举或静态指令级恢复；ptrace 已确认真实调用点与输出对象，但 x0/x2 中未出现可直接复制的 key/IV 明文字符串。

## 6. 成功明文样本

### check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

### plugin

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

完整 PLAIN/CIPHER：docs/research/moyu-ptrace-plain-samples.txt。

## 7. 复现

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell "su -c 'grep libmediacore /proc/<pid>/maps | head -1'"
    # BASE = 第一段起始地址
    adb -s 127.0.0.1:5555 shell "su -c '/data/local/tmp/moyu_ptrace_all2 <pid> 0x<BASE> /data/local/tmp/ptrace.txt'"
    adb -s 127.0.0.1:5555 pull /data/local/tmp/ptrace.txt /tmp/ptrace.txt

## 8. 限制与结论

1. ptrace 已命中 0x14372c 并证明 x1 输出 std::string（cap=377/size=372/ptr 已记录），但只稳定捕获到 check-update 一次调用。
2. 0x14372c 的 KDF/密码原语未彻底恢复；x0/x2 是上下文/缓冲结构，不含可直接复制的 key/IV 字符串；147 条未全解，报告不伪造。
3. 已提供可复现的 ptrace 原始记录、两条完整 PLAIN/CIPHER 与 keystream 证据，供下一轮用更细粒度断点（内部 0x1681c8/0x168300/0x168694）继续。
