import SwiftUI

// MARK: - 源类型视觉（搜索来源胶囊和「源管理」共用同一套颜色 / 图标 / 快慢标签）

enum SourceStyle {
    /// 源类型色：原生蓝、模板站绿、需登录橙。搜索结果的来源胶囊和源管理列表必须一致。
    static func color(for kind: String) -> Color {
        switch kind {
        case "native": return .blue
        case "template": return .green
        case "login": return .orange
        default: return .gray
        }
    }

    static func icon(for kind: String) -> String {
        switch kind {
        case "native": return "bolt.fill"
        case "template": return "square.grid.2x2"
        case "login": return "person.badge.key"
        default: return "questionmark"
        }
    }

    /// 类型说明：原生源快，模板站慢（10–60 秒）
    static func badge(for kind: String) -> String {
        switch kind {
        case "native": return "快"
        case "template": return "慢（10–60 秒）"
        case "login": return "需登录"
        default: return "其它"
        }
    }
}

// MARK: - 多源聚合搜索状态机（2026-11-29）

/// 一次搜索 = 所有启用的源并发各查第 1 页，谁先回来谁先上屏。
/// 每次新搜索都换代际，旧代际的结果回来后直接丢；invalidate() 留给需要强制作废的场合
/// （切页签、离开页面**不**作废：用户切回来还要看刚才的结果）。
/// 视图层（ShelfView）只负责画，不碰并发和分页。
/// 这个类不标 @MainActor：网络在后台 Task 里跑，写 @Published 的地方统一包在
/// Task { @MainActor in } 里回主线程（search / invalidate 只由视图在主线程调用）。
final class MultiSourceSearch: ObservableObject {

    enum Phase {
        case idle
        /// 模板站首轮还没轮到：不发请求，也不单独占一行，折叠进页脚一句话
        case queued
        case searching
        case done
    }

    /// 一个源一组结果
    struct SourceGroup: Identifiable {
        let id: String
        let name: String
        let kind: String
        var books: [SharedBridge.BookCard] = []
        var page: Int = 1
        var maxPage: Int = 1
        var lastCount: Int = 0
        var phase: Phase = .idle
        var note: String?

        /// 上一轮返回满 20 条且还有下一页，才允许「加载更多」
        var canLoadMore: Bool {
            phase == .done && lastCount >= 20 && page < maxPage
        }
    }

    /// 单个源这一页的结果
    private struct Outcome {
        var books: [SharedBridge.BookCard]
        var maxPage: Int
        var note: String?
    }

    @Published private(set) var groups: [SourceGroup] = []
    /// 手输专辑链接 / 专辑号时只给一张喜马拉雅的卡，不走多源
    @Published private(set) var pinned: [SharedBridge.BookCard] = []
    @Published private(set) var pinnedHint: String?
    @Published private(set) var keyword: String = ""
    @Published private(set) var hasSearched: Bool = false
    @Published private(set) var loadingMore: Bool = false
    /// 搜索代际：换关键词 / 切页签 / 退出页面都会 +1，旧结果回来后对不上就丢
    private var generation: Int = 0
    /// 「不等了」给被跳过的组打的标记；footerGroups / skippedCount 靠它识别
    private let skippedNote = "已跳过"
    /// 每个源在飞的那次搜索的取消令牌（喜马拉雅走 searchFast，不在这里）。新一轮搜索开头把上一轮的全部取消：
    /// 不取消的话，同源的新请求要排在旧请求后面（限速是单飞的），弱网下最长多等 9 秒
    private var flags: [String: SharedBridge.CancelFlag] = [:]

    /// 排队中也算「还在搜」：顶部进度条和「全部没结果」的判断都要等模板站回完
    var isSearching: Bool {
        groups.contains { $0.phase == .searching || $0.phase == .queued }
    }

    /// 有书的组 + 原生源的「搜索中…」行。模板站没出结果前不单独占行，统一折叠进 queuedSummary
    var visibleGroups: [SourceGroup] {
        groups.filter { !$0.books.isEmpty || ($0.kind != "template" && $0.phase == .searching) }
    }

    /// 还没出结果的模板站（搜索中 + 排队中），页脚那句话和「不等了」都以它为准
    var pendingTemplates: [SourceGroup] {
        groups.filter {
            $0.kind == "template" && $0.books.isEmpty && ($0.phase == .searching || $0.phase == .queued)
        }
    }

    /// 页脚一句话：按搜索中 / 排队中的数量说，只剩一种时就只说那一种
    var queuedSummary: String {
        let searching = pendingTemplates.filter { $0.phase == .searching }.count
        let queued = pendingTemplates.filter { $0.phase == .queued }.count
        let hint = "（模板站通常 10–60 秒）"
        if searching > 0 && queued > 0 {
            return "还有 \(searching) 个较慢的书源在搜索，\(queued) 个排队中" + hint
        }
        if searching > 0 {
            return "还有 \(searching) 个较慢的书源在搜索" + hint
        }
        if queued > 0 {
            return "\(queued) 个较慢的书源排队中" + hint
        }
        return ""
    }

    /// 搜完没结果 / 失败 / 超时的源：折叠成页脚一行小字。
    /// 被「不等了」跳过的组不逐个列（全选时会有二三十个，页脚会拖成一大串），只在 footerText 末尾汇总成一句
    var footerGroups: [SourceGroup] {
        groups.filter { $0.phase == .done && $0.books.isEmpty && $0.note != skippedNote }
    }

    /// 还有模板站没轮到（「不等了」只对它们有用；只剩在飞的时候按钮不显示）
    var hasQueued: Bool {
        groups.contains { $0.phase == .queued }
    }

    /// 跳过的组数（note 为已跳过且没书），footerText 末尾追加「已跳过 N 个书源」用
    var skippedCount: Int {
        groups.filter { $0.note == skippedNote && $0.books.isEmpty }.count
    }

    var footerText: String {
        var text = footerLine
        let skipped = skippedCount
        if skipped > 0 {
            // 前面可能一个源都没列（全是跳过的），这时不要以 " · " 开头
            text += text.isEmpty ? "已跳过 \(skipped) 个书源" : " · 已跳过 \(skipped) 个书源"
        }
        return text
    }

    /// 没结果的源怎么列：≤ 5 个逐个说（「X：超时 · Y：没搜到」）；再多（全选时几十个全超时）就按原因汇总
    private var footerLine: String {
        let items = footerGroups
        if items.count <= 5 {
            return items.map { "\($0.name)：\($0.note ?? "没搜到")" }.joined(separator: " · ")
        }
        var byNote: [String: Int] = [:]
        for g in items {
            let key = g.note ?? "没搜到"
            byNote[key, default: 0] += 1
        }
        let parts = byNote.sorted { $0.key < $1.key }.map { "\($0.value) 个\($0.key)" }
        return "\(items.count) 个书源没出结果：" + parts.joined(separator: "，")
    }

    var canLoadMore: Bool {
        groups.contains { $0.canLoadMore }
    }

    var total: Int {
        groups.reduce(0) { $0 + $1.books.count }
    }

    /// 这一轮全部回来，且一个源都没有结果
    var isEmptyResult: Bool {
        hasSearched && pinned.isEmpty && !isSearching && total == 0
    }

    // MARK: - 搜索

    func search(_ raw: String) {
        let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }

        // 上一轮在飞的请求立刻取消：同源限速是单飞的，不取消的话新一轮的同源请求要排在它们后面
        cancelAllFlags()
        generation += 1
        let gen = generation
        keyword = kw
        hasSearched = true
        loadingMore = false
        pinned = []
        pinnedHint = nil
        groups = []

        if let card = albumShortcut(kw) {
            pinned = [card]
            pinnedHint = "已识别专辑号，点下面的卡片直接打开"
            return
        }

        // 一期白名单（2026-12-01 源收窄）：enabledOrdered 已经过滤过，这里再挡一道，
        // 保证「搜索实际发出的源」和 UI 上列出的源永远是同一份。
        let sources = SourceSettings.enabledOrdered.filter { $0.search && SourceSettings.isPhaseOne($0.id) }
        // 原生源立刻搜；模板站先排队（.queued），各自的延迟见 templateDelays。
        // groups 仍按用户的源顺序排列，只改起跑先后，不改结果区的位置。
        groups = sources.map { src in
            let phase: Phase = src.kind == "template" ? .queued : .searching
            return SourceGroup(id: src.id, name: src.name, kind: src.kind, page: 1, phase: phase)
        }
        let templateDelays = Self.templateDelays(sources)
        for group in groups {
            start(group, gen: gen, delayMs: templateDelays[group.id] ?? 0)
        }
    }

    /// 模板站的起跑延迟：按上次耗时估计升序，快的先发；没记录的排在有记录的后面，彼此保持原顺序。
    /// 每隔 600 毫秒起一个，37 个全选最慢的一个也只等 21.6 秒（原来每 4 个一波隔 3 秒，37 个要等 27 秒）。
    /// 各模板站是不同主机，间隔不是为了礼貌，而是给「不等了」留出在后面几十路发出前拦住的机会。
    private static func templateDelays(_ sources: [SharedBridge.SourceItem]) -> [String: Int] {
        let templates = sources.filter { $0.kind == "template" }
        // sorted 不保证稳定，所以把原顺序带进去当次关键字；没记录的用 Int.max 排到最后
        let queue: [(order: Int, id: String, cooling: Bool, success: Double, lastMs: Int)] = templates.enumerated().map { pair in
            let h = SourceSpeed.sortKey(sourceId: pair.element.id)
            return (order: pair.offset, id: pair.element.id, cooling: h.cooling, success: h.success, lastMs: h.lastMs)
        }
        let ordered = queue.sorted { a, b in
            if a.cooling != b.cooling { return !a.cooling }
            if a.success != b.success { return a.success > b.success }
            if a.lastMs != b.lastMs { return a.lastMs < b.lastMs }
            return a.order < b.order
        }
        var delays: [String: Int] = [:]
        for (index, item) in ordered.enumerated() {
            delays[item.id] = index * 600
        }
        return delays
    }

    /// 翻页：只对「满 20 条且还有下一页」的源继续查下一页，各源页码各记各的
    func loadMore() {
        guard !loadingMore else { return }
        let gen = generation
        guard gen > 0 else { return }
        // 【2026-11-29 复核修正】只重发这次真正翻了页的组。以前按「正在搜」过滤，
        // 首轮还没回来的慢源也是「正在搜」，于是被原样再查一遍第 1 页，结果重复、ForEach 撞 id。
        var toStart: [SourceGroup] = []
        for idx in groups.indices where groups[idx].canLoadMore {
            groups[idx].page += 1
            groups[idx].phase = .searching
            toStart.append(groups[idx])
        }
        guard !toStart.isEmpty else { return }
        loadingMore = true
        for group in toStart {
            start(group, gen: gen)
        }
    }

    /// 分源翻页（分组里那个「加载更多」）：只给这一个源查下一页，复用 start。
    /// 点下去 canLoadMore 立刻变 false（phase 不再是 .done），按钮自己消失，天然防连点。
    func loadMore(sourceId: String) {
        let gen = generation
        guard gen > 0 else { return }
        guard let idx = groups.firstIndex(where: { $0.id == sourceId }) else { return }
        guard groups[idx].canLoadMore else { return }
        groups[idx].page += 1
        groups[idx].phase = .searching
        loadingMore = true
        start(groups[idx], gen: gen)
    }

    /// 回到「还没搜过」的空态：搜索框被系统取消 / 用户清空时调用，让「最近搜索」重新可见。
    ///
    /// 【和 invalidate() 的区别】invalidate 是「结果还留在屏上、但这一轮作废」：清在飞请求、把
    /// searching/queued 的组标成「已取消」，groups 本身保留。这里是反过来——整轮收掉、屏幕回到
    /// 历史空态，所以 groups / pinned 一起清（留着的话 `searchContent` 还会走结果分支）。
    ///
    /// 不清 keyword：视图的 text 绑定自己负责清；模型里的 keyword 只给 retry 做兜底判断，
    /// 空态下 groups 已空，没有可点的重试行，留着旧值不会发出请求。
    func showHistoryEntry() {
        generation += 1      // 在飞的请求回来对不上代际，直接丢（不 +1 的话它们会写回刚清空的 groups）
        cancelAllFlags()     // 引擎侧立刻中止，不用等喜马 9s 硬上限
        groups = []
        pinned = []
        pinnedHint = nil
        hasSearched = false
        loadingMore = false
    }

    /// 作废当前这一轮：在飞的请求回来后对不上代际，直接丢。
    /// 目前没有调用方（切页签 / 离开页面都不作废，用户切回来还要看结果），留着备用。
    func invalidate() {
        guard generation > 0 else { return }
        generation += 1
        loadingMore = false
        // 排队中的也要一起收掉：代际已换，它们醒来不会再发请求，留着 .queued 会让进度条永远不收
        for idx in groups.indices where groups[idx].phase == .searching || groups[idx].phase == .queued {
            groups[idx].phase = .done
            groups[idx].note = "已取消"
        }
        cancelAllFlags()
    }

    /// 取消所有在飞的搜索（令牌置为取消态，引擎那边随即中止；结果回来对不上代际直接丢）
    private func cancelAllFlags() {
        for flag in flags.values {
            flag.cancel()
        }
        flags = [:]
    }

    /// 「不等了」：还在排队的模板站直接标成已跳过、不再发请求；已在飞的 9 秒内自己会回
    func skipPending() {
        for idx in groups.indices where groups[idx].phase == .queued {
            groups[idx].phase = .done
            groups[idx].note = skippedNote
        }
    }

    /// P4 单源失败重试：页脚那一行「X：超时」点「重试」走这里，只重发这一个源的第 1 页。
    ///
    /// 只对「这个源一本书都没有 + 已经回完（.done）」的组生效。正在飞的不碰（同源限速是单飞的，
    /// 重发要排在旧请求后面，等于再等一整轮）；有书的不碰（重发会让已有结果先清空再回来，视觉上倒带）；
    /// 排队中的不碰（它自己的延迟任务会发）。
    ///
    /// 【代际语义 · 2026-12-11 按实现复核，不是照抄审计片段】这里**沿用**当前 `generation`，绝不 +1：
    ///   `apply(_:to:gen:)` 和 `dequeue(sourceId:gen:)` 都是「代际对不上就 return」，
    ///   而 return 之前不会把 phase 复位。重试时别的源完全可能还在飞（弱网下模板站 10–60 秒、
    ///   原生源慢网几秒），generation 一 +1，它们回来就被静默丢掉、phase 永远停在 .searching：
    ///   进度条不再收（isSearching 恒真）、isEmptyResult 恒假、排队中的模板站也不再放行 ——
    ///   一个源的重试把整轮搜索弄成假死。沿用同一代际，别的源的请求照旧通过代际核对，
    ///   而 apply 只写 groups 里它自己那个下标，所以重试一个源不会动其它源已有的书 / 页码 / note。
    func retry(sourceId: String) {
        // 兜底：空关键词说明这一轮已经被收掉，别拿空词发请求
        guard generation > 0, !keyword.isEmpty else { return }
        guard let idx = groups.firstIndex(where: { $0.id == sourceId }) else { return }
        guard groups[idx].books.isEmpty, groups[idx].phase == .done else { return }
        // 回到首轮状态：页码 / 满页计数 / 原因都清掉。maxPage 不清的话，重试回来会被上一轮的
        // maxPage 直接影响 canLoadMore 的判定（旧值 1 就是「没有下一页」，白重试一次）
        groups[idx].phase = .searching
        groups[idx].note = nil
        groups[idx].page = 1
        groups[idx].maxPage = 1
        groups[idx].lastCount = 0
        // 不发延迟：重试是用户手点的单源动作，排在模板站的 600ms 队列后面只会让人以为按钮没反应
        start(groups[idx], gen: generation)
    }

    // MARK: - 单个源

    private func start(_ group: SourceGroup, gen: Int, delayMs: Int = 0) {
        let sourceId = group.id
        let page = group.page
        let kw = keyword
        // 这一次搜索的取消令牌：换关键词时由 cancelAllFlags 统一取消（见 search）
        let flag = SharedBridge.CancelFlag()
        flags[sourceId] = flag
        // 模板站首轮是排队进来的：睡醒后要先在主线程核对并切到 .searching（见 dequeue）
        let startsQueued = group.phase == .queued
        // 只记模板站的耗时：喜马拉雅走 searchFast（缓存 + 三路并发），记了不代表模板站的速度
        let recordsSpeed = group.kind == "template"
        Task {
            if delayMs > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
            }
            if startsQueued {
                // 延迟结束后回主线程一次性检查并切状态：换词了 / 被「不等了」跳过了就不再发
                let go = await MainActor.run { dequeue(sourceId: sourceId, gen: gen, flag: flag) }
                if !go { return }
            }
            let t0 = Date()
            let outcome = await fetch(sourceId: sourceId, keyword: kw, page: page, cancel: flag)
            // 被换代取消的请求不记耗时：记下的会是「用户换词的时刻」，把 EMA 拉低
            if !flag.isCancelled {
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                if recordsSpeed { SourceSpeed.record(sourceId: sourceId, ms: ms) }
                // 空结果也是成功（源站正常返回，只是没这本书）；超时/错误才算失败。
                let ok = outcome.note == nil || outcome.note == "没搜到"
                SourceSpeed.recordHealth(sourceId: sourceId, ms: ms, ok: ok)
            }
            Task { @MainActor in
                apply(outcome, to: sourceId, gen: gen)
            }
        }
    }

    /// 排队中的模板站醒来后的核对（必须在主线程调）：这一轮还在、且它还在排队，才切到 .searching 放行
    /// `flag` 是这次排队自己那个令牌：清理时只清「还是自己」的那一个（理由见下面的注释）。
    private func dequeue(sourceId: String, gen: Int, flag: SharedBridge.CancelFlag) -> Bool {
        guard gen == generation else { return false }
        guard let idx = groups.firstIndex(where: { $0.id == sourceId }) else { return false }
        guard groups[idx].phase == .queued else {
            // 被「不等了」跳过：它不会发请求了，令牌一并清掉，别留到下一轮
            // 【P4】只清自己那一个：retry 可能已经给同一个源换了新令牌，
            // 这里无条件 `flags[sourceId] = nil` 会把新令牌也抹掉，那一轮就再也取消不了
            if let current = flags[sourceId], current === flag {
                flags[sourceId] = nil
            }
            return false
        }
        groups[idx].phase = .searching
        return true
    }

    private func fetch(sourceId: String, keyword kw: String, page: Int,
                       cancel: SharedBridge.CancelFlag) async -> Outcome {
        // 喜马拉雅沿用原来那条 searchFast 路径（缓存 + 三路并发 + 9s 硬上限），不改实现
        if SourceSettings.normalize(sourceId) == "ximalaya" {
            let cards = await SharedBridge.searchFast(keyword: kw, page: page, cancel: cancel)
            var out = Outcome(books: cards, maxPage: page, note: nil)
            if cards.isEmpty {
                out.note = SharedBridge.lastWebSearchError ?? "没搜到"
            } else if cards.count >= 20 {
                out.maxPage = page + 1
            }
            return out
        }

        guard let result = await SharedBridge.search(sourceId: sourceId, keywords: kw, page: page, cancel: cancel) else {
            return Outcome(books: [], maxPage: page, note: "超时")
        }
        let cards = SharedBridge.cards(from: result, defaultSource: sourceId)
        var out = Outcome(books: cards, maxPage: Int(result.maxPage), note: nil)
        if cards.isEmpty {
            out.note = SharedBridge.degradedHint(from: result) ?? "没搜到"
        }
        return out
    }

    private func apply(_ outcome: Outcome, to sourceId: String, gen: Int) {
        guard gen == generation else { return }
        guard let idx = groups.firstIndex(where: { $0.id == sourceId }) else { return }
        flags[sourceId] = nil
        // 跨页去重：同一个源的第 2 页可能混进第 1 页的书（ForEach 用 bookUrl 当 id，重复会撞）
        let fresh = outcome.books.filter { b in
            !groups[idx].books.contains(where: { $0.bookUrl == b.bookUrl })
        }
        groups[idx].books.append(contentsOf: fresh)
        // 翻页判定看上游给了多少条；整页都是重复的算到底（fresh 为 0）
        groups[idx].lastCount = fresh.isEmpty ? 0 : outcome.books.count
        groups[idx].maxPage = outcome.maxPage
        groups[idx].note = outcome.note
        groups[idx].phase = .done
        // 「加载更多」只看还有没有**翻页中**的源（页码 > 1）。首轮还在排队的慢源不该把按钮灰住
        // —— 37 个源全选时它们最长要 20 多秒才轮到。
        let paging = groups.contains { $0.phase == .searching && $0.page > 1 }
        if !paging {
            loadingMore = false
        }
    }

    /// 手输专辑链接 / 专辑号：只能是喜马拉雅的专辑号，给一张卡直接进专辑
    private func albumShortcut(_ kw: String) -> SharedBridge.BookCard? {
        let looksLikeAlbum = kw.hasPrefix("http") || (kw.count >= 4 && Int64(kw) != nil)
        guard looksLikeAlbum else { return nil }
        let id = SharedBridge.albumId(from: kw)
        guard id > 0 else { return nil }
        // 源列表里喜马拉雅只有一个 id（ximalaya），通道由引擎按登录态自己选
        let sourceId = "ximalaya"
        return SharedBridge.BookCard(
            // 必须用和引擎完全一致的地址形态，否则详情缓存键、收藏/进度键会裂成两套（复核实测）
            bookUrl: "https://www.ximalaya.com/album/\(id)",
            title: "专辑 \(id)",
            author: "",
            coverUrl: "",
            albumId: id,
            trackCount: 0,
            playCount: 0,
            isFinished: nil,
            sourceId: sourceId)
    }
}

// MARK: - 共享小组件（搜索页与源管理页共用）

/// 来源小胶囊：写在每条搜索结果行上，颜色跟「源管理」里该源的类型色一致
struct SourceCapsule: View {
    let name: String
    let kind: String

    var body: some View {
        Text(name)
            .font(.caption2.weight(.medium))
            .foregroundStyle(SourceStyle.color(for: kind))
            .lineLimit(1)
            .padding(.horizontal, DS.Space.gapBar)
            .padding(.vertical, DS.Space.xxs)
            .background(
                Capsule(style: .continuous)
                    .fill(SourceStyle.color(for: kind).opacity(0.14))
            )
    }
}

/// 液态玻璃按钮：黑白色系，只有 prominent 版本用 Theme.accent
struct GlassButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.medium))
            .foregroundStyle(prominent ? Theme.accent : Color.primary)
            .padding(.horizontal, 14)  // 无对应档位，保留原值
            .padding(.vertical, DS.Space.s)
            // LG7：chip 是 L1 可点控件 → 真玻璃。原来手写的材质 + 0.5 outline 由 dsGlass 统一，
            // 几何（Layout.radiusImage / 14×8 内边距 / 按压态 0.75 + 0.97）一个字没动。
            .dsGlass(.control, radius: Layout.radiusImage)
            .opacity(configuration.isPressed ? 0.75 : 1)
            // 【2026-12-09 方向修正】0.97（缩小）→ 1.06（膨胀），依据见 PlayerView 同处注释。
            .scaleEffect(configuration.isPressed ? 1.06 : 1)
    }
}
