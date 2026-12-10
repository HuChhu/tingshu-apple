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
    static func books(mood: String, limit: Int = 6) -> [TaggedBook] {
        all.filter { $0.mood == mood && !($0.hook ?? "").isEmpty }
            .sorted { ($0.plays ?? 0) > ($1.plays ?? 0) }
            .prefix(limit)
            .map { $0 }
    }

    static var isAvailable: Bool { !all.isEmpty }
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
