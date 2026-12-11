# 深挖 · affectUI number-ticker + Neat Icons（2026-12-10 02:05 CST）

## 0. 抓取路线与失败记录（代理开启后）

| # | 目标 | 方法 | 参数 | 结果 |
|---|---|---|---|---|
| 1 | affectui /motion/number-ticker | moli_fetch | wait=**domstable**, JS 开, timeout 180 | ✅ 20018 chars |
| 2 | 同上 | moli_fetch | wait=**networkidle**, JS 开 | ✅ 20018 chars |
| 3 | 同上 | moli_fetch | wait=**load**, JS 开 | ✅ 3002 chars（SSR 版） |
| 4 | 同上 | moli_fetch | wait=**domcontentloaded**, disableJs=true | ✅ 3002 chars |
| 5 | 同上 | moli_fetch | wait=**domstable**, disableJs=true | ✅ 3002 chars |
| 6 | **number-ticker 源码** | curl --proxy 127.0.0.1:7890 | shadcn registry `/r/number-ticker.json` | ✅ **200, 8891 B, 完整 .tsx 源码** ← 参数真值来源 |
| 7 | affectui 页面 HTML | curl --proxy | UA 伪装 | ✅ 9289 B（无 `__NEXT_DATA__`，是 RSC 流，页面本身不含源码） |
| 8 | neaticons /docs、/docs/styles、/react | moli_fetch | domstable | ✅ 全成功 |
| 9 | npm `@neaticons/react` 元数据 | curl --proxy | registry.npmjs.org | ✅ 200, 39 KB，latest **2.5.0** |
| 10 | npm 包文件树 | curl --proxy | data.jsdelivr.com（flat） | ✅ 200, 2432 个文件，**animated 相关 0 个** |
| 11 | 单图标源码 | curl --proxy | `dist/rounded-stroke/icons/play.js` | ✅ 487 B，拿到真实 SVG 属性 |
| 12 | createIcon 实现 | curl --proxy | `dist/create.js` | ✅ 1379 B |
| 13 | 站点 CSS | curl --proxy | `/_next/static/chunks/31a4w31j9jedl.css` | ✅ 93 KB，只有 Tailwind 的 enter/exit/marquee/pulse/spin，**无图标动画** |
| 14 | 站点 sitemap | curl --proxy | sitemap.xml | ✅ 1490 条 URL，**无动画文档页** |

**上一轮失败项（本轮已解决）**：affectui 在代理未开时 JS 模式必然 25s 超时（`reason: fetch readiness timed out … while waiting for DOMContentLoaded`）；本轮代理开启后 5 种 wait 全部成功。**narro-ticker 单页失败已消失**。
**仍然抓不到的**：Neat Icons 的**动画时长/缓动**（证据见 §2），公开渠道不存在。

---

## 1. Number Ticker（affectUI）—— 全部参数来自源码字面量

源码：`motion/number-ticker/number-ticker.tsx`（registry JSON 内的 `files[0].content`）

| 手法名 | 它怎么做的（数值/结构） | SwiftUI 可行性 | 我们的具体做法 |
|---|---|---|---|
| **滚轮数字（odometer）** | 每位数字是一列 `0…9 + 末尾再一个 0` = **11 格**；位置 `translateY(-(pos mod 10)/11 × 100%)`，9→0 无缝接 | ✅ | 自绘时用 11 格 `VStack`（每格行高 **1.15em**）+ `.offset(y:)`，容器 `.frame(height: 1.15em).clipped()` |
| **时长与缓动** | `duration` 默认 **900 ms**；JS 缓动 `ease(t)=1-(1-t)^4`（**easeOutQuart**）；CSS 的「新列进入」用 `cubic-bezier(0.22, 1, 0.36, 1)` | ✅ | `.animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.9), value: n)` —— 这正是它的 CSS 曲线；要严格 easeOutQuart 用 `.timingCurve(0.25, 1, 0.5, 1, duration: 0.9)` |
| **上下 14% 渐隐（不是 blur）** | `mask-image: linear-gradient(transparent, #000 14%, #000 86%, transparent)` | ✅ | `.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.14), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)]))` |
| **位数变化时新列滑入** | `@keyframes ui-nt-in`：**450 ms**，`translateY(-35%) → 0` + `opacity 0→1`，`both` | ✅ | `.transition(.asymmetric(insertion: .offset(y: -0.35*h).combined(with: .opacity), removal: .opacity))` + `.animation(.timingCurve(0.22,1,0.36,1, duration: 0.45), value: digits)` |
| **进视口才计数** | `IntersectionObserver`，`threshold: 0.3`；`delay` prop 控制首播延迟 | ✅ | `.onAppear` 触发（我们的卡片都在 LazyVGrid 里，首帧可见即算进入）；延迟给 **0.12s** 足够（affectUI 默认 0） |
| **方向语义** | 变大向上滚、变小向下滚；值不变（只换 format）保持上次方向 | ✅ | 记住 `lastValue`，比较决定 ±1 方向；format 变化不重置 |
| **无障碍** | 视觉层 `aria-hidden`，另给一份完整文本；容器 `aria-live="polite"` | ✅ | `Text` 主视觉 + `.accessibilityHidden(true)`；外层 `.accessibilityLabel("2887万播放")`、`.accessibilityAddTraits(.updatesFrequently)` |
| **非有限值兜底** | `Number.isFinite(value) ? format(value) : "–"` | ✅ | `value.isFinite ? value : 0` 显示「–」，别让 NaN 进 `Text` |
| **减弱动态效果** | `prefers-reduced-motion` → 直接跳位、无动画 | ✅ | 走我们已有的 `DS.Motion.adaptive(...)`（内部判 `isReduceMotionEnabled`，降级 150ms） |

**一句话结论**：它**没有用 blur**，滚筒感来自「11 格列 + 14%/86% 遮罩 + 900ms easeOutQuart」。我们在 iOS 17 有更省事的等价物：`.contentTransition(.numericText(value:))`（**iOS 17.0，已核**）+ 同一条贝塞尔曲线；遮罩版仅在要"真滚筒"时自绘（每屏 ≤ 1 处，避免 30 个数字各跑一路动画）。

---

## 2. Neat Icons —— 网格/尺寸/描边（全部实测）

| 手法名 | 它怎么做的（数值/结构） | SwiftUI 可行性 | 我们的具体做法 |
|---|---|---|---|
| **24 网格 + 1.5 描边** | `viewBox="0 0 24 24"`、`stroke-width="1.5"`、`strokeLinecap/Linejoin="round"`、`strokeMiterlimit=10`（19 处 1.5 实测）；单个图标还有光学微调 `transform: translate(-0.45 0)` | ⚠️ 半可做 | SF Symbols 无描边宽度，只有 9 档 weight → 用尺寸档 + weight 组合近似（见下） |
| **四档尺寸** | 文档明写 **16 / 20 / 24 / 32**，理由是"描边落在整像素"；24→16 时 1.5 描边等比缩放到 **1.0**（24→20 = 1.25，→32 = 2.0） | ✅ | 我们 icon 只允许 **16/20/24/32pt**：16/20 → `.regular`，24 → `.medium`，32 → `.semibold`（视觉重量最接近 1.0/1.25/1.5/2.0 描边） |
| **六风格 / Line↔Solid 互换** | Rounded(Line/Solid/Duotone/Twotone) + Sharp(Line/Solid)；同网格同位置，切换不跳 | ✅ | `.symbolVariant(active ? .fill : .none)`，禁止手写 `play`/`play.fill` 名称对 |
| **Duotone 40% / Twotone 40%** | 副层取同色 **40%**；Twotone 第二部件也 40%；两层都跟 `currentColor` | ✅ | `.symbolRenderingMode(.hierarchical)`（次级层 33–50%，命中） |
| **Solid 真镂空** | 不是白块，是 SVG `<mask maskUnits="userSpaceOnUse" x=-2 y=-2 width=28 height=28>`（**超出 24 网格 2px**）+ 白底 rect | ⛔ 不需要 | SF Symbols 自带正确镂空；此条只影响图标设计，不影响我们调用 |
| **无障碍默认** | `createIcon`：无 `title` → `aria-hidden="true"`；有 `title` → `role="img"` | ✅ | 统一 `Icon` 包装默认 `.accessibilityHidden(true)`，按钮形态强制 label |
| **动画图标** | **参数不可得**：npm dist 2432 文件里 **animated = 0**；sitemap 1490 条无动画文档；站点 CSS 只有 Tailwind `enter/exit/marquee/pulse/spin`。公开可得的只有 props 语义：`speed`、`trigger="parent"`、`knockout`，以及「尊重 reduced motion、未播放时渲染静态图标」 | ⚠️ 用 SF Symbols 替代 | 我们不追它的时长；用**状态驱动**：`.symbolEffect(.bounce, options: .speed(1.4), value: doneCount)`、`.variableColor.iterative, options: .repeating`（仅 iOS 17 可用效果，见下） |

### SF Symbols 可用效果（逐个拉 Apple 文档 JSON 核过）

| 效果 | iOS | 我们(17.0) |
|---|---|---|
| bounce / pulse / variableColor / scale / appear / disappear / replace | **17.0** | ✅ |
| breathe / rotate / wiggle | 18.0 | ❌ |
| drawOn / drawOff | 26.0 | ❌ |
| `.contentTransition(.numericText(value:))` | **17.0** | ✅（数字滚动首选） |

---

## 3. 本轮能量化的三条落地

1. **播放量/集数**：`.contentTransition(.numericText(value: Double(n)))` + `.animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.9), value: n)` + 已有 `.monospacedDigit()`；reduced-motion 由 `DS.Motion.adaptive` 降到 150ms。
2. **图标尺寸收敛**：只留 16/20/24/32 四档 + regular/medium/semibold 三档 weight；当前混用 6 种字号（DS.Font 22 处 vs 语义字号 17 处）需按此表替换。
3. **数字排版**：`tabular-nums`（= `.monospacedDigit()`）已在 PlayCountCapsule 生效；行高按 **1.15em** 定，和 affectUI 的 `--ui-nt-lh` 一致，避免滚动时上下被裁。
