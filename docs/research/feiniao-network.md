# 飞鸟听书 2.2612 动态抓包 / API 报告

> 抓包文件：/tmp/feiniao.flows（74 条 flow，28,146,293 B；截至 2026-11-29 21:37）
> 设备：PJZ110 / Android 16；UID 10460；真实 root（CapEff=0x1ffffffffff）
> 方法：iptables UID 10460 REDIRECT 80/443/8080/8443 -> mitmproxy 8081；系统 CA；ssl_insecure=true
> 所有 token/cookie/手机号仅记字段结构，不展开原值。

## 1. 结论

- 自有主 API：`http://81.70.179.142`；启动先请求 `/sysUserAction/infoac`（71 KB 加密 data）、`/LianLuApi/select789`（线路）。
- 业务接口：`/TsApi/yanZheng`、`/TsApi/neiRong`、`/TsApi/zhuanJi`、`/TsApi/souSuo`、`/KsApi/*`、`/XiaJiaApi/selectXin`、`/TongJiApi/a`。
- 内容源实测：酷我搜索/分类/专辑详情/音频；酷我播放地址通过 `mobi.kuwo.cn/mobi.s?...type=convert_url_with_sign&rid=...` 取得，音频实际从 `car-er/car-bj/car-lv/car-lw.kuwo.cn` 返回（M4A/MP3，2.4-6.6MB）。
- 抓包期间 App 真实播放成功；已看到多个音频 GET（不是占位/封面）。
- `/TsApi/yanZheng` 请求含 `core=xiaoKu`、`trackId`、`md5qwe`、`beiYong3`、`stscTimeZong`；响应 105 B `{"data":{"jarVersionXin":""},"message":"成功"}`。
- `/XiaJiaApi/selectXin` 返回 5.5 KB 明文 JSON：`zhuBoList` + `albumIdList`（xiaoQing*）。
- `/TongJiApi/a` 为点播计数（core=tingXxlCiShu，key 为哈希）。

## 2. 关键请求表

| 方法 | URL | 状态 | 响应/用途 |
|---|---|---|---|
| POST | `http://81.70.179.142/sysUserAction/infoac` | 200 | 71,159 B；envelope `{data,message:"成功",path,status,timestamp}`；data 为十六进制密文（35,536 B） |
| POST | `http://fei.erjinzhi.top/LianLuApi/select789` | 200 | 2,903 B 加密 data（线路选择） |
| POST | `http://81.70.179.142/XiaJiaApi/selectXin` | 200 | 5,576 B 明文 JSON（主播/专辑列表） |
| POST | `http://81.70.179.142/TsApi/yanZheng` | 200 | 105 B；`data.jarVersionXin` |
| POST | `http://81.70.179.142/TongJiApi/a` | 200 | 89 B；`data:null`，message 成功 |
| GET | `http://223.6.6.6/resolve?name=...` | 200 | 自定义 HTTP DNS |
| GET | `http://tingshu.kuwo.cn/v2/api/search/filter/albums?...` | 200 | 酷我分类列表 10-11 KB |
| GET | `http://search.kuwo.cn/r.s?stype=albuminfo...` | 200 | 酷我专辑详情 518 KB（含章节） |
| GET | `https://mobi.kuwo.cn/mobi.s?...convert_url_with_sign&rid=...` | 200 | 签名播放地址 |
| GET | `http://car-*.kuwo.cn/.../trackmedia/...` | 200 | **真实音频流**（m4a/mp3，2.4-6.6 MB） |
| GET | `https://ipv4.gdt.qq.com/get_client_ip` | 200 | 广点通广告 |
| GET | `http://img4.kuwo.cn/star/albumcover/...` | 200 | 专辑封面 |

## 3. infoac 请求参数（脱敏）

```text
sheBeiId=OnePlus,jiXing:PJZ110,android:16,sdk:36,appVersion:2.2612,Y1003G,N24G,360ai
id=zfl8ydi1gxgb
anNiuBiaoZhi=tingShu
value=5ff982ee...（sha256）
bly=178d1da7...（sha256）
oaid=<redacted>
signTemp=d045aa52febd81818f6df7ed7ece09dd（= APK 证书 MD5）
```

## 4. TsApi / 源站

- 自有路由：`/TsApi/neiRong`、`/TsApi/zhuanJi`、`/TsApi/souSuo`、`/TsApi/souSuoSb`、`/TsApi/shangBao`、`/TsApi/yanZheng`、`/TsApi/delete`、`/KsApi/neiRong`、`/KsApi/zhuanJi`。
- 搜索源：酷我（未加密）；喜马拉雅/番茄/懒人/蜻蜓/听友/酷狗等按插件中的 URL/签名实现。
- 音频：酷我 `mobi.s -> car-*.kuwo.cn`；喜马拉雅 `vod.xmcdn.com`（KeyVo/ZhuanJiVo 已存签名 m4a URL）。

## 5. 收尾

- 所有 UID 10460 REDIRECT 规则删除；仅保留设备原有 `127.0.0.1:80 -> 127.0.0.1:12121`。
- `http_proxy=:0`、SELinux Enforcing、mitmdump 停止、8081 无监听、CA bind mount 卸载。
- 抓包文件：/tmp/feiniao.flows（74 条，28MB）；报告为本地/私有，不公开。
