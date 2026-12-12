import Foundation
import UIKit

/// B3：本地备份与恢复（纯本地，不含登录 Cookie / 缓存 / 下载记录 —— 那些是设备相关的）。
///
/// 导出：收藏、最近播放、播放进度、设置（播放偏好 / 启用的源 / 主页源 / 主题）、
///       不感兴趣、书签（含备注）、关注的主播、推荐题材偏好、每本书的播放配置、收听时长统计。
/// 导入：**合并不覆盖** ——
///   · 收藏按 bookKey 取并集，本机已有保留；
///   · 最近播放按 (sourceId,bookUrl,trackId) 取并集，同条取 playedAt 较新；
///   · 进度按 BookKey 取并集，同书取 updatedAt 较新，不删本机条目；
///   · 设置逐项「本机仍是默认值才采用备份」，用户改过的值一律保留；
///   · 书签按 id 取并集、关注按 uid 取并集，本机已有保留；
///   · 推荐偏好只在本机从没选过时才采用；
///   · 每本书的播放配置同 key 取 updatedAt 较新；
///   · 收听时长按天取并集、同一天取较大值。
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
        /// 书签（含备注）。下面 5 项与 dislikes 同理：全部可选、缺键即 nil，schemaVersion 仍是 1。
        var bookmarks: [LocalStore.Bookmark]? = nil
        /// 关注的主播
        var followedAnchors: [LocalStore.FollowedAnchor]? = nil
        /// 推荐题材偏好（RecommendPrefs 已选标签，按目录顺序）
        var recommendPrefs: [String]? = nil
        /// 每本书独立的倍速 / 片头片尾 / 播放模式（key = BookKey.id）
        var albumPlaybacks: [String: LocalStore.AlbumPlayback]? = nil
        /// 收听时长统计
        var listeningStats: LocalStore.ListeningStats? = nil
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
        var bookmarks: Int = 0
        var followedAnchors: Int = 0
        var recommendPrefs: Int = 0
        var albumPlaybacks: Int = 0
        /// 收听统计也算「有内容」：只有统计的新用户也该有一份快照（否则换机后时长清零）
        var listeningStats: Int = 0
        var isEmpty: Bool {
            favorites == 0 && recents == 0 && progress == 0 && dislikes == 0
                && bookmarks == 0 && followedAnchors == 0 && recommendPrefs == 0
                && albumPlaybacks == 0 && listeningStats == 0
        }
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
        var bookmarkAdded: Int = 0
        var bookmarkSkipped: Int = 0
        var followedAnchorAdded: Int = 0
        var followedAnchorSkipped: Int = 0
        var recommendPrefsApplied: Bool = false
        var albumPlaybackAdded: Int = 0
        var albumPlaybackUpdated: Int = 0
        var listeningStatsMerged: Bool = false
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
                // 主题直接读 UserDefaults：ThemeStore.shared 是无锁 ObservableObject，
                // 而 makePayload 跑在 autoQueue 后台线程，跨线程读它的 @Published 属于数据竞争。
                // 键名与 mergeSettings / ThemeStore 用的是同一个；没存过就按 ThemeStore 的默认（石墨黑）。
                theme: UserDefaults.standard.string(forKey: "appThemeKey") ?? AppTheme.graphite.rawValue
            ),
            // 成员初始化器的参数顺序必须与属性声明一致（settings 在 dislikes 之前）。
            dislikes: Array(LocalStore.loadDislikedAlbums()).sorted(),
            bookmarks: LocalStore.loadBookmarks(),
            followedAnchors: LocalStore.loadFollowedAnchors(),
            recommendPrefs: RecommendPrefs.orderedSelected,
            albumPlaybacks: LocalStore.loadAlbumPlaybacks(),
            listeningStats: LocalStore.loadListeningStats()
        )
    }

    /// `pretty: false` 给自动快照用：那份文件没人读，省掉缩进换行（体积小一截、编码也快一点）。
    static func encode(_ payload: Payload, pretty: Bool = true) throws -> Data {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = pretty
            ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            : [.sortedKeys, .withoutEscapingSlashes]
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
               progress: p.progress.count, dislikes: p.dislikes?.count ?? 0,
               bookmarks: p.bookmarks?.count ?? 0,
               followedAnchors: p.followedAnchors?.count ?? 0,
               recommendPrefs: p.recommendPrefs?.count ?? 0,
               albumPlaybacks: p.albumPlaybacks?.count ?? 0,
               listeningStats: (p.listeningStats?.totalMs ?? 0) > 0 ? 1 : 0)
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
    /// 自动快照的串行后台队列：解码多份 UserDefaults、遍历目录、写盘、清理旧快照都不占主线程。
    /// 串行保证两次快照不会同时写同一个目录。
    private static let autoQueue = DispatchQueue(label: "com.dsh.tingshu.backup", qos: .utility)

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
            let data = try encode(payload, pretty: false)
            let now = Date()
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd-HHmmss"
            let url = dir.appendingPathComponent("auto-" + f.string(from: now) + ".json")
            try data.write(to: url, options: .atomic)
            // 【包 D 2026-12-11】改调同步清理：所有调用点（进后台的自动快照、autoSnapshotAsync）
            // 都已经在 autoQueue 上，同步清理不会卡主线程，也不会和下一次快照抢目录。
            // 以前这里丢异步清理、autoSnapshotAsync 又同步清理一次 —— 同一次备份跑了两遍。
            trimAutoSnapshotsNow()
            let snap = Snapshot(url: url, date: now, bytes: data.count)
            CrashLog.write("BACKUP", "auto snapshot bytes=\(data.count) fav=\(c.favorites) prog=\(c.progress)")
            return snap
        } catch {
            CrashLog.write("BACKUP", "auto write failed \(error.localizedDescription.prefix(60))")
            return nil
        }
    }

    /// 手动「立即备份一份」的异步入口：写快照 + 同步清理整条链都在 autoQueue 上串行，
    /// 既不占主线程，也不会和进后台的自动快照抢同一个目录。
    /// 清理在 `autoSnapshot` 里同步做完了（见 :229），调用方 await 回来时清单已经是清理后的。
    ///
    /// 【包 D 2026-12-11】返回写成功的那份快照的 URL；`autoSnapshot` 返回 nil
    /// （数据为空 / 间隔内 / 写盘失败）时给 nil —— 调用方据此提示失败，不再一律报「已保存」。
    @discardableResult
    static func autoSnapshotAsync(force: Bool = false) async -> URL? {
        await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            autoQueue.async {
                cont.resume(returning: autoSnapshot(force: force)?.url)
            }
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
    ///
    /// 【包 D 2026-12-11】改成 async 并在 autoQueue 上跑：读盘 + 解码 + 合并整条链
    /// （多份 UserDefaults JSON 的解码与写回）以前全在主线程同步做，点一下卡一下。
    /// 合并末尾的两个通知（`.tagDislikesChanged` / `.favCoversUpdated`）统一回主线程发。
    static func restoreLatestSnapshot() async -> MergeSummary? {
        await withCheckedContinuation { (cont: CheckedContinuation<MergeSummary?, Never>) in
            autoQueue.async {
                guard let latest = snapshots().first,
                      let data = try? Data(contentsOf: latest.url),
                      let payload = try? decode(data) else {
                    cont.resume(returning: nil)
                    return
                }
                CrashLog.write("BACKUP", "restore auto snapshot \(latest.url.lastPathComponent)")
                cont.resume(returning: merge(payload))
            }
        }
    }

    /// 清理超出保留份数的旧快照。**同步**执行：调用点全在 autoQueue 上
    /// （`autoSnapshot` 的两个入口），不会卡主线程，也不会和下一次快照抢目录。
    private static func trimAutoSnapshotsNow() {
        let all = snapshots()
        guard all.count > autoKeepCount else { return }
        for old in all.dropFirst(autoKeepCount) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// beginBackgroundTask 句柄的小盒子。
    /// 过期回调（主线程）与 autoQueue 的收尾块（后台线程）都会来 end 它：
    /// NSLock 保证只 end 一次（重复 end 会被系统当成异常耗电），并且 end 一律回主线程执行。
    private final class BgTaskBox {
        private let lock = NSLock()
        private var task: UIBackgroundTaskIdentifier = .invalid

        /// 必须在主线程调（后台任务申请走 UIApplication）。
        func begin() {
            let id = UIApplication.shared.beginBackgroundTask(withName: "tingshu-auto-backup") { [self] in
                endOnce()
            }
            lock.lock()
            task = id
            lock.unlock()
        }

        /// 幂等：第一次调用拿走句柄并 end，之后的调用什么都不做。
        func endOnce() {
            lock.lock()
            let id = task
            task = .invalid
            lock.unlock()
            guard id != .invalid else { return }
            if Thread.isMainThread {
                UIApplication.shared.endBackgroundTask(id)
            } else {
                DispatchQueue.main.async { UIApplication.shared.endBackgroundTask(id) }
            }
        }
    }

    /// 进后台时调用一次：只往后台队列丢一个任务，主线程立刻返回；失败只记日志。
    /// 【2026-12-11】加 `beginBackgroundTask`：进程退后台后几秒就会被挂起，
    /// 只丢队列不申请后台时间的话快照可能写了一半 —— 申请后系统会等这个任务结束再挂起。
    static func installAutoSnapshotObserver() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            let box = BgTaskBox()
            box.begin()
            autoQueue.async {
                // 进后台先同步刷进度：Player 的 saveProgress(force:) 现在只保证进内存缓存，
                // 落盘在 LocalStore 的 IO 队列上 —— 这里排空它，趁后台任务还在一定落地。
                LocalStore.flushProgressSync()
                _ = autoSnapshot()
                box.endOnce()
            }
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
        // 本次合并真正落盘的 dislike id：`.tagDislikesChanged` 的 payload（B21）
        var restoredDislikeIds: Set<Int64> = []
        if let list = p.dislikes {
            let before = LocalStore.loadDislikedAlbums()
            for id in list where id > 0 && !before.contains(id) {
                LocalStore.addDislikedAlbum(id)
                restoredDislikeIds.insert(id)
                dislikeAdded += 1
            }
        }
        // 书签（含备注）：按 id 取并集，本机已有保留（备注以本机为准）
        var bookmarkAdded = 0, bookmarkSkipped = 0
        if let list = p.bookmarks, !list.isEmpty {
            let r = LocalStore.mergeBookmarks(list)
            bookmarkAdded = r.added
            bookmarkSkipped = r.skipped
        }
        // 关注的主播：按 uid 取并集，本机已有保留
        var followedAnchorAdded = 0, followedAnchorSkipped = 0
        if let list = p.followedAnchors, !list.isEmpty {
            let r = LocalStore.mergeFollowedAnchors(list)
            followedAnchorAdded = r.added
            followedAnchorSkipped = r.skipped
        }
        // 推荐题材偏好：只在本机从没选过时才采用（与设置同一口径，用户选过的标签不被覆盖）。
        // save(_:) 写入时按现行目录归一化并通知首页重拉；归一化后为空就等于没采用。
        var recommendPrefsApplied = false
        if let tags = p.recommendPrefs, !tags.isEmpty, RecommendPrefs.selected.isEmpty {
            RecommendPrefs.save(Set(tags))
            recommendPrefsApplied = !RecommendPrefs.orderedSelected.isEmpty
        }
        // 每本书的倍速 / 片头片尾 / 播放模式：同 key 取 updatedAt 较新，本机没有的补上
        var albumPlaybackAdded = 0, albumPlaybackUpdated = 0
        if let map = p.albumPlaybacks, !map.isEmpty {
            let r = LocalStore.mergeAlbumPlaybacks(map)
            albumPlaybackAdded = r.added
            albumPlaybackUpdated = r.updated
        }
        // 收听时长：按天取并集、同一天取较大值
        var listeningStatsMerged = false
        if let stats = p.listeningStats {
            listeningStatsMerged = LocalStore.mergeListeningStats(stats)
        }
        // 【包 D 2026-12-11】合并动了「不感兴趣」与收藏：口味排序缓存必须置空（否则情绪区
        // 最长滞后 60 秒），两个通知也统一在这里发 —— 以前 merge 一个都不发，
        // 「恢复最近自动备份」之后首页的情绪区 / 收藏封面要等下一次 reload 才对得上。
        // 通知回主线程发：restoreLatestSnapshot 现在在 autoQueue 上跑 merge，
        // HomeView 的 onReceive 会改 @State，跨线程改状态是未定义行为；手动导入本来就在主线程，直接发。
        TagStore.invalidateMoodRank()
        // payload = 本次恢复真正落盘的 dislike id 集合（B21）；没有新增就给空集合，
        // 消费方只会 subtract 空集，不会把未落盘的本地隐藏项清掉。
        let dislikePayload = restoredDislikeIds
        if Thread.isMainThread {
            NotificationCenter.default.post(name: .tagDislikesChanged, object: dislikePayload)
            NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .tagDislikesChanged, object: dislikePayload)
                NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
            }
        }
        return MergeSummary(favoriteAdded: fav.added, favoriteSkipped: fav.skipped,
                            recentAdded: rec.added, recentUpdated: rec.updated,
                            progressAdded: prog.added, progressUpdated: prog.updated,
                            settingsApplied: settingsApplied, dislikeAdded: dislikeAdded,
                            bookmarkAdded: bookmarkAdded, bookmarkSkipped: bookmarkSkipped,
                            followedAnchorAdded: followedAnchorAdded,
                            followedAnchorSkipped: followedAnchorSkipped,
                            recommendPrefsApplied: recommendPrefsApplied,
                            albumPlaybackAdded: albumPlaybackAdded,
                            albumPlaybackUpdated: albumPlaybackUpdated,
                            listeningStatsMerged: listeningStatsMerged)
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
            // 【包 D 2026-12-11】`restoreLatestSnapshot` 现在在 autoQueue 上跑 merge：
            // `key_` 是 @Published，只能回主线程写（手动导入本来就在主线程，直接写）。
            if Thread.isMainThread {
                ThemeStore.shared.key_ = s.theme
            } else {
                DispatchQueue.main.async { ThemeStore.shared.key_ = s.theme }
            }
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
