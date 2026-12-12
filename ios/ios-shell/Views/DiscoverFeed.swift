import SwiftUI

// ============================================================
// 非喜马拉雅主页源的兜底推荐流（2026-11-29 起；2026-12-11 清理）
//
// 这个文件现在只剩 `DiscoverFallback`（模板站按分类、其它源按类型词拼流）与
// `CountFmt`（播放量格式化）。原来的 `FeedModel` / `DiscoverFeedCache` / `PosterCard`
// 在首页改用 `HomeSectionsModel` 之后就没有任何调用方了，已整段删除 ——
// 留着只会让审计的人误判「首页数据来自这里」。
// ============================================================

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
