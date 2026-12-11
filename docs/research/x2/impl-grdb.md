# x2 补漏与验证：状态设计、玻璃数值、本地意图找书

作者：impl-grdb
快照：2026-12-10 04:30，工作树当前状态。
范围：补齐 X 语料 §9（2 条）与 §11（5 条）；验证 research-glass 的投影 2:1 与玻璃 tint 0.16；验证「本地意图找书」可行性。
说明：只写文档，未改代码。

## 0. 结论摘要

- §9 两条是「状态设计」：loading 要分 skeleton / progress / optimistic；先写状态清单再写代码。我们已有 skeleton、下载 progress、本地即时写入，但缺统一状态清单和错误/空态矩阵，成本约 2–3 人天。
- §11 五条是「视觉精修」：镜头感、10–16% white tint、1px 左上高光、0 10 30 12% 投影、灰度层级、封面文字压暗、设计 critic 流程。我们已有玻璃基础，但主渲染路径的 tint 仍是 0.22，不是 0.16（见 §4），这是本轮最重要的落地缺口。
- 投影 2:1 成立：CSS blur radius = 2×标准差的规范定义 + 跨平台实测「Apple shadowRadius = CSS blur/2」；当前 0.12/r15/y10 与 CSS 0 10px 30px 12% 对齐。Apple 文档本身不定义 sigma，2:1 是换算约定，不是 API 保证。
- 0.16 白色 tint 只是「浅色 + 顶部渐变」的上限值，不是所有底色通用；深色模式用 0.10，彩色/亮封面需要压暗或换文字色。同一个 0.16 在 #808080 上会把白字对比度压到 3.03:1（低于 4.5）。
- 本地意图找书可行：TagStore 有 2089 本、11 个字段、663 个唯一标签；FTS5 在 GRDB 已启用，但 2089 条不需要 FTS5，直接内存索引即可。15 条手工口语查询原型：严格 Top1 命中 12/15（80%），任意 Top3 命中 14/15（93%）；不接 LLM、不联网，3–5 人天可做 MVP。

---

## 1. 语料 §9：按钮、表单、加载/空/错误状态（2 条）

### 1.1 @gabriell_lab｜2110711852787539974：loading 不是 spinner，是进度报告

语料原意（X-帖子汇总.md:120）：不要笼统写 loading；结构已知用 skeleton，可测量任务用 progress，即时操作用 optimistic feedback。

我们现在的实现：
- skeleton：BrowseView 的 sourceSkeleton / tileSkeleton；AlbumView 首屏骨架；HomeSections 分区骨架（DSCrossfade.skeleton 0.24s + 0.10 延迟）。
- progress：DownloadView 进度条 + 百分比；Player 缓冲 ProgressView。
- optimistic：收藏/取消收藏写 LocalStore 立即生效；加入播放队列立即插入；下载队列立即显示 waiting。
- 缺口：没有「哪个动作该用哪种 loading」的统一规则；部分错误/空态只有 spinner 或一行文字；操作失败后的回滚不统一。

落地规格：
- 写一份 12 个动作的映射表：搜索（skeleton 0.24s/0.18s 交叉）、详情首屏（skeleton 0.18s 淡出/0.24s+0.10 淡入）、下载（progress + 剩余秒数）、收藏（optimistic + 失败 0.5s 回滚 + 一句 toast）、加入队列（optimistic + 5s 撤销）等。
- 规则：结构已知 → skeleton；有 total/bytes → progress；用户动作立即改变本地状态 → optimistic；失败必须有回滚路径（收藏回滚、队列移除）。
- 降级：Reduce Motion 时全部 150ms 淡变；大字号下 skeleton 高度随行高。
- 验收：每个异步动作至少三个状态（loading / success / error），用 XCUITest 断点检查；抽 10 个动作。
- 成本：1 人天审计 + 0.5–1 人天补回滚，合计 1.5–2 人天。

### 1.2 @WenBin8nk｜2065735758011617551：先写状态清单，再写代码

语料原意（X-帖子汇总.md:121）：先不改代码，读取原型并输出页面/组件清单、design tokens、布局/交互规格与风险；原型必须模拟按钮、弹窗、表单以及空/加载/错误状态。同类 @LimestoneHQ 2129625428126322803 要求逐项检查 default/hover/focus/active/disabled/loading/error/success/empty，优先标记缺 focus。

我们的现状：
- 已有 DesignTokens 和许多页面级空态（ContentUnavailableView 6 处、ProgressView 27 处）；但没有一份「每个页面 × 9 状态」的清单。
- 错误态覆盖不均：HomeView 有 refreshBanner；AlbumView 有具体 errorText；部分列表只有「加载失败」或空白。
- 没有自动化状态截图；改版靠人工看。

落地规格：
- 新增 docs/UI-STATES.md：每个主页面（首页/分类/书架/专辑/播放/下载/设置/搜索）列 9 状态：default、loading、empty、error、success、disabled、focus、offline、reduced-motion；每格写预期文案和可点击动作。
- 用 XCUITest/Preview 生成 8 张状态快照（每页至少 loading/empty/error 三张），CI 只比对关键区域，不追求像素全等。
- 优先修：focus 态（当前 0 个 .focusable）、错误文案（不要「未知错误」）、空态按钮。
- 成本：清单 1 人天 + 快照 1 人天，共 2 人天。

---

## 2. 语料 §11：视觉精修（5 条）

### 2.1 @motion_conquest｜2103777971534495911：Liquid Glass 是 lens，不是 frosted plastic

语料原句（X-帖子汇总.md:135）：边缘折射最强；1px 左上 specular rim；10–16% white tint；soft contact shadow 0 10 30 at 12% black；状态用 morph/pointer snap/droplet union；短 blur+scale 换内容；禁 neon glow、厚阴影、crossfade、过度弹性；WebGL2/SDF、≤1px 色差、真实拖拽、32-beat map。

我们的现状：
- DS.Glass 有材质、edge、specular、fill、双层阴影；specular 是顶部居中水平胶囊（DesignTokens.swift:425–444），不是左上起；edge 上亮下暗，没有右下反高光。
- tint：fill(material:) 已改 0.16/0.10，但 dsGlass 实际用的 scheme 版本仍是 0.22（见 §4）。
- 没有 SDF/折射/色差；SwiftUI 原生 Material 无法做 44px 透镜；实验 liquidGlass 有 Metal layerEffect，但不是默认。
- 投影已是 0.12/r15/y10（见 §3）。

落地规格：
- specular 改左上：1pt 线性渐变白 0.50→0.05（高对比 0.65→0.08），保留 specularInset(r*0.6，超大圆角夹 8pt）。
- 新增右下反高光：同形状 1pt 描边，白 0.18（主高光的 36%），rotationEffect(180°)，只给 L2 容器，不给列表行。
- tint 统一走 §4 的矩阵；禁止 neon/厚阴影/crossfade；内容切换用 0.18s 淡出 + 0.24s+0.10 淡入（现有 DSCrossfade）。
- 原生 SwiftUI 能做到的上限：左上高光 + 反高光 + tint + 阴影；44px 折射/SDF/色差需要 Metal，不在本轮。
- 成本：1–2 人天（令牌 + 全部 dsGlass 自动生效）。

### 2.2 @jakevin｜2120416309859021185：玻璃的数值配方

语料原句（X-帖子汇总.md:136）：按钮线性渐变、1px 描边、顶部/底部 inset 光影、接触/环境影；Liquid Glass 用 blur(2px) saturate(180%) brightness(1.06)、44px 边缘折射、±15% 色散、5×3 背景采样；不要新增组件，保持 API/props/accessibility。

判断：
- 可抄：1px 描边、inset 光影、双层阴影、10–16% tint、不新增组件保持 API。
- 不可直接抄：blur(2px)/saturate/brightness 是 Web CSS 管线；SwiftUI ultraThinMaterial 不能参数化成 exact blur/saturate；44px 折射和 5×3 采样需要 Metal shader（实验玻璃才有）。
- 我们已有 1px edge、specular、shadow；缺 saturation/brightness 调整和色散；不要为了数值硬造假参数。

落地规格：
- 保持 dsGlass API 不变（dsGlass(material:radius:tint:)）；只改内部 token。
- 在实验玻璃（Metal）里加 saturation 1.8、brightness 1.06、色散 ≤1px；默认玻璃不做。
- 成本：0.5 人天（默认路径）；实验路径 1–2 人天。

### 2.3 @longhaiqwe123｜2106216781174251724：灰度层级、封面文字、强调色边界

语料原意（X-帖子汇总.md:137）：先灰度建立间距/对比/字重/尺寸层级，再用品牌色强化状态；组间距大于组内；图片文字用半透明深色蒙版、降对比/去色/Multiply 和无偏移模糊阴影；强调色边框增加卡片层次。

我们的现状：
- DS.Space 有 8 级栅格；DS.Font 7 档；Palette 有强调色；封面文字用 scrim 0.55（DesignTokens.swift:148），但没有「灰度预览」验收；部分封面文字对比度未测。
- contentShadow 0.30/r24/y12 在 AlbumView/PlayerView 使用；语料建议无偏移模糊阴影，方向不完全一致。

落地规格：
- 灰度验收：对首页/专辑/播放页截图去色，检查层级（标题 > 副标题 > 元信息）是否仍可辨；不通过则调整字重/对比，不靠颜色。
- 封面文字：统一 0.55 黑 scrim（已有）；若封面平均亮度 >0.6，scrim 提到 0.62–0.70，或改深色文字；对比度目标 4.5:1。
- 强调色边界：只用于选中/当前状态，1.5pt；不要给所有卡片加彩边。
- 成本：1–2 人天（截图审计 + scrim 条件）。

### 2.4 @CarsonYangk8s｜2095768840005439592：设计 critic 流程

语料原意（X-帖子汇总.md:138）：随机字符串作唯一灵感源打破模板化；独立 Design Critic 只看截图指出构图/质感差距；用图像/视频/Shader/轻量 3D 补材质和深度；删除廉价装饰。

判断：这不是 App 功能，是设计评审流程；可映射为我们的「截图 review + 删除装饰」制度。当前项目有大量注释/规范，但没有独立截图 critic。
落地规格：每次 UI 改版生成 3 张关键截图（默认/大字号/深色），由非实现者只看截图列 3 个差距；禁止用「再加一层光」解决；删除无功能装饰（例如无意义的渐变/阴影）。成本 0.5 人天/次。

### 2.5 @viktoroddy｜2033471317513777417：20 类 AI 动画 prompt

语料原意（X-帖子汇总.md:139）：整理 20 类 AI 动画网站 prompt，含 Liquid Glass & Micro-Interactions、token system、玻璃卡片材质/动画、视频背景景深、staggered text reveal、Framer Motion。

判断：这是「给 AI 的动效词汇表」，不是产品功能；可作为内部 motion vocabulary。我们已有 DS.Motion 5 组弹簧 + DSCrossfade/RankCrossfade，不需要再引 Framer。
落地规格：新增 docs/motion-vocabulary.md，把 20 类映射到 DS.Motion（例如 micro-interactions→snappy 0.28/0.9；drawer→smooth 0.42/0.86；stagger→0.06s 递增）；只作文档，不写代码。成本 0.5 人天。

---

## 3. 验证 A：SwiftUI shadow radius 与 CSS blur-radius 的 2:1

结论：2:1 作为设计交付换算是成立的；Apple 文档没有定义 sigma，所以它不是 API 合同，而是跨平台实测约定。

依据：
1. CSS Backgrounds 规范：box-shadow 的 blur radius 是标准差的 2 倍（W3C fxtf 讨论明确写「blur radius is twice the standard deviation」；CSS 规范 §shadow-blur）。
2. Microsoft apple-ux-guide 的跨平台实测对比：Apple 平台 shadowRadius 要对齐 Web/Figma 的 blur，需除以 2；原文 "divide the blur by 2"，并给出截图对比。
3. Apple Core Graphics 文档只写 blur 是 "a non-negative number specifying the amount of blur"，没有 sigma 公式；所以不能引用 Apple 文档证明 2:1，只能用规范 + 实测。
链接：CSS 讨论 https://lists.w3.org/Archives/Public/public-fxtf-archive/2017May/0121.html ；跨平台实测 https://microsoft.github.io/apple-ux-guide/Shadows.html ；Apple 文档 https://developer.apple.com/documentation/coregraphics/cgcontext/setshadow(offset:blur:) 。

换算：
- CSS: box-shadow 0 10px 30px rgba(0,0,0,0.12)
- SwiftUI: color black .12, radius 30/2=15, y 10。
- 当前 DesignTokens.shadow() = 0.12 / radius 15 / y 10，对齐。
- contact 阴影 0.06/r2/y1 是额外层，语料只给了一层 0 10 30 12%；保留可以，但应标注为「自定义接触层」，不要声称来自同一条规范。research-glass 建议 contact 0.08，当前 0.06 略轻 2 个点；不影响主投影。

如何进一步验证（如果要做像素级）：
- 用同一 64×64 圆角矩形，Web CSS 0 10 30 12% 与 SwiftUI .shadow(radius:15,y:10) 各渲染 3x 截图；用 ImageMagick 取垂直中线的 alpha 曲线，比较 50% 边缘位置与 10% 尾巴；偏差 >1pt 才需调。
- 不能只比较「看起来差不多」；用像素曲线。

如果 2:1 不成立的替代：没有可靠来源支持 1:1；若实测发现 SwiftUI 更糊，按实测曲线拟合（例如 radius = CSS blur × 0.45–0.55），但这是补偿，不是规范。当前 15 是正确起点。

---

## 4. 验证 B：玻璃白 tint 0.16 的来源与适用性

### 4.1 来源

- @motion_conquest 2103777971534495911：Light frosting and 10-16% white tint（X-帖子汇总.md:135）。
- @jakevin 2120416309859021185：blur(2px) saturate(180%) brightness(1.06)、44px 折射、±15% 色散、5×3 采样（X-帖子汇总.md:136）。
- 这是一位设计师的视觉配方，不是跨底色测量；10–16% 是「浅色 frost + 顶部高光」的范围，不是所有模式/所有封面的通用值。

### 4.2 当前代码：改动只生效了一半

- DS.Glass.fill(material:)：浅色 0.16、深色 0.10（DesignTokens.swift:353–369）。
- 但 DSGlassModifier 实际调用 DS.Glass.fill(material:scheme:contrast:)（DesignTokens.swift:589）；该函数仍然 top = dark ? 0.10 : 0.22（DesignTokens.swift:378–389）。
- 因此 15 个实际 dsGlass 调用点（grep 16 处含 1 条注释）仍是浅色 0.22；只有 BrowseView 3 处直接 DS.Glass.fill(material:) 是 0.16。Lead 的 0.16 改动没有覆盖主路径。这是本轮最该修的 1 行。

修复（未改代码，仅规格）：
    let top: Double = high ? (dark ? 0.06 : 0.10) : (dark ? 0.10 : 0.16)
    let mid: Double = high ? (dark ? 0.01 : 0.02) : (dark ? 0.02 : 0.04)

### 4.3 0.16 在不同底色上的效果（按 sRGB alpha 合成计算）

白 tint 叠在背景上的结果（alpha 0.16，白色文字/黑色文字对比）：

| 背景 | 合成后亮度 | 白字对比 | 黑字对比 |
|---|---:|---:|---:|
| 黑 #000 | 0.022 | 14.55:1 | 1.44:1 |
| 中灰 #808080 | 0.296 | 3.03:1 | 6.92:1 |
| 白 #FFF | 1.000 | 1.00:1 | 21.00:1 |
| 红 #C82828 | 0.189 | 4.38:1 | 4.79:1 |
| 深封面 #281E3C | 0.061 | 9.45:1 | 2.22:1 |
| 亮封面 #E6DCC8 | 0.765 | 1.29:1 | 16.30:1 |

解释：
- 浅色模式 + 深色文字：0.16 提高背景亮度，黑字对比更好（6.9–21:1），所以 0.16 在浅色 chrome 上合理。
- 深色模式 + 白色文字：0.10 更安全；0.16 在 #808080 上白字只有 3.03:1，低于 4.5。深色模式固定 0.10 是对的。
- 亮封面：白 tint 几乎不可见，白字 1.29:1 不可读；必须加黑色 scrim 或改深色文字。
- 暗封面：白字 9.45:1 安全；0.16 反而有助于边缘。
- 彩色中灰：白字 4.38:1 擦线，黑字 4.79:1 更稳。

### 4.4 建议矩阵（不是一个 0.16 通用）

| 场景 | 顶部白 tint | 中部 | 额外 |
|---|---:|---:|---|
| 浅色模式、系统底色/浅灰 | 0.14–0.16 | 0.04 | 文字深色 |
| 深色模式、系统底色/深灰 | 0.08–0.10 | 0.02 | 文字白色 |
| 提高对比度 | 浅 0.10 / 深 0.06 | 0.02/0.01 | 描边更硬 |
| 封面平均亮度 >0.60（亮封面） | 0.06–0.08 | 0.02 | 黑 scrim 0.30–0.45，或深色文字 |
| 封面亮度 0.20–0.60（中间调） | 0.10 | 0.03 | 黑 scrim 0.15–0.25 |
| 封面亮度 <0.20（暗封面） | 0.12–0.16 | 0.04 | 白字，边缘高光 |

- 采样：只采样玻璃后方顶部 30% 区域的平均亮度，不要整张封面；一次/专辑，不在每帧算。
- 文字对比：白字要求背景相对亮度 ≤0.18（4.5:1）；中间调用深色字或压暗。
- 结论：0.16 不是「所有底色都对」；它是浅色 chrome 的上限，深色/彩色封面必须走矩阵。

---

## 5. 验证 C：本地意图找书可行性

### 5.1 数据

- TagStore 2089 本（BooksTagged.json，853KB）：字段 id、title、author、cover、plays、tracks、cat、tags、hook、mood、audience。
- 663 个唯一标签；mood 分布：悬 823、爽 743、静 348、暖 175；2089 本都有 hook。
- 标签头部：历史 639、悬疑 463、权谋 242、经典 236、战争 144、国学 121、文化 119、惊悚 114、热血 111、逆袭 109。
- audience 很长尾：大量「喜欢 X 的听众」、「X 爱好者」；不能直接当精确标签，要做归一化。

### 5.2 GRDB 与 FTS5

- GRDB Package.swift:16 定义 SQLITE_ENABLE_FTS5；本机 sqlite3 compile_options 包含 ENABLE_FTS5；iOS 系统 SQLite 从 iOS 8 起带 FTS5（需真机确认 iOS 17 的 trigram 扩展）。
- 当前 LibraryDB 只有 v1/v2/v3 三条迁移，没有 FTS 表；加 FTS5 需要新增 v4 迁移：CREATE VIRTUAL TABLE，不改现有表；可选触发器同步。
- 2089 条数据不需要 FTS5：全量扫描 + 标签匹配 <5ms，内存约 2MB；FTS5 只在扩到 41 万本时才有意义。中文 FTS5 默认 unicode61 不分词，要用 trigram tokenizer（SQLite 3.34+）；或者自己按 2–4 字切词。

### 5.3 口语查询准确率原型（不接 LLM）

用 15 条手工口语查询，做法：查询词 + 20 组同义词 → 标签/情绪/受众/标题/hook 加权（tag 3、mood 2、audience 2、title/hook 1）→ 按播放量 tie-break。
结果：
- 严格 Top1（首选结果必须含主意图标签）：12/15 = 80%。
- 任意 Top3 命中至少一个期望标签：14/15 = 93%。
- 未命中：找本轻松的职场小说（首条是御兽/搞笑/都市，不是职场）；睡前听的安静故事（首条悬疑）；女性向古言（首条现代言情）——说明同义词和主意图权重还要调，不能只靠字面。
- 这是 15 条小样本；生产评估要 50–100 条、双人标注、Top3 ≥80%、Top1 ≥60% 才算过关。

### 5.4 最小可行方案（MVP）

1. 数据：启动时 decode TagStore 2089 条；构建倒排：tag → books、mood → books、audience 归一化词 → books。
2. 查询：lowercase/去标点；2–4 字切片；20–30 组同义词（轻松/搞笑/喜剧、职场/商战、悬疑/推理/惊悚、历史/权谋、爽/热血/逆袭、甜宠/言情、国学/文化/经典…）；识别「找本/来点/想听/适合」等意图词并去掉。
3. 打分：tag 3、mood 2、audience 2、title/hook 1；主意图词 ×2；同分按 plays 降序；返回 Top 20。
4. UI：首页放大镜进入「找书」；顶部输入，下面「本地结果」分组；每条显示 1 行匹配理由（例如「历史 · 权谋」）；「没找到？搜全网」按钮。
5. 回落：Top 结果 <3 条或最高分 <3 → 调 SharedBridge.search（现有 KMP），标注「本地标签未命中，已搜全网」。
6. 性能：2089 × 10 词 ≈ 2 万次比较，<5ms；内存 ~2MB；无网络、无 API。
7. 成本：3–5 人天（索引 1、UI 1–2、同义词/评估 1、回落 0.5）。
8. 后续：若要把 41 万本 hot_index 也纳入，再加 FTS5 v4（trigram），成本 +1–2 人天。

### 5.5 风险

- 覆盖面：2089 本只是喜马子集，不能假装全库；必须显示「本地精选 2089 本」并给出全网搜索。
- 长尾 audience 噪声：需要归一化（去掉「喜欢/的听众/爱好者」，保留主题词）。
- 标签过期：BooksTagged.json 是打包数据；需要版本号，更新时重建索引。
- 过度匹配：generic 标签（都市、搞笑）会抢主意图；主意图加权 + 黑名单（都市/故事/精品）可降噪。
- 隐私：全部本地，无 API；如果未来接 LLM，必须先做用户授权和失败降级。

---

## 6. 行动清单（按优先级）

1. 修 tint 主路径：DesignTokens.swift:378–389 的 top 从 0.22 改 0.16；否则 Lead 的 0.16 只影响 3 个直接 fill 调用点。0.5 人天。
2. 玻璃高光：specular 左上渐变化 + 右下 0.18 反高光；1–2 人天。
3. 本地意图找书 MVP：3–5 人天；先做 2089 本，回落全网。
4. 状态清单 + 状态截图：2 人天；先补 focus/empty/error。
5. contact shadow 复核：0.06 vs 0.08，按截图定；0.5 人天。

## 7. 引用索引

- §9：X-帖子汇总.md:118–121；@gabriell_lab 2110711852787539974；@WenBin8nk 2065735758011617551；@LimestoneHQ 2129625428126322803。
- §11：X-帖子汇总.md:133–139；@motion_conquest 2103777971534495911；@jakevin 2120416309859021185；@longhaiqwe123 article 2106216781174251724；@CarsonYangk8s 2095768840005439592；@viktoroddy 2033471317513777417。
- 投影：CSS Backgrounds shadow-blur（blur=2×sigma）；Microsoft apple-ux-guide Shadows（Apple shadowRadius = web blur/2）；Apple CGContext.setShadow 文档（只定义 blur，不定义 sigma）。
- tint：DesignTokens.swift:353–369、378–389、589；标签/玻璃规范 X-帖子汇总.md:135–136。
- 本地找书：TagStore.swift:1–40；BooksTagged.json 2089 本；GRDB Package.swift:16；LibraryDB.swift:71–120 迁移。
