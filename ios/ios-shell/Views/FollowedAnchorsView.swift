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
    /// 【H1】待提示的「有更新」条目
    @State private var updates: [LocalStore.AnchorUpdate] = []
    /// 正在后台比对快照（不挡列表渲染）
    @State private var checking = false
    /// 横幅关闭日期（yyyy-MM-dd）。跨天自动再出现。
    @AppStorage("dsh.tingshu.anchorUpdateBannerDismissed.v1") private var bannerDismissedDay = ""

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
        .onAppear {
            reload()
            // 【H1】前台比对（30 分钟节流、最多 3 个主播、总预算 8 秒），失败静默
            Task { await refreshUpdatesIfNeeded() }
        }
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
                if !updates.isEmpty {
                    updateBanner
                }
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
                // 【B2】带上快照里记下的任一专辑 id：uid 通道为空的主播从关注列表进入也能兜底
                AnchorProfilePage(uid: anchor.uid, fallbackName: anchor.name,
                                  seedAlbumId: Self.seedAlbumId(for: anchor.uid))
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
                            // 【H1】这个主播有几本更新：一眼能看出该点谁
                            let updated = updates.filter { $0.uid == anchor.uid }.count
                            if updated > 0 {
                                Text("\(updated) 本有更新")
                                    .font(DS.Font.caption)
                                    .foregroundStyle(DS.Palette.primary)
                                    .padding(.horizontal, DS.Space.s)
                                    .frame(minHeight: DS.Glass.Row.md)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(DS.Palette.primary.opacity(0.15))
                                    )
                                    .accessibilityLabel("\(updated) 本专辑有更新")
                            }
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

    /// 快照里这个主播已知的任一专辑 id（没有快照就是 0）
    private static func seedAlbumId(for uid: Int64) -> Int64 {
        guard let watch = LocalStore.loadAnchorWatch()[uid] else { return 0 }
        return watch.trackCounts.keys.compactMap { Int64($0) }.first ?? 0
    }

    private func reload() {
        anchors = LocalStore.loadFollowedAnchors()
        updates = LocalStore.loadAnchorUpdates()
    }

    // MARK: - H1 更新提示

    private var todayKey: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private var updateBanner: some View {
        // 当天点过关闭就不再出现；跨天自动回来
        let hidden = bannerDismissedDay == todayKey
        return Group {
            if !hidden {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(DS.Palette.primary)
                    Text("关注的 \(Set(updates.map(\.uid)).count) 个主播有新内容")
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurface)
                    Spacer(minLength: DS.Space.xs)
                    Button {
                        bannerDismissedDay = todayKey
                    } label: {
                        Image(systemName: "xmark")
                            .font(DS.Font.minimum)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .frame(width: DS.hitTarget, height: DS.hitTarget)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("今天不再提示")
                }
                .padding(.horizontal, DS.Space.m)
                .frame(minHeight: DS.hitTarget)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                        .fill(DS.Palette.primary.opacity(0.10))
                )
            }
        }
    }

    /// 30 分钟节流 + 最多 3 个主播 + 总预算 8 秒。失败静默，不弹错。
    private func refreshUpdatesIfNeeded() async {
        guard !checking, !anchors.isEmpty else { return }
        let due = anchors.filter { LocalStore.secondsSinceAnchorCheck(uid: $0.uid) > 30 * 60 }
        guard !due.isEmpty else {
            updates = LocalStore.loadAnchorUpdates()
            return
        }
        checking = true
        defer { checking = false }

        let targets = Array(due.prefix(3))
        let deadline = Date().addingTimeInterval(8)
        await withTaskGroup(of: Void.self) { group in
            for anchor in targets {
                group.addTask {
                    guard Date() < deadline else { return }
                    guard let page = await SharedBridge.anchorAlbums(anchorId: anchor.uid,
                                                                    page: 1, pageSize: 20) else { return }
                    let albums = page.items.map {
                        (albumId: $0.id, title: $0.title, trackCount: Int($0.trackCount))
                    }
                    _ = LocalStore.recordAnchorSnapshot(uid: anchor.uid,
                                                        name: anchor.name.isEmpty ? "主播" : anchor.name,
                                                        albums: albums)
                }
            }
            await group.waitForAll()
        }
        // 检查完再回读一次（recordAnchorSnapshot 在子任务里跑，主线程这里只是重新取快照）
        updates = LocalStore.loadAnchorUpdates()
    }
}
