# X 液态玻璃 + UI 设计排版 + 教 AI 做功能 — 去重汇总
日期：2026-12-10。范围：2025-12-10 至 2026-12-10，最近一年。
分 4 路并行搜：液态玻璃英文、液态玻璃中文、教 AI 做 UI 功能英文、教 AI 做 UI 功能中文。共 40+ 组关键词多轮换词，`browser.search` + `social.search`（后者不覆盖 X）+ `x_thread` 逐条验证。

## 先说清边界，别当成“全网穷尽”
- X 不开放全量搜索，`site:x.com` 搜不到，`browser.open` 直开 x.com 被拦。能找回的都是靠转载站、GitHub README、设计周刊、omo.space / createmotion.io / jasonzhu.ai / jxxy.net 等交叉核对，再用 x_thread 验证作者和时间。
- 私密号、删帖、限流都会漏。下面是**去重后可验证的 80+ 条带真实 X 链接 + 约 10 条只有作者/日期、没找回 status ID 的线索**，重复链接已合并，同一模板多人转发只在不同作者处各记一条并注明同源。
- 已删帖的 5 条（reinexbt、rossaxbt ×2、ultimaxbt、rossaxbt UI 版）只剩镜像，标注了。
- 长 Prompt 在 x_thread 里会截断，完整版以每条给的转载页为准，不要只抄截断版。
- Glisse 的“反编译 macOS 着色器、GLSL 1:1、120fps”说法，仓库里看不到 GLSL/WebGL 文件，实际是 SVG 滤镜 + CSS，这里按存疑写，不直接当实测结论。

## 怎么用这份清单（核心结论，先看这段）
用户原话的要求是：不要只说“让动画优美一点”。这批帖子共同的写法是 4 层，缺一层就容易出 AI 味：

1. **先叫名字**：Drawer / Modal / Bottom Sheet / Tab Bar / Carousel / Scroll Snap / Parallax / Sticky / Liquid Glass / Glassmorphism，不要说“好看一点”。来源：@showheyohtaki 2108769747953488004、2108065874511077598；@AdrianPunk115 视觉词典。
2. **给具体数字**：尺寸、时长、缓动、颜色、间距。例：抽屉“左侧打开，宽 40%，0.4s 滑入，页面变暗”；弹窗“页面变暗 40%，0.3s 淡入 + 轻微放大”；标签页“下划线 0.25s 滑动，内容 0.2s 交叉淡入”；底部抽屉“高 40%，0.4s 升起，下拉关闭”。例：过渡统一 `cubic-bezier(0.22, 1, 0.36, 1)`，弹出用 `cubic-bezier(0.35, 1.55, 0.65, 1)`。来源：@showheyohtaki、@kvnkld 2066863634949779464、@ZacharyZhang 2125643199158817074。
3. **定边界**：固定什么、可变什么、禁止什么。例：Moonchild 模板“只用设计系统里的 token，不许新颜色/圆角/字号，没覆盖的停下问我，别自己发明”；Morry 下篇“参考不等于复制，固定项 / 可变项 / 禁止项 / 一致性”。
4. **给结构**：角色 + 输入 + 方向 + 结构 + 构建 + 禁止。Opus 5.5 那波长 Prompt 都是这个套路：`<role> / <inputs> / <direction> / <structure> / <build> / Banned`，不是一句话。

液态玻璃的固定配方（多帖重复）：不是普通毛玻璃，是透镜。`backdrop-filter: blur(12px) saturate(190%) brightness(1.08)` 只是起点；关键是边缘折射 + 1px 高光 rim + 色散 + 弹簧。Ping 版开头：“Restyle my project in the Liquid glass style. Change how it looks, not what it does.” 完整版见 https://ping.design/styles/liquid-glass/

---

## 一、液态玻璃核心：项目、演示、开源库（最值得先看）

1. **Bilal Gürşen @bilalgursen777 — 2026-11-23** https://x.com/bilalgursen777/status/2124806474492723244
   WebGL2 shader 实现液态玻璃，键盘/焦点/表单/ARIA 交给 UI SDK。开源 MIT。
   演示 https://liquid-glass-interface.pages.dev ；GitHub https://github.com/bilalgursen/liquid-glass ；文档 https://liquidglass.onemorethink.dev
   AI 用法：`npx skills add bilalgursen/liquid-glass` / `npx shadcn add https://liquidglass.onemorethink.dev/r/liquid-glass.json`

2. **Kelvin Zhang @kelvinzhg — Glisse 1.0，2026-12-01** https://x.com/kelvinzhg/status/2127449712064172086
   把 iOS 26 Liquid Glass 搬进 React，23 个组件、4 种玻璃风格。首发 2026-10-26，19 秒演示，约 105K 播放。
   GitHub https://github.com/0kzh/glisse ；官网 https://glisse.kelvinzhang.com ；`npm install glisse` ；`npx skills add 0kzh/glisse`
   Prompt（帖内原话）：`/glisse make my app liquid glass`，Codex 里 `$glisse make my app liquid glass`

3. **铁锤人 @lxfater — Glisse 1.0 中文补充，2026-12-01** https://x.com/lxfater/status/2127770374964203838
   中文讲反编译 macOS 着色器 + GLSL 重写 + Devin 改造 Skill 的路线，引用 @kelvinzhg 原帖。项目同上。

4. **Shu @shuding — 2026-04-05** https://x.com/shuding/status/2040887923189694863 （根帖 2026-04-04 https://x.com/shuding/status/2040416459252547588）
   2022 年就想做“像水一样的网站”，研究 SVG 滤镜；Liquid Glass 出来后方向火了，正在做把 shader 带进 React 的 demo。
   GitHub https://github.com/shuding/liquid-glass ；Demo https://v0.dev/chat/dynamic-frame-layout-1VUCCecq7Uy

5. **Max Rovensky @MaxRovensky — 2025-06-10，status ID 未找回**
   liquid-glass-react 首发，最早的 Web 版之一。GitHub https://github.com/rdev/liquid-glass-react （约 6,904 星）；Demo https://liquid-glass.maxrovensky.com ；`npm install liquid-glass-react`

6. **Kubai087 @Kubai087 — 2026-11-04，X 链接未找回，转载页已核对** https://bonjour.bio/posts/6aea84cd8891cfe6275d76b1
   Lumno 作者，把液态玻璃拆成 6 层：投影、模糊提亮、边缘折射、着色、边缘光、文字着色。给卡片/播放器/搜索框方案。
   GitHub https://github.com/kubai087/glasswork ；Lumno https://lumno.kubai.design
   Prompt：`Read https://raw.githubusercontent.com/kubai087/glasswork/main/INSTALL.md and follow it to add Glasswork's liquid glass to my project.`
   参数：浅色 tint 白 6–22%、blur 2px、saturate 180%、brightness 1.06；深色 rgb(20 20 24) 16–38%、saturate 160%、brightness 0.8；折射边宽 44px、偏移 1.1 倍、色散 ±15%

7. **Rida F'kih @ridafkih — 2026-11-20 左右** https://x.com/ridafkih/status/2122834693611819451
   用不可见滚动控制器 + OffscreenCanvas 绕过 iOS Safari 60Hz 上限，让 WebGL 液态玻璃标签栏跑 120Hz，iPhone 18 Pro 实测平均 118fps。
   文章 https://kertas.mukhsin.web.id/article/630

8. **@oneuios — 2026-10-17** https://x.com/oneuios/status/2111364797317124594
   X iPhone App 的 Liquid Glass redesign 概念视频。模板站 https://www.vibecodeapp.com/templates/x-glass （SwiftUI，3 条 Prompt，免费 remix）
   Prompt 开头：“Download/reference the app shown in this post and clone it exactly… Build a native SwiftUI iOS app named X Glass using Opus 5.5. This is the X (Twitter) iPhone app redesigned with Apple's Liquid Glass: a dark-mode profile feed with the native iOS 26 Liquid Glass tab bar that minimizes when you scroll down and expands when you scroll up, and the native glass lens that follows your finger when you press and drag along the tab bar. Use the REAL system TabView with the system Liquid Glass tab bar (Tab API, iOS 26+), NOT a hand-drawn imitation.”

9. **Tim Cook @tim_cook — 2025-06-09，status ID 未找回，媒体逐字引用**
   WWDC25 官宣：“Expressive. Delightful. But still instantly familiar. Introducing our new software design with Liquid Glass.”
   Apple 新闻稿 https://www.apple.com/newsroom/2025/06/apple-introduces-a-delightful-and-elegant-new-software-design/

10. **pdfu @itspdfu — 2026-11-16，status ID 未找回**
    iOS 27.3 beta 2 测回 iOS 26 式柔和滚动边缘，导航栏 tint ≤25% 时底部由硬边改渐变消失，默认关闭。报道 https://www.macrumors.com/2026/11/17/apple-tests-softer-side-of-liquid-glass/

11. **Benji Taylor @benjitaylor — X 设计负责人，2026-11-19 帖 status ID 未找回；2026-12-08 帖已验证** https://x.com/benjitaylor/status/2130123400337330598
    11-19 原文：“Sending this from the future (𝕏 with Liquid Glass)”，晒带 Liquid Glass 的 X 界面。12-08 帖是追踪 X 改动的用户像“协作 changelog”。

12. **@daniel_eubankk — 约 2026-11-18，status ID 未找回**
    “still working on Liquid Glass and filling in the missing pieces.” X 的推送分批，已有用户拿到后 App 内通知已带玻璃外观。

13. **@xah_lee — 2025-11-11** https://x.com/xah_lee/status/1988309779736129597 ；**2025-12-11** https://x.com/xah_lee/status/1998937629447061611
    负面吐槽：圆形气泡遮住窗口一部分；搜索框旁白色“- open”气泡未对齐。反面参考，别只看好评。

14. **@snoah_05 — 2026-08-06，status ID 未找回**
    “Liquid Glass is on its second iteration now. And iCloud on the web still uses 2 year-old assets.”

15. **Aaron Perris — 2026-08-27 前后，status ID 未找回**
    YouTube / YouTube Music iOS 版代码里发现 Liquid Glass feature flag，两个 App 都在准备改版。

其他液态玻璃开源项目（帖子里被引用，未找到对应 X 首发帖）：AndrewPrifer/liquid-dom、dashersw/liquid-glass-js、callstack/liquid-glass（React Native）、Glass-HQ/liquid-glass、Kyant0/AndroidLiquidGlass、likeyun/liKeYun-Liquid-Glass-UI https://github.com/likeyun/liKeYun-Liquid-Glass-UI


## 二、液态玻璃 Prompt：Opus 5.5 那波（2026-09 至 10 月，核心是这套模板）

这波的 Prompt 结构基本一样，别只抄一句话，要抄整套：`<role> / <inputs> / <direction> / <structure> / <build> / Banned`。下面每条只摘核心，完整版点转载页。

16. **vlad @motion_conquest — 2026-09-25** https://x.com/motion_conquest/status/2103510103622308152 ；Prompt 回复 https://x.com/motion_conquest/status/2103777971534495911
    16 秒无缝循环，一个玻璃元素变形为按钮、加载环、勾选、Dynamic Island、播放器、音量滑杆、开关、悬浮 Tab Bar、Activity 卡片、Spotlight、通知横幅，最后变回 Continue 胶囊。
    完整 Prompt https://www.omo.space/workflows/opus-5-5-liquid-glass-ui-motion-reel （约 10,362 字符）
    核心摘录：
    ```
    <role> You are a senior UI motion designer and creative technologist. You build UI animations in code, frame-accurate, and render them to video yourself. </role>
    <inputs> Style: Apple Liquid Glass. Reference platforms: iOS 26, iPadOS 26, macOS Tahoe 26. Format: 1440x1440, 60fps, seamless loop. Song: "Digital Clouds", about 120 BPM, 8 bars, something happens on every beat.
    Palette: light mode. Labels #1D1D1F, secondary #6E6E73, one accent #0A84FF only for on/active/selected. Dynamic Island is the only pure-black element.
    Canvas: macOS Tahoe wallpaper, deep blue #1B3A8C, teal #2BB3B1, violet #7B5CFF, peach #FFB38A, slow parallax drift 12px per bar max.
    Font: SF Pro Display 20px+, SF Pro Text below, else Inter. Icons: SF Symbols-like SVG, medium weight.
    </inputs>
    <direction> Liquid Glass is a lens, not frosted plastic. It refracts the wallpaper, bending strongest at the rim. Light frosting and 10-16% white tint. 1px specular rim lit top-left, fainter counter-highlight bottom-right. Soft contact shadow 0 10 30 at 12% black. Glass never sits on glass. Corners concentric: inner = outer - padding. When glass shapes split/merge, join like droplets, never crossfade.
    Motion: Apple-like springs. Morphs response 0.45 damping 0.86. Presses 0.25 / 0.72. Pointer snap 0.3 / 0.9. Overshoot at most 3%. On press glass lifts and swells scale 1.06-1.12, brighter rim, never shrinks. Tab bar selection is a glass droplet that magnifies icons under it while dragged. Sliders thicken when grabbed and rubber-band past limits.
    Banned: bouncy/elastic easing, overshoot over 3%, particle bursts, neon glows, colored gradients on UI chrome, heavy drop shadows, glass on glass, mismatched corner radii/icon weights, emoji, crossfades, dead time longer than half a beat, anything that looks like a template or Dribbble clone.
    </direction>
    ```
    后接 `<structure>` 32 拍分镜、`<build>` WebGL2 渲染、`<gotchas>`，先测 BPM、画节拍表，等用户 OK 再写代码。

17. **@noahxops — 2026-09-26** https://x.com/noahxops/status/2103887314720284759
    同款模板 JSON 版，“opus 5.5 is killing motion designer”。完整版 https://ipekli.dev/library/liquid-glass-ui-seamless-loop-animation-built-by-opus-5-5-x-2103887314720284759

18. **zero @twoclipping — 2026-09-24** https://x.com/twoclipping/status/2103273003555402193
    通用变形模板，12,893 赞。完整版 https://www.omo.space/workflows/opus-5-5-ui-motion-design-showreel ；https://varg.ai/how-to/make-saas-launch-and-demo-videos
    核心：`<inputs> Ask me for: 8 to 12 UI states I want the shape to become (e.g. button, loader, player, slider, toggle, tabs, chart, command palette, toast), pure black and white or one accent color, and a royalty-free song around 120 BPM.`
    结构：`Button → loader → check → dynamic island → music player → scrub progress → volume slider stretches when dragged past max → toggle flips → knob becomes liquid tab indicator → tabs open into chart with tooltip → collapses into ⌘K → type to filter → enter → toast → back to button.`
    注意：@0xAiky 2026-12-08 https://x.com/0xAiky/status/2111814234090693110 也发了同一模板，归属有冲突；@RaphaelAubryy 2026-09-25 https://x.com/RaphaelAubryy/status/2103401350897823974 转用同一模板做 Product Hunt 发布；@rossaxbt 2026-10-03 https://x.com/rossaxbt/status/2106396375269134597 同款已删帖，镜像 https://createmotion.io/motions/x-2106396375269134597/

19. **zero @twoclipping — 2026-09-26** https://x.com/twoclipping/status/2103835273813496100
    Apple 发布会风格一镜到底产品片，含液态玻璃工具栏/锁屏/音乐播放器变形。完整版 https://www.omo.space/workflows/opus-5-5-apple-style-product-launch-video
    玻璃段：“Glass: a glass word pops in letter by letter, melts into a droplet that stretches into a glass toolbar. The adjust icon turns it into a slider. Dragging relights the photo from day to golden hour… the knob turns into a glass lens while held. It lifts into a glass orb, the next photo opens inside it as a circle, and the orb expands into a lock screen: glass clock digits, date, and a home bar that stretches into a glass music player.”
    构建第 3 条：“Liquid glass: each glass element holds its own clone of the scene behind it, filtered with an SVG feImage displacement map (a rounded-rect distance field) through three feDisplacementMaps at slightly different scales for chromatic edges, plus a rim light.”

20. **@thejohnnyhuy — 2026-09-27** https://x.com/thejohnnyhuy/status/2104149058562506887 ；Prompt https://x.com/thejohnnyhuy/status/2104149060588282154
    同款 Keynote 发布片，27 秒，54 beats @ 120 BPM。完整版 https://createmotion.io/motions/prompt-2104149058562506887/
    同模板复跑：@aifeelforme 2026-10-05 https://x.com/aifeelforme/status/2107129432712339524 ；@reinexbt 2026-10-06 https://x.com/reinexbt/status/2107496124151931160 已删，镜像 https://createmotion.io/motions/x-2107496124151931160/ ；@ultimaxbt 2026-10-05 https://x.com/ultimaxbt/status/2107123710251434330 已删，镜像 https://createmotion.io/motions/x-2107123710251434330/ ；@rossaxbt 2026-10-04 https://x.com/rossaxbt/status/2106758817161597021 已删，镜像 https://createmotion.io/motions/x-2106758817161597021/

21. **@twoclipping — 2026-10-03** https://x.com/twoclipping/status/2106526359589675085
    22 秒 AI lab 风格发布片，全部控件都是液态玻璃。完整版 https://createmotion.io/motions/x-2106526359589675085/
    核心句：“Every control (the prompt bar, the settings panel, the caption pill) is liquid glass: the scene behind it frosted, its edge bending that scene like thick glass, a top sheen, a bright rim and a soft lift shadow. Glass on plain white shows nothing, so put a slow pastel aura in my brand colours, or a blurred wash of the photo, behind it.”

22. **@viktoroddy — 2026-10-02** https://x.com/viktoroddy/status/2106061619176620344 ；Prompt https://x.com/viktoroddy/status/2106062582243344412
    “No Spline. No Blender. No 3D designer. Just Opus 5.5 and 1 prompt for this liquid glass hero section.” 可旋转 3D 玻璃立方体折射背景大标题，带色散，单文件 hero。
    Prompt 开头：“Build a single standalone index.html file (inline CSS + inline JS, no local assets, no build step) containing ONE full-screen hero section: a black "Design World" landing hero with a rotatable 3D glass cuboid in the centre that refracts a huge background headline with chromatic dispersion.”
    项目 https://motionsites.ai/?prompt=design-world ；完整版 https://jasonzhu.ai/en/prompts/claude-opus-5-5/2106061619176620344

23. **@vib3coded — 果冻系列，玻璃控制面板 → 移动端 bottom sheet（7 条，教 AI 加抽屉最直接的范例）**
    共同写法：右侧玻璃控制面板，移动端变成 bottom sheet。全文归档在 jasonzhu.ai。
    - Castle Jelly 2026-10-09 https://x.com/vib3coded/status/2108649845405929924 — “Build a single-file WebGPU ‘material study’ page called ‘Castle Jelly’… glass control panel on the right, ‘How to play’ line at the bottom-left, UI in English, mobile bottom-sheet layout.” 演示 https://castle-jelly-astra.vercel.app ；Claude https://claude.ai/artifact/MLKuCSyYBUqaRpsxCVaqvk
    - Lock Jelly 2026-10-14 https://x.com/vib3coded/status/2110329593441796383 — “Right: a frosted-glass control panel (a bottom sheet on mobile) with: buttons Hurry…, Toot…, Throw bread, Rubber duck…; a liveliness meter; tallies Trips · Lockfuls · Fed; sliders Firmness, Wave damping, Paddle speed; Reset, Pause, Sound on/off, View.” 演示 https://lock-jelly.vercel.app/
    - Iceberg Jelly 2026-10-14 https://x.com/vib3coded/status/2110517313413796092 — “A glass control panel on the right that turns into a bottom sheet on mobile: Buttons: Calve, Cast off / Full ahead, Throw fish, Horn (Space). A water-energy meter; tallies Calved, Capsized, Fed; Sliders: Firmness, Wave damping, Snowfall. Reset, Pause, Sound on/off, View.” 演示 https://iceberg-jelly.vercel.app
    - Dam Jelly 2026-10-26 https://x.com/vib3coded/status/2114512807500615723 — “On mobile the controls panel becomes a bottom sheet. If WebGPU is unavailable, show a clear fallback card. Respect prefers-reduced-motion. No page scroll.” + “Verify with headless Playwright screenshots and an end-to-end test that drives every button, tap target, slider and the mobile sheet, and checks for zero console errors.”
    - Offshore Jelly https://x.com/vib3coded/status/2113401221910253853 — “Mobile: a bottom sheet with the controls, touch orbit and pinch zoom.”
    - Spaceport Jelly https://x.com/vib3coded/status/2114132632166347208 — “Mobile bottom sheet, touch orbit, pinch zoom; a fallback message without WebGPU.”
    - Japanese Shrine Jelly https://x.com/vib3coded/status/2110014604524896392 — “a floating pill dock… responsive to 390 px (panel becomes a bottom sheet), prefers-reduced-motion respected”

24. **非 X 的液态玻璃 Prompt 库（附录，不计入 X 帖数，但可以直接抄）**
    - Ping https://ping.design/styles/liquid-glass/ — 可直接贴 Claude / Cursor / v0 / Lovable / Bolt。开头：“Restyle my project in the Liquid glass style. Change how it looks, not what it does… The style in one line: Clear, lens-like capsules and panels with bright specular edges, floating over vivid colour or imagery, with large concentric radii.” 内含 `backdrop-filter: blur(12px) saturate(190%) brightness(1.08)`、悬浮胶囊导航、按压缩到 0.97 再 250ms 弹回。
    - https://liquidglassdesign.com/blog/liquid-glass-prompt — 191 条，关键词 refraction、lensing/magnification at the edges、specular rim、chromatic dispersion、caustics、backdrop content、clear/thin/low-tint。示例含 Midjourney 参数 `--ar 1:1 --style raw --stylize 250`
    - https://www.templatescenter.com/blogs/liquid-glass-ui-prompts-20-templates-that-work — 25 个模板，配方 blur + 半透明 tint + 边框 + 阴影 + 高光，五件套缺高光就是普通 glassmorphism，并要求写明最小对比度。
    - https://uilingo.dev/styles/liquid-glass/ — 关键词：“clear thick glass”、“specular rim highlight”、“lens edge glow”、“floating capsule controls”、“full-bleed vivid imagery”、“glass tab bar droplet”、“continuous corners”、“tinted glass primary button”
    - Stringers Orb http://stringers.io/en/motion/liquid-glass-floating-orb/ / Tab Bar http://stringers.io/en/motion/liquid-glass-floating-tabbar/ — “Add the "Liquid Glass Floating Orb" animation to my app. Fetch the reference implementation below and adapt it; do not rewrite it from memory. SwiftUI 568 行 / Expo 631 行… Keep the timing constants, spring parameters and gesture thresholds exactly as in the source, replace the demo palette and copy with my design tokens, and add a Reduce Motion fallback.”
    - Motionboard https://motionboard.app/recipes/liquid-glass-effect/ — 每个透镜是同一内容的放大复制品、裁成胶囊，`saturate(1.2) contrast(1.03)`；控件静止时实色、仅拖动时变玻璃。`npx skills add krisyangdev/motionboard`

---

## 三、UI 设计排版 / 布局词典（中文为主，最贴合“怎么跟 AI 说排版”）

25. **Adrian Punk @AdrianPunk115 — Vibe Coding 视觉词典（上篇），2026-08-04** https://x.com/AdrianPunk115/status/2084538166577602899
    82 条上篇 41 条：布局、页面结构、导航、组件四层，每词给概念 + 场景 + 可直接复制给 AI 的提示词。核心吐槽：“很多人让 AI 做网页时，只会说：帮我做一个高级、简洁、有设计感的网站。问题在于，‘高级’‘简洁’‘有设计感’都不是明确的网页结构。”
    摘录：
    - 侧边栏：“为 Punk 的 Journal 页面添加左侧 Sidebar，宽度为 260px”
    - 轮播：“在 Punk 首页添加 Featured Projects Carousel，一次展示 1 个主项目和下一项目的一小部分预览，提供 Previous、Next 按钮和 01 / 05 序号；默认不自动播放，支持触摸滑动和键盘操作，用户启用 reduced motion 时取消滑动画。”
    - 弹窗：“Open a Modal when Punk's site's Contact button is clicked. The Modal contains: name, email, project type, and message. When opened, move keyboard focus to the title or first input. When closed, return focus to the trigger button. Use the native dialog element with showModal(). Support Esc to close”
    - 抽屉：第 32 条 Drawer，“一个从屏幕左侧、右侧或底部滑出的面板，可以展示导航、筛选、设置或详情”，适用移动导航/筛选/设置/详情预览/购物车/通知中心
    - 卡片式布局：“为 Punk 的个人网站创建一个响应式卡片式布局，项目区展示 6 张独立卡片，每张包含项目封面、项目名称、两行简介、技术标签和‘查看项目’按钮；桌面端三列，平板端两列，手机端单列；使用米白背景、深绿色强调色、细边框、克制圆角和轻微阴影。”
    - Bento Grid：“为 Punk 设计一个 Bento Grid 个人主页，左侧使用一张大型 Hero 卡片展示姓名、身份介绍和主要按钮，右侧使用大小不同的模块卡片展示 About、Skills、Latest Writing 和 Contact，底部放一张横向 Featured Project 卡片；”
    - 完整页总 Prompt：“桌面端使用 Sticky Navbar，移动端使用 Hamburger Menu 并从右侧打开 Drawer；项目详情顶部显示 Breadcrumb；单页区块使用 Anchor Links。联系表单使用 Modal，作品图片支持 Lightbox，保存和复制操作使用 Toast，FAQ 使用 Accordion，站内快速跳转使用 Command Palette。”
    全文转载 https://www.jxxy.net/ai/articles/adrianpunk115-vibe-visual-dictionary/

26. **Adrian Punk — 视觉词典（下篇），2026-08-05** https://x.com/AdrianPunk115/status/2084932520953753985
    下篇 41 条：滚动动效、加载反馈、视觉风格、高级效果。
    摘录：Scroll Reveal “标题、正文、项目卡片进入视口时淡入并向上移动 16px，动画时长 400—600ms；同一组卡片轻微错峰，不要整页同时动画；用户启用 prefers-reduced-motion 时取消位移动画，只保留即时显示或轻微淡入。” 横向滚动 / 无限滚动用 CSS Scroll Snap / IntersectionObserver。玻璃：“Hero 可以局部使用克制 Glassmorphism 和低饱和 Gradient Mesh。不要把所有元素都做成透明玻璃卡片。” 骨架屏、Loading Button、Empty State。

27. **Adrian Punk — 网页动效词典（上篇），2026-09-14** https://x.com/AdrianPunk115/status/2099485951701721585
    16 个词：触发方式（Hover、滚动、点击、状态变化）+ 基础动效（Easing、Stagger、Fade、Slide、Clip-path、Line reveal）。
    摘录：“页面打开时，主标题使用按行显现（Line reveal），说明文字随后淡入（Fade in），三张卡片交错出现（Stagger）。整体柔和、克制，正文不要逐字播放。”

28. **Adrian Punk — 网页动效词典（中篇），2026-09-15** https://x.com/AdrianPunk115/status/2099772129478869309
    第 17–36 个词：按字符显现、打字机、乱码解码、文字变形、视差、横向滚动、滚动缩放、磁吸按钮、倾斜卡片、光标跟随、聚光灯。
    摘录：“只让主标题中的四个关键词使用按字符显现（Character reveal），字符依次淡入并轻微上移。其他文字保持整行出现，整段动画快速完成。”

29. **Adrian Punk — 麦肯锡风格视觉 Prompt，2026-06-03** https://x.com/AdrianPunk115/status/2062080784572534958
    “你是一名顶级管理咨询视觉总监、麦肯锡风格视觉设计师、现代主义平面设计师、商业概念视觉导演、字体排版设计师、信息图系统设计师。你的任务不是做普通PPT……围绕用户输入主题，创作一张具有：‘麦肯锡式理性气质 + 高端咨询报告视觉 + 文字主导 + 视觉隐喻 + 标题信息重构 + 极简商业图形 + 清晰商业叙事’……” Skill 版 https://skillmd.com/skills/renky1025/mckinsey-cover

30. **Adrian Punk — 弥散风视觉 Prompt，2026-06-08** https://x.com/AdrianPunk115/status/2063917216261624030
    “你是一名顶级视觉设计总监、实验海报设计师、独立杂志封面导演、复古印刷美术指导、弥散渐变艺术家、字体排版设计师。请围绕我输入的主题，生成一张具有：‘复古弥散渐变 + 编辑杂志排版 + 胶片颗粒 + 印刷噪点 + 抽象色彩系统 + 多变字体结构 + 高级视觉留白’的概念海报。”

31. **Morry4AI @Morry4AI — AI 设计词典三篇，2026-10-21 / 10-23 / 10-26**
    - 上篇 https://x.com/Morry4AI/status/2112805095918489630 — 画面结构五维度：画幅与区域、构图、位置与对齐、空间与密度、层级与视觉重心。组合示例：“创建一张 16:9 横版图片。使用非对称构图和两栏布局。人物位于画面右侧 1/3，左侧保留约 40% 负空间用于标题。所有文字保持左对齐，增加元素之间的间距，降低整体视觉密度。主标题作为第一视觉层级，人物作为第二层级，副标题作为第三层级。”
    - 中篇 https://x.com/Morry4AI/status/2113514783010148821 — 视觉五维度：字体、颜色、形状、材质与效果、风格。示例：“整体采用 Editorial Design。主标题使用超粗 Sans Serif，Heavy 字重，略微收紧 Tracking。以抹茶绿作为 Primary Color，降低 Saturation；米白作为基础背景，黑色作为辅助色，不自行增加新的颜色。图形以 Geometric 为主，使用统一的 Stroke Width 和轻微 Rounded Corners。整体保持 Matte 哑光质感，加入非常轻微的 Grain，光线使用 Soft Light。”
    - 下篇 https://x.com/Morry4AI/status/2114595668719509846 — 设计边界：参考不等于复制、固定项与可变项、Only 限定修改范围、Avoid / Do Not 禁止项、一致性。模板：“参考：基于现有 Morry 系列封面继续设计。参考上一张图片的字体、色板、贴纸语言和整体视觉风格，但不要复制上一张的构图。固定项：保持 Morry 的角色外观、人物比例、服装、品牌抹茶绿色、字体体系和整体视觉规则不变。可变项：可以根据本篇主题重新设计 Morry 的动作、画面构图、辅助图形和场景关系。禁止项：不使用霓虹发光、赛博朋克、玻璃拟态、复杂 3D 材质、过多装饰图标和新的品牌颜色。一致性：最终图片需要与已有 Morry 系列保持角色、品牌和风格一致。”

32. **@Mnilax — Moonchild 设计系统，转载 2026-06-11，X 链接未找回**
    项目 https://moonchild.ai/ ；转载 https://www.uisdc.com/claude-code-design-system
    Prompt 原样：
    ```
    build a design system for a dark-first analytics dashboard for an AI engineering tool. deep navy surface, one high-contrast accent for primary actions, Inter for everything, high data density, generous use of charts and status pills. components: cards, data tables, tabs, status badges, KPI tiles. include guidelines for when to use a drawer vs a modal and how empty and loading states look.
    generate the 10 core screens for the dashboard using the attached design system: overview, cost-by-model, latency, token usage, agent status, alerts, a single-agent detail, settings, billing, and empty/first-run. keep the nav, cards, and chart styles consistent across all ten.
    here is our design system (attached). build the cost-by-model screen as a React component. use only the tokens, components, and spacing defined in the system. do not introduce new colors, radii, or font sizes. if something isn't covered by the system, stop and ask instead of inventing it.
    ```
    效果：首次生成即符合品牌规范的页面从 10 个里 2 个提升到 9 个，调样式时间从约 6 小时缩到约 40 分钟，AI 自发明的一次性色值从 19 个降为 0。

33. **Prajwal Tomar @PrajwalTomar_ — 2026-10-06** https://x.com/PrajwalTomar_/status/2107473991506202837
    AI 生成 UI 千篇一律是因为模型没见过好设计，解法是给 Claude 真实设计师做的组件/画廊而非更长提示词。26 个资源，Top 5：shadcn/ui、21st.dev、Magic UI、Mobbin、DESIGN.md；另有 Aceternity UI、Motion Primitives、Uiverse、SmoothUI、Shadcnblocks、MicroKit、Refero Styles、Godly、Minimal Gallery、Awwwards、Landing.love 等。
    三步法：“确定风格。从下面的画廊中挑出 2 到 3 个你喜欢的设计，把截图给 Claude，并告诉它你每个设计里喜欢什么。” / “给它真实的组件。把 Claude 指向 shadcn/ui 这样的组件库，让它别再退回自己的默认样式了。” / “加入你的品味。调整颜色、文案和间距，直到它感觉像是你自己做的。”

34. **ZayvenKnox @ZayvenKnox — 2026-03-28** https://x.com/ZayvenKnox/status/2037736864854225345
    10 条 Claude Opus 4.6 设计 Prompt，一次做完整设计系统、品牌手册和 47+ 营销素材。
    PROMPT 1：“Act as Apple Principal Designer. Build a complete design system for [BRAND]. Include foundations: color system (primary, semantic, dark mode, contrast, usage), typography (9 levels, responsive scale, accessibility), 12-column grid, 8px spacing. Design 30+ components with states, anatomy, usage, accessibility, and code specs. Add patterns, design tokens JSON, principles, do's/don'ts, and dev guide. Publish-ready.”
    PROMPT 3：“Act as a Senior Apple UI Designer. Design a full UI for [APP TYPE] based on [PERSONA], goals, and pain points. Follow Apple HIG. Detail 8 core screens with wireframes, components, interactions, empty/error/loading states.”


## 四、教 AI 做具体功能：滑动、抽屉、弹窗、导航、标签栏、轮播（最贴合你说的“加个滑动/抽屉功能”）

35. **@showheyohtaki — UI 零件名 24 个，2026-10-10** https://x.com/showheyohtaki/status/2108769747953488004 （日文）
    核心论点：说“ドロワー / アコーディオン / トースト”比说“好看一点”更容易出想要的零件。配套 UI pack 覆盖 modal、drawer、bottom sheet、tabs、carousel、hamburger menu。
    GitHub https://github.com/showheyohtaki/motion-prompt ；画廊 https://showheyohtaki.github.io/motion-prompt/
    Prompt 原样（英文版）：
    - “Open a drawer from the left when the menu button is pressed: 40% of the screen wide, sliding in over 0.4 s, with the page slightly dimmed.”
    - “When the delete button is pressed, show a confirmation in a modal dialog. Dim the page about 40% and fade it in over 0.3 s with a slight scale-up.”
    - “Put three tabs at the top of the pricing page. On click, slide the underline over 0.25 s and cross-fade the content in 0.2 s.”
    - “Turn the top images into a carousel: the right arrow moves one slide in 0.4 s, with position dots below.”
    - “Show the details in a bottom sheet when "View details" is tapped: 40% of the screen tall, rising over 0.4 s, closing when dragged down.”

36. **@showheyohtaki — 落地页动画名合集，2026-10-08** https://x.com/showheyohtaki/status/2108065874511077598 （日文）
    “ClaudeやCodexでLPを作るとき、「この辺をおしゃれに動かして」では狙った動きはまず出せない。「パララックス」「スティッキー」「スクロールスナップ」と名前で頼めば、思い通りの動きが実装できます。”
    同系列：镜头运动 2026-10-11 https://x.com/showheyohtaki/status/2109112248832503895 （FPV、rack focus、whip pan）；动效名 2026-10-13 https://x.com/showheyohtaki/status/2109840044554891464 （stagger、overshoot、mask transition）。
    项目同上 https://github.com/showheyohtaki/motion-prompt ，后整理成 144 个名称，MIT 开源，安装 `npx skills add showheyohtaki/motion-prompt`，用法：“用 #012 和 #045 让这支产品影片看起来更专业”、“把标题出现的部分换成 motion-prompt 的 #005”。介绍帖 @Voxyz_ai 2026-10-17 https://x.com/Voxyz_ai/status/2111502499048026232

37. **@edo_lunardi — 滚动驱动的评价抽屉，帖号 2085743043982897338** https://x.com/edo_lunardi/status/2085743043982897338
    产品站滚动驱动评价抽屉，堆叠文件夹随滚动打开，露出终端风格评价卡片，Lenis + Motion 实现。直接对应“抽屉 + 滑动”。无公开 Prompt，概念视频。

38. **@jaimintf — 2026-11-20** https://x.com/jaimintf/status/2123786458721116225
    “stop making people relearn their iphone. give your ai agent these 10 rules.” 10 条原生感规则：骨架屏、乐观 UI、等宽数字、圆角、滑动关闭 sheet、共享元素转场、短信验证码自动填充、撤销代替确认等，规则本身在视频里。
    Skill https://claudeatlas.com/skills/mokhselim/native-feel-ui-rules/ （`claude install-skill mokhselim/native-feel-ui-rules`）

39. **@MSchwaibold — Shopify 移动 App 重建，2026-10-30** https://x.com/MSchwaibold/status/2116172488413425911
    帖文本身无 Prompt，但它是复刻 Prompt 的源头。复刻模板 https://www.vibecodeapp.com/templates/shopify
    核心句：“Clone the app shown in this post exactly: Shopify's newly rebuilt iOS mobile admin app… Pills and floating buttons are glassy capsules: use iOS 26 Liquid Glass (.glassEffect(.regular.interactive(), in: .capsule)) when available… Floating bottom tab bar (glass capsule, ~64 pt high, inset 16 pt from the sides and bottom) with 4 icons on the left: Home, Orders, Products, Search; and on the right a separate round glass button with the Sidekick glyph… Every state change uses springs (response ~0.45, damping ~0.8), matchedGeometryEffect for morphs, and light haptics on taps.”

40. **@guerriero_se — 2026-07-06** https://x.com/guerriero_se/status/2074141065104576781
    悬停一个 tab 时相邻 tab 轻微倾斜 / 位移的 tab bar 动效。“Skewed, adjacent hover effect.” 无完整 Prompt，图标来源 https://nucleoapp.com/

41. **@cabbitar — watchOS 表盘两条（一条 Prompt 做完整 App 的范例）**
    - 2026-11-22 https://x.com/cabbitar/status/2124559176684704158 — “it's not an app you can download. it's 1 Claude prompt”，SwiftUI watchOS 动态表盘：3 层发光粒子随手腕倾斜视差移动。完整 Prompt 见 https://createmotion.io/motions/x-2124559176684704158/ ，要点：SpriteKit 3 层粒子、CoreMotion gravity 低通滤波、远 4pt / 中 10pt / 近 18pt、TimelineView 每分钟、Dim mode 暂停粒子、WidgetKit complication。
    - 2026-11-19 https://x.com/cabbitar/status/2123480483010945091 — 30 分钟做 Apple Watch 自定义表盘：40 个小球随手腕倾斜滚落，可切换网球 / 金条 / 钻石 / 篮球皮肤。Prompt：“Build a watchOS app in SwiftUI that looks like a watch face. Full-screen SpriteKit scene via SpriteView, with an edge-loop physics body… Spawn 40 balls with SKPhysicsBody(circleOfRadius:), restitution 0.4, friction 0.3. Use CMMotionManager deviceMotion at 60 Hz and map gravity.x and gravity.y to scene.physicsWorld.gravity…” 模板 https://www.vibecodeapp.com/templates/tilt

42. **Claude App 新移动端体验：底部 tab bar（产品发布帖，无 Prompt，仅作真实来源）**
    - @daniel__designs 2026-11-20 https://x.com/daniel__designs/status/2123860186951516287 — Chat / Projects / Code / Artifacts 新导航与 tab bar
    - @RobertJBye 2026-11-21 https://x.com/RobertJBye/status/2123930535437504635 — 演示视频
    - @pranathiperii 2026-11-20 https://x.com/pranathiperii/status/2123861044464693453 — 首页直接开新 code session、悬浮 code composer、Projects 多线程一览

43. **@emilylambert — Hover reveal，帖号 2005113433780617713** https://x.com/emilylambert/status/2005113433780617713
    SuperDesign 提示词库收录的悬停揭示效果源帖，全屏头像背景 + 悬停时果冻 blob 光标跟随。收录页 https://vibui.dev/prompts/hover-reveal-effect-0153a8 ；仓库 superdesigndev/superdesign-prompts

44. **@darel023 — 时序与缓动研究，帖号 2103424524297420829** https://x.com/darel023/status/2103424524297420829
    把时长、延迟、缓动设为可编辑参数，时间轴与动画用同一事件标记，可拖动预览。参考视频 https://r.open-design.ai/files/9537f74029753a874aa0ab5d9dc223039949504c864ff3a36216d22368dc12a4

45. **@Voxyz_ai — huashu-art-motion，2026-10-12** https://x.com/Voxyz_ai/status/2109690569563746755
    35 种艺术风格动画 skill，Opus 5.5 能用代码画 15 秒动画。安装 `npx skills add alchaincyf/huashu-art-motion`
    Prompt：“Use huashu-art-motion to make me a 15-second animation… 1. First check for uv, ffmpeg and Playwright Chromium… 2. Ask me what it's about, who it's for, and whether it's landscape or portrait. From the material layer pick 3 styles that fit, three-star ones first… 3. Once I pick, give each scene one main action plus two motif loops…”

---

## 五、规则类：别说“好看一点”，给具体数字和禁令

46. **@kvnkld — 2026-06-16** https://x.com/kvnkld/status/2066863634949779464
    “Polish is not a feature you prompt for. You can't type ‘make it premium and smooth’ and get there.” 每条规则给：规则本身、怎么跟 AI 说、在 Figma 里怎么准备。
    Prompt 原样：
    - “Use cubic-bezier(0.22, 1, 0.36, 1) for all transitions, and a slight overshoot curve cubic-bezier(0.35, 1.55, 0.65, 1) for anything that pops in, like a badge appearing with a tiny bounce.”
    - “Hand the model your variable block first and say "use only these tokens, no one-off values." This one instruction kills 80% of the "AI slop" look.”
    - “Make the slider feel like a real physical object, not a web input. When I flick it, it should keep gliding and slowly coast to a stop…”
    转载 https://bittide.aicompass.dev/article/6aa384ce-6306-4737-8358-d9ad04db69a0

47. **@ZacharyZhang — 2026-11-25** https://x.com/ZacharyZhang/status/2125643199158817074 （中文长文）
    AI 生成前端的四个通病：外框套内框、满屏解释文字、高饱和渐变、多级菜单一碰就乱跳。只说“做简洁一点”AI 听不懂，要换成具体数字、比例和禁令，拆成 5 个规则模块。
    要点：九比一配色（九成黑白灰，一成一种颜色用在主按钮或关键状态）；间距拉大到常规 1.5 倍；字体 #181818 / #6A6A6A；4px 栅格，只用 4、8、12、16、24、32；24px 外框装 18px 图标，线条 1.5px；平时藏次要按钮，悬停再显示；安全三角区防菜单误切。
    博客 https://zacharyzhang.com/blog/ai-frontend-design-rules

48. **@karpathy — 2026-01-26** https://x.com/karpathy/status/2015883857489522876
    通用 Agent Prompt 方法论，不是 UI 专帖，但这波很多长 Prompt 都按这个思路写。
    “Don't tell it what to do, give it success criteria and watch it go. Get it to write tests first and then pass them. … Change your approach from imperative to declarative to get the agents looping longer and gain leverage.”

49. **@Jakubantalik — Border Beam，2026-07-02** https://x.com/Jakubantalik/status/2072707368157143398
    Border Beam 效果库 180k+ 安装，新版支持动态颜色、5 种类型、playground、深浅色模式、零依赖，可直接给 Claude Code / Cursor / Codex 用。
    http://beam.jakubantalik.com ；GitHub https://github.com/Jakubantalik/transitions.dev ；`npx skills add Jakubantalik/transitions.dev`
    同作者 Voice Ring 2026-11-02 https://x.com/Jakubantalik/status/2117304731290771737 — 语音 UI，光环随声音方向弯曲、按情绪变色。https://libraries.dev/voice-ring

50. **@viktoroddy — 设计三件套，2026-11-03** https://x.com/viktoroddy/status/2117585451502719144
    studio.motionsites.ai + motionsites.ai（800+ 3D 网站 Prompt，粘贴进 Claude 即用）+ land-book.com（落地页灵感）。核心写法是 copy → paste into Claude → ship。
    同作者：2026-06-10 https://x.com/viktoroddy/status/2064703131808584116 Claude Fable 5 教程，https://motionsites.ai ；2026-09-26 https://x.com/viktoroddy/status/2103802280617402509 一句话：“Create a launch video for MotionSites AI, just hit 1 million monthly visitors after 8 months after launch.”

---

## 六、Opus 5.5 出片周：动效 showreel 一句话 Prompt（同一模板多作者复跑，价值在“锁死时长+体裁+强度”）

51. **@stephanlivera — 2026-09-25** https://x.com/stephanlivera/status/2103315922098470926
    源头，1,6 万赞。“make a dynamic 15-second motion graphics video that shows what an incredible motion designer you are, like it's your showreel for a résumé. go all out.”
    复跑：@ajith_io 2026-09-25 https://x.com/ajith_io/status/2103449416325890146 （Remotion 渲染）；@shneural 2026-09-24 https://x.com/shneural/status/2103151003272962130 （Opus vs GPT-6 Astra 同题对照，Opus 耗时约 1.5 小时、API $81）；@sudo_kiran 2026-09-27 https://x.com/sudo_kiran/status/2104194783178785203 （40 秒产品演示）；@ajith_io Distilbook 30 秒 https://x.com/ajith_io/status/2103541149709615243 ；@itisRazak Distilbook 40 秒 https://x.com/itisRazak/status/2103517930424332386 ；@devteamdrew 2026-09-22 https://x.com/devteamdrew/status/2102436464323661880 （只有 “Made with @claudeai Opus 5.5”，无 Prompt）

52. **@twoclipping — UGC 广告生成器 / 3D 视频轮播，2026-09-23** https://x.com/twoclipping/status/2102554209166000267
    20 秒产品发布模板，含 3D 视频轮播（carousel）。完整版 https://createmotion.io/motions/twoclipping-6dd14e/
    核心：`<inputs> Ask me for: the product name and a one-line promise, 3 to 5 UI moments to show, one accent color, 10 to 20 real vertical clips I own, and a royalty-free song with a clear drop.`
    结构节选：“The drop: a circle opens out of the button into a dark scene. Then one move per bar: a wall of real clips with a scan line and 3 winners, … a 3D carousel of real videos with floor reflections and a motion-blurred whip onto one hero clip…”

53. **@deedydas — 2026-09-23** https://x.com/deedydas/status/2102787937482252537
    反面例证：一句话 Prompt 也能出片，但前提是模型自己补全。“make a modern slick and punchy video for a modern startup that works on inference” — 作者补充：“no video gen model was used here, no additional libraries. Just javascript, playwright and ffmpeg. Claude coded this website animation and took a video of it!”

54. **@elie2222 — 2026-10-05** https://x.com/elie2222/status/2107186094777434454
    用代码 + AI Agent 做产品视频的完整 Prompt，Inbox Zero 的 landing hero、发布片和约 15 个演示，每条成本远低于 1 美元。完整版 https://createmotion.io/motions/x-2107186094777434454/
    开头：“Copy everything below the line into a coding agent (Claude Code, Codex, etc.). Fill in the {{…}} placeholders first. You are producing product videos for {{PRODUCT}} ({{ONE-LINE DESCRIPTION}}). … They are made entirely with code: there's no screen recording and no video editor. … Every video is an HTML/CSS/JS page whose every frame is a pure function of time t. Headless Chrome screenshots each frame, and ffmpeg encodes them.”

55. **@notdwd — 两条，2026-09-27 / 09-28**
    - https://x.com/notdwd/status/2104138101102621133 — 7.5 秒 prompt-to-website 揭示：一个 prompt 输入框打字、点发送，框本身变成完整落地页。完整版 https://createmotion.io/motions/x-2104138101102621133/
    - https://x.com/notdwd/status/2104401208958230764 — “STOP asking Opus 5.5 to invent motion from scratch. good motion still starts with taste + creative direction.” 含磨砂玻璃 prompt box，拿参考片翻拍，12 秒方形产品 sting。

56. **中文区 Opus 出片周（2026-09-22—27，教 AI 做视频/动效的中文帖，Prompt 多为一句话 + 放开工具）**
    - 宝玉 @dotey 2026-09-25 https://x.com/dotey/status/2103683057689522564 《什么是 Transformer》12 分钟：“帮我用 js 制作一个视频，主题是：什么是 Transformer。要深入浅出，让高中生也能看得懂，不仅 high level 说的清楚，也要有细节，包括注意力机制，甚至一些数学概念。你可以用任何工具或者安装工具，可以联网检索。请给我惊喜。”
    - 宝玉 @dotey https://x.com/dotey/status/2103964025683927166 《中华文明史》：反向写法，把规矩写满，配乐当时钟、乐器随年代演进、两种画风交替、先定拍点网格和分镜表再渲染。
    - WY @akokoi1 https://x.com/akokoi1/status/2102583898865873225 《中华五千年》线稿：“做一个动画，快速回顾中华五千年的历史。风格轻松有趣，动画格式为线稿，添加合适的音乐，请务必做到引人入胜。”；同作者 https://x.com/akokoi1/status/2102606609574941028 《大气环流》加三条：中英双语字幕、TTS 解说、TTS 文档放项目里。
    - DiscusFish @bitfish https://x.com/bitfish/status/2103647787795824856 《智胜恶魔》：一句话 + 放开并行度和工具权限，围绕“魔鬼控制人类最简单的方法，就是让人保持漂流状态。98% 的人终其一生都在漂流。”做 1–3 分钟 2D 讲解动画。
    - Axton @AxtonLiu https://x.com/AxtonLiu/status/2102827887732932956 83 秒口播改线稿动画：人像缩右下角圆形画中画，主画面跟着内容画概念，原声、原字幕、时长不变。
    - LinearUncle @LinearUncle https://x.com/LinearUncle/status/2103128559174971663 Manim 讲导数：“请用 Manim 给我制作一个导数概念学习的视频，要求通俗易懂，并且有例子，引人思考。配音使用 edge-tts。”
    - 歸藏 @op7418 https://x.com/op7418/status/2103148288400924827 CodePilot 宣传片，经验沉淀成 `guizang-product-video-skill`；同作者 https://x.com/op7418/status/2104085484347818226 手游高光时刻动效：单文件 HTML、Three.js、GSAP、Canvas 粒子、Web Audio，五段演出节奏 + 交付前自检。
    - 卡尔 @aiwarts https://x.com/aiwarts/status/2103419586964316483 GoodCase.ai 30 秒宣传片：先核对真网站和本地代码再决定展示什么，网站功能、界面文字和案例效果必须有实际依据；开头 3 秒放最抓人的真实案例。
    - riba2534 @riba2534 https://x.com/riba2534/status/2102470079254556793 鹈鹕骑自行车可玩 3D 网页，19.1 万浏览，中文区最高；代码开源。
    - SuSu @NFT_Chen https://x.com/NFT_Chen/status/2102672063668670725 雨夜街角便利店 Three.js 场景漫游。
    - Feicai @zhu185178 https://x.com/zhu185178/status/2103757767727255661 《雨站》30 秒 2.5D 分镜预演：GPT Image 画原画、Real-ESRGAN 放大、Depth Anything 估深度、自写 Python 做 2.5D 渲染、Kokoro 配中文台词。

57. **@claudeai 官方 — 2026-05-21** https://x.com/claudeai/status/2057487463518548073
    Claude Design 作品展示串，转发 6 位用户作品。串内无 Prompt，仅作来源备查。


## 七、没找回 status ID 的线索（不要猜 ID，要补就按作者+日期在 X 内搜）

- @lencx_ 2026-12-01 Glisse 1.0 中文介绍：React 组件库 + 4 种玻璃参数 + 主题变量，仓库带 `skills/glisse`。GitHub https://github.com/0kzh/glisse
- @cheery9998 2026-11-28 4 个开源工具推荐，首推 agy-beautify 液态玻璃主题 + 自动压缩上下文，该帖使项目单日涨星 29 颗。https://github.com/hongyanmo/agy-beautify
- @edo_lunardi 2026-11-30 “Liquid Glass refracting real DOM on WebKit at 60fps”，转载 https://agihunt.info/en/p/1a22cf34270d50ec22584291811
- @AppsLab_Co 2026-10-02/03/07 Liquid Glass Widgets 安卓小部件包上架 Google Play（$0.99，500+ 玻璃风小部件 + 600+ 壁纸），X 抽奖冷启动，首周约 1,200 安装
- @Hjkvg16 2026-10-18 Cockpit：Claude Code 液态玻璃控制台，上下文是 draining glass、5 小时限额是 fuel gauge。https://github.com/ilyasalmd/controlcentre_id ；`/plugin install cockpit --marketplace ilyasalmd/controlcentre_id`
- @chunxiangai 约 2026-11-06 ColorOS COUI 液态玻璃“拿来主义”：COUI 是 ColorOS 官方界面库，其中的液态玻璃、页面顶部模糊是致敬 iOS 的安卓梯队里最能打的
- @CodePen 2026-11-02 官方账号用 Glisse 链接演示 CodePen 的 AI 功能，Glisse 第二波传播节点。https://glisse.kelvinzhang.com
- @ssamat 2026-05-05 回应 Pixel 套液态玻璃效果图传言，明确 Android 17 不会采用 Apple 的 Liquid Glass：“Not happening! Y'all are wild.” 谷歌坚持 Material 3 Expressive 路线
- @itsandrewgao 2026-02-28 UI 组件词典帖，16,928 赞、27,544 收藏，核心观点是“Agent 生成 UI 的质量瓶颈是用户的组件词汇量，不是模型能力；知道 bento grid、marquee、accordion、command palette 这些名字，模型才能准确产出”。配套项目 https://component.gallery （60 个组件、95 个设计系统、2676 个示例），status ID 未找回

## 八、附录：非 X 来源，但可以直接抄的 Prompt 库（不计入 X 帖数）

- Ping Liquid Glass https://ping.design/styles/liquid-glass/
- Liquid Glass Prompt 指南 https://liquidglassdesign.com/blog/liquid-glass-prompt
- 25 个模板 https://www.templatescenter.com/blogs/liquid-glass-ui-prompts-20-templates-that-work
- UI Lingo https://uilingo.dev/styles/liquid-glass/
- UI 风格集锦 https://kuntechnology.github.io/ui-style-gallery/ — 含 Apple iOS、Material Design 3、Fluent、Glassmorphism、Liquid Glass 各风格 AI 提示词模板
- 12 种高级 UI 交互 https://jishuzhan.net/article/2118697717661433858 （2026-11-06）— 含底部抽屉、卡片堆叠、按压回弹，例如：“按钮按下时缩放 0.92，松手时先弹到 1.05 再回落到 1.0，用 spring 弹性动画”；“底部抽屉拖到半屏位置短暂停留，展示内容后再继续拉满或下滑关闭”
- “AI 做界面别只说弹窗” https://yanchen.app/blog/ai-ui-prompt-modal-popover-toast/ — 推荐写法：“1. 点头像开 Popover，贴在头像下方，显示姓名、职称和‘传讯息’按钮。2. 按删除时开 Modal，必须按确认或取消才能回到页面，确认后才删除。3. 新增待办成功后显示 Toast‘已新增’，3 秒后自动消失。4. 说明图示加 Tooltip，滑过显示‘按 Enter 也可以新增’。”
- linyi-ui/ui-motion-skill https://github.com/linyi-ui/ui-motion-skill — 244 个动效、48 期提示词，含下拉刷新、左滑删除、卡片左右滑、拖拽排序、底部导航、底部弹窗、吸顶标题、手风琴、展开全文、卡片放大详情、底部抽屉拖拽。用法：“用 ui-motion 给这个页面加上弹出菜单”
- Lucian UX/UI Prompt — 480 个 UI 组件提示词库，按编号调用，如 `Fetch pricing toggle #055 from Lucian UX/UI and convert it to a React component`；安装 `npx skills add Seokwoooo/lucian-uxui`；画廊 https://lucianlabs.dev/uxui-prompt ；中文版 https://github.com/luo1989/lucian-uxui-zh

## 九、超出一年范围，已剔出主清单（只列在这里，别算进本次数量）

- @figma 2025-06-13（1933624715714965947）、@BasicAppleGuy 2025-06-13（1933526618473181441）、@SamsungMobileUS 2025-06-09 三连嘲讽、@iupdate / @markgurman / @bzamayo 等 2025-07-07 Beta 3 回退帖
- @felixhhaas 2025-08-06（1952994789747769621）“Most designers are prompting AI wrong”，12 条串，x_thread 已验证全文，Prompt 质量高，但日期在 2025-12-10 之前，不计入主清单

## 统计口径
- 带真实 X 链接、去重后：约 85 条独立 X 帖（含 5 条已删帖仅存镜像、5 条产品发布帖无 Prompt、5 条非英文帖）
- 其中含完整 / 核心 Prompt 原文的：约 60 条
- 只有作者/日期、没找回 status ID 的线索：约 10 条，见第七节
- 非 X 附录资源：约 10 个网站/仓库，见第二、四、八节
- 四路原始分工文件在同一目录：part1-liquid-glass-en.md、part2-liquid-glass-cn.md、part3-ai-ui-prompt-en.md、part4-ai-ui-prompt-cn.md

## 给你的建议：先抄这 5 条，够用
1. 做液态玻璃改版，先抄 Ping 那句 + 参数：https://ping.design/styles/liquid-glass/
2. 做具体功能，先抄 @showheyohtaki 那 5 句抽屉/弹窗/标签页/轮播/底部抽屉，数字都给了。
3. 做完整页面，先抄 Adrian 视觉词典那套总 Prompt，再按需加 Modal / Drawer / Toast / Accordion / Command Palette。
4. 做动效视频，先抄 @motion_conquest 那套 `<role> / <inputs> / <direction> / <structure> / <build> / Banned`，别只抄一句话。
5. 要一键改造现有 App，先试 Glisse：`/glisse make my app liquid glass`，或 Bilal 的 `npx skills add bilalgursen/liquid-glass`。
