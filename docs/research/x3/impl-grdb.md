# x3 五资源核实、检索局限与动画天花板

作者：impl-grdb
语料：docs/research/x-corpus/X-合集-液态玻璃AI-UI.md（471 行）
范围：§一「如果只看 5 个」（第 10–21 行）+ §九「检索方法与局限」（第 453–471 行）+ 终极问题「动画还能优化到什么程度」。
方法：每个资源实际 curl 走 127.0.0.1:7890 打开；GitHub API 核实 star/license/最近提交；与当前 SwiftUI 实现逐项对照。只写文档，未改代码。

## 0. 结论

- 五个资源里，真正能改善我们产品的是 apple-design-skill（开发期评审）和 Motion Prompt（动效词汇）；Liquid Glass UI 与 Glisse 是 Web/React，不能直接用于 SwiftUI；designspells 只能当灵感库，无开源许可。
- §9 的局限很明确：单次最多 10 条、44 组关键词、494 条去重/132 条相关、t.co 未全展开、项目数字口径不一、Cozy UI 404、部分二手转述。它没有覆盖原生 SwiftUI/Metal 实现、性能、许可证、真机无障碍，也没有覆盖 Apple 官方文档与非 X 来源。
- 动画天花板不在「还能加多少效果」，而在帧预算 + 无障碍 + 原生兼容：我们的 Metal 真玻璃已经写出来，但默认关闭，因为两块常驻底部每帧多次纹理采样会导致滚动掉帧（MiniPlayerBar.swift:246；BottomDock.swift:922）。默认路径是零 GPU 的 dsGlass。
- 交互手感还能到 iOS 原生的约 85–90%；玻璃视觉默认约 65–70%，Metal 单面约 80–85%；要 100% 等于和 Apple 的 UIGlassEffect/ProMotion/系统材质对齐，在 iOS 17 目标上不现实，也不值得。

---

## 1. §一「只看 5 个」逐个核实

### 1.1 Liquid Glass UI（网页 React/WebGL2）

- 语料：第 14 行「React 19 + WebGL2 真折射，20+ 组件，shadcn CLI 拷贝源码，MIT，自带官方 AI Skill 与 llms-full.txt」。
- 实际打开：https://liquidglass.onemorethink.dev → HTTP 200，66,986 bytes；页面列出 Button、Action Button、Tabs、Badge、Slide to Confirm、Card、Slider、Switch、Checkbox、Select、Button Group、Dropdown Menu、Popover Menu、Search Input、Dialog、Accordion、Toast、Date、Reel、Sweep，共 20 个具名组件（站点文案 20+）。
- 仓库：github.com/bilalgursen/liquid-glass → 3,217 stars，MIT，最近提交 2026-12-09；无 npm 包，shadcn CLI 拷源码。
- AI 资料：https://liquidglass.onemorethink.dev/llms-full.txt → HTTP 200，290,938 bytes；规则第 1 条明确写 Never re-implement, port or simplify the engine or shader（不要移植/简化）。
- 能不能用：不能用于 SwiftUI 运行时。它是 React 19 + Tailwind v4 + WebGL2；组件把 DOM、UI SDK、three、shadcn 绑在一起。硬移植等于重写引擎，且官方规则禁止。只能作为视觉参考/设计语言，不能作为依赖。
- 判断：对产品低价值；对「玻璃应该长什么样」有参考价值，但我们已有 dsGlass + Metal shader，不需要它。
- 成本：0（不接）；如果只读文档做对照，0.5 人天。

### 1.2 Glisse（React + GLSL）

- 语料：第 15 行「反编译 macOS Metal 着色器用 GLSL 重写，23 组件 / 4 种玻璃风格，npm install glisse，2.4k Star」。
- 实际打开：https://glisse.kelvinzhang.com → HTTP 200；浏览器渲染后显示 1.0.2、2,431 stars、4 种预览风格（Ventura/Sonoma/iPadOS 26/Sky），滑杆 Size/Depth/Bend/Dispersion/Zoom/Frost。
- 仓库：github.com/0kzh/glisse → 2,431 stars，MIT，最近提交 2026-12-01；npm install glisse。
- 能不能用：不能直接用。React/GLSL，不是 SwiftUI；但它的参数模型（depth/bend/dispersion/zoom/frost）可以映射到我们的 Metal shader（LiquidGlass.swift 的 strength/dispersion/frost）。我们的 shader 已经有 SDF 折射、RGB 色散、Fresnel、5/9-tap 模糊；再抄一遍没有收益。
- 判断：中低价值。作为 shader 参数命名的参考可以，作为代码依赖不行。
- 成本：0；若把 depth/bend 映射到现有 shader，1 人天（但收益小）。

### 1.3 Motion Prompt（命名词典）

- 语料：第 16 行「动效/运镜/UI 组件/落地页/光影的命名词典（120→264 条），每条带动态示范 + 可复制 prompt，MIT」。
- 实际打开：https://showheyohtaki.github.io/motion-prompt → HTTP 200；页面标题「Motion Prompt｜AIに頼むための『名前』のライブラリ」，明确 MIT，npx skills add showheyohtaki/motion-prompt。
- 目录：api/v1/en/catalog.tsv 头部写 264 elements；11 个 pack × 24 = 264（artstyle、camera、camera2、diagram、lp、lp2、lp3、motion、motion2、photo、ui）。仓库 2,864 stars，MIT，最近提交 2026-11-25。
- 能不能用：能做开发期词汇表，不能做运行时。264 条是 prompt + 视频示范，不是 SwiftUI 代码；和我们的 DS.Motion 不是一回事。可以从中挑 20–30 条与听书相关的（play/pause、download、queue、sheet、tab、undo、bookmark、search），映射到现有弹簧/曲线。
- 判断：中价值。它能减少「动画说不清」的沟通成本，但不能直接改善用户体验；真正改善要靠映射后的实现。
- 成本：1 人天选词 + 0.5 人天写 docs/motion-vocabulary.md；不写运行时。

### 1.4 apple-design-skill（123 页 HIG 做成 Skill）

- 语料：第 17 行「123 页 HIG 做成 Skill，npx skills add dickwu/apple-design-skill，支持 Flutter / RN / Electron / Tauri」。
- 实际打开：github.com/dickwu/apple-design-skill → HTTP 200；README 写明支持 SwiftUI、UIKit、AppKit，以及 Flutter/RN/Tauri/Electron；不是 Apple 官方，是独立项目。
- 仓库：7,375 stars，MIT（skill/curated notes 是 MIT；references/hig 里的 Apple guideline 文本版权归 Apple，MIT 不适用），最近提交 2026-12-09。
- 内容：references/hig 共 124 个文件 = 123 页 HIG + 1 个 curated liquid-glass.md；覆盖 accessibility、motion、materials、liquid-glass、typography、undo-and-redo、focus-and-selection、tab-bars、sheets、searching、loading、feedback 等。还有 code-audit 模式，能查 Apple Pay 按钮、Liquid Glass 误用、iPhone Duo 固定宽度。
- 能不能用：开发期能用，运行时不能用。它是 Markdown + 脚本，不是 App 依赖；装到 agent（Claude Code/Codex/Cursor）后，让 agent 按 HIG 审我们的 SwiftUI 页面/代码。它能直接抓我们已知的问题：Dynamic Type 不缩放、对比度、focus、Liquid Glass 用在内容层。
- 判断：五者中对我们最有价值。不是产品功能，但能以极低成本提高设计/无障碍质量；尤其适合我们这种没有本地 Swift 编译器、需要靠源码审查的项目。
- 成本：安装 0.1 人天；跑一轮首页/播放/下载/搜索审查 1–2 人天；修复另算。
- 注意：HIG 文本不能整段再分发；装到内部 agent 可以，别把 references/hig 原样打进 App 或公开仓库。

### 1.5 designspells（真实 App 微动效参考库）

- 语料：第 18 行「200～356 个真实 App 的微动效，适合先挑效果、再让 AI 复刻」。
- 实际打开：https://designspells.com 直连 curl 返回 HTTP 429 Vercel Security Checkpoint；用本地 headless 浏览器打开成功，页面有 356 条（编号 356 起），标签 Mobile/Desktop/Interaction/Easter Egg/Skeuomorphic/Apple/Animation/404/Motion/Transition/3D 等，每条是真实 App 的录屏 + 缩略图。
- 内容示例：Shopify 的滑板小游戏、Resend 实时邮件仪表盘、Dia 的滑动查看标签历史、Google 搜索彩蛋、Instagram Super Like、One Year 日期高亮变搜索框。
- 许可：没有发现开源许可证或代码仓库；页面是录屏索引，视频/缩略图版权归原 App/站点。不能把素材打进产品，也不能直接复制交互代码（也没有代码）。
- 能不能用：只能做人工参考/评审。适合挑 5–10 个与听书相关的模式（播放/暂停、下载完成、队列滑动、书签、空态、搜索），用文字描述后自己实现；不能让 AI「复刻」视频。
- 判断：中低价值。比 Motion Prompt 更接近真实产品，但无许可、无代码、无参数；我们已有大量原生交互，缺的是取舍，不是更多参考。
- 成本：1 人天挑 10 个模式并写评审结论；不接代码。

### 1.6 五资源结论表

| 资源 | 存在性 | License | 能否用于 SwiftUI | 对我们的价值 | 成本 |
|---|---|---|---|---|---|
| Liquid Glass UI | HTTP 200；20 组件 | MIT（仓库） | 否，React/WebGL2；官方禁止移植 | 低（视觉参考） | 0 |
| Glisse | HTTP 200；1.0.2 | MIT | 否，React/GLSL | 中低（shader 参数参考） | 0–1 人天 |
| Motion Prompt | HTTP 200；264 条 | MIT | 否（词汇/prompt，不是代码） | 中（动效词汇） | 1.5 人天 |
| apple-design-skill | GitHub 200；124 文件 | MIT（HIG 文本归 Apple） | 是（开发期 agent 评审） | 高 | 0.1 + 1–2 人天 |
| designspells | 浏览器可开；356 条 | 未发现开源许可 | 否（录屏参考） | 中低（灵感） | 1 人天 |

---

## 2. §九 检索方法与局限：作者自己划的边界

语料第 453–471 行逐条：

1. 单次最多 10 条（第 455 行）：xsearch 的 --limit 30 实际最多返回 10 条，靠 5 个窄时间窗 + 44 组关键词堆覆盖。热门词（"liquid glass" UI）在两个月的窗口里中段帖子无法穷尽。
2. t.co 未全展开（第 464 行）：只解析了十余条关键短链；Liquid Glass Carousel 与 Dinggao 的最终地址仍需点原帖确认。
3. 数字口径不一（第 465 行）：同项目 Star 数、组件数 20/21、Motion Prompt 120/192/240/264 都出现过；按发布时间递增算正常，但不能拿单一数字当事实。
4. Cozy UI 404（第 466 行）：演示链接已失效，标注了。
5. 二手转述（第 467 行）：@grok 自动回答、@AlternativeTo 新闻搬运等，已与一手帖交叉核对后采用。

采集量：494 条唯一帖子，132 条直接相关（第 461 行）；44 组关键词（第 457–460 行）。它不是「全网穷尽」，是「一年内可检索样本」。

### 2.1 它明确没覆盖什么

- 原生 SwiftUI/UIKit/Metal 实现：关键词里有 "liquid glass" SwiftUI，但产出几乎全是 Web/React；没有 SwiftUI 代码、没有 Metal shader 性能数据。
- 性能与真机：没有帧率、GPU、内存、发热、ProMotion 数据；没有滚动掉帧的测量。
- 许可证核实：只标了 MIT 的项目；没有逐个核实所有项目/素材的许可；designspells 这类站点没有开源许可。
- 无障碍：没有 Dynamic Type、VoiceOver、对比度、reduce motion 的实测；Apple skill 覆盖 HIG 规则，但不是实测。
- 非 X 来源：没有 Apple 官方文档、GitHub 代码搜索、App Store 榜单、Reddit/论坛、中文社区；也没有 App 内部实现。
- 视频内容：只读帖文，不逐帧看视频；designspells 的录屏只能人工看。
- 长尾/私域：没有私密账号、DM、未公开项目；没有 2025-12-10 之前的帖子。
- 平台差异：没有 Android、Web 与 iOS 的同一效果对比。

### 2.2 对我们意味着什么

- 这份语料适合「发现项目 + 学词汇 + 找参考」，不适合当实现规范。任何「某项目这样做」的结论，都要回到仓库源码/Apple 文档/真机验证。
- 我们还要另外找：
  - 原生实现：Apple HIG + apple-design-skill（规则）、SwiftUI 文档（API）、我们自己的 Instruments（性能）。
  - 性能：真机 60/120fps、滚动帧时间、GPU 采样成本；这份语料没有。
  - 许可：GitHub API/仓库 LICENSE；designspells 只能参考，不能复制。
  - 无障碍：Dynamic Type/对比度/VoiceOver 真机测试；语料没有。
- 结论：继续用这份语料做「灵感/词汇/项目发现」，但不要用它替代 Apple 文档、源码审查和真机测量；尤其是动画，最终裁决是帧时间和用户手感，不是帖子里的参数。

---

## 3. 终极问题：我们的动画还能优化到什么程度？天花板在哪？

### 3.1 当前家底（源码实测）

- 令牌：DS.Motion 80 处引用；51 处 adaptive；34 处 withAnimation；0 处裸 withAnimation；0 处令牌外 .spring/.ease。
- 弹簧：snappy 0.28/0.90；smooth 0.42/0.86；capsuleLead 0.30/0.751（过冲 2.84%）；depthIn 0.52/0.88；reduced = 150ms easeInOut。
- 曲线：cubic-bezier(0.22,1,0.36,1)，300/500ms 两档（DesignTokens.swift:264–283）。
- 交互：7 处 matchedGeometryEffect、4 处 symbolEffect、5 处 contentTransition、1 处 scrollTransition、7 处 TimelineView、11 处 layerEffect 引用。
- 真玻璃：Metal shader（LiquidGlass.metal，6KB）+ iOS 26 原生 UIGlassEffect 路径 + iOS 17 Metal 路径 + 材质降级；只在 MiniPlayerBar:254 与 BottomDock:932 两处。
- 性能事实：真玻璃默认关闭（SettingsView.swift:23 ting.glass.experimental.v1=false；MiniPlayerBar.swift:246；BottomDock.swift:922 注释「用户反馈非常卡」）。默认走零 GPU 的 dsGlass。

### 3.2 已经到位的

1. 手感语言：5 组弹簧 + 2 档曲线 + 150ms 减弱动态降级；有明确过冲上限 3%，不是随手调。
2. 连续性：DSCrossfade（HomeSections:37）、RankCrossfade（RankListView:378）、FLIP 共享元素（7 处）、播放队列滑动、dock 透镜。
3. 材质：dsGlass 统一入口；真玻璃 shader 已有 SDF 折射/色散/Fresnel/模糊；iOS 26 原生路径；降低透明度/提高对比度降级。
4. 触觉/符号：sensoryFeedback、symbolEffect、contentTransition 已上；不是从零开始。
5. 无障碍：reduce motion 150ms、reduce transparency 实心底、动态字号（尽管不缩放）有分支。

### 3.3 还能做的（按 ROI 排序）

| # | 事项 | 具体做法 | 成本 | 收益 | 风险 |
|---|---|---|---|---|---|
| 1 | 条件启用真玻璃 | 只在滚动停止/单面（mini bar 或 dock 二选一）时开 Metal shader；滚动时回 dsGlass；用 CADisplayLink/scroll phase 控制 | 2–3 人天 | 高（视觉） | 帧时间需 ≤16.67ms；否则回退 |
| 2 | 手势速度连续性 | PlayQueue 已用 velSpring（0.30/0.751 风格）；把 predictedEndTranslation 用到 dock 拖动/滚动边缘；上限 3.0 归一化速度 | 1–2 人天 | 高（手感） | 过冲 >3% 会显轻浮 |
| 3 | 动效词汇 + CI | 从 Motion Prompt 264 条选 20 条映射到 5 个令牌；CI 禁止新裸 withAnimation/令牌外曲线 | 1 人天 | 中（一致性） | 过度文档化 |
| 4 | 滚动联动 | iOS 17 scrollTransition 给封面 0.96–1.0 缩放/±8pt 位移；只给首页 rail，不给列表 | 1–2 人天 | 中（层次） | 滚动掉帧；低端机降级 |
| 5 | 播放键形变 | phaseAnimator/keyframeAnimator 做 play↔pause 形变（当前 0 处）；0.28s snappy | 1–2 人天 | 中（细节） | 与 symbolEffect 重复 |
| 6 | 下载/书签符号 | symbolEffect(.bounce/.variableColor) 给下载完成、书签添加；1 次 0.3s | 0.5–1 人天 | 低中 | 滥用会吵 |

### 3.4 做不了的（说清原因）

- 全屏/所有控件真折射：WebGL2 的 44px 边缘折射、5×3 背景采样、±15% 色散，在 SwiftUI Material 没有 API；只能用 Metal layerEffect，每帧多次纹理采样。我们已在两块常驻底部遇到「非常卡」，全屏会直接崩帧。不是不会写，是帧预算不允许。
- 120fps 保证：只有 ProMotion 设备有 120Hz；iOS 17 的 SwiftUI 动画不保证 120fps；非 ProMotion 最高 60。要 120 得用 CADisplayLink/Metal，且功耗高。
- iOS 17–25 的原生 UIGlassEffect：UIGlassEffect 是 iOS 26 的；我们 target iOS 17，只能走 Metal 或材质。
- 直接移植 React/GLSL 组件：Liquid Glass UI 官方规则明确禁止 port/simplify；Glisse 是 GLSL/React，套不进 SwiftUI。
- Motion Prompt 的 264 个效果全上：大多数是视频/网页/运镜，不是 App 交互；全上等于噪音。20 个相关效果足够覆盖 80% 感知。
- designspells 的「复刻」：没有代码/许可，只有录屏；不同 App 的交互语义不能直接搬到听书。
- HIG 全自动合规：apple-design-skill 是文本 skill，需要 agent 读+审；不是运行时检查器。

### 3.5 天花板估计

- 交互手感：当前约 75–80% iOS 原生；做完手势速度/中断/条件玻璃，约 85–90%；要 95% 得写 UIKit 自定义转场/交互控制器。100% 不必要。
- 玻璃视觉：默认 dsGlass 约 65–70% 的 Apple Liquid Glass；Metal 单面约 80–85%；全屏 100% 在 60fps 下不现实。
- 动效丰富度：264 条里与听书相关的约 20–25 条；做完约 80% 的感知提升；剩下 240 条是视频/网页/运镜，不是我们的战场。
- 真正的天花板不是效果数量，是：16.67ms 帧预算、iOS 17 兼容、reduce motion/transparency、电池/发热、维护成本。

---

## 4. 行动建议（Top 5）

1. 装 apple-design-skill，先审 4 个页面：首页/播放/下载/搜索；用它的 accessibility/motion/liquid-glass 参考抓 Dynamic Type、对比度、focus、玻璃误用。0.1 人天安装 + 1–2 人天审查；五资源里 ROI 最高。
2. Motion Prompt 选 20 条写进 docs/motion-vocabulary.md：别接运行时；把 play/pause、download、queue、sheet、tab、undo、bookmark、search 映射到现有 5 个弹簧/2 条曲线。1.5 人天。
3. 条件启用 Metal 真玻璃：只在滚动停止/单面开，滚动回 dsGlass；用帧时间做开关。2–3 人天；当前默认关闭是正确决定，先测再开。
4. designspells 挑 10 个原生模式做评审：只写「我们该不该学/怎么实现」，不复制素材/代码；1 人天。
5. 把手势速度连续性从队列扩展到 dock：PlayQueue 已有 velSpring，dock 还是固定回弹；1–2 人天，手感提升明显。

不做：Liquid Glass UI/Glisse 接入、全屏真玻璃、264 条全上、120fps 硬追。

## 5. 引用

- 语料 §一：X-合集-液态玻璃AI-UI.md:10–21（Liquid Glass UI 14；Glisse 15；Motion Prompt 16；apple-design-skill 17；designspells 18）。
- 语料 §九：X-合集-液态玻璃AI-UI.md:453–471（10 条限制 455；44 关键词 457–460；494/132 461；五条局限 462–467）。
- 资源实测：liquidglass.onemorethink.dev HTTP 200；glisse.kelvinzhang.com HTTP 200；showheyohtaki.github.io/motion-prompt HTTP 200；designspells.com 直连 429/Vercel，本地浏览器可开；github.com/dickwu/apple-design-skill HTTP 200。
- GitHub API：liquid-glass 3,217 stars/MIT/2026-12-09；glisse 2,431/MIT/2026-12-01；motion-prompt 2,864/MIT/2026-11-25；apple-design-skill 7,375/MIT/2026-12-09。
- 当前实现：DesignTokens.swift:232–300（Motion）；LiquidGlass.swift:31/107/147；MiniPlayerBar.swift:246–254；BottomDock.swift:922–934；SettingsView.swift:23；HomeSections.swift:37；RankListView.swift:378。
