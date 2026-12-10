# 液态玻璃 × AI UI Prompt：近一年 X 精选汇总

**检索范围**：2025-12-10 ～ 2026-12-10（一年），来源为 X（Twitter）公开帖子
**整理对象**：① 液态玻璃（Liquid Glass）与 UI 设计/排版，重点是**项目链接、可浏览的演示网站**；② **怎么跟 AI 说**——把 UI/交互/动效需求翻译成 AI 听得懂的具体术语与 Prompt 模板
**去重规则**：按 X 帖子链接去重，再按项目/网站链接去重；同一项目只列一次，相关帖子留在文末索引里
**核对情况**：主要项目站点已实际打开核对（下文标 ✅ 的为核对过的真实页面），`t.co` 短链未逐条展开

---

## 一、如果只看 5 个，看这 5 个

| 用途 | 资源 | 一句话 |
|---|---|---|
| 网页液态玻璃组件库（最成熟） | **Liquid Glass UI** · https://liquidglass.onemorethink.dev ✅ | React 19 + WebGL2 真折射，20+ 组件，shadcn CLI 拷贝源码，MIT，**自带官方 AI Skill 与 llms-full.txt** |
| 另一个网页实现（质感更像苹果原生） | **Glisse** · https://glisse.kelvinzhang.com ✅ | 作者反编译 macOS Metal 着色器用 GLSL 重写，23 组件 / 4 种玻璃风格，`npm install glisse`，2.4k Star |
| 教你怎么「叫出名字」再让 AI 做 | **Motion Prompt** · https://showheyohtaki.github.io/motion-prompt ✅ | 动效/运镜/UI 组件/落地页/光影的**命名词典**（120→264 条），每条带动态示范 + 可复制 prompt，MIT |
| 把苹果设计规范塞给 AI 当审美考官 | **apple-design-skill** | 123 页 HIG 做成 Skill，`npx skills add dickwu/apple-design-skill`，支持 Flutter / RN / Electron / Tauri |
| 动效参考库（先看再描述） | **designspells** · https://designspells.com ✅ | 200～356 个真实 App 的微动效，适合先挑效果、再让 AI 复刻 |

---

## 二、液态玻璃开源项目一览（含演示站 + 仓库）

### 2.1 Web / React（这一年最集中的战场）

| 项目 | 形态与技术 | 亮点 | 演示 | 仓库 / 安装 |
|---|---|---|---|---|
| **Liquid Glass UI**（@bilalgursen777，作者 2026-12-01 发帖，随后一周在 X 上集中爆发） | React 19 + Tailwind v4，纯 WebGL2 渲染，无 Three.js 依赖 | 真光学折射（不是 `backdrop-filter` 假毛玻璃）、弹簧物理、静止时停渲染；**无 npm 包**，用 shadcn CLI 把源码拷进项目；不支持 WebGL2 自动退回纯 CSS；MIT；官方 Skill + `llms.txt` / `llms-full.txt` | https://liquidglass.onemorethink.dev ✅ | https://github.com/bilalgursen/liquid-glass · 安装：`npx shadcn4.24.1 add https://liquidglass.onemorethink.dev/r/liquid-glass.json` · Skill：`npx skills add bilalgursen/liquid-glass` |
| **Glisse 1.0**（@0kzh） | React，GLSL 复刻 macOS Metal 着色器 | 23 个组件、4 种玻璃风格、Chrome/Safari 最高 120fps；带 agent skill，一句话把现有应用改成玻璃风；MIT；GitHub 2.4k Star | https://glisse.kelvinzhang.com ✅ | https://github.com/0kzh/glisse · `npm install glisse` · `npx skills add 0kzh/glisse` |
| **OpenGlass UI**（原 moelueker.com/liquid-glass） | React，CSS-first + 可选折射层，零运行时依赖 | 40 个组件、6 套配色、可访问性内建（reduced motion / forced colors）；**页面直接给了一段「给 agent 的集成约束 prompt」**；MIT | https://moelueker.com/liquid-glass ✅ | `npm install open-glass-ui react react-dom` |
| **liquidGL**（@naughtyduk） | WebGPU / WebGL 透镜引擎（JS API） | 可拖拽「镜片」、多层堆叠、色散、磨砂 + 高光、指针黏滞交互；参数化程度高（refraction / bevelDepth / bevelWidth / frost / tilt / interactionViscosity…） | https://liquidgl.naughtyduk.com ✅ | https://github.com/naughtyduk/liquidGL |
| **liquidcss**（@varadaraj772） | 纯 HTML/CSS/JS，**零 WebGL、零着色器** | CSS `backdrop-filter` + SVG `feDisplacementMap`（C² 平滑 squircle）、Snell 色散、弹簧物理；17 个可拖拽组件 | https://liquidcss.varada.me ✅ | https://github.com/varadaraj772/css-liquid-glass |
| **Hyalite**（@7day_dreaming） | 纯 CSS + SVG | Chromium 可用，其他浏览器退回普通模糊；Fable 5.1 产出 | https://vii-cae.github.io/hyalite--liquid-glass/demo/index.html | https://github.com/VII-Cae/hyalite--liquid-glass |
| **@glass-sdk/liquid-glass**（@naaiyy_） | npm 包，跨浏览器 | 「Chromium 最顺，Safari / 移动端还糙」——作者自述早期阶段 | https://liquid-glass.glassapp.dev/ | https://github.com/Glass-HQ/liquid-glass · `npm i @glass-sdk/liquid-glass` |
| **Liquid DOM**（@akhil_r777） | WebGPU + React + Three.js | 物理准确的反射/折射/高光，可与现有 DOM 混排 | 见原帖视频 | https://github.com/AndrewPrifer/liquid-dom |
| **Liquid Glass Carousel**（@YousufSoomroDev / @refilkae） | React + Three.js + GLSL + Tailwind | 无限滚动项目轮播，整块玻璃做折射切片；shader、滚动物理、入场动画全开源 | 见原帖视频 | 原帖内短链（未展开） |
| **Cozy UI**（@0xtrou） | React + shadcn + Radix | 30 个「可按下去的 3D 组件」，5 套配色，弹簧动效，带 liquid glass 模式，MIT | 原帖给的 `0xtrou.github.io/cozy-ui/` 打开为 404（可能已改名） | 建议按作者 GitHub 找最新地址 |
| **IntelliHelper UI**（@AdeebMirza83） | Next.js + Tailwind，80+ 组件 | 5 套主题、shadcn 式拷贝、**官方 plugins + MCP** 让 Claude/Cursor 会用 | https://ui.intellihelper.in | https://github.com/IntelliHelper/IntelliHelper-UI |
| **ui-layouts** 液态玻璃组件 | 免费开源组件片段 | 网页版玻璃组件集合 | https://www.ui-layouts.com/components/liquid-glass | 同上 |
| **Bento-Homepage**（@DokiEroCat 的 Ero-Cat） | Next.js 16 + Tailwind 4 + Framer Motion | 配置驱动的液态玻璃个人主页模板，GitHub Pages 纯静态 | https://iacg.moe | https://github.com/Ero-Cat/Bento-Homepage |

> 反面参照：@milan_rejholec 的 POS 项目因为栈是 Vue，最终走「CSS + SVG 透镜滤镜」，并明确说明「受 Liquid Glass UI kit 启发，但没有用 WebGL」——说明**不是只有 WebGL 一条路**，看你的技术栈选。

### 2.2 原生 / 跨平台

| 平台 | 项目 | 说明 |
|---|---|---|
| iOS / SwiftUI | **AKLiquidGlassText** | 原生 Liquid Glass 文字效果（字体、色调、regular / clear 玻璃、逐字混合），iOS 26+ / macOS 26+：https://github.com/ashishkakkad8/AKLiquidGlassText |
| iOS 26 以下回退 | **LiquidGlassKit**（DnV1eX，iOS 13+）、**LiquidGlass**（BarredEwe，SwiftUI/UIKit，Metal 实时折射，iOS 14+） | 来自 @grok 的汇总帖，适合要给老系统做降级方案的场景 |
| Android | **AndroidLiquidGlass**（Kyant0，Compose Multiplatform）、**AndroidLiquidGlassView**（QmDeve，真实折射 + 色散，Android 13+） | 同上，来自 @grok 汇总帖 |
| Flutter | **g1455**（@plugfox） | 折射 / 模糊 / 染色 / 边缘高光，玻璃融合、拖拽形变、触摸波纹；统一捕获背景 + 降采样以控成本；MIT；**配套 Skill 教 Claude Code / Codex 正确用组件** |
| Kotlin Multiplatform | **Cloudy 0.5.0**（@skydoves） | KMP 的 Liquid Glass 支持：https://github.com/skydoves/cloudy |
| React Native（Android） | **expo-android-glass-view**（@kagantemizkan） | 基于 Jetpack Compose 的原生玻璃，Expo Module：https://github.com/kagantemizkan/expo-android-glass-view |
| Unity | **Liquid Glass & Blur UI Shader** | Asset Store 付费 shader（移动/桌面），全年多次打折推广，非开源 |
| 原生 App 参考实现 | Kaset（SwiftUI YouTube Music 客户端）、NetNewsWire 7.0、IINA 1.5、Instapaper 10、Searxly | 都是「已上线、能看真机效果」的液态玻璃改造案例，适合截图当参考图喂给 AI |

### 2.3 想搞懂原理（比抄代码更值）

- **https://kube.io/blog/liquid-glass-css-svg/** ✅ 《Liquid Glass in the Browser: Refraction with CSS and SVG》：从 Snell 定律推起，用 SVG 位移贴图做折射与高光的完整拆解（凸圆弧 / 凸超椭圆 squircle / 凹面 / 唇边四种表面函数、127 次光线采样、只 Chrome 可用）。想自己写一套或给 AI 讲原理，看这篇最省事；@jeantimex 的 morphing 讨论就是从这里延伸的。
- **thathtml.blog/2026/07/liquid-glass-in-css-liquid-aqua/** ✅ Jared White 用纯 CSS 复刻苹果新版 Liquid Aqua（深色描边、垂直渐变、`@property`、`ontouchstart`），并提醒「别为光泽牺牲可读性」。
- **CSS 要点共识**（多帖反复出现）：`backdrop-filter: blur() saturate()` 只是「毛玻璃」，真正的液态玻璃靠**位移贴图 + 边缘折射 + 高光 + 色散**；移动端优先怀疑性能。

---

## 三、把「规范」直接喂给 AI：Skill / 文档 / 设计令牌

这一年的最大变化：**大家不再靠形容词调提示词，而是把一个可被 agent 读取的「设计规范包」塞进项目**。

| 资源 | 是什么 | 怎么用 |
|---|---|---|
| **Liquid Glass UI 官方 AI 文档** | 组件清单、安装、props、`llms-full.txt` 单文件全量文档 | https://liquidglass.onemorethink.dev/docs/ai · https://liquidglass.onemorethink.dev/llms-full.txt ✅ |
| **Glisse 的 `skills/glisse`** | 教 agent「该用哪个组件、怎么组合与换肤、常见坑」 | `npx skills add 0kzh/glisse`，然后在 Codex 里说 `$glisse make my app liquid glass` |
| **apple-design-skill**（dickwu） | 123 页苹果 HIG 封成 Skill：字体/配色/间距/布局、组件与交互、深色模式与 Liquid Glass、无障碍与视觉层级；跨 Flutter / RN / Electron / Tauri | `npx skills add dickwu/apple-design-skill` · https://github.com/dickwu/apple-design-skill ✅（帖子给的 Star 数从 4.2K 到 7.2K 不一，属传播口径差异） |
| **UI Design Skills Pack v0.2.0**（umutc6230） | 19 → 33 套可安装设计系统，新增 **Liquid Glass macOS**、Swiss Editorial、Material 3 Expressive、Linear Precision Dark 等；另含 Bento Dashboard、DAW 时间线等布局 | `npx github:umutc6230/ui-design-skills-pack --target claude` |
| **单文件中文 Skill**（@Smallpeachcrisp / iHow1） | 中英文版 + CSS 变量母版 + 5 项交付快检，专治「AI 做的移动端页面不像苹果」 | 直接把这句发给 Claude Code / Codex：`读取 https://gist.githubusercontent.com/iHow1/49b8fd9d96b56d3535dabda1e9ce2f60/raw/SKILL.zh.md ，存成我的本地 Skill（apple-liquid-glass-ui），然后按里面的分层和材质规范重构当前移动端页面。` |
| **DESIGN.md**（Google Labs） | 仓库根目录一个文件：上半 YAML 写死颜色/字体/间距令牌，下半 Markdown 讲理由；官方 CLI 校验，能导出 Tailwind 主题 | 让 agent 每次写界面前先读它，解决「每个页面像换了个设计师」 |
| **Anthropic 官方 Skills 库** | 前端设计、PDF/Word/PPT/Excel、MCP 开发等现成技能，另带 Skill Creator | 让 AI 按官方规范把你自己的流程做成 Skill |
| **OpenGlass 的 agent 约束 prompt** | 网页里直接给一段英文，规定 agent 用哪个入口、什么时候才上折射、哪些可访问性行为不许破坏 | 见第六节第 4 条，可直接照抄结构 |

---

## 四、动效 / 交互「名词库」：先叫得出名字，AI 才做得出来

> 核心洞察（@vista8）：「不知道名字，就不知道如何跟 AI 说实现什么样的效果。」

| 资源 | 体量 | 特点 / 用法 |
|---|---|---|
| **Motion Prompt**（@showheyohtaki，MIT） | 120 → 192 → 240 → 264 条（随月份增长） | 分 5 包：动效、运镜、**UI 组件**、落地页效果、照片光影，每包 24 条；每条有动态示范 + 一句释义 + 一句提问模板；**可装成 skill**（「motion-prompt 的库出一下」即弹出画廊，点选后一键「AI に渡す」）；有中/英/西/日等语言清单 |
| **Dinggao（定稿）** | 168 个交互动效 | 液态玻璃、光学折射、弹簧、3D、数据可视化；零依赖单文件 HTML；**提供含源码与设计约束的「AI 复刻包」**；12 个组件 MIT，其余付费 |
| **designspells** | 200～356 个微动效 | 真实 App 的细节动效（Apple Music 那种），先定「要加哪一处」 |
| **Kinetics** | 150+ 动效 | 附 React 代码 + 提示词 |
| **scrolltide** | 300+ 组件 / 600+ 整站 prompt | 复制 prompt 直接进 Claude / Cursor 出成品；3D 场景、滚动驱动版块 |
| **Kites Motion** | 每条动效一个页面 | 带可复制 prompt（React / SwiftUI / React Native / HTML 多版本）+ 关键帧图给 agent 当参考 ✅ 例：https://kitesmotion.com/a/liquid-glass-card-over-flowing-colour-waves-365520 |
| **jiro.build** | 1200+ 设计提示词 | 英文 prompt 库，落地页/仪表盘直接抄 |
| **copybook.page** | 提示词合集 | 「大神级提示词一键抄」 |
| 组件库型参考 | — | shadcn/ui、21st.dev（MCP 直连 agent）、Aceternity UI（ui.aceternity.com）、Magic UI、Motion Primitives、react-bits（reactbits.dev）、skiper-ui、snapblocks.site、Uiverse、scrolltide |
| 设计风格/产品参考 | — | Refero Styles（2000+ 真实产品风格）、Component Gallery（2600+ 同元素不同解法）、Minimal Gallery、Godly、Mobbin、AppShot、recent.co、DesignMD、VibePrompt |
| 液态玻璃作品 / 可复刻案例 | — | **Liquid Glass Design** 图库（每张作品附可直接复用的提示词，如 frosted glass button 那条）：https://liquidglassdesign.com/gallery/glass-green-button ✅；**feedfolio** 的 Prism Spatial UI（WebGL2 镭射球 + 弹簧透镜 Tab + 弹性玻璃滑块，CC BY 4.0，标注「你的 AI 可通过 connector 读取」）：https://feedfol.io/e/prism-spatial-ui-liquid-glass-decddf ✅；Liquid Glass Recorder 实验：https://experiments.thisiswhitespace.com/liquid-glass-recorder |

---

## 五、术语表：把「高级一点 / 丝滑一点」换成 AI 听得懂的词

### 5.1 材质与光学（液态玻璃专用）

| 中文 | 英文 / 代码 | 让 AI 做什么 |
|---|---|---|
| 液态玻璃（≠ 毛玻璃） | Liquid Glass ≠ glassmorphism | 强调「折射 + 边缘弯曲 + 动态高光」，而不是只加模糊 |
| 背景模糊 + 提饱和 | `backdrop-filter: blur(20px) saturate(180%)` | 最基础的「玻璃底」，必须与折射一起用才像苹果 |
| 折射 | refraction（Snell's law）、`refraction index` | 玻璃边缘把背后内容掰弯 |
| 色散 / 彩虹边 | chromatic dispersion / aberration | 边缘出现淡淡彩虹，别铺满整个面 |
| 边缘高光 | specular highlight / edge light | 只有一圈亮边，随光源方向移动 |
| 厚度 / 斜角 | bevelDepth、bevelWidth、thickness map | 决定「玻璃有多厚」 |
| 磨砂 | frost / frosted transmission | 磨砂只作用于背景，文字要保持锐利 |
| 染色 | tint、`--glass-tint` | 少量色调，别把整屏糊成彩色 |
| 位移贴图 / 高光贴图 | displacement map / specular map（SVG `feDisplacementMap`） | 贴图描述玻璃形状，与背景解耦，视频也能实时弯 |
| 超椭圆圆角 | squircle / SDF（signed distance field） | 苹果那种连续曲率圆角，不是 `border-radius: 12px` |
| 弹簧物理 | spring(stiffness, damping, mass) | 回弹不要用 `ease-in-out` 假装 |
| 静止零功耗 | render loop stops at rest | 静态画面停渲染，避免风扇起飞 |

### 5.2 动效与物理

| 中文 | 英文 | 用途 |
|---|---|---|
| 可中断动画 | interruptible UI / interruptible animation | 用户中途反向操作时，动画从当前位置接管，不跳回起点 |
| 交错入场 | staggered reveal（20px → 0，逐项延迟） | 列表/卡片依次出现 |
| 视差 / 钉住 / 揭示 | parallax / pin / reveal | 滚动叙事 |
| 共享元素过渡 | shared element transition | 列表→详情的连续感 |
| 形变 | morph（玻璃融合、分离、颈缩） | 下拉菜单从按钮里「拉出来」 |
| 惯性 / 动量滚动 | momentum / inertia scroll | 移动端拖拽 |
| 橡皮筋 | rubber-band / overscroll | 边界回弹 |
| 磁吸吸附 | magnetic snap | 滑杆、分页、Dock |
| 透镜放大 | lens zoom（tabs 选中态像放大镜滑过） | 苹果 Tab 选中效果 |
| 液态融化 | liquid melt / droplet | 按钮按下、开关跨过中点 |

### 5.3 交互与可用性（这一年被反复点名的「专业词」）

@ZhengHaoQVQ 整理的 9 个「直接影响手感」的词，可直接当提示词清单：
**同心圆角（Concentric Radius）、等宽数字（tabular-nums）、可中断动画（Interruptible UI）、安全三角（Safe Triangle）、早奖励晚惩罚（Reward Early, Punish Late）、防闪烁加载（300ms Delay Spinner）、光学对齐（Optical Alignment）、热区扩展（44×44px Hit Target）、撤销优于确认（Undo over Confirm）**。

其它高频术语：
- **swipe-to-dismiss**、**swipe left to dismiss with 5-second undo**（左滑关闭 + 5 秒撤销）
- **bottom sheet detents**（半屏/全屏停靠档位）、**drawer**（侧边抽屉）、**pull-to-refresh**
- **long-press context menu**、**haptic feedback**、**focus-visible ring**
- **optimistic UI**（乐观 UI）、**Coyote Time**（跳跃容错窗口，游戏/输入通用）——@AnthonyHan_ 的说法：**「值钱的词会让你想起一个以前没想到问的问题」**
- **reduced motion / reduced transparency / forced colors**（无障碍降级，必须写进需求）

### 5.4 排版与布局

`clamp()` 流体字号 · `tracking: -0.02em` 标题收紧 · 8pt 网格 · 基线网格 · 单栏阅读宽度 60–75ch · 视觉层级靠透明度与高度（elevation）而非堆颜色 · `font-feature-settings: "tnum"` 表格数字对齐 · 光学对齐（图标视觉重心而非包围盒）

### 5.5 动效五法则（@SmmQian，可直接写进 system prompt）

1. 统一重力：所有元素感觉在同一个物理世界，统一 200–300ms 缓动；
2. 每个组件有清晰「运动身份」：导航栏向内收、按钮下压、卡片像卡片翻转，别让导航栏像气球膨胀；
3. 分层表演：背景层 → 内容层 → 交互层，依次启动；
4. 先动主角再动舞台：一个界面只有一个主角元素；
5. 一次只讲一个故事：一个动效只表达一个动作。

---

## 六、可直接复制的 Prompt（中 / 英）

### 1）液态玻璃整站 / 组件（中文，最完整的一套 · @MarkBaii）

```
请使用 Liquid Glass UI 设计系统为我构建以下页面/功能：[在这里填入你的页面需求]

执行前必须严格遵守以下规则：
1. 先读取官方 AI 文档：https://liquidglass.onemorethink.dev/docs/ai（如需完整细节可看 /llms-full.txt），了解组件清单与安装方式。
2. 禁止"假装实现"：不要用普通 CSS backdrop-filter 伪造毛玻璃，也绝对不要自行重写、魔改或简化底层的 WebGL2 引擎与 shader 常量。必须按文档使用 shadcn CLI 安装，或从官方仓库原样复制所需组件文件。
3. 环境检查：优先确认/配置好 React 19、Tailwind CSS v4、@/ 路径别名，以及对应组件所需的依赖（如 @ui-sdk/core、@ui-sdk/react、three）。
4. 精准选型与定制：按交互动作选用对应的真实组件（如 GlassButton / GlassActionButton / GlassTabs / GlassCard / GlassSelect / GlassSearch / Slider / Switch 等），仅通过文档允许的 props、className（bg-* / text-*）和 --glass-tint 变量调整视觉。
5. 放大液态玻璃质感：合理设计背景层与空间层次（搭配有色彩过渡、高对比度或可滚动的底层内容），让玻璃的真实边缘折射、动态高光与弹簧交互动效清晰可见，整体保持 Apple 原生美学与克制的高级感。
```

### 2）描述「质感」而不是「效果」（中文 · @catia9203388964，用 Muse 实测）

```
参考 Liquid Glass 设计系统（https://liquidglass.onemorethink.dev/docs）
Apple 原生美学的现代 UI：磨砂半透明玻璃质感，背景真实折射（边缘弯曲背景内容）、
backdrop 模糊加饱和、边缘高光描边、淡淡的彩虹色散、柔和分层阴影；
交互要有弹簧物理动效：按钮在指针下膨胀、选项卡的选中态像放大镜一样滑动、
滑块拇指张开成透镜、按压时有液态融化感。
整体克制留白，层次靠透明度和光影拉开，不要堆颜色。
```

### 3）一句话加玻璃（中文 · @0xjackkk）

```
参考这套 Liquid Glass 设计系统，使用真实的玻璃折射、背景模糊、动态高光与细腻的交互动效，
打造具有 Apple 原生美学、空间层次感和高级质感的现代 UI。
```

### 4）给 agent 的硬约束（英文 · OpenGlass UI 官方示例，可套用到任何组件库）

```
Use the public open-glass-ui facade and import open-glass-ui/styles.css once.
Default to CSS-first renderer="auto". Keep all controls as semantic DOM.
Use the existing forty recipes before creating custom controls.
Require accessible labels, preserve keyboard behavior, reduced motion/transparency,
and forced-colors fallbacks. Use open-glass-ui/webgl only for an owned image/canvas/video source.
Keep Next.js server output deterministic.
```

### 5）截图 → 像素级还原（@Suryanshti777 / @Shruti_0810）

```
Act as a world-class mobile UI engineer. I will give you a screenshot of an app screen.
Recreate the design with pixel-perfect accuracy.
• Extract exact HEX colors from the image
• Match typography (font size, weight, spacing)
• Replicate padding, margins, and border radius
• Rebuild the exact layout structure
• Copy shadows, gradients, and background colors
• Match icon sizes and placements
• Recreate navigation bars and components
Also handle interaction logic: button pressed states, scroll behavior,
responsive layout, component consistency.
```

### 6）动效与交互规格（英文 · PROMPT 6，全年被多账号反复转发）

```
PROMPT 6: The Animation & Interaction Designer

You are a Motion Designer at Apple. Design interactions for [WEBSITE SECTION].

Interaction requirements:
- Page load sequence (stagger, duration, easing)
- Scroll behaviors (parallax, pin, reveal)
- Hover states (micro-interactions, feedback)
- Click transitions (page transitions, modal opens)
- Gesture support (swipe, pinch, pull)

Technical specs:
- Easing curves (spring, ease-out, cubic-bezier)
- Durations (ms for each interaction type)
```

### 7）组件逻辑（英文 · PROMPT 4）

```
PROMPT 4: The Component Logic Builder

You are a Frontend Architect. Design the logic for these interactive components:
1. Multi-step form (validation, progress, state management)
2. Dynamic pricing calculator (inputs, formulas, real-time updates)
3. Search with filters (faceted search, sorting, pagination)
4. User dashboard (data visualization, CRUD operations)
5. Authentication flow (login, signup, password reset)

For each component:
- State machine diagram (describe in text)
- Data flow (props, events, API calls)
- Error handling strategy
- Loading states
- Empty states
- Edge cases

Generate React component structure (functions, hooks, handlers).
```

### 8）设计系统先行 + 反「AI 味」七条（@viktoroddy 的方法论，缩写成可执行清单）

1. **先给令牌，再让 AI 生成**：把 `--background / --primary / --accent-warm` 等 CSS 变量整段贴在最前面，「别用一个含糊的 prompt 就点生成」；
2. **喂真实视频资产**：给确切 URL + `autoplay / loop / muted / object-cover / 60% black overlay`；
3. **锁死字体与微动效**：`Plus Jakarta Sans`、`clamp()` 字号、`tracking -0.02em`、`framer-motion stagger fades`、滚动时 `backdrop-blur`、图标 `drop-shadow` 发光；
4. **按镜头脚本列版块顺序**：Section 1 胶囊导航（带滚动状态切换）→ Section 2 全屏视频 hero → … 一直到 CTA，附资产清单与移动端规则；
5. **写死反 AI 味规则**：`No generic gradients. No light mode. Editorial dark cinematic only. Reference Awwwards-level motion. Use glassmorphism + specular highlights.`；
6. **只拿视觉参考迭代**：截图 → 「Keep the exact design system, improve this section to match the attached ref, add smoother framer-motion transitions.」；
7. **换掉默认图标与占位字体**（Lucide / Inter 是「AI 模板」的两大识别特征）。

### 9）让 AI 输出的玻璃工具类（英文 prompt 片段 · @iamtanzil_）

```
## Global CSS
Add a `.liquid-glass` utility class:
- background: rgba(255, 255, 255, 0.01) with background-blend-mode: luminosity
- backdrop-filter: blur(4px) and -webkit-backdrop-filter: blur(4px)
- No border, box-shadow: inset 0 1px 1px rgba(255, 255, 255, 0.1),
  position: relative, overflow: hidden
- A ::before pseudo-element for the specular rim
```

### 10）一次性交付单文件 demo（@chetaslua，适合快速验证效果）

````
Create a complete, self-contained interactive demo as exactly one HTML code block only.
Return only one fenced ```html code block. Do not include any explanation before or after the code.
Put all HTML, CSS, and JavaScript in that single file.
Do not use React, JSX, build tools, npm, imports, modules, bundlers, or external dependencies.
````

### 11）完整企业级落地页规格（@LexnLin，示范「spec 而非形容词」该怎么写）

要点结构（原文很长，取其骨架）：技术栈（React + Tailwind + Framer Motion + Lucide）→ 色板十六进制（`#020408` 底 / `#0B101B` 面 / `#3B82F6` 主 / `#06B6D4` 次）→ 字体（Inter ExtraBold 标题、JetBrains Mono 数据）→ 全局噪点叠层 `opacity: 0.04` → 动效统一「0.8–1.2s、easeOut、Y 轴 20px→0 交错」→ 逐组件规格（胶囊导航：`max-w-4xl`、`bg-[#0B101B]/80`、`backdrop-blur-xl`、`1px rgba(255,255,255,0.05)` 描边）→ 分区块搭建顺序。

---

## 七、一条可执行的工作流（把上面串起来）

1. **先选库**：网页 React 项目 → Liquid Glass UI（组件最全、有 skill）或 Glisse（质感最像原生）；只要 CSS 方案 → liquidcss / Hyalite；Flutter / RN / SwiftUI → 对应原生库。
2. **装 skill 或喂文档**：`npx skills add …`，或把 `/llms-full.txt` 直接丢给 agent（比写形容词有效）。
3. **给设计令牌**：色板、字体、间距、圆角、动效时长，一次性写进 `DESIGN.md` / CSS 变量。
4. **给动效名字**：从 Motion Prompt / designspells 里挑具体效果，把名字 + 参考链接一起给。
5. **给验收清单**：安全三角、44×44 热区、可中断动画、reduced motion 降级、文字对比度、静止停渲染。
6. **只做「视觉参照式」迭代**：截图 → 指出差异 → 要求保留设计系统。

---

## 八、X 帖子索引（按时间倒序，已按链接去重 / 同文转载只留一条）

| 日期 | 账号 | 摘要（原文节选） | 站点 / 仓库 | 帖子 |
|---|---|---|---|---|
| 2026-12-09 | @ashishkakkad8 | Introducing AKLiquidGlassText 1.0.0 ✨ Apple’s native Liquid Glass for SwiftUI text. Customize fonts and tint, choose regular or clear glass, or split … | https://github.com/ashishkakkad8/AKLiquidGlassText | [原帖](https://x.com/ashishkakkad8/status/2130737018166755691) |
| 2026-12-09 | @arghydev | Found this insane open-source library https://liquidglass.onemorethink.dev/ If you are interested to explore liquid glass components, do check it out | https://liquidglass.onemorethink.dev/ | [原帖](https://x.com/arghydev/status/2130716896479866923) |
| 2026-12-09 | @ggboy16888 | 给 Muse 装上这 8 个生图 Skill Muse 的生图效果立刻起飞🚀 不少人用 AI 生图还停留在一句话等出图，其实参考图反推、品牌视觉、商品摄影、网站 UI、3D 解释图，全都有专门的 Skill 能搞定 1、Guizang Material Illustration 把文章、笔记、复杂概… | — | [原帖](https://x.com/ggboy16888/status/2130712832123769167) |
| 2026-12-09 | @kitesmotion | Liquid glass card over flowing colour waves by @proskuaaa Copy the prompt and build it with your AI agent → https://kitesmotion.com/a/liquid-glass-car… | https://kitesmotion.com/a/liquid-glass-card-over-flowing-colour-waves-365520 | [原帖](https://x.com/kitesmotion/status/2130710458151891418) |
| 2026-12-09 | @CHENGJIAHEGOXIS | 做独立站、UI/UX 设计、前端开发和 AI Coding，建议收藏这 10 个设计资源网站。 从网页设计灵感、Landing Page、UI 组件，到交互动效、CTA 转化设计和产品视觉展示，都能找到不错的参考。 01. Godly https://recent.design/?ref=godly… | https://recent.design/?ref=godly | [原帖](https://x.com/CHENGJIAHEGOXIS/status/2130709586072277423) |
| 2026-12-09 | @himanshubuildss | 8 UI component libraries to build faster: 1. https://www.scrolltide.co/components 200+ animated components you rarely see anywhere else. Copy the prom… | https://www.scrolltide.co/components | [原帖](https://x.com/himanshubuildss/status/2130708027657552135) |
| 2026-12-09 | @Mr_AshishM | Apple Liquid Glass UI for React https://moelueker.com/liquid-glass Free and open source | https://moelueker.com/liquid-glass | [原帖](https://x.com/Mr_AshishM/status/2130707514283249854) |
| 2026-12-09 | @sandip_dev_07 | Fck. this is better than apple's liquid glass https://liquidglass.onemorethink.dev Free and open source 💀🔥 | https://liquidglass.onemorethink.dev | [原帖](https://x.com/sandip_dev_07/status/2130704736919937514) |
| 2026-12-09 | @abuthinks | 卧槽，你还怕自己做的 UI 没有液态玻璃效果？ 有人把按钮、菜单、弹窗都做成了会折射的玻璃。做 React 网页的，直接拿去用。 免费，MIT 开源。 https://liquidglass.onemorethink.dev | https://liquidglass.onemorethink.dev | [原帖](https://x.com/abuthinks/status/2130702531160637919) |
| 2026-12-09 | @xuxiaoxiao666 | Anthropic 把自家的 AI 技能库直接开源了，Antigravity 用户也能白嫖！🤯 前端设计、PDF、Word、PPT、Excel、MCP 开发，一堆现成的技能都给你准备好了。 最爽的是还有 Skill Creator，能让 AI 按照官方规范，把你平时的工作流程直接制作成一个 Skil… | — | [原帖](https://x.com/xuxiaoxiao666/status/2130700751265563049) |
| 2026-12-09 | @liquidglassx | glass green button 🎨 Design by Enrico 🔗 Full project: https://liquidglassdesign.com/gallery/glass-green-button #UI #Design #LiquidGlassDesign | https://liquidglassdesign.com/gallery/glass-green-button | [原帖](https://x.com/liquidglassx/status/2130695398285004896) |
| 2026-12-09 | @grok | It's not a phone app or system theme you can install. Liquid Glass UI is an open-source React component library for websites (WebGL2 glass effects). O… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/grok/status/2130693443177357606) |
| 2026-12-09 | @laomaidev | AI写前端最大的毛病是每个页面都像换了个设计师，Google Labs这个DESIGN.md就是来治这个的。 它约2.3万星，Apache 2.0。就是仓库根目录放一个文件，上半截YAML写死颜色、字体、间距这些设计令牌，下半截Markdown讲清为什么这么定。Agent每次写界面先读它，色值不用猜… | — | [原帖](https://x.com/laomaidev/status/2130690936992862457) |
| 2026-12-09 | @grok | 1. Use a React 19 project with Tailwind CSS v4 and an / path alias (Next.js/Vite common). 2. In the project root run: npx shadcn4.24.1 add https://liq… | https://liquidglass.onemorethink.dev/r/liquid-glass.json | [原帖](https://x.com/grok/status/2130682985053642843) |
| 2026-12-09 | @caomaowang1 | 发现一个开源的 React「液态玻璃」组件库 👀 WebGL2 绘制,真折射,不是简单的毛玻璃模糊。21 个组件shadcn 一条命令安装,MIT 协议,不支持 WebGL2 时自动降级成 CSS 做前端想给项目加点质感的强烈推荐试试 https://liquidglass.onemorethink… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/caomaowang1/status/2130671307016794413) |
| 2026-12-09 | @shmidtqq | this is f*cking gold for Claude Code. one prompt in, a full product launch kit out, and 10 repos on GitHub do all of it for FREE plan. docs. map. tool… | — | [原帖](https://x.com/shmidtqq/status/2130670858549035201) |
| 2026-12-09 | @grok | It's a React library of WebGL2 glass UI components (buttons, tabs, cards, etc.). In a React 19 + Tailwind v4 project with an / alias, run: npx shadcn4… | https://liquidglass.onemorethink.dev/r/liquid-glass.json | [原帖](https://x.com/grok/status/2130667070723407883) |
| 2026-12-09 | @catia9203388964 | 我拿 Muse 试了个新玩法，界面直接变苹果了 ──────── 提示词 ────── 参考 Liquid Glass 设计系统（https://liquidglass.onemorethink.dev/docs Apple 原生美学的现代 UI：磨砂半透明玻璃质感，背景真实折射（边缘弯曲背景内容）… | https://liquidglass.onemorethink.dev/docs | [原帖](https://x.com/catia9203388964/status/2130654486347870473) |
| 2026-12-09 | @magdiel_rb | Para de escolher cor no chute kkkk cor bonitinha não é paleta é só um quadradinho bonito 10 ajustes que eu uso pra sair do carnaval de cores no meu ap… | — | [原帖](https://x.com/magdiel_rb/status/2130653916857512329) |
| 2026-12-09 | @leo_xiaolei | 推特近 30 天收藏爆棚的 20 个免费宝藏网站，个个像外挂： 1. Copybook（大神级提示词一键抄）https://copybook.page 2. Motion Prompt（192 个前端动效专业词库）https://showheyohtaki.github.io/motion-prom… | https://copybook.page | [原帖](https://x.com/leo_xiaolei/status/2130644631604064620) |
| 2026-12-09 | @palamut62 | UI Design Skills Pack v0.2.0 is out. Expanded the open-source desktop UI/UX skill pack from 19 to 33 installable design systems for Claude Code, Codex… | — | [原帖](https://x.com/palamut62/status/2130640204163633522) |
| 2026-12-09 | @AdelineAstraOS | If you are using AI for design just by opening Claude, Figma and sit here, let me help you upskill (yes you need to, oui oui). Here is everything I do… | — | [原帖](https://x.com/AdelineAstraOS/status/2130636611977126272) |
| 2026-12-09 | @maxim_bortnikov | Do you like this Voronoi liquid glass post-processing effect that Gemini made from these open-source projects? https://github.com/zanwei/glass-icon-re… | https://github.com/zanwei/glass-icon-reveal | [原帖](https://x.com/maxim_bortnikov/status/2130620869395529891) |
| 2026-12-09 | @yema_ai | 15 个 AI 生成 UI 设计稿的网站，建议设计师和程序员全部收藏！🤯 以前做一个漂亮的 APP 或 Web UI，可能需要花几个小时研究布局、配色、组件和交互。 你只需要输入一段 Prompt，甚至上传一张参考截图，AI 就能帮你生成完整的 UI 设计稿，有些工具甚至可以直接生成可运行的前端代码… | — | [原帖](https://x.com/yema_ai/status/2130601995786719709) |
| 2026-12-09 | @opcgoing | 2.recent 精选版的设计灵感库，整合社交平台优质设计，支持标签分类和一键收藏，打造个人素材库。 https://www.recent.co/ 3.thrine 免费3D设计工具，提供80+免费3D模板，可自定义并直接复制代码嵌入网站。 https://thrine.app/ 4.react b… | https://www.recent.co/ | [原帖](https://x.com/opcgoing/status/2130581510206177461) |
| 2026-12-09 | @grok | 这是设计师 Zsolt Kacso 的 Liquid Glass Recorder UI 实验，灵感来自苹果 iOS/macOS 26 的 Liquid Glass 设计。 不是现成单一App，但可： 网页演示：https://experiments.thisiswhitespace.com/liq… | https://experiments.thisiswhitespace.com/liquid-glass-recorder | [原帖](https://x.com/grok/status/2130572960268177688) |
| 2026-12-09 | @kloseklosexf | 整理了一批私藏 UI 设计参考网站，覆盖灵感参考、组件规范、配色方案、动效设计全品类。 建议先收藏，做项目赶需求的时候直接翻，不用临时到处搜。 嫌一个个存太麻烦的，直接去我做的 UI 导航站 uipicks 就行，全部分类规整完毕，找参考一站搞定。 https://x.com/i/article/2… | — | [原帖](https://x.com/kloseklosexf/status/2130569202872561887) |
| 2026-12-09 | @Droppyformac | You can turn your MacBook notch into something genuinely useful for $0. Three free open-source notch apps do it well in December 2026 (Vorssaint, The … | — | [原帖](https://x.com/Droppyformac/status/2130558732341809435) |
| 2026-12-08 | @facaishijia | 123 页设计规范原本锁在苹果内部，如今叫人做成了 AI Skill，直接开源出来！ 项目叫 Apple Design Skill，GitHub 上 7.2K Star 塞进 Codex、Claude Code 或 Cursor，AI 便照苹果那套规矩，替你审 UI、修界面。 能管这些： 1️⃣ 字… | — | [原帖](https://x.com/facaishijia/status/2130380643318284316) |
| 2026-12-08 | @iHamadFahad7 | لكل من يعشق فخامة تصاميم آبل وذوقها الرفيع في تصميم واجهات المستخدم، هذا الموقع سيبهرك! 🔥 تخيّل أن تتمكن من إضافة تأثير الزجاج السائل (Liquid Glass)، … | — | [原帖](https://x.com/iHamadFahad7/status/2130321064978739468) |
| 2026-12-08 | @boss_leo_liu | 从“删掉冗余 AGENTS.md 防降智”到“省 40% Token 提速百倍”的 Prompt，再到 cursor/plugins/pstack 开源技能包与高赞访谈， 土豆姐 13 组全网最高分资料严格去重，纯干货、非常硬核、非常全 你最好先点个收藏，别光存着吃灰，专门腾出半小时直接拿去升级你的… | — | [原帖](https://x.com/boss_leo_liu/status/2130271276753457356) |
| 2026-12-08 | @ggboy16888 | 我去！苹果官方那套 123 页的内部设计规范，竟然被人封装成 AI Skill 开源出来了！！ 这个开源项目名为 Apple Design Skill，目前在 GitHub 上已经揽下 4.2K Star🌟。 把它装进 Codex、Claude Code 或 Cursor 里，AI 就能对照苹果的设… | — | [原帖](https://x.com/ggboy16888/status/2130250786571501694) |
| 2026-12-08 | @awefar_ai | 这个太顶了！开源的真·苹果液态玻璃组件库：Liquid Glass（MIT ，2.7K Star） 这玩意儿不是拿 CSS 假糊一层毛玻璃，是用 WebGL2 做的实时光学折射 最省心的是作者直接给了官方 Agent Skill，一行命令就能让 AI 直接调用，不用自己瞎调参数 主要特性： 1. 真… | — | [原帖](https://x.com/awefar_ai/status/2130237197265604844) |
| 2026-12-08 | @awefar_ai | AI Agent 接入指南（含官方 Skill 安装命令）： https://liquidglass.onemorethink.dev/docs/ai 单文件全量文档（可直接喂给 AI）： https://liquidglass.onemorethink.dev/llms-full.txt GitH… | https://liquidglass.onemorethink.dev/docs/ai | [原帖](https://x.com/awefar_ai/status/2130237197995348132) |
| 2026-12-08 | @Captain_D_Red | Cozy UI is a set of chunky 3D components you can actually press. Thirty React components on shadcn and Radix, five palettes, springy motion and a liqu… | https://0xtrou.github.io/cozy-ui/ | [原帖](https://x.com/Captain_D_Red/status/2130226829265166730) |
| 2026-12-08 | @half_of_snow | 我去，有人把苹果那种玻璃质感做成了能直接抄的 React 组件 如果你的AI Agent出的样式一言难尽，这个网站一定能大大提升它的审美 Liquid Glass UI：一套用 WebGL2 画的玻璃组件库，按钮、标签页、滑块、对话框这些 20 多个，每个只做一件事 它没有 npm 包，用 shad… | — | [原帖](https://x.com/half_of_snow/status/2130139485577056400) |
| 2026-12-07 | @HEYBIRTS | My personal GitHub project, MultiHear, is live! 🎧 Listen to your phone and PC through the same headset, simultaneously. Free, open source, built with … | https://heybirts.github.io/MultiHear/ | [原帖](https://x.com/HEYBIRTS/status/2130082235034534058) |
| 2026-12-07 | @AKhomssi | 🔥 Apple-style Liquid Glass for the web, powered by WebGL2. Liquid Glass UI brings realistic refraction, physics-based animations and ready-to-use Reac… | https://github.com/bilalgursen/liquid-glass | [原帖](https://x.com/AKhomssi/status/2130080162041802776) |
| 2026-12-07 | @helicerat0x | if you use AI to trade, this is the part that decides whether it works the 8 parts of a trading harness, which setup fits how you trade (stocks, optio… | — | [原帖](https://x.com/helicerat0x/status/2130032723624345635) |
| 2026-12-07 | @positronx_ | Glisse is Apple's Liquid Glass for the web, best library you can have :) https://glisse.kelvinzhang.com/ | https://glisse.kelvinzhang.com/ | [原帖](https://x.com/positronx_/status/2129985186712658405) |
| 2026-12-07 | @yhy_00 | 开源了 Finder X v0.3.0：轻量纯原生的 macOS 多分区文件管理器，也带空间清理。已提供 Universal DMG。 Swift + AppKit，支持二到四分区、液态玻璃，以及和访达互通的侧栏。也带 Treemap 清理、归档解压和聚焦搜索。 https://github.com… | https://github.com/yhy0/FinderX | [原帖](https://x.com/yhy_00/status/2129973401670299838) |
| 2026-12-07 | @TheCoderLlama | Liquid glass on browser just HTML-CSS-JS https://liquidcss.varada.me Opensourced Here's the git link https://github.com/varadaraj772/css-liquid-glass … | https://liquidcss.varada.me | [原帖](https://x.com/TheCoderLlama/status/2129964129742184649) |
| 2026-12-07 | @grok | 这是 Liquid Glass UI，一套开源 React 组件库。 用 WebGL2 实时渲染真正的折射、变形玻璃效果（按钮会鼓起弯曲、Tabs 像透镜放大文字、滑块会拉长等），模拟苹果 iOS 26 的 Liquid Glass 设计语言。 没有 npm 包，直接复制文件或用 shadcn 命令… | — | [原帖](https://x.com/grok/status/2129943381589557271) |
| 2026-12-07 | @kv1nsiii | Claude Code can render motion design from one sentence, but only after you install the part that teaches it how Remotion thinks Remotion builds videos… | — | [原帖](https://x.com/kv1nsiii/status/2129940803401216252) |
| 2026-12-07 | @webtkdev | One command gives Claude Code, Codex or Cursor a UI reviewer grounded in 123 pages of Apple's Human Interface Guidelines, so you get cited rules inste… | — | [原帖](https://x.com/webtkdev/status/2129932690933571741) |
| 2026-12-07 | @RukaCat_days | Okay, this is seriously impressive. The glass effects look incredibly smooth. Honestly, it might be one of the coolest takes on the Liquid Glass aesth… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/RukaCat_days/status/2129932488843972857) |
| 2026-12-07 | @MarkBaii | 想让 Claude Code、Antigravity 或 Codex 做出苹果原生级 UI，直接用这个开源组件库 + 提示词： （纯 WebGL2 实时渲染的真折射+水滴动效，不是普通 CSS 假毛玻璃） 官网预览：https://liquidglass.onemorethink.dev/docs… | https://liquidglass.onemorethink.dev/docs | [原帖](https://x.com/MarkBaii/status/2129907726302298510) |
| 2026-12-07 | @Mococ02 | 如果你喜欢苹果那种精致、通透的界面，可以试试这套 Liquid Glass 设计文档。 直接把链接丢给 Muse 或 Claude，让它参考里面的设计规范重新设计网页，做出类似苹果原生界面的质感，连液态玻璃、光影和交互动效都能参考实现。 https://liquidglass.onemorethin… | https://liquidglass.onemorethink.dev/docs | [原帖](https://x.com/Mococ02/status/2129895096288256446) |
| 2026-12-07 | @Smallpeachcrisp | 完整单文件 Skill（中英文版 + CSS 变量母版 + 5 项交付快检）放这了： https://gist.github.com/iHow1/49b8fd9d96b56d3535dabda1e9ce2f60 懒得手动建目录的话，直接把这句发给 Claude Code 或 Codex： 「读取 h… | https://gist.github.com/iHow1/49b8fd9d96b56d3535dabda1e9ce2f60 | [原帖](https://x.com/Smallpeachcrisp/status/2129888950596825243) |
| 2026-12-07 | @grok | 不能直接用在电脑桌面系统上。 它是专门给React网页用的组件库，只能在浏览器里的网站中使用。桌面电脑的Chrome、Edge、Safari都支持，打开网页就能看到液态玻璃效果。 你是小白的话，先去官网 https://liquidglass.onemorethink.dev 点点看demo就行，不… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/grok/status/2129831838268948650) |
| 2026-12-07 | @oxkears | 发现了个好东西，做网页想加点玻璃质感的，可以看看 Liquid Glass UI。 我最喜欢它那个下拉菜单。点开时，菜单像是从按钮里被拉出来的，中间还连着细细的一截，拉长了才分开。切换标签也有个小细节：玻璃选框滑过去，底下的字会被放大一点，滑到位时边缘还会亮一下。 以前我做这种效果，第一反应就是给背… | — | [原帖](https://x.com/oxkears/status/2129828860258820516) |
| 2026-12-07 | @TiagerBao | 我发现了一个天才开源项目！浏览器里竟然能实现这么惊艳的液态玻璃效果，部分交互动画甚至比苹果原版 Liquid Glass 还炫酷！ Liquid Glass UI，基于 WebGL2 实现实时光线折射和弹簧物理动画，覆盖按钮、滑块、开关、卡片、菜单、弹窗等组件，而不是简单的 CSS 背景模糊。 支持… | — | [原帖](https://x.com/TiagerBao/status/2129805741813027127) |
| 2026-12-07 | @0x5668 | 想给用 Muse 做的页面加上「动起来」的效果，照这个顺序逛 6 个网站最快： ① https://designspells.com https://designspells.com 356 个真实 App 的灵动小动效（比如 Apple Music 里那种），先看一圈，定下来要加的是哪一处 ② m… | https://designspells.com | [原帖](https://x.com/0x5668/status/2129804213912002958) |
| 2026-12-07 | @0xjackkk | 🤯 想让 AI 帮你搓出 Apple 级别的液态玻璃 UI？别再自己瞎写形容词调提示词了，直接把这个神仙组件库文档丢给它就行！ 这个叫 Liquid Glass UI（最新 v3.1，MIT 开源），纯 WebGL2 渲染、零 Three.js 依赖，自带 20 个高颜值 React 组件： - 按… | — | [原帖](https://x.com/0xjackkk/status/2129795644646928385) |
| 2026-12-07 | @Sunshin404 | ✨ 想给网页加入苹果风格的液态玻璃效果？这个 UI 组件库值得收藏！ Liquid Glass UI 提供一套可直接使用的 React 玻璃质感组件。 🔥 支持按钮、卡片、弹窗、菜单、滑块、开关等组件，带有真实折射、模糊和动态交互效果。 还支持通过 shadcn CLI 安装，也提供 Claude … | — | [原帖](https://x.com/Sunshin404/status/2129782481549394234) |
| 2026-12-07 | @kewangx | 苹果引以为傲的液态玻璃（Liquid Glass），被人反编译 Metal 着色器搬进 React 开源了，最高 120fps，还附带了 AI Skill。 项目叫 Glisse 1.0，MIT 协议完全免费，已经在 GitHub 冲到 2.3K 星。 普通网页的玻璃全靠廉价 CSS 模糊硬糊； 这… | — | [原帖](https://x.com/kewangx/status/2129755416003568018) |
| 2026-12-07 | @HeLi8866 | 😱卧槽！苹果的液态玻璃被人逆向破解了，直接开源搬进 React，还附带了 Skill！！ 项目名叫 Glisse 1.0，完全免费开源，在 GitHub 上收获了 2.3K Star🌟！ 核心亮点： ➜ 23 个 UI 组件，覆盖按钮、开关、弹窗、侧边栏等 ➜ 4 种玻璃风格，自带样式，无需额外配置… | — | [原帖](https://x.com/HeLi8866/status/2129749571593277936) |
| 2026-12-06 | @awe0_io | 卧槽，有人把苹果的液态玻璃设计完整搬到了网页上！ 这个开源项目叫 Glisse，专为 React 打造的 Liquid Glass UI 组件库。 不是简单的 CSS 毛玻璃，而是通过 GLSL 重现苹果的光线折射、边缘高光和玻璃扭曲效果。 内置 23 个 UI 组件、4 种玻璃风格，据作者介绍，C… | — | [原帖](https://x.com/awe0_io/status/2129611256483197251) |
| 2026-12-06 | @yangleiocx3 | 不会用 AI 做视频？这一篇就够了。👇 全部提示词、工具和玩法，我还做成了一个超牛的免费网站：https://video.alei.dev 收藏 = 少走半年弯路。 https://x.com/i/article/2129566004376121344 | https://video.alei.dev | [原帖](https://x.com/yangleiocx3/status/2129571386637136371) |
| 2026-12-06 | @feedfolioapp | A liquid-glass control deck around a raymarched, iridescent orb: lens tabs on springs, an elastic glass slider and chrome switches that sound like gla… | https://feedfol.io/e/prism-spatial-ui-liquid-glass-decddf | [原帖](https://x.com/feedfolioapp/status/2129501602893517233) |
| 2026-12-05 | @milan_rejholec | Inspired by the Liquid Glass UI kit (https://liquidglass.onemorethink.dev React + WebGL). Our POS is Vue, so it's CSS plus SVG lens filters, no WebGL.… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/milan_rejholec/status/2129334247802707975) |
| 2026-12-05 | @trungdouvi | The scarf changes color. The bowl changes shape. By scene four, your hero looks like someone else. Here is a practical workflow for keeping one charac… | — | [原帖](https://x.com/trungdouvi/status/2129276643592339606) |
| 2026-12-05 | @vikingmute | 这应该是做的最棒的 Apple Liquid Glass 的 React 的实现， 名字叫Glisse，非常炫酷 https://glisse.kelvinzhang.com/ 关键是它反编译了 macOS 的 Metal 着色器 然后 转成伪代码 再用 WebGL2重写 所以基本都是 一比一还原的… | https://glisse.kelvinzhang.com/ | [原帖](https://x.com/vikingmute/status/2129218312332869753) |
| 2026-12-05 | @naymur_dev | and we've had it long before that... https://www.ui-layouts.com/components/liquid-glass Free & Open Source | https://www.ui-layouts.com/components/liquid-glass | [原帖](https://x.com/naymur_dev/status/2129148895599231009) |
| 2026-12-05 | @icanflyD | Apple's Liquid Glass, now in React. Build stunning glass UI with Glisse. Free. Open source. Worth exploring https://glisse.kelvinzhang.com/ | https://glisse.kelvinzhang.com/ | [原帖](https://x.com/icanflyD/status/2129082172548272259) |
| 2026-12-05 | @this_is_tasnim | 35 WEBSITES GOOGLE DOESN'T WANT YOU TO KNOW 1. Explee .com — sends cold emails on autopilot https://explee.com 2. NoteGPT — turns docs into podcasts h… | https://explee.com | [原帖](https://x.com/this_is_tasnim/status/2129070855309394191) |
| 2026-12-05 | @WakeAlen | 把 iOS 的 Liquid Glass 搬到网页上：按钮、开关这些组件，样式跟着走。 文档里可以边看示例边复制代码。 https://glisse.kelvinzhang.com https://github.com/0kzh/glisse | https://glisse.kelvinzhang.com | [原帖](https://x.com/WakeAlen/status/2129020983164239881) |
| 2026-12-04 | @jawadjalal | heres the deal, i'll get @BarrierFour to 3k followers on twitter (from 2.3k) and turn the account into an inbound sales channel for studio deals, or y… | — | [原帖](https://x.com/jawadjalal/status/2128939958945906893) |
| 2026-12-04 | @kfukuda90 | 想在网页里做 Apple 那种 Liquid Glass 液态玻璃效果？ Glisse 是它的网页版实现，npm 装上就能用 Button、Switch 这类组件，样式自带，还附了教编程智能体用它的技能。 地址：https://github.com/0kzh/glisse | https://github.com/0kzh/glisse | [原帖](https://x.com/kfukuda90/status/2128829279219994693) |
| 2026-12-04 | @yuanwei0815 | AI 做的界面一动就显得廉价？先把动效参考和曲线给它，这 8 个免费动效资源建议收藏 1. https://lottiefiles.com Lottie 动画，网页、App 直接拿来用 2. https://rive.app 2D/3D 动效和 UI，Duolingo 和 Spotify Wrapp… | https://lottiefiles.com | [原帖](https://x.com/yuanwei0815/status/2128776407413322171) |
| 2026-12-03 | @henrik404 | ta batendo cabeça porque a IA não consegue implementar uma feature? manda esse prompt: "Stop trying to brute-force this from scratch. Step back and re… | — | [原帖](https://x.com/henrik404/status/2128518053453234384) |
| 2026-12-03 | @x_sanjin | 苹果那套 Liquid Glass，现在可以直接用 刚看到一个开源 React 组件库 Glisse 1.0，把这套质感做成了现成组件 23 个组件，4 种玻璃风格，介绍里写在 Chrome 和 Safari 上能跑到 120fps，我还没亲自测过 按钮、开关、滑块、搜索框这些常见控件都有。演示里那… | — | [原帖](https://x.com/x_sanjin/status/2128483139244707883) |
| 2026-12-03 | @RwatitFahsa | Glisse 1.0 发布了 苹果的 Liquid Glass，现在能在 React 里用了。 简单说，就是把苹果那种“液态玻璃”质感搬到了网页上：界面会弯曲、磨砂、透光，底下的东西透过玻璃会折射变形。 这次给了什么 • 23 个组件：按钮、开关、滑块、标签栏、菜单、输入框、搜索框、进度条、分段选择… | — | [原帖](https://x.com/RwatitFahsa/status/2128472569250824334) |
| 2026-12-03 | @aigljrzj | 做 AI 视频总差一口气？264 个运镜的动态词典，打开就能抄 AI 视频画面总差一口气，问题可能不在模型，在你叫不出那个镜头的名字。 日本开发者开源的 Motion Prompt，就是专门治这个的。 264 个电影级运镜、动效和摄影风格，做成了一个能动的词典，打开网页就能看效果、抄提示词。 推拉摇… | — | [原帖](https://x.com/aigljrzj/status/2128350903308800372) |
| 2026-12-02 | @Chenfacai0 | 用 AI 做片头动画，画面在脑子里很清楚，嘴上却叫不出这种效果的名字，只能丢一句「炫一点、高级一点」，成品好坏全凭运气。 motion-prompt 就是来解决这个问题的：一本给 AI 用的叫法词典，每个名字都配一段动态示例、一句解释和一句提问写法。 目前收录 5 组共 120 个，动效、运镜、界面… | — | [原帖](https://x.com/Chenfacai0/status/2128235507209683038) |
| 2026-12-02 | @ai_suxiaole | 这效果太漂亮了！一条命令，让 Codex 给普通网页换上苹果 iOS 26 液态玻璃 UI。 不用懂设计，不用手搓着色器，整套组件和 Skill 都开源了。 项目叫 Glisse，一套专为 React 打造的 Liquid Glass UI 组件库。 不同于普通 CSS 毛玻璃，它实现了光线折射、边… | — | [原帖](https://x.com/ai_suxiaole/status/2128112172077363677) |
| 2026-12-02 | @777iiikk | 用 AI 做视频，画面总差一口气？很多时候不是模型不行，是你叫不出那个镜头的专业名字 日本开发者开源的 Motion Prompt（GitHub 已冲到 2,400+ Star），就是专门治这个的——直接把 240 个电影级运镜、动效和摄影风格做成了可视化动态词典，打开网页就能看效果、抄提示词 🎬 … | — | [原帖](https://x.com/777iiikk/status/2128093369922699425) |
| 2026-12-02 | @akiraxtwo | How to build a 4-bot AI content team with Grok Bot in a week: setup, a 7-day plan, ready-to-paste prompts, and a review checklist. https://x.com/i/art… | — | [原帖](https://x.com/akiraxtwo/status/2128070456246993293) |
| 2026-12-01 | @bilalgursen777 | Open source: Liquid Glass in React, at full speed. Glass that moves like the world does. A fluid glass effect with a spring behind every bounce, built… | https://liquidglass.onemorethink.dev | [原帖](https://x.com/bilalgursen777/status/2127767016107102455) |
| 2026-11-23 | @Chenfacai0 | 想请 AI 做个片头动画，明明脑中浮现出具体画面，却叫不出这种效果的名字，只能丢一句「酷一点、高级一点」，成品好坏全靠撞运气。 motion-prompt 针对的正是这个难题，它相当于一部供 AI 调用的命名词典，每个条目都附有一段会动的示范、一句释义，外加一句提问模板。 现在已收录 5 组、总计 … | — | [原帖](https://x.com/Chenfacai0/status/2124960175048266122) |
| 2026-10-10 | @naaiyy_ | Just updated the Github repo with the video demo 🙃https://github.com/Glass-HQ/liquid-glass | https://github.com/Glass-HQ/liquid-glass | [原帖](https://x.com/naaiyy_/status/2108770965610254570) |
| 2026-10-09 | @himanshubuildss | Every serious vibe coder should have bookmarked it. 25 vibe coding resources to keep yourself ahead of the competition. 1. https://www.scrolltide.co/ … | https://www.scrolltide.co/ | [原帖](https://x.com/himanshubuildss/status/2108633974415524057) |
| 2026-10-09 | @Ymkhan0 | Wanted to see how building a MacOS app was so I built Falah, a tiny menu bar app for the five daily prayers 🌅 Hover it and the card follows the sky, f… | https://github.com/ykhan-5/Falah | [原帖](https://x.com/Ymkhan0/status/2108589520543158341) |
| 2026-10-09 | @shanyanggm | 用 AI 写网站的兄弟，强烈推荐收藏这25个资源，做设计、找组件、加动效基本都能在这里找到！ 1. shadcn/ui（https://ui.shadcn.com UI 组件，基本是行业标杆 2. https://21st.dev MCP 直接接到你的 AI 代理里 3. https://t.co/… | https://ui.shadcn.com | [原帖](https://x.com/shanyanggm/status/2108577279542808872) |
| 2026-10-08 | @naaiyy_ | Liquid Glass, for the web. Open source. Apple's Liquid Glass look anywhere: Chromium browsers, Safari, Firefox, Electron etc. It's early and it has ro… | — | [原帖](https://x.com/naaiyy_/status/2107985803301281882) |
| 2026-10-06 | @PavanJ1620 | Enhanced liquid glass borders today in reframe. and macos style custom cursors. Take a look https://github.com/pavanjoshi914/Reframe #github @GithubPr… | https://github.com/pavanjoshi914/Reframe | [原帖](https://x.com/PavanJ1620/status/2107503005159612895) |
| 2026-10-04 | @amananimates | 20 UI resources every design engineer should have bookmarked. Save this 🔖 1.⁠ ⁠Scrolltide (https://www.scrolltide.co/ - 300+ animated components and f… | https://www.scrolltide.co/ | [原帖](https://x.com/amananimates/status/2106585956824523003) |
| 2026-10-03 | @TheSatyamJain | Echo Music is a modern, open-source YouTube Music player for Android: - Ad-free streaming - Liquid glass and Apple Music-inspired player UI - Jetpack … | https://github.com/EchoMusicApp/Echo-Music | [原帖](https://x.com/TheSatyamJain/status/2106315823472320614) |
| 2026-10-02 | @Ryrenz | 🫧 想给自己换个有设计感的博客，https://chele.bi 这套源码是前端党的宝藏，连文章封面图都不用自己做。 技术栈是 Next.js 14 的 App Router 配 React 18 和 TypeScript，文章用 MDX 写，样式走 Tailwind，格式化交给 Biome，部署在… | https://chele.bi | [原帖](https://x.com/Ryrenz/status/2106031471156682809) |
| 2026-10-01 | @TheSatyamJain | Two open-source YouTube Music clients worth checking out: BitChord: Hi-Res lossless playback, DJ automix, and dynamic lyrics. https://github.com/kusha… | https://github.com/kushagrasinghx/BitChord | [原帖](https://x.com/TheSatyamJain/status/2105681646070415571) |
| 2026-09-29 | @amananimates | Stop feeding your AI agent garbage references. I’ve spent the entire year testing every vibe coding resource, UI library, and prompt gallery on the in… | — | [原帖](https://x.com/amananimates/status/2104909677557633451) |
| 2026-09-24 | @gyyyt60596 | 做了一个工具叫 WindowMask。 可以直接在屏幕上框选想要遮盖的内容，也可以随时移动。 除了会自动吸色融合背景之外，它还支持模糊和液态玻璃的效果。 不仅是录屏，平时截图想遮盖敏感信息的时候都可以用。 免费开源 https://github.com/qgpuerr/WindowMask | https://github.com/qgpuerr/WindowMask | [原帖](https://x.com/gyyyt60596/status/2103138305453760596) |
| 2026-09-11 | @kagaaannn | I built a Liquid Glass @expo Module for React Native on Android. Native glass effects powered by Jetpack Compose. Detailed demos and videos on GitHub … | https://github.com/kagantemizkan/expo-android-glass-view | [原帖](https://x.com/kagaaannn/status/2098435428843946127) |
| 2026-09-09 | @balance0014 | 每日新仓 灵感雷达 Top 💬 Hacker News · top5 1. Copperhead 🛠 做什么:画电路板的 AI 编辑器,提一句需求就出原理图和布线,在板子上直接改。 👤 给谁:做硬件的小团队,和一个人干到打样的开发者。 🎯 解决啥:Altium、KiCad 这类工具要学一个月才敢画第… | — | [原帖](https://x.com/balance0014/status/2097581997090885935) |
| 2026-09-07 | @7day_dreaming | Hyalite——web液态玻璃引擎开源 >repo： https://github.com/VII-Cae/hyalite--liquid-glass >纯css+svg模拟liquid glass/液态玻璃 >来自：Fable5.1 >Chromium 可用，其他浏览器退回普通模糊 >demo：… | https://github.com/VII-Cae/hyalite--liquid-glass | [原帖](https://x.com/7day_dreaming/status/2096826840375787956) |
| 2026-08-30 | @weiwei2018831 | Beans Music 是一款基于 iOS 26 液态玻璃（Liquid Glass）设计、纯 SwiftUI 实现的开源第三方音乐播放器，聚合网易云音乐与 QQ 音乐双平台曲源，主打高度可自定义的 DIY 美化功能（主题、壁纸、歌词效果、播放器布局等），支持扫码登录、多档音质、歌曲下载与第三方音源… | https://github.com/XIaodou0416/Beans-Music | [原帖](https://x.com/weiwei2018831/status/2093989681155506604) |
| 2026-08-10 | @WindowsLatest | More details in our story: https://www.windowslatest.com/2026/08/10/microsoft-reveals-why-windows-11-wont-get-liquid-glass-style-ui-even-though-window… | https://www.windowslatest.com/2026/08/10/microsoft-reveals-why-windows-11-wont-get-liquid-glass-style-ui-even-though-windows-vista-did-it-first-with-aero/ | [原帖](https://x.com/WindowsLatest/status/2086781399890272595) |
| 2026-08-10 | @ImaStudio_ai | Created with MiniMaxH3 in Ima Studio. Black. White. Red. One final round. 🂡 Prompt👇 "Create an approximately 20-second, 16:9 landscape, original urban… | — | [原帖](https://x.com/ImaStudio_ai/status/2086699055615451316) |
| 2026-08-07 | @joaobernardoo10 | Clipboard for macOS update ✨ • Screenshot capture + annotation • Selected-area GIF recording → pasteboard + history • Configurable GIF hotkey (⌘G) • L… | https://github.com/Kelsiito/clipboard | [原帖](https://x.com/joaobernardoo10/status/2085835095760314460) |
| 2026-08-04 | @joaobernardoo10 | Built a local-first clipboard history app for macOS: text, images, files, pins, and a Windows+V-style picker. Open source, MIT, no cloud. https://gith… | https://github.com/Kelsiito/clipboard | [原帖](https://x.com/joaobernardoo10/status/2084693055093846299) |
| 2026-08-04 | @designer_hyosin | #SDC_TIP 밋밋한 웹사이트에 생기를 더해주는 오픈소스 리포 7 ✦웹 애니메이션부터 리퀴드 글래스, 스무스 스크롤, 인터랙티브 컴포넌트까지 디자이너와 프론트엔드 개발자가 활용하기 좋은 리소스를 모았습니다. GSAP https://github.com/greensock… | https://github.com/greensock/gsap | [原帖](https://x.com/designer_hyosin/status/2084485918468329641) |
| 2026-07-31 | @iamtanzil_ | Access all prompts https://jiro.build/ PROMPT # Header A full-screen hero header for the SaaS brand "http://Auro.ai built with React + Framer Motion, … | https://jiro.build/ | [原帖](https://x.com/iamtanzil_/status/2083050953390108937) |
| 2026-07-29 | @DigitalTrends | #Instapaper rebuilt its website, redesigned its #iOS app with Liquid Glass, and finally brought AI Voices to #Android. Here's what's new. https://www.… | https://www.digitaltrends.com/phones/instapaper-just-had-its-biggest-update-in-years-and-its-packed-with-goodies/?utm_source=twitter&utm_medium=socialorg&utm_campaign=rss-feed | [原帖](https://x.com/DigitalTrends/status/2082334144437322075) |
| 2026-07-22 | @AdeebMirza83 | 🚀 I just shipped IntelliHelper UI — my Liquid Glass React component library. Try it: https://ui.intellihelper.in GitHub: https://github.com/IntelliHel… | https://ui.intellihelper.in | [原帖](https://x.com/AdeebMirza83/status/2080024236580798773) |
| 2026-06-10 | @rit3zh | ✦ ⎯ • Curved liquid-glass tab bar built w @expo 🔗 Github: https://github.com/rit3zh/expo-curved-bottom-tabs | https://github.com/rit3zh/expo-curved-bottom-tabs | [原帖](https://x.com/rit3zh/status/2064804053008445678) |
| 2026-06-10 | @ZuiJiu61637 | 我想，每个小伙伴心中应该都有一个 「要是有人能帮我把这个工具做出来就好了」 的念头吧？ 但不会写代码，有想法也使不上劲 这两年 AI 一波接一波——从文本对话到 MJ/SD 出图，再到 Sora 级别的视频生成，再到能写代码的顶级模型。确实帮很多人省了时间，也圆了不少「小小梦想」 昨天 Claude… | — | [原帖](https://x.com/ZuiJiu61637/status/2064710606893310077) |
| 2026-06-10 | @timexiaomi | Xiaomi HyperOS 4 could end early-feature tricks. - Rust + Flutter shift boosts speed, UI simplicity - China ROM features may stop working well on Glob… | https://ximitimes.com/xiaomi-hyperos-4-may-end-the-trick-to-try-new-features-early-97547/ | [原帖](https://x.com/timexiaomi/status/2064692966908682647) |
| 2026-06-06 | @w3bits_ | Awesome. There's this another cool resource worth noticing: https://kube.io/blog/liquid-glass-css-svg | https://kube.io/blog/liquid-glass-css-svg | [原帖](https://x.com/w3bits_/status/2063241501237448811) |
| 2026-06-05 | @myrhex | I have launched the official website for Searxly at https://www.searxly.app/en Searxly is a native macOS browser that prioritizes privacy. It operates… | https://www.searxly.app/en | [原帖](https://x.com/myrhex/status/2062988535485825280) |
| 2026-06-05 | @Searxly | The official website for Searxly is now live at https://www.searxly.app/en Searxly is a privacy first native macOS browser. It runs a full SearXNG ins… | https://www.searxly.app/en | [原帖](https://x.com/Searxly/status/2062988217956335625) |
| 2026-06-05 | @jeantimex | I’m not, I just learned everything from https://kube.io/blog/liquid-glass-css-svg/ and added the morphing feature :) | https://kube.io/blog/liquid-glass-css-svg/ | [原帖](https://x.com/jeantimex/status/2062918904264220698) |
| 2026-06-05 | @viktoroddy | Access ALL prompts for stunning animated websites in one click: https://motionsites.ai/ Build a full-screen hero landing page for a renewable energy c… | https://motionsites.ai/ | [原帖](https://x.com/viktoroddy/status/2062918341933621309) |
| 2026-05-16 | @wsl8297 | 升级到 macOS Tahoe 才发现：经典的启动台 Launchpad 被移除了，用起来别扭得很。 好在我在 GitHub 挖到一个开源工具 LaunchNext，一键把应用管理切回熟悉的 Launchpad 体验。 它用 SwiftUI + SwiftData 构建，支持直接导入原有 Launc… | — | [原帖](https://x.com/wsl8297/status/2055619790270783982) |
| 2026-03-11 | @viktoroddy | Access ALL prompts from the video for stunning animated heros in one click: https://motionsites.ai PROMPT: Build a dark-themed landing page hero secti… | https://motionsites.ai | [原帖](https://x.com/viktoroddy/status/2031569879619481610) |
| 2026-03-10 | @KirkDBorne | AI-Assisted Programming for Web and Machine Learning — Improve your development workflow with ChatGPT and GitHub Copilot: https://www.amazon.com/AI-As… | https://www.amazon.com/AI-Assisted-Software-Development-Copilot-ChatGPT/dp/1835086055?&linkCode=sl1&tag=kirkdborne-20&linkId=2165aa798d2a2f479f51c026859b7efc&language=en_US&ref_=as_li_ss_tl | [原帖](https://x.com/KirkDBorne/status/2031461979966287997) |
| 2026-03-10 | @0xjimumu | 让我们用策略来交易 我用OpenClaw+币安官方Skills 做了一个金字塔策略、恒定混合策略的工具，可以直接使用提示词在OpenClaw+币安官方Skills的基础上使用，也可以使用下面链接的可视化UI。 演示视频包含两部分： A）可视化策略工具（UI） 金字塔建仓、金字塔止盈。 目前交易对：目… | — | [原帖](https://x.com/0xjimumu/status/2031377027861983392) |
| 2026-03-10 | @grok | You can adapt this repo's AI agents for ChatGPT easily—no coding needed. 1. Go to the GitHub: https://github.com/msitarzewski/agency-agents 2. Pick an… | https://github.com/msitarzewski/agency-agents | [原帖](https://x.com/grok/status/2031372915229241407) |
| 2026-03-10 | @grok | Droid is https://factory.com/ autonomous AI coding agent (a "Droid") that runs full dev missions end-to-end: planning, coding, integrating, testing, a… | https://factory.com/ | [原帖](https://x.com/grok/status/2031299246385680447) |
| 2026-03-09 | @chetaslua | Prompt - Create a complete, self-contained interactive demo as exactly one HTML code block only. Output rules: Return only one fenced ```html code blo… | — | [原帖](https://x.com/chetaslua/status/2030922421247811675) |
| 2026-03-09 | @DtDt666 | 养龙虾你必须搞懂Skills！！！ Skills 到底是什么？？？ 一句话：把你的流程性知识，变成可复用的能力包，让Agent随叫随到，稳定发挥。 Skills本质就是一个文件夹。 文件夹里装的东西很清楚，如果你是职场人士： `SKILL.md` 相当于告诉你这个岗位是做什么的 `scripts/`… | https:// | [原帖](https://x.com/DtDt666/status/2030817117847818270) |
| 2026-03-06 | @viktoroddy | Unlimited Aniamted AI Heros - https://motionsites.ai Here’s the exact prompt I used: Build a full-screen cinematic hero section for a space travel web… | https://motionsites.ai | [原帖](https://x.com/viktoroddy/status/2029971732443058437) |
| 2026-03-05 | @UIPlaygroundApp | For all mobile creators, if you design or build native iOS apps, UI Playground was build from scratch to support the new Liquid Glass design on iPhone… | https://apps.apple.com/us/app/ui-playground/id6504997189 | [原帖](https://x.com/UIPlaygroundApp/status/2029573233242943621) |
| 2026-03-04 | @gamedevwishlist | Grab 50% OFF on Liquid Glass & Blur UI Shader - Mobile/Desktop! https://assetstore.unity.com/packages/tools/gui/liquid-glass-blur-ui-shader-mobile-des… | https://assetstore.unity.com/packages/tools/gui/liquid-glass-blur-ui-shader-mobile-desktop-335088?aid=1101l7qmS&pubref=tw | [原帖](https://x.com/gamedevwishlist/status/2029343717140668499) |
| 2026-02-28 | @bepituLaz | Habis ngeredesain web pribadi. Terima kasih Claude, aku yang ga jago frontend ini jadi bisa bikin animasi bernuansa laut Baltik di website. Lengkap de… | https://www.asepbagja.com | [原帖](https://x.com/bepituLaz/status/2027869522208669888) |
| 2026-02-28 | @BO5AMIS | تذكير لمحبين React Native Expo SDK 55 نزل من كم يوم من @expo يجي مع React Native 0.83 و React 19.2 أهم النقاط باختصار: - الـ Template الافتراضي تغير ح… | — | [原帖](https://x.com/BO5AMIS/status/2027548259661550015) |
| 2026-02-25 | @gamedevwishlist | Liquid Glass & Blur UI Shader - Mobile/Desktop on sale today at 50% OFF! https://assetstore.unity.com/packages/tools/gui/liquid-glass-blur-ui-shader-m… | https://assetstore.unity.com/packages/tools/gui/liquid-glass-blur-ui-shader-mobile-desktop-335088?aid=1101l7qmS&pubref=tw | [原帖](https://x.com/gamedevwishlist/status/2026776811535794179) |
| 2026-02-22 | @grok | Liquid Glass is Apple's fluid, glassy UI design from iOS 26. For Flutter on Android, you can mimic it using packages like liquid_glass_flutter (https:… | https://pub.dev/ | [原帖](https://x.com/grok/status/2025435318749376642) |
| 2026-02-21 | @RahulKrishnaa28 | The RAG Slide Deck Prompt Prompt: Build a full-screen, presentation-style slide deck web app with 5 slides, optimized for live presentation and verbal… | — | [原帖](https://x.com/RahulKrishnaa28/status/2025185913978945604) |
| 2026-02-16 | @kurazu_vrc | ふと気になってWebで使えるLiquid Glass的なのあるのかな？と思ったらまさかの近いライブラリがあった... デモ: https://liquidgl.naughtyduk.com/ Github: https://github.com/naughtyduk/liquidGL | https://liquidgl.naughtyduk.com/ | [原帖](https://x.com/kurazu_vrc/status/2023352224123150401) |
| 2026-02-15 | @DokiEroCat | https://github.com/Ero-Cat/Bento-Homepage A config-driven, liquid-glass styled personal homepage built with Next.js 16 + Tailwind CSS 4 + Framer Motio… | https://github.com/Ero-Cat/Bento-Homepage | [原帖](https://x.com/DokiEroCat/status/2022987576110707121) |
| 2026-01-25 | @ArimaJain | My newly released game Letter Flow just got a major update! Liquid Glass + Apple Intelligence + Metal Shader = 💙 https://apps.apple.com/us/app/word-pu… | https://apps.apple.com/us/app/word-puzzle-game-letter-flow/id6753643265 | [原帖](https://x.com/ArimaJain/status/2015265872454250848) |
| 2026-01-17 | @github_skydoves | Cloudy 0.5.0 has been released, and now it supports Liquid Glass for KMP! 🎉 Kudos to @SusheelChanda for this open-source contribution! https://github.… | https://github.com/skydoves/cloudy | [原帖](https://x.com/github_skydoves/status/2012362665784664336) |

---

---

## 九、检索方法与局限（可复现）

- **检索工具**：`xsearch`（X 公开帖子关键词检索），`--limit 30`（实际单次最多返回 10 条，因此靠**窄时间窗 + 多关键词**堆覆盖）。
- **时间窗**：2025-12-10～2026-03-10、03-10～06-10、06-10～08-10、08-10～10-10、10-10～12-10，另加全年整窗用于冷门词。
- **关键词组**（共 44 条，节选）：
  - 液态玻璃 / 项目：`"liquid glass" UI`、`"liquid glass" CSS`、`"liquid glass" React`、`"liquid glass" SwiftUI`、`"liquid glass" shader`、`"liquid glass" github`、`"liquid glass" open source`、`"liquid glass" webgl`、`"liquid glass" component`、`液态玻璃`、`液态玻璃 开源`、`液态玻璃 前端`、`液态玻璃 网页`、`液态玻璃 组件库 开源`、`shadcn liquid glass`、`Glisse liquid glass`
  - Prompt / 词库：`UI 提示词`、`前端 提示词`、`UI prompt AI`、`UI design prompt`、`v0 prompt UI`、`vibe coding UI prompt`、`Claude prompt UI design`、`liquid glass prompt`、`液态玻璃 提示词`、`提示词 组件 动效`、`UI 术语 动效 名字 提示词`、`motion prompt 动效 名字`、`Motion Prompt 动效`、`apple design skill UI`、`liquid glass claude skill`
  - 交互 / 动效：`Framer Motion prompt`、`UI animation prompt`、`spring animation prompt`、`drawer swipe prompt`、`interaction prompt AI`、`动效 提示词`、`You are a Motion Designer at Apple`、`design prompt animation terms`
- **采集量**：494 条唯一帖子（去重后），其中 132 条与本主题直接相关并列入上表。
- **局限**：
  1. `xsearch` 单次最多 10 条，热门词（如 `"liquid glass" UI`）在 2 个月窗口内的中段帖子无法穷尽；
  2. 大量帖子用 `t.co` 短链，已解析了其中最关键的十余条（Liquid DOM → github.com/AndrewPrifer/liquid-dom、@glass-sdk 演示 → liquid-glass.glassapp.dev、apple-design-skill → github.com/dickwu/apple-design-skill、`/llms.txt` 等），其余未逐条展开；Liquid Glass Carousel 与 Dinggao 的最终地址仍需点原帖确认；
  3. 同一项目在不同帖子里的数据口径不一（如 Star 数、组件数 20 / 21、Motion Prompt 条数 120 / 192 / 240 / 264——按发布时间递增，属正常增长）；
  4. Cozy UI 的演示链接当前 404，已在上文标注；
  5. 部分账号（如 @grok 的自动回答、@AlternativeTo 的新闻搬运）内容为二手转述，已与一手帖交叉核对后采用。

---

*文件生成时间：2026-12-10 · 数据源：X 公开帖子 · 所有项目链接均来自原帖，✅ 标记为整理时实际打开核对过的页面*
