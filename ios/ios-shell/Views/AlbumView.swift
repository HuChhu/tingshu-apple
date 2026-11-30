import SwiftUI

/// 专辑页：曲目列表，点集数播放。右上角收藏。
struct AlbumView: View {
    let card: SharedBridge.BookCard
    /// 该书所属源：选集播放和取曲目都按它走；默认喜马拉雅登录版（书架搜索流）
    var sourceId: String = "ximalaya"

    @State private var episodes: [SharedBridge.EpisodeRow] = []
    @State private var loading = true
    @State private var errorText: String?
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
    /// 详情返回的专辑元信息（封面大图/简介/集数/播放量）
    @State private var detail: SharedBridge.BookCard?
    /// 分页用的全量集行（只在内存里存在一次，UI 只消费已加载的切片）。
    /// 注意：不能存 BookDetail——那是 KMP 类型，Views 层禁止 import shared。
    @State private var allEpisodes: [SharedBridge.EpisodeRow] = []
    @State private var introExpanded = false
    /// 点了不可播章节时弹出的原因（VIP/付费/已失效…）。
    /// 用 alert 而不是 toast：这类原因用户需要读完，1.4 秒的提示留不住。
    @State private var episodeNotice: EpisodeNotice?
    /// 当前详情加载的取消令牌。用户返回上一页时置为已取消 ——
    /// 否则 Kotlin 侧那个翻页协程会继续跑完 40 页，占着全局 1 秒/次的限速队列，
    /// 导致「返回后点别的书/点播放取地址都要排队」这种无法归因的变慢。
    @State private var detailCancel: SharedBridge.CancelFlag?

    private struct EpisodeNotice: Identifiable {
        let id: Int
        let message: String
    }

    /// 跨源唯一键（收藏/进度/分页都用它）
    private var bookKey: BookKey {
        BookKey(sourceId: sourceId, albumId: card.albumId, bookUrl: card.bookUrl)
    }

    /// 展示用：优先用详情里的真实信息，其次累计卡，最后回退占位卡
    private var shown: SharedBridge.BookCard { detail ?? resolvedCard ?? card }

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
                    Section {
                        ForEach(0..<6, id: \.self) { _ in
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
                                    .frame(width: 26, height: 12)
                                RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12))
                                    .frame(height: 12)
                            }
                            .redacted(reason: .placeholder)
                        }
                    } header: {
                        HStack {
                            Text("节目列表")
                            Spacer()
                            ProgressView().controlSize(.mini)
                        }
                    }
                }
                .listStyle(.plain)
            } else if let errorText {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text(errorText).font(.footnote).multilineTextAlignment(.center)
                    if !SharedBridge.loggedIn {
                        Text("未登录时喜马拉雅专辑接口返回 status=76，先去「设置」登录")
                            .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    if sourceId != "ximalaya-open" && card.bookUrl.contains("/album/") {
                        Text("已自动试过免登录通道，还是取不到。可以在海外/风控环境下换「免登录」源再点一次。")
                            .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Button {
                        Task { await load() }
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(loading)
                }.padding()
            } else {
                List {
                    // ===== 专辑信息区 =====
                    Section {
                        albumHeader
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }

                    // ===== 章节列表 =====
                    Section {
                        if episodes.isEmpty {
                            Text("该专辑暂无曲目").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            // 多数章节不可播时先说一句，省得用户一集一集点着失望。
                            // 按已加载的 episodes 统计，不按 totalChapters（分页没加载完会误判）。
                            episodeHealthBanner
                            // id 用 offset 不用 element.url：不可播章节的 url 是空串，
                            // 多集会同时得到 id == ""，SwiftUI 会报重复 id 并串行/丢行。
                            // 分页是 append 追加，已有行的 offset 恒定，够用。
                            // 【2026-11-25】以前是 ForEach(Array(episodes.enumerated()), id: \.offset)。
                            // 播放中 position 每秒刷新会驱动 body 重算，而 Array(enumerated()) 每次都要
                            // 重新分配一整个 (offset, element) 元组数组 —— 800 集就是每秒 800 次分配。
                            // 改成按 indices 遍历：List 本身惰性，只对可见行求值，不再整表构造。
                            ForEach(episodes.indices, id: \.self) { idx in
                                let ep = episodes[idx]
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
                                    // 必须传全书，不能传当前分页：分页只加载到 firstPageSize 条，
                                    // 传 episodes 时自动连播走到第一页末尾就停，「下一章」也没数据。
                                    // allEpisodes 是 load() 时一次性拿到的全书列表（4800 集也只是数组，不渲染）。
                                    Player.shared.playEpisode(ep, book: shown, sourceId: sourceId, episodes: allEpisodes)
                                } label: {
                                    episodeRow(ep, row: idx)
                                }
                                .buttonStyle(.plain)
                                // 滚到倒数第 5 条就预取下一页
                                .onAppear {
                                    if idx >= episodes.count - 5 { loadNextPageIfNeeded() }
                                }
                            }

                            chapterFooter
                        }
                    } header: {
                        HStack {
                            Text("节目列表")
                            Spacer()
                            // 分页后 episodes.count 只是「已加载」数，总数要用 trackCount。
                            // 2026-11-25：只写「已加载 20 / 共 67 集」还是容易被一眼读成「只有 20 集」，
                            // 改成先把总数摆在前面，让「67」成为第一眼信息。
                            if totalChapters > episodes.count {
                                Text("共 \(totalChapters) 集 · 已显示 \(episodes.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            } else if !episodes.isEmpty {
                                Text("共 \(episodes.count) 集")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    // ===== 底部留白：别让迷你播放条压住「加载更多」=====
                    // 【2026-11-29 图3/图4】迷你条挂在 TabView 的 safeAreaInset / tabViewBottomAccessory 上，
                    // List 滚到底时最后一行「加载更多（还有 N 集）」还是被它盖住点不到。
                    // 按迷你条实际占位补一块透明行：条高 56 + 条下 gap 6 + 底线 16 + 12 呼吸 = 90。
                    // 不用 contentMargins：List(.plain) 在 iOS 26 的配件模式下不吃它，透明行最稳。
                    Section {
                        Color.clear
                            .frame(height: Layout.miniBarHeight + Layout.miniBarGap + Layout.dockBaseline + 12)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(shown.title)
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
                    favorited = LocalStore.toggleFavorite(
                        bookUrl: favCard.bookUrl,
                        title: favCard.title.isEmpty ? real.title : favCard.title,
                        author: favCard.author.isEmpty ? real.author : favCard.author,
                        coverUrl: favCard.coverUrl.isEmpty ? real.coverUrl : favCard.coverUrl,
                        albumId: favCard.albumId,
                        sourceId: sourceId)
                } label: {
                    Image(systemName: favorited ? "heart.fill" : "heart")
                        // 收藏态用主色：Color.pink 在深色模式下与背景对比不足
                        .foregroundStyle(favorited ? Theme.accent : Color.secondary)
                }
                // 详情没回来之前不收藏（那时连书名都可能是占位的）
                .disabled(loading)
            }
        }
        // 绑定 bookKey：父视图重建（比如迷你播放条刷新）不会重跑 load()，
        // 否则会把 episodes 重置回 loading 态，看起来像「闪退 / 闪一下回加载」
        // 不可播章节的原因弹窗。挂在 body 最外层，切换章节/页面都不会丢。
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
        .task(id: bookKey.id) {
            // loading 还是 true 说明上一次没走完（解码 / 请求途中被切页签取消），这次要重跑，
            // 否则被挡在门口、骨架永远停住
            guard !loadedOnce || loading else { return }
            loadedOnce = true
            await load()
        }
        .onAppear {
            CrashLog.write("UI", "album appear album=\(card.albumId) src=\(sourceId)")
            favorited = LocalStore.isFavorite(sourceId: sourceId, albumId: card.albumId, bookUrl: card.bookUrl)
        }
        .onDisappear {
            CrashLog.write("UI", "album disappear album=\(card.albumId) src=\(sourceId)")
            // 返回/换书：让 Kotlin 侧那个翻页协程立刻停，别继续占着限速队列。
            detailCancel?.cancel()
            detailCancel = nil
        }
    }

    // MARK: - 专辑信息区

    private var albumHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 封面 + 标题 + 主播
            HStack(alignment: .top, spacing: 14) {
                // 统一封面组件（内存缓存 + 在途去重 + 失败不重打），自带圆角；调用方只给尺寸
                CoverImage(shown.coverUrl)
                    .frame(width: Layout.thumbHeader, height: Layout.thumbHeader)

                VStack(alignment: .leading, spacing: 6) {
                    Text(shown.title)
                        .font(.headline)
                        .lineLimit(3)
                    if !shown.author.isEmpty {
                        Label(shown.author, systemImage: "person.crop.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if !shown.narrator.isEmpty, shown.narrator != shown.author {
                        Label("演播 " + shown.narrator, systemImage: "mic")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if !shown.categories.isEmpty {
                        Text(shown.categories)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if !shown.latestChapter.isEmpty {
                        Text("最新：" + shown.latestChapter)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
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
                            stat(playText(shown.playCount), "播放")
                        }
                        if shown.isFinished == true {
                            Text("已完结").font(.caption2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                // 用语义色：深色模式下 green 会自动提亮，写死 Color.green 在深色里发灰
                                .background(Capsule().fill(Color.green.opacity(0.15)))
                                .foregroundStyle(Color.green)
                        }
                        if shown.paymentType == "vip" {
                            Text("VIP").font(.caption2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.orange.opacity(0.15)))
                                .foregroundStyle(Color.orange)
                        } else if shown.paymentType == "free" {
                            Text("免费").font(.caption2)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            // 简介
            if !shown.intro.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("简介")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(shown.intro)
                        .font(.footnote)
                        .lineLimit(introExpanded ? nil : 3)
                        .foregroundStyle(.primary.opacity(0.85))
                    Button(introExpanded ? "收起" : "更多") {
                        withAnimation { introExpanded.toggle() }
                    }
                    .font(.caption)
                }
                .padding(.horizontal, 16)
            }

            Divider().padding(.horizontal, 16)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.subheadline).fontWeight(.semibold)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// 章节行。不可播的集：标题降为次要色 + 右侧锁图标 + 仍可点（点了看原因）。
    /// 不用 .disabled —— 禁用后用户点不动，也就永远不知道为什么会失败。
    private func episodeRow(_ ep: SharedBridge.EpisodeRow, row: Int) -> some View {
        // 不可播的集不标「播放中/上次播放到」，避免视觉状态误导
        let isCurrent = ep.playable && playingRow == row
        let isLast = ep.playable && !isCurrent && lastPlayedRow == row
        return HStack(spacing: 10) {
            Text("\(ep.index)")
                .font(.caption).foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(ep.title)
                    .lineLimit(2)
                    .foregroundStyle(!ep.playable ? Color.secondary
                        : (isCurrent || isLast ? Theme.accent : Color.primary))
                if isCurrent {
                    Text("播放中")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                } else if isLast {
                    Text("上次播放到")
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                }
            }
            Spacer()
            if ep.durationMs > 0 {
                Text(dur(ep.durationMs)).font(.caption).foregroundStyle(.secondary)
            }
            if !ep.playable {
                // 用 lock 不用 crown：hint 不一定是会员问题，锁形不会误述原因
                Image(systemName: "lock.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("本集暂时无法播放")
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
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
                .listRowBackground(Color.secondary.opacity(0.08))
        }
    }

    private func playText(_ n: Int64) -> String {
        if n >= 100_000_000 { return String(format: "%.1f亿", Double(n) / 100_000_000) }
        if n >= 10_000 { return String(format: "%.1f万", Double(n) / 10_000) }
        return "\(n)"
    }

    // 【2026-11-29 复核修正】这几个函数都直接改 @State：必须钉在主线程。SwiftUI 的 View 不是 MainActor 隔离的，
    // async 方法会在后台执行器上跑，以前缓存命中 / 静默刷新这两条路径就是在后台线程上改状态。
    @MainActor
    private func load() async {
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
            LocalStore.backfillFavorite(card: shown, sourceId: sourceId)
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
        defer { loading = false }
        let flag = SharedBridge.CancelFlag()
        await MainActor.run { detailCancel = flag }

        // 【2026-11-29 两段式重做】用户实测第一次进详情要 2–3 秒骨架：loadFullPages:true 得把整本翻完
        // （大书几十页 × 限速 1 秒/次）才肯回调。现在第一段只要「专辑信息 + 首屏 + 真实 trackCount」，
        // 到手就铺页面、撤骨架；第二段再补全量。和 11-28 撤回那版的区别：
        //   ① 集数用引擎给的真实 trackCount，不再从 67 跳成 20 再跳回来；
        //   ② 第二段只追加不重铺，用户滚到哪就是哪，已读页不清；
        //   ③ 第一段落地 loading 就变 false，骨架不再盖住已到的内容；
        //   ④ 首屏已经是整本的小书不打第二轮，和以前一样一次请求。
        guard let first = await SharedBridge.bookDetail(sourceId: sourceId, bookUrl: card.bookUrl,
                                                        loadFullPages: false, cancel: flag) else {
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
        LocalStore.backfillFavorite(card: header, sourceId: sourceId)
    }

    /// 第一段落地：按首屏铺页面（和 applyDetail 同一条 layOut），骨架撤掉、封面回填。
    /// 不写缓存：首屏不是整本，写进去就是「310 集只显示 1 集」那种残缺条目
    @MainActor
    private func applyFirstScreen(header: SharedBridge.BookCard, rows: [SharedBridge.EpisodeRow],
                                  total: Int, saved: LocalStore.Progress?) {
        layOut(header: header, all: rows, totalChapters: total, saved: saved)
        if rows.isEmpty {
            errorText = "该专辑暂无曲目"
        }
        loading = false
        CrashLog.write("UI", "album first screen ok album=\(card.albumId) episodes=\(rows.count) total=\(total)")
        LocalStore.backfillFavorite(card: header, sourceId: sourceId)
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
        LocalStore.backfillFavorite(card: header, sourceId: sourceId)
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
        guard all.count > allEpisodes.count else {
            // 全量没比首屏多（上游本来就这么少 / 翻页只拿到这些）：列表不动，页脚自己会说实话
            return
        }
        allEpisodes = all
        loadedAll = episodes.count >= all.count
        errorText = nil
        // pageSize 故意不重算：首屏是按首屏行数切的页（firstPageSize 对 ≤200 返回总数），页边界一变，
        // 已读页和未读页就错位/重复。后面的页沿用同一个 pageSize 续着切；分页元信息的总数更新成全量
        ChapterPager.recordPage(1, episodes: pageCache[1] ?? [], albumKey: bookKey.id,
                                total: all.count, pageSize: pageSize)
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
        LocalStore.backfillFavorite(card: header, sourceId: sourceId)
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
        // 分页：只保留首页，其余页滚动到边界再拉（4820 集不再一次性进内存）
        allEpisodes = all
        // 分页大小：不能超过总集数，也不能为 0（空专辑 prefix(0) 会让列表空指针）
        let baseSize = ChapterPageMeta(albumKey: bookKey.id).pageSize
        pageSize = ChapterPager.firstPageSize(totalCount: all.count, requested: baseSize)
        totalChapters = total
        pageCache = [1: ChapterPager.firstPage(all, requested: baseSize)]
        lastLoadedPage = 1
        loadedAll = all.count <= pageSize
        ChapterPager.recordPage(1, episodes: pageCache[1] ?? [], albumKey: bookKey.id,
                                total: all.count, pageSize: pageSize)
        episodes = pageCache[1] ?? []
        // 进度只存了 trackId，按它在列表里定位行号；trackId<=0 一律不标
        if let saved = saved, saved.trackId > 0 {
            lastPlayedTrackId = saved.trackId
            lastPlayedRow = episodes.firstIndex(where: { $0.trackId == saved.trackId }) ?? -1
        }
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
    private var chapterFooter: some View {
        if episodes.isEmpty {
            EmptyView()
        } else if loadingMore {
            HStack(spacing: 8) {
                Spacer()
                ProgressView().controlSize(.small)
                Text("正在加载…").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        } else if chaptersComplete {
            Text("已全部加载（共 \(chaptersTotal) 集）")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        } else if episodes.count < allEpisodes.count {
            // 本地还有没显示的页：正常翻页
            Button {
                loadNextPageIfNeeded()
            } label: {
                Text("加载更多（还有 \(max(0, chaptersTotal - episodes.count)) 集）")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        } else {
            // 本地全量用完了，上游却说还有：给个诚实的重试入口，而不是假装全加载了
            Button {
                Task { await reloadFullList() }
            } label: {
                Text("只拿到 \(episodes.count) 集，点这里重新加载")
                    .font(.caption)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    /// 滚动触底时加载下一页。已经在拉 / 已全加载 / 还没有首屏数据 → 直接返回
    private func loadNextPageIfNeeded() {
        guard !loadingMore, !loadedAll, !episodes.isEmpty else { return }
        let all = allEpisodes
        guard !all.isEmpty else { return }
        let next = lastLoadedPage + 1
        let start = (next - 1) * pageSize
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
        if start + pageSize >= all.count { loadedAll = true }
        loadingMore = false
    }

    private func dur(_ ms: Int64) -> String {
        let s = ms / 1000
        if s >= 3600 { return String(format: "%d:%02d:%02d", s/3600, (s%3600)/60, s%60) }
        return String(format: "%d:%02d", s/60, s%60)
    }
}
