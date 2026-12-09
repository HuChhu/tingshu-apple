# iOS 26 Liquid Glass / UIGlassEffect 调研报告

> 方向：原生液态玻璃 API 核实 + 反射实现替换
> 结论一句话：**反射层可以直接删，改直连类型；`UIGlassEffect.Style` 只有 2 个 case；我们现在的反射代码在真机上大概率从来没生效过。**
> 所有 API 均对照 Apple 官方文档 / WWDC25 官方样例 / 开源仓库源码逐条核实，无凭记忆项。

---

## 一、结论表：候选仓库逐一判定

调研口径：6 组关键词（`liquid glass swiftui` / `UIGlassEffect` / `iOS 26 liquid glass swift` / `glassEffect swift` / `liquidglass` / `liquid glass uikit`）+ 交叉搜索，去重后取高相关项。star / 最近提交取自 GitHub API（2026-12-08 当日）。

| 仓库 | star | 最近提交 | License | 功能覆盖（对本项目的价值） | 结论 |
|---|---:|---|---|---|---|
| **ryanashcraft/FabBar** | 367 | 2026-03-01 | **MIT** | 唯一一份**完整可运行的 UIKit 玻璃实现**：`UIGlassEffect` + `UIGlassContainerEffect` + `isInteractive` + `tintColor` + tint 变更重建的坑。本次 API 事实的第一来源 | **适配改造（读它写我们的代码）**。它是 tab bar，我们是 dock/迷你条，不整包引入，但把它的调用序列抄成我们的工厂方法 |
| **conorluddy/LiquidGlassReference** | 347 | 2026-03-08 | **无 License**（默认版权保留） | 1841 行文档：`.glassEffect` 全谱、`GlassEffectContainer`、morphing、反模式、性能。但 UIKit 段写的 `init(glass:isInteractive:)` **与官方 API 不符**，是错的 | **仅作资料，不复制代码**。无 License = 不可分发；且部分 API 记述失真，只取官方能对上的部分 |
| **rryam/LiquidGlasKit** | 116 | 2026-08-31 | **MIT** | SwiftUI modifier 封装 `.glassEffect(_:in:)`，含 `#if compiler(>=6.2)` 可用性写法 | **不引入**（只要 UIKit 工厂，不需要多一层 SwiftUI 包装），但**采纳它的 `#if compiler(>=6.2)` 保护写法** |
| **youshen2/MeloX** | 690 | 2026-12-05 | **GPL-3.0** | 1071 个 Swift 文件的生产级 App，确实用原生 `.glassEffect(` | **不可用于闭源分发**。GPL-3.0 传染，整包不可引用；仅作「真实 App 怎么编排玻璃」旁证 |
| **LerSent001/orb** | 770 | 2026-10-22 | MIT | WebGPU 液态玻璃**球体**编辑器 + SwiftUI/Metal 导出。全库 `UIGlassEffect` 命中 **0** 次 | **不采用**。形态是球体不是面板，WebGPU 管线，与本方向无交集 |
| **GetStream/awesome-liquid-glass** | 259 | 2025-06-17 | **无 License** | 158MB 动画示例合集，更像素材库 | **不采用**。体积大、无 License、非 API 参考 |
| **DnV1eX/LiquidGlassKit**（交叉搜索发现） | 493 | 2026-01-09 | **无 LICENSE 文件** | iOS 13–18 回港 + **iOS 26 自研重实现**：Metal 折射/色散/菲涅尔/眩光/形状融合/`CABackdropLayer` 取背景 | **不可分发**，但这是**评估我们自研 shader 价值的最佳参照**（见第五节） |

### 1.1 对我们的直接结论

| 决策 | 内容 |
|---|---|
| **替换** | `LiquidGlassNative.swift` 的 `NSClassFromString + perform` 反射 → 直连 `UIGlassEffect(style:)` |
| **保留自研** | Metal SDF 折射 shader（**仅作为 iOS 17–25 回退路径**，部署目标 17.0 必须留） |
| **不引入** | 上述任何仓库的代码（FabBar 是 MIT，但我们只需要 5 行调用序列；其余 License 或形态不合适） |
| **pbxproj** | **零改动**。`LiquidGlassNative.swift` 已在编译列表（`precheck-swift.sh` 已验证 PASS） |

---

## 二、API 事实清单（逐条带来源）

### 2.1 `UIGlassEffect`

| 事实 | 值 | 来源 |
|---|---|---|
| 类声明 | `@MainActor class UIGlassEffect`，继承 `UIVisualEffect` | `developer.apple.com/documentation/uikit/uiglasseffect` |
| 可用性 | iOS 26.0+ / iPadOS 26.0+ / Mac Catalyst 26.0+ / tvOS 26.0+ | 同上（元数据 `availability`） |
| 初始化器 | `init(style: UIGlassEffect.Style)` —— 文档**唯一**列出的构造器 | `.../uiglasseffect/init(style:)` |
| 无参初始化 | **存在且可用**，WWDC 官方样例就是 `let glassEffect = UIGlassEffect()` | WWDC25-284《Build a UIKit app with the new design》样例代码 |
| `isInteractive` | `var isInteractive: Bool { get set }` —— "Enables interactive behavior for the glass effect." | `.../uiglasseffect/isinteractive` |
| `tintColor` | `@NSCopying var tintColor: UIColor? { get set }` —— "A tint color applied to the glass." | `.../uiglasseffect/tintcolor` |
| 继承关系 | `CustomStringConvertible` / `Sendable` / `CVarArg` / `Hashable` / `NSCoding` | `.../uiglasseffect`（Relationships 段） |

### 2.2 `UIGlassEffect.Style` —— **只有 2 个 case**

官方文档 JSON 的 `topicSections` 原文（Enumeration Cases）：

```json
"identifiers": [
  "doc://com.apple.uikit/documentation/UIKit/UIGlassEffect/Style/clear",
  "doc://com.apple.uikit/documentation/UIKit/UIGlassEffect/Style/regular"
]
```

| case | 官方摘要 | 适用 |
|---|---|---|
| `.regular` | "Standard glass effect style." | 默认档；我们的 dock / 迷你条用它 |
| `.clear` | "Clear glass effect style." | 高透明档；需要背景够干净，通常要垫一层压暗层 |

补充事实：
- 它是 `RawRepresentable`（`init(rawValue:)`）+ `Hashable` + `Sendable` 的 NSInteger 枚举 → **`rawValue` 具体数值 Apple 未承诺**，不要硬编码 0/1 做持久化。
- **不存在** `.prominent` / `.identity` / `.interactive` 这些 case —— 那些是 **SwiftUI `Glass` 类型**的东西，不是 UIKit 的 `Style`。

### 2.3 `UIGlassContainerEffect`

| 事实 | 值 | 来源 |
|---|---|---|
| 作用 | "renders multiple glass elements into a combined effect" | `.../uikit/uiglasscontainereffect`（Overview） |
| 唯一可配项 | `var spacing: CGFloat` —— "the distance between elements at which they begin to merge" | `.../uiglasscontainereffect/spacing` |
| 正确用法 | 子玻璃视图必须加进**容器的 `contentView`**，容器才会合并渲染 | 同上 Overview + WWDC25-284 |

官方 Overview 原文（关键）：

> When using `UIGlass` with a `UIVisualEffectView` you can add individual glass elements to the visual effect view's `contentView` by nesting `UIVisualEffectView`s configured with `UIGlassEffect`. In that configuration, the glass container will render all glass elements in one combined view, behind the visual effect view's content.

### 2.4 SwiftUI 侧：有原生 modifier，不需要 UIViewRepresentable

| 事实 | 值 | 来源 |
|---|---|---|
| 修饰符 | `func glassEffect(_ glass: Glass = .regular, in shape: some Shape = DefaultGlassEffectShape()) -> some View` | `developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)` |
| `Glass` 类型属性 | `.regular` / `.clear` / `.identity` | `.../swiftui/glass`（Type Properties） |
| `Glass` 实例方法 | `interactive(_ isEnabled: Bool = true) -> Glass`、`tint(_ color: Color?) -> Glass` | `.../swiftui/glass/interactive(_:)`、`.../glass/tint(_:)` |
| 容器 | `GlassEffectContainer` / `init(spacing: CGFloat?, content: () -> Content)` | `.../swiftui/glasseffectcontainer` |

**关键差异（决定我们走哪条路）：**

- SwiftUI 的 `Glass` 有三态 `.clear` / `.regular` / `.identity`；**UIKit 的 `UIGlassEffect.Style` 只有 `.clear` / `.regular` 两态**，UIKit 侧「关闭玻璃」的表达是 `effectView.effect = nil`。
- SwiftUI **没有** `isEnabled:` 参数。`conorluddy/LiquidGlassReference` 里写的 `.glassEffect(_:in:isEnabled:)` 三参数版本，在 Apple 文档里 **404**，属该文档失真，不要照抄。关玻璃用 `.identity`。
- 结论：**我们继续走 UIKit 工厂（`makeEffect` 返回 `UIVisualEffect?`）是对的**——我们的架构是「把一个 effect 垫在 SwiftUI 内容后面」，不是给某个 View 加玻璃效果；改成 SwiftUI `glassEffect` 会改变渲染层级语义，还会逼 `LiquidGlass.swift` 重构。

### 2.5 我们现在这份反射代码是「死」的（重要）

`LiquidGlassNative.swift` 里三道保险，静态推演都会终止：

1. **`initWithStyle:` 这个 selector 大概率不存在。**
   Apple 文档给 `init(style:)` 的 ObjC 精确标识是 `c:objc(cs)UIGlassEffect(cm)effectWithStyle:` —— `(cm)` = **class method**（`+effectWithStyle:`），不是实例方法 `-initWithStyle:`。
   → 旧代码 `obj.responds(to: NSSelectorFromString("initWithStyle:"))` 为 `false` → **第一个 `guard` 就 `return nil`**。

2. **就算 selector 存在，参数也是错的。**
   `perform(_:with:)` 的 `with:` 是对象指针，传 `Int` 的 `style` 会被装箱成 `NSNumber` → 把对象指针塞给期望 `NSUInteger` 的位置，拿到垃圾值。

3. **二次初始化。** `cls.init()` 已完成一次 `-init`，再 `perform(initSel)` 是对同一实例重复初始化。

后果：`isSupported == true` 但 `makeEffect() == nil` → `NativeGlassBackground.makeUIView` 里 `if let effect = ...` 不成立，`updateUIView` 也只在 `view.effect == nil` 时补、永远补不上 → 最终是**一块全透明的空 `UIVisualEffectView`**，视觉上比 Metal 路径还差。

> 验证（真机 1 分钟）：打开 `ting.glass.experimental.v1`，看 `CrashLog` 的 `GLASS` 行是否写出 `path=native`。若从来只见 `path=metal`，即证实上述推演。

---

## 三、三个已知坑的核实结论

### 坑 1：父视图 opacity / mask 会让玻璃失效 —— **属实，且 mask 更严重（会抛异常）**

Apple `UIVisualEffectView` 文档原文：

> Setting the alpha to less than 1 on the visual effect view or any of its **superviews** causes many effects to look incorrect or **not show up at all**.

> Applying a mask to a **superview** of a `UIVisualEffectView` object causes the effect to **fail, and an exception is thrown**.

> Masks directly applied to a `UIVisualEffectView` are forwarded to the internal views that provide the visual effect, including the `contentView` itself.

**我们代码的两处问题：**

| 位置 | 问题 | 严重度 |
|---|---|---|
| `LiquidGlass.swift:76` `.clipShape(RoundedRectangle(...))` | 在 `.background(NativeGlassBackground(...))` **之后**，等于给 `UIVisualEffectView` 的**父视图**加 mask → 官方明说 effect fails / exception thrown | **高**。native 分支必须去掉这行（`NativeGlassBackground` 内部已用 `layer.cornerRadius + clipsToBounds` 自裁，那属于「直接作用于 effect view」= 官方支持） |
| `BottomDock.swift:135` `.opacity(hasMiniPlayer ? 1 : 0)` + 同处 `.animation(...)` | 精选值 0/1 本身安全，但**过渡动画期间会产生中间 alpha**，而 `MiniPlayerBar` 是玻璃祖先 → 动画期间玻璃失效/闪 | **中**。显隐动画改 `offset`/`scale`，或接受过渡期短暂失效 |

其余 `.opacity` 命中（`BottomDock.swift:428` 的 `dimmed ? 0.65 : 1`）作用在进度环 `Circle()` 上，**不是玻璃祖先**，无影响。

### 坑 2：嵌套玻璃要 `UIGlassContainerEffect` —— **属实，但我们当前不需要**

- 官方定义：容器把**同一 `contentView` 下**的多个玻璃子视图合并成一个渲染，`spacing` 决定多近开始融合。
- 我们现状：`.liquidGlass(` 全仓只有 **2 处**真实调用（`BottomDock.swift:624`、`MiniPlayerBar.swift:221`），分属两个视图，**不嵌套**。
- 判定：**当前不引入容器**。等 dock 与迷你条需要「靠近时融合」，或同屏出现 3+ 个玻璃面时再上。
- 反面提醒：HIG 反模式明确写了「Multiple separate glass effects without container」和「Glass-on-glass stacking」。若未来 `MiniPlayerBar` 浮在 `BottomDock` 之上且两者都开玻璃 → 两个独立玻璃面贴着，属反模式，**那时必须上容器**。

### 坑 3：highContrast 下要关掉 —— **半对，对原生玻璃是错的**

- 系统材质（含 `UIGlassEffect`）会**自动适配**无障碍设置：「Reduced Transparency → 增加磨砂」「Increased Contrast → 更硬的边和色」（`LiquidGlassReference` 1.6 节，与 Apple 一贯材质行为一致）。
- 所以：**`colorSchemeContrast == .increased` 时反而应继续用原生玻璃**——它自己会变清晰；关掉它退回我们的 shader，等于把一份没做无障碍适配的自绘玻璃顶上去，是**退化**。
- 我们的 shader 才需要在 Increase Contrast 下关掉。
- 建议：`useNative` 只保留 `accessibilityReduceTransparency` 一个 gate，**去掉 `contrast != .increased`**。
- 置信度说明：`Reduce Transparency` gate 保守保留（成本为零）；`Increase Contrast` 这条 Apple 未在 `UIGlassEffect` 页面明写，依据是「系统材质自动适配」这一贯行为 + 社区文档，**建议真机跑一次「设置 → 辅助功能 → 显示与文字大小 → 增强对比度」目视确认**。

### 坑 4（新增，仓库源码实证）：改了 `tintColor` 不会刷新，必须换新 effect 重新赋值

`ryanashcraft/FabBar` → `Sources/FabBar/Internal/GlassTabBarView.swift:156-163`：

```swift
override func tintColorDidChange() {
    super.tintColorDidChange()
    // Create a new effect since modifying existing effect's tintColor doesn't update visuals
    let newEffect = UIGlassEffect()
    newEffect.isInteractive = true
    newEffect.tintColor = tintColor
    fabGlassView.effect = newEffect
}
```

### 坑 5（新增）：`effect = nil` 是 dematerialize，赋值包在 `UIView.animate` 里是 materialize 动画

WWDC25-284 官方样例：

```swift
UIView.animate { effectView.effect = glassEffect }   // 淡入
// effectView.effect = nil                           // 淡出
```

我们目前直接赋值（无动画），可接受；想要「玻璃浮现」质感时这里只差一行。

### 坑 6（新增）：FabBar 用的 `cornerConfiguration` 不是公开文档 API

`FabBar` 的 `GlassTabBarView.swift:150` 有 `segmentedGlassView.cornerConfiguration = .capsule()`。
但 `UIVisualEffectView` 官方 Topics 只有 `init(effect:)` / `init?(coder:)` / `contentView` / `effect` 四项，`uikit/uivisualeffectview/cornerconfiguration` **404**。

→ **不采用**。圆角继续走现有的 `layer.cornerRadius + layer.cornerCurve + clipsToBounds`（「masks directly applied to the view」= 官方支持路径）。

---

## 四、可直接编译的代码

### 4.1 替换 `ios/ios-shell/Views/LiquidGlassNative.swift` 全文

改动点：删掉全部反射；直连类型；补上 `tint` / `isInteractive`（现在这两个参数是死的）；用 `#if compiler(>=6.2)` 保护，未来 CI 若退回旧工具链会整体编译掉并安全返回 `nil`（写法来源：`rryam/LiquidGlasKit` → `Sources/LiquidGlasKit/GlassEffect.swift:61`）。

```swift
import SwiftUI
import UIKit

/// iOS 26 原生液态玻璃（`UIGlassEffect`）—— 直连类型版。
///
/// ## 为什么删掉了反射
/// 旧实现用 `NSClassFromString("UIGlassEffect")` + `perform("initWithStyle:")`，
/// 前提是「CI 的 Xcode 16 没有 iOS 26 SDK」。该前提已作废（CI = Xcode 26.6 / Swift 6.2）。
/// 而且旧实现在静态层面就是死的：
///   · `init(style:)` 的 ObjC 标识是 `c:objc(cs)UIGlassEffect(cm)effectWithStyle:` ——
///     是**类方法**，实例上没有 `initWithStyle:`，`responds(to:)` 为 false 直接 return nil；
///   · `perform(_:with:)` 的 `with:` 是对象指针，传 Int 会被装箱成 NSNumber → 参数错位；
///   · `cls.init()` 之后再 perform 一次 init = 二次初始化。
/// 结果：`isSupported == true` 但 `makeEffect() == nil`，视图是一块空 UIVisualEffectView。
///
/// ## API 来源（逐条可查）
/// · `UIGlassEffect.Style` = { `.regular`, `.clear` }
///   —— developer.apple.com/documentation/uikit/uiglasseffect/style（topicSections: Enumeration Cases）
/// · `init(style: UIGlassEffect.Style)`
///   —— .../uikit/uiglasseffect/init(style:)
/// · `var isInteractive: Bool`
///   —— .../uikit/uiglasseffect/isinteractive
/// · `@NSCopying var tintColor: UIColor?`
///   —— .../uikit/uiglasseffect/tintcolor
/// · `UIGlassContainerEffect.spacing: CGFloat`
///   —— .../uikit/uiglasscontainereffect/spacing
/// · `UIGlassEffect()` 无参初始化 + `UIView.animate { effectView.effect = glass }` 触发 materialize
///   —— WWDC25-284《Build a UIKit app with the new design》官方样例
/// · 改 tintColor 必须换新 effect 才会刷新
///   —— ryanashcraft/FabBar: Sources/FabBar/Internal/GlassTabBarView.swift:156-163（MIT）
/// · `#if compiler(>=6.2)` + `if #available(iOS 26.0, *)` 双层保护
///   —— rryam/LiquidGlasKit: Sources/LiquidGlasKit/GlassEffect.swift:61（MIT）
///
/// ## 保持不变的对外接口
/// · `LiquidGlassNative.isSupported: Bool`
/// · `LiquidGlassNative.makeEffect(style: Int) -> UIVisualEffect?`
/// → `LiquidGlass.swift` 的三级调度**不用改**。
enum LiquidGlassNative {

    // MARK: - Style（UIKit 只有两态）

    /// `UIGlassEffect.Style` 的 Int 投影，只为兼容旧的 `makeEffect(style: Int)` 签名。
    /// 注意：rawValue 的数值 Apple 未承诺，**不要持久化**。
    enum Style: Int {
        case regular = 0
        case clear = 1
    }

    /// 旧常量，保留以免其它文件引用断裂。
    static let regularStyle = Style.regular.rawValue
    static let clearStyle = Style.clear.rawValue

    // MARK: - 支持性

    /// 是否可走原生玻璃。直连类型后是纯编译期 + 运行期版本判断，不再需要运行时查类。
    static var isSupported: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    // MARK: - 工厂

    /// 兼容旧签名的一参版本。
    @MainActor
    static func makeEffect(style: Int = regularStyle) -> UIVisualEffect? {
        makeEffect(style: style, tint: nil, isInteractive: false)
    }

    /// 创建原生玻璃 effect。
    /// - Parameters:
    ///   - style: `Style.regular`（默认）或 `Style.clear`
    ///   - tint: 着色。全透明会被当作「不着色」忽略
    ///   - isInteractive: 是否启用按压弹性反馈。纯装饰底板传 false
    /// - Returns: 不支持时返回 `nil`，调用方必须能回退
    @MainActor
    static func makeEffect(style: Int = regularStyle,
                           tint: Color?,
                           isInteractive: Bool) -> UIVisualEffect? {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let uiStyle: UIGlassEffect.Style = (style == clearStyle) ? .clear : .regular
            let effect = UIGlassEffect(style: uiStyle)
            effect.isInteractive = isInteractive
            if let tint {
                let uiColor = UIColor(tint)
                // 全透明等价于不着色：不设 tintColor，让系统材质自己渐变
                if uiColor.cgColor.alpha > 0 {
                    effect.tintColor = uiColor
                }
            }
            return effect
        }
        #endif
        return nil
    }

    /// 玻璃容器：把同一 `contentView` 下的多个玻璃子视图合并渲染，`spacing` 是开始融合的距离。
    /// 我们现在只有 dock / 迷你条两处、且不嵌套 —— **暂不需要**；
    /// 等两个玻璃面要靠在一起融合时再启用（来源：UIGlassContainerEffect Overview + WWDC25-284）。
    @MainActor
    static func makeContainerEffect(spacing: CGFloat) -> UIVisualEffect? {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            let container = UIGlassContainerEffect()
            container.spacing = spacing
            return container
        }
        #endif
        return nil
    }
}
```

### 4.2 配套修补 `ios/ios-shell/Views/NativeGlassBackground.swift`

**为什么必须补：** 现在的 `makeUIView` 里 `tint` / `isInteractive` 两个属性**从头到尾没被用过**——`makeEffect()` 是无参调用的。即使反射修好，tint 也永远不生效。

```swift
import SwiftUI
import UIKit

/// 把 `UIGlassEffect` 垫在内容后面的 SwiftUI 包装（iOS 26+）。
///
/// 坑（已按 Apple 文档核实）：
///  · 父级 `.opacity()`（中间值）/ `.mask` / `.compositingGroup()` 会让玻璃失效；
///    Apple 原文：mask 加在 UIVisualEffectView 的**父视图**上会抛异常。
///  · 圆角必须由 effect view **自己**裁（`layer.cornerRadius` + `clipsToBounds`），
///    外层不要再 `.clipShape` —— 那是给父视图加 mask。
///  · 改 tintColor 后必须换一个**新的** effect 重新赋值才刷新（FabBar 实证）。
struct NativeGlassBackground: UIViewRepresentable {
    let radius: CGFloat
    let tint: Color?
    let isInteractive: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var appliedTintAlpha: CGFloat = -1
        var appliedInteractive = false
    }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView()
        // 纯装饰层：不吃触摸、不进无障碍树
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        apply(to: view, context: context, forceEffect: true)
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        apply(to: view, context: context, forceEffect: false)
    }

    private func apply(to view: UIVisualEffectView,
                       context: Context,
                       forceEffect: Bool) {
        let r = max(0, radius)
        if view.layer.cornerRadius != r {
            view.layer.cornerRadius = r
            view.layer.cornerCurve = .continuous
            view.clipsToBounds = true
        }

        let alpha = tint.map { UIColor($0).cgColor.alpha } ?? 0
        let needsNewEffect = forceEffect
            || view.effect == nil
            || context.coordinator.appliedTintAlpha != alpha
            || context.coordinator.appliedInteractive != isInteractive
        guard needsNewEffect else { return }

        // 不支持时 makeEffect 返回 nil：保留 nil effect，由上层 LiquidGlass.swift 回退，不在这里兜底
        view.effect = LiquidGlassNative.makeEffect(tint: tint, isInteractive: isInteractive)
        context.coordinator.appliedTintAlpha = alpha
        context.coordinator.appliedInteractive = isInteractive
    }
}
```

### 4.3 `LiquidGlass.swift` 的两处一行改动（**建议但非必须**，交 Lead 定夺）

| 行 | 现状 | 建议 |
|---|---|---|
| `LiquidGlass.swift:76` | native 分支在 `.background(NativeGlassBackground(...))` 之后又 `.clipShape(RoundedRectangle(...))` | **删掉这一行**。圆角已由 effect view 自裁；这行等于给 `UIVisualEffectView` 的父视图加 mask，Apple 明说会导致玻璃失效甚至抛异常 |
| `LiquidGlass.swift` `useNative` | `LiquidGlassNative.isSupported && !reduceTransparency && contrast != .increased` | **去掉 `contrast != .increased`**。原生玻璃自动适配「增强对比度」，关掉它反而退回没做无障碍适配的自绘 shader |

> 若 Lead 要求「`LiquidGlass.swift` 一个字都不动」，4.1 + 4.2 仍可编译可运行，只是圆角被 mask 两次、增强对比度下会不当回退到 Metal —— 属「能跑但不够对」，可留到下一轮。

---

## 五、自研 Metal SDF 折射 shader：还值不值得留

### 5.1 能力对位

| 能力 | 我们的 shader（`LiquidGlassModifier`） | 原生 `UIGlassEffect` |
|---|---|---|
| 背景折射（SDF 采样） | ✅ 参数可调 `strength` / `dispersion` | ✅ 系统算法，不可调 |
| RGB 色散 | ✅ `dispersion` | 系统内建 |
| 菲涅尔边缘 | ✅ | 系统内建 |
| 磨砂度 | ✅ `frost` 可调 | 不可调 |
| 按压弹性反馈 | ❌ | ✅ `isInteractive` |
| 自动适配「降低透明度 / 增强对比度」 | ❌ 要自己写 | ✅ 系统负责 |
| materialize / dematerialize 动画 | ❌ | ✅ `UIView.animate` 一行 |
| 随系统观感升级（iOS 26.x 调参） | ❌ 固定 | ✅ 跟着系统走 |
| GPU 成本 | **高**（每像素多次采样；代码注释里写了「用户反馈非常卡」） | 系统优化路径，低 |
| 可用版本 | iOS 17+ | iOS 26+ |

### 5.2 判断

**保留，但降级为「iOS 17–25 专用回退」，不再作为 iOS 26+ 的可选项。**

理由按优先级：

1. **不得不留。** 部署目标是 iOS 17.0，iOS 17–25 没有原生玻璃，删掉 shader 等于这些系统全退回 `.ultraThinMaterial`（规范里判定的失败态）。
2. **iOS 26+ 上它没有不可替代性。** 5.1 表里原生在「交互反馈、无障碍自适应、随系统升级、GPU 成本」四项全面胜出；我们能调的三个参数属「美术手感」，而 HIG 的立场是玻璃应该是系统材质、不该被逐 App 重新发明。
3. **它现在还带来真实成本。** `BottomDock.swift:615` `DockGlassStyle` 与 `MiniPlayerBar.swift` `glassBackdrop` 都把真玻璃藏在 `ting.glass.experimental.v1` 开关后面、默认关——注释写的理由是 layerEffect 太慢、用户反馈「非常卡」。**换成原生实现后，这个开关在 iOS 26+ 上可以安全默认打开**（成本从「每像素十几次采样」变成系统材质）。这才是本次替换最大的产品收益，比「删掉反射」重要得多。
4. **唯一值得保留自研的场景**：iOS 26+ 上若需要**父视图带 opacity 动画**的区域显示玻璃（原生在这些地方会失效），或需要折射参数与设计稿像素级对齐。这两条目前都不成立。
5. **反例参照**：`DnV1eX/LiquidGlassKit`（493★）在 iOS 26+ 上仍自研重实现，理由是「unlocks advanced customization beyond the native system's limits」——但它同时承认 iOS 26.2 起 `CABackdropLayer` 取背景那条路已失效、只能退回更耗 CPU 的公开 API 方案。**这正是自研玻璃的长期维护税**，我们不值得付；且该仓库**没有 LICENSE 文件**，代码不可用。

### 5.3 一句话交代给 Lead

> shader 留着当 iOS 17–25 的腿，但别在 iOS 26 上给它留开关位；原生接上之后，把 `ting.glass.experimental.v1` 在 iOS 26+ 上默认打开，比继续优化 shader 划算得多。

---

## 六、验收清单

| 项 | 命令 / 方式 | 期望 |
|---|---|---|
| 静态预检 | `bash ios/precheck-swift.sh` | PASS（当前基线已 PASS，74 个 Swift 文件） |
| import 白名单 | `bash ios/check-whitelist.sh` | PASS（只需 `Foundation`/`SwiftUI`/`UIKit`，均在白名单） |
| 令牌漂移 | `python3 tools/check-token-drift.py` | PASS（本次不新增任何颜色/字号/间距/圆角字面量） |
| pbxproj | 不需要改动 | `LiquidGlassNative.swift` 已在编译列表 |
| 真机 | 开 `ting.glass.experimental.v1`，看 `CrashLog` 的 `GLASS` 行 | 出现 `path=native`（旧实现只会 `path=metal`） |
| 真机 | 设置 → 辅助功能 → 显示与文字大小 → 增强对比度 | 玻璃变清晰而非消失 |
| 真机 | 迷你条 0→1 显隐动画 | 观察是否闪（§3 坑 1 的残留风险） |

---

## 七、来源索引

**Apple 官方**
- `https://developer.apple.com/documentation/uikit/uiglasseffect`
- `https://developer.apple.com/documentation/uikit/uiglasseffect/style`
- `https://developer.apple.com/documentation/uikit/uiglasseffect/init(style:)`
- `https://developer.apple.com/documentation/uikit/uiglasseffect/isinteractive`
- `https://developer.apple.com/documentation/uikit/uiglasseffect/tintcolor`
- `https://developer.apple.com/documentation/uikit/uiglasscontainereffect`
- `https://developer.apple.com/documentation/uikit/uivisualeffectview`（alpha / mask 两大坑的原文出处）
- `https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)`
- `https://developer.apple.com/documentation/swiftui/glass`
- `https://developer.apple.com/documentation/swiftui/glasseffectcontainer`
- WWDC25-284《Build a UIKit app with the new design》（`UIGlassEffect` / `UIGlassContainerEffect` 官方样例代码）

**开源仓库（已浅克隆并全文 grep）**
- `ryanashcraft/FabBar`（MIT）— `Sources/FabBar/Internal/GlassTabBarView.swift`
- `rryam/LiquidGlasKit`（MIT）— `Sources/LiquidGlasKit/GlassEffect.swift`
- `conorluddy/LiquidGlassReference`（无 License）— `README.md` §4.5 / §4.6 / §5.4
- `DnV1eX/LiquidGlassKit`（无 LICENSE 文件）— `README.md`（自研重实现的取舍依据）
- `youshen2/MeloX`（GPL-3.0，不可分发）— `MeloXDesktop/Features/Player/Chrome/DesktopNowPlayingGlass.swift:7` 确认用原生 `.glassEffect(`
- `LerSent001/orb`（MIT）— 全库 `UIGlassEffect` 命中 0
- `GetStream/awesome-liquid-glass`（无 License）— 示例合集，未采用
