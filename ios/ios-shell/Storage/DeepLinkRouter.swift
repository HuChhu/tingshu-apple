import Foundation

/// 深链接目标（打开专辑时携带的载荷；BookCard 不是 Identifiable，包一层给 navigationDestination 用）
/// navigationDestination(item:) 要求 Hashable。
/// BookCard 是桥接生成的类型、不好直接加协议，所以只按 (id, trackId) 判等 ——
/// 深链接的目标本来就是「哪个专辑的哪一集」，这组值唯一确定一次跳转。
struct DeepLinkAlbum: Identifiable, Hashable {
    let id: Int64
    let card: SharedBridge.BookCard
    let sourceId: String
    let trackId: Int64

    init(card: SharedBridge.BookCard, sourceId: String, trackId: Int64) {
        self.id = card.albumId
        self.card = card
        self.sourceId = sourceId
        self.trackId = trackId
    }

    static func == (lhs: DeepLinkAlbum, rhs: DeepLinkAlbum) -> Bool {
        lhs.id == rhs.id && lhs.trackId == rhs.trackId && lhs.sourceId == rhs.sourceId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(trackId)
        hasher.combine(sourceId)
    }
}

extension Notification.Name {
    /// 深链接打开失败。`object` = 给用户看的短句（String），由根视图挂横幅。
    static let deepLinkFailed = Notification.Name("tingshu.deepLink.failed")
}

/// 深链接分发（W3）。解析在引擎里（DeepLinkParser），这里只负责"跳哪去"。
/// 为什么不在 Swift 里解析：本机没有 Xcode，纯 Swift 解析器无法回归；放 Kotlin 后能进 jvmTest。
enum DeepLinkRouter {

    /// 打开专辑（CategoryView 收到后 push 到 AlbumView）
    static let openAlbum = Notification.Name("tingshu.deepLink.openAlbum")

    /// 处理一条 onOpenURL 进来的链接；无法识别时什么都不做（不猜）
    @MainActor
    static func handle(_ url: URL) {
        guard let link = SharedBridge.parseDeepLink(url.absoluteString) else {
            CrashLog.write("DEEPLINK", "ignore unknown link")
            return
        }
        switch link.host {
        case "search":
            // 【task-21】搜索统一在书架：切到书架页签，把关键词交给书架搜索页直接开搜。
            // 冷启动时书架还没挂载（TabView 懒加载），通知会被丢掉 —— 所以同时写待办箱，
            // 书架 onAppear 会消费它。
            ShelfSearchInbox.pendingKeyword = link.query
            TabRouter.switchTo(2)
            NotificationCenter.default.post(name: .shelfSearchKeyword, object: link.query)
        case "category":
            TabRouter.switchTo(1)
        case "album", "play":
            TabRouter.switchTo(1)
            Task { @MainActor in
                let src = link.source.isEmpty ? "ximalaya" : link.source
                guard let card = await SharedBridge.albumInfo(albumId: link.albumId) else {
                    CrashLog.write("DEEPLINK", "album info nil")
                    // 【R7 深链】以前静默返回：用户点了深链只看到切了个页签。给根视图一句可挂横幅的短句。
                    NotificationCenter.default.post(name: .deepLinkFailed, object: "专辑信息加载失败")
                    return
                }
                NotificationCenter.default.post(
                    name: openAlbum,
                    object: DeepLinkAlbum(card: card, sourceId: src, trackId: link.trackId)
                )
            }
        default:
            return
        }
    }
}
