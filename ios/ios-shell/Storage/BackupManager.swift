import Foundation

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
        var isEmpty: Bool { favorites == 0 && recents == 0 && progress == 0 }
    }

    struct MergeSummary {
        let favoriteAdded: Int
        let favoriteSkipped: Int
        let recentAdded: Int
        let recentUpdated: Int
        let progressAdded: Int
        let progressUpdated: Int
        let settingsApplied: Bool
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
            )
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
        Counts(favorites: p.favorites.count, recents: p.recents.count, progress: p.progress.count)
    }

    static func suggestedFilename(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmm"
        return "我的听书备份-" + f.string(from: date) + ".json"
    }

    // MARK: - 导入合并

    static func merge(_ p: Payload) -> MergeSummary {
        let fav = LocalStore.mergeFavorites(p.favorites)
        let rec = LocalStore.mergeRecent(p.recents)
        let prog = LocalStore.mergeProgress(p.progress)
        let settingsApplied = mergeSettings(p.settings)
        return MergeSummary(favoriteAdded: fav.added, favoriteSkipped: fav.skipped,
                            recentAdded: rec.added, recentUpdated: rec.updated,
                            progressAdded: prog.added, progressUpdated: prog.updated,
                            settingsApplied: settingsApplied)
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
