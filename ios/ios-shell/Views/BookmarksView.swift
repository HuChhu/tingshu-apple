import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// 书签 + 备注（2026-12-09）。
///
/// 数据在 LocalStore.bookmarks（UserDefaults + JSON，键 `dsh.tingshu.bookmarks.v1`）。
/// 位置一律**毫秒**（字段名带 Ms），跳转走 Player.seek(toMs:)，不在这里做比例换算。
///
/// 跳转为什么先起播再轮询：`playEpisode` 的目标位置要等 item ready 之后才能 seek
/// （Player 里 pendingStartSeekMs 那段注释写了原因：未 ready 时 duration 是 NaN，
/// 直接 seek 会越界）。这里不复制那套内部状态，改成「起播成功后按 trackId 确认」，
/// 16 秒还没 ready 就放弃 —— 宁可停在开头，也不要把用户传到错误的位置。
///
/// 视觉（本轮对齐）：
/// · 行规格走 PanelRow：和播放队列 / 关注主播同一左边缘（16）、同一行高（min 64）、同一套同心圆角（内 8 + 内边距 12 = 20）；
/// · 卡片之间用**双层透明阴影**分层，不用 1px 分隔线（规范 2.3）；
/// · 时间点全部等宽数字，两行之间数字不会左右跳；
/// · 备注 2 行摘要，没写备注就明说「未填写备注」（次级色），不留一片空白让人以为数据没加载；
/// · 左滑删除走张力阈值（规范 3.5）：1:1 跟手 → 过阈值瞬间换主题色 + 弹簧缩放确认。
struct BookmarksView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 书架嵌页：true 时**不设**导航标题（书架外层自己管「书架」）。默认 false：现有调用点行为不变。
    var embeddedInShelf: Bool = false
    @State private var items: [LocalStore.Bookmark] = []
    @State private var editing: LocalStore.Bookmark?
    /// 上一条书签的「等 ready 再 seek」轮询：点下一条书签时先取消它，别让旧轮询把新跳转顶掉
    @State private var seekTask: Task<Void, Never>?
    /// 这条书签拿不到可用的单集地址（其它源、详情缓存里也查不到）：明确报错，不把专辑地址塞给播放器
    @State private var showNoEpisodeUrl = false
    /// 书签分组方式：按时间（默认，保持原行为）/ 按书（书名 + 条数分组）
    @State private var groupMode: GroupMode = .byTime
    /// 导出状态：document 先备好再置 exporting，fileExporter 才会有内容
    @State private var exportDocument: BackupDocument?
    @State private var exporting = false
    @State private var exportAlert: BookmarkExportAlert?

    private enum GroupMode: String, CaseIterable, Identifiable {
        case byTime = "按时间"
        case byBook = "按书"

        var id: String { rawValue }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        Group {
            if embeddedInShelf {
                content
            } else {
                content
                    .navigationTitle("书签")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onAppear { reload() }
        // 离开页面 = 接受删除：把还没结算的落盘，避免「条没了数据还在」
        .onDisappear { UndoCenter.shared.flush() }
        .sheet(item: $editing) { item in
            NoteEditor(bookmark: item) { note in
                LocalStore.updateBookmarkNote(id: item.id, note: note)
                reload()
            }
        }
        .alert("这条书签没有可用的单集地址", isPresented: $showNoEpisodeUrl) {
            Button("知道了", role: .cancel) { showNoEpisodeUrl = false }
        } message: {
            Text("换源后原地址已失效，重新打开一次这本书再点书签。")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    exportBookmarks()
                } label: {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .disabled(items.isEmpty)
                .accessibilityLabel("导出全部书签")
            }
        }
        .fileExporter(isPresented: $exporting,
                      document: exportDocument,
                      contentType: .json,
                      defaultFilename: Self.exportFilename()) { result in
            switch result {
            case .success:
                exportAlert = BookmarkExportAlert(
                    title: "导出成功",
                    message: "已导出 \(items.count) 条书签。")
            case .failure(let error):
                // 用户点取消也会走 failure（CocoaError.userCancelled），不弹错误
                if !isCancelled(error) {
                    exportAlert = BookmarkExportAlert(title: "导出失败", message: error.localizedDescription)
                }
            }
        }
    }

    /// 页面本体（空态 / 列表 + 底部占位 + 撤销条）：嵌页 / 独立页两条分支共用，只有导航标题不同
    @ViewBuilder
    private var content: some View {
        Group {
            if items.isEmpty {
                // 三页同一个空态表达（图标 / 标题 / 说明 同一套字号与间距）
                PanelEmptyState(icon: "bookmark",
                                title: "还没有书签",
                                message: "播放页书名右侧的书签按钮可以标记当前这一秒，并写一条备注。")
            } else {
                list
            }
        }
        .modifier(MiniBarSpacerModifier())
        .undoBar(owner: "bookmarks")
    }

    // MARK: - 列表

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: PanelRow.gap) {
                Picker("分组方式", selection: $groupMode) {
                    ForEach(GroupMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
                .padding(.bottom, DS.Space.xs)
                // 计数行：三页统一的「一行 12pt 次级说明」位置（队列页是排序提示，这里是多少条）
                Text(countLine)
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, DS.Space.xs)
                switch groupMode {
                case .byTime:
                    ForEach(items) { item in
                        bookmarkRow(item)
                    }
                case .byBook:
                    ForEach(bookGroups) { group in
                        Section {
                            ForEach(group.items) { item in
                                bookmarkRow(item)
                            }
                        } header: {
                            HStack(alignment: .firstTextBaseline, spacing: DS.Space.s) {
                                Text(group.title)
                                    .font(DS.Font.title)
                                    .foregroundStyle(DS.Palette.onSurface)
                                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                Spacer(minLength: DS.Space.s)
                                Text("\(group.items.count) 条")
                                    .font(DS.Font.minimum)
                                    .monospacedDigit()
                                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                            .padding(.top, DS.Space.s)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            // 左边缘 = PanelRow.leading（16）：和书架 / 下载页 / 另外两页同一条竖线
            .padding(.horizontal, PanelRow.leading)
            .padding(.top, DS.Space.s)
            .padding(.bottom, DS.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .alert(item: $exportAlert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("好")))
        }
    }

    /// 顶部计数：按书模式多给一个「几本」的概览，按时间模式保持原文案。
    private var countLine: String {
        if groupMode == .byBook {
            return "共 \(items.count) 条 · \(bookGroups.count) 本 · 点一条跳到那一秒，左滑删除"
        }
        return "共 \(items.count) 条 · 点一条跳到那一秒，左滑删除"
    }

    /// 一条书签的整行（滑动删除 + 长按菜单），两种分组共用，避免两套行为漂移。
    @ViewBuilder
    private func bookmarkRow(_ item: LocalStore.Bookmark) -> some View {
        PanelSwipeRow(label: "删除", systemImage: "trash", action: { delete(item) }) {
            card(item)
        }
        .contextMenu {
            Button {
                editing = item
            } label: {
                Label("编辑备注", systemImage: "square.and.pencil")
            }
            Button(role: .destructive) {
                delete(item)
            } label: {
                Label("删除书签", systemImage: "trash")
            }
        }
    }

    /// 「按书」分组：优先 sourceId + albumId（与 BookKey 的取值优先级一致），
    /// albumId 为 0 时回落到 sourceId + bookUrl，bookUrl 也为空再回落到书名。
    /// 组按最近一条书签时间倒序，组内按 positionMs 升序（和章节顺序一致）。
    private var bookGroups: [BookGroup] {
        var order: [String] = []
        var buckets: [String: [LocalStore.Bookmark]] = [:]
        for item in items {
            let key: String
            if item.albumId > 0 {
                key = item.sourceId + "|album:" + String(item.albumId)
            } else if !item.bookUrl.isEmpty {
                key = item.sourceId + "|url:" + item.bookUrl
            } else {
                key = item.sourceId + "|title:" + item.bookTitle
            }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(item)
        }
        let groups = order.compactMap { key -> BookGroup? in
            guard let bucket = buckets[key] else { return nil }
            let title = bucket.compactMap({ $0.bookTitle.isEmpty ? nil : $0.bookTitle }).first
                ?? bucket.first(where: { !$0.bookUrl.isEmpty })?.bookUrl
                ?? "未命名书籍"
            return BookGroup(key: key, title: title,
                             items: bucket.sorted { $0.positionMs < $1.positionMs })
        }
        return groups.sorted { lhs, rhs in
            let l = lhs.items.map(\.createdAt).max() ?? .distantPast
            let r = rhs.items.map(\.createdAt).max() ?? .distantPast
            return l > r
        }
    }

    // MARK: - 导出

    private static func exportFilename(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return "书签-" + f.string(from: date) + ".json"
    }

    /// 导出当前列表里的全部书签（分组只影响展示，不影响导出集合）。
    private func exportBookmarks() {
        let payload = BookmarkExportPayload(
            schemaVersion: 1,
            exportedAt: Date(),
            bookmarks: items.map { BookmarkExportRow($0) })
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            exportDocument = BackupDocument(data: try encoder.encode(payload))
            exporting = true
        } catch {
            exportAlert = BookmarkExportAlert(title: "导出失败", message: error.localizedDescription)
        }
    }

    /// 用户点取消也会走 failure（CocoaError.userCancelled），不弹错误
    private func isCancelled(_ error: Error) -> Bool {
        (error as NSError).code == NSUserCancelledError
    }

    /// 一条书签 = 一张卡。首列方块与队列页/关注页同尺寸（48），整页左边缘因此对齐。
    private func card(_ item: LocalStore.Bookmark) -> some View {
        Button {
            jump(item)
        } label: {
            PanelCard(padding: DS.Space.m) {
                HStack(alignment: .top, spacing: PanelRow.gap) {
                    RoundedRectangle(cornerRadius: PanelRow.inner, style: .continuous)
                        .fill(DS.Palette.primaryContainer)
                        .frame(width: PanelRow.thumb, height: PanelRow.thumb)
                        .overlay {
                            Image(systemName: "bookmark.fill")
                                .font(DS.Font.caption)
                                .foregroundStyle(DS.Palette.primary)
                        }
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: DS.Space.xs) {
                        HStack(spacing: DS.Space.s) {
                            Text(item.episodeTitle.isEmpty ? item.positionText : item.episodeTitle)
                                .font(DS.Font.title)
                                .foregroundStyle(DS.Palette.onSurface)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                .layoutPriority(1)
                            Spacer(minLength: DS.Space.s)
                            // 时间点：等宽数字。否则 1:02 → 11:02 会让整行右端「跳一下」
                            Text(item.positionText)
                                .font(DS.Font.caption)
                                .monospacedDigit()
                                .foregroundStyle(DS.Palette.primary)
                                .lineLimit(1)
                        }
                        if !item.bookTitle.isEmpty {
                            Text(item.bookTitle)
                                .font(DS.Font.minimum)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                .layoutPriority(1)
                        }
                        noteLine(item)
                        // 创建时间同样等宽：和上面那一列数字共用一条对齐线
                        Text(Self.timeFormatter.string(from: item.createdAt))
                            .font(DS.Font.minimum)
                            .monospacedDigit()
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                .frame(minHeight: PanelRow.minHeight, alignment: .top)
                .padding(DS.Space.m)
            }
        }
        .buttonStyle(.plain)
        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.concentric(inner: PanelRow.inner, padding: DS.Space.m),
                                       style: .continuous))
        .accessibilityLabel(accessibilityText(item))
    }

    /// 备注：有就 2 行摘要，没有就明说「未填写备注」（次级色）。
    @ViewBuilder
    private func noteLine(_ item: LocalStore.Bookmark) -> some View {
        if item.note.isEmpty {
            Text("未填写备注")
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
        } else {
            Text(item.note)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurface)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func accessibilityText(_ item: LocalStore.Bookmark) -> String {
        var parts = [item.positionText]
        if !item.episodeTitle.isEmpty { parts.append(item.episodeTitle) }
        if !item.bookTitle.isEmpty { parts.append(item.bookTitle) }
        parts.append(item.note.isEmpty ? "未填写备注" : item.note)
        return parts.joined(separator: "，")
    }

    private func reload() {
        items = LocalStore.loadBookmarks()
    }

    private func delete(_ item: LocalStore.Bookmark) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        // 先从列表移除（保留原索引与整条数据），落盘推迟到撤销条过期
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
            items.remove(at: idx)
        }
        UndoCenter.shared.show(
            kind: "bookmark", noun: "书签", owner: "bookmarks",
            commit: { LocalStore.deleteBookmark(id: item.id) },
            undo: {
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                    items.insert(item, at: min(idx, items.count))
                }
            })
    }

    /// 起播并跳到书签位置。同一集正在播 / 暂停时**不重播**，直接 seek（暂停态 seek 完自动恢复播放）。
    private func jump(_ item: LocalStore.Bookmark) {
        let player = Player.shared
        // 同一集：只有真的挂着 item（playing / paused）才 seek。loading / error / stopped 时
        // currentTrackId 还留着上一轮的值，直接 seek 是空动作 —— 用户看到的就是「点了没反应」。
        if player.currentTrackId == item.trackId,
           player.state == .playing || player.state == .paused {
            player.seek(toMs: item.positionMs)
            if player.state == .paused { player.resume() }
            player.showFullScreen = true
            return
        }
        let book = SharedBridge.BookCard(bookUrl: item.bookUrl,
                                         title: item.bookTitle,
                                         author: "",
                                         coverUrl: "",
                                         albumId: item.albumId,
                                         trackCount: 0,
                                         playCount: 0,
                                         isFinished: nil,
                                         sourceId: item.sourceId)
        if !item.episodeUrl.isEmpty {
            start(input: item.episodeUrl, item: item, book: book)
        } else if item.sourceId.hasPrefix("ximalaya"), item.trackId > 0 {
            // 喜马系（含 ximalaya-open）：引擎认纯数字 trackId
            start(input: String(item.trackId), item: item, book: book)
        } else {
            // 其它源：详情缓存里按 trackId 找这一集的真实地址；找不到就明说，
            // 绝不把专辑地址 item.bookUrl 当单集地址塞给 playEpisode（跨源跳转必失败就是这么来的）
            lookupThenStart(item, book: book)
        }
    }

    private func start(input: String, item: LocalStore.Bookmark, book: SharedBridge.BookCard) {
        let ep = SharedBridge.episodeRow(title: item.episodeTitle,
                                         trackId: item.trackId,
                                         index: item.episodeIndex > 0 ? item.episodeIndex : 1,
                                         durationMs: 0,
                                         coverUrl: "",
                                         url: input)
        Player.shared.playEpisode(ep, book: book, sourceId: item.sourceId)
        Player.shared.showFullScreen = true
        waitThenSeek(trackId: item.trackId, ms: item.positionMs)
    }

    /// 非喜马系、书签里又没存单集地址：先查详情缓存（内存层零解码，未命中再后台读盘），按 trackId 匹配
    private func lookupThenStart(_ item: LocalStore.Bookmark, book: SharedBridge.BookCard) {
        Task { @MainActor in
            let hit = item.trackId > 0
                ? await DetailCache.loadOffMain(sourceId: item.sourceId, bookUrl: item.bookUrl)?
                    .rows.first { $0.trackId == item.trackId }
                : nil
            guard let hit, !hit.url.isEmpty else {
                showNoEpisodeUrl = true
                return
            }
            start(input: hit.url, item: item, book: book)
        }
    }

    /// 等这一集真的 ready（有时长）再 seek；换集 / 失败 / 被取消就放弃。
    /// 轮询上限 16 秒：取地址有总预算，慢网解析超过 5 秒时旧写法会放弃跳转、停在片头。
    private func waitThenSeek(trackId: Int64, ms: Int64) {
        seekTask?.cancel()
        seekTask = Task { @MainActor in
            for _ in 0..<160 {
                if Task.isCancelled { return }
                let player = Player.shared
                if player.currentTrackId == trackId, player.currentDurationMs > 0,
                   player.state == .playing || player.state == .paused {
                    player.seek(toMs: ms)
                    return
                }
                // 失败 / 停了 / 用户已经切到别的集：再轮询也等不到这一集
                if player.state == .error || player.state == .stopped { return }
                if player.state == .playing || player.state == .paused,
                   player.currentTrackId != trackId { return }
                do {
                    try await Task.sleep(nanoseconds: 100_000_000)
                } catch {
                    // 取消：写成 try? 会把 CancellationError 吞掉继续空转 16 秒，这里必须退出
                    return
                }
            }
        }
    }
}

/// 按书分组的一个桶（只用于展示）。
private struct BookGroup: Identifiable {
    let key: String
    let title: String
    let items: [LocalStore.Bookmark]

    var id: String { key }
}

/// 书签导出的一行：显式字段，导出 schema 不随内部模型字段增删漂移。
private struct BookmarkExportRow: Codable {
    let id: String
    let bookUrl: String
    let sourceId: String
    let albumId: Int64
    let bookTitle: String
    let trackId: Int64
    let episodeTitle: String
    let episodeIndex: Int32
    let positionMs: Int64
    let note: String
    let episodeUrl: String
    let createdAt: Date

    init(_ b: LocalStore.Bookmark) {
        id = b.id
        bookUrl = b.bookUrl
        sourceId = b.sourceId
        albumId = b.albumId
        bookTitle = b.bookTitle
        trackId = b.trackId
        episodeTitle = b.episodeTitle
        episodeIndex = b.episodeIndex
        positionMs = b.positionMs
        note = b.note
        episodeUrl = b.episodeUrl
        createdAt = b.createdAt
    }
}

private struct BookmarkExportPayload: Codable {
    let schemaVersion: Int
    let exportedAt: Date
    let bookmarks: [BookmarkExportRow]
}

private struct BookmarkExportAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// 备注编辑器：空串 = 只标位置。
private struct NoteEditor: View {
    let bookmark: LocalStore.Bookmark
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("备注（可选）", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                        .font(DS.Font.body)
                } footer: {
                    Text("最多 \(LocalStore.bookmarkNoteLimit) 字。清空保存 = 只保留位置。")
                        .font(DS.Font.minimum)
                }
            }
            .navigationTitle(bookmark.positionText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                }
            }
            .onAppear { text = bookmark.note }
        }
    }
}
