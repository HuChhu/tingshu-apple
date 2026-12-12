import Foundation

/// 下载断点续传数据的落盘层（task-172）。
///
/// 以前 resumeData 只活在 DownloadManager 的内存字典里：切后台被杀 / 崩溃 = 整集白下。
/// 这里按下载记录 id 落成 resume_<id>.dat，重启后还能接着下。
///
/// 注意：resumeData 是 URLSession 的内部二进制 blob，不要解析，只存 / 取 / 删。
/// 喜马音频是带签名的临时 URL，签名过期后 resumeData 会失效 —— 那种情况由调用方
/// 「删掉它 → 重新取地址 → 从头下」兜底，本类只负责存取。
enum DownloadResumeStore {

    private static let folderName = "DownloadResume"
    /// 单个 blob 上限：正常 resumeData 几百字节 ~ 几十 KB；异常大说明不是它，不落盘
    private static let maxBytes = 4 * 1024 * 1024

    private static var directory: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let d = base.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: d.path) {
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    /// id 来自 trackId/record id；挡掉路径分隔符，避免写出目录外
    private static func safeName(_ id: String) -> String {
        var out = ""
        for c in id {
            if c.isLetter || c.isNumber || c == "-" || c == "_" {
                out.append(c)
            } else {
                out.append("_")
            }
        }
        return out.isEmpty ? "unknown" : out
    }

    private static func fileURL(for id: String) -> URL? {
        directory?.appendingPathComponent("resume_" + safeName(id) + ".dat")
    }

    /// 存一份续传数据（覆盖旧的）。空数据 / 超大 blob 直接忽略。
    static func save(_ data: Data, for id: String) {
        guard !data.isEmpty, data.count <= maxBytes, let url = fileURL(for: id) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    static func load(for id: String) -> Data? {
        guard let url = fileURL(for: id) else { return nil }
        return try? Data(contentsOf: url)
    }

    static func has(for id: String) -> Bool {
        guard let url = fileURL(for: id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    static func remove(for id: String) {
        guard let url = fileURL(for: id) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 按记录 id 批量取续传数据，key 保持**原始 id**。
    ///
    /// 【B3】落盘文件名是 `resume_<safeName(id)>.dat`，`safeName` 把 `#` `:` `/` 等全变成 `_` 且不可逆；
    /// 无参 `loadAll()` 返回的 key 是清洗后的文件名，拿它和 `DownloadRecord.id` 比永远不相等。
    /// 启动恢复一律走这里（或单条 `load(for:)`），内部再走 `safeName(id)` 查同一个文件。
    static func loadAll(for ids: [String]) -> [String: Data] {
        var out: [String: Data] = [:]
        for id in ids {
            if let data = load(for: id), !data.isEmpty { out[id] = data }
        }
        return out
    }

    /// 启动时一次性捞出所有续传数据：key = 去掉 resume_ 前缀和 .dat 后缀的 **safeName(id)**。
    /// 【B3 注意】这个 key 是清洗后的文件名，不可逆，不能直接与 `DownloadRecord.id` 比较；
    /// 按记录 id 取用 `load(for:)` 或 `loadAll(for:)`。保留本方法仅为兼容旧调用点。
    static func loadAll() -> [String: Data] {
        guard let dir = directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [:] }
        var out: [String: Data] = [:]
        for name in names where name.hasPrefix("resume_") && name.hasSuffix(".dat") {
            let id = String(name.dropFirst("resume_".count).dropLast(".dat".count))
            let url = dir.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
            out[id] = data
        }
        return out
    }

    /// 清理全部（用户清空下载时调用）
    static func removeAll() {
        guard let dir = directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}
