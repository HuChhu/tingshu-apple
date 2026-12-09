# X 上的 Liquid Glass 与 AI UI 实践汇总

> 收集范围：2025-12-10 至 2026-12-10（含首尾）。以下只保留能够从公开 X 原帖或同帖上下文核实作者、日期与正文的记录；同一原帖只列一次。

## 先给结论：把需求说具体的 7 个模板

以下是综合帖子中可复用的方法整理，**不是任何帖子的逐字引语**：

1. **滑动卡片**：`请实现一个可拖拽图片卡片：拖动时跟随指针，松手后吸附到最近位置；快速向左滑切换下一张，明确拖拽起始/移动/结束状态，并避免与页面纵向滚动冲突。`
2. **轮播**：`把卡片组做成可点击箭头或横向拖拽的轮播；当前卡片向左离开、下一张从右侧进入并吸附居中；显示当前位置，用户操作后暂停自动播放，并支持减少动态。`
3. **抽屉**：`点击购物车打开右侧 Drawer，抽屉从所属边缘滑入，背景出现轻微遮罩；关闭时沿原方向退出；移动端接近全屏并支持下滑关闭，同时锁定背景滚动和正确处理键盘焦点。`
4. **动画规格**：`为按钮提供按下、悬停、禁用和加载状态；入场 ease-out、屏内移动 ease-in-out，时长 150–250ms，只动画 transform/opacity，动画可中断，并为 prefers-reduced-motion 提供淡入淡出降级。`
5. **滚动叙事**：`固定一个全屏 stage，让滚动进度驱动时间轴；加入分层视差、横向滚动、文字逐行显现和视频进度控制；桌面与移动端按多个滚动段截图验收，避免滚动劫持。`
6. **Liquid Glass**：`保持现有 DOM、间距、圆角、字体、图标和文案，只替换表面材质；实现背景采样、边缘厚度、折射、轻微色散、动态高光和深浅模式文字对比，并提供 reduced-transparency 与 WebGL fallback。`
7. **状态与组件**：`先列出每个页面的默认、空、加载、错误、成功、禁用状态，再生成 HTML 语义骨架、组件和 design tokens；检查键盘、ARIA、焦点、溢出和移动端布局，未经批准先只报告问题。`

## 1. Liquid Glass：Apple 风格、材质与实现

### 1.1 Liquid Glass 设计、提示词与产品演示（10 条）

- **@jaimintf｜2026-09-24** — [原帖](https://x.com/jaimintf/status/2103180801236254743)。让 Fable 5.1 与 GPT-6 Astra 用同一指令生成 Liquid Glass 聊天 UI；线程补充可复用指令：使用 Appllama MCP、Expo glass effect，做原生 chat UI，并采用 wabi 风格。项目：[Appllama](https://appllama.io)｜[skills](https://github.com/Appllama/appllama-skills)。提示词为原帖概述与线程补充，非逐字引语。
- **@Kubai087｜2026-11-04** — [原帖](https://x.com/Kubai087/status/2117782337698324846)。工程化表面替换：保持 markup、spacing、radii、fonts、icons、copy 不变，让卡片和面板成为会从背景取色、边缘像厚玻璃板、兼顾浅深色可读性的材质；原帖给出 `blur(2px) saturate(180%) brightness(1.06)`、约 44px 边缘折射、SVG `feDisplacementMap`、5×3 背景采样和 reduced-transparency 降级。
- **@willchen500｜2026-06-18** — [原帖](https://x.com/willchen500/status/2067497292937273571)。展示开源法律 AI 应用 Mike 的 UI 更新：modal 与 button 按 Apple Liquid Glass 原则重做。项目：[Mike](https://mikeoss.com)。无明确逐字 prompt，适合作为产品重设计案例。
- **@gmi_cloud｜2026-06-23** — [原帖](https://x.com/gmi_cloud/status/2069509972833292762)。比较 GLM 5.2 与 Claude Opus 4.8 生成 Liquid Glass landing page；原帖可复制指令为：以给定图片作背景，做 iOS 风格 liquid glass，英文文案，简洁、漂亮、极简。
- **@kitesmotion｜2026-12-05** — [原帖](https://x.com/kitesmotion/status/2129146590929764777)。展示 Liquid Glass 语音录音器，邀请用户复制公开构建页面中的 prompt 交给 AI agent。项目：[demo](https://kitesmotion.com/a/liquid-glass-voice-recorder-513751)。原帖未展开 prompt，故不补写。
- **@ZX2023225｜2026-12-07** — [原帖](https://x.com/ZX2023225/status/2129832781912138091)。中文意译指令：参考 Liquid Glass 设计系统，用真实折射、背景模糊、动态高光和细腻交互，做具 Apple 原生美学、空间层次和高级质感的现代 UI。项目：[文档](https://liquidglass.onemorethink.dev/docs)。
- **@lwssfxhj｜2026-12-07** — [原帖](https://x.com/lwssfxhj/status/2129778624073228309)。与上一条相近但为独立原帖；中文意译同样强调真实折射、模糊、动态高光与 Apple 原生质感。项目：[文档](https://liquidglass.onemorethink.dev/docs)。
- **@0xjackkk｜2026-12-07** — [原帖](https://x.com/0xjackkk/status/2129795644646928385)。介绍 MIT 开源 React Liquid Glass v3.1：WebGL2、磁吸融合、折射透镜、滑块/开关拖动展开透明玻璃和弹性回弹；提示词可概括为参考该系统做 Apple 风格 UI。项目：[文档](https://liquidglass.onemorethink.dev/docs)。
- **@sougata_x｜2026-11-21** — [原帖](https://x.com/sougata_x/status/2124242132634665185)。让 agent 先询问背景与视觉参考，再做带 edge、thickness、refraction、colour fringe、frost、rim light、shadow、light angle 滑杆的实验室；组件先调参，最后 Copy as JSON；检查 resize、双主题、对比度、reduced transparency 和 WebGL fallback。项目：[Apple 文档](https://developer.apple.com/documentation/technologyoverviews/liquid-glass)｜[skills/repo](https://github.com/sougata-github/earned-ui-skills)｜[demo](https://scratchit.app)。
- **@ios_app_builder｜2026-12-06** — [原帖](https://x.com/ios_app_builder/status/2129559320581095821)。展示会随声音产生 bulge 与 glow 的 Liquid Glass 按钮，并用两条 prompt 做成可在真机点击的 iPhone app；无明确逐字 prompt，保留为演示案例。

### 1.2 网页、React、WebGL 与组件实现（8 条）

- **@AndrewPrifer｜2026-05-20** — [原帖](https://x.com/AndrewPrifer/status/2056923983581446529)。发布 Liquid DOM：可变形且属性可动画，支持动态折射/反射、自适应 tint/highlight、色散、指针事件、framework-agnostic API、React API、Three.js/r3f 集成。项目：[showcase](https://liquid-dom-showcase.vercel.app/)｜[GitHub](https://github.com/AndrewPrifer/liquid-dom)。
- **@NainsiDwiv50980｜2026-06-14** — [原帖](https://x.com/NainsiDwiv50980/status/2066065660883726576)。转述纯 CSS 的 GitHub profile card generator：iridescent、refracting、draggable；无明确 prompt。
- **@shushant_l｜2026-06-19** — [原帖](https://x.com/shushant_l/status/2067940564356776140)。原帖 prompt 要求全暗色未来感 portfolio，使用 3D 半透明玻璃面板、折射、磨砂晶体、反射、fluid hover、parallax、morphing containers 和 kinetic typography；禁止 gradients，只用 solid dark colors、monochromatic tones 与 subtle transparency。项目：[Replit](https://replit.com/)。
- **@thetirthparmar｜2026-06-25** — [原帖](https://x.com/thetirthparmar/status/2070221314041036928)。要求不要只用 `backdrop-filter`，用 WebGL 实现 real refraction、chromatic aberration 和 liquid motion，并提供浏览器 playground 与 MIT 代码。项目：[playground](https://liquid-glass-oss.vercel.app/)｜[GitHub](https://github.com/ogtirth/liquidglass-oss)。
- **@tranmautritam｜2026-07-11** — [原帖](https://x.com/tranmautritam/status/2075877381961859567)。Framer AI Agent 工作流：先做 Liquid Glass background 与 WebGL chromatic metal shader，再叠层调参；线程要求水滴般折射/扭曲背景、GLSL 圆形 masked chromatic metal、流动黑白带、chromatic aberration 和循环移动 stroke。项目：[Framer](https://www.framer.com/)。
- **@x_sanjin｜2026-12-03** — [原帖](https://x.com/x_sanjin/status/2128483139244707883)。介绍 Glisse 1.0 React 组件库：23 个组件、4 种玻璃风格、React/网页邮件演示，并提供给 Cursor、Claude Code、Codex 使用的 Skill；命令示例为 `npx skills add 0kzh/glisse`、`npm install glisse`。项目：[官网](https://glisse.kelvinzhang.com/)｜[GitHub](https://github.com/0kzh/glisse)。
- **@Delroy715｜2026-12-06** — [原帖](https://x.com/Delroy715/status/2129411766719553714)。推荐 React Liquid Glass 组件库，buttons/tabs/cards/sliders/menus 用 WebGL2 绘制并支持 real refraction，可复制 Markdown 给 agent，用 shadcn CLI 安装。项目：[组件库](https://liquidglass.onemorethink.dev/)｜[GitHub](https://github.com/bilalgursen/liquid-glass)。
- **@CodePen｜2026-11-02** — [原帖](https://x.com/CodePen/status/2117405789891506346)。可复用指令模板为 “Go look at this and build something / incorporate it”：让 CodePen AI agent 读取 Liquid Glass 参考页面并复刻或整合视觉。参考：[Glisse](https://glisse.kelvinzhang.com/)。

## 2. AI UI 总提示、设计系统与迭代方法（11 条）

- **@Av1dlive｜2026-05-28** — [原帖](https://x.com/Av1dlive/article/2060035425574764708)。Builder’s Guide：Flow before pixels；用约 500 字说明受众、约束、想要与拒绝的参考，把 design system 放进 `style.md`；从 URL/截图提取色板、字体、空间、hover、转场和 microcopy，并写出三条 “What it is not”。项目：[Cove](https://github.com/codejunkie99/cove)。
- **@KhusbooT14835｜2026-06-11** — [原帖](https://x.com/KhusbooT14835/status/2065090391289073847)。先给 AI spacing scale、color tokens、typography hierarchy、component families、layout rules；生成两个方向时只改色调，遵循 “设计一次系统→生成→按规则迭代而非逐屏修补”。项目：[Moonchild](https://moonchild.ai)。
- **@binghe｜2026-04-22** — [原帖](https://x.com/binghe/status/2046964997272871411)。五步闭环：Codex 生成网页→image-2 根据截图美化→从图生成 UI 规范→把规范和截图交回 Codex 还原→完成。项目：[Flowlab](https://flowlab.im)。
- **@sodawhite_dev｜2026-04-21** — [原帖](https://x.com/sodawhite_dev/status/2046541557986447848)。先用图像模型确定视觉方向，再用“用这种风格生成一套 UI 设计系统，包含网页、移动端、卡片、控件、按钮等”的中文意译 prompt 扩展成系统。项目：[prompt 参考](https://youmind.com/gpt-image-2-prompts)。
- **@AZLnfvp｜2026-04-21** — [原帖](https://x.com/AZLnfvp/status/2046468976092533180)。中文未来都市 UI 系统 prompt：赛博朋克夜景、霓虹玻璃建筑反射、高对比光影、紫蓝粉配色，同时生成 dashboard、移动端、卡片、按钮和控件。
- **@wsl8297｜2026-05-23** — [原帖](https://x.com/wsl8297/status/2058186451809157182)。将 DESIGN.md 放进项目，再要求 AI 遵守品牌色、字体、组件、布局和视觉规范，减少来回修改。项目：[awesome-design-md](https://github.com/VoltAgent/awesome-design-md)｜[getdesign.md](https://getdesign.md)。
- **@xiaoanlab｜2026-12-08** — [原帖](https://x.com/xiaoanlab/status/2130291809255649697)。可复用指令意译：按根目录 DESIGN.md 生成三档定价页，中间档高亮，严格遵守配色、字体、圆角和间距，不要自行发挥；“借鉴气质，不抄品牌”。项目：[仓库](https://github.com/VoltAgent/awesome-design-md)｜[官网](https://getdesign.md)。
- **@NiallxYoung｜2026-11-26** — [原帖](https://x.com/NiallxYoung/status/2125835501987099077)。AGUI 流程：抓截图和 DOM，先 HTML 语义骨架，再组件与 Design Tokens，最后补空/加载/报错/校验错误；用 JS/AST/无头浏览器检查硬编码颜色、网格、ARIA、溢出，把 Error Log 回喂模型，自动修正最多 1–2 轮。另见“表单与状态”。
- **@stitchbygoogle｜2026-11-20** — [原帖](https://x.com/stitchbygoogle/status/2123824944882860491)。Stitch 移动端语音快速迭代设计，先搭 early flow 再按反馈连续调整。项目：[Stitch](https://stitch.google.com)。
- **@stitchbygoogle｜2026-12-03** — [原帖](https://x.com/stitchbygoogle/status/2128565424120066334)。介绍画布评论、项目分享、反馈和邮件通知，支持团队围绕同一设计上下文迭代。项目：[Stitch](https://stitch.google.com)。
- **@stitchbygoogle｜2026-11-18** — [原帖](https://x.com/stitchbygoogle/status/2123100817863663686)。Stitch Loop 用生产数据持续改进，并可使用 Security、Latency、Accessibility loops。项目：[Loop waitlist](https://stitch.google.com/loop/waitlist)。

## 3. 动画、缓动与微交互（10 条）

- **@AdamFard_｜2026-11-09** — [原帖](https://x.com/AdamFard_/status/2119810626415370571)。5 秒 1:1 无缝 loop，指定近黑背景、暖白表面、陶土色、16px 圆角、柔和长阴影和 spring easing；卡片扇形展开/回堆、Day/Week/Month 图表 morph、书签数字 171→172、手风琴和滑杆回弹，禁止镜头移动、Logo、额外文字。
- **@GitHub_Daily｜2026-11-22** — [原帖](https://x.com/GitHub_Daily/status/2124291793898574196)。Animation Handbook 收录 176 种可试玩网页动画；方法是说明“什么动、何时动、怎么动”，并把速度、方向等参数复制给 AI。项目：[GitHub](https://github.com/matinmonshizadeh/animation-handbook)。
- **@shao__meng｜2026-07-13** — [原帖](https://x.com/shao__meng/status/2076466672911970772)。`improve-animations` 规则：入场 ease-out、移动 ease-in-out、hover ease、匀速 linear；通常不超过 300ms，按钮 100–160ms、tooltip 125–200ms、下拉 150–250ms；避免 scale(0)，只动画 transform/opacity；reduced motion 去位移，stagger 30–80ms。项目：[skill](https://github.com/emilkowalski/skills/tree/main/skills/improve-animations)。
- **@shao__meng｜2026-07-11** — [原帖](https://x.com/shao__meng/status/2075764484027932963)。与“加点动画”相比，直接指定 Push Slide、Staggered Entrance、Scroll-driven Transform、Sliding Indicator + Drawer、FLIP Reorder、Drag + Spring 或 3D Card Flip 等动效类型，更容易让 AI 理解交互目标。项目：[Motion 分类参考](https://github.com/shaom)。
- **@xin_pai88825｜2026-12-07** — [原帖](https://x.com/xin_pai88825/status/2129788708459254109)。给 AI 的专业操作手感词汇：触摸容差、滞回、输入缓冲、手势消歧、指针捕获/取消、惯性滚动、吸附、橡皮筋、悬停意图、感知延迟、帧间隔、可中断弹簧。
- **@Janm_uiux｜2026-11-26** — [原帖](https://x.com/Janm_uiux/status/2125790947179159610)。原帖短 prompt：`Apply a smooth [animation type] effect to the text with natural easing, refined timing, and fluid transitions.` 可译为“为文字应用平滑的[动画类型]效果，使用自然缓动、精细时序和流畅转场”。
- **@twoclipping｜2026-09-24** — [原帖](https://x.com/twoclipping/status/2103273003555402193)。一个形状连续 morph 成 button、loader、player、slider、toggle、tabs、chart、command palette、toast；用 springs、轻微 overshoot、真实 click/drag，禁止 bouncy easing、粒子、glow、渐变；用闭式 spring、beat grid、4× subframes 和 ffmpeg tmix 做确定性无缝渲染。
- **@meow2149｜2026-11-23** — [原帖](https://x.com/meow2149/status/2124761539991548288)。UI Moments 提供 1065 个可点按、拖动、暂停、调参的交互/动画示例，可导出 HTML/CSS/React 或复制含当前参数的 prompt 给 Claude Code、Codex、T3 Code。项目：[demo](https://guanmo-ai.github.io/ui-moments/)｜[GitHub](https://github.com/guanmo-ai/ui-moments)。
- **@chris_bgp｜2026-12-06** — [原帖](https://x.com/chris_bgp/status/2129467125962027048)。整理可喂给 agent 的词汇：microinteractions、easing curves、spring physics、duration scale、stagger、shared element、layout/interruptible animation、hover intent、direct manipulation、gestures、scroll-linked animation、haptics、reduced motion。
- **@panera4｜2026-11-22** — [原帖](https://x.com/panera4/status/2124347432351760468)。推荐 Motion、DesignBookmark motion 和 Emil Kowalski skills，将具体组件动效转成可执行实现。项目：[Motion](https://github.com/motiondivision/motion)｜[DesignBookmark](https://designbookmark.com/motion)｜[skills](https://github.com/emilkowalski/skills)。

## 4. 滑动、拖拽、轮播与手势（5 条）

- **@AdrianPunk115｜2026-09-14** — [原帖](https://x.com/AdrianPunk115/article/2099485951701721585)。文章给出 Drag start/move/end、Swipe、Pinch、Rotate；卡片拖动跟随指针，松手吸附最近位置，快速左滑切下一张，并处理与纵向滚动的冲突。另见“抽屉”和“滚动/转场”。
- **@AdrianPunk115｜2026-09-16** — [原帖](https://x.com/AdrianPunk115/article/2100209733567430964)。轮播指令：箭头或横向拖拽后，当前卡片左离、下一张右入并吸附中央，显示位置，操作后暂停自动播放；同时包含页面转场/共享元素/减少动态规则。另见“抽屉”和“滚动/转场”。
- **@0x00_Krypt｜2026-11-07** — [原帖](https://x.com/0x00_Krypt/status/2118906891955052819)。用粗糙滑动示意图、截图和参考视频喂给 Codex/Claude Code，再反复调下拉卡片的能量涟漪、左右卡片碰撞回弹与阻尼；原帖提到 91 次迭代。
- **@heyrimsha｜2026-11-02** — [原帖](https://x.com/heyrimsha/status/2117220322164555827)。整理移动端仓库：Bottom Sheet 支持 draggable panels、smooth snapping、scrolling、keyboard handling；Reanimated Carousel 用于 swipeable galleries、onboarding 和 animated cards。项目：[Expo skills](https://github.com/expo/skills)｜[Bottom Sheet](https://github.com/gorhom/react-native-bottom-sheet)｜[Carousel](https://github.com/dohooo/react-native-reanimated-carousel)｜[Skia](https://github.com/wcandillon/react-native-skia)｜[Reusables](https://github.com/founded-labs/react-native-reusables)。
- **@framer｜2026-12-03** — [原帖](https://x.com/framer/status/2128533579332554953)。官方 Carousel Effect：把任意 Stack 变成交互式 carousel，支持 snapping、swiping、自定义控件，可用 Agent 或画布设置。项目：[Framer](https://www.framer.com/)。

## 5. 抽屉、侧边栏、底部弹层与导航（6 条）

- **@Kubai087｜2026-11-02** — [原帖](https://x.com/Kubai087/status/2117314198430757283)。让 AI 审查 tooltip、popover、popconfirm、drawer、sheet、modal、dialog 并按任务选择；长表单/保留页面参照用 Drawer，从所属边缘进入；触屏不能依赖 hover；改代码前先给逐项决策表并等待批准。项目：[Kubai Icons](https://kubaiicons.com)｜[Lumno](https://lumno.kubai.design)。
- **@pootlepress｜2026-01-29** — [原帖](https://x.com/pootlepress/article/2016893471873798505)。移动端固定底部 Home、Leaderboard、Alerts、Profile，加入 safe-area；通知用 slide-up bottom sheet，带未读徽章、相对时间、点击跳转和批量已读；筛选器横向滚动并吸顶。
- **@jackzhang123vip｜2026-09-11** — [原帖](https://x.com/jackzhang123vip/status/2098414576031481953)。中文移动生鲜电商首页 prompt，底部固定首页、分类、购物车、我的四项导航，强调业务信息与准确导航文字分开。
- **@viktoroddy｜2026-02-21** — [原帖](https://x.com/viktoroddy/status/2025106644703805750)。Presentation Framework 的底部导航：左侧 `1 / 5`，中间进度点、当前点展开为胶囊，右侧上一页/下一页和全屏；鼠标移动显示控制，3 秒隐藏；支持方向键、空格、F、Esc。
- **@mattiapomelli｜2025-12-11** — [原帖](https://x.com/mattiapomelli/status/1999078723967156437)。银行 App 单屏 prompt：余额、信用/借记卡 carousel、转账/支付/存款快捷按钮、交易列表和 bottom navigation；后续指定 Y2K 视觉、亮色渐变、拟物按钮和玻璃反光。
- **@qg7777｜2026-04-06** — [原帖](https://x.com/qg7777/status/2041235002479026356)。展示 X iOS 新侧边栏 rollout，作为真实 sidebar 导航案例；无明确 AI prompt。

## 6. 排版、字体、间距、网格与响应式（8 条）

- **@0xbisc｜2025-12-15** — [原帖](https://x.com/0xbisc/status/2000475273071087759)。DesignPrompts 将 30+ 风格整理成 agent 可读规范，覆盖排版、配色、字体和间距，帮助全站保持一致。项目：[DesignPrompts](https://designprompts.dev/)。
- **@kloss_xyz｜2026-02-04** — [原帖](https://x.com/kloss_xyz/status/2018869093789728799)。给 Claude Code、Codex、Gemini CLI、Cursor 的 UI audit prompt：先读设计系统与文档，再检查 hierarchy、spacing/rhythm、typography、alignment/grid、组件状态、响应式和 accessibility；先输出 Critical/Refinement 两阶段计划，不先改代码。
- **@alwayspriyesh｜2026-10-14** — [原帖](https://x.com/alwayspriyesh/status/2110243620737745008)。ROOM STUDIO exact prompt：克制字体、细边框、宽松间距；左 tool rail、中央大 viewport、右 inspector，主场景占 70–80% 注意力，选择对象在场景和 inspector 同步。项目：[demo](https://sites.google.com/view/priy-gemini-argon-test)。
- **@sairahul1｜2026-10-21** — [原帖](https://x.com/sairahul1/article/2112850602950869348)。OpenUI 让模型从预定义组件选择并渲染 ProductCard；示例指令为新增含 image/name/price/spec/Compare 的组件并注册，或改主题为 `#2563EB`、12px 圆角、充足留白且保持布局。项目：[OpenUI demos](https://openui.com/demos)｜[compare](https://openui.com/compare)｜[GitHub](https://github.com/thesysdev/openui)。
- **@Mnilax｜2026-06-11** — [原帖](https://x.com/Mnilax/article/2065161044587426265)。先建 dark-first analytics dashboard 的 tokens、components、guidelines，再生成十个核心屏幕；要求只使用现有 tokens/components/spacing/type，不引入新颜色、圆角或字号，遇到缺口先询问。
- **@techwith_ram｜2026-06-02** — [原帖](https://x.com/techwith_ram/article/2061829101351309503)。用 warm、earthy、premium、lifestyle 取代 generic SaaS；明确排除 purple gradients、blob illustrations，使用 editorial typography、negative space、asymmetric layout，逐区块改 hero/cards/footer。项目：[Solaris](https://github.com/Ramakm/Solaris-Kombai.git)｜[Kombai](https://kombai.com/)。
- **@rryssf｜2026-04-08** — [原帖](https://x.com/rryssf/status/2041788191565607366)。从集合选 DESIGN.md→复制到项目根目录→告诉 agent 使用；要求严格复用 color、font、spacing、button style、layout pattern。项目：[awesome-design-md](https://github.com/VoltAgent/awesome-design-md)。
- **@DanKornas｜2026-08-24** — [原帖](https://x.com/DanKornas/status/2091823768511357192)。Frontend UI Design Agents Collection，按 design system、组件、responsive、ARIA、CSS architecture、mobile-first 分类提供 Claude prompt。项目：[GitHub](https://github.com/mustafakendiguzel/claude-code-ui-agents)。

## 7. 滚动、吸顶、视差、滚动显现与页面转场（11 条）

- **@yupi996｜2026-10-07** — [原帖](https://x.com/yupi996/status/2107735426769551691)。给 AI 的六个术语：Scroll-triggered、Scroll-linked、Parallax、Sticky、Scroll Snap、Horizontal Scroll。项目：[Motion scroll docs](https://motion.dev/docs/react-scroll-animations)。
- **@CY160909｜2026-12-05** — [原帖](https://x.com/CY160909/status/2129082110518383009)。Scrolltide：滚动控制影片进度、多层视差与空间纵深、路径动画、纵向驱动横向画面、电影式镜头/文字动效，并在多进度截取桌面与移动画面验收。项目：[skill](https://github.com/scrolltide/ai-studio-skill)。
- **@awe0_io｜2026-11-25** — [原帖](https://x.com/awe0_io/status/2125518437959229762)。scroll-craft prompt：视频随滚动推进、固定区块与横向滚动、视差/景深、文字逐行出现、鼠标动画，并用真实案例和验证流程验收。项目：[GitHub](https://github.com/nateherkai/scroll-craft)。
- **@awe0_io｜2026-11-29** — [原帖](https://x.com/awe0_io/status/2126892475155648869)。Oil Motion：给产品图片和目标，做滚动拆解、鼠标跟随转头、进度条前后控制、手机倾斜改变朝向，并处理压缩和移动适配。项目：[GitHub](https://github.com/oil-oil/oil-motion)。
- **@vintcessun｜2026-12-04** — [原帖](https://x.com/vintcessun/status/2128741852253913385)。让 Claude 先跑通真实滚动项目源码再换品牌；用 Playwright 在桌面/移动端按滚动段落截图，检查场景不卡住。项目：[Scrolltide skill](https://github.com/scrolltide/ai-studio-skill)。
- **@LiuweijiaVip｜2026-11-10** — [原帖](https://x.com/LiuweijiaVip/status/2120113638535225571)。固定 Canvas 单一视口，用滚动驱动 12 步动画序列，3D 卡片透视倾斜翻转，转场用硬切和局部像素涂抹，并避免滚动劫持。
- **@shushant_l｜2026-08-10** — [原帖](https://x.com/shushant_l/status/2086753705203040316)。Lovable cinematic prompt：3500–4500px sticky stage、分层前中后景、滚动叙事、深度视差、指针响应；requestAnimationFrame/smoothstep、reduced motion，滚动控制平移/缩放/透明度/模糊/亮度/饱和度和横向卡片。项目：[Lovable](https://lovable.dev)。
- **@sairahul1｜2026-08-14** — [原帖](https://x.com/sairahul1/status/2088225023115047135)。Motion polish 指令：`Add scroll-reveal and hover states. Subtle. 200–300ms. Nothing bounces. Touch nothing else.` 另要求参考站截图只匹配 typography、spacing rhythm、motion，不复制布局。项目：[AI Builders](https://www.theaibuilders.co/)。
- **@SolhawkGo｜2026-12-08** — [原帖](https://x.com/SolhawkGo/status/2130224097334620443)。把“高级一点”改成明确术语：便当网格、玻璃拟态、弹簧动画、滚动显现；并列出视差、吸附、滚动驱动、粘性、横向、逐帧、滚动叙事等词。
- **@FinanceYF5｜2026-11-12** — [原帖](https://x.com/FinanceYF5/status/2120768373386612793)。整理动效 Skill 时专门推荐 GSAP Skills 处理 easing、timeline 和 scroll animation；需要随滚动或鼠标联动的动画则可参考 Oil Motion。项目：[GSAP Skills](https://github.com/greensock/gsap-skills)｜[Oil Motion](https://github.com/oil-oil/oil-motion)。
- **@xulijian1994｜2026-12-02** — [原帖](https://x.com/xulijian1994/status/2127956105028608168)。推荐一篇 Vibe Coding UI 动效教程，覆盖页面转场、卡片展开和列表重排，并称教程附有可直接交给 AI 的完整提示词。教程讨论：[原帖](https://x.com/ZacharyZhang/status/2127945353873768523)。

## 8. 菜单、Popover、Tooltip、Dialog、Accordion、Tabs（3 条）

- **@magicpatterns｜2026-01-30** — [原帖](https://x.com/magicpatterns/status/2017295357462421589)。MUI preset 可在 dashboard 的 presets 下拉中选择 Material UI 组件；同帖还支持 AI 生成期间排队、删除和调整后续 prompt。项目：[Magic Patterns](https://www.magicpatterns.com/)｜[MUI](https://mui.com/material-ui/)。
- **@nonzeroexitcode｜2026-11-27** — [原帖](https://x.com/nonzeroexitcode/status/2126410123187028461)。刻意给 agent 模糊指令，生成 20–30 个 “random menus using Krea’s design system” 变体，由 agent 判断 dropdown、selector 或 popover；坏模式重复出现时改 lint rule、agent instructions、variant 或 styling 后重测。项目：[Krea Agents](https://www.krea.ai/agents)。
- **@LimestoneHQ｜2026-12-06** — [原帖](https://x.com/LimestoneHQ/status/2129625428126322803)。Claude Code 审计 prompt：找出每个 button/input/card/modal/dropdown/table，实现逐项检查 default、hover、focus、active、disabled、loading、error、success、empty，优先标记缺 focus；先报告，批准后独立分支、截图和测试，Never push or merge。项目：[Limestone](https://limestonedigital.com/)｜[Foundation](https://thefoundation.limestonedigital.com/)。

## 9. 按钮、表单、加载/空/错误状态与反馈（2 条）

- **@gabriell_lab｜2026-10-15** — [原帖](https://x.com/gabriell_lab/status/2110711852787539974)。不要笼统写 loading：结构已知用 skeleton，可测量任务用 progress，即时操作用 optimistic feedback；加载状态是进度报告而不只是 spinner。
- **@WenBin8nk｜2026-06-13** — [原帖](https://x.com/WenBin8nk/status/2065735758011617551)。先不要改代码，读取 HTML 原型并输出 UI 还原规格：页面/组件清单、design tokens、布局/交互规格和风险；原型必须模拟按钮、弹窗、表单以及空/加载/错误状态。

## 10. 可直接复用的 UI 组件库、模板与项目资源（7 条）

- **@shadcn｜2025-12-12** — [原帖](https://x.com/shadcn/status/1999530406744293593)。shadcn/create 支持选择组件库、图标、基础色、主题和字体生成自定义 shadcn/ui，支持 Next.js、Vite、TanStack Start、v0。项目：[create](https://ui.shadcn.com/create)。
- **@Pluvio9yte｜2026-09-03** — [原帖](https://x.com/Pluvio9yte/status/2095483867079807239)。推荐带 prompt、开箱即用的前端模板/灵感站：Refero、Designmd、MotionSites、Designmd Supply；可复制完整复现 prompt 后二次改造成 SaaS 页面。项目：[Refero](https://styles.refero.design/)｜[Designmd](https://designmd.me/)｜[MotionSites](https://motionsites.ai/)｜[Supply](https://designmd.supply/)。
- **@YuriWang49｜2026-08-29** — [原帖](https://x.com/YuriWang49/status/2093634528749527251)。整理 UI UX Pro Max、Anthropic Frontend Design、Impeccable、Stitch Skills、UI Skills、Vercel Web Design Guidelines、Tailwind Design System；流程是先生成系统，再用指南验收响应式、键盘、无障碍、动画、性能和反馈。项目：[UI UX Pro Max](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill)｜[Frontend Design](https://github.com/anthropics/skills/blob/main/skills/frontend-design/SKILL.md)｜[Impeccable](https://github.com/pbakaus/impeccable)｜[Stitch skills](https://github.com/google-labs-code/stitch-skills)｜[UI skills](https://github.com/ibelick/ui-skills)｜[Vercel guidelines](https://github.com/vercel-labs/agent-skills/blob/main/skills/web-design-guidelines/SKILL.md)｜[Tailwind design system](https://github.com/wshobson/agents/blob/main/plugins/frontend-mobile-development/skills/tailwind-design-system/SKILL.md)。
- **@Xian0063｜2026-11-15** — [原帖](https://x.com/Xian0063/status/2121949352201760869)。21st.dev 浏览组件/模板/主题并复制 prompt 给 AI；页面打磨用 Impeccable，动效用 React Bits，交互用 Motion，另列 Remotion Skills 与 skills.sh。项目：[21st](https://21st.dev/)｜[Impeccable](https://impeccable.style/)｜[React Bits](https://reactbits.dev/)｜[Motion AI Kit](https://motion.dev/ai-kit)｜[skills.sh](https://www.skills.sh/)｜[Remotion](https://www.remotion.dev/)。
- **@lwssfxhj｜2026-12-01** — [原帖](https://x.com/lwssfxhj/status/2127685936209379641)。给 Claude Code/Codex/Antigravity 的 16 个项目清单，覆盖 UI UX Pro Max、Impeccable、Taste、Emilk skills、shadcn、Radix、Tailwind、Lucide、React Bits、Magic UI、Motion、Floating UI、Recharts、Playwright、Storybook、axe-core；流程是生成系统→复用组件→浏览器截图/组件状态/无障碍验收。项目链接均见原帖。
- **@0xshimei｜2026-12-04** — [原帖](https://x.com/0xshimei/status/2128691505363845135)。整理可喂给 AI 的设计规范、组件、动效和验收工具：UI UX Pro Max、Impeccable、Hallmark、Anthropic frontend-design、DESIGN.md、Playwright MCP、shadcn、Magic UI。项目：[UI UX Pro Max](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill)｜[Impeccable](https://github.com/pbakaus/impeccable)｜[Hallmark](https://github.com/Nutlope/hallmark)｜[Frontend Design](https://github.com/anthropics/skills/tree/main/skills/frontend-design)｜[DESIGN.md](https://github.com/google-labs-code/design.md)｜[shadcn](https://github.com/shadcn-ui/ui)｜[Magic UI](https://github.com/magicuidesign/magicui)。
- **@AYi_AInotes｜2026-11-02** — [原帖](https://x.com/AYi_AInotes/status/2117292799653482538)。DeepSeek Harness Creator Mode 示例：用 prompt 快速搭小游戏、画布/组件库/样式调优工作流和三维网络/注意力权重观察器。项目：[GitHub](https://github.com/deepseek-ai/deepseek-harness)。

## 11. 视觉精修：质感、层次、光影、模糊与材质（5 条）

- **@motion_conquest｜2026-09-25** — [原帖](https://x.com/motion_conquest/status/2103777971534495911)。把 Liquid Glass 当 lens 而不是 frosted plastic；边缘折射最强、1px 左上 specular rim、10–16% white tint、contact shadow；状态用 morph/pointer snap/droplet union，短 blur+scale 换内容；禁 neon glow、厚阴影、crossfade 和过度弹性；WebGL2/SDF、≤1px 色差、真实拖拽、32-beat map。
- **@jakevin｜2026-11-11** — [原帖](https://x.com/jakevin/status/2120416309859021185)。按钮用线性渐变表面、1px 描边、顶部/底部 inset 光影和接触/环境影；Liquid Glass 用 `blur(2px) saturate(180%) brightness(1.06)`、44px 边缘折射、±15% 色散、5×3 背景采样；已有组件库时不要新增组件，保持 API、props、accessibility。
- **@longhaiqwe123｜2026-10-03** — [原帖](https://x.com/longhaiqwe123/article/2106216781174251724)。先灰度建立间距、对比度、字重、尺寸层级，再以品牌色强化状态；组间距大于组内距；图片文字使用半透明深色蒙版、降对比/去色/Multiply 和无偏移模糊阴影；用强调色边框增加卡片层次。
- **@CarsonYangk8s｜2026-09-04** — [原帖](https://x.com/CarsonYangk8s/status/2095768840005439592)。三阶段工作流：随机字符串作唯一灵感源打破模板化；独立 Design Critic 只看截图指出构图/质感差距；最后用图像/视频模型、shader 或轻量 3D 补材质与深度，并删除廉价装饰。
- **@viktoroddy｜2026-03-16** — [原帖](https://x.com/viktoroddy/status/2033471317513777417)。整理 20 类 AI 动画网站 prompt，含 Liquid Glass & Micro-Interactions、token system、玻璃卡片材质/动画、视频背景景深、staggered text reveal 和 Framer Motion。项目：[MotionSites](https://motionsites.ai/)。

## 覆盖与规模

按主分类统计（跨主题原帖只在一个主分类计数；“另见”不重复计数）：Liquid Glass 18 条，AI UI 总提示 11 条，动画/微交互 10 条，滑动/手势 5 条，抽屉/导航 6 条，布局/排版 8 条，滚动/转场 11 条，覆盖层组件 3 条，表单与状态 2 条，组件资源 7 条，视觉精修 5 条；合计 **86 条去重原帖**。本汇总是在指定日期范围内，从公开可检索且能核实的 X 帖子中尽可能搜集并去重，**不保证枚举 X 全站全部帖子**；不可读取正文或无法确认日期的帖子不纳入。
