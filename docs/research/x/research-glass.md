# Liquid Glass 技术实现：从 X 语料到我们的 DS.Glass

> 语料：`docs/research/x-corpus/`（173 帖全文 1465 行 / 去重清单 373 行 / 分类汇总 143 行）。
> 代码行号为 2026-12-10 04:00 工作树。规范原文出处：@motion_conquest 2026-09-25 `status/2103510103622308152`，Prompt 回复 `status/2103777971534495911`，完整版收录在 `X-汇总-去重清单.md` 第 96–123 行。

---

## 一、先回答那个核心问题：我们的 `.dsGlass` 是透镜还是毛玻璃？

**结论：是「毛玻璃 + 玻璃装饰」，不是透镜。** 按 `DesignTokens.swift` 里 `DSGlassModifier` 的实际实现逐层拆：

| 层 | 我们有的是什么 | 代码 | 是不是「透镜」的成因 |
|---|---|---|---|
| 1 底材质 | 系统 `Material`（ultraThin / regular / thick） | `Glass.blur(_:)` → `material.swiftUI` | ❌ 这是「毛玻璃」，只会模糊，不会弯折背景 |
| 2 内散射 | 白色线性渐变 上0.22/0.04→clear | `Glass.fill(material:scheme:contrast:)` | ❌ 只是在玻璃**上面**加了一层白，不采样背景 |
| 3 描边 | 1pt 上亮下暗的渐变**描边** | `Glass.edge(for:scheme:contrast:)` | ❌ 是「画」出来的边，不是背景被弯折的结果 |
| 4 高光 | 顶部一条 1pt 胶囊亮线，`blur(0.5)`，`offset y=1` | `Glass.specular(for:scheme:contrast:)` | ⚠️ 形状对，**方向与位置不符合规范**（见第 4 条） |
| 5 阴影 | main 黑18% r12 y6 + contact 黑8% r2 y1 | `Glass.shadow()` | ⚠️ 有双层，**数值与规范差很多**（见第 5 条） |
| 6 折射 | **完全没有** | — | ❌ 缺这一层，所以整体永远到不了「透镜」 |

**「透镜」那层我们其实有，但不在 `.dsGlass` 里**：`LiquidGlass.swift` 的 Metal `layerEffect` 路径（`ShaderLibrary.liquidGlass`，参数 `strength: 0.5 / dispersion: 0.12 / frost: 0.12`）是**真折射**——
它采样 Glass 之下的已渲染内容做 SDF 弯折 + RGB 色散，这正是 @thetirthparmar 2026-06-25 `status/2070221314041036928` 说的「real WebGL refraction, chromatic aberration, **not usual backdrop-filter css hack**」。

**所以现状是**：
- 默认路径（全仓 15 处 `.dsGlass`）= backdrop-blur hack，**正是语料里被点名批评的那一类**；
- 实验路径（3 处 `.liquidGlass`）= 真透镜，但被 `ting.glass.experimental.v1` 开关默认关闭（`MiniPlayerBar.swift:246` 注释：layerEffect 太慢、掉帧）。

**差的是哪几层**：第 6 层（折射）整层缺失；第 4、5 层（高光方向、阴影数值）**方向与量级不对**；第 2 层在浅色模式下**超出规范上限**。

---

## 二、10 条 Apple 规范 × 我们现状

| # | 规范原文 | 我们现状（文件:行号） | 判定 | 修法（带数值） |
|---|---|---|---|---|
| 1 | Liquid Glass **is a lens, not frosted plastic** | `.dsGlass` 只有 Material 模糊，无折射：`DesignTokens.swift` `Glass.blur` + `Glass.fill` | **违反** | 两条路：① 把 `liquidGlass` 的实验开关按机型分级默认开（A15 及以上默认开，A14 及以下保持关）；② 若坚持零 GPU，则不要叫它 Liquid Glass，UI 文案改「磨砂面板」 |
| 2 | refracts the wallpaper, **bending strongest at the rim** | Metal 路径有：`LiquidGlass.swift:148` `ShaderLibrary.liquidGlass` 的 SDF 边缘弯折，`strength: 0.5`；`.dsGlass` 无 | **半成品** | 已达标但默认关。若要开：`strength 0.5` 保持（实测这是「看得出弯折」的下限，见 `BottomDock.swift:933` 注释），`dispersion` 从 **0.12 → 0.08**（0.12 在窄胶囊上边缘会出色边） |
| 3 | Light frosting and **10-16% white tint** | `Glass.fill` 浅色顶 **0.22**、深色 0.10；`Glass.fill(material:scheme:contrast:)` 同值 | **浅色超限** | 浅色 0.22 → **0.14**（区间中值），深色 0.10 保持；中点 0.04 → **0.03**。位置：`DesignTokens.swift` `fill(material:scheme:contrast:)` 的 `top`/`mid` 常量 |
| 4 | **1px specular rim lit top-left**, fainter counter-highlight bottom-right | `Glass.specular` 是**顶部居中**一条水平胶囊线（`.padding(.horizontal, specularInset)`），无左上偏置；`Glass.edge` 是上→下渐变，**没有右下反高光** | **方向错** | ① `specular` 改为**左上**起：把水平居中的胶囊线换成 `LinearGradient(leading .白0.5 → trailing .白0.05)` 的 1pt 描边，`specularInset` 保留（对超大圆角夹到 8pt）；② 新增右下反高光：同一条 1pt 描边，透明度 **0.18**（= 主高光的 36%），`rotationEffect(.degrees(180))` 复用同形状 |
| 5 | Soft contact shadow **0 10 30 at 12% black** | `Glass.shadow()`：main 黑 **0.18 / r12 / y6**，contact 黑 **0.08 / r2 / y1** | **数值不符** | main → `黑 0.12 / radius 30 / y 10`（逐字对齐规范）；contact 保持 `0.08 / r2 / y1`（规范没给第二层，这层是我们自己的「接触阴影」，保留）。位置 `DesignTokens.swift:451-453` |
| 6 | **Glass never sits on glass** | 见第三节，**4 处违规** | **违反** | 见第三节逐条修法 |
| 7 | Corners concentric: **inner = outer − padding** | 工具已存在：`Glass.radius(for:padding:)`（`DesignTokens.swift:459`，公式 `containerRadius - padding`）与 `Radius.concentric(inner:padding:)`（`inner + padding`）。实际只用了 **4 处**（`HomeView:243/248`、`BottomDock:393`、`PlayerView:382`），而玻璃调用点有 **18 处** | **半成品（工具在、未普及）** | 把所有「玻璃容器内含圆角子元素」的地方改为调 `Glass.radius(for:padding:)`，不要各自写 `±常数`。优先级：`BottomDock` 透镜（已做）、`MiniPlayerBar` 播放键（`radius: DS.Radius.full` 属于胶囊，无需改）、`AnchorProfilePage` 选中 chip（**未做**，见第 6 条） |
| 8 | On press glass **lifts and swells scale 1.06-1.12, never shrinks** | `PlayerView.swift:2631` `scaleEffect(isPressed ? **0.95** : 1)`；`CategoryTiles.swift:113` **0.96**；`MultiSourceSearch.swift:461` **0.97** | **方向反了（3 处）** | 全部改成 **1.06**（区间下限，手机上 1.06 已明显；1.12 在 44pt 按钮上会晃）。`PlayerPressButtonStyle` 同时加 `.brightness(isPressed ? 0.06 : 0)` 模拟「rim 变亮」。**注意**：`ios_shellApp.swift:108` 的 `scaleEffect(showFullScreen ? 0.96 : 1)` 是**整页后退**，不是按压，**不要改** |
| 9 | Sliders **thicken when grabbed** and rubber-band past limits | `PlayerView.swift:433` `onEditingChanged` 只用来提交 seek，**轨道固定 3pt**（`:366` `.frame(height: 3)`）。无 grab 态、无越界橡皮筋 | **缺失** | ① grab 态：`@State private var sliderGrabbed`，`onEditingChanged` 里置位 → 轨道高 **3 → 6pt**，`DS.Motion.snappy`（0.28/0.9）；② 越界橡皮筋：`Slider` 封顶在 0…1，需要「拖过头」得自绘。**建议不做**（见第四节） |
| 10 | Tab bar selection is a glass droplet that **magnifies icons under it** while dragged | `BottomDock` 的透镜是**玻璃胶囊**（`BottomDock.swift:428`），拖动时只跟手 + `scaleEffect(x:1.09, y:0.85)` 形变（`:440` 附近），**没有任何放大** | **缺失** | 真「放大镜」需要采样透镜下方内容 → 只能用 `layerEffect`，撞「每屏 ≤2 个」红线且 dock 常驻。**替代方案**：拖动时对被覆盖的那个 tab 图标做 `scaleEffect(1.12)` + 其余 `0.94`（纯 transform，零 GPU），位移超过半格时切换目标。参数：`1.12 / 0.94`，`DS.Motion.snappy` |
---

## 三、「Glass never sits on glass」全仓扫描

扫描口径：18 处玻璃调用点（15 `.dsGlass` + 3 `.liquidGlass`），逐个判定其**父容器是否也是玻璃**。

| # | 位置 | 是什么 | 父容器 | 判定 |
|---|---|---|---|---|
| 1 | `BottomDock.swift:428` `.dsGlass(.control)` | dock 选中透镜 | **是**：dock 胶囊本身就是玻璃（`:933/935`） | **违规** |
| 2 | `BottomDock.swift:599` `.dsGlass(.elevated)` | 中间圆形播放键 | **是**：同一个 dock 胶囊内 | **违规** |
| 3 | `AnchorProfilePage.swift:336` `.dsGlass(.control)` | 分段控件**选中** chip | **是**：`:346` 整个分段控件 `.dsGlass(.container)` | **违规** |
| 4 | `MiniPlayerBar.swift:133` `MiniGlass(enabled: drawsOwnGlass, …)` | 迷你条里的播放键 | **条件性**：`drawsOwnGlass == true` 时，条自身也是玻璃（`:254/256`） | **条件性违规** |
| — | `PlayerView.swift:344/359/375/517/557` | 顶栏/主键/传输键 | 否：页面底是 `scrimDeep + surfaceDim` **不透明** | 合法 |
| — | `AlbumView.swift:346` | 下载 toast 浮层 | 否：浮在列表上 | 合法 |
| — | `SourcesView.swift:332` / `MultiSourceSearch.swift:459` | Menu 的 label | 否：页面底 | 合法 |
| — | `BottomDock.swift:933` / `MiniPlayerBar.swift:254` | 条/胶囊本体 | 否：浮在页面上 | 合法 |

**修法（按规范「glass never sits on glass」）**：

- **违规 1（dock 透镜）**：透镜不该是玻璃，它是「选中态的高亮块」。改为 **无材质、只有主色 tint + 内描边**：
  `.fill(DS.Palette.primaryContainer.opacity(0.18))` + `.overlay(Capsule().strokeBorder(DS.Palette.primary.opacity(0.55), lineWidth: 1))`，去掉 `dsGlass`。视觉上仍是「浮起的选中块」，但不再叠第二层模糊。
- **违规 2（dock 播放键）**：播放键要「凸出」，但它的玻璃是叠在 dock 玻璃上的。改为 **实心主色圆**（`Circle().fill(DS.Palette.primary)`）+ 同样的 dual shadow（`Glass.shadow()`），不再用 `dsGlass(.elevated)`。凸出感由阴影和直径（48pt）建立，不靠第二层玻璃。
- **违规 3（分段控件选中 chip）**：选中 chip 改为 `DS.Palette.primary.opacity(0.16)` 填充 + 1pt 描边，去掉 `dsGlass`。
- **违规 4（迷你条播放键）**：`MiniGlass(enabled: drawsOwnGlass, …)` 的 `enabled` 改成**恒 false**，播放键用 `Circle().fill(DS.Palette.primaryContainer)`（`:136` 的 `else` 分支已经在这么做，直接走它）。

**为什么必须改**：两层玻璃叠起来，下层已经有 0.22 白散射 + 1pt 描边，上层再叠一层模糊 + 又一条描边 → 描边变成 2px、「白蒙蒙」翻倍，正是 @motion_conquest 在 Banned 里写的 *「glass on glass」*。

---

## 四、语料里可引用、但**不适合我们**的做法（以及为什么）

| 做法 | 出处 | 为什么不适合 |
|---|---|---|
| SVG `feImage` displacement map + 三次 `feDisplacementMap` 做色散边 | @twoclipping 2026-09-26 `status/2103835273813496100`，`X-汇总-去重清单.md` 第 141 行 | 这是**网页 SVG 滤镜**管线，iOS 没有等价实现；我们的等效物是 Metal `layerEffect`，且已被证明在 dock 常驻时掉帧（`MiniPlayerBar.swift:246` 注释）。 |
| WebGL2 shader 全站玻璃（23 组件 / 4 种风格） | @kelvinzhg 2026-11-30 `status/2127449712064172086`；@bilalgursen777 2026-11-23 `status/2124806474492723244`（`X-173帖全文.md:1252`、`:1185`） | WebGL 是**网页**渲染管线；iOS 上对等的是 Metal，但我们红线「每屏 ≤2 个 layerEffect」，全站玻璃必然超预算。 |
| 120Hz WebGL 液态玻璃（OffscreenCanvas 绕过 Safari 60Hz） | @ridafkih `status/2122834693611819451`，`X-汇总-去重清单.md` 第 56 行 | 解决的是**Safari 的 60Hz 上限**；iOS 原生没有这个问题（ProMotion 自动），该方案零收益。 |
| Sliders 越界橡皮筋（拖过 0/1 仍有阻尼位移） | @motion_conquest `2103777971534495911` `<direction>` | 我们的播放进度条是**系统 `Slider`**（`PlayerView.swift:451`），要越界效果必须换自绘控件，代价 >> 收益；而 seek 越界本身无意义（不能拖到 >100%）。 |
| Tab 透镜**放大**下方图标 | 同上 `<direction>` | 真放大要采样透镜下方内容 → 又一个 `layerEffect`，dock 常驻 = 每帧全采样。已给纯 transform 替代（第 10 条）。 |
| 16 秒无缝循环 / 32 拍分镜的 motion reel | @motion_conquest `2103510103622308152` | 那是**演示视频**的制作流程（1440×1440 / 60fps / 按 BPM 排节拍），不是 App 运行时逻辑。 |

---

## 五、按投入产出比排序的 Top 5

| # | 动作 | 投入 | 产出 | 依据 |
|---|---|---|---|---|
| 1 | **按压方向改回来：0.95/0.96/0.97 → 1.06** | 3 个文件各 1 行 + 加 `.brightness(0.06)` | 直接对上规范第 8 条；当前「按下变小」是**方向性错误**，用户能感觉到但说不出 | 规范原文 *「never shrinks」* |
| 2 | **拆掉 4 处 glass-on-glass** | 4 处，每处删一个 modifier + 换实心填充 | 消除「白蒙蒙 + 双描边」，是规范里 **Banned 首位** | 第三节 |
| 3 | **浅色 tint 0.22 → 0.14** | 1 处常量 | 落进规范 10–16% 区间；浅色模式下玻璃不再发灰 | 规范第 3 条 |
| 4 | **主投影 0.18/r12/y6 → 0.12/r30/y10** | 1 处 `Glass.shadow()`（**全 App 玻璃同时受益**） | 一处改动，18 个玻璃调用点全部跟上，最省力的规范对齐 | 规范第 5 条 |
| 5 | **specular 改左上 + 补右下反高光** | `Glass.specular` 一处重写，约 30 行 | 补上规范第 4 条的两个方向性缺失 | 规范原文 *「lit top-left, fainter counter-highlight bottom-right」* |

**不建议做**：第 9 条（滑块越界橡皮筋，要换掉系统 Slider）、第 10 条的「真放大镜」（撞 layerEffect 预算）。

---

## 六、抓不到 / 存疑（如实列出）

- 规范来自 @motion_conquest 的 Prompt 文本（`X-汇总-去重清单.md:96–123`），**不是 Apple 官方文档**。它是「照着 Apple 观感写的创作 brief」，数值（10–16% 白、0 10 30 at 12% black、1.06–1.12）**没有 Apple 文档出处**，只能当设计目标。
- @kelvinzhg 的「反编译 macOS 着色器、GLSL 1:1、120fps」说法，去重清单第 11 行已标注**存疑**（仓库里看不到 GLSL/WebGL 文件，实际是 SVG 滤镜 + CSS），本次未采用该结论。
- @AndrewPrifer 2026-05-20 `status/2056923983581446529`（`X-173帖全文.md:159`）只提到 *「Dynamic refraction and reflection」* 一句，**无可提取参数**。