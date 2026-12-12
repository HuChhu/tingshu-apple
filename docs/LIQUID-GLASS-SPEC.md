# 液态玻璃设计规范（v1）· 我的听书 iOS

> 依据：bilalgursen/liquid-glass（WebGL2 真实折射引擎）、WoYun520/continuity-craft（Surface Precision / 光学几何 / Z 轴深度）、liquidglass.onemorethink.dev 文档。
> 落地语言：SwiftUI（iOS 17+），不使用 WebGL。用 SwiftUI 原生材质 + 自绘高光/描边/阴影逼近真实玻璃。

---

## 0. 一句话原则

**玻璃是「有厚度的光学元件」，不是「半透明色块」。**
判据：把同一块玻璃放到彩色封面图上，边缘应有可见的折射弯折与一道细高光；若看起来只是灰蒙一层，就是失败。

---

## 1. 三个层级（Z 轴纪律）

| 层级 | 用途 | 材质 | 典型 |
|---|---|---|---|
| **L0 内容层** | 书籍封面、文字、列表 | 无玻璃、不透明 | 书单、章节、封面 |
| **L1 玻璃控件** | 按钮、chip、Tab、筛选条 | `.ultraThinMaterial` + 描边 + 顶部高光 | 排序 chip、源切换、返回键 |
| **L2 玻璃容器** | 浮动条、弹层、迷你播放器 | `.regularMaterial` 或自绘渐变玻璃 | 迷你条、dock、弹窗 |

**铁律**
- 玻璃只放在 L1/L2；**永远不要给列表行/卡片加玻璃**（那是 L0）。
- 同一屏最多 **2 个 L2**（迷你条 + dock 算 1 个整体）。
- L1 不能嵌套 L1（玻璃套玻璃 = 脏）。需要嵌套时内层改纯色描边。

---

## 2. 玻璃材质配方（SwiftUI 可实现的近似）

### 2.1 基础三层叠加

```swift
// L1 玻璃控件
ZStack {
    // ① 底：材质模糊
    RoundedRectangle(cornerRadius: r, style: .continuous)
        .fill(.ultraThinMaterial)

    // ② 顶：极淡的白色渐变（模拟玻璃厚度带来的内部散射）
    RoundedRectangle(cornerRadius: r, style: .continuous)
        .fill(
            LinearGradient(
                colors: [.white.opacity(0.22), .white.opacity(0.04), .clear],
                startPoint: .top, endPoint: .bottom
            )
        )

    // ③ 边：1pt 描边，上亮下暗（模拟菲涅尔边缘光）
    RoundedRectangle(cornerRadius: r, style: .continuous)
        .strokeBorder(
            LinearGradient(
                colors: [.white.opacity(0.55), .white.opacity(0.08)],
                startPoint: .top, endPoint: .bottom
            ),
            lineWidth: 1
        )
}
```

### 2.2 边缘折射高光（关键：这是「液态感」的来源）

在控件**顶部内侧**加一条 1pt 的高光弧线，模拟光在玻璃边缘的弯折：

```swift
.overlay(alignment: .top) {
    Capsule()
        .fill(.white.opacity(0.5))
        .frame(height: 1)
        .padding(.horizontal, r * 0.6)
        .blur(radius: 0.5)
        .offset(y: 1)
}
```

### 2.3 悬浮阴影（不是灰边框）

```swift
.shadow(color: .black.opacity(0.18), radius: 12, y: 6)   // 主投影
.shadow(color: .black.opacity(0.08), radius: 2, y: 1)    // 接触阴影
```

**禁止**：`Color.gray.opacity(0.2)` 当边框；`border(width: 1, color: .gray)`。

---

## 3. 圆角同心律（Surface Precision）

`outerRadius = innerRadius + padding`

- 容器圆角 28 → 内边距 8 → 内层控件圆角 **20**
- 容器圆角 16 → 内边距 4 → 内层圆角 **12**
- 违反这条，视觉上会「歪」，即使数值都对。

现有令牌：`DS.Radius.xs 4 / s 8 / m 12 / l 16 / xl 28 / full`

---

## 4. 高度与密度（一行一高）

来自 layout.md 的硬规则：

| 行类型 | 高度 | 用途 |
|---|---|---|
| compact | **32pt** | 内联 chip、小按钮 |
| md（默认） | **40pt** | 常规按钮、Tab、工具条 |
| lg | **48pt** | 主操作、搜索框、Select |
| 触控最小 | **44pt** | 任何可点区域（`DS.hitTarget`） |

**一行只能有一个高度**。混用 32/40/48 在同一行 = 失败。
密度靠 `size` 调，**不要用 scaleEffect 缩放**。

---

## 5. 间距尺度

```
8pt   控件之间（玻璃与玻璃的最小间隙，小于 8 会「融化」在一起）
12pt  相关控件组之间
16pt  区块之间
24pt  大区块之间
```

现有令牌：`DS.Space.xxs 2 / xs 4 / s 8 / m 12 / l 16 / xl 24 / xxl 32 / xxxl 48`

---

## 6. 图标与文字

- **动作 = 图标**（播放、跳过、返回、关闭、更多），每个必须有 `.accessibilityLabel`
- **选择 = 文字**（Tab 名、筛选项、主按钮文案）
- 图标**不设尺寸**，由组件统一（20pt 在 40pt 行内，24pt 在 48pt 行内）
- 数字用等宽：`.monospacedDigit()` —— 播放进度、集数、时长

---

## 7. 动效

现有令牌 `DS.Motion.snappy / smooth / bouncy / adaptive`。

| 场景 | 用哪个 |
|---|---|
| 按钮按下、chip 选中 | `snappy`（0.28s spring） |
| 面板展开/收起、玻璃显隐 | `smooth`（0.42s spring） |
| 强调性出现（成功、新内容） | `bouncy`（0.5s spring） |

**必须用 `DS.Motion.adaptive(...)`** 包一层，尊重系统「减弱动态效果」。

**Z 轴深度动效**（continuity-craft 1.3）：
迷你条 → 全屏播放器时，底层页面 `scaleEffect(0.94)` + `opacity(0.7)`，形成明确的 Z 轴下沉。

---

## 8. 迷你播放条（L2 玻璃容器）

| 项 | 值 |
|---|---|
| 展开高度 | **60pt** |
| 收起高度 | **48pt**（右侧小胶囊） |
| 水平边距 | 16pt |
| 圆角 | **28pt**（收起态 24pt） |
| 材质 | `.regularMaterial` + 顶部高光 + 双层阴影 |
| 与 dock 间隙 | 6pt |
| 内容 | 封面 44×44 圆角 8 / 标题 subheadline / 副标题 caption / 播放键 40 / 前后退 32 / 收起箭头 28 |

**收起态必须是右侧小胶囊**，不能整宽玻璃条（历史修法，勿回退）。

---

## 9. 底部 dock（L2）

- 胶囊高度 **56pt**，水平边距 16pt，圆角 full
- 4 个 Tab，图标 22pt + 文字 caption（11pt）
- 选中态：`DS.Palette.primary` + 一个**玻璃透镜**（lens）在选中项后面滑动（参考 GlassTabs 的 sliding lens）
- dock 本体是玻璃，但**不预留布局高度**（用 overlay，见 FK 修法）

---

## 10. 反面清单（看到就是 bug）

- ❌ 给列表行/书籍卡片加玻璃材质
- ❌ 玻璃套玻璃
- ❌ 用灰色半透明当边框
- ❌ 同一行混用 32/40/48 高度
- ❌ 玻璃与玻璃间隙 < 8pt
- ❌ 用 `scaleEffect` 调密度
- ❌ 硬编码 `.font(.system(size:))` / `cornerRadius: 数字` / `Color.x.opacity(0.xx)`（必须走 DS 令牌）
- ❌ 动效不用 `DS.Motion.adaptive`
- ❌ 玻璃上没有边缘高光（会看起来像灰块）

---

## 11. 实施顺序

1. **P0 令牌层**：`DesignTokens.swift` 补 `DS.Glass`（材质配方、描边渐变、高光、阴影），所有玻璃组件走同一套
2. **P1 核心元件**：迷你播放条、dock、返回键、chip
3. **P2 页面容器**：分类页筛选条、专辑页头部
4. **P3 过渡动效**：迷你条→播放器 Z 轴下沉、Tab lens 滑动
5. **P4 全局审查**：反面清单逐条扫
