//
//  LiquidGlass.metal
//  真·液态玻璃：SDF 圆角 + 边缘法线折射 + RGB 色散 + 双向菲涅尔 + 5tap 模糊
//
//  为什么当时选了 Metal：SwiftUI 的 .ultraThinMaterial 是系统预合成模糊层，拿不到背景像素，
//  无法沿边缘弯折背景、无法做 RGB 错位。
//  【2.7.1 P0 事实校正】layerEffect 传进来的 SwiftUI::Layer 是**被修饰视图自身**的光栅化结果，
//  不是「视图底下滚过的页面背景」。挂在全透明形状上时 layer.sample() 全是 (0,0,0,0)，
//  旧版会把它画成 rgba(0,0,0,0.90) 的黑块。现在主函数加了空层防御（采样 alpha 全 0 → 全透明），
//  并且 Views/LiquidGlass.swift 的调度不再自动走这条路径。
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
    // 【2026-12-09 按 liquidGL 口径修正】原来 band = max(8, r*0.9)，在 dock（56 高）上算出 25.2pt，
    // 边缘折射带铺得太宽 —— 这正是 0.12 色散在窄胶囊上「糊成一片」的原因。
    // liquidGL（naughtyduk/liquidGL，MIT，★1144）的 bevelWidth 默认 0.15，文档写明是
    // 「fraction of the **shortest side**」。按它：dock 56 × 0.15 = 8.4pt，是原来的 1/3。
    // 上限夹到 24pt：大面板（如 375×300）按 15% 会算出 45pt，那已经不像玻璃边缘而像整块渐变了。
    const float minSide = min(fullSize.x, fullSize.y);
    const float band = clamp(minSide * 0.15, 4.0, 24.0);
    // 注意：smoothstep 要求 edge0 < edge1，反过来写是未定义行为 → 用 1 - smoothstep 表达"边缘=1"
    const float edge = 1.0 - smoothstep(0.0, band, -d);

    // 折射：沿法线把采样点往外推。
    // 【2026-12-09 拆成「整块 + 边缘」两项】liquidGL 把折射拆成两个独立参数：
    //   refraction 0.01（整块均匀，像玻璃本身的厚度）+ bevelDepth 0.08（只在边缘，像倒角）
    // 我们原来只有一个 strength，边缘 1.0 / 内部 0.0 —— 玻璃中心完全是平的，
    // 看起来像「贴了一层膜」而不是「一块有厚度的玻璃」。
    // 按 1:8 的原始比例折算：edge=1 时强度与原来相同，中心保留 11% 的均匀折射。
    // 【2026-12-09 加衰减幂次】glasswork（kubai087/glasswork，MIT，★134）实测参数 power: 2.6，
    // 把边缘权重从**线性**改成 **pow(edge, 2.6)**。
    // 差别：线性时折射从边缘往内平滑减弱，「整块都在弯」；
    // 加幂次后折射**集中到最外一圈**，中间迅速变平 —— 这正是「透镜」和「一块糊玻璃」的分界。
    // 2.6 是他们调出来的值；我们直接用（同是 SDF + 边缘权重模型）。
    // 注意 2.6f 的 f 后缀：Metal 不支持 double，字面量不带 f 会被当成 double 而编译失败。
    const float2 refractOffset = grad * (band * strength * (0.11 + 0.89 * pow(edge, 2.6f)));

    // 采样坐标钳制：越界一律夹到边界，避免 layer 边缘出现黑边/重复
    const float2 lo = float2(0.0);
    const float2 hi = fullSize;
    const float2 baseUV = clamp(position, lo, hi);

    // RGB 色散：三个通道用不同折射强度（由调用方 dispersion 缩放）
    // 【2026-12-09 方向修正 —— 这是物理错误，不是口味问题】
    // liquidGL README 原文：「blue displaced further than red, matching the way real glass
    // disperses shorter wavelengths more strongly」（蓝光波长短、折射率大，位移更多）。
    // 原来这里是 红 +dispersion / 蓝 −dispersion —— 红位移最多、蓝最少，**方向反了**。
    // 表现：亮色封面边缘的色边「内蓝外红」，真实玻璃应该是「内红外蓝」。
    // 两行对调即可。
    const float2 uvR = clamp(baseUV + refractOffset * (1.0 - dispersion), lo, hi);
    const float2 uvG = clamp(baseUV + refractOffset, lo, hi);
    const float2 uvB = clamp(baseUV + refractOffset * (1.0 + dispersion), lo, hi);

    // 按需切换到归一化空间（见文件头 kLgSampleNormalized）
    const float2 sR = (kLgSampleNormalized != 0) ? (uvR / fullSize) : uvR;
    const float2 sG = (kLgSampleNormalized != 0) ? (uvG / fullSize) : uvG;
    const float2 sB = (kLgSampleNormalized != 0) ? (uvB / fullSize) : uvB;

    // 【2.7.1 P0 防御】三个通道的采样都拿到空层（alpha ≈ 0）时直接输出全透明：
    // 绝不允许把空层画成黑块 —— 即使调用方把本 shader 挂在全透明形状上，也只会「什么都不画」。
    const half kEmptyAlpha = half(0.001);
    const half4 tapR = layer.sample(sR);
    const half4 tapG = layer.sample(sG);
    const half4 tapB = layer.sample(sB);
    if (tapR.a < kEmptyAlpha && tapG.a < kEmptyAlpha && tapB.a < kEmptyAlpha) {
        return half4(0.0);
    }

    half3 col;
    col.r = tapR.r;
    col.g = tapG.g;
    col.b = tapB.b;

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
