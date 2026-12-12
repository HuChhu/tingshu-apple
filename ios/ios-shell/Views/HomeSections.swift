import SwiftUI
import Foundation

/// 首页分区（2026-11-29 重做：摸鱼式三列分区）。
/// 首页只认这些固定分区；主页源不是喜马拉雅时由 DiscoverFallback 兜底（FeedModel 已于 2026-12-11 删除）。
struct HomeSection: Identifiable {
    let id: String
    let title: String
    let books: [SharedBridge.BookCard]
    /// 该块的书属于哪个源；卡片自带 sourceId 时以卡片为准
    let sourceId: String
    /// 【O8】bookUrl → 一句话推荐理由（「因为你听过《X》」）。
    /// 只有本地「猜你喜欢」会填；归因不出来的是空串，其它分区不带这个字段（默认空字典）。
    /// HomeSection 本身不是 Codable（快照存的是 `HomeSnapshot.SnapshotSection`，结构不变），
    /// 默认值只是为了让 `HomeView` 里那些不带 reasons 的构造点原样编译。
    let reasons: [String: String]

    init(id: String, title: String, books: [SharedBridge.BookCard], sourceId: String = "",
         reasons: [String: String] = [:]) {
        self.id = id
        self.title = title
        self.books = books
        self.sourceId = sourceId
        self.reasons = reasons
    }
}

/// 首页跨块去重键：有 albumId 用 albumId，没有用 bookUrl。
enum HomeBookKey {
    static func of(_ card: SharedBridge.BookCard) -> String {
        card.albumId > 0 ? "a\(card.albumId)" : card.bookUrl
    }
}

/// 【连续性规范 1 · 首页 / 分类页共用】内容替换的淡入淡出节奏。
///
/// 铁律：**旧内容前 30% 淡出、新内容过 50% 才淡入**，不是同起同止的交叉溶解 ——
/// 两段内容在中间同时半透明会「显影」（封面、玻璃这类半透明层尤其明显）。
/// 所以用不对称 transition 把两个相位错开：0.6 秒一轮，removal 0.18（= 30%）、
/// insertion 0.30 且 delay 0.30（= 50% 起跑）。
///
/// 减弱动态效果：全部走 DS.Motion.adaptiveNonNil → 统一降级成 150ms 淡入淡出，
/// 不硬切，也不保留 30/50 的间隔（间隔本身也是一种运动暗示）。
enum DSCrossfade {

    /// 整块内容替换（骨架 ↔ 书单、分类网格 ↔ 列表）。
    /// 【2026-12-09 压进 300ms 上限】原来是 0.18 淡出 + 0.30 延迟 + 0.30 淡入 = **600ms**，
    /// 是规范（@SmmQian 五法则第 1 条「统一 200–300ms」）的两倍。
    /// 现在 0.14 + 0.08 + 0.16 = **280ms**，仍保持「先淡出、后淡入」的分相，不重叠。
    static var content: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(DS.Motion.adaptiveNonNil(.easeIn(duration: 0.16).delay(0.08))),
            removal: .opacity.animation(DS.Motion.adaptiveNonNil(.easeOut(duration: 0.14))))
    }

    /// 首屏骨架 ↔ 真内容。
    /// 【2026-12-09 压进 300ms 上限】原来是 0.24s 淡入 + 0.10s 延迟 = **340ms**，
    /// 超过 @shao__meng（status 2076466672911970772）给的「总时长 ≤300ms」。
    /// 现在 0.18 + 0.08 = **260ms**，留 40ms 余量。
    /// 前半段的 delay 是给「淡出」让位（两相同一时间开始会糊成一团灰）。
    static var skeleton: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(DS.Motion.adaptiveNonNil(.easeIn(duration: 0.18).delay(0.08))),
            removal: .opacity.animation(DS.Motion.adaptiveNonNil(.easeOut(duration: 0.16))))
    }

    /// 网格里的单个条目（筛选后留下的书、追加的一页）。
    /// 两相**轻微重叠**：网格是并排的，留 20% 空档会在中间闪出一条缝。
    static var row: AnyTransition {
        // 【2026-12-09】0.14 + 0.12 + 0.16 = **260ms**（原 360ms，超上限 60ms）。
        .asymmetric(
            insertion: .opacity.animation(DS.Motion.adaptiveNonNil(.easeIn(duration: 0.16).delay(0.12))),
            removal: .opacity.animation(DS.Motion.adaptiveNonNil(.easeOut(duration: 0.14))))
    }

    /// 驱动分支切换的曲线：`.animation(_:value:)` 用这个（弹簧，可中断）。
    static var driver: Animation { DS.Motion.adaptiveNonNil(DS.Motion.smooth) }
}

/// 首页分区快照（2026-12-01 首屏提速）。
///
/// 冷启动时 4 块要 6–8 次同源请求，引擎按源 1 次/秒单飞，首帧必然是骨架。
/// 这里把**上一次真正上屏的**分区存一份（只存 UI 已经渲染过的内容，不是半成品），
/// 下次冷启动先把它铺出来，再后台刷新（见 HomeSectionsModel.start）。
///
/// 纪律：
///   · 只认「主页源一致」的那一份 —— 换过源就整份丢掉，免得先画错源的内容再清屏；
///   · 体积有上限（分区本身每块最多 6 本，4–6 块 ≈ 15KB），超了就当没有，不往 UserDefaults 里塞大对象；
///   · 解码失败一律当没有，不影响任何正常路径。
enum HomeSnapshot {
    struct Payload: Codable {
        let savedAt: Date
        let homeSource: String
        let sections: [SnapshotSection]
    }

    struct SnapshotSection: Codable {
        let id: String
        let title: String
        let sourceId: String
        let books: [SharedBridge.BookCard]
    }

    static let key = "dsh.tingshu.home.snapshot.v1"
    /// 超过这么多字节就不认（正常情况下 15KB 上下）
    static let maxBytes = 256 * 1024
    /// 快照最多留这么多天：太久没打开过的内容没有「上次看到的」意义
    static let maxAge: TimeInterval = 14 * 24 * 3600

    /// 当前「主页源」：只读 UserDefaults，不碰源表缓存（冷启动时源表可能还没构造完）
    static var expectedHomeSource: String {
        let stored = SourceSettings.normalize(UserDefaults.standard.string(forKey: SourceSettings.homeKey) ?? "")
        // 和 reload 的 homeSourceId 同口径：被禁用的源不能拿旧快照先画一遍（review C[4]）
        let on = SourceSettings.enabled
        guard !stored.isEmpty, on.contains(stored) else {
            // 【R4】回落的必须是「第一个已启用源」，不能固定 defaultHome：
            // 关掉喜马、主页源是酷我的用户，固定回 defaultHome 会让 homeSource 永远对不上，
            // 快照每次都被拒。phaseOne 的顺序就是 registry 顺序（ximalaya→kuwo→bilibili），
            // 和 SourceSettings.enabledOrdered.first 同序。
            return SourceSettings.phaseOne.first(where: { on.contains($0) }) ?? SourceSettings.defaultHome
        }
        return stored
    }

    static func save(sections: [HomeSection], homeSource: String) {
        guard !sections.isEmpty else { return }
        let payload = Payload(
            savedAt: Date(),
            homeSource: homeSource,
            sections: sections.map {
                SnapshotSection(id: $0.id, title: $0.title, sourceId: $0.sourceId, books: $0.books)
            })
        guard let data = try? JSONEncoder().encode(payload), data.count <= maxBytes else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func load() -> Payload? {
        guard let data = UserDefaults.standard.data(forKey: key), data.count <= maxBytes,
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              Date().timeIntervalSince(payload.savedAt) < maxAge else { return nil }
        return payload
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// 首页分区数据模型。
///
/// 分区：总榜 Top 6 / 新书精选 / 猜你喜欢 / 口味（偏好标签或默认男女频）。
/// 每块独立加载，单块失败只丢该块；全部为空才显示整页错误。
@MainActor
final class HomeSectionsModel: ObservableObject {
    @Published private(set) var sections: [HomeSection] = []
    @Published private(set) var loading = true
    @Published private(set) var errorText: String?
    @Published private(set) var refreshFailed = false
    /// 源全关（enabled 为空）：首页不请求、直接给空态 + 去源管理入口（2026-12-02）
    @Published private(set) var noSources = false
    /// 还在加载的顶层分区数：首页用它继续画骨架，已有块先显示
    @Published private(set) var pendingSections = 0
    /// 【包 F】还没落地的是哪几块（slot 名，与 pendingSections 同增同减）：
    /// 首页按它给「屏幕上还没有内容的块」补骨架占位，别留大片空白。
    @Published private(set) var pendingSlots: [String] = []
    /// 【包 F】最终没加载出来的块（slot 名，固定展示顺序）：
    /// 首页按它渲染「这一块没加载出来 · 点一下重试」。**自动重试跑完才写这里** ——
    /// 第一轮失败不先闪一行失败再消失。
    @Published private(set) var failedSlots: [String] = []
    /// 【包 F】本批失败过的块（去重）：自动重试决策前不外发，由 publishSlotFailures() 一次写进 failedSlots。
    private var slotFailures: [String] = []
    /// 换批令牌（2026-12-09）：一批新内容**真正落地且内容确实变了**时 +1。
    /// HomeView 用它换视图身份，从而触发 DSCrossfade 的交叉淡入。
    /// 不是每次 reload 都变 —— 同一批原样返回（总榜没变、网络抖动）不该重放整页转场。
    @Published private(set) var batch = 0
    /// 本批是否已经换过一次身份：一批只淡入一次，后续块追加/替换不再重放，
    /// 否则一次下拉刷新会连闪 4 次（每块各闪一遍）。
    private var batchLanded = false

    private var seed: Int64 = 0
    private var generation = 0
    private var homeSource = ""
    /// 本批是否至少有一块成功回来（全失败时给 refreshFailed）
    private var anyApplied = false
    /// 当前 sections 是不是「上次的快照」（是 → 必须刷新；否 → 已经是最新，别重排）
    private var fromSnapshot = false

    /// 冷启动先铺上次的分区快照（2026-12-01）：首帧就有内容，网络刷新在后台跑。
    /// 只认主页源一致的那一份 —— 换过源就整份丢掉，免得先画错源的内容再清屏。
    init() {
        // 源全关时连快照都不铺：首页应该是「所有书源都已关闭」的空态，不是上次的内容
        guard !SourceSettings.enabled.isEmpty,
              let snap = HomeSnapshot.load(), !snap.sections.isEmpty,
              snap.homeSource == HomeSnapshot.expectedHomeSource else { return }
        sections = snap.sections.map {
            HomeSection(id: $0.id, title: $0.title, books: $0.books, sourceId: $0.sourceId)
        }
        homeSource = snap.homeSource
        fromSnapshot = true
        loading = false
    }

    /// 进首页时调用：已经有**本轮**内容就不动，避免从详情页返回时整页重排；
    /// 只有快照时仍然要刷新 —— 快照只负责「立刻有内容」，不负责「内容是最新的」。
    func start() async {
        if !sections.isEmpty, !fromSnapshot { return }
        // 【包 F】冷启动先等源表就绪（最多 6 秒）：源表没热时 homeSourceId 只能回落默认源，
        // 先等它，第一批请求才按真实主页源发；超时也照常发起请求，不死等。
        // 等待期间 loading 保持 true（没有快照时首帧就是骨架，有快照时旧内容在屏上）。
        await waitForSourcesReady(maxWait: 6)
        guard !Task.isCancelled else { return }
        await reload()
    }

    /// 等 `SharedBridge.sourcesIfReady` 变成非 nil，最多 maxWait 秒。
    /// 源表在 utility 队列后台构造（SharedBridge.prewarm），这里只轮询缓存，绝不阻塞主线程。
    private func waitForSourcesReady(maxWait: TimeInterval) async {
        let deadline = Date().addingTimeInterval(maxWait)
        while SharedBridge.sourcesIfReady == nil, Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if Task.isCancelled { return }
        }
    }

    /// 源设置变了：只有主页源真的换了才重算；勾选搜索源不动首页。
    func reloadIfHomeChanged() async {
        // 源全关是一条独立状态，必须立刻重算：否则 homeSourceId 会回落成默认源、
        // 和 homeSource 相等，这里早退 → 页面上还挂着关源之前的内容。
        if SourceSettings.enabled.isEmpty {
            await reload()
            return
        }
        if SourceSettings.homeSourceId == homeSource, !sections.isEmpty {
            return
        }
        await reload()
    }

    /// 下拉刷新 / 换一批：seed+1，整页重算。总榜由接口决定，seed 不保证它变化。
    func reload() async {
        generation += 1
        let gen = generation
        // 新一批开始：允许下一次"内容真的变了"的落地换一次身份
        batchLanded = false
        // 【源全关】一个源都没启用：不发任何请求，也不回落喜马拉雅继续出内容 ——
        // 否则首页写着「已启用 0/3」却照常推书，自相矛盾（照片：sourceSettings=__none__）。
        // generation 已经 +1，之前那批在飞的请求回来后对不上代际，一个字都写不进来。
        if SourceSettings.enabled.isEmpty {
            noSources = true
            // 【连续性规范 1】关源 = 整块内容消失：旧内容前 30% 淡出，不硬切
            withAnimation(DSCrossfade.driver) {
                sections = []
                loading = false
                pendingSlots = []
                failedSlots = []
            }
            errorText = nil
            refreshFailed = false
            anyApplied = false
            pendingSections = 0
            slotFailures = []
            homeSource = ""
            fromSnapshot = false
            return
        }
        noSources = false
        // 【包 F】新一批开始：上一批的失败行与待重试集合全部作废
        slotFailures = []
        withAnimation(DSCrossfade.driver) { failedSlots = [] }
        // 同一秒内连点两次也要换出不一样的内容：种子只增不减
        seed = max(Int64(Date().timeIntervalSince1970), seed + 1)
        let home = SourceSettings.homeSourceId
        // 换主页源时旧源的分区没有意义；下拉刷新（同一个源）则保留旧 sections 不闪白
        if !homeSource.isEmpty, homeSource != home {
            sections = []
        }
        let hadSections = !sections.isEmpty
        homeSource = home
        // 骨架上屏也走动画：从旧内容淡出到骨架，不做瞬间清屏
        withAnimation(DSCrossfade.driver) { loading = true }
        errorText = nil
        refreshFailed = false
        anyApplied = false
        // 还在加载的顶层分区：有偏好 = 4 块（总榜 / 新书 / 猜你喜欢 / 口味）；
        // 没偏好 = 口味块根本不起跑（loadTasteSections 必然返回 []），只有 3 块。
        // 【包 F】同时记下具体是哪几块：首页按它补骨架占位，自动重试也按它数「期望块数」。
        let slots = HomeSectionsModel.slotNames(home: home)
        withAnimation(DSCrossfade.driver) {
            pendingSlots = slots
            pendingSections = slots.count
        }

        // 【削峰 2026-12-11】播放器正在取地址/缓冲时先让路：引擎对同一个源是 1 次/秒单飞，
        // 首页这一批 3~5 个请求会把播放器的取地址顶到队尾 —— 用户刚点播放就卡在「正在取地址」。
        // 最多等 3 秒；下拉刷新时播放器多半是 playing，不受影响。
        await waitForPlayerIdle()

        if home == "ximalaya" {
            await loadXimalayaProgressively(gen: gen, seed: seed)
            // 【包 F】首屏分区数不足且有失败块 → 自动重试一次（最多 1 次，不循环）
            await autoRetryOnce(gen: gen, seed: seed, expected: slots.count)
        } else {
            let nextSections = await loadFallback(sourceId: home, seed: seed)
            guard gen == generation else { return }
            if !nextSections.isEmpty {
                // 新一批分区上屏：过 50% 才淡入（DSCrossfade.content 的相位）
                commitSections(nextSections)
                anyApplied = true
            }
            withAnimation(DSCrossfade.driver) {
                pendingSlots = []
                pendingSections = 0
            }
        }
        guard gen == generation else { return }
        withAnimation(DSCrossfade.driver) { loading = false }
        // [catalog] 实时整批失败、手上又没旧内容：用离线分区兜底，别让首页空着
        if sections.isEmpty, home == "ximalaya" {
            let seeded = CatalogStore.explore.map {
                HomeSection(id: "catalog-" + $0.title, title: $0.title,
                            books: $0.books, sourceId: "ximalaya")
            }
            if !seeded.isEmpty {
                commitSections(seeded)
                errorText = nil
            }
        }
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
        // 落快照：只在这一批**真的拿回了内容**时才写（anyApplied）。
        // 全失败时 sections 里可能还是上次的快照，写回去等于把它的保存时间刷新 ——
        // 那样 14 天过期永远不会触发，也分不清「上次看到的」和「这次没刷出来」。
        // 部分成功时 sections = 旧块 ∪ 新块，语义正好是「用户上次看到的」，可以存。
        if !sections.isEmpty, anyApplied {
            HomeSnapshot.save(sections: sections, homeSource: homeSource)
        }
        // 【包 F】兜底：无论走哪条路，失败块都不能静默丢掉（自动重试里已发过一次，这里幂等）
        publishSlotFailures()
        fromSnapshot = false
    }

    /// 播放器在取地址 / 缓冲（`state == .loading`）时先别抢同源限速队列，最多等 3 秒。
    /// 不无限等：首页内容不能因为播放器一直失败而永远不出。
    private func waitForPlayerIdle(maxWait: TimeInterval = 3) async {
        let deadline = Date().addingTimeInterval(maxWait)
        while Date() < deadline {
            guard Player.shared.state == .loading else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
        }
    }

    // MARK: - 喜马拉雅首页

    /// 三类分区各起一个独立 Task：谁先回来就先追加，保持固定排序；全部结束才把 loading 置 false。
    ///
    /// 【2026-12-01 首屏顺序】引擎对同一个源是 1 次/秒单飞（RequestThrottle），
    /// 4 块一起起 = 6–8 个请求按到达顺序排队，**哪一块先上屏完全看运气**（实测经常是最末的「口味」）。
    /// 现在前 3 块（总榜 1 次 + 新书 1 次 + 猜你喜欢 ≤3 次）先起。
    ///
    /// 【B1 2026-12-11】口味块两种起跑方式：
    ///   · 设了推荐偏好 → 立刻起跑（这块就是用户要看的，不该被压到最后）；
    ///   · 没设偏好 → **不起跑**：`loadTasteSections` 必然返回 []，以前延后 4 秒只为调它，
    ///     结果是首页底部白挂 4 秒骨架。现在只把旧快照里可能残留的 home-taste-* 同步清掉。
    /// 有偏好时仍不 await：await 会把下拉刷新的转圈拖到 7–8 秒。
    private func loadXimalayaProgressively(gen: Int, seed: Int64) async {
        var tasks: [Task<Void, Never>] = []
        for slot in [SectionSlot.ranks, .newBooks, .guess] {
            tasks.append(Task { [weak self] in
                guard let self else { return }
                await self.loadSlot(slot, seed: seed, gen: gen)
            })
        }
        if !RecommendPrefs.orderedSelected.isEmpty {
            _ = Task { [weak self] in
                guard let self else { return }
                await self.loadSlot(.taste, seed: seed, gen: gen)
            }
        } else if sections.contains(where: { $0.id.hasPrefix("home-taste-") }) {
            // 只在真有残留时才动 sections：没残留就什么都不做，不该因为「重排一次」触发换批转场。
            apply([], gen: gen, replacingTaste: true)
        }
        for task in tasks {
            await task.value
        }
    }

    /// 顶层分区槽位。rawValue 就是 `failedSlots` / `pendingSlots` 里存的名字
    /// （"ranks" / "newBooks" / "guess" / "taste"），首页按名字渲染失败行。
    private enum SectionSlot: String, Sendable {
        case ranks
        case newBooks
        case guess
        case taste
    }

    /// 本批要起跑的块：喜马 3 块（总榜 / 新书 / 猜你喜欢）+ 有偏好时加口味块；其它主页源 1 块兜底。
    private static func slotNames(home: String) -> [String] {
        guard home == "ximalaya" else { return ["fallback"] }
        var names = [SectionSlot.ranks.rawValue, SectionSlot.newBooks.rawValue, SectionSlot.guess.rawValue]
        if !RecommendPrefs.orderedSelected.isEmpty {
            names.append(SectionSlot.taste.rawValue)
        }
        return names
    }

    // MARK: - 失败可见性（包 F）

    /// slot 名 → 固定展示顺序（与 sectionOrder 同口径：猜你喜欢 → 总榜 → 新书 → 口味 → 兜底）
    static func slotOrder(_ name: String) -> Int {
        switch name {
        case "guess": return 0
        case "ranks": return 1
        case "newBooks": return 2
        case "taste": return 3
        default: return 99
        }
    }

    /// slot 名 → 给人看的块名（失败行的无障碍标签「重试加载X」用）
    static func slotTitle(_ name: String) -> String {
        switch name {
        case "guess": return "猜你喜欢"
        case "ranks": return "总榜"
        case "newBooks": return "新书精选"
        case "taste": return "口味"
        default: return "推荐"
        }
    }

    /// 这一块在屏幕上有没有内容（决定要不要给它骨架占位）
    private static func slotHasContent(_ name: String, in sections: [HomeSection]) -> Bool {
        switch name {
        case "guess": return sections.contains { $0.id == "home-guess" }
        case "ranks": return sections.contains { $0.id == "home-ranks" }
        case "newBooks": return sections.contains { $0.id == "home-new" }
        case "taste": return sections.contains { $0.id.hasPrefix("home-taste-") }
        default: return sections.contains { $0.id.hasPrefix("fallback-") }
        }
    }

    /// 还没落地、且屏幕上没有旧内容的块：首页给它们补骨架占位（按固定展示顺序）。
    /// 有快照 / 下拉刷新时旧内容已经在屏上 → 这些块不补占位，不会「旧内容下面又挂一排骨架」。
    var placeholderSlots: [String] {
        pendingSlots
            .filter { !HomeSectionsModel.slotHasContent($0, in: sections) }
            .sorted { HomeSectionsModel.slotOrder($0) < HomeSectionsModel.slotOrder($1) }
    }

    /// 这一块跑完了：有分区产出 → 失败记录清掉；一个都没产出且请求确实失败 → 记进 slotFailures。
    /// 「本来就没有内容」（接口正常返回空）不算失败，不给用户摆一行假重试。
    private func settleSlot(_ slot: SectionSlot, produced: Bool, failed: Bool, gen: Int) {
        guard gen == generation else { return }
        let name = slot.rawValue
        if produced {
            slotFailures.removeAll { $0 == name }
        } else if failed {
            if !slotFailures.contains(name) { slotFailures.append(name) }
        }
    }

    /// 把本批最终失败的块写进 failedSlots（首页的失败行）。幂等：内容没变就不写，不触发多余重排。
    /// 失败行的进出场走 DSCrossfade（与块内容同一套节奏），不硬切。
    private func publishSlotFailures() {
        let next = slotFailures.sorted {
            HomeSectionsModel.slotOrder($0) < HomeSectionsModel.slotOrder($1)
        }
        if next != failedSlots {
            withAnimation(DSCrossfade.driver) { failedSlots = next }
        }
    }

    /// 自动重试一次（最多 1 次，不循环）：
    ///   · 全部 slot 落地后，本批有失败块且分区数不足期望块数 → 等 1.5 秒、确认 generation 没变，
    ///     再把失败的那几块重跑一遍（同一代际、同一 seed）；
    ///   · 重跑时这几块重新进 pending（骨架占位上屏、失败行收起），仍失败的才落回可见失败行。
    private func autoRetryOnce(gen: Int, seed: Int64, expected: Int) async {
        guard gen == generation else { return }
        guard !slotFailures.isEmpty else {
            publishSlotFailures()
            return
        }
        // 口味块不 await（见 loadXimalayaProgressively）：这里等它落地，最多 5 秒，到点也照常决策
        let settleDeadline = Date().addingTimeInterval(5)
        while gen == generation, pendingSections > 0, Date() < settleDeadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        guard gen == generation else { return }
        guard !slotFailures.isEmpty, sections.count < expected else {
            publishSlotFailures()
            return
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard gen == generation else { return }
        let slots = slotFailures.compactMap { SectionSlot(rawValue: $0) }
        // 重跑的这几块重新进 pending：占位骨架上屏、失败行收起（都走 DSCrossfade，不硬切）
        withAnimation(DSCrossfade.driver) {
            for slot in slots {
                let name = slot.rawValue
                if !pendingSlots.contains(name) { pendingSlots.append(name) }
                pendingSections += 1
            }
        }
        for slot in slots {
            slotFailures.removeAll { $0 == slot.rawValue }
        }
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
        guard gen == generation else { return }
        publishSlotFailures()
    }

    /// 单块重试（首页失败行）：只重跑这一块 —— 当前 seed + 新 generation。
    /// 成功即从 failedSlots 移除；仍失败则失败行原样回来。
    func retry(slot name: String) async {
        guard let slot = SectionSlot(rawValue: name) else { return }
        // 源全关时首页本来就是空态，交给 reload() 处理
        guard !SourceSettings.enabled.isEmpty else { return }
        generation += 1
        let gen = generation
        // 换了代际：之前那批在飞的请求回来后一个字都写不进来，这块自己变成当前唯一的 pending
        slotFailures.removeAll { $0 == name }
        withAnimation(DSCrossfade.driver) {
            failedSlots.removeAll { $0 == name }
            pendingSlots = [name]
            pendingSections = 1
            loading = true
        }
        await loadSlot(slot, seed: seed, gen: gen)
        guard gen == generation else { return }
        let produced = !slotFailures.contains(name)
        publishSlotFailures()
        withAnimation(DSCrossfade.driver) { loading = false }
        if produced {
            // 这一块回来了：整页那条「刷新失败 / 推荐暂时取不到」已经过时，不能继续挂着
            refreshFailed = false
            errorText = nil
        }
        if !sections.isEmpty, anyApplied {
            HomeSnapshot.save(sections: sections, homeSource: homeSource)
        }
        fromSnapshot = false
    }

    private func loadSlot(_ slot: SectionSlot, seed: Int64, gen: Int) async {
        var result: [HomeSection] = []
        var failed = false
        switch slot {
        case .ranks:
            let got = await loadRankSection(seed: seed)
            result = got.section.map { [$0] } ?? []
            failed = got.failed
        case .newBooks:
            let got = await loadNewBooks(seed: seed)
            result = got.section.map { [$0] } ?? []
            failed = got.failed
        case .guess:
            let got = await loadGuessSection(seed: seed)
            result = got.section.map { [$0] } ?? []
            failed = got.failed
        case .taste:
            let got = await loadTasteSections(seed: seed)
            result = got.sections
            failed = got.failed
            // 口味块是整组替换：清空偏好 / 口味全空时也要把旧 home-taste-* 清掉
            apply(result, gen: gen, replacingTaste: true)
            settleSlot(.taste, produced: !result.isEmpty, failed: failed, gen: gen)
            finishSlot(.taste, gen: gen)
            // 【R5】口味块不 await（见 loadXimalayaProgressively），reload() 末尾那次快照可能早就存完了 ——
            // 不在这里补一次，快照永远只有前三块，每次冷启动都要「先 3 块、再补 1 块」。
            if gen == generation, !sections.isEmpty, anyApplied {
                HomeSnapshot.save(sections: sections, homeSource: homeSource)
            }
            return
        }
        apply(result, gen: gen)
        settleSlot(slot, produced: !result.isEmpty, failed: failed, gen: gen)
        finishSlot(slot, gen: gen)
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
                commitSections(current.sorted { sectionOrder($0.id) < sectionOrder($1.id) })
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
        // 【连续性规范 1】块之间不硬切：新块插入 / 旧块替换都交给动画，
        // 位置变化由 SwiftUI 按 identity 插值，观感是「长出来」而不是「跳出来」。
        commitSections(current.sorted { sectionOrder($0.id) < sectionOrder($1.id) })
        // 【包 F】数据一到就把这一块的封面塞进后台下载，不等 cell 出现才开始拉图。
        // 预取器签名不变（CoverImage.swift 的 CoverPrefetcher.prefetch），只调不改。
        for section in newSections {
            CoverPrefetcher.shared.prefetch(section.books.map(\.coverUrl))
        }
    }

    // MARK: - 换批令牌（规则 1）

    /// 内容指纹：只用来判断"这一批到底换没换东西"，不参与渲染。
    ///
    /// 2026-12-09 体检改法：原来是拼字符串（每本 `albumId-bookUrl` 再 join），
    /// 离线目录兜底那一批实测是 5 个分区 × 142 本（Catalog.json），一次签名 ≈ 6.9KB，
    /// 而每次 commitSections 要算两遍、一批最多落 4–6 次 → 一批下来十几万字节的临时字符串。
    /// 现在用 FNV-1a 边遍历边折叠成 UInt64：**内存 O(1)**、时间 O(字符数)、零大对象分配。
    /// 64 位碰撞概率可忽略，且这里只决定"要不要淡入"，撞了最多少闪一次，不影响数据。
    ///
    /// 刻意不引 `stableId`（那是 BrowseView 里的扩展）：跨文件依赖会在别人改那份文件时连锁编译失败。
    private func contentSignature(_ list: [HomeSection]) -> UInt64 {
        let prime: UInt64 = 0x0000_0100_0000_01b3      // FNV-1a 64 位素数
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325      // FNV-1a 偏移基
        for section in list {
            for byte in section.id.utf8 {
                hash = (hash ^ UInt64(byte)) &* prime
            }
            // 数量也入账：只换书不换 id 的情况必须能被识别
            hash = (hash ^ UInt64(bitPattern: Int64(section.books.count))) &* prime
            for book in section.books {
                hash = (hash ^ UInt64(bitPattern: book.albumId)) &* prime
                for byte in book.bookUrl.utf8 {
                    hash = (hash ^ UInt64(byte)) &* prime
                }
            }
        }
        return hash
    }

    /// 新内容上屏的**唯一入口**：先判"真的换了"，再决定要不要换身份，最后带事务写入。
    ///
    /// 为什么在这里 +1：这是 sections 真正被赋新值的点（apply / 兜底源 / 离线目录三条路都过这里），
    /// 而不是 reload 开头 —— reload 只是发请求，失败时 sections 一个字都不会变。
    /// 为什么还要判签名：同一批原样返回（总榜不变、限流后重试拿到同一份）时不该闪。
    private func commitSections(_ next: [HomeSection]) {
        if contentSignature(next) != contentSignature(sections), !batchLanded {
            batchLanded = true
            batch += 1
        }
        withAnimation(DSCrossfade.driver) { sections = next }
    }

    private func finishSlot(_ slot: SectionSlot, gen: Int) {
        guard gen == generation else { return }
        // 占位骨架退场走 DSCrossfade（落地后按现有转场淡出），不硬切
        withAnimation(DSCrossfade.driver) {
            if let idx = pendingSlots.firstIndex(of: slot.rawValue) {
                pendingSlots.remove(at: idx)
            }
            if pendingSections > 0 {
                pendingSections -= 1
            }
        }
    }

    /// 固定展示顺序：猜你喜欢 → 总榜 → 新书 → 口味 → 兜底块。
    /// 【2026-12-11 O8】猜你喜欢排到最前：老用户这块是纯本地、零请求、最贴口味的内容，
    /// 沉在第三位等于把最值钱的埋在下面。跨块去重按展示顺序走（后面的块跳过前面已出现的书），
    /// 所以总榜 / 新书会被猜你喜欢去重 —— 这是期望行为。
    private func sectionOrder(_ id: String) -> Int {
        if id == "home-guess" { return 0 }
        if id == "home-ranks" { return 1 }
        if id == "home-new" { return 2 }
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

    /// 总榜：按 seed 轮换榜单，下拉刷新能真的换一批；只取该榜原顺序前 6。
    /// 不按 playCount 重排 —— 榜单顺序就是官方排序。
    /// 【包 F】返回 failed：接口报错 / 超时（与「接口正常返回、只是没有榜单」区分开）。
    private func loadRankSection(seed: Int64) async -> (section: HomeSection?, failed: Bool) {
        let got = await SharedBridge.discoverRanksChecked()
        let ranks = got.lists
        guard !ranks.isEmpty else { return (nil, got.failed) }
        let start = Int(seed % Int64(ranks.count))
        var ordered = Array(ranks[start...]) + Array(ranks[..<start])
        // 只有一个榜单时，按 seed 轮换书籍起点，保证下拉刷新有可见变化。
        if ordered.count == 1, ordered[0].books.count > 6 {
            let books = ordered[0].books
            let off = Int(seed % Int64(books.count))
            let r = ordered[0]
            ordered[0] = SharedBridge.RankList(id: r.id, title: r.title, subtitle: r.subtitle,
                                               books: Array(books[off...]) + Array(books[..<off]))
        }
        var picked: [SharedBridge.BookCard] = []
        var seen: Set<String> = []
        for rank in ordered {
            for card in rank.books {
                if picked.count >= 6 { break }
                if seen.insert(bookKey(card)).inserted {
                    picked.append(card)
                }
            }
            if picked.count >= 6 { break }
        }
        guard !picked.isEmpty else { return (nil, got.failed) }
        return (HomeSection(id: "home-ranks", title: "总榜", books: picked, sourceId: "ximalaya"), false)
    }

    /// 新书精选：3 号分类（有声书）按 sort=2 取，page 跟 seed 轮换；
    /// 不足 6 本再按 9/1001/6/2/4 补，仍不足就少显示。
    /// 【包 F】返回 failed：任一路请求报错 / 超时且最终一本书都没拿到，才算这一块失败。
    private func loadNewBooks(seed: Int64) async -> (section: HomeSection?, failed: Bool) {
        let page = Int(seed % 3) + 1
        // 下拉刷新交替「最新 / 热门」，避免接口 page 不生效时每次都是同一批
        let sort = seed % 2 == 0 ? 1 : 2
        var lists: [[SharedBridge.BookCard]] = []
        let first = await SharedBridge.categoryAlbumsChecked(categoryId: 3, page: page, sort: sort)
        var failed = first.failed
        lists.append(first.page.books)
        if mergeBooks(lists).count < 6 {
            // 补充分类并发取，避免 5 个分类串行把首屏拖到一分钟
            let extra = await categoryBookLists(ids: [9, 1001, 6, 2, 4], page: page, sort: sort)
            failed = failed || extra.failed
            lists.append(contentsOf: extra.lists)
        }
        let books = mergeBooks(lists)
        guard !books.isEmpty else { return (nil, failed) }
        return (HomeSection(id: "home-new", title: "新书精选", books: books, sourceId: "ximalaya"), false)
    }

    /// 猜你喜欢：**本地口味打分优先**（O2 v1，2026-12-11），没有信号才走网络。
    ///
    /// 两条路径的分流（改前只有第二条）：
    ///   ① 有本地信号（收藏 / 收听进度命中 BooksTagged 的标签库）且本地候选够 6 本 →
    ///      纯离线出块，**一个请求都不发**（`localGuessSection` + 文件末尾 `GuessRank`）；
    ///   ② 没有信号（新用户 / 收藏全在别的源）或本地候选不足 → 原网络路径原样兜底：
    ///      最近播放 + 收藏的标题 → TasteKey 关键词 → 搜喜马拉雅，过滤已听/已收藏，
    ///      合并取 6；没有历史或搜不到时用偏好标签 / 有声书分类补。
    /// 两条路径的块 id / 标题 / sourceId 完全一致（`home-guess` / 猜你喜欢 / ximalaya），
    /// 所以 `sectionOrder` 与 `apply` 的替换逻辑不受「今天走哪条」影响；本地算不出结果时
    /// 返回 nil 交回兜底，不会出现空块（P14）。
    /// 【包 F】返回 failed：网络路径全部请求都报错 / 超时且一本书都没拿到，才算这一块失败
    /// （本地打分给不出不算失败 —— 那是「本来就没有内容」）。
    private func loadGuessSection(seed: Int64) async -> (section: HomeSection?, failed: Bool) {
        // 标签库可能还在后台解码（冷启动首帧）：等它就绪再判「本地给不出」，
        // 否则会把「还没解码完」误当成「没有信号」，白白回落一次网络搜索。
        await TagStore.waitUntilReady()
        if let local = localGuessSection(seed: seed) { return (local, false) }
        let recent = LocalStore.loadRecent()
        let favorites = LocalStore.loadFavorites()
        let titles = recent.prefix(6).map { $0.bookTitle } + favorites.prefix(6).map { $0.title }
        var counts: [String: Int] = [:]
        for title in titles {
            for keyword in TasteKey.keywords(from: title) {
                counts[keyword, default: 0] += 1
            }
        }
        let sortedKeywords = counts.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.map { $0.key }
        // 按 seed 轮换关键词起点，并翻到不同页：下拉刷新不是同一批书的复制。
        let keywords: [String]
        if sortedKeywords.isEmpty {
            keywords = []
        } else {
            let start = Int(seed % Int64(sortedKeywords.count))
            keywords = (0..<min(3, sortedKeywords.count)).map {
                sortedKeywords[(start + $0) % sortedKeywords.count]
            }
        }
        let excluded = excludedBookKeys(recent: recent, favorites: favorites)
        let page = Int(seed % 3) + 1
        let searched = await searchMany(keywords: keywords, sourceId: "ximalaya", page: page)
        var failed = searched.failed
        var books = mergeBooks(searched.lists, excluding: excluded)
        if books.isEmpty {
            // 兜底也要跟着 seed 变：新用户没有最近/收藏时以前固定 page=1&sort=1，
            // 下拉刷新永远是同一批书 —— 这正是不刷新投诉的来源之一。
            let fallbackPage = Int(seed % 3) + 1
            let fallbackSort = seed % 2 == 0 ? 1 : 2
            // 【2026-12-05】猜你喜欢**不吃推荐偏好**：以前这里拿用户偏好标签垫底，
            // 设了偏好的人会发现「猜你喜欢」变成偏好内容的复制品（需求 4 明确不许）。
            // 兜底只用官方分类页，且照样跟着 seed 换页/换排序。
            let pageData = await SharedBridge.categoryAlbumsChecked(categoryId: 3, page: fallbackPage, sort: fallbackSort)
            failed = failed || pageData.failed
            books = mergeBooks([pageData.page.books], excluding: excluded)
        }
        guard !books.isEmpty else { return (nil, failed) }
        return (HomeSection(id: "home-guess", title: "猜你喜欢", books: books, sourceId: "ximalaya"), false)
    }

    /// 【O2 v1】本地「猜你喜欢」：打分器算出足够候选就成块，一个请求都不发。
    /// 无信号 / 候选不足 6 本返回 nil —— 由调用点交回原网络路径（不返回空块）。
    private func localGuessSection(seed: Int64) -> HomeSection? {
        // 【B1】一次 snapshot 喂饱打分与推荐理由：以前 cards / table 各算一遍书分
        // （每遍要读 8 份 UserDefaults JSON），现在整块重算只读一遍。
        let snapshot = TasteCore.snapshot()
        let cards = GuessRank.cards(limit: GuessRank.defaultLimit, rotateBy: seed, snapshot: snapshot)
        guard cards.count >= GuessRank.minimumCards else { return nil }
        // 【O8】每本候选的推荐理由（bookUrl → 一句话）；归因不出来的是空串，卡片不占位
        let reasons = GuessReason.table(for: cards, snapshot: snapshot)
        // 块 id 必须是 "home-guess"：sectionOrder（:442）与 apply（:366）都靠它认这块
        return HomeSection(id: "home-guess", title: "猜你喜欢", books: cards, sourceId: "ximalaya",
                           reasons: reasons)
    }

    /// 【P1-9】「不感兴趣」落盘 / 撤销之后：只重算**本地**「猜你喜欢」，就地替换 home-guess 那一块。
    ///
    /// 为什么不发网络请求：只走 `localGuessSection`（纯本地打分），**不**调 `loadGuessSection`
    /// —— 后者在本地候选不足时会回落搜索 / 分类接口，隐藏一本书不该在后台偷偷发请求。
    /// 本地给不出（无信号 / 候选不足 6 本）就整块不动：现在这块如果是网络兜底出来的，
    /// 保持原样，等下一次 reload 自然重算。
    /// 为什么不走 `commitSections`：它会在「本批还没落过身份」时把 batch +1，
    /// 隐藏一本书不该让整页重放一次转场。
    /// 函数体里没有 await，整个方法在 MainActor 上一次跑完，不会和正在落地的 reload 交错。
    func refreshLocalGuess() async {
        guard let idx = sections.firstIndex(where: { $0.id == "home-guess" }) else { return }
        // 【补 2026-12-11】这一块如果是**网络兜底**出来的（本地候选不足 6 本），
        // 上面那条「本地给不出就整块不动」会让用户刚否掉的书继续挂在这里 —— 最伤信任。
        // 所以先把现有一块里被否定的书剔掉，再看本地能不能整块替换。
        let disliked = LocalStore.loadDislikedAlbums()
        var base = sections[idx]
        if !disliked.isEmpty {
            let kept = base.books.filter { !disliked.contains($0.albumId) }
            if kept.count != base.books.count {
                // 【包 D 2026-12-11】reasons 必须跟着带走：漏传就等于把其余卡片的推荐理由
                // 全部清空（本地池不足 6 本、本块原样保留时最明显）。
                base = HomeSection(id: base.id, title: base.title, books: kept, sourceId: base.sourceId,
                                   reasons: base.reasons)
            }
        }
        let next = localGuessSection(seed: seed) ?? base
        guard sections[idx].books.map(\.bookUrl) != next.books.map(\.bookUrl) else { return }
        var current = sections
        current[idx] = next
        withAnimation(DSCrossfade.driver) { sections = current }
    }

    /// 口味：有偏好就按偏好出「为你推荐 · X」（最多 2 块）；**没有偏好就一块都不出**。
    /// 【发现页审计 P9】以前没偏好时固定搜「玄幻+都市 / 言情+甜宠」出「热血男频 / 甜蜜女频」两块：
    /// 性别不是已知信息也不该问，结果女频用户首屏出现 6 本玄幻/都市，对所有人一样。
    /// 现在把冷启动的推荐交给「猜你喜欢」（网络兜底）+ 情绪书单 + 总榜/新书，
    /// 顺带省掉延后 4 秒的那 2 次同源搜索。
    /// 【包 F】返回 failed：搜索请求报错 / 超时且一块都没出，才算这一块失败（没偏好 → 不是失败）。
    private func loadTasteSections(seed: Int64) async -> (sections: [HomeSection], failed: Bool) {
        let page = 1 + Int(seed % 2)
        // 【2026-12-05】按「细分优先、大类兜底」拼标签：细分是用户更明确的意图，
        // 排前面先出块；没选细分就按大类。最多 3 块（每块 1 次搜索，1 次/秒限速下可控）。
        let picked = RecommendPrefs.selectedSubs + [RecommendPrefs.selectedMajor].compactMap { $0 }
        if !picked.isEmpty {
            // 【削峰 2026-12-11】3 → 2 个标签：每多一块就多一次同源搜索（1 次/秒单飞），
            // 首屏收益递减，排队成本递增。偏好标签本身已并入本地口味打分（猜你喜欢）。
            let tags = Array(picked.prefix(2))
            let searched = await searchMany(keywords: tags, sourceId: "ximalaya", page: page)
            var out: [HomeSection] = []
            for (i, list) in searched.lists.enumerated() {
                // 每块最多 6 本（mergeBooks 默认 limit）
                let books = mergeBooks([list])
                // 【发现页审计 P14】以前不足 3 本就整块跳过：窄标签（如「双男主」）会让
                // 「为你推荐」整块消失，用户以为偏好没生效。1 本也比没有强 —— 空块才是真问题。
                guard !books.isEmpty else { continue }
                // 标题直接写「为你推荐 · 修真」：用户一眼能看出这块是按偏好出的（需求 3）
                out.append(HomeSection(id: "home-taste-\(i)",
                                       title: "为你推荐 · " + tags[i],
                                       books: books, sourceId: "ximalaya"))
            }
            return (out, searched.failed)
        }
        // 没有偏好：一块都不出（见上面的 P9 说明）
        return ([], false)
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
    /// 【包 F】failed：任一路请求报错 / 超时（调用点只在「最终一本书都没拿到」时才算这一块失败）。
    private func categoryBookLists(ids: [Int64], page: Int, sort: Int)
        async -> (lists: [[SharedBridge.BookCard]], failed: Bool) {
        guard !ids.isEmpty else { return ([], false) }
        let results: [(Int, [SharedBridge.BookCard], Bool)] = await withTaskGroup(
            of: (Int, [SharedBridge.BookCard], Bool).self,
            returning: [(Int, [SharedBridge.BookCard], Bool)].self
        ) { group in
            for (i, id) in ids.enumerated() {
                group.addTask {
                    let pageData = await SharedBridge.categoryAlbumsChecked(categoryId: id, page: page, sort: sort)
                    return (i, pageData.page.books, pageData.failed)
                }
            }
            var acc: [(Int, [SharedBridge.BookCard], Bool)] = []
            for await item in group {
                acc.append(item)
            }
            return acc
        }
        let ordered = results.sorted(by: { $0.0 < $1.0 })
        return (ordered.map { $0.1 }, ordered.contains { $0.2 })
    }

    /// 多个关键词并发搜索；结果按关键词输入顺序返回，空结果保留空数组占位。
    /// 【包 F】failed：任一路请求报错 / 超时（调用点只在「最终一本书都没拿到」时才算这一块失败）。
    private func searchMany(keywords: [String], sourceId: String, page: Int)
        async -> (lists: [[SharedBridge.BookCard]], failed: Bool) {
        guard !keywords.isEmpty else { return ([], false) }
        let results: [(Int, [SharedBridge.BookCard], Bool)] = await withTaskGroup(
            of: (Int, [SharedBridge.BookCard], Bool).self,
            returning: [(Int, [SharedBridge.BookCard], Bool)].self
        ) { group in
            for (i, keyword) in keywords.enumerated() {
                group.addTask {
                    guard let result = await SharedBridge.search(sourceId: sourceId, keywords: keyword, page: page) else {
                        return (i, [], true)
                    }
                    if result.source == "error" {
                        return (i, [], true)
                    }
                    return (i, SharedBridge.cards(from: result, defaultSource: sourceId), false)
                }
            }
            var acc: [(Int, [SharedBridge.BookCard], Bool)] = []
            for await item in group {
                acc.append(item)
            }
            return acc
        }
        let ordered = results.sorted(by: { $0.0 < $1.0 })
        return (ordered.map { $0.1 }, ordered.contains { $0.2 })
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

/// 三列网格里的书卡：2:3 封面 + 右上角播放量胶囊 + 2 行标题 +（猜你喜欢）1 行推荐理由 + 1 行作者。
struct SectionPosterCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let card: SharedBridge.BookCard
    /// 【O8】推荐理由（只有本地「猜你喜欢」出块的书有；其它分区不传 = 空串、不占位）
    var reason: String = ""

    var body: some View {
        // 6pt = DS.Space.gapBar（与 miniBar 间隙同档，视觉零变化）
        VStack(alignment: .leading, spacing: DS.Space.gapBar) {
            ZStack(alignment: .topTrailing) {
                CoverImage(card.coverUrl)
                    .aspectRatio(0.72, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                if card.playCount > 0 {
                    PlayCountCapsule(count: card.playCount)
                        .padding(DS.Space.gapBar)
                }
            }
            Text(card.title)
                .font(.footnote)
                .lineLimit(2)
                // 固定两行高度：不同书名字数不一时，同一行卡片的作者行不会忽高忽低
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            // 【O8】推荐理由：书名下方、作者上方；空串不占位（总榜 / 新书 / 口味都没有这一行）
            if !reason.isEmpty {
                Text(reason)
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(card.author.isEmpty ? " " : card.author)
                .font(.caption2)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .frame(maxWidth: .infinity, minHeight: 14, alignment: .topLeading)
        }
    }
}

/// 播放量胶囊（首页三列卡右上角）。
struct PlayCountCapsule: View {
    let count: Int64

    var body: some View {
        Text(CountFmt.play(count))
            .font(.caption2.weight(.medium))
            // 【规范 · 数字】等宽数字：同一行/不同卡的播放量滚动刷新时宽度不抖
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, DS.Space.gapBar)
            .padding(.vertical, 3)  // 微调，非尺度档位
            .background(Capsule().fill(DS.Palette.scrim))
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

// MARK: - 猜你喜欢 · 本地打分（O2 v1）

/// 【O2 v1 / 2026-12-11】离线「猜你喜欢」打分器。
///
/// 纯函数：只读 `LocalStore`（收藏 / 进度 / 最近）与 `TagStore.all`（2089 本，每本 3 个 tag + mood），
/// 不联网、不写任何 key、不持有状态、可反复调用。每次 reload 重算一次：2089 本 × 3 个标签
/// 是微秒级，不值得加缓存 —— 缓存只会让「刚收藏的书还出现在推荐里」躲进 TTL 里看不见。
///
/// 口径（与 `TagStore` 的 O1 情绪排序同一套书分，改一边要同步另一边）：
///
///   书分 s（按 albumId 对齐 `TaggedBook.id`；只认喜马拉雅系源，别的源 albumId 撞车会串口味）
///     收藏            +3   × 0.5^(age / 21 天)     显式动作，最强；随收藏时间衰减
///     进度 ≥ 0.90     +2                           听完了，这本书我认
///     进度 0.15–0.90  +1.2                         听了一部分
///     进度 < 0.15      0                           秒退不算喜欢
///     【P1-9】不感兴趣 −1.5                        显式否定，不衰减；同一本既收藏又被否定只算 −1.5
///   同一本既收藏又听完 = 两项相加；同一 albumId 有多条进度（换源留下）只取最高档。
///
///   标签权重  w(t) = Σ_书 s(书)·[t ∈ 书.tags] / Σ_书 |s(书)|      正权重归一化到 [0, 1]
///   情绪权重  m(k) = 同上按 book.mood 汇总（k ∈ 爽 / 暖 / 悬 / 静）
///     · 【P1-9】分母按 |s| 累计：负分不抵消正分；被否定书的 tags / mood 权重可以为负。
///
///   候选分  rank(c) = Σ_{t ∈ c.tags} w(t) / max(1, |tags|) + 1.0 × m(c.mood)
///     · 【B1 2026-12-11】标签部分取**均值**（审计 §3.1）：标签多的书不再天然占优。
///       mood 加成不参与平均。权重表没动。
///     · 只留 rank > 0 的候选：负分不推。v1 没有负信号时这条只是给 O3 预留的口子，
///       【P1-9】负权重接进来之后，它顺手把「同类被否定的书」也剔掉。
///
///   排序：rank 降序 → plays 降序 → id 升序。**三级全给**，不留字典序/并发带来的随机性：
///   同一份输入必须每次出同一份名单，否则「换一批」会变成「抖一批」。
enum GuessRank {
    /// 出几本：3 列网格。8 本是为了扛 `HomeView.displaySections` 的跨块去重，
    /// 去重后通常还剩 6 本上下，比固定 6 本更不容易变薄。
    /// 【B1】这一块现在排第 1（不再被前面的块去重），上屏前由 `HomeView.sectionView`
    /// 裁成 3 的倍数（8 → 6），三列网格不会缺一张。
    static let defaultLimit = 8
    /// 少于这个数就交回网络路径 —— 一块只剩 2–3 本看着像没内容（P14 空块）。
    static let minimumCards = 6

    // ── 权重常量已合并到 `TasteCore`（TagStore.swift）：书分只算一次，情绪排序与这里共用 ──
    /// mood 命中加成上限，乘归一化后的情绪权重（≤ 1）
    private static let moodBonus: Double = 1.0

    /// 一次算好的权重表；候选打分只查表，不重复遍历信号。
    struct Weights {
        let tag: [String: Double]
        let mood: [String: Double]
        /// 标签表空 = 没有任何可用信号（或信号一本都命中不了标签库）→ 交回网络路径
        var isEmpty: Bool { tag.isEmpty }
    }

    /// 候选 = 标签库里没收藏 / 没进度 / 不在最近播放 / 没下载 / 没标书签 / 不在待播队列 / hook 非空的书，按 rank 排完取窗口。
    /// `rotateBy`（= 本批 seed）让「换一批」真的换：窗口起点沿榜单滑动，滑到底绕回头部。
    /// `snapshot` 缺省时自己算一次；整块「猜你喜欢」由 `localGuessSection` 算一次传给打分与推荐理由。
    /// 返回空数组 = 本地给不出（无信号 / 候选不足 6 本），调用点回落网络路径。
    static func cards(limit: Int, rotateBy: Int64,
                      snapshot: TasteCore.TasteSnapshot? = nil) -> [SharedBridge.BookCard] {
        let wanted = max(1, limit)
        let snap = snapshot ?? TasteCore.snapshot()
        let weights = Weights(tag: snap.tagWeights, mood: snap.moodWeights)
        guard !weights.isEmpty else { return [] }
        let heard = heardKeys()
        // 【O3 × O2 2026-12-11】「不感兴趣」也把这本书从本地推荐池里剔掉：
        // 否则用户在情绪区否掉的书，下一秒会从「猜你喜欢」再冒出来一次 —— 那是最伤信任的推荐行为。
        let disliked = LocalStore.loadDislikedAlbums()

        var pool: [(book: TaggedBook, rank: Double)] = []
        pool.reserveCapacity(256)
        var seenIds: Set<Int64> = []
        for book in TagStore.all {
            guard seenIds.insert(book.id).inserted else { continue }   // 同一本书只出现一次
            guard !disliked.contains(book.id) else { continue }
            guard !heard.albumIds.contains(book.id) else { continue }
            // 与 TaggedBook.card 同一个 URL 拼法（TagStore 不改，这里就地对齐）
            guard !heard.bookUrls.contains("https://www.ximalaya.com/album/\(book.id)") else { continue }
            // 没推荐语的书不进推荐区：首页推荐位要有「一句话理由」才像推荐（情绪区同口径）
            guard !(book.hook ?? "").isEmpty else { continue }
            let rank = score(tags: book.tags ?? [], mood: book.mood, weights: weights)
            guard rank > 0 else { continue }
            pool.append((book, rank))
        }
        guard pool.count >= minimumCards else { return [] }

        pool.sort { a, b in
            if a.rank != b.rank { return a.rank > b.rank }
            let pa = a.book.plays ?? 0
            let pb = b.book.plays ?? 0
            if pa != pb { return pa > pb }
            return a.book.id < b.book.id
        }

        let take = min(wanted, pool.count)
        // 起点个数 = pool.count - take + 1：最后一个窗口正好贴到尾部，不会越界
        let starts = Int64(pool.count - take + 1)
        let offset = Int(max(0, rotateBy) % max(1, starts))
        return pool[offset..<(offset + take)].map { $0.book.card }
    }

    /// 书分 → 标签 / 情绪权重表。空表 = 无信号（新用户，或收藏进度全在别的源）。
    /// 【B1】薄包装（对外签名不变）：权重表已经并进 `TasteCore.TasteSnapshot`，
    /// 没有现成 snapshot 的调用点自己算一次；同一次调用里要打分又要归因的，直接传 snapshot。
    static func weightsNow(now: Date = Date()) -> Weights {
        let snapshot = TasteCore.snapshot(now: now)
        return Weights(tag: snapshot.tagWeights, mood: snapshot.moodWeights)
    }

    /// 候选分 = 命中标签权重的**均值** + mood 命中加成。
    /// 【B1】审计 §3.1：标签部分除以标签数（`total / max(1, tags.count)`），mood 加分不参与平均。
    static func score(tags: [String], mood: String?, weights: Weights) -> Double {
        var total: Double = 0
        for tag in tags {
            total += weights.tag[tag] ?? 0
        }
        var rank = total / Double(max(1, tags.count))
        if let mood = mood, let bonus = weights.mood[mood] {
            rank += moodBonus * bonus
        }
        return rank
    }

    /// 「听过就别再推」：收藏 + 全部进度 + 最近播放 + 下载 + 书签 + 待播队列（6 类）。
    /// 与网络路径的 `excludedBookKeys(recent:favorites:)` 同口径，只是这里按
    /// albumId + bookUrl 两路对齐；albumId 只认喜马拉雅系源（别的源同数字不算听过，
    /// 否则会误杀一本真该推的喜马书）。
    ///
    /// 【包 D 2026-12-11】下载 / 书签 / 队列这 3 类是 2.7.0 起新接进 `TasteCore` 的正分信号
    /// （+2.7 / +2.4 / +1.5），却没进「听过」排除集 —— 用户下载了《X》或把《X》排进待播队列
    /// 但还没播过时，《X》命中自身标签直接冲上「猜你喜欢」前排（自己推自己）。
    /// 这 3 类与上面 3 条完全同口径：bookUrl 一律进 `bookUrls`；
    /// 只有 `isXimalaya(sourceId)` 的 albumId 才进 `albumIds`（下载记录里没有 albumId 字段，
    /// 和最近播放一样从 bookUrl 解析）。
    private struct Heard {
        var albumIds: Set<Int64> = []
        var bookUrls: Set<String> = []
    }

    private static func heardKeys() -> Heard {
        var heard = Heard()
        for f in LocalStore.loadFavorites() {
            if !f.bookUrl.isEmpty { heard.bookUrls.insert(f.bookUrl) }
            if f.albumId > 0, isXimalaya(f.sourceId) { heard.albumIds.insert(f.albumId) }
        }
        for p in LocalStore.loadProgress().values {
            if !p.bookUrl.isEmpty { heard.bookUrls.insert(p.bookUrl) }
            if p.albumId > 0, isXimalaya(p.sourceId) { heard.albumIds.insert(p.albumId) }
        }
        for r in LocalStore.loadRecent() {
            if !r.bookUrl.isEmpty { heard.bookUrls.insert(r.bookUrl) }
            guard isXimalaya(r.sourceId) else { continue }
            let albumId = SharedBridge.albumId(from: r.bookUrl)
            if albumId > 0 { heard.albumIds.insert(albumId) }
        }
        // 下载记录里没有 albumId 字段 → 和最近播放同一条路：从 bookUrl 解析（只认喜马系源）。
        for d in LocalStore.loadDownloads() {
            if !d.bookUrl.isEmpty { heard.bookUrls.insert(d.bookUrl) }
            guard isXimalaya(d.sourceId) else { continue }
            let albumId = SharedBridge.albumId(from: d.bookUrl)
            if albumId > 0 { heard.albumIds.insert(albumId) }
        }
        for b in LocalStore.loadBookmarks() {
            if !b.bookUrl.isEmpty { heard.bookUrls.insert(b.bookUrl) }
            if b.albumId > 0, isXimalaya(b.sourceId) { heard.albumIds.insert(b.albumId) }
        }
        // 待播队列按「书」整本算听过：只要还有一行在队列里，这本书就不再进推荐池。
        for (_, queue) in LocalStore.loadPlayQueues() {
            for item in queue.rows {
                if !item.bookUrl.isEmpty { heard.bookUrls.insert(item.bookUrl) }
                if item.albumId > 0, isXimalaya(item.sourceId) { heard.albumIds.insert(item.albumId) }
            }
        }
        return heard
    }

    /// `BooksTagged.id` 是喜马拉雅 albumId；别的源 albumId 数值撞车会串口味，只认喜马拉雅系源。
    private static func isXimalaya(_ sourceId: String) -> Bool {
        TasteCore.isXimalaya(sourceId)
    }
}

// MARK: - 猜你喜欢 · 推荐理由（O8）

/// 【O8 / 2026-12-11】本地推荐理由：候选书命中权重最高的那个标签，是被哪本「听过 / 收藏过 / 下载过…」的书带出来的。
///
/// 只读现成信号（`TasteCore.snapshot` 的书分 + 主导信号 + 标签权重，`TagStore.all` 的标签），
/// 不改打分口径、不发请求、不写盘。归因口径：
///   1. 取候选书标签里权重最高的那个（`GuessRank.Weights.tag`，必须 > 0；同权重保留标签库原顺序的第一个）；
///   2. 在书分为正的书里找带这个标签、贡献最大的那本（同分取 id 小的 —— 同一份输入必须出同一句）；
///   3. 文案按那本书的**主导信号**出（`TasteCore.Signal`，贡献最大的那一类）：
///      一本只下载过、从未收藏的书说「因为你收藏过」是撒谎。
///      没有可归因的标签（只有情绪加分 / 标签权重全 ≤ 0 / 不在标签库）→ 空串，UI 不占位。
enum GuessReason {
    /// 这批候选的 bookUrl → 理由；归因不出来的书也在表里，值是空串
    static func table(for cards: [SharedBridge.BookCard], now: Date = Date(),
                      snapshot: TasteCore.TasteSnapshot? = nil) -> [String: String] {
        let snap = snapshot ?? TasteCore.snapshot(now: now)
        let weights = GuessRank.Weights(tag: snap.tagWeights, mood: snap.moodWeights)
        guard !weights.isEmpty else { return [:] }
        let scores = snap.scores
        let dominant = snap.dominant

        // 可能成为理由来源的那本：书分为正、且在标签库里的书（被否定的书是负分，不算）。
        // signal：这本书得分里贡献最大的那类信号 —— 文案只能说真话，不能一律写「收藏过」。
        var sources: [(id: Int64, points: Double, title: String, tags: Set<String>, signal: TasteCore.Signal)] = []
        for book in TagStore.all {
            guard let points = scores[book.id], points > 0, let signal = dominant[book.id] else { continue }
            sources.append((id: book.id, points: points, title: book.title,
                            tags: Set(book.tags ?? []), signal: signal))
        }
        guard !sources.isEmpty else { return [:] }

        // 候选书的标签按 albumId 回查；与 GuessRank.cards 同一个「同 id 取第一个」口径
        var byId: [Int64: TaggedBook] = [:]
        byId.reserveCapacity(TagStore.all.count)
        for book in TagStore.all where byId[book.id] == nil {
            byId[book.id] = book
        }

        var out: [String: String] = [:]
        out.reserveCapacity(cards.count)
        for card in cards {
            out[card.bookUrl] = reason(for: card, byId: byId, sources: sources, weights: weights) ?? ""
        }
        return out
    }

    private static func reason(for card: SharedBridge.BookCard,
                               byId: [Int64: TaggedBook],
                               sources: [(id: Int64, points: Double, title: String, tags: Set<String>, signal: TasteCore.Signal)],
                               weights: GuessRank.Weights) -> String? {
        guard let book = byId[card.albumId] else { return nil }
        var topTag = ""
        var topWeight: Double = 0
        for tag in book.tags ?? [] {
            let weight = weights.tag[tag] ?? 0
            if weight > topWeight {
                topTag = tag
                topWeight = weight
            }
        }
        guard !topTag.isEmpty else { return nil }

        var best: (id: Int64, points: Double, title: String, signal: TasteCore.Signal)?
        // 【包 D 2026-12-11】排除候选书自己：一本书能进候选只说明它「没被听过」，但它的标签
        // 权重可能正是它自己（下载 / 排队 / 书签）带出来的 —— 不排除就会写出
        // 「因为你下载过《X》」来解释为什么推《X》（自己因为自己）。排除后归因不出来就留空，
        // 卡片不占位（比一句自指的假理由诚实）。
        for source in sources where source.tags.contains(topTag) && source.id != book.id {
            if let current = best {
                if source.points > current.points || (source.points == current.points && source.id < current.id) {
                    best = (id: source.id, points: source.points, title: source.title, signal: source.signal)
                }
            } else {
                best = (id: source.id, points: source.points, title: source.title, signal: source.signal)
            }
        }
        guard let hit = best, !hit.title.isEmpty else { return nil }
        // 文案按真实主信号走（6 条规则、5 种文案）
        return copy(for: hit.signal, title: hit.title)
    }

    /// 主导信号 → 文案。收听史 / 专辑自定义是弱正信号，说「听过」不算撒谎。
    private static func copy(for signal: TasteCore.Signal, title: String) -> String {
        switch signal {
        case .progress, .recent, .albumCustom:
            return "因为你听过《\(title)》"
        case .favorite:
            return "因为你收藏过《\(title)》"
        case .download:
            return "因为你下载过《\(title)》"
        case .bookmark:
            return "因为你标过书签《\(title)》"
        case .queue:
            return "因为你在排队听《\(title)》"
        }
    }
}
