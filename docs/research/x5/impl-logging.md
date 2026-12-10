# Skill / Prompt / 设计系统类仓库评估（17 个）

作者：impl-logging · 2026-12-10 · 数据源：shields.io（stars/license/last-commit/languages）+ GitHub raw（README/SKILL.md/LICENSE）+ 仓库树 HTML

判定四档：**直接可用**（装上就能跑，或内容可原样变成我们的规范）· **参数可抄**（具体数值/时长/阈值可搬）· **结构可抄**（格式/章节/检查项可搬，内容要重写）· **不适用**。
硬规则：**无 license = 不可用**（下文 anthropics/skills 因此判不可用）。

---

## 一、17 个仓库逐条（star / license / pushed / 语言 / 判定）

| # | 仓库 | ★ | License | 最近提交 | 语言 | 判定 | 理由（实测） |
|---|---|---|---|---|---|---|---|
| 1 | anthropics/skills | 206k | **无**（根目录 LICENSE 404；`skills/docx/LICENSE` 也 404） | last friday | Python | **不适用** | README 自称「many skills are Apache 2.0」，但实测**仓库内取不到任何 LICENSE 文件** → 按规则不可用。只可读结构（skill 文件夹 + SKILL.md + frontmatter），不可复制内容 |
| 2 | emilkowalski/skills | 64k | MIT | today | Markdown | **参数可抄** | 14 个 skill：`animate` / `animation-performance` / `animation-vocabulary` / `fix-layout-shift` / `gestures` / `apple-design` / `choreograph` / `find-animation-opportunities` … SKILL.md 实读 12–14 KB/个，内容是**动效决策规则**（缓动选择、帧预算、布局位移），web 语境但规则可翻译到 SwiftUI |
| 3 | ibelick/ui-skills | 12k | MIT | last monday | TypeScript | **直接可用** | 提供 **MCP 端点** `https://www.ui-skills.com/mcp`（工具 `list_skills`/`get_skill`）+ CLI `npx ui-skills get baseline-ui`；README 仅 770 B，本体是注册表 |
| 4 | expo/skills | 4.4k | MIT | yesterday | Python | **不适用** | 面向 Expo/React Native；我们是 SwiftUI 原生，无 RN 代码 |
| 5 | nextlevelbuilder/ui-ux-pro-max-skill | 162k | MIT | today | Python | **参数可抄** | 自述 **194 条行业推理规则** + **80 种可检索 UI 风格**；README 46 KB（含 13 种语言版本）；带 Python CLI 生成设计系统 |
| 6 | dickwu/apple-design-skill | 7.4k | MIT | today | JavaScript | **结构可抄（最贴我们）** | 根 **SKILL.md 33 KB**：以 HIG 审 iOS/macOS 界面，检查项 = accessibility / typography / color / layout / navigation / components / dark mode / **Liquid Glass** / 视觉一致性，支持截图、Figma、源码输入 |
| 7 | google-labs-code/design.md | 30k | Apache-2.0 | today | TypeScript | **结构可抄** | 定义 **DESIGN.md 格式**（Overview / Colors / Token Schema / File Structure / Specification），带 `packages/` 与 `skills-lock.json`；可直接用作我们 `docs/design/DESIGN.md` 的骨架 |
| 8 | google-labs-code/stitch-skills | 18k | Apache-2.0 | last saturday | TypeScript | **不适用** | 16 个 Stitch（Google 的 UI 生成服务）技能，依赖 Stitch 平台；我们没有该服务 |
| 9 | VoltAgent/awesome-design-md | 138k | MIT | last sunday | 文档 | **结构可抄** | DESIGN.md **案例集**（README 24 KB，按 AI&LLM / DevTools / Backend / Productivity 分类）；是 #7 格式的样例库，可当"写 DESIGN.md"的参考文本 |
| 10 | Appllama/appllama-skills | 5.9k | MIT | november | 文档 | **参数可抄** | "app design skill" + Appllama MCP；面向 App 界面设计，但绑定其 MCP 平台 |
| 11 | pbakaus/impeccable | 125k | Apache-2.0 | today | Rust | **直接可用** | `npx impeccable install` 一条命令装进 agent；**README 的支持列表里明确写了 DeepSeek Harness**；24 个命令（`init` / `critique` / `audit`）+ live mode + Rust 检测器 |
| 12 | msitarzewski/agency-agents | 174k | MIT | last thursday | Shell | **不适用** | "AI 专家团"型 agent 集合（README **85 KB**），偏角色扮演与营销文案，不是界面规范 |
| 13 | mustafakendiguzel/claude-code-ui-agents | 787 | MIT | august 2025 | 文档 | **参数可抄** | 前端 UI agent 提示词合集（README 3 KB，含 Prompt 格式/示例）；体量小、停更 4 个月，只挑单条 prompt 用 |
| 14 | wshobson/agents | 43k | MIT | yesterday | Python | **结构可抄** | 插件/agent/skill 集合，卖点是**多 harness 支持 + 质量评估流程**（README 11 KB）；可抄它的"skill 质量评估"章节结构 |
| 15 | sougata-github/earned-ui-skills | **0** | MIT（LICENSE 实测 200） | november | TypeScript | **不适用** | 3 个 skill：`liquid-glass-web` / `widget-bento-web` / `product-demo-web`，全是 Web 版式；0 星、无更新 |
| 16 | linyi-ui/ui-motion-skill | 60 | MIT | today | 文档 | **参数可抄** | 中文动效 skill（README 22 KB），**内置动效库**，按场景选动效（"1. 按场景自动选择动效"）；中文语境可直接读 |
| 17 | luo1989/lucian-uxui-zh | 8 | MIT | november | HTML | **不适用** | 中文 UX/UI prompt（5.6 KB），"element format" 级描述，无参数；参考价值低于 #16 |

> 星数与你给的清单**全部吻合**（anthropics 206k / nextlevelbuilder 162k vs 你写的 161k / agency-agents 174k vs 173k / VoltAgent 138k / impeccable 125k vs 124k），差异都在 shields 的四舍五入内。你没给数的两个：sougata **0★**、mustafakendiguzel **787★**。

---

## 二、必答四问

### Q1 哪一个的 SKILL.md 能直接变成我们的开发规范？

**`dickwu/apple-design-skill` 的根 SKILL.md（33 KB）—— 最接近，且是唯一以 iOS/HIG/Liquid Glass 为主语的。**

实测它的 description 原文就写着评估维度：
> Reviews and improves iOS, macOS, and cross-platform UI/UX designs using Apple’s Human Interface Guidelines. Evaluates accessibility, typography, color, layout, navigation, components, dark mode, **Liquid Glass**, and visual consistency. Supports screenshots, Figma designs, wireframes, and source code.

这 8 个检查项**正好覆盖我们前几轮做的审计**（a11y / 字号阶梯 / 图底 / 液态玻璃），可以直接把它改写成 `docs/design/REVIEW-CHECKLIST.md`（MIT，允许改写，需保留版权声明）。

第二名：**`emilkowalski/skills`** 的 `animation-performance`（14 KB）与 `fix-layout-shift`（12 KB）—— 但它是 **Web 语境**（CSS `will-change`、GPU 层、CLS），到 SwiftUI 需要逐条翻译（例如 "animate composite-only properties" → 只动 `transform`/`opacity`，对应我们的 `DS.Motion` 使用纪律）。

### Q2 `emilkowalski/skills` 是什么？和动效有关吗？

**是动效 + 设计决策 skill 集合，64k★、MIT、今天还在更新、14 个 skill。** 作者 Emil Kowalski（Vercel/Linear 出身）。
实读 SKILL.md：`animation-performance`（14 KB，"帧预算内做动画、别在主线程做重活、掉帧怎么找因"）、`fix-layout-shift`（12 KB，找并修所有布局位移，含"按钮在你点之前移动"）。**和动效强相关**，而且第二条正是我们 MiniPlayerBar / 底栏曾经的问题。

### Q3 `nextlevelbuilder/ui-ux-pro-max-skill` 是什么？

**一个"规则+风格"库 + Python 生成器**：自述 **194 条行业推理规则**、**80 种可检索 UI 风格**，v2.0 主打「Intelligent Design System Generation」（按行业/风格生成设计系统）。README 46 KB，13 种语言版本，MIT，162k★，今天还在更新。
它不是组件库，是**给 AI 的决策表**：先判定行业与风格，再产出配色/字号/间距规则。对我们有用的是"194 条规则"里与移动端/阅读类相关的部分；但它面向 Web/多行业，**不能整包套用**。

### Q4 有没有能真正装进工作流的？

| 仓库 | 怎么装 | 适不适合我们 |
|---|---|---|
| **pbakaus/impeccable** | `npx impeccable install` → `/impeccable init`、`critique`、`audit` | **最适合**：README 支持列表里**明确写了 DeepSeek Harness**；Apache-2.0；24 个命令 + Rust 检测器 |
| **ibelick/ui-skills** | MCP：`https://www.ui-skills.com/mcp`（`list_skills`/`get_skill`）+ `npx ui-skills get baseline-ui` | 适合：接 MCP 就能按需取 skill，不用整包落地 |
| **emilkowalski/skills** | `npx skills@latest add emilkowalski/skills`（或 Claude Code 插件 `/plugin install emil@…`） | 适合：装完 `/emil:animate`、`/emil:review-animations` 可直接对我们 SwiftUI 代码提意见 |
| google-labs-code/stitch-skills | 16 skills CLI | 不适合（依赖 Stitch 云服务） |

**结论**：真能"跑起来"的三个 = **impeccable（首选，官方支持 DSH）+ ibelick MCP + emilkowalski skills CLI**。其余 14 个只能读。

---

## 三、Top 5（按对我们的价值）

| # | 动作 | 依据 | 代价 |
|---|---|---|---|
| 1 | 把 `dickwu/apple-design-skill` 的 8 类检查项改写成我们的 `docs/design/REVIEW-CHECKLIST.md` | Q1（iOS/HIG/Liquid Glass 全覆盖，MIT） | 半天，纯文档 |
| 2 | 装 **impeccable**（`npx impeccable install`）跑一次 `audit`，看它对我们现有 UI 的评分 | Q4（官方支持 DSH） | 10 分钟 + 需要改 UI 的话另计 |
| 3 | 接 **ibelick MCP**，用 `get_skill` 按需取（不落地整包） | Q4（MCP 端点实测存在） | 半小时 |
| 4 | 用 `google-labs-code/design.md` 的格式写我们的 `DESIGN.md`（Colors / Token Schema / File Structure） | 结构可抄，Apache-2.0 | 半天，正好接在 DS 令牌重排之后 |
| 5 | 从 `emilkowalski/skills` 的 `fix-layout-shift` 里抄「按钮在点击前移动」的检测法，对照我们 43 处非 continuous 圆角 + 间距抖动 | 参数可抄 | 2 小时 |

> 明确不做：anthropics/skills（无 license）、expo/skills 与 stitch-skills（平台不匹配）、agency-agents（角色扮演）、earned-ui-skills（0★ 且 Web）、lucian-uxui-zh（8★ 无参数）。
