# X 语料 × 本项目：UI 组件对照与缺口清单

作者：impl-logging · 2026-12-10 · 语料：`docs/research/x-corpus/`（173 帖全文 + 2 份汇总）
范围：UI 组件清单（我们缺哪些交互组件）· 每条引用 @作者 + status id 或文件行号

---

## 一、组件对照表

列说明：**语料做法**＝原帖里的可执行参数；**我们有吗**＝文件:行号；**差距**＝量化；**要不要做**＝做/不做 + 一句理由（iPhone 竖屏 + 单手 + 中文有声书场景为判据）。

| 组件 | 语料里的做法（含参数） | 我们有吗（文件:行号） | 差距 | 要不要做 |
|---|---|---|---|---|
| **Drawer（侧滑抽屉）** | @showheyohtaki 2108769747953488004：「左侧抽屉，屏宽 **40%**，**0.4s** 滑入，页面轻微变暗」；@Kubai087 2117314198430757283：长表单用 Drawer、保留页面参照 | **无**。功能入口已从自绘抽屉改成原生 sheet（`Views/PlayerView.swift:40` 注释「原来是自绘抽屉」），`drawerEntries`（:618）只是 sheet 里的入口列表 | 0 个侧滑容器 | **不做**：iPhone 竖屏右滑是系统返回手势，侧抽屉必冲突；入口已由 5 格底栏 + sheet 覆盖 |
| **Modal** | @showheyohtaki 2108769747953488004：「遮罩 **40%**，**0.3s** 淡入 + 轻微放大」 | `.fullScreenCover` `ios_shellApp.swift:119`；`.sheet` 13 处 | 系统遮罩不可调；无 scale-up | **已有，不做**：系统 modal 的 dim ≈40% 与建议值一致，自定义反而失原生感 |
| **Bottom Sheet** | @showheyohtaki 2108769747953488004：「**40%** 高、**0.4s** 上升、下拉关闭」；@heyrimsha 2117220322164555827：draggable / snapping / keyboard | 自绘 `SheetContainer`（`PlayerView.swift:2407`）+ 系统 sheet；队列面板自己实现拖拽（`PlayQueueSheet.swift:143`，`minimumDistance: 12`） | **无 detents 吸附**（`.presentationDetents` 全仓 0 处） | **要做（P1）**：给 11 个功能面板加 `.presentationDetents([.medium, .large])` + `.presentationDragIndicator(.visible)`，每个面板 **1 行** |
| **Action Sheet** | 语料未给参数（@Kubai087 2117314198430757283 只列决策） | `.confirmationDialog` 3 处：`SourcesView.swift:119`、`MineView.swift:356`、`BackupView.swift:77` | — | 已有 |
| **Popover** | @Kubai087 2117314198430757283：弹层家族审查 | **0 处** | — | **不适用**：iPhone 竖屏无 popover 语义；iPad regular 档再说 |
| **Tooltip** | 同上 | **0 处**；替代品 `.contextMenu` 2 处（`AlbumView.swift:542`、`BookmarksView.swift:68`） | — | **不适用**（无 hover）；长按菜单已是移动端等价物 |
| **Dialog** | @showheyohtaki 2108769747953488004：确认框遮罩 40% / 0.3s | `.alert` 2 处：`AlbumView.swift:368`、`BackupView.swift:74` | — | 已有 |
| **Accordion** | @AdamFard_ 2119810626415370571 提到「手风琴 + 滑杆回弹」 | 书架按源分组展开/收起：`ShelfView.swift:276 isExpanded`、`:370`「展开全部 N 本」 | 无高度动画（展开是瞬变） | **要做（P2）**：展开区 `.animation(DS.Motion.smooth, value: expanded)`（0.42s / 0.86），或 `.transition(.opacity.combined(with: .move(edge: .top)))` |
| **Tabs** | @MSchwaibold 2116172488413425911：玻璃胶囊底栏**高 64pt**、**左右/底各内缩 16pt**、spring **response 0.45 / damping 0.8**、matchedGeometryEffect | 自绘 `BottomDock`（5 格，2.1.0）+ iOS26 `tabViewBottomAccessory`（`MiniPlayerBar.swift:24` 注释） | 高度 56 vs 64；底边上移 `dockRaise = 10`（`BottomDock.swift:266`）；spring 用 `DS.Motion`（0.28/0.9） | **半做（P2）**：只调 `dockRaise 10 → 16` 对齐语料的 16pt 内缩；高度 56 保持（与迷你条/胶囊的几何早已咬合，改 64 会连带 4 处偏移） |
| **Segmented Control** | 语料无具体参数 | 系统 `Picker(...).pickerStyle(.segmented)` 2 处：`ShelfView.swift:36`、`PlayerView.swift:1897`；自绘胶囊 chip：`AlbumView.swift:764 orderChip`、`ShelfView.swift:222 sourceChip` | — | 已有 |
| **Carousel** | @showheyohtaki 2108769747953488004：「右箭头 **0.4s** 移动一格 + 下方位置点」；@AdrianPunk115 article/2100209733567430964：当前卡左出、下一张右入并吸附居中 | 横向 `ScrollView` 3 处（`ShelfView.swift:231/604`、`BrowseView.swift:494`） | **无吸附**（`scrollTargetBehavior` 0 处）、**无指示点**、**无自动播放** | **要做（P1）**：`LazyHStack` 加 `.scrollTargetLayout()`、容器加 `.scrollTargetBehavior(.viewAligned)`，指示点 1 个新组件（±2 行/处） |
| **Swipe Cards** | @AdrianPunk115 article/2099485951701721585：拖动跟随指针、松手吸附、快速左滑换张、与纵向滚动消歧 | `DragGesture` 仅 2 处：`BottomDock.swift:277`（标签栏横向拖动，`minimumDistance` 自定义）、`PlayQueueSheet.swift:143`（面板下拉关闭） | 0 个卡片滑动 | **不做**：有声书没有 Tinder 式卡片场景；拖拽能力已用在"标签栏拖动 + 面板下拉"两个真需求上 |
| **Scroll Snap** | @yupi996 2107735426769551691 六个术语之一；@showheyohtaki 2108065874511077598「用名字点名」 | **0 处** | — | **要做（P2，随 Carousel 一起）**：`.scrollTargetBehavior(.viewAligned)` 即可，**2 行** |
| **Sticky Header** | @pootlepress article/2016893471873798505：筛选器横向滚动并**吸顶**；@yupi996 2107735426769551691：Sticky | **无** `pinnedViews`（0 处）；只有 `safeAreaInset(edge: .bottom)` 底栏 | 分区标题滚走即消失 | **要做（P2）**：首页分区用 `LazyVStack(pinnedViews: [.sectionHeaders])`，标题底加 `DS.Palette.surfaceDim` 不透底 |
| **Parallax** | @cabbitar 2124559176684704158：三层视差 **4 / 10 / 18pt** 位移；@shushant_l 2086753705203040316：滚动驱动平移/缩放/透明度 | **0 处** `.scrollTransition`（上一轮深挖已给出专辑 hero 的 0.35→0.55 规格） | — | **要做（P2）**：只做专辑 hero 一处，位移 `-0.5×滚动`，**1 个修饰符** |
| **Command Palette（⌘K）** | @twoclipping 2103273003555402193 提到 command palette 作为 morph 目标之一 | **0 处** | — | **不适用**：移动端无键盘工作流；全局搜索已由书架 `.searchable`（`ShelfView.swift:50`）承担 |
| **Toast** | @showheyohtaki 2108769747953488004：toast 属「24 个零件名」之一 | 自绘 2 处：`AlbumView.swift:340 downloadToast`、`:1504 showToast` | 无统一组件、无排队、无退出动画 | **要做（P2）**：抽 `DSToast`（进出 `DS.Motion.snappy` 0.28s，停留 **2.0s**，同类合并） |
| **Skeleton** | @jaimintf 2123786458721116225（10 条原生感规则含骨架屏）；@gabriell_lab 2110711852787539974：结构已知用 skeleton | `DS.Palette.skeletonFill`（`DesignTokens.swift:119`）+ 骨架视图（`AlbumView.swift:163-172`、`ShelfView.swift:633` 等） | 已有；AlbumView 还有 200ms 延迟防闪（`showSkeleton`） | 已有，**不改** |
| **Empty State** | @NiallxYoung 2125835501987099077：先列 default/空/加载/错误/成功 | `SurfaceEmptyState`（`SettingsView.swift:326`）+ `ContentUnavailableView` 12 处 | — | 已有 |
| **Error State** | 同上 | `AlbumView.swift:368` alert、`BrowseView.swift:1339` 错误空态、`episodeHealthBanner`（:1472） | 无统一"错误 = 图标+文案+动作"三件套 | **半做（P2）**：把 3 处错误态收敛到 `SurfaceEmptyState` |
| **Loading State** | @gabriell_lab 2110711852787539974：skeleton / progress / optimistic 三选一；@jaimintf 2123786458721116225：乐观 UI | `ProgressView` 若干；**无乐观 UI**（收藏/加入队列都要等网络） | 0 处乐观更新 | **要做（P1）**：收藏（`AlbumView.swift:253`）与加入队列先改本地再回滚 —— 这两处网络失败可回滚，收益最大 |
| **Progress** | @gabriell_lab：「可测量任务用 progress」 | `ProgressView(value:)`：`HomeView.swift:287`、`DownloadView.swift:1018/1154` | — | 已有 |
| **Stepper** | 语料未提 | 5 处：`PlayerView.swift:1904`（睡N章）、`MineView.swift:316/320` | — | 已有 |
| **Toggle** | 语料未提 | 14 处（设置页为主） | — | 已有 |
| **Slider** | @AdamFard_ 2119810626415370571：滑杆回弹 | 4 处：`PlayerView.swift:427`（进度）、`:1649`、`:1973`（倍速 0.5–3.0 step 0.05） | 无回弹（系统 Slider） | 已有，**不改**：系统滑杆手感优先 |
| **Segmented Capsule** | 语料无参数 | `AlbumView.swift:764 orderChip`（当前态）+ `ShelfView.swift:222 sourceChip` | — | 已有 |

---

## 二、必答四问

### Q1 我们**已经有**的（文件:行号）

Modal `.fullScreenCover` `ios_shellApp.swift:119`；Bottom Sheet `PlayerView.swift:2407`；Action Sheet `SourcesView.swift:119` / `MineView.swift:356` / `BackupView.swift:77`；Dialog `AlbumView.swift:368` / `BackupView.swift:74`；Accordion `ShelfView.swift:276`；Tabs `BottomDock.swift`（5 格）+ `ios_shellApp.swift:119`；Segmented `ShelfView.swift:36` / `PlayerView.swift:1897`；Carousel（横向滚动雏形）`ShelfView.swift:231`；Toast `AlbumView.swift:340`；Skeleton `DesignTokens.swift:119`；Empty `SettingsView.swift:326`；Error `BrowseView.swift:1339`；Progress `HomeView.swift:287`；Stepper `PlayerView.swift:1904`；Toggle 14 处；Slider `PlayerView.swift:427`；Capsule chips `ShelfView.swift:222`。

### Q2 缺但对音频 App 有用（按优先级）

| 优先级 | 缺口 | 为什么对**有声书**特别有用 | 最小实现 |
|---|---|---|---|
| **P0** | Bottom Sheet 的 **detents 吸附** | 播放页 11 个功能面板（`PlayerView.swift:62` 的 `PlayerSheet` 枚举）现在只能全屏或自绘高度，用户想"半屏边听边调"做不到 | `.presentationDetents([.medium, .large])`，每面板 1 行 |
| **P1** | Carousel **吸附 + 位置点** | 首页"继续收听/推荐"横向卡片滑到一半停住，看不出有几张 | `.scrollTargetLayout()` + `.scrollTargetBehavior(.viewAligned)` + 3pt 指示点 |
| **P1** | **乐观 UI** | 收藏/加队列在弱网点完要等 1–2 秒才有反馈（我们做过两次"点了没反应"的坑） | 本地先改 `@State`，失败回滚 + toast |
| **P2** | **Sticky 分区标题** | 首页 5 个分区（继续听/推荐/热门…）滚到第 3 屏就不知道自己在哪 | `LazyVStack(pinnedViews: [.sectionHeaders])` |
| **P2** | **Toast 统一组件** | 现在两套自绘 toast，时长/动画不一致 | `DSToast`：0.28s 进出、停留 2.0s |

### Q3 语料「7 个模板」分别对应什么组件

| # | 模板（`X-帖子汇总.md:9-15`） | 对应组件 | 我们没有的 |
|---|---|---|---|
| 1 | 滑动卡片 | Swipe Cards | ✅ 没做（判定不做） |
| 2 | 轮播 | Carousel | ⚠️ 有雏形，缺吸附/指示点 |
| 3 | 抽屉 | Drawer（移动端接近全屏 + 下滑关闭） | ✅ 侧抽屉没做；**下滑关闭的 Bottom Sheet 已有**（`PlayQueueSheet.swift:143`） |
| 4 | 动画规格 | Button 状态 + 时长 150–250ms | ⚠️ 有 `DS.Motion`；**缺 loading/disabled 的统一态** |
| 5 | 滚动叙事 | Scroll-driven / Parallax / Sticky | ❌ 三项全缺（`scrollTransition` 0 处） |
| 6 | Liquid Glass | 材质层 | ✅ 已有两档：`dsGlass` / `liquidGlass`（`DesignTokens.swift`） |
| 7 | 状态与组件 | default/empty/loading/error/success/disabled | ⚠️ 前 4 有，**success 与 disabled 没有统一表达** |

**结论**：7 个模板里，我们**完整具备 2 个**（抽屉类下滑关闭的 sheet、Liquid Glass），**部分具备 3 个**（轮播、动画规格、状态），**完全缺失 2 个**（滑动卡片＝不需要；滚动叙事＝值得补 1 处）。

### Q4 音频 App 特有、语料没提、我们应该有的

| 组件 | 我们有吗 | 判定 |
|---|---|---|
| 章节列表（分页 100/200/300 + 播放置顶） | `AlbumView.swift`（`orderedEpisodes` + 分页 + `playingRow`） | 已有 |
| 进度条（可拖 + 剩余时间） | `PlayerView.swift:427` Slider + `DS.Font.mono` | 已有 |
| 倍速选择（0.5–3.0 step 0.05） | `PlayerView.swift:1973` | 已有 |
| 定时关闭（按时长/按章 + 渐弱） | `PlayerView.swift:1897/1904` + `SleepTimerController` | 已有 |
| 音效面板（DSP 链） | `PlayerSheet.effects` + `AudioEffects`（Actual 第 7 个文件） | 已有 |
| 播放队列（拖拽排序 + 置顶下一集） | `PlayQueueSheet.swift`（DragGesture 12pt + matchedGeometryEffect） | 已有 |
| 书签（记此刻 + 备注） | `PlayerSheet.bookmark` + `BookmarksView.swift` | 已有 |
| **睡眠倒计时浮标** | ❌ | **建议做**：迷你条/播放页显示「剩余 23:41」，每秒刷新一次（等宽数字），只在定时开启时出现 |
| **AB 复读（听书刚需）** | ❌ | **建议做**：章节内 A/B 两点 + 0.25–2.0× 循环；语料完全没有，但听书用户高频 |
| **片头片尾可视标尺** | ⚠️ 只有秒数输入（`setup` 面板） | **建议做**：进度条上画 2 段色块（`primary ×0.35`），比填数字直观 |
| **长按倍速（播放中）** | ❌ | **建议做**：长按播放键 = 2×，松开回原速（播客类通用手势） |
| 锁屏/Now Playing 控件 | `MediaPlayer` + `BackgroundSession`（Actual） | 已有 |

---

## 三、Top 5（投入产出比）

| # | 事项 | 投入 | 产出 |
|---|---|---|---|
| **1** | Bottom Sheet 加 `.presentationDetents([.medium, .large])` | 11 个面板各 1 行 | 播放页终于能"半屏边听边调"，直接影响高频操作 |
| **2** | Carousel 吸附 + 位置点 | 3 处各 2 行 + 1 个小组件 | 首页横向卡片不再"滑一半停住" |
| **3** | 收藏/加队列乐观 UI | 2 处各 ~10 行 | 干掉"点了没反应"的体感（真机弱网最明显） |
| **4** | 睡眠倒计时浮标（音频特有） | 1 个 view + 1 个 timer | 定时功能从"开了但看不见"变成可感知 |
| **5** | 首页分区标题吸顶 | 1 个 `pinnedViews` 参数 | 滚到第 3 屏还知道自己在哪个分区 |

> 全部是**加修饰符/加小组件**级别，不动数据层与播放内核；每条都可单独提交、单独回滚。
