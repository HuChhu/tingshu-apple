# X 语料 §6/§7 深读：11 个 Prompt + 工作流（research-db）

读法：# 章节标题在 `X-合集-液态玻璃AI-UI.md`，§6 = **162-300**（11 个 Prompt），§7 = **301-311**（6 步工作流）。逐行读完，无跳段。
产出：本文件 + `docs/research/x3/DESIGN.md`（可直接 `git mv` 到仓库根目录的草案）。

---

## 一、11 个 Prompt 逐个判断（能不能改造成我们的开发规范）

| # | 作者 / 标题 | 它到底给什么（原文要点） | 能不能用 | 改造成什么 |
|---|---|---|---|---|
| 1 | @MarkBaii 液态玻璃整站（`:164-176`） | 5 条执行规则，核心是「**禁止假装实现**（不许用 backdrop-filter 伪造）+ 必须按官方文档装组件 + 只允许改 props/className/--glass-tint」 | ✅ **能，且最重要** | 变成我们的「**DS.Glass 唯一入口**」条款：禁止自写 material/fill/edge 组合，只允许 `dsGlass(material:radius:tint:)` |
| 2 | @catia9203388964 描述质感（`:180-186`） | 把「质感」拆成 5 个可测属性：边缘折射 / 模糊+饱和 / 边缘高光描边 / 淡淡彩虹色散 / 柔和分层阴影；再加「按钮膨胀、选中态放大镜滑动、滑块拇指张开成透镜」 | ⚠️ **部分**（4/5 可用） | 「彩虹色散」我们做不到（无 shader）→ **明确不做**；其余 4 条进 `00-词汇表` |
| 3 | @0xjackkk 一句话加玻璃（`:190-194`） | 一句话：真实折射 + 背景模糊 + 动态高光 + 细腻交互 | ❌ 单独用不行 | 它是**最低要求**，单独使用必然 AI 自由发挥；只可作为 §2 的摘要句，必须配 4/6/8 |
| 4 | OpenGlass UI 官方硬约束（`:198-207`） | 7 条：import 一次 styles.css / 默认 CSS-first renderer / 语义 DOM / **先用现有 40 个配方** / 无障碍 + reduced motion + forced-colors / webgl 只用于自有源 / 服务端输出确定性 | ✅ **就是我们的 DESIGN.md 骨架** | 见 §二 逐条映射 |
| 5 | @Suryanshti777 截图→像素还原（`:211-224`） | 8 项提取清单（HEX / 字重行距 / padding / 布局 / 阴影渐变 / 图标尺寸 / 导航栏）+ 交互态 | ✅ 能用 | 进 `05-Prompt 模板` 的"抽取"步骤（S0）；**必须加一句"只改外观不改行为"**（免得 AI 顺手重写逻辑） |
| 6 | PROMPT 6 动效与交互（`:226-240`） | 5 类交互（载入/滚动/悬停/点击/手势）× 3 项技术规格（缓动曲线 / 时长 / 性能） | ✅ **结构最可用** | 见 §三，已落进 DESIGN.md §3（我们无悬停/无 pinch，删两行） |
| 7 | PROMPT 4 组件逻辑（`:242-263`） | 每个组件要：状态机图 / 数据流 / 错误策略 / 加载态 / 空态 / 边界情况 | ✅ 能用 | 我们的六类审计**缺"状态机图"**（上一轮 Player 审计才补画）；作为组件规格必填项 |
| 8 | @viktoroddy 反 AI 味七条（`:265-278`） | 见 §四逐条 | ✅ **核心** | 直接进 DESIGN.md §5 |
| 9 | @iamtanzil_ 玻璃工具类（`:281-290`） | 具体 CSS：`rgba(255,255,255,0.01)` + `backdrop-filter: blur(4px)` + `inset 0 1px 1px rgba(255,255,255,0.1)` + `::before` 做 specular rim | ⚠️ 数值可参考，方案不可用 | 我们 `DS.Glass` 已是三层（blur+fill+edge+specular），**tint 0.01 是错的**（几乎透明，等于没玻璃）；只抄 "inset 1px rim" 这一条（我们已实现） |
| 10 | @chetaslua 单文件 demo（`:293-300`） | "只返回一个 html fence，不含解释，不用 React/build" | ❌ 不适用 | 我们是多文件 Xcode 工程；但它的**输出契约**（"只给代码不给解释"）值得抄进 Prompt 模板 |
| 11 | @LexnLin 企业级 spec（`:303-306`） | 技术栈 → 色板十六进制 → 字体 → 噪点 0.04 → 动效"0.8–1.2s easeOut Y 20px→0 交错" → 逐组件 → 搭建顺序 | ✅ **文档骨架最全** | DESIGN.md 用它的**章节顺序**（但把 Web 技术栈换掉） |

---

## 二、重点 1：#4 硬约束 → 我们的 10 条（逐条映射）

| 原文约束（`:200-206`） | 我们的等价物 | 现状证据 |
|---|---|---|
| import 一次 `open-glass-ui/styles.css` | **import 白名单**（12 个模块） | `ios/check-whitelist.sh:19` ✅ 已强制 |
| 默认 `renderer="auto"`（CSS-first） | 玻璃默认走 `dsGlass`（SwiftUI 原生材质），**不用 Metal** | `DesignTokens.swift:483` `dsGlass` ✅ |
| 保持语义 DOM | 保持 `.accessibilityLabel` + 语义容器 | 部分（`BottomDock` 中心圆读屏不可达，待修） |
| **先用现有 40 个配方**，别自造 | 先用 `DS.Glass`/`DS.Space`/`DS.Font` 现成档，新增要写"为什么现有做不到" | ⚠️ **无此条款**，本轮补进 DESIGN.md §4.4 |
| 无障碍 + reduced motion + forced-colors | `.accessibilityLabel` + `DS.Motion.adaptive`（= reduced 150ms）；forced-colors 对应 `colorSchemeContrast` | `DesignTokens.swift:297-305` ✅ |
| webgl 只用于自有 image/canvas/video | 我们**不做** shader；`UIGlassEffect` 仅在 iOS 26 **且未开「降低透明度」时启用**（`LiquidGlass.swift:66`） | `LiquidGlassNative.swift:40-80` ✅ |
| 服务端输出确定性 | 无随机、无时间依赖布局（保证快照可复现） | 需新增条款 |

---

## 三、重点 2：#6 动效规格 → 我们的填充版

原文 5 类 × 3 规格，我们的**实际值**（已写进 DESIGN.md §3）：

| 交互类 | 原文要求 | 我们的值 |
|---|---|---|
| 页面载入 | stagger / duration / easing | 骨架→内容 `smooth(0.42/0.86)`；shimmer **2.0s/轮**；<300ms 不显骨架 |
| 滚动 | parallax / pin / reveal | **不做视差与 pin**；吸顶只有分页条；恢复走 ViewStateStore（anchorID+delta ≤44pt） |
| 悬停 | micro-interactions | **无**（触屏）；iPad 指针用系统 `.hoverEffect()` |
| 点击转场 | page transitions / modal | push 用系统；播放页 `fullScreenCover`；列表→专辑 `smooth` |
| 手势 | swipe / pinch / pull | 下拉关闭（阈值 **60pt**）；左滑删除用系统 `.swipeActions`；**不做 pinch** |
| 缓动 | spring / ease-out / bezier | 只用 4 档：150/280/420/520ms（= reduced/snappy/smooth/depthIn），过冲 ≤3% |
| 性能 | — | 每屏 blur/mask ≤2；信任 spring 可中断，禁止 `asyncAfter` 串动画 |

---

## 四、重点 3：#8 反 AI 味七条（原文 `:265-278`，逐条 + 我们的动作）

| # | 原文（意译） | 落到我们 | 状态 |
|---|---|---|---|
| 1 | **先给令牌再让 AI 生成**：把 CSS 变量整段贴最前面，「别用一个含糊 prompt 就点生成」 | 任何任务开头先贴 `DESIGN.md §1`；AI 输出里的每个数值必须能在 §1 找到 | ⚠️ 现在有 `DesignTokens.swift` 但**没有给 AI 的令牌文本** → DESIGN.md §1 补上 |
| 2 | **喂真实视频资产**：确切 URL + autoplay/loop/muted/object-cover/60% 黑遮罩 | 我们的对应物是**封面/背景图**：给确切 URL + `Layout.coverURL` 归一 + 遮罩 `DS.Palette.heroScrim`；禁止"高级感的图"这种描述 | ✅ 已有资产管线，缺"禁止形容词"条款 |
| 3 | 锁死字体与微动效：`Plus Jakarta Sans`、`clamp()`、`tracking -0.02em`、framer stagger | 只用 `DS.Font.*` 与 `DS.Motion.*`；**禁止自造位移动画**（stagger 只允许 25ms） | ✅ `DS.Font` 已强制；stagger 25ms 已在队列面板 |
| 4 | **按镜头脚本列版块顺序**再动手 | 先列 Section 1..N 再写代码；UI 改动必须给"改哪个文件→哪几行→新值" | ⚠️ 我们常边写边想 → 写进 Prompt 模板 `<structure>` |
| 5 | 写死反 AI 味规则（`No generic gradients. No light mode. …`） | `No generic gradients. No glass on lists. No neon. No emoji.` **但我们不锁深色**（工具类 App 要跟随系统） | ⚠️ 照抄会与我们"支持深浅色"冲突 → 只抄前四条 |
| 6 | **只拿视觉参考迭代**：截图 → 指差异 → 保留设计系统 | 审计/修复流程同构：截图或 `文件:行号` → 差异 → 只改该处 | ✅ 上一轮体检报告已是这个形态 |
| 7 | 换掉默认图标与占位字体（Lucide/Inter 是 AI 模板识别特征） | 不把 SF Symbols 默认灰当成品；图标 weight/尺寸收敛到 4 档 | ⚠️ 我们的图标体系仍有 6 种字号混用（上轮已记录） |

**判定**：七条里 **4 条可直接抄**（1/2/4/6），**2 条要改写**（3 已有等价物、5 与深浅色冲突），**1 条是待办**（7 图标收敛）。

---

## 五、§7 工作流（`:301-311`）6 步 → 我们能不能照走

| 步 | 原文 | 我们能照走吗 | 我们的版本 |
|---|---|---|---|
| 1 | 先选库（网页→Liquid Glass UI/Glisse；CSS→liquidcss；Flutter/RN/SwiftUI→原生库） | ⚠️ 部分 | 我们是原生 SwiftUI，**没有"选库"这一步**（已选 `DS.Glass` + `UIGlassEffect`）；对应动作变成"先确认 DS 里有没有" |
| 2 | 装 skill 或把 `/llms-full.txt` 丢给 agent | ❌ 不适用 | 对应动作：把 `DESIGN.md` 全文贴进 Prompt（这就是本文件存在的理由） |
| 3 | 给设计令牌：色板/字体/间距/圆角/动效 → 写进 DESIGN.md / CSS 变量 | ✅ **完全适用** | 已有 `DesignTokens.swift`；DESIGN.md §1 是它的可读镜像 |
| 4 | 给动效**名字**（Motion Prompt / designspells 挑具体效果） | ✅ 适用 | 我们的名字表：`snappy / smooth / capsuleLead / depthIn / reduced` + `DSCrossfade` 四个变体 |
| 5 | 给验收清单：安全三角、44×44、可中断、reduced motion、对比度、**静止停渲染** | ✅ 完全适用 | 我们的 5 条人工验收（DESIGN.md §6）就是它 |
| 6 | 只做视觉参照式迭代：截图→差异→保留设计系统 | ✅ 适用 | 同 #8-6 |

**结论**：6 步里 **4 步可直接走**（3/4/5/6），第 1 步换成"查 DS"，第 2 步换成"贴 DESIGN.md"。**该工作流的真正价值是第 5 步的验收清单**——尤其"静止停渲染"（我们 `TimelineView` 在 reduced motion 下已停，`BottomDock` 唱片有 `paused` 参数，✅ 已做到）。

---

## 六、对照现有实现时发现的 3 处（含注释与代码不符）

| # | 发现 | 证据 | 结论 |
|---|---|---|---|
| 1 | **间距已重排**：我在上一轮说过「`DS.Space` 有 22 和 6 违规」，但当前树**已经改成 8 档 4pt 栅格**：`gapBar=4`、`gapTitle=8`、`gapSection=24` | `DesignTokens.swift:64-85`（注释写着「11 档 → 8 档」） | 我上轮 R7 的结论**已过期**，撤回 |
| 2 | **capsuleLead 注释残留旧数值**：注释写「保留 capsuleLead（唯一 **3.84%** 过冲）」，但代码是 `dampingFraction: 0.751`，实测过冲 **2.81%**（3.84% 是 0.72 时的值） | `DesignTokens.swift:258` vs `:251` | 代码合规，**注释错**；按算式 `exp(-πζ/√(1-ζ²))` 复核：0.745→3.00%、0.751→2.81% |
| 3 | **`Glass.Row` 少了 48 档**：三处注释/规范都写「一行一高 32/40/48」，但枚举只有 `compact=32`、`md=40`，11 处调用全用 `.md` | `DesignTokens.swift:327/481`、`LIQUID-GLASS-SPEC.md:111/185`；`Row` 定义在 `:482-487` | 要么补 `lg=48`，要么把文档里的 48 删掉（推荐后者：没有 48 高的一行） |

---

## 七、DESIGN.md 草案

已写：`docs/research/x3/DESIGN.md`（约 120 行）。结构 = LexnLin 的章节顺序 + OpenGlass 的硬约束 + viktoroddy 的七条禁令 + 我们的真实令牌值。
落地：`git mv docs/research/x3/DESIGN.md DESIGN.md`（放仓库根，AI 才默认读得到）。

---

## 八、Top 5（投入产出比）

1. **DESIGN.md 移入仓库根**（1 条 `git mv`）：这是本轮唯一能立刻改变"AI 越改越花"的杠杆——它把令牌、禁令、验收压成一份 AI 必读文件。
2. **补 `DS.Glass.Row.lg = 48` 或删掉文档里的 48**（2 行）：现在文档说三档、代码只有两档，属于"照文档写会编译不过"的风险。
3. **修 `DesignTokens.swift:258` 的 3.84% 注释**（1 行）：实际 2.81%，留着会让下一个人以为我们违反 ≤3% 禁令而白改令牌。
4. **把 #4 的"先用现有配方"写进 `04-组件规格` 的必填项**：新增组件必须回答"现有 DS 哪一条做不到"，否则不许加。
5. **把 #6 的动效清单表格搬进 `02-动效映射.md`**：5 类交互 × 3 规格，已在本文件 §三 填好我们的值，复制即可。
