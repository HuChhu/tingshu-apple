# 摸鱼听书 Native 加密链与 MYTSDC01 逆向报告

> **SUPERSEDED（历史快照）**：早期 native crypto 稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 任务：task-31（逆向下钻：MYTSDC01 与 libcodecutils 解密）
> 样本：摸鱼听书 V1.29（com.crawler.listener，versionCode 29）
> 样本来源：/sdcard/Download/DSH-Go/摸鱼听书-V1.29.apk 解包得到 /tmp/moyu/
> 数据库：/tmp/moyu-data/com.crawler.listener（root 提取的 app 私有目录）
> 产出日期：2026-11-29

## 0. 结论摘要（先看这里）

1. **res_35.dat 已完整解密**。算法为 **ChaCha20-Poly1305**，32 字节 key：
   `myts2026jarkey32j7mqdichws7melrd`
   文件格式：`nonce[12] || ciphertext || tag[16]`（tag 为最后 16 字节）。
   解密得到的 259,438 字节 ZIP 只含一个 **classes.dex（659,692 字节，DEX 039，361 个类）**。
   解密结果的 SHA-256 与 `cfg_35.dat` 记录的 `sha256` **逐字节一致**：
   `2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c`。

2. **真正负责插件解密的是 `libmediacore.so`，不是 `libcodecutils.so`**。
   `libmediacore.so` 的 JNI 表中有 `decryptPluginDatNative([B)[B`，注册项位于
   `.data.rel.ro+0x4fc830`，native 函数入口 `0x5a6e4`，内部转调
   `0x49a038 -> 0x49ac5c` 的核心解密函数。

3. **libcodecutils.so 的 MYTSDC01 是另一套东西**：是摸鱼听书的 **dirscan 目录扫描缓存容器**，
   位于 `no_backup/.myts_dirscan/slot_*.dat`，20 字节头 + Base64 payload。
   已定位其解析函数（`libcodecutils+0x5d5fa4`）和完整字段布局；
   其 payload 的加密 key/IV 尚未从静态代码中恢复（详见第 6 节，不作错误归因）。

4. 旧文档 `moyu-apk-deep-analysis.md` 中“res_35.dat 是 MYTSDC01 容器、密钥在 libcodecutils”的判断应更正：
   **res_35.dat 没有 MYTSDC01 头**，其头部是随机 12 字节 nonce；MYTSDC01 只用于 dirscan 缓存。
   `mytsDex20260724CipherKey01234567` 也**不是** res_35.dat 的密钥（用它对 res_35 做 ChaCha20-Poly1305/AES-GCM 均失败）。

## 1. 样本与哈希

| 文件 | 大小 | SHA-256 |
|---|---:|---|
| /tmp/moyu/lib/arm64-v8a/libcodecutils.so | 11,065,640 | `8324f904b94e45c40897c081e63b14afaa4da62d3f9add6dfb15a1b5061a78f0` |
| /tmp/moyu/lib/arm64-v8a/libmediacore.so | 5,235,568 | `9ecb40f4a7dac0a18d459fbea6c0d1bba73d4492d4ad11968f40d62537f7e6f2` |
| /tmp/moyu/lib/arm64-v8a/libaudiosupport.so | 11,775,880 | `e19cc26b1b82e21be2b104dea3d1bf1236c6186429c69e796683afde5f1e2574` |
| res_35.dat（原始密文） | 259,466 | `596905c47ec8485f621f9df5db5afb4bce9325cecbf8884811680b0bd195f870` |
| res_35_decrypted.zip（解密后） | 259,438 | `2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c` |
| res35_classes.dex（ZIP 内唯一文件） | 659,692 | `d230ae450be6076f45943bafa76bb8e2be8bfb0cf9369453ffaa1ce582a40e5f` |

libmediacore.so 是从 APK 的 `lib/arm64-v8a/libmediacore.so` 解出（原始 APK 中另外还有 `libcodecutils.so`、`libaudiosupport.so`）。

## 2. res_35.dat 的来源与格式

### 2.1 HTTP 缓存元数据给出的下载地址

OkHttp DiskLruCache 元数据：
`/tmp/moyu-data/com.crawler.listener/cache/management_http_cache/6062a7d85503e0cd1918f80604a7f70d.0`

内容关键行：

```
http://47.103.62.118/api/app/plugin/40/download/
GET
HTTP/1.1 200 OK
Content-Type: application/octet-stream
Content-Length: 259466
Content-Disposition: attachment; filename="res_35.dat"
X-Encrypted: 1
```

即：插件 ID 40，bundle 文件 259,466 字节，服务端明确返回 `X-Encrypted: 1`。
同一份密文也存在于 `cache/management_http_cache/6062a7d85503e0cd1918f80604a7f70d.1`，和
`files/.cache/meta/res_35.dat` 完全一致。

### 2.2 cfg_35.dat（明文 JSON，未加密）

```json
{"bundle_id":"sources.core","bundle_version":35,"min_version_code":28,"max_version_code":29,"entry_class":"com.crawler.listener.plugins.SourceBundlePlugin","sha256":"2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c","url":"/api/app/plugin/40/download/","update_log":""}
```

- `bundle_id = sources.core`
- 插件入口类：`com.crawler.listener.plugins.SourceBundlePlugin`
- `sha256` 是**解密后 ZIP** 的 SHA-256（见摘要的验证结果），不是密文哈希——这同时证明了
  解密算法和 key 均正确。

### 2.3 每次下载都不同（随机 nonce）

对同一 URL 连续下载 4 次，长度均为 259,466，但文件头/尾所有字节都不同：

| 下载 | 头 8 字节 |
|---|---|
| 缓存 res_35.dat | de 2f bc be b9 6b 6d 9d |
| 新下载 #1 | 16 dc f8 0b c1 40 ef a6 |
| 新下载 #2 | 60 97 0c 44 61 51 1d 95 |
| 新下载 #3 | 05 16 33 11 cb 91 25 b4 |
| 新下载 #4 | 2d ac f5 3f 13 0e 2a 28 |

这符合“每次用随机 nonce 加密同一份 ZIP”的 ChaCha20-Poly1305 行为：
259,466 = **12 字节 nonce + 259,438 字节密文/明文 + 16 字节 Poly1305 tag**。

## 3. libmediacore.so：plugin 解密入口与 key

### 3.1 JNI 方法表（.data.rel.ro）

`libmediacore.so` 只导出 `JNI_OnLoad`（0x41968），其余 native 方法在 `JNI_OnLoad` 中
通过 `RegisterNatives` 注册。JNINativeMethod 表起始于 `.data.rel.ro:0x4fc7e8`，前 8 项：

| 表项地址 | 方法名 | 签名 | 函数地址 |
|---|---|---|---:|
| 0x4fc7e8 | getSignatureDataNative | (Landroid/content/Context;J)Ljava/lang/String; | 0x428c4 |
| 0x4fc800 | encryptANative | ([BLjava/lang/String;)Ljava/lang/String; | 0x43480 |
| 0x4fc818 | decryptResponseNative | (Ljava/lang/String;)Ljava/lang/String; | 0x5a0bc |
| **0x4fc830** | **decryptPluginDatNative** | **([B)[B** | **0x5a6e4** |
| 0x4fc848 | checkSignatureNative | (Landroid/content/Context;)I | 0x5af4c |
| 0x4fc860 | initCoreRuntimeNative | (Landroid/content/Context;)Z | 0x5bd30 |
| 0x4fc878 | getLastErrorInfoNative | ()Ljava/lang/String; | 0x61720 |
| 0x4fc890 | clearLastErrorInfoNative | ()V | 0x61930 |

decryptPluginDatNative 的 name/signature 字符串地址分别为 `0xbb33` / `0xb94d`，
函数入口 0x5a6e4，函数体 FDE 范围 `0x5a6e4..0x5af4c`（0x868 字节）。

### 3.2 调用链

```
decryptPluginDatNative  0x5a6e4  ([B)[B，JNI 入口，控制流平坦化状态机
  └─ worker              0x49a038 (JNIEnv*, jbyteArray)
       ├─ 0xc47ec         GetArrayLength 包装（JNIEnv vtable +0x558）
       ├─ 0x280dec        return &global_string at .bss 0x505bc8
       ├─ 0xb6180         取/构造全局 key 数据
       ├─ 0x7abb4         取 key 长度
       └─ 0x49ac5c        核心解密：
                            args = (key_ptr, key_len, input_ptr, input_len, out*)
```

关键点：`0x49ac5c` 开头直接检查：

- `input_len < 0x1c (28)` → 失败（对应 nonce 12 + tag 16 的最小长度）
- `key_len < 0x20 (32)` → 失败（key 必须 32 字节）
- `memset` 一个 32 字节局部缓冲区（key 缓冲区）

这与实际的 ChaCha20-Poly1305 格式完全吻合。

### 3.3 伪代码（按反汇编与运行结果重建）

```c
// libmediacore.so, JNI 注册为 decryptPluginDatNative([B)[B
jbyteArray decryptPluginDatNative(JNIEnv* env, jobject thiz, jbyteArray input) {
    jsize n = GetArrayLength(env, input);          // 0xc47ec，JNIEnv 函数表 +0x558
    if (n < 28) return NULL;                       // 12-byte nonce + 16-byte tag
    uint8_t* p = GetByteArrayElements(env, input, 0); // 0xc5788
    const KeyString* k = global_key();             // 0x280dec -> 0x505bc8
    std::string out = core_decrypt(k->data, k->size, p, n); // 0x49ac5c
    // ... ReleaseByteArrayElements + NewByteArray + SetByteArrayRegion
}

// core_decrypt (0x49ac5c) 的实际密码学语义
plain = ChaCha20Poly1305_decrypt(
    key   = global_key[0..32],
    nonce = input[0..12],
    ct    = input[12 .. n-16],
    tag   = input[n-16 .. n]
);
```

### 3.4 key 的静态位置与运行时内容

- 常量 getter `0x280dec` 只有 3 条有效指令：
  ```
  280dec: adrp x0, 0x505000
  280df0: add  x0, x0, #0xbc8
  280df4: ret
  ```
  即返回 `0x505bc8`（.bss 中的一个全局对象/字符串）。
- 静态初始化函数 `0x27d714`：
  ```
  27d714: adrp x0, 0x505000
  27d718: add  x0, x0, #0xbc8      ; &global
  27d71c: adrp x1, 0x504000
  27d720: add  x1, x1, #0xd10       ; 0x504d10（加密的初值 blob）
  27d724: bl   0x6a458              ; 构造/解码
  ```
  0x504d10 处是 32 字节的密文/编码初值：
  `76 e2 70 6f 27 b5 f0 50 ... 07 e4 2f 66`（后续还有其它 blob）。
- 运行时（app 已启动、全局对象初始化后）libmediacore 基址 + `0x505bc8` 的 32 字节对象：
  ```
  cap  = 0x29 (41)
  size = 0x20 (32)
  ptr  = 0xb4000071923f05f0  (MTE tag 0xb4；canonical = 0x71923f05f0)
  ```
  读取 ptr 指向的 32 字节：`6d 79 74 73 32 30 32 36 6a 61 72 6b 65 79 33 32
  6a 37 6d 71 64 69 63 68 77 73 37 6d 65 6c 72 64`
  = **`myts2026jarkey32j7mqdichws7melrd`**

> 该对象是 libc++ `std::string` 的 long 布局：offset 0 为 capacity、offset 8 为 size、
> offset 16 为 data 指针（本机实测），所以 size=32 正好是 key 长度。
> 这里使用 root + `/proc/<pid>/mem` 的只读转储；MTE 指针需去掉高 8 位 tag 后读取。

## 4. res_35.dat 解密（已验证）

### 4.1 算法参数

| 项 | 值 |
|---|---|
| 算法 | ChaCha20-Poly1305（RFC 8439 标准 12 字节 nonce 版本） |
| key | `myts2026jarkey32j7mqdichws7melrd`（32 字节 ASCII） |
| nonce | 密文最前 12 字节 |
| tag | 密文最后 16 字节 |
| 明文 | 259,438 字节 ZIP |

### 4.2 可直接复现的 Python

```python
from Crypto.Cipher import ChaCha20_Poly1305

key = b"myts2026jarkey32j7mqdichws7melrd"
data = open("res_35.dat", "rb").read()

nonce = data[:12]
ct = data[12:-16]
tag = data[-16:]

cipher = ChaCha20_Poly1305.new(key=key, nonce=nonce)
plain = cipher.decrypt_and_verify(ct, tag)   # 验证失败会抛 ValueError
open("res_35_decrypted.zip", "wb").write(plain)
print(len(plain), plain[:8])                 # 259438 b'PK\x03\x04'
```

输出：

```
259438 b'PK\x03\x04'
```

### 4.3 解密结果

```
/tmp/res35_decrypted.zip:
  classes.dex   659692 bytes
```

- ZIP 内只有一个 `classes.dex`
- DEX magic：`dex\n039\0`
- files_size: 659,692 字节
- DEX class_defs: **361 个类**
- 入口类：`com.crawler.listener.plugins.SourceBundlePlugin`
- 该 DEX 已可直接被 MT / Craft 的 DEX 解析器读取（见第 9 节）

### 4.4 哈希自校验

```
sha256(res_35_decrypted.zip) = 2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c
cfg_35.dat.sha256             = 2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c
=> MATCH
```

这不是“看起来像 ZIP”的猜测，而是服务端清单文件自带的 SHA-256 与解密结果完全一致。

补充证据：同一 URL 的另外 4 个新下载（/tmp/plugin40.bin、plugin40_1..3.bin）也全部能用同一 key 解密，
且解密后 259,438 字节 ZIP 的 SHA-256 都是 `2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c`，
说明服务端是“同一明文 + 每次随机 nonce 重新加密”，key 是固定内置 key，不是一次性会话 key。

## 5. 旧假设的修正

| 旧文档判断 | 本次实测 |
|---|---|
| “res_35.dat 是 MYTSDC01 容器” | **错**。res_35.dat 无任何固定 magic；头部就是随机 nonce |
| “密钥/算法在 libcodecutils.so” | **错**。res_35 由 libmediacore.so 的 decryptPluginDatNative 解密 |
| “mytsDex20260724CipherKey01234567 是 MYTSDC01 容器密钥” | 该字符串只在 classes.dex 字符串池出现；用它对 res_35 做 ChaCha20-Poly1305 或 AES-GCM 均失败，不是本轮 res_35 的 key |
| “MYTSDC01 是加密 DEX 容器” | MYTSDC01 实际是 libcodecutils 的 **dirscan 缓存容器**（见第 6 节），和插件 ZIP 无关 |

## 6. MYTSDC01 容器（libcodecutils.so）

### 6.1 文件位置与数量

`/tmp/moyu-data/com.crawler.listener/no_backup/.myts_dirscan/` 下共有 21 个
`slot_<type>_<index>.dat`：

| type | 文件数 | 文件大小 | payload_len |
|---|---:|---:|---:|
| 0 | 5（index 0..4） | 128 | 108 |
| 1 | 5 | 1,856 | 1,836 |
| 2 | 5 | 2,528（index 1 为 1,988） | 2,508（index 1 为 1,968） |
| 3 | 5 | 1,600（index 1 为 1,460） | 1,580（index 1 为 1,440） |
| 4 | 1（index 0） | 3,220 | 3,200 |

所有文件都满足 `file_size = 20 + payload_len`。

### 6.2 20 字节头结构（已用 21 个文件全部验证）

```c
struct MYTSDC01Header {
    char     magic[8];     // "MYTSDC01"（无终止 0）
    uint16_t version;      // offset 0x08，固定 1
    uint16_t type;         // offset 0x0A，0..4（目录扫描槽类型）
    uint16_t index;        // offset 0x0C，0..4（同类型内序号）
    uint16_t reserved;     // offset 0x0E，固定 0
    uint32_t payload_len;  // offset 0x10，1..0x400000（4 MB 上限）
};
// 紧接着 payload_len 个字节的 ASCII 文本（Base64 字符串，无 \0）
```

例：`slot_1_3.dat` 头部 `4d 59 54 53 44 43 30 31 01 00 01 00 03 00 00 00 2c 07 00 00`
→ magic=`MYTSDC01`, version=1, type=1, index=3, payload_len=0x72c=1836。

### 6.3 解析函数定位

- `MYTSDC01` 字符串在 libcodecutils `.rodata` 偏移/虚拟地址 **0x10158**。
- 解析/校验块位于 **`libcodecutils+0x5d5fa4`**（在大型混淆函数内部）：
  - 0x5d5ec4：`memset(header, 0, 20)`
  - 0x5d5f00：`read(obj, header, 20)`（内部包装 0x6740e8）
  - 0x5d5fa4：`memcmp(header, "MYTSDC01", 8)`（0x6740ec）
  - 0x5d601c：`ldrh w8,[x26,#8]`；`cmp w8,#1` → version 必须 1
  - 0x5d6088/0x5d60ac：`ldrh w8,[x26,#0xa]`，与期望 type 比较
  - 0x5d6110：`ldrh w8,[x26,#0xc]`，与期望 index 比较
  - 0x5d6190/0x5d624c：`ldr w8,[x26,#0x10]`；检查 0 < len <= 0x400000
  - 0x5d6274：失败分支（返回错误码）
- 失败时对应错误常量：
  - `DIRSCAN_DATA_DIR_UNRESOLVED` @ .rodata 0xecb4，引用点 0x39bbe8
  - `DIRSCAN_CACHE_NOT_READY` @ 0xfac7，引用点 0x58f520 / 0x5ace34
  - `DIRSCAN_CACHE_ENCRYPT_FAILED` @ 0xfdd3，引用点 0x5b00ac / 0x62096c

伪代码：

```c
bool read_mytsdc01(fd, expected_type, expected_index, out_payload) {
    uint8_t h[20];
    memset(h, 0, 20);
    if (!read_full(fd, h, 20)) return false;
    if (memcmp(h, "MYTSDC01", 8) != 0) return false;
    if (*(uint16_t*)(h+8) != 1) return false;
    if (*(uint16_t*)(h+10) != expected_type) return false;
    if (*(uint16_t*)(h+12) != expected_index) return false;
    uint32_t n = *(uint32_t*)(h+16);
    if (n == 0 || n > 0x400000) return false;
    out_payload = read_bytes(fd, n);
    return true;
}
```

### 6.4 payload 的密码学状态（未完成项）

已确认：
- payload 是 ASCII Base64 文本（slot_0 的 108 字符解码为 81 字节；slot_1 的 1836 字符解码为 1377 字节）；
- 解码后的字节不是 ZIP/DEX/gzip/zlib，也不是明文 JSON（无可读字符串）；
- 不是用本轮恢复的 plugin key 做的 ChaCha20-Poly1305 或 AES-GCM（各种 nonce/prefix 组合均失败）；
- libcodecutils 中没有 AES S-box、SHA-256 常数或 OpenSSL/BoringSSL 类字符串，说明它可能使用自研/轻量混淆，而不是标准库 AES；
- `DIRSCAN_CACHE_ENCRYPT_FAILED` 明确说明该 payload 走“缓存加密”路径，但 key/IV 的静态位置尚未恢复。

初步判断（标为推断，不是结论）：
- 若沿用项目其它部分的模式，payload 也很可能是 **32 字节 key + 12 字节 nonce + 16 字节 tag 的 ChaCha20-Poly1305**；
- 但该 key 不是 `myts2026jarkey32j7mqdichws7melrd`，也不是 `mytsDex20260724CipherKey01234567`；可能由 libcodecutils 的初始化代码/设备信息派生，或由 Java 侧在创建 dirscan 缓存时传入。
- 需要后续用 Frida hook libcodecutils 中 0x5b00ac / 0x62096c 附近函数，或 dump 初始化后的 32 字节 key 才能补齐。

> **对下游的影响**：MYTSDC01 payload 是 `.myts_dirscan` 缓存，不是插件 bundle、不是源数据 JSON；即使不解 payload，也不影响 res_35 插件与 XIAOLAN 业务缓存（二者已可读）。

## 7. libcodecutils.so 能力清单

| 项 | 结果 |
|---|---|
| 大小 | 11,065,640 bytes |
| 架构/类型 | ELF64 AArch64 DYN (shared object) |
| 依赖 | liblog.so, libm.so, libdl.so, libc.so |
| 导出符号 | `sub_C7E1F` (0x59ae8, 1712 B)、`sub_E9B2A` (0x5e6b4, 3016 B)；无 `JNI_OnLoad` |
| 主要字符串 | `APK_MAPS_CHANNEL_FALLBACK`、`APK_MAPS_OPEN_FALLBACK`、`APK_PATH_SINGLE_SOURCE`、`APK_CONTENT_TOO_FEW_READERS`、`APKSCAN_TIMEOUT`、`MEMORY_FP_LINKER_INTERNAL_UNAVAILABLE`、`MEMORY_FP_MAP_FILES_OPEN_FAILED`、`MEMORY_FP_MAP_FILES_READ_FAILED`、`MEMORY_FP_BLIND_SCAN_UNAVAILABLE`、`NSIGN_LFH_INVALID`、`NSIGN_DATA_OUT_OF_RANGE`、`NSIGN_EMPTY`、`NSIGN_SIGNATURE_EMPTY`、`DIRSCAN_*` |
| 反调试/反模拟器字符串 | `qemu.hw.mainkeys`、`/system/priv-app/Nemu`、`frida-agent`、`frida-helper`、`frida-gadget`、`frida-server`、`gum-js`、`gdbus`、`/proc/self/maps`、Bluestacks/Nox/MuMu/VMOS/Genymotion 等 |
| 判断 | 这是 **APK/DEX 扫描 + 内存指纹 + 签名校验 + dirscan 缓存** 的 native 工具库；不是插件包解密库 |

导出函数名被混淆成 `sub_*`；两个导出函数都不直接引用 `MYTSDC01` 字符串，说明 MYTSDC01 的读写由库内部静态初始化/其它调用点使用，导出符号只是外围入口。

## 8. libaudiosupport.so 能力清单

| 项 | 结果 |
|---|---|
| 大小 | 11,775,880 bytes |
| 架构/类型 | ELF64 AArch64 DYN |
| 依赖 | libcodecutils.so, liblog.so, libm.so, libdl.so, libc.so, **libmediandk.so**（strings 中还有 libOpenSLES.so） |
| JNI_OnLoad | 0x6a264（1044 B） |
| 导出 | `sub_9B3D7` (0x5d7f0, 2300 B)、`sub_A5C8E` (0x62830, 28492 B) |
| 关键导入 | `process_vm_readv`、`readlinkat`、`dlsym`、`glob`、`pthread_*` 等 |
| 判断 | **音频解码/播放支持库**：依赖 Android MediaNDK + OpenSLES，和 libmediacore 一起构成播放链路；同时带与 libcodecutils 相同的 APK/MEMORY_FP 防护字符串与 anti-Frida 检测。未发现 ffmpeg/opus 等明文编解码器字符串（字符串大量被混淆/剥离），具体解码器由 MediaNDK/系统 MediaCodec 提供。 |

## 9. 解密后的插件 DEX（sources.core v35）

- DEX 版本 039，文件 659,692 bytes，361 个类。
- 入口类 `com.crawler.listener.plugins.SourceBundlePlugin`（Kotlin，SourceBundlePlugin.kt）
  - 字段：`buildMarker`、`bundleVersion`、`entryClass`、`pluginId`、`sourceKillSwitchMap`
  - 方法：`createSources(PluginEnv, Continuation)`、`getAllSourceIds()`、`getBundleVersion()`、`getEntryClass()`、`getPackageHash()`、`getPluginId()`
  - `createSources` 会按 source id 创建数据源对象：至少包含
    `XIAOFAN`、`XIAOKU`、`AS`、`XIAOXI`、`XIAOLAN`、`SHUYIN`、`ATING`、`XIAOYIN` 等。
  - `verifyHostSignature` 方法只有 2 个 code unit（基本为空实现/恒真），说明该 bundle 的宿主校验是软校验；真正的签名校验在 native `checkSignatureNative`。
- `plugins/source/*` 下共 8 个 source 包：`abi`、`afan`、`aku`、`alan`、`ashi`、`axi`、`shuyin`、`tingyou`。
- 字符串里可见大量业务 URL：Ximalaya、Bilibili、fanqienovel、mting、tingyou8、hgeuz 等；与 XIAOLAN 的 plugin_cache JSON 对应。

补充：插件 DEX 自带 `SourceResponseDecryptor`，包含 `chacha20Block`、`chacha20DoubleRound`、`chacha20QuarterRound`、`poly1305Mac`、`XCHACHA20_NONCE_LENGTH`、`XChaCha20-Poly1305` 等符号，说明 API 响应解密也在用 ChaCha20/ XChaCha20-Poly1305 家族；其字符串中另有 `myts2026j20260709201238`（很可能是响应解密 key 的片段，未验证），与本报告恢复的 native bundle key 不同，不能混用。

## 10. 复现命令与工具

```bash
# 1) 查看样本基本信息
readelf -h /tmp/moyu/lib/arm64-v8a/libmediacore.so
readelf -SW /tmp/moyu/lib/arm64-v8a/libmediacore.so
strings -a -t x /tmp/moyu/lib/arm64-v8a/libmediacore.so | grep decryptPluginDatNative

# 2) 解析 JNI 表（.data.rel.ro 0x4fc7e8 开始，每条 24 字节）
#    名字/签名指针来自 R_AARCH64_RELATIVE，函数指针也是同表项

# 3) 反汇编关键函数（llvm-objdump-18 对 AArch64 的 SVE 指令比 GNU objdump 稳）
llvm-objdump-18 -d --start-address=0x5a6e4 --stop-address=0x5af4c \
  /tmp/moyu/lib/arm64-v8a/libmediacore.so
llvm-objdump-18 -d --start-address=0x49a038 --stop-address=0x49ac5c \
  /tmp/moyu/lib/arm64-v8a/libmediacore.so
llvm-objdump-18 -d --start-address=0x49ac5c --stop-address=0x49b184 \
  /tmp/moyu/lib/arm64-v8a/libmediacore.so

# 4) 运行时读取 libmediacore 的全局 key（需要 root / adb；具体地址随 ASLR 变化）
#    base = /proc/<pid>/maps 中 libmediacore r-xp 首行起始地址
#    obj  = base + 0x505bc8（std::string: cap, size, data ptr）
#    data = *(uint64_t*)(obj+16) & 0x00ffffffffffffff
#    key  = read(data, 32)
```

解密脚本见 4.2；本机使用的 PyCryptodome 版本即可。

## 11. 未完成/后续建议

1. **MYTSDC01 payload 的 key/IV**：仍未恢复。建议在真实 app 进程内用 Frida hook
   `libcodecutils` 的 0x5b00ac/0x62096c 附近，或对 `.myts_dirscan` 的写入路径做内存断点，
   抓取 20 字节头之后的 base64 解码前的 32 字节 key/16 字节 IV。
2. **MYTSDC01 的 5 种 type 含义**：目前只确认 type 0..4 + index 0..4 的槽位编号；
   其业务语义（对应 APK/DEX/SO/dir/memory 中的哪一类）需要结合 libcodecutils 的调用方确认。
3. **libmediacore 的 `decryptResponseNative`**：与 `decryptPluginDatNative` 共用 0x5a0bc/0x5a6e4
   附近代码结构，推测同样是 ChaCha20-Poly1305（但 key/明文格式可能不同），本次未单独验证。
4. **libaudiosupport 具体解码器**：静态字符串被剥离/混淆，只能确认 MediaNDK/OpenSLES 依赖；
   如需确认实际 codec，可在 app 播放时 hook `AMediaCodec_createDecoderByType` 或查看
   `/proc/<pid>/maps` 中系统 codec 服务。
5. **Ghidra/REA**：本机 REA MCP 的 native provider 在当前会话报 `provider_unavailable`，
   所以本次主要使用 `llvm-objdump-18` + `readelf` + `strings` + root `/proc/pid/mem`；
   所有结论都有二进制地址或运行时读数支撑。

## 12. 关键地址速查

| 模块 | 地址/偏移 | 含义 |
|---|---|---|
| libcodecutils.so | 0x10158 | `MYTSDC01` magic 字符串 |
| libcodecutils.so | 0x5d5fa4 | MYTSDC01 头校验块（memcmp magic） |
| libcodecutils.so | 0x5d5f00 | 读取 20 字节头的内部调用 |
| libcodecutils.so | 0x5b00ac / 0x62096c | `DIRSCAN_CACHE_ENCRYPT_FAILED` 引用点 |
| libmediacore.so | 0x41968 | `JNI_OnLoad` |
| libmediacore.so | 0x4fc7e8..0x4fc890 | JNINativeMethod 表前 8 项 |
| libmediacore.so | 0x4fc830 | decryptPluginDatNative 注册项 |
| libmediacore.so | 0x5a6e4 | decryptPluginDatNative 函数入口（0x868 B） |
| libmediacore.so | 0x49a038 | worker（JNI 参数 → 内部 buffer） |
| libmediacore.so | 0x49ac5c | 核心 decrypt（key_len>=32, data_len>=28） |
| libmediacore.so | 0x280dec | 返回全局 key 对象地址 0x505bc8 |
| libmediacore.so | 0x27d714 | 全局 key 对象静态初始化 |
| libmediacore.so | 0x504d10 | 全局 key 的编码初值 blob |
| libmediacore.so | 0x505bc8 | 运行时 std::string 全局 key（cap=0x29, size=0x20） |
| libaudiosupport.so | 0x6a264 | JNI_OnLoad |
| libaudiosupport.so | 0x5d7f0 / 0x62830 | sub_9B3D7 / sub_A5C8E |
