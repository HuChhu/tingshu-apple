import Foundation
import SwiftUI
import UIKit
import MediaPlayer

/// 沉浸式海报播放页。所有视觉数据均来自 Player 的字符串/标量快照。
struct PlayerView: View {
    @ObservedObject private var player = Player.shared
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// 「减弱动态效果」：所有 FLIP / 呼吸 / 状态闭环统一降级为 DS.Motion.reduced（150ms 淡入淡出），
    /// 不是直接砍掉动画 —— 硬切比有过渡更糟。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 传输键图标槽边长：随正文字号缩放（AX 下 24pt 会切掉放大后的图标，下面的文字也会被压成一行）
    @ScaledMetric(relativeTo: .body) private var transportIconSlot: CGFloat = 24
    @State private var dragValue: Double?
    @State private var activeSheet: PlayerSheet?
    /// 定时面板的三种模式：按时间 / 按章节 / 播完本集。
    private enum PreviewSleepMode: Hashable {
        case time, chapters, episodeEnd
    }
    @State private var sleepMode: PreviewSleepMode = .time
    @AppStorage("dsh.tingshu.sleep.fadeOut.v1") private var sleepFadeOut = false
    @State private var sleepHours = 0
    @State private var sleepMinutes = 30
    @State private var sleepChapters = 3
    @State private var speedDraft = 1.0
    @State private var volumeDraft = 0.0
    // 播放设置（跳过片头片尾）
    @State private var skipIntroDraft = 0
    @State private var skipOutroDraft = 0
    @State private var skipUseGlobal = true
    @State private var isFavorite = false
    // 音质：档位只列当前集真实可用的，选择按源记在本机
    @State private var qualityLevels: [AudioQualityOption] = []
    @State private var qualityLookupDone = false
    @State private var qualityLookupToken = 0
    /// 本次打开面板时真实探测返回的档位（用来标「实测可播」）
    @State private var qualityProbeLabels: Set<String> = []
    /// 本次是否真的发起过探测（区分「探测没返回」和「根本没探测」）
    @State private var qualityProbeAttempted = false
    /// 音效面板的当前选中项（nil = 原声）。UI 立刻刷新用；真实值以 AudioEffects.currentXmlyId 为准
    @State private var effectsSelection: String?

    // MARK: - A-B 复读（2026-12-10，按 trackId 存在 Player，跨播放页收起保留）
    /// A 点（毫秒）。读写 Player 的按集存储，nil = 未设置
    private var abStartMs: Int64? { player.abStartMs(for: player.currentTrackId) }
    /// B 点（毫秒）。nil = 只设了 A 点
    private var abEndMs: Int64? { player.abEndMs(for: player.currentTrackId) }
    /// 一次性操作反馈（「已设 A 点」/「B 点需在 A 点之后 1 秒」），2 秒后自动消失
    @State private var abHint: String?
    /// 跳回 A 之后短暂上锁：时间回调是 1 秒粒度，不加锁会在同一区间连跳两次
    @State private var abRewinding = false
    /// 书签面板的备注草稿（每次打开清空，不记住上一条）
    @State private var bookmarkNote = ""
    /// 当前这一集已经有几条书签（>0 时按钮变实心，用户能看出"这集标过"）
    @State private var currentBookmarkCount = 0
    /// 打开书签面板那一刻的**快照**：面板开着时音频还在走，
    /// 读实时位置会让"看到的时间"和"存下的时间"差几十秒 —— 标的是点下去那一秒。
    @State private var bookmarkDraft: BookmarkDraft?
    /// 【LG10】功能入口改成原生 sheet（原来是自绘抽屉：DrawerHeightKey 实测高度 + frame 呼吸 +
    /// 右下角孤零零一枚「…」）。自绘抽屉要自己实现手势/回弹/贴边，还和播放页下滑收起打架；
    /// 换成 .sheet 后拖拽关闭、两档吸附、背景压暗、手势全归系统，不会再出现「展开了收不回去」。
    @State private var toolsSheet = false
    /// 从功能面板里点了某个入口后要执行的动作。挂起而非立刻执行：
    /// 两个 sheet 同时呈现会互相抢 presentation，必须等当前 sheet dismiss 完再推下一个。
    @State private var pendingToolAction: (() -> Void)?

    // MARK: 迷你条 -> 播放页的 FLIP 状态
    /// 播放页三个共享元素的终帧（.global 屏幕坐标），由 FlipFrameReader 上报
    @State private var flipFrames: [PlayerFlipSlot: CGRect] = [:]
    /// 首帧已落到迷你条位置（内容此时才允许显形，避免「先出现在终点再跳回起点」的闪帧）
    @State private var flipArmed = false
    /// 已飞到终点
    @State private var flipSettled = false
    /// 只启动一次：动画开始后终帧会随 transform 变化，必须停止接收
    @State private var flipStarted = false

    /// 主按钮「加载完成」的原地胶囊（不弹 toast，全部留在按钮上）

    private enum PlayerSheet: Identifiable {
        // 待播列表不再单独占一个 case：它并进了章节面板的「待播列表」段（ChapterSheet 的分段控件）
        // bookmark = 记下当前这一秒 + 备注，列表在 Views/BookmarksView.swift
        case chapters, sleep, speed, volume, sources, login, setup, quality, effects, bookmark, reviews
        var id: Int {
            switch self {
            case .chapters: return 0
            case .sleep: return 1
            case .speed: return 2
            case .volume: return 3
            case .sources: return 4
            case .login: return 5
            case .setup: return 6
            case .quality: return 7
            case .effects: return 8
            case .bookmark: return 9
            case .reviews: return 10
            }
        }
    }

    /// 换源状态：正在搜 / 搜到了没 / 为什么没搜到
    @State private var sourceSwitching = false
    @State private var sourceSwitchMessage: String?
    /// 正在切到哪个源：只在这一行显示转圈，别的行保持静止（不是整块 spinner 糊在顶部）
    @State private var switchingSourceId: String?
    /// 换源失败每失败一次 +1：同一个源连续失败文案不变，靠这个 tick 让它再抖一次
    @State private var switchErrTick = 0

    // 【真机反馈 2026-12-12】播放页往下滑的内容：本集评论 / 同主播其他作品 / 猜你喜欢
    // 【B1】全部按「源 + 集 / 专辑」隔离，并带请求代次：旧请求回来不得覆盖新状态。
    @State private var episodeComments: [SharedBridge.TrackCommentItem] = []
    @State private var commentsTotal: Int64 = 0
    /// 当前列表属于哪个「源#集」；与当前播放不一致时不渲染（防串集）
    @State private var commentsKey = ""
    @State private var commentsLoading = false
    @State private var commentsFailed = false
    @State private var commentsExpanded = false
    @State private var commentsPage = 1
    @State private var commentsHasMore = false
    @State private var commentsMoreFailed = false
    /// 评论请求代次：每次发起 +1，回写前核对
    @State private var commentsRequestId = 0
    /// 同主播其他专辑 / 猜你喜欢
    @State private var anchorWorks: [SharedBridge.BookCard] = []
    @State private var guessWorks: [SharedBridge.BookCard] = []
    /// 这两排推荐属于哪本书；换书必须清空，否则 A 书的推荐会挂在 B 书下面
    @State private var recsAlbumId: Int64 = 0
    @State private var anchorLoaded = false
    @State private var guessLoaded = false
    @State private var recsFailed = false
    /// 正在打开哪张推荐卡（防同卡连点）+ 失败提示
    @State private var recOpeningUrl: String?
    @State private var recOpenFailed: String?
    @State private var recRequestId = 0
    @State private var recTask: Task<Void, Never>?

    var body: some View {
        // 【v1.4.8 修「播放页整屏发白」】
        // 原来把背景当主体、内容是它的 overlay：overlay 的布局提议受背景尺寸影响，
        // 而背景又 ignoresSafeArea 撑到全屏 —— 某些尺寸下内容区被算成 0，整页只剩底色。
        // 改成同级 ZStack：背景沉底（zIndex 0、不吃触摸），内容在上层按 safeArea 排。
        ZStack(alignment: .top) {
            ImmersivePosterBackground(url: backgroundCoverURL)
                .ignoresSafeArea(.all, edges: .all)
                .zIndex(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            GeometryReader { geo in
                    // 375pt 宽：contentWidth = 335，transport 5 键合计 44*4+72 = 248 + 32 = 280 有余。
                    // 560 是内容列上限（iPad 不把标题/控件拉满整屏）。
                    let contentWidth = min(max(0, geo.size.width - 40), 560)
                    // 【海报宽度演进 · 两次用户反馈，别再把第三版改回去】
                    //   第一版：min(min(屏宽-64, 屏高×0.30), 360) → 65%，用户「海报收得太窄」。
                    //   第二版：宽度主导 min(max(min(内容宽×0.88, 屏高×0.40), 屏宽×0.62), 420) → 79%，
                    //           但只按宽度算、没算整页高度 → 用户「排版有问题，我还得上下滑」。
                    //   本版（LG10）：改由**高度预算**驱动，见下面的固定占用明细表。
                    // 【LG10 · 一屏放完】旧公式只看宽度（0.88 屏宽 / 屏高 0.40 当安全阀），
                    // 结果 393×852 算出 311 宽 → 466 高，整页 866pt > 安全区 760pt，用户必须上下滑。
                    // 现在反过来：先扣掉「除海报外的固定占用」，剩下的高度全给海报。
                    //
                    // 固定占用明细（全部按本文件实际 padding/字号算，DS.Font 行高按 1.2 倍估算）：
                    //   topBar            44 按钮 + 8 top padding                    =  52
                    //   poster            12 top padding                             =  12
                    //   titleBlock        20 top + (20.3 + 8 + 15.5 + 8 + 17.9)      =  89.7
                    //                     （title 17pt / footnote 13pt / subheadline 15pt，三行 lineLimit(1)）
                    //   Spacer(minLength)                                             =  12
                    //   progressBlock     8 top + (3 轨 + 12×2 竖 padding + 8 + 14.3)  =  57.3
                    //   transportControls 16 top + 76（主键 76，侧键 60 被它包住）     =  92
                    //   VStack 底部                                28                  =  28
                    //   ————————————————————————————————————————————————————————————————
                    //   合计                                                            343
                    // （原底部 utilityControls 那一行「14 + 44 + 10 = 68」已**整块删除**，
                    //   入口挪进 topBar → topBar 高度不变：44pt 按钮本来就是最高元素，加一枚不会长高。）
                    let fixedChrome: CGFloat = 343
                    // 【LG12 审计修正】原来写 max(200, 可用高度) —— 那个 200 下限本身就是溢出源：
                    //   横屏 667×375（可用高度只剩 32）、或极矮窗口下，它把海报顶成 200 高，
                    //   总高 343+200 = 543 > 375，必然出屏。下限可以「防邮票」，不能「宁可出屏也不缩」。
                    // 现在：高度预算 = 真实可用高度（最小 0，可能为 0）。
                    let posterMaxHeight = max(0, geo.size.height - fixedChrome)
                    // 2:3 封面 → 高 = 宽 × 1.5，所以宽度 = 高度预算 / 1.5。
                    // 视觉下限改到**宽度**上：120pt。只有退化尺寸（横屏 / 极矮窗口）才会命中，
                    // 那时单列布局本就不适用，保一枚看得见的封面、多出的高度交给外层 ScrollView 滚 ——
                    // 宁可滚一次，也不要一枚邮票。正常竖屏（SE 也有 203）完全不触发。
                    let widthByHeight = max(posterMaxHeight / 1.5, 120)
                    // 宽度同时受：内容列 × 0.88（左右留白）、高度预算、iPad 上限 420 三条约束。
                    // 旧代码那条 posterFloor（min 0.62 屏宽）**必须删掉** —— 它正是溢出的根因：
                    // 高度不够时它把宽度顶回去，高度也就跟着顶回去。
                    // 算例（geo 已扣安全区；宽度取 min(内容宽×0.88, 高度预算/1.5, 420)）：
                    //   393×852 → 759 可用 → 416 高 → 宽 277（屏宽 70%）  [416 = 277×1.5 ✓ 恰好填满]
                    //   375×812 → 724 可用 → 381 高 → 宽 254（68%）
                    //   430×932 → 839 可用 → 496 高 → 宽 331（77%）
                    //   375×667 SE → 647 可用 → 304 高 → 宽 203（54%），仍不滚
                    //   iPad 834×1194 → 高度富余，先被「内容宽 560×0.88=493」挡，再命中 420 上限
                    //   横屏 667×375 → 375-343 = 32 → 宽度被 120 下限挡住（否则只有 21），
                    //                 总高 343+180 = 523 > 375 → 交给 ScrollView 滚（横屏不是本页的目标形态）
                    // 对照：第一版 65%（被抱怨太窄）→ 第二版 79%（溢出一屏）→ 本版 70% 且不滚。
                    //
                    // 【异常态】player.errorText != nil 时底部会多出约 155pt（错误文案 + 「重试这一集」+
                    // 「换个源听」两枚 44pt 按钮）→ 一定超过可用高度，由外层 ScrollView 滚动兜住：
                    // 不裁切（`.frame(minHeight:)` 而非固定高度）、不崩溃。这是**有意**的取舍 ——
                    // 为临时错误态把正常态海报从 277 压到 170 不划算。
                    // 2:3 封面（LG4）：高度 = 1.5×宽，宽高比锁死 → 任何宽度都不失真；
                    // 无封面时 PlayerPosterImage 回落到渐变占位（同样是实心视图），外层 frame 照旧占位，布局不塌。
                    let posterWidth = min(max(0, min(contentWidth * 0.88, widthByHeight)), 420)

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 0) {
                            topBar
                                .padding(.top, 8)

                            poster(size: posterWidth)
                                // FLIP：先量终帧（.global），再把首帧逆变换到迷你条封面位置
                                .background(FlipFrameReader(slot: .cover))
                                .modifier(FlipInModifier(
                                    anchor: flipAnchor(.cover),
                                    target: flipFrames[.cover],
                                    armed: flipArmed,
                                    settled: flipSettled,
                                    scales: true,
                                    curve: flipAnimation(DS.Motion.depthIn)))
                                .frame(maxWidth: .infinity)
                                .padding(.top, 12)

                            // 【D1】书签键和标题合成一组一起飞（共用同一个 FlipInModifier）。
                            // 它是 ZStack 里的兄弟节点、不是标题行里的行内元素：44 < 标题块高度，
                            // 所以这一组的高度和原来一模一样，不碰 fixedChrome。
                            ZStack(alignment: .trailing) {
                                titleBlock
                                    .background(FlipFrameReader(slot: .title))
                                    .padding(.horizontal, 24)
                                bookmarkButton
                            }
                            .frame(width: contentWidth)
                            .modifier(FlipInModifier(
                                anchor: flipAnchor(.title),
                                target: flipFrames[.title],
                                armed: flipArmed,
                                settled: flipSettled,
                                scales: false,
                                curve: flipAnimation(DS.Motion.capsuleLead)))
                            .padding(.top, 20)

                            // 【2026-11-28 布局】用户反馈「下面那么空旷、中间又太挤」。
                            // 原因是整块内容顶部对齐后全挤在上半屏。这里用弹性空白把
                            // 「进度 + 播放键 + 工具条」这组控制统一下压到底部，视觉重心变稳。
                            Spacer(minLength: 12)

                            progressBlock
                                .frame(width: contentWidth)
                                .padding(.top, 8)

                            transportControls
                                .frame(width: contentWidth)
                                .padding(.top, 16)

                            // 【LG11】这里原来有一行 utilityControls（14 + 44 + 10 = 68pt）。
                            // 整个删掉了，不是隐藏 —— 68pt 全额还给海报（见 fixedChrome 明细）。
                            // 功能入口现在在 topBar 右侧（toolsButton）。

                            // 【真机反馈 2026-12-12】往下滑就是「本集评论 + 同主播其他作品 + 猜你喜欢」。
                            // 以前这些要么在专辑页底部（用户明确要求挪走），要么根本没有。
                            discoverySections
                                .frame(width: contentWidth)
                                .padding(.top, 28)
                                .padding(.bottom, 8)

                            if let error = player.errorText {
                                errorBlock(error)
                                    .frame(width: contentWidth)
                                    .padding(.top, 16)
                                    // 错误块是「取地址失败那一刻」才插进来的：onAppear 抖一次，
                                    // 边框 3s 后自动淡回（错误文案和重试按钮继续留着）。
                                    // id 跟着文案走：重试后换了一条新错误 = 新身份 = 再抖一次。
                                    .id(error)
                                    .dsError(true, shakeOnAppear: true)
                            }
                        }
                        .frame(width: contentWidth, alignment: .center)
                        .padding(.bottom, 28)
                        .frame(width: geo.size.width)
                        .frame(minHeight: geo.size.height, alignment: .top)
                    }
                    // 只约束宽度：高度锁死成 geo.size.height 会让内容超长时被截断
                    // （配合 .clipped() 直接看不到底部控件）；这里让 ScrollView 自己撑。
                    .frame(width: geo.size.width)
                    .scrollBounceBehavior(.basedOnSize)
                    // 【LG10】功能面板。挂在这里而不是外层 ZStack：外层已经挂了
                    // .sheet(item: $activeSheet)，两个 .sheet 修饰符挂同一个视图容易互相顶掉；
                    // 分开挂在不同层级是稳妥做法。
                    // onDismiss 里执行「点完入口要开的子面板」—— 必须等本 sheet 收干净再推，
                    // 否则新 sheet 会被丢弃（表现为点了没反应）。
                    //
                    // 执行路径（三种关闭方式都覆盖，这是 onDismiss 而不是自己监听手势的原因）：
                    //   ① 点入口 → runAfterToolsClose 挂起动作 + toolsSheet = false → onDismiss → 执行
                    //   ② 手指下滑把 sheet 拖走 → 系统 dismiss → onDismiss 同样触发；此刻 pendingToolAction
                    //      为 nil（没点过入口），所以什么都不做 —— 不会莫名弹出子面板
                    //   ③ 点系统小横条 / 双击 Home 之外的其它系统关闭 → 同 ②
                    // 因为挂起动作只在「点入口」那一瞬写入、在 onDismiss 里立刻清空，
                    // 所以「用哪种方式关的」不影响语义：点了就执行，没点就不执行。
                    .sheet(isPresented: $toolsSheet, onDismiss: {
                        let action = pendingToolAction
                        pendingToolAction = nil
                        action?()
                    }) {
                        toolsSheetContent
                    }
            }
            .zIndex(1)
        }
        // 面板必须**完全不透明**：景深靠底层页面后退 + 压暗建立，不能靠面板半透明，
        // 否则下面滚动列表的动线会从播放页里透出来 = 廉价 Demo 感。
        // 两层：上层 DS 遮罩负责压暗，下层 DS 语义底保证不透明（深色下就是纯黑）。
        .background(DS.Palette.scrimDeep.ignoresSafeArea(.all, edges: .all))
        .background(DS.Palette.surfaceDim.ignoresSafeArea(.all, edges: .all))
            // 强制深色：本页所有前景色都是 .white / .white.opacity(...)，
            // 浅色模式下 presentationDetents 的 sheet 与状态栏对比会反过来，所以锁死深色。
            .preferredColorScheme(.dark)
            .toolbar(.hidden, for: .navigationBar)
            // 三个共享元素的终帧都量到后启动 FLIP（只启动一次）
            .onPreferenceChange(FlipFrameKey.self) { frames in
                guard !flipStarted else { return }
                flipFrames.merge(frames) { _, new in new }
                startFlipIfReady()
            }
            // 【真机反馈 2026-12-12】原来 loading → playing 会在主键上弹 1.1s 的「✓ 已就绪」胶囊。
            // 问题：① 每次缓冲恢复都会再弹一次，像卡了一下；② 播放键本来就从转圈变播放图标，
            // 胶囊是多余信息。整条删掉，只留图标切换。
            .onAppear {
                refreshFavorite()
                refreshBookmarkCount()
                CrashLog.write("UI", "player appear track=\(player.nowPlaying)")
                // 兜底：若终帧因为极端的布局时机一直没上报，250ms 后直接以淡入收尾，
                // 绝不让封面/标题/主键永远停在 opacity 0。
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !flipStarted else { return }
                    flipStarted = true
                    withAnimation(DS.Motion.reduced) {
                        flipArmed = true
                        flipSettled = true
                    }
                }
            }
            .onChange(of: player.currentBookUrl) { _, _ in refreshFavorite() }
            // 换集要重算「本集标过几条」：按钮实心/空心靠它。
            // A-B 由 Player 按 trackId 存，换集时 Player 自己清旧集，视图不再持有本地状态。
            .onChange(of: player.currentTrackId) { _, _ in refreshBookmarkCount() }
            // A-B 复读：播过 B 点就跳回 A（时间回调 1 秒粒度，越过量 ≤1s）
            .onChange(of: player.position) { _, _ in checkABRepeat() }
            // 定时按钮的开启/关闭态切换：与全站同一条快弹簧（减弱动态时自动降级为 150ms 淡变）
            .animation(DS.Motion.adaptiveNonNil(DS.Motion.snappy), value: player.sleepIsActive)
            // 面板关闭（activeSheet 置空）就取消在飞的章节请求：
            // 之前只在下一轮请求开始时 cancel，关掉面板后旧请求还占着单飞限速队列。
            .onChange(of: activeSheet) { _, sheet in
                if sheet == nil {
                    _ = Player.shared.cancelEpisodeReload()
                }
            }
            // 换集/换书/换源都要重新读一次「这一集真实有哪些档位」
            // 打开音质面板也要重跑：探测被收窄到"面板打开时"，这里负责触发
            .task(id: qualityLookupKey + "|" + (activeSheet == .quality ? "q" : "-")) {
                await reloadQualityLevels()
            }
            .sheet(item: $activeSheet) { sheet in
                sheetPanel(sheet)
            }
    }

    private var coverURL: URL? {
        // 统一走 Layout.coverURL：无协议/协议相对/带空格中文都能归一（ui-detail 应修-5）
        // 播放页海报在 3x 屏上要 640px，240 会糊。
        Layout.coverURL(player.currentCoverUrl, side: 640)
    }

    /// 【R6/G3】背景虚化只要 120px：它被 blur(40) + 1.2 放大铺满全屏，
    /// 640 的细节一点都看不见，却比 120 多下载/解码约 28 倍像素。
    /// 海报本体仍走 `coverURL` 的 640，两者互不影响。
    private var backgroundCoverURL: URL? {
        Layout.coverURL(player.currentCoverUrl, side: 120)
    }

    /// 顶栏：左边收起，右边「章节 / 定时 / 倍速 / 更多」四枚同规格 44pt 玻璃钮，间距 DS.Space.s。
    ///
    /// 章节 / 定时 / 倍速是每天都要用的动作，一级直达（点一下就出面板），不再先进「更多」；
    /// 低频项（播放模式 / 复读 / 换源 / 音质 / 音效 / 跳过 / 音量 / 收藏）留在「更多」面板里。
    /// 为什么不放底部工具条：那一行要占 68pt 高度，直接把海报挤窄 45pt。
    ///
    /// 【D1 顶栏几何】高度**恒为 44**（fixedChrome 的 52 = 44 + 8 一行不动）：
    ///   · 三枚纯图标钮固定 44×44；
    ///   · 定时 / 倍速带文字，是「44 高的胶囊」—— 文字左右各留 8pt，短文字仍是 44 圆钮，
    ///     长文字展成胶囊（radius 22 = 44/2，正好同心，不会变成椭圆）；
    ///   · 字号上限锁在 xxxLarge（下面那行 .dynamicTypeSize）：顶栏是 chrome，不跟正文放到 AX5。
    ///     不锁的话 AX5 下图标涨到 53pt 撑破 44 的玻璃圈，两枚带文字的钮会涨到 100pt 以上，
    ///     fixedChrome 却还是按 44 算的 —— 下方控件直接被挤出屏。
    /// 宽度核算（按 SF 字宽估算，375pt 屏内容宽 335）：
    ///   常规  44 + 44 + ≤51 + ≤46 + 44 = ≤229，5 个间隙 40 → ≤269；
    ///   xxxLarge 44 + 44 + ≤66 + ≤59 + 44 = ≤257，+40 → ≤297。两种都 ≤ 335，Spacer 仍余 ≥38。
    ///   【包E】定时 / 倍速两枚胶囊自己的字号上限收到 xxLarge（各自挂 .dynamicTypeSize），
    ///   所以这两枚在 xxxLarge 下不再展宽：≤57 / ≤51，总宽 ≤280，Spacer 余量更大。
    private var topBar: some View {
        HStack(spacing: DS.Space.s) {
            dismissButton
            Spacer(minLength: 0)
            chaptersButton
            sleepButton
            speedButton
            // 【LG11】功能入口从底部那一行挪到顶栏 —— 底部整行 68pt 直接还给海报。
            toolsButton
        }
        // 【D1】锁的是这一行里全部 5 枚按钮的字号上限，不只是带文字的那两枚。
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// 书签的不可变快照（打开面板时拍一次，保存时原样写）
    private struct BookmarkDraft {
        let trackId: Int64
        let episodeTitle: String
        let episodeIndex: Int32
        let bookUrl: String
        let bookTitle: String
        let albumId: Int64
        let sourceId: String
        let positionMs: Int64
        /// 这一集的原始地址：书签存它，之后从书签起播才不用拿专辑地址去猜单集
        let episodeUrl: String
    }

    /// 【LG11】功能面板入口：与其它顶栏钮同尺寸同风格（44×44 + dsGlass .control/22）。
    /// 原先是右下角孤悬的「…」，既不跟任何一行动对齐，又占掉底部整整 68pt（= 海报 45pt 宽）。
    /// 现在面板只放低频项，入口改叫「更多」。
    private var toolsButton: some View {
        Button {
            toolsSheet = true
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(DS.Font.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .dsGlass(.control, radius: DS.hitTarget / 2, shadow: false)
        }
        .accessibilityLabel("更多")
        .accessibilityHint("播放模式、复读、换源、音质、音效、跳过、音量、收藏")
    }

    /// 章节：一级直达。原先要「更多」→ 等面板收起 → 再弹章节，现在点一下就是章节列表。
    private var chaptersButton: some View {
        Button {
            activeSheet = .chapters
        } label: {
            Image(systemName: "list.bullet")
                .font(DS.Font.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .dsGlass(.control, radius: 22, shadow: false)
        }
        .accessibilityLabel("章节列表")
    }

    /// 定时：图标下方直接写剩余（m:ss / 剩 N 章 / 本集 / 未开写「定时」），顶栏不再另挂倒计时浮标。
    /// 一级直达：点一下就是定时面板，草稿先按正在跑的定时回填。
    private var sleepButton: some View {
        Button {
            prefillSleepDraft()
            activeSheet = .sleep
        } label: {
            VStack(spacing: 0) {
                Image(systemName: player.sleepIsActive ? "moon.zzz.fill" : "moon.zzz")
                    .font(DS.Font.footnote.weight(.semibold))
                Text(sleepBadgeText)
                    .font(DS.Font.minimum.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(sleepBadgeIsWarning ? DS.Palette.warningStrong : .white)
            // 【D1】文字左右各留 8pt（DS.Space.s == 8）：短文字仍是 44 圆钮，
            // 长文字自然展成 44 高的胶囊，文字不再贴到圆弧上被裁（44 圆里上下弦宽只有 ~32pt）。
            .padding(.horizontal, DS.Space.s)
            .frame(minWidth: DS.hitTarget)
            // 高度锁死 44，不是 minHeight：fixedChrome 的 52 = 44 + 8 按这个数算。
            // 字号已由本钮锁在 xxLarge（比 topBar 的 xxxLarge 更紧），内容再长也不许把顶栏顶高。
            .frame(height: DS.hitTarget)
            .dsGlass(.control, radius: DS.hitTarget / 2, shadow: false)
        }
        .accessibilityLabel(player.sleepIsActive ? "睡眠定时剩余 \(sleepBadgeText)" : "定时停止播放")
        // 【包E】双行胶囊自带字号上限 xxLarge（比 topBar 的 xxxLarge 更紧）：xxxLarge 下
        // 图标 + 中文行盒合计顶满 44 高的胶囊上下边，锁到 xxLarge 后上下各留 ≥4pt。
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// 倍速：图标下方写当前生效倍速（1.25x）。点一下进倍速面板，草稿先对齐当前值。
    private var speedButton: some View {
        Button {
            speedDraft = player.currentSpeed
            activeSheet = .speed
        } label: {
            VStack(spacing: 0) {
                Image(systemName: "speedometer")
                    .font(DS.Font.footnote.weight(.semibold))
                Text(speedButtonText)
                    .font(DS.Font.minimum.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            // 【D1】同 sleepButton：左右各留 8pt → 44 高的胶囊，radius 22 同心。
            .padding(.horizontal, DS.Space.s)
            .frame(minWidth: DS.hitTarget)
            .frame(height: DS.hitTarget)
            .dsGlass(.control, radius: DS.hitTarget / 2, shadow: false)
        }
        .accessibilityLabel("播放倍速调整，当前 \(speedButtonText)")
        // 【包E】同 sleepButton：双行胶囊自己的字号上限收到 xxLarge，覆盖 topBar 的 xxxLarge。
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// 顶栏倍速读数：与倍速面板同一格式（两位小数）；读的是**生效值**，不是草稿
    private var speedButtonText: String {
        String(format: "%.2fx", player.currentSpeed)
    }

    private var dismissButton: some View {
        Button {
            player.showFullScreen = false
        } label: {
            Image(systemName: "chevron.down")
                .font(DS.Font.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .dsGlass(.control, radius: 22, shadow: false)
        }
        .accessibilityLabel("收起播放页")
    }

    private func poster(size: CGFloat) -> some View {
        // LG4：2:3 封面 + 22pt 圆角（同心律：DS.Radius.xl 28 - 6；6 = Space.xs 4 + Space.xxs 2）
        let radius = DS.Glass.radius(for: DS.Radius.xl, padding: DS.Space.xs + DS.Space.xxs)
        return PlayerPosterImage(url: coverURL)
            .frame(width: size, height: size * 1.5)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            // 24pt 投影（L0 内容层的悬浮感，不是玻璃阴影）
            .shadow(color: DS.Palette.contentShadow, radius: 24, y: 12)
            .accessibilityLabel("当前专辑封面")
    }

    /// 【D1】书签：主屏一级直达 —— 叠在书名/作者/章节那一行的右侧，不占行高。
    /// 原先在「更多」面板里：听到一句想记下来得先开面板（2 步、2–3 秒），现在点一下就拍快照。
    /// 用 ZStack 兄弟节点叠上去、不是往那一行里塞一枚 44pt 的键：那一行三行字合计才 ~70pt，
    /// 塞进去会把 titleBlock 顶高 24pt，而 fixedChrome 是按现在的高度算死的。
    /// 快照仍在点下去那一刻拍（captureBookmarkDraft），面板开着时音频继续走也不会存错时间。
    private var bookmarkButton: some View {
        // 没有当前集时 captureBookmarkDraft 拍出的是空快照、保存按钮按了没反应：直接禁用并降透明度
        let hasTrack = player.currentTrackId != nil
        return Button {
            captureBookmarkDraft()
            activeSheet = .bookmark
        } label: {
            Image(systemName: currentBookmarkCount > 0 ? "bookmark.fill" : "bookmark")
                .font(DS.Font.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(hasTrack ? 0.72 : 0.3))
                .frame(width: DS.hitTarget, height: DS.hitTarget)
                .contentShape(Rectangle())
        }
        // 图标是 chrome：跟着正文放到 AX5 会涨到 46pt，压到左边的书名上
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .disabled(!hasTrack)
        .accessibilityLabel(currentBookmarkCount > 0
            ? "添加书签，本集已有 \(currentBookmarkCount) 条"
            : "添加书签")
    }

    /// 播放页固定深色：所有文字/控件都按白字设计，
    /// 不跟随系统浅色模式，否则浅色模式下标题是黑字、压在深色虚化图上几乎看不见。
    private var titleBlock: some View {
        VStack(spacing: 8) {
            // 【AX 2026-12-11】无障碍字号下书名/作者/章节名各放开 2 行：
            // 播放页是内容页，标题被截成「在暴雪时分…」等于没标题；
            // 正常字号仍然单行（布局和原来一模一样）。
            Text(player.currentBookTitle.isEmpty ? "未选择书籍" : player.currentBookTitle)
                .font(DS.Font.title.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .accessibilityAddTraits(.isHeader)
            // 【真机反馈 2026-12-12】以前作者为空就写「演播未知」，可专辑页明明有演播者。
            // 两个问题一起修：① Player.currentAuthor 现在优先取「演播者」而不是作者；
            // ② 真的没有时**整行不画** —— 空信息比「未知」干净。
            if !player.currentAuthor.isEmpty {
                Text(player.currentAuthor)
                    .font(DS.Font.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
            Text(player.nowPlaying.isEmpty ? "未选择曲目" : player.nowPlaying)
                .font(DS.Font.subheadline)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                // 切章时旧标题淡出、新标题淡入（0.2s）；减弱动态下系统会缩短这条动画
                .contentTransition(.opacity)
                .animation(reduceMotion ? DS.Motion.reduced : .easeOut(duration: 0.2), value: player.nowPlaying)
            // 起播阶段必须让用户看到「卡在哪一步」：取地址 / 连接源站 / 解码。
            // 没有这行的话，加载中就只是一个转圈，用户无法判断是慢还是坏了。
            if player.state == .loading {
                Text(player.stageHint.label)
                    .font(DS.Font.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.12), in: Capsule())
                    .accessibilityLabel("播放状态：" + player.stageHint.label)
            }
        }
        // 【D1】左右对称各收 12pt：右侧那 12pt 是给书签键的图标让的位（它的 44pt 热区贴着内容列右缘，
        // 图标落在外面那 24pt 留白里），文字再长也压不到图标上；对称收是为了书名仍然居中。
        .padding(.horizontal, DS.Space.m)
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }

    private var progressBlock: some View {
        VStack(spacing: 8) {
            // 片头/片尾可视标尺：只在真的设了跳过秒数时才占位（值 ≤0 不画）
            if (skipIntroMs > 0 || skipOutroMs > 0), player.currentDurationMs > 0 { skipRuler }
            Slider(
                value: Binding(
                    get: { dragValue ?? player.position },
                    set: { dragValue = $0 }
                ),
                in: 0...1,
                onEditingChanged: { editing in
                    if !editing, let value = dragValue {
                        player.seek(toFraction: value)
                        dragValue = nil
                    }
                }
            )
            // LG4：活动轨主色、底轨白 0.14（系统 Slider 的拇指是系统样式，尺寸/阴影不可覆写；
            // 自定义拇指要换掉 Slider 本身，本轮不动 seek 逻辑，保留系统控件）
            .tint(DS.Palette.primary)
            .controlSize(.small)
            .frame(height: 3)
            .background(Capsule().fill(DS.Palette.onPrimary.opacity(0.14)).frame(height: 3))
            // A→B 区间 + A/B 竖标：画在轨道上、拇指下（3pt 细带，不挡拖拽）
            .overlay { abTrackOverlay }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .disabled(player.state != .playing && player.state != .paused)
            .accessibilityLabel("播放进度")
            .accessibilityValue("\(Int(player.position * 100))%")
            HStack {
                // 【动效 2026-12-11】数字用 numericText 滚动，不再每秒硬跳。
                // 曲线压到 0.18s：进度回调约 5 次/秒，动画比刷新间隔短才不会叠帧。
                Text(player.elapsedText)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? DS.Motion.reduced : .easeOut(duration: 0.18), value: player.elapsedText)
                Spacer()
                Text(player.durationText)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? DS.Motion.reduced : .easeOut(duration: 0.18), value: player.durationText)
            }
            .font(DS.Font.caption.monospacedDigit())
            .foregroundStyle(DS.Palette.onPrimary.opacity(0.66))
        }
        .padding(.horizontal, 24)
        // A-B 的操作反馈：叠在进度区右上角，不推开滑块（避免布局跳动）
        .overlay(alignment: .topTrailing) {
            if let abHint {
                Text(abHint)
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onPrimary)
                    .padding(.horizontal, DS.Space.s)
                    .padding(.vertical, DS.Space.xs)
                    .background(DS.Palette.onPrimary.opacity(0.16), in: Capsule())
                    .transition(.opacity)
            }
        }
        .animation(DS.Motion.adaptiveNonNil(DS.Motion.snappy), value: abHint)
    }

    // MARK: - A-B 复读 / 定时文案 / 片头片尾标尺（2026-12-10）

    /// 这三个功能用到的几何与阈值。**不是设计令牌**：DS 里没有 1.5 / 2 / 3 / 11 这几档，
    /// 硬套 `DS.Space` 会把 spec 要求的「3pt 细带」变成 2 或 4，所以集中声明、只在这里用。
    private enum ABRepeatSpec {
        /// 进度条轨道高度（与下方 Slider 的 frame 同源）
        static let bandHeight: CGFloat = 3
        /// 片头片尾色块圆角（spec：1.5）
        static let bandRadius: CGFloat = 1.5
        /// A/B 竖标：比轨道高 8pt，才看得出是「点」而不是「段」
        static let tickHeight: CGFloat = 11
        static let tickWidth: CGFloat = 2
        /// B 点至少要比 A 点晚 1 秒
        static let minLengthMs: Int64 = 1000
        /// 跳回 A 之后的上锁时长（时间回调 1s 粒度，0.6s 足够避开重入）
        static let rewindLockMs: UInt64 = 600
        /// 操作反馈停留时长
        static let hintMs: UInt64 = 2000
    }

    // MARK: A-B 复读

    private var abIconName: String {
        if abEndMs != nil { return "repeat.circle.fill" }
        if abStartMs != nil { return "repeat.circle" }
        return "repeat"
    }

    /// 「更多」面板里那一格的标题：三态直接写在标题上（复读 / 已设 A / A-B 中）。
    /// 面板盖住进度条旁的 abHint 胶囊时，这一格自己就是反馈。
    private var abTitle: String {
        if abEndMs != nil { return "A-B 中" }
        if abStartMs != nil { return "已设 A" }
        return "复读"
    }

    /// 无障碍标签：未设置 / 已设 A 点 / 已设 A-B 三态（第四态「已设 B 点」在三态机里不存在）
    private var abAccessibilityLabel: String {
        if let a = abStartMs, let b = abEndMs {
            return "A-B 复读：已设 A-B，\(clockText(a)) 到 \(clockText(b))，再点一次清除"
        }
        if abStartMs != nil { return "A-B 复读：已设 A 点，再点一次设 B 点" }
        return "A-B 复读：未设置，点一下记 A 点"
    }

    private func toggleABRepeat() {
        guard let trackId = player.currentTrackId, player.currentDurationMs > 0 else {
            showABHint("先播放一集再设 A-B")
            return
        }
        let nowMs = currentMs()
        if player.abStartMs(for: trackId) == nil {
            player.setABStart(nowMs, trackId: trackId)
            showABHint("已设 A 点 \(clockText(nowMs))")
            return
        }
        if player.abEndMs(for: trackId) == nil, let a = player.abStartMs(for: trackId) {
            guard nowMs - a >= ABRepeatSpec.minLengthMs else {
                showABHint("B 点需在 A 点之后 1 秒")
                return
            }
            player.setABEnd(nowMs, trackId: trackId)
            showABHint("A-B \(clockText(a)) – \(clockText(nowMs))")
            return
        }
        player.clearABRepeat(trackId: trackId)
        showABHint("已清除 A-B")
    }

    private func currentMs() -> Int64 {
        let dur = player.currentDurationMs
        guard dur > 0 else { return 0 }
        return Int64(max(0, min(1, player.position)) * Double(dur))
    }

    /// 播过 B 点就跳回 A。只在「正在播放」时生效：暂停拖进度不该被弹回。
    private func checkABRepeat() {
        guard !abRewinding, player.state == .playing else { return }
        guard let a = abStartMs, let b = abEndMs, b > a else { return }
        guard currentMs() >= b else { return }
        abRewinding = true
        player.seek(toMs: a)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(ABRepeatSpec.rewindLockMs)))
            abRewinding = false
        }
    }

    private func showABHint(_ text: String) {
        abHint = text
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(ABRepeatSpec.hintMs)))
            if abHint == text { abHint = nil }
        }
    }

    /// 毫秒 → 「m:ss」/「h:mm:ss」。不用 String(format:)：本文件只 import SwiftUI。
    private func clockText(_ ms: Int64) -> String {
        let total = max(0, Int(ms / 1000))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? "\(h):\(pad2(m)):\(pad2(s))" : "\(m):\(pad2(s))"
    }

    private func pad2(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    private func abFraction(_ ms: Int64?) -> CGFloat? {
        guard let ms, player.currentDurationMs > 0 else { return nil }
        return CGFloat(max(0, min(1, Double(ms) / Double(player.currentDurationMs))))
    }

    /// A→B 高亮带 + A/B 竖标。画在系统 Slider 之上、3pt 细带，不拦截触摸。
    @ViewBuilder
    private var abTrackOverlay: some View {
        GeometryReader { geo in
            // 系统 Slider 轨道两端各留一个拇指半径（small ≈ 7pt）；用 DS.Space.s(8) 近似，
            // 误差 ≤1pt —— A-B 是粗指示，不需要像素级对齐。
            let inset = DS.Space.s
            let usable = max(0, geo.size.width - inset * 2)
            let a = abFraction(abStartMs)
            let b = abFraction(abEndMs)
            ZStack(alignment: .leading) {
                if let a, let b, b > a {
                    Capsule(style: .continuous)
                        .fill(DS.Palette.primary.opacity(0.45))
                        .frame(width: usable * (b - a), height: ABRepeatSpec.bandHeight)
                        .offset(x: inset + usable * a)
                }
                if let a {
                    Rectangle()
                        .fill(DS.Palette.primary)
                        .frame(width: ABRepeatSpec.tickWidth, height: ABRepeatSpec.tickHeight)
                        .offset(x: inset + usable * a - ABRepeatSpec.tickWidth / 2)
                }
                if let b {
                    Rectangle()
                        .fill(DS.Palette.primary)
                        .frame(width: ABRepeatSpec.tickWidth, height: ABRepeatSpec.tickHeight)
                        .offset(x: inset + usable * b - ABRepeatSpec.tickWidth / 2)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: 片头片尾标尺

    /// 实际生效的跳过秒数（LocalStore.effective：专辑覆盖 > 全局默认）。
    /// 不直接读 `loadPlayPrefs().defaultSkipIntroSec`：按专辑设置时全局值是 0，
    /// 会出现「播放器真的跳 30s，进度条却什么都不画」。
    private var skipIntroMs: Int64 { Int64(max(0, player.currentSkip.intro)) * 1000 }
    private var skipOutroMs: Int64 { Int64(max(0, player.currentSkip.outro)) * 1000 }

    @ViewBuilder
    private var skipRuler: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let dur = Double(player.currentDurationMs)
            if dur > 0 {
                let introW = min(w, w * Double(skipIntroMs) / dur)
                let outroW = min(w, w * Double(skipOutroMs) / dur)
                ZStack(alignment: .leading) {
                    if introW > 0 {
                        RoundedRectangle(cornerRadius: ABRepeatSpec.bandRadius, style: .continuous)
                            .fill(DS.Palette.primary.opacity(0.35))
                            .frame(width: introW, height: ABRepeatSpec.bandHeight)
                    }
                    if outroW > 0 {
                        RoundedRectangle(cornerRadius: ABRepeatSpec.bandRadius, style: .continuous)
                            .fill(DS.Palette.primary.opacity(0.35))
                            .frame(width: outroW, height: ABRepeatSpec.bandHeight)
                            .offset(x: w - outroW)
                    }
                }
                .frame(width: w, height: ABRepeatSpec.bandHeight, alignment: .leading)
            }
        }
        .frame(height: ABRepeatSpec.bandHeight)
        .accessibilityElement()
        .accessibilityLabel(skipRulerAccessibilityText)
    }

    private var skipRulerAccessibilityText: String {
        var parts: [String] = []
        if skipIntroMs > 0 { parts.append("片头跳过 \(player.currentSkip.intro) 秒") }
        if skipOutroMs > 0 { parts.append("片尾跳过 \(player.currentSkip.outro) 秒") }
        return parts.joined(separator: "，")
    }

    // MARK: 定时按钮文案（原睡眠倒计时浮标已删：剩余时间由顶栏 sleepButton 自己显示）

    /// 按时间定时 → 「m:ss」；按章节定时 → 「剩 N 章」；播完本集 → 「本集」；都没有 → 「定时」
    private var sleepBadgeText: String {
        if let left = player.sleepSecondsLeft {
            return "\(left / 60):\(pad2(left % 60))"
        }
        if player.sleepKind == .episodeEnd { return "本集" }
        let chapters = player.sleepChaptersRemaining
        return chapters > 0 ? "剩 \(chapters) 章" : "定时"
    }

    /// 剩余不足 60 秒变警示色（只在按时间定时时有意义）
    private var sleepBadgeIsWarning: Bool {
        guard let left = player.sleepSecondsLeft else { return false }
        return left < 60
    }

    // MARK: - 下滑内容：本集评论 / 主播其他作品 / 猜你喜欢

    /// 评论只对喜马拉雅源有意义：桥接固定查喜马评论接口，
    /// 酷我 / B站 的数值 trackId 会撞号，查到的是喜马上同号的无关评论。
    private var commentsSupported: Bool { player.currentSourceId.hasPrefix("ximalaya") }

    private var currentCommentKey: String {
        "\(player.currentSourceId)#\(player.currentTrackId ?? 0)"
    }

    private var discoverySections: some View {
        VStack(alignment: .leading, spacing: DS.Space.xl) {
            if commentsSupported { episodeCommentsSection }
            if !anchorWorks.isEmpty {
                recRail(title: "主播的其他作品", subtitle: "同一位主播，换一本听听", books: anchorWorks)
            }
            if !guessWorks.isEmpty {
                recRail(title: "猜你喜欢", subtitle: "按这本书的类型推荐", books: guessWorks)
            }
            if recsFailed {
                HStack(spacing: DS.Space.s) {
                    Text("推荐暂时取不到")
                        .font(DS.Font.caption)
                        .foregroundStyle(.white.opacity(0.65))
                    Button("重试") { Task { await loadDiscovery() } }
                        .font(DS.Font.caption)
                        .tint(.white)
                        .frame(minHeight: DS.hitTarget)
                }
            }
            if let msg = recOpenFailed {
                Text(msg)
                    .font(DS.Font.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .task(id: recTaskKey) {
            // 【2.8.10】不在播放页一打开就发请求：起播正在抢同一个源的 1 req/s 限速桶。
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            await loadDiscovery()
        }
        .onDisappear { recTask?.cancel() }
    }

    /// 换源 / 换集 / 换书都要重跑；同一集里滚动不重跑
    private var recTaskKey: String {
        "\(player.currentSourceId)#\(player.currentTrackId ?? 0)#\(player.currentAlbumId)"
    }

    private var episodeCommentsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.xs) {
                Text("本集评论")
                    .font(DS.Font.title.weight(.semibold))
                    .foregroundStyle(.white)
                if commentsTotal > 0 {
                    Text(CountFmt.play(commentsTotal))
                        .font(DS.Font.minimum)
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer(minLength: 0)
                if commentsLoading {
                    ProgressView().controlSize(.mini).tint(.white)
                }
            }

            // 列表只认「当前源+集」：拉取期间换集时不会把上一集的评论挂在新集下面
            if commentsKey != currentCommentKey {
                Text("正在加载评论…")
                    .font(DS.Font.caption)
                    .foregroundStyle(.white.opacity(0.65))
            } else if commentsFailed {
                Text("评论暂时取不到")
                    .font(DS.Font.caption)
                    .foregroundStyle(.white.opacity(0.65))
                Button {
                    Task { await loadComments(force: true) }
                } label: {
                    Label("重试", systemImage: "arrow.clockwise").font(DS.Font.caption)
                }
                .buttonStyle(.bordered)
                .tint(.white)
                .frame(minHeight: DS.hitTarget)
            } else if episodeComments.isEmpty {
                Text(commentsLoading ? "正在加载评论…" : "这一集还没有评论")
                    .font(DS.Font.caption)
                    .foregroundStyle(.white.opacity(0.65))
            } else {
                let shown = commentsExpanded ? episodeComments : Array(episodeComments.prefix(3))
                VStack(alignment: .leading, spacing: DS.Space.m) {
                    ForEach(shown) { c in
                        commentRow(c)
                    }
                }
                HStack(spacing: DS.Space.s) {
                    if episodeComments.count > 3 {
                        Button(commentsExpanded ? "收起" : "查看全部 \(episodeComments.count) 条") {
                            withAnimation(DS.Motion.adaptive(DS.Motion.smooth)) {
                                commentsExpanded.toggle()
                            }
                        }
                        .font(DS.Font.caption)
                        .tint(.white)
                    }
                    if commentsExpanded, commentsMoreFailed {
                        Button("加载失败，重试") {
                            Task { await loadMoreComments() }
                        }
                        .font(DS.Font.caption)
                        .tint(.white)
                    } else if commentsExpanded, commentsHasMore {
                        Button("加载更多") {
                            Task { await loadMoreComments() }
                        }
                        .font(DS.Font.caption)
                        .tint(.white)
                    }
                }
                .frame(minHeight: DS.hitTarget)
            }
        }
        .padding(DS.Space.m)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(DS.Palette.onHeroStrong.opacity(0.06))
        )
    }

    private func commentRow(_ c: SharedBridge.TrackCommentItem) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            HStack(spacing: DS.Space.xs) {
                Text(c.nickname.isEmpty ? "听友" : c.nickname)
                    .font(DS.Font.minimum)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if c.likes > 0 {
                    Label(CountFmt.play(c.likes), systemImage: "hand.thumbsup")
                        .font(DS.Font.minimum)
                        .foregroundStyle(.white.opacity(0.5))
                        .labelStyle(.titleAndIcon)
                }
            }
            Text(c.content)
                .font(DS.Font.footnote)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(commentsExpanded ? nil : 3)
                .multilineTextAlignment(.leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func recRail(title: String, subtitle: String, books: [SharedBridge.BookCard]) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(DS.Font.title.weight(.semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(DS.Font.minimum)
                    .foregroundStyle(.white.opacity(0.55))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: DS.Space.m) {
                    ForEach(books, id: \.bookUrl) { book in
                        Button {
                            openRecommended(book)
                        } label: {
                            recCard(book)
                                // 正在打开的那张压暗：给「点了有反应」的即时反馈
                                .opacity(recOpeningUrl == book.bookUrl ? 0.45 : 1)
                        }
                        .buttonStyle(.plain)
                        .disabled(recOpeningUrl != nil)
                    }
                }
                .padding(.vertical, DS.Space.xxs)
            }
        }
    }

    private func recCard(_ book: SharedBridge.BookCard) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            CoverImage(book.coverUrl, cornerRadius: DS.Radius.m)
                .frame(width: 104, height: 104)
            Text(book.title)
                .font(DS.Font.minimum)
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 104, alignment: .leading)
            if !book.narrator.isEmpty {
                Text(book.narrator)
                    .font(DS.Font.minimum)
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .frame(width: 104, alignment: .leading)
            }
        }
        .frame(width: 104, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(book.title)，点按播放")
    }

    /// 播放页里点推荐：直接起播这本。
    /// 【B1】保存并取消上一个请求 + 请求代次：后点的不会被先点的慢响应覆盖；同卡在飞时忽略重复点击。
    private func openRecommended(_ book: SharedBridge.BookCard) {
        guard recOpeningUrl != book.bookUrl else { return }
        let src = book.sourceId.isEmpty ? (player.currentSourceId.isEmpty ? "ximalaya" : player.currentSourceId)
                                        : book.sourceId
        recTask?.cancel()
        recRequestId += 1
        let reqId = recRequestId
        recOpeningUrl = book.bookUrl
        recOpenFailed = nil
        let title = book.title
        recTask = Task {
            let detail = await SharedBridge.bookDetail(sourceId: src, bookUrl: book.bookUrl,
                                                       loadFullPages: false)
            guard !Task.isCancelled, reqId == recRequestId else { return }
            // 【2.8.10 修】BookDetail.episodes 桥过来是 `[Episode]`，必须走 rows(from:) 转换
            let rows = detail.map { SharedBridge.rows(from: $0) } ?? []
            guard !Task.isCancelled, reqId == recRequestId else { return }
            await MainActor.run {
                guard reqId == recRequestId else { return }
                recOpeningUrl = nil
                guard !rows.isEmpty else {
                    recOpenFailed = "《\(title)》暂时没有可播放的章节"
                    return
                }
                // 免费集优先：第一集常常是预告/VIP
                let ep = rows.first(where: { $0.playable }) ?? rows[0]
                let card = detail.map { SharedBridge.card(from: $0.book) } ?? book
                player.playEpisode(ep, book: card, sourceId: src, episodes: rows)
            }
        }
    }

    private func loadDiscovery() async {
        let albumId = player.currentAlbumId
        // 换书：旧推荐必须立刻清掉（A 书的推荐不能挂在 B 书下面）
        if albumId != recsAlbumId {
            await MainActor.run {
                recsAlbumId = albumId
                anchorWorks = []
                guessWorks = []
                anchorLoaded = false
                guessLoaded = false
                recsFailed = false
            }
        }
        await loadComments(force: true)
        guard !Task.isCancelled, albumId > 0 else { return }

        if !anchorLoaded {
            let works = await SharedBridge.anchorOtherAlbums(albumId: albumId)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard albumId == recsAlbumId else { return }   // 期间又换书：丢弃
                anchorWorks = works.filter { $0.albumId != albumId }.prefix(12).map { $0 }
                anchorLoaded = true
            }
        }
        if !guessLoaded {
            let feed = await SharedBridge.discoverFeed(seed: albumId, page: 1)
            guard !Task.isCancelled else { return }
            // 同类型优先：用当前书的分类过滤；一个都对不上就退回全量（不能空）
            let myCats = Set(player.currentCategories
                .split(whereSeparator: { $0 == "," || $0 == "，" })
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty })
            await MainActor.run {
                guard albumId == recsAlbumId else { return }
                guard let feed else {
                    // nil = 取不到（不是「没有推荐」）：不标已加载，留重试入口
                    recsFailed = true
                    return
                }
                let all = feed.blocks.flatMap { $0.books }.filter { $0.albumId != albumId }
                var picked = all
                if !myCats.isEmpty {
                    let typed = all.filter { b in
                        Set(b.categories.split(whereSeparator: { $0 == "," || $0 == "，" })
                                .map { String($0).trimmingCharacters(in: .whitespaces) })
                            .isDisjoint(with: myCats) == false
                    }
                    if typed.count >= 3 { picked = typed }
                }
                var seen = Set<Int64>()
                guessWorks = picked.filter { seen.insert($0.albumId).inserted }.prefix(12).map { $0 }
                guessLoaded = true
                recsFailed = false
            }
        }
    }

    private func loadComments(force: Bool) async {
        guard commentsSupported else { return }
        guard let trackId = player.currentTrackId, trackId > 0 else { return }
        let key = currentCommentKey
        if !force, key == commentsKey, !episodeComments.isEmpty { return }
        commentsRequestId += 1
        let reqId = commentsRequestId
        await MainActor.run {
            commentsLoading = true
            commentsFailed = false
            commentsMoreFailed = false
            // 换集立即清旧评论：等新评论回来之前不能显示上一集的
            episodeComments = []
            commentsTotal = 0
            commentsPage = 1
            commentsHasMore = false
            commentsExpanded = false
            commentsKey = key
        }
        let page = await SharedBridge.trackComments(trackId: trackId, pageId: 1)
        guard !Task.isCancelled else { return }
        await MainActor.run {
            guard reqId == commentsRequestId else { return }   // 期间又发起了新请求：丢弃
            commentsLoading = false
            if let page, !page.failed {
                episodeComments = page.comments
                commentsTotal = page.totalCount
                commentsPage = page.page
                commentsHasMore = page.maxPageId > 0 ? page.page < page.maxPageId
                                                    : page.comments.count >= 20
                commentsFailed = false
            } else {
                episodeComments = []
                commentsTotal = 0
                commentsFailed = true
            }
        }
    }

    private func loadMoreComments() async {
        guard commentsSupported, !commentsLoading, commentsHasMore else { return }
        // 发起前就核对「当前源+集」：换集后的延迟窗口里不能给旧集翻页
        let key = commentsKey
        guard key == currentCommentKey else { return }
        guard let trackId = player.currentTrackId, trackId > 0 else { return }
        commentsLoading = true
        commentsMoreFailed = false
        let next = commentsPage + 1
        let page = await SharedBridge.trackComments(trackId: trackId, pageId: next)
        guard !Task.isCancelled else { return }
        await MainActor.run {
            guard key == commentsKey else { commentsLoading = false; return }
            commentsLoading = false
            guard let page, !page.failed else {
                commentsMoreFailed = true
                return
            }
            commentsPage = page.page
            let existing = Set(episodeComments.map(\.id))
            let before = episodeComments.count
            episodeComments.append(contentsOf: page.comments.filter { !existing.contains($0.id) })
            // 整页重复时不再继续翻（服务端翻页偶发重复），避免死循环
            commentsHasMore = page.maxPageId > 0
                ? (page.page < page.maxPageId && episodeComments.count > before)
                : (page.comments.count >= 20 && episodeComments.count > before)
        }
    }

    private var transportControls: some View {
        HStack(spacing: 0) {
            transportButton(icon: "backward.end.fill", label: "上一章",
                            enabled: player.canGoPreviousChapter) {
                player.goToChapter(offset: -1)
            }
            transportButton(icon: "gobackward.\(seekSecs)", label: "后退 \(seekSecs) 秒",
                            enabled: player.canSeek) {
                player.skip(false)
            }
            Button {
                if player.state == .playing {
                    player.pause()
                } else {
                    player.resume()
                }
            } label: {
                ZStack {
                    // 加载态：原地收缩成等宽圆环（容器仍 76pt，不换位置、不弹面板）
                    if player.state == .loading {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(DS.Palette.onPrimary)
                            .frame(width: 34, height: 34)
                            .accessibilityHidden(true)
                    } else {
                        Image(systemName: mainIcon)
                            .font(DS.Font.display.weight(.semibold))
                            // 【2026-12-09 光学居中】play 三角墨水重心偏左 ≈3.5%，补 offset 让它视觉居中
                            .offset(x: mainIcon == "play.fill" ? 76 * 0.035 : 0)
                            .foregroundStyle(.white)
                            // 【2026-11-28 修「播放/暂停重影」→ LG9 换官方 replace】
                            // 当初那三件套（.identity + animation(nil) + transaction{animation=nil}）
                            // 是为了躲「两帧同时可见」，代价是硬切。
                            // 现在用 iOS 17 的 ContentTransition.symbolEffect(.replace)：
                            // 旧符号退、新符号进，同一时刻只有一个符号在画 —— 天然没有重影，
                            // 而且是交替换形不是瞬间跳字。
                            // 那两条压动画的修饰符**必须一起去掉**：它们会把 contentTransition 所在的
                            // 事务动画压成 nil，等于让 replace 静默失效（退回硬切）。
                            // 签名已核：ContentTransition.symbolEffect<T>(_:options:) -> ContentTransition
                            // where T : ContentTransitionSymbolEffect & SymbolEffect，iOS 17.0+。
                            .contentTransition(.symbolEffect(.replace))
                    }

                }
                .frame(width: 76, height: 76)
                // LG4：主键 = 76pt 主色 tinted 玻璃。主色走 dsGlass 的 tint（开「降低透明度」时
                // 仍画在不透明语义底之上，不会被它盖死）；高光/描边/双层阴影由 dsGlass 统一（规范 §2）。
                .dsGlass(.control, radius: 38, tint: DS.Palette.primary.opacity(0.38), shadow: false)
                // FLIP：主键从迷你条那个播放键飞到这里（终帧 76pt，首帧约 44pt）
                .background(FlipFrameReader(slot: .play))
                .modifier(FlipInModifier(
                    anchor: flipAnchor(.play),
                    target: flipFrames[.play],
                    armed: flipArmed,
                    settled: flipSettled,
                    scales: true,
                    curve: flipAnimation(DS.Motion.smooth)))
            }
            // 按下缩到 0.95 回弹；减弱动态效果时由 adaptiveNonNil 换成 reduced（150ms 淡变）
            .buttonStyle(PlayerPressButtonStyle())
            .frame(maxWidth: .infinity, minHeight: 76)
            .disabled(player.state == .stopped)
            .accessibilityLabel(player.state == .loading ? "正在加载"
                                : (player.state == .playing ? "暂停" : "播放"))
            transportButton(icon: "goforward.\(seekSecs)", label: "前进 \(seekSecs) 秒",
                            enabled: player.canSeek) {
                player.skip(true)
            }
            transportButton(icon: "forward.end.fill", label: "下一章",
                            enabled: player.canGoNextChapter) {
                player.goToChapter(offset: 1)
            }
        }
        .padding(.horizontal, 16)
        .foregroundStyle(.white)
    }

    /// LG4：侧键 = 52pt L1 玻璃圆钮（高光/描边/双层阴影统一走 dsGlass）。
    /// 外框 60pt 让「玻璃与玻璃」的可见间隙 ≥ 8（规范 §5）。
    private func transportButton(icon: String, label: String, enabled: Bool,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(DS.Font.headline.weight(.medium))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .dsGlass(.control, radius: 26, shadow: false)
        }
        .frame(width: 60, height: 60)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.32)
        .accessibilityLabel(label)
    }

    // （原 utilityControls 视图已删除：入口移到 topBar 的 toolsButton，这里不再占高度。）


    /// 【LG10】功能面板内容（原生 sheet 的 body）。
    /// 只放低频入口（章节/定时/倍速已提到顶栏一级直达），沿用系统的 detents sheet：
    /// 拖拽关闭、两档吸附、背景压暗、下滑手势全部由系统实现，不会再和自己页面的手势打架。
    private var toolsSheetContent: some View {
        VStack(spacing: 0) {
            Text("更多")
                .font(DS.Font.title)
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.l)
                .padding(.top, DS.Space.l)
                .padding(.bottom, DS.Space.s)

            LazyVGrid(columns: toolsColumns, spacing: DS.Space.s) {
                drawerEntries
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.top, DS.Space.xs)
            .padding(.bottom, DS.Space.xl)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // 深色底和播放页一致；presentationBackground 决定 sheet 本体的底色，
        // 两者取自同一个令牌，不会出现「面板深、sheet 浅」的拼接感。
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.surfaceDim)
        .preferredColorScheme(.dark)
    }

    /// 4 列：满配 8 个入口正好 2 行；没有当前集时少一个「音质」= 7 个（末行 3 格）。
    /// 比原来的 5 列宽，短标签不再压字。
    private var toolsColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: DS.Space.xs), count: 4)
    }

    /// 【LG10】从功能面板里触发动作：**先关 sheet，等它 dismiss 完再执行**。
    /// 为什么不能点完立刻执行：两个 sheet（本面板 + 章节/队列/定时…）同时呈现会互相抢
    /// presentation，后一个直接被丢掉 —— 表现就是「点了没反应」。
    /// 所以这里只把动作挂起，真正的执行放在 .sheet(onDismiss:) 里。
    private func runAfterToolsClose(_ action: @escaping () -> Void) {
        pendingToolAction = action
        toolsSheet = false
    }

    /// 「更多」面板里的全部入口：只放低频项。
    /// 章节 / 定时 / 倍速已提到顶栏一级直达（chaptersButton / sleepButton / speedButton），不再从这里进；
    /// 书签在主屏标题行右侧一级直达（bookmarkButton）、队列并进了章节面板的「待播列表」段 —— 两个都不在这里。
    /// 会再开子面板的入口（换源/音质/音效/跳过/音量）走 runAfterToolsClose：
    /// 先收面板再推子面板；播放模式、复读、收藏**就地生效**、不关面板 —— 它们的图标/标题就在这一格上，
    /// 关掉再看反而像没生效。
    @ViewBuilder
    private var drawerEntries: some View {
        // 播放模式：点一次循环「顺序 → 单集 → 列表 → 随机」。
        // 图标只用 repeat / repeat.1 / shuffle 三枚（顺序与列表共用 repeat），
        // 靠按钮下方两个字区分；无障碍文案把当前模式讲全。
        // 播放模式就地切换、**不关面板**：图标和标题就在这一格上，点一下能立刻看见循环结果。
        // 关掉再重开会让人以为没生效。
        utilityButton(icon: playModeIcon, title: playModeTitle,
                      label: playModeAccessibility,
                      enabled: !player.currentBookUrl.isEmpty) {
            player.cyclePlayMode()
        }
        // A-B 复读：原顶栏按钮挪进来。三态图标与无障碍文案沿用（abIconName / abAccessibilityLabel），
        // 就地生效、不关面板：图标就在这一格上，点一下能立刻看见「未设 → A 点 → A-B → 清除」。
        // 【D1】标题直接写状态（复读 / 已设 A / A-B 中）：面板开着时进度条旁那枚 abHint 反馈胶囊
        // 被 .medium 面板盖住，点完什么都看不见 —— 状态必须长在这一格自己身上。
        utilityButton(icon: abIconName, title: abTitle,
                      label: abAccessibilityLabel,
                      hint: "第一下记 A 点，第二下记 B 点，第三下清除") {
            toggleABRepeat()
        }
        // 音质入口：没有当前集时不出；有起播证据时按钮直接写实际档位（128k/标准），
        // 没有真实档位时才显示「标准」，绝不列一个只能看不能选的假档位。
        if hasPlayableTrack {
            utilityButton(icon: "waveform", title: qualityButtonTitle,
                          label: qualityAccessibilityLabel) {
                runAfterToolsClose { activeSheet = .quality }
            }
        }
        // 换源：以前只有「取地址失败」的错误块里才有这个入口 —— 正常播放时想换个源听同一本
        // 根本找不到门。现在常驻这里：按书名去别的源找同一集，找不到会如实说。
        utilityButton(icon: "square.stack.3d.up", title: "换源", label: "换个源听",
                      enabled: !player.currentBookTitle.isEmpty) {
            sourceSwitchMessage = nil
            runAfterToolsClose { activeSheet = .sources }
        }
        // 评价：专辑评分 + 短评列表（数据来自专辑详情/评价接口）
        utilityButton(icon: "star.bubble", title: "评价", label: "查看这本书的评价",
                      enabled: player.currentAlbumId > 0) {
            runAfterToolsClose { activeSheet = .reviews }
        }
        // 音效入口：23 个喜马预设 + 原声，本地 DSP，不联网
        utilityButton(icon: "slider.horizontal.3", title: "音效", label: "音效") {
            runAfterToolsClose { openEffects() }
        }
        utilityButton(icon: "gobackward", title: "跳过", label: "跳过片头片尾") {
            let cur = player.currentSkip
            skipIntroDraft = cur.intro
            skipOutroDraft = cur.outro
            skipUseGlobal = player.isUseGlobalSkip
            runAfterToolsClose { activeSheet = .setup }
        }
        utilityButton(icon: "speaker.wave.2", title: "音量", label: "音量增强减弱") {
            volumeDraft = player.currentVolumeGainDb
            runAfterToolsClose { activeSheet = .volume }
        }
        // 没有当前书时 toggleFavorite() 会直接 return —— 按钮却仍可点，
        // 表现为「点了没反应」。这里直接把按钮禁用并降透明度。
        utilityButton(icon: isFavorite ? "heart.fill" : "heart",
                      title: "收藏",
                      label: isFavorite ? "取消收藏" : "收藏",
                      enabled: canFavorite) {
            // 同播放模式：就地生效，面板保留 —— 心形实心/空心就在这一格上。
            toggleFavorite()
        }
    }

    // （原「横滑收起」手势已删除：原生 sheet 自带拖拽关闭，自己再收一遍只会抢手势。）

    // MARK: - FLIP / 主按钮状态闭环

    private func flipAnimation(_ base: Animation) -> Animation {
        reduceMotion ? DS.Motion.reduced : base
    }

    /// 【R6/C1】锚点取值：`PlayerFlipAnchor` 的静态字典没有 remove API（定义在
    /// MiniPlayerBar.swift，不在本包 5 文件白名单内），所以 BottomDock 用 `.zero` 当清空哨兵。
    /// 宽高 ≤1 的矩形一律视为「没有锚点」—— 与 nil 等价，FLIP 走恒等分支。
    private func flipAnchor(_ slot: PlayerFlipSlot) -> CGRect? {
        guard let frame = PlayerFlipAnchor.frame(slot),
              frame.width > 1, frame.height > 1 else { return nil }
        return frame
    }

    /// FLIP 的启动时序：先让首帧落在迷你条位置（armed，无动画），下一拍再飞向终帧。
    /// 【R6/C1】自绘 dock 档有 cover（圆盘封面）与 play（中心图标组）锚点，但没有标题槽：
    /// 门槛改成「cover 必需，title/play 可选」，缺的只静止显形，不拖住整条 FLIP。
    private func startFlipIfReady() {
        guard !flipStarted,
              flipFrames[.cover] != nil,
              flipAnchor(.cover) != nil else { return }
        flipStarted = true
        if reduceMotion {
            // 减弱动态效果：不做位移/缩放，150ms 淡入（规范铁律 1：不要硬切）
            withAnimation(DS.Motion.reduced) {
                flipArmed = true
                flipSettled = true
            }
            return
        }
        flipArmed = true
        DispatchQueue.main.async {
            withAnimation(DS.Motion.depthIn) { flipSettled = true }
        }
    }

    private func utilityButton(icon: String, title: String, label: String,
                               hint: String? = nil,
                               enabled: Bool = true,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(DS.Font.headline)
                    .frame(width: transportIconSlot, height: transportIconSlot)
                Text(title)
                    .font(DS.Font.minimum)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
            // 禁用态必须看得出来：disabled 不会自动改色
            .foregroundStyle(.white.opacity(enabled ? 0.85 : 0.3))
            .frame(maxWidth: .infinity)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
        // 没传 hint 的入口给空串：等价于没有 hint（只有 A-B 复读需要操作提示）
        .accessibilityHint(hint ?? "")
    }

    /// 能收藏的前提：有当前书（toggleFavorite 内部也判一次，这里是给 UI 用的镜像）
    private var canFavorite: Bool {
        !player.currentBookUrl.isEmpty
    }

    // MARK: 播放模式按钮的外观

    /// 三枚 SF Symbol 覆盖四种模式：repeat=循环、repeat.1=单集、shuffle=随机。
    /// 顺序与列表循环共用 repeat，区别写在按钮文字和无障碍文案里。
    private var playModeIcon: String {
        switch player.playMode {
        case .single: return "repeat.1"
        case .shuffle: return "shuffle"
        case .sequential, .listLoop: return "repeat"
        }
    }

    /// 按钮下方的两个字（工具条一行放不下完整说法）
    private var playModeTitle: String {
        switch player.playMode {
        case .sequential: return "顺序"
        case .single: return "单集"
        case .listLoop: return "列表"
        case .shuffle: return "随机"
        }
    }

    /// 辅助功能读出来的完整模式名
    private var playModeFullTitle: String {
        switch player.playMode {
        case .sequential: return "顺序播放"
        case .single: return "单集循环"
        case .listLoop: return "列表循环"
        case .shuffle: return "随机播放"
        }
    }

    private var playModeAccessibility: String {
        "播放模式：" + playModeFullTitle + "，点按切换"
    }

    private func errorBlock(_ message: String) -> some View {
        VStack(spacing: 10) {
            Text(message)
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.9))
                .multilineTextAlignment(.center)
            if player.canRetry {
                Button("重试这一集") { player.retry() }
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
                    .accessibilityLabel("重试这一集")
            }
            // 以前换源要：播放页 → 返回 → 书架 → 分类页 → 选源重搜，四步。
            // 现在原地一步：这个源不行就换一个，不用离开播放页。
            Button("换个源听") {
                sourceSwitchMessage = nil
                activeSheet = .sources
            }
            .foregroundStyle(.white.opacity(0.9))
            .frame(minHeight: 44)
            .disabled(sourceSwitching)
            .accessibilityLabel("换个源听")

            // 付费集：给一个能走下去的动作，别让用户对着原因干瞪眼。
            // 已登录但没会员 → 去开通；未登录 → 去登录。文案统一，动作一致。
            if player.errorText?.contains("付费内容") == true {
                Button("去登录 / 开通会员") {
                    sourceSwitchMessage = nil
                    activeSheet = .login
                }
                .foregroundStyle(.white)
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 32)
    }

    private var seekSecs: Int { LocalStore.loadPlayPrefs().seekSeconds }

    private var mainIcon: String {
        switch player.state {
        case .playing: return "pause.fill"
        case .loading: return "hourglass"
        case .error: return "arrow.clockwise"
        case .paused, .stopped: return "play.fill"
        }
    }

    private func refreshFavorite() {
        isFavorite = player.currentIsFavorite
    }

    private func toggleFavorite() {
        guard !player.currentBookUrl.isEmpty else { return }
        isFavorite = player.toggleCurrentFavorite()
    }

    /// 当前这一集的书签条数（按钮样式与无障碍文案都要用）
    private func refreshBookmarkCount() {
        guard let id = player.currentTrackId, id != 0 else {
            currentBookmarkCount = 0
            return
        }
        currentBookmarkCount = LocalStore.bookmarks(trackId: id).count
    }

    @ViewBuilder
    private func sheetContent(_ sheet: PlayerSheet) -> some View {
        switch sheet {
        case .chapters:
            // 章节与队列是同一个面板的两段（「本书顺序」/「我排的顺序」）：
            // 顶栏「章节」开这一个 sheet，待播列表是面板里的第二段。
            // 【build195 修 P1】ChapterSheet 直接观察 Player：以前只传快照数组，
            // 刷新完成 objectWillChange 只让 PlayerView 重算，已呈现的 sheet 内容不保证重建，
            // 用户会看到「刷新转完但目录还是 20 章」。
            ChapterSheet(player: player,
                         onSelect: { trackId in
                             player.playChapter(trackId: trackId)
                             activeSheet = nil
                         },
                         onSelectQueue: { item in
                             // 待播列表：面板自己只读 Player 的队列快照，起播仍走 player.playQueueItem（→ playEpisode）
                             player.playQueueItem(item)
                             activeSheet = nil
                         })
        case .bookmark:
            bookmarkSheet
        case .reviews:
            // 【真机反馈 2026-12-12】在播放页就能看这本书的评价，不用退回专辑页
            reviewsSheet
        case .sleep:
            sleepSheet
        case .speed:
            speedSheet
        case .quality:
            qualitySheet
        case .effects:
            effectsSheet
        case .volume:
            volumeSheet
        case .setup:
            setupSheet
        case .sources:
            sourceSwitcher
        case .login:
            WebViewContainer(
                urls: LoginEndpoints.candidates,
                onLoggedIn: {
                    SharedBridge.invalidateSession()
                    NotificationCenter.default.post(name: .loginStateChanged, object: nil)
                    activeSheet = nil
                },
                onCancel: { activeSheet = nil }
            )
            // 【LG9】DS.Palette.surfaceBright == Color(uiColor: .systemBackground)，逐字等价。
            // 不是 DS.Palette.surface（那个是 secondarySystemGroupedBackground，分组灰，会改色）。
            .presentationBackground(DS.Palette.surfaceBright)
        }
    }

    // MARK: - 书签（2026-12-09）

    /// 书签面板：记下**当前这一秒**，备注可选。
    /// 位置读的是 player.currentPositionMs（毫秒），和进度、列表同一口径。
    private var bookmarkSheet: some View {
        SheetContainer {
            SheetTitle(icon: "bookmark.fill", title: "添加书签")
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text(bookmarkPositionText)
                    .font(DS.Font.subheadline)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(bookmarkBookHint)
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            TextField("备注（可选，最多 \(LocalStore.bookmarkNoteLimit) 字）",
                      text: $bookmarkNote, axis: .vertical)
                .font(DS.Font.body)
                .lineLimit(3...6)
                .padding(DS.Space.m)
                .background(DS.Palette.surfaceDim,
                            in: RoundedRectangle(cornerRadius: DS.Radius.m))

            HStack(spacing: DS.Space.m) {
                Button("取消") { activeSheet = nil }
                    .buttonStyle(SheetSecondaryButtonStyle())
                Button("保存书签") {
                    saveBookmark()
                    refreshBookmarkCount()
                    activeSheet = nil
                }
                .buttonStyle(SheetPrimaryButtonStyle())
            }
        }
    }

    /// 拍快照：只在点开按钮那一刻调一次
    private func captureBookmarkDraft() {
        guard let trackId = player.currentTrackId, trackId != 0 else {
            bookmarkDraft = nil
            return
        }
        bookmarkNote = ""
        bookmarkDraft = BookmarkDraft(
            trackId: trackId,
            episodeTitle: player.nowPlaying,
            episodeIndex: player.currentEpisodeIndex,
            bookUrl: player.currentBookUrl,
            bookTitle: player.currentBookTitle,
            albumId: player.currentAlbumId,
            sourceId: player.currentSourceId,
            positionMs: player.currentPositionMs,
            episodeUrl: player.currentEpisodeUrl
        )
    }

    /// 面板第一行：这一集叫什么 + 这一刻是多少分多少秒（读快照，不读实时位置）
    private var bookmarkPositionText: String {
        guard let draft = bookmarkDraft else { return "还没有开始播放" }
        let seconds = max(0, draft.positionMs) / 1000
        let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
        return draft.episodeTitle.isEmpty ? clock : draft.episodeTitle + " · " + clock
    }

    /// 面板第二行：本书已有几条书签（给用户一个「标过什么」的参照）
    private var bookmarkBookHint: String {
        guard let draft = bookmarkDraft else { return "全部书签在「我的 → 书签」" }
        let count = LocalStore.bookmarks(bookUrl: draft.bookUrl, sourceId: draft.sourceId).count
        if count > 0 {
            return "本书已标记 \(count) 处 · 全部书签在「我的 → 书签」"
        }
        return "全部书签在「我的 → 书签」"
    }

    private func saveBookmark() {
        guard let draft = bookmarkDraft else { return }
        LocalStore.addBookmark(
            bookUrl: draft.bookUrl,
            sourceId: draft.sourceId,
            albumId: draft.albumId,
            bookTitle: draft.bookTitle,
            trackId: draft.trackId,
            episodeTitle: draft.episodeTitle,
            episodeIndex: draft.episodeIndex,
            positionMs: draft.positionMs,
            note: bookmarkNote.trimmingCharacters(in: .whitespacesAndNewlines),
            episodeUrl: draft.episodeUrl
        )
        // 书签是口味信号之一：写完立刻让情绪排序与「猜你喜欢」重算，别等 60 秒缓存过期
        TagStore.notifyTasteChanged()
    }

    // sheet 面板的修饰层。单独抽成一个返回 some View 的函数：
    // 直接在 .sheet(item:) 的 @ViewBuilder 闭包里对 sheetContent(sheet) 链修饰会报
    // 「value of type 'some View' has no member 'onDismiss'」——构建器里对不透明类型做成员查找不成立。
    // 面板关闭的取消动作改由 body 上的 onChange(of: activeSheet) 承担（onDismiss 在不透明 View 上编译不过）。
    /// 面板高度策略：长列表给固定档，短面板按内容自适应（不压住下方工具条）。
    private func detents(for sheet: PlayerSheet) -> Set<PresentationDetent> {
        // 【2026-12-09 按控件数复核定档】上次审计逐个面板数了控件：
        //   effects 只有 3 个控件，却被放进「长列表组」（半屏 → 2/3 空白）
        //   volume 只有 1 个滑杆，配 220pt 面板 → 一大片空
        //   sleep 有 9 个控件，默认落最小档 220 → 内容被裁，还要手动往上拉
        //   bookmark 有可换行的 TextField，自定义 .height 档不随键盘增高 → 备注框被键盘挡住
        // 所以按「实际内容高度」重新分档，不是按面板名字猜。
        switch sheet {
        case .chapters:
            // 真长列表：medium 起步，可上拉到大屏（待播列表那一段还要留出拖动排序的空间）
            return [.medium, .large]
        case .effects:
            // 3 个控件：给 260 足够，不需要半屏
            return [.height(260), .medium]
        case .volume:
            // 【H2】多了「系统音量」一段（滑杆 32 + 两行说明）：150 会裁掉，给 250，
            // 另留 medium 给超大字号。fixedChrome 与滑杆面板高度无关，不用改。
            return [.height(250), .medium]
        case .sleep:
            // 9 个控件：220 会裁掉一半。默认给 320，另留 medium 给超大字号
            return [.height(320), .medium]
        case .speed, .quality:
            return [.height(220), .height(320), .medium]
        case .bookmark:
            // 有可换行 TextField：必须留 .large，否则键盘弹出后备注框被挡
            return [.height(260), .medium, .large]
        case .sources, .login, .setup, .reviews:
            // 源管理/登录/引导/评价：内容高度不定（WebView/长列表），给大档
            return [.large]
        }
    }

    // 【2026-12-09】不需要额外的 defaultDetent：
    // .presentationDetents 未指定 selection 时，SwiftUI 默认选**最小**的一档。
    // 所以每个面板把「期望的默认高度」放在集合里最小位置即可：
    //   volume 150 / effects 260 / bookmark 260 / sleep 320 —— 全是各自集合里最小的。
    // （sleep 有 9 个控件，320 才是对的高度；原来 220 会裁掉一半。）

    private func sheetPanel(_ sheet: PlayerSheet) -> some View {
        sheetContent(sheet)
            // 【2026-12-08 用户反馈：弹窗压住播放页的按键】
            // 原来一律 .medium（固定半屏），而工具条/播放键也正好在下半屏 → 必然重叠。
            // 现在分两类：
            //  · 长列表（章节/音效）保留 medium+large（内容确实需要空间，且用户会主动滚动）
            //  · 短面板（倍速/定时/音质/音量）用 .height 自适应，弹窗只占内容需要的高度，
            //    底下的工具条仍然露出来、可点，不再被压住。
            .presentationDetents(detents(for: sheet))
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(24)
            // 显式给不透明底：播放页背景是 ignoresSafeArea 的虚化图，
            // sheet 若取默认半透明材质，会透出后面的海报色，看起来「sheet 变透明」。
            // 【LG9】surfaceBright == .systemBackground（不透明），保持这里「必须不透明」的原意。
            .presentationBackground(DS.Palette.surfaceBright)
    }

    // MARK: - 音质

    /// 有没有「当前这一集」。没有的话工具条不出音质入口（避免对着空状态弹面板）。
    private var hasPlayableTrack: Bool {
        (player.currentTrackId ?? 0) > 0 || !player.nowPlaying.isEmpty
    }

    /// 换集 / 换书 / 换源都要重新读档位，作为 .task(id:) 的身份
    private var qualityLookupKey: String {
        [player.currentSourceId, player.currentBookUrl,
         String(player.currentTrackId ?? 0)].joined(separator: "|")
    }

    /// 实测码率的短名（96k）。空 = 还没测出来或明确无法测量 —— 不拿 label 冒充。
    private var measuredBitrateShort: String {
        guard let ev = player.currentActualBitrate, let kbps = ev.kbps,
              kbps.isFinite, kbps > 0 else { return "" }
        return "\(Int(kbps.rounded()))k"
    }

    /// 实际档位的短名（128k / 标准）。空 = 还没起播或判断不出 —— 不能拿偏好冒充。
    private var actualQualityShort: String {
        let label = player.currentActualQualityLabel
        guard !label.isEmpty, label != "未标注" else { return "" }
        return label.components(separatedBy: "（").first ?? label
    }

    /// 底部按钮显示**实际**档位（需求 3）：起播了就写实际（128k / 标准）；
    /// 还没起播才退回旧语义（有可选档 = 音质，没有 = 标准）。
    private var qualityButtonTitle: String {
        // 有实测就显示实测（唯一能证明实际码率的数字）；否则退回地址标记。
        if !measuredBitrateShort.isEmpty { return measuredBitrateShort }
        if !actualQualityShort.isEmpty { return actualQualityShort }
        if qualityLookupDone && qualityLevels.count <= 1 { return "标准" }
        return "音质"
    }

    /// 这个源记住的档位
    private var currentQualityLabel: String {
        SourceSettings.quality(for: player.currentSourceId)
    }

    /// 记住的档位可能在这一集不存在（比如换到只有 64k 的集）：按自动算，
    /// 面板里另起一行说清楚，别让勾落在空气上。
    private var effectiveQualityLabel: String {
        let stored = currentQualityLabel
        if stored != SourceSettings.qualityAuto,
           !qualityLevels.contains(where: { $0.label == stored }) {
            return SourceSettings.qualityAuto
        }
        return stored
    }

    private var qualityAccessibilityLabel: String {
        // 【LG12 审计】和 measuredBitrateShort 口径对齐：先判 isFinite 再 Int()。
        // Int(Double) 遇到 NaN / ±∞ 会**直接 trap（进程崩）**。当前生产端（Player.actualBitrateKbps）
        // 内部有 guard kbps.isFinite，所以今天不会崩；但那个不变量不在这个文件里，
        // 这里自保一次，免得以后谁改了 Player.swift 就把崩溃点丢给 UI。
        if let kbps = player.currentActualBitrate?.kbps, kbps.isFinite, kbps > 0 {
            return "音质，实测 " + String(Int(kbps.rounded())) + " kbps"
        }
        let actual = player.currentActualQualityLabel
        if !actual.isEmpty { return "音质，地址标记 " + actual }
        return "音质，当前 " + SourceSettings.displayQuality(effectiveQualityLabel)
    }

    /// 读当前集真实档位：详情缓存里同一本书的章节表（内存优先，未命中再后台读盘）。
    /// 不联网、不猜：读不到就是没有，面板按「本次未实测」标注。
    private func reloadQualityLevels() async {
        qualityLookupToken += 1
        let token = qualityLookupToken
        let key = qualityLookupKey
        let sourceId = player.currentSourceId
        let bookUrl = player.currentBookUrl
        let trackId = player.currentTrackId ?? 0
        qualityLookupDone = false
        // 本次探测证据先清空：换集/换书后旧证据不能挂在新一集上
        qualityProbeAttempted = false
        qualityProbeLabels = []
        guard trackId > 0, !bookUrl.isEmpty else {
            if token == qualityLookupToken, key == qualityLookupKey {
                qualityLevels = []
                qualityLookupDone = true
            }
            return
        }
        var rows: [SharedBridge.EpisodeRow]?
        if let hit = DetailCache.peek(sourceId: sourceId, bookUrl: bookUrl) {
            rows = hit.rows
        } else if let loaded = await DetailCache.loadOffMain(sourceId: sourceId, bookUrl: bookUrl) {
            rows = loaded.rows
        }
        // 等读盘期间可能已经换集/换书了：旧结果直接丢，不能盖掉新一轮
        guard token == qualityLookupToken, key == qualityLookupKey else { return }
        let row = rows?.first { $0.trackId == trackId }
        var raw = row?.qualityOptions ?? ""
        if raw.isEmpty { raw = row?.bitrateOptions ?? "" }
        // 详情缓存通常只有 64k/32k；喜马登录态的 128k/320k 要按需探测一次。
        // 引擎保证失败原样返回 known（未登录/404/无 cookie 都不抛），不会拖垮面板。
        // [复查H R3] 引擎契约写得很清楚：高码率探测是"打开面板时调一次"，
        // 不要放进换集路径 —— 那是一集一次请求（喜马每章 4s 级），
        // 会占掉同源 1req/s 的单飞额度、拖慢取地址甚至触发限流。
        // 现在只有音质面板真的打开时才探测；body 上的 .task(id:) 把「面板是否打开」也算进 id，
        // 打开面板会重新触发一次，换集/换书同理。
        var probeLabels: Set<String> = []
        var probeAttempted = false
        if trackId > 0, activeSheet == .quality {
            // [复核2 R1] 引擎契约是「失败原样返回 known、成功返回 known ∪ probed」，
            // 所以返回串里**天然包含缓存档位**。直接整串当探测结果，会把 64k/32k 缓存
            // 也标成「实测可播」——探测失败时甚至全部档位都这么标，正好违背这块的初衷。
            // 先记下已知集合，事后做差集，只有差集里的才是本次真测出来的。
            let knownLabels = Set(SourceSettings.qualityOptions(from: raw).map { $0.label })
            let probed = await SharedBridge.qualities(sourceId: sourceId, trackId: trackId, known: raw)
            let parsed = SourceSettings.qualityOptions(from: probed)
            if !parsed.isEmpty {
                raw = probed
                probeLabels = Set(parsed.map { $0.label }).subtracting(knownLabels)
            }
            // 探测返回空也是一次「探测过」：面板要把缓存档位标成「本次探测未返回」，
            // 不能假装它们是本次实测出来的（需求 4：每个档位要标来源）。
            probeAttempted = true
        }
        // 探测可能花掉 1.5 秒：回来再确认一次没换集/换书，否则旧结果会盖掉新一轮
        guard token == qualityLookupToken, key == qualityLookupKey else { return }
        qualityProbeLabels = probeLabels
        qualityProbeAttempted = probeAttempted
        qualityLevels = SourceSettings.qualityOptions(from: raw)
        qualityLookupDone = true
        CrashLog.write("UI", "quality levels=\(qualityLevels.count) src=\(sourceId) track=\(trackId)")
    }

    /// 单档说明（review R9）：0 档用「仅标准」兜底；1 档把真实档位名写出来，
    /// 不再给它配一个「自动」（两者等价）。
    private var singleQualityText: String {
        if let only = qualityLevels.first {
            return "这个源这一集只有「\(only.label)」这一档，没有可切换的音质。"
        }
        return "这个源这一集只给了一档标准音质，没有可切换的档位。"
    }

    private var qualitySheet: some View {
        SheetContainer {
            SheetTitle(icon: "waveform", title: "音质")
            VStack(alignment: .leading, spacing: 4) {
                Text(SourceSettings.displayName(player.currentSourceId))
                    .font(.subheadline.weight(.semibold))
                Text(player.nowPlaying.isEmpty ? "当前没有播放中的章节" : player.nowPlaying)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 需求 2：面板顶部先给「当前实际」——来自起播时的最终 URL（player 真实状态），
            // 不是用户偏好；两者不一致会当场写出来，避免「面板有 128k 但实际 64k」的错觉。
            actualQualityBanner

            if !qualityLookupDone {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在读取这一集的档位…")
                        .font(.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // 档位列表按喜马阶梯固定成 4 行（task-73）：0 标准 / 1 高清 / 2 超清 / 3 无损。
                // 源没给的档位明确写「源未提供」且不可点；有 ≥2 个可选档才出「自动」行
                // （R9：只有一档时自动和那一档等价，不造两个选项）。
                if !qualityLevels.isEmpty {
                    // [诊断] 源这次到底返回了哪些档位，原样列出来 —— 用户可在手机/平板上直接对照，
                    // 判断是「服务端没给」还是「我们没取」。
                    Text("源返回档位：" + qualityLevels.map { $0.label }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 2)
                }
                if qualityLevels.isEmpty {
                    Text(singleQualityText)
                        .font(.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(spacing: 0) {
                    if qualityLevels.count >= 2 {
                        qualityRow(label: SourceSettings.qualityAuto,
                                   detail: autoQualityDetail,
                                   selected: effectiveQualityLabel == SourceSettings.qualityAuto) {
                            selectQuality(SourceSettings.qualityAuto)
                        }
                        Divider().opacity(0.3)
                    }
                    ForEach(QualityTier.allCases) { tier in
                        qualityTierRow(tier)
                        if tier != .lossless { Divider().opacity(0.3) }
                    }
                }
            }

            if qualityLookupDone, currentQualityLabel != effectiveQualityLabel {
                // 需求 4：记住的档位本集源没给 —— 标成「源未提供」，不装成可选项
                qualityMissingRow(currentQualityLabel)
            }

            Text("按源记住，只影响「\(SourceSettings.displayName(player.currentSourceId))」：下一次取地址（换集或重新播放）生效。顶部「实测码率」= 总字节 ÷ 时长（Content-Range / HEAD / 本地文件），拿不到就写无法测量，不按档位猜。")
                .font(.caption2)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("关闭") { activeSheet = nil }
                .buttonStyle(SheetSecondaryButtonStyle())
        }
    }

    private func qualityRow(label: String, detail: String, selected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(.callout)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption2)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : DS.Palette.onSurfaceVariant.opacity(0.6))
            }
            .contentShape(Rectangle())
            .frame(minHeight: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (selected ? "，当前选择" : ""))
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - 喜马档位阶梯（task-73：0 标准 / 1 高清 / 2 超清 / 3 无损）

    /// 引擎的 qualityOptions 只有「label|url」，没有 level 字段：
    /// 这里按码率/关键字把真实档位映射到喜马的 0..3 阶梯，用于固定 4 行展示。
    private enum QualityTier: Int, CaseIterable, Identifiable {
        case standard = 0
        case high = 1
        case ultra = 2
        case lossless = 3

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .standard: return "0 标准"
            case .high: return "1 高清"
            case .ultra: return "2 超清"
            case .lossless: return "3 无损"
            }
        }

        /// 源未提供时补一句这一档大概是什么，别让用户对着四个名字猜。
        var hint: String {
            switch self {
            case .standard: return "24k / 32k"
            case .high: return "64k"
            case .ultra: return "128k 及以上"
            case .lossless: return "FLAC 无损"
            }
        }
    }

    /// 按 label 里的数字映射阶梯（"128k" / "M4A_128" 都取 128；"标准/高清" 走关键字）。
    private func qualityTier(ofLabel label: String) -> QualityTier {
        let text = label.lowercased()
        // [实测] 喜马播放页无损档的标签是 FHQ（地址才是 .flac）；不认它会被归到「标准」。
        if text.contains("flac") || text.contains("lossless") || text.contains("无损")
            || text.contains("fhq") || text == "sq" {
            return .lossless
        }
        // 用声明码率解析（能认出 "2 超清 128kbps"），不要把所有数字糊在一起当码率
        let kbps = declaredKbps(label) ?? 0
        // [真解锁] 无损档的标签是 "1500k"（由 type=FHQ 换算），实测 1300~2123 kbps；
        // 之前只认 flac/lossless 字样，会把无损归到「超清」。
        if kbps >= 1000 { return .lossless }
        if kbps >= 96 { return .ultra }      // 128k / 320k
        if kbps >= 48 { return .high }       // 64k
        if kbps > 0 { return .standard }     // 24k / 32k
        if text.contains("超清") { return .ultra }
        if text.contains("高清") { return .high }
        return .standard
    }

    private func qualityTier(of option: AudioQualityOption) -> QualityTier {
        qualityTier(ofLabel: option.label)
    }

    /// 同一阶梯里源给了多条（如 24k + 32k）时取最高那条作为这一档的代表。
    private func bestQualityOption(in tier: QualityTier) -> AudioQualityOption? {
        qualityLevels
            .filter { qualityTier(of: $0) == tier }
            .max { (declaredKbps($0.label) ?? $0.bitrateKbps ?? 0) < (declaredKbps($1.label) ?? $1.bitrateKbps ?? 0) }
    }

    /// 固定档位行：有档可选 → 勾选/可点；源未提供 → 灰掉、不可点（task-73 要求 2）。
    private func qualityTierRow(_ tier: QualityTier) -> some View {
        let option = bestQualityOption(in: tier)
        // [审查3 R2] 勾选按真实 label，不按"档"：
        // 源同时给 128k 与 320k 时两档都归"超清"，只比档会让存的 128k 在 320k 那行打勾，
        // 用户点一下就被改成 320k（弱网/流量用户直接退步）。
        let selected = effectiveQualityLabel != SourceSettings.qualityAuto
            && effectiveQualityLabel == option?.label
        return Button {
            if let option { selectQuality(option.label) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tier.title).font(.callout)
                    Text(option.map { qualityLevelDetail($0) } ?? "源未提供 · \(tier.hint)")
                        .font(.caption2)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                if let option, let alt = siblingLabels(option).first {
                    // [审查3 R2] 同档还有其它档位时明确写出来，避免用户以为这一档只有最高那条。
                    Text(alt).font(.caption2).foregroundStyle(.tertiary)
                }
                if option != nil {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(selected ? Theme.accent : DS.Palette.onSurfaceVariant.opacity(0.6))
                } else {
                    Image(systemName: "minus.circle")
                        .font(.title3)
                        .foregroundStyle(DS.Palette.onSurfaceVariant.opacity(0.6))
                }
            }
            .contentShape(Rectangle())
            .frame(minHeight: 46)
            .opacity(option == nil ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(option == nil)
        .accessibilityLabel(tier.title + (option == nil ? "，源未提供" : (selected ? "，当前选择" : "")))
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
    }

    /// 同档里的其它档位（如超清同时有 128k/320k），只用于在行尾提示，不影响点击。
    private func siblingLabels(_ option: AudioQualityOption) -> [String] {
        let tier = qualityTier(of: option)
        return qualityLevels
            .filter { qualityTier(of: $0) == tier && $0.label != option.label }
            .map { $0.label }
    }

    /// 顶部「实测码率」横幅：字节 ÷ 时长，来自 AVPlayer 实际拿到的总字节与解码时长。
    /// 档位 label 只作为「地址标记」参考，不拿它冒充实际 —— 这是 task-83 的核心。
    private var actualQualityBanner: some View {
        let ev = player.currentActualBitrate
        let label = player.currentActualQualityLabel
        let host = player.currentActualQualityHost
        let measured = ev?.kbps != nil
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: measured ? "checkmark.seal.fill" : (ev == nil ? "waveform" : "questionmark.circle"))
                .font(.footnote)
                .foregroundStyle(measured ? Theme.accent : DS.Palette.onSurfaceVariant)
            VStack(alignment: .leading, spacing: 3) {
                Text(bitrateHeadline(ev))
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if let ev {
                    Text(bitrateEvidenceText(ev))
                        .font(.caption2)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(bitrateCompareText(ev))
                        .font(.caption2)
                        .foregroundStyle(measured ? Color.primary.opacity(0.85) : DS.Palette.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !label.isEmpty || !host.isEmpty {
                    Text("地址标记 \(label.isEmpty ? "未标注" : label)（仅标记，不是实测）"
                         + (host.isEmpty ? "" : " · host \(host)"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(DS.Space.gapTitle)   // = 10，与原来一致；不再裸写数字
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.m))
    }

    private func bitrateHeadline(_ ev: Player.BitrateEvidence?) -> String {
        guard let ev else {
            return player.currentActualQualityLabel.isEmpty
                ? "当前还没有起播，暂无实测码率"
                : "正在按字节/时长测量…"
        }
        // 【LG12】同上：Int(Double) 前必须 isFinite，否则 NaN/∞ 直接 trap。
        guard let kbps = ev.kbps, kbps.isFinite, kbps > 0 else { return "无法测量实际码率" }
        return "实测 \(Int(kbps.rounded())) kbps（字节 ÷ 时长）"
    }

    private func bitrateEvidenceText(_ ev: Player.BitrateEvidence) -> String {
        if ev.kbps != nil {
            var text = "\(bytesText(ev.bytes)) ÷ \(secondsText(ev.seconds)) · 来源 \(evidenceSourceText(ev.source))"
            if !ev.note.isEmpty { text += " · \(ev.note)" }
            return text
        }
        return ev.note.isEmpty ? "没有总字节或时长，按规则不猜" : ev.note
    }

    /// 实测值 vs 所选档位：按声明的 kbps 对照（不是按 label 推算实际）。
    /// 容差 18%：128k 的 MP3 实测通常 120~135，AAC 66k 实测 ~64~68。
    private func bitrateCompareText(_ ev: Player.BitrateEvidence) -> String {
        // 【LG12】同上：下面有 Int(measured.rounded())，先挡 NaN/∞。
        guard let measured = ev.kbps, measured.isFinite, measured > 0 else { return "不按档位 label 推算实际码率" }
        let requested = currentQualityLabel
        let candidates = declaredLevels(include: requested)
        let mInt = Int(measured.rounded())
        if requested != SourceSettings.qualityAuto, let selKbps = declaredKbps(requested) {
            if abs(measured - Double(selKbps)) <= kbpsTolerance(selKbps) {
                return "实测 \(mInt) kbps · 与所选 \(requested) 的声明值吻合"
            }
            let nearest = candidates.min {
                abs(Double($0.kbps) - measured) < abs(Double($1.kbps) - measured)
            }
            if let n = nearest, abs(Double(n.kbps) - measured) <= kbpsTolerance(n.kbps) {
                return "实测 \(mInt) kbps（所选 \(requested)，声明 \(n.kbps)k）——CDN 实际码率与档名不一定一致"
            }
            let below = candidates.filter { Double($0.kbps) < measured }.max { $0.kbps < $1.kbps }
            let above = candidates.filter { Double($0.kbps) > measured }.min { $0.kbps < $1.kbps }
            if let b = below, let a = above {
                return "实测 \(mInt) kbps（所选 \(requested)，声明档位 \(b.label)/\(a.label) 之间）"
            }
            return "实测 \(mInt) kbps（所选 \(requested)，无对应声明档位）"
        }
        if requested == SourceSettings.qualityAuto {
            let nearest = candidates.min {
                abs(Double($0.kbps) - measured) < abs(Double($1.kbps) - measured)
            }
            if let n = nearest, abs(Double(n.kbps) - measured) <= kbpsTolerance(n.kbps) {
                return "自动档：实测 \(mInt) kbps ≈ \(n.label)"
            }
            return "自动档：实测 \(mInt) kbps 没有对应的声明档位"
        }
        return "所选「\(requested)」没有声明码率，无法对照；实测 \(mInt) kbps"
    }

    /// 从 label 里读「声明码率」，只用于把实测值归到哪一档；
    /// 支持 128k / 128kbps / "2 超清 128kbps"；Q2/默认 这种没有数字的不猜。
    private func declaredKbps(_ label: String) -> Int? {
        let lower = label.lowercased()
        // [实测] FHQ = 无损（约 1300 kbps），给个能参与排序的声明值
        if lower.contains("fhq") || lower.contains("flac") || lower.contains("lossless")
            || lower.contains("无损") || lower == "sq" { return 1500 }
        if let r = lower.range(of: "[0-9]{1,4}\\s*k(bps)?", options: .regularExpression) {
            let digits = lower[r].filter { $0.isNumber }
            if let n = Int(digits), n >= 8, n <= 4000 { return n }
        }
        let prefix = lower.prefix { $0.isNumber }
        if !prefix.isEmpty, let n = Int(prefix), n >= 8, n <= 2000 { return n }
        return nil
    }

    private func kbpsTolerance(_ declared: Int) -> Double {
        max(12.0, Double(declared) * 0.18)
    }

    private func declaredLevels(include requested: String) -> [(label: String, kbps: Int)] {
        var out: [(label: String, kbps: Int)] = qualityLevels.compactMap { opt in
            guard let d = declaredKbps(opt.label) else { return nil }
            return (opt.label, d)
        }
        if requested != SourceSettings.qualityAuto, !out.contains(where: { $0.label == requested }),
           let d = declaredKbps(requested) {
            out.append((requested, d))
        }
        return out
    }

    private func bytesText(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "未知大小" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func secondsText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "未知时长" }
        return "\(Int(seconds.rounded())) 秒"
    }

    private func evidenceSourceText(_ source: String) -> String {
        var parts: [String] = []
        if source.contains("content-range") { parts.append("Content-Range") }
        if source.contains("head") { parts.append("HEAD") }
        if source.contains("local-file") { parts.append("本地文件") }
        if source.contains("item-duration") { parts.append("解码时长") }
        if source.contains("url-duration") { parts.append("URL duration") }
        return parts.isEmpty ? "未知" : parts.joined(separator: " + ")
    }

    /// 每个档位标注来源（需求 4）：本次探测真的返回了 = 实测可播；否则照实说没返回。
    private func qualityLevelDetail(_ option: AudioQualityOption) -> String {
        var parts: [String] = []
        if qualityProbeAttempted {
            parts.append(qualityProbeLabels.contains(option.label) ? "本次探测到" : "本次未探测到 · 缓存档位")
        } else {
            parts.append("源档位")
        }
        // 声明码率只用来「把实测值归到哪一档」，不是实际码率本身。
        let declared = declaredKbps(option.label) ?? option.bitrateKbps
        if let declared {
            parts.append("声明 \(declared) kbps")
            if let measured = player.currentActualBitrate?.kbps,
               abs(measured - Double(declared)) <= kbpsTolerance(declared) {
                parts.append("当前实测吻合")
            }
        } else if !option.detailText.isEmpty {
            parts.append(option.detailText)
        }
        return parts.joined(separator: " · ")
    }

    private var autoQualityDetail: String {
        // 只有本次探测真的返回了档位才算「实测最高」；缓存档位不能冒充
        // [复核2 R2] 差集为空 = 本次没测出任何比缓存更高的档位，不能说「实测最高」。
        if qualityProbeAttempted, !qualityProbeLabels.isEmpty,
           let best = qualityLevels.max(by: { ($0.bitrateKbps ?? 0) < ($1.bitrateKbps ?? 0) }) {
            return "本次实测最高：\(best.label)"
        }
        return "在源给的档位里挑最高的一档"
    }

    /// 记住的档位本集源没给：标「源未提供」，且不可选（需求 4）
    private func qualityMissingRow(_ label: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Text("源未提供（本集没有这一档，选了不会生效）")
                    .font(.caption2)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
            Spacer(minLength: 8)
            Image(systemName: "xmark.circle")
                .font(.title3)
                .foregroundStyle(DS.Palette.onSurfaceVariant.opacity(0.6))
        }
        .frame(minHeight: 44)
        .accessibilityLabel(label + "，源未提供")
    }

    /// 选档：只写偏好，不打断当前播放。
    /// 本集已经取出地址在播了，换档要等下一次取地址（换集/重试）才生效 —— 这里不偷偷重启。
    private func selectQuality(_ label: String) {
        SourceSettings.setQuality(label, for: player.currentSourceId)
        // 旧档位解析出来的地址立刻作废：下一次取地址按新档位来（不打断正在播的这集）
        player.clearResolvedURLCache()
        CrashLog.write("UI", "quality pick=\(label) src=\(player.currentSourceId) track=\(player.currentTrackId ?? 0)")
        activeSheet = nil
    }

    // MARK: - 音效（喜马 23 预设 + 原声，本地 DSP）

    /// 打开面板前把真实生效值同步到 UI 状态：原声 = 喜马 id 为 nil。
    private func openEffects() {
        effectsSelection = AudioEffects.shared.currentXmlyId
        activeSheet = .effects
    }

    /// 点选立即生效并持久化（AudioEffects 落 UserDefaults；这里不碰网络、不重起播放）。
    private func applyEffect(_ id: String?) {
        effectsSelection = id
        if let id {
            AudioEffects.shared.applyXmly(id: id)
        } else {
            // 原声要把内置预设也关掉：applyXmly(nil) 只管喜马预设，内置预设是另一条路。
            if player.audioEffectPreset != .original {
                player.setAudioEffectPreset(.original)
            }
            AudioEffects.shared.applyXmly(id: nil)
        }
        CrashLog.write("UI", "effect pick=\(id ?? "original")")
    }

    private var effectsSheet: some View {
        SheetContainer {
            SheetTitle(icon: "slider.horizontal.3", title: "音效")
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("音效强度").font(.caption)
                    Spacer()
                    Text(String(format: "%.0f%%", AudioEffects.shared.intensity * 100))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Slider(value: Binding(
                    get: { Double(AudioEffects.shared.intensity) },
                    set: { AudioEffects.shared.setIntensity(Float($0)) }
                ), in: 0...1.5, step: 0.05)
                Text("100% = 原始参数；调低更自然，调高更明显（上限 150%）")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(.bottom, 4)
            Text("喜马拉雅 23 个音效预设。标「近似」的是环境音/降噪/修复类：单条 DSP 链只能复刻频谱倾向，听感不等于原版；其余为实测参数。")
                .font(.caption2)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            // DSP 自证（task-82）：每秒刷一次。列表有 24 项，放最底部要滚很久才看得到，
            // 这里放在 intro 下方 —— 点开面板第一屏就能看到 tap 到底有没有在跑。
            // health=未收到音频（notRunning）时用橙色，表示 audioMix 没生效/没收到 buffer。
            TimelineView(.periodic(from: Date(), by: 1)) { _ in
                // 原声（旁路）时 samples 恒为 0，dspHealth 可能是 .pending 或上次的 .notRunning：
                // 这不是故障，不能亮橙色（task-82 补充判据）。
                let enabled = AudioEffects.shared.isEffectEnabled
                let health = AudioEffects.shared.dspHealth
                let text = enabled
                    ? "DSP 自检 · " + AudioEffects.shared.debugStatusText
                    : "DSP 未启用（原声）"
                Text(text)
                    // DSP 诊断小字：用最小字号令牌（11pt，比 10 更可读）
                    .font(DS.Font.minimum.monospaced())
                    .foregroundStyle(enabled && health == .notRunning ? Color.orange : DS.Palette.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(text)
            }

            if let builtIn = currentBuiltInEffectNote {
                Text(builtIn)
                    .font(.caption2)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(spacing: 0) {
                effectRow(id: nil, name: "原声",
                          detail: "关闭音效链，旁路零开销",
                          selected: effectsSelection == nil && player.audioEffectPreset == .original)
                ForEach(XmlyEffects.all) { preset in
                    Divider().opacity(0.3)
                    effectRow(id: preset.id, name: preset.name,
                              // 带官方场景音素材的，直接标「原版场景音」——那部分是原始音频，不是近似。
                              detail: preset.ambience != nil ? "原版场景音"
                                    : (XmlyDSP.hasExact(preset.id) ? "官方参数 · 逐段精确"
                                       : (preset.isApproximate ? "近似" : "实测参数")),
                              selected: effectsSelection == preset.id)
                }
            }

            Button("关闭") { activeSheet = nil }
                .buttonStyle(SheetSecondaryButtonStyle())
        }
    }

    /// 内置 6 预设还开着时提醒一句：本面板的勾选只代表喜马预设。
    private var currentBuiltInEffectNote: String? {
        guard player.audioEffectPreset != .original, AudioEffects.shared.currentXmlyId == nil else { return nil }
        return "当前用的是内置预设「\(player.audioEffectPreset.title)」（设置 → 音效）。点下面任意一项会替换它。"
    }

    private func effectRow(id: String?, name: String, detail: String, selected: Bool) -> some View {
        Button {
            applyEffect(id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.callout)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(detail == "近似" ? DS.Palette.warningStrong : DS.Palette.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : DS.Palette.onSurfaceVariant.opacity(0.6))
            }
            .contentShape(Rectangle())
            .frame(minHeight: 46)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name + (detail == "近似" ? "，近似" : "") + (selected ? "，当前选择" : ""))
        .accessibilityAddTraits(selected ? AccessibilityTraits.isSelected : [])
    }

    // MARK: - 换个源听

    /// 可选源清单：排除当前源；用户若在「源管理」里限定了启用集，只列启用的。
    private var switchableSources: [SharedBridge.SourceItem] {
        // 全部列出来，只排除当前正在用的那个源。
        // 这里**不**按「源管理」里的启用集过滤：那个设置控制的是浏览页里显示哪些站，
        // 不是「播放失败时允许换到哪些站」—— 换源本来就是救命动作，不该被限量。
        SharedBridge.allSources().filter { $0.id != player.currentSourceId && $0.detail && $0.audio && SourceSettings.isPhaseOne($0.id) }
    }

    private var sourceSwitcher: some View {
        SheetContainer {
            SheetTitle(icon: "square.stack.3d.up.fill", title: "换个源听")
            if sourceSwitching {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在这个源里找同一本书…").font(.footnote).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                .padding(.vertical, 8)
            }
            if let msg = sourceSwitchMessage {
                Text(msg)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 6)
                    .dsShake(switchErrTick)
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(switchableSources, id: \.id) { src in
                        Button {
                            switchToSource(src.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(src.name).font(.callout)
                                    if !src.desc.isEmpty {
                                        Text(src.desc).font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
                                    }
                                }
                                Spacer(minLength: 0)
                                // loading 只在**被点的那一行**出现；同时所有行 disabled，
                                // 连点不会发第二次搜索（9 态矩阵里的 loading / disabled）。
                                if switchingSourceId == src.id {
                                    ProgressView().controlSize(.small)
                                }
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        .disabled(sourceSwitching)
                        Divider().opacity(0.3)
                    }
                }
            }
            .frame(maxHeight: 340)
            // 允许中途关闭（review R10）：搜索/取详情继续跑，成功照常起播，
            // 但面板已关时不再回填结果（见 showSwitchMessage）。
            Button("关闭") { activeSheet = nil }
        }
    }

    /// 换源：用书名在新源里搜 → 取详情 → 找同名/同 trackId 的集 → 原地起播。
    /// 找不到就如实说，不偷偷播另一本。
    private func switchToSource(_ sourceId: String) {
        guard !sourceSwitching else { return }
        let title = player.currentBookTitle
        let trackId = player.currentTrackId
        let episodeTitle = player.nowPlaying
        guard !title.isEmpty else {
            sourceSwitchMessage = "当前播放没有书名信息，去书架里重新打开这本书再换源"
            return
        }
        sourceSwitching = true
        switchingSourceId = sourceId
        sourceSwitchMessage = nil
        Task { @MainActor in
            defer {
                sourceSwitching = false
                switchingSourceId = nil
            }
            guard let result = await SharedBridge.search(sourceId: sourceId, keywords: title, page: 1) else {
                showSwitchMessage("这个源搜索失败，换个源试试")
                return
            }
            let cards = SharedBridge.cards(from: result)
            guard !cards.isEmpty else {
                showSwitchMessage("这个源没有《\(title)》")
                return
            }
            // 优先完全同名；没有再取第一条（用户比过一眼就能判断是不是同一本）
            // 【LG12 审计】原来写 `?? cards[0]`。上一行虽然已经 guard 过非空、当前不会崩，
            // 但裸下标是**可以彻底消除**的崩溃点（以后谁把 guard 挪走就炸）。改成 first + 兜底分支。
            guard let firstCard = cards.first else {
                showSwitchMessage("这个源没有《\(title)》")
                return
            }
            let match = cards.first { $0.title == title } ?? firstCard
            guard let detail = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: match.bookUrl) else {
                showSwitchMessage(SharedBridge.lastDetailError ?? "这个源读取章节失败")
                return
            }
            let episodes = SharedBridge.rows(from: detail)
            let book = SharedBridge.card(from: detail.book)
            // 匹配顺序（review R7）：标题是跨源唯一可靠的「同一集」依据；
            // trackId 是源内 ID（喜马 soundId / 酷我 rid），跨源数值撞车会静默播另一集，
            // 所以只在同源时才比较，最后才退回第 1 集。
            let wantedTitle = episodeTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let byTitle: SharedBridge.EpisodeRow? = wantedTitle.isEmpty
                ? nil
                : episodes.first(where: {
                    $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == wantedTitle
                })
            let byTrack: SharedBridge.EpisodeRow? = sourceId == player.currentSourceId
                ? episodes.first(where: { (trackId ?? 0) > 0 && $0.trackId == (trackId ?? -1) })
                : nil
            guard let episode = byTitle ?? byTrack ?? episodes.first else {
                showSwitchMessage("这个源里没有可播章节")
                return
            }
            player.playEpisode(episode, book: book, sourceId: sourceId, episodes: episodes)
            // 成功也留一句人话（review R8）：定位到同一集就说同一集，否则说清从第几集开始。
            let target = SourceSettings.displayName(sourceId)
            let number = episode.index > 0 ? Int(episode.index) : 1
            showSwitchMessage(byTitle != nil
                ? "已切到\(target)，定位到同一集「\(episode.title)」"
                : "已切到\(target)，从第 \(number) 集开始播放")
        }
    }

    /// 换源结果只在面板还开着时回填（review R10：允许中途关闭，回来不弹旧结果）
    private func showSwitchMessage(_ msg: String) {
        guard activeSheet == .sources else { return }
        sourceSwitchMessage = msg
        switchErrTick &+= 1
    }

    /// 打开定时面板前回填正在跑的定时（review R6）：
    /// 播完本集 → 对应模式；按章节 → 章节模式 + 剩余章数；按时间 → 「分钟:秒」向上取整到分钟；没定时 → 0 时 0 分。
    /// 以前无脑回 30 分，看起来像已经定了 30 分，一点确认就把别的定时顶掉。
    private func prefillSleepDraft() {
        sleepMode = .time
        sleepHours = 0
        sleepMinutes = 0
        sleepChapters = 3
        guard let text = player.sleepRemainingText else { return }
        if text == "播完本集" {
            sleepMode = .episodeEnd
            return
        }
        if text.hasSuffix("章") {
            if let n = Int(text.filter(\.isNumber)), n > 0 {
                sleepMode = .chapters
                sleepChapters = min(50, n)
            }
            return
        }
        // sleepRemainingText 的时间格式是「定时 分钟:秒」
        let clock = text.split(separator: " ").last.map(String.init) ?? ""
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard let minutes = parts.first else { return }
        let rounded = minutes + ((parts.count > 1 && parts[1] > 0) ? 1 : 0)
        sleepHours = min(12, rounded / 60)
        sleepMinutes = rounded % 60
    }

    private var sleepSheet: some View {
        SheetContainer {
            SheetTitle(icon: "moon.zzz.fill", title: "定时停止播放")
            Picker("定时方式", selection: $sleepMode) {
                Text("按时间").tag(PreviewSleepMode.time)
                Text("按章节").tag(PreviewSleepMode.chapters)
                Text("播完本集").tag(PreviewSleepMode.episodeEnd)
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("定时方式")
            switch sleepMode {
            case .time:
                // 快捷档：只回填小时/分钟，仍要按「确认开启」才真正开始（与现有交互一致）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach([15, 30, 45, 60, 90], id: \.self) { minutes in
                            Button("\(minutes) 分钟") {
                                sleepHours = minutes / 60
                                sleepMinutes = minutes % 60
                            }
                            .font(DS.Font.footnote.weight(.medium))
                            .frame(minHeight: 36)
                            .padding(.horizontal, 12)
                            .background(DS.Palette.skeletonFill, in: Capsule())
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(minutes) 分钟快捷档")
                        }
                    }
                    .padding(.horizontal, 20)
                }
                HStack(spacing: 0) {
                    Picker("小时", selection: $sleepHours) {
                        ForEach(0...12, id: \.self) { Text("\($0) 时").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .accessibilityLabel("小时")
                    Picker("分钟", selection: $sleepMinutes) {
                        ForEach(0...59, id: \.self) { Text("\($0) 分").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .accessibilityLabel("分钟")
                }
                .frame(height: 150)
            case .chapters:
                Stepper("听完 \(sleepChapters) 章后停止",
                        value: $sleepChapters, in: 1...50)
                    .frame(minHeight: 52)
            case .episodeEnd:
                Text("当前集播完后自动停止，不再连播下一集")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            Toggle("自动开启", isOn: Binding(
                get: { LocalStore.loadPlayPrefs().sleepAutoEnable },
                set: { value in
                    var prefs = LocalStore.loadPlayPrefs()
                    prefs.sleepAutoEnable = value
                    LocalStore.savePlayPrefs(prefs)
                }
            ))
            .frame(minHeight: 44)
            Toggle("到点前 30 秒音量渐弱", isOn: $sleepFadeOut)
                .frame(minHeight: 44)
                .accessibilityLabel("到点前 30 秒音量渐弱")
            Button("关闭定时") {
                player.cancelSleepTimer()
                activeSheet = nil
            }
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityLabel("关闭定时")
            Button("确认开启") {
                switch sleepMode {
                case .time:
                    player.startSleepTimer(minutes: sleepHours * 60 + sleepMinutes,
                                           chapters: 0)
                case .chapters:
                    player.startSleepTimer(minutes: 0, chapters: sleepChapters)
                case .episodeEnd:
                    player.startSleepTimer(minutes: 0, chapters: 0, episodeEnd: true)
                }
                activeSheet = nil
            }
            .buttonStyle(SheetPrimaryButtonStyle())
            .disabled(sleepMode == .time && sleepHours == 0 && sleepMinutes == 0)
            .accessibilityLabel("确认开启定时")
        }
    }

    private var speedSheet: some View {
        SheetContainer {
            HStack {
                Text("播放倍速调整")
                    .font(.title3.weight(.semibold))
                Spacer()
                Button("恢复默认") { speedDraft = 1.0 }
                    .font(.subheadline)
                    .frame(minHeight: 44)
                    .accessibilityLabel("恢复默认倍速")
            }
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 16) { speedValue; speedStepButtons }
                } else {
                    HStack(spacing: 24) { speedStepButtons; speedValue }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            Slider(value: $speedDraft, in: 0.5...3.0, step: 0.05)
                .tint(Theme.accent)
                .accessibilityLabel("倍速")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                ForEach([0.5, 0.8, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0], id: \.self) { value in
                    Button(String(format: "%.2gx", value)) { speedDraft = value }
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(speedDraft == value ? Theme.accent.opacity(0.16) : DS.Palette.onSurfaceVariant.opacity(0.1),
                                    in: Capsule())
                        .accessibilityLabel("\(value) 倍速")
                }
            }
            HStack(spacing: 12) {
                Button("取消") { activeSheet = nil }
                    .buttonStyle(SheetSecondaryButtonStyle())
                Button("完成设置") {
                    player.setSpeed(speedDraft)
                    activeSheet = nil
                }
                .buttonStyle(SheetPrimaryButtonStyle())
            }
        }
    }

    private var speedValue: some View {
        Text(String(format: "%.2fx", speedDraft))
            .font(DS.Font.hero.monospacedDigit())
            .contentTransition(.numericText())
            .animation(reduceMotion ? DS.Motion.reduced : .easeOut(duration: 0.2), value: speedDraft)
            .frame(minWidth: 132)
    }

    private var speedStepButtons: some View {
        HStack(spacing: 24) {
            stepButton(icon: "minus", label: "降低倍速") {
                speedDraft = max(0.5, speedDraft - 0.05)
            }
            stepButton(icon: "plus", label: "提高倍速") {
                speedDraft = min(3.0, speedDraft + 0.05)
            }
        }
    }

    /// 播放设置：跳过片头 / 跳尾 + 倒序（对标摸鱼听书的「播放设置」面板）
    private var setupSheet: some View {
        SheetContainer {
            HStack {
                SheetTitle(icon: "gobackward", title: "跳过片头片尾")
                Spacer()
                Button("清空数值") {
                    skipIntroDraft = 0
                    skipOutroDraft = 0
                }
                .font(.subheadline)
                .frame(minHeight: 44)
                .accessibilityLabel("清空数值")
            }

            // 全局开关
            Toggle(isOn: $skipUseGlobal) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("所有书通用")
                    Text(skipUseGlobal ? "保存后对所有书生效" : "只对当前这本书生效")
                        .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            .tint(Theme.accent)
            .accessibilityLabel("所有书通用")

            // 倒序播放（和章节面板里的开关同一个状态）
            Toggle(isOn: Binding(get: { player.isReverseOrder },
                                set: { player.setReverseOrder($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("倒序播放")
                    Text("下一章/上一章互换").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            .tint(Theme.accent)
            .accessibilityLabel("倒序播放")

            SkipRowView(title: "跳过片头", icon: "forward.end", value: $skipIntroDraft)
            SkipRowView(title: "跳过片尾", icon: "backward.end", value: $skipOutroDraft)

            Text("起播后自动跳到片头第 N 秒；剩余 N 秒时直接进下一集。可直接输入任意秒数（0–600）。")
                .font(.caption2)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Button("取消") { activeSheet = nil }
                    .buttonStyle(SheetSecondaryButtonStyle())
                Button("保存配置") {
                    player.saveSkipSettings(intro: skipIntroDraft,
                                            outro: skipOutroDraft,
                                            useGlobal: skipUseGlobal)
                    activeSheet = nil
                }
                .buttonStyle(SheetPrimaryButtonStyle())
            }
        }
    }

    // skipRow 已由文件末尾的 SkipRowView 取代（支持精确秒数输入）

    /// 播放页里的「评价」：直接复用专辑页那套（评分分布 + 最热/最新短评）。
    /// 用 NavigationStack 包一层是为了拿到返回按钮；关面板仍走 activeSheet = nil。
    private var reviewsSheet: some View {
        NavigationStack {
            AlbumReviewsView(albumId: player.currentAlbumId)
                .navigationTitle("评价")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("完成") { activeSheet = nil }
                    }
                }
        }
    }

    private var volumeSheet: some View {
        SheetContainer {
            SheetTitle(icon: "speaker.wave.2.fill", title: "音量增强/减弱")
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 16) { volumeValue; volumeStepButtons }
                } else {
                    HStack(spacing: 24) { volumeStepButtons; volumeValue }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            Text("正增益受系统输出上限约束，过高可能失真。")
                .font(.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)

            // 【H2】系统音量：增益是「软件增益」，这里给真正的输出音量。
            // MPVolumeView 是系统控件，拖完与实体键、控制中心完全同步，不需要自己写回。
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("系统音量")
                    .font(DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                SystemVolumeSlider()
                    .frame(height: 32)
                Text("与实体音量键同步")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Space.s)

            Button("确定") {
                player.setVolumeGain(volumeDraft)
                activeSheet = nil
            }
            .buttonStyle(SheetPrimaryButtonStyle())
            .accessibilityLabel("确定音量增益")
        }
    }

    private var volumeValue: some View {
        VStack(spacing: 8) {
            Text(volumeName)
                .font(.title2.weight(.semibold))
            Text(String(format: "%+.0f dB", volumeDraft))
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .monospacedDigit()
            HStack(spacing: 5) {
                ForEach(-6...6, id: \.self) { dot in
                    Circle()
                        .fill(dot * 2 == Int(volumeDraft) ? Theme.accent : DS.Palette.onSurfaceVariant.opacity(0.25))
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityHidden(true)
        }
        .frame(minWidth: 140)
    }

    private var volumeStepButtons: some View {
        HStack(spacing: 24) {
            stepButton(icon: "minus", label: "降低音量增益") {
                volumeDraft = max(-12, volumeDraft - 1)
            }
            stepButton(icon: "plus", label: "提高音量增益") {
                volumeDraft = min(12, volumeDraft + 1)
            }
        }
    }

    private var volumeName: String {
        if volumeDraft >= 8 { return "显著增强" }
        if volumeDraft > 0 { return "适度增强" }
        if volumeDraft == 0 { return "原始音量" }
        if volumeDraft > -8 { return "适度减弱" }
        return "显著减弱"
    }

    private func stepButton(icon: String, label: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(DS.Palette.skeletonFill, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

/// 【R6/G1-C2】播放页液态底：不再把封面放大模糊（blur40 + scale1.2 + drawingGroup 三层离屏），
/// 改成「封面均色 → 9 色 MeshGradient」在单层 GPU 上缓慢流动。
/// 遮罩与上下黑渐变原样保留，白字对比度不变。
private struct ImmersivePosterBackground: View {
    let url: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var palette = LiquidBackgroundPalette.fallback

    var body: some View {
        ZStack {
            liquidBase
            // 这两层是「白字可读性」的合同：任何背景都必须压在下面。
            DS.Palette.scrimDeep
            LinearGradient(stops: [
                .init(color: .black.opacity(0.35), location: 0),
                .init(color: .clear, location: 0.22),
                .init(color: .clear, location: 0.72),
                .init(color: .black.opacity(0.72), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        // 换集时 URL 变一次；颜色渐变用 curveBase，不硬切。
        .task(id: url) { await reloadPalette() }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var liquidBase: some View {
        if #available(iOS 18.0, *) {
            LiquidMeshBackground(palette: palette, reduceMotion: reduceMotion)
        } else {
            // iOS 17：两层 LinearGradient + 慢速摆动 + 60pt 模糊。没有 MeshGradient 时的唯一保底。
            LiquidGradientBackground(palette: palette, reduceMotion: reduceMotion)
        }
    }

    private func reloadPalette() async {
        guard let url else {
            withAnimation(DS.Motion.curveBase) { palette = .fallback }
            return
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            // 32×32 面积平均在后台做一次；不阻塞首帧。
            let rgb = await Task.detached(priority: .utility) {
                CoverAverageColor.sample32(data)
            }.value
            guard !Task.isCancelled else { return }
            withAnimation(DS.Motion.curveBase) {
                palette = LiquidBackgroundPalette(rgb: rgb)
            }
        } catch {
            // 换集太快时旧请求会被 .task(id:) 取消；取消不能把新集的颜色盖回 fallback。
            guard !Task.isCancelled else { return }
            withAnimation(DS.Motion.curveBase) { palette = .fallback }
        }
    }
}

/// 【R6/G1-C2】9 色网格。只动 4 个边缘中点（索引 1/3/5/7），幅度 ≤4%，
/// 周期 14–21s、相位两两错开；reduceMotion 时全部静止。
@available(iOS 18.0, *)
private struct LiquidMeshBackground: View {
    let palette: LiquidBackgroundPalette
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { ctx in
            MeshGradient(width: 3, height: 3,
                         points: points(at: ctx.date),
                         colors: palette.colors)
        }
        .ignoresSafeArea()
    }

    private func points(at date: Date) -> [SIMD2<Float>] {
        let t = reduceMotion ? 0 : date.timeIntervalSinceReferenceDate
        let p1x = 0.5 + drift(t, period: 16, phase: 0, amplitude: 0.040)
        let p3y = 0.5 + drift(t, period: 19, phase: .pi / 3, amplitude: 0.038)
        let p5y = 0.5 + drift(t, period: 21, phase: .pi / 2, amplitude: 0.036)
        let p7x = 0.5 + drift(t, period: 14, phase: .pi / 4, amplitude: 0.042)
        return [
            SIMD2<Float>(0, 0),     SIMD2<Float>(p1x, 0),   SIMD2<Float>(1, 0),
            SIMD2<Float>(0, p3y),   SIMD2<Float>(0.5, 0.5), SIMD2<Float>(1, p5y),
            SIMD2<Float>(0, 1),     SIMD2<Float>(p7x, 1),   SIMD2<Float>(1, 1)
        ]
    }

    /// 单轴 Lissajous：sin 波 + 固定相位差。返回归一化位移，幅度就是最大偏移。
    private func drift(_ t: Double, period: Double, phase: Double, amplitude: Float) -> Float {
        Float(sin(2 * Double.pi * t / period + phase)) * amplitude
    }
}

/// 【R6/G1-C2】iOS 17 回退：两层渐变反向摆动，模糊 60 做出「液态」的柔边。
private struct LiquidGradientBackground: View {
    let palette: LiquidBackgroundPalette
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                let angle = sin(2 * Double.pi * t / 20) * 4.0
                ZStack {
                    LinearGradient(colors: [palette.colors[1], palette.colors[4], .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .frame(width: geo.size.width * 1.5, height: geo.size.height * 1.5)
                        .rotationEffect(.degrees(angle))
                    LinearGradient(colors: [palette.colors[2], .clear, .black.opacity(0.78)],
                                   startPoint: .bottomLeading, endPoint: .topTrailing)
                        .frame(width: geo.size.width * 1.5, height: geo.size.height * 1.5)
                        .rotationEffect(.degrees(-angle * 0.65))
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .blur(radius: 60)
                .clipped()
            }
        }
    }
}

/// 【R6/G1-C2】封面均色提取。
/// 说明：任务原话是 `CIAreaAverage`，但 `check-whitelist.sh` 的 import 白名单不含 CoreImage，
/// 直接 `import CoreImage` 会让白名单自检失败。这里用 `CGContext` 把封面降采样到 32×32，
/// 再逐像素求算术平均 —— 与 CIAreaAverage 的「面积平均」结果同一口径，且零额外依赖。
private enum CoverAverageColor {
    static func sample32(_ data: Data) -> SIMD3<Float>? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &pixels,
                                  width: side, height: side,
                                  bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var r = 0, g = 0, b = 0
        let count = side * side
        for i in 0..<count {
            let o = i * 4
            r += Int(pixels[o])
            g += Int(pixels[o + 1])
            b += Int(pixels[o + 2])
        }
        let n = Float(count) * 255
        return SIMD3<Float>(Float(r) / n, Float(g) / n, Float(b) / n)
    }
}

/// 【R6/G1-C2】基色 → 9 个网格颜色：hue 以基色为中心 ±25°，saturation 0.55–0.75，
/// brightness 0.22–0.40。3 个种子色（hue -25 / 0 / +25）展开到 9 个格点。
private struct LiquidBackgroundPalette {
    let colors: [Color]

    static let fallback = LiquidBackgroundPalette(rgb: SIMD3<Float>(0.22, 0.30, 0.52))

    init(rgb: SIMD3<Float>?) {
        let base: SIMD3<Float>
        if let rgb {
            base = rgb
        } else {
            // 没有封面时退回主题主色（不是另一套硬编码蓝），保持和全站强调色同源。
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            if UIColor(Theme.accent).getRed(&r, green: &g, blue: &b, alpha: &a) {
                base = SIMD3<Float>(Float(r), Float(g), Float(b))
            } else {
                base = SIMD3<Float>(0.22, 0.30, 0.52)
            }
        }
        let ui = UIColor(red: CGFloat(base.x), green: CGFloat(base.y),
                         blue: CGFloat(base.z), alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        ui.getHue(&h, saturation: &s, brightness: &br, alpha: &a)
        // 三个邻居的色相偏移；中间行再给一点亮度差，让 3×3 网格有层次。
        let specs: [(dh: CGFloat, s: CGFloat, b: CGFloat)] = [
            (-25, 0.70, 0.26), (-13, 0.62, 0.31), (-25, 0.66, 0.38),
            (-8, 0.75, 0.29), (0, 0.68, 0.40), (8, 0.60, 0.33),
            (25, 0.58, 0.24), (18, 0.65, 0.30), (25, 0.72, 0.37)
        ]
        colors = specs.map { spec in
            let hue = Self.wrap(h + spec.dh / 360)
            return Color(uiColor: UIColor(hue: hue, saturation: spec.s,
                                          brightness: spec.b, alpha: 1))
        }
    }

    private static func wrap(_ v: CGFloat) -> CGFloat {
        let r = v.truncatingRemainder(dividingBy: 1)
        return r < 0 ? r + 1 : r
    }
}

private struct PlayerPosterImage: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fill)
            case .failure, .empty:
                placeholder
            @unknown default:
                placeholder
            }
        }
    }

    private var placeholder: some View {
        LinearGradient(colors: [Theme.accent, Color.indigo, Color.black],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

private struct ChapterSheet: View {
    /// 【build195 P1】直接观察 Player：章节是 Player 的非 @Published 状态，
    /// 只传值快照时面板不会跟着刷新重建。
    @ObservedObject var player: Player
    let onSelect: (Int64) -> Void
    /// 选中待播列表里的一集：起播 + 关面板都由宿主决定（和章节一致）
    let onSelectQueue: (LocalStore.PlayQueueItem) -> Void
    /// 面板的两段：「本书章节」| 「待播列表」—— 同一件事的两种顺序（书的顺序 / 我排的顺序）
    private enum Segment: Int, CaseIterable {
        case chapters, queue
    }
    /// 当前段。初始值在 init 里定死（现在只有顶栏「章节」一个入口 = 本书章节），
    /// 不用 onAppear 再翻一次：那样面板会先建章节列表、下一拍才换成队列（闪一帧 + 白发一次章节请求）。
    @State private var tab: Segment
    @State private var refreshing = false
    @State private var refreshMessage: String?
    /// 上一次补全是不是真的失败（用来决定要不要给「重试」按钮；
    /// 「另一个请求在跑」不是失败，不该出现重试）
    @State private var refreshFailed = false
    /// 【R6/B15】章节排序缓存：`ordered` 原来是 computed property，播放中 Player 每秒
    /// objectWillChange 约 5 次，每次 body 求值都要把 N 章重新 sorted 一遍。
    /// 现在只在首次出现 / 章数变化 / 排序方向变化时重排。
    @State private var orderedCache: [Player.ChapterSnapshot]
    /// 【F1】跳到第 N 集的输入与错误提示
    @State private var chapterJumpText = ""
    /// 【S2】章节标题搜索：非空时列表只显示匹配项，并暂停「自动定位当前章」
    @State private var chapterQuery = ""
    @State private var chapterJumpError: String?
    /// 命令式滚动目标：jumpTarget 由「跳转」设置，scrollRevision 用于打开/换序后自动定位
    @State private var jumpTarget: Int64?
    @State private var scrollRevision = 0

    /// 面板永远从「本书章节」段打开；待播列表由面板里的分段控件切过去
    /// （「更多 → 队列」那个重复入口已删，`PlayerSheet.queue` 死分支也一并清了）。
    init(player: Player,
         onSelect: @escaping (Int64) -> Void,
         onSelectQueue: @escaping (LocalStore.PlayQueueItem) -> Void) {
        self.player = player
        self.onSelect = onSelect
        self.onSelectQueue = onSelectQueue
        _tab = State(initialValue: .chapters)
        _orderedCache = State(initialValue: Self.sorted(player.chapterSnapshots,
                                                       reverse: player.isReverseOrder))
    }

    private var chapters: [Player.ChapterSnapshot] { player.chapterSnapshots }
    private var currentTrackId: Int64? { player.currentTrackId }

    /// 【R6/B15】唯一排序实现：init 与三处 onChange 共用，避免两份排序规则漂移。
    private static func sorted(_ chapters: [Player.ChapterSnapshot],
                               reverse: Bool) -> [Player.ChapterSnapshot] {
        chapters.sorted { reverse ? $0.number > $1.number : $0.number < $1.number }
    }

    private func refreshOrderedCache() {
        orderedCache = Self.sorted(chapters, reverse: player.isReverseOrder)
    }

    /// 自动定位当前章：等 List 完成一次布局再滚，避免 onAppear 时行还没建出来。
    private func scrollToCurrent(_ proxy: ScrollViewProxy) {
        guard let id = currentTrackId else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(DS.Motion.reduced) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    /// 「跳到第 N 集」：按集号在已加载章节里找，找不到给红字提示（不静默）。
    /// 【S2】按标题过滤（忽略大小写与全半角）。空查询原样返回，行为不变。
    private var filteredChapters: [Player.ChapterSnapshot] {
        let q = chapterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return orderedCache }
        return orderedCache.filter { $0.title.localizedStandardContains(q) }
    }

    private func jumpToChapter() {
        let raw = chapterJumpText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Int(raw), number > 0 else {
            chapterJumpError = "请输入有效的集数"
            return
        }
        guard let chapter = orderedCache.first(where: { $0.number == number }) else {
            chapterJumpError = "没有第 \(number) 集（当前已加载 \(orderedCache.count) 章）"
            return
        }
        chapterJumpError = nil
        jumpTarget = chapter.trackId
    }

    /// 「目录 20/67 章」：总数来自专辑头（0 = 上游没给，就只显示已加载数）。
    /// 只显示 20 章又不说总数，用户会以为书就 20 集（本次修的就是这个认知错位）。
    private var chapterCountText: String {
        let total = player.currentChapterTotal
        if total > chapters.count {
            return "目录 \(chapters.count)/\(total)章"
        }
        return "目录 \(chapters.count)章"
    }

    var body: some View {
        VStack(spacing: 18) {
            Text("章节与队列")
                .font(.title3.weight(.semibold))
                .frame(maxWidth: .infinity)
            // 「本书顺序」和「我排的顺序」是同一件事的两种排法：合成一个面板里切，
            // 不再让用户在「章节」「队列」两个入口之间猜自己要看的那份在哪。
            Picker("章节与队列", selection: $tab) {
                Text("本书章节").tag(Segment.chapters)
                Text("待播列表").tag(Segment.queue)
            }
            .pickerStyle(.segmented)
            .font(DS.Font.caption)
            .frame(minHeight: DS.Glass.Row.md)
            .padding(.horizontal, 20)
            if tab == .chapters {
                chaptersContent
            } else {
                // 【D1】待播列表嵌进来时 embedded: true —— 它去掉自己的顶部留白和大标题，
                // 不然和上面的「章节与队列」叠成双层标题。倒序/清空、列表、空态、撤销条原样保留。
                PlayQueueSheet(player: player, onSelect: onSelectQueue, embedded: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.top, 16)
        // 【LG9】surfaceBright == .systemBackground，等价替换。
        .background(DS.Palette.surfaceBright.ignoresSafeArea())
        // 面板一打开就补全量：以前只有下拉/点按钮才会补，用户看到的永远是详情首屏那 20 章。
        // 只在「本书章节」段补：停在「待播列表」段时不该为它白发一次章节请求；切过来时再补。
        .task { if tab == .chapters { await autoLoadIfNeeded() } }
        .onChange(of: tab) { _, now in
            guard now == .chapters else { return }
            Task { await autoLoadIfNeeded() }
        }
        // 【R6/B15】缓存失效只有三个来源：首次出现、章数变化、排序方向变化。
        // 【F1】每次失效后发一次滚动请求：面板打开/补全/切正倒序都自动定位当前章。
        .onAppear {
            refreshOrderedCache()
            scrollRevision &+= 1
        }
        .onChange(of: chapters.count) { _, _ in
            refreshOrderedCache()
            scrollRevision &+= 1
        }
        .onChange(of: player.isReverseOrder) { _, _ in
            // 【S2】换序后搜索结果会变（顺序变了），清空查询回到全量
            chapterQuery = ""
            refreshOrderedCache()
            scrollRevision &+= 1
        }
        .onDisappear { chapterQuery = "" }
    }

    /// 「本书章节」段：集数胶囊 + 正/倒序 + 加载提示 + 目录列表（面板原来的全部内容）
    @ViewBuilder
    private var chaptersContent: some View {
        HStack(spacing: 12) {
            Text(chapterCountText)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                // TODO(design): Color(uiColor: .darkGray) 是集数胶囊的深色底，
                // DS.Palette 里没有语义明确的等价档（surfaceBright 太亮、onSurfaceVariant 是文字色），
                // 换哪个都会改观感 —— 等设计给定「深底强调块」这一档再令牌化。
                .background(Color(uiColor: .darkGray), in: RoundedRectangle(cornerRadius: DS.Radius.m))
                .foregroundStyle(.white)
            Button(player.isReverseOrder ? "倒序" : "正序") {
                player.setReverseOrder(!player.isReverseOrder)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(DS.Palette.skeletonFill,
                        in: RoundedRectangle(cornerRadius: DS.Radius.m))
            .accessibilityLabel("切换章节排序")
        }
        .padding(.horizontal, 20)
        // 【F1】跳到第 N 集：数字键盘 + 跳转按钮；错误用红字留在面板里，不弹系统 alert
        HStack(spacing: 8) {
            TextField("跳到第 N 集", text: $chapterJumpText)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 150)
                .onSubmit { jumpToChapter() }
                .accessibilityLabel("跳到第几集")
            Button("跳转") { jumpToChapter() }
                .buttonStyle(.bordered)
                .disabled(chapterJumpText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("跳转到输入的集数")
        }
        .padding(.horizontal, 20)
        // 【S2】按标题搜索：3000 集的书想找某一章，滑是滑不到的
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
            TextField("搜索章节标题", text: $chapterQuery)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .accessibilityLabel("按标题搜索章节")
            if !chapterQuery.isEmpty {
                Button {
                    chapterQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 20)
        if let chapterJumpError {
            Text(chapterJumpError)
                .font(DS.Font.caption)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
        }
        if refreshing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在加载全部章节…").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
        if let msg = refreshMessage {
            VStack(spacing: 8) {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                if refreshFailed {
                    Button("重试") { Task { await refresh() } }
                        .buttonStyle(.bordered)
                        .disabled(refreshing)
                }
            }
            .padding(.horizontal, 20)
        }
        if chapters.isEmpty {
            // 空态也给 refreshable：以前只有「没有目录」的文案，下拉什么都不会发生
            List {
                Section {
                    VStack(spacing: 14) {
                        Text("这个来源还没返回章节目录")
                            .font(.subheadline)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                        Button("加载全部章节") { Task { await refresh() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(refreshing)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .refreshable { await refresh() }
        } else {
            ScrollViewReader { proxy in
                List {
                    ForEach(filteredChapters) { chapter in
                    Button {
                        onSelect(chapter.trackId)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(chapter.title)
                                    .font(DS.Font.body)
                                    .lineLimit(2)
                                Text("第 \(chapter.number) 章")
                                    .font(DS.Font.caption)
                                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                        }
                        .foregroundStyle(chapter.trackId == currentTrackId ? Theme.accent : Color.primary)
                        .frame(minHeight: 52)
                    }
                    .id(chapter.trackId)
                    .accessibilityLabel("播放第 \(chapter.number) 章 \(chapter.title)")
                }
                if filteredChapters.isEmpty, !chapterQuery.isEmpty {
                    Text("没有匹配的章节")
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(minHeight: 88)
                        .listRowSeparator(.hidden)
                }
                // 补全中：列表末尾挂几条骨架，用户知道「后面还有，正在来」，
                // 而不是以为全书就这 20 章。行数固定 3 条，不随总数变。
                if refreshing {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 5) {
                            Text("正在加载的章节标题占位")
                                .font(DS.Font.body)
                                .lineLimit(1)
                            Text("第 0 章")
                                .font(DS.Font.caption)
                        }
                        .redacted(reason: .placeholder)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 52)
                        .listRowSeparator(.hidden)
                        .accessibilityHidden(true)
                    }
                }
                }
                .listStyle(.plain)
                .refreshable { await refresh() }
                .onAppear { if chapterQuery.isEmpty { scrollToCurrent(proxy) } }
                .onChange(of: scrollRevision) { _, _ in
                    // 搜索中不抢滚动位置：用户正在看匹配结果
                    if chapterQuery.isEmpty { scrollToCurrent(proxy) }
                }
                .onChange(of: jumpTarget) { _, target in
                    guard let target else { return }
                    withAnimation(DS.Motion.reduced) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                    jumpTarget = nil
                }
            }
        }
    }

    /// 面板打开时自动补全：先详情缓存（秒开），缓存没有/不全才翻网络全量。
    /// 已经齐了 / 正在补就不折腾；失败保留现有列表，消息区给「重试」。
    private func autoLoadIfNeeded() async {
        guard !refreshing, !player.hasAllEpisodes else { return }
        refreshing = true
        refreshMessage = nil
        refreshFailed = false
        let ok = await player.ensureAllEpisodesLoaded()
        refreshing = false
        let loaded = player.chapterSnapshots.count
        let total = player.currentChapterTotal
        if ok {
            // 拿回来了但还不够总数：源只给了这些。别装没事，如实说 + 留重试。
            if total > loaded {
                refreshFailed = true
                refreshMessage = "只拿到 \(loaded)/\(total) 章：这个源只给了这些，点「重试」再要一次"
            }
            return
        }
        if player.isEpisodeReloading {
            // 不是失败：另一个章节请求在跑（比如起播时自动补章节），排队而已
            refreshMessage = "另一个章节请求还在跑，稍后再看"
        } else {
            refreshFailed = true
            refreshMessage = "章节没补齐（可能网络差或源在限流），点「重试」再来一次"
        }
    }

    /// 统一刷新入口：用户主动下拉 / 点「加载全部章节」走这里，强制走网络，失败要能看见原因。
    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        refreshMessage = nil
        refreshFailed = false
        let before = chapters.count
        let ok = await player.reloadEpisodesForCurrentBook()
        refreshing = false
        if ok {
            let after = player.chapterSnapshots.count
            let total = player.currentChapterTotal
            if after > before {
                refreshMessage = "已更新：\(before) → \(after) 章"
            } else if total > after {
                refreshFailed = true
                refreshMessage = "已是最新：\(after)/\(total) 章，源只给了这些"
            } else {
                refreshMessage = "已是最新（\(after) 章）"
            }
        } else if player.isEpisodeReloading {
            // 不是失败：另一个请求（自动补章节）还在跑，排队而已
            refreshMessage = "另一个章节请求还在跑，稍后再看"
        } else {
            refreshFailed = true
            refreshMessage = "刷新失败：换网络重试，或从专辑页进入"
        }
    }
}

private struct SheetContainer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 18) { content }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 24)
        }
        // 【LG9】surfaceBright == .systemBackground，等价替换。
        .background(DS.Palette.surfaceBright.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .dynamicTypeSize(...DynamicTypeSize.accessibility5)
    }
}

private struct SheetTitle: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Theme.accent, in: Circle())
            Text(title)
                .font(.title3.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 【ST1】控件的 focus / loading 两态（环境管道）

// dinggao 的 9 态矩阵（default/hover/focus/active/disabled/loading/error/success/empty）里，
// iOS 端我们只需要补 **focus** 与 **loading** 两个：hover 只有指针环境才有，其余系统已覆盖。
// 用 Environment 而不是给 ButtonStyle 加 init 参数 —— 调用点只加一行 `.dsButtonState(isLoading:)`，
// 不用改 ButtonStyle 的签名，也不会影响已有的十几个调用点。
private struct DSButtonLoadingKey: EnvironmentKey { static let defaultValue = false }
private struct DSButtonFocusedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var dsButtonLoading: Bool {
        get { self[DSButtonLoadingKey.self] }
        set { self[DSButtonLoadingKey.self] = newValue }
    }
    var dsButtonFocused: Bool {
        get { self[DSButtonFocusedKey.self] }
        set { self[DSButtonFocusedKey.self] = newValue }
    }
}

extension View {
    /// 给任意按钮套上 focus / loading 两态。调用点写法：
    ///   Button(...) { ... }.buttonStyle(SheetPrimaryButtonStyle())
    ///       .dsButtonState(isLoading: isSaving, isFocused: isFocused)
    func dsButtonState(isLoading: Bool = false, isFocused: Bool = false) -> some View {
        self
            .environment(\.dsButtonLoading, isLoading)
            .environment(\.dsButtonFocused, isFocused)
    }
}

private struct SheetPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SheetPrimaryChrome(configuration: configuration)
    }
}

/// 主按钮的 chrome（抽成 View 才能读到 Environment —— ButtonStyle 本身不是 View）。
private struct SheetPrimaryChrome: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dsButtonLoading) private var isLoading
    @Environment(\.dsButtonFocused) private var isFocused

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            // 【ST2 loading】label 变透明但**仍留在布局里** → 宽度不变、不抖；
            // ProgressView 叠在同一位置，视觉上就是「字变成了转圈」。
            .opacity(isLoading ? 0 : 1)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                // 【2026-12-09】规范 Banned：colored gradients on UI chrome。
                // 按钮底原本是 accent 到 accent 0.72 的横向渐变，属于 chrome 上的彩色渐变。
                // 改实色 —— 纵深靠阴影和按下态（1.06 膨胀 + brightness），不靠渐变。
                Theme.accent,
                in: shape
            )
            .overlay {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(DS.Palette.onPrimary)
                        .accessibilityLabel("正在处理")
                }
            }
            // 【ST3 focus】2pt 描边、内缩 2pt。
            // 主按钮底色本身就是 accent，用 accent 描边看不见 —— 这里换成 onPrimary（白）。
            // 语义不变：它仍然是「这个控件当前被聚焦/被 VoiceOver 选中」的那一圈。
            .overlay {
                if isFocused {
                    shape.strokeBorder(DS.Palette.onPrimary, lineWidth: 2).padding(2)
                }
            }
            // 原有按下态保留；禁用态补上（之前主按钮完全没有 disabled 视觉）。
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
    }
}

private struct SheetSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SheetSecondaryChrome(configuration: configuration)
    }
}

private struct SheetSecondaryChrome: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dsButtonLoading) private var isLoading
    @Environment(\.dsButtonFocused) private var isFocused

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
    }

    var body: some View {
        configuration.label
            .font(.headline)
            // 【ST2】loading 时 label 透明但占位，宽度不抖
            .opacity(isLoading ? 0 : 1)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(DS.Palette.skeletonFill, in: shape)
            .overlay {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .accessibilityLabel("正在处理")
                }
            }
            // 【ST3】focus：2pt accent 描边、内缩 2pt（次级按钮底是灰的，accent 看得见）
            .overlay {
                if isFocused {
                    shape.strokeBorder(Theme.accent, lineWidth: 2).padding(2)
                }
            }
            .opacity(isEnabled ? (configuration.isPressed ? 0.65 : 1) : 0.4)
    }
}


/// 精确秒数行：数字可直接输入（0–600），左右按钮 ±1 秒，下面一排快捷值。
/// 旧版只能 5 秒 5 秒加减，用户想设 1/2/3/7/8 秒做不到。
private struct SkipRowView: View {
    let title: String
    let icon: String
    @Binding var value: Int

    @State private var text: String = ""
    @FocusState private var focused: Bool

    private let quickValues = [0, 5, 10, 15, 30, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.subheadline)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
            HStack(spacing: 10) {
                stepper(icon: "minus", label: "减少 1 秒") { commit(max(0, value - 1)) }
                HStack(spacing: 4) {
                    TextField("0", text: $text)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .frame(width: 72)
                        .focused($focused)
                        .onChange(of: text) { _, newValue in
                            let digits = newValue.filter(\.isNumber)
                            if digits != newValue { text = digits }
                            if let v = Int(digits) { value = min(600, max(0, v)) }
                        }
                        .onChange(of: focused) { _, isFocused in
                            if !isFocused { commit(text.isEmpty ? 0 : value) }
                        }
                    Text("秒")
                        .font(.subheadline)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.m))
                stepper(icon: "plus", label: "增加 1 秒") { commit(min(600, value + 1)) }
            }
            HStack(spacing: 8) {
                ForEach(quickValues, id: \.self) { v in
                    Button {
                        commit(v)
                    } label: {
                        Text(v == 0 ? "关" : "\(v)s")
                            .font(.caption)
                            .frame(minWidth: 38, minHeight: 30)
                            .background(
                                // 【LG9】裸值 9 → DS.Radius.s(8)。9 不在任何档位上；
                                // 最近两档是 s=8（差 1）与 m=12（差 3），这个 chip 高 30pt，取 s 不会圆过头。
                                RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                                    .fill(value == v ? Theme.accent.opacity(0.18) : DS.Palette.surface)
                            )
                            .foregroundStyle(value == v ? Theme.accent : DS.Palette.onSurfaceVariant)
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear { text = "\(value)" }
        .onChange(of: value) { _, v in
            // 外部「清空数值」也要把输入框同步掉；只在失焦时同步会留下旧文本
            if Int(text) != v { text = "\(v)" }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { focused = false }
            }
        }
    }

    private func commit(_ v: Int) {
        let clamped = min(600, max(0, v))
        value = clamped
        text = "\(clamped)"
    }

    private func stepper(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(DS.Palette.skeletonFill, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

// MARK: - 连续性动效基础设施（FLIP / 抽屉呼吸 / 按压回弹）

// （DrawerHeightKey 已删除：功能面板改用原生 sheet，不再需要自绘高度呼吸。）

/// 播放页三个共享元素的终帧（.global 屏幕坐标）。
private struct FlipFrameKey: PreferenceKey {
    static var defaultValue: [PlayerFlipSlot: CGRect] = [:]
    static func reduce(value: inout [PlayerFlipSlot: CGRect],
                       nextValue: () -> [PlayerFlipSlot: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// 透明测量层：把播放页里每个共享元素的终帧报给 FlipFrameKey。
private struct FlipFrameReader: View {
    let slot: PlayerFlipSlot
    var body: some View {
        GeometryReader { g in
            Color.clear.preference(key: FlipFrameKey.self,
                                   value: [slot: g.frame(in: .global)])
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// FLIP 逆变换：First（迷你条锚点）-> Last（播放页终帧）。
///
/// 公式：offset = anchor.center - target.center；scale = anchor.width / target.width。
/// 先以 center 为锚缩放（把终帧尺寸压回首帧尺寸），再平移让两个中心重合；
/// settled 后回到 identity —— 这就是 FLIP 的 Invert + Play 两拍。
/// reduceMotion 时不走位移缩放（armed/settled 同时置位），只保留 150ms 淡入。
private struct FlipInModifier: ViewModifier {
    let anchor: CGRect?
    let target: CGRect?
    let armed: Bool
    let settled: Bool
    /// 标题只飞位置不改尺寸（缩放会把字拉糊）
    let scales: Bool
    let curve: Animation

    func body(content: Content) -> some View {
        // 注意：位移/缩放的「激活」只看 settled，不看 armed。
        // armed 只负责显形（opacity）；若把 armed 也算进来，首帧会在淡入的同时
        // 从 identity 动画到锚点（看起来像先往前飞再飞回来）。
        let active = !settled
        let scale: CGFloat = {
            guard active, scales, let a = anchor, let t = target, t.width > 1 else { return 1 }
            return max(0.12, min(1, a.width / t.width))
        }()
        let offset: CGSize = {
            guard active, let a = anchor, let t = target else { return .zero }
            return CGSize(width: a.midX - t.midX, height: a.midY - t.midY)
        }()
        content
            .scaleEffect(scale, anchor: .center)
            .offset(offset)
            // 没有锚点（既无 MiniPlayerBar、也无自绘 dock 对应槽的档位）就不隐身：
            // 此时位移/缩放恒为恒等变换，再锁 opacity 只会白等 onPreferenceChange 或 250ms 兜底。
            // 有锚点时这条与原来的 `armed ? 1 : 0` 逐字等价，FLIP 时序不变。
            .opacity(anchor == nil || armed ? 1 : 0)
            .animation(curve, value: settled)
            .animation(curve, value: armed)
    }
}

/// 主按钮按下 0.95 回弹（原地，不挪位）；减弱动态效果走 reduced 淡变。
private struct PlayerPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlayerPressChrome(configuration: configuration)
    }
}

private struct PlayerPressChrome: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.dsButtonLoading) private var isLoading
    @Environment(\.dsButtonFocused) private var isFocused

    var body: some View {
        configuration.label
            // 主播放键面积大（76pt），按压用 500 档而不是 300 档 —— 大块反馈太快的像抽搐
            // 【2026-12-09 方向修正】原为 0.95（缩小）—— 与 Liquid Glass 规范相反。
            // 规范原文（@motion_conquest 2026-09-25 status/2103510103622308152，转引于
            // docs/research/x-corpus/X-汇总-去重清单.md:101）：
            //   On press glass lifts and swells scale 1.06-1.12, brighter rim, never shrinks.
            // 玻璃是有体积的透镜，按下应该「鼓起来」；缩小是实体按钮的语义。
            // 取 1.06（区间下限）：手机屏幕寸土寸金，1.12 会顶到相邻元素。
            // brightness 0.06 模拟 rim 变亮（规范同句的 brighter rim）。
            .scaleEffect(configuration.isPressed ? 1.06 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(DS.Motion.adaptiveNonNil(DS.Motion.curveBase), value: configuration.isPressed)
            // 【ST2 loading】主键自己的 loading 态在 label 里（`.loading` 分支已换成 ProgressView），
            // 这里只在外部强制 loading 时叠一个转圈；主键是固定 76pt，宽度不会变。
            .overlay {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(DS.Palette.onPrimary)
                        .accessibilityLabel("正在处理")
                }
            }
            // 【ST3 focus】主键是圆形 → 用 Circle 描边，2pt、内缩 2pt。
            // 从 label 之外叠，所以不会跟着按下态一起放大。
            .overlay {
                if isFocused {
                    Circle().strokeBorder(Theme.accent, lineWidth: 2).padding(2)
                }
            }
            .opacity(isEnabled ? 1 : 0.4)
    }
}

/// 多层透明阴影（规范 2.3）：主投影 + 接触阴影。不要用 1px 灰线冒充边界。
private extension View {
    func dsFloatShadow() -> some View {
        let s = DS.Glass.shadow()
        return self
            .shadow(color: s.main.color, radius: s.main.radius, x: 0, y: s.main.y)
            .shadow(color: s.contact.color, radius: s.contact.radius, x: 0, y: s.contact.y)
    }
}

/// 【H2】系统音量滑杆：`MPVolumeView` 是唯一能改「设备输出音量」的公开接口。
///
/// 为什么不用 `AVAudioSession` 或自己算：iOS 不允许 App 直接设系统音量，
/// 只有 `MPVolumeView` 里的 `UISlider` 能写；它同时会跟随实体键与控制中心变化。
/// 隐藏 route 按钮（AirPlay）—— 播放页已经有自己的路由语义，多一个按钮只会让人误点。
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView()
        view.showsRouteButton = false
        view.showsVolumeSlider = true
        // 让内置滑杆跟随主题色（系统控件对 tintColor 的处理有限，但至少不突兀）
        view.tintColor = UIColor(Theme.accent)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) {
        uiView.tintColor = UIColor(Theme.accent)
    }
}
