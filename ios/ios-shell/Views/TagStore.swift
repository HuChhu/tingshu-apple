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

enum TagStore {
    static let all: [TaggedBook] = {
        guard let url = Bundle.main.url(forResource: "BooksTagged", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([TaggedBook].self, from: data)) ?? []
    }()

    /// 情绪四选一：爽 / 暖 / 悬 / 静
    static let moods: [String] = ["爽", "暖", "悬", "静"]

    /// 某情绪下按播放量排序的前 N 本
    /// 【O1】口径保持不变：口味排序只决定「哪两块先出现」，块内仍是播放量序。
    static func books(mood: String, limit: Int = 6) -> [TaggedBook] {
        all.filter { $0.mood == mood && !($0.hook ?? "").isEmpty }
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
    // 同一本既收藏又听完 = 两项相加；同一 albumId 有多条进度时只取最高档（换源不重复计分）。
    // 情绪得分 = 该情绪下所有书的分相加。全为 0（新用户 / 没听过喜马拉雅的书）→ 原顺序。

    /// 收藏基础分
    private static let favoritePoints: Double = 3
    /// 行为半衰期：21 天（和审计 §3.1 同一口径）
    private static let tasteHalfLife: TimeInterval = 21 * 86400
    /// 进度分档
    private static let progressPartialPoints: Double = 1.2
    private static let progressFinishedPoints: Double = 2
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

    private static func computeRankedMoods(now: Date = Date()) -> [String] {
        var favoriteByAlbum: [Int64: Double] = [:]
        for f in LocalStore.loadFavorites() where f.albumId > 0 && isXimalaya(f.sourceId) {
            let age = now.timeIntervalSince(f.addedAt)
            let points = favoritePoints * pow(0.5, max(0, age) / tasteHalfLife)
            favoriteByAlbum[f.albumId] = max(favoriteByAlbum[f.albumId] ?? 0, points)
        }

        var progressByAlbum: [Int64: Double] = [:]
        for p in LocalStore.loadProgress().values where p.albumId > 0 && isXimalaya(p.sourceId) {
            let points = progressPoints(p.fraction)
            guard points > 0 else { continue }
            progressByAlbum[p.albumId] = max(progressByAlbum[p.albumId] ?? 0, points)
        }

        guard !favoriteByAlbum.isEmpty || !progressByAlbum.isEmpty else { return moods }

        var scoreByAlbum = favoriteByAlbum
        for (albumId, points) in progressByAlbum {
            scoreByAlbum[albumId, default: 0] += points
        }

        var scoreByMood: [String: Double] = [:]
        for book in all {
            guard let mood = book.mood, moods.contains(mood),
                  let score = scoreByAlbum[book.id], score > 0 else { continue }
            scoreByMood[mood, default: 0] += score
        }
        // 有信号但一本都对不上标签库（例如收藏全在别的源）→ 依旧原顺序
        guard scoreByMood.values.reduce(0, +) > 0 else { return moods }

        // 稳定排序：分数降序，同分按 moods 原下标（sorted 不保证稳定，显式带下标，别靠运气）
        return moods.enumerated()
            .map { ($0.element, scoreByMood[$0.element] ?? 0, $0.offset) }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.2 < b.2
            }
            .map { $0.0 }
    }

    private static func progressPoints(_ fraction: Double) -> Double {
        if fraction >= 0.9 { return progressFinishedPoints }
        if fraction >= 0.15 { return progressPartialPoints }
        return 0
    }

    /// BooksTagged 的 id 是喜马拉雅 albumId；别的源 albumId 数值撞车会串口味，只统计喜马拉雅系源。
    private static func isXimalaya(_ sourceId: String) -> Bool {
        sourceId.hasPrefix("ximalaya")
    }
}

/// 情绪书单分区（首页用）：封面 + 书名 + 一句话推荐语 + 情绪角标
struct MoodSection: View {
    let mood: String
    let books: [TaggedBook]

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
                    ForEach(books, id: \.id) { b in
                        NavigationLink {
                            AlbumView(card: b.card, sourceId: "ximalaya")
                        } label: {
                            MoodCard(book: b, color: moodColor)
                        }
                        .buttonStyle(.plain)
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
    }
}
