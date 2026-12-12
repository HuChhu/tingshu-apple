import SwiftUI
// 只为 UIAccessibility.isReduceMotionEnabled（减弱动态效果的降级判定）。
// SwiftUI 不保证把 UIKit 的符号透传进来，显式 import 才稳（同 BottomDock.swift 的写法）。
import UIKit

/// 专辑页：曲目列表，点集数播放。右上角收藏。
struct AlbumView: View {
    let card: SharedBridge.BookCard
    /// 该书所属源：选集播放和取曲目都按它走；默认喜马拉雅登录版（书架搜索流）
    var sourceId: String = "ximalaya"
    /// 卡片展开转场的来源（规范 1.2）。**可选**：不传 = 系统默认 push，所有旧调用点零改动。
    var cardTransition: CardTransition? = nil

    /// 列表页 → 详情页的空间连续性参数：同一个 Namespace + 同一张卡片的 id。
    /// 列表侧写法（在 BrowseView / ShelfView 等列表页）：
    ///   @Namespace private var cardNS
    ///   NavigationLink {
    ///       AlbumView(card: card, sourceId: sid,
    ///                 cardTransition: .init(id: card.stableId, namespace: cardNS))
    ///   } label: {
    ///       GridPosterCard(card: card)
    ///           .matchedTransitionSource(id: card.stableId, in: cardNS)   // iOS 18+
    ///   }
    struct CardTransition {
        let id: String
        let namespace: Namespace.ID
    }

    @ObservedObject private var player = Player.shared
    /// 【B2】当前专辑对应主播的 uid；0 = 拿不到（保持纯文本，不做入口）
    @State private var anchorUid: Int64 = 0
    /// regular 宽度（iPad / 横屏 / iOS 26 配件档）下章节列表不吃 root inset，末行要自己补留白（F5 F1-d）
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var episodes: [SharedBridge.EpisodeRow] = []
    @State private var loading = true
    /// 骨架延后 300ms 才画（2026-12-01 起 200ms；2026-12-11 按语料 §9 的门槛改为 300ms）：
    /// 磁盘缓存命中时解码只要十几毫秒，以前首帧先把骨架画上去、下一帧又被内容顶掉，
    /// 看起来就是「闪一下骨架」。300ms 是「还能感知为即时」的上限；
    /// 真慢的时候 300ms 后照常给骨架，用户感觉不到中间那段空白。
    @State private var showSkeleton = false
    @State private var errorText: String?
    /// 详情看门狗：到点强行撤骨架（见 armLoadWatchdog）。不等 await 返回，所以它不会被卡住。
    @State private var loadWatchdog: Task<Void, Never>?
    /// 看门狗已经判过超时：真正的失败回调晚到时不要再把超时文案盖成一句泛化错误。
    @State private var loadTimedOut = false
    @State private var favorited = false
    /// 正在/上次播放的是列表里第几行（-1 = 没有）。
    /// 原来用 trackId 判：源没给 trackId 时每集都是 0，于是整列变成「已播放」全红 —— 图一的 bug。
    @State private var playingRow: Int = -1
    /// 分页：已加载的页 -> 该页集行
    @State private var pageCache: [Int: [SharedBridge.EpisodeRow]] = [:]
    @State private var pageSize = 50
    @State private var lastLoadedPage = 1
    @State private var loadedAll = false
    @State private var totalChapters = 0
    @State private var loadingMore = false
    /// 防止视图重建时重复拉详情（同一本书只拉一次）
    @State private var loadedOnce = false
    @State private var lastPlayedTrackId: Int64 = -1
    @State private var lastPlayedRow: Int = -1
    /// 占位卡解析后的真实卡（P0-4）
    @State private var resolvedCard: SharedBridge.BookCard?
    /// 主播的其他作品（A4）：少于 2 本整块不显示
    @State private var anchorWorks: [SharedBridge.BookCard] = []
    /// 详情返回的专辑元信息（封面大图/简介/集数/播放量）
    @State private var detail: SharedBridge.BookCard?
    /// 分页用的全量集行（只在内存里存在一次，UI 只消费已加载的切片）。
    /// 注意：不能存 BookDetail——那是 KMP 类型，Views 层禁止 import shared。
    @State private var allEpisodes: [SharedBridge.EpisodeRow] = []
    @State private var introExpanded = false
    /// 封面平均亮度（0…1）。hero 区文字色按它决定用深字还是亮字。
    /// 默认 0.85（按浅色封面算）—— 这样**首帧与改版前完全一致**（深字），
    /// 只有量到封面确实偏暗时才翻成亮字，不会出现「先白一下再变黑」的闪。
    @State private var coverLuminance: Double = 0.85
    /// 点了不可播章节时弹出的原因（VIP/付费/已失效…）。
    /// 用 alert 而不是 toast：这类原因用户需要读完，1.4 秒的提示留不住。
    @State private var episodeNotice: EpisodeNotice?
    /// 下载入队后的一句轻提示（2 秒自动消失）
    @State private var downloadToast: String?
    /// 本书的下载管理页（已有下载记录时点下载图标先进这里）
    @State private var showBookDownloads = false
    /// 观察下载管理器：图标要在「这本书有没有记录」之间切换
    @ObservedObject private var downloads = DownloadManager.shared
    /// 当前详情加载的取消令牌。用户返回上一页时置为已取消 ——
    /// 否则 Kotlin 侧那个翻页协程会继续跑完剩下的章节页（最多 20 页，批量 150ms/次），占着限速队列，
    /// 导致「返回后点别的书/点播放取地址都要排队」这种无法归因的变慢。
    @State private var detailCancel: SharedBridge.CancelFlag?
    // A3：专辑评价入口摘要 + 单集评论面板目标
    @State private var reviewSummary: SharedBridge.ReviewSummary?
    @State private var reviewLoading = true
    @State private var commentTarget: CommentTarget?

    // ===== 排序 / 分页（2026-12-01 1.5.50）=====
    /// 章节显示顺序：true = 按 index 正序（默认）。只影响列表，不影响发给 Player 的队列顺序。
    @State private var ascending = true
    /// 每页集数：2026-12-09 起界面上不再可调（「每页 200」菜单已删），降级为内部实现细节。
    /// 200 = 旧版首屏量；短书（≤200 集）只会生成一段（如「1–40」），分段网格自动退化成一行文字。
    private let chapterPageSize = 200
    /// 按 index 升序的规范序（显示用）。allEpisodes 保持引擎原始顺序，原样传给 Player。
    @State private var orderedEpisodes: [SharedBridge.EpisodeRow] = []
    /// 当前显示方向的全量列表（orderedEpisodes 或它的倒序）
    @State private var displayAll: [SharedBridge.EpisodeRow] = []
    /// 【B16】集号缓存（trackId → 显示集号 + 含季排序键）：`layOut`/`mergeFullList` 一次算好，
    /// 章节行、分段标签、排序全部查表，不再每行每次绘制重新编译正则。
    @State private var numberByTrackId: [Int64: TrackNumber] = [:]
    /// 【2026-12-09】分段跳转网格是否展开（喜马拉雅式「共 N 集 ⌄」）
    @State private var showPagePicker = false
    /// 排序切换/取全目录后的提示（「倒序从第 X 集开始」等）
    @State private var jumpMessage: String?
    /// 命令式滚动请求：tick 变化时滚到 scrollTarget 行（display 行号）
    @State private var scrollTarget: Int?
    @State private var scrollAnchor: UnitPoint = .center
    @State private var scrollTick = 0
    /// 自动定位上次播放只做一次：之后静默刷新 / 翻页不再把用户拽走
    @State private var didAutoScroll = false

    private struct EpisodeNotice: Identifiable {
        let id: Int
        let message: String
    }

    /// 跨源唯一键（收藏/进度/分页都用它）
    private var bookKey: BookKey {
        BookKey(sourceId: sourceId, albumId: card.albumId, bookUrl: card.bookUrl)
    }

    /// 展示用：优先用详情里的真实信息，其次累计卡，最后回退占位卡
    /// 详情页展示用卡片。详情头部的封面/简介可能是空串（免登录专辑接口不给 cover），
    /// 直接 detail ?? card 会把搜索卡上好好的封面盖成空 → 详情页海报消失。
    /// 现在空字段一律回落到上一级来源。
    private var shown: SharedBridge.BookCard {
        guard let d = detail else { return resolvedCard ?? card }
        let base = resolvedCard ?? card
        return SharedBridge.BookCard(
            bookUrl: d.bookUrl,
            title: d.title.isEmpty ? base.title : d.title,
            author: d.author.isEmpty ? base.author : d.author,
            // 详情封面「非空但坏」时也要回落搜索卡：否则详情页海报坏，还会被当兜底值写进收藏（ui-detail 应修-4）
            coverUrl: LocalStore.isCoverUsable(d.coverUrl) ? d.coverUrl : base.coverUrl,
            albumId: d.albumId > 0 ? d.albumId : base.albumId,
            trackCount: d.trackCount > 0 ? d.trackCount : base.trackCount,
            playCount: d.playCount > 0 ? d.playCount : base.playCount,
            isFinished: d.isFinished ?? base.isFinished,
            intro: d.intro.isEmpty ? base.intro : d.intro,
            sourceId: d.sourceId.isEmpty ? base.sourceId : d.sourceId,
            rank: d.rank,
            narrator: d.narrator.isEmpty ? base.narrator : d.narrator,
            categories: d.categories.isEmpty ? base.categories : d.categories,
            latestChapter: d.latestChapter.isEmpty ? base.latestChapter : d.latestChapter,
            paymentType: d.paymentType.isEmpty ? base.paymentType : d.paymentType)
    }

    var body: some View {
        Group {
            if loading {
                // 别只给个转圈：先把已知的封面/书名/主播铺出来，章节区显示骨架，
                // 这样「点进去立刻有东西」，详情回来再补简介和播放量
                List {
                    Section {
                        albumHeader
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    // 缓存命中就直接铺内容，骨架一帧都不画（showSkeleton 见 300ms 延时任务）
                    if showSkeleton {
                        Section {
                            ForEach(0..<6, id: \.self) { _ in
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(DS.Palette.skeletonFill)
                                        .frame(width: 26, height: 12)
                                    RoundedRectangle(cornerRadius: DS.Radius.xs).fill(DS.Palette.skeletonFill)
                                        .frame(height: 12)
                                }
                                // 【2026-12-09 复查】原来的 .redacted(reason: .placeholder) 是空操作：
                                // redacted 只作用于文字/图片的内容替换，这里的行内容已经是
                                // skeletonFill 的实心 RoundedRectangle，没有任何可涂红的文本。
                                // 删掉它，顺带避免 redacted 把整行标记成「占位元素」影响无障碍朗读。
                                // 【2026-12-09 修白块】骨架行以前没设行背景 → 系统给了不透明白底，
                                // 在整页「封面模糊 + 压暗」的暖色背景上是一大块刺眼的白。
                                // 这里跟章节行一样用透明，骨架只由 skeletonFill 的浅灰条构成。
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                            }
                        } header: {
                            HStack {
                                Text("节目列表")
                                    .foregroundStyle(heroPrimary)
                                Spacer()
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(heroSecondary)
                            }
                            // 【2026-12-09 复查】这里原来写了固定 8/16/4/16，而真正的「节目列表」
                            // header 用的是 List 的默认 inset —— 200ms 后骨架换成真内容时，
                            // header 会横向/纵向挪一下。删掉固定值，两处都走默认，切换时零位移。
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            } else if let errorText {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(DS.Font.display).foregroundStyle(DS.Palette.onSurfaceVariant)
                    Text(errorText).font(DS.Font.footnote).multilineTextAlignment(.center)
                    if !SharedBridge.loggedIn {
                        Text("未登录时喜马拉雅专辑接口返回 status=76，先去「我的 → 书源管理 → 登录」")
                            .font(DS.Font.minimum).foregroundStyle(DS.Palette.onSurfaceVariant).multilineTextAlignment(.center)
                    }
                    if sourceId != "ximalaya-open" && card.bookUrl.contains("/album/") {
                        Text("已自动试过免登录通道，还是取不到。可以在海外/风控环境下换「免登录」源再点一次。")
                            .font(DS.Font.minimum).foregroundStyle(DS.Palette.onSurfaceVariant).multilineTextAlignment(.center)
                    }
                    Button {
                        Task { await load() }
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(loading)
                }
                .padding()
                // 错误页只抖、不加红框（标题/说明已经是错误语气），出现时抖一次；
                // id 跟文案走，重试后换了一条新错误会再抖一次。
                .id(errorText)
                .dsError(true, shakeOnAppear: true, border: false)
            } else {
                albumList
            }
        }
        // LG4：页面级背景 = 封面放大模糊 + 黑 0.35 遮罩（isL0 page background，不是玻璃）
        .background(pageBackground)
        // Y2：专辑页第 3 层不透明底。pageBackground 是封面模糊图（图还没回来/边缘透明时），
        // 这层兜底保证 push/pop 期间永远不露壁纸；三层 = Tab 根 → 此底色 → 封面模糊。
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .navigationTitle(shown.title)
        // 【B2】入口：拿主播 uid（契约 1）。拿不到就保持纯文本，不出现死链接
        .task(id: shown.albumId) {
            // 【P0 2026-12-09 降级】主播 uid 是装饰性请求：必须等章节首屏落地再发。
            // 引擎的限速桶按源分桶，详情第一页的专辑信息/曲目/种子三路请求就压在同一桶里，
            // 装饰请求挤进去只会让「节目列表」更晚出来（用户看到的是骨架不动）。
            await waitUntilFirstScreen()
            guard !Task.isCancelled, !loading else { return }
            anchorUid = await AnchorProfilePage.uid(forAlbum: shown.albumId)
        }
        // 封面亮度：hero 文字色靠它决定深字还是亮字（深色封面不再糊成一片）
        .task(id: shown.coverUrl) {
            // 空封面（占位卡 / 免登录源不给 cover）不必进管线：Layout.coverURL 虽然也会
            // 返回 nil，但在前面挡一道，省掉一次无意义的 Task 启动 + 一次缓存查询。
            guard !shown.coverUrl.isEmpty else { return }
            guard !Task.isCancelled else { return }
            guard let l = await CoverLoader.shared.averageLuminance(shown.coverUrl) else { return }
            // await 之后必须再查一次：切书/返回时旧任务会被取消，此时写状态会污染新书的亮度
            guard !Task.isCancelled else { return }
            // 同值不写：@State 赋相同值不触发重绘，但显式挡掉能少一次 ?? 的歧义
            if abs(l - coverLuminance) > 0.001 { coverLuminance = l }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    // 【2026-11-25】收藏时优先用**搜索卡片**（card）而不是详情回填的 resolvedCard：
                    // 详情里的 trackCount 已经被钳到「实际拿到的条数」（比如 800），
                    // 而搜索卡片带的是上游真实总集数（5546）。用后者收藏，
                    // 才能在收藏列表里显示真实集数，不至于同一本书两个地方两个数字。
                    // 占位卡（标题以「专辑 」开头）在详情回来之前不该收藏 —— 那时连书名都是假的。
                    let isPlaceholder = card.title.hasPrefix("专辑 ")
                    let favSource: SharedBridge.BookCard? = isPlaceholder ? (detail ?? resolvedCard) : card
                    guard let favCard = favSource else {
                        // 还没加载完就点了：什么都不做（按钮在加载中本来就是灰的）。
                        // 以前这里会写 errorText，而加载成功后没人清它，整页就变成了错误页。
                        return
                    }
                    // 【2026-11-29 复核修正】主播和封面用详情里的真信息。搜索卡（尤其是官方主推 / 占位卡）
                    // 上这两项可能是空的；以前直接存卡，收藏列表里就是空白书壳，而回填只在进页面时做一次 ——
                    // 用户之后才点心形的话永远补不上（用户报的「海报在外面加载不出来」就是它）。
                    let real = shown
                    // 搜索卡上已经能显示的封面优先保留：详情接口也可能返回 404 / 占位地址，
                    // 只有搜索卡为空或明显坏掉时才用详情封面兜底（用户反馈的核心是空封面，不是换图）。
                    let coverForSave = LocalStore.isCoverUsable(favCard.coverUrl)
                        ? favCard.coverUrl
                        : (LocalStore.isCoverUsable(real.coverUrl) ? real.coverUrl : favCard.coverUrl)
                    favorited = LocalStore.toggleFavorite(
                        bookUrl: favCard.bookUrl,
                        title: favCard.title.isEmpty ? real.title : favCard.title,
                        author: favCard.author.isEmpty ? real.author : favCard.author,
                        coverUrl: coverForSave,
                        albumId: favCard.albumId,
                        sourceId: sourceId)
                    // [复查K R2] 收藏/取消后必须通知书架：以前只在切页签时重读，
                    // 从详情返回收藏页那条还在（点进去却是未收藏），用户以为没删掉。
                    NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
                    // 收藏是口味信号：立刻让情绪排序与「猜你喜欢」重算（以前要等 60 秒缓存过期）
                    TagStore.notifyTasteChanged()
                } label: {
                    Image(systemName: favorited ? "heart.fill" : "heart")
                        // 收藏态用主色：Color.pink 在深色模式下与背景对比不足
                        .foregroundStyle(favorited ? Theme.accent : DS.Palette.onSurfaceVariant)
                }
                // 【无障碍 2026-12-09】纯图标按钮，读屏默认只会念「按钮」。
                // 标签随状态变化，收藏态再补一条 value —— 只靠红/灰配色是读不出来的。
                .accessibilityLabel(favorited ? "取消收藏" : "收藏")
                .accessibilityValue(favorited ? "已收藏" : "未收藏")
                .accessibilityAddTraits(favorited ? AccessibilityTraits.isSelected : [])
                // 详情没回来之前不收藏（那时连书名都可能是占位的）
                .disabled(loading)
            }
            // 整本下载（2026-12-03）：模式 × 音质；源没给的档位置灰并说明。
            // 2026-12-03 起：本书已有下载记录时，图标变成「本书下载管理」入口（需求 3）。
            ToolbarItem(placement: .topBarTrailing) {
                if downloads.records.contains(where: { $0.bookUrl == card.bookUrl }) {
                    Button {
                        showBookDownloads = true
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                    }
                    .accessibilityLabel("本书下载管理")
                } else {
                Menu {
                    // 【P1-10 2026-12-11】下载一律落 Documents/我的听书，不再给「存为缓存」选项：
                    // 缓存目录会被 LRU 自动淘汰、也会被「清理缓存」一键删掉，
                    // 用户手动下的东西躺在那里等于「下载完成」是假的（旧记录仍按 .cache 正常读）。
                    ForEach(DownloadQuality.allCases) { q in
                        Button(q.title + " · " + q.detail) {
                            downloadAlbum(mode: .local, quality: q)
                        }
                        .disabled(!albumQualityAvailable(q))
                    }
                    Divider()
                    NavigationLink {
                        DownloadView()
                    } label: {
                        Label("下载管理", systemImage: "arrow.down.circle")
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                }
                .disabled((allEpisodes.isEmpty && episodes.isEmpty) || loading)
                .accessibilityLabel("下载")
                }
            }
        }
        // 绑定 bookKey：父视图重建（比如迷你播放条刷新）不会重跑 load()，
        // 否则会把 episodes 重置回 loading 态，看起来像「闪退 / 闪一下回加载」
        // 不可播章节的原因弹窗。挂在 body 最外层，切换章节/页面都不会丢。
        .overlay(alignment: .bottom) {
            if let downloadToast {
                Text(downloadToast)
                    .font(DS.Font.footnote)
                    .padding(.horizontal, 14)  // 无对应档位，保留原值
                    .padding(.vertical, DS.Space.s)
                    // LG7：下载 toast = L2 浮动玻璃（临时浮层，不是 L0 列表内容）
                    .dsGlass(.container, radius: DS.Radius.full)
                    // 条高统一读 MiniPlayerBar.barHeight（唯一来源），不再用 Layout.miniBarHeight
                    .padding(.bottom, MiniPlayerBar.barHeight + Layout.miniBarGap + Layout.dockBaseline + 16)
                    .transition(.opacity)
            }
        }
        // 本书下载管理：已经有记录时点下载图标先来这里（需求 3），里面还能「继续下载」
        .sheet(isPresented: $showBookDownloads) {
            NavigationStack {
                DownloadBookView(
                    bookUrl: card.bookUrl,
                    mode: downloads.records.contains { $0.bookUrl == card.bookUrl && $0.mode == .local } ? .local : .cache,
                    book: shown,
                    episodes: allEpisodes.isEmpty ? episodes : allEpisodes,
                    sourceId: sourceId
                )
            }
        }
        // A3：单集评论面板（sheet，medium + large detent 由面板自己设）
        .sheet(item: $commentTarget) { target in
            TrackCommentsPanel(trackId: target.id, episodeTitle: target.title)
        }
        .alert(
            "暂时无法播放",
            isPresented: Binding(
                get: { episodeNotice != nil },
                set: { if !$0 { episodeNotice = nil } }
            ),
            presenting: episodeNotice
        ) { _ in
            Button("知道了", role: .cancel) { episodeNotice = nil }
        } message: { notice in
            Text(notice.message)
        }
        // 【2026-12-09 规范 1.2 卡片展开】列表页传了 Namespace 时，iOS 18+ 用系统 zoom 转场：
        // 从卡片坑位 1:1 展开成详情面板，下拉可缩回原卡片位、全程可中途打断；
        // 未传或 iOS 17 时这里是恒等分支，保持系统默认 push（不硬造假的 matchedGeometryEffect）。
        .modifier(CardZoomTransition(transition: cardTransition))
        // A3：评价摘要（入口行显示「9.5 分 · 神作必听」）；失败也不挡页面，入口仍可进详情
        // A4：主播的其他作品。失败/超时返回空，UI 自动不显示，不挡页面。
        .task(id: card.albumId) {
            guard card.albumId > 0 else { return }
            // 【P0 2026-12-09 降级】anchorWorks 在引擎里用的是 **ximalaya-open** 限速桶
            //（SourceRegistry.kt:376），和 bookDetail 的首屏三路请求是同一把闸。
            // 它抢在章节前面发，等于给关键路径多加一次 400ms 起步 + 一次在飞占位。
            // 现在等首屏落地（loading=false）再发；页面没等到就整块不显示（本来就是「有就显示」的区块）。
            await waitUntilFirstScreen()
            guard !Task.isCancelled, !loading else { return }
            let works = await SharedBridge.anchorOtherAlbums(albumId: card.albumId)
            guard !Task.isCancelled else { return }
            // 接口偶尔把自己也放进列表：按 albumId 剔掉当前这本
            anchorWorks = works.filter { $0.albumId != card.albumId }
        }
        .task(id: card.albumId) {
            guard card.albumId > 0 else { reviewLoading = false; return }
            let s = await SharedBridge.albumReviewSummary(albumId: card.albumId)
            guard !Task.isCancelled else { return }
            reviewSummary = s
            reviewLoading = false
        }
        .task(id: bookKey.id) {
            // loading 还是 true 说明上一次没走完（解码 / 请求途中被切页签取消），这次要重跑，
            // 否则被挡在门口、骨架永远停住
            guard !loadedOnce || loading else { return }
            loadedOnce = true
            await load()
        }
        .task {
            // 骨架延时 200ms 上屏：缓存命中（磁盘解码 10–150ms）时这一屏根本不会出现骨架
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
            guard !Task.isCancelled else { return }
            // 【Y3 致命竞态修复】只在**仍在加载**时才上骨架。
            // 原来无条件 showSkeleton = true：
            //   · 缓存命中时 load() 十几毫秒就跑完，先把 showSkeleton 置 false（load 开头那行），
            //   · 然后这个 200ms 的 task 醒来又把 showSkeleton 置 true，
            //   · 而 load() 之后再没有代码把它置回 false → **骨架永远停住**。
            // 用户现象「第一次进卡骨架、第二次正常」就是：第二次走缓存更快，
            // 有时抢在 200ms 前把 loading 也置 false 了，侥幸没触发。
            guard loading else { return }
            showSkeleton = true
        }
        // 自动连播 / 迷你条切歌：把「播放中」高亮同步到 Player 当前集（review task-14）
        .onChange(of: player.currentTrackId) { _, _ in syncPlayingRow() }
        .onAppear {
            CrashLog.write("UI", "album appear album=\(card.albumId) src=\(sourceId)")
            favorited = LocalStore.isFavorite(sourceId: sourceId, albumId: card.albumId, bookUrl: card.bookUrl)
            syncPlayingRow()
        }
        .onDisappear {
            CrashLog.write("UI", "album disappear album=\(card.albumId) src=\(sourceId)")
            // 返回/换书：让 Kotlin 侧那个翻页协程立刻停，别继续占着限速队列。
            detailCancel?.cancel()
            detailCancel = nil
            // 看门狗一起收：人都走了，别让它在后台把 errorText 写给一个没人看的状态
            disarmLoadWatchdog()
        }
    }

    // MARK: - 章节列表（排序 / 分页 / 定位）

    /// 章节列表主体。ScrollViewReader 只包这一层：
    /// 排序切换、跳到第 N 集、进页面定位上次播放，都要能命令式滚到某一行。
    private var albumList: some View {
        ScrollViewReader { proxy in
            List {
                // ===== 专辑信息区 =====
                Section {
                    albumHeader
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                // ===== 排序 / 每页集数 / 集号跳转 =====
                if !allEpisodes.isEmpty {
                    Section {
                        chapterPagingBar
                            .id("chapterTop")
                            .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                            // 【2026-12-09 定稿】整页压在模糊封面上，分页栏不做任何底色：
                            // 渐变版在 hero 底部留过一条灰带，实底版被否成「白底」，
                            // 可读性改由文字色自适应（heroIsDark）承担 —— 所以这里就是透明。
                            // （原来包了一层 chapterSurfaceTop，它已经恒等于 Color.clear，直接摊平，少一层抽象）
                            // 从这一行开始是干净的实底，边界是一条清晰的横线。
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                // ===== 章节列表 =====
                Section {
                    if episodes.isEmpty {
                        Text("该专辑暂无曲目")
                            .font(DS.Font.footnote)
                            .foregroundStyle(heroSecondary)
                            .listRowBackground(Color.clear)
                    } else {
                        // 多数章节不可播时先说一句，省得用户一集一集点着失望。
                        // 按已加载的 episodes 统计，不按 totalChapters（分页没加载完会误判）。
                        episodeHealthBanner
                        // 【2026-12-09 规范 1.8】id 不再是行号，改成内容派生身份（见 chapterRows）：
                        // 行号身份在「切正序/倒序 / 换每页集数」时无法被系统认出是同一行，
                        // 只能原地硬替换文本 = 整屏闪一下重排。
                        // 仍然避开 element.url 直接当 id：不可播章节的 url 是空串，多集会撞 id 并丢行。
                        ForEach(chapterRows) { item in
                            let idx = item.row
                            let ep = item.ep
                            // A3：播放按钮 + 独立的评论入口并排（评论按钮自己有 44pt 热区，不和外层抢点击）
                            HStack(spacing: 0) {
                            Button {
                                if !ep.playable {
                                    // 不调 Player、不动播放行标：只把原因说清楚
                                    episodeNotice = EpisodeNotice(
                                        id: idx,
                                        message: ep.hint.isEmpty ? "这一集暂时无法播放，可以换一集或换个书源试试。" : ep.hint
                                    )
                                    return
                                }
                                playingRow = idx
                                lastPlayedRow = idx
                                lastPlayedTrackId = ep.trackId
                                CrashLog.write("UI", "album select track=\(ep.trackId) src=\(sourceId) row=\(idx)")
                                // 必须传全书，不能传当前分页：分页只加载到一页，
                                // 传 episodes 时自动连播走到页尾就停，「下一章」也没数据。
                                // [复核1 R1] 队列传 orderedEpisodes（升序规范序），
                                // 连播方向取本书 LocalStore 里的 reverseOrder（B12：不再改全局播放器配置）——
                                // 这样「列表看到的下一集」和「自动连播的下一集」永远是同一集。
                                Player.shared.playEpisode(ep, book: shown, sourceId: sourceId, episodes: orderedEpisodes)
                                // 【2026-12-09 用户要求】点目录里的章节 = 直接进播放页。
                                // 以前这里只调 playEpisode（开始播放），不碰 showFullScreen ——
                                // 于是点完停在目录页，看不到播放界面，只能自己去底栏点。
                                // 用户原话：「进入目录界面后，应该是直接点第一集，然后直接进入播放器界面」。
                                CrashLog.playerEntry("album.chapter", state: "\(Player.shared.state)",
                                                     from: Player.shared.showFullScreen, to: true)
                                Player.shared.showFullScreen = true
                            } label: {
                                episodeRow(ep, row: idx)
                            }
                            .buttonStyle(.plain)
                            Button {
                                commentTarget = CommentTarget(id: ep.trackId, title: ep.title)
                            } label: {
                                Image(systemName: "bubble.left")
                                    .font(DS.Font.caption)
                                    .foregroundStyle(heroSecondary)
                                    .frame(width: DS.hitTarget, height: DS.hitTarget)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("第 \(displayNumber(ep)) 集评论")
                            .disabled(ep.trackId <= 0)
                            }
                            // 【2026-12-09 可读性】章节行改为实底 surface（原 LG4 是透明，让模糊背景透出来）。
                            // 透明版的问题：文字直接压在「封面放大 + 40pt 模糊 + pageScrim」上，
                            // 浅色模式下 .primary 是黑字，封面一亮就几乎看不见 —— 用户报的「目录看不清」。
                            // 现在「大环境」只保留在顶部 hero（封面大图 / 评价卡 / 简介），内容区落到实底。
                            .listRowBackground(Color.clear)
                            // 单集下载：长按章节（2026-12-03）。整本下载在右上角。
                            .contextMenu {
                                // 待播列表（2026-12-08）：长按章节就能排队。
                                // 队列优先级高于章节顺序 —— 自然播完和「下一集」都先走队列里的条目，
                                // 队列空了才回到「这本书的下一章」。
                                Button {
                                    addEpisodeToQueue(ep, placeNext: false)
                                } label: {
                                    Label("加入队列", systemImage: "text.badge.plus")
                                }
                                Button {
                                    addEpisodeToQueue(ep, placeNext: true)
                                } label: {
                                    Label("下一集播放", systemImage: "forward.end")
                                }
                                Divider()
                                // 【P1-10】同上：单集下载也只落本地，不再提供「存为缓存」
                                ForEach(DownloadQuality.allCases) { q in
                                    Button("下载 · " + q.title + " " + q.detail) {
                                        downloadEpisode(ep, mode: .local, quality: q)
                                    }
                                    // 这一集明确没有该档位就置灰（档位表为空 = 未知，不禁用）
                                    .disabled(!ep.qualityOptions.isEmpty && q.label(in: ep.qualityOptions) == nil)
                                }
                            }
                            // 滚到倒数第 5 条就预取下一页
                            .onAppear {
                                if idx >= episodes.count - 5 { loadNextPageIfNeeded() }
                            }
                        }

                        chapterFooter
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } header: {
                    HStack {
                        Text("节目列表")
                        Spacer()
                        // 分页后 episodes.count 只是「已加载」数，总数要用 trackCount。
                        // 2026-11-25：只写「已加载 20 / 共 67 集」还是容易被一眼读成「只有 20 集」，
                        // 改成先把总数摆在前面，让「67」成为第一眼信息。
                        // 用 chaptersTotal（= max(上游 trackCount, 本地全量)）而不是裸 totalChapters：
                        // 上游没给总数时，旧写法会写成「共 200 集」，而列表里其实有 2138 集。
                        if chaptersTotal > episodes.count {
                            Text("共 \(chaptersTotal) 集 · 已显示 \(episodes.count)")
                                .font(DS.Font.caption)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(heroSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        } else if !episodes.isEmpty {
                            Text("共 \(chaptersTotal) 集")
                                .font(DS.Font.caption)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(heroSecondary)
                        }
                    }
                    // 【真机反馈 2026-12-12】plain 样式的 Section header 会被系统钉住并画**不透明底色**
                    // （浅色模式下就是一条白带，压在模糊封面上非常刺眼）。给 header 内容加
                    // listRowBackground(clear) 是唯一能让系统别自己填底的写法（骨架那段一直这么写，
                    // 所以骨架没有白带、真内容有）。同时把 section 间距收掉，避免缝里再露系统底色。
                    .listRowBackground(Color.clear)
                }

                // ===== 主播的其他作品（A4）=====
                // 位置：章节列表之后。少于 2 本不显示（1 本没有「横向列表」的意义，也没有悬念可留）。
                // 不显示「共 N 本」计数 —— 用户要看的是「还有哪些」，不是数字。
                if anchorWorks.count > 1 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(alignment: .top, spacing: DS.Space.m) {
                                ForEach(anchorWorks, id: \.bookUrl) { work in
                                    NavigationLink {
                                        AlbumView(card: work,
                                                  sourceId: work.sourceId.isEmpty ? "ximalaya" : work.sourceId)
                                    } label: {
                                        anchorWorkCard(work)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, DS.Space.l)
                            .padding(.vertical, DS.Space.xs)
                        }
                        .listRowInsets(EdgeInsets())
                        // 同章节区：内容落到实底，卡片标题才不会被模糊封面吃掉
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } header: {
                        Text("主播的其他作品")
                    }
                }

                // 【F5 F1-d】iPhone 竖屏（compact）：迷你条由 BottomDock 在 root safeAreaInset 里预留，
                // ScrollView 会自动让位，这里**不能**再补（F1 修的就是双倍留白）。
                // 但 regular 宽度 / iOS 26 配件档：List(.plain) 在 tabViewBottomAccessory 下不吃 root inset
                // （原 90pt 透明行的注释就是当年实测写下的），最后一集 + 「加载更多」会被配件盖住。
                // 折中：只在 regular 补一条「条高 + 间隙」，compact 高度为 0，两种宽度都不产生双倍空白。
                // 【FK】只在「页面没挂 spacer」的档位（iOS26 配件档 regular）才需要这条；
                // 已挂 spacer 的档位再加就会叠成 130+66 —— 所以用与 MiniBarSpacer 同源的判定。
                if hSizeClass == .regular, MiniBarSpacer.mode(regularWidth: true) == .none {
                    Section {
                        Color.clear
                            .frame(height: MiniPlayerBar.barHeight + Layout.miniBarGap)
                            .listRowInsets(EdgeInsets())
                            // 内容区一直铺到页尾：这里透明的话，滚动到底会重新露出模糊封面，像被截断
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(DS.Space.s)
            .scrollContentBackground(.hidden)
            // 整张列表默认继承 hero 文字色：深色封面 → 亮字，浅色封面 → 原深字。
            // 行内显式 .foregroundStyle(...) 仍会覆盖这里。
            .foregroundStyle(heroPrimary)
            // 章节行分隔线用 outline（规范 LG4：低透明度，不用系统灰）
            .listRowSeparatorTint(DS.Palette.outline)
            // 【V6 中4】占位挂在 List 上（以前挂页面根 Group，不保证传进滚动容器）
            .modifier(MiniBarSpacerModifier())
            // 加载完 / 重建分页后，List 要下一轮才把新行建出来；这里等一拍再滚
            .onChange(of: scrollTick) { _, _ in scrollToRequested(proxy) }
            .onAppear { scrollToRequested(proxy) }
        }
    }

    /// 章节工具栏：正序/倒序、每页 100/200/300、页码区间跳转、集号定位。
    /// 工具条只在有章节时出现；所有数字都来自引擎真实数据，不写死「共 N 集」。
    /// 【2026-12-09 用户要求：按喜马拉雅改】
    ///
    /// 原来这一块是：正序/倒序 + 「每页 200」菜单 + 「跳页」菜单 + 一整行「跳到第几集」输入框 + 定位按钮。
    /// 用户反馈两件事：
    ///   1. 那个输入框是一块白底，压在暖色模糊背景上很突兀（试过跟 hero 翻转，仍然显眼）；
    ///   2. 「这三个都可以去掉，然后优化一下，类似于喜马拉雅这种」。
    ///
    /// 现在改成喜马拉雅那一套：**左边一个排序按钮，右边「共 N 集 ⌄」**。
    /// 点「共 N 集」展开分段网格（1-50 / 51-100 …），选一段就跳过去。
    /// 每页集数与集号输入框都不再需要 —— 分段网格本身就是「跳页」，而每页大小对用户是内部实现细节。
    private var chapterPagingBar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                // 排序：一个按钮切换，不再并排两个胶囊（喜马拉雅也是单按钮轮换）
                Button {
                    setAscending(!ascending)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: ascending ? "arrow.up.arrow.down" : "arrow.down.arrow.up")
                            .font(DS.Font.minimum)
                        Text(ascending ? "正序" : "倒序")
                            .font(DS.Font.caption)
                    }
                    .foregroundStyle(heroPrimary)
                    .padding(.horizontal, DS.Space.gapTitle)
                    // 【P2-13】height → minHeight：大字号下「正序/倒序」不再被削
                    .frame(minHeight: DS.hitTarget)
                    .background(
                        Capsule(style: .continuous)
                            .fill(heroIsDark ? DS.Palette.onHeroStrong.opacity(0.14)
                                             : DS.Palette.onSurfaceVariant.opacity(0.12))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ascending ? "当前正序，点按切换倒序" : "当前倒序，点按切换正序")

                Spacer(minLength: 0)

                // 「共 N 集 ⌄」：点开分段网格。没有任何白底 —— 纯文字 + 箭头，
                // 和右侧的集数说明同一套颜色，不抢视线。
                Button {
                    withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                        showPagePicker.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("共 \(displayAll.count) 集")
                            .font(DS.Font.caption)
                            .monospacedDigit()
                        if pageRanges.count > 1 {
                            Image(systemName: "chevron.down")
                                .font(DS.Font.minimum.weight(.semibold))
                                .rotationEffect(.degrees(showPagePicker ? 180 : 0))
                        }
                    }
                    .foregroundStyle(heroSecondary)
                    // 【P2-13】height → minHeight：大字号下「共 N 集」不再被削
                    .frame(minHeight: DS.hitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // 只有一段时（短书，如 40 集）没有可跳的东西：禁用 + 不显示箭头，
                // 避免点开一个只有「1–40」一项的网格
                .disabled(displayAll.isEmpty || pageRanges.count <= 1)
                .accessibilityLabel(pageRanges.count > 1
                                    ? "共 \(displayAll.count) 集，点按展开分段跳转"
                                    : "共 \(displayAll.count) 集")
            }

            // 展开的分段网格（喜马拉雅同款）：三列胶囊，当前页高亮
            if showPagePicker, !pageRanges.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.Space.s), count: 3),
                          spacing: DS.Space.s) {
                    ForEach(pageRanges) { range in
                        // 【2026-12-09 复查】这里原来用 currentPage（按**已加载集数**算 = 最后一页）。
                        // 但这条工具条是 List 的第一行（.id("chapterTop")）——用户必须滚到顶部才点得到它，
                        // 所以此刻看见的永远是第 1 段。用 currentPage 会在 11 段里高亮第 11 段，
                        // 用户明明在第 1 段，属于「高亮错页」。
                        // 现在固定标第 1 段：和用户所在位置一致，不再骗人。
                        let on = range.page == 1
                        Button {
                            jumpToPage(range.page)
                            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) { showPagePicker = false }
                        } label: {
                            Text(range.label)
                                .font(DS.Font.caption)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundStyle(on ? DS.Palette.onPrimary : heroPrimary)
                                .frame(maxWidth: .infinity)
                                // 【P2-13】height → minHeight：大字号下分段 chip 不再被削
                                .frame(minHeight: DS.hitTarget)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(on ? Theme.accent
                                                 : (heroIsDark ? DS.Palette.onHeroStrong.opacity(0.12)
                                                               : DS.Palette.onSurfaceVariant.opacity(0.10)))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(range.label) 集")
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                    removal: .opacity
                ))
            }
        }
        .padding(.vertical, DS.Space.xxs)
    }


    // MARK: - 排序 / 分页 / 跳转

    private struct PageRange: Identifiable {
        let page: Int
        let label: String
        var id: Int { page }
    }

    /// 单行集号缓存：`display` = 行首显示的数字（解析不到时回退引擎 index）；
    /// `sortKey` = 季 * 100000 + 集号（nil = 标题里没有集号，排序时按原始位置）。
    private struct TrackNumber {
        let display: Int
        let sortKey: Int?
    }

    /// 每页覆盖的集号区间。排序后一页里的 index 仍连续（引擎 index 是 1..N），
    /// 但真机上可能有缺口，所以取首尾而不用「(p-1)*size+1」硬算。
    private var pageRanges: [PageRange] {
        guard pageSize > 0, !displayAll.isEmpty else { return [] }
        let pages = max(1, (displayAll.count + pageSize - 1) / pageSize)
        return (1...pages).map { p in
            let lo = (p - 1) * pageSize
            let hi = min(p * pageSize, displayAll.count) - 1
            // 页码区间也用「行上显示的集号」，别用引擎 index：酷我等源的 index 是拉取顺序，
            // 重排后会和列表里的数字对不上（真机：正序页签写 200–101，列表却从 1939 起）。
            let a = displayNumber(displayAll[lo])
            let b = displayNumber(displayAll[hi])
            return PageRange(page: p, label: a <= b ? "\(a)–\(b)" : "\(b)–\(a)")
        }
    }

    private var maxPageCount: Int {
        let size = max(1, pageSize)
        return max(1, (displayAll.count + size - 1) / size)
    }

    @MainActor
    private func setAscending(_ up: Bool) {
        guard ascending != up else { return }
        // 切排序会重建列表，展开着的分段网格必须收起（否则它挂在一段已经不存在的坐标上）；
        // 收在同一个动画事务里，避免网格「啪」地消失
        withAnimation(sortAnimation) {
            showPagePicker = false
            ascending = up
        }
        // [复核1 R1] 列表方向与播放器连播方向必须一致：
        // 以前 ascending 只影响显示，播放器仍按 reverseOrder（默认 false=升序）走，
        // 于是「倒序」视图点第一行（最后一集）播完直接提示「已播完」，而下面还有 2000 多集。
        //
        // 【B12】只写**本书**的连播方向。Player.setReverseOrder → persistPlayback 用的是
        // currentBook：在专辑 A 的目录点正序/倒序，会把正在播的专辑 B 的方向改掉。
        // 先落 LocalStore（本书下次起播就按它），只有当前播放的正是本书时才同步内存态。
        var playback = LocalStore.albumPlayback(for: bookKey) ?? LocalStore.AlbumPlayback()
        playback.reverseOrder = !up
        LocalStore.saveAlbumPlayback(playback, for: bookKey)
        if Player.shared.currentBookUrl == card.bookUrl {
            Player.shared.setReverseOrder(!up)
        }
        // 切排序必须回到第一页 + 列表顶：旧实现按「正在播 / 上次播放」锚定（rebuildDisplay(scrollToAnchor: true)），
        // 用户切完还停在原偏移，看到的是新顺序中间的一段，于是「正序」里出现 2138→2131 递减的观感。
        rebuildFirstPage()
        // [真机·酷我] 列表没取全时，引擎首页拿到的是**最后** 200 集；
        // 这时切正序，第一页会变成 2433..2632 这种「正序却从中间开始」的错乱（用户截图）。
        // 切排序时若没取全，立即补全，补全后按新方向重铺第一页。
        if !chaptersComplete {
            Task {
                // reloadFullList 在 loadingMore 时会直接返回（并发保护），
                // 这时不能只等它 —— 也要重建一次，保证当前顺序立刻正确显示。
                await reloadFullList()
                rebuildFirstPage()
                // 取全后提示可以撤掉；没取全（早退/失败）就换成明确说法
                jumpMessage = chaptersComplete ? nil : "目录还没取全，当前只显示已加载的部分；点底部「重新加载」可再试"
            }
            jumpMessage = "正在取全目录，取全后按新顺序从头显示"
        }
        let firstNumber = displayAll.first.map { String(displayNumber($0)) } ?? "-1"
        // [复核1 R2] 部分加载时倒序只能从「已加载的末集」开始，页头却写着总数；
        // 给一句明确说明，避免用户以为 800 就是最后一集。
        if !up, !chaptersComplete, let last = displayAll.first {
            jumpMessage = "倒序从已加载的第 \(displayNumber(last)) 集开始；点底部「重新加载」取全后可从第 \(chaptersTotal) 集开始。"
        }
        CrashLog.write("UI", "album order \(up ? "asc" : "desc") total=\(displayAll.count) first=\(firstNumber)")
    }

    /// 切排序专用：只铺第一页并滚回章节列表顶部（不继承原偏移、不保留翻页深度）。
    @MainActor
    private func rebuildFirstPage() {
        // 规范 1.8：一次事务里完成「旧批删除 + 新批插入」，让 List 拿到一个完整 diff 去做位移，
        // 而不是先清空渲染一帧、再填充（那正是「整屏闪一下」）。
        withAnimation(sortAnimation) {
            pageSize = chapterPageSize
            displayAll = ascending ? orderedEpisodes : descendingOrder(orderedEpisodes)
            pageCache = [:]
            episodes = []
            lastLoadedPage = 0
            ensureLoaded(throughPage: 1)
            refreshHighlightRows()
        }
        // 滚动放在事务外：滚动的锚点依赖新布局，混进动画里会和新旧坐标打架
        requestScrollToChapterTop()
    }

    @MainActor
    private func jumpToPage(_ page: Int) {
        guard !displayAll.isEmpty else { return }
        let target = min(max(1, page), maxPageCount)
        ensureLoaded(throughPage: target)
        let row = (target - 1) * pageSize
        guard row >= 0, row < episodes.count else { return }
        requestScroll(to: row, anchor: .top)
        CrashLog.write("UI", "album jump page=\(target) row=\(row)")
    }

    /// 按当前排序方向重建显示列表与已加载页（切排序 / 换每页集数时用）。
    /// 只动显示层：allEpisodes 保持引擎原始顺序，交给 Player 的队列一个字没改。
    @MainActor
    private func rebuildDisplay(scrollToAnchor: Bool) {
        let anchor = anchorDisplayRow()
        // 保留已加载的范围：全量合并发生在首屏后 1–3 秒，用户可能已经往下翻，
        // 不能把列表缩回锚点页（review F R2）
        let keepCount = episodes.count
        withAnimation(sortAnimation) {
            pageSize = chapterPageSize
            displayAll = ascending ? orderedEpisodes : descendingOrder(orderedEpisodes)
            let keepPage = (keepCount + pageSize - 1) / pageSize
            pageCache = [:]
            episodes = []
            lastLoadedPage = 0
            let anchorPage = anchor.map { $0 / max(1, pageSize) + 1 } ?? 1
            ensureLoaded(throughPage: max(anchorPage, keepPage))
            refreshHighlightRows()
        }
        if scrollToAnchor, let row = anchor {
            requestScroll(to: row, anchor: .center)
        }
    }

    /// 已加载页再往后补到 target 页（跳页 / 跳集 / 定位上次播放都用它）。
    @MainActor
    private func ensureLoaded(throughPage page: Int) {
        guard !displayAll.isEmpty else { return }
        let target = min(max(1, page), maxPageCount)
        guard target > lastLoadedPage else { return }
        for p in (lastLoadedPage + 1)...target {
            guard let slice = ChapterPager.page(displayAll, number: p, pageSize: pageSize) else { break }
            pageCache[p] = slice
            episodes.append(contentsOf: slice)
            lastLoadedPage = p
        }
        loadedAll = episodes.count >= displayAll.count
        if let last = pageCache[lastLoadedPage] {
            ChapterPager.recordPage(lastLoadedPage, episodes: last, albumKey: bookKey.id,
                                    total: displayAll.count, pageSize: pageSize)
        }
        refreshHighlightRows()
    }

    /// 排序/分页之后「播放中 / 上次播放到」行号要重算：
    /// 旧代码存的是 allEpisodes 下标，排序或跳页后就会指到别的集上。
    private func refreshHighlightRows() {
        if player.currentBookUrl == card.bookUrl, player.currentSourceId == sourceId,
           let tid = player.currentTrackId, tid > 0 {
            playingRow = episodes.firstIndex { $0.trackId == tid } ?? -1
        } else {
            playingRow = -1
        }
        if lastPlayedTrackId > 0 {
            lastPlayedRow = episodes.firstIndex { $0.trackId == lastPlayedTrackId } ?? -1
        } else {
            lastPlayedRow = -1
        }
    }

    /// 切排序/分页后要保住的那一行：正在播的优先，其次上次播放到的
    private func anchorDisplayRow() -> Int? {
        if player.currentBookUrl == card.bookUrl, player.currentSourceId == sourceId,
           let tid = player.currentTrackId, tid > 0,
           let row = displayAll.firstIndex(where: { $0.trackId == tid }) {
            return row
        }
        if lastPlayedTrackId > 0,
           let row = displayAll.firstIndex(where: { $0.trackId == lastPlayedTrackId }) {
            return row
        }
        return nil
    }

    @MainActor
    private func requestScroll(to row: Int, anchor: UnitPoint) {
        guard row >= 0 else { return }
        scrollTarget = row
        scrollAnchor = anchor
        scrollTick &+= 1
    }

    /// 行号 → ForEach 身份。ScrollViewReader 只认 ForEach 的 id，
    /// 而 id 现在是内容派生的（见 chapterRows），所以滚动前必须做一次映射。
    /// 只在「请求滚动」时调用（切排序 / 跳页 / 定位上次播放），不在滚动帧上跑。
    private func chapterRowId(at row: Int) -> String? {
        let rows = chapterRows
        guard row >= 0, row < rows.count else { return nil }
        return rows[row].id
    }

    /// 滚回章节列表顶部（工具条那一行）：-1 是哨兵，区别于按行号滚动
    @MainActor
    private func requestScrollToChapterTop() {
        scrollTarget = -1
        scrollAnchor = .top
        scrollTick &+= 1
    }

    private func scrollToRequested(_ proxy: ScrollViewProxy) {
        guard let row = scrollTarget else { return }
        let anchor = scrollAnchor
        // List 是懒加载：新 append 的行要等下一轮布局才存在，立即 scrollTo 会落空
        DispatchQueue.main.async {
            withAnimation(DS.Motion.adaptive(DS.Motion.smooth)) {
                if row < 0 {
                    // 顶部这一行是排序/分页工具条：滚到第 0 行会把工具条顶出屏幕，切个排序就摸不到开关了
                    proxy.scrollTo("chapterTop", anchor: .top)
                } else if let id = chapterRowId(at: row) {
                    // 行身份换成内容派生 id 后，锚点也必须跟着换：
                    // 再 scrollTo(行号) 会找不到任何视图（静默不滚，最难查的那种）。
                    proxy.scrollTo(id, anchor: anchor)
                }
            }
            // 消费掉目标：否则切 Tab/返回时 List.onAppear 会再次把用户拽回这一行（review F R1）
            scrollTarget = nil
        }
    }

    /// 源顺序不可信（真机 1198 集的书从 1190 开头）：显示层按**真实集号**升序重排；
    /// 集号相同（或都取不到）时保持原始相对顺序 —— 排序必须稳定，否则每次重排都抖。
    /// 季号解析：支持 1-99 的阿拉伯数字与中文（十/十一/二十一/一百 以内）。
    /// 以前只取首字，「第十一季」与「第十季」都算 10 → 串季。
    static func parseSeasonNumber(_ s: String) -> Int {
        if let n = Int(s) { return n }
        let digits: [Character: Int] = ["零":0,"〇":0,"一":1,"二":2,"两":2,"三":3,"四":4,"五":5,"六":6,"七":7,"八":8,"九":9]
        let units: [Character: Int] = ["十":10,"百":100]
        var total = 0, num = 0, seen = false
        for ch in s {
            if let d = digits[ch] { num = d; seen = true }
            else if let u = units[ch] {
                if num == 0 { num = 1 }
                total += num * u
                num = 0
                seen = true
            } else { return 0 }
        }
        return seen ? total + num : 0
    }

    // MARK: - 集号解析（B16：正则只编译一次）

    /// 所有集号正则都是常量：以前每次 `displayNumber` 都 `try? NSRegularExpression(pattern:)`，
    /// 2000 集的大书每帧绘制要编译几千个正则，主线程直接卡住。`try?` 兜底固定 pattern 的意外失败。
    private static let seasonRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: "第([一二三四五六七八九十0-9]{1,2})季")
    private static let bracketRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: "[（(【\\[《][^）)】\\]》]*[）)】\\]》]")
    private static let episodeRegexes: [NSRegularExpression] = [
        "第\\s*([0-9]{1,5})\\s*[集章]",
        "[·\\-–—]\\s*([0-9]{1,5})",
        "([0-9]{1,5})",
    ].compactMap { try? NSRegularExpression(pattern: $0) }
    private static let dashEpisodeRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: "(?:^|[^0-9])-([0-9]{1,5})-")

    /// 一次算好全书集号：`displayNumber` / 分段标签 / `sortedAscending` / `descendingOrder` 都查这张表。
    /// 只在 `layOut` / `mergeFullList`（全量数据变化时）重建，渲染路径不再解析标题。
    private func rebuildNumberCache(_ rows: [SharedBridge.EpisodeRow]) {
        var map: [Int64: TrackNumber] = [:]
        map.reserveCapacity(rows.count)
        for row in rows where row.trackId > 0 {
            let key = sortKeyWithSeason(row.title)
            map[row.trackId] = TrackNumber(
                display: key.map { $0 % 100_000 } ?? Int(row.index),
                sortKey: key)
        }
        numberByTrackId = map
    }

    /// trackId 命中缓存；没有 trackId 的行（少数源）走解析，保证语义与旧实现一致。
    private func numberInfo(for ep: SharedBridge.EpisodeRow) -> TrackNumber {
        if ep.trackId > 0, let hit = numberByTrackId[ep.trackId] { return hit }
        let key = sortKeyWithSeason(ep.title)
        return TrackNumber(display: key.map { $0 % 100_000 } ?? Int(ep.index), sortKey: key)
    }

    /// 排序键 = 季 * 100000 + 集号。多季专辑（剑来 第一季/第二季）里
    /// 「第一季·037」和「第二季·037」集号都是 37，只按集号排会交错；显示仍用 sortNumber（只有集号）。
    private func sortKeyWithSeason(_ title: String) -> Int? {
        guard let ep = sortNumber(title) else { return nil }
        var season = 0
        if let re = Self.seasonRegex {
            let range = NSRange(title.startIndex..<title.endIndex, in: title)
            if let m = re.firstMatch(in: title, range: range), let r = Range(m.range(at: 1), in: title) {
                let raw = String(title[r])
                season = Self.parseSeasonNumber(raw)
            }
        }
        return season * 100_000 + ep
    }

    private func sortedAscending(_ rows: [SharedBridge.EpisodeRow]) -> [SharedBridge.EpisodeRow] {
        // 集号可信度：标题里的「第N集/章」> 标题里的「-830-」分隔数字 > 引擎 index。
        // 酷我实测《吞噬星空2：起源大陆-830-永恒》这类标题没有「第N集」，而 index 是拉取顺序
        // （首页就是最后一集），拿 index 当集号会整列倒着排（真机：正序 2138→2131 递减）。
        // B16：集号已由 rebuildNumberCache 一次算好，这里只查表。
        let keyed = rows.enumerated().map { item in
            (offset: item.offset, row: item.element, number: numberInfo(for: item.element).sortKey)
        }
        return keyed
            .sorted { a, b in
                // [真机] 预告（无集号）以前被统一排到最后 → 《在暴雪时分》第 1 条预告消失。
                // 现在：两边都有集号才按集号；有一边没有就按**原始位置**比，
                // 预告留在它原本的位置（官方列表里它在第 1 行）。
                if let na = a.number, let nb = b.number, na != nb { return na < nb }
                return a.offset < b.offset
            }
            .map { $0.row }
    }

    /// 倒序：有集号的行从大到小，**没有集号的行仍留在末尾**。
    /// 不能直接 reversed()：那样没集号的行会跑到第一行，违背「倒序第一行必须是最后一集」。
    private func descendingOrder(_ rows: [SharedBridge.EpisodeRow]) -> [SharedBridge.EpisodeRow] {
        var numbered: [SharedBridge.EpisodeRow] = []
        var unnumbered: [SharedBridge.EpisodeRow] = []
        for row in rows {
            if numberInfo(for: row).sortKey == nil { unnumbered.append(row) } else { numbered.append(row) }
        }
        var out = Array(numbered.reversed())
        out.append(contentsOf: unnumbered.reversed())
        return out
    }

    /// 排序主键：第N集/章 → 标题里的 -N- → nil（外面再按 index 兜底）
    private func sortNumber(_ title: String) -> Int? {
        episodeNumber(title) ?? dashEpisodeNumber(title)
    }

    /// 行首显示的集号 = 排序用的同一个键；都解析不到才用引擎 index。
    /// 必须与排序同源，否则「正序」时左侧数字还是倒着走，用户看起来等于没修。
    private func displayNumber(_ ep: SharedBridge.EpisodeRow) -> Int {
        numberInfo(for: ep).display
    }

    /// 从「第1190集 绝世强者」里取 1190；解析不到返回 nil
    private func episodeNumber(_ title: String) -> Int? {
        // [真机] 剑来「第一季·037 手中剑胚（对应动漫第2季第21集）」被解析成 21 ——
        // 因为正则 firstMatch 命中了括号里的「第21集」。
        // 正确顺序：① 只看括号前的主体；② 主体里的 第N集/章；③ 季·NNN / -NNN- 分隔数字；
        // ④ 主体里其它 1-5 位数字；都没有才返回 nil（由调用方回退 index）。
        // [验收] 以前是「遇到 （ ( 【 就截断」：【第一季】001 会被截成空串 → 解析失败、回退 index。
        // 现在是删除括号段（括号里的内容不当集号，但括号外的行首编号保留）。
        var main = title
        if let re = Self.bracketRegex {
            main = re.stringByReplacingMatches(in: main,
                range: NSRange(main.startIndex..<main.endIndex, in: main), withTemplate: " ")
        }
        for re in Self.episodeRegexes {
            let range = NSRange(main.startIndex..<main.endIndex, in: main)
            if let m = re.firstMatch(in: main, range: range),
               let r = Range(m.range(at: 1), in: main), let n = Int(main[r]), n > 0 {
                return n
            }
        }
        return nil
    }

    /// 从「吞噬星空2：起源大陆-830-永恒」里取 830。
    /// 两侧都要有 -，且前一位不能是数字：否则「2024-05-01 更新」会被当成第 5 集。
    private func dashEpisodeNumber(_ title: String) -> Int? {
        guard let re = Self.dashEpisodeRegex else { return nil }
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        guard let m = re.firstMatch(in: title, range: range),
              let r = Range(m.range(at: 1), in: title) else { return nil }
        return Int(title[r])
    }

    /// 上次播放到哪一集：进度优先，没有进度就用「最近播放」里同一本书同一源的记录。
    private func resumeTrackId(saved: LocalStore.Progress?) -> Int64 {
        if let saved, saved.trackId > 0 { return saved.trackId }
        return LocalStore.loadRecent()
            .first(where: { $0.bookUrl == card.bookUrl && $0.sourceId == sourceId && $0.trackId > 0 })?
            .trackId ?? -1
    }

    /// 首次铺好内容后滚到上次播放集（只做一次；找不到就等全量到了再试）。
    @MainActor
    private func autoScrollToLastPlayedIfNeeded() {
        guard !didAutoScroll, lastPlayedTrackId > 0 else { return }
        guard let row = displayAll.firstIndex(where: { $0.trackId == lastPlayedTrackId }) else { return }
        didAutoScroll = true
        ensureLoaded(throughPage: row / max(1, pageSize) + 1)
        refreshHighlightRows()
        requestScroll(to: row, anchor: .center)
        CrashLog.write("UI", "album resume row=\(row) track=\(lastPlayedTrackId) total=\(displayAll.count)")
    }

    // MARK: - 专辑信息区

    /// LG4 页面级背景：封面放大 + 40pt 模糊 + 黑 0.35 遮罩（规范 §1，属于 L0 背景，不是玻璃）。
    /// 遮罩用规范指定值；它是页面背景的唯一色值，集中在这里，不散落到各视图。
    private var pageBackground: some View {
        // 【2026-12-09 修「四边漏壁纸」】
        // 不透明底必须留在**模糊层之外**：.blur 采样时把节点边界外当成透明，
        // 于是整块视图四边会有一圈约等于模糊半径的羽化带 —— 那圈是半透明的，
        // 铺再多层不透明色也没用，壁纸照样从边缘透出来（尤其 ignoresSafeArea 之后）。
        // 现在：底（不透明，不模糊） → 封面（只模糊它自己） → 压暗。
        DS.Palette.surfaceDim
            .overlay {
                GeometryReader { geo in
                    CoverImage(shown.coverUrl)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                // 只模糊封面这一层；它模糊出来的透明边缘落在下面的不透明底上，不会漏壁纸
                .blur(radius: 40)
            }
            .overlay(DS.Palette.pageScrim)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - 连续性动效（规范 1.8 FLIP / 铁律 1）

    /// 排序 / 换页 / 每页集数变化时的统一节奏。
    /// 规范铁律 1：减弱动态效果时**不硬切、不返回 nil**，统一降级成 150ms 淡入淡出。
    /// 直接写 `DS.Motion.reduced`（而不是只调 adaptiveNonNil）是为了让「降级后的动画」也是显式令牌，
    /// 免得以后有人把 adaptive 的实现改了，这里悄悄退回瞬间切换。
    private var sortAnimation: Animation {
        UIAccessibility.isReduceMotionEnabled ? DS.Motion.reduced : DS.Motion.snappy
    }

    /// 章节行的稳定身份（规范 1.8：FLIP 的前提是「同一行在新旧布局里能被认出来」）。
    ///
    /// 旧写法是 `ForEach(episodes.indices, id: \.self)`：id 就是行号。
    /// 换排序时整批内容换掉，但 id 依然是 0..N —— SwiftUI 只看到「同一个 id 的内容变了」，
    /// 于是原地硬替换文本，用户看到的就是「整屏闪一下重排」。
    /// 换成内容派生 id 后，插入/删除/移动都能被系统识别，位移走纯 transform，不重排。
    private struct ChapterRow: Identifiable {
        let id: String
        let row: Int
        let ep: SharedBridge.EpisodeRow
    }

    /// 已加载切片 → 带稳定 id 的行。
    /// 只覆盖已加载的页（默认 200 行），每帧 O(n) 建键，比重新布局便宜得多。
    private var chapterRows: [ChapterRow] {
        var used: [String: Int] = [:]
        var out: [ChapterRow] = []
        out.reserveCapacity(episodes.count)
        for (idx, ep) in episodes.enumerated() {
            // 优先 trackId（引擎稳定键）；没有 trackId 的源退回 url + 集号。
            // 历史坑：不可播章节 url 是空串 → 多集会撞同一个 id，SwiftUI 会丢行，
            // 所以撞了就追加序号后缀，保证唯一。
            var key = ep.trackId > 0 ? "t\(ep.trackId)" : "u\(ep.url)|\(ep.index)"
            if let n = used[key] {
                used[key] = n + 1
                key += "#\(n)"
            } else {
                used[key] = 0
            }
            out.append(ChapterRow(id: key, row: idx, ep: ep))
        }
        return out
    }

    /// 内容区顶部过渡缝：默认「透明 → surface」渐变，让顶部 hero 的模糊封面自然收边；
    /// 增强对比度时不玩渐变，直接实底（半透明带在强对比需求下就是噪声）。
    /// A3：评价入口行。摘要没回来时也先占位（进度点），失败则显示「查看评价」，不挡入口。
    private var reviewEntry: some View {
        NavigationLink {
            AlbumReviewsView(albumId: shown.albumId, initialSummary: reviewSummary)
        } label: {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "star.bubble")
                    .font(DS.Font.caption)
                    .foregroundStyle(heroAccent)
                Text("评价")
                    .font(DS.Font.footnote)
                    .foregroundStyle(heroPrimary)
                Group {
                    if let s = reviewSummary {
                        Text(String(format: "%.1f", s.score * 10) + " 分 · " + s.label)
                    } else if reviewLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Text("查看评价")
                    }
                }
                .font(DS.Font.footnote)
                .foregroundStyle(heroSecondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(DS.Font.minimum)
                    .foregroundStyle(heroSecondary)
            }
            .frame(minHeight: DS.hitTarget)
            .contentShape(Rectangle())
            .padding(.horizontal, DS.Space.l)
        }
        .buttonStyle(.plain)
    }

    /// A3：评论面板的目标（trackId 稳定，title 只用于面板副标题）
    private struct CommentTarget: Identifiable {
        let id: Int64
        let title: String
    }

    // MARK: - Hero 文字色（按封面明暗自动切换）

    /// pageScrim 是黑 0.35 → 背景有效亮度 ≈ 封面亮度 × 0.65。
    private static let heroScrim: Double = 0.65

    /// 文字翻转的临界**背景**亮度。
    ///
    /// 白字对比度 = 1.05 / (L + 0.05)，黑字 = (L + 0.05) / 0.05；
    /// 两者相等时 (L + 0.05)² = 0.0525 → L ≈ 0.179，此时两侧都是 4.58:1 ——
    /// 这个交叉点正好就是 AA 4.5:1 的及格线，所以取 0.18 是有依据的，不是拍的。
    ///
    /// 【2026-12-09 修正】旧值是 0.46（注释还写着「按 4.5:1 反推」）：
    /// 0.46 的背景上白字只有 1.05/0.51 = **2.06:1**，连 3:1 都不到，而且
    /// 0.46 会把「封面亮度 < 0.708」的书全部判成暗底 —— 绝大多数封面都被塞进白字分支。
    private static let heroFlipBackground: Double = 0.18

    /// 临界封面亮度 = 0.18 / 0.65 ≈ **0.277**（低于它走亮字，高于它走深字）。
    private var heroIsDark: Bool { coverLuminance * Self.heroScrim < Self.heroFlipBackground }

    /// 亮底分支的固定墨色。**必须用固定色，不能用 onSurface** ——
    /// onSurface 是语义色，跟着**系统深浅色**翻转，而这页的背景亮度只跟**封面**有关。
    /// 「深色模式 + 浅色封面」时 onSurface 是白的，压在浅色模糊封面上约 1.5:1，直接糊。
    /// 所以亮底分支用不随系统翻转的固定色（令牌见 DesignTokens.onHeroInverse*）。
    private static let heroInk = DS.Palette.onHeroInverse
    private static let heroInkSoft = DS.Palette.onHeroInverseSoft

    private var heroPrimary: Color { heroIsDark ? DS.Palette.onHeroStrong : Self.heroInk }
    private var heroSecondary: Color { heroIsDark ? DS.Palette.onHeroSoft : Self.heroInkSoft }
    private var heroAccent: Color { heroIsDark ? DS.Palette.onHeroAccent : DS.Palette.primary }

    private var albumHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 封面 + 标题 + 主播
            HStack(alignment: .top, spacing: 14) {
                // 统一封面组件（内存缓存 + 在途去重 + 失败不重打），自带圆角；调用方只给尺寸
                CoverImage(shown.coverUrl)
                    .frame(width: Layout.thumbHeader, height: Layout.thumbHeader)
                    // LG4：封面卡是 L0 不透明内容，加 24pt 投影做悬浮（不是玻璃阴影）
                    .shadow(color: DS.Palette.contentShadow, radius: 24, y: 12)

                VStack(alignment: .leading, spacing: 6) {
                    Text(shown.title)
                        .font(DS.Font.title)
                        .foregroundStyle(heroPrimary)
                        .lineLimit(3)
                    if !shown.author.isEmpty {
                        // 【B2】主播名可点：拿到 uid 才变成入口，拿不到保持纯文本（契约 1）。
                        if anchorUid > 0 {
                            NavigationLink {
                                AnchorProfilePage(uid: anchorUid, fallbackName: shown.author, seedAlbumId: shown.albumId)
                            } label: {
                                HStack(spacing: 4) {
                                    Label(shown.author, systemImage: "person.crop.circle")
                                    Image(systemName: "chevron.right")
                                        // 全页 chevron 统一：DS.Font.minimum + onSurfaceVariant（与评价入口那处同档）
                                        .font(DS.Font.minimum)
                                        .foregroundStyle(heroSecondary)
                                }
                                .font(DS.Font.caption)
                                .foregroundStyle(heroAccent)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("进入主播「\(shown.author)」的主页")
                        } else {
                            Label(shown.author, systemImage: "person.crop.circle")
                                .font(DS.Font.caption)
                                .foregroundStyle(heroSecondary)
                                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        }
                    }
                    if !shown.narrator.isEmpty, shown.narrator != shown.author {
                        Label("演播 " + shown.narrator, systemImage: "mic")
                            .font(DS.Font.caption)
                            .foregroundStyle(heroSecondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    }
                    if !shown.categories.isEmpty {
                        Text(shown.categories)
                            .font(DS.Font.minimum)
                            .foregroundStyle(heroSecondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    }
                    if !shown.latestChapter.isEmpty {
                        Text("最新：" + shown.latestChapter)
                            .font(DS.Font.minimum)
                            .foregroundStyle(heroSecondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 14) {
                        if totalChapters > 0 {
                            stat("\(totalChapters)", "集数")
                        } else if episodes.count > 0 {
                            stat("\(episodes.count)", "集数")
                        } else if shown.trackCount > 0 {
                            stat("\(shown.trackCount)", "集数")
                        }
                        if shown.playCount > 0 {
                            // 【S4】统一走 CountFmt.play：会收掉「1.0亿 / 3930.0万」里没必要的 .0
                            stat(CountFmt.play(shown.playCount), "播放")
                        }
                        if shown.isFinished == true {
                            Text("已完结").font(DS.Font.minimum)
                                .padding(.horizontal, DS.Space.gapBar).padding(.vertical, DS.Space.xxs)
                                // 用语义色：深色模式下 green 会自动提亮，写死 Color.green 在深色里发灰
                                .background(Capsule().fill(DS.Palette.successSoft))
                                .foregroundStyle(Color.green)
                        }
                        if shown.paymentType == "vip" {
                            Text("VIP").font(DS.Font.minimum)
                                .padding(.horizontal, DS.Space.gapBar).padding(.vertical, DS.Space.xxs)
                                .background(Capsule().fill(DS.Palette.warningSoft))
                                .foregroundStyle(Color.orange)
                        } else if shown.paymentType == "free" {
                            Text("免费").font(DS.Font.minimum)
                                .padding(.horizontal, DS.Space.gapBar).padding(.vertical, DS.Space.xxs)
                                .background(Capsule().fill(DS.Palette.outline))
                                .foregroundStyle(heroSecondary)
                        }
                    }
                }
            }
            .padding(.horizontal, DS.Space.l)
            .padding(.top, DS.Space.s)

            // A3：评价入口（摘要先在头部展示，点进 AlbumReviewsView 看完整评分/标签/评论）
            reviewEntry

            // 简介
            if !shown.intro.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("简介")
                        .font(DS.Font.caption).foregroundStyle(heroSecondary)
                    Text(shown.intro)
                        .font(DS.Font.footnote)
                        .lineLimit(introExpanded ? nil : 3)
                        .foregroundStyle(heroPrimary.opacity(0.85))
                    Button(introExpanded ? "收起" : "更多") {
                        // 【2026-12-09】这是全仓最后一处裸 withAnimation（审计结论：33 处里 32 处已走 adaptive）。
                        // 裸调用在「减弱动态效果」下仍然会放大展开动画，对易晕用户不友好。
                        withAnimation(DS.Motion.adaptiveNonNil(DS.Motion.snappy)) { introExpanded.toggle() }
                    }
                    .font(DS.Font.caption)
                    .foregroundStyle(heroAccent)
                }
                .padding(.horizontal, DS.Space.l)
            }

            // 【2026-12-09 图底过渡带】hero 与章节列表之间原本是一条硬边：
            // hero 是「封面 blur(40) + scrim 0.35」的暖色，列表是 surfaceDim 实底，
            // 两者直接相接 —— 滚动时 hero 像一张贴纸贴在列表上，没有「沉下去」的层次。
            //
            // 这里加 32pt 三段渐变把两者接起来。32pt 的来历：
            // blur(40) 的高斯羽化半径约 = 40 × 0.5 = 20pt，1.6× 它 → 32pt，
            // 正好覆盖模糊的「尾巴」，肉眼看不到断面。
            //
            // 三段而不是两段：0 → 0.45 处只给 0.55 的不透明度（渐变前半段要慢，
            // 否则一上来就变实，反而更像硬边），0.45 → 1.0 再冲到全实。
            //
            // 不随滚动联动（阶段 A）：滚动联动要用 scrollTransition，
            // 对前庭敏感用户是负担，「减弱动态效果」下还得单独关掉 ——
            // 静态带已经把硬边消掉 90%，不值得为剩下 10% 加一层状态。
            LinearGradient(
                stops: [
                    .init(color: DS.Palette.surfaceDim.opacity(0), location: 0),
                    .init(color: DS.Palette.surfaceDim.opacity(0.55), location: 0.45),
                    .init(color: DS.Palette.surfaceDim, location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: DS.Space.xxl)       // 32pt
            .padding(.horizontal, -DS.Space.l) // 顶到屏幕两侧（抵消外层 padding）
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(DS.Font.subheadline)
                .monospacedDigit()   // 规范 2.4：播放量/集数是计数，位数变化不能横向抖
            Text(label).font(DS.Font.minimum).foregroundStyle(heroSecondary)
        }
    }

    /// 章节行。不可播的集：标题降为次要色 + 右侧锁图标 + 仍可点（点了看原因）。
    /// 不用 .disabled —— 禁用后用户点不动，也就永远不知道为什么会失败。
    private func episodeRow(_ ep: SharedBridge.EpisodeRow, row: Int) -> some View {
        // 不可播的集不标「播放中/上次播放到」，避免视觉状态误导
        let isCurrent = ep.playable && playingRow == row
        let isLast = ep.playable && !isCurrent && lastPlayedRow == row
        return HStack(spacing: 10) {
            // [真机] 固定 30pt 时 4 位数（2,632）被挤成两行（用户截图）。
            // 改成按内容宽度 + 单行 + 允许缩放，千集以上的书也不会折行。
            // 集号/时长/锁标原先是 .secondary；在实底上没问题，但「增强对比度」不会自动加浓。
            // 换成 onSurfaceVariant：默认观感与 .secondary 一致，增强对比度时升到 .label（见 DS.Palette）。
            Text("\(displayNumber(ep))")
                .font(DS.Font.caption.monospacedDigit()).foregroundStyle(heroSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 30, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(ep.title)
                    .lineLimit(2)
                    .foregroundStyle(!ep.playable ? heroSecondary
                        : (isCurrent || isLast ? Theme.accent : heroPrimary))
                if isCurrent {
                    Text("播放中")
                        .font(DS.Font.minimum)
                        .foregroundStyle(Theme.accent)
                } else if isLast {
                    Text("上次播放到")
                        .font(DS.Font.minimum)
                        .foregroundStyle(Theme.accent)
                }
            }
            Spacer()
            if ep.durationMs > 0 {
                Text(dur(ep.durationMs))
                    .font(DS.Font.caption)
                    .monospacedDigit()   // 规范 2.4：等宽数字，杜绝 10:00 ↔ 9:59 的宽度抖动
                    .foregroundStyle(heroSecondary)
            }
            if !ep.playable {
                // 用 lock 不用 crown：hint 不一定是会员问题，锁形不会误述原因
                Image(systemName: "lock.fill")
                    .font(DS.Font.minimum)
                    .foregroundStyle(heroSecondary)
                    .accessibilityLabel("本集暂时无法播放")
            }
        }
        // LG4：当前播放集 = 主色文字（上面）+ 左侧 2pt 主色竖线；行本身仍是 L0，不加玻璃
        .overlay(alignment: .leading) {
            if isCurrent {
                Capsule(style: .continuous)
                    .fill(DS.Palette.primary)
                    .frame(width: 2)
                    .padding(.vertical, DS.Space.xs)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }

    /// 一半以上章节不可播时的一条说明。用中性底不用告警红 —— 可播章节一切正常。
    @ViewBuilder private var episodeHealthBanner: some View {
        let bad = episodes.filter { !$0.playable }.count
        if bad > 0 && bad * 2 > episodes.count {
            Label("本专辑多数章节暂不可播，点章节可查看原因。",
                  systemImage: "info.circle")
                .font(DS.Font.caption)
                .foregroundStyle(heroSecondary)
                .padding(.vertical, DS.Space.gapBar)
                .listRowBackground(Color.clear)
        }
    }

    // MARK: - 下载（2026-12-03）

    /// 当前已知的档位表（取前 50 集拼接）。引擎没给档位表时返回空串 = 未知，
    /// 未知就**不禁用**任何档位：下载时会走取地址桥按默认档解析。
    private var qualityProbe: String {
        let list = allEpisodes.isEmpty ? episodes : allEpisodes
        return list.prefix(50).map { $0.qualityOptions }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func albumQualityAvailable(_ q: DownloadQuality) -> Bool {
        let probe = qualityProbe
        if probe.isEmpty { return true }
        return q.label(in: probe) != nil
    }

    @MainActor
    private func downloadAlbum(mode: DownloadMode, quality: DownloadQuality) {
        let list = allEpisodes.isEmpty ? episodes : allEpisodes
        let playable = list.filter { $0.playable && $0.trackId > 0 }
        guard !playable.isEmpty else {
            showToast("没有可下载的章节")
            return
        }
        let added = DownloadManager.shared.enqueue(book: shown, sourceId: sourceId,
                                                   episodes: list, quality: quality, mode: mode)
        showToast(added > 0 ? "已加入\(mode.shortTitle)下载：\(added) 集" : "这些章节已在下载队列里")
        // 下载是口味信号（离线带走 = 强兴趣）：立刻让情绪排序与「猜你喜欢」重算
        if added > 0 { TagStore.notifyTasteChanged() }
    }

    /// 长按菜单：排队。placeNext=true 插到「下一集」的位置，false 排到队尾。
    ///
    /// 只调 Player 的队列接口，不自己动播放器：队列按书身份定位、按 trackId 去重、
    /// 起播统一走 playEpisode（唯一入口，见 Player 里「关键风险」那段注释）。
    @MainActor
    private func addEpisodeToQueue(_ ep: SharedBridge.EpisodeRow, placeNext: Bool) {
        guard ep.trackId > 0 else {
            showToast("这一集没有曲目号，排不进队列")
            return
        }
        guard ep.playable else {
            // 不可播的集排进队列只会播到一半停住：当场说清楚，别让用户以为排上了
            showToast(ep.hint.isEmpty ? "这一集暂时无法播放，没有加入队列" : ep.hint)
            return
        }
        let ok = placeNext
            ? player.enqueueNext(ep, book: shown, sourceId: sourceId)
            : player.addToQueue(ep, book: shown, sourceId: sourceId)
        if !ok {
            showToast("这一集已经在队列里了")
            return
        }
        CrashLog.write("UI", "queue \(placeNext ? "next" : "append") track=\(ep.trackId) src=\(sourceId)")
        showToast(placeNext ? "下一集播放：\(ep.title)" : "已加入队列：\(ep.title)")
    }

    @MainActor
    private func downloadEpisode(_ ep: SharedBridge.EpisodeRow, mode: DownloadMode, quality: DownloadQuality) {
        guard ep.playable, ep.trackId > 0 else {
            showToast(ep.hint.isEmpty ? "这一集暂时无法下载" : ep.hint)
            return
        }
        let ok = DownloadManager.shared.enqueue(book: shown, sourceId: sourceId,
                                                episode: ep, quality: quality, mode: mode)
        showToast(ok ? "已加入\(mode.shortTitle)下载" : "这一集已在下载队列里")
        // 同上：下载是口味信号
        if ok { TagStore.notifyTasteChanged() }
    }

    /// 轻提示：自己 2 秒后消失，不用 alert（详情页已经有一个 alert 了）
    @MainActor
    private func showToast(_ text: String) {
        downloadToast = text
        // AlbumView 是 struct，不能 [weak self]；@State 的存储在副本间共享，写入依然会刷新界面
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if downloadToast == text { downloadToast = nil }
        }
    }

    // 【2026-11-29 复核修正】这几个函数都直接改 @State：必须钉在主线程。SwiftUI 的 View 不是 MainActor 隔离的，
    // async 方法会在后台执行器上跑，以前缓存命中 / 静默刷新这两条路径就是在后台线程上改状态。
    /// 自动连播/迷你条切歌时，把「播放中」高亮同步到 Player 当前集（review task-14）。
    @MainActor
    private func syncPlayingRow() {
        guard player.currentBookUrl == card.bookUrl, player.currentSourceId == sourceId,
              let tid = player.currentTrackId, tid > 0 else {
            playingRow = -1
            return
        }
        if let idx = episodes.firstIndex(where: { $0.trackId == tid }) {
            playingRow = idx
            lastPlayedRow = -1
            return
        }
        // 自动连播走到了还没加载的页：把那一页补出来（不滚动，别抢用户当前的位置）
        if let row = displayAll.firstIndex(where: { $0.trackId == tid }) {
            ensureLoaded(throughPage: row / max(1, pageSize) + 1)
            playingRow = episodes.firstIndex(where: { $0.trackId == tid }) ?? -1
        } else {
            playingRow = -1
        }
        lastPlayedRow = -1
    }

    // MARK: - 加载看门狗 / 装饰请求降级

    /// 首屏落地前不发装饰性请求（主播 uid / 主播其他作品）。
    /// 它们和 bookDetail 抢同一个源的限速桶，抢在前面只会让「节目列表」更晚出来。
    /// 最多等 15 秒（100ms × 150），超时就放弃这次装饰请求 —— 页面已经出内容了，不该再为它等。
    @MainActor
    private func waitUntilFirstScreen() async {
        var waited = 0
        while loading, waited < 150 {
            if Task.isCancelled { return }
            do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            waited += 1
        }
    }

    /// 【P0 2026-12-09】详情加载看门狗：**不等那个 await**，到点直接撤骨架 + 给可重试错误。
    ///
    /// 为什么必须有：load() 里的 defer { loading = false } 只在 await 真的返回时才跑。
    /// 桥接层的「超时」一旦失效（见 SharedBridge.withTimeoutOrNil 的注释），
    /// 这里就会变成一个永远转圈的骨架屏 —— 用户实测「2073/3061 集的书第一次进永远出不来」。
    /// 看门狗是独立 Task：await 卡多久它都照常到点执行。
    /// 到点还会 cancel 引擎令牌：CancelFlag 过桥后由 cancelWatched 中止在飞 HTTP，
    /// RequestThrottle 的 finally 随之释放限速名额，下一个人不用排在这条死请求后面。
    ///
    /// 12 秒比引擎自己那档首屏预算（SourceRegistry 的 15s）更短：让**界面**先认输。
    /// 代价是极慢的源会被判早一次，所以文案里直接给「重试」—— 重试走的是同一个入口，没有副作用。
    @MainActor
    private func armLoadWatchdog(_ flag: SharedBridge.CancelFlag, seconds: Int = 12) {
        loadWatchdog?.cancel()
        let album = card.albumId
        loadWatchdog = Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: UInt64(max(1, seconds)) * 1_000_000_000)
            } catch {
                return      // 被 cancel = 正常收尾（重试 / 离开页面），什么都不做
            }
            guard !Task.isCancelled, loading else { return }
            CrashLog.write("UI", "album watchdog fired album=\(album) sec=\(seconds) keepRequestAlive=1")
            loadTimedOut = true
            // 【2026-12-09 用户反馈「第一次加载不出来、第二次就好」的根因】
            // 以前这里调 flag.cancel() 真把引擎请求掐掉了 —— 于是：
            //   · 第一次进：请求本来 13~15 秒能回来（引擎首屏预算是 15s），却被 12 秒的看门狗杀掉；
            //   · 点重试：引擎那边上一次的桶位已经空出来，第二次往往就进了 12 秒内。
            // 用户看到的就是「第一次失败、第二次成功」，而且会误以为是网络问题。
            //
            // 现在改成：**看门狗只管界面**，不取消请求。
            // 请求继续跑，结果回来时如果页面还在，load() 的收尾会正常铺内容（loading 已置 false，
            // 走的是「迟到结果」分支）；用户此时看到的是错误页 + 一个还能点的重试。
            // 只有一种情况仍要取消：页面已经离开（onDisappear 里会 cancel）。
            loading = false        // 骨架立刻撤：绝不允许永久骨架
            loadingMore = false
            showSkeleton = false
            if errorText == nil || errorText == "正在加载章节" {
                // 文案不再说「源站慢或引擎在排队」这种让人以为要换网络的话，
                // 直接说明「还在后台继续试，等一会儿或点重试」。
                errorText = "章节还在加载（超过 \(seconds) 秒）。请求没有中断，可以再等一会儿，或点「重试」立即再取一次。"
            }
        }
    }

    @MainActor
    private func disarmLoadWatchdog() {
        loadWatchdog?.cancel()
        loadWatchdog = nil
    }

    @MainActor
    private func load() async {
        showSkeleton = false
        loadTimedOut = false
        // 重新加载（含重试）允许再定位一次上次播放；日常翻页/排序不会重置它
        didAutoScroll = false
        scrollTarget = nil
        jumpMessage = nil
        CrashLog.write("UI", "album load begin album=\(card.albumId) src=\(sourceId)")
        // 用户真打开书了：首页预取和收藏封面回填如果还在跑就都停 —— 它们和详情共用同源限速队列
        DetailCache.cancelPrefetch()
        FavCoverFix.cancelAll()
        let saved = LocalStore.progress(for: bookKey)

        // ===== ① 缓存命中：不走骨架，直接按缓存把页面铺好 =====
        // 目标是和「applyDetail 之后」一模一样的界面状态：头部、章节第一页、集数、简介。
        // 【2026-11-29 解码离开主线程】先 peek 内存层（零解码、不挂起）；未命中才 await 后台读盘 + 解码。
        // 不能写成 peek(...) ?? await loadOffMain(...)：?? 的右操作数是 autoclosure，里面不许 await。
        var cacheHit = DetailCache.peek(sourceId: sourceId, bookUrl: card.bookUrl)
        if cacheHit == nil {
            cacheHit = await DetailCache.loadOffMain(sourceId: sourceId, bookUrl: card.bookUrl)
            // 解码这几百毫秒里用户已经离开（.task 被取消）：别再发起一次没人取消的网络刷新。
            // 上面的 .task 守卫是 !loadedOnce || loading：这次没走完（loading 仍为 true），回来时会重跑
            if Task.isCancelled {
                return
            }
        }
        if let hit = cacheHit {
            CrashLog.write("UI", "album cache hit album=\(card.albumId) episodes=\(hit.entry.episodes.count) stale=\(DetailCache.isStale(hit.entry))")
            errorText = nil
            layOut(header: hit.entry.book, all: hit.rows, totalChapters: hit.entry.totalChapters, saved: saved)
            loading = false
            LocalStore.backfillFavorite(card: shown, sourceId: sourceId, replaceCover: true)
            // 过期才后台静默刷新：不闪回骨架、不清列表；失败就保留缓存内容
            if DetailCache.isStale(hit.entry) {
                await refreshFromNetwork(saved: saved)
            }
            return
        }

        // ===== ② 未命中：两段式网络流程（骨架只撑到首屏）=====
        await MainActor.run {
            loading = true
            errorText = nil
        }
        // 看门狗和 loading 一起收尾：正常返回就撤掉，别留一个已经过时的定时任务
        defer {
            loading = false
            disarmLoadWatchdog()
        }
        let flag = SharedBridge.CancelFlag()
        await MainActor.run { detailCancel = flag }
        // 12 秒看门狗盯的是**首屏**（加载头 + 第一页），不是整本翻完：
        // 首屏正常 1~3 秒，超过 12 秒就是源站慢/引擎排队，用户不该继续对着骨架。
        armLoadWatchdog(flag, seconds: 12)

        // 【2026-11-29 两段式重做】用户实测第一次进详情要 2–3 秒骨架：loadFullPages:true 得把整本翻完
        // （大书几十页 × 限速 1 秒/次）才肯回调。现在第一段只要「专辑信息 + 首屏 + 真实 trackCount」，
        // 到手就铺页面、撤骨架；第二段再补全量。和 11-28 撤回那版的区别：
        //   ① 集数用引擎给的真实 trackCount，不再从 67 跳成 20 再跳回来；
        //   ② 第二段只追加不重铺，用户滚到哪就是哪，已读页不清；
        //   ③ 第一段落地 loading 就变 false，骨架不再盖住已到的内容；
        //   ④ 首屏已经是整本的小书不打第二轮，和以前一样一次请求。
        guard let first = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl,
                                                        loadFullPages: false, cancel: flag) else {
            // 看门狗已经判过超时并给了可重试文案：这条晚到的失败不要再把它盖成泛化错误
            if loadTimedOut { return }
            let why = SharedBridge.lastDetailError ?? ""
            errorText = why.isEmpty ? "专辑加载失败（该源可能已下架或需要登录）" : why
            CrashLog.write("UI", "album load failed album=\(card.albumId) reason=\(errorText ?? "")")
            return
        }
        let header = SharedBridge.card(from: first.book)
        let firstRows = SharedBridge.rows(from: first)
        let total = Int(first.book.trackCount)
        if total > 0 && firstRows.count >= total {
            // 首屏就是整本：老路一条（铺页面 + 落盘），不用第二轮
            applyDetail(first, saved: saved)
            return
        }
        applyFirstScreen(header: header, rows: firstRows, total: total, saved: saved)
        await fillFullEpisodes(cancel: flag)
    }

    /// 网络详情落地：铺页面 + 写磁盘缓存（下次打开秒开）+ 回填收藏封面。
    @MainActor
    private func applyDetail(_ d: SharedBridge.Detail, saved: LocalStore.Progress?) {
        let header = SharedBridge.card(from: d.book)
        let all = SharedBridge.rows(from: d)
        let total = Int(d.book.trackCount)
        layOut(header: header, all: all, totalChapters: total, saved: saved)
        if episodes.isEmpty { errorText = "该专辑暂无曲目" }
        CrashLog.write("UI", "album load ok album=\(card.albumId) episodes=\(episodes.count) all=\(all.count)")
        DetailCache.saveInBackground(sourceId: sourceId, bookUrl: card.bookUrl,
                                     book: header, rows: all, totalChapters: total)
        LocalStore.backfillFavorite(card: header, sourceId: sourceId, replaceCover: true)
    }

    /// 第一段落地：按首屏铺页面（和 applyDetail 同一条 layOut），骨架撤掉、封面回填。
    /// 不写缓存：首屏不是整本，写进去就是「310 集只显示 1 集」那种残缺条目
    @MainActor
    private func applyFirstScreen(header: SharedBridge.BookCard, rows: [SharedBridge.EpisodeRow],
                                  total: Int, saved: LocalStore.Progress?) {
        layOut(header: header, all: rows, totalChapters: total, saved: saved)
        if rows.isEmpty {
            // 【S4】首屏空不一定是真的没章节：total > 0 说明还有全量页要补，
            // 这里不能误报「暂无曲目」，否则用户会以为专辑是空的。
            errorText = total > 0 ? "正在加载章节" : "该专辑暂无曲目"
        }
        loading = false
        CrashLog.write("UI", "album first screen ok album=\(card.albumId) episodes=\(rows.count) total=\(total)")
        LocalStore.backfillFavorite(card: header, sourceId: sourceId, replaceCover: true)
    }

    /// 第二段：补全量章节。成功 → 只追加不重铺；失败 / 取消 → 静默保留首屏，
    /// 页脚会如实给「只拿到 N 集，点这里重新加载」。和第一段共用一个 cancel，onDisappear 一起停
    @MainActor
    private func fillFullEpisodes(cancel flag: SharedBridge.CancelFlag) async {
        loadingMore = true
        defer { loadingMore = false }
        CrashLog.write("UI", "album fill begin album=\(card.albumId)")
        guard let d = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl,
                                                    loadFullPages: true, cancel: flag) else {
            CrashLog.write("UI", "album fill failed album=\(card.albumId) reason=\(SharedBridge.lastDetailError ?? "")")
            return
        }
        // 翻页这几秒里用户已经离开：别再动一个没人看的页面
        if Task.isCancelled {
            return
        }
        let header = SharedBridge.card(from: d.book)
        let all = SharedBridge.rows(from: d)
        let total = Int(d.book.trackCount)
        mergeFullList(header: header, all: all, total: total)
        DetailCache.saveInBackground(sourceId: sourceId, bookUrl: card.bookUrl,
                                     book: header, rows: all, totalChapters: total)
        LocalStore.backfillFavorite(card: header, sourceId: sourceId, replaceCover: true)
        CrashLog.write("UI", "album fill ok album=\(card.albumId) all=\(all.count) shown=\(episodes.count)")
    }

    /// 全量到了：只追加，不重铺。已读的页、pageCache、滚动位置全保留，页脚按新数据重算
    @MainActor
    private func mergeFullList(header: SharedBridge.BookCard, all: [SharedBridge.EpisodeRow], total: Int) {
        detail = header
        if header.title != card.title {
            resolvedCard = header
        }
        totalChapters = total
        if episodes.isEmpty {
            // 首屏一条都没有（第一段只拿到专辑信息）：全量到了直接铺第一页，不然列表空着连页脚都没有。
            // 全量也是空的就别重铺：applyFirstScreen 写的「该专辑暂无曲目」继续留着才对
            guard !all.isEmpty else {
                return
            }
            layOut(header: header, all: all, totalChapters: total, saved: LocalStore.progress(for: bookKey))
            // 【复核 P2】第一段空列表时 errorText 已经写成「该专辑暂无曲目」，补全成功有内容了得清掉，
            // 不然列表明明出来了、上面还挂着错误文案
            errorText = nil
            return
        }
        guard all.count >= allEpisodes.count else {
            // 全量没比首屏多（上游本来就这么少 / 翻页只拿到这些）：列表不动，页脚自己会说实话
            return
        }
        // B16：全量换了，先重建集号缓存再排序。
        rebuildNumberCache(all)
        let ordered = sortedAscending(all)
        let changed = all.count != allEpisodes.count
            || ordered.first?.trackId != orderedEpisodes.first?.trackId
        // allEpisodes 保持引擎原始顺序（发给 Player 的队列语义不变），显示层用 orderedEpisodes
        allEpisodes = all
        orderedEpisodes = ordered
        errorText = nil
        guard changed else { return }
        // 只重建显示层：锚定「正在播 / 上次播放」的行，别把用户甩回第一页
        rebuildDisplay(scrollToAnchor: false)
        autoScrollToLastPlayedIfNeeded()
        CrashLog.write("UI", "album merge full total=\(all.count) displayed=\(episodes.count)")
    }

    /// 「只拿到 N 集」的重试入口：整本重取一次。失败也静默（和过期静默刷新一个脾气），
    /// 页脚原样留着，用户还能再点
    @MainActor
    private func reloadFullList() async {
        // 【复核 P2】并发保护：第二段补全 / 上一次重试还在跑就直接返回。页脚这时显示「正在加载…」
        // 本来点不到按钮，但 Button 的闭包是 Task 异步起的，连点两下能进来两次；
        // 而 refreshFromNetwork 会换掉 detailCancel，撞上正在跑的第二段就没人取消它了
        if loadingMore {
            return
        }
        loadingMore = true
        await refreshFromNetwork(saved: LocalStore.progress(for: bookKey))
        loadingMore = false
    }

    /// 缓存命中后的后台静默刷新。三条铁律：不闪回骨架、不清空列表、失败不弹错误。
    ///   · 刷新成功且章节数没变 → 只更新头部（标题/封面/简介/播放量），列表一根手指都不动；
    ///   · 章节数变了 → 整表替换并重新铺第一页（和 applyDetail 同一条路）；
    ///   · 失败 → 什么都别动，缓存内容照常显示。
    /// 两种成功都会重写缓存：保存时间刷新，下次打开又是「新鲜」的。
    @MainActor
    private func refreshFromNetwork(saved: LocalStore.Progress?) async {
        CrashLog.write("UI", "album refresh begin album=\(card.albumId) src=\(sourceId)")
        let flag = SharedBridge.CancelFlag()
        await MainActor.run { detailCancel = flag }
        guard let d = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl,
                                                   loadFullPages: true, cancel: flag) else {
            CrashLog.write("UI", "album refresh failed album=\(card.albumId) reason=\(SharedBridge.lastDetailError ?? "")")
            return
        }
        let header = SharedBridge.card(from: d.book)
        let all = SharedBridge.rows(from: d)
        let total = Int(d.book.trackCount)
        DetailCache.saveInBackground(sourceId: sourceId, bookUrl: card.bookUrl,
                                     book: header, rows: all, totalChapters: total)
        LocalStore.backfillFavorite(card: header, sourceId: sourceId, replaceCover: true)
        if all.count == allEpisodes.count {
            // 章节数没变：只换头部，列表不动（用户可能已经滚到第 3 页，不能给他拽回顶部）
            detail = header
            if header.title != card.title {
                resolvedCard = header
            }
            totalChapters = total
            CrashLog.write("UI", "album refresh ok header-only album=\(card.albumId) count=\(all.count)")
            return
        }
        layOut(header: header, all: all, totalChapters: total, saved: saved)
        CrashLog.write("UI", "album refresh ok relaid album=\(card.albumId) count=\(all.count)")
    }

    /// 把一份详情铺到界面上（网络详情 / 磁盘缓存 / 静默刷新共用）。
    /// 铺完的状态 = 头部真信息 + 章节第一页 + 分页元信息 + 上次播放行号。
    @MainActor
    private func layOut(header: SharedBridge.BookCard, all: [SharedBridge.EpisodeRow],
                        totalChapters total: Int, saved: LocalStore.Progress?) {
        // 回填真实元信息（封面/简介/集数/播放量都在 header 里）
        if header.title != card.title {
            resolvedCard = header
        }
        detail = header
        // 原始顺序留一份给 Player（播放器队列语义不动）；显示层另存一份按真实集号升序（默认正序）
        allEpisodes = all
        // B16：先把全书集号算一遍写进缓存，后面排序 / 行渲染 / 分段标签都只查表。
        rebuildNumberCache(all)
        orderedEpisodes = sortedAscending(all)
        totalChapters = total
        // 每页 100/200/300：首屏只铺第一页，其余滚到边界或跳页再拉
        pageSize = chapterPageSize
        displayAll = ascending ? orderedEpisodes : descendingOrder(orderedEpisodes)
        pageCache = [:]
        episodes = []
        lastLoadedPage = 0
        ensureLoaded(throughPage: 1)
        // 上次播放到哪：进度优先，没有就用「最近播放」同书同源的记录
        lastPlayedTrackId = resumeTrackId(saved: saved)
        refreshHighlightRows()
        autoScrollToLastPlayedIfNeeded()
    }

    /// 页头 / 页脚写的「共 N 集」：上游给了就用上游的，没给（0）按已到手的全量算；
    /// 上游给的比实际还少时按实际，别写「共 310 集」下面却列着 311 行
    private var chaptersTotal: Int {
        max(totalChapters, allEpisodes.count)
    }

    /// 章节真齐了 = 已显示的行数 >= 总数。loadedAll 只说明本地 allEpisodes 翻完了：
    /// 首屏 20 条时它也是 true（20 <= pageSize 20），拿它当「已全部加载」就是在骗人
    private var chaptersComplete: Bool {
        episodes.count >= chaptersTotal
    }

    /// 章节列表底部状态：加载中 / 已全部加载 / 可上滑加载 / 只拿到一部分时的重试入口。
    /// 原来只有 loadingMore 一个分支，全部加载完什么都没有，用户不知道是不是卡住了。
    /// 【2026-11-29】「已全部加载」只看 chaptersComplete，不再看 loadedAll ——
    /// 「310 集只显示 1 集，底部却写已全部加载」那个 bug 的另一半就是这里
    @ViewBuilder
    /// 主播的其他作品卡片：封面 120 + 标题 2 行 + 播放量（A4）
    private func anchorWorkCard(_ card: SharedBridge.BookCard) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            CoverImage(card.coverUrl, cornerRadius: DS.Radius.m)
                .frame(width: 120, height: 120)
            Text(card.title)
                .font(DS.Font.caption)
                .foregroundStyle(DS.Palette.onSurface)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 120, alignment: .leading)
            Text(CountFmt.play(card.playCount))
                .font(DS.Font.minimum)
                .monospacedDigit()   // 规范 2.4：主播作品卡也是计数，横向不能抖
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(1)
        }
        .frame(width: 120, alignment: .leading)
    }

    @ViewBuilder
    private var chapterFooter: some View {
        if episodes.isEmpty {
            EmptyView()
        } else if loadingMore {
            HStack(spacing: 8) {
                Spacer()
                ProgressView().controlSize(.small)
                Text("正在加载…").font(DS.Font.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                Spacer()
            }
        } else if chaptersComplete {
            Text("已全部加载（共 \(chaptersTotal) 集）")
                .font(DS.Font.minimum)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DS.Space.s)
        } else if episodes.count < displayAll.count {
            // 本地还有没显示的页：正常翻页
            Button {
                loadNextPageIfNeeded()
            } label: {
                // 「还有 N 集」按本地剩余页算：这个按钮只拉本地 displayAll 里没显示的页，
                // 用上游 chaptersTotal 会把「本地已翻完、还差上游」的数量也算进来（如 1190-800=390，实际只剩 0 页）。
                Text("加载更多（还有 \(max(0, displayAll.count - episodes.count)) 集）")
                    .font(DS.Font.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.gapBar)
        } else {
            // 本地全量用完了，上游却说还有：给个诚实的重试入口，而不是假装全加载了
            Button {
                Task { await reloadFullList() }
            } label: {
                Text("只拿到 \(episodes.count) 集，点这里重新加载")
                    .font(DS.Font.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, DS.Space.gapBar)
        }
    }

    /// 滚动触底时加载下一页。已经在拉 / 已全加载 / 还没有首屏数据 → 直接返回
    private func loadNextPageIfNeeded() {
        guard !loadingMore, !loadedAll, !episodes.isEmpty else { return }
        // 显示顺序用 displayAll（排序方向），不是 Player 那份原始顺序
        let all = displayAll
        guard !all.isEmpty else { return }
        let next = lastLoadedPage + 1
        guard let slice = ChapterPager.page(all, number: next, pageSize: pageSize) else {
            loadedAll = true
            return
        }

        loadingMore = true
        pageCache[next] = slice
        lastLoadedPage = next
        episodes.append(contentsOf: slice)
        ChapterPager.recordPage(next, episodes: slice, albumKey: bookKey.id,
                                total: all.count, pageSize: pageSize)
        if episodes.count >= all.count { loadedAll = true }
        loadingMore = false
        refreshHighlightRows()
    }

    private func dur(_ ms: Int64) -> String {
        let s = ms / 1000
        if s >= 3600 { return String(format: "%d:%02d:%02d", s/3600, (s%3600)/60, s%60) }
        return String(format: "%d:%02d", s/60, s%60)
    }
}

/// 【规范 1.2】卡片 → 详情面板的转场壳。
///
/// 为什么不用 `matchedGeometryEffect`：
/// 网格卡片在**上一个导航栈页面**里，详情是 push 出来的新 host —— 两者不在同一视图树，
/// matchedGeometry 的坐标空间对不上，硬写只会得到「不动」或「从屏幕左上角飞过来」。
/// iOS 18 起系统给了对应机制：源视图 `.matchedTransitionSource(id:in:)` + 目标视图
/// `.navigationTransition(.zoom(sourceID:in:))`，它才是「从原坑位 1:1 展开、下拉缩回原位」。
/// 部署目标是 17.0，所以这里必须 `#available` 分支；17 上恒等返回，行为与改动前一致。
private struct CardZoomTransition: ViewModifier {
    let transition: AlbumView.CardTransition?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let t = transition {
            content.navigationTransition(.zoom(sourceID: t.id, in: t.namespace))
        } else {
            content
        }
    }
}
