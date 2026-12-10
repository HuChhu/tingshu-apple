# UI 连续性与动效审计（只读 · 02:24 基线）

范围：ios/ios-shell 全部 .swift，71 个文件 / 33,487 行。
基线：2026-12-09 02:24 工作区（commit dc7035b + 未提交改动）。关键文件 md5 前 8 位：PlayerView 766b680f、AlbumView 6b49a5d1、BottomDock 8e8da79c、HomeView f3a93d44、ShelfView bbcd00cb、DownloadView 7823e5fb。

**这份报告在审计期间与另一条并行改动赛跑**：02:04 的第一版有 6 条已被并行改动修掉（见第 0 节），本版已按 02:24 的工作区重新定位全部行号并删除失效条目。行号会继续漂移，**打补丁前先用条目里的函数名/代码锚点 grep 一次**。

审计方法：全量 grep（withAnimation 36 / .animation( 32（含 1 处 TimelineView）/ transition+contentTransition 17 / onChange 18）+ 逐文件读实现。本报告只改 docs/research 下的这一个 md，未动任何 .swift。

---

## 0. 先看：并行改动已经修掉的（不要重复施工）

| 原编号 | 内容 | 现状 |
|---|---|---|
| P1-08 透镜 | dock 胶囊只有一条 snappy 曲线 | **已修**：BottomDock.swift:299 松手吸附用 capsuleLead、:405 位移用 capsuleLead、:435-441 两拍提交用 capsuleTrail 做后缘回弹 |
| P0-02 部分 | 首页骨架/内容没有共享过渡 | **半修**：HomeSections.swift:37-60 新增 DSCrossfade（skeleton/content/row，严格 30% 淡出 / 50% 后淡入，且全走 adaptiveNonNil）；但 HomeView 本身还没接，见 P0-02 |
| P1-02 | 书评/评论骨架硬切 | 未修（文件仍 0 动效），见 P1-01 |
| G-02 | BrowseView 每次点筛选整树 .id 重建 | **已修**：.id 收窄到 关键词/源/分类/模式/排序（BrowseView.swift:151-165），筛选值不再参与；骨架/内容/行已有 DSCrossfade 过渡（:479/:498/:871/:938） |
| P0-08 部分 | 评论数/章节数数字瞬跳 | **已修**：AlbumView.swift:558/:566/:656 已加 contentTransition(.numericText()) |
| P0-11 部分 | 播放页抽屉没有 reduce 降级 | **已修**：PlayerView.swift:501-506 drawerAnimation = reduceMotion ? reduced : islandBreathe；:9 改用环境值 |
| 新令牌闲置 | capsuleLead/Trail、islandBreathe、depthIn 0 引用 | **已接线**：BottomDock（lead/trail）、PlayerView（depthIn :696、islandBreathe :506）、PlayQueueSheet（islandBreathe :249-250、capsuleTrail :147/:156）、FollowedAnchors/Bookmarks（capsuleTrail） |

### 0.1 本轮落地（02:40，P0-09 / P0-06）

| 条目 | 改动 | 文件 |
|---|---|---|
| P0-09 迷你条与留白同步 | MiniPlayerBar 新增 keepsMounted：dock 宿主让条常驻，显隐改由条自己的 opacity 动画驱动；dock 不再管 opacity/动画（只留热区与无障碍开关）；条与 MiniBarSpacer 共用 DS.Motion.adaptive(DS.Motion.smooth)；收起/展开也从 snappy 对齐到 smooth | MiniPlayerBar.swift（keepsMounted:48/68、body:74-188、收起曲线:144/214）、BottomDock.swift:129-141 |
| P0-06 下载行高塌陷 | 单集行进度条改为常驻 4pt 槽位 + opacity；整本卡片进度条同样常驻；操作按钮区按 DS.hitTarget×2 预留宽度 | DownloadView.swift:873-882（卡片）、1101-1109（行）、1128-1138（按钮）、1154（showsProgress） |

仍未做（按 Lead 要求延后）：其它 P0。

### 0.4 09:40 核心层体检（下载子系统）

- 缓存命中泵改成循环 + 批量发布：整本已缓存时不再 3000 层递归/3000 次落盘（DownloadView.swift:301-330）。
- 取地址 watchdog 45s；resolve 回来先校验 activeID 再处理 nil url（:366-398）。
- 取消（-999）不再当失败；pause 在 resolve 阶段真的停；pause/resume/retry 加状态守卫（:515/:567/:606/:615）。
- 启动对账：孤儿 tmp 清理 + done 记录验存在/魔数/大小（:205-208、:709、:723）。
- 空间预检 200MB（:338、:699）；documentsDir 去掉 [0]（:759）。

### 0.3 07:30 发版前体检（ShelfView / DownloadView）

- 常驻 ProgressView 改「固定 2pt 容器 + 容器内条件渲染」，布局不动且不搜索时无 indeterminate 动画（ShelfView.swift:176-186）。
- chips 槽位补 .clipped()，隐藏态 offset -4 不再画到进度条上（ShelfView.swift:202）。
- pinned[0] 改 first?（ShelfView.swift:342）。
- 下载失败原因从独立行折进第三行（单行截断 + 无障碍全量），失败不再撑高行（DownloadView.swift:1125-1131、failureText:1156）。
- stateColor 改 DS.Palette.success/error；showsProgress 覆盖 5 态（DownloadView.swift:1168）。

### 0.2 03:50 落地（P0-04 / P0-05 书架与下载布局位移）

| 条目 | 改动 | 文件 |
|---|---|---|
| P0-04 搜索进度条 | 常驻 2pt 槽位（DS.Space.xxs）+ opacity，不再 if 插入 | ShelfView.swift:170-182 |
| P0-05 chips 下推 | 常驻 40pt 槽位（DS.Glass.Row.md）+ opacity + 4pt 上移，不占 VStack 额外高度 | ShelfView.swift:186-198、chipsVisible:212 |
| 行度量 | 书架三行 + 下载卡片/详情 header/单集行统一到 PanelRow（gap 12 / thumb 48 / minHeight 64 / insets 16） | ShelfView.swift:480-563、DownloadView.swift:859/1004/1096-1150 |
| 弱化色 | .secondary → DS.Palette.onSurfaceVariant | 两文件 |
| 数字 | 计数/大小/集号 .monospacedDigit() | 两文件 |
| DownloadView 行高 | 上一轮修复保持（进度槽 4pt 常驻 + 按钮区 DS.hitTarget×2 预留） | DownloadView.swift:1101-1142 |

结论：动效骨架已经搭起来了，**剩下的问题集中在 5 个「0 动效」的大文件**（HomeView、ShelfView、DownloadView、MineView、SettingsView）和迷你条、播放时间这几处。

---

## 1. 剩余 P0（影响观感/可用性）

### P0-01 Tab 切换整页硬换
- 位置：ios_shellApp.swift:233（TabView(selection: $tab)）；BottomDock.swift:479（点按写 selection）
- 现状：TabView 内容瞬换，没有转场；自绘 dock 档系统 TabBar 已隐藏，连系统反馈都没有。BottomDock:477 的注释仍假设「系统做转场」。
- 违反：铁律 1。
- 修法：不动容器，给四个 tab 根加一个只播 120ms 的入场淡入（TabEntryFade：onChange(of: tab) 先置 opacity 0.001 再 withAnimation(DS.Motion.reduced) 回 1）。不做位移，避免和 NavigationStack push 冲突。
- 令牌：DS.Motion.reduced。

### P0-02 首页骨架 → 内容仍无过渡（DSCrossfade 已备好，没接上）
- 位置：HomeView.swift:52-64（if sections.isEmpty { if loading skeleton … } else { ForEach(displaySections) }）；HomeView.swift:337-365（skeleton / sectionSkeleton）
- 现状：HomeView 全文 0 个 .transition / .animation（grep 实测 0/0）。HomeSections 里的 withAnimation 只改模型，视图分支没有 transition，实际仍会硬切。
- 违反：铁律 1；且与 BrowseView 已用 DSCrossfade 的做法不一致。
- 修法（三行）：
    骨架分支 .transition(DSCrossfade.skeleton)
    内容分支 ForEach 外层 .transition(DSCrossfade.content)
    容器 .animation(DSCrossfade.driver, value: model.loading)
- 令牌：DSCrossfade（内部已是 adaptiveNonNil + reduced 降级）。

### P0-03 首页分区逐块上屏仍会顶走内容
- 位置：HomeView.swift:61-63（ForEach(displaySections)）；HomeSections.swift:239/:253/:357/:373（分区写入）
- 现状：HomeSections 已经用 withAnimation(DSCrossfade.driver) 包模型写入，但 sectionView 没有 transition；@Published 的写入与视图更新不在同一个事务里，实际观感仍可能是「后到的分区整块插进来」。
- 修法：sectionView 加 .transition(DSCrossfade.row)，列表容器加 .animation(DSCrossfade.driver, value: displaySections.count)。
- 令牌：DSCrossfade.row / driver。

### P0-04 搜索进度条插入把内容顶下去
- 位置：ShelfView.swift:172-177
- 现状：if search.isSearching { ProgressView().progressViewStyle(.linear).frame(height: 2) }；ShelfView 全文 0 动效，开始/结束搜索时内容上下位移 2pt+padding。
- 修法：改成 overlay(alignment: .top) 的 2pt 条，不参与布局，opacity + .animation(DS.Motion.reduced, value: search.isSearching)。
- 令牌：reduced。

### P0-05 搜索结果逐源上屏（chips 突现 + 分组插入）
- 位置：ShelfView.swift:183-186（if !chipGroups.isEmpty { sourceChips }）、ShelfView.swift:324-331（ForEach(shownGroups)）、ShelfView.swift:381（footerText）
- 现状：第一个源回包 → 筛选条突然出现，把结果列表下推约 40pt；分组行直接插入；页脚「还有 N 个较慢的书源在搜索」瞬换。ShelfView 0 动效。
- 修法：chips 行预留 DS.Glass.Row.md 高度常驻、只切 opacity；分组 .transition(DSCrossfade.row)；页脚加 .contentTransition(.opacity)（iOS 16+）。
- 令牌：DSCrossfade / reduced。

### P0-06 下载行状态切换 + 进度条移除导致行高塌陷（已落地，见 §0.1）
- 位置：DownloadView.swift:1093（Text(stateText)）、:1099（ProgressView(value: rec.fraction)）、:1116-1125（按状态换按钮）
- 现状：状态文字/颜色瞬换；一集下完时进度条整行移除，行高从约 60pt 掉到约 44pt，列表整体上移；「暂停→导出」按钮宽度也跳。DownloadView 0 动效。
- 修法：进度条改常驻固定高度（.frame(height: 4).opacity(show ? 1 : 0)），行高恒定；状态文字 .contentTransition(.opacity) + .animation(DS.Motion.reduced, value: rec.state)；按钮区固定宽（frame(width: 64, alignment: .trailing)）。
- 令牌：reduced。

### P0-07 下载进度数字跳动
- 位置：DownloadView.swift:1110（Text(sizeText)）、:1162-1170（sizeText 定义）
- 现状：每 0.5 秒刷新「12.3 MB / 45.6 MB」；已有 monospacedDigit 防宽度抖，但数字本身瞬跳。
- 修法：.contentTransition(.numericText()) + .animation(DS.Motion.reduced, value: rec.bytesWritten)；进度条同样加 .animation(DS.Motion.reduced, value: rec.fraction)，别以 500ms 台阶前进。
- API：ContentTransition.numericText(countsDown:) iOS 16.0+（Apple 文档已核）。

### P0-08 播放时间数字
- 位置：PlayerView.swift:365（Text(player.elapsedText)）；数据源 Player.swift:4087/4114
- 现状：每秒换字符串，没有 contentTransition（AlbumView 已经加了 numericText，播放页反而没有）。
- 修法：.contentTransition(.numericText()) + .animation(DS.Motion.reduced, value: player.elapsedText)；保留 monospacedDigit。
- 令牌：reduced。

### P0-09 迷你条出现/消失与底部留白不同步（已落地，见 §0.1）
- 位置：MiniPlayerBar.swift:67-72（if shouldShow）、:253-258（shouldShow 定义）；BottomDock.swift:128-143（overlay + opacity + animation）；MiniBarSpacer.swift:65-71（高度动画）
- 现状：留白用 0.42s 弹簧长/收 60pt；条自身在 shouldShow=false 时返回空视图，父层 opacity 动画没有子视图可作用 → 条瞬间消失，内容却还在回弹（或反之）。BottomDock:142 只动画了 opacity，管不到「条是否在视图树里」。
- 修法（需要小改结构，必须真机验证）：条改常驻，offset + opacity 由 hasMiniPlayer 驱动，与 spacer 共用 DS.Motion.adaptive(.snappy)：
    MiniPlayerBar()
        .offset(y: hasMiniPlayer ? 0 : 24)
        .opacity(hasMiniPlayer ? 1 : 0)
        .allowsHitTesting(hasMiniPlayer)
        .animation(DS.Motion.adaptive(DS.Motion.snappy), value: hasMiniPlayer)
- 令牌：adaptive(.snappy)。

### P0-10 下载 toast 的 transition 是死的
- 位置：AlbumView.swift:325（.transition(.opacity)）、AlbumView.swift:1483-1490（showToast 直接赋值）
- 现状：transition 写了，但 downloadToast 的赋值与置 nil 不在 withAnimation 里 → toast 硬切出现/消失。
- 修法：showToast 内 withAnimation(DS.Motion.adaptive(.snappy)) { downloadToast = text }；2 秒后置 nil 同样包一层。
- 令牌：adaptive(.snappy)。

### P0-11 简介「更多/收起」无令牌
- 位置：AlbumView.swift:1325（withAnimation { introExpanded.toggle() }）
- 现状：无令牌、不判断减弱动态、系统默认曲线。
- 修法：withAnimation(DS.Motion.adaptive(DS.Motion.snappy))，文本加 .animation(同款, value: introExpanded)。
- 令牌：adaptive(.snappy)。

### P0-12 主题切换整树瞬变
- 位置：MineView.swift:534（store.key_ = t.rawValue）
- 现状：强调色立即换，全 App 颜色瞬变；MineView 0 动效。
- 修法：withAnimation(DS.Motion.reduced) { store.key_ = t.rawValue }；checkmark 加 .transition(.opacity)。
- 令牌：reduced。

### P0-13 书评/评论骨架 → 内容仍硬切
- 位置：AlbumReviewsView.swift:176（switch model.phase，.loading 画 3 块骨架）、TrackCommentsPanel.swift:76（.loading 画 4 块）
- 现状：两个文件 0 动效，phase 变化时骨架整块换成列表。
- 修法：复用 DSCrossfade.skeleton / .content（已在 HomeSections 定义，同模块可直接用），容器 .animation(DSCrossfade.driver, value: model.phase)。
- 令牌：DSCrossfade。

---

## 2. 剩余 P1（打磨）

### P1-01 空态 ↔ 列表互换
- 位置：ShelfView.swift:88-107（收藏空态 vs List）、:112-130（最近空态）、DownloadView.swift:763-779、BrowseView 空态已用过渡（可忽略）
- 修法：两个分支各加 .transition(DSCrossfade.content)，状态变化处 withAnimation(DSCrossfade.driver)。
- 令牌：DSCrossfade。

### P1-02 设置页「建立热门索引」
- 位置：SettingsView.swift:60-68
- 现状：ProgressView 条件插入 + 文案在 建立/正在建立…/重建 之间瞬换。
- 修法：ProgressView 放固定 16×16 槽位常驻 opacity；标题 .contentTransition(.opacity)。
- 令牌：reduced。

### P1-03 主播页分段 chip 的玻璃背景弹出
- 位置：AnchorProfilePage.swift:332-336（if on { Color.clear.dsGlass(...) }）
- 现状：玻璃背景条件插入，选中切换时瞬间出现/消失；动画只包了 tab 变量，内容异步到达不在时间线里。
- 修法：玻璃背景常驻 + .opacity(on ? 1 : 0)；内容加 .animation(DS.Motion.adaptive(.snappy), value: model.tab)（若模型暴露）。
- 令牌：adaptive(.snappy)。

### P1-04 高音质入口 / 排行列表 / 源列表的加载态
- 位置：HqBooksView.swift、RankListView.swift、SourcesView.swift（均 0 动效，含 loading 分支）
- 修法：复用 DSCrossfade.skeleton/content，不要各写一套。
- 令牌：DSCrossfade。

### P1-05 下载卡片（整本维度）的状态文案与进度条
- 位置：DownloadView.swift:867（Text(group.stateText)）、:869-874（progress 条件插入）
- 修法：同 P0-06：常驻高度 + contentTransition(.opacity)。
- 令牌：reduced。

### P1-06 底部 dock 拖动提示文案
- 位置：BottomDock.swift:676-680（showEmptyHint 的动画已 adaptive）
- 修法：文案加 .contentTransition(.opacity)。
- 令牌：reduced。

### P1-07 DSCrossfade 的时长应提成令牌
- 位置：HomeSections.swift:37-60（.easeIn(duration: 0.30).delay(0.30)、0.24/0.10、0.22/0.14 等）
- 现状：30%/50% 分相是对的，但 6 个时长硬编码在 enum 里，绕过了「动效只走 DS.Motion」的纪律；以后调节奏要满仓找。
- 修法：在 DesignTokens 增加 DS.Motion.crossfadeContent / crossfadeSkeleton / crossfadeRow（内部保持 adaptiveNonNil 包装），DSCrossfade 改为引用令牌。
- 令牌：新增（需 Lead 批准 DesignTokens 改动）。

### P1-08 PlayQueueSheet 的阈值抖动
- 位置：PlayQueueSheet.swift:138（onChanged 里每次跨阈值 withAnimation 改 latched）
- 现状：手指停在阈值附近会反复触发，卡片一会儿吸住一会儿回弹。
- 修法：加 2pt 滞回（进入阈值 40、退出 44），或只在 onEnded 改 latched。
- 令牌：adaptiveNonNil。

---

## 3. 新代码引入的风险（并行实现里发现的，不是老问题）

### N-01 两套 reduce-motion 读取来源
- 位置：PlayerView.swift:9（@Environment(.accessibilityReduceMotion)）vs DesignTokens.swift:190/195（静态 UIAccessibility.isReduceMotionEnabled）vs AlbumView.swift:1127 sortAnimation（静态读）
- 现状：运行中在设置里开关「减弱动态效果」，PlayerView 立即响应，其它页面要等下一次 body 重算；同一屏可能出现两种行为。
- 修法：给 DS.Motion 增加一个接收 Bool 的重载（adaptive(_:reduceMotion:)），视图把环境值传进来；静态版本保留给非视图代码。P1。

### N-02 BottomDock 两拍提交里的硬切
- 位置：BottomDock.swift:435（withAnimation(nil) { capsuleStretch = peak; capsuleSquash = peak }）
- 现状：先用无动画把形变瞬间打到峰值，再下一 runloop 用 capsuleTrail 收回；60fps 下峰值那一下是一帧硬跳。reduce-motion 已被 :434 的 guard 跳过。
- 判断：这是「前缘先走」手感的实现手段，可以接受；但必须在真机上看一眼是否出现「闪一下变大」。若可见，改成峰值也走 capsuleLead 的前 30%。

### N-03 同一属性双驱动
- 位置：BottomDock.swift:299（withAnimation(capsuleLead) 改 selection）与 :405（.animation(capsuleLead, value: selection)）
- 现状：透镜 offset 同时被 withAnimation 与 .animation(value:) 驱动，曲线相同所以看不出来，但以后有人只改一处就会出现「点按和拖动手感不一致」。
- 修法：保留 .animation(value:)，withAnimation 只留 selection 的其它派生；或反过来。P2。

### N-04 HomeSections 的 withAnimation 可能不生效
- 位置：HomeSections.swift:203/:226/:239/:245/:253/:357/:373
- 现状：withAnimation 包的是 @Published 模型写入，视图更新不在同一事务里；配合 HomeView 没有 transition（P0-02/03），实际很可能仍是硬切。
- 结论：这不是「再加一条动画」能解决的，必须把 transition 补在 HomeView 的分支/行上（见 P0-02/03）。

---

## 4. 减弱动态效果覆盖（02:24 实测）

- 36 处 withAnimation：绝大多数走 adaptive / adaptiveNonNil / reduced；自行判断 reduceMotion 的有 PlayerView:688/696/719/726、BottomDock:434，都正确。
- 32 处 .animation(：除 PlayerView:407（.animation(nil)，刻意）外，全部走 adaptive/adaptiveNonNil/DSCrossfade。
- 漏网：
  - R-01 唱片持续旋转：BottomDock.swift:531（TimelineView(.animation(minimumInterval: 1/30, paused: !spinning))）没有把 reduce-motion 算进 paused。修：paused: !spinning || UIAccessibility.isReduceMotionEnabled（或用环境值）。
  - R-02 AlbumView.swift:1325（withAnimation 默认）见 P0-11。
  - R-03 两套读取来源见 N-01。
  - R-04 DSCrossfade 时长硬编码见 P1-07（不是 reduce 漏网，是令牌纪律）。
- 刻意例外（保留）：PlayerView.swift:405-408（播放/暂停符号 .contentTransition(.identity) + .animation(nil) + transaction nil），目的是避免 SF Symbol 交叉淡入造成两帧同显。建议改成 .contentTransition(.symbolEffect(.replace))（iOS 17.0+，Apple 文档已核），既不重影也不硬切；reduce 时退回 .identity。

---

## 5. 可中断性

### I-01 清除筛选仍是「改状态 + 异步重载」同块
- 位置：BrowseView.swift:917（withAnimation { model.clearFiltersAndReload() }）、:684 附近
- 现状：动画块里做不可逆状态变更并触发异步 reload；动画没有可动画目标，结果回来时另一次硬换。
- 修法：同步清 UI 放 withAnimation，loadAlbums 放独立 Task。

### I-02 分页一次追加 50 行
- 位置：AlbumView.swift:794（withAnimation(sortAnimation) { chapterPageSize = size }）
- 现状：同一动画内插入 50 行，旧行整体位移 + 新行淡入，滚动附近会看到叠影/掉帧；连点会打断上一次布局动画。
- 修法：append 用 .transaction { $0.animation = nil }，只让排序/换页保留 FLIP。

### I-03 滚动命令与手势竞争
- 位置：AlbumView.swift:948-955（DispatchQueue.main.async { withAnimation(adaptive(.smooth)) { proxy.scrollTo(...) } }）
- 现状：动画期间用户一滑就被拽回。
- 修法：scrollTo 不进 withAnimation（或用 Transaction(animation: nil)），一次跳到位；需要「到达感」用高亮闪一下。

### I-04 异步 tab 切换
- 位置：AnchorProfilePage.swift:326-327（withAnimation { tab = t } 后紧跟 Task { await model.switchTab(t) }）
- 现状：chip 先动、列表后跳，两段不同步。
- 修法：内容区加 .animation(adaptive(.snappy), value: model.tab)。

### I-05 拖动阈值反复触发
- 位置：PlayQueueSheet.swift:138 见 P1-08。

### 正确的两处（别改坏）
- BottomDock.swift:291-301：@GestureState 归零 + 松手才写 selection，可中断。
- PlayerView.swift:501-506：抽屉状态驱动、islandBreathe、reduce 降级，可中断。

---

## 6. 覆盖表（02:24 实测）

| 文件 | 行数 | 动效 | 过渡 | 结论 |
|---|---:|---:|---:|---|
| PlayerView | 2630 | 11 | 5 | 仅剩时间数字 P0-08；播放键硬切见 R-04 |
| AlbumView | 1957 | 5 | 4 | toast P0-10、简介 P0-11、分页 I-02 |
| BrowseView | 1155 | 12 | 6 | 基本达标；只剩清除筛选 I-01 |
| BottomDock | 767 | 9 | 0 | 唱片旋转 R-01；双驱动 N-03 |
| HomeSections | 736 | 14 | 0 | DSCrossfade 定义处；withAnimation N-04 |
| ShelfView | 659 | 0 | 0 | 搜索条 P0-04、chips P0-05、空态 P1-01 |
| MineView | 652 | 0 | 0 | 主题 P0-12 |
| AlbumReviewsView | 519 | 0 | 0 | 骨架 P0-13 |
| DownloadView | 1174 | 0 | 0 | 行高 P0-06、数字 P0-07 |
| HomeView | 396 | 0 | 0 | 骨架/分区 P0-02/03 |
| SettingsView | 333 | 0 | 0 | 按钮 P1-02 |
| TrackCommentsPanel | 328 | 0 | 0 | 骨架 P0-13 |
| ios_shellApp | 278 | 2 | 1 | Tab P0-01 |
| MiniPlayerBar / MiniBarSpacer | 261 / 90 | 2 / 2 | 0 | 显隐 P0-09 |
| PlayQueueSheet | 437 | 5 | 2 | 阈值抖动 P1-08 |
| AnchorProfilePage | 418 | 1 | 0 | chip 玻璃 P1-03 |

全仓：71 文件 / 33,487 行；**15 个文件有动效，56 个 0 动效**（其中 HomeView、ShelfView、DownloadView、MineView、SettingsView、AlbumReviewsView、TrackCommentsPanel、HqBooksView、RankListView、SourcesView 这 10 个带加载分支，是必须补的；其余为静态表单/数据层）。
新增 DSCrossfade（HomeSections.swift:37-60）是当前唯一的「30%/50% 分相」实现，建议所有加载态都复用它，不要各写一套。

---

## 7. 执行顺序（小步、可回滚）

1. 第 1 批（半小时，纯加法）：P0-02、P0-03 —— DSCrossfade 已经写好，HomeView 加 3 个 transition 即可；做完首页立刻不再「跳」。
2. 第 2 批：P0-13（复用 DSCrossfade）、P0-10、P0-11（AlbumView 两处）、P0-12（主题）。
3. 第 3 批：ShelfView（P0-04、P0-05、P1-01）—— 全部是 overlay/预留高度/transition，不动数据流。
4. 第 4 批：DownloadView（P0-06、P0-07、P1-05）—— 需要调行内布局，逐行看行高。
5. 第 5 批：P0-09 迷你条常驻化 —— 唯一动结构的，必须真机验证 dock 间隙与热区。
6. 第 6 批：P0-01 Tab 入场淡入、P0-08 播放时间、P1-02/P1-03。
7. 第 7 批：P1-07 把 DSCrossfade 的时长提成 DS.Motion 令牌（要改 DesignTokens，需 Lead 批）。

每批跑三条命令（本次审计未改 .swift，当前应三绿）：
    bash ios/precheck-swift.sh
    bash ios/check-whitelist.sh
    python3 tools/check-token-drift.py

---

## 8. 验收口径

- 打开「减弱动态效果」逐条过 P0：全部应为 150ms 淡变，无位移/缩放/旋转（R-01 是唯一还需要改行为的）。
- 录屏逐帧：Tab 切换、首页首屏、搜索首包、下载完成一集、迷你条出现/消失 —— 五段最容易看到「跳」。
- 数字区：播放时间与下载大小在 1 秒内不应硬切（numericText 后），宽度不应变化（monospacedDigit 已保证）。
- 回归重点：P0-09 改完确认「无播放时不留白、有播放时条与 dock 间隙 6pt」；I-02 改完确认排序仍是 FLIP（行 id 稳定，AlbumView 章节行注释有说明）。

---

## 9. 行号漂移说明

02:04 → 02:24 之间，PlayerView +263 行、AlbumView +46 行、BottomDock +48 行、BrowseView +42 行，全部行号已在本版重算。并行改动仍在进行，**任何一条开工前先执行**：
    grep -n "条目里的锚点" <file>
本报告每个条目都给了可直接 grep 的代码片段（如 "withAnimation { introExpanded.toggle() }"、"TimelineView(.animation"），不依赖行号。
