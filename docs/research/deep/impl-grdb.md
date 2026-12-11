# 深度研究：无障碍（第 10 类）+ AI 交互映射（第 11 类）+ 设计系统结构

作者：impl-grdb
快照时间：2026-12-10 02:32（DesignTokens.swift 在审计期间被并发修改；本文以当前工作树为准）
范围：动态字号 / 情境性能力受限 / 减弱动态 / 键盘焦点 / 非纯色编码 / 镜像布局；第 11 类 8 项映射；令牌结构。
方法：每条至少读「定义处 / 调用处 / 一个看似相关但其实无关处」；注释与代码逐条对照；数值来自源码字面量、Apple HIG 公开表、dinggao.design 页面源码；抓不到的写「无公开数据」。

## 0. 结论

- 最大缺口是动态字号：DS.Font 的 9 个名字全部是固定 Font.system(size:)，232 处使用；@ScaledMetric 0 处；AX5 下文字不放大。63 处 lineLimit(1) 与 48 处 frame(height:) 会在系统文字样式放大时截断/压字。
- 减弱动态已接近完整：51 处 adaptive、34 处 withAnimation，当前无裸调用；AlbumView.swift:1390 已改成 adaptiveNonNil。reduced 统一 150ms easeInOut。
- 设计系统：Palette 32 个色值里 14 个是组件/图像专用色；Theme.accent（约 53 处）与 DS.Palette.primary（46 处）是同一色两条路径；onSurfaceVariant 195 / onSurface 26；.secondary 20 / .tertiary 15 仍绕过令牌；死令牌 DS.Font.mono、DS.Motion.curve、DS.Glass.Row.compact 各 0 处（最后一项被 token-drift 漏扫）。
- 第 11 类：3 项强映射（可调节自主性、人在回路、上下文显性化），3 项弱映射（混合主动性、信任校准、差异审阅到备份），2 项不适用（幽灵文本、生成式界面）。

---

## 1. 动态字号（核心）

### 1.1 定义

系统字号从 xSmall 到 AX5 时，文字、行高、可点区域一起放大；用户不需要放大镜读标题、作者、章节名。解决「视力下降/强光下 18pt 正文实际只有 6pt 可读」，不是加粗。

### 1.2 取证（三处）

定义处 DesignTokens.swift:19–47：
    static let hero        = SwiftUI.Font.system(size: 36, weight: .semibold)
    static let display     = SwiftUI.Font.system(size: 28, weight: .bold)
    static let headline    = SwiftUI.Font.system(size: 22, weight: .semibold)
    static let title       = SwiftUI.Font.system(size: 18, weight: .semibold)
    static let body        = SwiftUI.Font.system(size: 18, weight: .regular)
    static let subheadline = SwiftUI.Font.system(size: 15, weight: .regular)
    static let footnote    = SwiftUI.Font.system(size: 13, weight: .regular)
    static let caption     = SwiftUI.Font.system(size: 13, weight: .medium)
    static let minimum     = SwiftUI.Font.system(size: 11, weight: .medium)
Font.system(size:) 是固定点数，不随 Dynamic Type 缩放。全仓 DS.Font 232 处；系统文字样式 196 处；@ScaledMetric 0 处。

调用处：只有两个屏幕夹紧——PlayerView.swift:2418 与 PlayQueueSheet.swift:267 的 dynamicTypeSize(...accessibility5)；PlayerView.swift:1963/2078 有 isAccessibilitySize 分支；BottomDock.swift:558 在 accessibility 字号下把固定高度改成 nil（好示范）。

看似相关但无关：Layout.swift:19 的 coverSize 是封面几何；BottomDock.swift:628/636/785 的 .font(.system(size: side * 0.4)) 是唱片/播放键几何。它们不该跟随 Dynamic Type 放大到 3 倍，否则顶破底栏；只有文字和文字容器要缩放。

注释与代码不一致：
- DesignTokens.swift:19 注释写「HIG 默认 17 / 最小 11」，代码是固定 system(size:)，不会跟随系统字号。
- Layout.swift:78–86 注释说 iOS 17–25 safeAreaInset 系统自动抬高内容；MiniBarSpacer.swift:4–9 明确说容器会吃掉 inset、内部 ScrollView 不一定继承，且实际有页面级 spacer。两条注释矛盾，以 MiniBarSpacer 行为为准。

### 1.3 对标数值

Apple HIG Typography 的 AX5 公开表：

| 样式 | Large | AX5 | 倍数 |
|---|---:|---:|---:|
| Large Title | 34 | 60 / 行高 70 | 1.76× |
| Title 1 | 28 | 58 / 68 | 2.07× |
| Title 2 | 22 | 56 / 66 | 2.55× |
| Title 3 | 20 | 55 / 65 | 2.75× |
| Headline | 17 | 53 / 62 | 3.12× |
| Body | 17 | 53 / 62 | 3.12× |
| Callout | 16 | 51 / 60 | 3.19× |
| Subhead | 15 | 49 / 58 | 3.27× |
| Footnote | 13 | 44 / 52 | 3.38× |
| Caption 1 | 12 | 43 / 51 | 3.58× |
| Caption 2 | 11 | 40 / 48 | 3.64× |

结论：AX5 正文 53pt / 行高 62pt。DS.Font.body 当前 18pt，按语义会到 53pt（2.94×）；caption 13→43pt。

dinggao.design：页面源码中 cubic-bezier(0.22,1,0.36,1) 出现 25 次（动效曲线，不是字号）；本项目 DS.Motion.curveShort/curveBase 已是同一曲线 300/500ms（DesignTokens.swift:250–252）。字号无公开数值，采用 Apple HIG。

### 1.4 差距量化

- 232 处 DS.Font 不缩放；196 处系统样式会缩放。
- 0 处 @ScaledMetric；2 个屏幕做了夹紧。
- 63 处 lineLimit(1)（当前工作树；任务书的 89 是改动前统计）。
- 48 处固定 frame(height:)（Views；含骨架/进度条等非文字 30+）。
- 9 个 DS.Font 名字里 title/body 都是 18、footnote/caption 都是 13，实际只有 7 个尺寸。
- DS.Glass.Row.md = 40（DesignTokens.swift:465–470）；AX5 caption2 40pt + 行高 48，40pt 容器必压字；hitTarget 44 同理。

### 1.5 迁移规格

令牌映射（DesignTokens.swift）：

| 旧令牌 | 当前值 | 改成 | AX5 结果 |
|---|---:|---|---:|
| hero | 36 | @ScaledMetric(relativeTo: .largeTitle) 36 | 约 64pt |
| display | 28 | .title + bold | 58pt |
| headline | 22 | .title2 + semibold | 56pt |
| title | 18 | @ScaledMetric(relativeTo: .body) 18 + semibold | 约 56pt |
| body | 18 | .body（17；差 1pt）或 ScaledMetric | 53pt |
| subheadline | 15 | .subheadline | 49pt |
| footnote | 13 | .footnote | 44pt |
| caption | 13 | .footnote medium 或 .caption（12） | 43–44pt |
| minimum | 11 | .caption2 | 40pt |

优先直接换语义样式（0 调用点改动）；只有 36/18 等非标准档用 @ScaledMetric。DS.Font.mono 0 使用，删除。

文字容器：有 Text 就不能固定 height；只有纯图形/进度/骨架可以固定。必须放开（当前 40/44/48 且含文字）：
- BrowseView.swift:461 搜索框、:826 筛选 chip、:858/921 工具条 → minHeight: DS.Glass.Row.md
- ShelfView.swift:199、AnchorProfilePage.swift:333、PlayerView.swift:717 → minHeight
- AlbumView.swift:695/725/759、RecommendPrefsView.swift:92/141（按钮 44）→ minHeight 44
- MiniBarSpacer 已按 effectiveHeight 变高；MiniPlayerBar 已是 minHeight 60，仅 collapsed 48 固定（无文字，允许）。
保留固定：进度条 3pt（PlayerView:444）、骨架 12pt、评分条 6pt、分割线 1pt、封面/海报/唱片几何、BottomDock 图形。

lineLimit 判定（63 处）三类：
1. 内容标题必须放开 2 行（约 24 处）：ShelfView:523、HomeView:284、AlbumView:1311/1319/1338、DownloadView:1239、BookmarksView 书名、BrowseView:1350、HomeSections:715、DiscoverFeed:725。写法：.lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)。
2. 次要信息保持 1 行但容器长高（约 20 处）：作者、来源、集数、时间；不要 minimumScaleFactor（会再缩小无障碍文字），用 minHeight + 省略。
3. 纯装饰/图标/角标保持 1 行（约 19 处）：chevron、badge、chip、dock 标签；chip 在 AX 字号下夹紧到 .accessibility3，或允许 2 行并加 8pt 内边距。

夹紧策略：只对底部 chrome 与横向工具条夹紧到 .accessibility3（BottomDock、MiniPlayerBar 标题、Browse 筛选条、RankList tab、CategoryTiles 标题）；正文页不要夹紧。

降级：大字号全部跟随；横向 chip 换行或横滚；列表行高由 minHeight 自然增长。减弱动态不受字号影响；低性能无额外成本（静态 ScaledMetric，不在 body 内反复算 UIFontMetrics）。

### 1.6 AX5 预测

会明显变高：
- 首页：分区标题 22→56、书卡标题 18→56（2 行 +62 行高），总高约 +40–60%。
- 书架/最近/书签/关注：标题 2 行，PanelRow 64 → 69–80，列表 +25–40%。
- 专辑章节：每行 44–72 → 100–140，约 +50%。
- 下载管理：书名/集名/状态三行放大，行高约 +45%。
- 播放页：已夹在 AX5，靠 minHeight 撑开，仍可滚动。
- 设置/推荐偏好：Form 自动增长；chip 64/76 minWidth 会截断长标签（4 字在 AX5 约 172pt）。

会溢出/截断：
- 40pt 固定工具条/搜索框/筛选 chip：AX5 文字 40–53pt，垂直溢出 0–13pt，水平截断。
- 44pt 按钮：caption2 40pt + 上下 padding > 44，压字。
- 分类 tile 标题 lineLimit(1)（CategoryTiles:151）截断。
- 底部 dock 标签（BottomDock:539）1 行放不下；夹紧或只留图标。
- 排行 tab / 来源 chip：横滚可救，但固定 40 高会压字。

不会崩：SwiftUI 固定 frame 只裁剪/溢出；真正风险是读不到字和点击区错位。

### 1.7 风险与验证

风险：语义样式与设计值差 1–2pt（body 18→17、caption 13→12），需设计确认；可 ScaledMetric 保原值。固定高度放开后工具条/底栏可能变高；按夹紧名单逐屏确认。AX5 横向 chip 换行需保持点击区 ≥44。

验证：Preview 注入 .environment(.dynamicTypeSize, .accessibility5) 逐页截图 10 页；UI 测试断言 20 个书名/集名未截断；用 xcrun simctl ui 切 AX5；单测遍历 DS.Font 断言 AX5 字号 > Large ×2.5，防回退。

---

## 2. 设计系统结构

### 2.1 盘点

Palette 32 个色值（DesignTokens.swift:110–202，33 个 symbol 含 discVeil 函数）：
- 语义核心 13：primary/onPrimary/primaryContainer/onPrimaryContainer/surface×3/onSurface/onSurfaceVariant/outline/skeletonFill/pillFill。
- 图像/Hero/Dock 组件色 14：onIllustration、watermark、scrim、contentShadow、pageScrim、onHeroStrong/Soft/Accent/Inverse/InverseSoft、scrimDeep、coverRing、avatarRing、discVeil/discRing。
- 状态 6：error/success/warning/successSoft/warningSoft/warningStrong。

使用量：onSurfaceVariant 195、onSurface 26；.secondary 20、.tertiary 15；Theme.accent 约 53、DS.Palette.primary 46。
硬编码：Color(uiColor:) 19 处（含注释，实际约 15）：BrowseView:199/464、SourcesView:284、PlayerView:2243 的 TODO(design) darkGray；Color.green/orange 在 AlbumView:1358/1364，而上一行注释正说不要写死 Color.green；Color.indigo/black 渐变在 PlayerView:2196、BottomDock:785。
死令牌/假阳性：DS.Font.mono 0、DS.Motion.curve 0、DS.Glass.Row.compact 0；token-drift 之所以 PASS，是因为 BottomDock.swift:16 的注释里有 .compact，脚本把注释当使用。

### 2.2 语义重叠

| 重叠组 | 证据 | 问题 |
|---|---|---|
| primary / Theme.accent | Palette.primary 返回 Theme.accent（:112）；53 / 46 处 | 同色两条路径，审查/替换改两遍 |
| onPrimaryContainer / primary | 两者都返回 Theme.accent（:112/:117） | 名不同值相同，3 处使用 |
| onSurface / onSurfaceVariant / .tertiary | 26 / 195 / 15；无 tertiary 令牌 | 第三级文字绕过令牌，无法统一高对比度 |
| scrim / pageScrim / scrimDeep | 0.55 / 0.35 / 0.62（:148/:163/:185） | 三个 scrim 语义接近，命名不表场景 |
| onHeroStrong / Soft / Accent | white / 0.78 / 0.92（:172–175） | 三个 hero 文字色，缺对比度测试 |
| success / successSoft / warning / warningSoft / warningStrong | 系统色 + 0.15/0.85 | 状态成对，但 AlbumView 仍硬编码 Color.green/orange |

### 2.3 收敛方案

1. 新增 DS.Text（1 个文件，替换约 235 处）：textPrimary = .primary、textSecondary（复用现有动态高对比实现）、textTertiary = .tertiary。迁移 onSurface→textPrimary、onSurfaceVariant→textSecondary、20 处 .secondary + 15 处 .tertiary。
2. Theme 私有化（53 处）：Theme.accent 全换 DS.Palette.primary；Theme 只留在 ThemeStore 内部。
3. 拆 Palette（32 → 18 语义 + 14 组件）：hero/dock/coverRing/avatarRing/discVeil/discRing/contentShadow/pageScrim/scrimDeep/onIllustration/watermark 移到 DS.Component 或 DS.Hero。
4. 删除/合并：onPrimaryContainer（=primary，3 处改 primary）、DS.Font.mono、DS.Motion.curve、DS.Glass.Row.compact；skeletonFill/pillFill 改名 surfaceSkeleton/surfacePill。
5. 修 token-drift：只扫代码（去 // 与 /* */）、按族限定（Palette./Motion./Font.），函数令牌加白名单；否则 .compact 会永久掩盖死令牌。
6. 对比度矩阵：对 (textPrimary,surface)、(textSecondary,surface)、(onPrimary,primary)、(onStatus,statusSoft) 做 WCAG AA：正文 ≥4.5:1、大字 ≥3:1；目前无自动检查。

### 2.4 风险与验证

- 替换 Theme.accent 53 处可能漏主题切换路径：先 grep 列全，再跑 4 套主题截图对比。
- 拆 Palette 会动大量 import 名：保留 DS.Palette 转发别名一个版本，下版删除。
- 扫描器改完先跑存量：确认 mono/curve/compact 被报出，再修代码。
- 对比度脚本解析 RGB（含动态 UIColor 的 light/dark/high-contrast 三态），输出低于阈值的组合。

---

## 3. 第 10 类其余五项

### 3.1 情境性能力受限

1. 定义：源不支持搜索/播放/下载、网络断开、登录失效时，界面提前隐藏/禁用入口，而不是让用户点进去等失败。
2. 取证：定义 SourceItem search/detail/audio/download（SharedBridge.swift:810–836）；调用 BrowseView.swift:101 只列 search 源、PlayerView.swift:1746 换源要求 detail && audio、SourcesView.swift:370 能力文案；AlbumView.swift:315/564 对无音质档位 disabled；离线兜底 CategoryBrowse.swift:581、HomeSections.swift:255。看似相关但无关：Layout.isLarge/isPad（Layout.swift:11–16）是宽度断点，不是能力。
3. 对标：无公开数据；搜索硬超时 9s、详情 18/32s，离线用户最多等 9–32s 才见错误。
4. 差距：无系统级网络探测（无 NWPathMonitor，白名单未含 Network）；下载/音质入口未全部按能力矩阵禁用；失败后无全局离线状态。
5. 规格：SourceItem 增加 UI 门控（download/audio 不可用 → opacity 0.4 + 一行原因，点击不进入）；请求层连续 2 次失败/10s 显示底部条「网络不可用，已用离线内容」，0.3s 滑入；重试按钮 1.5s 后可点；离线 badge 12pt/0.6 透明。降级：无 Network 权限时只靠失败计数，不假装实时。
6. 风险/验证：错误标记会让功能消失；用 5 原生 + 32 模板源矩阵验证 capability；断网/飞行/弱网三场景录屏。

### 3.2 减弱动态

1. 定义：系统开启减弱动态时，位移/缩放/弹性降级为 150ms 淡入淡出，不硬切、不保留大幅位移。
2. 取证：定义 DesignTokens.swift:232–252（adaptive/adaptiveNonNil + reduced 150ms）；调用 AlbumView.swift:816/855/887 sortAnimation、PlayerView.swift:680 flipAnimation、BrowseView.swift:849；看似相关但无关：BottomDock.swift:700 TimelineView(.animation(minimumInterval:1/30)) 是唱片旋转，不是转场，且 BottomDock.swift:483 已停转。
3. 对标：HIG 无公开时长；本项目 150ms easeInOut；dinggao 的 cubic-bezier(0.22,1,0.36,1) 25 次，本项目 curveShort/Base 300/500ms 已对齐。
4. 差距：34 处 withAnimation 全部有降级（AlbumView:1390 已修）；51 处 adaptive；风险是新代码绕过令牌，没有 CI 禁令。
5. 规格：CI grep 禁止 withAnimation { 与令牌外 .spring/.ease；新动效必须 adaptiveNonNil 或 reduceMotion ? reduced : token；降级统一 0.15s，不返回 nil。
6. 风险/验证：过度淡变失去方向感；逐页开关减弱动态录屏，确认无瞬变、无大幅位移。

### 3.3 键盘焦点可见

1. 定义：外接键盘/Full Keyboard Access 下焦点有 2pt 可见环，Tab 能到达所有操作，Space/Return 可触发。
2. 取证：全仓 .focusable/.focusEffect/.keyboardShortcut/.hoverEffect 0 处；输入框只有 @FocusState（BrowseView.swift:405）；自定义滑动行只有 .accessibilityAction(named:)（PlayQueueSheet.swift:139），那是 VoiceOver 动作不是键盘；看似相关但无关：90 处 accessibilityLabel 是读屏文案，不提供键盘焦点。
3. 对标：HIG 触控 44×44；焦点环无公开统一值，采用 2pt 主题色 + 2pt 内缩；快捷键 Space/⌘1–4/⌘F。
4. 差距：0 个焦点 API；2 个自定义拖拽行键盘不可达；无快捷键。
5. 规格：卡片/行 .focusable(true) + 2pt 环；Space 播放/暂停；⌘1–4 切 Tab；⌘F 打开首页搜索；PanelSwipeRow 增加「更多」菜单承载删除/取消关注；焦点顺序按视觉顺序。
6. 风险/验证：焦点环与玻璃高光冲突；开 Full Keyboard Access + 蓝牙键盘走 10 页，确认 Tab 顺序、无焦点陷阱。

### 3.4 非纯色编码

1. 定义：状态不能只用颜色，必须有图标/文字/形状，色盲用户也能区分。
2. 取证：下载状态有 stateText + stateColor（DownloadView.swift:1241–1243、1315–1332）；播放用 play/pause SF Symbol（MiniPlayerBar.swift:219）；错误用三角图标 + 文案（HomeView.swift:361–364、AlbumView.swift:199–202）；缺口是筛选 chip 选中只换底色（BrowseView.swift:820–838），有 .isSelected trait 但视觉只有颜色。看似相关但无关：discVeil 只改暗角，但唱片旋转 + 播放图标同时存在，不是唯一通道。
3. 对标：WCAG 1.4.1（颜色不作唯一手段）；正文对比度 ≥4.5:1、大字 ≥3:1。
4. 差距：32 个 palette 色值中状态已有文字；筛选/来源 chip 选中 0 个非颜色标记；部分 inline 错误只有红字。
5. 规格：选中 chip 加 12pt checkmark + 1.5pt 主题描边（内缩 1pt）；下载每态加 12pt 图标 + 现有文字；状态文字对比度 ≥4.5:1；错误行图标+文字，不单独用红。
6. 风险/验证：加图标挤占 chip 宽度；3 种色盲模拟截图；对比度脚本检查 4.5:1。

### 3.5 镜像布局

1. 定义：系统语言 RTL 时布局、方向图标、手势方向全部镜像。
2. 取证：全仓无 layoutDirection/semanticContentAttribute；8 处 chevron.right（ShelfView.swift:529 等）；自定义滑动只允许左滑（PlayQueueSheet.swift:144 max(-128,min(0,width))）；BottomDock 拖动按正负方向（BottomDock.swift:279）。看似相关但无关：HStack/leading/trailing 自动镜像只解决容器，不解决图标和手势。
3. 对标：无公开数据；以 iOS RTL 行为为准，方向图标 100% 镜像、手势取反。
4. 差距：0 处 RTL 适配；8 个方向图标、2 个拖拽手势；当前仅中文 UI，但系统 RTL 设置会影响布局方向。
5. 规格：@Environment(.layoutDirection)；RTL 时 translation.width *= -1、动作块改 leading；chevron 加 .flipsForRightToLeftLayoutDirection(true)；ar 伪本地化跑 8 页；测试滑动删除/取消关注从右向左。
6. 风险/验证：手势取反与系统返回手势冲突；RTL 模拟器录屏验证 3 个自定义手势页。

---

## 4. 第 11 类映射

判断原则：产品不是 AI 生成产品；只有「系统替用户做决定」的地方有映射价值——推荐系统、下载管理、书源管理。

| 术语 | 能否映射 | 现状证据 | 判定 | 具体做法 |
|---|---|---|---|---|
| 混合主动性 | 能（弱） | 首页进页自动加载 + 下拉刷新（HomeView.swift:133）+「换一批」（:155）；HomeSections.swift:183 自动 reload | 半成品 | 保持进页 1 次自动 + 手动刷新；不做 10 分钟内自动轮询；「换一批」1 次点击，旧内容 0.42s 淡出、新内容 0.30s 后淡入 |
| 可调节自主性 | 能（强） | 推荐偏好 20 大类/114 细分，单选大类+多选细分+清空（RecommendPrefsView.swift:1–110）；下载 4 档音质 + 2 模式（DownloadView.swift:8/55）；书源启停（SourceSettings.swift:25） | 已有 | 保持 20/114；新增「不感兴趣」单卡反馈（1 tap，5s 撤销）；不做无限权重滑杆 |
| 信任校准 | 能（中） | 偏好说明「按你选的 X 出的」（HomeView.swift:174–180）；标题「为你推荐 · 修真」（HomeSections.swift:557）；无逐本理由、无「不感兴趣」 | 半成品 | 点分区标题弹「为什么推荐」：偏好 + 来源 + 更新时间（≤2 行）；每卡 1 tap「不感兴趣」→ 移除标签并只刷新这一块（≤1 请求，5s 撤销） |
| 人在回路 | 能（强） | 登出确认（SourcesView.swift:119–130）、清缓存确认（MineView.swift:356）、备份导入确认（BackupView.swift:77）；删书签/取消关注/清空下载无确认 | 半成品 | 单条删除用 5s 撤销；批量 >10 条或 >100MB 用 confirmationDialog（N 集/X MB）；清空下载 destructive 按钮延迟 0.5s 可点 |
| 幽灵文本 | 不能 | 无 AI 输入补全；搜索只有热词/预设 chip | 不适用 | 不引入；未来若做搜索建议：200ms 防抖、最多 3 条、40% 灰、Tab 接受、Esc 取消 |
| 差异审阅 | 不能（弱映射备份） | 无生成内容；备份导入只有「导入这份备份？」（BackupView.swift:77），无增删预览 | 不适用 | 备份升级时显示 +N/−N 条变更，0.32s 淡入，确认后写盘；当前不做 |
| 上下文显性化 | 能（强） | 来源胶囊（ShelfView.swift:496）、错误具体原因（AlbumView.swift:199–210）、偏好说明（HomeView.swift:174）、离线兜底（CategoryBrowse.swift:581） | 半成品 | 统一「来源 + 更新时间 + 离线快照」一行：12pt badge、0.6 透明；错误保留 reason，不退回「加载失败」 |
| 生成式界面 | 不能 | 无生成式 UI | 不适用 | 不引入；未来若做，先生成草稿、人工确认后应用 |

---

## 5. Top 5（投入产出比）

1. 动态字号迁移（DS.Font 语义化 + ScaledMetric + 高度/lineLimit 清单）：1 个令牌文件 + 约 12 页，解决 232 处文字不缩放；收益最大、风险中。
2. 删除类 5s 撤销（书签/取消关注）：2 个文件 + 1 个 toast，<100 行；从即时删除变可恢复。
3. 减弱动态 CI 禁令 + 单点修复：当前 34/34 覆盖，加一条 grep 防回归，10 分钟。
4. 破坏性操作摩擦（清空下载/清空缓存加确认，显示 N 集/X MB；destructive 延迟 0.5s）：2 个文件，防误删。
5. Palette/Theme 收敛（Theme.accent→Palette.primary、新增 textTertiary、拆组件色、删 3 个死令牌）：1 个令牌文件 + 53 处替换，降低后续颜色改动成本并修 token-drift 假阴性。

键盘焦点与 RTL 排在 Top 5 外：中文单语 + 外接键盘是小众场景，成本高于当前收益；结构上保留 .focusable 与 RTL 接口，避免以后改布局。

---

## 6. 验证清单

- [ ] AX5 下 10 个主页面截图，无截断；DS.Font 单测断言 AX5 > Large×2.5。
- [ ] 63 处 lineLimit(1) 逐条标注放开/保留/夹紧，保留项补 accessibilityLabel。
- [ ] 减弱动态开/关录屏 10 个转场；grep 无裸 withAnimation {。
- [ ] 3 种色盲模拟 + 对比度脚本 ≥4.5:1。
- [ ] Full Keyboard Access 走 10 页，Tab 顺序正确，Space/⌘ 快捷键生效。
- [ ] ar 伪本地化走 3 个自定义手势页，方向图标镜像。
- [ ] token-drift 去注释后能报出 mono/curve/compact；对比度矩阵全绿。
