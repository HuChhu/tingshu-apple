import Foundation
import SwiftUI

/// 书签 + 备注（2026-12-09）。
///
/// 数据在 LocalStore.bookmarks（UserDefaults + JSON，键 `dsh.tingshu.bookmarks.v1`）。
/// 位置一律**毫秒**（字段名带 Ms），跳转走 Player.seek(toMs:)，不在这里做比例换算。
///
/// 跳转为什么先起播再轮询：`playEpisode` 的目标位置要等 item ready 之后才能 seek
/// （Player 里 pendingStartSeekMs 那段注释写了原因：未 ready 时 duration 是 NaN，
/// 直接 seek 会越界）。这里不复制那套内部状态，改成「起播成功后按 trackId 确认」，
/// 5 秒还没 ready 就放弃 —— 宁可停在开头，也不要把用户传到错误的位置。
///
/// 视觉（本轮对齐）：
/// · 行规格走 PanelRow：和播放队列 / 关注主播同一左边缘（16）、同一行高（min 64）、同一圆角档（12）；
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
    }

    /// 页面本体（空态 / 列表 + 底部占位 + 撤销条）：嵌页 / 独立页两条分支共用，只有导航标题不同
    @ViewBuilder
    private var content: some View {
        Group {
            if items.isEmpty {
                // 三页同一个空态表达（图标 / 标题 / 说明 同一套字号与间距）
                PanelEmptyState(icon: "bookmark",
                                title: "还没有书签",
                                message: "播放页「更多」里的书签按钮可以标记当前这一秒，并写一条备注。")
            } else {
                list
            }
        }
        .modifier(MiniBarSpacerModifier())
        .undoBar()
    }

    // MARK: - 列表

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: PanelRow.gap) {
                // 计数行：三页统一的「一行 12pt 次级说明」位置（队列页是排序提示，这里是多少条）
                Text("共 \(items.count) 条 · 点一条跳到那一秒，左滑删除")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, DS.Space.xs)
                ForEach(items) { item in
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
            }
            // 左边缘 = PanelRow.leading（16）：和书架 / 下载页 / 另外两页同一条竖线
            .padding(.horizontal, PanelRow.leading)
            .padding(.top, DS.Space.s)
            .padding(.bottom, DS.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// 一条书签 = 一张卡。首列方块与队列页/关注页同尺寸（48），整页左边缘因此对齐。
    private func card(_ item: LocalStore.Bookmark) -> some View {
        Button {
            jump(item)
        } label: {
            PanelCard {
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
                                .font(DS.Font.body)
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
        .contentShape(RoundedRectangle(cornerRadius: PanelRow.corner, style: .continuous))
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
            kind: "bookmark", noun: "书签",
            commit: { LocalStore.deleteBookmark(id: item.id) },
            undo: {
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                    items.insert(item, at: min(idx, items.count))
                }
            })
    }

    /// 起播并跳到书签位置。同一集已经在播时**不重播**，直接 seek。
    private func jump(_ item: LocalStore.Bookmark) {
        if Player.shared.currentTrackId == item.trackId {
            Player.shared.seek(toMs: item.positionMs)
            return
        }
        let input: String
        if item.sourceId == "ximalaya", item.trackId > 0 {
            input = String(item.trackId)
        } else {
            input = item.bookUrl
        }
        let ep = SharedBridge.episodeRow(title: item.episodeTitle,
                                         trackId: item.trackId,
                                         index: item.episodeIndex > 0 ? item.episodeIndex : 1,
                                         durationMs: 0,
                                         coverUrl: "",
                                         url: input)
        let book = SharedBridge.BookCard(bookUrl: item.bookUrl,
                                         title: item.bookTitle,
                                         author: "",
                                         coverUrl: "",
                                         albumId: item.albumId,
                                         trackCount: 0,
                                         playCount: 0,
                                         isFinished: nil,
                                         sourceId: item.sourceId)
        Player.shared.playEpisode(ep, book: book, sourceId: item.sourceId)
        waitThenSeek(trackId: item.trackId, ms: item.positionMs)
    }

    /// 等这一集真的 ready（有时长）再 seek；换集/失败就放弃。
    private func waitThenSeek(trackId: Int64, ms: Int64) {
        Task {
            for _ in 0..<50 {
                let player = Player.shared
                if player.currentTrackId == trackId, player.currentDurationMs > 0,
                   player.state == .playing || player.state == .paused {
                    player.seek(toMs: ms)
                    return
                }
                if player.state == .error { return }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }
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
