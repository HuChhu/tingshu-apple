import Foundation

extension Notification.Name {
    /// 收藏封面后台回填补上了一本就发一次（边补边显示），收藏页收到后重读 favorites
    static let favCoversUpdated = Notification.Name("tingshu.favCoversUpdated")
}

/// 收藏封面回填：收藏页里封面空白的书（多是从「继续收听」/占位卡收藏的），进收藏页时后台补上。
/// 做法：扫 LocalStore.favorites 里 coverUrl 为空的项，每个源只开 1 路、一次最多补 8 本，
/// 用 bookDetail(loadFullPages: false, loadEpisodes: false) 只取 book 头部（一本一个请求）拿封面 →
/// LocalStore.backfillFavorite → **每补上一本就**回主线程发一次 .favCoversUpdated，收藏页边补边显示。
/// 为什么要限量、同源串行：模板站一路 10–60 秒，几十本一起打只会全部超时，还把 UserDefaults 反复整表重写。
/// 这次没补上的（详情也没封面 / 超时）本进程内不再重试，否则用户每切一次收藏页都要白打一轮请求；
/// 被 cancelAll() 取消的不算失败，下次进收藏页还会补。
enum FavCoverFix {

    /// 一次最多补几本
    private static let maxPerRun = 8
    private static let lock = NSLock()
    /// 正在跑的那一轮：收藏页反复 onAppear 时不重复起跑
    private static var running = false
    /// 这一轮在飞的取消令牌：cancelAll() 置一次，之后这轮每个请求都秒回 nil
    private static var current: SharedBridge.CancelFlag?
    /// 本次进程里试过但没补上的收藏（按 bookKey），不再重试
    private static var tried: Set<String> = []

    /// 进收藏页时调（主线程）。已经有一轮在跑就直接返回
    static func startIfNeeded() {
        lock.lock()
        if running {
            lock.unlock()
            return
        }
        running = true
        let flag = SharedBridge.CancelFlag()
        current = flag
        lock.unlock()
        Task {
            await run(flag)
            lock.lock()
            running = false
            current = nil
            lock.unlock()
        }
    }

    /// 用户打开详情页时调（和 DetailCache.cancelPrefetch 并排）：这轮回填在飞的请求全部取消。
    /// 为什么：同源限速是单飞的，回填请求排在前面会让详情页多等好几秒；取消后收藏页再出现会重新起一轮
    static func cancelAll() {
        lock.lock()
        defer { lock.unlock() }
        current?.cancel()
    }

    private static func run(_ flag: SharedBridge.CancelFlag) async {
        // tried 在锁外先拷一份（markTried 可能从别的 Task 在写），再到主线程读收藏表（和收藏页同一个口径）
        lock.lock()
        let seen = tried
        lock.unlock()
        let targets: [LocalStore.Favorite] = await MainActor.run {
            LocalStore.loadFavorites().filter { f in
                f.coverUrl.isEmpty && !seen.contains(f.id)
            }
        }
        guard !targets.isEmpty else { return }
        // 按源分组：同一个源串行（并发 1），不同源并行
        var bySource: [String: [LocalStore.Favorite]] = [:]
        for f in targets.prefix(maxPerRun) {
            bySource[f.sourceId, default: []].append(f)
        }
        await withTaskGroup(of: Void.self) { group in
            for (_, list) in bySource {
                group.addTask {
                    for f in list {
                        // 被 cancelAll 了就别再往源上打请求，在飞的会自己秒回
                        if flag.isCancelled {
                            return
                        }
                        await fix(f, flag: flag)
                    }
                }
            }
        }
    }

    /// 补一本：详情头部 → BookCard → 回填 → 通知。被取消的不记 tried
    private static func fix(_ f: LocalStore.Favorite, flag: SharedBridge.CancelFlag) async {
        // loadEpisodes: false：只拿 book 头部，一本一个请求（原来连曲目分页一起拉，模板站慢一倍）
        guard let d = await SharedBridge.bookDetail(sourceId: f.sourceId, bookUrl: f.bookUrl,
                                                    loadFullPages: false, loadEpisodes: false, cancel: flag) else {
            if !flag.isCancelled {
                markTried(f)
            }
            return
        }
        let card = SharedBridge.card(from: d.book)
        guard LocalStore.backfillFavorite(card: card, sourceId: f.sourceId) else {
            markTried(f)
            return
        }
        // 边补边显示：每补上一本就通知一次，不等整轮跑完
        await MainActor.run {
            NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        }
    }

    private static func markTried(_ f: LocalStore.Favorite) {
        lock.lock()
        defer { lock.unlock() }
        tried.insert(f.id)
    }
}
