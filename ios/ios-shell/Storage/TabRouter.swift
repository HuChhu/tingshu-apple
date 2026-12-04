import Foundation

/// Tab 切换路由：页面之间只发通知，RootTabView 统一收（@State + onReceive(TabRouter.switchTab)）。
/// 为什么不让各页面自己写 @AppStorage("selectedTab")：两处各写一份同一个 key，切 Tab 时一方先写、
/// 另一方要到下一帧才同步，自绘 dock 和系统 TabView 的 selection 会对不上；现在只有 RootTabView 一个真源。
enum TabRouter {
    static let switchTab = Notification.Name("dsh.switchTab")

    /// 切到第 index 个 Tab（0 首页 / 1 分类 / 2 书架 / 3 我的）；在主线程调，通知里 object 带 index
    static func switchTo(_ index: Int) {
        NotificationCenter.default.post(name: switchTab, object: index)
    }
}
