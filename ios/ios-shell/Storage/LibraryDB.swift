import Foundation
import GRDB

/// 书库大对象本地库（GRDB 7.12.1）——第一阶段只打地基，不接任何调用点。
///
/// 只承载两个大对象：hot_index（热门书库/榜单快照，41 万本）与 DetailCache 的索引；
/// 收藏 / 收听进度继续留在 UserDefaults（LocalStore），本文件不碰。
///
/// 落盘位置：`Caches/LibraryDB/library.sqlite`。和 HotLibraryStore 同口径放 Caches：
/// 系统空间紧张时可整目录回收；本库是可再生成的缓存，丢了重建即可，不丢用户数据。
///
/// 三条设计约束：
///   1. `payload_json` 存整条 `SharedBridge.BookCard` 的 JSON（与 hot_index.json 同构），
///      读出来 decode 回去就是原对象；模型加字段不需要改 schema。
///   2. 独立列只给「排序 / 过滤 / 联表」用的字段，其余字段不进列，避免 schema 跟着模型漂移。
///   3. `book_id` 不用 albumId：占位卡的 albumId 可能与真实卡不同，不同源的数字空间也会撞
///      （DetailCache 的缓存键就是 sourceId + bookUrl，见 DetailCache.cacheKey）。
///      这里用 sourceId + bookUrl 的 FNV-1a 64 位哈希：跨进程稳定、可重复，不依赖 Hasher 的随机种子。
///
/// 线程：`shared` 是懒加载的单连接队列（DatabaseQueue）。读走 `read`，写走 `write`（内部即事务）。
/// 大批量写入是同步的、会占住调用线程，调用方必须放后台线程。
enum LibraryDB {

    // MARK: - 位置

    /// 数据库文件：Caches/LibraryDB/library.sqlite（目录不存在时由 open() 建）
    static var databaseURL: URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        return caches
            .appendingPathComponent("LibraryDB", isDirectory: true)
            .appendingPathComponent("library.sqlite", isDirectory: false)
    }

    /// 进程内唯一连接。首次访问时 open() + migrate()；失败则保持 nil，调用方拿到 notOpen。
    /// 不重试：等下次冷启动（Caches 被清或空间恢复后）再建。
    static let shared: DatabaseQueue? = {
        do {
            return try open()
        } catch {
            return nil
        }
    }()

    /// 开库（建目录 → 打开 → 跑迁移）。已有库会跳过已应用的迁移。
    static func open() throws -> DatabaseQueue {
        guard let url = databaseURL else { throw LibraryDBError.cachesUnavailable }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil)
        let queue = try DatabaseQueue(path: url.path, configuration: Configuration())
        try migrate(queue)
        return queue
    }

    // MARK: - 迁移

    /// 三条迁移：book（+ 三个索引 + meta）/ topic / book_topic（+ topic 索引）。
    /// 只用 raw SQL（db.execute），避免 query interface 的泛型签名风险。
    static func migrate(_ queue: DatabaseQueue) throws {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_book") { db in
            try db.execute(sql: """
                CREATE TABLE book (
                    book_id INTEGER PRIMARY KEY,
                    source_id TEXT,
                    book_url TEXT UNIQUE,
                    title TEXT,
                    author TEXT,
                    cover_url TEXT,
                    track_count INTEGER,
                    play_count INTEGER,
                    is_finished INTEGER,
                    score REAL,
                    categories TEXT,
                    narrator TEXT,
                    intro TEXT,
                    payload_json TEXT NOT NULL
                );
                CREATE INDEX idx_book_author ON book(author);
                CREATE INDEX idx_book_play ON book(play_count);
                CREATE INDEX idx_book_tracks ON book(track_count);
                CREATE TABLE meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL
                );
                """)
        }

        migrator.registerMigration("v2_topic") { db in
            try db.execute(sql: """
                CREATE TABLE topic (
                    id INTEGER PRIMARY KEY,
                    name TEXT,
                    total INTEGER
                );
                """)
        }

        migrator.registerMigration("v3_book_topic") { db in
            try db.execute(sql: """
                CREATE TABLE book_topic (
                    book_id INTEGER,
                    topic_id INTEGER,
                    PRIMARY KEY(book_id, topic_id)
                );
                CREATE INDEX idx_book_topic_topic ON book_topic(topic_id);
                """)
        }

        try migrator.migrate(queue)
    }

    // MARK: - meta 键值

    /// 读 meta；不存在返回 nil。
    static func meta(key: String) throws -> String? {
        guard !key.isEmpty else { return nil }
        let queue = try openedQueue()
        return try queue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT value FROM meta WHERE key = ?",
                arguments: [key]) else { return nil }
            let value: String = row["value"]
            return value
        }
    }

    /// 写 meta；value 传 nil 表示删除该键。
    static func meta(key: String, value: String?) throws {
        guard !key.isEmpty else { throw LibraryDBError.emptyKey }
        let queue = try openedQueue()
        try queue.write { db in
            if let value = value {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
                    arguments: [key, value])
            } else {
                try db.execute(sql: "DELETE FROM meta WHERE key = ?", arguments: [key])
            }
        }
    }

    // MARK: - 快照写入

    /// 单个事务内整批替换一个快照：先删旧范围，再 INSERT OR REPLACE 全部书，最后写 meta。
    ///
    /// - topicId == nil：替换全局快照（清空 book / book_topic）。
    /// - topicId != nil：只替换该 topic 的关联（book 表按 book_url 去重保留，别的 topic 共用同一行）。
    ///
    /// payload_json 存整条 BookCard 的 JSON，写成什么样读出来就是什么样。
    /// - Returns: 本次写入的书本数。
    @discardableResult
    static func replaceSnapshot(_ books: [SharedBridge.BookCard], topicId: Int64?) throws -> Int {
        let queue = try openedQueue()
        let encoder = JSONEncoder()
        let builtAt = String(Int64(Date().timeIntervalSince1970))
        let keys = snapshotKeys(topicId: topicId)

        return try queue.write { db in
            if let topicId = topicId {
                try db.execute(sql: "DELETE FROM book_topic WHERE topic_id = ?", arguments: [topicId])
            } else {
                try db.execute(sql: "DELETE FROM book_topic")
                try db.execute(sql: "DELETE FROM book")
            }

            for card in books {
                let id = bookID(sourceId: card.sourceId, bookUrl: card.bookUrl)
                let data = try encoder.encode(card)
                let payload = String(decoding: data, as: UTF8.self)
                let arguments: [(any DatabaseValueConvertible)?] = [
                    id, card.sourceId, card.bookUrl, card.title, card.author, card.coverUrl,
                    card.trackCount, card.playCount, card.isFinished.map { $0 ? Int64(1) : Int64(0) },
                    card.score, card.categories, card.narrator, card.intro, payload
                ]
                try db.execute(sql: """
                    INSERT OR REPLACE INTO book (
                        book_id, source_id, book_url, title, author, cover_url,
                        track_count, play_count, is_finished, score, categories, narrator, intro, payload_json
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: StatementArguments(arguments))
                if let topicId = topicId {
                    try db.execute(
                        sql: "INSERT OR REPLACE INTO book_topic (book_id, topic_id) VALUES (?, ?)",
                        arguments: [id, topicId])
                }
            }

            // book_url 唯一约束触发 REPLACE 时会换掉 book_id，清掉指向已不存在书籍的关联
            try db.execute(sql: """
                DELETE FROM book_topic
                 WHERE NOT EXISTS (SELECT 1 FROM book WHERE book.book_id = book_topic.book_id)
                """)

            try db.execute(
                sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
                arguments: [keys.at, builtAt])
            try db.execute(
                sql: "INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)",
                arguments: [keys.count, String(books.count)])
            return books.count
        }
    }

    // MARK: - 快照读取（最小实现）

    /// 按播放量倒序分页读回 BookCard；topicId == nil 读全局快照。
    /// payload 解不出来直接抛错，不静默丢行。
    static func books(topicId: Int64?, limit: Int = 100, offset: Int = 0) throws -> [SharedBridge.BookCard] {
        let queue = try openedQueue()
        let pageLimit = max(0, limit)
        let pageOffset = max(0, offset)
        let decoder = JSONDecoder()

        return try queue.read { db in
            let rows: [Row]
            if let topicId = topicId {
                rows = try Row.fetchAll(db, sql: """
                    SELECT b.payload_json
                      FROM book b
                      JOIN book_topic bt ON bt.book_id = b.book_id
                     WHERE bt.topic_id = ?
                     ORDER BY b.play_count DESC, b.book_id
                     LIMIT ? OFFSET ?
                    """, arguments: [topicId, pageLimit, pageOffset])
            } else {
                rows = try Row.fetchAll(db, sql: """
                    SELECT payload_json
                      FROM book
                     ORDER BY play_count DESC, book_id
                     LIMIT ? OFFSET ?
                    """, arguments: [pageLimit, pageOffset])
            }
            return try rows.map { row in
                let json: String = row["payload_json"]
                return try decoder.decode(SharedBridge.BookCard.self, from: Data(json.utf8))
            }
        }
    }

    // MARK: - 身份

    /// book_url 必然相同、albumId 未必（占位卡），所以用 sourceId + bookUrl 派生稳定主键。
    static func bookID(sourceId: String, bookUrl: String) -> Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (sourceId + "\u{1}" + bookUrl).utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        // 清掉符号位，稳定落在非负 Int64
        return Int64(bitPattern: hash & 0x7fff_ffff_ffff_ffff)
    }

    // MARK: - 内部

    private static func openedQueue() throws -> DatabaseQueue {
        guard let queue = shared else { throw LibraryDBError.notOpen }
        return queue
    }

    private static func snapshotKeys(topicId: Int64?) -> (at: String, count: String) {
        if let topicId = topicId {
            return ("snapshot.topic.\(topicId).at", "snapshot.topic.\(topicId).count")
        }
        return ("snapshot.at", "snapshot.count")
    }
}

/// LibraryDB 的失败原因。
enum LibraryDBError: Error {
    /// Caches 目录不可用（沙盒异常，正常不会发生）
    case cachesUnavailable
    /// shared 首次打开失败（磁盘满 / 权限 / SQLite 损坏）；重建目录后下次冷启动会重试
    case notOpen
    /// meta 的 key 不能为空
    case emptyKey
}
