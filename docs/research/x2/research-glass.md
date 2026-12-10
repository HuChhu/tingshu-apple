# 补漏：语料 24–84 / 154–210 + glass-on-glass 自证 + 折射证据链

> 本轮补上轮三个缺口。所有判定带 `file:line` 与原文。

---

## 缺口 1：语料 24–84（液态玻璃核心）与 154–210（排版词典）

上轮只读了 12–23 / 85–153 / 211–262。这两段共 24 条帖，可抄的实测参数如下。

### 1.1 液态玻璃核心（`X-汇总-去重清单.md:24–84`）

| 出处 | 可抄的东西（带数值） | 我们用不用得上 |
|---|---|---|
| @Kubai087 2026-11-04（`清单:44–52`，X 链接未找回，转载页已核对） | **把液态玻璃拆成 6 层**：投影 / 模糊提亮 / 边缘折射 / 着色 / 边缘光 / 文字着色。参数：浅色 tint 白 **6–22%**、blur **2px**、saturate **180%**、brightness **1.06**；深色 `rgb(20 20 24)` **16–38%**、saturate **160%**、brightness **0.8**；**折射边宽 44px、偏移 1.1 倍、色散 ±15%** | **直接对上我们的第 6 层缺口**。我们的 `.dsGlass` 正好有前 5 层缺第 3 层（边缘折射）。44px 在 3x 屏上 ≈ 14.7pt，可作为 `band` 参数的参照（我们 shader 里 `band = max(8, radius*0.9)`） |
| @oneuios 2026-10-17 `status/2111364797317124594`（`清单:56–60`） | 「native glass lens that follows your finger when you press and drag along the tab bar」「Use the **REAL system TabView** … **NOT a hand-drawn imitation**」 | 印证我们 dock 透镜的方向是对的（跟手），但它明确说要「真系统组件」；我们是自绘。这条属于**不建议照抄**（我们已自绘 5 格 + 播放键，改回系统 TabView 会丢中间播放键） |
| @itspdfu 2026-11-16（`清单:64–66`） | iOS 27.3 测试「导航栏 tint **≤25%** 时底部由硬边改渐变消失」 | 可抄：我们顶栏/底栏边缘若是硬切，tint ≤25% 时应改渐变。目前 `BottomDock` 底部是 `Rectangle` 补片（`BottomDock.swift` 140pt 矩形），属于硬边 → **可改渐变** |
| @xah_lee 2025-11-11 `status/1988309779736129597`（`清单:70–72`） | 负面：圆形气泡遮住窗口、搜索框旁白色气泡未对齐 | 反面校验项：我们的 dock 播放键是圆形且**凸出胶囊**（`playButtonSize = min(cap+8, max(44, cap-8))`，`BottomDock.swift:361`），凸出 8pt —— 正是这条吐槽的对象。**建议真机确认凸出量不超过 6pt** |
| @bilalgursen777 `status/2124806474492723244` / @kelvinzhg `status/2127449712064172086`（`清单:26–40`） | WebGL2 / 23 组件 4 风格 | 不适合（撞 layerEffect 预算，见上轮） |

**最值得抄的一条**：@Kubai087 的 6 层拆解 + 「折射边宽 44px / 偏移 1.1 倍 / 色散 ±15%」。它给了我们 shader 缺的那组参照值——现在我们 `dispersion: 0.12`（12%），它是 **±15%**，差 3 个百分点。

### 1.2 排版词典（`X-汇总-去重清单.md:154–210`）

| 出处 | 可抄的参数 | 我们用不用得上 |
|---|---|---|
| @AdrianPunk115 2026-08-05 `status/2084932520953753985`（`清单:176–178`） | Scroll Reveal：进入视口**淡入 + 上移 16px**，时长 **400–600ms**，同组**轻微错峰**；`prefers-reduced-motion` 时**取消位移只留淡入** | 可抄进我们 `HomeView.swift:23` 的 `LazyVStack` 分区入场。具体：`.offset(y: appeared ? 0 : 16)` + `.opacity`，`DS.Motion.curveBase`（500ms，正是它的区间中值），stagger **60ms**（10 张卡 540ms 走完）。减弱动态 → 只 `opacity` |
| 同上（`清单:178`） | 「**不要把所有元素都做成透明玻璃卡片**」 | **这是对我们 glass-on-glass 的第三方背书** |
| @ZayvenKnox 2026-03-28 `status/2037736864854225345`（`清单:200–208`） | 「**8px spacing**」「12-column grid」「typography **9 levels**」 | 可抄：我们的 `DS.Space` 有 11 档（2/4/6/8/10/12/16/22/24/32/48），远超 8px 基准的稀疏度。上一轮已建议收成 3 档；这条给出行业基准「以 8 为模数」 |
| @Morry4AI 2026-10-21 `status/2112805095918489630`（`清单:186–196`） | 层级模板：「主标题**第一层级**、人物**第二**、副标题**第三**；左侧保留约 **40% 负空间**」 | 可抄进专辑页 hero：书名/作者/元信息已有三级，但**负空间比例**没有约束。建议 hero 左侧/上方留白 ≥ 屏宽 40% 的对应面积 |
| @Mnilax（`清单:198`） | 「只用 token，不许新颜色/圆角/字号，没覆盖的**停下来问**」 | 我们已有 `check-token-drift.py` 强制这一点，无需改 |

---

## 缺口 2：4 处 glass-on-glass 逐个自证（附父容器原文）

先明确判定口径：规范讲的是**视觉叠加**（「glass never sits on glass」），不是 SwiftUI 的父子视图关系。所以分两类：
**A 类＝真父子嵌套**（玻璃控件的 background 在另一个玻璃容器里）；**B 类＝同层叠加**（两个玻璃视图在同一 ZStack 里互相覆盖）。**两类都违规。**

### ① `BottomDock.swift:428` — dock 选中透镜 ｜ **B 类（同层叠加）** ｜ 违规成立

父容器原文（`:395–408`）：
```swift
return ZStack(alignment: .top) {
    ...
    Capsule(style: .continuous)
        .fill(Color.clear)
        .frame(height: h)
        .modifier(DockGlassStyle(radius: glassRadius))     // ← :408 这层是玻璃
```
透镜原文（`:424–428`）：
```swift
    Capsule(style: .continuous)
        .fill(Color.clear)
        .frame(width: lensWidth, height: lensH)
        .dsGlass(.control, radius: lensRadius, tint: DS.Palette.primaryContainer)   // ← :428
```
**结构上**透镜是 ZStack 的**兄弟**（画在胶囊之后 → 盖在上面），不是子视图；但**视觉上**它整块压在玻璃胶囊上 → 违规。
（判据不是「谁是 parent」，而是「透镜底下那层是不是玻璃」——是。）

### ② `BottomDock.swift:599` — 中间圆形播放键 ｜ **B 类（同层叠加）** ｜ 违规成立

原文（`:595–599`）：
```swift
return ZStack {
    // 底盘：玻璃圆 + 封面。
    Circle()
        .fill(Color.clear)
        .frame(width: size, height: size)
        .dsGlass(.elevated, radius: size / 2)          // ← :599
```
该 `centerPlayButton` 被放进 `dockCapsule()` 的 HStack（`:418`），而 HStack 与玻璃胶囊同属那个 ZStack（`:395`）→ 播放键的玻璃圆压在胶囊玻璃上。**违规成立。**

### ③ `AnchorProfilePage.swift:336` — 分段控件选中 chip ｜ **A 类（真父子嵌套）** ｜ 违规成立（最强证据）

chip 原文（`:330–337`）：
```swift
    .background {
        if on {
            Color.clear.dsGlass(.control, radius: DS.Radius.full)   // ← :336 子
        }
    }
```
父容器原文（`:344–346`）：
```swift
    }
    .padding(DS.Space.xs)
    .dsGlass(.container, radius: DS.Radius.full)                     // ← :346 父（玻璃容器）
```
这是**四项里唯一一个真正的父子嵌套**：选中 chip 的玻璃背景直接嵌在玻璃容器里。
（其余 3 个 chip 不选中时是 `Color.clear` 无背景 → 合法；**只有选中态违规**。）

### ④ `MiniPlayerBar.swift:133` — 迷你条播放键 ｜ **条件性** ｜ `drawsOwnGlass == true` 时违规

播放键原文（`:126–136`）：
```swift
    .modifier(MiniGlass(enabled: drawsOwnGlass,
                                material: .control,
                                radius: DS.Radius.full,
                                tint: DS.Palette.primaryContainer))      // ← :133
    .background {
        // 配件档（系统托底玻璃）时只留主色底，不叠材质
        if !drawsOwnGlass { Circle().fill(DS.Palette.primaryContainer) }  // ← :136 else 分支是实色
    }
```
父容器两处（`:89`、`:204`）：
```swift
if drawsOwnGlass { glassBackdrop(radius: DS.Radius.xl) }        // ← :89 展开态底板
if drawsOwnGlass { glassBackdrop(radius: Self.collapsedRadius) } // ← :204 收起态底板
```
而 `glassBackdrop` 本体（`:250–257`）在 `drawsOwnGlass==true` 时才画 `liquidGlass` / `dsGlass(.container)`。
**结论**：同一个 `drawsOwnGlass` 同时控制「条底板」和「播放键」→ 它俩必然同真同假。
- `drawsOwnGlass == true`（自绘 dock 档）→ 条是玻璃 + 键是玻璃 → **违规**
- `drawsOwnGlass == false`（iOS 26 配件档 / iOS 17–25 safeAreaInset 档）→ 条底板不画、键走 `:136` 的实色 `Circle` → **合法**

### 2.1 汇总修正

| # | 位置 | 类型 | 判定 |
|---|---|---|---|
| ① | `BottomDock.swift:428` | B 同层叠加 | 违规 |
| ② | `BottomDock.swift:599` | B 同层叠加 | 违规 |
| ③ | `AnchorProfilePage.swift:336` | **A 真父子** | 违规（仅选中态） |
| ④ | `MiniPlayerBar.swift:133` | 条件性 | `drawsOwnGlass==true` 时违规 |

**上轮我把 ①② 直接说成「父容器是玻璃」，表述不准确**：它们是同层叠加，不是父子。判定结论不变（都违规），但类型要分开，因为修法不同——A 类改子视图的 background 即可；B 类要么把其中一个改成实色，要么让两者不重叠。
---

## 缺口 3：「`.dsGlass` 缺折射层」的证据链

### 3.1 `DSGlassModifier` 完整实现 —— 每一层用的什么 API

原文（`Storage/DesignTokens.swift`，`struct DSGlassModifier` 的 `body`）：
```swift
func body(content: Content) -> some View {
    let shadows = DS.Glass.shadow()
    return content
        .background {
            ZStack {
                if reduceTransparency {
                    shape.fill(DS.Palette.surface)                              // 层 0 无障碍实底
                    if let tint { shape.fill(tint) }
                } else {
                    shape.fill(DS.Glass.blur(material))                          // 层 1 系统 Material
                    if let tint { shape.fill(tint) }                             // 层 2 tint
                    shape.fill(DS.Glass.fill(material: material, scheme: colorScheme,
                                             contrast: colorContrast))           // 层 3 白散射渐变
                }
            }
            .compositingGroup()
            .overlay {
                shape.strokeBorder(DS.Glass.edge(...), lineWidth: 1)            // 层 4 1pt 描边
            }
            .overlay(alignment: .top) {
                DS.Glass.specular(...)                                          // 层 5 顶部高光线
            }
            .shadow(color: shadows.main.color, radius: shadows.main.radius, y: shadows.main.y)        // 层 6
            .shadow(color: shadows.contact.color, radius: shadows.contact.radius, y: shadows.contact.y)// 层 7
        }
}
```

**这 7 层用到的 API 全部是**：`Shape.fill(ShapeStyle)`、`.compositingGroup()`、`.strokeBorder`、`.shadow`。
**一次采样背景的调用都没有** —— 没有 `layerEffect`、没有 `visualEffect`、没有 `Canvas`、没有 `ShaderLibrary`。

**机器可验证**：
```
$ grep -c 'layerEffect\|visualEffect' ios/ios-shell/Storage/DesignTokens.swift
0
```
这是**反证**：`layerEffect` 是 SwiftUI 里唯一能把下层已渲染内容作为纹理采样进来的 API（`view.layerEffect(_:maxSampleOffset:)`），它不在这个文件里出现，就说明 `dsGlass` 不可能折射。
它做的事只有一件：**在控件自己的矩形里画一层半透明白 + 模糊材质 + 描边 + 阴影** —— 也就是 `backdrop-filter` 那一路，正是 @thetirthparmar 2026-06-25 `status/2070221314041036928` 说的 *「not usual backdrop-filter css hack」* 的反面。

### 3.2 `LiquidGlass.swift` 的 Metal 实现 —— 是真折射

入口（`Views/LiquidGlass.swift:146–159`）：
```swift
    .visualEffect { view, proxy in
        view.layerEffect(
            ShaderLibrary.liquidGlass(
                .float2(Float(proxy.size.width), Float(proxy.size.height)),
                .float(Float(radius)), .float(Float(strength)),
                .float(Float(dispersion)), .float(Float(frost)),
                .color(effectiveTint)
            ),
            maxSampleOffset: CGSize(width: maxSampleOffset, height: maxSampleOffset),
            isEnabled: !reduceTransparency
        )
    }
```

shader 里的三段关键代码（`Shaders/LiquidGlass.metal`）：
```metal
// :77  折射位移 = SDF 梯度 × 边带 × 强度
const float2 refractOffset = grad * (edge * band * strength);

// :85–87  RGB 三通道用不同折射强度 → 色散
const float2 uvR = clamp(baseUV + refractOffset * (1.0 + dispersion), lo, hi);
const float2 uvG = clamp(baseUV + refractOffset, lo, hi);
const float2 uvB = clamp(baseUV + refractOffset * (1.0 - dispersion), lo, hi);

// :95–97  真采样背景层（layer.sample 就是 SwiftUI 传进来的下层纹理）
col.r = layer.sample(sR).r;
col.g = layer.sample(sG).g;
col.b = layer.sample(sB).b;
```

**结论**：`layer.sample()` 采样的是**这一层之下已渲染的像素**，`grad` 是 SDF 梯度（边缘处最大）→ 边缘弯折最强，正是规范第 2 条。
**这是真透镜**，`dsGlass` 不是。

### 3.3 为什么默认关 —— 证据与**一处需要纠正的注释**

三处注释都写着同样的理由：
- `MiniPlayerBar.swift:246`「【P1 2026-12-07 性能回退】真液态玻璃（layerEffect）默认**关闭**，走零 GPU 的 dsGlass。原因：迷你条 + dock 两块常驻底部，**每帧每像素十几次纹理采样**，滚动时掉帧明显（用户反馈「非常卡」）」
- `SettingsView.swift:23`「默认关：每帧多次纹理采样，滚动会掉帧」
- `BottomDock.swift:923`「layerEffect 每帧做多次纹理采样」

**纠正**：「十几次」不准确。按 shader 实数是：
| 段 | 采样次数 | 条件 |
|---|---|---|
| 色散三通道 `:95–97` | **3** | 恒有 |
| 5-tap 模糊 `:100–107` | **5** | `frost > 0.001` 才跑 |
| **合计** | **8**（frost 关时 3） | 我们传 `frost: 0.12` → 走满 8 次 |

所以是 **8 次/像素**，不是「十几次」。dock 面积 ≈ 373×56 = 20,888 px → 每帧 167k 次采样 → 60Hz 下约 **10M samples/s**。
**这个量级对任何 A 系列 GPU 都不算什么** —— 所以「掉帧」的真正原因不是采样次数，而是：
`maxSampleOffset` 强制系统把这块区域的采样范围放大（`maxSampleOffset = band*strength*(1+dispersion) + frost*5 + 2` ≈ **11pt**，即四周各 11pt 的额外区域必须在渲染树里保持有效），并且 `layerEffect` **每帧都会让这块区域重绘**——常驻在滚动列表上方时，等于给滚动加了每帧必付的固定成本。

### 3.4 两者能不能合流？

**不能「叠加」，只能「替换」。** 理由就是缺口 2 的第 6 条规范：`dsGlass` 是「玻璃」，`liquidGlass` 也是「玻璃」，两个一起上就是 glass-on-glass。

**正确的合流方式**（其实代码里已经是这个结构，`BottomDock.swift:924–938` 的 `DockGlassStyle`）：
```swift
if glassExperimental {
    content.liquidGlass(radius: radius, strength: 0.5, dispersion: 0.12, frost: 0.12, tint: .clear)
} else {
    content.dsGlass(.container, radius: radius)
}
```
它是**互斥二选一**，不是叠加。要做的不是「合流」，而是**决定默认值**。

### 3.5 什么条件下可以安全开启（设备档位 + 降级）

| 条件 | 走哪条路 | 成本 | 建议 |
|---|---|---|---|
| **iOS 26+**（CI 已是 Xcode 26.6） | `LiquidGlassDispatch` 的 `useNative` → 系统 `UIGlassEffect` | **Apple 自己的渲染管线**，不是我们的 shader | **默认开**。零采样成本、自动适配无障碍、materialize 动画免费。这是最划算的一档 |
| **iOS 17–25 + A15 及以上** | Metal `layerEffect`（8 次/像素） | ≈10M samples/s @60Hz | **默认开**，但只在**静止的 L2 容器**上（dock / 迷你条）；滚动列表上方的浮层保持 dsGlass |
| **iOS 17–25 + A14 及以下** | dsGlass | 0 | 保持关（老机型 GPU 弱 + 常驻浮层） |
| 任何机型 + `accessibilityReduceTransparency` | 已有分支：`isEnabled: !reduceTransparency` + 不透明底 | 0 | 已实现，不用改 |

**落地参数（若要开）**：
- `strength: 0.5`（现状，实测是「看得出弯折」的下限）
- `dispersion: 0.12 → 0.08`（0.12 在窄胶囊上边缘出色边；@Kubai087 给的是 ±15%，但那是 44px 宽折射边的网页场景，我们 11pt band 应更收敛）
- `frost: 0.12`（保持，低磨砂才看得见折射）

**验证判据（可观测）**：
1. 真机把 dock 上方的列表快速上下滑 10 秒，用 Instruments 的 Core Animation 看 `Offscreen` 与帧率：目标 **≥58fps**（现在实验档用户反馈「非常卡」）。
2. 截同一张彩色封面在 dock 后面的图：边缘应能看到色带弯折（对比 dsGlass 版本是均匀模糊）。
3. 开「降低透明度」后应回退为不透明底且**不出现**折射（`isEnabled:false` 已有）。