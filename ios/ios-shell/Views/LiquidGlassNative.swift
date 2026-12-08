import UIKit

/// iOS 26 原生液态玻璃（`UIGlassEffect`）的反射封装。
///
/// 为什么用反射：CI 的 `macos-latest`（Xcode 16.x）**没有 iOS 26 SDK**，直接写 `UIGlassEffect`
/// 会编译失败；而 `import ObjectiveC` 又过不了本仓的 import 白名单。
/// 所以这里走最朴素的 NSObject 反射：
///   1) `NSClassFromString("UIGlassEffect")` 拿类（老 SDK 也有这个函数）
///   2) `(cls as? NSObject.Type).init()` —— UIGlassEffect 继承 NSObject，init() 是 NSObject 的
///   3) `perform("initWithStyle:", with: style)` 完成真正的初始化
///   4) 转回 `UIVisualEffect`；任何一步失败都返回 nil，调用方回退到 Metal / 材质
///
/// 文档（iOS 26.0+）：`class UIGlassEffect: UIVisualEffect`，`init(style:)`、
/// `var isInteractive: Bool`、`var tintColor: UIColor?`。
enum LiquidGlassNative {

    /// 只在 iOS 26+ 且运行时真的存在 UIGlassEffect 时才算支持
    static var isSupported: Bool {
        if #available(iOS 26.0, *) {
            return NSClassFromString("UIGlassEffect") != nil
        }
        return false
    }

    /// `UIGlassEffect.Style` 的 rawValue 文档没写死顺序，默认按 0 = regular 试；
    /// 万一不同，最坏情况是拿到 clear/prominent 风格，仍然是原生玻璃（不影响可用性）。
    static let regularStyle = 0

    /// 创建原生玻璃 effect；不支持或反射失败返回 nil（调用方必须能回退）。
    /// - 注意：`isInteractive` / `tintColor` 不在这里设置 ——
    ///   用 KVC 改未知 key 会抛 ObjC 异常（Swift 接不住），而我们默认就要「不可交互 + 无色染」。
    static func makeEffect(style: Int = regularStyle) -> UIVisualEffect? {
        guard isSupported else { return nil }
        guard let cls = NSClassFromString("UIGlassEffect") as? NSObject.Type else { return nil }
        let obj = cls.init()
        let initSel = NSSelectorFromString("initWithStyle:")
        guard obj.responds(to: initSel) else { return nil }
        // 【关键】Objective-C 的 init 会**返回对象指针**（类簇/工厂可能返回不同对象），
        // 必须用 perform 的返回值，不能忽略后继续用 obj —— 否则可能拿到未完成初始化的实例。
        if let result = obj.perform(initSel, with: style),
           let effect = result.takeUnretainedValue() as? UIVisualEffect {
            return effect
        }
        // 极少数实现返回 nil（就地初始化），此时 obj 本身已是可用实例
        return obj as? UIVisualEffect
    }
}
