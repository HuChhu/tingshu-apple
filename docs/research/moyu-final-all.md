# 摸鱼听书 KDF/147 条最终报告（task-55）

> **SUPERSEDED（历史快照）**：KDF 中间汇总；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so decryptResponseNative（0x4fc818 -> 0x5a0bc -> 0x14372c）
> 时间：2026-11-29 23:20–23:50（Asia/Shanghai）
> 性质：本地只读逆向 + root ptrace；只写 docs/research/，不公开仓库。

## 0. 结果

| 项 | 结果 |
|---|---|
| ptrace 命中 | 已命中 libmediacore base+0x14372c（pid 14101，tid 27784） |
| 命中时寄存器 | pc=base+0x14372c；x0、x1、x2、sp 见第 1 节 |
| x1 输出对象 | std::string：cap=0x179（377）、size=0x174（372）、data ptr=0xb400007ccb565c |
| 明文对应 | 372 字节正好等于 check-update 明文 UTF-8 长度；x1 是 decryptResponseNative 输出 |
| x0/x2/栈 | 原始 hex 已落盘 docs/research/moyu-ptrace-raw.txt |
| 成功明文 | plugin、check-update 两条完整 JSON（见 docs/research/moyu-ptrace-plain-samples.txt） |
| 147 条 | 147 条 data 已做长度/格式分类；本次仍未全量解出，报告不伪造 |

## 1. ptrace 命中记录

第一次命中（runtime base 0x7c0e839000）：

    HIT tid=27784
    pc=7c0e97c72c  (base + 0x14372c)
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

x1 std::string 对象：

    cap  = 0x179 = 377
    size = 0x174 = 372
    ptr  = 0xb400007ccb565c (canonical 0x7ccb565c)

x0 对象前 256B（raw）：

    e045e5977d000000 001856cb7c0000b4 c0d6069e7d0000b4 0000000000000000
    80000000fcffffff 0060a64c7e000000 0000000000000000 0000000000000000
    ...

x2 对象前 256B（raw）：

    00b858cb7c000000 00105ecb7c000000 0000000000000000 6c000000e4000000
    0c00000000000000 2c00000000000000 ffffffff01000000 0300000000000000
    880d57cb7c000000 6b00000000000000 ffffffff01000000 0400000000000000

栈前 256B（raw）：

    c03a6bc07c000000 74665faa00000000 280e52a800000000 56b69437fe6a57f0
    0902000000000000 0200000000000080 bf47cb7c0000b400 1856cb7c0000b400
    7901000000000000 7401000000000000 5c56cb7c0000b400 d01856cb7c0000b400

完整原始记录：docs/research/moyu-ptrace-raw.txt。

## 2. x0/x2 结构判断

- x1 已确认 std::string，cap/size/ptr 严格符合 libc++ 长字符串布局；size=372 直接对齐 check-update 明文。
- x0 前 8 字节是堆指针 0x7d97e545e0，后续包含 0xb400007ccb5618 等指针；更像调用上下文/缓冲结构，不是可直接读的以 null 结尾字符串。
- x2 前两个 qword 是 0x7ccb5800 / 0x7ccb5e10（起止/容量类指针），后面有 0x6c、0xe4、0x0c、0x2c 等整数；更像 std::vector/缓冲对象，不是 std::string。
- 栈中包含 x1 的 cap/size/ptr（7901... 7401... 5c56cb...），与 x1 对象相互印证。

## 3. cipher/keystream

已确认两条已知对：

| 样本 | plaintext UTF-8 | cipher decoded | diff |
|---|---:|---:|---:|
| check-update | 372 | 384 | 12 |
| plugin | 302 | 314 | 12 |

前 12 字节作为 nonce/header，其余为等长流密码；ptrace 的 x1 size=372 与 check-update 明文完全一致，验证该结构。

keystream 计算：

    KS = C[12:] XOR P

check-update keystream 前 64B：

    f0bacd08e43f49e44307291eb57398ead5eb6d2f53140d151877a97901cc9c4a
    c70531e7dedc6235182ff2d66d456baf261a0674944fbbfbc0259c62693ad38b

plugin keystream 前 64B：

    b69dc594e7d5df10bf4c4dbde452f4dc32380fbd565d895b97c7e6f575e9835b
    972627fdc10229e15541238ad4370680e812d38138485a9c1eefb59499538824

两条 keystream 不同、无 1/2/4/8/16/32 字节周期，排除固定 XOR key。已枚举 RC4/ChaCha20/Salsa20/AES-CTR/CFB/OFB 与 seed/salt 的 MD5/SHA1/SHA256/HMAC/PBKDF2 派生，未找到前 16 字节完全一致的候选。

## 4. 运行时 key 材料

| 静态 VA | 内容 | 意义 |
|---|---|---|
| 0x505b80 | MYTS_A_2026_SALT_20260802000000 | AES salt |
| 0x505b98 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

运行时拼接串：myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000，长度 57。

## 5. 成功明文

### check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

### plugin

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

完整 PLAIN+CIPHER：docs/research/moyu-ptrace-plain-samples.txt。

## 6. 复现

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell "su -c 'grep libmediacore /proc/<pid>/maps | head -1'"
    # BASE = 第一段起始地址
    adb -s 127.0.0.1:5555 shell "su -c '/data/local/tmp/moyu_ptrace_all2 <pid> 0x<BASE> /data/local/tmp/ptrace.txt'"
    adb -s 127.0.0.1:5555 pull /data/local/tmp/ptrace.txt /tmp/ptrace.txt

本地工具源码：/tmp/moyu_ptrace_all2.c（attach 全部线程、BRK、getregs、std::string dump）。

## 7. 限制与结论

1. ptrace 已命中 0x14372c 并证明 x1 是输出 std::string（cap=377 / size=372 / ptr 已记录）；但本次只稳定捕获到 check-update 一次调用，其余 145 条未逐个触发。
2. x0/x2 结构已 dump：x0 是调用上下文/缓冲结构，x2 是 vector/缓冲对象；两者未呈现可直接复制的 key/IV 字符串，KDF 仍需继续从 0x1681c8/0x168300/0x168694 下钻。
3. 147 条未全解；报告保留原始 ptrace 记录、两条完整 PLAIN/CIPHER 与 keystream 证据，不伪造剩余明文。
