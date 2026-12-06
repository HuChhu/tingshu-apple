# 海报全链路复查：build196

> 任务：task-88（复查 A：海报全链路是否真的能出图）
> 目标版本：1.5.43 build196（HEAD 43b19f8，仅版本号改动；实际封面修复在 7c15567/6a1b2b2 build195）
> 复核时间：2026-11-30 13:10–13:45（Asia/Shanghai）
> 性质：只读静态复核；不改代码；只写 docs/optimization。
> 用户症状：搜索/首页/书架没有海报，点进详情页也加载不出来。
> 构建证据：HEAD 43b19f8 仅把 CURRENT_PROJECT_VERSION 从 195 改为 196；本地 IPA /sdcard/Download/DSH-Go/我的听书/团队-1.5.42/我的听书-unsigned-v1.5.43.ipa 的 CFBundleVersion 仍是 194；build196 尚无独立 IPA/截图。

## 0. 总判定

**build196 仍未彻底解决“海报全链路”。**

- 共享层的 XimalayaOpenSource/XimalayaDiscover 归一基本正确；
- 但 SearchRoutes.coverUrl 对“带前导斜杠的 imagev2/fdfs host 路径”仍然产出双 host；
- iOS 侧 PlayerView/BottomDock/锁屏封面绕过了 Layout.coverURL；
- AlbumView 的 detail 覆盖 card、HomeView/最近未触发 FavCoverFix、CoverImage 的 raw 变化状态未重置，仍有真实断点。

建议状态：**部分通过（PASS 4/8 层，FAIL 4 层）**；详见下表。

| 层 | 结论 | 摘要 |
|---|---|---|
| 1. XimalayaOpenSource.normalizeCover | PASS | //、http、纯路径、imagev2/fdfs host 均正确 |
| 2. XimalayaDiscover.normalizeCover | PASS | 与 OpenSource 同口径 |
| 3. SearchRoutes.IMAGE_CDN / coverUrl | FAIL | IMAGE_CDN 已改真图床；但前导斜杠 host 路径仍双 host |
| 4. AlbumNormalizer / TrackNormalizer / AlbumExtractor | WARN | 字段链不完整：缺 cover_path/coverPath；fromSearchFront 仍拼错 |
| 5. Layout.coverURL | PASS（有限） | //、中文编码、imagev2 重复前缀、缩略参数正确；fdfs 重复和 <cdn> 占位未修 |
| 6. CoverImage/CoverLoader | WARN | 内存缓存/去重/失败冷却合理；raw 变化不重置旧图，失败无自动重试 |
| 7. 标准页面入口（Album/Home/Shelf/Browse/Rank/Discover） | WARN | 都走 CoverImage；Album detail 覆盖、Home/最近回填未触发是缺口 |
| 8. 播放器/锁屏入口 | FAIL | PlayerView/BottomDock/MPNowPlaying 直接 URL(string:)，未走 Layout.coverURL |

## 1. Shared 层逐函数验证

### 1.1 XimalayaOpenSource.normalizeCover：PASS

代码 shared/src/commonMain/kotlin/com/local/audiobook/core/engine/XimalayaOpenSource.kt:358-370。

按源码分支逐项复算：

| 输入 | 输出 |
|---|---|
| 空串 | "" |
| //imagev2.xmcdn.com/storages/a.jpg | https://imagev2.xmcdn.com/storages/a.jpg |
| http://imagev2.xmcdn.com/a.jpg | http://imagev2.xmcdn.com/a.jpg |
| https://imagev2.xmcdn.com/a.jpg | https://imagev2.xmcdn.com/a.jpg |
| imagev2.xmcdn.com/storages/a.jpg | https://imagev2.xmcdn.com/storages/a.jpg |
| /imagev2.xmcdn.com/storages/a.jpg | https://imagev2.xmcdn.com/storages/a.jpg |
| fdfs.xmcdn.com/a.jpg | https://fdfs.xmcdn.com/a.jpg |
| /fdfs.xmcdn.com/a.jpg | https://fdfs.xmcdn.com/a.jpg |
| storages/a.jpg | https://imagev2.xmcdn.com/storages/a.jpg |

结论：该函数本身通过。注意 albumBook（line 172）只读 main["cover"]，没有 cover_path/albumCoverPath 回退；详情页是否空图仍取决于该字段是否为空。

### 1.2 XimalayaDiscover.normalizeCover：PASS

代码 XimalayaDiscover.kt:447-457，分支与 OpenSource 相同；albumToBook 用 albumCoverPath，rankToBook 用 cover，二者都经过该函数。

按源码复算：
- /imagev2.xmcdn.com/storages/a.jpg -> https://imagev2.xmcdn.com/storages/a.jpg
- imagev2.xmcdn.com/storages/a.jpg -> https://imagev2.xmcdn.com/storages/a.jpg
- /fdfs.xmcdn.com/a.jpg -> https://fdfs.xmcdn.com/a.jpg
- //imagev2.xmcdn.com/a.jpg -> https://imagev2.xmcdn.com/a.jpg

结论：通过。残余：albumToBook 只认 albumCoverPath，不认 cover/cover_path 等其他字段；若某个分类接口换字段，仍空。

### 1.3 SearchRoutes.IMAGE_CDN / coverUrl：FAIL

代码 SearchRoutes.kt:9-37。

IMAGE_CDN 已从旧占位 https://<cdn>/ 改成真实 https://imagev2.xmcdn.com/，这一项 PASS。

但 coverUrl 的 host 判断有顺序错误：
- 它先 trim 后直接 s.startsWith("imagev2.xmcdn.com")；
- 对于 "/imagev2.xmcdn.com/storages/a.jpg"，字符串以 "/" 开头，不命中 host 分支；
- 最后 else 走 IMAGE_CDN + trimStart('/')，拼成：
  https://imagev2.xmcdn.com/imagev2.xmcdn.com/storages/a.jpg

实测复算：
- SearchRoutes.coverUrl("/imagev2.xmcdn.com/storages/a.jpg") -> https://imagev2.xmcdn.com/imagev2.xmcdn.com/storages/a.jpg
- SearchRoutes.coverUrl("/fdfs.xmcdn.com/a.jpg") -> https://imagev2.xmcdn.com/fdfs.xmcdn.com/a.jpg
- SearchRoutes.coverUrl("imagev2.xmcdn.com/storages/a.jpg") -> 正确
- SearchRoutes.coverUrl("storages/a.jpg") -> 正确
- SearchRoutes.coverUrl("//imagev2.xmcdn.com/a.jpg") -> 正确

结论：**FAIL**。这不是“旧数据”问题，而是新请求字段若带前导斜杠就会继续坏的现网路径。

### 1.4 AlbumNormalizer：WARN

代码 AlbumNormalizer.kt:48-67。

- 封面字段：cover、coverLarge、coverMiddle、albumCover、albumCoverPath；
- 缺 cover_path、coverPath；
- 使用 SearchRoutes.coverUrl；若上游给 /imagev2...，会进入 1.3 的 FAIL。

结论：字段覆盖不全 + 依赖的 coverUrl 有缺陷。

### 1.5 TrackNormalizer：WARN

代码 TrackNormalizer.kt:88-105。

- 封面字段：cover、coverLarge、coverMiddle；
- 缺 cover_path/coverPath/albumCoverPath；
- 使用 SearchRoutes.coverUrl，同样受 1.3 影响。

结论：专辑头部若来自专辑字段尚可；单集封面若只给 cover_path 则空；不影响专辑海报主路径，但影响“每集封面”完整性。

### 1.6 AlbumExtractor.fromSearchFront：FAIL（独立实现）

代码 AlbumExtractor.kt:42-48。

- coverRaw 非空、非 //、非 http 时，无条件拼 https://imagev2.xmcdn.com/；
- 若 coverRaw 已经是 imagev2.xmcdn.com/... 或 /imagev2...，会产出双 host；
- 没有复用 SearchRoutes.coverUrl，形成第二套易漂移逻辑。

结论：FAIL（若该路径仍被搜索前端调用）；至少是明确的未统一入口。

## 2. iOS Layout.coverURL 层

代码 ios/ios-shell/Storage/Layout.swift:95-122。

| 分支 | 行为 | 结论 |
|---|---|---|
| raw 为空 | nil | PASS |
| // 开头 | 补 https: | PASS |
| 旧数据 imagev2.xmcdn.com/imagev2.xmcdn.com/ | 替换为单个 imagev2.xmcdn.com/ | PASS（只限 imagev2） |
| 中文/空格 | URLComponents 失败时 percent-encode | PASS（有 % 的只把空格换 %20） |
| 非 xmcdn host | 原样 URL，保留签名 query | PASS（避免模板/B站/蜻蜓签名被改） |
| xmcdn host | 去掉 ! 和 ? 参数，追加 !op_type=3&columns=240&rows=240 | PASS |
| fdfs.xmcdn.com/fdfs.xmcdn.com/ | 未修复 | WARN |
| https://<cdn>/... | host 为 <cdn>，不是 xmcdn，走非 xmcdn 原样返回，可能是无效 host | WARN |
| CoverImage 以外调用 | PlayerView/BottomDock/MPNowPlaying 不经过此函数 | FAIL（见第 4 节） |

## 3. CoverImage / CoverLoader 层

代码 ios/ios-shell/Views/CoverImage.swift:11-131。

通过项：
- CoverImage 使用 Color.clear 作尺寸底座，overlay 绘制，不再被大图撑破布局；
- CoverLoader 使用 NSCache 内存缓存（countLimit 800）；
- waiters 按 URL 去重，同一 URL 并发只发一次请求；
- failedAt 10 秒内不重试，避免坏图反复打；
- download 只接受 HTTP 200，按 480px 解码；URLCache 64MB/512MB 全局配置已在 App init。

问题：
1. **raw 变化不会清旧图**：CoverImage 的 @State image 在视图身份复用时不重置；.task(id: raw) 里 guard image == nil else return，因此同一 View 从旧 URL 换到新 URL 时仍显示旧图（MiniPlayerBar、复用列表行风险最大）。
2. **失败无自动重试**：failedAt 只有下一次 image() 才会检查；CoverImage 的 .task 只在 raw 变化时触发，失败后同一 raw 不会自动在 10 秒后重试，用户会一直看到占位书，除非视图重建/滚动离开。
3. **无来源 headers**：CoverLoader 只用 URLSession.shared，没有 UA/Referer；xmcdn 通常可用，但部分模板/B站封面可能需要 Referer，仍可能 403。

结论：缓存/去重/失败冷却结构合理，但 raw 变化和失败重试是实际可见缺口。

## 4. 各入口逐项验证

| 入口 | 是否走 CoverImage | 是否走 Layout.coverURL | 结论 |
|---|---|---|---|
| AlbumView | 是，AlbumView.swift:276 CoverImage(shown.coverUrl) | 是 | WARN：shown = detail ?? resolvedCard ?? card；detail.coverUrl 为空时会覆盖 card 的好封面 |
| HomeView 继续收听 | 是，HomeView.swift:175 | 是 | WARN：不调用 FavCoverFix.startIfNeeded；旧 Recent.coverUrl 空时仍空 |
| HomeSections 分区 | 是，HomeSections.swift:440 | 是 | PASS（但依赖 card.coverUrl 已在共享层归一） |
| ShelfView 收藏 | 是，ShelfView.swift:443/511 | 是 | PASS：收藏页 onAppear 调 FavCoverFix |
| ShelfView 最近 | 是，ShelfView.swift:468 | 是 | WARN：最近页没有调 FavCoverFix.startIfNeeded；旧 Recent 空封面不补 |
| MineView FavoritesPage | 是，MineView.swift:266 | 是 | PASS：onAppear 调 FavCoverFix |
| BrowseView BookRow | 是，BrowseView.swift:466 | 是 | PASS |
| RankBoardView | 是，RankBoardView.swift:23 | 是 | PASS |
| DiscoverFeed PosterCard | 是，DiscoverFeed.swift:704 | 是 | PASS |
| CategoryTiles GridPosterCard | 是，CategoryTiles.swift:155 | 是 | PASS |
| MiniPlayerBar | 是，MiniPlayerBar.swift:103 | 是 | PASS（但 CoverImage raw 变化 bug 影响换书） |
| PlayerView 主海报/背景 | 否，PlayerView.swift:131-136 / 161 | 否 | FAIL：URL(string: currentCoverUrl) 仅接受 http/https；// 或未编码中文直接 nil |
| BottomDock 唱片封面 | 否，BottomDock.swift:305-320 | 否 | FAIL：URL(string: want) 未走 Layout.coverURL |
| MPNowPlaying 锁屏封面 | 否，Player.swift:589 | 否 | FAIL：URL(string: u)，协议相对/中文/旧脏数据直接拿不到图 |

### 4.1 AlbumView 的详情覆盖问题

AlbumView.swift:54：
  shown = detail ?? resolvedCard ?? card

只要 detail 非 nil，就整个替换 card，即使 detail.coverUrl 为空。详情首屏的 header 来自 SharedBridge.card(from: first.book)，若 albumBook 的 cover 字段为空，而搜索卡 card.coverUrl 有值，页面会从有图变成占位。建议合并式取值：coverUrl 为空时回退 card/resolvedCard 的非空 cover，而不是整体替换。

### 4.2 Recent/Home 的封面回填入口

FavCoverFix 在 build195 已把 recents 纳入回填（FavCoverFix.swift:60-74、132-142），但调用点只有：
- ShelfView 收藏页 .onAppear（ShelfView.swift:100）
- MineView FavoritesPage .onAppear（MineView.swift:281）

HomeView .onAppear 只 recent = LocalStore.loadRecent()，没有 FavCoverFix.startIfNeeded；ShelfView 的 recent 页签也没有调用。所以：
- 书架上点“最近”：旧记录封面空 -> 一直空；
- 首页“继续收听”：旧记录封面空 -> 一直空；
- 只有进收藏页才会触发回填，回填后通知刷新收藏/最近，但首页可能已经离开，下次进才更新。
这是用户“首页/书架没有海报”的高概率剩余根因。

### 4.3 详情页封面空白的另一个可能

XimalayaOpenSource.albumBook（line 172）只读 main["cover"]，没有 cover_path/coverPath/albumCoverPath 回退；docToBook（搜索）有回退。若 albumSimple 的 albumPageMainInfo 使用 cover_path 或字段为空，详情页仍然空；build195 的 cover 字段兜底只加在 docToBook，不在 albumBook。这个需要真实 albumSimple fixture 验证；当前代码没有兜底则不能宣称详情页已彻底修好。

## 5. 逐层结论汇总

| 层 | 结论 | 关键证据 |
|---|---|---|
| XimalayaOpenSource.normalizeCover | PASS | 9 种输入均产出正确形式 |
| XimalayaDiscover.normalizeCover | PASS | 4 种输入均正确 |
| SearchRoutes.coverUrl | FAIL | /imagev2... /fdfs... 双 host |
| AlbumNormalizer | WARN | 缺 cover_path/coverPath；依赖坏 coverUrl |
| TrackNormalizer | WARN | 缺 cover_path；依赖坏 coverUrl |
| AlbumExtractor.fromSearchFront | FAIL | 独立拼接，未处理已带 host 的路径 |
| Layout.coverURL | PASS（有限） | //、中文、imagev2 重复、缩略参数正确；fdfs/占位未修 |
| CoverImage/CoverLoader | WARN | 缓存/去重/冷却合理；raw 变化旧图、失败不自动重试 |
| AlbumView | WARN | detail 空 cover 覆盖 card 好 cover |
| HomeView/最近 | FAIL（旧数据） | 无 FavCoverFix 触发 |
| PlayerView/BottomDock/锁屏 | FAIL | 绕过 Layout.coverURL |
| HomeSections/Browse/Rank/Discover/收藏 | PASS | 走 CoverImage + 收藏页回填 |

## 6. 修复建议（只列建议，不改代码）

P0：
1. SearchRoutes.coverUrl 先 trimStart('/') 再判断 host，或直接复用 XimalayaOpenSource 的 path 分支；补 /imagev2 和 /fdfs 用例。
2. AlbumView 的 shown 改成“非空字段合并”，至少 coverUrl 空时回退 card/resolvedCard。
3. PlayerView.coverURL、BottomDock.loadCover、Player.updateNowPlayingInfo 统一走 Layout.coverURL；不要直接 URL(string: raw)。
4. HomeView.onAppear 和 ShelfView 最近页增加 FavCoverFix.startIfNeeded()，或统一在 Home/Shelf 根视图触发。

P1：
5. AlbumNormalizer 增加 cover_path/coverPath；TrackNormalizer 增加 cover_path；AlbumExtractor.fromSearchFront 改用 SearchRoutes.coverUrl。
6. CoverImage 在 raw 变化时清空 image（onChange(of: raw) { image = nil }），并给失败后 10 秒重试一个可触发的 timer 或父视图重建策略。
7. build196 打包后补真实截图：搜索/详情/首页/书架/播放器/锁屏各一张，且用旧 Recent 空封面数据验证回填。

## 7. 最终判定

build196 的“海报全链路”目前 **不能判定为彻底解决**：
- shared 的 Ximalaya 两个 normalizeCover、SearchRoutes 的 IMAGE_CDN、Layout 的常规协议/编码/旧 imagev2 前缀、标准页 CoverImage 已修；
- 但 SearchRoutes.coverUrl 的前导斜杠 host 双拼、AlbumView detail 覆盖、Home/最近回填入口缺失、PlayerView/BottomDock/锁屏绕过 Layout，仍是可复现的断点。

建议按 P0 修完后再做一次 build197 真机回归；在此之前，发布说明只能写“部分封面路径已修”，不能写“海报全链路已修复”。
