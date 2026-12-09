# X 合集 v3：动效名词库 / 物理参数 / 五法则 —— 逐条对照

> research-perf ｜ 2026-12-10 ｜ 语料 `docs/research/x-corpus/X-合集-液态玻璃AI-UI.md`（471 行）
> 本章节范围：`4 名词库（82–101）｜`5.2 动效与物理（121–135）｜`5.5 动效五法则（152–161）。三段**逐行读完**（已核 `5.3` 从 136 行开始、`5.5` 到 161 行结束）。

## 0. 引用与缺口声明

| 项 | 说明 |
|---|---|
| `5.5` 的作者 | 语料只写 `@SmmQian`（`:152`），**没有 status id**。我在 471 行里 grep 过，全文仅此一处署名。所以本文引用五法则时只能给 `X-合集-液态玻璃AI-UI.md:152-161`，无法给帖子链接——这是语料本身的缺口，不是我漏查 |
| `4` 的性质 | 它**不是纯名词表**，是 11 行「资源 → 体量 → 用法」表；真正的中文/英文名词在 `5.2` |

---

## 1. `4 名词库（82–101）：11 个资源逐条判

| 资源 | 体量（原文） | 形态 | 我们该不该纳入 vocab / 该不该用 |
|---|---|---|---|
| **Motion Prompt**（@showheyohtaki，MIT） | 120→192→240→**264 条**，5 包 ×24 条 | 每条 = 动态示范 + 一句释义 + 一句提问模板；可装 skill | ✅ **纳入**。它的「一句释义」正好是 vocab 的词条格式（中/英 + 一句话），264 条可直接做词库骨架 |
| **Dinggao（定稿）** | **168 个**交互动效 | 零依赖单文件 HTML；**AI 复刻包含源码 + 设计约束**；12 个组件 MIT | ✅ 纳入 12 个 MIT 组件的名字；⚠️ 源码是 HTML/CSS，**不能直接搬进 SwiftUI**，只能抄参数 |
| **designspells** | 200–356 个微动效 | 真实 App 细节动效（Apple Music 类） | ✅ 纳入：「先定要加哪一处」的方法论比词条本身值钱 |
| **Kinetics** | 150+ | 附 React 代码 + 提示词 | ⚠️ 代码不可用（React），词条可纳入 |
| **scrolltide** | 300+ 组件 / 600+ 整站 prompt | 复制 prompt 进 Claude/Cursor | ⚠️ 已单独研究过（见 x2 文档），词条不重复纳 |
| **Kites Motion** | 每条一个页面 | **带 React / SwiftUI / React Native / HTML 多版本** + 关键帧图 | ✅✅ **最高价值**：这是唯一直接给 **SwiftUI 代码**的来源。建议列为「动效实现优先查这里」 |
| **jiro.build** | 1200+ 设计提示词 | 英文 prompt | ⚠️ 与动效无关（落地页/仪表盘） |
| **copybook.page** | 提示词合集 | — | ⚠️ 低价值（聚合站） |
| 组件库型（shadcn / 21st.dev / Aceternity / Magic UI / Motion Primitives / react-bits / skiper-ui / snapblocks / Uiverse） | — | React 生态 | ❌ **不纳**：全是 React/web 组件，与 SwiftUI 不同构 |
| 设计风格参考（Refero 2000+ / Component Gallery 2600+ / Minimal / Godly / Mobbin / AppShot / recent.co / DesignMD / VibePrompt） | — | 视觉参考库 | ⚠️ 纳 1 条方法论：「同元素看 2600 种解法」= Component Gallery 的用法 |
| 液态玻璃作品（liquidglassdesign 图库 / feedfolio Prism Spatial UI / Liquid Glass Recorder） | — | 可复刻案例（CC BY 4.0） | ⚠️ 视觉参考；feedfolio 的「弹簧透镜 Tab + 弹性玻璃滑块」与我们 dock 同题，可对照 |

### 建议写进 `docs/design-vocab.md` 的词条（该文件目前**不存在**，需新建）

按「中文｜英文｜一句话定义｜我们的对应实现」四列建表，先落 `5.2` 那 10 个 + 五法则 5 条 + 已提到的 3 个（同心圆角 / 等宽数字 / 防闪烁加载）。**不在本任务内建文件**（跨文件、需 Lead 分配），这里只给清单。

---

## 2. `5.2 动效与物理（121–135）：10 词逐条 + 参数

| # | 词（中/英） | 语料给的参数/定义（121–135 行） | 我们的实现（文件:行号） | 差距 |
|---|---|---|---|---|
| 1 | 可中断动画 / interruptible | 「用户中途反向操作时，动画从当前位置接管，**不跳回起点**」 | `PlayQueueSheet.swift:176` `.updating($live)`（手势位移走 @GestureState，系统打断归零） | ✅ 已达标；但 `:206` `onChanged` 里 `withAnimation` 是伪可中断 |
| 2 | 交错入场 / staggered reveal | **20px → 0**，逐项延迟 | 无（全仓 0 处逐项延迟；`DSCrossfade.row` 是整组一起） | ❌ 缺；建议 `offset(y: 20→0)` + `delay = i * 0.03`（30ms 落在 @shao__meng 的 30–80ms 区间下沿） |
| 3 | 视差／钉住／揭示 / parallax·pin·reveal | 滚动叙事三件套 | 无（`AlbumView` 的融合带是静态渐变，注释明确「不随滚动联动」`AlbumView.swift:1410`） | ❌ 缺；iOS 17 用 `.scrollTransition`，参数见 deep 文档 |
| 4 | 共享元素过渡 / shared element | 列表→详情连续感 | `BrowseView.swift:873` / `PlayQueueSheet.swift:470`（页内 matchedGeometry）；`AlbumView.swift:354`（iOS 18 zoom） | ⚠️ iOS 17 跨页缺 |
| 5 | 形变 / morph（玻璃融合、分离、**颈缩**） | 下拉菜单从按钮里「拉出来」 | `BottomDock.swift:440` `scaleEffect(x: capsuleStretch, y: capsuleSquash)`（x 1.09 / y 0.85） | ✅ 最接近；但**无颈缩（neck）**——两圆相接时的中间收腰我们没有 |
| 6 | 惯性／动量滚动 / momentum | 移动端拖拽 | 系统 `ScrollView` 自带；`BottomDock` dock 拖动无惯性（`onEnded` 直接 rounded 吸附） | ⚠️ dock 拖动缺惯性（`BottomDock.swift:291`） |
| 7 | 橡皮筋 / rubber-band | 边界回弹 | 系统 `ScrollView` 自带 overscroll；slider 无（系统 Slider 有） | ✅ 系统级已覆盖 |
| 8 | 磁吸吸附 / magnetic snap | 滑杆、分页、Dock | `BottomDock.swift:290` `Int(rawSlot.rounded())` —— 是**硬吸附**（无磁吸区） | ⚠️ 缺「磁吸区」：应在 `|dx| < 0.25*slot` 时提前吸附（现在必须过半） |
| 9 | 透镜放大 / lens zoom（tabs 选中态像放大镜滑过） | 苹果 Tab 选中效果 | `BottomDock.swift:428` `.dsGlass(.control, radius: lensRadius, tint: primaryContainer)` —— 是**整块玻璃滑动**，不放大下层图标 | ⚠️ 身份差异：我们的透镜是「滑过去的玻璃」，不是「放大镜」。二选一即可，但别混 |
| 10 | 液态融化 / liquid melt·droplet | 按钮按下、开关跨过中点 | 按下是 `scaleEffect(0.95~0.97)`（缩小），不是融化 | ❌ 缺；真正的 melt 需要 `layerEffect` 或 mesh（超 2 层红线），**不建议做** |

---

## 3. `5.5 动效五法则（152–161）：逐条对照（本节最重要）

### 法则 1「统一重力：所有元素在同一个物理世界，统一 200–300ms 缓动」

**我们的令牌全表（DesignTokens.swift 实测）**：

| 令牌 | 行号 | 参数 | 稳态 ±2% | 是否落在 200–300ms |
|---|---|---|---|---|
| `snappy` | :239 | 0.28 / 0.90 | **194ms** | ❌ **低于下限 6ms** |
| `capsuleLead` | :251 | 0.30 / 0.751 | **232ms** | ✅ |
| `smooth` | :241 | 0.42 / 0.86 | **304ms** | ❌ **超 4ms** |
| `depthIn` | :260 | 0.52 / 0.88 | **368ms** | ❌ **超 68ms** |
| `curveShort` | :280 | timingCurve 0.30 | **300ms** | ✅（贴边） |
| `curveBase` | :282 | timingCurve 0.50 | **500ms** | ❌ **超 200ms** |
| `reduced` | :264 | easeInOut 0.15 | 150ms | ✅（无障碍例外，规范不适用） |
| `DSCrossfade.skeleton` | `HomeSections.swift:52` | 0.18 + delay 0.08 | **260ms** | ✅（上轮已修） |
| `DSCrossfade.content` | `HomeSections.swift:40-43` | 0.30 + delay 0.30 | **600ms** | ❌ **2 倍** |
| `DSCrossfade.row` | `HomeSections.swift:59-62` | 0.22 + delay 0.14 | **360ms** | ❌ 超 60ms |

**改法（数值可直接抄）**：
- `snappy` 0.28 → **0.29**（194→**201ms**，刚进窗）；
- `smooth` 0.42 → **0.41**（304→**297ms**）；
- `depthIn` 0.52 → **0.42 / 0.88**（368→**297ms**）；层次改由 **delay 0.06s** 表达（见法则 3）；
- `curveBase` 500 → **300ms**（它只用于大面积淡入，500ms 在窗外的唯一理由是历史）；
- `DSCrossfade.content` 600 → **280ms**（insert 0.16 + delay 0.12）；`row` 360 → **260ms**（0.16 + 0.10）。

### 法则 2「每个组件有清晰运动身份」

| 组件 | 它现在的身份 | 规范期望 | 判定 |
|---|---|---|---|
| dock 选中透镜 | **滑过去 + 途中拉伸**（`BottomDock.swift:446` `offset(x: lensOriginX…)` + `:440` `scaleEffect(x:1.09,y:0.85)`） | 「滑动的玻璃液滴」 | ✅ **身份清晰且正确**（@motion_conquest `清单:101`「Tab selection is a glass droplet…while dragged」） |
| 迷你条展开/收起 | **高度变矮 + 留白同步**（`MiniPlayerBar.swift:152`，注释「不分两拍」） | 抽屉内收 | ✅ 正确 |
| 网格卡片出现 | **淡入**（`DSCrossfade.row`） | 卡片应该「翻/落」而不是淡 | ❌ **身份混乱 1 处**：卡片是实体，淡入像贴纸。建议 `scale 0.96→1 + opacity`（200ms） |
| 播放页海报 | **FLIP 位移+缩放**（`FlipInModifier`） | 卡片展开 | ✅ 正确 |
| 导航栏/顶栏 | **无动效** | 向内收 | ⚠️ 不是混乱，是空白（不扣分，但也没身份） |

### 法则 3「分层表演：背景层 → 内容层 → 交互层，依次启动」

**我们违反得最明确的一条。** `PlayerView.swift:274-275` 与 `:697-698` 连续两行：
```swift
flipArmed = true
flipSettled = true
```
三个 FLIP 层（封面 `:171`、标题 `:183`、主键 `:525`）在**同一次状态变更**里被触发 → 同一帧启动，只是**落点时间**不同（259/304/368）。规范要的是「依次**启动**」，我们做成了「同时启动、不同时结束」。

**改法**：给三层加**启动延迟**（不是加时长）：封面 delay 0、标题 **0.04s**、主键 **0.08s**；总跨度 80ms < 半拍 250ms，仍然是一个故事。

### 法则 4「先动主角再动舞台：一个界面只有一个主角」

播放页出现时同时发生：①封面 FLIP（位移+缩放）②标题 FLIP ③主键 FLIP ④背景 `ImmersivePosterBackground` 的 `blur(40)` + `scaleEffect(1.2)`（`PlayerView.swift:2164-2165`）⑤sheet 自身上升。**5 个元素**，主角不明。

**改法**：只保留封面为主角（FLIP，232ms）；标题/主键**改为随后 120ms 淡入**（不做位移/缩放）；背景的 `scaleEffect(1.2)` 在 FLIP 期间**固定不动**（现在是静态的，但一旦加视差就会变成第二个主角——保持它静态即可）。

### 法则 5「一次只讲一个故事：一个动效只表达一个动作」

| 我们的写法 | 同时改了几件事 | 判定 |
|---|---|---|
| `DSCrossfade.content` | 旧淡出（0.18）+ 新淡入（0.30，delay 0.30） | ✅ **合规**：这是「旧去新来」一个故事的两相，且分相不重叠 |
| `FlipInModifier`（`PlayerView.swift:2606-2612`） | `scaleEffect` + `offset` + `opacity` **3 个属性一起** | ⚠️ 位移与缩放同属「飞过去」可以算一个动作；**opacity 是第三个故事**。建议把 opacity 拆出去：`armed` 用 120ms 独立淡入，位移段不再动 opacity |
| `CardZoomTransition`（iOS 18 zoom） | 系统控制 position+scale+opacity | ✅ 系统行为，不评判 |
| dock 透镜 | `offset`（前缘）+ `scale`（后缘）+ `dsGlass` 材质 | ⚠️ 两个动作（位移+形变）但是**同一物理动作的两端**（拉伸），可接受；若严格按法则 5 应只留位移 |

---

## 4. 五法则的「总分」

| 法则 | 状态 | 主要缺口 |
|---|---|---|
| 1 统一 200–300ms | **4 处越界**（snappy 194 / smooth 304 / depthIn 368 / curveBase 500 + DSCrossfade 600、360） | 令牌改 4 个数字 + crossfade 改 2 个 |
| 2 运动身份 | 1 处混乱（网格卡片淡入） | 改 scale+opacity |
| 3 分层表演 | **明确违反**（三层同帧启动） | 加 0/40/80ms 延迟 |
| 4 一个主角 | **明确违反**（5 个元素同时） | 砍到 1 主角 + 2 个淡入配角 |
| 5 一个动效一个动作 | 1 处（FlipIn 的 opacity） | 拆出 opacity |

---

## 5. Top 5（按 ROI）

| # | 动作 | 数值 | 触达 | 成本 |
|---|---|---|---|---|
| 1 | 四个令牌收进 200–300ms | snappy 0.29、smooth 0.41、depthIn 0.42、curveBase 300ms | `DesignTokens.swift:239/241/260/282` | 4 个数字 |
| 2 | DSCrossfade 两档收窗 | content 600→**280**（0.16+0.12）、row 360→**260**（0.16+0.10） | `HomeSections.swift:41,56` | 2 行 |
| 3 | FLIP 三层改「依次启动」 | delay 0 / **0.04** / **0.08**s | `PlayerView.swift:274-275,697-698` | 2 处 + 3 个 delay 参数 |
| 4 | 播放页砍成「一个主角」 | 封面 FLIP 232ms；标题/主键改 120ms 淡入（无位移） | `PlayerView.swift:183,525` | 中（要改 FlipInModifier 支持 fadeOnly） |
| 5 | 网格卡片换身份 | `scale .96→1` + opacity，200ms，替代纯淡入 | `DSCrossfade.row` 调用点 | 低 |

**不建议做**：液态融化（melt/droplet）—— 需要 `layerEffect` 或多层离屏，直接撞我们「每屏 ≤2 个 layerEffect」的红线；透镜放大镜效果（lens zoom）—— 与现有「滑动玻璃」身份冲突，二选一，选现有的。