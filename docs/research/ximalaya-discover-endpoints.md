# 喜马拉雅匿名接口调研：发现页推荐流 / 分类页 / 海报显示

- 调研日期：2026-11-29（北京时间 00:20–00:36），全程匿名、不带任何 Cookie、不登录
- 仓库：tingshu-apple main @ 79a0e21（1.5.38）。本文件只做调研，不改代码。
- 工具：curl 8.5.0（`-s -m 15 -o 文件 -w '%{http_code} %{time_total} %{size_download}'`），相邻请求间隔 ≥ 1.1 s，脚本 `docs/research/_probe.py` 自动节流并检测停机条件
- 请求头（除特别说明）：`User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36`、`Referer: https://www.ximalaya.com/`、`Accept: application/json`
- 请求总数：**60 次对喜马拉雅/xmcdn 域**（含 3 次脚本首跑的重复请求，上限 60），**没有触发任何停机条件**（无 403/429、无 ret 999/1001、无 risk、无 isNeedLogin）。另有 10 次 curl 抓取 GitHub/jindage 等公开资料页（非喜马拉雅域，不计入）
- 样本：`docs/research/samples/<序号-名称>.json`（数组只保留前 3 个元素；`01-allCategory.json` 与 `51-suggest-zaobaoxueshifen.json` 为完整响应），响应头 `samples/_hdr/*.hdr`，逐请求日志 `samples/_requests.log`（时间、URL、状态、毫秒、字节数、content-type）
- 方法：除逐个实测外，还下载了网页端主包 `s1.xmcdn.com/yx/ximalaya-web-static/last/dist/scripts/1e1a58.js`（884 KB），grep 出网页实际调用的全部 `/revision/*` 路径与参数名，再按风险从低到高实测。网页端接口地图见附录 A

## 0. 结论速览

| 能力 | 状态 | 接口 | 一句话 |
|---|---|---|---|
| 分类树（顶层） | ✅ 可用 | `GET /revision/category/v2/allCategory` | 18 个顶层分类，只有一层（parentId 全 0，无二级分类）；2000 B，耗时未记录 |
| 分类下的专辑列表 | ✅ 可用 | `GET /revision/category/v2/albums?categoryId&pageNum&pageSize&sort` | pageSize 上限 100，**pageNum 上限 50**（超出被钳到 50），sort=1 热门 / 2 最新 / 3 播放最多 / 4、5 同 1；total 恒为 3000 |
| 专辑字段（id/标题/封面/主播/集数/播放量/完结） | ✅ | 同上 `data.albums[]` | `albumId / albumTitle / albumCoverPath(相对路径，需拼 imagev2 host) / albumUserNickName / albumTrackCount / albumPlayCount / isFinished(2=完结)` |
| 二级分类 / 标签筛选 | ⚠️ 树可取，过滤不可用 | `GET /revision/category/v2/metadata/info?categoryId=3` | 标签树完整（男频/女频 + 224/243 个标签），但 `metadataValues=` 过滤实测返回空，写法未找到 |
| 旧版分类列表 | ✅ 可用 | `GET /revision/category/queryCategoryPageAlbums?category=youshengshu&page=1&percount=20` | 字段名不同（title/coverPath/anchorName/playCount/trackCount），percount 被钳到 50，total=1,641,338（真实总数） |
| 随机深页抽样质量 | ✅ 已测 | 同 v2/albums | 有声书第 50 页中位播放 6985 万，可全区间随机；历史/有声图书第 5 页起就出现 <1 万播放，需过滤 |
| 榜单（网页版 rank v4） | ❌ 匿名不可用 | `GET /revision/rank/v4/element?rankingId=…` | 在网页 JS 的 xm-sign 名单里（需 dws 风控 SDK 产 browserId+sessionId），无签名返回 ret=400 |
| 榜单元数据（rank v4 榜单目录） | ✅ 可用 | `GET /revision/rank/v4/rankTabs?sceneId=1` | 19 个分组 × 每组若干榜（热播/完结/新品/飙升/免费/都市/玄幻…）带 rankingId，只可当目录用 |
| 榜单（rank v3 精选/热播/人气/畅销） | ⚠️ 可用但语义不稳 | `GET /revision/rank/v3/element?rankId=48&rankType=2` | 返回 6 个榜 × 各前 10 条（精选/人气/热播/飙升/畅销书/每月上新），rankId 传 1 或 2 结果相同、clusterId=-1，参数疑似被忽略 |
| 首页推荐流（网页 explore v2） | ✅ 可用 | `GET /revision/explore/v2/getRecommend` | 5 张卡 × 21–31 张专辑 + 每卡 6 个热搜词 + 10 个飙升位；但是「新品」向，前几条播放只有几万 |
| 热搜词 | ✅ 可用 | `GET /revision/search/hotWord?size=10` | `data.hots[]` 10 个词；无需登录 |
| 默认搜索页填充 | ✅ 可用（热度为 0） | `GET /revision/search/default/result` | 30 专辑 + 30 声音，`playCount` 全是 0，不能当热度用 |
| 频道（metadata v2） | ✅ 可用 | `/revision/metadata/v2/group/all`、`/channel/hot`、`/channel/albums` | 26 个分组、20 个热门频道（男频小说/女频小说/玄幻/都市…），channel/albums 不带 channelId 返回全站最新 |
| suggest 封面/主播 | ⚠️ 封面字段给的 URL 已失效 | `GET search.ximalaya.com/suggest?kw=…` | 响应里**没有主播/播放量/集数**；封面在 `imgPath`（fdfs.xmcdn.com …`_mobile_small.jpeg`）实测 **404**——这就是「没有封面」的原因；改成 imagev2 去 `_mobile_small` 即 200 |
| 封面 CDN imagev2 | ✅ 无防盗链 | `https://imagev2.xmcdn.com/<path>.jpeg` | 不带 UA/Referer 也 200；`?op_type=3&columns=240&rows=240` 被忽略（原图 1024²），**`!op_type=3&columns=240&rows=240`（感叹号）才生效** → 240×240 / 13.5 KB |
| 耗时 | — | — | 全部接口 110–540 ms，中位约 220 ms；图片 111–385 ms |

## 1. 分类树

### 1.1 请求

```
GET https://www.ximalaya.com/revision/category/v2/allCategory
HTTP 200 · 耗时未记录（脚本首跑格式串 bug，见 §7）· 2000 B · Content-Type: text/plain; charset=UTF-8
样本：samples/01-allCategory.json（完整）
```

响应骨架：`ret=200`，`data.categories[18]`，每项 `{id, name, title, categoryType, orderNum, parentId, isDisplay}`。

### 1.2 完整清单（按 orderNum）

| id | name（URL 键） | title | 层级 | parentId | orderNum | isDisplay |
|---|---|---|---|---|---|---|
| 3 | book | 有声书 | 1 | 0 | 1 | true |
| 6 | kid | 儿童 | 1 | 0 | 2 | true |
| 12 | comic | 相声评书 | 1 | 0 | 3 | true |
| 2 | music | 音乐 | 1 | 0 | 4 | true |
| 9 | culture | 历史 | 1 | 0 | 5 | true |
| 4 | entertainment | 娱乐 | 1 | 0 | 11 | true |
| 5 | train | 外语 | 1 | 0 | 13 | true |
| 13 | chair | 个人成长 | 1 | 0 | 15 | true |
| 8 | finance | 商业财经 | 1 | 0 | 17 | true |
| 15 | radioplay | 广播剧 | 1 | 0 | 24 | true |
| 1001 | audio-book | 有声图书 | 1 | 0 | 1001 | true |
| 1002 | humanities-sinology | 人文国学 | 1 | 0 | 1002 | true |
| 1005 | hotspot | 热点 | 1 | 0 | 1005 | true |
| 1006 | life | 生活 | 1 | 0 | 1006 | true |
| 1054 | 新红色频道 | 新红色频道 | 1 | 0 | 1054 | true |
| 1061 | 悬疑 | 悬疑 | 1 | 0 | 1060 | true |
| 1062 | 健康 | 健康 | 1 | 0 | 1062 | true |
| 1065 | 汽车 | 汽车 | 1 | 0 | 1065 | true |

**结论**：接口仍可用（与 2026-11-18 的记录一致，18 个顶层分类）。**只有一个层级**：`parentId` 全为 0、`categoryType` 全为 0，**没有二级分类**。1054/1061/1062/1065 四个新分类的 `name` 是中文而不是 URL 键，不能直接拼 `queryCategoryPageAlbums?category=<name>`。

与 docs/AGENTS.md §18.2 的记录对照：id=9 的 title 现在是「历史」（当时记「人文国学」）；1001 是「有声图书」（当时记「音频书」）；1002 才是「人文国学」。以本次实测为准。

### 1.3 对「有声书用户」有意义的分类

| 优先 | id | 名称 | 理由（第 1 页播放量中位数见 §3） |
|---|---|---|---|
| ★★★ | 3 | 有声书 | 网文有声剧/多人有声剧主阵地；第 1 页中位 11.8 亿、第 50 页仍 6985 万 |
| ★★★ | 1001 | 有声图书 | 出版书有声化（哈利·波特等）；第 1 页中位 4946 万 |
| ★★ | 9 | 历史 | 历史讲读；第 1 页中位 4063 万，第 5 页起有低质条目 |
| ★★ | 1002 | 人文国学 | 国学/人文讲读（本轮未单独拉数据） |
| ★★ | 12 | 相声评书 | 评书/相声，长音频场景接近（榜单里有独立「评书」榜 rankingId=100090） |
| ★ | 1061 | 悬疑 | 2024 后新增，小说向 |
| ★ | 6 | 儿童 | 儿童故事，若用户有孩子 |
| 不建议 | 2/4/5/8/13/15/1005/1006/1054/1062/1065 | 音乐/娱乐/外语/财经/成长/广播剧/热点/生活/新红色/健康/汽车 | 与「听书」关系弱 |

### 1.4 二级「分类」其实是标签树（metadata/info）

```
GET https://www.ximalaya.com/revision/category/v2/metadata/info?categoryId=3
HTTP 200 · 270 ms · 194,260 B · text/plain
样本：samples/05-cat3-metadata.json（裁剪后 3.6 KB，原 194 KB）
```

响应 `data.metadata[3]`——三个维度，id 都写成 10787，没有 parentId：

| 维度（L0） | L1 | 说明 |
|---|---|---|
| 小说分类 | 男频(5162) / 女频(5163) | L1 下各有 6 个 facet（情节/恋爱/角色/风格/背景/男频或女频，id 11505–11509 / 11511–11515 / 11486 / 11487）；男频每个 facet 224 个标签、女频 243 个。**6 个 facet 返回的是同一份标签清单**（穿越/重生/系统流/脑洞/穿书/空间…），服务端把整份标签平铺到了每个 facet 下 |
| 播讲形式 | 多人(4363) / 双人(4362) / 单人(4361) | 叶子，无下级 |
| 书籍荣誉 | — | 空 |

**过滤参数未找到可用写法**：网页 JS 的调用是 `/revision/category/v2/albums?pageNum=&pageSize=&sort=&categoryId=&metadataValues=<值>`，但 `metadataValues=5162`（男频）和 `metadataValues=1280`（穿越）都返回 `{total:0, albums:[]}`（§2.4）。按纪律不继续换参数试探。**App 分类页不要依赖二级筛选**，用「标签 + 搜索」或 §4 的榜单/频道代替。

## 2. 分类下的专辑列表

### 2.1 基本请求与字段路径

```
GET https://www.ximalaya.com/revision/category/v2/albums?categoryId=3&pageNum=1&pageSize=20&sort=1
HTTP 200 · 152 ms · 13,894 B · text/plain
样本：samples/06-cat3-sort1-p1.json
```

响应 `ret=200`，`data={currentUid:0, total:3000, pageNum, pageSize, albums[20]}`。**没有 maxPage 字段**；`total` 恒为 3000。

| 需要的字段 | JSON 路径 | 样例值 |
|---|---|---|
| 专辑 id | `data.albums[].albumId` | 77855794 |
| 标题 | `data.albums[].albumTitle` | 第九特区丨头陀渊演播丨搞笑热血都市丨伪戒丨VIP免费多人有声剧 |
| 封面 | `data.albums[].albumCoverPath` | `storages/3896-audiofreehighqps/12/3D/GKwRIRwIxztKAAWRMwJTyIC8.jpeg` ← **相对路径，无 host**，要拼 `https://imagev2.xmcdn.com/`（§6） |
| 主播名 | `data.albums[].albumUserNickName` | 头陀渊讲故事 |
| 主播 id / 主页 | `data.albums[].anchorId` / `anchorUrl` | 10778196 / /zhubo/10778196 |
| 集数 | `data.albums[].albumTrackCount` | 2813 |
| 播放量 | `data.albums[].albumPlayCount` | 4727036125 |
| 是否完结 | `data.albums[].isFinished` | 2 = 完结；1 = 连载中；0 = 未完结（新专辑） |
| 是否付费 / VIP | `data.albums[].isPaid` / `vipType` / `albumSubscript` | true / 0 / 2 |
| 简介 | `data.albums[].intro` | 今年最值得听的有声书 |
| 角标图（不是封面） | `data.albums[].subscriptInfo.url` | http://imagev2.xmcdn.com/storages/fbb1-audiofreehighqps/60/6D/GMCoOSIJzdFAAAAyewK5blj5.png |
| 网页路径 | `data.albums[].albumUrl` | /album/77855794 |
| 总数 | `data.total` | 3000（恒为 3000，不是真实总数） |
| 当前页 | `data.pageNum` / `data.pageSize` | 服务端回显，钳位后会变（§2.3） |

响应里**没有**创建/更新时间、总时长、单集时长字段。

### 2.2 sort 各取值（categoryId=3，pageNum=1，pageSize=20）

| sort | 耗时 / 大小 | 前 3 条（albumId · 播放量 · 完结） | 判定 |
|---|---|---|---|
| 1 | 152 ms / 13,894 B | 77855794 · 47.3 亿 · 完结；81519744 · 22.8 亿 · 完结；47517749 · 113.6 亿 · 完结 | **热门（默认，综合权重）**——不是按播放量排（第 3 条播放比第 1 条大） |
| 2 | 344 ms / 14,999 B | 128447172 · 30.7 万 · 未完结；127038245 · 16.7 万 · 未完结；128334086 · 17.2 万 · 未完结 | **最新**——albumId 最大（1.28 亿段）、全部未完结、播放很低 |
| 3 | 282 ms / 13,462 B | 47517749 · 113.6 亿；4756811 · 94.6 亿；32650457 · 58.3 亿 | **播放最多**——严格按播放量降序 |
| 4 | 181 ms / 13,894 B | 与 sort=1 顺序完全相同（20 条 id 一致，仅播放量计数有几十的实时差） | 等价于 1 |
| 5 | 155 ms / 13,894 B | 与 sort=1 顺序完全相同 | 等价于 1 |

样本：samples/06…10-cat3-sort*-p1.json

### 2.3 分页上限（categoryId=3，sort=1）

| 请求 | 服务端回显 pageNum / pageSize | 条数 | 结论 |
|---|---|---|---|
| pageSize=50 | 1 / 50 | 50 | 可用 |
| pageSize=100 | 1 / 100 | 100 | **pageSize 上限 = 100** |
| pageSize=200 | 1 / **100** | 100（68,275 B，与 ps100 完全一致） | 被钳到 100 |
| pageNum=150, pageSize=20 | **50** / 20 | 20（first=56877571） | 超界页被钳到 **50** |
| pageNum=151, pageSize=20 | 50 / 20 | 20（同一批） | 同上 |
| pageNum=1000, pageSize=20 | 50 / 20 | 20（同一批） | 同上——**此前文档「page=1000 正常返回」其实是被钳到第 50 页** |
| pageNum=50, pageSize=100 | 50 / 100 | 0，total=0 | 第 50 页 × 100 条 > 3000，空 |
| pageNum=51, pageSize=100 | 50 / 100 | 0 | 同上 |

样本：samples/11–15、17、18、21

**结论**：`pageNum ≤ 50`、`pageSize ≤ 100`。`total=3000` 是封顶值；pageSize=20 实际可拿 50×20=1000 张，pageSize=100 可拿 3000 张（30 页）。**随机页码必须在 [1, 50] 内，不要按 total/pageSize 算**（算出 150 页会让 2/3 的随机数落到同一个钳位页）。

### 2.4 metadataValues 过滤（未找到可用写法）

| 请求 | 结果 |
|---|---|
| `…&metadataValues=5162`（男频） | 200，`{total:0, albums:[]}`，83 B，206 ms |
| `…&metadataValues=1280`（穿越） | 200，`{total:0, albums:[]}`，83 B，204 ms |

### 2.5 旧版 queryCategoryPageAlbums（复核：仍可用）

```
GET https://www.ximalaya.com/revision/category/queryCategoryPageAlbums?category=youshengshu&calc=1&page=1&percount=20
HTTP 200 · 270 ms · 27,577 B · ret=200, msg=success
样本：samples/58-queryCategoryPageAlbums-book.json
```

`data={page:1, total:1641338, pageSize:50, albums[50], pageConfig:{}}`——percount=20 被忽略，固定返回 50 条；total 是真实总数（164 万）。字段名与 v2 不同：`albumId / title / coverPath("//imagev2.xmcdn.com/….jpeg!op_type=0&magick=webp&unlimited=0") / anchorName / uid / isPaid / isFinished / link / playCount / trackCount / vipType`。网页 JS 里它还接受 `subcategory`、`meta`、`sort=0`、`perPage=5`（未验证）。深页未验证。

## 3. 数据分布：随机深页抽出来的是什么货

口径：sort=1（热门）。第 1、5 页用 pageSize=100（100 张），第 50 页用 pageSize=20（20 张，ps100 时第 50 页为空）。「第 500 页」按 §2.3 会被钳到第 50 页，没有单独请求。

| 分类 | 页 | n | 播放量中位数 | 最小值 | 最大值 | <1 万 | <10 万 | <100 万 | ≥1000 万 | 完结 | isPaid |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 有声书(3) | 1 | 100 | **11.76 亿** | 1.12 亿 | 113.6 亿 | 0 | 0 | 0 | 100 | 89% | 98% |
| 有声书(3) | 5 | 100 | **1.87 亿** | 34.9 万 | 9.37 亿 | 0 | 0 | 1 | 99 | 78% | 95% |
| 有声书(3) | 50 | 20 | **6985 万** | 3.2 万 | 5.47 亿 | 0 | 1 | 1 | 19 | 90% | 90% |
| 历史(9) | 1 | 100 | 4063 万 | 1.7 万 | 15.7 亿 | 0 | 1 | 1 | 95 | 56% | 68% |
| 历史(9) | 5 | 100 | 624 万 | **186** | 4477 万 | 2 | 3 | 5 | 29 | 58% | 48% |
| 历史(9) | 50 | 20 | 532 万 | 62 万 | 1985 万 | 0 | 0 | 1 | 4 | 50% | 65% |
| 有声图书(1001) | 1 | 100 | 4946 万 | 7.6 万 | 12.7 亿 | 0 | 1 | 1 | 96 | 94% | 92% |
| 有声图书(1001) | 5 | 100 | 438 万 | **30** | 3802 万 | 1 | 1 | 2 | 15 | 92% | 83% |
| 有声图书(1001) | 50 | 20 | 197 万 | 71 万 | 1014 万 | 0 | 0 | 1 | 2 | 90% | 80% |

样本：samples/12（有声书 p1 ps100）、20（p5）、13（p50 ps20，由 pageNum=150 钳位得到）、22–24、28（历史）、25–27、29（有声图书）。

**解读**

1. 热门排序在**前 5 页衰减最快**：三个分类第 1→5 页中位数都掉了一个数量级（有声书 11.8 亿 → 1.9 亿，历史 4063 万 → 624 万，有声图书 4946 万 → 438 万）。
2. 第 5 页起就混进「播放量个位数～几百」的条目（历史最小 186、有声图书最小 30）——sort=1 不是纯按播放量，尾部有运营/付费位。
3. **有声书(3) 整体质量最好**：第 50 页中位数仍有 6985 万、最小 3.2 万，随机 [1,50] 抽基本不会出「没人听」的书；90% 完结、90% 是付费专辑（有免费集也有 VIP 集，isPaid=true 不等于整本付费）。
4. 历史/有声图书第 50 页中位数 532 万 / 197 万，仍可用，但要**按播放量过滤**去掉尾部。

**推荐流「翻页抽样」的具体建议**

- 页码范围 **[1, 50]**（硬上限，§2.3）；页大小拉 20（与现 App 一致）或 100（少请求、多候选，一次 68 KB）。
- 有声书(3)：全区间均匀随机即可，12 张不用过滤；若想兼顾「热」和「广」，用 `1 + floor(random² × 49)`（平方偏向前 10 页）。
- 历史(9) / 有声图书(1001) / 其它分类：随机范围收窄到 **[1, 20]**，并在客户端过滤 `albumPlayCount ≥ 10 万 && albumTrackCount ≥ 10`（第 5 页实测有 186/30 播放的条目）。
- 不够 12 张时：优先补抽同分类下一页，再换分类；**不要**对同一分类连抽同一页。
- 想加「新鲜」内容可混入 sort=2（最新）的前 3 页，但 sort=2 播放量极低（16～30 万）、全是未完结，只适合做「新书」区块，不适合主推荐流。
- 不建议 sort=3（播放最多）：与 sort=1 前 100 条高度重合，没有增量信息。
- 若想用「官方榜单」替代随机：§4.3 的 rank v3 element（6 榜 × 10 条）和 §4.4 的 explore v2（5 卡 × 21–31 条）都是匿名可用的现成池子。

## 4. 推荐 / 榜单 / 热搜

### 4.1 先说结论

- **网页版榜单（rank v4）匿名不可用**：榜单目录能拿，榜单内容要 `xm-sign`。
- **rank v3 element 匿名可用**：一次拿到 6 个榜（精选/人气/热播/飙升/畅销书/每月上新）× 各前 10 条，字段齐全（封面、主播、播放量、集数、完结标签、更新时间、卖点），是目前最像「畅销榜」的匿名接口；缺点是参数语义不清（§4.3）。
- **首页推荐流 explore v2 匿名可用**：5 张卡 × 21–31 张专辑 + 热搜词 + 飙升位，是「发现页」最现成的数据源；但它是「新品」向（rankTitle=有声书新品榜），有声书卡前 3 条播放只有 46.5 万 / 0.98 万 / 4.5 万，需要按播放量筛。
- **热搜词匿名可用**：`/revision/search/hotWord?size=10`。
- 公开资料里的「小雅 Skill」（api.ximalaya.com/xyos-api-service/api/v1/skill/execute，含热门榜单/分类推荐/首页推荐）需要 Bearer token；开放平台 open.ximalaya.com 需要 app_key——都不在匿名范围。

### 4.2 榜单目录（可用）

```
GET https://www.ximalaya.com/revision/rank/v4/rankTabs?sceneId=1
HTTP 200 · 380 ms · 10,570 B · ret=200, msg=rank
样本：samples/30-rank-v4-rankTabs.json（裁剪）
```

`data.tabLists[19]`，每个分组 `{id, name, position, sceneId, tabWraps[]}`，每个榜 `{tabId, id, name, position, rankingId}`。对有声书用户有用的榜（rankingId 供 v4 element 用，但 §4.3 说明匿名拿不到内容）：

| 分组 | 榜单 → rankingId |
|---|---|
| 全站 | 热播 100006 · 完结 100271 · 新品 100149 · 飙升 100559 · 潜力 100909 · 口碑 100150 · VIP 100297 · 新品月票 100337 · 爆款月票 100325 · 原创月票 100326 · 大师课 100490 · 主播 100907 |
| 小说 | 热播 100168 · 完结 100180 · 快更 100749 · 潜力 100910 · 新品 100157 · **免费 100224** · 新势力 100912 · 月票 100332 · 男生 100330 · 女生 100331 · 都市 100078 · 玄幻 100079 · 悬疑 100080 · 历史 100081 · 科幻 100082 · 游戏 100083 · 现言 100084 · 古言 100085 · 幻言 100086 · 悬爱 100449 |
| 有声图书 | 热播 100096 · 新品 100274 · 获奖图书 100422 · 个人成长 100154 · 出版小说 100097 · 人物传记 100098 · 历史人文 100152 · 商业财经 100153 · 健康生活 100155 |
| 相声评书 | 热门 100088 · 新品 100273 · 相声 100089 · 评书 100090 · 戏曲 100091 · 小品 100524 |
| 历史 | 热播 100104 · 新品 100277 · 免费 100359 · 中国史 100105 · 世界史 100106 · 人物传记 100107 · 历史文化 100756 · 军事纪实 100108 |
| 人文国学 | 热播 100099 · 新品 100240 · 免费 100266 · 哲学宗教 100445 · 文学 100100 · 名家讲学 100103 · 文化人物 100412 · 人文社科 100102 |
| 悬疑 | 热播 100364 · 新品 100365 · 免费 100366 · 完结 100368 · 恐怖惊悚 100369 · 刑侦推理 100370 |
| 儿童 | 热播 100092 · 新品 100283 · 完结 100351 · 潜力 100911 · 月票 100333 · 侦探冒险 100327 · 校园成长 100328 · 睡前必听 100410 · 科普百科 100329 · 少儿文学 100095 · 英语 100455 · 国学历史 100465 · 卡通动画 100599 · 儿歌童谣 100602 · 名师精选 100752 |
| 广播剧 | 热播 100136 · 新品 100282 · 完结 100346 · 言情 100138 · 悬疑 100142 |
| 其它 | 娱乐 100122 · 音乐 100111 · 个人成长 100114 · 生活 100143 · 健康 100374 · 商业财经 100127 · 外语 100118 · 热点 100131 · 播客 100753 · 影视 100456 |

### 4.3 榜单内容

**rank v4 element —— 匿名不可用**

```
GET https://www.ximalaya.com/revision/rank/v4/element?rankingId=100168&pageNum=1
HTTP 200 · 206 ms · 95 B · {"ret":400,"msg":"params can not be null, please check the request param!","isNeedLogin":false}
```

测了 rankingId=100006（全站热播）、100168（小说热播）、100096（有声图书热播）以及 pageNum=2，4 次全是同样的 ret=400（samples/40–43）。原因在网页主包里写得很清楚：`/revision/rank/v4/element` 与 `/revision/search/main`、`/revision/album/v1/getTracksList` 一起列在 `APIPATHMAP`，请求前要加 `xm-sign: "<browserId>&&<sessionId>"`，两个值由 dws 风控 SDK（dws2.0.0.js）产生。没有签名头，服务端就按参数为空处理。按纪律不绕。

**rank v3 element —— 匿名可用，但语义不清**

```
GET https://www.ximalaya.com/revision/rank/v3/element?rankId=48&rankType=2
HTTP 200 · 219 ms · 58,762 B · ret=200
样本：samples/46-rank-v3-element.json
```

响应 `data={typeId:0, clusterId:-1, currentUid:0, rankList[6]}`，每个榜 `{rankId, title, subtitle, count, ids[10], coverPath, shareUrl, albums[10], anchors[0]}`：

| 榜 | rankId | count | 前 3 条（id · 标题 · 主播 · 播放 · 更新） |
|---|---|---|---|
| 精选榜 | 291 | 93 | 57440563 · 德云社相声｜无唱段伴睡 · 德云社郭德纲相声VIP · 2.84 亿 · 2025-08；68117318 · 《哈利·波特》1-7 部精品中文有声书全集 · 哈利·波特官方账号 · 5.45 亿 · 2023-04；42840618 · 爆笑米小圈 · 米小圈 · 6.51 亿 · 2026-03 |
| 人气榜 | 292 | 91 | 68117318 哈利·波特 · 5.45 亿；50909938 中华上下五千年 · 七言 · 7959 万；71301941 道诡异仙 · 传说中的方片K · 3.70 亿 |
| 热播榜 | 294 | 98 | 47517749 大奉打更人 · 头陀渊讲故事 · 113.6 亿；55045267 夜的命名术 · 有声的紫襟 · 22.8 亿；68117318 哈利·波特 · 5.45 亿 |
| 飙升榜 | 103 | 82 | 53864979 牛津树阅读计划【标准版】 · 奇奇学 · **1.6 万 · 1 集**；34339289 喜播｜有声书主播攀登计划 · 872 万；53865420 牛津树阅读计划【旗舰版】 · 7914 · 1 集 |
| 畅销书 | 105 | 79 | 30816438 三体（全六季）精品广播剧 · 三体宇宙 · 2.83 亿；45564718 高智商犯罪 · 白夜剧场 · 4.08 亿；25340448 民国真实档案记录 · 378 万 |
| 每月上新 | 293 | 94 | 71664971 你都 1000 级了 · 有声的紫襟 · 13.8 亿；68117318 哈利·波特；71958659 死亡万花筒 · 8082Audio · 1.72 亿 |

专辑字段：`id / albumTitle / customTitle / albumUrl / cover(相对路径 storages/…) / anchorUrl / playCount / trackCount / description / tagStr("完结") / isPaid / price / categoryId / categoryCode / categoryTitle / lastUpdateTrack / lastUpdateTrackUri / vipType / anchorName / lastUptrackAtStr / rankingPositionChange / subscriptInfo / salePoint("主播粉丝2164万")`。

语义不清的地方（如实记录）：

- rankId=48 在 §4.5 的 v3 cluster 里是「热播榜·有声书」，但响应的 clusterId=-1、6 个榜是 VIP 榜那一组（§4.5 里 291/292/293/294 属于「VIP榜」cluster 25）；
- `rankType=1` 与 `rankType=2` 返回同一组榜（58,737 B vs 58,762 B，仅播放计数微差，samples/50）；
- 每个榜固定只给前 10 条（`count` 显示榜单有 79–98 条），分页参数未找到；
- 飙升榜质量差（1 集的课程专辑排第一），不要直接用。

**可用性判断**：精选榜 / 热播榜 / 畅销书 / 每月上新 这 4 个榜的 10 条都是头部专辑（大奉打更人、诡秘之主、三体、哈利·波特、道诡异仙…），适合做「热门榜」区块；人气榜、飙升榜要过滤 `trackCount ≥ 10`。

### 4.4 首页推荐流 explore v2（可用）

```
GET https://www.ximalaya.com/revision/explore/v2/getRecommend
HTTP 200 · 283 ms · 124,592 B · ret=200, msg=成功
样本：samples/33-explore-v2-getRecommend.json
```

`data.cards[5]`，每张卡 `{categoryId, title, name, albumList[], moreUrl, hotWord[], soar[], rankTitle, hotWordSearchType, subCategoryList[]}`：

| 卡 | categoryId | albumList | hotWord（6） | soar | rankTitle | moreUrl |
|---|---|---|---|---|---|---|
| 有声书 | 3 | 21 | 头陀渊 · 斗破苍穹 · 星汉灿烂 · 三体 · 牛大宝 · 周建龙 | 10 | 有声书新品榜 | /youshengshu |
| 相声评书 | 12 | 21 | 赵本山经典小品全集 · 小品 · 隋唐演义 · 杨家将 · 扒马褂 · 岳飞传 | 10 | 相声评书新品榜 | /xiangsheng |
| 儿童 | 6 | 31 | 奥特曼 · 宝宝巴士 · 小猪屏蓬 · 睡前故事 · 闹闹别闹 · 蔬菜警长 | 10 | 儿童新品榜 | /ertong |
| 头条 | 1 | 28 | 丁肇中第九次回乡日照寻根 · 76人24分大胜步行者…（新闻热词） | 10 | 头条新品榜 | /toutiao |
| 娱乐 | 4 | 28 | 高智商犯罪 · 多米解说 · 鬼故事张震 · 王蓝莓的幸福生活 … | 10 | 娱乐新品榜 | /yule |

- `albumList[]` 与 §2.1 的 v2/albums 同 schema（albumId / albumTitle / albumCoverPath / albumUserNickName / albumTrackCount / albumPlayCount / isFinished / isPaid / intro / albumUrl / subscriptInfo）。
- `soar[]`（飙升位）字段更全：`id, albumTitle, customTitle, albumUrl, cover, anchorUrl, playCount, trackCount, description, tagStr, isPaid, categoryId, categoryCode, categoryTitle, lastUpdateTrack, lastUpdateTrackUri, anchorName, lastUptrackAtStr("12小时前"), rankingPositionChange, salePoint("连载节目超一百集")`。
- **注意是「新品」向**：有声书卡 albumList 前 3 条播放 46.5 万 / 0.98 万 / 4.5 万（一触即发 / 让宝宝爱上吃饭 / 中国国家地理百科全书），与「有声书」分类的热门列表完全不同。做推荐流时要按 `albumPlayCount ≥ 100 万` 筛，筛完可能只剩几张。
- 网页 JS 对这个接口不传参数（`data:{}`），匿名直接 200。

**相关但不可用/空的 explore 接口**：

| 接口 | 结果 |
|---|---|
| `GET /revision/explore/getCategories` | ❌ HTTP 404（HTML），125 ms——已下线 |
| `GET /revision/explore/getDailyListen` | ⚠️ HTTP 200 但 `{"dailyListenCategoryList":[]}`（64 B，118 ms）——网页 JS 把请求的 Cookie 透传给上游，匿名没有数据 |
| `GET /revision/explore/getRecommendLine` | ✅ 200 · 124 ms · 3,903 B：`data.fpRecommendLines[5]`（id/title/code/url/child[6]）——首页底部导航线：有声书(youshengshu) → 文学/言情/商业/悬疑/武侠/历史小说；音乐 → 相声/评书/小品/流行/民谣/轻音乐；教育 → 英语/历史/人文/听两会/科技/外文原版；儿童 → 学前英语/科普/绘本/少儿音乐/文学/卡通；知识 → 财经/IT科技/新媒体/创业。对应网页 `https://www.ximalaya.com/youshengshu/wenxue/` 这类子频道页，可配合 §2.5 的 `queryCategoryPageAlbums?category=youshengshu&subcategory=wenxue`（未验证） |
| `/revision/explore/guessYouLike`、`/revision/explore/getUserSummaryInfo` | 未测（网页 JS 里 guessYouLike 需要用户上下文） |

### 4.5 榜单元数据 v3 / v1（可用，目录用）

```
GET https://www.ximalaya.com/revision/rank/v3/cluster → 200 · 142 ms · 20,068 B
GET https://www.ximalaya.com/revision/getRankCluster → 200 · 218 ms · 1,206 B
GET https://www.ximalaya.com/revision/rank/v1/album/getAllCategory → 200 · 167 ms · 1,777 B
GET https://www.ximalaya.com/revision/leaderboard?categoryId=3 → ❌ HTTP 404（HTML）· 110 ms
```

- v3 cluster：`data.clusterType[7]`（推荐/新品榜(14)/热播榜(12)/VIP榜(25)/…），每个下 `rankClusterCategories[] {rankClusterTypeId, rankClusterId, rankClusterTitle, categoryId, categoryCode, rankId, rankType:2, period:"每天更新"}`。热播榜·有声书 rankId=48；新品榜·有声书 rankId=71；VIP榜：精选 291 / 每月上新 293 / 人气 292 / VIP热播 294…（样本 31）。
- getRankCluster：`data.list[23] {clusterId 41–63, title, name}`，旧版榜单分类（有声书 clusterId=43，name=youshengshu）。配套的 `/revision/getRankList` 参数名在网页 JS 里不透明（`data:e`），未测。
- v1 getAllCategory：`data.rankCategoryList[22] {categoryId, title, code, rankIds[]}`，有声书 rankIds=["69","225","134","298"]。配套的 `getRankAlbum` / `getCategoryRankPage` 参数名未知，未测。
- leaderboard：网页 JS 还在调（`data:{categoryId}`），服务端已 404。

### 4.6 频道（metadata v2，可用）

```
GET https://www.ximalaya.com/revision/metadata/v2/group/all → 200 · 116 ms · 1,939 B
GET https://www.ximalaya.com/revision/metadata/v2/channel/hot → 200 · 127 ms · 5,378 B
GET https://www.ximalaya.com/revision/metadata/v2/channel/albums?sort=2&pageNum=1&pageSize=20 → 200 · 196 ms · 14,959 B
```

- group/all：`data.groups[26] {id, name, channelCount, position}`——小说(7, 11 个频道) / 儿童(11,18) / 相声小品(9,12) / 评书(10,8) / 娱乐(13,14) / 悬疑(14,5) / 人文(17,18) / 国学(18,19) / 头条(24,7) / 音乐(19,19) / 历史(16,17) / 情感(20,13) / 投资理财(26,9) / 个人提升(31,7) / 健康(22,14) / 生活(21,11) / 影视(15,5) / 商业管理(27,12) / 英语(29,18) / 少儿素养(12,15) / 科技(28,10) / 教育考试(32,12) / 体育(25,8) / 小语种(30,8) / 广播剧(8,6) / 汽车(23,6)。
- channel/hot：`data.hotChannels[20] {groupId, channelId, channelName, relationMetadataValueId, coverPath, newCount, trackCount, type, position}`——男频小说(10) / 女频小说(9) / 古风言情(14) / 悬疑灵异(107) / 对口相声(39) / 玄幻(19) / 实时快讯(228) / 段子(93) / 都市(16) / 现代言情(13) / 架空(22) / 仙侠(17) / 吐槽(96) / 奇幻(24) / 军事小说(20) / 儿童故事(54) / 刑侦犯罪(103) / 美食(204) / 民生(231) / 武侠(15)。这是「男频/女频/玄幻/都市」这类**真正能用的二级频道**（比 §1.4 的 metadataValues 靠谱）。
- channel/albums：不带 channelId 时返回全站最新（total 3000，20 条，schema 同 v2/albums）。网页 JS 用 `data:{sort:2, pageNum, pageSize, …}`，应配合 channelId；channelId 参数名未验证。

### 4.7 热搜词（可用）

```
GET https://www.ximalaya.com/revision/search/hotWord?size=10
HTTP 200 · 146 ms · 259 B · ret=200
样本：samples/49-search-hotWord.json（完整）
```

`data={hots:[10], categoryId:-1, size:10}`：植物大战僵尸 · 郭德纲单口相声 · 凡人修仙传仙界篇 · 王玥波 · 资治通鉴 · 鬼吹灯周建龙 · 罗大伦道德经 · 明朝那些事儿 · 王立群读史记 · 儿童睡前故事。网页 JS 默认 `size=5`；`/revision/search/default/result` 是「默认搜索页」填充（200 · 295 ms · 102 KB，30 专辑 + 30 声音，但 **playCount 全是 0**，不能当热度用）；`/revision/seo/hotWordAlbums` HTTP 400（网页用 get+body，参数不明）。

**风险提示**：这三个都在 search 域。之前 `/revision/search/main` 返回 riskLevel 5，本次 hotWord / default/result 匿名 200，但搜索域是喜马拉雅风控最敏感的地方，App 里建议**缓存 6–12 小时**，失败不重试。

## 5. suggest 的封面与主播

```
GET https://search.ximalaya.com/suggest?kw=%E5%9C%A8%E6%9A%B4%E9%9B%AA%E6%97%B6%E5%88%86
HTTP 200 · 157 ms · 613 B · Content-Type: text/html;charset=utf-8（正文是 JSON）
样本：samples/51-suggest-zaobaoxueshifen.json（完整）
```

完整响应：

```json
{"albumResultNum":1,"albumResultList":[{"id":77615573,"keyword":"【高甜剧场】在暴雪时分｜墨宝非宝｜吴磊&赵今麦主演影视剧原著｜边江工作室制作多人有声剧","highlightKeyword":"<em>【高甜剧场</em>】在暴雪时分｜墨宝非宝｜吴磊&赵今麦主演影视剧原著｜边江工作室制作多人有声剧","category":"有声书","imgPath":"http://fdfs.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ_mobile_small.jpeg"}],"queryResultNum":1,"queryResultList":[{"id":0,"keyword":"在暴雪时分","highlightKeyword":"<em>在暴雪时分</em>"}]}
```

| 要的字段 | 在哪 | 结论 |
|---|---|---|
| 专辑 id | `albumResultList[].id` | 77615573 |
| 标题 | `albumResultList[].keyword` / `highlightKeyword`（带 `<em>`） | App 已读 |
| 分类 | `albumResultList[].category` | 有声书 |
| 封面 | `albumResultList[].imgPath` | `http://fdfs.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ_mobile_small.jpeg`——**这个 URL 实测 404**（§5.1） |
| 主播名 | **响应里没有** | 需再打一次 album simple（§5.2） |
| 播放量 | **响应里没有** | 同上 |
| 集数 | **响应里没有** | 同上 |

### 5.1 封面 URL 实测

| URL | 结果 |
|---|---|
| `http://fdfs.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ_mobile_small.jpeg`（suggest 原样） | ❌ HTTP 404 · 205 ms · 497 B · application/xml，tencent-cos `NoSuchKey: The specified key does not exist` |
| `https://imagev2.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ.jpeg`（换 host + 去掉 `_mobile_small`） | ✅ HTTP 200 · 249 ms · 242,011 B · image/jpeg · 1024×1024 |
| 同上 + `!op_type=3&columns=240&rows=240` | ✅ HTTP 200 · 368 ms · 13,493 B · image/jpeg · 240×240 |

**这就是 App 里「官方主推」没有封面的原因**：suggest 返回的 `imgPath` 指向一个已不存在的对象。修法：把 `http://fdfs.xmcdn.com/` 换成 `https://imagev2.xmcdn.com/`，并去掉文件名末尾的 `_mobile_small`（同一个 hash），再按需加 `!op_type=3&columns=240&rows=240`。更稳的做法是直接用 album simple 返回的 `cover`（§5.2，本来就是 imagev2 的原图地址）。

### 5.2 主播 / 播放量 / 集数要从详情拿

```
GET https://www.ximalaya.com/revision/album/v1/simple?albumId=77615573
HTTP 200 · 173 ms · 9,890 B · ret=200
样本：samples/52-album-simple-77615573.json
```

`data.albumPageMainInfo`：`albumId=77615573`、`albumTitle`、`cover="//imagev2.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ.jpeg"`（协议相对，补 `https:`）、**`anchorName="边江工作室"`**、`anchorUid=100702003`、**`playCount=15120525`**、`isFinished=2`、`isPaid=true`、`vipType=2`、`subscribeCount=77077`、`createDate="2023-08-17"`、`updateDate="2024-12-30"`、`shortIntro`、`customTitle="吴磊&赵今麦主演同名影视剧原著，墨宝非宝暖心言情"`、`recommendReason="天才斯诺克球手林亦扬X九球少女殷果，边江工作室制，史泽鲲×万舒心演播+半坛醋旁白"`、`categoryId=3`、`categoryTitle`。**集数不在这个接口里**（没有 trackCount），要用曲目接口（mobwsa playlist 的 `maxPage×pageSize` 或 tracks 总数）。

**建议**：suggest 命中后 App 现在本来就会打 album simple（详情），把 `anchorName` / `playCount` 回填到那条「官方主推」卡片即可，封面用 `albumPageMainInfo.cover` 而不是 suggest 的 `imgPath`。

## 6. 封面 CDN（imagev2.xmcdn.com）

| 请求 | UA / Referer | 结果 |
|---|---|---|
| `https://imagev2.xmcdn.com/storages/3896-audiofreehighqps/12/3D/GKwRIRwIxztKAAWRMwJTyIC8.jpeg`（第九特区封面） | 带浏览器 UA + Referer | ✅ 200 · 385 ms · 364,851 B · image/jpeg · 1024×1024 · server: tencent-cos · `access-control-allow-origin: *` · `cache-control: max-age=31536000` |
| 同一 URL，**裸 curl（无 UA、无 Referer、无 Accept）** | 无 | ✅ 200 · 212 ms · 364,851 B · image/jpeg · 同一张图（md5 相同）· server: Lego Server |
| 同一 URL + `?op_type=3&columns=240&rows=240`（问号） | 带头 | ⚠️ 200 · 385 ms · 364,851 B——**与原图逐字节相同（md5 7575cb…），仍是 1024×1024，参数被忽略** |
| 同一 URL + `!op_type=0&magick=webp&unlimited=0`（感叹号，queryCategoryPageAlbums 原样格式） | 带头 | ✅ 200 · 111 ms · 146,268 B · **image/webp** · 1024×1024 |
| 在暴雪时分封面 + `!op_type=3&columns=240&rows=240`（感叹号） | 带头 | ✅ 200 · 368 ms · 13,493 B · image/jpeg · **240×240** |
| `http://fdfs.xmcdn.com/…_mobile_small.jpeg`（suggest 原样） | 带头 | ❌ 404 NoSuchKey |

结论：

1. **不需要任何特定 UA / Referer**，没有防盗链，CORS 全开。App 用系统图片加载器直接拉即可。
2. **缩略参数必须用 `!` 而不是 `?`**：`.jpeg!op_type=3&columns=240&rows=240` 返回 240×240 / 13.5 KB（原图 242 KB，省 95%）；`?op_type=3…` 被当普通 query 忽略，拿到的是原图。列表里 12 张封面如果用原图是 3–4 MB，用 240 缩略只有 0.2 MB。
3. `!op_type=0&magick=webp&unlimited=0` 转 webp（1024×1024 · 146 KB），iOS 14+ 可直接解 webp；尺寸不变，省的是格式不是分辨率。
4. 三个来源的封面路径格式不同，统一归一到 `https://imagev2.xmcdn.com/<path>.jpeg`：v2/albums 与 rank/explore 给相对路径 `storages/…jpeg`（拼 host）；album simple 给协议相对 `//imagev2.xmcdn.com/…jpeg`（补 https:）；suggest 给 `http://fdfs.xmcdn.com/…_mobile_small.jpeg`（换 host、去后缀）；queryCategoryPageAlbums 给 `//imagev2.xmcdn.com/…jpeg!op_type=0&magick=webp&unlimited=0`（补 https:，可保留）。

完整可用的封面 URL 样例：

- 原图：`https://imagev2.xmcdn.com/storages/3896-audiofreehighqps/12/3D/GKwRIRwIxztKAAWRMwJTyIC8.jpeg`（第九特区，1024×1024，365 KB）
- 缩略：`https://imagev2.xmcdn.com/storages/3896-audiofreehighqps/12/3D/GKwRIRwIxztKAAWRMwJTyIC8.jpeg!op_type=3&columns=240&rows=240`（240×240，13.5 KB）
- 原图：`https://imagev2.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ.jpeg`（在暴雪时分，1024×1024，242 KB）
- 缩略：`https://imagev2.xmcdn.com/storages/0de8-audiofreehighqps/B1/AA/GKwRIDoKzBOAAAOxWwMWP1LQ.jpeg!op_type=3&columns=240&rows=240`（240×240，13.5 KB）

## 7. 耗时（curl time_total，毫秒）

每个接口打 1 次（部分 2 次）；同一接口多次打取范围。

| 接口 | 耗时 ms | 响应大小 |
|---|---|---|
| category/v2/allCategory | 未记录（脚本首跑 bug） | 2,000 B |
| category/v2/metadata/info?categoryId=3 | 270 | 194,260 B |
| category/v2/albums（ps20，sort 1–5） | 152 / 344 / 282 / 181 / 155 | ~13.5–15 KB |
| category/v2/albums（ps50 / ps100 / ps200） | 353 / 347 / 319 | 34 KB / 68 KB / 68 KB |
| category/v2/albums（空结果） | 201–242 | 83–85 B |
| category/v2/albums（ps100，p5，三个分类） | 492 / 401 / 399 | 62–68 KB |
| category/queryCategoryPageAlbums（50 条） | 270 | 27,577 B |
| rank/v4/rankTabs | 380 | 10,570 B |
| rank/v4/element（ret 400） | 203–217 | 95 B |
| rank/v3/cluster | 142 | 20,068 B |
| rank/v3/element（6 榜 × 10） | 219 / 230 | 58.7 KB |
| getRankCluster | 218 | 1,206 B |
| rank/v1/album/getAllCategory | 167 | 1,777 B |
| explore/v2/getRecommend | 283 | 124,592 B |
| explore/getDailyListen（空） | 118 | 64 B |
| explore/getRecommendLine | 124 | 3,903 B |
| metadata/v2/group/all | 116 | 1,939 B |
| metadata/v2/channel/hot | 127 | 5,378 B |
| metadata/v2/channel/albums | 196 | 14,959 B |
| search/hotWord | 146 | 259 B |
| search/default/result | 295 | 102,452 B |
| search.ximalaya.com/suggest | 157 | 613 B |
| album/v1/simple | 173 | 9,890 B |
| imagev2 原图 365 KB / 242 KB | 385 · 212 / 249 · 335 | 365 KB / 242 KB |
| imagev2 缩略 13.5 KB / webp 146 KB | 368 / 111 | 13 KB / 146 KB |
| fdfs 404 | 205 | 497 B |
| 404/400 的死接口（leaderboard、getCategories、seo/hotWordAlbums） | 110 / 125 / 146 | ~1.2 KB HTML |

全部接口 110–540 ms，中位约 220 ms；响应体越大越慢（124 KB 的 getRecommend 283 ms，68 KB 的 ps100 列表 347–492 ms）。

## 8. 对三件事的落地建议

### 8.1 发现页推荐流

三条匿名可用的路，建议叠着用：

1. **主池：分类热门随机深页**（§2、§3）——`category/v2/albums?categoryId=<3|1001|9|1002|12>&pageNum=<1..50 随机>&pageSize=20&sort=1`；有声书全区间，其它分类 [1,20] + 过滤 `albumPlayCount ≥ 10 万`。
2. **头部区块：rank v3 榜单**（§4.3）——一次请求拿 6 榜 × 10 条，取「热播榜 / 精选榜 / 畅销书 / 每月上新」各前 10，过滤 `trackCount ≥ 10`；可缓存 6 小时（period=每天更新）。
3. **热搜词 chips：** `search/hotWord?size=10`（§4.7），缓存 6–12 小时，失败不重试；点词走现有 search front/v1。

可选：explore/v2/getRecommend（§4.4）的 `hotWord`（每卡 6 个）和 `soar`（10 个飙升位，带 lastUptrackAtStr「12 小时前」）适合做「正在更新」区块；其 albumList 是新品向，播放量低，不要整卡照搬。

### 8.2 分类页

- 一级分类用 `allCategory` 的 18 个 id；App 现有 6 个分类保留即可，可加 1002 人文国学、1061 悬疑。
- **二级筛选不要用 metadataValues**（§2.4 实测为空）；要二级就用 metadata/v2 的频道：`group/all`（26 组）→ `channel/hot`（男频小说/女频小说/玄幻/都市/悬疑灵异…）→ `channel/albums`（channelId 参数名待验证，§4.6）。或者用 §4.2 的榜单目录做「榜单 tab」（热播/完结/免费/新品）——但榜单内容要换 v3 element。
- 列表用 sort=1 默认；「最新」tab 用 sort=2；sort=3 可不做（与 1 重合）。
- 分页上限 pageNum 50 / pageSize 100（§2.3）；`DiscoverRules.randomPage(total)` 现在按 total/pageSize 算出 150 页是错的，直接钳到 50。

### 8.3 海报显示

- 封面统一拼 `https://imagev2.xmcdn.com/<path>.jpeg`；列表用 `!op_type=3&columns=240&rows=240`（13.5 KB，比原图省 95%），详情页用原图（242–365 KB）或 webp（`!op_type=0&magick=webp&unlimited=0`）。
- 不需要 UA / Referer，没有防盗链；缓存头 max-age 一年，磁盘缓存按 URL 即可。
- **suggest 的 imgPath 是死链**，改用 album simple 的 `cover` 或按 §5.1 改写。

## 附录 A：网页端接口地图（来自主包 1e1a58.js）

网页实际调用的 `/revision/*` 路径，按前缀分组（只列与发现/分类/榜单/搜索相关的；`APIPATHMAP` 标注的接口需要 `xm-sign`）：

- 分类：`category/v2/allCategory`、`category/v2/albums`（pageNum/pageSize/sort/categoryId/metadataValues）、`category/v2/metadata/info?categoryId`、`category/queryCategoryPageAlbums`（category/subcategory/meta/sort/page/perPage）、`category/allCategoryInfo`、`category/breadcrumbCategoryInfo?categoryId`、`category/detailCategoryPageInfo`、`category/queryProductCategory`（ptype/id/categoryId）
- 发现：`explore/v2/getRecommend`、`explore/getCategories`（404）、`explore/getDailyListen`、`explore/getRecommendLine`、`explore/guessYouLike`、`explore/getUserSummaryInfo`
- 榜单：`rank/v4/rankTabs?sceneId=1`、**`rank/v4/element`（xm-sign）**、`rank/v3/cluster`、`rank/v3/element`、`rank/v2/cluster`、`rank/v2/element/code`、`rank/v1/album/getAllCategory`、`rank/v1/album/getCategoryRankPage`、`rank/v1/album/getRankAlbum`、`rank/user/recommend/album`（clusterTypeId=12&count=10）、`getRankCluster`、`getRankList`、`leaderboard`（404）
- 频道：`metadata/v2/group/all`、`metadata/v2/group/channels?groupId`、`metadata/v2/group/channels/recommend/albums`、`metadata/v2/channel/hot`、`metadata/v2/channel/albums`、`metadata/v2/channel/info`、`metadata/v2/recommend/line`
- 搜索：**`search/main`（xm-sign）**、`search/hotWord?size`、`search/default/result`、`search/suggest`、`search/recommend`（kw/core/fq）、`search/category`、`search/seo`、`seo/hotWordAlbums`、`recommend/album/kw?albumId`、`seo-service/search/random/words?size=200`（内网 host，未测）
- 专题：`subject/category`、`subject/subjectIndex`、`subject/latestList`、`subject/moreSubject`、`subject/detail/<id>`、`topic/category`、`topic/latestTags`、`topic/categorySpecials`、`topic/tagSpecials`、`topic/latestSpecials`、`topic/detailSpecial`、`topic/tagsPage`
- 其它：`album/v1/simple`、**`album/v1/getTracksList`（xm-sign）**、`track/simple`、`track/trackPageInfo`、`track/preAndNext`、`track/checkIsAigc`、**`play/v1/audio`、`play/v1/show`**、`m-revision/page/track/queryRelativeTracksById`（xm-sign）、`comment/*`、`like/*`、`follow/*`、`subscription/*`、`user/basic`、`main/getCurrentUser`、`risk/verifiCodeCheck`

## 附录 B：请求清单（按序号）

| # | 名称 | 状态 | ms | 字节 | 说明 |
|---|---|---|---|---|---|
| 01 | allCategory | 200 | – | 2,000 | 分类树 |
| 02 | 首页 HTML | 200 | 267 | 24,556 | 用于找主包 |
| 03/04 | 主包 1e1a58.js / 0270b840e.js | 200 | 186/195 | 884,517 / 894,117 | 接口地图来源 |
| 05 | metadata/info?categoryId=3 | 200 | 270 | 194,260 | 标签树 |
| 06–10 | v2/albums sort 1–5 | 200 | 152–344 | ~13.5–15 KB | sort 语义 |
| 11/12/17 | pageSize 50/100/200 | 200 | 353/347/319 | 34–68 KB | 上限 100 |
| 13/14/15 | pageNum 150/151/1000 | 200 | 412/240/242 | 13,499 | 钳到 50 |
| 18/21/24/27 | 第 50/51 页 ps100 | 200 | 201–230 | 85 | 空 |
| 16/19 | metadataValues 5162/1280 | 200 | 206/204 | 83 | 空 |
| 20/23/26 | p5 ps100（3/9/1001） | 200 | 492/401/399 | 62–68 KB | 分布 |
| 22/25 | p1 ps100（9/1001） | 200 | 540/462 | 65–70 KB | 分布 |
| 28/29 | p50 ps20（9/1001） | 200 | 342/293 | 13.2 KB | 分布 |
| 30 | rank/v4/rankTabs | 200 | 380 | 10,570 | 榜单目录 |
| 31 | rank/v3/cluster | 200 | 142 | 20,068 | 榜单元数据 |
| 32 | leaderboard?categoryId=3 | 404 | 110 | 1,166 | 已下线 |
| 33 | explore/v2/getRecommend | 200 | 283 | 124,592 | 推荐流 |
| 34 | explore/getCategories | 404 | 125 | 1,163 | 已下线 |
| 35 | explore/getDailyListen | 200 | 118 | 64 | 空 |
| 36 | explore/getRecommendLine | 200 | 124 | 3,903 | 导航线 |
| 37 | metadata/v2/group/all | 200 | 116 | 1,939 | 分组 |
| 38 | metadata/v2/channel/hot | 200 | 127 | 5,378 | 热门频道 |
| 39 | metadata/v2/channel/albums | 200 | 196 | 14,959 | 全站最新 |
| 40–43 | rank/v4/element ×4 | 200(ret 400) | 203–217 | 95 | 需 xm-sign |
| 44 | getRankCluster | 200 | 218 | 1,206 | 旧版分类 |
| 45 | rank/v1/album/getAllCategory | 200 | 167 | 1,777 | 分类→rankIds |
| 46/50 | rank/v3/element rt2/rt1 | 200 | 219/230 | 58.7 KB | 6 榜 |
| 47 | seo/hotWordAlbums | 400 | 146 | 1,194 | 参数不明 |
| 48 | search/default/result | 200 | 295 | 102,452 | playCount=0 |
| 49 | search/hotWord?size=10 | 200 | 146 | 259 | 热搜词 |
| 51 | suggest 在暴雪时分 | 200 | 157 | 613 | 无主播/播放量 |
| 52 | album/v1/simple 77615573 | 200 | 173 | 9,890 | 主播/播放量 |
| 53 | fdfs …_mobile_small.jpeg | 404 | 205 | 497 | NoSuchKey |
| 54 | imagev2 ?op_type=3… | 200 | 385 | 364,851 | 参数被忽略 |
| 55 | imagev2 裸 curl | 200 | 212 | 364,851 | 无防盗链 |
| 56 | imagev2 在暴雪时分原图 | 200 | 249 | 242,011 | 1024² |
| 57 | 同上 ?op_type=3… | 200 | 335 | 242,011 | 参数被忽略 |
| 58 | queryCategoryPageAlbums | 200 | 270 | 27,577 | 旧版可用 |
| 59 | imagev2 !op_type=3…240 | 200 | 368 | 13,493 | 240×240 生效 |
| 60 | imagev2 !op_type=0&magick=webp | 200 | 111 | 146,268 | webp |

合计 60 次（01、02 各有一次脚本首跑重复，未记耗时）。
