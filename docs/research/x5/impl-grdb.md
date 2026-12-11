# x5：72 个 GitHub 仓库 + Beans-Music 深挖

作者：impl-grdb  
日期：2026-12-10  
范围：语料中全部 72 个 GitHub 仓库；最高优先级 XIaodou0416/Beans-Music（SwiftUI 音乐播放器）。  
方法：GitHub API 60 个仓库（star/license/pushed_at/language/description），其余 12 个用 ungh + GitHub HTML；Beans 用 git clone --depth 1 拉全量源码（72 个 Swift 文件 / 35,768 行）。  
判定四选一：直接可用 / 参数可抄 / 结构可抄 / 不适用；无 license 或 NOASSERTION 一律「不可用」。

## 0. 结论（先看）

- Beans-Music 值得深挖，但不值得照搬。它是同构的 SwiftUI 音频 App，真正能迁移的是：恢复状态模型、跨源 identityKey、LRC 解析/歌词定位（仅当有文字稿）、导入解析器、下载文件校验。歌词 UI、黑胶/Apple Music 布局、壁纸、均衡器、临时分享式下载都不适合听书主链路。
- 72 个仓库里，直接可用只有 2 个（apple-design-skill、Motion Prompt，且都是开发期 skill）；15 个参数可抄（Web 玻璃参数/动效曲线）；17 个结构可抄（DESIGN.md、组件 API、Agent 工作流、Beans/Echo 架构）；18 个不可用（无 license/NOASSERTION/404）；其余 20 个不适用（React Native、Android、Web 滚动、agent 集合等）。
- 没有 license 的一律不可用：anthropics/skills、GSAP、cove、transitions.dev（NOASSERTION）、liquidgl、liquid-logo、scrolltide、anything2explainer、earned-ui-skills、css-liquid-glass、vercel-labs/agent-skills、reframe、windowmask、5 个 404/无数据仓库。
- Beans 的 MIT 允许搬代码，但必须保留 Copyright (c) 2026 XIaodou0416 + MIT 全文；GPL 的 Echo-Music/BitChord 只能看结构，不能抄代码。

---

## 1. Beans-Music 深挖

### 1.1 仓库事实

| 项 | 值 |
|---|---|
| 仓库 | XIaodou0416/Beans-Music |
| ★ | 490 |
| License | MIT（Copyright (c) 2026 XIaodou0416） |
| pushed_at | 2026-10-21 |
| 语言 | Swift |
| 规模 | 72 个 Swift 文件 / 35,768 行；仓库 16MB |
| 平台 | iOS 15+，SwiftUI，XcodeGen；README 称 iOS 26 液态玻璃 |
| 结构 | API 层（NetEase/QQ/Kugou）→ PlayerManager → PlayerView/RootView → Theme/PlayerLayout |

README 自述的能力：三平台曲库、登录/同步歌单、队列/随机/循环/倍速/睡眠定时/后台/锁屏、歌词（翻译/外观/滚动/seek）、多播放器布局/Liquid Glass/主题/壁纸/均衡器、本地歌单/离线/可导入音源/分享导出、中英双语。逐项核实后，README 与代码一致。

### 1.2 关键实现（逐文件）

- RootView.swift:87–140：系统 TabView 四页（主页/搜索/音乐库/我的）；iOS 26 用 MiniPlayerAccessoryModifier 把迷你播放器塞进 TabView accessory，旧系统用 safeAreaInset 自绘胶囊底栏；fullScreenCover + iOS 18 .navigationTransition(.zoom(sourceID:in:))；nowPlayingTransition 共享元素。我们的 BottomDock.swift:59 + MiniPlayerBar.swift:38 是自绘 dock，目标 iOS 17，没有 accessory/zoom。
- RootView.swift:300 / 512：迷你播放器在两个路径复用同一 MiniPlayerView；我们的 MiniPlayerBar 只有一条路径。
- PlayerView.swift:378–500：三种布局分支：coverPlayerStyle == .appleMusic（ReferencePlaybackView）、.vinyl（VinylPlayerView + controlDeck）、默认布局；layoutMode 打开布局编辑工具栏。我们 PlayerView.swift:4 只有一种布局，无布局编辑。
- PlayerView.swift:44–106：歌词外观 20+ 个 @AppStorage：字号、颜色、渐变起止、发光等级/颜色、行距、翻译开关、对齐、X/Y 偏移、缩放、模糊起点/强度、3D tilt X/Y、offset、背景图/模糊/跟随封面。我们全仓 0 个 Lyric 相关符号。
- PlayerView.swift:2916–2935：按源取歌词：Kugou hash、QQ songmid、NetEase lyricWithTranslation；用 LyricParser.parse 合并翻译。
- PlayerView.swift:3297–3520：LyricsSection：二分查找当前行（currentIndex），ScrollViewReader 自动滚到 anchor；用户手动滚动时暂停跟随，停手 3s 后恢复；点击行 seek；长按 0.35s 进入多选复制；上下渐隐 mask；距离越远越模糊（blurStart/blurAmount）；当前行渐变+双层光晕。
- Models.swift:389–482：LyricLine（time/text/translation）、LyricParser（LRC 多时间戳、[offset:]、翻译按时间戳合并）、LyricTiming（用户 offset 的 effectiveProgress/seekTime）。纯 Foundation，63 行左右，可直接搬。
- PlayerManager.swift:143–150 / 1578–1620：PersistedPlaybackState（queue/currentIndex/progress/duration/savedAt）存 UserDefaults；savePersistedPlaybackState 每次切歌/暂停/seek 写；restorePersistedPlaybackState 恢复队列/索引/进度/时长，但不自动播；resumePersistedPlaybackIfEnabled 在启动时按设置决定是否 loadCurrent。
- PlayerManager.swift:227 / 312 / 379：自动恢复开关、setRate 直接 playImmediately(atRate:)、睡眠定时 1s Timer（只有分钟，没有章节数）。我们的 Player.swift:942 只恢复展示状态（标题/封面/recent 进度，paused），setSpeed 在 :1231，睡眠在 :881 且支持章节数。
- PlayerManager.swift:180–260 / 418–470：playOrder 支持 sequential/repeatOne/shuffle；removeFromQueue 重建 order 并持久化；我们的 PlayQueueSheet.swift:276 有更完整的 UI/高亮/空态，队列模型在 Player。
- Theme.swift:81–180 / 314–370 / 541–600：9 套 BeansAccent（amber/mint/pink/sky/violet/cyber/peach/gold/emerald），浅色用深色调、深色用亮色调；BeansThemeMode system/light/dark；backgroundSyncAll + wallpaperPaths + backgroundImagePathLight/Dark；壁纸以 base64 备份到 UserDefaults，恢复时写回文件。我们的 Layout.swift:207 ThemeStore 只有主题 key + 3 个 AppTheme；无壁纸。
- DownloadManager.swift:1–301：下载复用播放地址解析；按 fallbackChain 从高到低试；isUsableAudioFile 校验 MIME/大小/前缀（防 JSON/HTML 错误页）；落临时目录后交给系统分享，不自动入库。我们的 DownloadView.swift:166 有串行队列、resumeData、断点续传、磁盘对账，整体更强；只值得抄 isUsableAudioFile 的校验思路。
- BeansEqualizer.swift:1–120 / 241：10 段 EQ（31–16k）、9 个预设、自定义预设、preamp、MTAudioProcessingTap 后置处理。我们的 AudioEffects.swift:1–5 已注明 preamp → 10 段 peaking EQ → 压缩/软限幅 → 轻混响，:1111 是 AudioEffects；我们更强，不抄。
- ThirdPartySourceImportParser.swift:1–50：支持 JSON、sources/items 嵌套、SERVER_SCRIPT_CONFIG/module.exports/export default、@key value 头注释、远程 URL、本地文件；ThirdPartySourceManagerSheet 有粘贴/URL/文件三种导入。我们的 SourceSettings.swift:25 只有 phaseOne 固定源，SourcesView.swift:7 是启停/排序，没有自定义源导入。
- PlayerLayout.swift:1–170：PlayerLayoutPart 19 个可调组件；PlayerLayoutEntry（x/y/scale，Codable，兼容旧存档）；PlayerLayoutStore（UserDefaults JSON，0.12s debounce 保存，默认值/迁移）；AppleMusic 有另一套 10 组件。我们的 PlayerView 没有可编辑布局。
- MiniPlayerView.swift:24–50 / 204：迷你条第二行显示当前歌词（二分查找），无歌词回退 artists；我们 MiniPlayerBar.swift 没有歌词行。
- QueueView.swift:1–106：简单 List + 删除/清空；我们 PlayQueueSheet 已有高亮游标、空态、滑动删除、入场动画，我们更强。

### 1.3 功能对照表

| 功能 | Beans 怎么做 | 我们怎么做（file:line） | 差距 | 要不要学 |
|---|---|---|---|---|
| 多源聚合 | Song 带 qqMid/qqMediaMid/kugouHash/albumId，identityKey 防 id 撞车（Models.swift:155–200） | BookCard + sourceId；BookKey 用 sourceId+albumId+bookUrl | 源特有 ID 不如它显式；跨源去重可借 | 结构可抄：identityKey 模型 |
| Mini player + tab | 系统 TabView + iOS26 accessory + iOS18 zoom（RootView:87–140/300/512） | 自绘 BottomDock + MiniPlayerBar（:59/:38） | 无 accessory/zoom；但 iOS17 目标 | 结构可抄：iOS26 条件分支；不重写现有 dock |
| 多种播放器布局 | 3 种 + 19 组件 x/y/scale 编辑（PlayerView:378–500；PlayerLayout:1–170） | 单一 PlayerView（:4） | 无布局编辑 | 不适用：听书单任务，布局编辑是音乐 DIY；可借持久化结构，不做 UI |
| 歌词 | LRC 解析/翻译/二分定位/手动滚动 3s 恢复/点击 seek/多选复制/外观 20+ 项（Models:389–482；PlayerView:3297） | 0 | 完全没有 | 不适用（听书无歌词）；若做文字稿/字幕，结构可抄 LyricParser+定位 |
| 主题/壁纸 | 9 accent + light/dark 壁纸 + base64 备份（Theme:81–180/314–600） | ThemeStore 只有主题 key（Layout:207） | 无壁纸/无自定义色 | 参数可抄：壁纸存储/备份；UI 需重做 |
| 均衡器 | 10 段 + 9 预设 + 自定义 + preamp + tap（BeansEqualizer:1–120/241） | 10 段 + 压缩 + 混响 + 喜马预设（AudioEffects:1–5/1111） | 我们更强 | 不适用 |
| 可导入音源 | JSON/JS/header/URL/file 解析（ThirdPartySourceImportParser:1–50） | 固定 phaseOne 源（SourceSettings:25；SourcesView:7） | 无用户自定义源 | 结构可抄：解析器/导入 UI；先解决 JS 执行安全 |
| 播放恢复 | queue/index/progress/duration/savedAt + 可选自动续播（PlayerManager:143–150/1578–1620） | 恢复展示 paused + recent 进度；queue 按 book 读，不自动续播（Player:942） | 不恢复完整快照/不自动续播 | 直接可用：状态结构；结构可抄：恢复流程 |
| 队列 | List + 删除/清空（QueueView:1–106） | 高亮游标/空态/滑动删除/入场（PlayQueueSheet:276） | 我们更强 | 不适用 |
| 下载 | 临时目录 + 分享 + 质量降级 + 文件校验（DownloadManager:1–301） | 串行队列/断点续传/磁盘对账（DownloadView:166） | 我们更强 | 不适用；只抄 isUsableAudioFile |
| 睡眠/倍速 | 分钟 Timer；setRate（PlayerManager:312/379） | 分钟或章节；setSpeed（Player:881/1231） | 我们支持章节 | 不适用 |
| 锁屏/后台 | MediaPlayer/NowPlaying/remote commands（PlayerManager） | 已有 MediaPlayer 控制 | 基本对齐 | 不适用 |
| 中英双语 | en/zh-Hans Localizable.strings | 目前中文 | 缺 i18n | 结构可抄（若出海） |

### 1.4 能直接搬的代码片段（MIT，保留版权）

1. LyricParser + LyricTiming：Models.swift:389–482，约 90 行，纯 Foundation。直接 copy 到 Storage/LyricParser.swift，补 import Foundation；用 LyricParser.parse(lrc, translationRaw:)、LyricTiming.seekTime。前提：我们真的做文字稿/歌词；MIT 头保留 Copyright (c) 2026 XIaodou0416。
2. PlayerLayoutEntry/Store：PlayerLayout.swift:69–170，约 100 行，纯 SwiftUI/Foundation；可直接抽成 Storage/PlayerLayoutStore.swift。但不建议做多布局 UI，除非只做无障碍/大字号布局。
3. PersistedPlaybackState + save/restore：PlayerManager.swift:143–150、1578–1620，约 50 行；可把我们 Player 的 restoreLastPlaybackIfNeeded 升级成队列/索引/进度/时长快照，并加自动续播开关。
4. isUsableAudioFile：DownloadManager.swift:270–300，约 30 行；纯 Foundation；补到我们的下载完成回调，拦截 JSON/HTML 错误页。
5. Song.identityKey：Models.swift:180–190，约 8 行；把 source + id 作为跨源唯一键，避免网易云/QQ id 撞车。
6. MiniPlayer 当前歌词二分查找：MiniPlayerView.swift:24–47，约 23 行；只有做歌词/字幕时用。
7. ThirdPartySourceImportParser：1–418 行，纯 Foundation，但依赖 ThirdPartySource/UnblockSourceStore 模型；建议只抄 JSON/header/URL 三种解析的结构，不抄 JS 执行。

不要搬：RootView/PlayerView/Theme/BeansEqualizer/DownloadManager 整文件——它们绑定 Beans 的 Song、PlayerManager、ThemeStore、AVPlayer 生命周期，硬搬会破坏我们的 KMP 引擎边界。

### 1.5 Beans 值不值得超过前面所有语料？

- 作为同构 SwiftUI 音频 App 的架构样本：值得。它补齐了我们没有的队列快照恢复 / 跨源 identity / 导入解析 / 歌词时间轴四类结构。
- 作为功能抄本：不值得。歌词、黑胶、Apple Music 布局、壁纸、均衡器都是音乐播放器的 DIY 文化，听书用户的核心是找到书 → 连续听 → 不丢进度；这些功能会把设置面撑大，收益低。
- 建议：只做 3 件事——恢复状态、isUsableAudioFile、identityKey；歌词/布局/壁纸全部搁置，除非产品明确要做文字稿/字幕或个性化外观。


## 2. 72 仓库总表

> 元数据：GitHub API 60 个；剩余 12 个用 ungh + HTML（语言标「未核实」）。无 license / NOASSERTION 一律判「不可用」。排序按判定分组：直接可用 → 结构可抄 → 参数可抄 → 不适用 → 不可用。

| # | 仓库 | ★ | License | pushed_at | 语言 | 一句话 | 判定与理由 |
|---|---|---:|---|---|---|---|---|
| 1 | dickwu/apple-design-skill | 7384 | MIT | 2026-12-09 | JavaScript | Cross-platform UI/UX design reviewer based on Apple HIG. Works with Flutter, Tauri, Elec… | **直接可用**：HIG 审查 skill；MIT，支持 SwiftUI；HIG 文本归 Apple |
| 2 | showheyohtaki/motion-prompt | 2865 | MIT | 2026-11-25 | JavaScript | AI 动效命名词典（264 条，11 pack） | **直接可用**：动效词汇 skill；MIT；264 条，不接运行时 |
| 3 | appllama/appllama-skills | 5881 | MIT | 2026-11-21 | 未核实 | A builder, not just a researcher. Agent skills that turn top-grossing app patterns into … | **结构可抄**：移动端 UI skill；MIT；不是 iOS 代码 |
| 4 | echomusicapp/echo-music | 3140 | GPL-3.0 | 2026-12-08 | Kotlin | A free, open-source YouTube Music client for Android. | **结构可抄**：Android Kotlin 音乐客户端；GPL-3.0 代码不可抄进闭源，UX/架构可看 |
| 5 | emilkowalski/skills | 64108 | MIT | 2026-12-09 | Markdown | Skills for Designers and Engineers. | **结构可抄**：设计工程 skill；MIT；可借评审流程 |
| 6 | google-labs-code/design.md | 29841 | Apache-2.0 | 2026-12-09 | TypeScript | A format specification for describing a visual identity to coding agents. DESIGN.md give… | **结构可抄**：DESIGN.md 规范；Apache-2.0；我们已按此结构建根 DESIGN.md |
| 7 | google-labs-code/stitch-skills | 17560 | Apache-2.0 | 2026-12-07 | TypeScript | A library of Agent Skills designed to work with the Stitch MCP server. Each skill follow… | **结构可抄**：Agent Skill 工作流；Apache-2.0；不是 App 代码 |
| 8 | greensock/gsap-skills | 19737 | MIT | 2026-07-29 | 未核实 | Official AI skills for GSAP. These skills teach AI coding agents how to correctly use GS… | **结构可抄**：GSAP 教学 skill；MIT；Web 运行时不可用 |
| 9 | ibelick/ui-skills | 12008 | MIT | 2026-12-07 | TypeScript | Skills for Design Engineers | **结构可抄**：设计工程 skill；MIT；可借评审流程 |
| 10 | linyi-ui/ui-motion-skill | 60 | MIT | 2026-12-09 | 未核实 | UI/UX动效交互：让 AI 做出高级交互动效的 skill（Claude Code / Codex / Cursor） | **结构可抄**：动效 skill；MIT；可借词汇/参数 |
| 11 | luo1989/lucian-uxui-zh | 8 | MIT | 2026-11-02 | HTML | Lucian UX/UI Prompt 简体中文版：400 个可交互 UX/UI 组件与中文 AI 提示词（基于上游 MIT 项目） | **结构可抄**：中文 UX/UI prompt 集；MIT；可借术语 |
| 12 | matinmonshizadeh/animation-handbook | 207 | MIT | 2026-12-04 | HTML | 176 web animation techniques, each a live demo with plain settings and a ready-made prom… | **结构可抄**：176 个 Web 动效 demo+prompt；MIT；只借词汇 |
| 13 | mustafakendiguzel/claude-code-ui-agents | 787 | MIT | 2025-08-08 | 未核实 | 🎨 A curated collection of Claude AI agent prompts specifically designed for UI/UX design… | **结构可抄**：UI agent prompt 集；MIT；可借评审问题 |
| 14 | nextlevelbuilder/ui-ux-pro-max-skill | 161681 | MIT | 2026-12-09 | Python | An AI skill that provides design intelligence for building professional UI/UX across mul… | **结构可抄**：UI/UX 设计智能 skill；MIT；不是运行时 |
| 15 | nutlope/hallmark | 68926 | MIT | 2026-11-11 | CSS | Anti-AI-slop design skill for Claude Code, Cursor, and Codex. | **结构可抄**：反 AI 味设计 skill；MIT；可借评审清单 |
| 16 | pbakaus/impeccable | 124561 | Apache-2.0 | 2026-12-09 | Rust | The design vocabulary for your coding agent. Steer with polish and bolder, review with c… | **结构可抄**：设计词汇/评审 skill；Apache-2.0；不是运行时 |
| 17 | shadcn-ui/ui | 130363 | MIT | 2026-12-08 | TypeScript | Composable, accessible components with thoughtful defaults. Build your own component lib… | **结构可抄**：组件 API/可访问性结构；MIT；Web 运行时不可用 |
| 18 | voltagent/awesome-design-md | 138103 | MIT | 2026-12-06 | 未核实 | A collection of DESIGN.md files analysis by popular brand design systems. Drop one into … | **结构可抄**：DESIGN.md 集合；MIT；可借令牌结构 |
| 19 | xiaodou0416/beans-music | 490 | MIT | 2026-10-21 | Swift | Beans Music - iOS 26 液态玻璃风格第三方音乐播放器（仅供学习） | **结构可抄**：同构 SwiftUI 音频 App；歌词/布局/恢复可拆，整体不能直接搬 |
| 20 | 0kzh/glisse | 2433 | MIT | 2026-12-01 | TypeScript | iOS 26 Liquid Glass for the web | **参数可抄**：GLSL 玻璃参数；MIT；React 不可直接用于 SwiftUI |
| 21 | andrewprifer/liquid-dom | 2622 | MIT | 2026-09-06 | TypeScript | Liquid Glass for the Web | **参数可抄**：SVG 位移/折射参数；MIT；Web |
| 22 | ashishkakkad8/akliquidglasstext | 1 | MIT | 2026-12-09 | Swift | A SwiftUI package for rendering text as Apple’s native Liquid Glass on iOS 26 and macOS … | **参数可抄**：SwiftUI 文本玻璃；MIT；仅 iOS26，1★，不如 dsGlass |
| 23 | bilalgursen/liquid-glass | 3278 | MIT | 2026-12-09 | TypeScript | Open-source glass controls for React: every button, switch and slider is a refracting We… | **参数可抄**：WebGL 玻璃组件参数；MIT；官方禁止移植 |
| 24 | glass-hq/liquid-glass | 569 | MIT | 2026-12-03 | TypeScript | Liquid Glass materials for web and Electron, built with vgpu. | **参数可抄**：vgpu 玻璃材质参数；MIT；Web/Electron |
| 25 | guanmo-ai/ui-moments | 613 | MIT | 2026-12-08 | JavaScript | A hands-on gallery of interactive UI and motion | **参数可抄**：交互/动效 gallery；MIT；Web 参考 |
| 26 | intellihelper/intellihelper-ui | 3 | MIT | 2026-11-05 | TypeScript | Liquid Glass React component library for Next.js & Tailwind — copy-paste UI you own, CLI… | **参数可抄**：Liquid Glass React 组件；MIT；Web |
| 27 | kubai087/glasswork | 134 | MIT | 2026-11-05 | JavaScript | A liquid glass material you can take apart, tune and copy as CSS: a refracting thick rim… | **参数可抄**：CSS 玻璃 rim/ink 参数；MIT；Web |
| 28 | likeyun/likeyun-liquid-glass-ui | 7 | MIT | 2026-12-02 | Vue | — | **参数可抄**：Vue 玻璃组件；MIT；Web |
| 29 | magicuidesign/magicui | 24134 | MIT | 2026-12-07 | MDX | UI Library for Design Engineers. Animated components and effects you can copy and paste … | **参数可抄**：Web 动效组件参数；MIT；Web |
| 30 | motiondivision/motion | 36242 | MIT | 2026-12-08 | TypeScript | A modern animation library for React and JavaScript | **参数可抄**：spring/easing 参数；MIT；Web/JS 运行时不可用 |
| 31 | rdev/liquid-glass-react | 6915 | MIT | 2025-06-13 | TypeScript | Apple's Liquid Glass effect for React | **参数可抄**：React 玻璃效果；MIT；Web |
| 32 | shuding/liquid-glass | 1249 | MIT | 2026-03-26 | JavaScript | Copy-paste Liquid Glass shader with SVG | **参数可抄**：SVG 玻璃 shader；MIT；Web |
| 33 | vii-cae/hyalite--liquid-glass | 286 | MIT | 2026-09-11 | 未核实 | Real refraction liquid glass for the web: SDF lens maps + SVG displacement + backdrop-fi… | **参数可抄**：SDF/SVG 位移玻璃；MIT；Web |
| 34 | zanwei/glass-icon-reveal | 33 | MIT | 2026-10-23 | 未核实 | Liquid-glass logo reveal as a single zero-dependency WebGL page (MIT) | **参数可抄**：WebGL logo reveal；MIT；不是 App 播放器 |
| 35 | deepseek-ai/deepseek-harness | 292714 | MIT | 2026-12-05 | TypeScript | DeepSeek Harness: Everything is a Plugin. | **不适用**：不是听书 App 功能；DSH 工具本体 |
| 36 | dohooo/react-native-reanimated-carousel | 3436 | MIT | 2026-11-15 | TypeScript | 🎠 A performant, customizable carousel for React Native, powered by Reanimated and Gestur… | **不适用**：React Native 轮播；SwiftUI 不可直接用 |
| 37 | expo/skills | 4368 | MIT | 2026-12-08 | Python | A collection of AI agent skills for working with Expo projects and Expo Application Serv… | **不适用**：Expo/RN 工作流 |
| 38 | founded-labs/react-native-reusables | 8754 | MIT | 2026-11-17 | TypeScript | Bringing shadcn/ui to React Native. Beautifully crafted components with Nativewind/Uniwi… | **不适用**：React Native 组件 |
| 39 | gorhom/react-native-bottom-sheet | 9113 | MIT | 2026-05-09 | TypeScript | A performant interactive bottom sheet with fully configurable options 🚀 | **不适用**：React Native bottom sheet |
| 40 | hongyanmo/agy-beautify | 183 | MIT | 2026-12-06 | JavaScript | All-in-one Liquid Glass theme, native titlebar sync, quota reset countdown, auto-compact… | **不适用**：Electron 主题，不是 iOS |
| 41 | kagantemizkan/expo-android-glass-view | 24 | Apache-2.0 | 2026-12-07 | Kotlin | iOS 26 Liquid Glass for React Native on Android: glass views, a tab bar, a toggle and a … | **不适用**：Android RN glass |
| 42 | kelsiito/clipboard | 3 | MIT | 2026-08-10 | Swift | Fast, native, open-source clipboard history for macOS. Local-first, privacy-focused, wit… | **不适用**：macOS 剪贴板 |
| 43 | kushagrasinghx/bitchord | 8283 | GPL-3.0 | 2026-12-09 | Kotlin | BitChord - A modern YouTube music client with clean aesthetics inspired from Apple Music | **不适用**：Android Kotlin/GPL |
| 44 | msitarzewski/agency-agents | 173875 | MIT | 2026-12-03 | Shell | A complete AI agency at your fingertips - From frontend wizards to Reddit community ninj… | **不适用**：agent 角色集合，不是 App 功能 |
| 45 | nateherkai/scroll-craft | 6076 | MIT | 2026-09-30 | JavaScript | An agent skill for building premium, immersive, scroll-driven websites. Works with Codex… | **不适用**：Web 滚动叙事；MIT，不是 App |
| 46 | oil-oil/oil-motion | 3302 | MIT | 2026-12-05 | Python | Web animation skill for Claude Code & Codex. 帮你做跟着滚动和鼠标动的网页动画。 | **不适用**：Web 滚动动画 |
| 47 | ramakm/solaris-kombai | 1 | MIT | 2026-05-24 | TypeScript | — | **不适用**：无描述/非 App |
| 48 | rit3zh/expo-curved-bottom-tabs | 89 | MIT | 2026-06-10 | TypeScript | 🚀 A curved, liquid-glass bottom tab bar for Expo Router with a draggable glass pill. | **不适用**：Expo tab bar |
| 49 | skydoves/cloudy | 1300 | Apache-2.0 | 2026-09-13 | Kotlin | ☁️ Kotlin Multiplatform blur and liquid glass effect library for Compose, with GPU-accel… | **不适用**：Compose Multiplatform 玻璃；iOS SwiftUI 不能直接用 |
| 50 | thesysdev/openui | 22046 | MIT | 2026-12-09 | 未核实 | The Open Standard for Generative UI | **不适用**：生成式 UI 标准；固定原生 App 不用 |
| 51 | wcandillon/react-native-skia | 8808 | MIT | 2026-12-07 | 未核实 |  High performance 2D graphics. Powered by WebGPU. | **不适用**：React Native Skia |
| 52 | wshobson/agents | 43385 | MIT | 2026-12-08 | 未核实 | Plugins, agents, skills, and commands for Claude Code, Codex CLI, Cursor, OpenCode, Anti… | **不适用**：agent 集合，不是 App 功能 |
| 53 | yhy0/finderx | 3 | MIT | 2026-12-08 | 未核实 | Native macOS 4-pane file manager built with Swift & AppKit / 轻量原生 macOS 四分区文件管理器，支持液态玻璃、… | **不适用**：macOS 文件管理器 |
| 54 | ykhan-5/falah | 0 | MIT | 2026-10-09 | 未核实 | — | **不适用**：无描述/非 App |
| 55 | anthropics/skills | 206357 | 无（不可用） | 2026-12-04 | Python | Public repository for Agent Skills | **不可用**：无 license（默认保留所有权利） |
| 56 | codejunkie99/cove | 9 | 无（不可用） | 2026-05-28 | TypeScript | — | **不可用**：无 license |
| 57 | ero-cat/bento-homepage | — | 无（不可用） | — | 未核实 | — | **不可用**：GitHub API 无数据/404 |
| 58 | greensock/gsap | 32067 | 无（不可用） | 2026-11-04 | JavaScript | GSAP (GreenSock Animation Platform): high-performance JavaScript animation for anything … | **不可用**：无 SPDX license（自定义条款未核实） |
| 59 | ihow1/49b8fd9d96b56d3535dabda1e9ce2f60 | — | 无（不可用） | — | 未核实 | — | **不可用**：URL 异常/无仓库数据 |
| 60 | ilyasalmd/controlcentre_id | — | 无（不可用） | — | 未核实 | — | **不可用**：无数据/404 |
| 61 | jakubantalik/transitions.dev | 6800 | NOASSERTION（不可用） | 2026-12-09 | HTML | UI motion agent, a library of 43+ crafted transitions, a skill that fits your workflow. | **不可用**：NOASSERTION；MIT 说法未核实 |
| 62 | naughtyduk/liquidgl | 1144 | NOASSERTION（不可用） | 2026-10-01 | JavaScript | liquidGL – Liquid Glass For The Web - WebGPU/WebGL | **不可用**：NOASSERTION |
| 63 | ogtirth/liquidglass-oss | — | 无（不可用） | — | 未核实 | — | **不可用**：无数据/404 |
| 64 | paper-design/liquid-logo | 1576 | NOASSERTION（不可用） | 2026-04-20 | TypeScript | Turn your logo into liquid metal with Paper Shaders | **不可用**：NOASSERTION |
| 65 | pavanjoshi914/reframe | 42 | 无（不可用） | 2026-11-11 | TypeScript | Cross-platform desktop screen recorder + post-recording editor. Record (with system audi… | **不可用**：无 license |
| 66 | qgpuerr/windowmask | 1 | 无（不可用） | 2026-10-12 | Swift | — | **不可用**：无 license |
| 67 | scrolltide/ai-studio-skill | 975 | NOASSERTION（不可用） | 2026-12-03 | JavaScript | Free Claude skill for websites that move when you scroll: scroll films, layered parallax… | **不可用**：NOASSERTION |
| 68 | sougata-github/earned-ui-skills | 0 | NOASSERTION（不可用） | 2026-11-28 | TypeScript | Hard earned UI skills, crafted over time from real builds.  | **不可用**：NOASSERTION |
| 69 | varadaraj772/css-liquid-glass | 0 | 无（不可用） | 2026-12-07 | 未核实 | — | **不可用**：无 license，0★ |
| 70 | vercel-labs/agent-skills | 35730 | 无（不可用） | — | 未核实 | — | **不可用**：无 license |
| 71 | vincentwei1021/anything2explainer | 3999 | NOASSERTION（不可用） | 2026-11-29 | 未核实 | Topic in, narrated explainer video out. A Claude Code / Codex skill that turns any topic… | **不可用**：NOASSERTION |
| 72 | zanwei/glass-icon-re | — | 无（不可用） | — | 未核实 | — | **不可用**：无数据/404（只有 reveal 版） |
**统计**：直接可用 2；结构可抄 17；参数可抄 15；不适用 20；不可用 18；合计 72。
**注**：ashishkakkad8/akliquidglasstext 是唯一 SwiftUI 文本玻璃包，但仅 iOS 26、1★，我们 target iOS 17 且已有 dsGlass，所以只判「参数可抄」。skydoves/cloudy 是 Compose Multiplatform，不是 SwiftUI；Echo-Music/BitChord 是 GPL Android，只能看结构。

## 3. 完整目录结构（Beans）

72 个 Swift 文件 + Assets/本地化；下面是全部源码文件（Assets 省略）：

    AddToPlaylistSheet.swift
    AppEvents.swift
    ArtistHomeSheet.swift
    AuthStore.swift
    Beans-Bridging-Header.h
    BeansApp.swift
    BeansEqualizer.swift
    BeansLogger.swift
    Changelog.swift
    CommentsSheet.swift
    Components.swift
    CoverBlurBackground.swift
    CoverPalette.swift
    CrashReporter.swift
    DJVisualView.swift
    DetailSongsCache.swift
    DiscoverCache.swift
    DiscoverView.swift
    DownloadManager.swift
    FavoritesStore.swift
    FontManager.swift
    HighRefreshKeeper.swift
    HistoryView.swift
    IPADownloader.swift
    ImageFileCache.swift
    KugouLoginSheet.swift
    KugouMusicAPI.swift
    KugouMusicAuth.swift
    LXScriptSourceRunner.swift
    Language.swift
    LibraryView.swift
    LocalLibraryStore.swift
    LocalMusicSection.swift
    LogViewer.swift
    LoginView.swift
    LyricBackgroundStore.swift
    MiniPlayerView.swift
    Models.swift
    NetEaseAPI.swift
    NetEaseCrypto.swift
    NetEaseWebLoginSheet.swift
    OnboardingView.swift
    PlatformPreferenceStore.swift
    PlayerAmbience.swift
    PlayerLayout.swift
    PlayerManager.swift
    PlayerView.swift
    PlaylistView.swift
    ProfileView.swift
    QQLoginSheet.swift
    QQMusicAPI.swift
    QQMusicAuth.swift
    QQWebLoginSheet.swift
    QueueView.swift
    ReferencePlaybackView.swift
    RootView.swift
    SearchHistorySection.swift
    SearchHistoryStore.swift
    SearchView.swift
    SectionOrderStore.swift
    SleepTimerSheet.swift
    SongCell.swift
    SyncedPlaylistCache.swift
    SyncedPlaylistOrderSheet.swift
    SyncedPlaylistOrderStore.swift
    Theme.swift
    ThirdPartySourceImportParser.swift
    ThirdPartySourceManagerSheet.swift
    UnblockService.swift
    UnblockSourceStore.swift
    UpdateChecker.swift
    VinylPlayerView.swift
    WebLoginDataCleaner.swift
    en.lproj/Localizable.strings
    zh-Hans.lproj/Localizable.strings

## 4. 引用与验证

- Beans：README、LICENSE、Beans/*.swift（git clone --depth 1，2026-12-10）；行号见 §1.2。
- 72 仓库：GitHub API /repos/{owner}/{repo} 60 个；其余 ungh.cc + GitHub HTML；数据文件 /tmp/repo_api.json、/tmp/repo_rest.json。
- 语料：X-合集-液态玻璃AI-UI.md:411（Beans 条目）；X-306帖全文.md:680（Beans 链接）。
- 判定规则：无 license/NOASSERTION → 不可用；GPL → 不可抄代码；Web/RN/Android → 不适用或参数可抄。

