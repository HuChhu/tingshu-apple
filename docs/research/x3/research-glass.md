# §2+§3 深挖：液态玻璃开源项目选型 + 规范喂给 AI

> 语料：`docs/research/x-corpus/X-合集-液态玻璃AI-UI.md` §2（22–64 行）、§3（65–81 行），逐行读完。
> 核实方式：GitHub API（`api.github.com/repos/...`）+ 原始文件 `raw.githubusercontent.com`，全部走 `--proxy http://127.0.0.1:7890`；演示站用 curl 实测 HTTP 状态与字节数。
> 核实时间：2026-12-10 04:40。

---

## 一、核实结果（先看原始数据，再谈选型）

### 仓库实况（GitHub API 实测，非语料转述）

| 项目 | ★ | pushed_at | License | 语言 | 演示站实测 |
|---|---|---|---|---|---|
| bilalgursen/liquid-glass | **3,215** | 2026-12-09 | **MIT** | TypeScript | `200` / 66,986 b |
| AndrewPrifer/liquid-dom | **2,622** | 2026-09-06 | **MIT** | TypeScript | — |
| 0kzh/glisse | **2,431** | 2026-12-01 | **MIT** | TypeScript | `200` / 2,658 b |
| naughtyduk/liquidGL | **1,144** | 2026-10-01 | **MIT**（API 报 NOASSERTION，LICENSE 首行实测是 `MIT License`） | JavaScript | `200` / 152,087 b |
| Glass-HQ/liquid-glass | **569** | 2026-12-03 | **MIT** | TypeScript | — |
| DnV1eX/LiquidGlassKit | **493** | 2026-01-09 | **无**（无 LICENSE 文件） | Swift | — |
| BarredEwe/LiquidGlass | **205** | **2025-12-21**（近一年未更新） | **无** | Swift | — |
| varadaraj772/css-liquid-glass | **0** | 2026-12-07 | **无** | HTML | `200` / 76,347 b |
| ashishkakkad8/AKLiquidGlassText | **1** | 2026-12-09 | **MIT** | Swift | — |
| dickwu/apple-design-skill | **7,375** | 2026-12-09 | **MIT** | JavaScript | — |

**与语料的偏差（必须记）**：
- 语料说 Glisse「2.4k Star」→ 实测 **2,431** ✓ 一致。
- 语料说 apple-design-skill「Star 数从 4.2K 到 7.2K 不一」→ 实测 **7,375**，取上沿。
- 语料说 liquidGL 参数化程度高 → 实测 LICENSE 首行确是 MIT（GitHub 归类为 NOASSERTION 是格式识别问题，**可用**）。
- **语料没说的是**：`varadaraj772/css-liquid-glass` **0 star**、**AKLiquidGlassText 1 star**、**BarredEwe 近一年未更新且无 license** —— 这三条决定了下面的结论。

### 演示站实测（全部 200，语料的 ✅ 是真的）

| 站 | 状态 | 字节 |
|---|---|---|
| liquidglass.onemorethink.dev | 200 | 66,986 |
| glisse.kelvinzhang.com | 200 | 2,658 |
| liquidgl.naughtyduk.com | 200 | 152,087 |
| liquidcss.varada.me | 200 | 76,347 |
| moelueker.com/liquid-glass | 200 | 81,377 |

---

## 二、选型对比表（用户要求格式）

**我们这边的共同现状**：`.dsGlass` = `DesignTokens.swift` 的 `DSGlassModifier`（材质+白散射+描边+高光+双层阴影，**零采样**）；Metal 折射在另一条路 `LiquidGlass.metal` + `LiquidGlass.swift:146`，默认关。

### 2.1 Web / React（12 个项目）

| 项目 | 我们的实现 | 候选方案 | 结论 | 理由 |
|---|---|---|---|---|
| **liquidGL**（naughtyduk） | `.dsGlass` 无折射；Metal 有但默认关 | WebGPU/WebGL 透镜引擎，**参数化最彻底**：`refraction 0.01` / `bevelDepth 0.08` / `bevelWidth 0.15` / `frost 0` / `interactionViscosity 0.65` / `aberration 0`(默认关) | **适配（只搬参数，不搬代码）** | ★1,144 / 2026-10-01 / **MIT** / 功能覆盖：把「边缘折射」拆成两个独立参数（全平面 offset + 边缘 bevel），正是我们缺的那层。但它是 JS+WebGPU，**代码一行都用不上** |
| **Liquid Glass UI**（bilalgursen） | 同上 | React 19 + WebGL2 真折射、20+ 组件、**官方 Skill + llms-full.txt** | **适配（只搬文档结构）** | ★3,215 / 2026-12-09（最活跃）/ **MIT** / 我们是 SwiftUI，组件用不上；但它的 `llms-full.txt`（实测 **290,938 b**）证明「单文件全量文档喂给 agent」这个模式可复制 |
| **Glisse**（0kzh） | 同上 | React，23 组件 / 4 风格，GLSL 复刻 macOS Metal | **不采用** | ★2,431 / 2026-12-01 / MIT / 功能与我们重叠（都是复刻 Metal），且它是 React 生态；语料说「反编译 macOS 着色器」在去重清单里已标存疑 |
| **liquid-dom**（AndrewPrifer） | 同上 | WebGPU + Three.js，物理准确反射/折射 | **不采用** | ★2,622 / 2026-09-06 / MIT / 依赖 Three.js 场景图，算法与 DOM 混排绑死；我们无 3D 场景 |
| **css-liquid-glass**（varadaraj772） | 同上 | 纯 CSS + SVG feDisplacementMap + Snell 色散，**零 WebGL** | **不采用** | ★**0** / 2026-12-07 / **无 License** / 星 0 + 无 license = 不能用也不值得读 |
| **hyalite**（VII-Cae） | 同上 | 纯 CSS+SVG，Chromium 可用 | **不采用** | 语料未给 star；语料自己写「其他浏览器退回普通模糊」= 不完整实现 |
| **@glass-sdk/liquid-glass** | 同上 | npm 跨浏览器 | **不采用** | ★569 / 2026-12-03 / MIT / 作者自述「Safari/移动端还糙」 |
| Cozy UI / IntelliHelper / ui-layouts / Bento-Homepage / Carousel | 同上 | 各种 React 组件库 | **不采用**（不做逐条核实，理由已足够） | 语料自己标了 Cozy UI 演示 404；其余与「React 组件库」同质，对我们 SwiftUI **零可搬性** |
| **OpenGlass UI**（moelueker） | 同上 | 40 组件 / 6 配色 / 内建 reduced-motion + forced-colors；**页面里给了一段 agent 集成约束 prompt** | **适配（只抄那段 prompt 的结构）** | 演示 200 / 无仓库 API 数据 / 它的价值是「告诉 agent 何时才上折射」，可作为我们写 AGENTS 的模板 |

### 2.2 原生 / 跨平台（**这是唯一能直接用的**）

| 项目 | 我们的实现 | 候选方案 | 结论 | 理由 |
|---|---|---|---|---|
| **BarredEwe/LiquidGlass** | `.dsGlass` 无折射 / Metal 默认关 | SwiftUI+UIKit，**Metal 实时折射**，iOS **14+** | **适配（只读算法，不抄代码）** | ★205 / **pushed 2025-12-21**（**近一年未更新**）/ **无 License**。它是全表**唯一**「iOS + Metal + 折射 + iOS14 起步」的实现，但因为无 license **代码不可用**；只能读它的 shader 思路。**结论：不值得依赖，值得读一眼** |
| **DnV1eX/LiquidGlassKit** | 同上 | iOS 13–18 回港 + iOS 26 自研重实现 | **不采用** | ★493 / 2026-01-09 / **无 LICENSE 文件** / 上一轮已判过：无 license = 不可分发 |
| **AKLiquidGlassText** | 无（我们没有玻璃文字） | iOS 26+ 的**玻璃文字**效果（字体/色调/regular-clear/逐字混合） | **不采用** | ★**1** / 2026-12-09 / MIT / 用途极窄（文字玻璃），star 1 = 无人验证；我们也没有这个需求 |
| g1455（Flutter）/ Cloudy（KMP）/ AndroidLiquidGlass（Kyant0）/ AndroidLiquidGlassView / expo-android-glass-view | 同上 | 其它平台 | **不采用（但 Cloudy 值得留意）** | 我们 iOS 壳**是 SwiftUI**，KMP 只跑引擎不含 UI；Cloudy 是 Compose KMP，UI 到不了 iOS 壳 |
| Kaset / NetNewsWire 7.0 / IINA 1.5 / Instapaper 10 | 同上 | 已上线的原生液态玻璃 App | **适配（当参考图，不抄代码）** | 语料明确说「适合截图当参考图喂给 AI」——与我们「读源码核签名」的规矩冲突（这些是闭源 App），只能看效果不能验实现 |

### 2.3 想搞懂原理（比抄代码更值）

| 资源 | 我们现状 | 候选 | 结论 | 理由 |
|---|---|---|---|---|
| kube.io《Refraction with CSS and SVG》 | 我们的 `LiquidGlass.metal` 只有 **1 种表面**（SDF 圆角矩形），`band = max(8, radius*0.9)` | 从 Snell 定律推导，给**四种表面函数**（凸圆弧 / 凸超椭圆 squircle / 凹面 / 唇边），并用 **127 次光线采样** | **适配（读，然后改 shader）** | 语料自己写了「127 次光线采样」。对照我们：**3 次色散 + 5 次模糊 = 8 次**。这不是「我们做得差」，而是「它是离线渲染、我们是每帧实时」——127 次/像素在手机上不可能。**可搬的只有「四种表面函数」这个分类，不是采样数** |
| thathtml.blog（Jared White，Liquid Aqua 纯 CSS 复刻） | 无 | 深色描边 + 垂直渐变 + `@property` | **不采用** | 纯 CSS 技巧，iOS 无对应；唯一可抄的是它的告诫「别为光泽牺牲可读性」——我们已有 `onSurfaceVariant` 对比度机制覆盖 |

---

## 三、§3 的两件事：apple-design-skill 与 llms.txt

### 3.1 apple-design-skill（dickwu）——**能装，且有用**

实测：
- GitHub **7,375 ★** / pushed **2026-12-09** / **MIT** / 语言 JavaScript
- 仓库根目录结构：`.agents/`、`.claude-plugin/`、`.cursorrules`、`AGENTS.md`、`GEMINI.md`、`SKILL.md`、`assets/`、`LICENSE`、`NOTICE.md`
- `SKILL.md` **455 行 / 32,585 字节 / 29 个一级标题**，开头 front-matter：
  > `name: apple-design` … `description: Reviews and improves iOS, macOS, and cross-platform UI/UX designs using Apple's Human Interface Guidelines. Evaluates accessibility, typography, color, layout, navigation, components, dark mode, **Liquid Glass**, and visual consistency…`
- 正文第一段自称「两个人格：一个通 HIG 的资深评审 + 一个小工作室的设计主创」

**对我们的用处（限定）**：
- 它是**评审型 Skill**（review/audit），不是「生成代码」型。我们缺的是「按 HIG 逐条对照」的检查表 —— 这个正好补上，而且它的 `description` 里**点名了 Liquid Glass**。
- **但不能直接装进我们的 CI**：它面向 Claude/Cursor 的 agent 场景（`.claude-plugin`、`.cursorrules`）。我们的三绿是 `precheck / whitelist / token-drift` 三个脚本，把 SKILL.md 当**人工跑单的检查清单**更合适。
- 建议用法：把 `SKILL.md` 的 29 个标题抽成一份 checklist，在每次 UI 改动后人工过一遍，而不是接进自动化。

### 3.2 llms.txt / llms-full.txt —— **我们完全可以做一份**

实测 Liquid Glass UI 的两个文件：
- `https://liquidglass.onemorethink.dev/llms.txt` → **200 / 9,605 字节**（索引，短）
- `https://liquidglass.onemorethink.dev/llms-full.txt` → **200 / 290,938 字节**（全量单文件）

**这个机制是什么**：在站点根放两个纯文本文件，`llms.txt` 是「目录 + 一句话 + 链接」，`llms-full.txt` 是「把所有文档拼成一个文件」。agent 抓一次就有全量上下文，不用爬 20 个页面。

**我们能做什么**（这是本轮最可落地的一条）：给自己产出一份等价的文件，喂给以后接进来的 AI/agent：
```
docs/llms/tingshu-llms.txt        ← 索引（<200 行）：模块地图 + 每个文件的职责一句话
docs/llms/tingshu-llms-full.txt   ← 全量（把 DS 令牌表 + LIQUID-GLASS-SPEC + AGENTS.md 的关键节拼起来）
```
**具体生成方案**（不新增依赖，用现有 python3）：
1. 索引部分：`AGENTS.md` 已有完整架构树，直接抽「## 15.3 架构总览」那段；
2. 令牌部分：从 `DesignTokens.swift` 用正则抽所有 `static let *: CGFloat = *`，生成「令牌名 → 值」表（**这份表目前只存在于代码里，没有文档**）；
3. 玻璃部分：把 `docs/LIQUID-GLASS-SPEC.md` 全文拼进去；
4. 行数控制在 **≤ 300 行**，超过就说明该拆了。

**为什么值得做**：我们有 64 个 Swift 文件 / 29k 行，任何新接手的 agent 都要先读一堆文件才能改对一处 UI。一份 `llms-full.txt` 能把「读 15 个文件」压成「读 1 个文件」。
---

## 四、【必答】这些项目里，有没有一个能直接改善 `.dsGlass` 的「缺折射层」？

### 4.1 直接回答

**没有。一个都没有 —— 因为我们缺的不是算法，是「启用」。**

证据链见上一轮 `docs/research/x2/research-glass.md` 缺口 3：我们的 `Shaders/LiquidGlass.metal` **已经是一个可用的真折射实现**（SDF 梯度位移 + RGB 三色散 + 5-tap 模糊），它只是被 `ting.glass.experimental.v1` 开关默认关掉（`BottomDock.swift:924–938` 的 `DockGlassStyle`）。
所以「搬一套新算法进来」不会解决任何问题 —— 装上去也还是默认关。

### 4.2 但它们给了**三样能直接改我们 shader 的东西**（这才是可搬的部分）

#### ① 色散方向反了 —— 最值钱的一条

liquidGL README 原文（`:24`，实测抓取）：
> **Chromatic Aberration** — the new `aberration` option disperses the red and blue channels either side of the refraction vector, **blue displaced further than red**, matching the way real glass disperses **shorter wavelengths more strongly**. Dispersion scales with the refraction offset, so it **concentrates at the bevelled edge and vanishes at the flat centre**. Defaults to `0` (off).

我们的 shader（`Shaders/LiquidGlass.metal:84–87`，原文）：
```metal
// RGB 色散：三个通道用不同折射强度（1.12 / 1.00 / 0.88 由调用方 dispersion 缩放）
const float2 uvR = clamp(baseUV + refractOffset * (1.0 + dispersion), lo, hi);
const float2 uvG = clamp(baseUV + refractOffset, lo, hi);
const float2 uvB = clamp(baseUV + refractOffset * (1.0 - dispersion), lo, hi);
```
→ 我们让**红位移最多**（1+dispersion），蓝最少（1−dispersion）。**物理上反了**：玻璃对短波长（蓝）折射更强。

**修法**（一行对调）：
```metal
const float2 uvB = clamp(baseUV + refractOffset * (1.0 + dispersion), lo, hi);  // 蓝多个
const float2 uvG = clamp(baseUV + refractOffset, lo, hi);
const float2 uvR = clamp(baseUV + refractOffset * (1.0 - dispersion), lo, hi);  // 红少个
```
并把 `:86-87` 上方的注释改成「蓝多红少」。**判据**：放大截图 dock 边缘，色边应是「外侧偏蓝、内侧偏红」，改前是反的。

#### ② 边缘带宽度 `band` 的公式该换

liquidGL `bevelWidth` 默认 **0.15**，文档原文（README `:225`）：**「Width of the bevel zone as a fraction of the shortest side (0–1)」** —— 即**最短边的 15%**。
我们的 `LiquidGlass.swift` 里（`maxSampleOffset` 计算处，`:123–129`）：
```swift
let band = max(8.0, radius * 0.9)
```
→ 用**圆角半径**的 0.9 倍。对 dock（h=56, radius=28）：我们的 band = **25.2pt**；按 liquidGL 口径应是 56×0.15 = **8.4pt**。
**差 3 倍** —— 这解释了为什么我们 `dispersion: 0.12` 在窄胶囊上「边缘出色边太宽」。
**修法**：`let band = min(geoShortSide * 0.15, radius * 0.9)`，其中 shortSide 取 `min(w, h)`。dock → 8.4pt。

#### ③ `strength` 该拆成两个参数

liquidGL 把折射拆成两个独立量：
| 参数 | 默认 | 文档原文（README `:222`/`:224`） |
|---|---|---|
| `refraction` | **0.01** | 「Base refraction offset applied across the pane (0–1)」——**整块玻璃的均匀偏移** |
| `bevelDepth` | **0.08** | 「Additional refraction **on the edge** to simulate depth (0–1)」——**只在边缘** |
| `bevelWidth` | **0.15** | 边缘带的宽度（最短边占比） |

我们只有一个 `strength: 0.5`（`BottomDock.swift:933`），两个效果混在一起。
**修法**：shader 里把 `refractOffset = grad * (edge * band * strength)` 改成
```metal
const float2 refractOffset = grad * (band * (flatRefraction + bevelDepth * edge));
```
参数：`flatRefraction` **0.02**（≈ liquidGL 的 0.01，手机屏小取两倍）、`bevelDepth` **0.4**（我们现有 0.5 的等效，略收一档避免边缘失真）。这样「平板区轻微位移 + 边缘强弯折」，才是玻璃的物理形态。

### 4.3 为什么 BarredEwe/LiquidGlass 不算「能用」

它是全表唯一的 **iOS + Metal + 折射 + iOS 14 起步**，理论上最贴。但实测三项否决：
1. **无 License**（GitHub API `license: null`）→ 代码不可分发；
2. **pushed 2025-12-21**，到今天**近一年未更新** → 与 iOS 26 的新 API 可能已脱节；
3. ★205 → 样本小，没人验证过。
**结论**：读它的 shader 结构可以（算法不受版权保护），但**不要引入依赖**。而我们自己的 shader 已经比它新（我们支持 iOS 17 `layerEffect`）。

---

## 五、Top 5（按投入产出比）

| # | 动作 | 投入 | 产出 | 依据 |
|---|---|---|---|---|
| 1 | **色散方向对调**（红↔蓝） | `LiquidGlass.metal:85–87` 两行对调 | 玻璃色边从「物理错」变成「物理对」，放大看边缘立刻不同 | liquidGL README `:24` 明文「blue displaced further than red」 |
| 2 | **`band` 改 0.15×最短边** | `LiquidGlass.swift` 一行 + 传 shortSide | 边缘折射带从 25.2pt 收到 8.4pt，色边不再糊成一片 | liquidGL `:225`「fraction of the shortest side」 |
| 3 | **`strength` 拆成 flat + bevel** | shader 一行 + 2 个参数 | 玻璃从「一圈糊」变成「平板微移 + 边缘强折」 | liquidGL `:222/:224` 的 0.01 / 0.08 分离 |
| 4 | **做一份自己的 `llms-full.txt`** | 1 个 python 脚本，≤300 行 | 新 agent 接手不用读 15 个文件；**令牌表目前只存在于代码里** | Liquid Glass UI 的 290,938 b 单文件验证了模式 |
| 5 | **把 apple-design-skill 的 29 个标题抽成 checklist** | 一次性人工提取 | UI 改动后有 HIG 对照表；它 `description` 点名 Liquid Glass | ★7,375 / MIT / 2026-12-09 |

**不建议做**：引入 BarredEwe/DnV1eX（无 license）、搬 kube.io 的 127 次采样（离线渲染，实时做不到）、接 Cozy UI / IntelliHelper（React 组件，SwiftUI 零可搬性）。

---

## 六、抓不到 / 存疑

- `varadaraj772/css-liquid-glass` 与 `hyalite` 的 star：前者实测 **0**，后者**语料未给**且我未单独核实。
- Cozy UI 演示地址：语料自己标「打开为 404（可能已改名）」，我未再追（React 组件对本项目零价值）。
- liquidGL 的 `aberration` 具体默认值：README 只说「Defaults to `0` (off)」，**未给数值范围**。