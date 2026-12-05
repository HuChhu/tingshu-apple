import XCTest
@testable import UILogic

/// 回归C R3：`Sources/UILogic/Layout.swift` 是**手工薄副本**，只抄了底部留白那几条常量。
///
/// 为什么不能像同目录另外三个文件那样做成 symlink：真身 `ios/ios-shell/Storage/Layout.swift`
/// 是 import SwiftUI 且用了 UIColor（macOS 没有 UIKit），SwiftPM 这个 target 在 Linux/macOS
/// 上都编不过 —— symlink 换来的是「测试包编不了」，比「副本漂移」更糟。
///
/// 所以改用这道闸：测试直接读真身源码，比数值与公式。app 侧改了而副本没跟，这里就红。
final class LayoutSourceSyncTests: XCTestCase {

    /// 真身源码；不在仓库里运行时跳过（例如只把 PlaybackTests 目录拷出去单跑）
    private func appLayoutSource() throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        // LayoutSourceSyncTests.swift → PlaybackCoreTests → Tests → PlaybackTests → ios → 仓库根
        for _ in 0..<5 { url.deleteLastPathComponent() }
        let file = url.appendingPathComponent("ios/ios-shell/Storage/Layout.swift")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else {
            throw XCTSkip("读不到真身源码，跳过漂移检查")
        }
        return text
    }

    /// 抓 “static let <name>: CGFloat = <数字>”
    private func cgFloat(in source: String, named name: String) -> Double? {
        let needle = "static let " + name + ": CGFloat = "
        guard let found = source.range(of: needle) else { return nil }
        let tail = source[found.upperBound...].prefix { $0.isNumber || $0 == "." }
        return Double(String(tail))
    }

    func testDockConstantsMatchAppSource() throws {
        let src = try appLayoutSource()
        let dockHeight = try XCTUnwrap(cgFloat(in: src, named: "dockHeight"), "真身里找不到 dockHeight")
        let dockBaseline = try XCTUnwrap(cgFloat(in: src, named: "dockBaseline"), "真身里找不到 dockBaseline")
        XCTAssertEqual(Double(Layout.dockHeight), dockHeight, "副本 dockHeight 与真身不一致")
        XCTAssertEqual(Double(Layout.dockBaseline), dockBaseline, "副本 dockBaseline 与真身不一致")
    }

    func testBottomPaddingFormulaMatchesAppSource() throws {
        let src = try appLayoutSource()
        let squeezed = src.filter { !$0.isWhitespace }
        XCTAssertTrue(squeezed.contains("customBottomBar?barHeight+24:dockBaseline"),
                      "真身的 contentBottomPadding 公式变了，副本要跟着改")
        // 副本自身行为与公式同义（另有用例覆盖具体数值，这里只钉「和真身是同一套语义」）
        XCTAssertEqual(Layout.contentBottomPadding(customBottomBar: true), Layout.dockHeight + 24)
        XCTAssertEqual(Layout.contentBottomPadding(customBottomBar: false), Layout.dockBaseline)
    }
}
