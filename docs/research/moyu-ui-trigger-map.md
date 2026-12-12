# 摸鱼听书 task-58：UI 触发顺序与 flow_id 映射

> 目标：com.crawler.listener V1.29；配合 task-58 全接口明文动态采集
> 输入：/tmp/moyu.flows（850,307 B，233 条 flow；其中 47.103.62.118 API flow 148 条）
> 关联：docs/research/moyu-dynamic-flow-map.tsv（148 行，flow.id/url/status/message/data_len/body_len/plaintext/plain_file）
> 本文件：docs/research/moyu-ui-trigger-map.md
> 逐 flow 动作表：docs/research/moyu-ui-action-map.tsv（148 行，flow_id/url/stage/action/plaintext/plain_file）

## 1. flow_id 命名

flow_id 是 mitmproxy 的 flow.id（UUID 字符串），不是 flow 序号/索引。例：
- 3565c4e1-3470-4eee-900a-b0bc301d8743（plugin 首条）
- 9d733331-19fb-43a5-ac58-bf311007f88f（check-update 首条）
- a6ce83de-567b-40e3-baf6-d81190ebf6ec（VIP 首条）

同一端点会重复多次（plugin/download-info/check-update 各 22 条、VIP 34 条），做映射时保留每条 UUID，不要按 URL 去重。

## 2. UI 触发顺序（从冷启动开始）

| 顺序 | 页面/动作 | 操作细节 | 触发的 API 组（该组 flow 数） |
|---:|---|---|---|
| 0 | 冷启动 App | 桌面点图标或 adb monkey，进入首页 | plugin 22、card/download-info 22、check-update 22、card/vip-status 34、ad/params 11、notice/v2 11、usage-log-v2 11、auth/device-status 11 |
| 1 | 首页/我的书架 | 停在首页书架，不操作 | 无新增业务 API；封面图片 CDN |
| 2 | 搜索入口 | 点顶部搜索条 [72,172]-[1368,324] | 搜索页；无 47.103 API 新增 |
| 3 | 搜索执行 | 输入关键词（如“斗破”）并回车 | 搜索结果来自源插件/本地缓存；47.103 API 无新增 |
| 4 | 搜索结果→详情 | 点第一条结果，进入详情页；开始播放 [48,2298]-[448,2434]、选集 [1176,2278]-[1352,2454] | 详情/选集数据来自源插件；47.103 API 无新增 |
| 5 | 播放器 | 点开始播放；播放/暂停/切集；player 页面控件见 task-32 报告 | 音频源请求走源站（非 47.103 自有 API）；本 flow map 不含媒体流 |
| 6 | 我的 | 点底部“我的” [720,2968]-[1440,3168] | card/vip-status、notice/v2、usage-log-v2、auth/device-status 等重复刷新 |
| 7 | 我的→聆听卡激活 | 点 [352,817]-[678,892]；弹窗出现输入框/去网盘领取/看广告领取/立即激活 | card/download-info（22 条组）；VIP/卡片相关 |
| 8 | 我的→检查更新 | 点 [352,2785]-[613,2824] | check-update（22 条组） |
| 9 | 书架→云端同步 | 书架 → “云端同步 · 立即同步” → 上传本地/下载云端/合并/覆盖 | bookmarks/info（2 条组）；bookmarks/download 为补测 401 |
| 10 | 通知/公告 | 启动自动拉取 notice/v2/?type=system；无独立公告页 | notice/v2（11 条组） |
| 11 | 插件 | 启动自动拉取 plugin/?bundleId=sources.core；无独立插件页 | plugin（22 条组） |
| 12 | 补测入口 | 非普通 UI：auth/nonce 直测返回 4031；bookmarks/download 直测 401 | auth/nonce 1 条、bookmarks/download 1 条 |

> 说明：搜索、详情、播放的具体内容由 source plugin（XIAOLAN 等）提供，不走 47.103.62.118 的 /api/app/* flow；因此 148 条自有 API flow 里没有“搜索/详情/播放”的独立端点，只有启动和“我的/卡片/公告/插件/同步”类。不要把 148 条 flow 误标成搜索接口。

## 3. flow_id -> action 映射（按端点组）

| 动作 | stage | flow 数 | 代表 flow_id |
|---|---|---:|---|
| 插件清单/版本检查 | 启动-首页 | 22 | 3565c4e1-3470-4eee-900a-b0bc301d8743 |
| 卡片下载信息（聆听卡） | 启动/我的 | 22 | 4aef9daa-13e8-4552-82d2-cecf298881e3 |
| 检查版本更新 | 启动/我的-检查更新 | 22 | 9d733331-19fb-43a5-ac58-bf311007f88f |
| VIP 会员状态刷新 | 启动/我的/VIP | 34 | a6ce83de-567b-40e3-baf6-d81190ebf6ec |
| 广告参数 | 启动-首页 | 11 | 7d3ba3a5-24cd-4693-a1b5-d426cf6e8737 |
| 系统公告 | 启动-首页 | 11 | 32bc5874-083e-4249-a1f3-827e850bc5e4 |
| 使用记录上报 | 启动/后台 | 11 | 07453007-fda0-4d3d-add3-a39ba2c6bce6 |
| 设备状态校验 | 启动 | 11 | 2fda7814-5d01-499b-8265-ca8ac46ec6a9 |
| 书签信息拉取（云端同步） | 书架-云端同步 | 2 | bd7fe692-3510-451f-b88d-37c2d9570c71 |
| 登录 nonce（补测） | 补测-登录 | 1 | b0ca079a-5ba7-4465-ad3f-86845e01616b |
| 书签下载（补测 401） | 补测-书架 | 1 | 393e7480-f9f7-4c4f-8594-1e9fa054068c |

完整 148 行对应关系见 docs/research/moyu-ui-action-map.tsv；与 re-native 的 flow map 左连接即可得到每条 flow 的页面动作和明文文件。

## 4. 与 re-native 明文采集的配合

- 明文样本目录：docs/research/moyu-dynamic-plain/（plain-*.json 6 类内层明文，raw-*.json 11 类外层信封）。
- 6 类已取内层明文：plugin、check-update、card/vip-status、card/download-info、ad/params、auth/device-status。
- 仅外层信封：notice/v2、usage-log-v2、bookmarks/info、auth/nonce、bookmarks/download。
- ptrace 0x14372c 证据：task-53/55，x1 std::string cap=0x179/size=0x174（372B，对应 check-update）；不伪造其他明文。

## 5. 产物

| 产物 | 路径 |
|---|---|
| 完整 flow->动作 TSV | docs/research/moyu-ui-action-map.tsv（148 行） |
| re-native flow 明文表 | docs/research/moyu-dynamic-flow-map.tsv（148 行） |
| 本文件 | docs/research/moyu-ui-trigger-map.md |

---
*只读分析，未修改项目代码；所有 flow_id 均来自 /tmp/moyu.flows。*
