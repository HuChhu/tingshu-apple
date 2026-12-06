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
    /// 本次进程里试过但没补上的收藏（bookKey → 时间）。只冷却 60 秒，不是永久拉黑：
    /// 用户可能刚换网络 / 刚登录，永久拉黑会让一本坏封面永远补不上。
    private static var tried: [String: Date] = [:]
    /// 最近播放单独一张冷却表：收藏的 id 是 bookKey，最近记录的 key 是 sourceId+bookUrl，
    /// 混在一起会把「同一本书的收藏」的失败状态错误套到最近记录上。
    private static var triedRecent: [String: Date] = [:]
    private static let retryAfter: TimeInterval = 60

    /// 列表加载失败后的强制回修（PosterThumb 调，2026-12-01）。
    ///
    /// 用户这次的问题不是「地址空」而是「地址看着合法、实际加载不出来」：
    /// isCoverUsable 只能看字符串，永远猜不到 404/403。这里用「真实加载失败」当触发条件，
    /// 拿详情接口的权威封面强制覆盖（forceFavoriteCover），同一本 10 分钟最多一次。
    private static var repairTried: [String: Date] = [:]
    /// 同时最多 2 个强修：一屏 6 行全 404 时不能把同源 1 次/秒的队列占满
    private static var repairInFlight = 0
    static func repairOnLoadFailure(_ f: LocalStore.Favorite) {
        guard !f.coverUrl.isEmpty else { return }
        lock.lock()
        guard repairInFlight < 2 else {
            lock.unlock()
            return
        }
        let now = Date()
        repairTried = repairTried.filter { now.timeIntervalSince($0.value) < 600 }
        if repairTried[f.id] != nil {
            lock.unlock()
            return
        }
        repairTried[f.id] = now
        repairInFlight += 1
        lock.unlock()
        Task {
            // 计数必须活到请求结束；放在 Task 里 defer 才能覆盖所有 return
            defer {
                lock.lock()
                repairInFlight = max(0, repairInFlight - 1)
                lock.unlock()
            }
            let flag = SharedBridge.CancelFlag()
            var cover = ""
            if let d = await SharedBridge.bookDetail(sourceId: f.sourceId, bookUrl: f.bookUrl,
                                                      loadFullPages: false, loadEpisodes: false, cancel: flag) {
                cover = d.book.coverUrl
            }
            let trimmed = cover.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty,
               let hit = await searchCard(bookUrl: f.bookUrl, title: f.title, sourceId: f.sourceId, flag: flag) {
                cover = hit.coverUrl
            }
            let incoming = cover.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !incoming.isEmpty, incoming != f.coverUrl else {
                CrashLog.write("FAVCOVER", "repair miss src=\(f.sourceId) host=\(URL(string: f.coverUrl)?.host ?? "?")")
                return
            }
            if LocalStore.forceFavoriteCover(bookUrl: f.bookUrl, sourceId: f.sourceId, coverUrl: incoming) {
                CrashLog.write("FAVCOVER", "repaired src=\(f.sourceId) host=\(URL(string: incoming)?.host ?? "?")")
                await MainActor.run {
                    NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
                }
            }
        }
    }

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
        let now = Date()
        tried = tried.filter { now.timeIntervalSince($0.value) < retryAfter }
        triedRecent = triedRecent.filter { now.timeIntervalSince($0.value) < retryAfter }
        let seen = Set(tried.keys)
        let seenRecent = Set(triedRecent.keys)
        lock.unlock()
        // 收藏 + 最近播放一起补：老播放记录里 coverUrl 也是空串，
        // 书架「最近」和首页「继续收听」同样只剩占位书壳。
        let snapshot: (favs: [LocalStore.Favorite], recents: [(bookUrl: String, title: String, sourceId: String)]) = await MainActor.run {
            let favs = LocalStore.loadFavorites().filter { f in
                // 空串和「看起来就是坏地址」的都要补：搜索卡可能带来 404 / 占位串
                (f.coverUrl.isEmpty || !LocalStore.isCoverUsable(f.coverUrl)) && !seen.contains(f.id)
            }
            var recents: [(bookUrl: String, title: String, sourceId: String)] = []
            var dedup: Set<String> = []
            for r in LocalStore.loadRecent() where r.coverUrl.isEmpty || !LocalStore.isCoverUsable(r.coverUrl) {
                let key = r.sourceId + ":" + r.bookUrl
                if dedup.insert(key).inserted, !seenRecent.contains(key) {
                    recents.append((bookUrl: r.bookUrl, title: r.bookTitle, sourceId: r.sourceId))
                }
            }
            return (favs: favs, recents: recents)
        }
        let targets = snapshot.favs
        let recents = snapshot.recents
        guard !targets.isEmpty || !recents.isEmpty else { return }
        // 按源分组：同一个源串行（并发 1），不同源并行
        var bySource: [String: [LocalStore.Favorite]] = [:]
        for f in targets.prefix(maxPerRun) {
            bySource[f.sourceId, default: []].append(f)
        }
        var recentBySource: [String: [(bookUrl: String, title: String, sourceId: String)]] = [:]
        for r in recents.prefix(maxPerRun) {
            recentBySource[r.sourceId, default: []].append(r)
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
            for (_, list) in recentBySource {
                group.addTask {
                    for r in list where !flag.isCancelled {
                        await fixRecent(bookUrl: r.bookUrl, title: r.title, sourceId: r.sourceId, flag: flag)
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
        var card = SharedBridge.card(from: d.book)
        if !LocalStore.isCoverUsable(card.coverUrl) {
            // 详情也没给封面：用书名在当前源再搜一次，命中同名/同 URL 的卡就借它的封面
            if let hit = await searchCard(bookUrl: f.bookUrl, title: f.title, sourceId: f.sourceId, flag: flag) {
                card = hit
            }
        }
        guard LocalStore.backfillFavorite(card: card, sourceId: f.sourceId, replaceCover: true) else {
            markTried(f)
            return
        }
        // 边补边显示：每补上一本就通知一次，不等整轮跑完
        await MainActor.run {
            NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        }
    }

    /// 补一条播放历史的封面：只取 book 头部，补上就通知列表刷新
    private static func fixRecent(bookUrl: String, title: String, sourceId: String,
                                  flag: SharedBridge.CancelFlag) async {
        let key = sourceId + ":" + bookUrl
        guard let d = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: bookUrl,
                                                    loadFullPages: false, loadEpisodes: false, cancel: flag) else {
            if !flag.isCancelled { markTriedRecent(key) }
            return
        }
        var card = SharedBridge.card(from: d.book)
        if !LocalStore.isCoverUsable(card.coverUrl) {
            if let hit = await searchCard(bookUrl: bookUrl, title: title, sourceId: sourceId, flag: flag) {
                card = hit
            }
        }
        guard LocalStore.backfillRecentCover(card: card, sourceId: sourceId, replaceCover: true) else {
            if !flag.isCancelled { markTriedRecent(key) }
            return
        }
        await MainActor.run {
            NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        }
    }

    /// 详情没封面时的兜底：按书名搜当前源，只接受同 bookUrl 或标题完全一致的卡，避免张冠李戴
    private static func searchCard(bookUrl: String, title: String, sourceId: String,
                                   flag: SharedBridge.CancelFlag) async -> SharedBridge.BookCard? {
        let kw = searchKeyword(from: title)
        guard !kw.isEmpty else { return nil }
        // 用独立令牌：SharedBridge.search 的 9 秒超时会 cancel 传入的 flag，
        // 如果复用 run 的 flag，一本搜索超时会把整轮收藏/最近回填都提前结束。
        let searchFlag = SharedBridge.CancelFlag()
        guard let r = await SharedBridge.search(sourceId: sourceId, keywords: kw, page: 1, cancel: searchFlag) else {
            return nil
        }
        let cards = SharedBridge.cards(from: r, defaultSource: sourceId)
        if let same = cards.first(where: { $0.bookUrl == bookUrl && LocalStore.isCoverUsable($0.coverUrl) }) {
            return same
        }
        if let exact = cards.first(where: { $0.title == title && LocalStore.isCoverUsable($0.coverUrl) }) {
            return exact
        }
        // 只放宽到「去掉标点后完全相等」，不做 contains：搜索词可能是「第二部」这种泛词，
        // 包含匹配会把别的书的封面写进收藏，replaceCover 之后再也纠不回来（ui-detail 应修-3）。
        let normalized = normalizeTitle(title)
        guard !normalized.isEmpty else { return nil }
        return cards.first(where: { normalizeTitle($0.title) == normalized && LocalStore.isCoverUsable($0.coverUrl) })
    }

    /// 从书名里提炼可搜的关键词（2026-12-01 收藏补封面失败）。
    ///
    /// 收藏里的书名常是「【高甜剧场】在暴雪时分 | 周也 王星越」这种：
    ///   · 竖线后面是演员/主播/副标题，整串搜必然 0 结果；
    ///   · 开头的【高甜剧场】是剧场标签，不是书名的一部分。
    /// 规则：先截掉 | / 丨 / ｜ 之后，再循环剥掉开头的【…】《…》「…」前缀。
    /// 剥完为空（书名本身就叫《书名》）就退回原串，绝不返回空串。
    static func searchKeyword(from title: String) -> String {
        let original = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = original
        for sep in ["|", "丨", "｜"] {
            if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) }
        }
        let afterPipe = s.trimmingCharacters(in: .whitespacesAndNewlines)
        // 只剥「标签」，不剥书名：
        //   · 【…】/「…」是剧场/栏目标签，剥掉；
        //   · 《…》只有「后面没内容」或「后面是副标题分隔符」时才取括号内，
        //     否则《斗罗大陆》第二部会被吃成「第二部」（ui-detail 建议-5）。
        var changed = true
        while changed {
            changed = false
            guard let first = s.first else { break }
            if first == "【" || first == "「" {
                let close: Character = first == "【" ? "】" : "」"
                if let idx = s.firstIndex(of: close) {
                    let rest = String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rest.isEmpty { s = rest; changed = true }
                }
            } else if first == "《" {
                if let idx = s.firstIndex(of: "》") {
                    let inner = String(s[s.index(after: s.startIndex)..<idx])
                    let rest = String(s[s.index(after: idx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let subtitle = rest.isEmpty || rest.hasPrefix("：") || rest.hasPrefix(":")
                        || rest.hasPrefix("·") || rest.hasPrefix("-") || rest.hasPrefix("—")
                    if subtitle, !inner.isEmpty { s = inner; changed = true }
                }
            }
        }
        let out = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { return out }
        return afterPipe.isEmpty ? original : afterPipe
    }

    /// 标题归一化：只留字母/数字/汉字，用来做「去标点后相等」的弱匹配
    private static func normalizeTitle(_ s: String) -> String {
        String(s.filter { $0.isLetter || $0.isNumber })
    }

    private static func markTried(_ f: LocalStore.Favorite) {
        lock.lock()
        defer { lock.unlock() }
        tried[f.id] = Date()
    }

    private static func markTriedRecent(_ key: String) {
        lock.lock()
        defer { lock.unlock() }
        triedRecent[key] = Date()
    }
}
