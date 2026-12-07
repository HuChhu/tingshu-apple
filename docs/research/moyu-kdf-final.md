# 摸鱼听书 KDF / 流密码最终报告（task-51）

> **SUPERSEDED（历史快照）**：KDF 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener V1.29；libmediacore.so decryptResponseNative（0x4fc818 -> 0x5a0bc -> 0x14372c）
> 输入：docs/research/moyu-response-plain-samples.txt 的 2 条 PLAIN + CIPHER_B64 对
> 时间：2026-11-29 22:53–23:25（Asia/Shanghai）
> 性质：本地只读逆向与进程内存取证；只写 docs/research/，不公开仓库。

## 0. 结论

| 项 | 结果 |
|---|---|
| 已知对格式 | **cipher = 12-byte nonce/header || stream ciphertext**；两条样本均满足 cipher_len = plain_utf8_len + 12 |
| 已求 keystream | KS = C[12:] XOR P，两条均得到 302/372 字节高熵 keystream，无周期/无重复 |
| 全局 key 材料 | myts2026skihy87hwfo5o69（seed）、MYTS_RESP_2026_SALT_20261115000000（salt）、MYTS_A_2026_SALT_20260802000000（AES salt）、myts2026jarkey32j7mqdichws7melrd（插件 key，非响应） |
| 明文样本 | plugin 清单与 check-update 两条完整明文已落盘（见第 4 节） |
| 算法闭环 | 12-byte nonce 流密码已确认；具体 KDF/密码算法未在本次时限内从 0x14372c 完全反推 |
| 147 条 | 147 条 data 均完成长度/格式分类；仅 2 条有稳定明文样本，其余未伪造 |

## 1. 已知 PLAIN/CIPHER 对与 keystream

### 1.1 长度

| 样本 | plaintext UTF-8 | cipher decoded | diff |
|---|---:|---:|---:|
| check-update | 372 | 384 | 12 |
| plugin | 302 | 314 | 12 |

这验证了 lead 给的提示：cipher = plaintext + 12。前 12 字节作为 nonce/header，剩余部分与明文等长，属于流密码（不是带 16-byte tag 的 AEAD）。

### 1.2 keystream

    nonce_check = 2d5660901912c54a52bc5e6e
    nonce_plugin = 8039eb290e5c6071cd23610d

    KS = C[12:] XOR P

check-update keystream 前 64 字节：

    f0bacd08e43f49e44307291eb57398ead5eb6d2f53140d151877a97901cc9c4a
    c70531e7dedc6235182ff2d66d456baf261a0674944fbbfbc0259c62693ad38b

plugin keystream 前 64 字节：

    b69dc594e7d5df10bf4c4dbde452f4dc32380fbd565d895b97c7e6f575e9835b
    972627fdc10229e15541238ad4370680e812d38138485a9c1eefb59499538824

两条 keystream 不相同，且各样本内部无 1/2/4/8/16/32 字节周期；不是固定 XOR key，也不是简单重复 pad。

## 2. 已恢复的运行时 key 材料

libmediacore rw 段（本次 pid 32706，静态 VA 0x503000 基）中的 std::string：

| 静态 VA | 长度 | 内容 |
|---|---:|---|
| 0x505b80 | 31 | MYTS_A_2026_SALT_20260802000000 |
| 0x505b98 | 23 | myts2026skihy87hwfo5o69 |
| 0x505bb0 | 34 | MYTS_RESP_2026_SALT_20261115000000 |
| 0x505bc8 | 32 | myts2026jarkey32j7mqdichws7melrd（插件 bundle key，非响应） |

运行时拼接串实测：

    myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000
    length = 57

getter：0x280580 -> 0x505b80；0x2808f0 -> 0x505b98；0x280d10 -> 0x505bb0；0x280dec -> 0x505bc8。

## 3. 已尝试的 KDF/密码组合

候选 key 覆盖：

- seed / response salt / aes salt / plugin key / myts2026j20260709201238 原串、前 16/24/32、补零、MD5、SHA-1、SHA-256；
- 上述字符串所有 1–4 项排列的拼接、窗口截取、SHA-256/MD5/SHA-1、HMAC-SHA256；
- PBKDF2(seed, salt/salt2, 1/1000/10000/100000, 16/32)；
- RC4（原串/HMAC/hash + nonce 组合）；
- ChaCha20（nonce 8/12/24，key 16/32；nonce 取 cipher 前/后 8/12/24，或固定 salt/hash 前 12/16/24）；
- Salsa20（nonce 8）；
- AES-CTR/CFB/OFB（nonce 12/16、counter 0/1、IV 前 12+0 或前 16）。

结果：**没有候选产生与已知 keystream 的前 16 字节完全一致**。因此不能把某个候选 key 直接当作成功解密 key；报告不伪造 147 条明文。

## 4. 成功明文样本

### 4.1 plugin 清单

    [{"bundle_id": "sources.core", "bundle_version": 35, "entry_class": "com.crawler.listener.plugins.SourceBundlePlugin", "sha256": "2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c", "url": "/api/app/plugin/40/download/", "min_version_code": 28, "max_version_code": 29, "update_log": ""}]

### 4.2 check-update

    {"version_code": 29, "version_name": "1.29", "update_log": "1.支持搜索历史阅览记录
2.修复v1.28偶发播放失败
3.修复部分已知BUG
提示：因数据结构变动较大，旧版本升级后如出现播放或显示异常，需清空APP数据再打开。", "apk_url": "", "netdisk_url": "https://link3.cc/wamoyu", "is_force": false, "need_update": false}

两条明文来自运行中 App 的 UTF-16 Java 堆，由 App 自身 decryptResponseNative 解密后保留；对应密文见 docs/research/moyu-response-plain-samples.txt。

## 5. 147 条样本分类

- /tmp/moyu.flows：233 条 flow，147 条带 {code,message,data}。
- data Base64 解码长度 166–615 bytes；长度 mod 16 分布 0/1/6/7/9/10/13/14，排除裸 AES-CBC/ECB。
- 12-byte 头 + 等长流密码的结构适用于全部 147 条长度；但缺 key 无法批量解出剩余 145 条明文。

## 6. 静态/动态路径

- 0x5a0bc：JNI 入口；0x5a42c 调用 0x14372c worker；0x144f00 调用 0x4f44ec 返回 JNI 字符串。
- 0x14372c 内部调用 0xb6180（全局 key 材料/字符串辅助）、0x1681c8、0x168300、0x168694。
- 0x14372c 为 OLLVM 高度扁平化，静态常量级 KDF 未完全恢复；本次以 process_vm 内存取证为主，未注入、未 hook、未改 App。
- 内存抓取工具：/data/local/tmp/memdump_lib（process_vm_readv）、/data/local/tmp/memscan4（UTF-16 明文）。

## 7. 复现

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell su -c '/data/local/tmp/memdump_lib <pid> libmediacore /data/local/tmp/libdump'
    adb -s 127.0.0.1:5555 pull /data/local/tmp/libdump /tmp/libdump
    adb -s 127.0.0.1:5555 shell su -c '/data/local/tmp/memscan4 <pid> /data/local/tmp/moyu_utf16full.txt'
    adb -s 127.0.0.1:5555 pull /data/local/tmp/moyu_utf16full.txt /tmp/moyu_utf16full.txt
    grep -a 'version_code' /tmp/moyu_utf16full.txt
    grep -a 'bundle_id' /tmp/moyu_utf16full.txt

## 8. 诚实结论

- **已闭环的部分**：cipher = 12-byte nonce/header + 流密码；两条真实明文与 keystream 已落盘；运行时 key 材料全部列出；App 自身解密链路已被内存证据验证。
- **未闭环的部分**：0x14372c 的具体 KDF（key/IV 派生）和密码原语没有在本次时限内被静态或候选枚举证明；因此不能负责任地声称 147 条全解。
- 后续最优路径：用 ptrace 在 0x14372c/0x1681c8 调用点读寄存器与参数，或直接从 App 的 UTF-16 堆批量采集各接口明文；当前提供的 PLAIN/CIPHER 对已足以做精确算法判别。
