# 摸鱼听书 0x43480 / XOR-ARX 最终报告

> **SUPERSEDED（历史快照）**：0x43480 已证明是错误消息构造；本报告为负结果，147 条明文以 `moyu-jni-harness-final.md` 为准。

> 任务：task-60（0x43480 自定义 XOR-ARX / 全量明文）
> 目标：com.crawler.listener V1.29；libmediacore.so 5,235,568 bytes，SHA-256 9ecb40f4a7dac0a18d459fbea6c0d1bba73d4492d4ad11968f40d62537f7e6f2
> 时间：2026-11-29 23:49–00:30（Asia/Shanghai）
> 性质：本地只读逆向、Unicorn 模拟、已知 PLAIN/CIPHER 复算；只写 docs/research/，不公开仓库

## 0. 结论先行

**0x43480 不是响应解密函数，也不是 key schedule / XOR-ARX 密钥表。它是 JNI encryptANative 的错误消息构造路径。**

- 0x43480 在 flag=0 时执行 21,203 条 AArch64 指令（停在 0x57fd0）。
- 它读取 .data 0x503e90 的 32 字节源，写入 0x503ec0；输出首 32 字节为：

      4120e5b182e58aa0e5af86e8a2abe68b92e7bb9defbc9ae6988ee69687e4b8ba

  解码为 UTF-8：**A 层加密被拒绝：明文为**。完整 NUL 终止串为 **A 层加密被拒绝：明文为空**。

- 0x503e90 不是 AES/ChaCha 密钥，只是这段错误消息的编码源；0x503ec0 是输出缓冲区，不是加密状态。
- task-59 中“0x43480 是 32B key schedule / 自定义 XOR-ARX”的判断应纠正；0x43480 不能用于生成 147 条响应 keystream。
- 真正的响应路径是 JNI 0x5a0bc decryptResponseNative -> 0x720f0 辅助 -> 0x14372c 输出 std::string；0x43480 不在该主链上。

因此本任务的正确收口是：**否定 0x43480 的 key-schedule 假设，给出可复现的 Unicorn 证据和脚本；147 条响应明文仍需沿 0x5a0bc/0x720f0/0x14372c 数据流继续分析，不能用 0x43480 伪造解密结果。**

## 1. JNI 表证据

JNI 表在 .data.rel.ro 0x4fc7e0 起，每条为 name/signature/function：

| 表项 | name | signature | function |
|---:|---|---|---:|
| 0x4fc800 / 0x4fc808 / 0x4fc810 | encryptANative | ([BLjava/lang/String;)Ljava/lang/String; | 0x43480 |
| 0x4fc818 / 0x4fc820 / 0x4fc828 | decryptResponseNative | (Ljava/lang/String;)Ljava/lang/String; | 0x5a0bc |
| 0x4fc830 / 0x4fc838 / 0x4fc840 | decryptPluginDatNative | ([B)[B | 0x5a6e4 |

这直接证明 0x43480 是请求侧 encryptANative，不是响应解密入口。

## 2. 0x43480 静态与模拟

### 2.1 静态路径

- 入口：/tmp/libmediacore.dis 行 20149（VA 0x43480）。
- 0x434b4：ldar w8, [0x505ab0]；0x434d0 cmp w8,#0；0x434d4 cset eq。
- 0x434fc tbnz w8,#0 -> 0x43504；否则 b 0x57fd0。
- 0x43514 起：从 .data 0x503e90 逐字节读取 32 字节，做大量 ldrb/eor/and/orr/strb，写入 0x503ec0。
- 0x503ec0 是输出缓冲区；输出不是密钥。

### 2.2 Unicorn 模拟

使用 Unicorn 2.1.4 / ARM64，映射 libmediacore 的 3 个 PT_LOAD 段、栈 0x70000000、TLS 0x71000000，0x505ab0=0；从 0x43480 执行到 0x57fd0。

实际输出：

    instructions 21203
    503ec0_hex 4120e5b182e58aa0e5af86e8a2abe68b92e7bb9defbc9ae6988ee69687e4b8bae7a9ba0051ed208bf4c42f7c4d89a4ae4d1aa3c5415f454e43525950545f454d
    503ec0_utf8 A 层加密被拒绝：明文为空
    503e90_hex 264554244da9eeb4b720318d20b61bbb4b1ef751045c115c727d65322e6a3db4

0x503e90 输入 32 字节确实是 .data 的编码表；0x503ec0 输出是错误消息，不是 key state。

## 3. 真正的响应路径

0x5a0bc decryptResponseNative 的调用顺序：

    0x5a1c4 -> 0x6b21c    JNI 字符串/UTF-8 转换
    0x5a340 -> 0x6a458
    0x5a374 -> 0x4d4dc8   libc++ 字符串/容器辅助
    0x5a384 -> 0x4d6fd0   libc++ 字符串析构/释放
    0x5a3e4 -> 0x720f0    辅助函数
    0x5a42c -> 0x14372c   输出 std::string 的 worker

0x720f0 只是该路径上的辅助函数；0x14372c 才是 ptrace 观察到的输出 std::string 所在位置（x1 cap=0x179、size=0x174=372）。0x43480 不在这条链上。

## 4. 已知 PLAIN/CIPHER 复算

两条真实样本来自 docs/research/moyu-ptrace-plain-samples.txt：

| 样本 | PLAIN UTF-8 | CIPHER Base64 解码 | 差值 | nonce |
|---|---:|---:|---:|---|
| check-update | 372 | 384 | 12 | 2d5660901912c54a52bc5e6e |
| plugin | 302 | 314 | 12 | 8039eb290e5c6071cd23610d |

格式为 nonce[12] || 等长流密文；KS = C[12:] XOR P：

- check-update keystream SHA-256：93f1245ac34d6bad9d13dcb5dbbfb4249751c4dd36d3e0022903851ffe867ea0
- plugin keystream SHA-256：7bc916c5f6bb43d800cdbef5a131c706ec339588dbe7354f91431444c555b88b

两条 keystream 不同、无 1/2/4/8/16/32 周期；task-59 已枚举 AES-CTR/CFB/OFB、ChaCha20、Salsa20、RC4、LCG、固定 XOR 等候选，均无命中。0x43480 的输出是错误消息，不能把其 0x503ec0 当作 key 或 keystream。

## 5. 147 条的实际状态

- /tmp/moyu.flows：233 条 flow，148 条 API flow，其中 147 条含 {code,message,data}。
- data 解码长度 166–615 bytes，长度模 16 分布包含 0/1/6/7/9/10/13/14，排除裸 AES-CBC/ECB。
- task-58 动态采集已建立 148 条 flow_id/url 映射，取得 6 类 inner-json：plugin、check-update、VIP status、download-info、ad params、device-status；其余 5 类保留外层信封/密文，不伪造。
- 0x43480 无法解 147 条 data；真正的 KDF/流密码仍需从 0x5a0bc / 0x720f0 / 0x14372c 的数据流取 key/state。

## 6. 脚本

### 6.1 docs/research/moyu_emulate_43480.py

Unix/Ubuntu 环境运行：

    python3 docs/research/moyu_emulate_43480.py /tmp/moyu/lib/arm64-v8a/libmediacore.so

输出包含 21,203 条指令、0x503e90 输入、0x503ec0 输出和 UTF-8 错误消息；用于复现“0x43480 不是 key schedule”的实验。

### 6.2 docs/research/moyu_xor_arx_check.py

    python3 docs/research/moyu_xor_arx_check.py

实际输出：

    check-update: plain=372 cipher=384 header=12 nonce=2d5660901912c54a52bc5e6e ks_sha256=93f1245a...
    plugin: plain=302 cipher=314 header=12 nonce=8039eb290e5c6071cd23610d ks_sha256=7bc916c5...
    ALL PLAIN/CIPHER FORMAT CHECKS PASSED

脚本只验证公开样本格式，不伪造 key 或 147 条明文。

## 7. 产出

- docs/research/moyu-xor-arx-final.md（本报告）
- docs/research/moyu_emulate_43480.py（可执行 Unicorn 模拟器）
- docs/research/moyu_xor_arx_check.py（PLAIN/CIPHER 格式与 keystream 校验）
- docs/research/moyu-xor-arx-data-clues.md（数据侧初步核对，已被本报告吸收）
- /tmp/libmediacore.dis（全量反汇编）
- /tmp/moyu/lib/arm64-v8a/libmediacore.so（原始 ELF）

## 8. 最终判断

0x43480 的“XOR-ARX key schedule”是误判；它是 encryptANative 的错误消息分支。该函数既不能生成 147 条响应密钥，也不能作为响应解密实现。task-60 应以“否定假设 + 可复现证据 + 响应路径定位”收口，而不是伪造 147 条明文。响应侧仍需要继续对 0x5a0bc / 0x720f0 / 0x14372c 做指令级数据流分析。
