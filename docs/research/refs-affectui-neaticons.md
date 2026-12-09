# 参考站拆解 · affectUI + Neat Icons（2026-12-10 01:30 CST）

抓取方式（诚实标注）：
- **neaticons.com**：`moli_fetch(format=markdown, wait=domstable)` 直接成功（/docs、/docs/styles、/react）。
- **affectui.com**：`moli_fetch` 在 JS 模式下**必然 25 秒超时**（站点的 DOMContentLoaded 在 moli 里永不触发；`timeoutSec=180` 也无效，内建 readiness 预算是 25s）。改用 `disableJs: true + wait=domcontentloaded` 后正常拿到服务端渲出的 markdown；`/motion/number-ticker` 单页仍超时（未取到参数，下文不编）。
- 结论：**affectUI 是服务端渲染的静态站**，关 JS 不丢内容。

---

## 一、能落地的手法表

| 手法名 | 它怎么做的（数值/结构） | SwiftUI 可行性 | 具体做法 |
|---|---|---|---|
| **任务行的信息分层**（Agent Inbox） | 每行 = `{id, title, description?, agent, status, startedAt, elapsed, tools, sources, steps[{label,time}]}`；status 四值 `running/waiting/done/failed`；行的四个动作固定为 Approve / Reject / Retry / Open；`steps` **最旧在前**，默认只露最后 2–3 步；作者自己写了红线：「几十个任务用这个，上百个请换表格/搜索」 | ✅ 直接可做 | 下载列表按这个结构补字段：`DownloadRecord` 加 `steps: [(label, at)]`（最多留 5 条）、`retries: Int`；行高 **64pt**，展开后追加 3 行 × **13pt/行距 2pt**；四个动作做成右侧 `Menu` 而不是平铺 4 个按钮（宽度 < 360pt 平铺会挤成 4 个 24pt 热区） |
| **状态机驱动的卡片**（Agent Monitor） | `state: idle\|running\|waiting\|paused\|finished\|failed\|cancelled`（7 值）；卡片三段：**当前步骤 + 计时 + 花费**、**已完成步骤（带工具 logo）**、**需要你 OK 时的原文命令** | ✅ 结构可做，7 值不必照搬 | 我们的 `PlayerState` 5 值已覆盖（`waiting`≈`.error+canRetry`，`finished/cancelled`≈`.stopped`）。把 `stageHint`（取地址→连接→解码→播放）提升成 4 段步骤条：每段 **3pt 高、间距 4pt**、当前段 `ShimmerText` 式光扫 **2s/轮** |
| **Blur Crossfade** | `duration 420ms`、`blur 10px`（容器两端最糊）、`morph: height\|both\|none`；只暴露当前内容，离场内容 `aria-hidden` | ⚠️ 可做但要减配 | SwiftUI 无「容器高度自动 morph + blur」原子 API；拆成：`.blur(radius: 6)` 单程 420ms（**不用 10px**：移动端 10px 会糊成一团），配 `.animation(.easeOut(duration: 0.18), value:)` 收尾；**每屏最多 2 处**（layerEffect 红线），只用在播放键 label（播放→暂停→失败） |
| **Skeleton + Shimmer** | `Skeleton{width,height=12,radius=6,circle}`；`ShimmerText.duration = 2s`/轮；**等待 < 300ms 不要显示骨架**（作者明确写「闪一下比不显示更慢」） | ✅ 可做，且我们现在是反例 | ① 加 300ms 延迟门：`loading` 持续 < 300ms 不渲染骨架；② 全屏骨架**共享一个** `TimelineView(.animation(minimumInterval: 1/30))` 计算光带 `offset`（不要每个 cell 各自动画，2000 cell 会炸）；③ 光带 = 宽 **40%**、白 0.06、周期 **2.0s**、线性无缓动；④ 减弱动态效果 → 静态 `Layout.skeletonFill` |
| **Line ↔ Solid 状态切换**（Neat） | 同网格、同尺寸、同位置的两种风格，**切换时物不动**；规则：Line = 常态/导航/列表，Solid = 选中/激活 | ✅ SF Symbols 原生支持 | 统一走 `Image(systemName:).symbolVariant(isActive ? .fill : .none)`（`BottomDock.swift:536` 已在用），**禁止**用 `play`/`play.fill` 这种手写名称对（换符号名会因光学尺寸不同产生 0.5pt 跳动） |
| **24px 网格 / 1.5px 描边 / 16·20·24·32 四档** | 24 网格、1.5 描边（仅 24 时）、四档尺寸「让描边落在整像素」 | ⚠️ 部分可做 | SF Symbols 没有描边宽度（只有 9 档 weight），所以**只能对齐尺寸档**：icon 尺寸只允许 4 档 = **16 / 20 / 24 / 32pt**，weight 只允许 **3 档** = `.regular(16/20)`、`.medium(24)`、`.semibold(32)`。我们现状是 6 种字号 × 语义字号混用（见问题 3） |
| **Duotone / Twotone 40% 第二层** | 主形填当前色 40% 作副层，第二层同色 40%，两层都跟 `currentColor` | ✅ 用 `.hierarchical` 最接近 | `symbolRenderingMode(.hierarchical)` 的次级层自带 ~33–50% 透明 = 命中 40%；规则：**内容型图标用 `.hierarchical`，工具栏/标签栏保持 `.monochrome`**（hierarchical 在 11pt 小尺寸会糊） |
| **currentColor 继承** | 图标不写死色，取父级文字色 | ✅ | 统一 `.foregroundStyle(DS.Palette.*)`；我们现存 `.foregroundStyle(.secondary)`（系统色）与 DS 色混用 → 深色主题下会偏灰，见问题 3 |
| **Hover 动画（trigger=parent / speed / knockout / 尊重 reduced-motion）** | 悬停才播放，默认渲染静态帧；`trigger="parent"` 让父按钮悬停时播 | ⚠️ iOS 无 hover，但有更强的对应物 | 用**状态驱动**替代 hover：① 播放/暂停 → `.contentTransition(.symbolEffect(.replace))`（已用：`PlayerView.swift:501`、`BottomDock.swift:631`）；② 下载完成 → `.symbolEffect(.bounce, options: .speed(1.4), value: doneCount)`；③ 下载中 → `.symbolEffect(.variableColor.iterative, options: .repeating, isActive: isDownloading)`（仅对分层符号有效，如 `arrow.down.circle`） |
| **图标语义（装饰 vs 独立）** | 挨着文字的图标对读屏隐藏；独立按钮必须给名字 | ✅ | `Icon` 包装默认 `.accessibilityHidden(true)`，按钮形态强制传 `label:`；我们现在 49 个 `Image(systemName:)` 里只有一部分显式给了 `.accessibilityLabel` |
| **RTL 只翻箭头** | 箭头/chevron/返回在 RTL 翻转，其余不翻 | ⛔ 不适用 | 全中文界面无 RTL；可留一行 `.flipsForRightToLeftLayoutDirection(true)` 给 `chevron.right`（成本 0，不做也行） |
| **WebGL 折叠色背景 / Tilt 3D**（Iris/Lagoon/Apricot Gradient、Tilt Card） | 实时 WebGL 画"折叠色"，均匀铺色 + 深色版；卡片随指针 3D 倾斜 + 跟随高光 | ⛔ 不做 | iOS 对应物是 Metal shader / `Canvas`，会吃掉「每屏最多 2 个 layerEffect」的全部预算，且与 liquidGlass 默认关的纪律冲突。替代：**静态** 双层 `LinearGradient`（DS.Palette 两色）+ `.blur(radius: 40)` 垫底，0 shader、0 帧计算 |
| **Number Ticker（odometer 数字滚动）** | 首页文案：每位数字滚到新值、进入视口从 0 计数（**详情页抓取超时，未取到时长/缓动参数 → 不编**） | ⚠️ 可做但收益低 | 我们只有「播放量/集数」两处数字，已用 `.monospacedDigit()` 保证不抖；逐位滚动要做 10 个 `Text` + `mask` + `offset` 插值，**建议不做** |

---

## 二、三个问题的直接回答

### 1. affectUI 的组件结构（不是视觉），能借鉴到专辑页 / 下载列表吗

**能，而且结构比视觉值钱。** 它的共同骨架是固定的四层：

```
卡/行 = ①标识（谁/什么） + ②一句话现状（description） + ③状态标签（4 值枚举）
       + ④关键计数（tools/sources → 我们的 集数/大小/重试次数）
       + ⑤可展开的历史（steps，最旧在前，默认露 2–3 条）
       + ⑥收敛的动作集合（固定 4 个：主操作/否定/重试/打开）
```

- **下载列表**：现在 `DownloadRecord` 只有 state/progress/大小，用户不知道「为什么卡住」。补 `steps`（最近 5 条：开始/连接/断线重试/完成）后，展开就是 affectUI 那条 `steps` 列表；
- **专辑页信息区**：他们「④关键计数 + ③状态标签」是并排的一行小字（12pt），不是大段简介 —— 我们现在把 intro 直接铺开，应当把「集数·播放量·完结状态」提成一行 **12pt / 字距 0.2** 的 meta 行，intro 折叠到「简介」按钮后面（默认 2 行 + 「展开」）；
- **状态标签只有 4 个值**（running/waiting/done/failed）是关键纪律：我们的下载有 6+ 状态（排队/下载中/暂停/失败/完成/校验），UI 上应收敛成 4 个用户语义（进行中/等你处理/已完成/失败），内部状态继续留 6 个。

### 2. neaticons 的动画图标，SF Symbols 能不能做出类似效果

**能做出「同类」，但不能照搬 hover 触发。** 它的动画是**悬停触发 + 默认静态**；iOS 没有 hover，正确对应物是**状态变化触发**。

已核实的 iOS 可用性（Apple 文档 JSON 逐个拉过 `symbols/symboleffect/*`）：

| 效果 | iOS 版本 | 我们（17.0）可用 |
|---|---|---|
| `.bounce` / `.pulse` / `.variableColor` / `.scale` / `.appear` / `.disappear` / `.replace` | **17.0** | ✅ |
| `.breathe` / `.rotate` / `.wiggle` | 18.0 | ❌（除非 `if #available(iOS 18)`） |
| `.drawOn` / `.drawOff` | **26.0** | ❌ |

落地三条（我们已在用 1 条）：
1. 播放→暂停：`.contentTransition(.symbolEffect(.replace))` —— **已在** `PlayerView.swift:501`、`BottomDock.swift:631`；
2. 下载完成：`.symbolEffect(.bounce, options: .speed(1.4), value: finishedCount)`，只在 `finishedCount` 增加时触发一次；
3. 「下载中」：`.symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: isDownloading)` + 符号必须选分层款（`arrow.down.circle`），普通款 `variableColor` 无效果。

### 3. 图标体系不一致的地方（现状审计）

| 问题 | 证据 | 影响 | 修法 |
|---|---|---|---|
| **字号体系混用**：DS 固定 pt 与语义字号并存 | `DS.Font.display/headline/title/body/footnote/minimum` 共 22 处 vs `.title3`(6) `.caption`(6) `.subheadline`(3) `.headline`(2) | 同一行里两个图标的视觉重量不同（DS 不随 Dynamic Type，语义字号随） | icon 一律用 `DS.Font.*`；列表行内 icon 固定 `DS.Font.footnote`(13)、按钮 icon `DS.Font.title`(17)、空态 `DS.Font.display`(28) |
| **同名语义三种写法** | `xmark` / `xmark.circle` / `xmark.circle.fill` 各 1 处；`play.fill` + `play.circle.fill`(2) + `play` 混用 | 关闭按钮在三个页面长得不一样 | 定死：行内清除 = `xmark.circle.fill`；弹层关闭 = `xmark`；播放 = `play.fill`/`pause.fill` + `.symbolVariant`，**不再用 `play.circle.fill`** |
| **渲染模式缺席** | 全仓 `symbolRenderingMode` **0 处** | 多色/分层信息丢失，全靠单色 | 内容型图标 `.hierarchical`，工具栏 `.monochrome` |
| **颜色来源混用** | `.foregroundStyle(.secondary)` 与 `DS.Palette.onSurfaceVariant` 并存 | 深色主题下偏灰、与 DS 色板不一致 | 统一 `DS.Palette.*`（token-drift 目前不查这个，属于隐性漂移） |
| **weight 档位过多** | `.font(DS.Font.body.weight(.semibold)` 3 处、`.title3.weight(.semibold)` 2 处，另有 regular/medium | 同屏图标粗细不齐 | 只允许 `.regular` / `.medium` / `.semibold` 三档，且由尺寸决定（16/20→regular，24→medium，32→semibold） |
| **缺读屏语义** | 49 个 `Image(systemName:)` 中仅少数带 `.accessibilityLabel` | VoiceOver 会读出符号名（"chevron right"） | 统一 `Icon` 包装：默认 `accessibilityHidden(true)`，按钮形态强制 label |

---

## 三、给 Lead 的三条结论

1. **affectUI 值得抄的是「卡片的六段结构」和「状态只给 4 个值」**，不是它的渐变背景；直接补进 `DownloadRecord` 的 `steps` 与 4 值状态映射即可，改动量 1 个文件。
2. **icon 动画只做 3 处**（播放/暂停 replace 已在、下载完成 bounce、下载中 variableColor），iOS 17 足够；`.breathe/.rotate/.wiggle` 要 iOS 18，`.drawOn` 要 26，别碰。
3. **图标体系当前是"六种字号 + 三种关闭图标 + 零渲染模式"**，收敛成 4 档尺寸 / 3 档 weight / 2 种渲染模式即可，属于纯机械替换，不需要新依赖。
