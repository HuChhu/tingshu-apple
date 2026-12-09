# 摸鱼听书响应 data KDF/解密闭环报告（task-49）

> **SUPERSEDED（历史快照）**：响应 KDF 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so 的 decryptResponseNative（JNI 表项 0x4fc818 -> 0x5a0bc）
> 设备：Android 16 + KernelSU root；时间：2026-11-29 22:36–23:10（Asia/Shanghai）
> 性质：本地只读逆向与进程内存取证；只写 docs/research/，不公开仓库。

## 0. 结果

| 项 | 结果 |
|---|---|
| JNI 入口 | decryptResponseNative JNI 0x4fc818 -> worker 0x5a0bc -> 0x14372c |
| 运行时 key 材料 | libmediacore BSS 四个 std::string 已读出，见第 2 节 |
| 响应 KDF 输入 | myts2026skihy87hwfo5o69 + MYTS_RESP_2026_SALT_20261115000000（57 字节拼接串实测存在于内存） |
| 明文闭环 | 成功从 App UTF-16 堆抓取两条真实 API 明文：plugin 清单、check-update；见第 4 节 |
| 成功样本 | docs/research/moyu-response-plain-samples.txt（含 PLAIN 与对应 CIPHER_B64） |
| 密文样本 | docs/research/moyu-response-samples.txt（147 条 flow 的 data 前缀）；完整 /tmp/moyu.flows |
| 限制 | 147 条 data 的长度 mod 16 不固定，裸 AES-CBC/ECB 已排除；0x14372c 的最终 KDF 派生/模式仍需完整指令级验证 |

## 1. 入口与 worker 路径

- JNI 表 .data.rel.ro 0x4fc818：decryptResponseNative，name 0xbb33，签名 0xbc2d，函数 0x5a0bc。
- 0x5a0bc 将 Java String 转 std::string，处理输入参数后调用 0x14372c。
- 0x14372c 内部调用 0xb6180（全局 key 材料/字符串辅助）、0x1681c8、0x168300、0x168694（分块/转换辅助），最后在 0x144f00 调 0x4f44ec 返回 JNI 字符串。
- 相邻入口 decryptPluginDatNative 0x4fc830 -> 0x5a6e4，使用插件 bundle key myts2026jarkey32j7mqdichws7melrd；与响应入口区分开。

关键地址：

    0x5a0bc  decryptResponseNative
    0x5a42c  call 0x14372c
    0x14372c response worker
    0x14384c call 0xb6180 (global string/key helper)
    0x144f00 call 0x4f44ec (JNI return)
    0x4fc818 JNI table entry
    0x4fc830 plugin decrypt entry

## 2. root / process_vm 恢复的 key 材料

用 root 打开 /proc/<pid>/mem；对 libmediacore 所有可读映射逐段读取（process_vm_readv，失败回退 pread）。本次 pid 32706 的 rw 段：

    7c118de000-7c11dd7000 r-xp 00000000 libmediacore.so
    7c11dda000-7c11dde000 r--p 004f8000 libmediacore.so
    7c11de1000-7c11de4000 rw-p 004fb000 libmediacore.so

libc++ std::string 布局：offset 0 = capacity，offset 8 = size，offset 16 = data pointer（MTE 高位需清除）。BSS 中 4 个对象：

| 静态 VA | cap | size | 内容 | 意义 |
|---|---:|---:|---|---|
| 0x505b80 | 0x21 | 0x1f | MYTS_A_2026_SALT_20260802000000 | AES salt A |
| 0x505b98 | 0x19 | 0x17 | myts2026skihy87hwfo5o69 | response key seed |
| 0x505bb0 | 0x29 | 0x22 | MYTS_RESP_2026_SALT_20261115000000 | response salt |
| 0x505bc8 | 0x29 | 0x20 | myts2026jarkey32j7mqdichws7melrd | plugin bundle key（非响应） |

对应 getter 函数：

    0x280580 -> 0x505b80  (AES salt A)
    0x2808f0 -> 0x505b98  (response key seed)
    0x280d10 -> 0x505bb0  (response salt)
    0x280dec -> 0x505bc8  (plugin key)

内存实测拼接串：

    myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000
    长度 57；说明响应 KDF 输入顺序为 seed 在前、response salt 在后。

## 3. KDF / 格式结论

已确认的输入材料：

    seed = myts2026skihy87hwfo5o69 (23 bytes)
    response_salt = MYTS_RESP_2026_SALT_20261115000000 (34 bytes)
    aes_salt = MYTS_A_2026_SALT_20260802000000 (31 bytes)
    plugin_key = myts2026jarkey32j7mqdichws7melrd (32 bytes, 非响应)
    concat = seed + response_salt (57 bytes)

候选派生（待 worker 完整验证）：

    AES-128 key: myts2026skihy87 (seed 前 16 字节)
    AES-256 key: SHA-256(concat) 32 bytes
    IV: MYTS_RESP_2026_SA (response salt 前 16 字节) 或 SHA-256/MD5(concat) 前 16 字节
    GCM nonce 候选: response salt/IV 前 12 字节；XChaCha nonce 候选: 24 字节

长度分析：

- /tmp/moyu.flows 共 233 条 flow，147 条包含 {code,message,data}。
- data 的 Base64 解码长度 166–615 bytes，长度 mod 16 分布 0/1/6/7/9/10/13/14。
- 因此不是裸 AES-CBC/PKCS5 或 AES-ECB；更像 AES-GCM（12 IV + 16 tag）、ChaCha20-Poly1305（12/24 nonce + 16 tag）或带自定义 header 的 stream/AEAD 格式。

## 4. 成功明文样本（已落盘）

从运行中 App 的 UTF-16 Java 堆抓取到两条真实响应明文：

### 4.1 plugin 清单

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

### 4.2 check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

对应密文与明文见 docs/research/moyu-response-plain-samples.txt；该文件包含 PLAIN 与 CIPHER_B64 两段，可直接做 KDF/模式校验。两条明文均由 App 自己的 decryptResponseNative 解密后，以 UTF-16 字符串形式留在进程堆中，不是报告推测。

## 5. 复现

### 5.1 root 内存 dump

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell su -c '/data/local/tmp/memdump_lib <pid> libmediacore /data/local/tmp/libdump'
    adb -s 127.0.0.1:5555 pull /data/local/tmp/libdump /tmp/libdump
    adb -s 127.0.0.1:5555 pull /data/local/tmp/libdump_manifest.txt /tmp/libdump_manifest.txt

### 5.2 UTF-16 明文抓取

    adb -s 127.0.0.1:5555 shell am start -W -n com.crawler.listener/.MainActivity
    adb -s 127.0.0.1:5555 shell su -c '/data/local/tmp/memscan4 <pid> /data/local/tmp/moyu_utf16full.txt'
    adb -s 127.0.0.1:5555 pull /data/local/tmp/moyu_utf16full.txt /tmp/moyu_utf16full.txt
    grep -a 'version_code' /tmp/moyu_utf16full.txt
    grep -a 'bundle_id' /tmp/moyu_utf16full.txt

### 5.3 样本

    /tmp/moyu.flows                     # 233 flows / 147 个 data
    docs/research/moyu-response-samples.txt
    docs/research/moyu-response-plain-samples.txt

## 6. 仍未闭环的部分

1. 0x14372c 是高度 OLLVM 扁平化的 worker，未能在本时限内恢复完整 KDF 常量级指令；当前只确认 key seed/salt 与拼接顺序，未完全证明最终 AES key/IV 的派生函数。
2. 147 条样本中仅 plugin/check-update 两条明文在 UTF-16 堆中稳定捕获；其余接口需逐个触发 UI 后再扫描。
3. 建议下一步：对 0x14372c 的 0x1681c8/0x168300/0x168694 调用点做 ptrace 断点，或在 root 下对 SHA-256/MD5(concat) 的 AES-GCM/ChaCha 头尾组合做批量自动验证；成功样本已提供精确明文与密文对，可直接做判定。

## 7. 结论

- 响应侧运行时的 key 材料已恢复：myts2026skihy87hwfo5o69（seed）、MYTS_RESP_2026_SALT_20261115000000（salt）、MYTS_A_2026_SALT_20260802000000（AES salt）；plugin key 已明确区分。
- 已取得真实 App 明文样本（plugin/check-update）并落盘，证明响应解密链路可达、明文格式正确。
- 最终 KDF/模式仍有部分未闭环，报告不伪造剩余 145 条 data 的明文；所有可复现材料已列出。
