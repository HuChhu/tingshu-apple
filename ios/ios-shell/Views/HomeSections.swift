import SwiftUI
import Foundation

/// 首页分区（2026-11-29 重做：摸鱼式三列分区）。
/// 首页只认这些固定分区；旧 DiscoverFeed 的 FeedModel 仍保留，供主页源不是喜马拉雅时兜底。
struct HomeSection: Identifiable {
    let id: String
    let title: String
    let books: [SharedBridge.BookCard]
    /// 该块的书属于哪个源；卡片自带 sourceId 时以卡片为准
    let sourceId: String

    init(id: String, title: String, books: [SharedBridge.BookCard], sourceId: String = "") {
        self.id = id
        self.title = title
        self.books = books
        self.sourceId = sourceId
    }
}

/// 首页跨块去重键：有 albumId 用 albumId，没有用 bookUrl。
enum HomeBookKey {
    static func of(_ card: SharedBridge.BookCard) -> String {
        card.albumId > 0 ? "a\(card.albumId)" : card.bookUrl
    }
}

/// 首页分区数据模型。
///
/// 分区：总榜 Top 6 / 新书精选 / 猜你喜欢 / 口味（偏好标签或默认男女频）。
/// 每块独立加载，单块失败只丢该块；全部为空才显示整页错误。
@MainActor
final class HomeSectionsModel: ObservableObject {
    @Published private(set) var sections: [HomeSection] = []
    @Published private(set) var loading = false
    @Published private(set) var errorText: String?
    @Published private(set) var refreshFailed = false
    /// 还在加载的顶层分区数：首页用它继续画骨架，已有块先显示
    @Published private(set) var pendingSections = 0

    private var seed: Int64 = 0
    private var generation = 0
    private var homeSource = ""
    /// 本批是否至少有一块成功回来（全失败时给 refreshFailed）
    private var anyApplied = false

    /// 进首页时调用：已经有内容就不动，避免从详情页返回时整页重排。
    func start() async {
        guard sections.isEmpty else { return }
        await reload()
    }

    /// 源设置变了：只有主页源真的换了才重算；勾选搜索源不动首页。
    func reloadIfHomeChanged() async {
        if SourceSettings.homeSourceId == homeSource, !sections.isEmpty {
            return
        }
        await reload()
    }

    /// 下拉刷新 / 换一批：seed+1，整页重算。总榜由接口决定，seed 不保证它变化。
    func reload() async {
        generation += 1
        let gen = generation
        // 同一秒内连点两次也要换出不一样的内容：种子只增不减
        seed = max(Int64(Date().timeIntervalSince1970), seed + 1)
        let home = SourceSettings.homeSourceId
        // 换主页源时旧源的分区没有意义；下拉刷新（同一个源）则保留旧 sections 不闪白
        if !homeSource.isEmpty, homeSource != home {
            sections = []
        }
        let hadSections = !sections.isEmpty
        homeSource = home
        loading = true
        errorText = nil
        refreshFailed = false
        anyApplied = false
        pendingSections = home == "ximalaya" ? 4 : 1

        if home == "ximalaya" {
            await loadXimalayaProgressively(gen: gen, seed: seed)
        } else {
            let nextSections = await loadFallback(sourceId: home, seed: seed)
            guard gen == generation else { return }
            if !nextSections.isEmpty {
                sections = nextSections
                anyApplied = true
            }
            pendingSections = 0
        }
        guard gen == generation else { return }
        loading = false
        if sections.isEmpty {
            if hadSections {
                refreshFailed = true
            } else {
                errorText = "推荐暂时取不到，请检查网络后重试"
            }
        } else if !anyApplied, hadSections {
            // 旧内容还在但这一批 4 块全失败：不能静默留在旧内容上，给「刷新失败」出口
            refreshFailed = true
        }
    }

    // MARK: - 喜马拉雅首页

    /// 四类分区各起一个独立 Task：谁先回来就先追加，保持固定排序；全部结束才把 loading 置 false。
    private func loadXimalayaProgressively(gen: Int, seed: Int64) async {
        let slots: [SectionSlot] = [.ranks, .newBooks, .guess, .taste]
        var tasks: [Task<Void, Never>] = []
        for slot in slots {
            tasks.append(Task { [weak self] in
                guard let self else { return }
                await self.loadSlot(slot, seed: seed, gen: gen)
            })
        }
        for task in tasks {
            await task.value
        }
    }

    private enum SectionSlot: Sendable {
        case ranks
        case newBooks
        case guess
        case taste
    }

    private func loadSlot(_ slot: SectionSlot, seed: Int64, gen: Int) async {
        var result: [HomeSection] = []
        switch slot {
        case .ranks:
            if let section = await loadRankSection() { result = [section] }
        case .newBooks:
            if let section = await loadNewBooks(seed: seed) { result = [section] }
        case .guess:
            if let section = await loadGuessSection() { result = [section] }
        case .taste:
            result = await loadTasteSections(seed: seed)
            // 口味块是整组替换：清空偏好 / 口味全空时也要把旧 home-taste-* 清掉
            apply(result, gen: gen, replacingTaste: true)
            finishSlot(gen: gen)
            return
        }
        apply(result, gen: gen)
        finishSlot(gen: gen)
    }

    /// 把新块并入旧 sections：同一 id 替换，口味块整体替换；按固定顺序排序。
    /// replacingTaste=true 且 newSections 为空时，也会清掉旧口味块（偏好被清空 / 口味全空）。
    private func apply(_ newSections: [HomeSection], gen: Int, replacingTaste: Bool = false) {
        guard gen == generation else { return }
        var current = sections
        if replacingTaste || newSections.contains(where: { $0.id.hasPrefix("home-taste-") }) {
            current.removeAll { $0.id.hasPrefix("home-taste-") }
        }
        guard !newSections.isEmpty else {
            if replacingTaste {
                sections = current.sorted { sectionOrder($0.id) < sectionOrder($1.id) }
            }
            return
        }
        anyApplied = true
        for section in newSections {
            if let idx = current.firstIndex(where: { $0.id == section.id }) {
                current[idx] = section
            } else {
                current.append(section)
            }
        }
        sections = current.sorted { sectionOrder($0.id) < sectionOrder($1.id) }
    }

    private func finishSlot(gen: Int) {
        guard gen == generation else { return }
        if pendingSections > 0 {
            pendingSections -= 1
        }
    }

    /// 固定展示顺序：总榜 → 新书 → 猜你喜欢 → 口味 → 兜底块。
    private func sectionOrder(_ id: String) -> Int {
        if id == "home-ranks" { return 0 }
        if id == "home-new" { return 1 }
        if id == "home-guess" { return 2 }
        if id == "home-taste-male" { return 10 }
        if id == "home-taste-female" { return 11 }
        if id.hasPrefix("home-taste-") {
            return 12 + (Int(id.dropFirst("home-taste-".count)) ?? 0)
        }
        if id.hasPrefix("fallback-") {
            let rest = id.dropFirst("fallback-".count)
            let first = rest.split(separator: "-").first
            return 20 + (first.flatMap { Int($0) } ?? 0)
        }
        return 99
    }

    /// 总榜：优先取第一个榜单（精选总榜）的 books 原顺序前 6；该榜为空才合并其他榜，按原顺序。
    /// 不按 playCount 重排 —— 榜单顺序就是官方排序。
    private func loadRankSection() async -> HomeSection? {
        let ranks = await SharedBridge.discoverRanks()
        let candidates: [SharedBridge.BookCard]
        if let first = ranks.first, !first.books.isEmpty {
            candidates = first.books
        } else {
            candidates = ranks.dropFirst().flatMap { $0.books }
        }
        var picked: [SharedBridge.BookCard] = []
        var seen: Set<String> = []
        for card in candidates {
            if picked.count >= 6 { break }
            if seen.insert(bookKey(card)).inserted {
                picked.append(card)
            }
        }
        guard !picked.isEmpty else { return nil }
        return HomeSection(id: "home-ranks", title: "总榜", books: picked, sourceId: "ximalaya")
    }

    /// 新书精选：3 号分类（有声书）按 sort=2 取，page 跟 seed 轮换；
    /// 不足 6 本再按 9/1001/6/2/4 补，仍不足就少显示。
    private func loadNewBooks(seed: Int64) async -> HomeSection? {
        let page = Int(seed % 3) + 1
        var lists: [[SharedBridge.BookCard]] = []
        lists.append((await SharedBridge.categoryAlbums(categoryId: 3, page: page, sort: 2)).books)
        if mergeBooks(lists).count < 6 {
            // 补充分类并发取，避免 5 个分类串行把首屏拖到一分钟
            lists.append(contentsOf: await categoryBookLists(ids: [9, 1001, 6, 2, 4], page: page, sort: 2))
        }
        let books = mergeBooks(lists)
        guard !books.isEmpty else { return nil }
        return HomeSection(id: "home-new", title: "新书精选", books: books, sourceId: "ximalaya")
    }

    /// 猜你喜欢：最近播放 + 收藏的标题 → TasteKey 关键词 → 搜喜马拉雅，
    /// 过滤已听/已收藏的专辑，合并取 6；没有历史或搜不到时用偏好标签 / 有声书分类补。
    private func loadGuessSection() async -> HomeSection? {
        let recent = LocalStore.loadRecent()
        let favorites = LocalStore.loadFavorites()
        let titles = recent.prefix(6).map { $0.bookTitle } + favorites.prefix(6).map { $0.title }
        var counts: [String: Int] = [:]
        for title in titles {
            for keyword in TasteKey.keywords(from: title) {
                counts[keyword, default: 0] += 1
            }
        }
        let keywords = counts.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(3).map { $0.key }
        let excluded = excludedBookKeys(recent: recent, favorites: favorites)
        let lists = await searchMany(keywords: Array(keywords), sourceId: "ximalaya", page: 1)
        var books = mergeBooks(lists, excluding: excluded)
        if books.isEmpty {
            if let tag = RecommendPrefs.orderedSelected.first,
               let result = await SharedBridge.search(sourceId: "ximalaya", keywords: tag, page: 1) {
                books = mergeBooks([SharedBridge.cards(from: result, defaultSource: "ximalaya")],
                                   excluding: excluded)
            }
            if books.isEmpty {
                let pageData = await SharedBridge.categoryAlbums(categoryId: 3, page: 1, sort: 1)
                books = mergeBooks([pageData.books], excluding: excluded)
            }
        }
        guard !books.isEmpty else { return nil }
        return HomeSection(id: "home-guess", title: "猜你喜欢", books: books, sourceId: "ximalaya")
    }

    /// 口味：偏好标签取前 3 个，每个一块；没有偏好时用默认男女频两组。
    private func loadTasteSections(seed: Int64) async -> [HomeSection] {
        let page = 1 + Int(seed % 2)
        let selected = RecommendPrefs.orderedSelected
        if !selected.isEmpty {
            let tags = Array(selected.prefix(3))
            let lists = await searchMany(keywords: tags, sourceId: "ximalaya", page: page)
            var out: [HomeSection] = []
            for (i, list) in lists.enumerated() {
                let books = mergeBooks([list])
                if !books.isEmpty {
                    out.append(HomeSection(id: "home-taste-\(i)", title: tags[i] + "精选", books: books, sourceId: "ximalaya"))
                }
            }
            return out
        }
        async let maleTask = searchMany(keywords: ["玄幻", "都市"],
                                        sourceId: "ximalaya", page: page)
        async let femaleTask = searchMany(keywords: ["言情", "甜宠"],
                                          sourceId: "ximalaya", page: page)
        let male = await maleTask
        let female = await femaleTask
        var out: [HomeSection] = []
        let maleBooks = mergeBooks(male)
        if !maleBooks.isEmpty {
            out.append(HomeSection(id: "home-taste-male", title: "热血男频", books: maleBooks, sourceId: "ximalaya"))
        }
        let femaleBooks = mergeBooks(female)
        if !femaleBooks.isEmpty {
            out.append(HomeSection(id: "home-taste-female", title: "甜蜜女频", books: femaleBooks, sourceId: "ximalaya"))
        }
        return out
    }

    // MARK: - 非喜马拉雅主页源

    /// 其它源用现有 DiscoverFallback 的第一页 blocks 转三列分区，每块最多 6 本。
    private func loadFallback(sourceId: String, seed: Int64) async -> [HomeSection] {
        let batch = DiscoverFallback.beginBatch()
        guard let page = await DiscoverFallback.page(sourceId: sourceId, seed: seed, page: 1, batch: batch) else {
            return []
        }
        var out: [HomeSection] = []
        for (idx, block) in page.blocks.enumerated() {
            let books = mergeBooks([block.books])
            if !books.isEmpty {
                out.append(HomeSection(id: "fallback-\(idx)-\(block.id)", title: block.title, books: books, sourceId: sourceId))
            }
        }
        if !out.isEmpty {
            DiscoverFallback.acceptBatch()
        }
        return out
    }

    // MARK: - 取数与去重

    /// 多个分类并发取书单；结果按 ids 输入顺序返回，空结果保留空数组占位。
    private func categoryBookLists(ids: [Int64], page: Int, sort: Int) async -> [[SharedBridge.BookCard]] {
        guard !ids.isEmpty else { return [] }
        let results: [(Int, [SharedBridge.BookCard])] = await withTaskGroup(
            of: (Int, [SharedBridge.BookCard]).self,
            returning: [(Int, [SharedBridge.BookCard])].self
        ) { group in
            for (i, id) in ids.enumerated() {
                group.addTask {
                    let pageData = await SharedBridge.categoryAlbums(categoryId: id, page: page, sort: sort)
                    return (i, pageData.books)
                }
            }
            var acc: [(Int, [SharedBridge.BookCard])] = []
            for await item in group {
                acc.append(item)
            }
            return acc
        }
        return results.sorted(by: { $0.0 < $1.0 }).map { $0.1 }
    }

    /// 多个关键词并发搜索；结果按关键词输入顺序返回，空结果保留空数组占位。
    private func searchMany(keywords: [String], sourceId: String, page: Int) async -> [[SharedBridge.BookCard]] {
        guard !keywords.isEmpty else { return [] }
        let results: [(Int, [SharedBridge.BookCard])] = await withTaskGroup(
            of: (Int, [SharedBridge.BookCard]).self,
            returning: [(Int, [SharedBridge.BookCard])].self
        ) { group in
            for (i, keyword) in keywords.enumerated() {
                group.addTask {
                    guard let result = await SharedBridge.search(sourceId: sourceId, keywords: keyword, page: page) else {
                        return (i, [])
                    }
                    if result.source == "error" {
                        return (i, [])
                    }
                    return (i, SharedBridge.cards(from: result, defaultSource: sourceId))
                }
            }
            var acc: [(Int, [SharedBridge.BookCard])] = []
            for await item in group {
                acc.append(item)
            }
            return acc
        }
        return results.sorted(by: { $0.0 < $1.0 }).map { $0.1 }
    }

    /// 按 albumId（没有 albumId 用 bookUrl）去重，按输入顺序合并，最多 limit 本。
    private func mergeBooks(_ lists: [[SharedBridge.BookCard]], limit: Int = 6,
                            excluding: Set<String> = []) -> [SharedBridge.BookCard] {
        var seen = excluding
        var out: [SharedBridge.BookCard] = []
        for list in lists {
            for card in list {
                if out.count >= limit { return out }
                let key = bookKey(card)
                if seen.insert(key).inserted {
                    out.append(card)
                }
            }
        }
        return out
    }

    private func bookKey(_ card: SharedBridge.BookCard) -> String {
        card.albumId > 0 ? "a\(card.albumId)" : card.bookUrl
    }

    /// 已听/已收藏的专辑 key，供猜你喜欢过滤。
    private func excludedBookKeys(recent: [LocalStore.Recent], favorites: [LocalStore.Favorite]) -> Set<String> {
        var keys: Set<String> = []
        for item in recent {
            let albumId = SharedBridge.albumId(from: item.bookUrl)
            keys.insert(albumId > 0 ? "a\(albumId)" : item.bookUrl)
        }
        for item in favorites {
            keys.insert(item.albumId > 0 ? "a\(item.albumId)" : item.bookUrl)
        }
        return keys
    }
}

// MARK: - 首页卡片

/// 三列网格里的书卡：2:3 封面 + 右上角播放量胶囊 + 2 行标题 + 1 行作者。
struct SectionPosterCard: View {
    let card: SharedBridge.BookCard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                CoverImage(card.coverUrl)
                    .aspectRatio(0.72, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                if card.playCount > 0 {
                    PlayCountCapsule(count: card.playCount)
                        .padding(6)
                }
            }
            Text(card.title)
                .font(.footnote)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(card.author.isEmpty ? " " : card.author)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 播放量胶囊（首页三列卡右上角）。
struct PlayCountCapsule: View {
    let count: Int64

    var body: some View {
        Text(CountFmt.play(count))
            .font(.caption2.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.black.opacity(0.55)))
            .accessibilityLabel("播放 \(CountFmt.play(count))")
    }
}

// MARK: - 标题关键词

/// 从「最近 / 收藏」标题里提取口味关键词：
/// 去掉第 X 集、完结、免费版等噪声和标点，只保留 2–6 个汉字的片段，每本书最多 2 个。
enum TasteKey {
    private static let noisePatterns = [
        "第[0-9一二三四五六七八九十百千零〇两]+[集章回部卷季]",
        "完结", "免费版", "全集", "未删减", "多人剧", "广播剧", "有声书", "有声剧",
        "连载", "更新至[0-9]+[集章回]?", "作者", "演播", "主播", "著",
    ]

    static func keywords(from title: String) -> [String] {
        var cleaned = title
        for pattern in noisePatterns {
            cleaned = cleaned.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        var runs: [String] = []
        var current = ""
        for ch in cleaned {
            let isHan = String(ch).unicodeScalars.allSatisfy { scalar in
                (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
            }
            if isHan {
                current.append(ch)
            } else {
                if current.count >= 2 { runs.append(current) }
                current = ""
            }
        }
        if current.count >= 2 { runs.append(current) }

        var out: [String] = []
        for run in runs {
            let chars = Array(run)
            if chars.count <= 6 {
                out.append(run)
            } else {
                out.append(String(chars.prefix(6)))
                let rest = String(chars.dropFirst(6))
                if rest.count >= 2 { out.append(String(rest.prefix(6))) }
            }
            if out.count >= 2 { break }
        }
        return Array(out.prefix(2))
    }
}
