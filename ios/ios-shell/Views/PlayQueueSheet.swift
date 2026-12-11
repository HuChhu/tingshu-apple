import Foundation
import SwiftUI

// MARK: - 三页共用的一套行规格（播放队列 / 书签 / 关注主播）

/// 这三页是同一批做的，一开始各写各的：行高 44 / 56 / 不设，左右内边距 12 / 16 / 20，
/// 圆角 8 / 12 / full 混着用。同一个 App 里三张列表各行其是，翻页时左边缘会「跳一条」。
///
/// 现在收敛成一份规格：三页都只引用这里的常量，改一处三页一起动。
/// 数值本身全部来自设计令牌（DS.Space / DS.Radius / Layout），这里只是把它们按
/// 「列表行」这一层组装起来，不新增任何魔法数字。
///
/// 真要落进 DesignTokens 的话，得由 DS 的负责人合并 —— 本轮不动别人的文件。
enum PanelRow {
    /// 全站首列竖线：Layout.hPadding == DS.Space.l（书架 / 下载页 / 这三页都从这里起步）
    static let leading = DS.Space.l
    static let trailing = DS.Space.l
    /// 行内上下留白：8（配合 minHeight 64 = 48 首列 + 8×2，正好一行）
    static let vertical = DS.Space.s
    /// 首列尺寸：与书架/下载页缩略图同一档（Layout.thumbRow = 48）
    static let thumb: CGFloat = Layout.thumbRow
    /// 行最小高度：三页统一 64。内容更多时按内容长，不裁字。
    static let minHeight: CGFloat = 64
    /// 行内元素间距：12
    static let gap = DS.Space.m
    /// 首列方块的圆角：DS.Radius.s（8）。它离卡片边缘正好 DS.Space.xs（4），
    /// 于是卡片圆角 = 8 + 4 = 12 —— 内外两圈圆角同心（规范铁律 3，用 DS.Radius.concentric 现算）。
    static let inner = DS.Radius.s
    /// 块级圆角默认档：= 12（内 8 + 默认内边距 4），供高亮块 / 动作块使用；
    /// 卡片按各自实际内边距用 `DS.Radius.concentric(inner:padding:)` 现算（见 PanelCard.padding）。
    static let corner = DS.Radius.concentric(inner: inner, padding: DS.Space.xs)
    /// 列表行 inset：三页共用，保证左边缘是一条竖线
    static var insets: EdgeInsets {
        EdgeInsets(top: vertical, leading: leading, bottom: vertical, trailing: trailing)
    }
    /// 行出现时的交错间隔（规范：25ms）
    static let stagger: Double = 0.025
}

/// 三页统一的卡片外壳：surface 底 + 同心圆角 + 双层透明阴影。
///
/// 规范 2.3：分层用**多层透明阴影**，不用 1px 灰线。卡片列表页（书签 / 关注主播）
/// 因此没有分隔线，靠主投影（浮起）+ 接触阴影（贴住）把行分开。
struct PanelCard<Content: View>: View {
    private let content: Content
    /// 卡片实际内边距：只参与外圆角的同心计算，不在这里再加一层 padding
    /// （内边距由各调用点按自己的行规格加）。默认 4 是历史值 8+4=12，
    /// 不传参数的旧调用点视觉逐字不变。
    private let padding: CGFloat
    /// 两条阴影一次取好，避免每次渲染都重建结构体
    private let shadow = DS.Glass.shadow()

    init(padding: CGFloat = DS.Space.xs, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.concentric(inner: PanelRow.inner, padding: padding),
                                 style: .continuous)
                    .fill(DS.Palette.surface)
            )
            .shadow(color: shadow.main.color, radius: shadow.main.radius, y: shadow.main.y)
            .shadow(color: shadow.contact.color, radius: shadow.contact.radius, y: shadow.contact.y)
    }
}

/// 左滑删除（规范 3.5 · 张力阈值）—— 书签 / 关注主播两页共用。
///
/// 为什么不用系统的 .swipeActions：它把「拖动进度」完全藏在系统手势里，
/// 既拿不到 1:1 的位移，也没法在越过阈值的那一刻做确认反馈 —— 用户只能靠试。
/// 而且 ScrollView + LazyVStack 的卡片列表里 .swipeActions 根本不生效。
///
/// 这里自己跟手：手指移多少行就移多少（到头即停），越过 threshold 的那一帧
/// 底色直接换成主题色（不是渐变）、图标弹簧放大 —— 这是「已锁定」的确认；
/// 松手过阈值就执行，没过就按「后缘曲线」弹回去（比去程慢一档，手感有重量）。
struct PanelSwipeRow<Content: View>: View {
    /// 动作名（「删除」/「取消关注」）：既显示在动作块上，也做无障碍动作名
    let label: String
    let systemImage: String
    let action: () -> Void
    private let content: Content

    /// 【2026-12-09 指针取消修复】committed 是「已提交的位移」，live 是手势进行中的位移。
    /// 以前 offset 是单个 @State，只在 onEnded 里复位 —— 手势被系统打断时
    /// onEnded 不触发（来电、滚动容器接管、导航手势抢走），行就永久卡在半滑开状态。
    /// 现在位移 = committed + live，live 用 @GestureState（手势结束/被打断都会自动归零）。
    @State private var committed: CGFloat = 0
    @GestureState private var live: CGFloat = 0
    @State private var latched = false

    /// 当前总位移（只读组合值）
    private var offset: CGFloat { committed + live }
    /// 本次手势是否已经判定为「横向」。判定前不做位移，判定后也不回头 ——
    /// 否则「先往左划一段、再改成往上滑」会在 onEnded 带着非零 offset 直接误删。
    @State private var horizontal = false
    /// 防重复执行：拖到底再点一下动作块，fire() 只会生效一次
    @State private var fired = false

    /// 锁定阈值：约两个动作块的宽度，够长到不会误触，又短到一根手指能划到
    private let threshold: CGFloat = 96
    /// 最大位移：到头即停，行不会被拖出屏幕
    private let maxTravel: CGFloat = 128

    init(label: String, systemImage: String,
         action: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.label = label
        self.systemImage = systemImage
        self.action = action
        self.content = content()
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            // 底层动作块：静止时隐藏，一开始左滑就露出来
            HStack(spacing: DS.Space.xs) {
                Image(systemName: systemImage)
                    .font(DS.Font.footnote)
                    // 越阈值才放大：缩放走快弹簧，不跟位移一起插值（否则「弹」得不干脆）
                    .scaleEffect(latched ? 1.18 : 1)
                Text(label)
                    .font(DS.Font.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(DS.Palette.onPrimary)
            .frame(width: maxTravel)
            .frame(maxHeight: .infinity)
            .background(latched ? DS.Palette.primary : DS.Palette.error,
                        in: RoundedRectangle(cornerRadius: PanelRow.corner, style: .continuous))
            .opacity(offset < -1 ? 1 : 0)
            .contentShape(Rectangle())
            .onTapGesture { fire() }
            .accessibilityHidden(true)

            // 不在这里给 content 加底色/裁剪：卡片本身（PanelCard）就是不透明的，
            // 滑到哪都会盖住动作块；再加一层 clipShape 会把卡片的双层阴影一起切掉。
            content
                .offset(x: offset)
                // simultaneousGesture：不抢滚动容器的纵向滑动，也不抢卡片自身的点击
                .simultaneousGesture(drag)
        }
        .accessibilityAction(named: Text(label)) { fire() }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            // 【2026-12-09 指针取消】手势进行中的位移只写 @GestureState（live）。
            // 系统打断（来电/滚动容器接管/导航手势抢走）时 SwiftUI 会自动把它归零，
            // 于是行自己弹回原位 —— 不再出现「卡在半滑开」的僵尸状态。
            // onEnded 里才把最终值落到 committed（@State，持久）。
            .updating($live) { value, state, _ in
                // 方向未判定时不产生位移（纵向完全留给滚动容器）
                guard horizontal || abs(value.translation.width) > abs(value.translation.height) + 4 else {
                    state = 0
                    return
                }
                // 1:1 跟手，只往左，到头即停
                state = max(-maxTravel, min(0, value.translation.width))
            }
            .onChanged { value in
                if !horizontal {
                    // 方向锁定：横向要比纵向多 4pt 才算「在滑行」，纵向完全留给滚动容器。
                    // 判定一次之后不再改口 —— 一次手势只属于一个方向，避免斜着划时两头都动。
                    guard abs(value.translation.width) > abs(value.translation.height) + 4 else { return }
                    horizontal = true
                }
                let nowLatched = -offset >= threshold
                guard nowLatched != latched else { return }
                withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.snappy)) {
                    latched = nowLatched
                }
            }
            .onEnded { value in
                let wasHorizontal = horizontal
                horizontal = false
                let settled = max(-maxTravel, min(0, value.translation.width))

                // 【2026-12-09 速度连续性】松手时把手指的初速度注入回弹动画。
                // 全仓此前 predictedEndTranslation 是 0 命中 —— 甩得再快，回弹也是固定时长，
                // 手感像「塑料」。现在按预测终点与当前点的差算速度：
                //   vRaw = (预测终点 − 当前点) / 本次位移  （归一化倍数，不是 pt/s）
                // 判据（pt/s）：
                //   · < 300：当成「想反悔」，直接回 0，不吃速度
                //   · 300–1200：按方向落位，速度注入
                //   · ≥ 1200：直接落位，速度钳到上限 3.0（防甩飞）
                let travel = max(1, abs(value.translation.width))
                let predicted = value.predictedEndTranslation.width
                let vPtPerSec = (predicted - value.translation.width) * 60   // 假设一帧 ~16.7ms
                let vNorm = min(3.0, abs(vPtPerSec) / travel / 60 * 60)
                let fastFlick = abs(vPtPerSec) >= 1200
                let wantsBack = abs(vPtPerSec) < 300

                // 只有「真正按横向划过」的手势才有资格触发动作；纵向滑动一律弹回，不删任何东西
                let passed = wasHorizontal && !wantsBack && (-settled >= threshold || fastFlick)
                if passed {
                    fire()
                } else {
                    // 没到阈值：回弹继承手的初速度（甩回去会更快，慢慢拖会慢慢回）
                    let anim = wantsBack
                        ? DS.Motion.smooth
                        : DS.Motion.velSpring(initialVelocity: vNorm)
                    withAnimation(DS.Motion.adaptiveNonNil(anim)) {
                        committed = 0
                        latched = false
                    }
                }
            }
    }

    private func fire() {
        guard !fired else { return }     // 拖到底之后再点一下动作块：只执行一次
        fired = true
        // 【2026-12-09 触觉】删除/取消关注是不可逆操作，给一下警告级反馈。
        // 用 UINotificationFeedbackGenerator 而不是 sensoryFeedback：
        // 这里在动作执行瞬间触发，不绑定任何 @State，用命令式更直接、不引入额外状态。
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
            committed = -maxTravel
            latched = true
        }
        // 让「滑到底」先跑完再执行：直接删会让卡片瞬间消失，看着像闪了一下
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            action()
            committed = 0
            latched = false
            fired = false
        }
    }
}

/// 三页统一的空态：图标 + 标题 + 说明，全部用 DS 令牌画。
///
/// 为什么不用 ContentUnavailableView：它的字号/间距是系统给的，三页并排时和上面的
/// 行规格对不齐（图标 52pt、标题和说明之间 8pt，和 PanelRow 的节奏不是一个网格）。
/// 这里画一遍，保证三页长得一模一样，也让「减弱动态效果」只有一处降级逻辑。
struct PanelEmptyState: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: PanelRow.gap) {
            Image(systemName: icon)
                .font(DS.Font.hero)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .accessibilityHidden(true)
            Text(title)
                .font(DS.Font.title)
                .foregroundStyle(DS.Palette.onSurface)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(DS.Font.footnote)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, DS.Space.xxl)
        .padding(.vertical, DS.Space.xxxl)
        .accessibilityElement(children: .combine)
    }
}

/// 待播列表（播放队列）面板。
///
/// 队列 = 用户显式排的「接下来听什么」，优先级高于章节顺序：
/// 自然播完 / 点「下一集」时，先取游标之后的第一条；队列空了才回落章节顺序。
///
/// 这个面板**只做一件事**：读 Player 的队列快照 + 下发增删改。
/// 起播一律交给 Player.playQueueItem（→ playEpisode 唯一入口），
/// 面板自己绝不碰 AVQueuePlayer（原因写在 Player 里那段「关键风险」注释）。
///
/// 视觉（本轮对齐）：
/// · 行规格走 PanelRow，和书签 / 关注主播共用同一左边缘、同一行高、同一圆角档；
/// · 面板内容随行数呼吸（DS.Motion.smooth），空态 ↔ 列表之间只淡入淡出，不留残影；
/// · 行按 25ms 交错淡入，当前播放行的高亮块用 matchedGeometryEffect 跟着游标滑；
/// · 全部动效走 DS.Motion.adaptive，系统开「减弱动态效果」时统一降级成 150ms 淡入。
struct PlayQueueSheet: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var player: Player
    /// 选中一集：由宿主决定「关面板还是留在面板上」（播放页关，和其它面板一致）
    let onSelect: (LocalStore.PlayQueueItem) -> Void
    /// 【D1】嵌进别的面板（章节面板的「待播列表」段）时为 true：
    /// 去掉自己的顶部留白和大标题，避免和宿主面板的标题叠成两层。
    /// 默认 false：单独打开时外观和原来一模一样，现有调用点不受影响。
    var embedded: Bool = false

    /// 当前行高亮块的共享坐标：游标一变，块从旧行滑到新行，而不是「灭一个亮一个」。
    @Namespace private var highlightNS
    /// 行入场动画的开关：先 false，第一帧后再翻 true，行才会「淡进来」
    @State private var rowsAppeared = false
    /// 已从列表隐藏、但还没落盘的 trackId（撤销窗口内）。落盘推迟到撤销条过期。
    @State private var hiddenTracks: Set<Int64> = []

    private var rows: [LocalStore.PlayQueueItem] { player.playQueue.rows }
    /// 列表实际渲染的行：滤掉撤销窗口内被隐藏的项
    private var visibleRows: [LocalStore.PlayQueueItem] {
        rows.filter { !hiddenTracks.contains($0.trackId) }
    }
    /// 正在播的那一集在队列里的下标；-1 = 当前这一集不在队列里
    private var cursor: Int { player.playQueue.cursor }
    private var playedCount: Int { cursor < 0 ? 0 : cursor + 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            // 空态 ↔ 列表：只在两者之间淡入淡出（规范：不留重影），高度变化用呼吸曲线
            if player.queueIsEmpty {
                PanelEmptyState(icon: "list.number",
                                title: "从专辑页长按章节可加入队列",
                                message: "「加入队列」排在末尾，「下一集播放」插到下一集的位置。")
                    .transition(panelSwap)
            } else {
                queueList
                    .transition(panelSwap)
            }
        }
        // 【D1】嵌入时宿主面板自己已经留过顶部空白了，这里不能再垫 16pt
        .padding(.top, embedded ? 0 : DS.Space.l)
        .background(DS.Palette.surfaceBright.ignoresSafeArea())
        // 面板高度随内容呼吸：行数/空态一变，容器按 islandBreathe 重新贴合，而不是硬跳
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.smooth), value: player.queueIsEmpty)
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.smooth), value: rows.count)
        // 面板里没有底栏：撤销条贴着面板底部 16pt
        .undoBar(bottomInset: DS.Space.l, owner: "play-queue")
        .onDisappear { UndoCenter.shared.flush() }
        // 面板里是长列表 + 拖动手势：动态字号收到 accessibility5 为止，避免行高失控到拖不动
        .dynamicTypeSize(...DynamicTypeSize.accessibility5)
        .task {
            // 第一帧先让行处于「未出现」，下一拍再翻 true —— 这样才有交错淡入
            rowsAppeared = false
            try? await Task.sleep(nanoseconds: 16_000_000)
            rowsAppeared = true
        }
    }

    /// 空态 ↔ 列表的换场（规范铁律：旧内容在前 30% 淡出完，新内容过 50% 才淡入 → 不重影）。
    /// 移除固定走 reduced（150ms 淡出，够快，不会和新内容叠在一起）；
    /// 插入用 islandBreathe 并延后 120ms，等旧的先退干净。
    /// 减弱动态效果时两段都退化成 150ms 淡变，但延后仍然保留 —— 少了它就会「闪一下」。
    private var panelSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(DS.Motion.adaptive(DS.Motion.smooth)?.delay(0.12)),
            removal: .opacity.animation(DS.Motion.reduced)
        )
    }

    // MARK: - 顶部：正在播放（N 集）+ 倒序 / 清空

    private var header: some View {
        VStack(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                // 【D1】嵌入时不重复出大标题（宿主面板顶上已经有「章节与队列」+ 分段控件）；
                // 倒序 / 清空两枚按钮留在原位（靠下面的 Spacer 顶到右边）。
                // 【包E】嵌入时左侧换成次级字「待播 N 集」：原先只剩 Spacer，用户在「待播列表」段
                // 看不到还剩几集；信息量与「本书章节」段的「目录 X/Y章」对齐。
                if !embedded {
                    Text("正在播放（\(player.queuePendingCount) 集）")
                        .font(DS.Font.title)
                        .foregroundStyle(DS.Palette.onSurface)
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                        .minimumScaleFactor(0.8)
                } else {
                    Text("待播 \(player.queuePendingCount) 集")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
                }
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
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                if !player.currentBookTitle.isEmpty {
                    Text("· \(player.currentBookTitle)")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                }
                Spacer(minLength: 0)
                if playedCount > 0 {
                    Text("已播 \(playedCount)")
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
        }
        .padding(.horizontal, PanelRow.leading)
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
        // 禁用态不该「突然」变灰：和行高亮用同一条弹簧，观感一致
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.snappy), value: enabled)
    }

    // MARK: - 列表

    private var queueList: some View {
        List {
            Section {
                // id 用 element.id（= trackId，加入时已按它去重）：拖动排序后行身份不变，
                // 用下标当 id 会让「拖动的一瞬间整行重建」，手势直接断掉。
                ForEach(Array(visibleRows.enumerated()), id: \.element.id) { pair in
                    row(pair.element, index: pair.offset)
                        .listRowInsets(PanelRow.insets)
                        .listRowBackground(Color.clear)
                        // 行入场：按 25ms 交错淡入（规范 1.6）；减弱动态效果时降级为 150ms 无错峰
                        .opacity(rowsAppeared ? 1 : 0)
                        .animation(appearAnimation(index: pair.offset), value: rowsAppeared)
                }
                // 长按拖动排序：iOS 16+ 起 List + onMove 不需要进编辑模式也能拖，
                // 所以这里**不**强开 editMode —— 强开会把「左滑删除」换成红色减号，两个手势只剩一个。
                .onMove { from, to in
                    player.moveInQueue(from: from, to: to)
                }
                // 左滑删除（标准 swipe actions，非编辑模式下就是「左滑 → 删除」）
                .onDelete { offsets in
                    // offsets 是相对「当前渲染的那份」给的：先落成 trackId，再按 trackId 处理
                    let visible = visibleRows
                    let doomed = offsets.compactMap { visible.indices.contains($0) ? visible[$0].trackId : nil }
                    guard !doomed.isEmpty else { return }
                    withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                        hiddenTracks.formUnion(doomed)
                    }
                    UndoCenter.shared.show(
                        kind: "queue", noun: "队列项", owner: "play-queue",
                        commit: {
                            for trackId in doomed {
                                player.removeFromQueue(trackId: trackId)
                                hiddenTracks.remove(trackId)
                            }
                        },
                        undo: {
                            withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.smooth)) {
                                for trackId in doomed { hiddenTracks.remove(trackId) }
                            }
                        })
                }
            } header: {
                Text("长按拖动排序 · 左滑删除")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .textCase(nil)
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(DS.Space.s)
        .scrollContentBackground(.hidden)
        .listRowSeparatorTint(DS.Palette.outline)
    }

    /// 行入场：25ms 一格，最多错峰 12 行（再多就都同时进，别让用户等动画）。
    /// 减弱动态效果时 DS.Motion.adaptiveNonNil 会换成 150ms 淡入 —— 不硬切、也不拖。
    private func appearAnimation(index: Int) -> Animation {
        DS.Motion.adaptiveNonNil(.easeOut(duration: 0.22)
            .delay(min(Double(index), 12) * PanelRow.stagger))
    }

    private func row(_ item: LocalStore.PlayQueueItem, index: Int) -> some View {
        let isCurrent = (index == cursor)
        let isPlayed = cursor >= 0 && index < cursor
        return Button {
            // 正在播的这一集点了没意义（重播会从头再来）：用动作里的 guard 拦，
            // 不要用 .disabled —— 整行 disabled 会连同长按拖动排序/左滑一起按死。
            guard !isCurrent else { return }
            onSelect(item)
        } label: {
            HStack(spacing: PanelRow.gap) {
                // 首列：和书架/下载页同一尺寸、同一左边缘的方块（不是纯序号，避免「缩进比别的页少一截」）
                thumb(item, isCurrent: isCurrent)
                VStack(alignment: .leading, spacing: DS.Space.xs) {
                    Text(item.title)
                        .font(DS.Font.title)
                        .foregroundStyle(isCurrent ? DS.Palette.primary : DS.Palette.onSurface)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: DS.Space.s) {
                        Text("第 \(item.index) 集")
                        if let d = durationText(item.durationMs) {
                            Text(d).monospacedDigit()
                        }
                    }
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    if !item.playable {
                        // 不可播的集留在队列里只会播到一半停住：面板里直接标出来
                        Text(item.hint.isEmpty ? "不可播" : item.hint)
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.warning)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: DS.Space.s)
                Image(systemName: isCurrent ? "waveform" : (isPlayed ? "checkmark.circle" : "line.3.horizontal"))
                    .font(DS.Font.footnote)
                    .foregroundStyle(isCurrent ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
            }
            .frame(minHeight: PanelRow.minHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 当前行高亮块：用 matchedGeometryEffect 让它跟着游标「滑」过去；
        // 旧行不是「先灭再亮」，所以不会有重影（规范 1.7 的连续性要求）。
        .background {
            if isCurrent {
                RoundedRectangle(cornerRadius: PanelRow.corner, style: .continuous)
                    .fill(DS.Palette.primaryContainer)
                    .matchedGeometryEffect(id: "queueCurrentHighlight", in: highlightNS)
            }
        }
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.capsuleLead), value: cursor)
        .opacity(isPlayed ? 0.5 : 1)
        .accessibilityLabel(accessibilityText(item, isCurrent: isCurrent, isPlayed: isPlayed))
        // 【无障碍 2026-12-09】「正在播」原来只靠高亮块，读屏会念成「变暗」。
        // 补 isSelected，VoiceOver 才会正确报「已选中」。
        .accessibilityAddTraits(isCurrent ? AccessibilityTraits.isSelected : [])
    }

    /// 首列方块：当前行填主色容器 + 波形，其余填占位色 + 集号
    private func thumb(_ item: LocalStore.PlayQueueItem, isCurrent: Bool) -> some View {
        RoundedRectangle(cornerRadius: PanelRow.inner, style: .continuous)
            .fill(isCurrent ? DS.Palette.primaryContainer : DS.Palette.skeletonFill)
            .frame(width: PanelRow.thumb, height: PanelRow.thumb)
            .overlay {
                Text("\(item.index)")
                    .font(DS.Font.caption)
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? DS.Palette.primary : DS.Palette.onSurfaceVariant)
            }
    }

    private func accessibilityText(_ item: LocalStore.PlayQueueItem,
                                   isCurrent: Bool, isPlayed: Bool) -> String {
        var parts = ["第 \(item.index) 集", item.title]
        if isCurrent { parts.append("正在播放") } else if isPlayed { parts.append("已播") }
        if !item.playable { parts.append(item.hint.isEmpty ? "不可播" : item.hint) }
        return parts.joined(separator: "，")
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
