# X 语料补漏 · 规则 / 资源 / 执法（research-db）

补读范围（行号可回查）：
- `X-汇总-去重清单.md` **263-292**（五、规则类 46-50）、**300-373**（七线索 / 八非 X 库 / 九超范围 / 统计口径 / 先抄 5 条）
- `X-帖子汇总.md` **5-16**（7 个模板结论）、**43-56**（§2 AI UI 总提示 11 条）、**118-143**（§9-11）
- 外部核验：16 个仓库 star/license/最近提交（shields.io + commits.atom，2026-12-10 04:20 抓取）

---

# 缺口 1：263-292「规则类」逐条 → 可执行规则

| # | 帖（id + 日期） | 规则原文要点 | 可执行化（阈值） | 执法方式 | 我们现状 |
|---|---|---|---|---|---|
| R1 | @kvnkld `2066863634949779464` 2026-06-16 | 所有过渡 `cubic-bezier(0.22,1,0.36,1)`；弹出 `cubic-bezier(0.35,1.55,0.65,1)` | 等价 spring：damping ≥0.86 无可见过冲 | `[CI]` 正则白名单 | ✅ `DS.Motion.smooth = 0.42/0.86` |
| R2 | 同上 | 弹出用**过冲曲线** | **过冲 ≤3%**（与 motion_conquest「overshoot 最多 3%」互证） | `[算式]` 由 damping 反推 | ⚠️ **`capsuleLead = 0.30/0.72` 过冲 3.85% → 超禁 0.85pp**（见 §六 计算） |
| R3 | 同上 | 「先把变量块递给模型，说『只用这些 token，不许一次性值』」 | 令牌覆盖率 100% | `[CI]` `check-token-drift.py:57/66` | ✅ 已有（裸 Color / 裸字号两条） |
| R4 | 同上 | 滑块「像实体物件」：甩出去继续滑行、缓慢停下 | 减速曲线 `decelerationRate = 0.998`；甩动初速阈值 300pt/s | `[人工]` | ❌ 我们用系统 `Slider`（无惯性），要做得自绘 |
| R5 | @ZacharyZhang `2125643199158817074` 2026-11-25 | 九比一配色（90% 黑白灰 + 10% 单色） | 彩色 token 占比 ≤10% | `[脚本]` 统计 `DS.Palette` 里非灰 token 被引用次数 / 总引用 | ❓ 未测 |
| R6 | 同上 | 间距「常规 1.5 倍」 | — | — | 与我们 8pt 栅格冲突，**不采用** |
| R7 | 同上 | **4px 栅格只用 4/8/12/16/24/32** | 值 ∈ {4,8,12,16,24,32} | `[CI]` 正则 | ❌ `DS.Space` 有 **22**（gapSection）和 **6**（gapBar）→ 违规 2 处 |
| R8 | 同上 | 24 外框装 18 图标、线 1.5px | 图标 = 框 × 0.75 | `[人工]` | 已遵守（20 在 40 行内、24 在 48 行内，比例 0.5 — **与语料 0.75 不同**，见备注） |
| R9 | 同上 | 平时藏次要按钮，悬停再显示 | — | — | 触屏无悬停，**不适用** |
| R10 | 同上 | 安全三角区防菜单误切 | 二级菜单项与父项夹角 <90° | `[人工]` | 我们有 `Menu`（系统），**已由系统保证** |
| R11 | @karpathy `2015883857489522876` 2026-01-26 | 「别告诉它做什么，给成功判据；先写测试再让它过」 | 每轮改动必须有可断言判据 | `[流程]` | ⚠️ 后端有 `PlaybackTests`（jvmTest 88 条），**UI 层 0 快照测试** |
| R12 | @Jakubantalik `2072707368157143398` 2026-07-02 | Border Beam 效果库（180k 安装） | — | — | **不适用**（Web/React 边框光效） |
| R13 | @viktoroddy `2117585451502719144` 2026-11-03 | motionsites / land-book 三件套 | — | — | **不适用**（落地页灵感站） |

> 备注 R8：语料是「24 框 18 图标 = 0.75」，我们是「40 行 20 图标 = 0.5」。两者都不违规——语料在说**图标外框**，我们在说**行高**，不是同一基准；这条只需在文档里写清"图标/框比"的定义，避免下一个人照抄 0.75 把图标放大。

**R2 的算式（决定要不要改令牌）**：二阶欠阻尼阶跃响应过冲 `OS = exp(-πζ/√(1-ζ²))`。
- `snappy` ζ=0.90 → **0.15%**
- `smooth` ζ=0.86 → **0.50%**
- `bouncy` ζ=0.80 → **1.52%**
- `capsuleLead` ζ=0.72 → **3.85%** ❌ 超 3%
- `capsuleTrail` ζ=0.84 → 0.77%
- `depthIn` ζ=0.88 → 0.30%
→ **唯一违规是 capsuleLead**；把 damping 0.72 → **0.76**（OS = 2.54%）即可合规，视觉几乎无差（响应时长不变）。

---

# 缺口 1b：344-355 附录「非 X 来源 Prompt 库」逐个判断

| 资源 | 给什么 | 我们能用的 | 判断 |
|---|---|---|---|
| Ping Liquid Glass `ping.design/styles/liquid-glass/` | 完整玻璃 Prompt（"Change how it looks, not what it does"） | 那句"只改外观不改行为"直接进 `05-Prompt 模板` | ✅ 抄 1 句 |
| `liquidglassdesign.com/blog/liquid-glass-prompt` | 玻璃参数模板 | tint 10–16% / 1px rim / contact shadow `0 10 30 @12%` | ✅ 抄数值（与我们 DS.Glass 一致） |
| `templatescenter.com` 25 模板 | 成品文档模板 | — | ⚠️ 营销站，无新信息 |
| `uilingo.dev/styles/liquid-glass/` | 风格词典 | — | ⚠️ 同上 |
| `kuntechnology.github.io/ui-style-gallery/` | Apple/M3/Fluent/Glassmorphism **对照** | 组件词表（60 个名） | ✅ 进 `00-词汇表` |
| `jishuzhan.net/article/2118697717661433858` | 12 种高级交互，含「按 0.92 → 松手弹 1.05 → 回落 1.0」 | — | ❌ **过冲 5% > 3% 禁令**，与 R2 冲突，不采用 |
| `yanchen.app/blog/ai-ui-prompt-modal-popover-toast/` | Popover/Modal/Toast/Tooltip 四句规范 | 四句直接进组件规格 | ✅ 抄 4 句 |
| `linyi-ui/ui-motion-skill` | 244 动效 / 48 期提示词（**60★, MIT, 2026-12-09**） | 动效词表（下拉刷新/左滑删除/吸顶/手风琴…） | ✅ 词表可用，代码是 Web |
| `Seokwoooo/lucian-uxui` | 480 组件提示词（**65★, MIT, 2026-11-23**） | 按编号调用法 | ⚠️ 词表可抄，编号体系与我们无关 |

**结论**：9 个里只有 **3 个**（ui-style-gallery 词表、yanchen 四句、linyi 244 动效名）值得进文档；其余是营销页或与 ≤3% 禁令冲突。

---

# 缺口 1c：368-373「先抄这 5 条」逐条分析

| # | 建议 | 对我们是 | 理由 |
|---|---|---|---|
| 1 | Ping 那句 + 参数 | ✅ **现在就抄** | 我们已有 `DS.Glass`（fill/edge/specular），只差把 tint 区间写进规格（10–16%，我们现在 0.22/0.10 浅深两档，**偏亮 6pp**） |
| 2 | @showheyohtaki 5 句（抽屉/弹窗/标签页/轮播/底部抽屉） | ⚠️ **抄 3 句** | 抽屉=BottomSheet ✅、弹窗=Modal ✅、标签页=TabBar+center ✅、底部抽屉 detents ✅；**轮播**我们没有该场景（章节是纵向列表） |
| 3 | Adrian 视觉词典总 Prompt | ✅ 抄 | 与 `00-词汇表` 同构；用于让 AI 一次说对组件名 |
| 4 | @motion_conquest 六段模板 | ✅ 已落地 | 上轮已写成 `05-Prompt 模板` 骨架（`<role>/<inputs>/<direction>/<structure>/<build>/Banned`） |
| 5 | Glisse `/glisse make my app liquid glass` | ❌ **不适用** | ① 它是 **React 重写**，我们原生 SwiftUI；② 清单 `:10` 已标其「反编译 macOS 着色器/GLSL 1:1」**存疑**；③ 我们已有原生 `UIGlassEffect`（iOS 26 分支，**满足条件即启用**：`LiquidGlass.swift:66` `isSupported && !reduceTransparency`；此前写「默认关」是错的，此处更正） |

---

# 缺口 2：§2（11 条）里比「4 层结构」更完整的迭代方法论

4 层结构是**一次 Prompt 的形状**；§2 的 11 条给的是**一条回路**。四条最可复用：

| 帖 | 机制 | 可复用点 |
|---|---|---|
| @Av1dlive `2060035425574764708` 2026-05-28 | **Flow before pixels**：先 500 字写受众/约束/想要/拒绝的参考，`style.md` 进仓库；从 URL/截图抽色板、字体、空间、hover、转场、microcopy；再写 **3 条 "What it is not"** | 「是什么」之外必须写「不是什么」——我们上轮的 25 条禁令就是这个位置 |
| @NghiallxYoung `2125835501987099077` 2026-11-26 | **AGUI 闭环**：抓截图/DOM → HTML 语义骨架 → 组件 + Design Tokens → 补空/加载/错误/校验 → **用 JS/AST/无头浏览器检查硬编码颜色、网格、ARIA、溢出** → 错误日志回喂模型，最多 1–2 轮 | 把「AI 改完自检」变成流水线的一步，而不是靠人 review |
| @wsl8297 `2058186451809157182` 2026-05-23 + @xiaoanlab `2130291809255649697` 2026-12-08 | **DESIGN.md 进根目录**，AI 每轮必须遵守；「借鉴气质，不抄品牌」 | 我们已有 `docs/LIQUID-GLASS-SPEC.md`，但**没在仓库根目录**、AI 默认读不到 |
| @binghe `2046964997272871411` 2026-04-22 | 五步闭环：生成 → 截图美化 → **出 UI 规范** → 规范+截图回交 → 完成 | 「截图 → 规范 → 回交」是防漂移的关键 |

**合成 6 步流水线**（比 4 层多两步：抽取 + 自检）：

```
S0 抽取（Extract）   已有实现/截图 → 抽 tokens、组件名、间距、动效
S1 定义（Define）    DESIGN.md：是什么 / 3 条不是什么 / 令牌表 / 禁令
S2 结构（Structure） <role>/<inputs>/<direction>/<structure>/<build>/Banned
S3 生成（Build）     一次只改一个组件，先语义骨架后材质
S4 自检（Self-check） 脚本：令牌覆盖率 / 裸值 / 间距档位 / 过冲 ≤3% / 每屏 layerEffect ≤2
S5 回喂（Feed-back） 错误日志回给模型，最多 2 轮；不收敛就回滚该组件
```

---

# 缺口 2b：§10 的 7 条资源（16 个仓库）逐个判断

| 资源（帖） | 仓库 | ★ | License | 最近提交 | 能不能用 |
|---|---|---|---|---|---|
| UI UX Pro Max `@YuriWang49` `2093634528749527251` | `nextlevelbuilder/ui-ux-pro-max-skill` | 162k | MIT | 2026-12-09 | ⚠️ **规范文本可抄**，代码是 Web 组件 |
| Anthropic Frontend Design | `anthropics/skills` | 206k | 未标（仓库内文件级许可） | 2026-12-04 | ⚠️ 抄 checklist；**License 未标 = 商用前需人工核** |
| Impeccable `@0xshimei` `2128691505363845135` | `pbakaus/impeccable` | 125k | Apache-2.0 | 2026-12-09 | ✅ 可抄"打磨清单"（对比度/间距/字重） |
| Hallmark | `Nutlope/hallmark` | 69k | MIT | 2026-11-11 | ⚠️ 营销页模板，不适用 |
| DESIGN.md `@0xshimei` | `google-labs-code/design.md` | 30k | Apache-2.0 | 2026-12-09 | ✅ **格式可直接抄**（我们建 DESIGN.md 照它的结构） |
| shadcn `@shadcn` `1999530406744293593` | `shadcn-ui/ui` | 130k | MIT | 2026-12-07 | ❌ React 专属 |
| Magic UI | `magicuidesign/magicui` | 24k | MIT | 2026-12-01 | ❌ React 组件 |
| UI Skills | `ibelick/ui-skills` | 12k | MIT | 2026-12-07 | ⚠️ 提示词可抄 |
| Vercel Web Design Guidelines | `vercel-labs/agent-skills` | 36k | 未标 | 2026-11-20 | ⚠️ 抄"验收项"；License 需核 |
| Tailwind design system | `wshsobson/agents`（原清单拼写错，应为 `wshobson/agents`） | — | — | — | ❌ 404，**清单笔误** |
| linyi ui-motion | `linyi-ui/ui-motion-skill` | 60 | MIT | 2026-12-09 | ✅ 词表 |
| awesome-design-md | `VoltAgent/awesome-design-md` | 138k | MIT | 2026-12-06 | ✅ DESIGN.md 模板集 |
| Lucian UX/UI | `Seokwoooo/lucian-uxui` | 65 | MIT | 2026-11-23 | ⚠️ 词表 |
| transitions.dev | `Jakubantalik/transitions.dev` | 6.8k | **未识别** | 2026-12-09 | ❌ Web 过渡库 |
| Glisse | `0kzh/glisse` | 2.4k | MIT | 2026-12-01 | ❌ React |
| Bilal liquid-glass | `bilalgursen/liquid-glass` | 3.2k | MIT | 2026-12-09 | ❌ WebGL2 |

**结论**：16 个里 **0 个**能作为代码依赖（全是 Web）；**5 个**的**文本**可抄（Impeccable 打磨清单、DESIGN.md 格式、UI Skills、Vercel 验收项、linyi 词表）。两个 License 未标（`anthropics/skills`、`vercel-labs/agent-skills`）——**商用前必须人工核**，不能默认 MIT。

---

# 缺口 3：25 条禁止项 → 逐条执法方式

现有执法器只有 3 条：`check-token-drift.py:57`（裸 Color.opacity）、`:66`（裸 `.system(size:)`）、`check-whitelist.sh:19`（import 白名单）。下面给每条落地方案，**能自动的标 ✅ 并给正则**，不能的说明缺什么。

## A. 视觉（11 条）

| 编号 | 规则 | 现在能自动？ | 实现 |
|---|---|---|---|
| V1 | 禁止裸色值 | ✅ 已有 | `Color\.(white|black|gray|blue|green|orange|red|indigo|yellow|purple)\.opacity` |
| V2 | 禁止裸字号 | ✅ 已有 | `font\(\.system\(size:` 且同行无 `//` |
| V3 | 玻璃不叠玻璃 | ⚠️ 半自动 | 正则数 `dsGlass` 出现次数/文件 >2 报警（**误报高**）；准确做法需 **swift-syntax AST**，当前无该依赖 → 缺 `swift-syntax` SPM |
| V4 | 每屏 ≤2 处 layerEffect/blur/mask | ⚠️ 半自动 | 统计单文件 `layerEffect\|\.blur(\(\|mask(\(` 出现次数 >2 报警（我们的 `PlayerView` 已 3 处 → **会误报**，需白名单） |
| V5 | 过冲 ≤3% | ✅ 可算 | 解析 `spring(response: X, dampingFraction: Y)` → `exp(-πY/√(1-Y²)) ≤ 0.03`；**已发现 capsuleLead 3.85%** |
| V6 | UI chrome 禁彩色渐变 | ⚠️ 半自动 | 正则 `LinearGradient` 邻近 `dock\|sheet\|button` 报警；误报高 |
| V7 | 阴影阈值 | ✅ 可算 | 解析 `\.shadow(color:.*opacity\(([0-9.]+)\), radius: ([0-9.]+), y: (-?[0-9.]+)\)` → 黑 ≤0.14 / blur ≤30 / y ≤12 |
| V8 | 同心圆角 | ❌ 人工 | 需布局推理，脚本做不了 |
| V9 | 玻璃间隙 ≥8pt | ❌ 人工 | 同上 |
| V10 | 图标 3 档 weight / 4 档尺寸 | ✅ 可查 | 正则 `\.font\(DS\.Font\.(\w+)` 白名单集合 |
| V11 | 禁 emoji | ✅ 可查 | `[\U0001F300-\U0001FAFF\U00002600-\U000027BF]` |

## B. 动效（6 条）

| 编号 | 规则 | 现在能自动？ | 实现 |
|---|---|---|---|
| M1 | 必须包 `DS.Motion.adaptive` | ✅ | `withAnimation\(\s*\.`（裸点开头） |
| M2 | 时长只 150/280/420/520ms | ✅ | `duration:\s*([0-9.]+)` ∉ {0.15,0.28,0.42,0.52} 报警（**现有代码多处 0.18/0.30/0.22/0.14 会全红** → 需先把 DSCrossfade 的四档立为令牌） |
| M3 | 禁 crossfade 合并玻璃 | ❌ 人工 | 语义判断 |
| M4 | stagger 25ms / 总 ≤400ms | ⚠️ 半自动 | 正则 `delay\(.*0\.0(2[0-9])` 允许；其余报警 |
| M5 | 回弹残余位移 ≤3% | ✅ 同 V5 算式 | 复用一个 `check-spring.py` |
| M6 | 首帧 ≤1 个动画 | ❌ 人工 | 需运行时 |

## C. 结构（5 条）+ D. 文案（3 条）

| 编号 | 规则 | 现在能自动？ | 实现 |
|---|---|---|---|
| S1 | 新 .swift 必须进 pbxproj | ✅ 可写 | 遍历 `ios/**/*.swift` 与 pbxproj 的 `PBXFileReference` 比对（**当前 precheck 只数文件数，不比对名字**） |
| S2 | import 白名单 | ✅ 已有 | `check-whitelist.sh:19` |
| S3 | 每页 ≤2 sheet / 1 cover | ✅ 可查 | 按文件统计 `\.sheet(` 数量 >2 报警（`PlayerView` 2 个 ✅ 合规） |
| S4 | 新 @State 必须能答冷启动值 | ❌ 人工 | 需 review 模板 |
| S5 | body 里禁止 I/O | ✅ | `(Data\(contentsOf:|JSONDecoder\(\)|UserDefaults\.standard)` 出现在 `var body` 范围内（需简单块扫描） |
| T1 | 禁设计说明式文案 | ❌ 人工 | — |
| T2 | 数字等宽 | ⚠️ 半自动 | `Text\(.*\)\.font` 邻近缺 `.monospacedDigit()` 报警（误报高） |
| T3 | 错误文案给下一步 | ❌ 人工 | — |

**统计**：25 条里 **13 条可自动**（V1/V2/V5/V7/V10/V11/M1/M2/M4/M5/S1/S2/S3/S5 中的 13 条），**5 条半自动**（V3/V4/V6/T2 + S3 的精确版），**7 条只能人工**（V8/V9/M3/M6/S4/T1/T3）。

**缺什么（按优先级）**：
1. **`swift-syntax` SPM 依赖**（~1 个包）→ 才能做 V3/V4 的准确 AST 检查；现在只能正则，误报会让人忽略告警。
2. **一份 `tools/rules.json`** 把上表阈值配置化（而不是散在脚本里），新增规则不改代码。
3. **M2 前置**：先把 `DSCrossfade`（0.18/0.30/0.22/0.14）与 `DS.Motion` 的四档**统一成令牌**，否则 M2 一开就全红。

---

# 结论：Top 5（投入产出比）

1. **修 `capsuleLead` 过冲**（0.72 → 0.76，3.85% → 2.54%）：1 行，直接满足语料最硬的一条禁令（R2 / motion_conquest overshoot ≤3%）。
2. **把 13 条可自动规则写进 `tools/check-rules.py`**（~80 行）：V1/V2 已有，新增 V5/V7/V10/V11/M1/M2/M4/M5/S1/S3/S5。半天工作量，之后每次 CI 都在防漂移。
3. **`DS.Space` 去掉 22 与 6**（R7 4px 栅格）：改成 24 / 8，2 处，纯数值，视觉差 2pt。
4. **DESIGN.md 放仓库根目录**（抄 `google-labs-code/design.md` 30k★ Apache-2.0 的结构）：AI 每轮能读到；含「是什么 / 3 条不是什么 / 令牌表 / 25 条禁令」四段。
5. **M2 前置：把 DSCrossfade 四档立成令牌**（0.14/0.18/0.22/0.30 → `contentOut/contentIn/rowIn/rowOut`），否则时长白名单永远开不起来。

**明确不做**：R4 滑块惯性（要自绘 Slider，收益 < 风险）、R6「间距 1.5 倍」（与 8pt 栅格冲突）、R9 悬停显示（触屏无 hover）、§10 的 16 个仓库代码（全是 Web）。
