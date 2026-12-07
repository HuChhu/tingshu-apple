# 摸鱼听书 keystream / 密码原语独立分析（task-59）

> 目标：com.crawler.listener V1.29；输入 docs/research/moyu-ptrace-plain-samples.txt 的 2 条完整 PLAIN/CIPHER 对。
> 方法：只读、独立复算 keystream；标准密码/KDF 候选枚举；libmediacore 静态指令级判别。
> 时间：2026-11-29 23:38–00:10（Asia/Shanghai）。只写 docs/research/，不进公开仓库。

## 0. 结论

| 项 | 结果 |
|---|---|
| cipher 格式 | nonce[12] || stream ciphertext；两条样本均满足 cipher_len = plain_utf8_len + 12 |
| keystream | KS = C[12:] XOR P；check-update 372 B，plugin 302 B；两条不同、无周期、高熵 |
| 标准原语判别 | AES-CTR/CFB8/CFB128/OFB、ChaCha20、Salsa20、RC4（含 drop）及自定义 LCG/XOR 候选均未命中 |
| KDF 判别 | seed/salt/aesalt 的 raw、MD5、SHA-1、SHA-256、SHA-512、HMAC、PBKDF2、HKDF 组合均未命中 |
| 静态判别 | 0x1681c8/0x168300 是 libc++ 字符串/容器辅助；0x168694 是 UTF-8 编码器，不是 KDF；libmediacore 无 OpenSSL/BoringSSL 依赖、无 AES S-box / ChaCha sigma 常量 |
| 最可能原语 | libmediacore 自定义 native 字节流密码 / XOR-ARX；0x43480 附近存在字节级 key 变换表（0x503e90→0x503ec0），不是标准 AES/GCM/ChaCha20 |
| 证据强度 | 标准候选全部为负结果；自定义结论来自静态路径 + 输出统计；不从输出伪造具体 key |

## 1. 输入样本与 keystream

### 1.1 样本

| 样本 | PLAIN UTF-8 字节 | CIPHER Base64 解码 | 差值 | 头部 nonce（12B） |
|---|---:|---:|---:|---|
| check-update | 372 | 384 | 12 | 2d5660901912c54a52bc5e6e |
| plugin | 302 | 314 | 12 | 8039eb290e5c6071cd23610d |

格式确认：C[0:12] 为 nonce/header；C[12:] 与 PLAINTEXT 等长，无额外 tag / padding。它不是 AES-CBC/ECB（两条长度均非 16 倍数），也不是带 16 字节 tag 的 AEAD（没有 tag 空间）。

### 1.2 keystream

计算：KS = C[12:] XOR P（P 为 UTF-8 字节）。

check-update：
- length 372
- sha256: 93f1245ac34d6bad9d13dcb5dbbfb4249751c4dd36d3e0022903851ffe867ea0
- 前 64B: f0bacd08e43f49e44307291eb57398ead5eb6d2f53140d151877a97901cc9c4ac70531e7dedc6235182ff2d66d456baf261a0674944fbbfbc0259c62693ad38b

plugin：
- length 302
- sha256: 7bc916c5f6bb43d800cdbef5a131c706ec339588dbe7354f91431444c555b88b
- 前 64B: b69dc594e7d5df10bf4c4dbde452f4dc32380fbd565d895b97c7e6f575e9835b972627fdc10229e15541238ad4370680e812d38138485a9c1eefb59499538824

两条 keystream 的 16 字节前缀不同：f0bacd08… vs b69dc594…，排除全固定 XOR key。

## 2. 统计与结构判别

| 指标 | check-update | plugin |
|---|---:|---:|
| byte entropy | 7.4487 | 7.3374 |
| distinct bytes | 197 | 182 |
| zero count | 2 | 1 |
| max byte frequency | 6 | 4 |
| 1/2/4/8/16/32 周期 | 无 | 无 |
| 最大 lag 自相关 | 1.19%（lag 35） | 1.68%（lag 64） |

结论：
- 高熵、近似均匀，非简单重复 XOR、非 16 字节固定块重复。
- 对 32-bit word 做 little/big-endian LCG 检验：check-update 的相邻差非可逆，plugin 的拟合 a=7a690658 / c=df995b57 在后续字不成立；排除简单 32-bit LCG。
- 没有 8/16/32 字节周期，排除固定 key 的纯 XOR 或重复 pad。
- 由于 cipher 长度严格等于 plaintext+12，且无 tag，优先判定为 12-byte nonce 驱动的流密码/CTR 类；但标准算法候选未命中（见第 3 节）。

## 3. 标准密码原语与 KDF 候选

### 3.1 运行时 key 材料

- seed（响应 key seed）：myts2026skihy87hwfo5o69（23 B）
- response salt：MYTS_RESP_2026_SALT_20261115000000（34 B）
- AES salt：MYTS_A_2026_SALT_20260802000000（31 B）
- plugin key：myts2026jarkey32j7mqdichws7melrd（32 B，插件 bundle key，不是响应 key）
- 运行时拼接串：myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000（57 B）

### 3.2 已枚举的 KDF

对 seed、salt、aesalt、plugin、plugin2 及所有 1–3 个字符串拼接，覆盖：
- 原始 UTF-8 / UTF-16LE / UTF-16BE 字节、前 16/24/32 截断、补零；
- MD5、SHA-1、SHA-256、SHA-512、SHA3-256、BLAKE2s、BLAKE2b；
- HMAC-MD5 / HMAC-SHA1 / HMAC-SHA256 / HMAC-SHA512（key 取 seed/salt/aesalt）；
- PBKDF2-HMAC-SHA1 / PBKDF2-HMAC-SHA256，迭代 1 / 10 / 1000 / 10000 / 100000，输出 16/32；
- HKDF-SHA256（Extract/Expand，info 空 / myts / response）；
- 全排列两两拼接与 seed+salt+aesalt 顺序。

共生成 2,700+ 个候选 key（去重后），按 16/24/32 字节分别测试。

### 3.3 已枚举的密码模式

| 家族 | 参数 |
|---|---|
| AES-CTR | key 16/24/32；nonce 8/12；counter 4/8 字节；big/little-endian；initial 0/1/0xffffffff；IV 取头部或补零 |
| AES-CFB | CFB8 与 CFB128；IV 16 字节（头部 12+零 / 头部 8+零 / 全零） |
| AES-OFB | IV 16 字节（同上） |
| ChaCha20 | key 16/24/32；nonce 8/12/24；counter 0/1；nonce 取头部或补零 |
| Salsa20 | key 16/32；nonce 8；nonce 取头部 |
| RC4 | key 16/24/32；drop 0/256/768/1024/1536/3072/4096；key = 原串/hash/HMAC/拼接/nonce 组合 |
| 自定义 LCG | 32-bit little/big-endian，线性同余检验 |
| 固定 XOR | 1/2/4/8/16/32 周期检验 |

### 3.4 结果

两条样本均以 keystream 前 32 字节作为命中判据：

| 家族 | check-update | plugin |
|---|---|---:|
| AES-CTR | 0 命中 | 0 命中 |
| AES-CFB8/CFB128 | 0 命中 | 0 命中 |
| AES-OFB | 0 命中 | 0 命中 |
| ChaCha20 | 0 命中 | 0 命中 |
| Salsa20 | 0 命中 | 0 命中 |
| RC4（含 drop） | 0 命中 | 0 命中 |
| LCG / 固定 XOR | 不满足 | 不满足 |

结论：在已枚举的 key/KDF/模式空间内，不支持标准 AES-CTR/CFB/OFB、ChaCha20、Salsa20、RC4 或简单 LCG/XOR 实现。这不等于所有可能 key 都被排除，但结合静态证据（第 4 节）可判定不是这些标准库原语的常规调用。

## 4. libmediacore 静态判别

### 4.1 0x14372c 输出路径

ptrace 命中 libmediacore base+0x14372c：
- 入口 0x14372c，x1 是 std::string 输出对象；cap=0x179（377）、size=0x174（372）、data ptr 已记录。
- size=372 恰好等于 check-update 明文字节数，证明 0x14372c 是 decryptResponseNative 的输出路径。

0x14372c 内部调用：
- 0x1439c0 → 0x1681c8
- 0x143a0c → 0x168300
- 0x143bbc / 0x144554 / 0x144754 / 0x144888 → 0x168694

### 4.2 0x1681c8 / 0x168300 是 libc++ 字符串辅助

0x1681c8（dis 320007 起）：
- 标准 stp x29,x30 / 栈保护 / mrs x8, TPIDR_EL0
- 调用 0x1a79dc、0x76eb8，操作字符串指针/长度/容量
- 没有 S-box、轮常量、密钥扩展或哈希常量

0x168300（dis 320085 起）：
- 大量调用 0x1722b8、0x1a79e0、0x1a79ec、0x16dcc0、0x1a79f0、0x1a79f4、0x1a79f8、0x1a79fc
- 是 libc++ 容器/字符串的 resize/assign/copy 路径，不是密码函数

### 4.3 0x168694 是 UTF-8 编码器

0x168694（dis 320314 起）是巨大 jump table，按 32-bit codepoint 分支。关键比较：
- 0x143d88 附近：ldrb w8,[x23] → cmp w8,#0xdf
- 0x143e80 附近：cmp w8,#0xef
- 0x144634 附近：mov w9,#0xd800、mov w10,#0xdc00
- 分支写 1/2/3/4 字节 UTF-8 序列；处理 surrogate 0xd800/0xdc00

结论：0x168694 是 UTF-8 编码器，不是 KDF、不是哈希、不是密码原语。0x14372c 中大量 eor #0x1f/#0xf/#0x3f 也属于 UTF-8/字节转换逻辑，不应误判为 AES 轮函数。

### 4.4 libmediacore 的库依赖与密码常量

readelf -d libmediacore.so 的 NEEDED：
- libaudiosupport.so
- libcodecutils.so
- liblog.so
- libm.so
- libdl.so
- libc.so

没有 OpenSSL/BoringSSL/libcrypto。对 libmediacore/libcodecutils/libaudiosupport 扫描：
- AES S-box 字节序列（63 7c 77 7b f2 6b 6f c5）0 次；
- ChaCha20 sigma（65 78 70 61 / "expand 32-byte k"）仅命中普通字符串 "expand" 的误报；
- Salsa20 sigma 0 次；
- SHA-256/MD5 初始常量 0 次；
- 标准 LCG/CRC/XxHash 常量 0 次。

### 4.5 自定义 key 变换/字节 XOR 证据

libmediacore 的 encryptANative 路径 0x43480 附近：
- 0x434b4 检查 0x505ab0 原子标志；
- 0x43514 起读取 0x503e90 的 32 字节静态表；
- 逐字节做大量 ldrb、eor、and、orr、strb，写入 0x503ec0，形成 32 字节派生 key/状态；
- 后续对输入逐字节 ldrb、eor、strb（0x4351c 之后大量循环展开）。
这不是 AES 轮函数或 ChaCha 轮，而是自定义字节级 key 变换 + XOR/ARX 的典型形态。它解释了为何标准库候选全部为空。

## 5. 0x14372c 调用点判别表

| 地址 | 观察 | 判别 |
|---|---|---|
| 0x1681c8 | libc++ string 初始化/销毁；无轮常量 | 非 KDF |
| 0x168300 | libc++ string/vector resize/assign | 非 KDF |
| 0x168694 | UTF-8 codepoint 编码（0x7f/0xdf/0xef/0xd800/0xdc00） | 非 KDF |
| 0x14372c | 输出 std::string；字节级 UTF-8 输出路径 | 不是密钥派生函数 |
| 0x43480 | 0x503e90→0x503ec0 的 32B 自定义 key 变换 + 字节 XOR | 自定义 XOR/ARX 密码实现 |
| 0x5a0bc | JNI 入口；调用 0x720f0、0x4d4dc8、0x4d6fd0、0x720f0、0x14372c | 业务包装；真正字节变换在 native 内部 |

## 6. 结论与限制

- 格式结论：12-byte nonce/header + 等长流密码，已由两条样本长度差 12 和 ptrace 输出 372B 验证。
- 算法结论：标准 AES-CTR/CFB/OFB、ChaCha20、Salsa20、RC4、简单 LCG/XOR 均不支持；libmediacore 没有标准密码库依赖和标准常量，存在自定义 32B key 变换/字节 XOR 路径，最可能是自定义 native 流密码（XOR-ARX）。
- 不宜从 keystream 单独唯一反推出 key：任意 302/372 字节 keystream 都可被一次性随机 pad 解释；本报告给的是“标准原语排除 + 静态路径判别”，不是伪造具体 key。
- 若需要完全解密 147 条：优先在 0x43480/0x5a0bc 的 key 表 0x503e90→0x503ec0 处下断点或做内存 dump，或在 0x14372c 的 x1 输出点抓明文；仅靠两条 keystream 做候选枚举难以进一步缩短 key 空间。

## 7. 复现命令

    python3 - <<'PY'
    # 读取 docs/research/moyu-ptrace-plain-samples.txt
    # C = base64.b64decode(CIPHER_B64)
    # KS = bytes(a ^ b for a,b in zip(C[12:], PLAIN.encode()))
    # 断言 len(C)-12 == len(PLAIN.encode())
    # 用 SHA256/MD5/HMAC/PBKDF2/HKDF 生成候选 key，
    # 测试 AES-CTR/CFB/OFB、ChaCha20、Salsa20、RC4、AES 变体。
    PY

静态核对：
- /tmp/libmediacore.dis 行 282464（0x14372c）、320007（0x1681c8）、320085（0x168300）、320314（0x168694）、20149（0x43480）。
- /tmp/moyu/lib/arm64-v8a/libmediacore.so、libcodecutils.so、libaudiosupport.so。
- 原始样本：docs/research/moyu-ptrace-plain-samples.txt。

## 8. 附：样本 keystream 完整 sha256

- check-update: 93f1245ac34d6bad9d13dcb5dbbfb4249751c4dd36d3e0022903851ffe867ea0
- plugin: 7bc916c5f6bb43d800cdbef5a131c706ec339588dbe7354f91431444c555b88b

> 本文件为 task-59 独立分析报告；只写 docs/research/，不公开仓库。

