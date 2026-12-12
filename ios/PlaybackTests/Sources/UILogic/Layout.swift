import Foundation

/// 与 ios-shell/Storage/Layout.swift 里的底部留白段落保持一致。
/// 只搬这一小段（不 import SwiftUI 的部分），让「留白判定」这条最容易算错的
/// 规则能在 Linux 上跑测试：iPhone 竖屏要自绘栏 → 补条高；iPad/横屏走系统栏 → 只补 16pt 底线。
///
/// 【为什么是副本、不是 symlink（回归C R3）】同目录 PlaybackCore/ 三个文件是 symlink，
/// 但真身 Layout.swift 是 import SwiftUI 且用了 UIColor：SwiftPM 这个 target 在 Linux（没有
/// SwiftUI）和 macOS（没有 UIKit）上都编不过，链过来等于让整个测试包编不了。
/// 副本的代价是可能漂移，所以配了一道闸 —— PlaybackCoreTests/LayoutSourceSyncTests 直接读真身源码
/// 比数值与公式，一边改了另一边没跟，swift test 就红。改这里的常量前先改真身，再跑那条用例。
enum Layout {
    static let dockHeight: CGFloat = 56
    static let dockBaseline: CGFloat = 16

    static func contentBottomPadding(customBottomBar: Bool,
                                     barHeight: CGFloat = dockHeight) -> CGFloat {
        customBottomBar ? barHeight + 24 : dockBaseline
    }
}
