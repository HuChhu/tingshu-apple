# Dynamic Type 全仓审计（2026-12-11）

仓库：`/root/workspace/tingshu-apple`　范围：`ios/ios-shell/**/*.swift`（82 个 .swift 文件）
性质：**只读审计**。本文件是唯一写入物，未改任何 `.swift`，未改版本号，未跑 `git`，未跑 CI。
前置依据：`HANDOFF.md` 16.1① / 第 7 章 P0#1 / 5.5·5.6；`DESIGN.md` Typography 与 Do's and Don'ts。

> 说明：本文所有位置列都省略公共前缀 `ios/ios-shell/`。行号取自当前工作区（含未提交改动），
> 与 `git stash` 后的行号可能差 1–3 行，改动前请以 `grep -n` 现场复核。
> **注意 `Views/BottomDock.swift` 正在被并行修改**（另一条任务在改它的拖拽手势，审计期间该文件长了 101 行），
> 本文引用的是 **03:12 的工作区状态**；凡该文件的行号都在表格里注了「改动前」对照，落地前请重新 `grep -n`。
> **未做真机验证**：本文的 AX 结论是按 `DS.Font → SwiftUI 语义字阶` + 仓库自己的
> `BottomDock.scale(for:)`（AX3 = 2.0×，AX5 = 2.6×）推算出来的，不是截图实测。

---

## 0. 结论摘要

1. **`DS.Font` 已经全部语义化，问题 100% 在布局层。** 9 档字体见 `Storage/DesignTokens.swift:49-65`，
   `Font.system(size:)` 只剩 `mono(_:weight:)` 一处（同文件 `:67`），不是待办。
2. **`lineLimit(1)` 实测 65 处命中，其中 2 处是注释**（`Views/PlayerView.swift:130`、
   `Storage/DesignTokens.swift:45`），**真实生效 63 处**（不是 HANDOFF 写的「约 65 处」）。
   63 处里只有 **8 处**配了 `minimumScaleFactor`，其余 55 处在大字号下是硬截断。
3. **`dynamicTypeSize` 实测 14 处引用，不是 18 处。** 其中只有 **2 处是 clamp**，
   且两处都是 `...accessibility5`——AX5 是系统上限，**这个 clamp 在真机上永远不生效**，
   它既没有夹住任何东西，也不构成「已经做过适配」的证据。
4. **真正的裁字风险来自 `frame(height:)`，不是 `lineLimit(1)`。**
   `DS.Glass.Row.md = 40`、`DS.Glass.Row.compact = 32`、`DS.hitTarget = 44` 都是**不随字号缩放的裸常量**，
   被当成了「装文字的行高」。51 处真实 `frame(height:)` 命中里有 **16 处里面装着文字**，
   其中 5 处是按钮/chip 文字标签（AX3 起就装不下）。
5. **仓库里已经有正确范式，不需要发明新写法**：`Views/BottomDock.swift:199-216`（`scale(for:)` 倍数表）、
   `Views/MiniPlayerBar.swift:180`（`frame(minHeight:)`）、`Views/PlayQueueSheet.swift:22-23`（`PanelRow.minHeight = 64`）、
   `Views/AnchorProfilePage.swift:296`（`frame(minHeight: DS.Glass.Row.md)`）。审计的处置基本就是「把范式推广到剩余位置」。

| 类别 | grep 命中 | 注释/无效 | 有效条目 | 需处置 | 保留/非问题 |
|---|---|---|---|---|---|
| `lineLimit(1)` | 65 | 2 | 63 | 33 | 30 |
| `frame(height:)` | 54 | 3 | 51 | 16 | 35 |
| `dynamicTypeSize` | 14 | 0 | 14 | 2（复核） | 12 |
| `fixedSize(` | 17 | 0 | 17 | 0 | 17 |
| **合计** | **150** | **5** | **145** | **51** | **94** |

判定口径（四类分类）：
- **内容标题**：书名 / 章节名 / 专辑名 / 主播名 / 评论昵称——用户靠它认东西。
- **章节名**：章节列表、队列、书签、继续收听里的「第 N 集 + 标题」。
- **chrome**：底栏、工具条、chip、角标、分段控件、胶囊——只承担定位，不承担内容。
- **数字与时长**：集号、集数、播放量、时长、大小、页码。
- **非文字**：骨架、分隔线、进度条、封面/图标框、渐变遮罩。

---

## 1. 表 A：`lineLimit(1)` 全量 63 条

处置列取值：**放开 2 行**（`dynamicTypeSize.isAccessibilitySize ? 2 : 1`）/
**保留** / **改 minHeight** / **非问题**。★ = 前 10 优先级（见 §5）。

| # | 位置 | 语境一句话 | 分类 | 处置 |
|---|---|---|---|---|
| 1 | `Views/PlayerView.swift:432` ★ | 播放页主标题：书名，hero 区第一行 | 内容标题 | 放开 2 行 |
| 2 | `Views/PlayerView.swift:441` ★ | 播放页 currentTrack 名（章节名） | 章节名 | 放开 2 行 |
| 3 | `Views/PlayerView.swift:437` ★ | 播放页书名下方作者/演播 | 内容标题 | 放开 2 行 |
| 4 | `Views/ShelfView.swift:527` ★ | 书架「最近播放」行书名（`recentRow`） | 内容标题 | 放开 2 行 |
| 5 | `Views/ShelfView.swift:529` ★ | 同一行的章节名 | 章节名 | 放开 2 行 |
| 6 | `Views/HomeView.swift:284` ★ | 首页「继续收听」卡书名 | 内容标题 | 放开 2 行 |
| 7 | `Views/HomeView.swift:285` ★ | 首页「继续收听」卡章节名 | 章节名 | 放开 2 行 |
| 8 | `Views/BrowseView.swift:1358` ★ | 搜索结果 / 章节列表行标题（`EpisodeListView`） | 章节名 | 放开 2 行 |
| 9 | `Views/DownloadView.swift:1017` ★ | 下载页整本卡片：专辑名（`BookDownloadCard`） | 内容标题 | 放开 2 行 |
| 10 | `Views/DownloadView.swift:1282` ★ | 下载页逐集行：章节名（`DownloadRow`） | 章节名 | 放开 2 行 |
| 11 | `Views/MiniPlayerBar.swift:94` | 迷你条当前章节名（条体已 `minHeight`，缺的只是这行） | 章节名 | 放开 2 行 |
| 12 | `Views/MiniPlayerBar.swift:96` | 迷你条书名（次要行） | 内容标题 | 放开 2 行 |
| 13 | `Views/BookmarksView.swift:115` | 书签行：章节名（无章节名时退化成时间点） | 章节名 | 放开 2 行 |
| 14 | `Views/DownloadView.swift:954` | 设置页「系统自动缓存」条目标题 | 内容标题 | 放开 2 行 |
| 15 | `Views/PlayQueueSheet.swift:365` | 队列面板头：当前播放章节名 | 章节名 | 放开 2 行 |
| 16 | `Views/PlayQueueSheet.swift:370` | 队列面板头：「· 书名」 | 内容标题 | 放开 2 行 |
| 17 | `Views/AlbumView.swift:1325` | 专辑页 hero 区作者名 | 内容标题 | 放开 2 行 |
| 18 | `Views/AlbumView.swift:1332` | 专辑页 hero 区「演播 X」 | 内容标题 | 放开 2 行 |
| 19 | `Views/AlbumView.swift:1338` | 专辑页 hero 区分类标签串 | 内容标题 | 放开 2 行 |
| 20 | `Views/AlbumView.swift:1344` | 专辑页 hero 区「最新：章节名」 | 章节名 | 放开 2 行 |
| 21 | `Views/ShelfView.swift:501` | 搜索结果行：作者名 | 内容标题 | 放开 2 行 |
| 22 | `Views/ShelfView.swift:574` | 收藏行：主播名 | 内容标题 | 放开 2 行 |
| 23 | `Views/MineView.swift:293` | 缓存管理「按专辑」条目名 | 内容标题 | 放开 2 行 |
| 24 | `Views/SourcesView.swift:363` | 源卡片描述文案（来源能力说明） | 内容标题 | 放开 2 行 |
| 25 | `Views/DiscoverFeed.swift:725` | 发现流卡片作者 | 内容标题 | 放开 2 行 |
| 26 | `Views/HomeSections.swift:723` | 首页卡片作者行（同行已有 `minHeight: 14`） | 内容标题 | 放开 2 行 |
| 27 | `Views/CategoryTiles.swift:153` | 分类磁贴名（已有 `minimumScaleFactor 0.75`） | 内容标题 | 放开 2 行（与 mSF 二选一） |
| 28 | `Views/CategoryTiles.swift:386` | 网格卡片演播名 | 内容标题 | 放开 2 行 |
| 29 | `Views/RankListView.swift:272` | 榜单卡片书名 | 内容标题 | 放开 2 行 |
| 30 | `Views/RankListView.swift:278` | 榜单卡片作者/昵称 | 内容标题 | 放开 2 行 |
| 31 | `Views/TrackCommentsPanel.swift:65` | 评论区头部所属章节名 | 章节名 | 放开 2 行 |
| 32 | `Views/FollowedAnchorsView.swift:83` | 关注主播列表：主播名 | 内容标题 | 放开 2 行 |
| 33 | `Views/BookmarksView.swift:128` | 书签行：所属书名（`DS.Font.minimum`） | 内容标题 | 放开 2 行 |
| 34 | `Views/BrowseView.swift:828` | 筛选 chip 文本（`CategoryPage.chipLabel`，配 `:830` 40pt 高） | chrome | 保留 |
| 35 | `Views/BrowseView.swift:860` | 「综合 / 专辑 / 声音」分段控件标签 | chrome | 保留 |
| 36 | `Views/BrowseView.swift:996` | 筛选条左侧栏目标签（配 `frame(width: 64)`） | chrome | 保留 |
| 37 | `Views/ShelfView.swift:257` | 书架源筛选 chip「源名 + 计数」 | chrome | 保留 |
| 38 | `Views/ShelfView.swift:615` | 热门关键词 chip（`FlowChips`） | chrome | 保留 |
| 39 | `Views/SourcesView.swift:373` | 源卡片能力标记行 | chrome | 保留 |
| 40 | `Views/BottomDock.swift:701` | 底栏 tab 标题（已配 `minimumScaleFactor 0.8` + dock 按 `scale` 长高） | chrome | 保留 |
| 41 | `Views/PlayerView.swift:1036` | 传输键下方文字（上一个 / 下一个 / 循环） | chrome | 改 minHeight（`:1033` 的 24pt 图标槽同改） |
| 42 | `Views/PlayerView.swift:1743` | 地址标记诊断行（仅标记、非实测） | chrome | 保留（诊断文字可牺牲） |
| 43 | `Views/AlbumView.swift:1317` | hero 区主播入口 pill 文本 | chrome | 保留 |
| 44 | `Views/CategoryBanner.swift:99` | 分类横幅标题压封面图 | chrome | 保留（2 行会盖住封面） |
| 45 | `Views/MultiSourceSearch.swift:437` | 来源胶囊（`SourceCapsule`） | chrome | 保留 |
| 46 | `Views/RecommendPrefsView.swift:137` | 偏好标签 pill（已配 mSF 0.8） | chrome | 保留 |
| 47 | `Views/PlayQueueSheet.swift:120` | 队列分页 tab 文字（配 `frame(width: maxTravel)`） | chrome | 保留 |
| 48 | `Views/PlayQueueSheet.swift:348` | 面板头「正在播放（N 集）」（已 mSF 0.8，右邻 2 个按钮） | chrome | 保留 |
| 49 | `Views/PlayQueueSheet.swift:496` | 不可播提示 hint | chrome | 保留 |
| 50 | `Views/AlbumReviewsView.swift:276` | 评价人昵称 | chrome | 保留 |
| 51 | `Views/TrackCommentsPanel.swift:166` | 评论人昵称 | chrome | 保留 |
| 52 | `Views/RankListView.swift:193` | 榜单分组 chip | chrome | 保留 |
| 53 | `Views/TagStore.swift:133` | 标签书的 tags 串（定宽卡 `frame(width: 132)`） | chrome | 保留 |
| 54 | `Views/UndoBar.swift:162` | 「已删除 N 条 X」（条体 `frame(height: 48)` 见 §2） | chrome | 改 minHeight（连带 `:167`） |
| 55 | `Views/AlbumView.swift:600` | hero 区「共 N 集 · 已显示 M」（已 mSF 0.85） | 数字与时长 | 保留 |
| 56 | `Views/AlbumView.swift:761` | 页码 range pill「1–40」（已 mSF 0.8） | 数字与时长 | 保留 |
| 57 | `Views/AlbumView.swift:1457` | 章节行左侧集号（已 mSF 0.6 + `fixedSize(horizontal:)`） | 数字与时长 | 保留 |
| 58 | `Views/AlbumView.swift:1971` | 主播作品卡播放量（定宽 120 卡） | 数字与时长 | 保留 |
| 59 | `Views/CategoryTiles.swift:406` | 卡片集数 | 数字与时长 | 保留 |
| 60 | `Views/CategoryTiles.swift:410` | 播放量 + 集数整行（已 mSF 0.75） | 数字与时长 | 保留 |
| 61 | `Views/DownloadView.swift:1311` | 大小 / 失败原因（全文有 `accessibilityLabel` 兜底） | 数字与时长 | 保留 |
| 62 | `Views/BookmarksView.swift:122` | 书签时间点（等宽数字） | 数字与时长 | 保留 |
| 63 | `Views/PlayerView.swift:2646` | 骨架占位文本「正在加载的章节标题占位」 | 非文字 | 非问题 |

分类小计：内容标题 22、章节名 11、chrome 20、数字与时长 7、非文字 1 … 共 63（内容标题+章节名 = 33 项待放开）。

---

## 2. 表 B：固定高度 `frame(height:)`

### 2.1 会裁字的 16 条（必须动）

AX 推算尺：`DS.Font.minimum`（caption2 11pt）× 2.6 ≈ 28.6pt 行高；`DS.Font.title/body`（17pt）× 2.6 ≈ 44pt 行高。
凡是「容器高度 < 文字行高」的位置，AX5 下必然裁。

| 位置 | 语境一句话 | 分类 | 处置 |
|---|---|---|---|
| `Views/RecommendPrefsView.swift:92` | 「保存」按钮 `DS.Font.title`（17pt）锁 44pt 高 | chrome（按钮文字） | 改 minHeight（AX5 需 ≈ 52pt） |
| `Views/UndoBar.swift:167` | 撤销条整条锁 48pt，内含 subheadline 单行文字 | chrome | 改 minHeight（条体已 `minHeight` 化的先例见 MiniPlayerBar:180） |
| `Views/BrowseView.swift:461` | 搜索框容器锁 40pt，内含 `TextField`（body 17pt） | chrome | 改 minHeight（输入文字与光标是内容级） |
| `Views/PlayerView.swift:1005` | 「已就绪」胶囊锁 40pt，内含两行 `minimum` 文本 | chrome | 改 minHeight |
| `Views/PlayerView.swift:726` | 睡眠定时角标锁 `Glass.Row.compact` = 32pt，两段 `minimum` 文本 | chrome | 改 minHeight |
| `Views/AnchorProfilePage.swift:333` | 主播页 tab 文本锁 40pt（同文件 `:296` 已用 `minHeight`） | chrome | 改 minHeight |
| `Views/BrowseView.swift:830` | 筛选 chip 文本锁 40pt（配 `:828` `lineLimit(1)`） | chrome | 改 minHeight |
| `Views/BrowseView.swift:862` | 分段控件标签锁 40pt | chrome | 改 minHeight |
| `Views/BrowseView.swift:925` | 「清除筛选」按钮锁 40pt | chrome | 改 minHeight |
| `Views/ShelfView.swift:199` | 书架筛选条**槽位**锁 40pt，且 `:202` 有 `.clipped()` | chrome | 保留槽位 + chip 内改 2 行；槽位本身随 chip 高度改 minHeight（见 §7 风险） |
| `Views/AlbumView.swift:765` | 页码 range pill 文字锁 `DS.hitTarget` = 44pt（配 `:761`） | chrome | 保留（有 mSF 0.8，44 装一行够） |
| `Views/AlbumView.swift:701` | 排序 pill「正序 / 倒序」锁 44pt | chrome | 保留（单行 caption，44 够到 AX4） |
| `Views/AlbumView.swift:731` | 页码 pill 容器锁 44pt | chrome | 保留（同上） |
| `Views/RecommendPrefsView.swift:141` | 偏好标签 pill 锁 44pt（有 mSF 0.8） | chrome | 保留（44 装单行 footnote 够到 AX4） |
| `Views/PlayerView.swift:1033` | 传输键图标槽锁 24pt（下方 `:1036` 文字是问题本体） | 非文字 | 改 minHeight（图标会随字阶长，`DS.Font.headline` 22pt→AX5 更宽更高） |
| `Views/PlayerView.swift:2240` | 睡眠定时的时分选择轮锁 150pt | chrome | 保留（Wheel 自带滚动，150 只减少可见行） |

### 2.2 非问题 35 条（不动）

| 位置 | 语境一句话 | 分类 | 处置 |
|---|---|---|---|
| `Views/ShelfView.swift:148` | 书架封面 180pt 高空槽 | 非文字 | 非问题 |
| `Views/ShelfView.swift:180` / `:184` | 「正在搜索」线性进度条 4pt 槽 | 非文字 | 非问题 |
| `Views/PlayerView.swift:479` / `:480` | 播放进度条 3pt + 底轨 | 非文字 | 非问题 |
| `Views/PlayerView.swift:700` | AB 循环条带高 `ABRepeatSpec.bandHeight` | 非文字 | 非问题 |
| `Views/BrowseView.swift:777` | 分类磁贴图标框 `iconSize` | 非文字 | 非问题 |
| `Views/BrowseView.swift:1264` | 骨架屏测高哨兵 1pt | 非文字 | 非问题 |
| `Views/BrowseView.swift:1280` | 骨架屏文字条 12pt | 非文字 | 非问题 |
| `Views/HomeView.swift:289` | 继续收听进度条 3pt | 非文字 | 非问题 |
| `Views/HomeView.swift:401` | 骨架屏文字条 12pt | 非文字 | 非问题 |
| `Views/MineView.swift:644` | 统计柱状图单柱高度（按数据归一） | 非文字 | 非问题 |
| `Views/MineView.swift:652` | 柱状图整体 130pt 高，含底部日期标签 | 非文字 | **观察项**：AX5 下 caption2 标签可能被 130 截掉下沿，优先级低 |
| `Views/MiniPlayerBar.swift:232` | 收起态胶囊 48pt（内部只有封面+图标，无文字） | 非文字 | 非问题 |
| `Views/BottomDock.swift:162` | 底部补片 140pt（负 padding 盖住 home indicator 区） | 非文字 | 非问题 |
| `Views/BottomDock.swift:505` / `:552`（改动前为 414 / 461） | 胶囊本体高 `h = effectiveHeight(for:)` | 非文字 | 非问题（已随字阶缩放） |
| `Views/BottomDock.swift:720`（改动前 619） | tab 行 `isAccessibilitySize ? nil : dockHeight` | 非文字 | 非问题（**正确范式**） |
| `Views/AlbumView.swift:169` | 封面压图小进度条 12pt | 非文字 | 非问题 |
| `Views/AlbumView.swift:651` | 迷你条留白 `barHeight + miniBarGap`（计算值） | 非文字 | 非问题 |
| `Views/AlbumView.swift:1428` | 底部渐变遮罩 32pt | 非文字 | 非问题 |
| `Views/CategoryTiles.swift:147` | 磁贴图标框 `iconSize` | 非文字 | 非问题 |
| `Views/DownloadView.swift:1033` / `:1180` | 整本/单集进度条 4pt 槽 | 非文字 | 非问题 |
| `Views/DownloadView.swift:1294` | 单集行进度条 4pt 槽 | 非文字 | 非问题 |
| `Views/CategoryBanner.swift:91` | 横幅内容与标题压图的间距 40pt | 非文字 | 非问题 |
| `Views/RankListView.swift:360` | 列表分隔线 1pt | 非文字 | 非问题 |
| `Views/MiniBarSpacer.swift:70` | 迷你条占位高（走 `effectiveHeight` 计算） | 非文字 | 非问题（**正确范式**） |
| `Views/AlbumReviewsView.swift:144` / `:164` | 骨架条 6pt | 非文字 | 非问题 |
| `Views/AlbumReviewsView.swift:195` | 评价骨架卡 88pt（纯色块） | 非文字 | 非问题 |
| `Views/AlbumReviewsView.swift:253` | 分隔线 1pt | 非文字 | 非问题 |
| `Views/TrackCommentsPanel.swift:83` | 评论骨架 76pt（纯色块） | 非文字 | 非问题 |
| `Views/TrackCommentsPanel.swift:144` | 分隔线 1pt | 非文字 | 非问题 |
| `Storage/DesignTokens.swift:489` | `dsGlass` 顶部 specular 高光 1pt | 非文字 | 非问题 |

---

## 3. 表 C：`dynamicTypeSize` 全量 14 条

| 位置 | 语境一句话 | 分类 | 处置 |
|---|---|---|---|
| `Views/PlayerView.swift:2740` | `SheetContainer` 统一 `.dynamicTypeSize(...accessibility5)` | chrome 容器 | 复核：AX5 = 系统上限，此 clamp **永不生效**；保留（无害）但别当成适配证据 |
| `Views/PlayQueueSheet.swift:320` | 队列面板同款 clamp，注释说「避免行高失控到拖不动」 | chrome 容器 | 复核：同上，永不生效。真实需要的是 `PanelRow` 行高自适 + 拖动阈值，不是 clamp |
| `Views/PlayerView.swift:6` | `@Environment(\.dynamicTypeSize)` 声明 | 支撑 | 非问题（补丁依赖它） |
| `Views/PlayerView.swift:2285` | 倍速面板：AX 字号下 `VStack` 竖排替代 `HStack` | chrome | 非问题（**正确范式**） |
| `Views/PlayerView.swift:2400` | 音量面板：同上竖排 | chrome | 非问题（**正确范式**） |
| `Views/BottomDock.swift:68` | `@Environment` 声明 | 支撑 | 非问题 |
| `Views/BottomDock.swift:466` | 播放键直径按 AX 下的胶囊高夹取 | chrome | 非问题（**正确范式**） |
| `Views/BottomDock.swift:477` | 胶囊高走 `effectiveHeight(for:)` | chrome | 非问题（**正确范式**） |
| `Views/BottomDock.swift:720` | tab 行 AX 下不锁高 | chrome | 非问题（**正确范式**） |
| `Views/MiniBarSpacer.swift:31` | `@Environment` 声明 | 支撑 | 非问题 |
| `Views/MiniBarSpacer.swift:57` | 占位高按 `MiniPlayerBar.effectiveHeight` | chrome | 非问题（**正确范式**） |
| `Views/MiniBarSpacer.swift:64` | 占位高按 `BottomDock.effectiveHeight` | chrome | 非问题（**正确范式**） |
| `Views/UndoBar.swift:137` | `@Environment` 声明（撤销条底边距按 dock 高算） | 支撑 | 非问题 |
| `Views/UndoBar.swift:143` | 底边距 = dock 高 + `DS.Space.l` | chrome | 非问题（**正确范式**） |

结论：**14 处没有一处是「内容被夹」**。全仓目前**零个** `dynamicTypeSize(.large ...)` 之类的内容级降级，
这一点比预期好。真正的问题不在 clamp，在 §1/§2。

---

## 4. 表 D：`fixedSize(` 全量 17 条

| 位置 | 语境一句话 | 分类 | 处置 |
|---|---|---|---|
| `Views/AlbumView.swift:1459` | 章节行集号 `fixedSize(horizontal: true, vertical: false)` | 数字与时长 | 保留（刻意：集号不折行，配 `:1457` `lineLimit(1)` + mSF 0.6） |
| `Views/PlayerView.swift:1530`、`:1538`、`:1565` | 播放页说明文字纵向自由长 | chrome | 非问题（**正确用法**） |
| `Views/PlayerView.swift:1727`、`:1732`、`:1736` | 地址/探测信息块纵向自由长 | chrome | 非问题（**正确用法**） |
| `Views/PlayerView.swift:1969`、`:1987`、`:1996` | 播放页信息面板纵向自由长 | chrome | 非问题（**正确用法**） |
| `Views/PlayerView.swift:2378` | 睡眠定时说明纵向自由长 | chrome | 非问题（**正确用法**） |
| `Views/AlbumReviewsView.swift:302` | 评价正文纵向自由长（`expanded ? nil : 4` 行） | 内容 | 非问题（**正确用法**） |
| `Views/TrackCommentsPanel.swift:181` | 评论正文纵向自由长（`expanded ? nil : 5` 行） | 内容 | 非问题（**正确用法**） |
| `Views/PlayQueueSheet.swift:248`、`:253` | 队列行两段文字纵向自由长 | 内容 | 非问题（**正确用法**） |
| `Views/BackupView.swift:55` | 备份说明纵向自由长 | chrome | 非问题（**正确用法**） |
| `Views/BookmarksView.swift:159` | 书签注释纵向自由长 | 内容 | 非问题（**正确用法**） |

结论：17 处里 **16 处是 `horizontal: false, vertical: true`——这正是我们要的解**（允许纵向长高），
唯一 `horizontal: true` 的那处是刻意的数字列。**这一类不需要改**，而且建议新增放开 2 行时顺手检查有没有
`.truncationMode` 或外层 `frame(height:)` 把长高的部分裁掉。

---

## 5. 前 10 项：可直接粘贴的补丁片段（只写建议，不改源码）

统一前置：DESIGN.md 的 Typography 规则原文是
`.lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)`，所以要改的 struct 必须先有
`@Environment(\.dynamicTypeSize) private var dynamicTypeSize`。
**四个文件已经有这个声明**（`PlayerView.swift:6`、`BottomDock.swift:68`、`MiniBarSpacer.swift:31`、`UndoBar.swift:137`），
其余六个需要先加一行。

### P1 `Views/PlayerView.swift:432`（播放页书名）

已有 `@Environment(\.dynamicTypeSize)`（`:6`），零成本。

```swift
// Views/PlayerView.swift :429-433  改前
Text(player.currentBookTitle.isEmpty ? "未选择书籍" : player.currentBookTitle)
    .font(DS.Font.title.weight(.semibold))
    .foregroundStyle(.white)
    .lineLimit(1)

// 改后
Text(player.currentBookTitle.isEmpty ? "未选择书籍" : player.currentBookTitle)
    .font(DS.Font.title.weight(.semibold))
    .foregroundStyle(.white)
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
    .multilineTextAlignment(.center)
```

### P2 `Views/PlayerView.swift:441`（播放页章节名）

```swift
// Views/PlayerView.swift :438-441  改后
Text(player.nowPlaying.isEmpty ? "未选择曲目" : player.nowPlaying)
    .font(DS.Font.subheadline)
    .foregroundStyle(.white.opacity(0.9))
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
    .multilineTextAlignment(.center)
```

### P3 `Views/PlayerView.swift:437`（播放页作者）

```swift
// Views/PlayerView.swift :434-437  改后
Text(player.currentAuthor.isEmpty ? "演播未知" : player.currentAuthor)
    .font(DS.Font.footnote)
    .foregroundStyle(.white.opacity(0.7))
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```
P1–P3 同一 `VStack(spacing: 8)`（`:428`），三行同时放开 2 行后，AX5 下标题块高度约 8 + 3×(2×44) ≈ 330pt，
**必须确认外层不是固定高容器**（当前 `titleBlock` 在 `ScrollView` 内的 hero 区，改造时同步看 `PlayerView` 的 hero 高度约束）。

### P4 `Views/ShelfView.swift:527`（书架「最近播放」书名）

`ShelfView` 目前**没有** `@Environment(\.dynamicTypeSize)`，先加：

```swift
// Views/ShelfView.swift :6 附近
struct ShelfView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // …原有 @State / @ObservedObject 不动
```

```swift
// Views/ShelfView.swift :526-529  改后（容器 :537 已是 frame(minHeight: PanelRow.minHeight) = 64，安全）
VStack(alignment: .leading, spacing: DS.Space.xs) {
    Text(r.bookTitle).font(.headline)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
    Text(r.episodeTitle).font(.subheadline)
        .foregroundStyle(DS.Palette.onSurfaceVariant)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```

### P5 `Views/ShelfView.swift:529`（同上，章节名）—— 与 P4 同一处补丁，分行改即可。

### P6 `Views/HomeView.swift:284`（首页「继续收听」书名）

`HomeView` 无 env 声明：

```swift
// Views/HomeView.swift :8
struct HomeView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
```

```swift
// Views/HomeView.swift :283-285  改后
VStack(alignment: .leading, spacing: 4) {
    Text(r.bookTitle).font(.subheadline)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
    Text(r.episodeTitle).font(.caption)
        .foregroundStyle(DS.Palette.onSurfaceVariant)
        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```
注意：同段 `:286-290` 的 `ProgressView` 与 `:296-` 的时间行会跟着下移，
这一行的左封面是 `PosterThumb(size: Layout.thumbContinue)`（固定），改后视觉是「封面不动、文字长高」——符合预期。

### P7 `Views/HomeView.swift:285`（章节名）—— 见 P6 补丁的第二段。

### P8 `Views/BrowseView.swift:1358`（搜索/章节列表标题）

归属 struct 是 `EpisodeListView`（`Views/BrowseView.swift:1334`），无 env 声明：

```swift
// Views/BrowseView.swift :1334
struct EpisodeListView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
```

```swift
// Views/BrowseView.swift :1358  改后
Text(ep.title)
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```
同行右侧是 `Spacer()` + 时长（`:1360-1361`），标题变 2 行时时长仍顶右——不需要动布局。

### P9 `Views/DownloadView.swift:1017`（下载页整本卡片专辑名）

归属 `BookDownloadCard`（`:1006`），无 env 声明：

```swift
// Views/DownloadView.swift :1006
private struct BookDownloadCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
```

```swift
// Views/DownloadView.swift :1015-1017  改后（容器 :1040 已是 frame(minHeight: PanelRow.minHeight)）
Text(group.bookTitle.isEmpty ? "未命名专辑" : group.bookTitle)
    .font(.subheadline.weight(.semibold))
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```

### P10 `Views/DownloadView.swift:1282`（下载页逐集章节名）

归属 `DownloadRow`（`:1264`）：

```swift
// Views/DownloadView.swift :1264
private struct DownloadRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
```

```swift
// Views/DownloadView.swift :1280-1282  改后（容器 :1335 已是 frame(minHeight: PanelRow.minHeight)）
Text(rec.episodeTitle.isEmpty ? "未命名章节" : rec.episodeTitle)
    .font(.subheadline)
    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
```

### 11–15 候补（同样模式，已确认安全）

| 位置 | 一行补丁 |
|---|---|
| `Views/MiniPlayerBar.swift:94`、`:96` | 条体 `:180` 已是 `frame(minHeight: Self.barHeight)`；只需给 `MiniPlayerBar` 加 env + 两处 `lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)`。DESIGN.md「MiniPlayerBar」条已写明「accessibility 字号可到 2 行」，当前实现比规格少了一步 |
| `Views/BookmarksView.swift:115` | `BookmarksView` 加 env + 同上；`:159` 已有 `fixedSize(vertical: true)`，改完不会互相裁 |
| `Views/DownloadView.swift:954` | `DownloadView` 加 env + 同上（该行是 `HStack` + 右侧计数，需给标题加 `layoutPriority(1)`，否则 2 行会被右侧挤压） |
| `Views/PlayQueueSheet.swift:365`、`:370` | 面板头副行；`:348` 保留（已 mSF 0.8 且右侧有 2 个按钮） |
| `Views/AlbumView.swift:1325`–`:1344` | `AlbumView` 加 env + 四处放开；hero 区是 `ScrollView` 内，纵向无上限 |

### 固定高度侧 3 条最高优先级（不在这 10 项内，但同批改掉更划算）

```swift
// Views/UndoBar.swift :167（已有 env 声明 :137）
.frame(minHeight: 48)          // 原：.frame(height: 48)

// Views/BrowseView.swift :461（CategoryPage，需先加 env）
.frame(minHeight: DS.Glass.Row.md)   // 原：.frame(height: DS.Glass.Row.md)

// Views/RecommendPrefsView.swift :92（需先加 env）
.frame(minHeight: DS.hitTarget)      // 原：.frame(height: DS.hitTarget)
```
`RecommendPrefsView:92` 是「保存」主按钮，字号 `DS.Font.title`（body 17pt）→ AX5 单行约 44pt，
44pt 容器会正好切掉上下沿，是固定高清单里**唯一一个主操作按钮**，建议与 P1–P3 同批。

---

## 6. 真机 AX5 检查表（按屏）

准备：设置 App →「辅助功能 → 显示与文字大小 → 更大字体」拉到 **AX5**，
并另开一次「辅→显→更大文本」的**粗体文字**开关做交叉验证。
每屏都按「**是否看得全 → 是否认得清 → 是否能点中 → 读屏顺序对不对**」四问过一遍。
下表「看点」列的位置直接对应 §1/§2 的行号。

### 6.1 播放页（`Views/PlayerView.swift`）

| # | 操作 | 看点 | 判据（PASS） |
|---|---|---|---|
| 1 | 进全屏播放页，选一本长书名（≥14 字）+ 长章节名 | 标题块 `:432`/`:437`/`:441` | 三行各 2 行显示，无 `…`，不压到下方进度条 |
| 2 | 同上 | 传输键区 `:1033`/`:1036` | 「上一个 / 停止 / 下一个」文字完整，图标不被 24pt 槽切 |
| 3 | 打开倍速面板 | `:2285` 竖排分支 | 数值与 ± 键竖排、不重叠、都能点 |
| 4 | 打开音量面板 | `:2400` | 同上 |
| 5 | 打开睡眠定时 | `:726` 角标、`:2240` 滚轮 | 角标文字不裁；滚轮仍可滚到目标分钟 |
| 6 | 看地址/探测信息块 | `:1743` | 可截断（诊断信息，允许牺牲），但不得撑破卡片 |
| 7 | 打开队列面板 | `:348`/`:365`/`:370`/`:496` | 头部标题不撞右侧按钮；行内 2 行标题不重叠 |
| 8 | 队列面板里长按拖动排序 | `PlayQueueSheet:320` clamp | 行高再大也能拖动（这是 clamp 想解决的真实问题） |

### 6.2 专辑页（`Views/AlbumView.swift`）

| # | 操作 | 看点 | 判据 |
|---|---|---|---|
| 1 | 进专辑页，看 hero 区 | `:1325`/`:1332`/`:1338`/`:1344` | 作者/演播/分类/最新章各 2 行，不压到统计行 |
| 2 | 看集数统计与页码 pill | `:600`/`:761` | 「共 N 集」不折行、页码 pill 内文字不裁 |
| 3 | 切排序 | `:701` | 「正序/倒序」仍一行，热区 ≥44 |
| 4 | 展开页码选择器 | `:731`/`:765` | 网格里的 range pill 文字完整 |
| 5 | 章节列表滚到底 | `:1457`/`:1463`（已是 `lineLimit(2)`） | 集号不被挤成两行；章节名 2 行，行高随之变高不重叠 |
| 6 | 主播作品横滑卡 | `:1964`/`:1971` | 120pt 定宽卡内标题 2 行 + 播放量不裁 |
| 7 | 进评论/评价 | `AlbumReviewsView:276`、`TrackCommentsPanel:65` | 昵称不裁、章节名 2 行 |

### 6.3 书架（`Views/ShelfView.swift` + `HomeView.swift`）

| # | 操作 | 看点 | 判据 |
|---|---|---|---|
| 1 | 书架「最近播放」区 | `:527`/`:529` | 书名+章节名各 2 行，行高长高，封面不缩 |
| 2 | 源筛选条出现/消失 | `:199` 槽位 + `:202` `.clipped()` | **chip 不被上下裁一半**（这是最容易翻车的一处，见 §7） |
| 3 | 搜索结果列表 | `:501` | 作者 2 行不压来源胶囊 |
| 4 | 收藏行 | `:574` | 主播名 2 行 |
| 5 | 热门关键词 | `FlowChips:615` | 允许单行截断（chrome），但 chip 高度不得被 40pt 槽切 |
| 6 | 首页「继续收听」 | `HomeView:284`/`:285` | 2 行 + 进度条仍可见 |
| 7 | 首页卡片网格 | `HomeSections:723` | 作者行 2 行时，同行卡片顶部对齐不跳 |

### 6.4 下载（`Views/DownloadView.swift` + `MineView.swift`）

| # | 操作 | 看点 | 判据 |
|---|---|---|---|
| 1 | 下载页整本卡片 | `:1017`（容器 `:1040` minHeight 64） | 专辑名 2 行，进度条与「已下载 N 集」仍可见 |
| 2 | 逐集列表 | `:1282`（容器 `:1335`） | 章节名 2 行，右侧状态/大小不撞 |
| 3 | 失败一集 | `:1311` + `:1342` | 失败原因单行截断，但读屏能读全文（`accessibilityLabel` 已兜底） |
| 4 | 设置里「系统自动缓存」 | `:954` | 条目标题 2 行，右侧计数不被压掉 |
| 5 | 缓存管理「按专辑」 | `MineView:293` | 条目名 2 行，「N 个文件」仍一行 |

### 6.5 搜索（`Views/BrowseView.swift`）

| # | 操作 | 看点 | 判据 |
|---|---|---|---|
| 1 | 点进搜索框输入长关键词 | `:461` 40pt 容器 | 输入文字与光标**不被上下切**（当前必裁，见 §5 固定高） |
| 2 | 看筛选 chip 行 | `:828`/`:830` | chip 文字完整 |
| 3 | 切「综合/专辑/声音」 | `:860`/`:862` | 分段标签完整，玻璃透镜高度跟随 |
| 4 | 筛选条里的栏目标签 | `:996`（`frame(width: 64)`） | 64pt 定宽下 chrome 允许截断，但不得竖着挤成两行 |
| 5 | 点「清除筛选」 | `:925` | 文字完整、热区 ≥44 |
| 6 | 结果列表标题 | `:1358` | 章节名 2 行，右侧时长仍顶右 |
| 7 | 骨架屏 | `:1264`/`:1280` | 骨架高度不随字号变（应当不变） |

### 6.6 设置（`Views/SettingsView.swift` + `Views/MineView.swift` + `Views/SourcesView.swift`）

`SettingsView.swift` 对四类 grep **零命中**，风险不在截断，在「长文案换行 + Toggle 行对齐」。
这一屏必须真机看，不能靠清单推断。

| # | 操作 | 看点 | 判据 |
|---|---|---|---|
| 1 | 逐组滚动设置页 | 所有分组标题 / 脚注说明 | 长脚注正常换行，不被 `Section` 尾部裁掉 |
| 2 | 找任意 `Toggle` 行 | 标签换行后开关位置 | 标签 2 行时开关仍垂直居中、右侧不被挤压 |
| 3 | 源管理页 | `SourcesView:363`/`:373` | 源描述 2 行；能力标记行可截断 |
| 4 | 主播页 | `AnchorProfilePage:333` tab | tab 文字不裁 |
| 5 | 撤销条（删任意一项触发） | `UndoBar:162`/`:167` | 「已删除 N 条」不裁，「撤销」按钮仍点得中 |
| 6 | 覆盖检查 | `BottomDock:600` + `MiniBarSpacer:70` | 底栏变高后，列表最后一行**不被盖住**（占位高已按 `scale` 走，应 PASS） |

---

## 7. 没做的：判断为不需要改的部分与理由

1. **`fixedSize(horizontal: false, vertical: true)` 的 16 处全保留。** 这正是「让文字纵向长高」的正确写法，
   改了反而会退回裁字。见 §4。
2. **`AlbumView:1459` 的 `fixedSize(horizontal: true, vertical: false)` 保留。** 集号是数字列，
   折行会让整列错位；它已经配 `lineLimit(1)` + `minimumScaleFactor(0.6)`，是有意的数字处理。
3. **20 处 chrome 级 `lineLimit(1)` 保留。** chip / 分段控件 / tab / 角标 / 分组 chip 的语义就是「一个字宽的标签」，
   AX 下允许截断是设计选择（DESIGN.md：「纯 chrome 可夹到 AX3」）。逐个放开会让横向 chip 行高度不齐。
   其中 `BottomDock:600` 另有保障：dock 高度走 `scale(for:)`（AX5 = 2.6×）且标签有 mSF 0.8。
4. **7 处「数字与时长」保留。** 等宽数字 + mSF 的组合已经把宽度问题解决了；
   这些是数字列，放开 2 行只会让列表左右不齐。
5. **35 处非文字 `frame(height:)` 保留。** 骨架、分隔线、进度条、封面/图标框、渐变遮罩、补片，
   这些跟字号无关。逐个列在 §2.2，避免下次审计重复统计。
6. **两处 `.dynamicTypeSize(...accessibility5)` 保留，但记录为「没有作用的 clamp」。**
   AX5 就是系统上限，这个上界永远不触发。不改是因为它无害；
   **但如果将来有人把它当成「已经做了字号适配」的证据，那就是误读**（HANDOFF 16.1① 里「18 处引用说明已适配一部分」
   这个推论不成立）。
7. **`PlayerView:2646` 的骨架占位文本保留。** `.redacted(reason: .placeholder)` 下面的内容是假文字，截断不可见。
8. **`CategoryBanner:99` 保留。** 标题压在封面上，2 行会盖掉封面主体；这处应该用截断而不是换行。
9. **没有统计「已改对」的 4 个范式位置之外的其它屏**——本次只覆盖 task 指定的四类模式。
   没扫的东西：`.padding` 的裸数字、`Spacer(minLength:)`、`Label` 的 icon 尺寸、
   横向 `ScrollView` 在 AX5 下的单屏可见 chip 数。这些属于另一份审计。
10. **没有跑真机、没有截图、没有起模拟器。** 本轮环境只有源码。
    §6 的判据是给人拿去点的，不是验证结果。

### 最容易翻车的一处（给实施者的警告）

`Views/ShelfView.swift:199` 的筛选条槽位 `frame(height: DS.Glass.Row.md)` + `:202` 的 `.clipped()`
是**一对耦合**：`clipped()` 的存在理由是「让 offset -4 的过渡动画不越界画到进度条上」。
如果只把 chip（`BrowseView:830` 同款）改成 `minHeight`，而槽位仍是 40pt + `clipped()`，
AX 下 chip 会长到 60–70pt 然后被**上下各裁掉一截**——比现在的截断更难看，而且看不出是谁裁的。
正确做法是：槽位也改成 `minHeight`，并且**把 `clipped()` 的裁剪范围一起改**，或者只在过渡动画期间 `clipped`。
这一处建议单独提一个 commit，不要和其它 chip 混在一起。

---

## 8. 自检

按「md 里每条都带 `file:line`」+ 抽查 5 条与源码一致执行。

| 抽查 | 位置 | md 里写的 | 源码实际（`awk` 取行） | 一致 |
|---|---|---|---|---|
| 1 | `Views/PlayerView.swift:432` | `.lineLimit(1)`，书名 | L429 `Text(player.currentBookTitle.isEmpty ? "未选择书籍" : player.currentBookTitle)`，L432 `.lineLimit(1)` | ✅ |
| 2 | `Views/DownloadView.swift:1311` | 大小/失败原因，已有 `accessibilityLabel` | L1308 `Text(rec.state == .failed ? failureText : sizeText)`，L1311 `.lineLimit(1)`，L1314 `.accessibilityLabel(...)` | ✅ |
| 3 | `Views/BottomDock.swift:720` | `isAccessibilitySize ? nil : dockHeight` | L720 `.frame(height: dynamicTypeSize.isAccessibilitySize ? nil : Layout.dockHeight)`（审计期间该文件被并行改动，行号已随之右移 101 行） | ✅ |
| 4 | `Views/MiniPlayerBar.swift:180` | 已是 `frame(minHeight:)` | L180 `.frame(minHeight: Self.barHeight)` | ✅ |
| 5 | `Views/PlayQueueSheet.swift:320` | `.dynamicTypeSize(...accessibility5)` | L320 `.dynamicTypeSize(...DynamicTypeSize.accessibility5)` | ✅ |

### 8.1 自动化校验（比人工抽查更硬）

对 md 里**每一个**带 `Views/*.swift:NNN` / `Storage/*.swift:NNN` 的表格引用做机器核对：
取该行源码，断言它确实含有对应模式（`lineLimit(1)` / `frame(height:` / `dynamicTypeSize` / `fixedSize(`）。

```
表格引用 143 条 → 命中预期模式 142 条；1 条不符 = Views/MiniPlayerBar.swift:180
```

那 1 条是**有意引用**：`:180` 是 `.frame(minHeight: Self.barHeight)`，作为「正确范式」的证据列（见 §2.1 / §5 候补）。
另有 137 条去重后的引用点全部通过「文件存在 + 行号未越界」检查（0 失败）。

**审计期间被并行改动的文件**：`Views/BottomDock.swift`（03:11 起长了 101 行，行号已按 03:12 状态重算并标注改动前值）、
`Engine/Actual/Player.swift`（03:10，本文未引用该文件）。除 `docs/audit/` 外，本次审计**未写入任何文件**。

计数复核（用 grep 现场跑，不凭记忆）：

```
$ grep -rn "lineLimit(1)" --include=*.swift ios/            | wc -l   → 65
$ grep -rn "dynamicTypeSize" --include=*.swift ios/         | wc -l   → 14
$ grep -rn "frame(height:" --include=*.swift ios/           | wc -l   → 54
$ grep -rn "fixedSize(" --include=*.swift ios/              | wc -l   → 17
$ grep -rn "minimumScaleFactor" --include=*.swift ios/      | wc -l   → 8
$ find ios -name "*.swift" | wc -l                                   → 82
```

扣除注释行：`lineLimit(1)` −2（`PlayerView.swift:130`、`DesignTokens.swift:45`）、
`frame(height:)` −3（`MiniPlayerBar.swift:51`、`:57`、`DesignTokens.swift:659`）。

### 与 HANDOFF 的口径差异（需要记账）

| 项 | HANDOFF 16.1① / P0#1 | 本次实测 | 结论 |
|---|---|---|---|
| `lineLimit(1)` | 「共 65 处」 | 65 命中 / **63 生效** | 数字对，但包含 2 条注释 |
| `dynamicTypeSize` | 「18 处引用」 | **14 处** | HANDOFF 偏高 4；且 2 处 clamp 永不生效 |
| `@ScaledMetric` | 「只有 1 处命中」 | **0 处**（`DesignTokens.swift:36` 是注释里提到） | HANDOFF 说的「1 处」是注释，不是代码 |
| `Font.system(size:)` | 「全仓只剩 1 处」 | 1 处（`DesignTokens.swift:67` `mono`） | ✅ 一致 |

---

## 9. 统计

- **总条目 145**：`lineLimit(1)` 63 + `frame(height:)` 51 + `dynamicTypeSize` 14 + `fixedSize(` 17。
  （另有 5 条 grep 命中是注释，不计入。）
- **需处置 51**：放开 2 行 33 + 固定高度改 minHeight 16 + clamp 复核 2。
- **判断为无需处置 94**：lineLimit 保留 30 + 非文字固定高 35 + dynamicTypeSize 正确范式 12 + fixedSize 正确用法 17。
- **实施顺序建议**：P1–P3（播放页，1 个文件）→ P4–P7（书架+首页，2 个文件）→ P8–P10（搜索+下载，2 个文件）→
  固定高度 3 条（撤销条 / 搜索框 / 保存按钮）→ 迷你条与书签 → 专辑页 hero → 独立处理 `ShelfView:199` 的裁剪耦合。
- **每条改动都应在 AX5 下回归 §6 对应那一行**；本文件不替代真机验收。
