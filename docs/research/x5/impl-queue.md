# x5 仓库吃透：UI 组件库 + 杂项（我负责的 19 个）

> 作者：impl-queue　｜　日期：2026-12-10　｜　方法：GitHub 页面直抓（API 已限流）+ commits atom 取最后提交日。
> 判定词：**直接可用 / 参数可抄 / 结构可抄 / 不适用 / 不可用（license）**。无 license 一律不可用。
> 口径：`pushed` = 默认分支最后一次提交日（atom 首条）；`语言` = 页面文件树确认（package.json / build.gradle.kts / Package.swift）。

## 1. 元数据总表（19/19，全部来自抓取，非记忆）

| # | 仓库 | ★ | License | pushed | 语言 | 判定 |
|---|---|---|---|---|---|---|
| 1 | shadcn-ui/ui | 130,362 | MIT | 2026-12-07 | TypeScript | 结构可抄 |
| 2 | magicuidesign/magicui | 24,134 | MIT | 2026-12-01 | TypeScript | 参数可抄 |
| 3 | IntelliHelper/IntelliHelper-UI | 3 | MIT | 2026-10-20 | TypeScript | 参数可抄（受限） |
| 4 | Ero-Cat/Bento-Homepage | — | — | — | — | **不适用（404）** |
| 5 | Nutlope/hallmark | 68,927 | MIT | 2026-11-11 | TypeScript (Node CLI) | **结构可抄** |
| 6 | thesysdev/openui | 22,042 | MIT | 2026-12-09 | TypeScript + **Swift** | 不适用（架构参考） |
| 7 | founded-labs/react-native-reusables | 8,754 | MIT | 2026-11-17 | TypeScript | 结构可抄 |
| 8 | gorhom/react-native-bottom-sheet | 9,113 | MIT | **2026-05-09** | TypeScript | 参数可抄 |
| 9 | dohooo/react-native-reanimated-carousel | 3,436 | MIT | 2026-11-15 | TypeScript | 参数可抄 |
| 10 | wcandillon/react-native-skia | 8,808 | MIT | 2026-12-09 | TypeScript + C++ | 不适用 |
| 11 | EchoMusicApp/Echo-Music | 3,140 | **GPL-3.0** | 2026-12-08 | Kotlin | 结构可抄（仅交互） |
| 12 | kushagrasinghx/BitChord | 8,282 | **GPL-3.0** | 2026-12-07 | Kotlin | 结构可抄 + 参数可抄 |
| 13 | Vincentwei1021/anything2explainer | 3,999 | **NOASSERTION** | 2026-12-09 | 未确认 | **不可用（license 不明）** |
| 14 | ilyasalmd/controlcentre_id | — | — | — | — | **不适用（404）** |
| 15 | ykhan-5/Falah | 0 | MIT | 2026-10-09 | Swift (SPM) | 结构可抄 |
| 16 | yhy0/FinderX | 3 | MIT | 2026-12-08 | Swift (AppKit) | 参数可抄 |
| 17 | pavanjoshi914/Reframe | 42 | **NONE** | 2026-11-11 | TypeScript (Electron) | **不可用** |
| 18 | codejunkie99/cove | 9 | **NONE** | 2026-05-28 | TypeScript (React) | **不可用** |
| 19 | Ramakm/Solaris-Kombai | 1 | MIT | 2026-05-24 | TypeScript (Vite+shadcn) | 不适用 |

**统计**：MIT 12 / GPL-3.0 2 / NONE 2 / NOASSERTION 1 / 404 2（合计 19）。
**停更提醒**：react-native-bottom-sheet 已 **7 个月**未提交（2026-05-09），cove（2026-05-28）、Solaris-Kombai（2026-05-24）同样停滞；其余 11 个都在近 40 天内。

## 2. 逐个判定与理由

### 2.1 组件库（10 个）

| 仓库 | 判定 | 理由（具体到可抄什么） |
|---|---|---|
| **shadcn-ui/ui**（130k MIT TS） | **结构可抄** | 代码是 React + Radix，不能搬。可抄的是**组件 anatomy 与状态清单**：Dialog/Sheet 的 focus 进出、ESC、背景滚动锁；Command 的模糊过滤 + 键盘上下；Form 的 error 位置约定。我们对应缺口：`BrowseView` 搜索没有键盘上下、自绘面板没有 `scrollDisabled` 锁背景 |
| **magicuidesign/magicui**（24k MIT TS） | **参数可抄** | 全是 CSS/Tailwind 组件，但参数可移植：blur-fade（duration 0.2–0.4s + stagger 0.05）、shine（120° 渐变 + 2s 循环）、marquee（速度 40–80px/s）、number-ticker（每位数 0.3s 滚动）。SwiftUI 侧对应 `.opacity/.offset` 时间轴、`LinearGradient` 遮罩、`TimelineView` |
| **IntelliHelper-UI**（3★ MIT TS） | **参数可抄（受限）** | 唯一价值是它的 Liquid Glass token 表（frost 模糊值、tint 透明度）；3★ 且 2026-10 后无更新，不建议引入概念。**与我们的 `dsGlass` 对照**：它用 Radix 保证 a11y，我们自绘没有 focus 管理 |
| **Nutlope/hallmark**（68.9k MIT） | **结构可抄** | 见 §3 单答。三层 gate（Floor / Reflex / Finish）可直接变成 review 清单 |
| **thesysdev/openui**（22k MIT） | **不适用（架构参考）** | 它自带 **SwiftUI runtime**（页面文件树有 `Package.swift`，README 写明 first-party runtimes 含 SwiftUI），MIT 可直接用。但它是「生成式 UI 语言 + 流式渲染」，我们不生成 UI。价值：若未来做「AI 生成章节摘要卡」，这是唯一 iOS 原生可用的方案 |
| **react-native-reusables**（8.7k MIT） | **结构可抄** | shadcn 的 RN 版：同一套「复制进仓库 + 主题 token」工作流，证明这套组件分发方式在移动端可行。可抄它 `theme.ts` 的 token 分层（颜色/圆角/间距三组） |
| **react-native-bottom-sheet**（9.1k MIT，**7 个月未更新**） | **参数可抄** | 手势库本身不能搬，但 snap 参数是行业基准：三档 snap（0.18/0.5/0.92）、速度阈值 0.5 px/ms、越界阻尼系数 0.55。与系统 `.presentationDetents` 对照后，我们只需保留系统实现 |
| **reanimated-carousel**（3.4k MIT） | **参数可抄** | 分页吸附：弹簧 response 0.35 / damping 0.85 / 抛掷阈值 0.35 px/ms；iOS 17 我们有更省的原生等价物：`ScrollView(.horizontal) + .scrollTargetBehavior(.viewAligned)`，参数据此调 |
| **react-native-skia**（8.8k MIT） | **不适用** | RN 的 Skia 绑定；我们没有 Metal/Skia 通道（部署目标 17 无 `glassEffect`）。唯一可借的是它的性能结论：**60fps 预算 = 每帧 16.6ms，离屏渲染 + 纹理复用**——解释了我们为何不做常驻 shader 背景 |

### 2.2 杂项（9 个）

| 仓库 | 判定 | 理由 |
|---|---|---|
| **Echo-Music**（3.1k GPL Kotlin） | **结构可抄（仅交互）** | GPL-3.0 → 代码/素材一律不碰。可学的是**页面结构**：首页分区（推荐/最近/歌单）+ 全屏播放页 + **同步歌词页**（逐行高亮 + 环境识别）。我们缺「歌词」这一整块 |
| **BitChord**（8.3k GPL Kotlin） | **结构可抄 + 参数可抄** | 功能表里有三条与我们直接相关：**gapless + 真 crossfade 0–12s**、**Automix 节拍匹配**、**Apple-like lyrics animation（README 注明 credit @binimum 的 am-lyrics）**。前两条的**参数**（crossfade 时长范围、淡入淡出曲线）可用；歌词动画的**模式**（逐行 spring 高亮 + 单词级进度）可复刻，但不复制其代码 |
| **anything2explainer**（4.0k NOASSERTION） | **不可用** | 无明确 license（GitHub 显示 NOASSERTION）→ 按规矩不可用。功能是「把任意内容转成讲解视频」，与我们也无关 |
| **controlcentre_id**（404） | **不适用** | 仓库不存在或被删 |
| **Falah**（0★ MIT Swift） | **结构可抄** | 菜单栏卡片 + **按天空时间换色**（dawn/day/sunset/night 四套背景平滑过渡）+ 倒计时进度条。可借：**时间驱动的主题色渐变**（我们播放页可做「按时段换封面压暗色」）；0★ 说明是新项目，代码量小、可直接读 |
| **FinderX**（3★ MIT Swift/AppKit） | **参数可抄** | 与本项目同栈（Swift + 液态玻璃 + 深浅色切换）。可抄三条具体值：① 液态玻璃/毛玻璃**运行时切换**（系统版本探测后降级）；② `⌘Z` 撤销覆盖「移动/重命名」——**印证我们该做撤销而不是确认**；③ 底部玻璃抽屉（`⌘⇧V`）的形态与我们 UndoBar/dock 同构 |
| **Reframe**（42★ NONE） | **不可用** | 无 license。功能（录屏 + 后期）与我们无关 |
| **cove**（9★ NONE） | **不可用** | 无 license。设计上是 Notion 风格仪表盘（hero 问候 + 堆叠卡片 + ⌘K），可读其 README 的 UI 分组，但无授权不可用 |
| **Solaris-Kombai**（1★ MIT） | **不适用** | 就是 `npx shadcn init` 生成的项目骨架，没有任何原创组件 |

## 3. 必答三题

### 3.1 两个 Kotlin 音乐 App 的 UI 有没有值得抄的？—— 有，三条

| 来源 | 可抄的 UI 模式 | 为什么值得（对照我们现状） | 怎么用（不碰 GPL 代码） |
|---|---|---|---|
| **BitChord** | **Apple-like 同步歌词动画**（README 明示 credit @binimum 的 am-lyrics）：逐行 spring 上移 + 当前行放大加粗 + 单词级进度高亮 | 我们**完全没有歌词功能**；而「听书」的字幕/原文显示是天然下一步（我们有 episode 标题但无正文） | 只复刻交互：当前行 `scale 1.0→1.06`、上移 24pt、spring response 0.35/damping 0.8；非当前行 opacity 0.35 |
| **BitChord** | **crossfade 0–12s 可调** + gapless | 我们 `AVQueuePlayer` 只用 `removeAllItems+insert` 做顺播，**没有淡入淡出**；切章是硬切 | 用 `AVAudioMix` 的 volume ramp 实现 0–12s；默认 0.8s（听书不需要 DJ 级过渡） |
| **Echo-Music** | **首页分区结构**（推荐 / 最近 / 歌单）+ 全屏播放页 + 同步歌词页的三层信息架构；**Echo Connect 跨设备 handoff** | 我们的首页已有分区与 3 列海报，但**没有「继续收听」的跨页一致性**（书架/最近/播放页各自为政） | 抄信息架构不抄实现：把「正在听」提升成全局对象（我们已有 `Player.shared`），在首页/书架/最近三处共享同一快照 |

> 边界声明：两仓库都是 **GPL-3.0**，代码、图片、字体一律不用；上表只借「交互模式与参数」，这是设计知识不是代码。

### 3.2 Nutlope/hallmark 是什么？

**一句话**：给 Claude Code / Codex / Cursor / OpenCode 用的**「反 AI 味」设计 skill**，由 Together AI 出品，MIT，68.9k★（2026-11-11 最后提交）。

它做的事（README 原文归纳）：
- 从 **50 套主题**（每套是一组「材料」：纸、字、色、面、组件、纹理）里抽 3 套，按「访客来干什么」搭页面；
- 在**真实浏览器**里 lint 结果，专门抓「一眼像机器做的」特征：每个标题上面的小眉标、全大写带字距的标签、标题里一个彩色词、满屏空框或纯照片、hero 撑不满一屏、每页末尾都塞邮件订阅、表单说「谢谢」但其实没发送；
- 三档 gate：**Floor**（永不发布：对比度、焦点、reduced-motion、编造事实、手机布局崩）/ **Reflex**（模型默认会犯的，可带理由破例并记录）/ **Finish**（工艺细节，不阻塞发布）。

**对我们的用法**：Floor 那 5 条可以直接变成 review checklist，其中 3 条我们已达标（reduced-motion 有 `DS.Motion.adaptive`、手机布局有 `PanelRow`、无编造事实），**2 条没达标**：**对比度**（`primaryContainer` 3.1:1，低于 4.5）与 **focus 管理**（自绘面板无键盘焦点链）。

### 3.3 组件库里能翻译成 SwiftUI 的交互模式（点名给）

| 模式（出处） | SwiftUI 对应 | 我们的落点 |
|---|---|---|
| **Command palette 模糊过滤 + 上下键**（shadcn `command`） | `.searchable` + 自绘列表 + `.onMoveCommand` | `BrowseView` 搜索（当前只有提交搜索，无键盘导航） |
| **Dialog focus trap / ESC / 背景滚动锁**（shadcn `dialog`） | 系统 `.sheet` 已给前两项；第三项要 `.scrollDisabled(isPresented)` | 我们所有 sheet 都**没有锁背景滚动** |
| **blur-fade / marquee / number-ticker**（magicui） | `.opacity+.offset` 时间轴 / `TimelineView` + `LinearGradient` 遮罩 / 逐位滚动 | 列表入场、公告条、统计数字 |
| **「分钟刻度」紧凑输入**（Echo-Music 的同步歌词页） | `ScrollViewReader` + `scrollTo(anchor:)` | 章节列表跳转（我们已有 `scrollTarget`） |
| **底部 sheet 三档 snap + 速度判定**（RN bottom-sheet） | `.presentationDetents([.height(a), .medium, .large])` 已覆盖 | 播放页面板现只有两档 |
| **分页吸附**（reanimated-carousel） | `ScrollView(.horizontal) + .scrollTargetBehavior(.viewAligned)`（iOS 17） | 首页横滑分区 |
| **token 分层主题切换**（react-native-reusables） | `@Environment` + `AppTheme`（我们已有） | 已达标 |

## 4. 真正值得动手的 5 条（按 ROI）

| # | 动作 | 来源 | 改动量 |
|---|---|---|---|
| 1 | 面板补 `scrollDisabled`（打开 sheet 时锁背景滚动） | shadcn Dialog + hallmark Floor | 每个 sheet 1 行，约 6 处 |
| 2 | `primaryContainer` 对比度 3.1:1 → ≥4.5:1（深色 0.22） | hallmark Floor（对比度是永不发布项） | 1 行（`DesignTokens.swift:131`） |
| 3 | 切章淡入淡出 0–12s（默认 0.8s） | BitChord crossfade 参数 | `AVAudioMix` 约 30 行 |
| 4 | 歌词/原文逐行高亮（当前行 1.06×、上移 24pt、spring 0.35/0.8） | BitChord + Echo-Music 信息架构 | 新页 ≈150 行 |
| 5 | `BrowseView` 搜索加键盘上下 + 高亮 | shadcn Command | ≈40 行 |

> 结论：19 个里 **12 个 MIT 可用**（但只有 6 个有可抄内容）、**3 个无有效 license 直接判死**、**2 个 404**、**1 个停更半年以上**。真正能落地的 5 条，全部是「结构/参数」，没有一条需要引第三方代码。
