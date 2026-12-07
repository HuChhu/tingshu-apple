# 摸鱼听书 动态取证报告（Frida / 内存 / API 抓包）

> **SUPERSEDED（历史快照）**：早期动态抓包稿；147 条明文已由 `moyu-jni-harness-final.md` 完整闭环。

> 任务：task-32（动态取证：root 手机 Frida/内存 DEX 与 API 抓包）
> 样本：摸鱼听书 V1.29，包名 `com.crawler.listener`，versionName 1.29（versionCode 29），minSdk 28 / targetSdk 34
> 设备：真机 PJZ110，Android 16，KernelSU root（`uid=0(root)`，context `u:r:ksu:s0`）；应用 UID `u0_a518`（10518）
> 时间：2026-11-29 14:24–15:16（Asia/Shanghai）
> 范围：只读项目代码；动态产物写入 `/tmp`、设备 `/data/local/tmp`，文档写入 `docs/research/`

## 0. 结论速览

| 项 | 结果 |
|---|---|
| frida-server | 设备已有 KernelSU 模块 17.25.0，监听 127.0.0.1:27042；开机进程状态异常，重启后进程枚举恢复 |
| Frida attach | 默认 server 名称/端口会被 360 SecShell 检测：应用约 30–60 秒内 `APP CRASH(NATIVE)`（SIGSEGV status 11）。改名 `.fsd` + 端口 27043 后应用存活更久，但 attach/spawn 仍触发原生崩溃或超时 |
| frida-dexdump | 无法 attach（ProcessNotFound），未产出 DEX |
| 内存 DEX 扫描 | root 可读 `/proc/<pid>/mem`；扫描约 1,800 个可读区域（含 2×1GB LinearAlloc、2×512MB dalvik main、105.7MB base.vdex）未发现任何 `dex\n` 魔数 |
| vdex | `base.vdex` 内嵌 DEX（`dex\n039`，110,840,296 bytes）与 APK 的 classes.dex 完全一致（SHA-256 相同），仅壳类 334 个，不是真实业务 DEX |
| 动态 API 抓包 | **成功**。mitmproxy 在系统代理 127.0.0.1:8081 抓到 233 条 flow，其中 148 条为应用对 `http://47.103.62.118` 的 API 调用；覆盖 plugin / auth / card / notice / usage / bookmarks / ad 等端点 |
| BodyCrypto | 响应统一为 `{code,message,data}`，`data` 为 Base64 密文；`BodyCryptoModule` / `ResponseProcessorModule` / 插件 `SourceResponseDecryptor` 已定位；静态 key 尝试（AES/ChaCha20/XChaCha20）均失败，明文 JSON 尚未恢复 |

## 1. 环境与工具

### 1.1 设备

```bash
adb devices -l
# 127.0.0.1:5555  device product:PJZ110 model:PJZ110 device:OP5D0DL1
adb -s 127.0.0.1:5555 shell 'su -c id'
# uid=0(root) gid=0(root) groups=0(root) context=u:r:ksu:s0
```

读 `/data/data/com.crawler.listener` 受 FBE 限制：root 直接读取失败；使用 `su 10518 -c ...`（切到应用 UID）成功：

```bash
adb -s 127.0.0.1:5555 shell 'su 10518 -c id'
# uid=10518(u0_a518) gid=10518(u0_a518) groups=10518(u0_a518)
```

### 1.2 Frida

- 设备：`/data/adb/modules/frida_server/frida-server`，module.prop `version=17.25.0`
- 主机默认 `frida 17.28.1`，与设备 server 不匹配
- 兼容客户端：`pip3 install --target /tmp/fr1725 frida==17.25.0`，运行时 `PYTHONPATH=/tmp/fr1725`

## 2. Frida 动态尝试（成功/失败）

### 2.1 重启 frida-server 后进程枚举恢复

初次连接 `enumerate_processes()` 报：

```text
frida.NotSupportedError: java.lang.NullPointerException:
Attempt to invoke virtual method 'java.util.List android.content.pm.PackageManager.queryIntentActivities(...)'
on a null object reference
```

原因：开机时 frida-server 在系统服务就绪前启动，PackageManager 为空。root 杀掉旧进程并重新启动后：

```bash
adb -s 127.0.0.1:5555 shell 'su -c "kill -9 15833"'
# 通过 supervisor/手动方式重新启动 /data/adb/modules/frida_server/frida-server -l 127.0.0.1:27042
```

`enumerate_processes()` 返回 336 个进程；目标进程名为中文 `摸鱼听书`（不是包名 `com.crawler.listener`），后续按 pid 定位。

### 2.2 默认 server 名称/端口导致应用原生崩溃

只要默认 `frida-server`（进程名 frida-server、端口 27042）在运行，应用启动后约 30–60 秒出现：

```text
ApplicationExitInfo: process=com.crawler.listener reason=5 (APP CRASH(NATIVE))
status=11 (SIGSEGV)
```

无 frida-server 时应用至少存活 60 秒（每 5 秒检查一次，12 次均存活），确认是 frida 存在本身被 360 SecShell 检测，不是应用自身定时崩溃。

### 2.3 隐身改名 server

将 server 复制为 `/data/local/tmp/.fsd`（进程名 `.fsd`），监听 27043：

```bash
adb -s 127.0.0.1:5555 shell 'su -c "cp /data/adb/modules/frida_server/frida-server /data/local/tmp/.fsd; chmod 755 /data/local/tmp/.fsd; setsid /data/local/tmp/.fsd -l 127.0.0.1:27043 >/dev/null 2>&1 < /dev/null &"'
adb -s 127.0.0.1:5555 forward tcp:27046 tcp:27043
```

结果：应用存活 50 秒以上，说明默认端口 27042/进程名是主要检测点；但随后 attach 仍导致：

```text
frida.ProcessNotFoundError: process not found
```

应用在 attach 后立即消失，`dumpsys activity exit-info` 记录 `APP CRASH(NATIVE) status=11`。结论：**改名 server 可降低常驻检测，但不能绕过 attach 时的反调试**。

### 2.4 spawn 模式

```python
dev = frida.get_device_manager().add_remote_device("127.0.0.1:27046")
pid = dev.spawn(["com.crawler.listener"])
```

结果：

- `spawn` 报 `frida.TimedOutError: unexpectedly timed out while waiting for app to launch`
- 超时后 `enumerate_processes()` 能看到 `Process(pid=..., name='摸鱼听书')`，但 `attach(pid)` 报 `ProcessNotFoundError`
- 早期脚本中 `Java.available` 为 false（spawn 暂停点过早，ART 尚未就绪）

### 2.5 frida-dexdump

```bash
pip3 install --target /tmp/dexdump --no-deps frida-dexdump
pip3 install --target /tmp/dexdump --no-deps wallbreaker
PYTHONPATH=/tmp/fr1725:/tmp/dexdump python3 -m frida_dexdump -H 127.0.0.1:27046 -p <pid> -o /tmp/moyu-dump-frida
```

输出：

```text
Attaching...
Unable to start idund: idund did not start listening
Failed to attach: process not found
```

**未产出 DEX。**

## 3. root 内存 DEX 扫描

### 3.1 自制 memscan

为避免 frida 注入被检测，编写静态 arm64 小程序 `memscan`，以 root 打开 `/proc/<pid>/mem`，遍历 `/proc/<pid>/maps` 中所有可读、非系统库区域，搜索 `dex\n` 魔数，校验 DEX header 的 file_size/header_size/endian_tag 后按文件大小导出。

```bash
aarch64-linux-gnu-gcc -static -O2 -o /tmp/memscan /tmp/memscan.c
adb -s 127.0.0.1:5555 push /tmp/memscan /data/local/tmp/memscan
adb -s 127.0.0.1:5555 shell 'su -c "/data/local/tmp/memscan <pid> /data/local/tmp/moyu-dump"'
```

扫描日志：`/data/local/tmp/memscan.log`（1832 个区域），结果 `found=0`。覆盖的关键区域：

- `[anon:dalvik-LinearAlloc]` 2 × 1024MB
- `[anon:dalvik-main space]` 2 × 512MB
- `[anon:libc_malloc]` 114MB / 10MB / 多个 2–6MB
- `/data/app/.../oat/arm64/base.vdex` 105.7MB
- `[stack]` 8MB

结论：**该应用在匿名内存中没有以标准 DEX 形式整体驻留真实业务 DEX**（至少没有可被 `dex\n` 魔数捕获的完整文件）。

### 3.2 base.vdex 校验

```bash
adb -s 127.0.0.1:5555 pull /data/app/~~IKFEADc5OfqCu-E8-Mvhdg==/com.crawler.listener-XWrpixSfzvXxJzh8ix3fvQ==/oat/arm64/base.vdex /tmp/base.vdex
```

解析：

- 文件头 `vdex027`，偏移 0x40 为 `dex\n039`
- 内嵌 DEX size = 110,840,296 bytes
- 该 DEX SHA-256 = `d36f0012e7b3612de2b52682d0d0a8e407613eb1ca1aba6cfcf32610f795af7c`
- APK 内 `classes.dex` SHA-256 完全相同
- 该 DEX：strings 7,475 / types 662 / class_defs **334**（360 加固壳类）

**所以 base.vdex 只是 APK 壳 DEX，不是解密后的真实业务 DEX。**

### 3.3 Anonymous-DexFile

设备 `/data/data/com.crawler.listener/oat/arm64/` 仅两个小文件：

```text
Anonymous-DexFile@140099521.vdex   8,356 bytes
Anonymous-DexFile@3262807317.vdex  8,400 bytes
```

两者均为 `vdex027` 头，但内部没有 `dex\n` 数据（8KB 级），更像广告/动态 SDK 的匿名 DexFile，不是主业务代码。

### 3.4 MYTSDC01 与解密后 JSON 内存搜索

```bash
adb -s 127.0.0.1:5555 shell 'su -c "/data/local/tmp/memgrep <pid> MYTSDC01 5"'
# found=0 regions=1752
adb -s 127.0.0.1:5555 shell 'su -c "/data/local/tmp/memgrep <pid> vipExpireTime 5"'
# found=0 regions=1804
```

结论：插件容器明文、VIP 响应字段明文均未在扫描时驻留（或已释放/被压缩存储），无法用简单内存 grep 取得 BodyCrypto 解密后的 JSON。

## 4. mitmproxy 动态 API 抓包（核心成果）

### 4.1 系统代理发现与修复

设备全局 HTTP 代理本来就是 `127.0.0.1:8081`：

```bash
adb -s 127.0.0.1:5555 shell 'settings get global http_proxy'
# 127.0.0.1:8081
```

但之前主机上的 mitmdump 监听 8099（`/tmp/moyu.flows` 为 0 字节），代理端口不匹配，应用 HTTP 请求实际全部失败。重新在 8081 启动：

```bash
nohup mitmdump -p 8081 --set block_global=false -w /tmp/moyu.flows > /tmp/mitm.log 2>&1 &
```

随后应用启动、切换“我的”、书架“云端同步”等操作，流量被完整抓到。

### 4.2 抓包规模

- `/tmp/moyu.flows`：233 条 flow
- 其中 `47.103.62.118` API flow：148 条
- 覆盖 8 个 GET 端点（重复调用多次），另加 bookmarks/info 2 条、auth/nonce 1 条、bookmarks/download 1 条

| 方法 | 端点 | 命中次数 | 响应 code | message | data 长度 |
|---|---|---|---:|---|---:|
| GET | `/api/app/plugin/?bundleId=sources.core` | 22 | 200 | 获取插件清单成功 | 420 |
| GET | `/api/app/card/download-info/` | 22 | 200 | 获取下载信息成功 | 224 |
| GET | `/api/app/check-update/` | 22 | 200 | 获取版本更新信息成功 | 512 |
| GET | `/api/app/card/vip-status/` | 34 | 200 | 获取VIP状态成功 | 664 |
| GET | `/api/app/ad/params/?ad_type=jlgg` | 11 | 200 | 获取广告参数成功 | 820 |
| GET | `/api/app/notice/v2/?type=system` | 11 | 200 | 获取公告成功 | 680 |
| GET | `/api/app/usage-log-v2/` | 11 | 200 | 使用记录成功 | 20 |
| GET | `/api/app/auth/device-status/` | 11 | 200 | 设备状态校验完成 | 76 |
| GET | `/api/app/bookmarks/info/?_t=...` | 2 | 200 | 获取成功 | 48 |
| GET | `/api/app/bookmarks/info/` | 1（补测） | 200 | 获取成功 | 64 |
| GET | `/api/app/auth/nonce/` | 1（补测） | 200 | 当前为破解版，请下载最新正版摸鱼听书：https://link3.cc/wamoyu | 276 |
| GET | `/api/app/bookmarks/download/` | 1（补测） | 401 | {"detail":"缺少鉴权token"} | 0 |

> 说明：bookmarks/info 的两次是点击书架“云端同步 · 立即同步”后由应用真实发出（带 `_t` 时间戳）；auth/nonce 与 bookmarks/download 的 401/4031 是使用抓包请求头复测得到的服务端行为，不代表应用当前会话必然调用。

### 4.3 请求头结构（示例）

`GET /api/app/card/vip-status/`：

```http
GET /api/app/card/vip-status/ HTTP/1.1
Host: 47.103.62.118
time: 1795935558409
cookie: uuid=<redacted-encrypted>; oaid=<redacted-encrypted>
version-name: 1.29
version-code: 29
source-version: 35
sv: 8
pkg-id: myts_29_1795822212927
Accept: application/json
User-Agent: ktor-client
Connection: Keep-Alive
Accept-Encoding: gzip
If-Modified-Since: Sun, 29 Nov 2026 04:55:20 GMT
```

广告接口额外带 `X-Ad-Platform: ad1`。没有明文 `Authorization`；登录态放在加密 `cookie: uuid=...; oaid=...` 中。

### 4.4 响应信封

所有 API（除 `bookmarks/download` 401）统一：

```json
{"code":200,"message":"获取VIP状态成功","data":"<Base64 密文>"}
```

- `Content-Type: application/json`
- `data` 为 Base64 编码的加密串（长度 20–820 字符随接口不同）
- `message` 为明文中文业务提示
- 直接解码 Base64 得到 166–384 bytes 的二进制密文，不是 JSON

### 4.5 UI 触发路径

- 启动应用：自动触发 plugin、check-update、card/vip-status、card/download-info、notice、usage-log、auth/device-status、ad/params
- “我的”页：显示邮箱 `chen3409600235@gmail.com`（本地测试账号；报告不展开 token/设备号）
- “书架 → 云端同步 · 立即同步”：触发 `GET /api/app/bookmarks/info/?_t=1795936240541`（真实应用请求）
- “我的 → 检查更新”：本次未产生新的独立请求（应用按启动时缓存节流）

## 5. BodyCrypto / DEX / 接口字段

### 5.1 BodyCrypto 类与调用链

主 DEX 字符串池中出现（类本身在隐藏 DEX，壳 DEX 只有字符串）：

- `Lcom/crawler/listener/network/myapi/client/module/BodyCryptoModule;`
- `...BodyCryptoModule$BodyCryptoEnvelope;`
- `...BodyCryptoModule$BodyCryptoEnvelope$$serializer;`
- `BodyCryptoEnvelope(encData=...`
- `...ResponseProcessorModule$processEncryptedResponse$decryptedJson$1;`

插件 DEX `/tmp/res35_classes.dex`（task-31 已解密，659,692 bytes，361 classes，SHA-256 `d230ae450be6076f45943bafa76bb8e2be8bfb0cf9369453ffaa1ce582a40e5f`）中 `SourceResponseDecryptor.decryptDataField` 的 Dalvik 字节码可见：

- 先 `new JSONObject(response)`，`optInt("code")`、`optString("message")`、`optString("data")`、`optString("notice_type")`
- 然后调用 `PluginEnv.decryptData(String, Continuation)`（offset `01a6`）
- 解密结果为空则抛出 `[... ] 解密失败：Native 层解密结果为空`
- 成功日志 `[... ] 响应解密成功`

即：**插件只负责解析信封，真正解密由宿主的 `PluginEnv.decryptData`（native `libmediacore.so`）完成**，不是插件私钥。

### 5.2 尝试过的解密

| 尝试 | key/材料 | 结果 |
|---|---|---|
| AES-256-CBC/ECB | `mytsDex20260724CipherKey01234567` | 失败（非 BodyCrypto key） |
| AES-128/256 候选 | deviceId、uuid、v2_token 的 MD5/SHA256/截断 | 均失败 |
| ChaCha20-Poly1305 | `myts2026jarkey32j7mqdichws7melrd`（task-31 plugin bundle key） | 失败 |
| ChaCha20-Poly1305 | `myts2026j20260709201238`（插件 DEX 字符串）及补齐 32 字节变体 | 失败 |
| XChaCha20-Poly1305 | 上述 key，24-byte nonce 格式 | 失败 |
| 运行时 libmediacore 全局 key | `libmediacore+0x505bc8` 的 std::string 对象读到 cap=41/size=32，但 data 指针读取时应用已退出 | 部分读取，未拿到 32 字节 |

> 注意：`myts2026jarkey32j7mqdichws7melrd` 是 plugin bundle（res_35.dat）的 ChaCha20-Poly1305 key，**不是 API BodyCrypto key**；`myts2026j20260709201238` 是插件 DEX 内看到的疑似响应解密片段，不能直接当 32 字节 key 使用。

### 5.3 端点清单（DEX 字符串池提取）

```text
/api/app/auth/captcha/
/api/app/auth/login/
/api/app/auth/register/
/api/app/auth/nonce/
/api/app/auth/token-apply/
/api/app/auth/device-status/
/api/app/auth/logout-device/
/api/app/auth/change-password/
/api/app/auth/change-security-question/
/api/app/auth/reset-password/
/api/app/auth/security-question/
/api/app/card/activate/
/api/app/card/activate/v2/preliminary/
/api/app/card/activate/v2/confirm/
/api/app/card/download-info/
/api/app/card/vip-status/
/api/app/bookmarks/download/
/api/app/bookmarks/info/
/api/app/bookmarks/upload/
/api/app/notice/v2/
/api/app/plugin/
/api/app/usage-log-v2/
/api/app/ad/params/
/api/app/ad/callback
/api/app/ad/config/
/api/app/ad/pre-report/
/api/app/ad/reward/
/api/app/ad/today-count/
```

### 5.4 请求/响应模型类（DEX 字符串池）

```text
AuthRequest / AuthResponse / CaptchaResponse / SecurityQuestionResponse
CardActivateRequest / CardActivateResponse / CardPreliminaryValidateRequest / CardPreliminaryValidateResponse
CardDownloadData / VipStatusData / VipStatusResponse / DeviceStatusResponseData / DeviceStatusResponse
BookmarkRequest / CloudBookmark / CloudAlbum / CloudChapter / SyncInfo / SyncResponse
Notice / AdParamsData / AdParamsResponse / UsageLog
```

字段线索：`vipStatus`、`vipExpireTime`、`permanent`、`isPermanent`、`freeChapterCount`、`deviceStatus`、`deviceId`、`deviceLimitBlockedData`、`downloadUrl`、`cardCloudUrl`、`bookId`、`bookmark`、`bookmarks`、`bookSpeed`、`bookSkipIntro`、`bookSkipOutro`。

## 6. 失败与限制

1. **360 SecShell 反调试**：默认 frida-server 存在即导致目标 native crash（SIGSEGV status 11）；改名 .fsd + 27043 可延长存活，但 attach/spawn 仍失败。frida-dexdump 无法 attach。
2. **应用不可调试**：`am dumpheap` 报 `SecurityException: Process not debuggable: com.crawler.listener`，无法导出 HPROF。
3. **真实 DEX 未落地**：内存没有标准 `dex\n` 整段；`base.vdex` 与壳 DEX 完全一致；`Anonymous-DexFile` 仅 8KB 级；说明真实代码由壳在 native/自定义类加载器中按方法或页解密，需继续从 `libmediacore.so` / `libSecShell.so` 入手。
4. **BodyCrypto 明文未取得**：响应 `data` 已抓到完整密文，但缺运行时 key/算法；`libmediacore` 的 `decryptResponseNative` 是正确 hook 点，受反调试阻断。task-31 已恢复 plugin bundle key（ChaCha20-Poly1305），但不能直接用于 API body。
5. **系统代理副作用**：设备全局代理原就指向 `127.0.0.1:8081`；本次仅在该端口启动 mitmdump 以抓包。若不启动代理，应用明文 HTTP 请求会直接失败（此前状态）。测试结束后保持/清理代理设置需与设备使用者确认，避免影响日常联网。

## 7. 产物与复现

| 产物 | 路径 |
|---|---|
| mitmproxy flows（233 条） | `/tmp/moyu.flows` |
| mitmproxy 日志 | `/tmp/mitm.log` |
| 内存映射快照 | `/tmp/moyu_maps.txt` |
| memscan 日志（found=0） | 设备 `/data/local/tmp/memscan.log` / `memscan.out` |
| base.vdex（壳 DEX） | `/tmp/base.vdex`，内嵌 `/tmp/base_embedded.dex` |
| 插件解密 DEX（来自 task-31） | `/tmp/res35_classes.dex` |
| pcap（其他 App TLS 流量，非 API） | `/tmp/moyu-http.pcap` |
| HPROF（失败，0 字节） | `/tmp/moyu.hprof` |

复现关键命令：

```bash
# 1. 启动 mitmdump 到系统代理端口
nohup mitmdump -p 8081 --set block_global=false -w /tmp/moyu.flows > /tmp/mitm.log 2>&1 &
# 2. 启动应用并切换“我的/书架-云端同步”
adb -s 127.0.0.1:5555 shell 'am force-stop com.crawler.listener; monkey -p com.crawler.listener -c android.intent.category.LAUNCHER 1'
# 3. 查看 API 请求
grep -a '47.103.62.118' /tmp/mitm.log | tail
# 4. 内存扫描（需 frida 不运行，避免检测）
adb -s 127.0.0.1:5555 shell 'su -c "/data/local/tmp/memscan <pid> /data/local/tmp/moyu-dump"'
```

## 8. 后续建议

1. **Frida 绕过**：用 `wrap.<package>` + `LD_PRELOAD` 注入改名 frida-gadget，或 hook `libSecShell.so` 的 `/proc/self/maps` 读取与 `frida-agent` 字符串比较；需要先解决 attach 即 SIGSEGV。
2. **BodyCrypto 解密**：优先 hook `libmediacore.so` 的 `decryptResponseNative`（JNI 表 0x4fc818 → 函数 0x5a0bc）读入参/返回；或在真实 app 进程读取 `libmediacore+0x505bc8` 的全局 std::string（本次只读到对象头 cap=41/size=32，未能读 data 指针）。
3. **DEX dump**：考虑 `dexdump`/ART `DexFile` 结构遍历，或从 `libSecShell` 解密函数下断点；当前标准 `/proc/<pid>/mem` 扫描未拿到。
4. **接口补测**：bookmarks/upload、card/activate/v2/preliminary 可在 UI 输入测试卡密后抓 POST（本次未提交，避免产生真实卡密消耗）；auth/login 需要账号密码，建议用测试账号。

---

*本报告只做本地样本安全研究，未修改项目代码；抓包中的 cookie/token/设备标识均已脱敏。*
