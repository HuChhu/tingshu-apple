import Foundation

/// 离线目录快照（云端定时抓取的喜马拉雅官方数据：18 个分类 × 60 本 + 10 个热搜词 + 5 个推荐分区）。
/// 用途只有两个：**首屏秒开**（实时接口要过同源 1 次/秒的闸）和**断网兜底**。
/// 实时数据回来后一律覆盖它，绝不把旧快照当新数据用。
enum CatalogStore {
    struct Album: Decodable {
        let id: Int64
        let title: String
        let author: String?
        let cover: String?
        let plays: Int64?
        let tracks: Int64?
        let finished: Bool?
    }

    struct Category: Decodable {
        let id: Int64
        let title: String
        let albums: [Album]
    }

    struct Explore: Decodable {
        let title: String
        let albums: [Album]
    }

    struct Payload: Decodable {
        let categories: [Category]
        let hotwords: [String]?
        let explore: [Explore]?
    }

    /// 只解一次。385KB JSON 解码几毫秒，首次访问时做。
    static let payload: Payload? = {
        guard let url = Bundle.main.url(forResource: "Catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }()

    private static func card(_ a: Album) -> SharedBridge.BookCard {
        SharedBridge.BookCard(
            bookUrl: "https://www.ximalaya.com/album/\(a.id)",
            title: a.title,
            author: a.author ?? "",
            coverUrl: a.cover ?? "",
            albumId: a.id,
            trackCount: a.tracks ?? 0,
            playCount: a.plays ?? 0,
            isFinished: a.finished,
            sourceId: "ximalaya")
    }

    static var isAvailable: Bool { payload != nil }

    /// 某分类的离线书单（catalog 内已按播放量降序）。
    static func albums(categoryId: Int64) -> [SharedBridge.BookCard] {
        guard let p = payload else { return [] }
        return (p.categories.first { $0.id == categoryId }?.albums ?? []).map(card)
    }

    static var hotwords: [String] { payload?.hotwords ?? [] }

    static var explore: [(title: String, books: [SharedBridge.BookCard])] {
        (payload?.explore ?? []).map { ($0.title, $0.albums.map(card)) }
    }
}
