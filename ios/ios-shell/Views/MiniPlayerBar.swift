import SwiftUI

/// 条件玻璃：只在「自绘玻璃」的档位套 DS.Glass（配件档由系统托盘画，不能再叠一层）。
/// 它只是按开关调用全 App 唯一的 dsGlass 入口，**不含任何配方数值**（LG6 收敛后唯一实现是 DS.Glass）。
private struct MiniGlass: ViewModifier {
    let enabled: Bool
    let material: DS.Glass.Material
    let radius: CGFloat
    var tint: Color? = nil

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.dsGlass(material, radius: radius, tint: tint)
        } else {
            content
        }
    }
}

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
/// 玻璃底与描边：**组件自带**（收起态要是右侧一个小胶囊，外层画整宽玻璃底就不紧凑了）。
/// 但 iOS 26 的 tabViewBottomAccessory 由系统套一层 Liquid Glass 壳，那里必须传
/// drawsOwnGlass: false 关掉组件自己的底，否则会叠成两层玻璃（F5 F1-b/F1-c）。
struct MiniPlayerBar: View {
    @ObservedObject private var player = Player.shared

    /// 是否由组件自己画玻璃底 + 描边。默认 true（自绘 dock / safeAreaInset 档）；
    /// 系统配件档（tabViewBottomAccessory）传 false，玻璃交给系统，避免双层。
    var drawsOwnGlass: Bool = true

    /// 唯一高度常量：封面 40 + 上下各 8 + 圆角描边余量 4。
    /// 尺寸唯一来源：BottomDock 用 overlay 挂迷你条时，高度读的就是这个常量。
    static let barHeight: CGFloat = 60

    /// 收起态小胶囊高度：BottomDock 的预留高度要跟着它变（F1 低3），所以放这里当唯一来源。
    static let collapsedHeight: CGFloat = 48
    /// 收起态圆角（规范 §8：24pt；DS 里没有 24 这一档，用 xl−4 表达，不写裸数字）
    static let collapsedRadius: CGFloat = DS.Radius.xl - 4
    /// 封面尺寸（规范 §8：44×44；60 高的条里上下各 8 正好）
    static let coverSize: CGFloat = 44

    /// 收起状态：用户点箭头把条收成右侧一个小胶囊，免得挡内容。记住选择。
    @AppStorage("ting.minibar.collapsed.v1") private var collapsed = false
    /// 实验：真液态玻璃（Metal layerEffect）。默认关 —— 见 glassBackdrop 的性能说明。
    @AppStorage("ting.glass.experimental.v1") private var glassExperimental = false

    /// 显式 init：类里有 private 的 @ObservedObject/@AppStorage 时，合成出来的 memberwise init
    /// 会跟着变成 private，别的文件就构造不了 MiniPlayerBar(drawsOwnGlass:)。这里只开放这一个参数。
    init(drawsOwnGlass: Bool = true) {
        self.drawsOwnGlass = drawsOwnGlass
    }

    var body: some View {
        if shouldShow {
            if collapsed {
                collapsedPill
            } else {
            ZStack {
                if drawsOwnGlass { glassBackdrop(radius: DS.Radius.xl) }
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
                        .font(DS.Font.body)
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
                    // 【LG2】播放键 = 主色 tinted 玻璃（规范 §8），不是纯色圆；40pt 圆 + 44pt 热区
                    Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                        .font(DS.Font.title)
                        .foregroundStyle(DS.Palette.onPrimaryContainer)
                        .frame(width: 40, height: 40)
                        // 【LG6】主色 tinted 玻璃：DS.Glass 的唯一入口 + tint 参数（不再自己配渐变）
                        .modifier(MiniGlass(enabled: drawsOwnGlass,
                                            material: .control,
                                            radius: DS.Radius.full,
                                            tint: DS.Palette.primaryContainer))
                        .background {
                            // 配件档（系统托底玻璃）时只留主色底，不叠材质
                            if !drawsOwnGlass { Circle().fill(DS.Palette.primaryContainer) }
                        }
                        .frame(width: Layout.hitTarget, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.state == .playing ? "暂停" : "播放")

                Button {
                    // 【F1 中2】令牌动画：减弱动态效果时降级为无动画
                    withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { collapsed = true }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(DS.Font.footnote.weight(.semibold))
                        .frame(width: 28, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起播放条")

                Button {
                    player.skip(true)
                } label: {
                    Image(systemName: "goforward.\(skipSeconds)")
                        .font(DS.Font.body)
                        .frame(width: 34, height: Layout.hitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!player.canSeek)
                .opacity(player.canSeek ? 1 : 0.35)
                .accessibilityLabel("快进 \(skipSeconds) 秒")
            }
                .padding(.horizontal, DS.Space.gapTitle)
            }
            // 高度锁死 60：dock 里 MiniPlayerBar().frame(height: 60) 与这里必须一致，
            // 否则「条底 + 间隙 == 胶囊顶」不成立（组件内外各算一次高度就会重叠）。
            .frame(height: Self.barHeight)
            // 【MG3】真液态玻璃：ZStack 里「底板在下、内容在上」——layerEffect 采样它下面已渲染的页面，
            // 不能写在 .background(...) 里（那样采样不到）。配件档由系统托底，整块跳过（drawsOwnGlass）。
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
        ZStack {
            // 【MG3】底板在下、内容在上（layerEffect 采样下方已渲染的页面；不能放 .background）
            if drawsOwnGlass { glassBackdrop(radius: Self.collapsedRadius) }
        HStack(spacing: 6) {
            cover
            Button {
                if player.state == .playing { player.pause() } else { player.resume() }
            } label: {
                Image(systemName: player.state == .playing ? "pause.fill" : "play.fill")
                    .font(DS.Font.callout.weight(.semibold))
                    .frame(width: 32, height: Layout.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.state == .playing ? "暂停" : "播放")
            Button {
                withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { collapsed = false }
            } label: {
                Image(systemName: "chevron.up")
                    .font(DS.Font.footnote.weight(.semibold))
                    .frame(width: 28, height: Layout.hitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开播放条")
        }
        .padding(.horizontal, DS.Space.s)
        }
        .frame(height: Self.collapsedHeight)
        // 【MG3】收起态同样用真液态玻璃（圆角 24 = DS.Radius.xl − 4，规范 §8）
        .contentShape(Rectangle())
        .onTapGesture { player.showFullScreen = true }
        .modifier(MiniBarLog())
        }
    }

    /// 玻璃底板：必须垫在**内容之下、页面之上**。
    ///
    /// 【P1 2026-12-07 性能回退】真液态玻璃（layerEffect）默认**关闭**，走零 GPU 的 dsGlass。
    /// 原因：迷你条 + dock 两块常驻底部，每帧每像素十几次纹理采样，滚动时掉帧明显（用户反馈「非常卡」）。
    /// 想要真玻璃的用户可以在「设置 → 实验性功能」里打开（ting.glass.experimental.v1）。
    @ViewBuilder
    private func glassBackdrop(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.clear)
        if glassExperimental {
            // 【Y1】同 dock：强折射 + 低磨砂，才看得到边缘弯折
            shape.liquidGlass(radius: radius, strength: 0.5, dispersion: 0.12, frost: 0.12, tint: .clear)
        } else {
            shape.dsGlass(.container, radius: radius)
        }
    }

    private var cover: some View {
        // 迷你条每次播放进度刷新都会重建：CoverImage 只在地址变化时才重新取图，
        // 内存缓存直接命中，不会像以前那样反复触发图片加载。
        // 【LG2】封面 44×44 + 1pt 白色描边（0.2 透明）：让封面与玻璃有边界，不然贴在一起糊成一片
        CoverImage(player.currentBookCard?.coverUrl ?? "", cornerRadius: Layout.radiusThumb)
            .frame(width: Self.coverSize, height: Self.coverSize)
            .overlay(
                RoundedRectangle(cornerRadius: Layout.radiusThumb, style: .continuous)
                    .strokeBorder(DS.Palette.coverRing, lineWidth: 1)
            )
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
