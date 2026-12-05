import SwiftUI

// ============================================================
// 发现页推荐流（2026-11-29）
// HomeView 只管画；取数、翻页、去重、缓存都在这里。
// ============================================================

/// 推荐流的状态机。
///
/// 以前「发现」= 三个写死的关键词各搜第一页 —— 永远是那几十本，下拉也刷不出新东西。
/// 现在是一页一页取的推荐流：榜单 + 官方推荐 + 猜你喜欢，滚到底自动续页。
/// 「换一批」/ 下拉 = 换一个种子（seed）；引擎按种子决定取哪些书，同一个种子内容是确定的。
@MainActor
final class FeedModel: ObservableObject {
    @Published private(set) var blocks: [SharedBridge.FeedBlock] = []
    @Published private(set) var hotWords: [String] = []
    /// 第一页在加载（手上一点内容都没有时才显示骨架）
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    @Published private(set) var reachedEnd = false
    /// 续页失败（只影响页脚那一行，不打掉已有内容）
    @Published private(set) var moreFailed = false
    /// 换一批 / 下拉刷新失败、但手上还有旧内容：旧内容整批保留，页脚给一行「刷新失败」+ 继续加载
    ///（页脚哨兵已经触发过，什么都不改的话它就停在那里，要滚出滚入才会动）
    @Published private(set) var refreshFailed = false
    /// 一共取到过几页（只增不减）。页脚哨兵靠它判断「该不该再翻」—— 只看条数的话，某一页全是重复时
    /// 条数不变；只看「本批页数」的话，换一批后页数又从 1 数起、条数可能恰好相同。两种情况流都会悄悄停住。
    @Published private(set) var pages = 0
    @Published private(set) var errorText: String?

    init() {
        // [catalog] 热搜词先用离线快照垫上，实时流回来再覆盖
        hotWords = CatalogStore.hotwords
    }

    private var seed: Int64 = 0
    private var lastSeed: Int64 = 0
    private var nextPage = 1
    private var seen: Set<String> = []
    private var generation = 0
    private var homeSource = ""
    /// 续页连续几页一块都没加进来（全是重复 / 空块）：到 3 就判到底，免得页脚哨兵空转
    private var emptyStreak = 0
    /// 上次刷新 / 换批被页面消失打断（Task 被取消）：回到页面时把没做完的那一步接上
    private var reloadInterrupted = false

    /// 进页面时调用：已经加载过就什么都不做；有缓存先铺屏；缓存不新鲜再后台刷新。
    func start() async {
        // 被打断的那次不算失败：手上没内容就重取第一页，有内容就接着续页
        if reloadInterrupted {
            reloadInterrupted = false
            if !blocks.isEmpty {
                loadMore()
                return
            }
        }
        guard blocks.isEmpty else { return }
        if SourceSettings.homeSourceId == "ximalaya", let cached = DiscoverFeedCache.load() {
            homeSource = "ximalaya"
            apply(cached.page, appending: false)
            // 续页要用缓存那一批的种子；否则第 2 页会拿 seed=0 的另一批，和缓存的第一页接不上
            seed = cached.page.seed
            lastSeed = max(lastSeed, seed)
            // 有偏好时不认「新鲜缓存」：缓存里只有官方流，偏好热门块必须按当前标签重算
            if Date().timeIntervalSince(cached.savedAt) < DiscoverFeedCache.freshFor,
               RecommendPrefs.selected.isEmpty {
                return
            }
        }
        await reload()
    }

    /// 换一批 / 下拉刷新 / 主页源变了：换种子，整页重来。
    func reload() async {
        generation += 1
        let gen = generation
        // 同一秒内连点两次也要换出不一样的内容：种子只增不减
        let newSeed = max(Int64(Date().timeIntervalSince1970), lastSeed + 1)
        lastSeed = newSeed
        let home = SourceSettings.homeSourceId
        // 换批期间一律算「加载中」：界面只在手上没内容时才画骨架，所以旧内容不会被骨架顶掉；
        // 但 loadMore 会因此被挡住 —— 否则新旧批交替的窗口里起来的续页，会把旧批的下一页追加到新批后面。
        loading = true
        loadingMore = false
        errorText = nil
        moreFailed = false
        refreshFailed = false
        // 新一批从头开始：兜底流的批号 +1、游标清零（旧批的任务回来后对不上批号，不再碰共享状态）
        let batch = DiscoverFallback.beginBatch()

        // 偏好热门块和官方第一页并发取：每个标签的搜索自带 9 秒上限，串行会把下拉刷新拖到 20 秒以上
        // 偏好块只用「主页源」搜：模板站搜索 10–60 秒，不做偏好块；主页源必须在启用集合里
        let prefSourceId = preferenceSourceId(for: home)
        async let prefResult = preferenceBlocks(sourceId: prefSourceId,
                                                tags: RecommendPrefs.orderedSelected,
                                                seed: newSeed)

        var page: SharedBridge.FeedPage?
        if home == "ximalaya" {
            page = await SharedBridge.discoverFeed(seed: newSeed, page: 1)
        } else {
            page = await DiscoverFallback.page(sourceId: home, seed: newSeed, page: 1, batch: batch)
        }
        let prefBlocks = await prefResult
        guard gen == generation else { return }
        loading = false
        // 调用方 Task 被取消（页面消失 / 下拉没松手就切走了）：这次不算失败 —— 不写错误、不动旧内容，
        // 回到页面时 .task 会重跑 start()
        if Task.isCancelled {
            reloadInterrupted = true
            return
        }
        if let page, !page.blocks.isEmpty {
            // 换批成功才换成新种子、清去重表（旧内容已被整页替换）
            seed = newSeed
            homeSource = home
            seen = []
            // 偏好块插在官方第一页最前面；搜索失败的那一块已在 preferenceBlocks 里丢掉，
            // 两路都失败也只剩官方流，不会把首页打空
            let firstPage = SharedBridge.FeedPage(seed: page.seed, page: page.page, hasMore: page.hasMore,
                                                  blocks: prefBlocks + page.blocks,
                                                  hotWords: page.hotWords)
            apply(firstPage, appending: false)
            // 新一批被接受：兜底流的游标从这一批的第 1 页重新数（失败的那次不清，旧一批才接得上）
            DiscoverFallback.acceptBatch()
            // 只有喜马拉雅的第一页才落缓存：缓存不记来源，兜底页存进去后主页源切回喜马拉雅时会铺错一页
            if home == "ximalaya" {
                DiscoverFeedCache.save(page)
            }
        } else if !prefBlocks.isEmpty, blocks.isEmpty {
            // 官方第一页失败（nil / 空块）但偏好搜索拿到了：只在**手上没有旧内容**时用偏好块单独铺首屏；
            // 有旧内容时不能拿 1-2 个偏好 rail 把整屏顶掉，统一走下面的失败分支保留旧内容
            seed = newSeed
            homeSource = home
            seen = []
            // hotWords 用当前值：apply 会用 page.hotWords 覆盖，不能把旧热搜词清空
            let prefOnly = SharedBridge.FeedPage(seed: newSeed, page: 1, hasMore: false,
                                                 blocks: prefBlocks, hotWords: hotWords)
            apply(prefOnly, appending: false)
            // 新一批被接受：兜底流的游标从这一批的第 1 页重新数
            DiscoverFallback.acceptBatch()
        } else {
            // 失败：手上还有旧内容就**整批保留** —— 种子、去重表、页码、到底标志全部维持原样，
            // 续页接着旧的那批走（以前会先清去重表、复位到底标志：重复书 + 两种子混排）。
            // 什么都没有才报整页错误。
            if blocks.isEmpty {
                errorText = "推荐暂时取不到，请检查网络后重试"
            } else {
                refreshFailed = true
            }
        }
    }

    /// 偏好块用哪个源搜：只认已启用的主页源，且必须是 native/login 类型；
    /// 模板站搜索要 10–60 秒，不能拖进首页刷新的关键路径。
    private func preferenceSourceId(for home: String) -> String? {
        guard SourceSettings.enabled.contains(home),
              let item = SharedBridge.allSources().first(where: { $0.id == home }),
              item.kind == "native" || item.kind == "login" else { return nil }
        return home
    }

    /// 偏好热门：按 seed 从选中标签里轮换取 2 个，各用主页源搜第 (seed % 3) + 1 页；
    /// 该页为空且不是第 1 页时回退再搜第 1 页（窄标签有兜底，宽标签能跟着种子换页）。
    /// 结果按播放量降序取前 10（全为 0 时保持搜索原序），做成 rail 块插在官方第一页前面。
    /// 每个标签独立成败：超时 / 引擎报错 / 空结果只丢这一块，官方流不受影响。
    private func preferenceBlocks(sourceId: String?, tags: [String], seed: Int64) async -> [SharedBridge.FeedBlock] {
        guard let sourceId, !tags.isEmpty else { return [] }
        let n = tags.count
        let start = Int(((seed % Int64(n)) + Int64(n)) % Int64(n))
        let picked = (0..<min(2, n)).map { tags[(start + $0) % n] }
        let pageNo = Int(seed % 3) + 1
        // 整个偏好块最多 10 秒：每个标签的搜索链最坏是 9s 主搜索 + 9s 回退，
        // 不能让首页刷新等 18 秒；睡眠任务先醒就取消所有标签，返回已拿到的块。
        let results: [(Int, [SharedBridge.BookCard])] = await withThrowingTaskGroup(
            of: (Int, [SharedBridge.BookCard]).self,
            returning: [(Int, [SharedBridge.BookCard])].self
        ) { group in
            for (i, tag) in picked.enumerated() {
                group.addTask {
                    let cards = await loadPreferenceCards(sourceId: sourceId, tag: tag, pageNo: pageNo)
                    return (i, cards)
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 10_000_000_000)
                throw PreferenceBlocksTimeout()
            }
            var acc: [(Int, [SharedBridge.BookCard])] = []
            do {
                for try await item in group {
                    acc.append(item)
                    // 两个标签都回来了就不用等睡眠任务
                    if acc.count == picked.count {
                        group.cancelAll()
                        break
                    }
                }
            } catch {
                // 10 秒到（或调用方任务被取消）：丢掉还在跑的标签，保留已经拿到的结果
                group.cancelAll()
            }
            return acc
        }
        var blocks: [SharedBridge.FeedBlock] = []
        for (i, cards) in results.sorted(by: { $0.0 < $1.0 }) where !cards.isEmpty {
            // 全 0 说明这个源没给播放量：保持搜索原序，别把相关度打乱
            let ordered = cards.contains(where: { $0.playCount > 0 })
                ? cards.sorted { $0.playCount > $1.playCount }
                : cards
            let top = Array(ordered.prefix(10))
            blocks.append(SharedBridge.FeedBlock(id: "pref-" + picked[i], kind: "rail",
                                                 title: picked[i] + " · 热门", subtitle: "",
                                                 categoryId: 0, books: top))
        }
        return blocks
    }

    /// 书源设置变了（勾选搜索源 / 换主页源都发同一个通知）：只有主页源真的换了才整页重来。
    /// 勾几个搜索源不该把首页刷掉（连勾多个源时多次第一页请求重叠）；手上没内容（上次失败）时顺手重试一次。
    func reloadIfHomeChanged() async {
        if SourceSettings.homeSourceId == homeSource, !blocks.isEmpty {
            return
        }
        await reload()
    }

    /// 滚到底：取下一页。
    ///
    /// 【2026-11-29 第三轮复核修正】这个入口**不挂网络**：请求放进自己起的任务里。
    /// 原因：触发它的是页脚那个哨兵视图上的 .task；loadingMore 一变 true，页脚就换成「加载中…」，
    /// 哨兵被移除、它身上的任务立刻被 SwiftUI 取消 —— 请求要是跟着被取消，第二页永远拿不到
    /// （硬超时改成可取消之后，这里会每一页都被判成失败 / 被丢弃）。
    func loadMore() {
        guard !loading, !loadingMore, !reachedEnd, !blocks.isEmpty else { return }
        loadingMore = true
        moreFailed = false
        refreshFailed = false
        let gen = generation
        let s = seed
        let p = nextPage
        let src = homeSource
        // 批号在同步段取好：Task 排队期间用户可能已经换了批
        let fbBatch = DiscoverFallback.batch
        Task { [weak self] in
            guard let self else { return }
            // 喜马拉雅走引擎的推荐接口；其它源没有推荐接口，走 DiscoverFallback 的分页兜底
            //（模板站按站点分类切片，原生源按类型词 + 搜索翻页）
            let page: SharedBridge.FeedPage?
            if src == "ximalaya" {
                page = await SharedBridge.discoverFeed(seed: s, page: p)
            } else {
                page = await DiscoverFallback.page(sourceId: src, seed: s, page: p, batch: fbBatch)
            }
            self.finishMore(page, gen: gen)
        }
    }

    private func finishMore(_ page: SharedBridge.FeedPage?, gen: Int) {
        // 换批期间旧续页回来：那一轮自己已经复位过 loadingMore，这里不能再碰（会把新一轮的 true 冲掉）
        guard gen == generation else { return }
        loadingMore = false
        guard let page else {
            moreFailed = true
            return
        }
        if page.blocks.isEmpty {
            // 喜马拉雅：引擎一块都没给 = 这一路全挂了（风控 / 断网），页脚给「重试」；
            // 其它源：兜底流把自己的存货给完时回的是「到底」的空页（hasMore = false），那就是「就这些了」
            if homeSource == "ximalaya" {
                moreFailed = true
            } else {
                reachedEnd = true
            }
            return
        }
        apply(page, appending: true)
    }

    private func apply(_ page: SharedBridge.FeedPage, appending: Bool) {
        var fresh: [SharedBridge.FeedBlock] = []
        for block in page.blocks {
            let kept = block.books.filter { seen.insert(FeedKey.of($0)).inserted }
            // 引擎已经按种子去重过；这里再兜一道（缓存与新一页之间、各块之间都可能重复）
            if kept.isEmpty { continue }
            // 偏好块例外：细分题材搜索结果可能只有 1–2 本，少于 3 本也照常展示，不然用户勾了却什么都看不到
            if kept.count < 3, !block.id.hasPrefix("pref-") { continue }
            fresh.append(SharedBridge.FeedBlock(id: block.id, kind: block.kind, title: block.title,
                                                subtitle: block.subtitle, categoryId: block.categoryId,
                                                books: kept))
        }
        if appending {
            blocks = blocks + fresh
            // 一块都没加进来 = 这一页对用户是空的；连续 3 页如此就别再翻了
            if fresh.isEmpty {
                emptyStreak += 1
            } else {
                emptyStreak = 0
            }
        } else {
            blocks = fresh
            hotWords = page.hotWords
            emptyStreak = 0
        }
        nextPage = page.page + 1
        reachedEnd = !page.hasMore || emptyStreak >= 3
        pages += 1
    }
}

/// 偏好块整体超时（10 秒预算用）
private struct PreferenceBlocksTimeout: Error {}

/// 单个偏好标签的搜索链：最多 1 次主搜索 + 1 次「主搜索非 nil 且结果为空」时的 page 1 回退。
/// nil（超时 / 报错）直接当失败，不再回退，避免一个标签最坏翻倍到 18 秒。
private func loadPreferenceCards(sourceId: String, tag: String,
                                 pageNo: Int) async -> [SharedBridge.BookCard] {
    guard let r = await SharedBridge.search(sourceId: sourceId, keywords: tag, page: pageNo) else {
        return []
    }
    // 引擎快速失败（没配搜索 / 源报错）回的是「空书单 + source=error」，按失败丢块
    if r.source == "error" {
        return []
    }
    var cards = SharedBridge.cards(from: r, defaultSource: sourceId)
    // 窄标签第 2/3 页可能为空；只有主搜索真的回来了但为空才回退第 1 页
    if cards.isEmpty, pageNo > 1 {
        guard let fallback = await SharedBridge.search(sourceId: sourceId, keywords: tag, page: 1) else {
            return []
        }
        if fallback.source == "error" {
            return []
        }
        cards = SharedBridge.cards(from: fallback, defaultSource: sourceId)
    }
    return cards
}

/// 书的去重键：有专辑号用专辑号，没有用地址
enum FeedKey {
    static func of(_ c: SharedBridge.BookCard) -> String {
        c.albumId > 0 ? "a\(c.albumId)" : c.bookUrl
    }
}

/// 推荐流第一页的磁盘缓存。
///
/// 冷启动先铺上次的内容（瞬时出现），再按新鲜度决定要不要重拉；
/// 只缓存真正有内容的页，全空的页不落盘（避免把空页固化）。
enum DiscoverFeedCache {
    struct Blob: Codable {
        let savedAt: Date
        let page: SharedBridge.FeedPage
    }

    private static let key = "discoverFeed.v1"
    /// 10 分钟内的缓存算新鲜：直接用，不再重拉
    static let freshFor: TimeInterval = 10 * 60

    static func save(_ page: SharedBridge.FeedPage) {
        guard !page.blocks.isEmpty else { return }
        let blob = Blob(savedAt: Date(), page: page)
        if let data = try? JSONEncoder().encode(blob) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func load() -> Blob? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Blob.self, from: data)
    }
}

/// 主页源不是喜马拉雅时的兜底：那些源没有推荐接口，按源的类型分两种模式拼推荐流 —— 都能一直往下刷。
///   · 模板站（有站点分类）：第 1 页 = 最多 4 个分类各前 10 本的横滑块；之后每页挑一个「还有存货」的分类给 20 本两列大卡
///   · 其它（酷我/B站/蜻蜓/网易云，或没配分类的模板站）：第 1 页 = 4 个类型词各搜第 1 页前 10 本；
///     之后每页一个类型词，12 个词转一圈就翻到搜索的第 2 页、第 3 页……（源翻不出新东西时一圈就是全部）
/// 种子决定从哪个分类 / 哪个词开始，所以「换一批」对它们也有效。
///
/// 标 @MainActor 是为了下面几个静态字典：换批时旧的续页任务还在飞，新一轮第 1 页和旧续页可能同时碰它们。
/// 都放主线程上改就串行了；真正耗时的请求在桥接层（async），await 时主线程是让出去的，不会卡界面。
/// 换批靠 batch 代际识别：FeedModel.reload 开头调 beginBatch()，旧批的任务回来后对不上代际，一个字都不写；
/// 游标（served 等记忆「这一批给到哪了」的状态）要等新一批的第 1 页真的被接受才清（acceptBatch）——
/// 刷新失败 / 被取消时用户还要接着旧的一批往下翻。
@MainActor
enum DiscoverFallback {
    /// 兜底流最多几页（和引擎推荐流一样）
    static let maxPages = 20
    /// 关键词模式只转一圈（第 1 页 + 12 个词各一页）：模板站的搜索忽略页码，别的源翻不出新东西时也会提前收成这样
    private static let oneLapPages = 1 + KeywordPresets.genres.count
    /// 第 1 页固定 4 个横滑块，各给前 10 本；之后每页两列大卡给 20 本
    private static let railCount = 4
    private static let railSize = 10
    private static let gridSize = 20
    /// 首页兜底取一个模板站分类的硬上限（秒）。分类页自己等 45 秒没关系（有骨架），首页续页不能挂那么久
    private static let categoryTimeout: Double = 20
    /// 第 1 页的总预算（秒）：同一个模板站的请求是单飞串行的，4 条 rail 排队取，预算用完就先用拿到的
    private static let firstPageBudget: Double = 30

    /// 模板站每个分类的书单（源 id → 分类下标 → 书单）。模板站一个分类不分页、取一次 10–60 秒，
    /// 所以进程内缓存，后续页直接切片不再请求。取空的分类不缓存（可能是网络失败，下次再给机会）
    private static var catCache: [String: [Int: [SharedBridge.BookCard]]] = [:]
    /// 分类游标：分类下标 → 这一批续页已经给到第几本（绝对下标，含 rail 给过的那一段）
    private static var served: [Int: Int] = [:]
    /// 第 1 页的 rail 实际给了每个分类多少本（取失败 / 不足 10 本时不是 10）。每批的第 1 页重建
    private static var railServed: [Int: Int] = [:]
    /// 这一批里取不到书的分类（续页时跳过，不然每一页都先为它白等 20 秒）
    private static var deadCats: Set<Int> = []
    /// 关键词模式下这一批已经给过的书（按地址）。连续两页全是老面孔 = 这个源的搜索不翻页，别再翻第二圈
    private static var seenUrls: Set<String> = []
    private static var dupStreak = 0
    private static var keywordPaginates = true
    /// 当前批号：FeedModel.reload 开头 +1。旧批的任务回来后对不上就一个字都不写
    private static var batchId = 0

    /// 当前批号（FeedModel 续页时带上）
    static var batch: Int { batchId }

    /// 新一批开始（FeedModel.reload 开头调）：批号 +1、作废分类清空；分类缓存只留当前主页源的，换走的源顺手清掉。
    /// 返回新批号，调用方取第 1 页时带上。
    @discardableResult
    static func beginBatch() -> Int {
        batchId += 1
        deadCats = []
        let home = SourceSettings.homeSourceId
        // 先把要删的键收集出来再删：边遍历 keys 边删会撞
        let stale = catCache.keys.filter { $0 != home }
        for key in stale {
            catCache.removeValue(forKey: key)
        }
        return batchId
    }

    /// 新一批的第 1 页被接受（FeedModel.reload 成功后调）：游标从头开始。
    /// 失败 / 取消的那次不走到这里，旧一批的游标保留，「继续加载」才接得上
    static func acceptBatch() {
        served = [:]
        dupStreak = 0
        keywordPaginates = true
        // seenUrls 不在这里清：第 1 页的 rail（keywordRails）已经把这一批开头的书写进去了，
        // 清掉的话翻到 rail 用过的词时会把它们当新书、再多翻一圈空页
    }

    /// 兜底流的第 p 页。p == 1 是最多 4 个横滑块；之后每页一块两列大卡。
    /// 失败返回 nil（界面给「加载失败，点这里重试」）；第 1 页取空也算失败；续页把存货给完回「到底」的空页。
    /// batch 不是当前批（用户已经换了批）→ nil，且不碰任何共享状态。
    static func page(sourceId: String, seed: Int64, page p: Int, batch: Int) async -> SharedBridge.FeedPage? {
        guard p >= 1, batch == batchId else { return nil }
        // 这里本来就在 async 上下文：直接后台构造，冷启动也拿得到正确 kind
        let kind = await Task.detached { SharedBridge.allSources().first { $0.id == sourceId }?.kind ?? "" }.value
        // 只有模板站有站点分类；原生源没有分类接口，只能按类型词搜
        let cats = kind == "template" ? SharedBridge.categories(sourceId: sourceId) : []
        let blocks: [SharedBridge.FeedBlock]
        if cats.isEmpty {
            guard let got = await keywordBlocks(sourceId: sourceId, seed: seed, page: p, batch: batch) else { return nil }
            blocks = got
        } else {
            guard let got = await categoryBlocks(sourceId: sourceId, cats: cats, seed: seed, page: p, batch: batch) else { return nil }
            blocks = got
        }
        guard batch == batchId else { return nil }
        // 关键词模式的页数上限：模板站的搜索不翻页；原生源翻不出新东西时 keywordPaginates 会被置回 false
        var limit = maxPages
        if cats.isEmpty, kind == "template" || !keywordPaginates {
            limit = oneLapPages
        }
        if blocks.isEmpty {
            if p == 1 { return nil }
            // 续页一块都没有 = 这个源能给的就这些了：回「到底」的空页，界面显示「就这些了」而不是「加载失败」
            // （失败在两条路径里都用 nil 表示：搜索超时 / 引擎报错 / 分类取不到书）
            return SharedBridge.FeedPage(seed: seed, page: p, hasMore: false, blocks: [], hotWords: [])
        }
        return SharedBridge.FeedPage(seed: seed, page: p, hasMore: p < limit, blocks: blocks, hotWords: [])
    }

    // MARK: - 分类模式（模板站）

    /// p == 1：前 min(4, n) 个分类各取前 10 本做横滑块；p ≥ 2：按游标切一个分类的 20 本做两列大卡
    private static func categoryBlocks(sourceId: String, cats: [(String, String)], seed: Int64, page p: Int,
                                       batch: Int) async -> [SharedBridge.FeedBlock]? {
        let n = cats.count
        guard n > 0 else { return nil }
        let start = mod(seed, n)
        if p == 1 {
            return await categoryRails(sourceId: sourceId, cats: cats, start: start, batch: batch)
        }
        // 从 (start + 4 + (p - 2)) % n 起最多试 n 个分类，找到「游标之后还有书」的那个。
        // 有缓存的分类试多少个都不花钱；没缓存的要发请求（模板站一个分类 10–60 秒），一页最多只为一个分类发请求 ——
        // 半死的站不能让「加载中…」挂成一串。那一个取不到书就按失败处理（页脚给重试），并记进 deadCats，
        // 重试时跳过它试下一个 —— 不然每一页都先为它白等 20 秒。
        let first = (start + railCount + (p - 2)) % n
        var anyBooks = false
        for step in 0..<n {
            let idx = (first + step) % n
            if deadCats.contains(idx) {
                continue
            }
            let books: [SharedBridge.BookCard]
            if let hit = catCache[sourceId]?[idx] {
                books = hit
            } else {
                books = await categoryBooksCached(sourceId: sourceId, idx: idx, batch: batch)
                guard batch == batchId else { return nil }
                if books.isEmpty {
                    deadCats.insert(idx)
                    return nil
                }
            }
            if !books.isEmpty {
                anyBooks = true
            }
            let base = served[idx] ?? railServed[idx] ?? 0
            guard books.count > base else { continue }
            let end = min(books.count, base + gridSize)
            let chunk = Array(books[base..<end])
            served[idx] = end
            return [SharedBridge.FeedBlock(id: "cat-\(idx)-\(base)", kind: "grid", title: cats[idx].0, subtitle: "",
                                           categoryId: 0, books: chunk)]
        }
        // 有书的分类都给完了 → 空数组（到底）
        return anyBooks ? [] : nil
    }

    /// 第 1 页的分类横滑块：最多 4 个分类。同一个模板站的请求在引擎那边是单飞串行的，并发发也是排队，
    /// 所以这里就顺序取：每一条从自己发出时起算硬超时，整体再受第 1 页预算约束 —— 慢站不至于四条一起超时变成空页。
    private static func categoryRails(sourceId: String, cats: [(String, String)], start: Int,
                                      batch: Int) async -> [SharedBridge.FeedBlock] {
        let n = cats.count
        let wanted = min(railCount, n)
        let deadline = Date().addingTimeInterval(firstPageBudget)
        var blocks: [SharedBridge.FeedBlock] = []
        railServed = [:]
        for i in 0..<wanted {
            let idx = (start + i) % n
            var books = catCache[sourceId]?[idx] ?? []
            if books.isEmpty {
                let remain = deadline.timeIntervalSinceNow
                if remain <= 0 {
                    break
                }
                let list = await SharedBridge.categoryBooks(sourceId: sourceId, catIndex: idx,
                                                            timeout: min(categoryTimeout, remain))
                guard batch == batchId else { return [] }
                books = list.map { SharedBridge.card(from: $0) }
                // 取空不缓存（可能是网络失败）；拿到就缓存，续页切片不再请求
                if !books.isEmpty {
                    if catCache[sourceId] == nil {
                        catCache[sourceId] = [:]
                    }
                    catCache[sourceId]?[idx] = books
                }
            }
            let shown = Array(books.prefix(railSize))
            // rail 实际给了几本就记几本：取失败 / 不足 10 本的分类，续页要从真实给过的地方接着切
            railServed[idx] = shown.count
            if shown.isEmpty {
                continue
            }
            blocks.append(SharedBridge.FeedBlock(id: "cat-\(idx)", kind: "rail", title: cats[idx].0, subtitle: "",
                                                 categoryId: 0, books: shown))
        }
        return blocks
    }

    /// 续页取一个分类的书单：有缓存直接用，没有才请求（带硬超时）。取空不缓存
    private static func categoryBooksCached(sourceId: String, idx: Int, batch: Int) async -> [SharedBridge.BookCard] {
        if let hit = catCache[sourceId]?[idx] {
            return hit
        }
        let books = await SharedBridge.categoryBooks(sourceId: sourceId, catIndex: idx, timeout: categoryTimeout)
        let cards = books.map { SharedBridge.card(from: $0) }
        guard batch == batchId else { return [] }
        if cards.isEmpty {
            return cards
        }
        if catCache[sourceId] == nil {
            catCache[sourceId] = [:]
        }
        catCache[sourceId]?[idx] = cards
        return cards
    }

    // MARK: - 关键词模式（原生源 / 没配分类的模板站）

    /// p == 1：4 个类型词各搜第 1 页取前 10 本；p ≥ 2：一个词搜一页取 20 本
    private static func keywordBlocks(sourceId: String, seed: Int64, page p: Int,
                                      batch: Int) async -> [SharedBridge.FeedBlock]? {
        let words = KeywordPresets.genres
        let n = words.count
        guard n > 0 else { return nil }
        let start = mod(seed, n)
        // 第 1 页做 rail 的 4 个词：它们的第 1 页前 10 本已经显示过，续页要从第 2 页起
        var picked: [String] = []
        for i in 0..<railCount {
            picked.append(words[(start + i) % n])
        }
        if p == 1 {
            return await keywordRails(sourceId: sourceId, picked: picked, batch: batch)
        }
        // 第 k 段（k ≥ 0）→ 词 + 页码；搜空了换下一个词再试一次，仍空就放弃这一页
        let k = p - 2
        for attempt in 0..<2 {
            let slot = keywordSlot(k + attempt, words: words, start: start, picked: picked)
            // nil = 超时：按失败处理（界面给「加载失败，点这里重试」），别拿别的词冒充
            guard let r = await SharedBridge.search(sourceId: sourceId, keywords: slot.word, page: slot.pageNo) else { return nil }
            guard batch == batchId else { return nil }
            // 引擎快速失败（源报错 / 没配搜索）回的是「空书单 + source=error」：这是失败不是搜空
            if r.source == "error" {
                return nil
            }
            let books = Array(SharedBridge.cards(from: r).prefix(gridSize))
            if books.isEmpty {
                continue
            }
            // 整页都是这一批给过的书：记一笔。连续两页如此 = 这个源的搜索不翻页（酷我的接口根本不带页码），
            // 第二圈不用再翻；只出现一次不算（正常翻页的源也会碰上「某个词只有一页结果」）
            let fresh = books.filter { seenUrls.insert($0.bookUrl).inserted }
            if fresh.isEmpty {
                dupStreak += 1
                if dupStreak >= 2 {
                    keywordPaginates = false
                }
                continue
            }
            dupStreak = 0
            return [SharedBridge.FeedBlock(id: "kw-\(slot.word)-\(slot.pageNo)", kind: "grid", title: slot.word, subtitle: "",
                                           categoryId: 0, books: books)]
        }
        // 搜空 / 翻不出新东西 = 这个源能给的就这些了（到底）；超时 / 引擎报错在上面已经用 nil 返回了
        return []
    }

    /// 第 1 页：4 个词各搜第 1 页取前 10 本。并发搜，结果按下标排序而不是完成顺序
    private static func keywordRails(sourceId: String, picked: [String],
                                     batch: Int) async -> [SharedBridge.FeedBlock]? {
        let results: [(Int, [SharedBridge.BookCard])] = await withTaskGroup(
            of: (Int, [SharedBridge.BookCard]).self,
            returning: [(Int, [SharedBridge.BookCard])].self
        ) { group in
            for (i, w) in picked.enumerated() {
                group.addTask {
                    guard let r = await SharedBridge.search(sourceId: sourceId, keywords: w, page: 1) else {
                        return (i, [])
                    }
                    return (i, Array(SharedBridge.cards(from: r).prefix(railSize)))
                }
            }
            var acc: [(Int, [SharedBridge.BookCard])] = []
            for await item in group {
                acc.append(item)
            }
            return acc
        }
        guard batch == batchId else { return nil }
        // 新一批从第 1 页起重新记「给过哪些书」。刷新失败时旧一批还在接着翻，丢的只是兜底层的重复判定，
        // 真正拦重复的是 FeedModel 自己的 seen
        seenUrls = []
        var blocks: [SharedBridge.FeedBlock] = []
        for (i, books) in results.sorted(by: { $0.0 < $1.0 }) where !books.isEmpty {
            let w = picked[i]
            for c in books {
                seenUrls.insert(c.bookUrl)
            }
            blocks.append(SharedBridge.FeedBlock(id: "kw-" + w, kind: "rail", title: w, subtitle: "",
                                                 categoryId: 0, books: books))
        }
        guard !blocks.isEmpty else { return nil }
        return blocks
    }

    /// 第 k 段用哪个词、搜第几页：pos = k % 12 选词（从 rail 之后那个词起），ring = k / 12 是圈数 → 页码 = ring + 1；
    /// 但第一圈遇到 rail 用过的 4 个词，它们的第 1 页前 10 本已经显示过，直接搜第 2 页
    private static func keywordSlot(_ k: Int, words: [String], start: Int, picked: [String]) -> (word: String, pageNo: Int) {
        let n = words.count
        let word = words[(start + railCount + (k % n)) % n]
        let ring = k / n
        let pageNo = (ring == 0 && picked.contains(word)) ? 2 : ring + 1
        return (word, pageNo)
    }

    /// 非负取模：种子理论上是时间戳，但别让负数把下标带成负的
    private static func mod(_ a: Int64, _ n: Int) -> Int {
        Int(((a % Int64(n)) + Int64(n)) % Int64(n))
    }
}

// ============================================================
// 共用小件：海报卡 / 播放量格式 / 热搜词结果页
// ============================================================

/// 播放量格式：1489万 / 1.1亿（收掉没必要的 .0，与喜马拉雅官方写法一致）
enum CountFmt {
    static func play(_ n: Int64) -> String {
        if n >= 100_000_000 {
            return trimZero(String(format: "%.1f", Double(n) / 100_000_000)) + "亿"
        }
        if n >= 10_000 {
            return trimZero(String(format: "%.1f", Double(n) / 10_000)) + "万"
        }
        return "\(n)"
    }

    /// 「1.0」→「1」、「39.3」→「39.3」：只去掉小数点后多余的 0
    private static func trimZero(_ s: String) -> String {
        guard s.hasSuffix(".0") else { return s }
        return String(s.dropLast(2))
    }
}

/// 两列海报大卡：封面（2:3 略宽）+ 标题两行 + 主播 + 播放量
struct PosterCard: View {
    let card: SharedBridge.BookCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverImage(card.coverUrl)
                .aspectRatio(0.72, contentMode: .fit)
            Text(card.title)
                .font(.footnote)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(card.author.isEmpty ? " " : card.author)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if card.playCount > 0 {
                Text(CountFmt.play(card.playCount) + " 播放")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// 点热搜词进来的结果页：只在主页源里搜，滚到底续页
struct KeywordResultsView: View {
    let keyword: String
    let sourceId: String
    @StateObject private var model = KeywordResultsModel()

    var body: some View {
        List {
            ForEach(model.books, id: \.bookUrl) { card in
                BookRow(card: card, sourceId: card.sourceId.isEmpty ? sourceId : card.sourceId)
            }
            Group {
                if model.loading {
                    ProgressView()
                } else if !model.hint.isEmpty {
                    Text(model.hint).font(.footnote).foregroundStyle(.secondary)
                } else if model.moreFailed {
                    // 续页失败 ≠ 到底：给重试
                    Button("加载失败，点这里重试") { model.retryMore() }
                        .font(.footnote)
                } else if model.reachedEnd {
                    Text("就这些了").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Color.clear.frame(height: 1).task(id: model.books.count) {
                        model.load(keyword: keyword, sourceId: sourceId)
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(keyword)
        .task {
            model.load(keyword: keyword, sourceId: sourceId)
        }
    }
}

@MainActor
final class KeywordResultsModel: ObservableObject {
    @Published private(set) var books: [SharedBridge.BookCard] = []
    @Published private(set) var loading = false
    @Published private(set) var reachedEnd = false
    /// 续页失败（页脚给「重试」）。和 reachedEnd 分开：失败不是「就这些了」
    @Published private(set) var moreFailed = false
    @Published private(set) var hint = ""

    private var page = 0
    private var generation = 0
    private var keyword = ""
    private var sourceId = ""

    /// 取下一页（或新关键词的第一页）。请求放在自己起的任务里，理由同 FeedModel.loadMore。
    func load(keyword kw: String, sourceId src: String) {
        guard !kw.isEmpty else { return }
        // 同一个词：加载中 / 到底了 / 续页失败等用户点重试，都别再翻；换了词则一律重来（由 loadBody 复位）
        if kw == keyword {
            guard !loading, !reachedEnd, !moreFailed else { return }
        }
        Task { [weak self] in
            guard let self else { return }
            await self.loadBody(keyword: kw, sourceId: src)
        }
    }

    /// 续页失败后的「重试」：清掉失败态再按常规续页
    func retryMore() {
        moreFailed = false
        load(keyword: keyword, sourceId: sourceId)
    }

    private func loadBody(keyword kw: String, sourceId src: String) async {
        sourceId = src
        if kw != keyword {
            // 新关键词：全部重来，旧请求作废
            keyword = kw
            generation += 1
            page = 0
            books = []
            reachedEnd = false
            moreFailed = false
            hint = ""
        }
        guard !loading, !reachedEnd, !moreFailed, !kw.isEmpty else { return }
        loading = true
        let gen = generation
        let next = page + 1
        let r = await SharedBridge.search(sourceId: src, keywords: kw, page: next)
        // 换代后回来的旧请求不能碰 loading：那是新一轮的（以前先置 false，新搜索的骨架会被提前撤掉）
        guard gen == generation else { return }
        loading = false
        guard let r else {
            if !books.isEmpty {
                // 续页超时：不是「就这些了」，页脚给「重试」
                moreFailed = true
                return
            }
            reachedEnd = true
            hint = "搜索失败了，稍后再试。"
            return
        }
        moreFailed = false
        let fresh = SharedBridge.cards(from: r).filter { b in
            !books.contains(where: { $0.bookUrl == b.bookUrl })
        }
        books = books + fresh
        page = next
        reachedEnd = fresh.isEmpty || Int(r.maxPage) <= next
        if books.isEmpty {
            hint = "「\(kw)」没有搜到"
        }
    }
}
