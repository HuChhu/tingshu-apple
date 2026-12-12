# 仓库核定：Swift/iOS + 玻璃类（16 个）

> 核实方式：GitHub API 被限流后用 **HTML 页面 + commits/HEAD.atom + raw.githubusercontent** 三路实测（全部走代理）。
> star 取自页面的 stargazerCount 字段；license 取自 **LICENSE 文件首行**（不用 GitHub 归类，它会把 MIT 误报成 NOASSERTION）；
> 最近提交取自 atom feed 的 updated 时间；类型取自仓库根有没有 Package.swift / package.json / index.html。
> 核实时间 2026-12-10 06:10。**总共 72 个仓库，本轮只覆盖分给我的 16 个**（Swift/iOS 4 个 + 玻璃类 12 个）。

---

## 一、核定表

| 仓库 | ★ | License（实测首行） | 最近提交 | 类型 | 一句话 | 判定 |
|---|---|---|---|---|---|---|
| **ashishkakkad8/AKLiquidGlassText** | 1 | **MIT**（GitHub 页面误报 NONE） | 2026-12-09 | **Swift Package** | iOS 26+ 系统玻璃**文字**效果（regular/clear + 逐字混合） | **结构可抄** —— 唯一能直接 import 的 Swift 包，但只做文字、★1 无验证；读 API 形态即可，不引依赖 |
| **qgpuerr/WindowMask** | 1 | **无 LICENSE** | 2026-10-12 | Xcode 工程 | 窗口遮罩 | **不可用**（无 license = 默认保留所有权利）+ ★1 |
| **Kelsiito/clipboard** | 3 | **MIT** | 2026-08-10 | Xcode 工程 | macOS 剪贴板管理器 | **不适用** —— macOS 用 NSPasteboard，我们是 iOS 的 UIPasteboard，零可搬 |
| **naughtyduk/liquidGL** | **1,144** | **MIT** | 2026-10-01 | 单文件 WebGL/WebGPU | 透镜引擎，参数化最彻底 | **参数可抄** —— 见第二节，唯一成套默认值 |
| **kubai087/glasswork** | 134 | **MIT** | 2026-11-05 | package.json + index.html | Lumno 新标签页的玻璃材质 Playground | **参数可抄** —— 第二份成套参数表 + 我们没有的「15 点背景采样」 |
| **VII-Cae/hyalite--liquid-glass** | 286 | **MIT** | 2026-09-11 | package.json | 纯 SVG 滤镜的真折射，零 WebGL | **参数可抄** —— 把「bevel 宽度 / 玻璃厚度」的演进写成了具体数字 |
| **zanwei/glass-icon-reveal** | 33 | **MIT** | 2026-10-23 | 单文件 WebGL | 水滴凝聚→玻璃砖→折射 logo | **参数可抄** —— 暖线 + 青色渗色 = 我们没有的色温分离 |
| **bilalgursen/liquid-glass** | **3,263** | **MIT** | 2026-12-09 | package.json | React 19 + WebGL2 真折射，20+ 组件 | **结构可抄** —— 组件用不上，但 llms-full.txt（290,938 字节）+ 官方 Skill 是成熟范式 |
| **Glass-HQ/liquid-glass** | 569 | **MIT** | 2026-12-03 | package.json | 跨浏览器 npm 包 | **参数可抄**（低优先）—— 作者自述 Safari/移动端还糙，只能当交叉验证 |
| **0kzh/glisse** | **2,433** | **MIT** | 2026-12-01 | package.json | React，23 组件 / 4 玻璃风格 | **不适用** —— React 生态，与 liquid-dom 重叠；反编译 macOS Metal 的说法语料里已标存疑 |
| **AndrewPrifer/liquid-dom** | **2,622** | **MIT** | 2026-09-06 | package.json | WebGPU + Three.js，物理准确反射/折射 | **不适用** —— 绑 Three.js 场景图，我们无 3D 场景 |
| **shuding/liquid-glass** | 1,249 | **MIT** | 2026-03-26（八个月未更新） | 无 manifest | 最早期 SVG 滤镜 demo | **不适用** —— README 仅 393 字节，概念验证不是实现 |
| **rdev/liquid-glass-react** | **6,915** | MIT 式（LICENSE 无 SPDX 头，正文是 Permission is hereby granted…） | **2025-06-13**（一年半未更新） | package.json | 最早的 Web 版之一 | **不适用** —— ★最高但最老，已不反映 iOS 26 观感 |
| **likeyun/liKeYun-Liquid-Glass-UI** | 7 | **MIT** | 2026-12-02 | package.json + index.html（**是 JS 不是 Swift**） | 国产玻璃 UI | **不适用** —— ★7，且是网页实现 |
| **varadaraj772/css-liquid-glass** | **0** | **无 LICENSE** | 2026-12-07 | index.html | 纯 CSS + SVG feDisplacementMap | **不可用**（无 license）+ ★0 |
| **paper-design/liquid-logo** | **1,576** | **PolyForm Shield 1.0.0**（**不是开源许可**） | 2026-04-20 | package.json | 液态 logo | **不可用** —— PolyForm Shield 明确禁止用于与许可方竞争的产品；★高不代表能用 |

**统计**：直接可用 **0** ｜ 参数可抄 **5**（liquidGL / glasswork / hyalite / glass-icon-reveal / Glass-HQ） ｜ 结构可抄 **2**（AKLiquidGlassText / bilalgursen） ｜ 不适用 **7** ｜ 不可用 **3**（WindowMask / css-liquid-glass / liquid-logo）。

---

## 二、【必答 2】参数表汇总

### 2.1 liquidGL（唯一一份完整默认值，README 实测）

| 参数 | 默认 | 文档原文 |
|---|---|---|
| refraction | **0.01** | Base refraction offset applied across the pane (0–1) |
| bevelDepth | **0.08** | Additional refraction on the edge to simulate depth (0–1) |
| bevelWidth | **0.15** | Width of the bevel zone as a fraction of the shortest side (0–1) |
| frost | **0** | Subtle blur radius in px. 0 = crystal clear |
| aberration | **0**（默认关） | 红蓝分置折射向量两侧，blue displaced further than red |
| interactionViscosity | **0.65** | 指针移动后液体表面跟随/收敛的速度 |
| tilt / tiltFactor / tiltEase | false / **5** / **400ms** | 悬停倾斜 |

### 2.2 glasswork（第二份成套参数，README 第 48–51 / 84–89 行）

| 参数 | 值 | 说明 |
|---|---|---|
| rim | **40** px | 最大边缘宽度；小元素降到**最短边的 1/3.5** |
| edge | **1.1** | 边缘偏移 = rim 宽度的 1.1 倍 |
| power | **2.6** | 折射向中心衰减的幂次 |
| dispersion | **0.15**（±15%） | 红相对蓝的额外偏移 |
| 浅色 tint | white **6%–22%** | |
| 深色 tint | rgb(30 30 34) **16%–38%** | |
| blur | **2px** | 只模糊 2px，靠 saturate/brightness 提亮，玻璃才是清的不是奶的 |
| saturate | **180%**（浅）/ **160%**（深） | |
| brightness | **1.06**（浅）/ **0.8**（深） | |
| 背景亮度采样 | **15 点**，均值 **< 0.5** 切深色玻璃 | 我们没有 |

### 2.3 hyalite（厚度/斜面演进，README 实测）

| 版本 | bevel / glass |
|---|---|
| 0.1.0 | **25px over 10px** |
| 0.3.1 | **28 over 19** |
| 当前 | **37 over 59** |
| 回退 | backdrop-filter 默认 **blur(6px)** |

### 2.4 我们自己的现状（LiquidGlass.swift + LiquidGlass.metal）

| 我们的量 | 值 | 对应业界参数 |
|---|---|---|
| strength | **0.5**（BottomDock.swift:933） | ≈ liquidGL refraction + bevelDepth 合并 |
| dispersion | **0.12** | glasswork **0.15** / liquidGL aberration 默认 0 |
| frost | **0.12**（系数） | liquidGL frost 是 px；glasswork **2px** |
| band | max(8, radius*0.9) → dock 上 **25.2pt** | liquidGL bevelWidth 0.15×最短边 → **8.4pt** |
| 边缘偏移倍率 | **无**（band 一个量） | glasswork edge = **1.1 × rim** |
| 衰减幂次 | **无**（直接用 SDF edge） | glasswork power = **2.6** |

---

## 三、【必答 1】有没有算法能改进我们的 LiquidGlass.metal

**结论：没有任何一份代码能直接用**（16 个里 13 个是 JS/TS/WebGL/WebGPU/SVG，**0 个是 Metal**）。
**但有三条算法能在我们 shader 里各改一行**：

### ① 折射衰减该加幂次（glasswork power 2.6）
我们现在（LiquidGlass.metal:77）：
```metal
const float2 refractOffset = grad * (edge * band * strength);
```
edge 是 SDF 边缘因子，**线性**衰减。改为：
```metal
const float2 refractOffset = grad * (pow(edge, 2.6) * band * strength);
```
效果：折射集中到边缘一圈、中间更平 —— 这是「透镜」和「整块糊」的分界。

### ② 边缘宽度与偏移倍率该拆开（glasswork rim 40 / edge 1.1×）
我们只有 band 一个量（既当宽度又当强度）。改法：LiquidGlass.swift 里
```swift
let rim  = min(w, h) * 0.15      // 最短边 15%
let band = rim * 1.1             // 偏移倍率
```
dock（56pt）→ rim **8.4pt**、band **9.24pt**（现在 25.2pt）。

### ③ 色散方向：两个源明确对立，物理站在 liquidGL 一边

| 源 | 原话 | 物理对吗 |
|---|---|---|
| liquidGL README:24 | blue displaced further than red, matching the way real glass disperses **shorter wavelengths more strongly** | ✅ 对（n(蓝) > n(红)） |
| glasswork README:35 | **Red is shifted slightly more than blue**, which produces dispersion | ❌ 错（常见网页实现错误） |
| **我们**（LiquidGlass.metal:85–87） | uvR 用 1+dispersion、uvB 用 1−dispersion → **红多** | ❌ 与 glasswork 同错 |

所以这条**不是我的猜测，而是两个参考实现明确对立、由斯涅尔定律判定**：短波折射率更大 → 蓝位移更多。改法就是两行对调。

---

## 四、【必答 3】我们没实现、但物理上正确的效果

| 效果 | 谁在做 | 我们现状 | 物理依据 | 该不该做 |
|---|---|---|---|---|
| **菲涅尔反射** | 我们只有 rim = pow(edge, 2.2) 的亮度叠加 | ❌ 只按「离边缘多近」加亮，**不按入射角** | R = R0 + (1−R0)(1−cosθ)^5 | **该做**（+1 行）：把 rimAmount 里的 0.18*topBias 换成与视角相关的项 |
| **环境光遮蔽 / 放大处变暗** | hyalite：the edge pulls the world inward…**darkens where it magnifies** | ❌ 只有加法（rim 亮），没有减法 | 透镜边缘压缩背景，周边等效被遮挡 | **该做** |
| **色温偏移（暖边 + 青渗）** | zanwei/glass-icon-reveal：a **warm line** and a **cyan** color bleed | ❌ 只做纯 RGB 通道位移 | 玻璃对不同波长吸收/散射不同，边缘常呈暖冷分离 | **该做**（把 RGB 位移换成暖通道 +1、冷通道 −1） |
| **背景亮度自适应** | glasswork 采 15 点，均值 < 0.5 切深色 | ❌ 只跟 colorScheme | 非光学，是观感 | 可选（我们已有 onSurfaceVariant 对比度机制） |
| **背后内容实时采样** | hyalite / liquidGL 都采元素背后 | ✅ layer.sample 已在采 | — | 已有 |

---

## 五、抓不到 / 未核实（如实列出）

- **语言字段**：GitHub API 限流（API rate limit exceeded），我改用「根目录有无 Package.swift / package.json / index.html」判类型，**不是 GitHub 语言统计**，所以表里写「类型」不写「语言」。
- WindowMask / Kelsiito/clipboard / shuding/liquid-glass 根目录没有 manifest：前两个可确认是 Xcode 工程（Swift），shuding 判不了。
- paper-design/liquid-logo 实现未读（PolyForm Shield 已否决可用性）。