//
//  LiquidGlass.metal
//  真·液态玻璃：SDF 圆角 + 边缘法线折射 + RGB 色散 + 双向菲涅尔 + 5tap 模糊
//
//  为什么必须是 Metal：SwiftUI 的 .ultraThinMaterial 是系统预合成模糊层，拿不到背景像素，
//  无法沿边缘弯折背景、无法做 RGB 错位。iOS 17 的 layerEffect 把**已渲染的背景层**作为
//  SwiftUI::Layer 传进来，才能 layer.sample() 任意采样。
//
//  调用方：Views/LiquidGlass.swift 的 View.liquidGlass(...)
//

#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

// MARK: - 圆角矩形 SDF（有符号距离：内部为负、外部为正）

static inline float lgSdRoundedBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// layer.sample 的采样坐标空间：
//   Apple 的 visualEffects 示例里传入的是**点坐标**（与 position 同一空间，0…size）。
//   真机若出现「整块玻璃像在采样左上角一小片」，说明该 SDK 期望归一化 uv → 把这行改成 true 即可。
constant int kLgSampleNormalized = 0;   // 0 = 点坐标（默认）；1 = 归一化 uv

// 5-tap 模糊核（十字，单位半径）
// 【P1 2026-12-07 性能】原来是 9-tap（3×3）：折射 3 次 + 模糊 9 次 = 每像素 12 次采样，
// 迷你条 + dock 两块同时常驻底部，滚动时掉帧明显。改成十字 5-tap：每像素 8 次（-33%）。
// 磨砂观感几乎无差别（模糊半径同步从 frost*9 收到 frost*5，覆盖范围不变）。
constant float2 kLgBlurKernel[5] = {
    float2(0.0, 0.0),
    float2(-1.0, 0.0), float2(1.0, 0.0),
    float2(0.0, -1.0), float2(0.0, 1.0)
};

// MARK: - 主函数

[[ stitchable ]] half4 liquidGlass(float2 position,
                                   SwiftUI::Layer layer,
                                   float2 size,
                                   float radius,
                                   float strength,
                                   float dispersion,
                                   float frost,
                                   half4 tint)
{
    const float2 fullSize = max(size, float2(1.0));
    const float2 halfSize = fullSize * 0.5;

    // 以视图中心为原点的局部坐标
    const float2 p = position - halfSize;
    const float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));
    const float d = lgSdRoundedBox(p, halfSize, r);

    // 玻璃外：完全透明（不遮挡后面的内容）
    if (d > 0.0) {
        return half4(0.0);
    }

    // 法线 = SDF 梯度。**手写前向差分**，不用 dfdx/dfdy（stitchable 函数里不保证可用）。
    const float eps = 0.75;
    const float dx = lgSdRoundedBox(p + float2(eps, 0.0), halfSize, r) - d;
    const float dy = lgSdRoundedBox(p + float2(0.0, eps), halfSize, r) - d;
    float2 grad = float2(dx, dy);
    const float gLen = length(grad);
    grad = (gLen > 1e-5) ? (grad / gLen) : float2(0.0);

    // 边缘权重：贴着轮廓为 1，向内 band 之外为 0
    const float band = max(8.0, r * 0.9);
    // 注意：smoothstep 要求 edge0 < edge1，反过来写是未定义行为 → 用 1 - smoothstep 表达"边缘=1"
    const float edge = 1.0 - smoothstep(0.0, band, -d);

    // 折射：沿法线把采样点往外推，边缘最强、内部不推
    const float2 refractOffset = grad * (edge * band * strength);

    // 采样坐标钳制：越界一律夹到边界，避免 layer 边缘出现黑边/重复
    const float2 lo = float2(0.0);
    const float2 hi = fullSize;
    const float2 baseUV = clamp(position, lo, hi);

    // RGB 色散：三个通道用不同折射强度（1.12 / 1.00 / 0.88 由调用方 dispersion 缩放）
    const float2 uvR = clamp(baseUV + refractOffset * (1.0 + dispersion), lo, hi);
    const float2 uvG = clamp(baseUV + refractOffset, lo, hi);
    const float2 uvB = clamp(baseUV + refractOffset * (1.0 - dispersion), lo, hi);

    // 按需切换到归一化空间（见文件头 kLgSampleNormalized）
    const float2 sR = (kLgSampleNormalized != 0) ? (uvR / fullSize) : uvR;
    const float2 sG = (kLgSampleNormalized != 0) ? (uvG / fullSize) : uvG;
    const float2 sB = (kLgSampleNormalized != 0) ? (uvB / fullSize) : uvB;

    half3 col;
    col.r = layer.sample(sR).r;
    col.g = layer.sample(sG).g;
    col.b = layer.sample(sB).b;

    // 5-tap 模糊（磨砂）：只在 frost > 0 时采样，省 GPU
    if (frost > 0.001) {
        const float blurRadius = frost * 5.0;
        half3 blur = half3(0.0);
        for (int i = 0; i < 5; ++i) {
            const float2 uv = clamp(baseUV + kLgBlurKernel[i] * blurRadius, lo, hi);
            blur += layer.sample((kLgSampleNormalized != 0) ? (uv / fullSize) : uv).rgb;
        }
        blur /= half(5.0);
        col = mix(col, blur, half(frost));
    }

    // 双向菲涅尔：边缘一圈亮 + 上部略亮（模拟环境光从上打下来）
    // 【Y1】rim 指数 1.5 → 2.2：高光 band 收窄，边缘更锐利（之前是糊开的柔光）
    const float rim = pow(clamp(edge, 0.0, 1.0), 2.2);
    const float topBias = clamp(1.0 - (position.y / fullSize.y), 0.0, 1.0);
    const half rimAmount = half(rim * (0.30 + 0.18 * topBias));
    col += tint.rgb * rimAmount;

    // 【Y1】双层描边：外圈 1.5pt 高亮 + 内圈 1.5–4pt 压暗 —— 玻璃"有厚度"的关键。
    // 单层描边只会像贴纸；一亮一暗才读得出折射边。
    const float inward = -d;                                   // >0 表示在玻璃内部
    const float outerBand = 1.0 - smoothstep(0.0, 1.5, inward);
    const float innerBand = smoothstep(1.0, 2.5, inward) * (1.0 - smoothstep(2.5, 5.0, inward));
    col = col + half3(0.42) * half(outerBand);                 // 外亮
    col = col * half(1.0 - 0.22 * innerBand);                  // 内暗（吸收，像玻璃厚度）

    // 玻璃内部保留一点着色，边缘更实
    const half alpha = half(clamp(0.90 + 0.10 * edge, 0.0, 1.0));
    return half4(col, alpha);
}
