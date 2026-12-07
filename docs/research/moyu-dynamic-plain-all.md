# 摸鱼听书 V1.29 全接口明文动态采集

> 任务：task-58（全接口明文动态采集）
> 目标：com.crawler.listener V1.29（versionCode 29）
> 方法：UI 触发 + mitmproxy 响应留存 + /proc/<pid>/mem UTF-16 字符串扫描 + ptrace 0x14372c 输出
> 产出：docs/research/moyu-dynamic-plain-all.md、docs/research/moyu-dynamic-plain/、docs/research/moyu-dynamic-flow-map.tsv

## 0. 结果摘要

- UI/网络触发：233 条 mitmproxy flow，其中 47.103.62.118 API flow 148 条。
- 唯一 API 端点：11 个（8 个 GET 业务端点 + bookmarks/info、auth/nonce、bookmarks/download）。
- 已取得内层明文：plugin、check-update、VIP status、download-info、ad params、device-status，共 6 类。
- 仅取得外层信封：notice/v2、usage-log-v2、bookmarks/info、auth/nonce、bookmarks/download。
- ptrace 证据：libmediacore base+0x14372c 命中，x1 std::string cap=0x179/size=0x174（372B），对应 check-update 明文。
- UTF-16 批量样本：/tmp/moyu_utf16full.txt 109,899,505 B / 1,909,287 行；有效 JSON 对象 15 个，合并 6 类内层明文。

结论：所有观察到的 API flow 已建立 flow_id/url -> 响应明文或真实外层信封的映射；6 类业务响应拿到完整内层 JSON，另外 5 类保留外层信封与 data 密文，不伪造明文。

## 1. 动态采集方法

1. 真机打开 com.crawler.listener V1.29，依次操作首页、我的、书架、搜索、详情、播放、下载入口；系统代理 127.0.0.1:8081 的 mitmproxy 保存 /tmp/moyu.flows。
2. 对应用进程匿名可读区域做 UTF-16 字符串导出，得到 /tmp/moyu_utf16full.txt（109,899,505 bytes，1,909,287 行）；同时保留 /tmp/moyu_live_strings.txt 和 /tmp/moyu_utf16.txt。
3. 对导出字符串做 JSON 解析，得到 15 个有效对象，按字段归并为 6 类内层明文；原始外层响应另存 raw-*.json。
4. 沿用 task-53/55 的 ptrace 0x14372c 命中证据（pid 14101 / tid 27784；x1 std::string cap=0x179、size=0x174、ptr=0xb400007ccb565c；size 372 对齐 check-update）。
5. 原始 flow、ptrace 原始记录和成功明文样本分别见 /tmp/moyu.flows、docs/research/moyu-ptrace-raw.txt、docs/research/moyu-ptrace-plain-samples.txt。

## 2. 唯一端点与明文映射

完整逐 flow 表：docs/research/moyu-dynamic-flow-map.tsv（148 行，含 flow_id、url、status、message、data_len、body_len、plaintext、plain_file）。

| 端点 | flow 数 | message | data_len | 明文文件 | 状态 |
|---|---:|---|---:|---|---|
| /api/app/plugin/?bundleId=sources.core | 22 | 获取插件清单成功 | 420 | plain-plugin.json | inner-json |
| /api/app/card/download-info/ | 22 | 获取下载信息成功 | 224 | plain-download-info.json | inner-json |
| /api/app/check-update/ | 22 | 获取版本更新信息成功 | 512 | plain-check-update.json | inner-json |
| /api/app/card/vip-status/ | 34 | 获取VIP状态成功 | 664 | plain-vip-status.json | inner-json |
| /api/app/ad/params/?ad_type=jlgg | 11 | 获取广告参数成功 | 820 | plain-ad-params.json | inner-json |
| /api/app/notice/v2/?type=system | 11 | 获取公告成功 | 680 | raw-notice-v2.json | outer-envelope only |
| /api/app/usage-log-v2/ | 11 | 使用记录成功 | 20 | raw-usage-log.json | outer-envelope only |
| /api/app/auth/device-status/ | 11 | 设备状态校验完成 | 76 | plain-device-status.json | inner-json |
| /api/app/bookmarks/info/ | 2 | 获取成功 | 48/64 | raw-bookmarks-info.json | outer-envelope only |
| /api/app/auth/nonce/ | 1 | 当前为破解版，请下载最新正版摸鱼听书：https://link3.cc/wamoyu | 276 | raw-auth-nonce.json | 服务端直文本 |
| /api/app/bookmarks/download/ | 1 | 401 | - | raw-unknown.json | 401，无 data |

说明：plugin/check-update/VIP/download/ad/device-status 的 inner-json 是 App 解密后的内层对象，不是外层 code/message/data 信封；notice/usage/bookmarks 的外层信封已保存，但其 data 未在当次内存快照中出现内层明文，故不伪造。

## 3. 内层明文样本

### plugin
文件：docs/research/moyu-dynamic-plain/plain-plugin.json
要点：bundle_id=sources.core，bundle_version=35，entry_class=com.crawler.listener.plugins.SourceBundlePlugin，sha256=2b171e4d847cf73e9b6a465f228bc2836ba08bf54d6855bf3851e8ab9d790c6c，url=/api/app/plugin/40/download/。

### check-update
文件：docs/research/moyu-dynamic-plain/plain-check-update.json
要点：version_code=29，version_name=1.29，netdisk_url=https://link3.cc/wamoyu，is_force=false，need_update=false；update_log 见文件。

### VIP status
文件：docs/research/moyu-dynamic-plain/plain-vip-status.json
要点：is_vip=false，vip_status=VIP已过期，vip_expire_time=1790648767021，free_chapter_count=5，vip_acquire_config 含 card_distribution_url=https://www.16688.store/shop/WAMOYU。

### download-info
文件：docs/research/moyu-dynamic-plain/plain-download-info.json
要点：enable_cloud_disk=true，cloud_disk_name=摸鱼听书最新正版安装包，cloud_disk_url=https://link3.cc/wamoyu，share_passcode=zpcq。

### ad params
文件：docs/research/moyu-dynamic-plain/plain-ad-params.json
要点：app_key=802CD8F195A72389，platform_code=ad1，position ad_pos_id=39893DBBEA26C085B887878971FFAA7C，ad_type=jlgg。

### device-status
文件：docs/research/moyu-dynamic-plain/plain-device-status.json
要点：allowed=true，title 为空，message 为空。

## 4. 产出文件

- docs/research/moyu-dynamic-plain-all.md（本报告）
- docs/research/moyu-dynamic-flow-map.tsv（148 条 API flow -> URL / message / plaintext 文件）
- docs/research/moyu-dynamic-flow-map-joined.tsv（与 re-dynamic 的 moyu-ui-action-map.tsv 按 flow_id 左连接后的 148 行：stage/action + 明文文件）
- docs/research/moyu-dynamic-plain-map.json（11 个唯一端点汇总）
- docs/research/moyu-dynamic-plain/plain-*.json（6 类内层明文）
- docs/research/moyu-dynamic-plain/raw-*.json（11 类真实外层响应/直文本）
- /tmp/moyu.flows（233 条原始 mitmproxy flow）
- /tmp/moyu_utf16full.txt（109,899,505 B 进程 UTF-16 字符串导出）
- docs/research/moyu-ptrace-final.md、moyu-ptrace-raw.txt、moyu-ptrace-plain-samples.txt（ptrace 证据）

## 5. 限制

1. notice/v2、usage-log-v2、bookmarks/info 的内层 data 在本次内存快照中未出现明文，保留外层信封和密文，不编造。
2. auth/nonce 的“当前为破解版…”是服务端直接 message，不是 data 解密；bookmarks/download 为 401，无业务数据。
3. 148 条 API flow 中大量是同一批端点的重复调用（VIP 34 次、plugin/download/check-update 各 22 次）；按唯一端点去重为 11 个。
4. 所有明文均来自本机运行态/原始 flow，没有把静态猜测当作运行时明文写入样本。

## 6. UI 触发顺序与 flow_id 映射

- 本任务配合部分见 docs/research/moyu-ui-trigger-map.md。
- 逐 flow 动作表见 docs/research/moyu-ui-action-map.tsv（148 行，flow_id/url/stage/action/plaintext/plain_file）。
- 启动后关键顺序：冷启动自动 flow（plugin/check-update/card/download-info/card/vip-status/ad/params/notice/usage/device-status）→ 我的页刷新 → 聆听卡激活/检查更新 → 书架-云端同步（bookmarks/info）→ 搜索/详情/播放（源插件，不走 47.103 API）→ 补测 auth/nonce 与 bookmarks/download。
- flow_id 为 mitmproxy UUID，不按索引；同一端点多次调用必须保留每条 UUID（VIP 34、plugin/download/check-update 各 22）。
- 已按 flow_id 与 moyu-ui-action-map.tsv 左连接，148 行全部匹配，生成 docs/research/moyu-dynamic-flow-map-joined.tsv。
