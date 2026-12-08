import Foundation

/// 热门书库本地快照（Z1）。
///
/// 存在 `Caches/HotLibrary/hot_index.json`：
///   · 放 Caches 是因为它是**可再生成的缓存**（系统空间紧张时可回收，下次自动重建）；
///   · `schemaVersion` 用来在字段变化时安全丢弃旧文件；
///   · `builtAt` 给 UI 判断「多久以前建的」（不显示具体本数 —— 用户明确不要计数）。
struct HotLibrarySnapshot: Codable {
    static let currentSchema = 1

    let schemaVersion: Int
    let builtAt: Date
    let books: [SharedBridge.BookCard]

    /// 老 schema 直接当没有（不迁移，重建即可）
    var isUsable: Bool { schemaVersion == Self.currentSchema && !books.isEmpty }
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

    static func load() -> HotLibrarySnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snap = try? decoder.decode(HotLibrarySnapshot.self, from: data) else { return nil }
        return snap.isUsable ? snap : nil
    }

    static func save(_ books: [SharedBridge.BookCard]) {
        guard let url = fileURL else { return }
        let snap = HotLibrarySnapshot(schemaVersion: HotLibrarySnapshot.currentSchema,
                                      builtAt: Date(),
                                      books: books)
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
