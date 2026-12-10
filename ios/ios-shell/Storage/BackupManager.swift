import Foundation
import UIKit

/// B3：本地备份与恢复（纯本地，不含登录 Cookie / 缓存 / 下载记录 —— 那些是设备相关的）。
///
/// 导出：收藏、最近播放、播放进度、设置（播放偏好 / 启用的源 / 主页源 / 主题）。
/// 导入：**合并不覆盖** ——
///   · 收藏按 bookKey 取并集，本机已有保留；
///   · 最近播放按 (sourceId,bookUrl,trackId) 取并集，同条取 playedAt 较新；
///   · 进度按 BookKey 取并集，同书取 updatedAt 较新，不删本机条目；
///   · 设置逐项「本机仍是默认值才采用备份」，用户改过的值一律保留。
enum BackupManager {

    static let schemaVersion = 1

    // MARK: - 文件结构

    struct Payload: Codable {
        var schemaVersion: Int
        var exportedAt: Date
        var appVersion: String
        var favorites: [LocalStore.Favorite]
        var recents: [LocalStore.Recent]
        var progress: [String: LocalStore.Progress]
        var settings: Settings
        /// 「不感兴趣」的专辑（O3）。**可选字段**：旧备份没有它也能解（nil），
        /// 新备份给旧版 App 读也只是被忽略 —— 所以 schemaVersion 不用动。
        var dislikes: [Int64]? = nil
    }

    struct Settings: Codable {
        var playPrefs: LocalStore.PlayPrefs
        var enabledSources: [String]
        var homeSourceId: String
        var theme: String
    }

    struct Counts {
        let favorites: Int
        let recents: Int
        let progress: Int
        var dislikes: Int = 0
        var isEmpty: Bool { favorites == 0 && recents == 0 && progress == 0 && dislikes == 0 }
    }

    struct MergeSummary {
        let favoriteAdded: Int
        let favoriteSkipped: Int
        let recentAdded: Int
        let recentUpdated: Int
        let progressAdded: Int
        let progressUpdated: Int
        let settingsApplied: Bool
        var dislikeAdded: Int = 0
    }

    enum BackupError: LocalizedError {
        case unreadableFile
        case invalidJSON
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .unreadableFile: return "无法读取这个文件，请重新选择备份文件。"
            case .invalidJSON: return "这个文件不是有效的听书备份（JSON 解析失败）。"
            case .unsupportedVersion(let v):
                return "备份格式版本 v\(v) 不受支持（当前支持 v\(schemaVersion)）。请升级 App 或换一个备份。"
            }
        }
    }

    // MARK: - 导出

    static func makePayload() -> Payload {
        Payload(
            schemaVersion: schemaVersion,
            exportedAt: Date(),
            appVersion: appVersionText,
            favorites: LocalStore.loadFavorites(),
            recents: LocalStore.loadRecent(),
            progress: LocalStore.loadProgress(),
            settings: Settings(
                playPrefs: LocalStore.loadPlayPrefs(),
                enabledSources: Array(SourceSettings.enabled).sorted(),
                homeSourceId: SourceSettings.homeSourceId,
                theme: ThemeStore.shared.theme.rawValue
            ),
            // 成员初始化器的参数顺序必须与属性声明一致（settings 在 dislikes 之前）。
            dislikes: Array(LocalStore.loadDislikedAlbums()).sorted()
        )
    }

    static func encode(_ payload: Payload) throws -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(payload)
    }

    static func decode(_ data: Data) throws -> Payload {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let p: Payload
        do { p = try dec.decode(Payload.self, from: data) }
        catch { throw BackupError.invalidJSON }
        guard p.schemaVersion == schemaVersion else {
            throw BackupError.unsupportedVersion(p.schemaVersion)
        }
        return p
    }

    static func counts(of p: Payload) -> Counts {
        Counts(favorites: p.favorites.count, recents: p.recents.count,
               progress: p.progress.count, dislikes: p.dislikes?.count ?? 0)
    }

    static func suggestedFilename(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        return "我的听书备份-" + f.string(from: date) + ".json"
    }

    // MARK: - 自动快照（「永久记忆」v1）

    /// 后台自动写一份快照到 Application Support/AutoBackup/，保留最近 7 份。
    ///
    /// 为什么是本地快照而不是 iCloud 同步：
    /// · 这个 App 走的是未签名 IPA（ESign 自签），没有 iCloud 容器 entitlement，
    ///   CloudKit / ubiquity container 在真实安装里拿不到 —— 写了也只会静默失败。
    /// · 本地快照解决的是最痛的那件事：**误删/重装/换机前，记忆还在**，能一键导出或就地恢复。
    /// · 真要跨设备自动同步，需要先有签名与 entitlement（见 docs 里的取舍记录），不是代码能绕过的。
    static let autoDirName = "AutoBackup"
    /// 保留份数（最新 N 份）
    static let autoKeepCount = 7
    /// 两次自动快照的最小间隔：前台频繁进出后台不该每次都写盘
    static let autoMinInterval: TimeInterval = 10 * 60

    struct Snapshot {
        let url: URL
        let date: Date
        let bytes: Int
    }

    static var autoDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent(autoDirName, isDirectory: true)
    }

    /// 写一份自动快照。返回 nil = 这次没必要写（太频繁 / 数据为空 / 写盘失败）。
    /// `force: true` 忽略间隔限制（设置页的「立即备份一份」用它）。
    @discardableResult
    static func autoSnapshot(force: Bool = false) -> Snapshot? {
        let payload = makePayload()
        // 空数据不值得占位置：一个刚装好的 App 进后台不该产生 7 个空文件
        let c = counts(of: payload)
        guard !c.isEmpty else { return nil }
        let dir = autoDir
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            CrashLog.write("BACKUP", "auto mkdir failed \(error.localizedDescription.prefix(60))")
            return nil
        }
        // 间隔检查放在「已有快照」的前提下：第一份永远立刻写
        if !force, let newest = snapshots().first,
           Date().timeIntervalSince(newest.date) < autoMinInterval {
            return nil
        }
        do {
            let data = try encode(payload)
            let now = Date()
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd-HHmmss"
            let url = dir.appendingPathComponent("auto-" + f.string(from: now) + ".json")
            try data.write(to: url, options: .atomic)
            trimAutoSnapshots()
            let snap = Snapshot(url: url, date: now, bytes: data.count)
            CrashLog.write("BACKUP", "auto snapshot bytes=\(data.count) fav=\(c.favorites) prog=\(c.progress)")
            return snap
        } catch {
            CrashLog.write("BACKUP", "auto write failed \(error.localizedDescription.prefix(60))")
            return nil
        }
    }

    /// 现有自动快照，按时间从新到旧
    static func snapshots() -> [Snapshot] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: autoDir.path) else { return [] }
        return names
            .filter { $0.hasPrefix("auto-") && $0.hasSuffix(".json") }
            .compactMap { name -> Snapshot? in
                let url = autoDir.appendingPathComponent(name)
                let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let date = values?.contentModificationDate else { return nil }
                return Snapshot(url: url, date: date, bytes: values?.fileSize ?? 0)
            }
            .sorted { $0.date > $1.date }
    }

    /// 恢复最近一份自动快照（合并语义与手动导入完全一致：只补不覆盖）
    static func restoreLatestSnapshot() -> MergeSummary? {
        guard let latest = snapshots().first,
              let data = try? Data(contentsOf: latest.url),
              let payload = try? decode(data) else { return nil }
        CrashLog.write("BACKUP", "restore auto snapshot \(latest.url.lastPathComponent)")
        return merge(payload)
    }

    private static func trimAutoSnapshots() {
        let all = snapshots()
        guard all.count > autoKeepCount else { return }
        for old in all.dropFirst(autoKeepCount) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// 进后台时调用一次：不阻塞、失败只记日志（不能让备份拖住主线程）
    static func installAutoSnapshotObserver() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            _ = autoSnapshot()
        }
    }

    // MARK: - 导入合并

    static func merge(_ p: Payload) -> MergeSummary {
        let fav = LocalStore.mergeFavorites(p.favorites)
        let rec = LocalStore.mergeRecent(p.recents)
        let prog = LocalStore.mergeProgress(p.progress)
        let settingsApplied = mergeSettings(p.settings)
        // 不感兴趣：并集（只加不删）。它影响推荐，丢一份就等于忘记用户的否定。
        var dislikeAdded = 0
        if let list = p.dislikes {
            let before = LocalStore.loadDislikedAlbums()
            for id in list where !before.contains(id) {
                LocalStore.addDislikedAlbum(id)
                dislikeAdded += 1
            }
        }
        return MergeSummary(favoriteAdded: fav.added, favoriteSkipped: fav.skipped,
                            recentAdded: rec.added, recentUpdated: rec.updated,
                            progressAdded: prog.added, progressUpdated: prog.updated,
                            settingsApplied: settingsApplied, dislikeAdded: dislikeAdded)
    }

    /// 设置合并：本机仍是默认值 / 从未存过的项才采用备份；用户改过的值不覆盖。
    private static func mergeSettings(_ s: Settings) -> Bool {
        var changed = false
        var local = LocalStore.loadPlayPrefs()
        let d = LocalStore.PlayPrefs()

        if local.seekSeconds == d.seekSeconds, s.playPrefs.seekSeconds != d.seekSeconds {
            local.seekSeconds = s.playPrefs.seekSeconds; changed = true
        }
        if local.resumeRewindSeconds == d.resumeRewindSeconds,
           s.playPrefs.resumeRewindSeconds != d.resumeRewindSeconds {
            local.resumeRewindSeconds = s.playPrefs.resumeRewindSeconds; changed = true
        }
        if local.autoPlayOnOpen == d.autoPlayOnOpen, s.playPrefs.autoPlayOnOpen != d.autoPlayOnOpen {
            local.autoPlayOnOpen = s.playPrefs.autoPlayOnOpen; changed = true
        }
        if local.skipSilence == d.skipSilence, s.playPrefs.skipSilence != d.skipSilence {
            local.skipSilence = s.playPrefs.skipSilence; changed = true
        }
        if local.ignoreAudioFocus == d.ignoreAudioFocus,
           s.playPrefs.ignoreAudioFocus != d.ignoreAudioFocus {
            local.ignoreAudioFocus = s.playPrefs.ignoreAudioFocus; changed = true
        }
        if local.defaultSpeed == d.defaultSpeed, s.playPrefs.defaultSpeed != d.defaultSpeed {
            local.defaultSpeed = s.playPrefs.defaultSpeed; changed = true
        }
        if local.useGlobalSpeed == d.useGlobalSpeed,
           s.playPrefs.useGlobalSpeed != d.useGlobalSpeed {
            local.useGlobalSpeed = s.playPrefs.useGlobalSpeed; changed = true
        }
        if local.defaultSkipIntroSec == d.defaultSkipIntroSec,
           s.playPrefs.defaultSkipIntroSec != d.defaultSkipIntroSec {
            local.defaultSkipIntroSec = s.playPrefs.defaultSkipIntroSec; changed = true
        }
        if local.defaultSkipOutroSec == d.defaultSkipOutroSec,
           s.playPrefs.defaultSkipOutroSec != d.defaultSkipOutroSec {
            local.defaultSkipOutroSec = s.playPrefs.defaultSkipOutroSec; changed = true
        }
        if local.useGlobalSkip == d.useGlobalSkip, s.playPrefs.useGlobalSkip != d.useGlobalSkip {
            local.useGlobalSkip = s.playPrefs.useGlobalSkip; changed = true
        }
        if local.useGlobalVolume == d.useGlobalVolume,
           s.playPrefs.useGlobalVolume != d.useGlobalVolume {
            local.useGlobalVolume = s.playPrefs.useGlobalVolume; changed = true
        }
        if local.volumeGainDb == d.volumeGainDb, s.playPrefs.volumeGainDb != d.volumeGainDb {
            local.volumeGainDb = s.playPrefs.volumeGainDb; changed = true
        }
        if local.sleepAutoEnable == d.sleepAutoEnable,
           s.playPrefs.sleepAutoEnable != d.sleepAutoEnable {
            local.sleepAutoEnable = s.playPrefs.sleepAutoEnable; changed = true
        }
        if local.sleepLastMinutes == d.sleepLastMinutes,
           s.playPrefs.sleepLastMinutes != d.sleepLastMinutes {
            local.sleepLastMinutes = s.playPrefs.sleepLastMinutes; changed = true
        }
        if local.sleepLastChapters == d.sleepLastChapters,
           s.playPrefs.sleepLastChapters != d.sleepLastChapters {
            local.sleepLastChapters = s.playPrefs.sleepLastChapters; changed = true
        }
        if changed { LocalStore.savePlayPrefs(local) }

        // 源：只在「从未存过选择」时恢复（空串 = 没存过；noneSentinel = 用户明确全关）
        let rawEnabled = UserDefaults.standard.string(forKey: SourceSettings.enabledKey) ?? ""
        if rawEnabled.isEmpty, !s.enabledSources.isEmpty {
            SourceSettings.setEnabled(Set(s.enabledSources))
            changed = true
        }
        let rawHome = UserDefaults.standard.string(forKey: SourceSettings.homeKey) ?? ""
        if rawHome.isEmpty, !s.homeSourceId.isEmpty {
            SourceSettings.setHome(s.homeSourceId)
            changed = true
        }

        // 主题：AppTheme 的存储键是 ThemeStore 私有常量，这里用同一个 UserDefaults 键名，
        // 只在从未设置过时恢复（用户选过石墨黑也保留本机）。
        if UserDefaults.standard.string(forKey: "appThemeKey") == nil,
           AppTheme(rawValue: s.theme) != nil {
            ThemeStore.shared.key_ = s.theme
            changed = true
        }
        return changed
    }

    private static var appVersionText: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return short + " (" + build + ")"
    }
}
