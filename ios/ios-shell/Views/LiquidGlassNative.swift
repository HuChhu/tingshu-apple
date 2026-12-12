import SwiftUI
import UIKit

/// iOS 26 原生液态玻璃（UIGlassEffect）—— 直连类型版。
///
/// ## 为什么删掉了反射（2026-12-08）
/// 旧实现用 NSClassFromString("UIGlassEffect") + perform("initWithStyle:")，
/// 前提是「CI 的 Xcode 16 没有 iOS 26 SDK」。该前提**已作废**（CI 实测 = Xcode 26.6 / Swift 6.2）。
/// 而且旧实现在静态层面就是死的：
///   · init(style:) 的 ObjC 标识是 c:objc(cs)UIGlassEffect(cm)effectWithStyle: ——
///     是**类方法**，实例上没有 initWithStyle:，responds(to:) 为 false → 第一个 guard 就 return nil；
///   · perform(_:with:) 的 with: 是对象指针，传 Int 会被装箱成 NSNumber → 参数错位；
///   · cls.init() 之后再 perform 一次 init = 二次初始化。
/// 结果：isSupported == true 但 makeEffect() == nil，渲染出一块全透明的空 UIVisualEffectView。
///
/// ## API 来源（逐条可查）
/// · UIGlassEffect.Style 只有 { .regular, .clear }（没有 prominent / identity / interactive）
///   —— Apple 文档 UIGlassEffect/Style 的 topicSections（Enumeration Cases）
/// · init(style: UIGlassEffect.Style)、var isInteractive: Bool、@NSCopying var tintColor: UIColor?
///   —— Apple 文档对应页
/// · UIGlassContainerEffect.spacing: CGFloat，子玻璃要加进它的 contentView 才融合
/// · #if compiler(>=6.2) + if #available(iOS 26.0, *) 双层保护
///   —— rryam/LiquidGlasKit Sources/LiquidGlasKit/GlassEffect.swift:61（MIT）
enum LiquidGlassNative {

    // MARK: - Style（UIKit 只有两态）

    /// UIGlassEffect.Style 的 Int 投影，只为兼容旧的 makeEffect(style: Int) 签名。
    /// 注意：rawValue 数值 Apple 未承诺，**不要持久化**。
    enum Style: Int {
        case regular = 0
        case clear = 1
    }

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
    ///   - style: Style.regular（默认）或 Style.clear
    ///   - tint: 着色。全透明会被当作「不着色」忽略
    ///   - isInteractive: 是否启用按压弹性反馈。纯装饰底板传 false
    /// - Returns: 不支持时返回 nil，调用方必须能回退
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

    /// 玻璃容器：把同一 contentView 下的多个玻璃子视图合并渲染，spacing 是开始融合的距离。
    /// 【R6/G1-C3】dock 的 iOS 26 路线走 SwiftUI `GlassEffectContainer`；
    /// 本 UIKit 工厂保留为备用路线（当前零调用点），等需要在 UIKit 层融合两个玻璃面时接线。
    /// 来源：UIGlassContainerEffect Overview + WWDC25-284。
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
