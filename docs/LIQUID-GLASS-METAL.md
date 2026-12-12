# 真·液态玻璃技术方案（Metal Shader）

> 目标：从「仿玻璃静态质感」升级到「真实光学折射」。
> 依据：bilalgursen/liquid-glass 的 WebGL2 引擎算法（SDF + UV 折射 + RGB 色散 + 双向菲涅尔）。

---

## 0. 为什么必须上 Metal

SwiftUI 的 `.ultraThinMaterial` 是**系统预合成的模糊层**，它拿不到背景像素：
- 无法沿玻璃边缘弯折背景（折射）
- 无法做 RGB 三通道错位（色散）
- 无法做视角相关的双向菲涅尔

**唯一出路**：iOS 17 的 `layerEffect(_:maxSampleOffset:isEnabled:)`，它把**已渲染的背景层**作为 `SwiftUI::Layer` 传进 Metal shader，可以 `layer.sample(uv)` 任意采样。

---

## 1. 前置条件（已确认满足）

| 项 | 状态 |
|---|---|
| 部署目标 | **iOS 17.0** ✓（`layerEffect` 需要 17+） |
| 构建方式 | `xcodebuild archive` —— 会自动编译 Sources phase 里的 `.metal` ✓ |
| 现有 .metal 文件 | 无（需新建） |
| Swift 版本 | 5.0 ✓ |

---

## 2. 算法（照抄 liquid-glass 引擎的核心，不是瞎写）

### 2.1 圆角矩形 SDF
```metal
float sdRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
```

### 2.2 边缘法线 + 折射偏移
SDF 的梯度就是法线。靠近边缘处（`-d < band`）沿法线把采样 UV **往外推**，产生弯折：
```metal
float2 grad = normalize(float2(dfdx(d), dfdy(d)));   // 或手写差分
float edge = smoothstep(band, 0.0, -d);               // 边缘=1，内部=0
float2 offset = grad * edge * refractStrength;
uv += offset;
```

### 2.3 RGB 色散
三个通道用**略微不同的折射强度**采样，模拟不同波长折射率不同：
```metal
float3 col;
col.r = layer.sample(uv + offset * 1.12).r;
col.g = layer.sample(uv + offset * 1.00).g;
col.b = layer.sample(uv + offset * 0.88).b;
```
（1.12 / 1.00 / 0.88 就是 liquid-glass 引擎用的比例）

### 2.4 双向菲涅尔
边缘一圈亮、中心暗，且上亮下暗：
```metal
float fresnel = pow(1.0 - abs(dot(normal, viewDir)), 3.0);
float topBias = smoothstep(0.0, 1.0, (1.0 - uv.y) * 0.5 + 0.5);  // 上部更亮
col += rimColor * fresnel * (0.5 + 0.5 * topBias);
```

### 2.5 模糊（背景失真）
在折射后的 UV 周围做 9-tap 采样取均值，模拟毛玻璃：
```metal
float3 blur = 0;
for (int i = 0; i < 9; i++) {
    blur += layer.sample(uv + kBlurKernel[i] * blurRadius).rgb;
}
blur /= 9.0;
col = mix(col, blur, frostAmount);
```

---

## 3. SwiftUI 侧 API 设计

```swift
// 新增 DS.LiquidGlass
extension View {
    /// 真液态玻璃：用 Metal 采样背景并折射
    /// - Parameters:
    ///   - radius: 圆角
    ///   - strength: 折射强度（0 = 无折射，1 = 强）
    ///   - dispersion: 色散强度（0 = 无，0.12 = liquid-glass 默认）
    ///   - frost: 磨砂程度（0 = 透明，1 = 全模糊）
    func liquidGlass(
        radius: CGFloat,
        strength: CGFloat = 0.35,
        dispersion: CGFloat = 0.12,
        frost: CGFloat = 0.55
    ) -> some View
}
```

**关键：这是 `layerEffect`，作用于「这层之上已渲染的内容」，所以玻璃必须放在内容上层，不能当背景。**

---

## 4. 分层策略（重要）

| 层级 | 用什么 | 理由 |
|---|---|---|
| **L2 迷你条 / dock / 播放键** | **真 Metal 液态玻璃** | 最显眼、面积小、值得花 GPU |
| L1 chip / 按钮 | 保留 `dsGlass`（Material + 高光） | 数量多，Metal 开销大 |
| L0 列表 / 封面 | 不加玻璃 | 规范要求 |

**性能红线**：同一屏最多 **2 个** `liquidGlass`。超过会掉帧。

---

## 5. 降级（必须有）

```swift
// iOS < 17 或 Metal 不可用 → 自动退回 dsGlass
if #available(iOS 17.0, *) { content.liquidGlass(...) } else { content.dsGlass(...) }
```

还有一层：`layerEffect` 的 `isEnabled` 参数可在「减弱透明度/提高对比度」辅助功能下关闭。

---

## 6. 实施顺序

1. **P1** 新建 `LiquidGlass.metal`（SDF + 折射 + 色散 + 菲涅尔 + 9tap 模糊）
2. **P2** 新建 `LiquidGlass.swift`（`View.liquidGlass(...)` 封装 + 降级）
3. **P3** 注册到 pbxproj（`.metal` 进 Sources phase，`lastKnownFileType = sourcecode.metal`）
4. **P4** 应用到迷你条 + dock（只这两个，先验证效果与性能）
5. **P5** 验证：真机看边缘折射是否可见、帧率是否稳

---

## 7. 风险（诚实列出）

| 风险 | 应对 |
|---|---|
| `.metal` 未编译进包 | pbxproj 注册后必须验证 `Payload/*.app/default.metallib` 存在 |
| `layerEffect` 采样范围超限 | `maxSampleOffset` 必须 >= 折射偏移最大值，否则边缘被裁 |
| 性能掉帧 | 只用在 2 个 L2 元件；加 `isEnabled` 开关 |
| 暗色下折射发灰 | 色散与菲涅尔参数需按 colorScheme 调整 |
| 本机无 Xcode | CI 是唯一验证手段，**必须看到 archive success 且 metallib 在包里** |
