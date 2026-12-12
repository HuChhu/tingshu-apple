# 发现页复查 C：排版与 seed 轮换（build196）

> 任务：task-90（复查用户反馈“排版空的空挤的挤，下滑不刷新”是否在 build196 解决）
> 目标：iOS 1.5.43 / CURRENT_PROJECT_VERSION=196（HEAD 43b19f8，工作区代码无未提交修改）
> 范围：HomeView、HomeSectionsModel、SectionPosterCard、Layout、DiscoverFallback
> 性质：静态复核 + ios/precheck-swift.sh；本机无 Xcode/模拟器，未做截图验收

## 0. 结论

| 检查项 | 结论 |
|---|---|
| SectionPosterCard 标题/作者固定高度 | 已加 34/14 的 minHeight，普通字号下卡片基线基本齐平；动态字体/超长标题仍是边界 |
| 总榜 seed 轮换 | 多榜会换榜顺序；单榜且书籍数 >6 会轮换起点，否则可能无可见变化 |
| 新书精选 seed 轮换 | page 1-3 + sort 1/2，实际传给 categoryAlbums，理论上有变化 |
| 猜你喜欢 seed 轮换 | 有最近/收藏/偏好关键词时有变化；无历史新用户回退固定 page=1/sort=1，刷新无变化 |
| 口味 seed 轮换 | page 1/2，实际传给 searchMany -> search page，理论上有变化 |
| displaySections 不足3本保留整块 | 防止整块消失有效，但会重新引入跨分区重复卡片 |
| 骨架屏 | 只在 sections 全空时展示；部分分区先到时无局部骨架，pendingSections 未被 HomeView 使用 |
| 刷新失败 | 全失败有 banner/空态；部分分区失败会保留旧块且不提示 |
| 底部留白 90 | 56 + 6 + 16 + 12 = 90，数值正确 |

总体：build196 修复了标题行高度不一致和整块被吞掉的大部分表面问题，但 seed 轮换不是所有场景都可见，不足3本回退会制造重复卡片，骨架/部分失败没有完整处理。

## 1. SectionPosterCard 排版

代码位置：ios/ios-shell/Views/HomeSections.swift:434-458。

- 封面：CoverImage + aspectRatio(0.72, .fit) + maxWidth infinity。
- 标题：font(.footnote)、lineLimit(2)、frame(maxWidth:.infinity, minHeight:34, alignment:.topLeading)。
- 作者：font(.caption2)、lineLimit(1)、frame(maxWidth:.infinity, minHeight:14, alignment:.topLeading)。
- 卡片外层 VStack spacing 6。

判断：普通动态字体下，同一行三张卡的标题/作者行会保持同样的最小高度，解决作者行忽高忽低。但这是 minHeight 不是 fixed height：标题两行超过 34（大字号、英文长词）时仍会撑高该卡；作者长文本虽然 lineLimit 1 但大字体会被裁切。建议在可访问性字号下实测，或改成固定高度 + minimumScaleFactor。

另一个可能造成空的空/挤的挤的点：HomeView.sectionView 对 LazyVGrid 使用 frame(maxWidth: 328)（HomeView.swift:132）。在 430pt 大屏上卡片区只有 328pt 宽，两侧留白明显，而 3 列每列约 88pt，视觉上会空；在 375pt 屏上合适。建议改为 maxWidth infinity + 左右 hPadding，或按屏幕宽度自适应 3 列。

## 2. seed 轮换逐项

### 2.1 HomeSectionsModel.reload

位置：HomeSections.swift:62-104。

    seed = max(Int64(Date().timeIntervalSince1970), seed + 1)

- 同一秒连点会增加 seed；
- home == ximalaya 时并发 4 个 slot；否则走 DiscoverFallback；
- 旧 sections 只在主页源变化时清空，下拉刷新保留旧内容（减少闪白，但部分失败时会保留旧块）。
- 结论：种子本身确实递增；问题在下游每个分区是否使用 seed。

### 2.2 总榜 loadRankSection

位置：HomeSections.swift:201-226。

- discoverRanks() 取全部榜（引擎缓存 10 分钟）。
- start = seed % ranks.count，轮转榜单顺序。
- 只有一个榜且 books.count > 6 时，off = seed % books.count 轮换书籍起点。
- 取前 6 本，按 bookKey 去重。

结论：
- 多榜：会换榜的顺序，但前 6 本可能仍来自同一榜，取决于榜单 books 重合；不是保证每张卡都变。
- 单榜且书籍 >6：会变化；单榜且 <=6：完全不变。
- discoverRanks 有 10 分钟缓存，但轮转在 Swift 侧做，缓存不影响轮换。

### 2.3 新书精选 loadNewBooks

位置：HomeSections.swift:231-245。

- page = Int(seed % 3) + 1（1-3）
- sort = seed % 2 == 0 ? 1 : 2（热门/最新）
- SharedBridge.categoryAlbums(categoryId:3,page,sort) -> KMP XimalayaDiscover.albums：
  - page 被钳到 1..50；
  - sort 只认 1/2/3；
  - 请求 OpenRoutes.categoryV2Albums(categoryId,p,30,s)。
- 不足 6 本再并发补 9/1001/6/2/4，同样传 page/sort。

结论：确实调用不同 page/sort，理论上有可见变化。连续下拉 4 次会回到第 1 页，但 sort 同时交替，仍可能变化；若接口对 page 不敏感，变化会退化为 sort 交替。

### 2.4 猜你喜欢 loadGuessSection

位置：HomeSections.swift:248-287。

- 从最近 6 + 收藏 6 的标题提取 TasteKey 关键词；有历史时：
  - start = seed % sortedKeywords.count，轮换关键词起点；
  - page = seed % 3 + 1；
  - searchMany(keywords,page) -> SharedBridge.search -> KMP SearchEngine.search 的 page 参数。
- 有历史/收藏时：关键词集合和 page 都可能变化，理论上有可见变化。
- 无历史/无收藏（冷启动新用户）：keywords 空 -> searchMany([]) 返回空；fallback 依次：
  - RecommendPrefs.orderedSelected.first -> search page 1（不看 seed）
  - 仍为空 -> categoryAlbums(categoryId:3, page:1, sort:1)（固定 page/sort）
  - 所以新用户下拉刷新，猜你喜欢可能完全不变。
- 有偏好标签但没有搜索命中时，fallback 也是固定 page1/sort1。
- 结论：猜你喜欢不是所有场景都随 seed 轮换；需要修 fallback 的 page/关键词选择。

### 2.5 口味 loadTasteSections

位置：HomeSections.swift:291-322。

- page = 1 + seed % 2。
- 有偏好：selected.prefix(3) 作为关键词，searchMany(page)。
- 无偏好：默认男频/女频的固定关键词组，searchMany(page)。
- 结论：有搜索命中时 page 1/2 交替，理论上有变化；若搜索接口忽略 page 或结果不足，可能无变化。没有按 seed 轮换标签顺序，变化幅度小于猜你喜欢。

## 3. displaySections 不足3本保留整块

位置：HomeView.swift:150-164。

    let books = section.books.filter { seen.insert(HomeBookKey.of($0)).inserted }
    let chosen = books.count >= 3 ? books : section.books
    if !chosen.isEmpty { out.append(...) }

- 效果：某块去重后为 0/1/2 本时，改用该块原始列表，因此块被吞掉确实被防止。
- 副作用：原始列表包含前面已展示的书；这些书会再次出现在本块。例：
  - 总榜 A B C D E F；新书精选只有 A B（都已在总榜）-> 新书精选仍显示 A B；
  - 新书精选 A B C 但全部在总榜 -> 新书精选显示 A B C。
- seen 已把 books 插入，后续块仍按去重；重复只发生在“本块与前面块”，不会无限扩散到后面。
- 结论：确实引入跨分区重复。这是为了不丢分区的产品取舍，不能同时满足每块都在和没有任何重复。建议：
  - 若用户更在意不重复：允许该块只显示 1-2 本（或换小卡布局），不要回退全量；
  - 若用户更在意每块完整：保留回退，但给重复卡片加同榜/相关标签或降低视觉权重；
  - 至少在 QA 里明确同一本书可出现在两个分区是预期行为，不要当 bug 报。
- 额外问题：HomeBookKey.of 只用 albumId，不带 sourceId；如果首页混入不同源的相同 albumId，会误判同一本。当前首页 ximalaya 单源时不会触发，但建议 key 改为 sourceId + albumId。

## 4. 骨架屏、刷新失败、底部留白

### 4.1 骨架

- HomeView.swift:33-38 只有 model.sections.isEmpty && model.loading 才显示 skeleton。
- HomeSectionsModel.pendingSections 在 reload 时设为 4（ximalaya）或 1，每个 slot 完成减 1；但 HomeView 没有读取 pendingSections 的地方（grep 仅 HomeSections 内部）。
- 结果：第一个分区先返回后 sections 非空，骨架全部消失；其余 3 个分区还没回来时，页面只显示一个分区，下面空白。这与注释“已有部分区块时由 pendingSections 补在后面”不符。
- 建议：HomeView 在 sections 非空但 pendingSections > 0 时，按已加载的 section id 补 1-3 个 skeleton；或按 slot 状态显示占位。

### 4.2 刷新失败

- 全失败：sections 为空且 hadSections false -> errorText；有旧 sections -> refreshFailed banner。
- 部分失败：anyApplied=true（至少一块成功），不设 refreshFailed；旧 sections 中失败的块保留旧内容，用户看不到这一块刷新失败。如果某块旧内容过期，会误以为刷新成功。
- 建议：记录 failedSlots，banner 写部分分区刷新失败（总榜/新书…），或至少 CrashLog + 小提示。

### 4.3 底部留白

HomeView.swift:48：Layout.miniBarHeight 56 + Layout.miniBarGap 6 + Layout.dockBaseline 16 + 12 = 90。
- 数值正确，注释与实际一致。
- 但只在 HomeView/BrowseView/AlbumView/RankBoardView 各自加一次；如果外层已由 TabView safeAreaInset 抬高，再加 90 可能重复（Layout 注释也警告过不能重复让位）。需真机验证最后一行不被迷你条遮、也不出现过多空白。

## 5. 验证记录

- ios/precheck-swift.sh：PASS（仅 WebViewSniffer 括号计数 WARN，与本页无关）。
- git status：代码工作区 clean；HEAD 43b19f8（build196），CURRENT_PROJECT_VERSION=196，MARKETING_VERSION=1.5.43。
- 本机无 Xcode/macOS，未运行 xcodebuild 或模拟器；没有 build196 截图/真机录屏，因此“可见变化”只能从代码路径判断，不能证明实际 UI。

## 6. 建议优先级

| 优先级 | 问题 | 建议 |
|---|---|---|
| P1 | 猜你喜欢无历史时 fallback 忽略 seed | fallback 用 seed 选分类/page/sort，至少让新用户下拉有变化 |
| P1 | displaySections 不足3本回退制造重复 | 明确产品取舍；推荐保留块但只显示 unique 1-2 本，或给重复卡轻量标识 |
| P2 | pendingSections 未用于骨架 | 部分分区加载时补 skeleton，避免空一块 |
| P2 | 部分分区失败不提示 | 记录 failed slot，banner 显示部分失败 |
| P2 | 固定 maxWidth 328 在大屏偏窄 | 改自适应宽度或大屏 4 列 |
| P3 | minHeight 34/14 在动态字体下不固定 | 可访问性字号实测/固定高度+缩放 |
| P3 | HomeBookKey 缺 sourceId | 改成 sourceId+albumId，防跨源误去重 |

## 7. 总结

build196 的正文排版比旧版更齐，但“用户反馈完全解决”还不能下结论：标题行固定高度是有效的，seed 轮换在总榜/新书/口味的大多数路径确实发出不同参数，但猜你喜欢冷启动 fallback 固定、分区骨架未使用 pendingSections、部分失败静默保留旧块，以及不足3本回退产生跨分区重复，都是剩余 QA 缺口。

---
*只读复查；未修改 HomeView/HomeSections 代码。*
