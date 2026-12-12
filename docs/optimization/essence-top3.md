# 三款 App 精髓 Top3：当前 iOS 完全没有且可落地的功能

> 任务：看板 task-87（lead 消息称 task-88；当前 team_task_list 无 task-88，task-87 为同名“三款App精髓深挖 Top3”任务）。
> 输入：feiniao-gap.md、moyu-gap.md、wuyu-gap.md、当前 shared/ 与 ios/ios-shell/ 源码。
> 输出：只写 docs/optimization/essence-top3.md；不修改仓库代码，代码片段均为实施建议。
> 选定三项：听书统计、搜索历史、收藏/历史/进度/设置备份导出。

## 0. 结论与边界

| 功能 | 当前 iOS 状态（源码证据） | 三款 App 对应精髓 | 实现成本 | 建议优先级 |
|---|---|---|---|---:|
| 听书统计 | 完全没有。LocalStore 只有 progress/favorites/recent/albumPlayback/playPrefs；MineView 无统计卡；Player 只写播放进度 | 飞鸟 KeyVo 的 stscTimeJinRi/stscTimeJinZong、唔语“累计听书 187/188 小时”、摸鱼 usage-log 产品思路 | 1.5–2 天 | P1，第一优先 |
| 搜索历史 | 完全没有。LocalStore 无 searchHistory key；ShelfView 只有 keyword 和 MultiSourceSearch，无历史 chips | 飞鸟 SouSuoVo 搜索快照；唔语本地搜索历史；摸鱼搜索入口 | 0.5–1 天 | P1，第二优先 |
| 备份导出 | 完全没有。LocalStore.clearAll 只清 progress/favorites/recent；无 export/import、无分享入口 | 飞鸟 KeyVo/FileVo/ZhuanJiVo 全量状态；唔语书架批量管理；用户换机/重装刚需 | 1.5–2 天 | P1，第三优先 |

三条都不需要改播放器主链路、不需要服务端、不需要新权限；全部落在现有 LocalStore + 现有 SwiftUI 页面 + 现有 Player 钩子。

## 1. 功能一：听书统计（Listening Stats）

### 1.1 为什么是当前完全没有

- ios/ios-shell/Storage/LocalStore.swift 的 key 只有 progressKey / favoriteKey / recentKey / albumPlaybackKey / playPrefsKey（见文件第 89–92、457、567 行附近），没有 listeningStatsKey。
- ios/ios-shell/Engine/Actual/Player.swift 的 saveProgress(force:)（第 2503 行）只写 LocalStore.Progress；没有累计时长写入。
- ios/ios-shell/Views/MineView.swift 的「内容与服务」「偏好」「支持」三个 Section（第 45–99 行）没有统计入口。
- 飞鸟 KeyVo 有 stscTimeJinRi / stscTimeZong；唔语账号页有累计听书小时；这些只能作为字段/交互参考，数据必须由 iOS 自己按真实播放秒数累计。

### 1.2 精确落点

#### A. LocalStore.swift：新增数据结构和 API

插入位置：在 struct PlayPrefs 之前（约第 491 行）新增 ListeningStats；在 playPrefsKey 附近新增 listeningStatsKey；在 savePlayPrefs 之后新增读写函数。

    struct ListeningStats: Codable, Equatable {
        var totalMs: Int64 = 0
        var dailyMs: [String: Int64] = [:]   // key = yyyy-MM-dd（本地时区）
        var lastPlayedAt: Date? = nil
        var version: Int = 1

        var todayMs: Int64 {
            let key = LocalStore.dayKey(for: Date())
            return dailyMs[key] ?? 0
        }
    }

    private static let listeningStatsKey = "dsh.tingshu.listeningStats"

    static func dayKey(for date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    static func loadListeningStats() -> ListeningStats {
        guard let data = UserDefaults.standard.data(forKey: listeningStatsKey),
              let s = try? decoder.decode(ListeningStats.self, from: data) else {
            return ListeningStats()
        }
        return s
    }

    /// seconds 必须来自播放器真实前进的时间，调用方按 tick 上限 2 秒钳制
    static func addListeningTime(seconds: Double, at date: Date = Date()) {
        let delta = Int64(max(0, min(2.0, seconds)) * 1000)
        guard delta > 0 else { return }
        var s = loadListeningStats()
        s.totalMs += delta
        let key = dayKey(for: date)
        s.dailyMs[key, default: 0] += delta
        s.lastPlayedAt = date
        if let data = try? encoder.encode(s) {
            UserDefaults.standard.set(data, forKey: listeningStatsKey)
        }
    }

    /// 最近 7 天柱状图数据；缺失日期补 0，返回从旧到新
    static func last7Days(_ stats: ListeningStats, now: Date = Date()) -> [(day: String, ms: Int64)] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return (0..<7).reversed().map { offset in
            let d = cal.date(byAdding: .day, value: -offset, to: now) ?? now
            let key = dayKey(for: d)
            return (key, stats.dailyMs[key] ?? 0)
        }
    }

#### B. Player.swift：在 1 秒时间观察器里记账

插入属性：在 Player 的 @Published state 附近（约第 384 行）新增

    private var lastStatsPositionSec: Double?
    private var lastStatsWallClock: Date?

插入函数：在 saveProgress(force:) 之前（约第 2503 行）新增

    private func recordListeningTick(at seconds: Double) {
        guard state == .playing, queue.rate > 0 else {
            lastStatsPositionSec = nil
            lastStatsWallClock = nil
            return
        }
        let now = Date()
        defer {
            lastStatsPositionSec = seconds
            lastStatsWallClock = now
        }
        guard let lastPos = lastStatsPositionSec,
              let lastAt = lastStatsWallClock else { return }
        let wall = now.timeIntervalSince(lastAt)
        let media = seconds - lastPos
        // wall 太长说明 App 被挂起/时间观察器漏 tick；本次不记，避免一次补几小时
        guard wall >= 0, wall <= 3.0, media > 0 else { return }
        LocalStore.addListeningTime(seconds: min(2.0, media), at: now)
    }

调用点：在 installItemTimeObserver()（第 2447 行）的 itemObserver 回调里，紧跟现有 saveProgress(force: false) 之前或之后调用：

    self.recordListeningTick(at: t.seconds)
    self.saveProgress(force: false)

重置点：在 pause()（第 2320 行）、stop()（第 2367 行）、handleItemDidEnd()（第 1725 行）和切集/失败 resetPipeline() 中把 lastStatsPositionSec / lastStatsWallClock 置 nil；避免暂停后恢复把暂停时长算进统计。

#### C. MineView.swift：入口 + 统计页

在 MineView 的 @State 区（约第 12 行）新增

    @State private var listeningStats = LocalStore.loadListeningStats()

在「内容与服务」Section 之前（约第 45 行）新增

    Section("听书统计") {
        NavigationLink {
            ListeningStatsPage()
        } label: {
            HStack {
                Label("听书统计", systemImage: "chart.bar.xaxis")
                Spacer()
                Text(LocalStore.humanDuration(listeningStats.todayMs))
                    .foregroundStyle(.secondary).font(.caption)
            }
        }
    }

在 onAppear（约第 102 行）内补 listeningStats = LocalStore.loadListeningStats()。

在 MineView.swift 底部（ShareSheet 之后，约第 580 行）新增

    struct ListeningStatsPage: View {
        @State private var stats = LocalStore.loadListeningStats()

        var body: some View {
            List {
                Section("累计") {
                    LabeledContent("总听书时长", value: LocalStore.humanDuration(stats.totalMs))
                    LabeledContent("今日已听", value: LocalStore.humanDuration(stats.todayMs))
                    LabeledContent("有记录天数", value: String(stats.dailyMs.count) + " 天")
                }
                Section("最近 7 天") {
                    ForEach(LocalStore.last7Days(stats), id: \.day) { row in
                        HStack {
                            Text(row.day).font(.caption.monospaced())
                            Spacer()
                            Text(LocalStore.humanDuration(row.ms)).font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("听书统计")
            .onAppear { stats = LocalStore.loadListeningStats() }
        }
    }

在 LocalStore 增加格式化函数：

    static func humanDuration(_ ms: Int64) -> String {
        let totalMin = ms / 60_000
        let h = totalMin / 60
        let m = totalMin % 60
        return h > 0 ? String(h) + " 小时 " + String(m) + " 分钟" : String(m) + " 分钟"
    }

### 1.3 统计口径（必须写死）

- 只统计播放器 state == .playing 且 queue.rate > 0 的 tick；暂停、缓冲、解析地址、错误态都不计。
- 单次 tick 最多 2 秒，wall clock 超过 3 秒不补记；防止 App 挂起后把几小时算进去。
- 按本地时区 yyyy-MM-dd 分日；跨零点自然拆分（每个 tick 用当时日期）。
- 不统计“打开播放页但没播”的时间；不统计倍速折算（3 倍速听 60 秒仍记 60 秒，和飞鸟/唔语“陪伴时长”口径一致）。
- 统计只存 UserDefaults，不做网络写入、不做账号同步。

## 2. 功能二：搜索历史（Search History）

### 2.1 为什么是当前完全没有

- ShelfView.swift 只有 @State private var keyword（第 7 行）、.searchable（第 46 行）、submitSearch()（第 382 行）和 beginSearch()（第 389 行）。
- LocalStore.swift 没有 searchHistory key；ShelfView 搜索结果页只有「输入关键词开始搜索」占位，无历史词。
- 飞鸟 SouSuoVo 保存最近搜索快照；唔语有本地搜索历史；这是低风险纯本地功能，不依赖任何源接口。

### 2.2 精确落点

#### A. LocalStore.swift：历史读写

插入位置：在 recentKey 附近（约第 91 行）新增 key；在 clearRecent（约第 372 行）之后新增函数。

    private static let searchHistoryKey = "dsh.tingshu.searchHistory"
    private static let maxSearchHistory = 20

    static func loadSearchHistory() -> [String] {
        guard let data = UserDefaults.standard.data(forKey: searchHistoryKey),
              let list = try? decoder.decode([String].self, from: data) else { return [] }
        return list
    }

    static func recordSearch(_ raw: String) {
        let kw = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        var list = loadSearchHistory()
        list.removeAll { $0.caseInsensitiveCompare(kw) == .orderedSame }
        list.insert(kw, at: 0)
        if list.count > maxSearchHistory { list = Array(list.prefix(maxSearchHistory)) }
        persist(list, searchHistoryKey)
    }

    static func removeSearchHistory(_ keyword: String) {
        var list = loadSearchHistory()
        list.removeAll { $0.caseInsensitiveCompare(keyword) == .orderedSame }
        persist(list, searchHistoryKey)
    }

    static func clearSearchHistory() {
        UserDefaults.standard.removeObject(forKey: searchHistoryKey)
    }

#### B. ShelfView.swift：状态 + chips + 提交钩子

状态：在 keyword 旁边（第 7 行）新增

    @State private var searchHistory: [String] = []

读取：在 shelfBody 的 onAppear（第 48–53 行）内补

    searchHistory = LocalStore.loadSearchHistory()

显示：把 searchContent(width:)（第 120 行）的 !search.hasSearched 分支改成

    } else if !search.hasSearched {
        VStack(alignment: .leading, spacing: 12) {
            if !searchHistory.isEmpty {
                searchHistoryBar
            }
            placeholder(icon: "books.vertical",
                        title: "输入关键词开始搜索",
                        detail: "所有启用的书源会同时搜索，结果按来源分组")
        }
    }

新增视图函数（放在 searchContent 后面）：

    private var searchHistoryBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("最近搜索").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("清空") {
                    LocalStore.clearSearchHistory()
                    searchHistory = []
                }.font(.caption)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(searchHistory, id: \.self) { word in
                        Button {
                            keyword = word
                            beginSearch()
                        } label: {
                            Text(word)
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.thinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("删除", role: .destructive) {
                                LocalStore.removeSearchHistory(word)
                                searchHistory = LocalStore.loadSearchHistory()
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal)
    }

提交钩子：把 submitSearch() / beginSearch()（第 382–394 行）改成

    private func submitSearch() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        keyword = kw
        beginSearch()
    }

    private func beginSearch() {
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !kw.isEmpty else { return }
        keyword = kw
        LocalStore.recordSearch(kw)
        searchHistory = LocalStore.loadSearchHistory()
        sourceFilter = nil
        expandedGroups.removeAll()
        search.search(kw)
    }

切换收藏/最近页签时不需要清空历史；搜索历史是全局本地数据，只有用户点清空或删除时变化。

## 3. 功能三：收藏/历史/进度/设置备份导出

### 3.1 为什么是当前完全没有

- LocalStore.swift 只有 loadFavorites/toggleFavorite、loadRecent/pushRecent、saveProgress/loadProgress、loadPlayPrefs/savePlayPrefs、loadAlbumPlaybacks；没有 export/import。
- SettingsView.swift 第 111–122 行只有「缓存」清除，没有备份/恢复；MineView.swift 第 45–61 行只有书源/缓存入口；Info.plist 第 70 行 UIFileSharingEnabled 为 false。
- 飞鸟 KeyVo/FileVo/ZhuanJiVo 可整体归档；唔语书架/进度可本地保存；iOS 用户换机/重装时当前收藏、最近、进度会一起丢。备份只导出用户本地数据，不导出 Cookie、token、音频文件。

### 3.2 精确落点

#### A. LocalStore.swift：BackupPayload + export/import

插入位置：在 PlayPrefs 结构之后（约第 556 行）新增；读写函数放在 savePlayPrefs 之后（约第 591 行）。

    struct BackupPayload: Codable {
        var schemaVersion: Int = 1
        var exportedAt: Date = Date()
        var progress: [String: Progress] = [:]
        var favorites: [Favorite] = []
        var recent: [Recent] = []
        var albumPlaybacks: [String: AlbumPlayback] = [:]
        var playPrefs: PlayPrefs = PlayPrefs()
        var searchHistory: [String] = []
        var listeningStats: ListeningStats = ListeningStats()
    }

    struct BackupImportSummary {
        var favoritesAdded = 0
        var recentMerged = 0
        var progressUpdated = 0
        var settingsReplaced = false
    }

    static func exportBackupData() throws -> Data {
        let payload = BackupPayload(
            progress: loadProgress(),
            favorites: loadFavorites(),
            recent: loadRecent(),
            albumPlaybacks: loadAlbumPlaybacks(),
            playPrefs: loadPlayPrefs(),
            searchHistory: loadSearchHistory(),
            listeningStats: loadListeningStats()
        )
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(payload)
    }

    static func importBackupData(_ data: Data, replaceSettings: Bool = false) throws -> BackupImportSummary {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let incoming = try d.decode(BackupPayload.self, from: data)
        guard incoming.schemaVersion <= 1 else {
            throw NSError(domain: "TingshuBackup", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "备份版本过高"])
        }
        var summary = BackupImportSummary()

        // 收藏：按 BookKey 并集，已有记录不丢
        var fav = loadFavorites()
        let oldFavIds = Set(fav.map { $0.bookKey.id })
        for f in incoming.favorites where !oldFavIds.contains(f.bookKey.id) {
            fav.append(f)
            summary.favoritesAdded += 1
        }
        persist(fav, favoriteKey)

        // 进度：同一本书取 updatedAt 更新的
        var prog = loadProgress()
        for (k, p) in incoming.progress {
            if let old = prog[k], old.updatedAt >= p.updatedAt { continue }
            prog[k] = p
            summary.progressUpdated += 1
        }
        persist(prog, progressKey)

        // 最近：按 id 合并，按 playedAt 倒序，最多 20
        var recent = loadRecent()
        var byId = Dictionary(uniqueKeysWithValues: recent.map { ($0.id, $0) })
        for r in incoming.recent {
            if let old = byId[r.id], old.playedAt >= r.playedAt { continue }
            byId[r.id] = r
            summary.recentMerged += 1
        }
        recent = Array(byId.values.sorted { $0.playedAt > $1.playedAt }.prefix(maxRecent))
        persist(recent, recentKey)

        // 专辑播放偏好：按 key 取 updatedAt 更新
        var album = loadAlbumPlaybacks()
        for (k, v) in incoming.albumPlaybacks {
            if let old = album[k], old.updatedAt >= v.updatedAt { continue }
            album[k] = v
        }
        persist(album, albumPlaybackKey)

        // 搜索历史：并集、去重、截断 20
        var history = loadSearchHistory()
        for h in incoming.searchHistory where !history.contains(where: { $0.caseInsensitiveCompare(h) == .orderedSame }) {
            history.append(h)
        }
        persist(Array(history.prefix(maxSearchHistory)), searchHistoryKey)

        // 统计：按 day 取较大值，避免重复导入翻倍
        var stats = loadListeningStats()
        for (day, ms) in incoming.listeningStats.dailyMs {
            stats.dailyMs[day] = max(stats.dailyMs[day] ?? 0, ms)
        }
        stats.totalMs = max(stats.totalMs, incoming.listeningStats.totalMs)
        if let data = try? encoder.encode(stats) {
            UserDefaults.standard.set(data, forKey: listeningStatsKey)
        }

        // 播放设置默认保留本地；只有用户明确点“连设置一起恢复”才覆盖
        if replaceSettings {
            savePlayPrefs(incoming.playPrefs)
            summary.settingsReplaced = true
        }
        return summary
    }

#### B. MineView.swift：备份页 + 入口

入口：在 MineView 的「内容与服务」Section（第 45–61 行）加入

    NavigationLink {
        BackupPage()
    } label: {
        Label("备份与恢复", systemImage: "externaldrive.badge.icloud")
    }

页面：在 MineView.swift 底部（ShareSheet 之后）新增；复用现有 ShareSheet（第 572 行）和系统 fileImporter。文件顶部补 import UniformTypeIdentifiers（fileImporter 的 .json 需要 UTType）。

    struct BackupPage: View {
        @State private var exportURL: URL?
        @State private var showShare = false
        @State private var showImporter = false
        @State private var message = ""

        var body: some View {
            List {
                Section("导出") {
                    Button("导出备份文件") { exportBackup() }
                    Text("只包含收藏、最近播放、进度、播放设置、搜索历史和听书统计；不包含 Cookie、token、音频文件。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("恢复") {
                    Button("从文件恢复") { showImporter = true }
                    Text("合并导入：同一条目保留更新时间较新的记录，不会覆盖本地更新的进度。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !message.isEmpty {
                    Section { Text(message).font(.caption) }
                }
            }
            .navigationTitle("备份与恢复")
            .sheet(isPresented: $showShare) {
                if let url = exportURL { ShareSheet(items: [url]) }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let secured = url.startAccessingSecurityScopedResource()
                    defer { if secured { url.stopAccessingSecurityScopedResource() } }
                    let data = try Data(contentsOf: url)
                    let summary = try LocalStore.importBackupData(data)
                    message = "已导入：收藏 " + String(summary.favoritesAdded) + " 条，最近 " + String(summary.recentMerged) + " 条，进度 " + String(summary.progressUpdated) + " 条"
                } catch {
                    message = "导入失败：" + error.localizedDescription
                }
            }
        }

        private func exportBackup() {
            do {
                let data = try LocalStore.exportBackupData()
                let name = "tingshu-backup-" + ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-") + ".json"
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                try data.write(to: url, options: .atomic)
                exportURL = url
                showShare = true
            } catch {
                message = "导出失败：" + error.localizedDescription
            }
        }
    }

#### C. 兼容与安全

- BackupPayload 有 schemaVersion，未来字段只加默认值；旧备份缺字段用 decodeIfPresent/默认值，新增字段不会让旧文件失败。
- 不导出 CookieStore / Token / AudioCache 文件；恢复不会自动登录，不会覆盖 Keychain。
- 默认合并，不调用 LocalStore.clearAll；只有用户明确选择“连播放设置一起恢复”才覆盖 PlayPrefs。
- fileImporter 使用 security-scoped URL，读完立刻 stopAccessing；导出用 temporaryDirectory + ShareSheet，用户自选保存位置。
- Info.plist 的 UIFileSharingEnabled 保持 false；分享面板已足够导出，不给 Files 全目录访问。


## 4. 实施顺序与文件清单

### 4.1 第一批：搜索历史（0.5–1 天，最低风险）

1. LocalStore.swift：新增 searchHistoryKey、maxSearchHistory、loadSearchHistory/recordSearch/removeSearchHistory/clearSearchHistory。
2. ShelfView.swift：新增 searchHistory 状态、onAppear 读取、searchHistoryBar、submitSearch/beginSearch 记录。
3. 回归：空关键词不记录、重复词提前、超过 20 条截断、清空后 chips 消失、切收藏/最近再回来仍保留历史。

### 4.2 第二批：听书统计（1.5–2 天）

1. LocalStore.swift：新增 ListeningStats、listeningStatsKey、dayKey、loadListeningStats、addListeningTime、last7Days、humanDuration。
2. Player.swift：新增 lastStatsPositionSec/lastStatsWallClock、recordListeningTick；在 installItemTimeObserver 回调调用；pause/stop/handleItemDidEnd/resetPipeline 重置。
3. MineView.swift：新增统计 Section、ListeningStatsPage、onAppear 读取。
4. 回归：暂停 3 分钟不计时；后台切回不补记；单 tick 最多 2 秒；跨零点分日；只有播放态才增长。

### 4.3 第三批：备份导出（1.5–2 天）

1. LocalStore.swift：新增 BackupPayload、BackupImportSummary、exportBackupData、importBackupData；复用现有 Progress/Favorite/Recent/AlbumPlayback/PlayPrefs/SearchHistory/ListeningStats 的 Codable。
2. MineView.swift：新增「备份与恢复」入口、BackupPage、exportBackup、fileImporter、ShareSheet 复用。
3. 回归：导出文件可被 JSON 解析；清空本地数据后导入能恢复；同一条目更新时间旧的备份不覆盖新进度；坏文件/高 schemaVersion 给出错误文案；备份不包含 Cookie/token/音频。
4. 可选后续：加 iCloud/分享到 Files；当前只用系统 ShareSheet，不新增权限。

## 5. 验收标准

| 功能 | 可测验收 |
|---|---|
| 听书统计 | 播 10 秒 -> 今日/累计各 +10 秒；暂停 3 分钟 -> 数字不变；播放 3 倍速 60 秒 -> 记 60 秒；跨零点 -> 两天各自累计；杀掉 App 重开 -> 累计不丢 |
| 搜索历史 | 搜索“在暴雪时分” -> 回到搜索页出现 chip；再搜一次 -> 只有一条且置顶；第 21 个词 -> 最早的被淘汰；点清空 -> 0 条 |
| 备份导出 | 收藏 2 本、最近 3 条、进度 2 本 -> 导出 JSON 字段齐全；清空 UserDefaults 后导入 -> 数量恢复；旧备份不覆盖更新进度；恢复后 Cookie/登录状态保持不变 |

## 6. 不做什么

- 不引入账号/云端同步，不读取 Cookie、token、Keychain，不导出音频缓存文件。
- 不把听书统计做成“打开页面就 +1 分钟”，只认真实播放 tick。
- 不备份源配置/源私有证书；源配置仍是本机 SourceSettings。
- 不修改 shared/ 的 KMP Contract；三项都是 iOS 壳本地数据能力，避免影响 Android/共享层。

> 结论：三个功能都能在现有 LocalStore + Player + MineView/ShelfView 内完成，按“搜索历史 → 听书统计 → 备份导出”落地，不建议先改架构或新增网络依赖。

