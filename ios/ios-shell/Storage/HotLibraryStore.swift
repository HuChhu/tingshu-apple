import Foundation

/// 热门书库本地快照（Z1）。
///
/// 存在 `Caches/HotLibrary/hot_index.json`：
///   · 放 Caches 是因为它是**可再生成的缓存**（系统空间紧张时可回收，下次自动重建）；
///   · `schemaVersion` 用来在字段变化时安全丢弃旧文件；
///   · `builtAt` 给 UI 判断「多久以前建的」（不显示具体本数 —— 用户明确不要计数）。
struct HotLibrarySnapshot: Codable {
    static let currentSchema = 1

    /// 题材元数据（引擎 11510 题材组的一条：id / 名字 / 该题材总量）。
    ///
    /// 这里只有题材本身，**没有「哪本书属于哪个题材」**：
    /// 引擎 HotIndexResult 只回跨题材去重后的 Book 列表（topics 字段只是一个 Int 计数），
    /// HotTopicPlanner.dedupe 合并时丢弃了来源题材，Book 模型也没有 topicId 字段 ——
    /// 一本书可能同时属于多个题材，现有桥接无法还原多对多关联。
    struct TopicMeta: Codable, Equatable {
        let id: Int64
        let name: String
        let total: Int64
    }

    let schemaVersion: Int
    let builtAt: Date
    let books: [SharedBridge.BookCard]
    /// 后加字段：老缓存没有这个键，decodeIfPresent 兜底成 []。
    var topics: [TopicMeta] = []

    /// 老 schema 直接当没有（不迁移，重建即可）
    var isUsable: Bool { schemaVersion == Self.currentSchema && !books.isEmpty }

    init(schemaVersion: Int, builtAt: Date, books: [SharedBridge.BookCard], topics: [TopicMeta] = []) {
        self.schemaVersion = schemaVersion
        self.builtAt = builtAt
        self.books = books
        self.topics = topics
    }

    /// 手写解码：topics 是后加的字段，旧 hot_index.json 里没有，必须兜底。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        builtAt = try c.decode(Date.self, forKey: .builtAt)
        books = try c.decode([SharedBridge.BookCard].self, forKey: .books)
        topics = try c.decodeIfPresent([TopicMeta].self, forKey: .topics) ?? []
    }
}

enum HotLibraryStore {

    private static var fileURL: URL? {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let folder = dir.appendingPathComponent("HotLibrary", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder.appendingPathComponent("hot_index.json")
    }

    /// 只取「快照建立时间」，**不解码整份快照**。
    ///
    /// 为什么需要：hot_index.json 里装 41 万本 ≈ 217MB。为了在设置页显示一行
    /// 「热门书库 · 3 天前建立」而去 decode 整份文件，会在主线程冻结数秒（用户感知为卡死）。
    /// 这里走两条都不解码的路径：
    ///   1) SQLite 的 meta 表（snapshot.at，epoch 秒）—— 有 DB 时最快；
    ///   2) 退而求其次读文件修改时间 —— 写入即建库，误差只有文件系统时间精度。
    static func builtAt() -> Date? {
        if let raw = (try? LibraryDB.meta(key: "snapshot.at")) ?? nil,
           let epoch = Double(raw), epoch > 0 {
            return Date(timeIntervalSince1970: epoch)
        }
        guard let url = fileURL,
              let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date
        else { return nil }
        return modified
    }

    static func load() -> HotLibrarySnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snap = try? decoder.decode(HotLibrarySnapshot.self, from: data) else { return nil }
        return snap.isUsable ? snap : nil
    }

    /// - parameter topics: 题材元数据（引擎侧暂未提供，默认空；老缓存读取端同样兜底为空）。
    static func save(_ books: [SharedBridge.BookCard], topics: [HotLibrarySnapshot.TopicMeta] = []) {
        guard let url = fileURL else { return }
        let snap = HotLibrarySnapshot(schemaVersion: HotLibrarySnapshot.currentSchema,
                                      builtAt: Date(),
                                      books: books,
                                      topics: topics)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snap) else { return }
        // 原子写：中途被杀不会留下半个 JSON
        try? data.write(to: url, options: .atomic)
        CrashLog.write("HOTLIB", "saved")
    }

    static func clear() {
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
    }

    /// 是否该自动重建：没有快照，或超过 [maxAge]（默认 7 天）
    static func needsRebuild(maxAge: TimeInterval = 7 * 24 * 3600) -> Bool {
        guard let snap = load() else { return true }
        return Date().timeIntervalSince(snap.builtAt) > maxAge
    }
}
