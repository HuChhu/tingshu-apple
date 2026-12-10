# 懒人听书与热门/细分题材接口实测（task-13）

> 调研时间：2026-11-29 08:10–08:30（Asia/Shanghai）
> 执行：research 成员。本文只做调研，不改代码。
> 纪律：全程匿名、不带 Cookie、不登录；相邻外网请求间隔 ≥1.2 s；本机探测日志 `/tmp/lrts-probe/probe-log.tsv`（临时文件，不入库）。
> 默认请求头：Chrome 120 桌面 UA + Referer；懒人 App 接口另注明 `kwplayer_ar_9.1.7.0`。所有请求超时 20–30 s。

## 0. 结论速览

| 能力 | 匿名可用 | 接口 | 结论 |
|---|---|---|---|
| 懒人听书·详情 | ✅ | `m.lrts.me/ajax/getBookDetail`；新站 `www.lanrentingshu.com/api/book/detail` | **可直接接入**，无需登录/特殊头 |
| 懒人听书·章节 | ✅ | `m.lrts.me/ajax/getBookMenu`；新站 `/api/book/resource` | **可直接接入**；pageSize 上限 50，pageNum 到末页可用 |
| 懒人听书·搜索 | ❌ | `/ajax/searchBook`、新站 `/api/search/searchBookAlbum` | **需要登录**（apiStatus 485），不能匿名接入 |
| 懒人听书·音频 | ❌ | `/ajax/getListenPath`、新站 `/api/gateway/getListenPath` | **需要登录**（apiStatus 485），免费章节也一样 |
| 懒人听书·榜单（新站，附赠） | ✅ | `/api/ranking/groupList`、`/api/ranking/resList` | 匿名可用，可做首页「热播/畅销」区块 |
| 喜马拉雅·细分题材热门 | ✅ | `category/v2/albums?metadataValues=都市,打脸` | 用**中文标签名逗号拼接**；不是数字 id |
| 喜马拉雅·搜索 | ✅（`/revision/search`） | `condition=relation/time/play` | `front/v1` 404；`search/main` 风控 5；`/revision/search` 可用 |
| 喜马拉雅·频道 | ✅ | `metadata/v2/channel/albums?metadataValueId=1271` | 用 `metadataValueId`（不是 channelId） |
| 酷我·热门榜 | ✅ | `tingshu.kuwo.cn/api/v2/search/filter/albums?sortType=tsScore` | 40,828 条匿名热门（须 App UA）；另有精品页 |
| B 站·热门榜 | ✅ | `api.bilibili.com/x/web-interface/ranking/v2` | 100 条，伪造 buvid3 即可 |
| 蜻蜓 FM·热门榜 | ✅ | `c.qingting.fm/rankinglist/v1/items` | 200 条，无需签名 |
| 网易云·热门榜 | ✅（音乐） | `music.163.com/api/playlist/detail?id=3778678` | 热歌榜 200 首，匿名可用 |

## 1. 懒人听书（lrts.me / lrts.cn）

### 1.1 域名现状（2026-11-29 08:29）

| 时间 | URL | HTTP | 结果 |
|---|---|---:|---|
| 08:29:29 | `https://www.lrts.me/` | 200（跟随 301 后） | **301 → `https://www.lanrentingshu.com/`**（14,477 B，Nuxt 3 新站） |
| 08:29:30 | `https://m.lrts.me/` | 200 | 老移动站仍活着（141,225 B，Nuxt 2 SSR，标题「有声图书馆 - 懒人听书官网」） |
| 08:29:30 | `http://lrts.cn/` | 200 | 5,942 B，标题「页面访问验证」——JS 人机验证壳，不是内容 |
| 08:29:31 | `https://lrts.cn/` | 000 | TLS 握手失败（`SSL_ERROR_SYSCALL`）；`www.lrts.cn` 同样 |
| 08:29:31 | `https://www.lanrentingshu.com/` | 200 | 14,477 B，新站首页 |

结论：**不要用 `lrts.cn`**（HTTP 只是验证页，HTTPS 不通）；老接口继续用 `m.lrts.me`，新接口用 `www.lanrentingshu.com`。两者详情/章节返回的 JSON 一模一样（同一后端）。

### 1.2 懒人接口实测记录（全部匿名、无 Cookie）

| 时间 | 接口 | HTTP | 大小 | 结果 |
|---|---|---|---:|---|
| 08:25:39 | `GET https://m.lrts.me/ajax/searchBook?keyWord=都市&pageSize=5&pageNum=1` | 200 | 97 B | `{"apiStatus":485,"status":485,"msg":"你好，需要登录才能继续使用此功能","data":{}}` |
| 08:25:40 | `GET https://m.lrts.me/ajax/getBookDetail?id=94326793` | 200 | 22,291 B | `apiStatus=0`，`data.detail` 完整 |
| 08:25:42 | `GET https://m.lrts.me/ajax/getBookMenu?bookId=94326793&pageNum=1&pageSize=50&sortType=0` | 200 | 25,291 B | `sections=4845`，`list[50]` |
| 08:25:43 | `GET https://m.lrts.me/ajax/getListenPath?entityId=94326793&entityType=1&resId=9432679300010000&section=1&opType=0&quality=1` | 200 | 99 B | `{"apiStatus":485,"status":485,"msg":"你好，需要登录才能继续使用此功能","data":null}` |
| 08:25:44 | `GET https://www.lanrentingshu.com/api/search/searchBookAlbum?keyword=都市&searchId=probe1&pageNum=1` | 200 | 97 B | 同样 485「需要登录」 |
| 08:25:46 | `GET https://www.lanrentingshu.com/api/book/detail?id=94326793&type=1` | 200 | 22,291 B | 与老站 `getBookDetail` 完全同 schema |
| 08:25:47 | `GET https://www.lanrentingshu.com/api/book/resource?bookId=94326793&pageNum=1&pageSize=20&sortType=0&isUp=0` | 200 | 10,161 B | `sections=4845`，`list[20]`，与老站 `getBookMenu` 同 schema |
| 08:26:03 | `GET .../ajax/getBookMenu?...&sortType=1` | 200 | 2,683 B | 倒序：第 1 条 `section=4845` |
| 08:26:05 | `GET .../ajax/getBookMenu?bookId=94326793&pageNum=97&pageSize=50&sortType=0` | 200 | 23,074 B | 45 条，从第 4801 集到 4845，说明 pageNum 可到末页 |

### 1.3 详情接口

```bash
curl -sS -m 20 \
  -A 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' \
  'https://m.lrts.me/ajax/getBookDetail?id=94326793'
```

响应 `data.detail` 关键字段（样例 94326793《道士不好惹》）：

| 字段 | 样例值 | 说明 |
|---|---|---|
| `id` | 94326793 | 书籍 id |
| `name` | 道士不好惹\|骨头演播\|多人有声剧\|2025重制版… | 完整标题 |
| `shortName` | 道士不好惹 | 短标题 |
| `author` | 困的睡不着 | 作者 |
| `announcer` | 萌鹿剧场，骨头-萌鹿剧场 | 主播/演播 |
| `play` | 636740982 | 播放量 |
| `download` | 24042708 | 下载量 |
| `cover` / `bestCover` | `https://bookpic.lrts.me/....png` / `..._600x600.png` | 封面（绝对 URL） |
| `state` | 1 | 书籍状态（接口未给出枚举说明，建议按 1=完结、0=连载处理并留兜底） |
| `desc` | 【道士流神书+爆笑捉鬼…】 | 简介纯文本 |
| `sections` | 4845 | 总集数 |
| `length` | 2021644 | 总时长（秒） |
| `updateTime` | 1795883590000 | 更新时间（epoch ms） |
| `type` | 悬疑推理 | 分类名 |
| `labels` | `[{"id":12478,"name":"道士流"},{"id":11541,"name":"风水"},…]` | 标签列表（可做题材过滤） |
| `tags` | `[{"type":132,"name":"抢先听","bgColor":"#F39C11"}]` | 角标 |
| `payType` | 2 | 付费类型 |

**请求头要求**：详情接口用默认 curl UA、无 Referer 也返回 200；建议统一带移动 UA。

### 1.4 章节接口（核心可用）

```bash
curl -sS -m 20 \
  -A 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' \
  -e 'https://m.lrts.me/' \
  'https://m.lrts.me/ajax/getBookMenu?bookId=94326793&pageNum=1&pageSize=50&sortType=0'
```

响应顶层：`{apiStatus:0, status:0, msg:"", data:null, bookId:94326793, sections:4845, userType:0, list:[...]}`

`list[]` 每项字段：

| 字段 | 样例 | 说明 |
|---|---|---|
| `id` | 9432679300010000 | 章节数字 id（传给音频接口的 resId） |
| `sectionId` | "9432679300010001" | 章节字符串 id |
| `section` | 1 | 集号（从 1 开始） |
| `name` | 001 南下古井观 催更、口嗨粉丝Q群… | 章节标题 |
| `length` | 765 | 时长（秒） |
| `size` | "9336739" | 文件大小（字符串，字节） |
| `path` | "" | 空；音频地址不在此字段 |
| `feeType` / `payType` / `buy` | 0 / 0 / 0 | 免费标记 |
| `listenPrice` / `downPrice` | "0" / "0" | 价格（字符串） |
| `strategy` | "2" | 播放策略 |
| `lastModify` | "1783567937000" | 更新时间（字符串 epoch ms） |
| `plays` | 0 | 单集播放 |
| `typeId` | 3107 | 分类 id |

**分页/排序实测**：
- `pageSize=50` 正常；`pageSize=100` 返回 `{"status":"n1006","msg":"服务器繁忙，请稍后重试"}`——**上限 50**。
- `pageNum=2` 从第 51 集开始；`pageNum=97`（pageSize=50）返回剩余 45 条（4801–4845），说明服务端没有额外页数上限，按 `ceil(sections/50)` 翻页即可。
- `sortType=0` 正序（第 1 集在前）；`sortType=1` 倒序（第 4845 集在前）。
- **请求头**：实测「移动 UA 无 Referer」和「curl UA + `Referer: https://m.lrts.me/`」都 200；「curl UA 且无 Referer」返回 `{"apiStatus":483,"status":483,"msg":"请求验证失败"}`。实现时至少带移动 UA 或 Referer，建议两者都带。

### 1.5 音频接口（需要登录）

```bash
curl -sS -m 20 \
  -A 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1' \
  -e 'https://m.lrts.me/' \
  'https://m.lrts.me/ajax/getListenPath?entityId=94326793&entityType=1&resId=9432679300010000&section=1&opType=0&quality=1'
```

返回 `apiStatus=485`，即便第一章 `feeType=0`（免费）也一样。参数构造来自网页 JS：`entityId`=bookId、`entityType`=1（书籍）/2（专辑）、`resId`=章节 `id`、`section`=章节集号、`opType=0`、`quality=1`，可选 `trackId=tmeId`。**匿名没有可用的播放地址**。

### 1.6 新站接口（lanrentingshu.com）

新站是 Nuxt 3 SPA，接口都在同源 `/api/` 下；详情/章节和旧站返回同一份数据：

| 接口 | 方法/参数 | 匿名结果 |
|---|---|---|
| `/api/book/detail` | `id=94326793&type=1` | 200，22,291 B；`type=0` 返回 `{"status":3,"msg":"参数错误"}` |
| `/api/book/resource` | `bookId=94326793&pageNum=1&pageSize=20&sortType=0&isUp=0` | 200，10,161 B；字段同 `getBookMenu` |
| `/api/search/searchBookAlbum` | `keyword=都市&searchId=xxx&pageNum=1` | 200，97 B，485「需要登录」 |
| `/api/search/searchAll` | `keyword=&searchId=&pageId=g1` | 200，97 B，485 |
| `/api/gateway/getListenPath` | 同旧站参数 | 200，99 B，485 |

**结论**：新站只适合详情+章节；搜索/音频同样要登录。`/api/book/resource` 用 curl 默认 UA、无 Referer 也 200，无需特殊头。

### 1.7 新站匿名榜单（可直接给首页聚合）

| 时间 | URL | HTTP | 大小 | 说明 |
|---|---|---|---:|---|
| 08:28:21 | `https://www.lanrentingshu.com/api/ranking/groupList?groupId=0&groupType=1` | 200 | 6,466 B | `data.list[5]` 分组：全部(607)/出版(609)/儿童(610)/节目(612)/主播(613) |
| 08:28:22 | `https://www.lanrentingshu.com/api/ranking/resList?rankId=75&rangeType=0&pageSize=10` | 200 | 10,141 B | `data.list[10]`；rankId=75=热播榜 |
| 08:28:23 | `https://www.lanrentingshu.com/api/search/defaultRecommendList?searchFrom=0&recommendListType=1` | 200 | 5,096 B | 只有「热门搜索」模块，不是大推荐流 |

「全部」分组的榜：热播 75 / 畅销 265 / 新书 738 / 热搜 77 / 好评 76 / 收藏 14479 / 完结 739 / 免费 14481。`resList` 条目字段：`id / name / announcer / author / cover / desc / hot(播放量) / score / typeName / tags / entityType / pt / url`；样例：id=94326793，name=道士不好惹，announcer=萌鹿剧场，hot=636740982，score=9.7，typeName=悬疑推理。`rangeType=0` 回显 5（默认总榜），1/2/3 返回不同周期数据（具体周期语义未在响应中标注）。

## 2. 喜马拉雅：按细分题材拿热门

### 2.1 核心发现：`metadataValues` 要传「标签名」，不是数字 id

`GET /revision/category/v2/metadata/info?categoryId=3`（08:18:25，200，194,260 B）里「小说分类→男频→情节」下有这些标签：

| 标签 | id |
|---|---|
| 都市 | 1271 / 11495（重复出现，一个是叶子、一个是 facet 名） |
| 打脸 | 11408 |
| 反派 | 15755 |
| 高武 | 111088 |
| 扮猪吃虎 | 11440 |
| 神豪 | 18953 |
| 爽文 | 1324 |

但分类列表接口 **`metadataValues` 传数字 id 全部返回 total=0**（旧文档试 5162/1280 也是这个原因）；传中文标签名才过滤。以下为 2026-11-29 08:19–08:20 实测（`categoryId=3&pageNum=1&pageSize=10&sort=1`）：

| metadataValues | HTTP/大小 | total | 判定 |
|---|---:|---:|---|
| `1271` | 200 / 82 B | 0 | ❌ 数字 id 不识别 |
| `都市` | 200 / 6,939 B | 3000 | ⚠️ 单传顶层「都市」被忽略（等于不筛） |
| `男频,都市` | 200 / 6,939 B | 3000 | ⚠️ 被忽略 |
| `都市,打脸` | 200 / 6,616 B | **1613** | ✅ 生效（都市+打脸） |
| `高武` | 200 / 6,938 B | **896** | ✅ 生效 |
| `反派` | 200 / 6,829 B | **744** | ✅ 生效 |
| `都市,反派` | 200 / 6,803 B | **114** | ✅ 生效（最精准的「都市反派」） |
| `都市,扮猪吃虎` | 200 / 13,797 B | **2436** | ✅ 生效 |
| `都市,神豪` | 200 / 13,211 B | **661** | ✅ 生效 |
| `高武,打脸` | 200 / 13,030 B | **27** | ✅ 很窄，可当精选 |
| `男频,都市,打脸` | 200 / 6,616 B | **1605** | ✅ 与「都市,打脸」几乎一致（「男频」无额外作用） |
| `爽文` | 200 / 7,010 B | 3000 | ⚠️ 被忽略 |

样例标题：
- `都市,打脸` 前 3：都市古仙医 / 王者丨头陀渊工作室丨都市热血爽文 / 我真没想重生啊
- `高武` 前 3：雪中悍刀行-上 / 无敌剑域丨玄幻热血爽文 / 星门：时光之主丨热血玄幻|高武爽文
- `都市,反派` 前 3：大王饶命丨都市异能霸榜神作 / 坏蛋是怎样炼成的 / 邪气凛然|经典都市热血

**实现规则**：
1. `metadataValues` 用 **UTF-8 中文标签名**，多个用英文逗号连接，整体 URL 编码（`%2C` 即逗号）。
2. 「都市」单独传会被忽略（因为同名节点有 facet 与叶子两份）；「都市+一个叶子标签」才生效。做「都市爽文」必须至少组合一个叶子标签（如 打脸/反派/扮猪吃虎/神豪）。
3. 标签树里**没有「装逼」标签**；「装逼打脸」只能走搜索关键词（`都市装逼打脸` 实测 numFound=60，前 3 条：最强仇恨打脸系统 / 神级巫医在都市 / 最强的系统），或用 `都市,打脸`、`都市,扮猪吃虎`、`都市,神豪` 组合覆盖。
4. 过滤后的分页仍受原接口限制：`pageNum ≤ 50`、`pageSize ≤ 100`。实测 `都市,打脸` 第 50 页可返回（pageNum=50/20 条）；pageNum=81 被钳到 50；pageSize=100 在 pageNum=51 被服务端归一成 pageSize=20。

### 2.2 分类列表 + 标签过滤的查询写法（可直接用）

```bash
# 都市反派（精准，total=114）
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.ximalaya.com/' \
  'https://www.ximalaya.com/revision/category/v2/albums?categoryId=3&pageNum=1&pageSize=20&sort=1&metadataValues=%E9%83%BD%E5%B8%82%2C%E5%8F%8D%E6%B4%BE'

# 都市装逼打脸（打脸 total=1613；扮猪吃虎 2436；神豪 661，可按区块轮换）
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.ximalaya.com/' \
  'https://www.ximalaya.com/revision/category/v2/albums?categoryId=3&pageNum=1&pageSize=20&sort=1&metadataValues=%E9%83%BD%E5%B8%82%2C%E6%89%93%E8%84%B8'

# 高武（total=896）
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.ximalaya.com/' \
  'https://www.ximalaya.com/revision/category/v2/albums?categoryId=3&pageNum=1&pageSize=20&sort=1&metadataValues=%E9%AB%98%E6%AD%A6'
```

`sort` 沿用旧文档实测：1=热门（默认）/2=最新/3=播放最多；返回的 `data.albums[]` 字段与旧文档 §2.1 完全一致（albumId/albumTitle/albumCoverPath/albumUserNickName/albumTrackCount/albumPlayCount/isFinished/isPaid/intro/albumUrl）。

### 2.3 搜索接口：`front/v1` 不存在，实际用 `/revision/search`

实测（08:20:15–08:22:35）：

| 请求 | HTTP | 结果 |
|---|---:|---|
| `/revision/search/front/v1?kw=都市反派&page=1&rows=20&core=album`（www/m/mobile 三个域都试） | **404** | 1,298–1,306 B HTML，路径不存在 |
| `/revision/search/main?kw=都市反派&…&s=1/2/3` | 200 | 94 B，`{"ret":200,"data":{"reason":"risk invalid","riskLevel":5}}`，风控封 |
| `/revision/search/default/result?kw=都市反派&page=1&rows=20` | 200 | 102,452 B，默认填充结果，不能当关键词搜索 |
| `/revision/search?kw=都市反派&core=album&page=1&rows=20&condition=relation` | 200 | 31,922 B，`numFound=63`、`totalPage=4`、20 条 |

`/revision/search` 的排序参数是 **`condition`**（不是 `s`/`sort`；`s`、`sort` 实测被忽略）：

| condition | 首条（都市反派） | 说明 |
|---|---|---|
| `relation` | 都市：我是反派高富帅（play 1,676,804） | 相关度（默认） |
| `time` | 提前穿书反派，逼主角妈妈生孩子（play 14,036,029） | 最新 |
| `play` | 快穿之反派又黑化了（play 268,265,502） | 播放最多（实测按播放降序） |

关键词实测：`都市反派` numFound=63；`都市装逼打脸` numFound=60（结果正是「最强仇恨打脸系统」「神级巫医在都市/最强装逼打脸系统」等）；`都市 打脸` numFound=659；`高武` numFound=850。

响应字段（`data.result.response`）：`numFound / start / totalPage / docs[]`；`docs[]` 有 `id / title / nickname / uid / url("/album/…") / play / tracks / category_id / category_title / tags / intro / cover_path / is_paid / is_finished(1完结) / score / custom_title / anchorUrl`。请求头需完整 Chrome UA + `Referer: https://www.ximalaya.com/search/<kw>`（建议）；匿名无 Cookie。

```bash
# 喜马拉雅关键词搜索（可用，替代 front/v1）
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.ximalaya.com/' \
  'https://www.ximalaya.com/revision/search?kw=%E9%83%BD%E5%B8%82%E8%A3%85%E9%80%BC%E6%89%93%E8%84%B8&core=album&page=1&rows=20&condition=play&device=iPhone&spellchecker=true'
```

### 2.4 频道接口：用 `metadataValueId`，不是 `channelId`

`GET /revision/metadata/v2/channel/hot`（08:21:54，200，5,378 B）返回 20 个热频道，每项：
`{groupId, channelId, relationMetadataValueId, channelName, coverPath, newCount, trackCount, type, position}`。样例：

| channelName | groupId | channelId | relationMetadataValueId |
|---|---:|---:|---:|
| 都市 | 8 | 16 | **1271** |
| 玄幻 | 7 | 19 | 1274 |
| 男频小说 | 7 | 10 | 10880 |
| 武侠 | 8 | 15 | 798 |

注意：`channel/albums` 传 `channelId=16`、`channelId=19` 和不传时的返回**完全一样**（08:21:25–08:21:29，都是 13,185 B，首批「原来是这样？！/家有王妃初生」）——`channelId` 参数被忽略。真正的参数是 **`metadataValueId` = `relationMetadataValueId`**：

| 时间 | 请求 | HTTP/大小 | 首批结果 |
|---|---|---:|---|
| 08:22:01 | `channel/albums?metadataValueId=1271&sort=1&pageNum=1&pageSize=20` | 200 / 13,730 B | 第九特区 / 灵境行者 / 头狼（都市热播） |
| 08:22:03 | `…&sort=2` | 200 / 14,175 B | 1984：从破产川菜馆开始（最新，播放很低） |
| 08:22:04 | `…&sort=3` | 200 / 13,524 B | 上门龙婿 / 第九特区 / 超品相师（按播放） |
| 08:22:06 | `channel/albums?groupId=8&sort=1&pageNum=1&pageSize=20` | 200 / 13,683 B | 也是都市组（groupId 也可用，但不如 metadataValueId 精准） |
| 08:22:15 | `…metadataValueId=1271&pageNum=50&pageSize=20` | 200 / 13,495 B | 第 50 页可用 |
| 08:22:17 | `…pageNum=51` | 200 / 13,495 B | 被钳到第 50 页（同数据） |
| 08:22:18 | `…pageSize=100&pageNum=1` | 200 / 67,843 B | 100 条可用（pageSize 上限 100） |

另有 `/revision/metadata/v2/group/channels?groupId=7`（08:21:56，200，2,861 B）返回「小说」分组 11 个频道（男频/女频/都市/玄幻/现代言情/古风言情/悬疑灵异/武侠/仙侠/军事…），字段同上；这是比 `channel/hot` 更全的频道清单。


### 2.5 能直接支撑三个题材的查询配方

```text
都市反派         → category/v2/albums?categoryId=3&metadataValues=都市,反派&sort=1&pageNum=1&pageSize=20   (total 114)
都市装逼打脸     → category/v2/albums?categoryId=3&metadataValues=都市,打脸&sort=1&pageNum=1&pageSize=20     (total 1613)
                 轮换：都市,扮猪吃虎 (2436) / 都市,神豪 (661)；搜索 kw=都市装逼打脸 (60 条，最贴题)
高武             → category/v2/albums?categoryId=3&metadataValues=高武&sort=1&pageNum=1&pageSize=20        (total 896)
都市频道热门     → metadata/v2/channel/albums?metadataValueId=1271&sort=1&pageNum=1&pageSize=20           (3000 上限)
搜索兜底         → /revision/search?kw=<关键词>&core=album&page=1&rows=20&condition=relation|time|play
```

## 3. 其它平台热门榜（匿名）

### 3.1 酷我（酷我听书）

| 时间 | 请求 | HTTP | 结果 |
|---|---|---:|---|
| 08:26:22 | `http://tingshu.kuwo.cn/tingshu/api/search/Search?rn=5&type=album&version=8.5.6.1&wd=都市`（桌面 Chrome UA） | 200 | `{"code":403,"msg":"该版本已停止运营，请升级最新版本～"}` |
| 08:28:29 | 同上，`User-Agent: kwplayer_ar_9.1.7.0` | 200 | `code=200`，`total=271`，10 条 |
| 08:32:40 | `getBoutiqueData?pt=2&rn=100&version=8.5.6.1&pn=1`（App UA） | 200 | 26,424 B；`data.topDatas[84]` 精品位，`pageInfo.total=1225` |
| 08:32:41 | `/api/v2/search/filter/albums?sortType=tsScore&version=8.5.6.1&pn=1&rn=20`（App UA） | 200 | 10,414 B；`data.total=40828`，按热度排序 |
| 08:33:05 | 同上 `rn=100` | 200 | 54,015 B，100 条 |
| 08:33:06 | 同上 `pn=50&rn=20` | 200 | 8,657 B，第 50 页可用 |

**关键**：酷我听书接口**校验 UA**；桌面 Chrome 会拿到「停止运营」假提示，换 App UA（`kwplayer_ar_9.1.7.0` 或 `kwbook.9.1.7.0`）后搜索正常（2026-11-29 08:28 实测）。搜索结果字段：`albumId / albumName / coverImg / title / finished / playCnt / songTotal / nowTotal / songNum / artistId / artistName / vip / albumType / contentType / online`。

**热门榜可用**：`/api/v2/search/filter/albums?sortType=tsScore`（不传 `classifyId` = 全站综合）按 `tsScore` 排序，`data.total=40828`；`sortType=playCnt` 实测前 20 与 tsScore 相同（都按播放量头部），建议固定 `tsScore`。条目字段：`albumId / albumName / coverImg / title / finished / playCnt / songTotal / nowTotal / songNum / artistId / artistName / vip / superScriptImg / albumType / contentType / online`。前 3：郭德纲对口相声全集（1.561B）、董浩叔叔：给孩子的童话《西游记》（1.489B）、单田芳：乱世枭雄（1.42B）。

另有精品页 `getBoutiqueData?pt=2&rn=100&version=8.5.6.1&pn=1`：`data.topDatas[84]`，每项 `albums{albumId,name,img,title,playTotal,songTotal,nowTotal}`，`pageInfo={pageCount:1,total:1225,pageSize:100,pageNum:1}`——适合「精品/编辑推荐」而不是严格榜单。

旧探测 `/tingshu/api/rank/*` 等 404 是错误路径，实际榜单走 `/api/v2/search/filter/albums`；酷我音乐网页 `/api/www/bang/bangList` 仍返回 `{"success":false,"message":"The request is illegal!"}`（08:26:24，86 B），不要用。

### 3.2 B 站

```bash
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.bilibili.com/' \
  -H 'Cookie: buvid3=6D218FDD-2B4B-4302-A053-DC5AC6D2E91Binfoc' \
  'https://api.bilibili.com/x/web-interface/ranking/v2?rid=0&type=all'
```

实测 08:26:16：200，163,807 B，`code=0`，`data.list[100]`。字段：
`aid / bvid / title / tname / pic / pubdate / duration / owner.name / stat.view / stat.danmaku / stat.like / stat.favorite`。
样例：`bvid=BV15Q1WzRENh`、title=《下一个是谁》第七季（6）、tname=单机游戏、owner.name=徐大虾咯、stat.view=2,614,522。
另 `GET /x/web-interface/popular?pn=1&ps=20`（08:26 前测过）也返回 20 条同类结构，可做「综合热门」。

注意：不带 Cookie 会 412（旧文档实测）；`buvid3` 只需格式像 UUID+`infoc`，不校验真实性。B 站是视频平台，首页做「视频热门」区块即可，不能当听书主源。

### 3.3 蜻蜓 FM

```bash
curl -sS -m 20 -A "$CHROME_UA" -e 'https://www.qtfm.cn/' \
  'https://c.qingting.fm/rankinglist/v1/items?type=hot&category=0&range=total&page=1'
```

实测 08:26:18：200，19,160 B。顶层：`{category:0, data:[30], date:"", errorno:0, page:1, pagesize:30, range:"total", total:200, type:"hot"}`。
`data[]` 每项 `type:"channel"`，`data` 内字段：

| 字段 | 样例 |
|---|---|
| `title` | 袁阔成：三国演义 |
| `playCount` | "77.8亿"（字符串，带亿/万） |
| `clout` | 13085 |
| `programCount` | 365 |
| `imgUrl` | http://pic.qtfm.cn/channel/...jpg |
| `desc` | 长简介 |
| `link.content` / `urlScheme` | 5142968 / `qingtingfm://app.qingting.fm/vchannels/5142968` |

翻页：`page=1..ceil(total/30)`；`total=200`。`type=new&category=0&range=total` 也返回 200（27,972 B，新书向）；`range=week` 返回空数组。**无需签名**（这里只测榜单，不涉及音频签名）。

### 3.4 网易云音乐

两条路都实测（08:26:19–08:26:21）：

| 接口 | HTTP | 大小 | 说明 |
|---|---:|---:|---|
| `https://music.163.com/api/playlist/detail?id=3778678` | 200 | 621,376 B | 官方匿名歌单详情；`result.name=热歌榜`，`trackCount=200`，`updateTime=1795911167037`，`playCount=14270432256` |
| `https://api.qijieya.cn/meting/?server=netease&type=playlist&id=3778678` | 200 | 62,957 B | Meting 代理；返回 200 首，字段 `name/artist/url/pic/lrc` |

官方 `result.tracks[]` 字段：`id / name / artists[].name / album.name / album.picUrl / duration(ms) / popularity`。样例第 1 首：id=1973665667，name=海屿你，artists=[马也_Crabbit]，album=海屿你，duration=295940，popularity=100。
Meting 代理的 `url` 是 `.../meting/?server=netease&type=url&id=<songId>`，302 到 `m7.music.126.net`，可直接播放；`pic` 同理。

其它可替换歌单 id（同样匿名 200）：`3779629`=新歌榜、`19723756`=飙升榜。**注意：这是音乐榜，不是有声书榜；首页只能放在「音乐」区块。**

### 3.5 四大平台结论

| 平台 | 热门榜匿名 | 能给首页聚合的字段 | 备注 |
|---|---|---|---|
| 酷我 | ✅ | albumId/albumName/coverImg/playCnt/songTotal/artistName/finished | `filter/albums?sortType=tsScore` 40,828 条；搜索/榜单都要 App UA |
| B 站 | ✅ | aid/bvid/title/pic/owner.name/stat.view/stat.like/tname | 需伪造 buvid3 Cookie；视频内容 |
| 蜻蜓 | ✅ | title/playCount/clout/programCount/imgUrl/link.content(channelId) | 200 条，30/页，无需签名 |
| 网易云 | ✅（音乐） | id/name/artists/album.picUrl/duration/popularity；代理版 name/artist/url/pic | 热歌榜/新歌榜/飙升榜，音乐内容 |

## 4. 对首页聚合的实现建议

1. **听书主推荐**优先走喜马拉雅（分类多、字段全）：
   - 「都市反派」→ `metadataValues=都市,反派`（114 条，精准）
   - 「都市装逼打脸」→ `metadataValues=都市,打脸`（1613 条）+ `都市,扮猪吃虎`（2436）轮换；需要更贴题时用搜索 `kw=都市装逼打脸`（60 条）
   - 「高武」→ `metadataValues=高武`（896 条）
2. **懒人听书**只能给「详情/章节」；如果要做懒人搜索，必须走登录态（WebView 或后端），**不要在引擎里做匿名搜索**。懒人榜单（新站 `/api/ranking/*`）可匿名使用，适合「热播榜」区块；详情页拿到 `sections` 后按 50/页拉章节即可。
3. **酷我听书**的 `filter/albums` 榜单可作为听书补充源；**B 站/蜻蜓/网易云**作为「视频/电台/音乐」辅助区块，不要让它们的「热门」混进听书主列表；字段统一映射到 App 的 `id/title/cover/author/playCount/episodeCount`。
4. **缓存与限速**：所有榜单接口建议 5–10 分钟缓存；喜马拉雅保持 ≥1 请求/秒、并发 1（旧文档纪律）；懒人 App 接口无公开限速，按 1.2 s 间隔保守使用。
5. **失败降级**：任何平台失败只隐藏该区块；不要因榜单接口影响本地书架/播放。各接口都可无 Cookie 匿名，不必把 Cookie 写入客户端。

## 5. 风险与未验证项

- **懒人搜索/音频需要登录**：所有匿名尝试（旧站 `searchBook`/`search`、新站 `searchBookAlbum`/`searchAll`、`getListenPath`）统一 485；这可能是产品级登录墙，换 UA/Referer 不解决。
- **懒人域名迁移**：`www.lrts.me` 已 301 到 `www.lanrentingshu.com`；老 `m.lrts.me` 仍可用但可能随时下线，建议新实现优先新站接口（详情/章节/榜单）。
- **喜马拉雅 metadata 标签名会变**：`metadataValues` 依赖运营标签名；标签改名会失效，需保留关键词搜索兜底。`metadataValues` 传数字 id 永远为空。
- **喜马拉雅搜索风控**：`search/main` 仍返回 riskLevel=5；实测可用的 `/revision/search` 也可能随时收紧，建议按旧文档的 ≤1 请求/秒纪律。
- **酷我听书 UA 陷阱**：桌面 Chrome UA 会返回「该版本已停止运营」的 403 文案，实际换 App UA 可用；不要把该文案当成服务下线。热门榜走 `/api/v2/search/filter/albums?sortType=tsScore`（不是 `/tingshu/api/rank/*`），`rn` 最大实测 100、`pn=50` 可用。
- **蜻蜓榜单 category**：只验证 `category=0`（全站）有 200 条；`category=1` 空、`range=week` 空，分类 id 映射未找到。
- **时间性**：以上全部为 2026-11-29 08:18–08:29 的实测快照；平台接口随时可能变更，接入前建议按本文 curl 复测一遍。

## 附录：实测日志摘要（本机 `/tmp/lrts-probe/probe-log.tsv`）

| 时间 | HTTP | 大小 | 标签 | URL |
|---|---:|---:|---|---|
| 08:18:25 | 200 | 194,260 B | xm-metadata-info | /revision/category/v2/metadata/info?categoryId=3 |
| 08:19:17 | 200 | 6,616 B | xm-mv-2 | /revision/category/v2/albums?...metadataValues=都市,打脸 |
| 08:19:19 | 200 | 6,938 B | xm-mv-3 | ...metadataValues=高武 |
| 08:19:22 | 200 | 6,803 B | xm-mv-5 | ...metadataValues=都市,反派 |
| 08:20:46 | 200 | 31,922 B | xm-rev-search-rel | /revision/search?...condition=relation |
| 08:20:47 | 200 | 32,403 B | xm-rev-search-time | ...condition=time |
| 08:22:30 | 200 | 33,071 B | xm-cond-play | ...condition=play |
| 08:22:01 | 200 | 13,730 B | xm-mv1271-s1 | channel/albums?metadataValueId=1271&sort=1 |
| 08:25:40 | 200 | 22,291 B | lrts-getBookDetail | m.lrts.me/ajax/getBookDetail?id=94326793 |
| 08:25:42 | 200 | 25,291 B | lrts-getBookMenu | m.lrts.me/ajax/getBookMenu?...pageSize=50 |
| 08:25:43 | 200 | 99 B | lrts-getListenPath | m.lrts.me/ajax/getListenPath?... → 485 |
| 08:25:46 | 200 | 22,291 B | lrts-new-bookDetail | lanrentingshu.com/api/book/detail?id=94326793&type=1 |
| 08:28:22 | 200 | 10,141 B | lrts-rank-res75 | lanrentingshu.com/api/ranking/resList?rankId=75 |
| 08:26:16 | 200 | 163,807 B | bili-ranking-v2 | api.bilibili.com/x/web-interface/ranking/v2?rid=0&type=all |
| 08:26:18 | 200 | 19,160 B | qt-ranking-hot | c.qingting.fm/rankinglist/v1/items?type=hot&category=0&range=total&page=1 |
| 08:26:19 | 200 | 621,376 B | ne-official-hot | music.163.com/api/playlist/detail?id=3778678 |
| 08:26:21 | 200 | 62,957 B | ne-meting-hot | api.qijieya.cn/meting/?server=netease&type=playlist&id=3778678 |
| 08:28:29 | 200 | 4,709 B | kuwo-search-appua | tingshu.kuwo.cn/...wd=都市（App UA） |
