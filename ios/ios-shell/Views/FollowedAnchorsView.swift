import SwiftUI

/// 关注的主播（2026-12-09）。
///
/// 关注关系**只存在本机**（LocalStore.followedAnchors）：
/// 官方关注接口要 cookie + 风控，为了一个「收藏主播」把登录态绑死不值。
/// 代价是换机/重装会丢，页面底部把这件事写清楚，不假装它同步。
///
/// 视觉（本轮对齐）：
/// · 行规格走 PanelRow：头像 48 落在全站首列竖线上（16pt 左边缘，和书架/下载页/另外两页同一条）；
/// · 昵称与头像**基线对齐**（.firstTextBaseline），不再出现「头像比名字高一截」；
/// · 卡片外壳走 PanelCard（surface + 同心圆角 + 双层透明阴影），不用分隔线；
/// · 空态和另外两页同一个表达（PanelEmptyState）。
struct FollowedAnchorsView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var anchors: [LocalStore.FollowedAnchor] = []

    var body: some View {
        Group {
            if anchors.isEmpty {
                PanelEmptyState(icon: "person.2",
                                title: "还没有关注的主播",
                                message: "在主播主页点「+ 关注」，之后在这里找。关注只存本机，换设备不会同步。")
            } else {
                list
            }
        }
        .modifier(MiniBarSpacerModifier())
        .undoBar(owner: "followed-anchors")
        .navigationTitle("关注的主播")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .onDisappear { UndoCenter.shared.flush() }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: PanelRow.gap) {
                // 计数行：三页统一的「一行 12pt 次级说明」位置
                Text("共 \(anchors.count) 位 · 点进去看主播主页，左滑取消关注")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, DS.Space.xs)
                ForEach(anchors) { anchor in
                    row(anchor)
                }
            }
            // 左边缘 = PanelRow.leading（16）：全站首列竖线
            .padding(.horizontal, PanelRow.leading)
            .padding(.top, DS.Space.s)

            // 说明放在滚动内容最后：它属于「这一页的口径」，不是列表元信息
            Text("关注只存本机，不上传、不跟随账号。换设备或重装后需要重新关注。")
                .font(DS.Font.minimum)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PanelRow.leading)
                .padding(.top, PanelRow.gap)
                .padding(.bottom, DS.Space.xl)
        }
    }

    /// 一行 = 一张卡。头像 48 与队列页/书签页的首列同尺寸，三页左边缘因此是一条竖线。
    /// 取消关注走 PanelSwipeRow（和书签页同一套张力阈值手势），不再是系统 swipe actions ——
    /// ScrollView + LazyVStack 的卡片列表里 .swipeActions 本来就不生效。
    private func row(_ anchor: LocalStore.FollowedAnchor) -> some View {
        PanelSwipeRow(label: "取消关注", systemImage: "person.badge.minus",
                      action: { unfollow(anchor) }) {
            NavigationLink {
                AnchorProfilePage(uid: anchor.uid, fallbackName: anchor.name)
            } label: {
                PanelCard(padding: DS.Space.m) {
                    // 头像与昵称居中对齐（首列竖线只要求左边缘同一条，不要求基线）
                    HStack(alignment: .center, spacing: PanelRow.gap) {
                        CoverImage(anchor.avatarUrl, cornerRadius: DS.Radius.full)
                            .frame(width: PanelRow.thumb, height: PanelRow.thumb)

                        VStack(alignment: .leading, spacing: DS.Space.xs) {
                            Text(anchor.name.isEmpty ? "主播" : anchor.name)
                                .font(DS.Font.title)
                                .foregroundStyle(DS.Palette.onSurface)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            if !anchor.signature.isEmpty {
                                Text(anchor.signature)
                                    .font(DS.Font.footnote)
                                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                                    .lineLimit(2)
                            }
                            HStack(spacing: DS.Space.s) {
                                if anchor.followers > 0 {
                                    Text("粉丝 " + CountFmt.play(anchor.followers))
                                        .monospacedDigit()
                                }
                                if !anchor.region.isEmpty {
                                    Text(anchor.region)
                                }
                            }
                            .font(DS.Font.minimum)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                            Spacer(minLength: DS.Space.s)
                            // 卡片里没有系统 chevron：自己补一个，告诉用户「这一行能进去」
                            Image(systemName: "chevron.right")
                                .font(DS.Font.minimum)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                    .frame(minHeight: PanelRow.minHeight)
                    .padding(DS.Space.m)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func unfollow(_ anchor: LocalStore.FollowedAnchor) {
        guard let idx = anchors.firstIndex(where: { $0.uid == anchor.uid }) else { return }
        // 先移除，落盘推迟到撤销条过期（5 秒内点撤销 = 什么都没发生）
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
            anchors.remove(at: idx)
        }
        UndoCenter.shared.show(
            kind: "follow", noun: "主播", owner: "followed-anchors",
            commit: { LocalStore.unfollowAnchor(uid: anchor.uid) },
            undo: {
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                    anchors.insert(anchor, at: min(idx, anchors.count))
                }
            })
    }

    private func reload() {
        anchors = LocalStore.loadFollowedAnchors()
    }
}
