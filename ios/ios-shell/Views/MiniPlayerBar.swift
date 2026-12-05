import SwiftUI

/// 迷你播放条（系统托管版）。
///
/// 定位原则（v1.4.1 重写）：**壳层不再量 TabBar 高度**。
///   - iOS 26+：作为 `tabViewBottomAccessory` 的配件由 TabView 托管，
///     系统把它贴在悬浮 TabBar 正上方，TabBar 收缩时自动内联；
///   - iOS 17–25：由调用方放进 `.safeAreaInset(edge: .bottom)`，系统自动抬内容区。
///
/// 为什么删掉原来那套 `UIApplication` 扩展：
///   1) `UITabBar.bounds.height` 是容器高度，iOS 26 真正画出来的胶囊是私有视图
///      `_UITabBarPlatterView`，两者不等 —— 这是"迷你条和 TabBar 之间有空隙"的根因；
///   2) 容器高度里已经含底部安全区，外面又加了一次 `safeAreaInsets.bottom`，安全区算两遍；
///   3) `connectedScenes.first` 在分屏/多窗口下不一定拿到当前窗口。
/// 现在这三处全部删除，位置完全由系统决定。
///
/// 注意：本视图**不**再自带胶囊背景与圆角描边 ——
/// iOS 26 的底部配件由系统套一层 Liquid Glass 壳，自带背景会叠成两层玻璃。
struct MiniPlayerBar: View {
    @ObservedObject private var player = Player.shared

    /// 唯一高度常量：封面 40 + 上下各 8 + 圆角描边余量 4。
    /// 尺寸唯一来源：BottomDock 用 overlay 挂迷你条时，高度读的就是这个常量。
    static let barHeight: CGFloat = 60

    /// 收起状态：用户点箭头把条收成右侧一个小胶囊，免得挡内容。记住选择。
    @AppStorage("ting.minibar.collapsed.v1") private var collapsed = false

    var body: some View {
        if shouldShow {
            if collapsed {
                collapsedPill
            } else {
            HStack(spacing: 10) {
                cover
                VStack(alignment: .leading, spacing: 2) {
                    Text(player.nowPlaying)
                        .font(.subheadline).lineLimit(1)
                    Text(player.currentBookCard?.title ?? " ")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }

                Spacer(minLength: 8)

                // v1.4.4：删掉条内 play/pause 圆钮。
                // 底部 dock 中间已经有一个播放键，条里再放一个就是两个入口做同一件事，
                // 用户截图明确反馈「重复」。播放/暂停统一由 dock 中间键承担。
                // 条内只保留「快进」——它和中间键不是同一动作。

                // 【2026-11-28】用户反馈：条里只有「+10 秒」，没有「-10 秒」也没有播放/暂停，
                // 想暂停还得点进去。现在补全成「-10 / 播放暂停 / +10」三键，
                // 点空白区域仍然进播放页。
                Button {
                    player.skip(false)
                } label: {
                    Image(systemName: "gobackward.\(skipSeconds)")
                        .font(.system(size: 17))
                        .frame(width: 34, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!player.canSeek)
                .opacity(player.canSeek ? 1 : 0.35)
                .accessibilityLabel("后退 \(skipSeconds) 秒")

                Button {
                    if player.state == .playing { player.pause() } else { player.resume() }
                } label: {
                    Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 38, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.state == .playing ? "暂停" : "播放")

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { collapsed = true }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 28, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起播放条")

                Button {
                    player.skip(true)
                } label: {
                    Image(systemName: "goforward.\(skipSeconds)")
                        .font(.system(size: 17))
                        .frame(width: 34, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!player.canSeek)
                .opacity(player.canSeek ? 1 : 0.35)
                .accessibilityLabel("快进 \(skipSeconds) 秒")
            }
            // 高度由内容内在尺寸决定（封面 40 + 上下 8 = 56），
            // 不再用 frame(height:) 写死：写死之后外层再加 padding 就比 56 高，
            // dock 那边按 56 预留 → 两段叠在一起（用户截图蓝圈）。
            // 高度锁死 60：dock 里 MiniPlayerBar().frame(height: 60) 与这里必须一致，
            // 否则「条底 + 间隙 == 胶囊顶」不成立（组件内外各算一次高度就会重叠）。
            .frame(height: Self.barHeight)
            .padding(.horizontal, 10)
            // [2026-12-05] 玻璃底/描边从 BottomDock 挪进组件内：
            // 收起态要的是右侧一个小胶囊，外层再画一条整宽玻璃底就不紧凑了。
            .background(
                RoundedRectangle(cornerRadius: Layout.radiusBar, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.radiusBar, style: .continuous)
                    .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
            .onTapGesture { player.showFullScreen = true }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("展开播放页")
            .modifier(MiniBarLog())
            }
        }
    }

    /// 收起后的小胶囊：只留封面 + 播放/暂停 + 展开箭头
    private var collapsedPill: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
        HStack(spacing: 6) {
            cover
            Button {
                if player.state == .playing { player.pause() } else { player.resume() }
            } label: {
                Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 32, height: Layout.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.state == .playing ? "暂停" : "播放")
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { collapsed = false }
            } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 28, height: Layout.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开播放条")
        }
        .padding(.horizontal, 8)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onTapGesture { player.showFullScreen = true }
        .modifier(MiniBarLog())
        }
    }

    private var cover: some View {
        // 迷你条每次播放进度刷新都会重建：CoverImage 只在地址变化时才重新取图，
        // 内存缓存直接命中，不会像以前那样反复触发图片加载。
        CoverImage(player.currentBookCard?.coverUrl ?? "", cornerRadius: Layout.radiusThumb)
            .frame(width: Layout.miniBarCover, height: Layout.miniBarCover)
    }

    private var skipSeconds: Int {
        let s = LocalStore.loadPlayPrefs().seekSeconds
        return s > 0 ? s : 10
    }

    /// Player 是 @Published 的 ObservableObject：状态一变 body 自己重算。
    /// error 保留：否则用户收起播放页后就再也找不到重试入口。
    private var shouldShow: Bool {
        switch player.state {
        case .playing, .paused, .loading, .error: return !player.nowPlaying.isEmpty
        case .stopped: return false
        }
    }
}

/// 迷你条的进出日志：只在真的挂上/卸载时打，避免 body 每帧重算都刷屏
private struct MiniBarLog: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { CrashLog.write("UI", "mini appear") }
            .onDisappear { CrashLog.write("UI", "mini disappear") }
    }
}
