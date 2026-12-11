import SwiftUI
import UIKit

/// 共享的小型基础设施：设备信息 / 统一空态 / 通知名 / 版本号。
/// 原先的「设置页」已整段并入 MineView（「我的」= 唯一的设置页）并删除；
/// 文件名与 pbxproj 引用不动，这里剩下的都是被别处引用的类型。

/// 设备信息：用于确认包跑在什么机器上、系统是不是够新
enum DeviceInfo {
    /// 从 utsname 拿真实机型标识（如 iPhone17,1），再翻成市场名
    static var modelName: String {
        var sys = utsname()
        uname(&sys)
        let id = withUnsafeBytes(of: &sys.machine) { raw -> String in
            let bytes = raw.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
        return "\(friendlyName(id)) (\(id))"
    }

    static var systemVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    /// 屏幕逻辑尺寸与倍率（从 App 主 window 取，避免 UIScreen.main 废弃问题）
    static var screenText: String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let screen = scenes.first?.screen
        let b = screen?.bounds.size ?? CGSize(width: 0, height: 0)
        let scale = screen?.scale ?? 0
        return "\(Int(b.width))×\(Int(b.height)) @\(Int(scale))x"
    }

    /// 装在机器上的系统版本必须 >= 这个值
    static var minOS: String {
        (Bundle.main.infoDictionary?["MinimumOSVersion"] as? String) ?? "-"
    }

    /// 机型标识 → 市场名。只覆盖已知机型，未知时原样显示标识。
    private static func friendlyName(_ id: String) -> String {
        let table: [String: String] = [
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17",
            "iPhone18,4": "iPhone Air",
            "iPhone19,1": "iPhone 18 Pro",
            "iPhone19,2": "iPhone 18 Pro Max",
            "iPhone19,3": "iPhone 18",
            "iPhone19,4": "iPhone 18 Plus",
        ]
        return table[id] ?? id
    }
}

// MARK: - 统一空态（2026-12-09 表面精修）

/// 各页「暂无内容 / 加载失败」的统一表达。
///
/// 本轮之前：有的是居中一行灰字（榜单/书单），有的是图标 + 文案 + 重试按钮（各页各写一套），
/// 同一种状态三种样子。现在全部走这一个组件；底层仍是系统的 `ContentUnavailableView`（iOS 17），
/// 不自建第二套视觉，动态字体 / 无障碍行为原样保留。
///
/// 放在本文件而不是新文件：pbxproj 由 Lead 统一维护，本轮约定不新增文件。
struct SurfaceEmptyState: View {
    let icon: String
    let title: String
    /// 次要说明（可不传）
    var detail: String?
    /// 有动作时传按钮标题 + 闭包
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            if let detail = detail, !detail.isEmpty {
                Text(detail)
            }
        } actions: {
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
            }
        }
    }
}

extension Notification.Name {
    /// 音频缓存被清空（P1-10）：书架/专辑页收到后重读缓存占用
    static let audioCacheCleared = Notification.Name("tingshu.audioCacheCleared")
    /// 书架搜索失败 → 「用其他源搜」：把关键词送到浏览页
    static let browseSearchKeyword = Notification.Name("tingshu.browseSearchKeyword")
    /// 【2026-12-09】首页右上角放大镜 → 打开全网搜索（切到分类页签并聚焦搜索框）
    static let openGlobalSearch = Notification.Name("tingshu.openGlobalSearch")
    /// 登录态变化：各页面收到后刷新「引擎接管」与登录状态
    static let loginStateChanged = Notification.Name("tingshu.loginStateChanged")
}

// 【2026-12-09】去掉 private：CrashLog 的崩溃报告抬头也要用同一个格式。
// 两处各写一份的话，用户报上来的版本号可能和设置页显示的不一致。
extension Bundle {
    var versionText: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}
