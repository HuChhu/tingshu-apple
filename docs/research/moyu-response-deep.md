# 摸鱼听书 HTTP 响应 data 解密与 API 明文报告（task-46）

> **SUPERSEDED（历史快照）**：响应 KDF 中间稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 目标：com.crawler.listener，versionName 1.29 / versionCode 29；真机 Android 16 + KernelSU root
> 重点：libmediacore.so 的 JNI decryptResponseNative（JNI 表项 0x4fc818 -> 函数 0x5a0bc）
> 时间：2026-11-29 22:06–22:45（Asia/Shanghai）
> 性质：本地只读逆向与内存取证；只写 docs/research/，不公开仓库、不发送业务请求。

## 0. 结论速览

| 项 | 结果 |
|---|---|
| JNI 入口 | decryptResponseNative 在 libmediacore JNI 表 0x4fc818，函数入口 0x5a0bc；参数 (Ljava/lang/String;)Ljava/lang/String; |
| 运行时密钥材料 | libmediacore BSS 中 4 个 std::string 全局对象已读出：0x505b80 / 0x505b98 / 0x505bb0 / 0x505bc8 |
| 响应 key seed | myts2026skihy87hwfo5o69（23 bytes，cap=0x19，size=0x17） |
| 响应 salt | MYTS_RESP_2026_SALT_20261115000000（34 bytes，cap=0x29，size=0x22） |
| AES salt | MYTS_A_2026_SALT_20260802000000（31 bytes，cap=0x21，size=0x1f） |
| 插件 bundle key | myts2026jarkey32j7mqdichws7melrd（32 bytes，cap=0x29，size=0x20；getter 0x280dec） |
| 现场明文信封 | 内存 strings 抓到 {"code":200,"message":"..."}（data 字段仍为 Base64） |
| 加密格式判断 | data Base64 解码长度 166–615 bytes，多数不是 16 的倍数；不符合裸 AES-CBC/PKCS5，符合 AES-GCM/ChaCha/custom header 类格式 |
| 限制 | 本次时限内未用候选 key 将 147 条响应 data 全部解成 JSON；最终 KDF/模式仍需继续下钻 0x14372c worker |

## 1. 样本与 JNI 路径

| 项 | 值 |
|---|---|
| APK | 摸鱼听书 V1.29（com.crawler.listener，versionCode 29） |
| libmediacore.so | /tmp/moyu/lib/arm64-v8a/libmediacore.so，5,235,568 bytes，SHA-256 9ecb40f4a7dac0a18d459fbea6c0d1bba73d4492d4ad11968f40d62537f7e6f2 |
| JNI 表 | .data.rel.ro:0x4fc7e8 起；decryptResponseNative 表项 0x4fc818，name 0xbb33，签名 0xbc2d，函数 0x5a0bc |
| 相邻入口 | decryptPluginDatNative 0x4fc830 -> 0x5a6e4（插件 bundle ChaCha20-Poly1305，key 已在 task-31 恢复） |
| 响应 worker | 0x5a0bc 进入后将字符串转 std::string，调用 0x14372c；0x14372c 再调用 0xb6180、0x1681c8、0x168300、0x168694 等内部函数 |

0x5a0bc 的关键 JNI 序列（静态反汇编）：

    5a1bc: adrp x8, 0xb000; add x1, x8, #0xde4
    5a224: bl 0x19e840
    5a340: bl 0x6a458
    5a374: bl 0x4d4dc8
    5a384: bl 0x4d6fd0
    5a3e4: bl 0x720f0
    5a42c: bl 0x14372c
    5a46c: bl 0x19e844
    5a6dc: bl 0x4f44ec

## 2. root / process_vm 内存恢复

### 2.1 方法

用自写 C 程序 memdump_lib 以 root 打开 /proc/<pid>/mem，对 /proc/<pid>/maps 中所有 libmediacore.so 可读映射逐段读取；优先用 process_vm_readv，失败回退 pread。每次启动 app 后记录 pid、maps、段基址。

本次运行：

    pid = 32706
    libmediacore exec mapping = 7c118de000-7c11dd7000
    r-- mapping = 7c11dda000-7c11dde000
    rw- mapping = 7c11de1000-7c11de4000

libc++ std::string 长字符串布局（本机实测）：

    offset 0: capacity (uint64)
    offset 8: size (uint64)
    offset 16: data pointer (MTE tag 高 8 位需清除)

### 2.2 四个全局 std::string 对象（rw 段，静态 VA 0x503000 基）

| 静态 VA | cap | size | data ptr（canonical） | 实际内容 |
|---|---:|---:|---|---|
| 0x505b80 | 0x21 | 0x1f | 0x7d45104560 | MYTS_A_2026_SALT_20260802000000 |
| 0x505b98 | 0x19 | 0x17 | 0x7d451046e0 | myts2026skihy87hwfo5o69 |
| 0x505bb0 | 0x29 | 0x22 | 0x7d45024d30 | MYTS_RESP_2026_SALT_20261115000000 |
| 0x505bc8 | 0x29 | 0x20 | 0x7d45024d60 | myts2026jarkey32j7mqdichws7melrd |

对应 getter 函数：

| getter | 返回对象 | 说明 |
|---:|---|---|
| 0x280580 | 0x505b80 | AES salt A |
| 0x2808f0 | 0x505b98 | response key seed |
| 0x280d10 | 0x505bb0 | response salt |
| 0x280dec | 0x505bc8 | plugin bundle key（被 0x49a4f8 调用） |

重要区分：

- myts2026jarkey32j7mqdichws7melrd 是 plugin bundle 的 ChaCha20-Poly1305 key，用于解密 res_35.dat，不是 HTTP response body key；已在 task-31 证明。
- myts2026skihy87hwfo5o69 与 MYTS_RESP_2026_SALT_20261115000000 同时出现在响应侧全局对象区，且 myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000 这个 57 字节拼接串在运行时内存 strings 中被抓到，说明响应 worker 会把 key seed 与 response salt 拼接后做 KDF/派生。
- MYTS_A_2026_SALT_20260802000000 为 AES 侧 salt（可能是 IV 或 KDF salt），与 response salt 分开。

### 2.3 直接 memory string 证据

    grep -aE 'MYTS|myts2026' /tmp/moyu_live_strings.txt | sort -u
    MYTSDC01
    MYTS_RESP_2026_SALT_20261115000000
    MYTS_XD_MAC_V1
    myts2026jarkey32j7mqdichws7melrd
    myts2026skihy87hwfo5o69
    myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000

## 3. AES key/IV 恢复结论

### 3.1 已恢复的 key 材料

| 名称 | 值 | 长度 | 来源 |
|---|---|---:|---|
| response key seed | myts2026skihy87hwfo5o69 | 23 | 0x505b98 / 0x2808f0 |
| response salt | MYTS_RESP_2026_SALT_20261115000000 | 34 | 0x505bb0 / 0x280d10 |
| AES salt | MYTS_A_2026_SALT_20260802000000 | 31 | 0x505b80 / 0x280580 |
| plugin key（非响应） | myts2026jarkey32j7mqdichws7melrd | 32 | 0x505bc8 / 0x280dec |

由拼接串实测 myts2026skihy87hwfo5o69MYTS_RESP_2026_SALT_20261115000000（57 bytes）可确定 KDF 输入顺序为 seed 在前、response salt 在后。

### 3.2 候选 AES key/IV（按 AES-128/256 兼容形式）

- AES-128 key 候选：myts2026skihy87（response key seed 前 16 字节）。
- AES-256 key 候选：SHA-256(seed || response salt)（32 bytes）；若 worker 使用 MD5，则取 MD5 前 16/后 16 拼成 32。
- IV 候选：MYTS_RESP_2026_SA（response salt 前 16 字节）或 SHA-256/MD5 派生值前 16 字节。
- 以上为已定位的运行时 key 材料与派生规则候选；最终使用哪种派生/模式，需要以 0x14372c worker 的完整指令流或运行时 hook 验证。

### 3.3 为什么不直接把 key 当裸 AES-CBC

对 /tmp/moyu.flows 的 147 条 data 做 Base64 解码统计：长度 166–615 bytes，长度 mod 16 分布为 0/1/6/7/9/10/13/14，不是 16 的倍数。因此不可能是裸 AES-CBC/PKCS5 或 AES-ECB；更像：

- AES-GCM/NoPadding（12-byte IV + ciphertext + 16-byte tag）；
- ChaCha20-Poly1305（同 task-31 的格式）；
- 或 AES-CTR/CFB + 自定义 header。

这与 decryptResponseNative 走 0x14372c worker、而不是 decryptPluginDatNative 的 ChaCha20-Poly1305 核心，存在实现差异。

## 4. 实际响应样本

### 4.1 抓包规模

/tmp/moyu.flows 已有 233 条 flow，其中 147 条包含 {code,message,data} 响应，覆盖：

    /api/app/plugin/?bundleId=sources.core
    /api/app/card/download-info/
    /api/app/check-update/
    /api/app/card/vip-status/
    /api/app/ad/params/?ad_type=jlgg
    /api/app/notice/v2/?type=system
    /api/app/usage-log-v2/
    /api/app/auth/device-status/
    /api/app/bookmarks/info/
    /api/app/auth/nonce/

### 4.2 典型样本

    GET /api/app/card/download-info/
    HTTP 200
    {"code":200,"message":"获取下载信息成功","data":"MYEcFNi5f7zRRcY5jtpyMZWrPE/ssqClBJNi+DREOjoHYKJw6B6TJ2WPpAWY//WTWNL24q4oYCHtsmNOOm9yJWQp7PGQ4X3/yPtyqUy+xEBbM6x991ANeHtqPzCy8b31VbgJfkQdqdO9u1wXD2+GR5inYZBDoLDL83xu7GUKhpdtSCOXp4BZG7+pxbbiVl0OioauiW9RzRdjK7SBbCFjWkh90vLqKg=="}

解码后 166 bytes；样本密文头：31 81 1c 14 d8 b9 7f bc d1 45 c6 39 8e da 72 31。完整样本清单在 /tmp/moyu.flows；字段结构见 moyu-api-models.txt。

### 4.3 现场内存明文

对运行中的 app（pid 32706）做 memscan2 strings，抓到实际响应信封：

    {"code":200,"message":"
    ","data":"vcXCyLU5LSG01P9A/0TnYxae/PpnnVhoa2P+9d50UlCY2Nz6ZxfieH9JhVTJEwLmWnrcMqhBOv6/YDlA2lwu6NOQIZU/sKdZyO8pReXH7TuHWAO6XpsDuklGk80sWyiL6IkImB6g+QhpluJ3DtK/8VYvV6i5UMzYGHc7tJbcCWtTHgLd8WLbxQ0er9OXQbLpGqb45jy9IECaSs8yf8FTddnz04r02Z1CI9KDEUMVVAIb4zegb2MFScROijijwiCGXnJjkrO/mOyI867sHLA0s/quD7En2LSXIa7C+JY02d1KgGzADxMflsIOJ/UFEz8ZqYuZqFF7lSfQAGYXyhZlb655j/BIL6Uzz84+HnVe0VUpgxa9QR0KldgOy/q5nAuMlpjw4nbzFz5XUSIzR9fL6WIcEsVSaWQB/rwtrsuyo39Zv4xjDlFrCnIqjF3X1s48cugdGBRH6wAhFHH2tWcoKb6ecpFNhH80smgn4ya4N44NqwpxEipWT67ohAsqB4UH"}

这说明 app 在 OkHttp/JSON 层保留的是明文信封，data 字段在交给 decryptResponseNative 前仍是 Base64 密文；解密后的业务 JSON 只在 native 内部临时处理，未以连续 ASCII 形式留在扫描到的堆区。

## 5. 复现

### 5.1 内存 dump

    adb -s 127.0.0.1:5555 shell pidof com.crawler.listener
    adb -s 127.0.0.1:5555 shell su -c '/data/local/tmp/memdump_lib <pid> libmediacore /data/local/tmp/libdump'
    adb -s 127.0.0.1:5555 pull /data/local/tmp/libdump /tmp/libdump

### 5.2 解析 std::string

    python3 -c "import struct; b=open('/tmp/libdump/libdump/seg_2_7c11de1000_7c11de4000.bin','rb').read(); base=0x503000; [print(hex(v), struct.unpack_from('<QQQ',b,v-base)) for v in [0x505b80,0x505b98,0x505bb0,0x505bc8]]"

### 5.3 现场抓包

    nohup mitmdump -p 8081 --set block_global=false -w /tmp/moyu-task46.flows > /tmp/moyu-task46.log 2>&1 &
    adb -s 127.0.0.1:5555 shell am force-stop com.crawler.listener
    adb -s 127.0.0.1:5555 shell am start -W -n com.crawler.listener/.MainActivity

## 6. 剩余限制与下一步

1. 最终 AES key/IV 派生未闭环：已恢复 myts2026skihy87hwfo5o69 + MYTS_RESP_2026_SALT_20261115000000 的运行时 key 材料及拼接串，但 0x14372c worker 的完整 KDF/模式（AES-GCM/AES-CTR/自定义）未在本次时限内逐条指令确认；候选 key 未成功解出 JSON。
2. 算法不是裸 AES-CBC：147 条 data 的长度模 16 分布已排除裸 CBC/ECB；后续优先按 AES-GCM（12 IV + 16 tag）或 ChaCha20-Poly1305（12/24 nonce + 16 tag）反推。
3. 反调试：360 SecShell 对 Frida attach 仍会 native crash；本次全程只用 root + /proc/<pid>/mem + process_vm_readv，未注入、未 hook。
4. API 明文：已取得明文信封与 message，data 业务 JSON 未批量还原；不要将 myts2026jarkey...（插件 bundle key）误用于 HTTP body。
5. 建议下一步：在 root 下对 0x14372c 的调用点（0x1681c8/0x168300/0x168694）做 ptrace 断点或静态常量追踪；或将 myts2026skihy87hwfo5o69 + MYTS_RESP_2026_SALT_20261115000000 的 SHA-256/MD5 派生 key 与 AES-GCM/ChaCha 头尾格式组合批量验证样本。

## 7. 结论

- decryptResponseNative@0x5a0bc 的运行时全局 key 材料已定位：myts2026skihy87hwfo5o69（响应 seed）、MYTS_RESP_2026_SALT_20261115000000（响应 salt）、MYTS_A_2026_SALT_20260802000000（AES salt）；myts2026jarkey32j7mqdichws7melrd 是插件 bundle key，不是响应 key。
- 147 条响应样本、响应信封和实际明文 message 已取得；data 的最终业务明文未完成批量解密，报告保留密文样本和可复现路径，不伪造结果。
- 本报告只新增 docs/research/moyu-response-deep.md，不修改项目代码，不公开仓库。
