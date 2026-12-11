import Foundation
import SwiftUI

/// 云端 Qwen 打好的标签库（2089 本）：tags / hook / mood / audience。
/// 数据来自 Resources/BooksTagged.json（云端跑完一次后打进包）。
struct TaggedBook: Decodable {
    let id: Int64
    let title: String
    let author: String?
    let cover: String?
    let plays: Int64?
    let tracks: Int64?
    let cat: String?
    let tags: [String]?
    let hook: String?
    let mood: String?
    let audience: String?

    var card: SharedBridge.BookCard {
        SharedBridge.BookCard(
            bookUrl: "https://www.ximalaya.com/album/\(id)",
            title: title,
            author: author ?? "",
            coverUrl: cover ?? "",
            albumId: id,
            trackCount: tracks ?? 0,
            playCount: plays ?? 0,
            isFinished: nil,
            sourceId: "ximalaya")
    }
}

/// 「不感兴趣」集合变了（TagStore.dislike / undislike / resetTaste 写完盘之后发）。
///
/// payload = `object: Set<Int64>`：本次**已落盘**的 dislike albumId 集合。
/// 消费方（HomeView）只需要「重跑一次 body」；MoodSection 用这个集合只清掉已落盘的
/// 本地隐藏项，没落盘的继续挡着（否则收藏/下载写路径会让被隐藏的卡片闪回来）。
/// 口味排序的 60 秒缓存由 TagStore 在写入时直接置空，不靠通知去清。
extension Notification.Name {
    static let tagDislikesChanged = Notification.Name("dsh.tingshu.tagDislikesChanged")
    /// 【B21 补】口味信号变了（收藏 / 下载 / 书签 / 队列 / 备份恢复）：只让首页重跑 body 重算
    /// 情绪排序与「猜你喜欢」，**不**代表不感兴趣集合有变化 —— 与 `.tagDislikesChanged` 分开，
    /// 否则 MoodSection 会误清本地隐藏项（被隐藏的卡片闪回）。
    static let tagTasteChanged = Notification.Name("dsh.tingshu.tagTasteChanged")
    /// 标签库后台解码完成（`TagStore.preload()` 结束时在主线程发）。
    ///
    /// 不带 payload：消费方（HomeView）只需要「重跑一次 body」—— 解码完成前 `TagStore.all`
    /// 是空数组，情绪区与本地「猜你喜欢」都还没有可用的标签库。
    static let tagStoreReady = Notification.Name("dsh.tingshu.tagStoreReady")
}

enum TagStore {
    /// 标签库在进程里的单份：后台解码（`preload()`）写进来，`all` 同步读。
    /// Swift 5.0 不能写 `nonisolated(unsafe) static var`（precheck 也禁），用 final class + NSLock 持状态。
    private final class Library {
        static let shared = Library()
        private let lock = NSLock()
        private var books: [TaggedBook] = []
        private var ready = false
        private var loading = false

        var current: [TaggedBook] {
            lock.lock()
            defer { lock.unlock() }
            return books
        }

        var isReady: Bool {
            lock.lock()
            defer { lock.unlock() }
            return ready
        }

        /// 开始解码：已经在解 / 已经解完都返回 false（幂等，重复调 preload 不会解两遍）。
        func begin() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !ready, !loading else { return false }
            loading = true
            return true
        }

        /// 解码结束（失败也走这里，books 是空数组）：换引用 + 置位，之后 `current` 永远返回同一份。
        func finish(_ books: [TaggedBook]) {
            lock.lock()
            self.books = books
            ready = true
            loading = false
            lock.unlock()
        }
    }

    /// 标签库（2089 本）。**同步可读**：后台预加载完成前返回空数组（`isAvailable` 随之是 false）。
    /// 冷启动别在主线程解 873KB —— 进首页时先 `preload()`，就绪后发 `tagStoreReady` 让首页重跑 body。
    /// 类型与用法都没变：`books(mood:)` / `GuessRank` / `GuessReason` 照旧直接读 `TagStore.all`。
    static var all: [TaggedBook] { Library.shared.current }

    /// 后台预加载标签库（读文件 + 解码都在 `Task.detached` 里，不占主线程）。
    /// 幂等：已经在解 / 已解完直接返回。解码失败（资源缺失 / 坏 JSON）也置位 ——
    /// `all` 保持空数组、`isAvailable` 仍是 false，等它的人不会卡住。
    static func preload() {
        guard Library.shared.begin() else { return }
        Task.detached(priority: .userInitiated) {
            var books: [TaggedBook] = []
            if let url = Bundle.main.url(forResource: "BooksTagged", withExtension: "json"),
               let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode([TaggedBook].self, from: data) {
                books = decoded
            }
            Library.shared.finish(books)
            // 排序缓存可能是「标签库还空着」时算出来的原顺序：置空，让通知触发的那次重跑重算。
            invalidateMoodRank()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .tagStoreReady, object: nil)
            }
        }
    }

    /// 等标签库就绪（最多 `timeout` 秒）。没人起过 `preload()` 就自己起一次。
    /// 解码失败也会置位，所以不会永远等；超时就按「标签库为空」继续走原来的回落路径。
    static func waitUntilReady(timeout: TimeInterval = 3) async {
        preload()
        let deadline = Date().addingTimeInterval(timeout)
        while !Library.shared.isReady {
            if Task.isCancelled || Date() >= deadline { return }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// 情绪四选一：爽 / 暖 / 悬 / 静
    static let moods: [String] = ["爽", "暖", "悬", "静"]

    /// 某情绪下按播放量排序的前 N 本（已「不感兴趣」的本先剔掉，再取前 N）。
    /// 【O1】口径保持不变：口味排序只决定「哪两块先出现」，块内仍是播放量序。
    /// 【O3】过滤放在 `prefix` 之前 —— 否则隐藏一本就少一张卡，书单会缩水；现在第 7 本补位。
    static func books(mood: String, limit: Int = 6) -> [TaggedBook] {
        let disliked = LocalStore.loadDislikedAlbums()
        return all.filter { $0.mood == mood && !($0.hook ?? "").isEmpty && !disliked.contains($0.id) }
            .sorted { ($0.plays ?? 0) > ($1.plays ?? 0) }
            .prefix(limit)
            .map { $0 }
    }

    static var isAvailable: Bool { !all.isEmpty }

    // MARK: - 口味重排（O1，2026-12-11）
    //
    // 首页情绪区从「所有人同样的 4 块、块内按播放量」改成「按本地口味排、只留 2 块」。
    // 信号全部来自现成磁盘数据（收藏 + 播放进度），不新增 UserDefaults key、不联网、不上报。
    //
    // 每本书的分（按 albumId 对齐 TaggedBook.id）：
    //   收藏            +3 × 0.5^(age / 21 天)   显式动作，最强；随收藏时间衰减
    //   进度 ≥ 0.9      +2                       听完了，这本书我认
    //   进度 0.15–0.9   +1.2                     听了一部分
    //   进度 < 0.15      0                       秒退不算喜欢
    // 【O3】不感兴趣      −1.5                    显式否定，最强负信号（审计 §3.2），不衰减
    // 同一本既收藏又听完 = 两项相加；同一 albumId 有多条进度时只取最高档（换源不重复计分）。
    // 情绪得分 = 该情绪下所有书的分相加，可以为负。全为 0（新用户 / 没听过喜马拉雅的书）→ 原顺序。

    /// 排序结果缓存 60 秒：body 每次求值都会调这里，不缓存等于每次重读两份 UserDefaults
    private static let moodRankTTL: TimeInterval = 60

    /// Swift 5.0 不能写 `nonisolated(unsafe) static var`（precheck 也禁），用 final class 持状态。
    private final class MoodRankCache {
        var stamp: Date = .distantPast
        var ranked: [String] = []
    }
    private static let moodRankCache = MoodRankCache()
    private static let moodRankLock = NSLock()

    /// 按口味给情绪排序（O1）。返回前 `limit` 个；无任何信号时返回原顺序（爽/暖/悬/静）。
    /// 只读 LocalStore，纯本地、同步、可秒回滚（调用点换回 `TagStore.moods` 即还原）。
    static func rankedMoods(limit: Int = 2) -> [String] {
        let wanted = max(0, limit)
        guard wanted > 0 else { return [] }
        return Array(cachedRankedMoods().prefix(wanted))
    }

    private static func cachedRankedMoods() -> [String] {
        moodRankLock.lock()
        let stamp = moodRankCache.stamp
        let ranked = moodRankCache.ranked
        moodRankLock.unlock()
        if !ranked.isEmpty, Date().timeIntervalSince(stamp) < moodRankTTL { return ranked }

        let computed = computeRankedMoods()
        moodRankLock.lock()
        moodRankCache.stamp = Date()
        moodRankCache.ranked = computed
        moodRankLock.unlock()
        return computed
    }

    // MARK: - 不感兴趣（O3，2026-12-11）
    //
    // 写路径：撤销条的 commit（5 秒到点 / 划走）、undo（点「撤销」）和「重置推荐口味」。
    // 落盘之后自己做两件事 —— ① 把口味排序缓存置空（否则还要等 60 秒才生效）；
    // ② 发带 Set<Int64> payload 的通知让首页重跑 body（SwiftUI 不知道 UserDefaults 变了）。
    // 撤销条本身不落盘，所以「5 秒内点撤销 = 什么都没发生」这条语义跟书签/关注删完全一致。

    /// 落盘「不感兴趣」。撤销条 commit 调这里。
    /// payload 只带本次落盘的这一条，MoodSection 据此只清这一条本地隐藏。
    static func dislike(albumId: Int64) {
        LocalStore.addDislikedAlbum(albumId)
        invalidateMoodRank()
        // albumId <= 0 会被 LocalStore 拒绝写入，payload 必须只报真正落盘的 id。
        let persisted: Set<Int64> = albumId > 0 ? [albumId] : []
        NotificationCenter.default.post(name: .tagDislikesChanged, object: persisted)
    }

    /// 撤销：从集合里删掉（幂等 —— commit 还没跑时调它等于什么都没做）。
    static func undislike(albumId: Int64) {
        LocalStore.removeDislikedAlbum(albumId)
        invalidateMoodRank()
        let persisted: Set<Int64> = albumId > 0 ? [albumId] : []
        NotificationCenter.default.post(name: .tagDislikesChanged, object: persisted)
    }

    /// 「重置推荐口味」：清空「不感兴趣」集合 + 清空显式题材偏好，并通知首页重拉。
    /// 【发现页审计 3.5】以前这两份数据没有任何清理入口 —— 用户被推错书之后
    /// 除了逐本撤销，删不掉自己的口味；`LocalStore.clearAll()` 又没有调用方。
    static func resetTaste() {
        // 先记下被清掉的 id：通知要带上「本次已落盘（清空）的集合」，
        // MoodSection 才能只清这些本地隐藏项。
        let cleared = LocalStore.loadDislikedAlbums()
        LocalStore.clearDislikedAlbums()
        RecommendPrefs.save([])
        invalidateMoodRank()
        NotificationCenter.default.post(name: .tagDislikesChanged, object: cleared)
    }

    /// 把排序缓存置空。写路径自己失效，比让 UI 每次 body 求值都传 `force` 更省：
    /// 后者会在滚动/换批引起的每次求值里重读收藏 + 进度两份存档（那才是 60 秒缓存的理由）。
    /// 【包 D 2026-12-11】从 private 放开成 internal：收藏 / 下载 / 书签的写路径、以及备份合并
    /// （`BackupManager.merge`）都要能把这份 60 秒缓存置空，否则情绪排序最长滞后 60 秒。
    /// 实现一行未改。
    static func invalidateMoodRank() {
        moodRankLock.lock()
        moodRankCache.stamp = .distantPast
        moodRankCache.ranked = []
        moodRankLock.unlock()
    }

    /// 【包 D】口味变了（收藏 / 下载 / 书签 / 队列的写路径、备份合并恢复……）统一走这个入口。
    ///
    /// 【B21】只置空 60 秒情绪排序缓存，**不再发 `.tagDislikesChanged`**：
    /// 这条通知现在专指「不感兴趣集合已落盘」，payload 是落盘 id 集合；收藏/下载/书签
    /// 并没有动否定集合，发它会让 MoodSection 误清本地隐藏项（隐藏卡片闪回）。
    /// 这些写路径原有的界面通知（如 `.favCoversUpdated`）或下一次 body 求值负责刷新。
    static func notifyTasteChanged() {
        invalidateMoodRank()
        NotificationCenter.default.post(name: .tagTasteChanged, object: nil)
    }

    private static func computeRankedMoods(now: Date = Date(),
                                           snapshot: TasteCore.TasteSnapshot? = nil) -> [String] {
        // 【2026-12-11 合并】书分统一走 `TasteCore.snapshot`：
        // 以前这里和 HomeSections.GuessRank 各有一份权重常量与一套算法，
        // 任一边调权重另一边会静默漂移（审计 P1-9 的「权重常量双份」）。
        // 否定信号已经包含在这张表里（被否定的书 = −1.5，否定优先），
        // 所以「只否定过、一本没听过」的用户也能重排 —— 不会因为正分为空退回原序。
        // 手里已有 snapshot 的调用方直接传进来（书分只算一次）；没有就这里算一次。
        let scores = (snapshot ?? TasteCore.snapshot(now: now)).scores
        guard !scores.isEmpty else { return moods }

        var scoreByMood: [String: Double] = [:]
        for book in all {
            guard let mood = book.mood, moods.contains(mood),
                  let score = scores[book.id] else { continue }
            scoreByMood[mood, default: 0] += score
        }
        // 有信号但一本都对不上标签库（例如收藏全在别的源）→ 依旧原顺序。
        // 注意判据是「没人进过表」而不是「总分 > 0」：只有否定信号时总分是负的，
        // 但那种情况仍然要重排，所以负分不能被这条挡回去。
        guard !scoreByMood.isEmpty else { return moods }

        // 稳定排序：分数降序，同分按 moods 原下标（sorted 不保证稳定，显式带下标，别靠运气）
        return moods.enumerated()
            .map { ($0.element, scoreByMood[$0.element] ?? 0, $0.offset) }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.2 < b.2
            }
            .map { $0.0 }
    }

}

// MARK: - 口味打分核（情绪排序 O1 与「猜你喜欢」O2 共用）

/// 每本书的口味分。**权重常量只在这里出现一次** —— 情绪排序（`TagStore.computeRankedMoods`）
/// 与「猜你喜欢」（`HomeSections.GuessRank`）都调 `bookScores`，不再各带一份拷贝。
///
///   书分 s（按 albumId 对齐 `TaggedBook.id`；只认喜马拉雅系源，别的源 albumId 撞车会串口味）
///     收藏            +3   × 0.5^(age / 21 天)   显式动作，最强；随收藏时间衰减
///     进度 ≥ 0.90     +2                          听完了，这本书我认
///     进度 0.15–0.90  +1.2                        听了一部分
///     进度 < 0.15      0                          秒退不算喜欢
///     不感兴趣        −1.5                        显式否定，不衰减；**否定优先**（同本只算 −1.5）
///   同一本既收藏又听完 = 两项相加；同一 albumId 多条进度（换源留下）只取最高档。
///
///   【v1 扩信号 2026-12-11】审计 §3.2 的另外 5 类信号（下载 / 书签 / 专辑自定义 / 队列 / 收听史），
///   按审计给的**相对收藏的比例**接到现有刻度上（审计的绝对值是 收藏 1.0 口径，这里收藏是 3，等比 ×3）：
///     下载            +2.7   不衰减                 离线带走（审计 0.9）
///     书签            +2.4   不衰减，≥3 条封顶 3.0   深度参与（审计 0.8 / 1.0）
///     专辑自定义      +1.8   × 0.5^(age / 60 天)     为它调过倍速 / 片头（审计 0.6）
///     队列            +1.5   不衰减（队列行没有入队时间戳）  想听但还没听（审计 0.5）
///     收听史          min(0.9 + 0.3·n, 1.8) × 衰减   开过就算弱正，n = 这本书开过的不同集数（审计 0.3 + 0.1n / 0.6）
///   审计里剩下的「搜索历史 +0.2」「秒退 −0.6 / 跳集 −0.4」「显式偏好乘到 tag」三类**没接**：
///   前者噪声大只做 tie-break、后两者需要每集完成度落盘（审计 P19）、最后一类需要标签别名表（O6）。
///
///   合成后**逐书 clamp 到 [−1.5, +5]**：+5 正是「收藏 3 + 进度 2」这个现有组合的上限，
///   所以老组合**不会被压低**；新增信号只会把原来 0 分 / 低分的书抬起来（下载过、书签过、
///   调过倍速、排进队列、开过几集但没收藏的书）。clamp 防的是「一本书同时命中 7 类信号」
///   把标签权重整个吸过去（审计 §3.2 的 clamp 诉求，刻度按现有 ×3 换算）。
///
///   【B1 2026-12-11】一次重算的全部产物收进 `TasteSnapshot`：书分 + 每本书的**主导信号** +
///   标签 / 情绪权重表。以前三个调用点各调一遍 `bookScores`（每遍要读 8 份 UserDefaults JSON），
///   现在同一次调用只算一次 snapshot 就全给。主导信号给推荐理由用 —— 推荐理由只能说真话：
///   只下载过、没收藏的书不能说「因为你收藏过」。
enum TasteCore {
    /// 一本书得分里的信号来源。**声明顺序 = 并列时的优先级**：
    /// 进度 → 收藏 → 下载 → 书签 → 队列 → 收听史 → 专辑自定义。
    enum Signal: Hashable {
        /// 进度 ≥ 15%（听了一部分 / 听完了）
        case progress
        /// 收藏
        case favorite
        /// 下载
        case download
        /// 书签
        case bookmark
        /// 队列
        case queue
        /// 收听史（开过几集）
        case recent
        /// 专辑自定义（为它调过倍速 / 片头）
        case albumCustom
    }

    /// 一次重算的全部产物。
    ///   scores       albumId → 书分（clamp + 否定优先之后的最终分）
    ///   dominant     albumId → 贡献最大的那一类信号（并列按 `Signal` 声明顺序取第一个）；
    ///                只有被否定（最终分 −1.5）的书也带着它，消费方自己按 `scores > 0` 过滤
    ///   tagWeights   标签 → 归一化权重（Σ|s| 作分母；全 0 时是空表）
    ///   moodWeights  情绪 → 归一化权重（同上）
    struct TasteSnapshot {
        let scores: [Int64: Double]
        let dominant: [Int64: Signal]
        let tagWeights: [String: Double]
        let moodWeights: [String: Double]
    }

    /// 收藏基础分
    static let favoritePoints: Double = 3
    /// 显式否定的分值（审计 §3.2「不感兴趣 −1.5」）。一票就能把「进度 1.2 + 收藏 3」的常见组合拉成负，
    /// 所以被否定的那块会被压到后面；也不想大到「点错一次就永久翻不了身」——点撤销即撤销。
    static let dislikePoints: Double = 1.5
    /// 行为半衰期：21 天（和审计 §3.1 同一口径）
    static let halfLife: TimeInterval = 21 * 86400
    /// 进度分档
    static let finishedPoints: Double = 2
    static let partialPoints: Double = 1.2
    static let finishedFraction: Double = 0.9
    static let partialFraction: Double = 0.15

    // 【v1 扩信号】审计 §3.2 的比例 × 现有收藏刻度（3）
    /// 下载（不衰减）
    static let downloadPoints: Double = 2.7
    /// 书签：1–2 条 2.4，≥3 条封顶 3.0（不衰减）
    static let bookmarkPoints: Double = 2.4
    static let bookmarkPointsCap: Double = 3.0
    static let bookmarkCapCount = 3
    /// 专辑自定义（为它调过倍速 / 片头）：60 天半衰期
    static let albumCustomPoints: Double = 1.8
    static let albumCustomHalfLife: TimeInterval = 60 * 86400
    /// 队列（想听但还没听）：21 天半衰期
    static let queuePoints: Double = 1.5
    /// 收听史：最近播放已按书去重（一本书只留最近播的那一集），没有「开过几集」可数 ——
    /// 开过就算弱正：0.9 × 21 天半衰期（不再乘集数、不再封顶）。
    static let recentBasePoints: Double = 0.9
    /// 逐书 clamp 上限 = 收藏 3 + 进度 2（现有组合的最大值，保证现有行为不变）
    static let maxScore: Double = 5

    /// 一次算出书分、主导信号、标签 / 情绪权重表。
    /// 整块本地「猜你喜欢」只调这一次（打分 + 推荐理由共用），情绪排序也走这里。
    static func snapshot(now: Date = Date()) -> TasteSnapshot {
        // scores：书分；parts：每本书每一类信号的贡献（主导信号从它挑，clamp / 否定之前记）
        var scores: [Int64: Double] = [:]
        var parts: [Int64: [Signal: Double]] = [:]

        var favoriteByAlbum: [Int64: Double] = [:]
        for f in LocalStore.loadFavorites() where f.albumId > 0 && isXimalaya(f.sourceId) {
            let age = max(0, now.timeIntervalSince(f.addedAt))
            let points = favoritePoints * pow(0.5, age / halfLife)
            favoriteByAlbum[f.albumId] = max(favoriteByAlbum[f.albumId] ?? 0, points)
        }
        var progressByAlbum: [Int64: Double] = [:]
        for p in LocalStore.loadProgress().values where p.albumId > 0 && isXimalaya(p.sourceId) {
            let points = progressPoints(p.fraction)
            guard points > 0 else { continue }
            progressByAlbum[p.albumId] = max(progressByAlbum[p.albumId] ?? 0, points)
        }
        for (id, points) in favoriteByAlbum {
            add(points, .favorite, albumId: id, scores: &scores, parts: &parts)
        }
        for (id, points) in progressByAlbum {
            add(points, .progress, albumId: id, scores: &scores, parts: &parts)
        }

        // ── 【v1 扩信号】下载 / 书签 / 专辑自定义 / 队列 / 收听史 ──
        // 全部读现成 key，不新增写点；只认喜马拉雅系源（BooksTagged.id 是喜马 albumId）。
        // 下载与收听史的记录里没有 albumId，从 bookUrl 里解析（只认 ximalaya.com/album/{id}）。
        var downloaded = Set<Int64>()
        for d in LocalStore.loadDownloads() where isXimalaya(d.sourceId) {
            guard let id = albumId(fromBookUrl: d.bookUrl) else { continue }
            downloaded.insert(id)
        }
        for id in downloaded { add(downloadPoints, .download, albumId: id, scores: &scores, parts: &parts) }

        var bookmarkCount: [Int64: Int] = [:]
        for b in LocalStore.loadBookmarks() where b.albumId > 0 && isXimalaya(b.sourceId) {
            bookmarkCount[b.albumId, default: 0] += 1
        }
        for (id, n) in bookmarkCount {
            add(n >= bookmarkCapCount ? bookmarkPointsCap : bookmarkPoints, .bookmark,
                albumId: id, scores: &scores, parts: &parts)
        }

        // 专辑自定义：key 是 BookKey.id（"sourceId:albumId:bookUrl"）
        for (key, cfg) in LocalStore.loadAlbumPlaybacks() {
            let parts3 = key.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts3.count >= 2, isXimalaya(String(parts3[0])), let id = Int64(parts3[1]) else { continue }
            let age = max(0, now.timeIntervalSince(cfg.updatedAt))
            add(albumCustomPoints * pow(0.5, age / albumCustomHalfLife), .albumCustom,
                albumId: id, scores: &scores, parts: &parts)
        }

        var queued = Set<Int64>()
        for (_, queue) in LocalStore.loadPlayQueues() {
            for item in queue.rows where item.albumId > 0 && isXimalaya(item.sourceId) {
                queued.insert(item.albumId)
            }
        }
        for id in queued {
            // 队列行没有入队时间戳（PlayQueueItem 只有内容）→ 给不衰减的弱正分
            add(queuePoints, .queue, albumId: id, scores: &scores, parts: &parts)
        }

        // 收听史：最近播放已按书去重（同一 sourceId + bookUrl 只留最近播的那一集），
        // 原来的「按开过的集数加分」已经无集可数 —— 改成按书计的开过就算弱正：
        // recentBasePoints × 21 天半衰期（不再乘 n、不再封顶）。
        // recentAt 取 max：同一 albumId 可能被两条记录命中（同一本书的两种 URL 形态）。
        var recentAt: [Int64: Date] = [:]
        for r in LocalStore.loadRecent() where isXimalaya(r.sourceId) {
            guard let id = albumId(fromBookUrl: r.bookUrl) else { continue }
            recentAt[id] = max(recentAt[id] ?? .distantPast, r.playedAt)
        }
        for (id, playedAt) in recentAt {
            let age = max(0, now.timeIntervalSince(playedAt))
            add(recentBasePoints * pow(0.5, age / halfLife), .recent, albumId: id, scores: &scores, parts: &parts)
        }

        // 逐书 clamp：+5 = 现有「收藏 3 + 进度 2」的上限（现有行为不变），只防多信号叠加吸走权重
        for (id, value) in scores {
            scores[id] = min(maxScore, max(-dislikePoints, value))
        }

        // 否定优先：覆盖成 −1.5，不管原来有没有正分
        // （否则会出现「一边被隐藏、一边还在给这个情绪 / 标签加分」的自相矛盾）。
        for id in LocalStore.loadDislikedAlbums() {
            scores[id] = -dislikePoints
        }

        // 主导信号：贡献最大的那一类；并列按 dominantOrder 取第一个（严格大于才换，所以并列保留靠前的）
        var dominant: [Int64: Signal] = [:]
        dominant.reserveCapacity(parts.count)
        for (id, bySignal) in parts {
            var top: Signal?
            var topPoints: Double = 0
            for signal in dominantOrder {
                let points = bySignal[signal] ?? 0
                if points > topPoints {
                    top = signal
                    topPoints = points
                }
            }
            if let top { dominant[id] = top }
        }

        // 标签 / 情绪权重表：与 GuessRank 原来的 weightsNow 同一套算法（书分 × 标签库，Σ|s| 归一化）
        var tagWeight: [String: Double] = [:]
        var moodWeight: [String: Double] = [:]
        var total: Double = 0
        for book in TagStore.all {
            guard let points = scores[book.id] else { continue }
            // 分母按 |s| 累计：负分不抵消正分，权重整体仍归一化（正权重 ∈ [0, 1]）
            total += abs(points)
            // Set 去重：同一本书的 tags 里若有重复词，不该重复计权
            for tag in Set(book.tags ?? []) {
                tagWeight[tag, default: 0] += points
            }
            if let mood = book.mood, TagStore.moods.contains(mood) {
                moodWeight[mood, default: 0] += points
            }
        }
        // total == 0（无信号 / 有信号但一本都命中不了标签库）→ 两张表都空，消费方回落网络路径
        if total > 0 {
            tagWeight = tagWeight.mapValues { $0 / total }
            moodWeight = moodWeight.mapValues { $0 / total }
        } else {
            tagWeight = [:]
            moodWeight = [:]
        }

        return TasteSnapshot(scores: scores, dominant: dominant,
                             tagWeights: tagWeight, moodWeights: moodWeight)
    }

    /// 薄包装（对外签名不变）：只要书分的调用点用。内部走 snapshot，有现成 snapshot 的地方别再调它。
    static func bookScores(now: Date = Date()) -> [Int64: Double] {
        snapshot(now: now).scores
    }

    /// 主导信号的并列优先级：进度 → 收藏 → 下载 → 书签 → 队列 → 收听史 → 专辑自定义。
    private static let dominantOrder: [Signal] = [
        .progress, .favorite, .download, .bookmark, .queue, .recent, .albumCustom,
    ]

    /// 把一类信号的分记进书分，同时记下它对「主导信号」的贡献。0 分不记（秒退的进度不算信号）。
    private static func add(_ points: Double, _ signal: Signal, albumId: Int64,
                            scores: inout [Int64: Double], parts: inout [Int64: [Signal: Double]]) {
        guard points > 0 else { return }
        scores[albumId, default: 0] += points
        var bySignal = parts[albumId] ?? [:]
        bySignal[signal, default: 0] += points
        parts[albumId] = bySignal
    }

    /// 从 bookUrl 里取喜马拉雅 albumId（`https://www.ximalaya.com/album/12345`）。
    /// 只认这一种形态：解析不出来就返回 nil（宁可不计分，也不要把别的东西当成另一本书）。
    private static func albumId(fromBookUrl url: String) -> Int64? {
        guard let r = url.range(of: "ximalaya.com/album/") else { return nil }
        let digits = url[r.upperBound...].prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return Int64(digits)
    }

    static func progressPoints(_ fraction: Double) -> Double {
        if fraction >= finishedFraction { return finishedPoints }
        if fraction >= partialFraction { return partialPoints }
        return 0
    }

    /// BooksTagged 的 id 是喜马拉雅 albumId；别的源 albumId 数值撞车会串口味，只统计喜马拉雅系源。
    static func isXimalaya(_ sourceId: String) -> Bool {
        sourceId.hasPrefix("ximalaya")
    }
}

/// 情绪书单分区（首页用）：封面 + 书名 + 一句话推荐语 + 情绪角标
struct MoodSection: View {
    let mood: String
    let books: [TaggedBook]

    /// 「不感兴趣」后本地先隐藏的书；落盘推迟到撤销条过期（5 秒内点撤销 = 卡片原样回来）。
    ///
    /// 【P1-9】状态放在分区上、ForEach 直接遍历过滤后的数组：以前藏在 MoodCard 里，
    /// 隐藏时只让卡片的 body 返回 EmptyView，外层 NavigationLink 仍在 HStack 里占位，
    /// 留下一个 132pt 的空槽。现在卡片整体从 HStack 消失。
    @State private var hiddenIds: Set<Int64> = []

    private var moodColor: Color {
        switch mood {
        case "爽": return .orange
        case "暖": return .pink
        case "悬": return .purple
        default: return .teal
        }
    }

    private var moodTitle: String {
        switch mood {
        case "爽": return "听着爽"
        case "暖": return "听着暖"
        case "悬": return "听着悬"
        default: return "听着静"
        }
    }

    var body: some View {
        // 【包 D 2026-12-11】可见书先算出来：5 秒撤销窗口里把这一块的书全隐藏后，
        // 以前只剩一个光秃秃的「听着爽」标题（HomeView 只判落盘前的 books 非空）。空就整块不渲染。
        let visible = books.filter { !hiddenIds.contains($0.id) }
        Group {
            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: Layout.titleGap) {
                    HStack(spacing: 8) {
                        Text(moodTitle).font(DS.Font.headline)
                        Text(mood)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, DS.Space.gapBar).padding(.vertical, DS.Space.xxs)
                            .background(Capsule().fill(moodColor.opacity(0.16)))
                            .foregroundStyle(moodColor)
                        Spacer()
                    }
                    .padding(.horizontal, DS.Space.l)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: DS.Space.m) {
                            ForEach(visible, id: \.id) { b in
                                NavigationLink {
                                    AlbumView(card: b.card, sourceId: "ximalaya")
                                } label: {
                                    MoodCard(book: b, color: moodColor)
                                }
                                .buttonStyle(.plain)
                                // 【P1-9】菜单挂在这层 NavigationLink 上（卡片本身不再持有任何状态）
                                .contextMenu {
                                    // role: .destructive 让系统自己给红字 + 触感；文案用动词短语，和别的长按菜单一致
                                    Button("不感兴趣", role: .destructive) { dislike(b.id) }
                                }
                            }
                        }
                    // [2026-12-10 滚动吸附] chips 此前自由滑动：滑到一半松手就停，chip 被屏幕边切成半截。
                    // viewAligned 让它按整格停靠（iOS 17+）；scrollTargetLayout 标在 HStack 上让每个 chip 成为独立目标。
                    .scrollTargetLayout()
                        .padding(.horizontal, DS.Space.l)
                    }
                    .scrollTargetBehavior(.viewAligned)
                }
            }
        }
        // 【包 D 2026-12-11】「重置推荐口味」/ 撤销之后把本地隐藏集合清空：
        // MoodSection 的身份（mood）没变，@State hiddenIds 会一直把当次隐藏的书挡着，
        // 用户点完「重置推荐口味」回首页，书回不来。挂在 Group 上（分区空时也仍然在监听）。
        // 【B21】payload 是「本次已落盘的 dislike id 集合」：只减掉这些；
        // 还没到 5 秒落盘点的本地隐藏项继续挡着，不再因为收到任意通知就整块清空闪回。
        .onReceive(NotificationCenter.default.publisher(for: .tagDislikesChanged)) { note in
            let persisted = note.object as? Set<Int64> ?? []
            hiddenIds.subtract(persisted)
            if hiddenIds.isEmpty { hiddenIds.removeAll() }
        }
    }

    /// 长按「不感兴趣」：立刻从 UI 消失，5 秒后落盘；这 5 秒内点「撤销」= 什么都没发生。
    ///
    /// 为什么不在这里读簿：跟书签/关注删除同一套语义 ——
    ///   commit = 到点/划走才真正写进 dislike 集合（并让首页重排）；
    ///   undo   = 只还原 UI，顺带把可能已经写进去的那条删掉（幂等）。
    @MainActor
    private func dislike(_ id: Int64) {
        guard !hiddenIds.contains(id) else { return }
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) { _ = hiddenIds.insert(id) }
        UndoCenter.shared.show(
            kind: "dislike", noun: "推荐", owner: "home",
            title: "已隐藏这本书",
            commit: { TagStore.dislike(albumId: id) },
            undo: {
                TagStore.undislike(albumId: id)
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) { _ = hiddenIds.remove(id) }
            })
    }
}

/// 卡片本体：无状态。「不感兴趣」的隐藏状态与长按菜单都在 MoodSection 上（见 hiddenIds）。
private struct MoodCard: View {
    let book: TaggedBook
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverImage(book.cover ?? "", cornerRadius: Layout.radiusThumb)
                .frame(width: 132, height: 132)
            Text(book.title)
                .font(DS.Font.caption)
                .lineLimit(2)
                .frame(width: 132, alignment: .leading)
            if let hook = book.hook, !hook.isEmpty {
                Text(hook)
                    .font(DS.Font.minimum)
                    .foregroundStyle(color)
                    .lineLimit(2)
                    .frame(width: 132, alignment: .leading)
            }
            if let tags = book.tags, !tags.isEmpty {
                Text(tags.prefix(3).joined(separator: " · "))
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(1)
                    .frame(width: 132, alignment: .leading)
            }
        }
        .frame(width: 132)
        // 整块可长按：长按菜单挂在 NavigationLink 上，卡片得给出整块命中区 ——
        // 不给 contentShape 的话按到文字之间的空隙里弹不出菜单
        .contentShape(Rectangle())
    }
}
