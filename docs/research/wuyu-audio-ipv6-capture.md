# 唔语 IPv6 音频流 TPROXY 抓取报告

> **SUPERSEDED（历史快照）**：音频中间稿；最终直链已由 `wuyu-final-closed.md` / `wuyu-final-gaps.md` 恢复。

> 任务：task-40（唔语深挖：IPv6 音频流 TPROXY 抓 audioUrl）
> 样本：唔语 V1.3.14，包名 app.shengshe.top，UID 10459（u0_a459）
> 设备：真机 PJZ110，Android 16，KernelSU root
> 结论：未拿到最终 audioUrl/playUrl；TPROXY 在本机不可用，Frida/Media3 hook 被应用反调试阻断。

## 0. 结论摘要

- 已知音频流：240e:f7:a096:209:8000:0:b00:21:443（播放时 ss 显示接收队列约 1.7MB）。
- ip6tables -t mangle -A OUTPUT ... -j TPROXY 返回 Invalid argument：Android 16 的 ip6tables mangle 不支持 OUTPUT 上的 TPROXY。
- 用 MARK + ip -6 rule fwmark 0x1 lookup 100 + ip -6 route replace local default dev lo table 100 也未能把连接送到 mitmproxy。
- 将音频 IPv6 地址绑定 lo（/128）+ 自写静态 relay443（IPv6:443 -> 127.0.0.1:8443）+ mitmproxy transparent 8443：应用测试时未再连接该固定 IPv6 地址（连接变为多个 IPv4 CDN），未捕获 media flow。
- Frida attach 唔语时进程以 SIGNALED status=14（SIGALRM）结束，Media3 DefaultHttpDataSource.open hook 未得到任何消息。
- 内存扫描找到播放器内部播放标识 url: type=qt&trackId=455767&section=23555933（第0集片花；后续集 section 23555934...），不是 HTTP 媒体直链；m4a/mp3/m3u8 只找到 MIME/解码相关字符串，没有最终媒体 URL。

## 1. TPROXY/策略路由尝试

1.1 可用性检查：ip6tables -t mangle -S OUTPUT 可见 connmark_mangle_OUTPUT 链，说明 mangle 表存在；执行：
ip6tables -t mangle -A OUTPUT -p tcp -m owner --uid-owner 10459 --dport 443 -j TPROXY --on-port 8081 --on-ip ::1 --tproxy-mark 0x1/0x1
返回 ip6tables: Invalid argument。TPROXY target 只在 PREROUTING 生效，本地进程 OUTPUT 无法使用，方案失败。

1.2 MARK + policy route：
ip6tables -t mangle -A OUTPUT -p tcp -m owner --uid-owner 10459 --dport 443 -j MARK --set-mark 0x1
ip -6 rule add fwmark 0x1/0x1 lookup 100
ip -6 route replace local default dev lo table 100
mitmdump --mode transparent --listen-host ::1 -p 8081
结果：rule/route 均建立（9998/9999: from all fwmark 0x1/0x1 lookup 100；local default dev lo table 100），但 mitmproxy 没有收到任何连接，/tmp/wuyu-audio.flows 为 0 条。

1.3 固定 IPv6 地址 + relay443：
ip -6 addr replace 240e:f7:a096:209:8000:0:b00:21/128 dev lo
/data/local/tmp/relay443 240e:f7:a096:209:8000:0:b00:21 443 8443
mitmdump --mode transparent --listen-host 127.0.0.1 -p 8443 --set ssl_insecure=true
relay443 为本次编写的静态 ARM64 TCP 转发器，监听 IPv6 443 并转发到 127.0.0.1:8443；ss 可见 [240e:...]:443 LISTEN。重开《抗战之兵魂传说》并点开始播放后，/tmp/wuyu-audio6.flows 仍为 0；ss 显示应用连接多个 IPv4 CDN（183.162.238.197:443、182.92.170.207:443、39.97.42.177:443、123.60.194.13:443、103.107.217.29:443），不再连接该固定 IPv6 地址，推测音频 CDN 会轮换/选择不同地址。

## 2. Frida / Media3 hook

- 唔语 APK 包含 androidx.media3.datasource.DefaultHttpDataSource、DefaultDataSource 等类。
- 尝试 frida-server（17.25，端口 27043）attach，并 hook DefaultHttpDataSource.open(DataSpec)、DefaultDataSource.open(DataSpec)，打印 DataSpec.uri。
- 结果：attach 时 frida.ProtocolError: the connection is closed；dumpsys activity exit-info 记录进程 reason=2 (SIGNALED), status=14 (SIGALRM)，未收到 hook 消息。判定为应用反调试/反注入，Frida 方案不可用。

## 3. 内存证据（已拿到的播放标识）

用 root 扫描 /proc/<pid>/mem（memgrep，约 1,800 个区域），在 Dart 堆找到当前播放条目：
{"bookName":"...","gradeName":"...mp3","cover":"http://pic.qtfm.cn/channel/2023/04/12/c0823174600be4a44a4e241c51358feb.jpg!400","sourceApi":"qt","bookId":"455767","sourceIndex":1,"progress":339559,"doubleSpeed":1.0,"orderType":"UP","url":"type=qt&trackId=455767&section=23555933"}
后续章节对应 section=23555934...；另有字段 audioModelIndex、source_api=qt。该 url 是应用内部源描述串，不是 HTTP(S) URL，也不是最终音频地址。
其他内存搜索：m4a 只命中 audio/m4a MIME 与 Flutter 类名；mp3 只命中 gradeName/...mp3 与广告 emoji 资源名；m3u8 只命中 codec/播放器字段；未发现 .m4a/.m3u8 媒体直链字符串。

## 4. 可确认的播放链路事实

- 播放器确实可播放：截图 14_player_current.png/17_current.png，界面显示《抗战之兵魂传说》、第1集 子弹.mp3、时长 15:51、进度变化。
- 内容来源：app.qtfm.cn /m-bff/v1/channel/455767 与 /m-bff/v2/channel/455767/programs 只返回节目元数据（id/title/duration/isfree/file_size），不含 playUrl/audioUrl。
- 47.76.165.64:5531/ 返回 32 字节十六进制 token（Content-Type: application/octet-stream，3 次相同），为播放会话票据候选；该端口任意路径（/?type=qt...、/play?...、/audio?...）仍只返回 token，不返回媒体体。
- 最终媒体 URL、m4a/mp3 请求、响应头均未抓到。

## 5. 限制与后续建议

1. 本机 ip6tables 没有 nat 表，且 mangle OUTPUT 不支持 TPROXY；iptables 版本/内核限制了 IPv6 本地透明代理。
2. 固定 IPv6 音频地址会变化；应抓取应用实际新建的 IPv6 连接（ss -tnp）并动态绑定，或使用支持 IPv6 TPROXY 的 netd/ebpf 方案。
3. 更可行：在 root 下为 application 配置支持 IPv6 的 TPROXY + policy route（需 custom kernel/netd），或 hook native Media3 HttpDataSource/DefaultHttpDataSource（需先绕过 SIGALRM 反调试）。
4. 若只需拿到源地址，可尝试从 type=qt&trackId=...&section=... 的内部解析接口（47.76.165.64:5531 token 之后）继续逆向下钻。

## 6. 收尾恢复（已复核）

- http_proxy=:0；adb forward/reverse 均为空。
- 删除 task-40 新增 ip6tables MARK 规则、ip -6 rule fwmark 0x1 规则、ip -6 route table 100、240e:f7.../128 lo 地址。
- 删除 task-38/task-40 遗留 IPv4 REDIRECT（80/443/8899/7730/5531）；复核 iptables -t nat -S OUTPUT 只剩原有 127.0.0.1:80 -> 127.0.0.1:12121。
- 停止所有 mitmdump、relay443；复核 8081/8443/443 无监听、无进程。
- 未修改 SELinux；getenforce = Enforcing。
- 无 CA bind mount（本任务未重新挂载）。

## 7. 产物

| 产物 | 路径 |
|---|---|
| 空抓包（证明 TPROXY 未命中） | /tmp/wuyu-audio.flows、/tmp/wuyu-audio6.flows |
| mitm 日志 | /tmp/wuyu-audio.log、/tmp/wuyu-audio6.log |
| 播放器截图 | wuyu-screens/14_player_current.png、17_current.png |
| 本报告 | docs/research/wuyu-audio-ipv6-capture.md |

---
*只读分析，未修改项目代码；所有 token/账号信息未写入报告。*
