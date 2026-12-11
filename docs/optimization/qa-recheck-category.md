# 分类页复查（build196 / task-89）

> 目标：复查用户反馈「这是什么鬼分类」是否解决。
> 基线：commit 43b19f8（chore: build196，CURRENT_PROJECT_VERSION=196）；当前工作区代码为 4fa8de8（build197），category 文件与 build196 一致（build197 未改 BrowseView/CategoryTiles/SourceRegistry 分类逻辑）。
> 复核时间：2026-11-30 14:15–14:45（Asia/Shanghai）
> 性质：只读静态复核；不改代码；只写 docs/optimization。

## 0. 结论

| 检查项 | 结论 |
|---|---|
| 1. enabledSources 只含 category=true | PASS：SourceRegistry 模板站 category=false，Ximalaya 只有 category=true；BrowseView.enabledSources 同时按启用集合和 category 过滤 |
| 2. 模板站是否混入分类页 | PASS：模板站全部 category=false；即使只启用模板站，enabledSources 为空，不会进入 chips/分类树 |
| 3. 官方 18 个顶层分类图标覆盖 | 18/18 都有明确图标（0 个落到通用 grid）；但 id 9（历史）硬编码图标错误，显示 building.columns（应为 book.closed） |
| 4. 一级网格 / 二级书卡 / 底部留白 | PASS（静态）：tile 104×84、图标 56、横 8、纵 16、容器 328；二级 88 宽 3 列、容器 328；底部 90 |
| 5. 只勾模板站时空态 | PASS：enabledCount>0 且 enabledSources 为空时显示「当前已启用的源都没有分类列表，去『书源管理』勾一个喜马拉雅。」 |
| 6. 源切换后分类树重置 | PASS（主路径）：selectSource 重置 mode/keyword/categoryId/templateIndex/presetIndex + resetForNewList；onReceive 源设置变化会回落到第一个可用源 |
| 残余 P1 | CategoryTiles 的 id 9 图标错误，官方「历史」显示为人文国学图标 |
| 残余 P2 | SubGenreCatalog 的 case 9 注释/标签按「人文国学」写，但官方 id 9 实际是「历史」，历史分类的二级标签混入人文词 |
| 视觉证据 | 本机无 build196 真机截图；结论为静态代码与官方分类数据核对，不能替代像素级验收 |

## 1. 分类源筛选

### 1.1 SourceRegistry 能力矩阵

当前 SourceRegistry.list() 的关键口径：

- Ximalaya：category = true，rank = true。
- Kuwo/Bilibili/Qingting/Netease：category 默认 false（SourceInfo 默认值 false）。
- TemplateSites 循环创建 SourceInfo 时明确 category = false。

结论：模板站不会再被声明为可分类源，分类页不会出现 GuShiYa/IHongHai/Music189/PicFxApp 等模板站 chips。

### 1.2 BrowseView.enabledSources

    private var enabledSources: [SharedBridge.SourceItem] {
        let on = SourceSettings.enabled
        return sources.filter { on.contains($0.id) && $0.category }
    }

- 双条件：启用集合 + category 能力；模板站 category=false 被排除。
- SourceSettings.enabled 对 ximalaya-open 做 normalize，旧启用数据可回落为 ximalaya。
- 当前默认启用 5 个原生源，但只有 Ximalaya category=true，因此分类页默认只剩 Ximalaya；符合“按源浏览、只展示有真实分类树源”的产品口径。

## 2. 官方 18 个顶层分类图标覆盖

官方 allCategory 实测 18 个顶层分类（docs/research/ximalaya-discover-endpoints.md §1.2）与 CategoryTile.icon 的实际结果：

| id | 官方名称 | 实际图标 | 结果 |
|---:|---|---|---|
| 3 | 有声书 | books.vertical | 明确 |
| 6 | 儿童 | figure.and.child.holdinghands | 明确 |
| 12 | 相声评书 | mic（命中“相声”） | 明确 |
| 2 | 音乐 | music.note | 明确 |
| 9 | 历史 | building.columns（命中硬编码 case 9） | **错误**：应为 book.closed |
| 4 | 娱乐 | sparkles | 明确 |
| 5 | 外语 | character.bubble | 明确 |
| 13 | 个人成长 | chart.line.uptrend.xyaxis | 明确 |
| 8 | 商业财经 | chart.bar.xaxis | 明确 |
| 15 | 广播剧 | waveform | 明确 |
| 1001 | 有声图书 | headphones（硬编码 case 1001） | 明确 |
| 1002 | 人文国学 | building.columns（命中“人文”） | 明确 |
| 1005 | 热点 | flame | 明确 |
| 1006 | 生活 | house | 明确 |
| 1054 | 新红色频道 | flag | 明确 |
| 1061 | 悬疑 | magnifyingglass | 明确 |
| 1062 | 健康 | heart.text.square | 明确 |
| 1065 | 汽车 | car | 明确 |

统计：18/18 有明确图标，0 个落 square.grid.2x2 通用图标；1 个语义错误（id 9）。

### 2.1 根因

CategoryTiles.icon(for:name:) 先按 id 硬编码：

    case 9:
        return "building.columns" // 人文国学

但官方接口里 id 9 是「历史」，id 1002 才是「人文国学」。代码注释是旧记录（docs/AGENTS.md 旧版曾把 id9 记作人文国学），实际接口已变更。结果：

- 历史分类显示 building.columns（建筑/人文）而不是 book.closed（历史书）；
- 由于硬编码先于名称匹配，下面表里的 ("历史", "book.closed") 永远不会命中 id9。

修复建议：删除 case 9 硬编码，或改成 case 1002 return building.columns；保留按名称 历史 -> book.closed。成本 S，风险低。

## 3. 一级网格 / 二级书卡 / 底部留白

| 项 | 代码/常量 | 结论 |
|---|---|---|
| 一级 tile | CategoryTileGrid.tileWidth=104、tileHeight=84 | PASS |
| 图标 | iconSize=56 | PASS |
| 横间距 | columnSpacing=8 | PASS |
| 纵间距 | rowSpacing=16 | PASS |
| 网格容器 | contentWidth=328（3*104+2*8） | PASS |
| 二级书卡 | GridPosterCard.width=88、columnSpacing=16、containerWidth=328 | PASS（3 列 88 小卡；与摸鱼大横卡不是同一形态，属产品取舍） |
| 底部留白 | miniBarHeight 56 + miniBarGap 6 + dockBaseline 16 + 12 = 90 | PASS |

备注：CategoryPage 的一级网格和数据模型都按固定 3 列实现；LazyVGrid 的 columns 是 3 个 fixed(104)，不会出现 1.5.42 修复前的单列问题。二级书卡仍是 3 列小卡，视觉上与摸鱼 1.29 的大横卡不同，但当前需求是“分类可用”，不判定为缺陷。

## 4. 只勾模板站时的空态

### 4.1 当前逻辑

    enabledCount = SourceSettings.enabled.count
    enabledSources = sources.filter { on.contains($0.id) && $0.category }

    if enabledSources.isEmpty:
      if enabledCount == 0:
        "源全关了。去「我的 → 书源管理」重新勾选至少一个。"
      else:
        "当前已启用的源都没有分类列表，去「书源管理」勾一个喜马拉雅。"

### 4.2 判断

- 只启用模板站：enabledCount > 0，enabledSources 为空 -> 第二条文案准确，明确说明“没有分类列表”，不会误报“源全关了”。
- 只启用 Kuwo/Bili/Qingting/Netease 等非分类原生源：同样命中第二条，准确。
- 一个源都没启用：enabledCount == 0 -> 第一条，准确。
- 文案没有把模板站重新塞回 chips；符合当前“分类页只展示真实分类树”的设计。

### 4.3 残余

- 如果用户只启用模板站，分类页没有任何“去搜索”的直达入口；空态只给源管理提示。建议 P2 加“去书架搜索”按钮，减少死路。
- enabledCount 统计的是 SourceSettings 中的字符串数量，如果存在未知旧 id，可能大于 0 但没有任何可用源；文案仍落在“没有分类列表”，不会崩溃，但可以进一步提示“没有可用源”。

## 5. 源切换后分类树重置

### 5.1 重置链路

CategoryModel.selectSource(id) 执行：

- mode 按源类型切换：ximalaya -> ximalayaCategories，template -> templateCategories，其他 -> keywordPresets；
- keyword = ""；
- treeFailed = false；
- categoryId = 0；
- templateIndex = -1；
- presetIndex = -1；
- resetForNewList()：generation += 1、page=0、books=[]、hint=""、reachedEnd=false、moreFailed=false、loadingMore=false、loading=true、categoryName=""、pendingFocus=nil；
- ximalaya 分支加载 loadTree；template 分支替换 siteCategories；keywordPresets 分支保持类型词。

结论：切换源时旧分类选中态、旧书单、旧分页、旧 pendingFocus 全部重置；旧请求通过 generation 作废。

### 5.2 边界

- tree、siteCategories 本身不清空（模式互斥，UI 不混用）；从 Ximalaya 切到模板再切回 Ximalaya 时，1 小时内的旧树会被复用，这是缓存优化，不是串源。
- onReceive SourceSettings.changed：当前 selectedId 不在新的 enabledSources 时，select(enabledSources.first?.id ?? "")；若没有任何可用源，select("") 提前 return，model 保留旧 sourceName，但 body 已走空态、不会显示旧分类；属可接受的 P3 状态残留。
- P3：selectSource 里 tree 不清空，若未来增加第二个 category=true 的源，必须补 tree=[] 和 treeLoadedAt=nil；当前只有 Ximalaya category=true，暂无实际串树风险。

## 6. 其他分类杂质/可读性

- P2 SubGenreCatalog case 9 语义错误：代码按「人文国学」写标签（历史/传记/哲学/国学/诗词/佛学/心理学/世界名著），但官方 id 9 是「历史」。用户点历史分类后看到“心理学/佛学”等标签，仍可能有“这是什么鬼分类”的观感。建议把该组移到 case 1002，id 9 改历史专属标签，或直接隐藏。
- CategoryTiles 未使用 id 1002 硬编码，但名称匹配“人文”可正常给 building.columns；修复 id9 时不要误删。
- KeywordPresets 的“相声评书/广播剧/历史”与官方分类不同，但只用于非 Ximalaya 原生源，不进入官方分类网格，不构成污染。
- 分类页只有 Ximalaya 一个源时，sourceChips 隐藏；若未来恢复 Kuwo 分类，需在 SourceInfo 设 category=true 并补真实树，否则仍会被过滤。

## 7. 验收清单（build196 真机）

1. 只启用 Ximalaya：分类页无模板 chips；18 个 tile 全部有明确图标，历史 tile 是书本/历史类图标而非建筑图标。
2. 只启用模板站：分类页显示“当前已启用的源都没有分类列表，去『书源管理』勾一个喜马拉雅。”，不显示模板 chips。
3. 关闭全部源：显示“源全关了…”文案。
4. Ximalaya -> 模板站 -> Ximalaya 快速切换：不残留上一源分类选中态、书单、分页；切回后树/分类正常。
5. 一级 tile 104×84、图标 56、横 8、纵 16、容器 328；二级卡 88、3 列、容器 328；最后一行不被底部栏遮挡（90pt）。
6. 点“历史”分类：二级标签应是历史向，不出现心理学/佛学等明显人文混入（当前 P2 预期会失败，需先修 SubGenreCatalog）。

## 8. 证据与验证

- SourceRegistry：shared/src/commonMain/kotlin/com/local/audiobook/core/SourceRegistry.kt（SourceInfo 默认 category=false；Ximalaya category=true；TemplateSites 循环 category=false）
- 分类页：ios/ios-shell/Views/BrowseView.swift（enabledSources、enabledCount、空态、tiles、bookGrid、底部 90）
- 图标：ios/ios-shell/Views/CategoryTiles.swift（id 9 硬编码、表项、104×84/56/8/16/328）
- 分类状态机：ios/ios-shell/Views/CategoryBrowse.swift（selectSource/resetForNewList/onGrid）
- 官方分类：docs/research/ximalaya-discover-endpoints.md §1.2（18 个顶层，id 9=历史、id 1002=人文国学）
- build 版本：43b19f8 的 CURRENT_PROJECT_VERSION=196；当前工作区为 build197，分类文件与 build196 相同
- 真机截图：本机无 build196 截图/IPA；不伪造视觉通过结论

## 9. 最终判断

- 1/2/4/5/6 项：静态通过（源筛选正确、模板站不混入、尺寸正确、空态准确、切源重置主链路正确）。
- 3 项：18/18 有明确图标，但 id 9 图标语义错误；应修 P1。
- 追加 P2：SubGenreCatalog case 9 标签仍按人文国学写，用户点历史分类会看到混入标签。
- 结论：build196 分类页已从“模板站噪声 chips + 通用图标”修到“只有 Ximalaya + 18 类明确图标”，但还不是完全无杂质；修掉 id9 图标与 case9 标签后，可判定分类页视觉/语义通过。
