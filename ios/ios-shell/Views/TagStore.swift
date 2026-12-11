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

/// 「不感兴趣」集合变了（TagStore.dislike / undislike 写完盘之后发）。
///
/// 不带 payload：消费方（HomeView）只需要「重跑一次 body」，具体是哪本书归 MoodSection 自己的
/// @State 管；口味排序的 60 秒缓存由 TagStore 在写入时直接置空，不靠通知去清。
extension Notification.Name {
    static let tagDislikesChanged = Notification.Name("dsh.tingshu.tagDislikesChanged")
}

enum TagStore {
    static let all: [TaggedBook] = {
        guard let url = Bundle.main.url(forResource: "BooksTagged", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([TaggedBook].self, from: data)) ?? []
    }()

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
    // 写路径只有这两个：撤销条的 commit（5 秒到点 / 划走）和 undo（点「撤销」）。
    // 落盘之后自己做两件事 —— ① 把口味排序缓存置空（否则还要等 60 秒才生效）；
    // ② 发通知让首页重跑 body（SwiftUI 不知道 UserDefaults 变了）。
    // 撤销条本身不落盘，所以「5 秒内点撤销 = 什么都没发生」这条语义跟书签/关注删完全一致。

    /// 落盘「不感兴趣」。撤销条 commit 调这里。
    static func dislike(albumId: Int64) {
        LocalStore.addDislikedAlbum(albumId)
        invalidateMoodRank()
        NotificationCenter.default.post(name: .tagDislikesChanged, object: nil)
    }

    /// 撤销：从集合里删掉（幂等 —— commit 还没跑时调它等于什么都没做）。
    static func undislike(albumId: Int64) {
        LocalStore.removeDislikedAlbum(albumId)
        invalidateMoodRank()
        NotificationCenter.default.post(name: .tagDislikesChanged, object: nil)
    }

    /// 把排序缓存置空。写路径自己失效，比让 UI 每次 body 求值都传 `force` 更省：
    /// 后者会在滚动/换批引起的每次求值里重读收藏 + 进度两份存档（那才是 60 秒缓存的理由）。
    private static func invalidateMoodRank() {
        moodRankLock.lock()
        moodRankCache.stamp = .distantPast
        moodRankCache.ranked = []
        moodRankLock.unlock()
    }

    private static func computeRankedMoods(now: Date = Date()) -> [String] {
        // 【2026-12-11 合并】书分统一走 `TasteCore.bookScores`：
        // 以前这里和 HomeSections.GuessRank 各有一份权重常量与一套算法，
        // 任一边调权重另一边会静默漂移（审计 P1-9 的「权重常量双份」）。
        // 否定信号已经包含在这张表里（被否定的书 = −1.5，否定优先），
        // 所以「只否定过、一本没听过」的用户也能重排 —— 不会因为正分为空退回原序。
        let scores = TasteCore.bookScores(now: now)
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
enum TasteCore {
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

    /// albumId → 书分。空表 = 没有任何信号（新用户 / 只听过别的源）。
    static func bookScores(now: Date = Date()) -> [Int64: Double] {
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
        var scores = favoriteByAlbum
        for (albumId, points) in progressByAlbum {
            scores[albumId, default: 0] += points
        }
        // 否定优先：覆盖成 −1.5，不管原来有没有正分
        // （否则会出现「一边被隐藏、一边还在给这个情绪 / 标签加分」的自相矛盾）。
        for id in LocalStore.loadDislikedAlbums() {
            scores[id] = -dislikePoints
        }
        return scores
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
                    ForEach(books.filter { !hiddenIds.contains($0.id) }, id: \.id) { b in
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
            kind: "dislike", noun: "推荐",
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
