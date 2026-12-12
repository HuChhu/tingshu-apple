import SwiftUI
import UIKit

/// 120Hz / ProMotion 支持（X1 2026-12-08）。
///
/// 事实（Apple 官方文档 quartzcore/optimizing-iphone-and-ipad-apps-to-support-promotion-displays）：
///   · 不设 `CADisableMinimumFrameDurationOnPhone=true`，Core Animation 不会使用 60Hz 以上的帧率 —— 这是**必须的一步**，已加进 Info.plist；
///   · 「The system automatically handles frame pacing for UIKit, SpriteKit, **SwiftUI**, and CAAnimation animations for you.」
///     → SwiftUI 的动画/滚动帧率由系统按需调度，**不需要**我们再挂探针去设 preferredFrameRateRange；
///   · `preferredFrameRateRange` 只属于 `CADisplayLink` 与 `CAAnimation`（自定义逐帧动画才需要）。
///     `CALayer.preferredFrameRateRange` **不存在**（Apple 文档 404），网上流传的「给 layer 设一下就行」是错的，写了会编译失败。
///
/// 所以这个文件**不做假加速**：只做三件真事 ——
///   1. 读出设备真实的最大刷新率（UIScreen.maximumFramesPerSecond），
///   2. 读出 Info.plist 里那个 key 有没有生效，
///   3. 启动时打一条日志，便于真机核对「到底跑在 60 还是 120」。
enum ProMotionSupport {

    /// 设备屏幕能到的最大帧率（iPhone 13 Pro 及以上 = 120；其它 = 60）
    static var maxFramesPerSecond: Int {
        UIScreen.main.maximumFramesPerSecond
    }

    /// Info.plist 的 CADisableMinimumFrameDurationOnPhone 是否已置 true
    static var isMinimumFrameDurationDisabled: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "CADisableMinimumFrameDurationOnPhone") as? Bool) ?? false
    }

    /// 是否具备高刷能力且已解锁（两者都满足才可能真的跑 120）
    static var isHighRefreshEnabled: Bool {
        maxFramesPerSecond > 60 && isMinimumFrameDurationDisabled
    }

    private static var logged = false

    /// 启动时打一条（只打一次），真机用日志核对
    static func logOnce() {
        guard !logged else { return }
        logged = true
        CrashLog.write("PROMOTION",
                       "maxFps=\(maxFramesPerSecond) plistKey=\(isMinimumFrameDurationDisabled) highRefresh=\(isHighRefreshEnabled)")
    }
}

extension View {
    /// 挂在根视图上：只做能力探测与日志，不改变任何渲染行为（SwiftUI 本来就由系统调度帧率）
    func proMotionDiagnostics() -> some View {
        onAppear { ProMotionSupport.logOnce() }
    }
}
