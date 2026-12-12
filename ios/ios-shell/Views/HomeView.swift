import SwiftUI

/// 发现：摸鱼式推荐（2026-11-29 重做）。
///
/// 结构：继续收听 → 情绪书单（按口味排，最多 2 块）→ 猜你喜欢 → 总榜 → 新书 → 口味分区。
/// 每块是白色圆角容器内 3 列 × 2 行、最多 6 张卡。
/// 旧 `FeedModel` 已于 2026-12-11 整段删除；`DiscoverFeed.swift` 里现在只剩 `DiscoverFallback`
/// （主页源不是喜马拉雅时的兜底流）与 `CountFmt`。
struct HomeView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var recent: [LocalStore.Recent] = []
    @StateObject private var model = HomeSectionsModel()
    /// 点「继续收听」卡 → 推专辑详情。
    /// 用 isPresented 而不是 item: BookCard —— BookCard 不是 Hashable，
    /// navigationDestination(item:) 要求 Identifiable & Hashable，编译不过。
    @State private var showAlbum = false
    @State private var pushAlbum: SharedBridge.BookCard?
    @State private var pushSourceId: String = ""
    /// 推荐偏好设置页
    @State private var showPrefs = false
    /// 「不感兴趣」变更计数：只用来让本视图 body 重跑（情绪区重排 + 过滤）。
    /// 刻意不参与任何视图身份（不给 ForEach / 子树加 .id）—— 参与了就会把 MoodSection 里
    /// 「本地已隐藏」的 @State 一起重置，撤销后卡片反而回不来。
    @State private var dislikeRevision = 0
    /// 标签库后台解码完成（`TagStore.preload()` → `tagStoreReady`）：只用来让本视图 body 重跑一次，
    /// 让情绪区在标签库就绪后出现。同样不参与任何视图身份。
    @State private var tagStoreReadyRevision = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    // 继续收听（没有播放记录时整块不出现）：最多 3 本，同一本书只留最新一条
                    let continueItems = continueRecents
                    if !continueItems.isEmpty {
                        continueSection(continueItems)
                    }

                    // 【B1】情绪顺序 + 每块的书：body 每次求值只算这一遍，
                    // 情绪区渲染和下面分区的跨块去重共用同一份（以前要扫 4 遍标签库）。
                    let moodBlocks = moodBlocks()

                    // 【真机反馈 2026-12-12】去掉「高音质书单」入口：
                    // 一是它把首屏挤得很长，二是无损扫描本身不全（很多有损/无损书没扫到），
                    // 单独做一个书单反而误导。专辑页也不再标「无损」。

                    // 情绪书单：云端 Qwen 打的标签（爽/暖/悬/静），每条带一句话推荐语
                    // 【O1 2026-12-11】固定 4 块 → 按本地口味（收藏 + 进度）排、只留 2 块。
                    // 没有任何信号时 rankedMoods 原样返回 moods，与改造前完全一致。
                    // 【O3 2026-12-11】被长按「不感兴趣」的书由 TagStore.books 过滤掉。
                    // 【B1】标签库后台解码完成前 `isAvailable` 是 false：这里先不画，收到 tagStoreReady 后重跑。
                    if TagStore.isAvailable {
                        ForEach(moodBlocks) { block in
                            if !block.books.isEmpty {
                                MoodSection(mood: block.mood, books: block.books)
                            }
                        }
                    }

                    if model.refreshFailed {
                        refreshBanner
                    }

                    if model.noSources {
                        // 源全关：先说清楚「不是没推荐，是源关了」，再给直达入口
                        noSourcesState
                            .transition(DSCrossfade.content)
                    } else if model.sections.isEmpty {
                        if model.loading {
                            skeleton
                                // 【规则 1】首屏骨架 ↔ 真内容：transition 挂在这一层。
                                // 光在 model 写入处包 withAnimation 不会产生进出场 ——
                                // 视图没有身份变化就没有 insert/remove 相位可动画（见 N-04）。
                                .transition(DSCrossfade.skeleton)
                        } else if let err = model.errorText {
                            unit(title: "没能加载推荐", detail: err, showRetry: true)
                                .transition(DSCrossfade.content)
                        } else {
                            unit(title: "暂时没有推荐", detail: "下拉刷新，或点右上角「换一批」", showRetry: true)
                                .transition(DSCrossfade.content)
                        }
                    } else {
                        // Group 只做转场载体，不参与布局：ForEach 仍然按 LazyVStack 的间距排
                        Group {
                            ForEach(indexedSections(moodBlocks: moodBlocks)) { row in
                                sectionView(row.section)
                                    // Scroll Reveal：下标只用来错峰（见 DSRevealModifier），
                                    // 不改变身份 —— 换身份仍然只由下面的 .id(model.batch) 决定。
                                    .dsReveal(index: row.index, key: row.id)
                            }
                        }
                        // 换批 = 换身份：id 跟着 model.batch 走，新旧两批才不会「原地换字」。
                        // 首屏（batch 仍为 0）不会触发重建，只有真正换了内容的批次才 +1。
                        .id(model.batch)
                        .transition(DSCrossfade.content)

                        // 【包 F】还没落地、屏幕上也没有旧内容的块：骨架占位补齐，
                        // 首次安装首屏不再「只剩一块 + 大片空白」；落地后占位按 DSCrossfade 淡出。
                        ForEach(model.placeholderSlots, id: \.self) { _ in
                            sectionSkeleton
                                .dsSkeletonPulse()
                                .transition(DSCrossfade.skeleton)
                        }

                        // 【包 F】最终没加载出来的块：按固定展示顺序给一行「点一下重试」。
                        // 自动重试跑完才出现，所以不会出现「闪一行失败又自己好了」。
                        ForEach(model.failedSlots, id: \.self) { slot in
                            failedSlotRow(slot)
                                .transition(DSCrossfade.content)
                        }
                    }

                    // 【2026-12-06 F1】底部留白不再手写：BottomDock 已在 safeAreaInset 里
                    // 为迷你条预留了「条高 + 间隙」（BottomDock.swift 的 Color.clear），
                    // root 的 safeAreaInset 又把内容整体抬高。这里再补 90pt 就是双倍空白（≈178pt）。
                }
                .padding(.top, DS.Space.s)
                // 【规则 1 驱动】分支切换的事务由这里给：value 变一次 = 一次内容替换。
                // 曲线走 DSCrossfade.driver（DS.Motion.smooth，减弱动态效果时自动降级 150ms）。
                // 两条各管一类：loading 管骨架↔内容，batch 管「换一批」的内容→内容。
                // 必须挂在 LazyVStack（不随 .id 重建）上 —— 挂进 Group 里会被 .id 一起换掉。
                .animation(DSCrossfade.driver, value: model.loading)
                .animation(DSCrossfade.driver, value: model.batch)
            }
            // 【FK】页面级底部占位：挂在 ScrollView 上（Tab 根是 NavigationStack，挂外面不保证传播进来）
            .modifier(MiniBarSpacerModifier())
            .navigationTitle("发现")
            // Y2：Tab 根不透明底（右滑返回途中不能露壁纸）
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // 【2026-12-09 用户要求】全网搜索统一收到首页右上角。
                    // 【task-21】搜索统一在书架（多源并发聚合）：放大镜切到书架页签并让书架进搜索态，
                    // 分类页不再有搜索框。
                    Button {
                        // 书架页签可能还没挂载（TabView 懒加载）：先记待办，切过去后 onAppear 消费
                        ShelfSearchInbox.pendingOpen = true
                        TabRouter.switchTo(2)
                        NotificationCenter.default.post(name: .openGlobalSearch, object: nil)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索")
                    Button {
                        showPrefs = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .accessibilityLabel("推荐偏好")
                    Button {
                        Task { await model.reload() }
                    } label: {
                        Image(systemName: "arrow.2.squarepath")
                    }
                    .disabled(model.loading)
                    .accessibilityLabel("换一批")
                }
            }
            .navigationDestination(isPresented: $showAlbum) {
                if let card = pushAlbum {
                    AlbumView(card: card, sourceId: pushSourceId)
                }
            }
            .refreshable { await model.reload() }
            .sheet(isPresented: $showPrefs) {
                RecommendPrefsView()
            }
            .task {
                // 【B1】标签库 873KB 放后台解码（TagStore.preload，幂等）：别占冷启动主线程。
                // 就绪后发 tagStoreReady → 下面的 onReceive 让 body 重跑，情绪区这时才出现。
                TagStore.preload()
                // 【2026-12-01 首屏提速】先让首页分区独占同源限速队列：
                // 详情预取要 loadFullPages 翻完整本（单笔最重的请求），以前和 4 个分区一起起，
                // 等于把首屏顶到它后面。现在分区先跑完（有快照时首屏立刻有内容），再后台预热。
                await model.start()
                guard !Task.isCancelled else { return }
                Task.detached(priority: .utility) {
                    await DetailCache.prefetchRecent()
                }
                // 封面回填同理：它也按源串行打详情接口。晚一步起不影响「继续收听」已经显示的海报，
                // 但早一步起会和总榜/新书抢同一个 1 次/秒的闸门。
                FavCoverFix.startIfNeeded()
            }
            .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
                // 只有主页源真的换了才重算；勾选搜索源不刷首页
                Task { await model.reloadIfHomeChanged() }
            }
            .onReceive(NotificationCenter.default.publisher(for: RecommendPrefs.changed)) { _ in
                Task { await model.reload() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .favCoversUpdated)) { _ in
                // 收藏/最近的回填补上封面后，「继续收听」的大卡也要立刻换图
                recent = LocalStore.loadRecent()
            }
            .onReceive(NotificationCenter.default.publisher(for: .tagStoreReady)) { _ in
                // 标签库后台解码完成：重跑 body，让情绪区出现 / 按真实标签库重排。
                // （TagStore 在发通知前已把 60 秒排序缓存置空。）
                tagStoreReadyRevision &+= 1
            }
            .onReceive(NotificationCenter.default.publisher(for: .tagTasteChanged)) { _ in
                // 收藏 / 下载 / 书签 / 队列 / 备份恢复改了口味信号：重跑 body，重算情绪排序与猜你喜欢。
                // 这条与「不感兴趣」分开：MoodSection 的本地隐藏集合不受影响。
                dislikeRevision &+= 1
                Task { await model.refreshLocalGuess() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .tagDislikesChanged)) { _ in
                // 「不感兴趣」落盘 / 撤销了：重跑 body，让情绪区按新集合过滤并重排。
                // 排序缓存本身已在 TagStore 写入时置空，这里只负责告诉 SwiftUI 「该重算了」。
                dislikeRevision &+= 1
                // 【P1-9】「猜你喜欢」也要跟着重算：只重算本地那一块，不发请求、不整页 reload。
                Task { await model.refreshLocalGuess() }
            }
            .onAppear {
                CrashLog.write("UI", "home appear")
                recent = LocalStore.loadRecent()
            }
            .onDisappear { CrashLog.write("UI", "home disappear") }
            // 【O3 2026-12-11】「不感兴趣」的 5 秒撤销条。首页是 Tab 根，没有别的页面替它挂，
            // 不挂的话撤销入口根本不存在（Commit 到了也看不见）。挂法与书签 / 关注 / 下载页一致。
            .undoBar(owner: "home")
        }
    }

    // MARK: - 分区

    /// 情绪区要画的块：情绪顺序（最多 2 块）+ 每块的书。**body 每次求值只算这一遍** ——
    /// 画情绪区与 `displaySections(moodBlocks:)` 的去重起始集合共用这一份结果
    /// （以前画情绪区、`moodBookKeys()`、`displaySections` 各扫一遍：每遍读一次 dislike key + 过滤 2089 本 + 排序）。
    ///
    /// 读一次 `dislikeRevision` / `tagStoreReadyRevision`：它们变了 → 本视图 body 重跑 → 这里被重新调用。
    /// 60 秒排序缓存**不**靠这个参数绕过，而是由 `TagStore.dislike / undislike` 写入时直接置空：
    /// 后者只在用户真的否定 / 撤销那一下发生，不会像 force 参数那样把滚动、换批引起的每次
    /// 求值都变成「重读收藏 + 进度两份存档」（那正是当初加 60 秒缓存的原因）。
    private func moodBlocks() -> [MoodBlock] {
        _ = dislikeRevision
        _ = tagStoreReadyRevision
        guard TagStore.isAvailable else { return [] }
        return TagStore.rankedMoods(limit: 2).map { MoodBlock(mood: $0, books: TagStore.books(mood: $0)) }
    }

    /// 「为你推荐 · X」下面那行说明：这块是按什么偏好出的、去哪儿改。
    /// 只给偏好块加；默认男女频、猜你喜欢、总榜都不加（猜你喜欢已与偏好解耦，不能让它看起来受偏好影响）。
    private func tasteNote(_ section: HomeSection) -> String? {
        guard section.id.hasPrefix("home-taste-") else { return nil }
        let picked = RecommendPrefs.orderedSelected
        guard !picked.isEmpty else { return nil }
        return "按你选的「" + picked.joined(separator: " · ") + "」出的 · 点右上角可改"
    }

    private func sectionView(_ section: HomeSection) -> some View {
        // 【B1】三列网格只画整行：8 本 → 6 本（3+3+2 最后一行缺 1 张，看着像瘸了）。
        // 不足 3 本的块原样画 —— 裁成 0 就成了空块（P14：1 本也比没有强）。
        let books = section.books.count >= 3
            ? Array(section.books.prefix((section.books.count / 3) * 3))
            : section.books
        return VStack(alignment: .leading, spacing: Layout.titleGap) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    Text(section.title)
                        .font(DS.Font.headline)
                    if let note = tasteNote(section) {
                        Text(note)
                            .font(DS.Font.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if section.id == "home-ranks" {
                    NavigationLink {
                        RankBoardView(focusTitle: "")
                    } label: {
                        Text("看更多")
                            .font(.caption)
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .padding(.horizontal, Layout.hPadding)

            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(books, id: \.bookUrl) { card in
                    NavigationLink {
                        AlbumView(card: card, sourceId: albumSource(card, section: section))
                    } label: {
                        SectionPosterCard(card: card, reason: section.reasons[card.bookUrl] ?? "")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity)
            .background(DS.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: sectionRadius, style: .continuous))
            // 0.5pt 描边 → 双层阴影（阴影在 clip 之后，影子的轮廓就是圆角本身）
            .shadow(color: cardShadows.main.color, radius: cardShadows.main.radius, y: cardShadows.main.y)
            .shadow(color: cardShadows.contact.color, radius: cardShadows.contact.radius, y: cardShadows.contact.y)
            .padding(.horizontal, DS.Space.l)
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 16),
         GridItem(.flexible(), spacing: 16),
         GridItem(.flexible(), spacing: 16)]
    }

    // MARK: - 表面精修（2026-12-09）

    /// 双层透明阴影（规范 2.3）：悬浮厚度靠影子，不靠 0.5pt 灰线。
    private var cardShadows: (main: DS.Glass.ShadowSpec, contact: DS.Glass.ShadowSpec) {
        DS.Glass.shadow()
    }

    /// 同心圆角（规则 3）：分区卡内是封面卡，封面圆角 8 + 内边距 16 = 外圈 24。
    /// 以前外圈写死 DS.Radius.l(16)，比内圈只多 8，四角是"偏心"的。
    private var sectionRadius: CGFloat {
        DS.Radius.concentric(inner: Layout.radiusImage, padding: DS.Space.l)
    }

    /// 同心圆角（规则 3）：继续收听的缩略图 6 + 内边距 12 = 外圈 18（原来写死 12）。
    private var continueRadius: CGFloat {
        DS.Radius.concentric(inner: Layout.radiusThumb, padding: DS.Space.m)
    }

    /// 首页跨块去重：按总榜→新书→猜你喜欢→口味的展示顺序，后面的块跳过前面已出现的书。
    ///
    /// 【build195 P1】以前是全量去重：某一块的书若在前面都出现过，这一块会被整块吞掉，
    /// 用户下拉刷新后看到少一块，以为刷新坏了。现在加一条下限 —— 去重后不足 3 本时，
    /// 该块保留原始顺序（允许和其它块重复），保证「刷新后每一块都还在」。
    /// 【P1-9】`seen` 先装上方情绪区已经摆出来的书（最多 2 块 × 6 本）：
    /// 否则同一本会同时出现在「听着悬」和「猜你喜欢」里。3 本下限不变。
    /// 【B1】情绪区的书由 body 里的 `moodBlocks()` 算一次传进来，这里不再重扫标签库。
    private func displaySections(moodBlocks: [MoodBlock]) -> [HomeSection] {
        var seen: Set<String> = []
        for block in moodBlocks {
            for book in block.books {
                seen.insert(HomeBookKey.of(book.card))
            }
        }
        var out: [HomeSection] = []
        for section in model.sections {
            let books = section.books.filter { seen.insert(HomeBookKey.of($0)).inserted }
            let chosen = books.count >= 3 ? books : section.books
            if !chosen.isEmpty {
                // 【O8】重建分区时把 reasons 一起带上（原来只带四个字段，推荐理由会在这里丢掉）
                out.append(HomeSection(id: section.id, title: section.title,
                                       books: chosen, sourceId: section.sourceId,
                                       reasons: section.reasons))
            }
        }
        return out
    }

    /// ForEach 要「序号 + 分区」两样东西，但元组的下标不能走 KeyPath
    /// （swiftc 直接报 `has no member 'element'`：Swift 不支持元组元素的 KeyPath）。
    /// 所以套一层 `HomeSectionRow`：id 仍然是 section.id，和改造前的
    /// `ForEach(displaySections)` 完全等价，`id(model.batch)` 的语义一点没动。
    private func indexedSections(moodBlocks: [MoodBlock]) -> [HomeSectionRow] {
        displaySections(moodBlocks: moodBlocks).enumerated()
            .map { HomeSectionRow(index: $0.offset, section: $0.element) }
    }

    /// 卡片进详情：卡片自带源优先，卡片没源用所在分区的源
    private func albumSource(_ card: SharedBridge.BookCard, section: HomeSection) -> String {
        card.sourceId.isEmpty ? section.sourceId : card.sourceId
    }

    // MARK: - 继续收听

    /// 【O4 2026-12-11】1 本 → 最多 3 本
    /// 【真机反馈 2026-12-12】3 条太碎，只留最近 1 条并放大成主卡
    private static let continueLimit = 1

    /// 同一本书（sourceId + bookUrl）只留最新一条；recent 本身已是「新 → 旧」，所以顺序沿用。
    private var continueRecents: [LocalStore.Recent] {
        var seen: Set<String> = []
        var out: [LocalStore.Recent] = []
        for r in recent {
            // 老记录可能没有 bookUrl：那种情况退回整条 id，别把两本不同的书记成同一本
            let key = r.bookUrl.isEmpty ? r.id : r.sourceId + "|" + r.bookUrl
            guard seen.insert(key).inserted else { continue }
            out.append(r)
            if out.count >= HomeView.continueLimit { break }
        }
        return out
    }

    /// 一个圆角容器里叠最多 3 行，行间细分隔线。
    /// 为什么不纵向叠 3 张全尺寸卡：3×(64 缩略图 + 标题 + 进度) ≈ 300pt，首屏会被「继续收听」整块吃掉；
    /// 所以第一行起就用紧凑行（48 缩略图），容器底色 / 同心圆角 / 双层阴影保持原来那张卡的外观。
    private func continueSection(_ items: [LocalStore.Recent]) -> some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            Text("继续收听").font(.headline)
            VStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { i in
                    let large = items.count == 1
                    if i > 0 {
                        // 分隔线从文字左边起（缩略图 + 两侧内边距之后），别横切封面
                        Divider()
                            .padding(.leading, DS.Space.m + Layout.thumbRow + DS.Space.m)
                    }
                    continueRow(items[i], large: large)
                }
            }
            // 扁平色块 → 圆角底 + 双层阴影：这张卡是可点的"悬浮入口"，不是列表行
            .background(
                RoundedRectangle(cornerRadius: continueRadius, style: .continuous)
                    .fill(DS.Palette.surface)
                    .shadow(color: cardShadows.main.color, radius: cardShadows.main.radius, y: cardShadows.main.y)
                    .shadow(color: cardShadows.contact.color, radius: cardShadows.contact.radius, y: cardShadows.contact.y)
            )
        }
        .padding(.horizontal, Layout.hPadding)
        // 老播放记录的 coverUrl 是空串：「继续收听」不补图就一直是占位书壳。
        // 回填的触发点已上移到 body 的 .task 末尾（分区跑完再起，别和首屏抢同源限速）；
        // 这里不再挂 onAppear —— 每次滚回首页都会重触发一轮。
    }

    private func continueRow(_ r: LocalStore.Recent, large: Bool = false) -> some View {
        HStack(spacing: large ? DS.Space.l : DS.Space.m) {
            PosterThumb(url: r.coverUrl, title: r.bookTitle, size: large ? 96 : Layout.thumbRow)

            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(r.bookTitle)
                    .font(large ? DS.Font.title.weight(.semibold) : DS.Font.subheadline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : (large ? 2 : 1))
                Text(r.episodeTitle)
                    .font(large ? DS.Font.subheadline : DS.Font.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : (large ? 2 : 1))
                if let p = LocalStore.progress(for: r.bookUrl), p.durationMs > 0 {
                    // 进度条自己会朗读「百分之 N」；3 行时不再叠「已听 N%」文字白占一行高
                    ProgressView(value: p.fraction)
                        .tint(Theme.accent)
                        .background(Capsule().fill(DS.Palette.pillFill).frame(height: 3))
                        .padding(.top, DS.Space.xxs)
                }
            }
            Spacer(minLength: 0)
            Button {
                playRecent(r, openFullScreen: true)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(large ? DS.Font.title : DS.Font.headline)
                    .foregroundStyle(Theme.accent)
                    .frame(width: Layout.hitTarget, height: Layout.hitTarget)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("继续播放 \(r.episodeTitle)")
        }
        // 单条主卡给 12，多条列表仍是 8（省首屏高度）；横向保持 12，同心圆角 6+12=18
        .padding(.vertical, large ? DS.Space.m : DS.Space.s)
        .padding(.horizontal, DS.Space.m)
        .contentShape(Rectangle())
        .onTapGesture { showAlbumForRecent(r) }
        // 【S4 同口径】整行合成一个按钮元素：默认动作=打开专辑，自定义动作=继续播放。
        // 原来是整卡合并；改成逐行后每行各自是一个可读元素，读屏能按书逐条走。
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("继续收听 \(r.bookTitle)，\(r.episodeTitle)")
        .accessibilityHint("打开专辑")
        .accessibilityAction { showAlbumForRecent(r) }
        .accessibilityAction(named: Text("继续播放")) {
            playRecent(r, openFullScreen: true)
        }
    }

    private func playRecent(_ r: LocalStore.Recent, openFullScreen: Bool) {
        Player.shared.playEpisode(LocalStore.recentEpisode(r),
                                  book: LocalStore.recentBook(r),
                                  sourceId: r.sourceId)
        if openFullScreen {
            CrashLog.playerEntry("home.recent", state: "\(Player.shared.state)",
                                 from: Player.shared.showFullScreen, to: true)
            Player.shared.showFullScreen = true
        }
    }

    private func showAlbumForRecent(_ r: LocalStore.Recent) {
        let card = LocalStore.recentBook(r)
        if card.albumId > 0 || !r.bookUrl.isEmpty {
            pushAlbum = card
            pushSourceId = r.sourceId
            showAlbum = true
        } else {
            playRecent(r, openFullScreen: true)
        }
    }

    // MARK: - 状态

    /// 【包 F】某一块最终没加载出来：整行可点（最小高度 DS.hitTarget），点下去只重跑这一块。
    /// 文案不带块名 —— 块名在无障碍标签里（「重试加载总榜」），看得见时用户已经知道缺的是哪一块。
    private func failedSlotRow(_ slot: String) -> some View {
        Button {
            Task { await model.retry(slot: slot) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise")
                Text("这一块没加载出来 · 点一下重试")
                Spacer(minLength: 0)
            }
            .font(.footnote)
            .foregroundStyle(DS.Palette.onSurfaceVariant)
            .frame(maxWidth: .infinity, minHeight: DS.hitTarget, alignment: .leading)
            .padding(.horizontal, Layout.hPadding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("重试加载" + HomeSectionsModel.slotTitle(slot))
    }

    private var refreshBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
            Text("刷新失败，先保留这一批")
            Spacer()
            Button("重试") {
                Task { await model.reload() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .font(.caption)
        .foregroundStyle(DS.Palette.onSurfaceVariant)
        .padding(.horizontal, Layout.hPadding)
    }

    /// 首屏骨架：4 个分区占位；已有部分区块时由 pendingSections 补在后面
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
            ForEach(0..<4, id: \.self) { _ in
                sectionSkeleton
            }
        }
        .accessibilityLabel("正在加载推荐")
        // 加载占位呼吸（0.55↔1，1.1s）；减弱动态效果下静止
        .dsSkeletonPulse()
    }

    private var sectionSkeleton: some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            RoundedRectangle(cornerRadius: DS.Radius.xs)
                .fill(Layout.skeletonFill)
                .frame(width: 100, height: 22)
                .padding(.horizontal, Layout.hPadding)
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(0..<6, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: Layout.radiusImage)
                            .fill(Layout.skeletonFill)
                            .aspectRatio(0.72, contentMode: .fit)
                        RoundedRectangle(cornerRadius: DS.Radius.xs)
                            .fill(Layout.skeletonFill)
                            .frame(height: 12)
                        RoundedRectangle(cornerRadius: DS.Radius.xs)
                            .fill(Layout.skeletonFill)
                            .frame(width: 48, height: 10)
                    }
                }
            }
            .padding(DS.Space.l)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: sectionRadius, style: .continuous).fill(.background))
            // 骨架和真卡片同一层深度：数据到达时不会"突然浮起来"
            .shadow(color: cardShadows.main.color, radius: cardShadows.main.radius, y: cardShadows.main.y)
            .shadow(color: cardShadows.contact.color, radius: cardShadows.contact.radius, y: cardShadows.contact.y)
            .padding(.horizontal, Layout.hPadding)
        }
    }

    /// 源全关（SourceSettings.enabled 为空）的空态：文案 + 去书源管理。
    /// 和「暂时没有推荐」区分开 —— 那个是网络问题，这个是用户自己关的源。
    private var noSourcesState: some View {
        VStack(spacing: 12) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(DS.Font.display)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
            Text("所有书源都已关闭").font(.subheadline)
            Text("去「书源管理」至少打开一个，发现页才有推荐。")
                .font(.caption)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Layout.hPadding)
            NavigationLink {
                SourcesView()
            } label: {
                Label("去书源管理", systemImage: "slider.horizontal.3")
                    .font(.footnote)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)  // 结构留白，非尺度档位
    }

    private func unit(title: String, detail: String, showRetry: Bool = false) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "books.vertical").font(DS.Font.display).foregroundStyle(DS.Palette.onSurfaceVariant)
            Text(title).font(.subheadline)
            Text(detail).font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Layout.hPadding)
            if showRetry {
                Button {
                    Task { await model.reload() }
                } label: {
                    Label("重新加载", systemImage: "arrow.clockwise")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
                .disabled(model.loading)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)  // 结构留白，非尺度档位
    }
}

/// 首页分区的「序号 + 内容」壳：id 仍是 section.id（身份语义与改造前一致），
/// 序号只喂给 `dsReveal(index:)` 做错峰。只在本文件用，所以 private。
private struct HomeSectionRow: Identifiable {
    let index: Int
    let section: HomeSection

    var id: String { section.id }
}

/// 情绪区的一块：情绪 + 这块要画的书（`HomeView.moodBlocks()` 的产物，body 每次求值只算一遍）。
/// 不用元组的原因和 `HomeSectionRow` 一样：Swift 不支持元组元素的 KeyPath，ForEach 没法 `id: \.mood`。
private struct MoodBlock: Identifiable {
    let mood: String
    let books: [TaggedBook]

    var id: String { mood }
}
