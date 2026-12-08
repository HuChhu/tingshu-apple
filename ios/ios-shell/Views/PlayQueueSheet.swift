import Foundation
import SwiftUI

/// 待播列表（播放队列）面板。
///
/// 队列 = 用户显式排的"接下来听什么"，优先级高于章节顺序：
/// 自然播完 / 点「下一集」时，先取游标之后的第一条；队列空了才回落章节顺序。
///
/// 这个面板**只做一件事**：读 Player 的队列快照 + 下发增删改。
/// 起播一律交给 Player.playQueueItem（→ playEpisode 唯一入口），
/// 面板自己绝不碰 AVQueuePlayer（原因写在 Player 里那段「关键风险」注释）。
struct PlayQueueSheet: View {
    @ObservedObject var player: Player
    /// 选中一集：由宿主决定"关面板还是留在面板上"（播放页关，和其它面板一致）
    let onSelect: (LocalStore.PlayQueueItem) -> Void

    private var rows: [LocalStore.PlayQueueItem] { player.playQueue.rows }
    /// 正在播的那一集在队列里的下标；-1 = 当前这一集不在队列里
    private var cursor: Int { player.playQueue.cursor }
    private var playedCount: Int { cursor < 0 ? 0 : cursor + 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            if player.queueIsEmpty {
                emptyState
            } else {
                queueList
            }
        }
        .padding(.top, DS.Space.l)
        .background(DS.Palette.surfaceBright.ignoresSafeArea())
        // 面板里是长列表 + 拖动手势：动态字号收到 accessibility5 为止，避免行高失控到拖不动
        .dynamicTypeSize(...DynamicTypeSize.accessibility5)
    }

    // MARK: - 顶部：正在播放（N 集）+ 倒序 / 清空

    private var header: some View {
        VStack(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                Text("正在播放（\(player.queuePendingCount) 集）")
                    .font(DS.Font.title)
                    .foregroundStyle(DS.Palette.onSurface)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: DS.Space.s)
                headerButton("倒序", enabled: rows.count > 1) {
                    player.reverseQueue()
                }
                .accessibilityLabel("待播列表倒序")
                headerButton("清空", enabled: !rows.isEmpty) {
                    player.clearQueue()
                }
                .accessibilityLabel("清空待播列表")
            }
            // 当前这一集和所属专辑：面板里必须能对上号，否则「正在播放」四个字没有指向
            HStack(spacing: DS.Space.xs) {
                Text(player.nowPlaying.isEmpty ? "当前没有播放中的章节" : player.nowPlaying)
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(1)
                if !player.currentBookTitle.isEmpty {
                    Text("· \(player.currentBookTitle)")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if playedCount > 0 {
                    Text("已播 \(playedCount)")
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
        }
        .padding(.horizontal, DS.Space.l)
        .padding(.bottom, DS.Space.s)
    }

    private func headerButton(_ title: String, enabled: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurface)
                .padding(.horizontal, DS.Space.m)
                .frame(minHeight: DS.hitTarget)
                .background(DS.Palette.pillFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    // MARK: - 列表

    private var queueList: some View {
        List {
            Section {
                // id 用 element.id（= trackId，加入时已按它去重）：拖动排序后行身份不变，
                // 用下标当 id 会让"拖动的一瞬间整行重建"，手势直接断掉。
                ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                    row(pair.element, index: pair.offset)
                }
                // 长按拖动排序：iOS 16+ 起 List + onMove 不需要进编辑模式也能拖，
                // 所以这里**不**强开 editMode —— 强开会把「左滑删除」换成红色减号，两个手势只剩一个。
                .onMove { from, to in
                    player.moveInQueue(from: from, to: to)
                }
                // 左滑删除（标准 swipe actions，非编辑模式下就是"左滑 → 删除"）
                .onDelete { offsets in
                    // 先把要删的 trackId 取出来再删：offsets 是按下标给的，删一条下标就整体位移了
                    let doomed = offsets.compactMap { rows.indices.contains($0) ? rows[$0].trackId : nil }
                    for trackId in doomed {
                        player.removeFromQueue(trackId: trackId)
                    }
                }
            } header: {
                Text("长按拖动排序 · 左滑删除")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .textCase(nil)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .listRowSeparatorTint(DS.Palette.outline)
    }

    private func row(_ item: LocalStore.PlayQueueItem, index: Int) -> some View {
        let isCurrent = (index == cursor)
        let isPlayed = cursor >= 0 && index < cursor
        return Button {
            onSelect(item)
        } label: {
            HStack(spacing: DS.Space.m) {
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    Text(item.title)
                        .font(isCurrent ? DS.Font.title : DS.Font.body)
                        .foregroundStyle(isCurrent ? DS.Palette.primary : DS.Palette.onSurface)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: DS.Space.s) {
                        Text("第 \(item.index) 集")
                        if let d = durationText(item.durationMs) {
                            Text(d)
                        }
                        if !item.playable {
                            // 不可播的集留在队列里只会播到一半停住：面板里直接标出来
                            Text(item.hint.isEmpty ? "不可播" : item.hint)
                                .lineLimit(1)
                                .foregroundStyle(DS.Palette.warning)
                        }
                    }
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Spacer(minLength: DS.Space.s)
                Image(systemName: isCurrent ? "waveform" : (isPlayed ? "checkmark.circle" : "line.3.horizontal"))
                    .font(DS.Font.footnote)
                    .foregroundStyle(isCurrent ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
            }
            .frame(minHeight: DS.hitTarget + DS.Space.s)
            .opacity(isPlayed ? 0.5 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 正在播的这一集点了没意义（重播会从头再来），直接禁掉，热区仍在
        .disabled(isCurrent)
        .listRowBackground(Color.clear)
        .accessibilityLabel("第 \(item.index) 集 \(item.title)\(isCurrent ? "，正在播放" : (isPlayed ? "，已播" : ""))")
    }

    // MARK: - 空态

    private var emptyState: some View {
        VStack(spacing: DS.Space.m) {
            Image(systemName: "list.number")
                .font(DS.Font.display)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
            Text("从专辑页长按章节可加入队列")
                .font(DS.Font.subheadline)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
            Text("「加入队列」排在末尾，「下一集播放」插到下一集的位置")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, DS.Space.xl)
    }

    private func durationText(_ ms: Int64) -> String? {
        guard ms > 0 else { return nil }
        let total = Int(ms / 1000)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}
