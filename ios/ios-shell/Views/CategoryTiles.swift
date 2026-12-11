import SwiftUI

/// 分类网格用的一条一级分类：喜马拉雅官方分类 / 模板站分类 / 类型词统一成这个，网格不用管来源
struct CategoryTile: Identifiable, Hashable {
    /// 喜马拉雅：分类 id 的字符串；模板站：分类 url；类型词：词本身
    let id: String
    let name: String
    /// SF Symbol 名
    let icon: String
    /// [分类优化] 离线目录里该分类的封面预览（最多 3 张）；模板站/类型词为空
    var covers: [String] = []


    /// 按分类 id 挑图标；没有固定 id 的（模板站 / 类型词）按名字里的关键词猜，认不出给通用网格
    static func icon(for id: Int64, name: String) -> String {
        switch id {
        case 3:
            return "books.vertical"                   // 有声书
        case 9:
            return "book.closed"                      // 历史
        case 1002:
            return "building.columns"                 // 人文国学
        case 6:
            return "figure.and.child.holdinghands"    // 儿童
        case 2:
            return "music.note"                       // 音乐
        case 4:
            return "sparkles"                        // 娱乐
        case 1001:
            return "headphones"                      // 有声图书
        default:
            break
        }
        // 按名字猜：数组顺序即优先级（「相声评书」要先于「评书」之类）
        let table: [(String, String)] = [
            ("有声书", "books.vertical"), ("音频书", "headphones"), ("有声图书", "headphones"), ("人文", "building.columns"), ("国学", "building.columns"),
            ("历史", "book.closed"), ("传记", "person.text.rectangle"), ("儿童", "figure.and.child.holdinghands"),
            ("音乐", "music.note"), ("娱乐", "sparkles"), ("玄幻", "wand.and.stars"), ("奇幻", "wand.and.stars"),
            ("科幻", "atom"), ("悬疑", "magnifyingglass"), ("恐怖", "moon.fill"), ("鬼故事", "moon.fill"),
            ("言情", "heart"), ("情感", "heart"), ("都市", "building.2"), ("武侠", "shield"), ("仙侠", "cloud"),
            ("穿越", "clock.arrow.circlepath"), ("网游", "gamecontroller"), ("游戏", "gamecontroller"),
            ("相声", "mic"), ("评书", "mic"), ("广播剧", "waveform"), ("影视", "film"),
            ("商业财经", "chart.bar.xaxis"), ("财经", "chart.line.uptrend.xyaxis"),
            ("个人成长", "chart.line.uptrend.xyaxis"), ("教育", "graduationcap"),
            ("外语", "character.bubble"), ("健康", "heart.text.square"), ("科技", "cpu"), ("体育", "sportscourt"),
            ("热点", "flame"), ("生活", "house"), ("新红色频道", "flag"), ("汽车", "car"),
        ]
        for (key, symbol) in table {
            if name.contains(key) {
                return symbol
            }
        }
        return "square.grid.2x2"
    }
}

/// 三列分类网格：每个 tile 上半区是海报（离线封面 / 插画），下半区是名称 + 本数。
/// 列宽自适应屏宽（flexible 3 列）。
struct CategoryTileGrid: View {
    let tiles: [CategoryTile]
    var onTap: (CategoryTile) -> Void

    /// 海报区高度（骨架屏同源：BrowseView.tileSkeleton 用它画占位块）
    static let iconSize: CGFloat = 78
    /// 整卡最小高度（骨架屏同源）
    static let tileHeight: CGFloat = 124
    // 【2026-12-09 实测修正】inspora.design 的 .feed-grid 是 row-gap:0 + 每卡 padding-bottom
    // = 同一个变量（clamp 12–15px）——**行距与列距同值**。
    // 我们原来是列 8 / 行 16（差 2 倍），视觉上会变成「一张张分开的卡片」，而不是一个网格。
    // 实测两站都是同值：改为列 = 行 = 12（DS.Space.m）。
    static let columnSpacing: CGFloat = DS.Space.m
    static let rowSpacing: CGFloat = DS.Space.m

    /// 自适应 3 列：随屏宽撑满（旧版固定 328 宽，在 393pt 屏上右侧留 60pt+ 空白）
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Self.columnSpacing), count: 3)
    }

    /// ForEach 用的行：offset + tile.id 组成唯一 key（模板站分类 URL 可能重复，单用 id 会撞）
    private struct Row: Identifiable {
        let offset: Int
        let tile: CategoryTile
        var id: String { "\(offset)-\(tile.id)" }
    }

    private var rows: [Row] {
        tiles.enumerated().map { Row(offset: $0.offset, tile: $0.element) }
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: Self.rowSpacing) {
            ForEach(rows) { row in
                CategoryTileCell(tile: row.tile, index: row.offset) {
                    onTap(row.tile)
                }
            }
        }
        // 撑满可用宽度，两边留 16（= DS.Space.l）
        .padding(.horizontal, DS.Space.l)
        .frame(maxWidth: .infinity)
    }
}

/// 按压反馈（规范 §7）：0.96 缩放 + snappy，尊重「减弱动态效果」。
/// 只做反馈，不改密度（规范 §4 禁止用 scaleEffect 调密度）。
private struct TilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            // 【2026-12-09】按压反馈改用 DS.Motion.curveShort。
            // 依据：scrolltide.co 全站 290 处动画只共用一条 cubic-bezier(0.22,1,0.36,1)，
            // 时长只有 300/500/700 三档。按压属于「小面积即时反馈」，对应 300 档。
            // 用 timingCurve 而不是 spring：按压没有「过冲」的语义，回弹反而显廉价。
            // 【2026-12-09 方向修正】0.96（缩小）→ 1.06（膨胀），依据见 PlayerView 同处注释。
            .scaleEffect(configuration.isPressed ? 1.06 : 1)
            .brightness(configuration.isPressed ? 0.06 : 0)
            .animation(DS.Motion.adaptive(DS.Motion.curveShort), value: configuration.isPressed)
    }
}

/// 单个分类 tile：上面是海报（离线封面 / 插画），下面是分类名。
/// 整卡与海报的圆角是**推导出来的**（见 CategoryTileCell 顶部的 concentric 链），热区 = 整张卡（≥44pt）。
/// 不显示「N 本」：那个数来自离线快照（固定 60），不是真实总量，会误导。
private struct CategoryTileCell: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // MARK: - 同心圆角（规范铁律 3）
    //
    // 改前：海报区和整卡**都写 DS.Radius.l（16）**。海报内缩 DS.Space.s（8），
    // 于是内圈 16 比外圈 16「看起来更圆」—— 边缘不同心，正是规范说的错位感。
    // 改后：内圈取 DS.Radius.s，外圈由 concentric(inner:padding:) 算出来 = 8 + 8 = 16。
    // 数值上外圈没变（还是 16），变的是关系：以后谁调内边距，外圆角自动跟着走。
    /// 最小的那张叠放封面：内圈档位 xs
    private static let extraCoverRadius = DS.Radius.xs
    /// 海报区 = 叠放封面 + 它到海报边缘的内缩（4 + 4 = 8）
    private static let posterRadius = DS.Radius.concentric(inner: extraCoverRadius, padding: DS.Space.xs)
    /// 整卡 = 海报区 + 卡片内边距（8 + 8 = 16）
    private static let cardRadius = DS.Radius.concentric(inner: posterRadius, padding: DS.Space.s)

    let tile: CategoryTile
    /// 在网格里的位置：配色 / 水印图形 / 兜底图标都按它轮换（顺序稳定，不随机）
    let index: Int
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                poster
                    .frame(maxWidth: .infinity)
                    .frame(height: CategoryTileGrid.iconSize)
                    .clipShape(RoundedRectangle(cornerRadius: Self.posterRadius, style: .continuous))

                Text(tile.name)
                    // 卡片标题统一档位（不再单独加 semibold）：层级靠颜色区分，不靠字重
                    .font(DS.Font.footnote)
                    // B29：AX 大字号下分类名放开到 2 行，不再一行截断
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.75)
                    .foregroundStyle(DS.Palette.onSurface)
                    .padding(.top, DS.Space.s)
            }
            .padding(DS.Space.s)
            .background(DS.Palette.surface)
            // 外圆角 = 内圆角 + padding（不是手填的 16）
            .clipShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous)
                    .strokeBorder(DS.Palette.outline, lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: Self.cardRadius, style: .continuous))
        }
        .buttonStyle(TilePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.name)
    }

    // MARK: - 海报

    @ViewBuilder
    private var poster: some View {
        if let main = covers.first {
            coverPoster(main, extras: Array(covers.dropFirst().prefix(2)))
        } else {
            illustrationPoster
        }
    }

    /// 离线目录里偶有没封面的条目：空串会让海报变成一块灰底，先剔掉
    private var covers: [String] { tile.covers.filter { !$0.isEmpty } }

    /// 喜马拉雅：主封面铺满整个海报区（scaledToFill 按 0.72 竖版比例裁切），
    /// 第二、三张缩到右下角叠出层次 —— 不再是旧版「三张挤在左边、右边一大片空」。
    private func coverPoster(_ main: String, extras: [String]) -> some View {
        ZStack(alignment: .bottomTrailing) {
            CoverImage(main, cornerRadius: Self.posterRadius)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !extras.isEmpty {
                HStack(spacing: -DS.Space.m) {
                    ForEach(Array(extras.enumerated()), id: \.offset) { item in
                        CoverImage(item.element, cornerRadius: Self.extraCoverRadius)
                            .frame(width: DS.Space.xxl, height: DS.Space.xxxl)
                            .overlay(
                                RoundedRectangle(cornerRadius: Self.extraCoverRadius, style: .continuous)
                                    .strokeBorder(DS.Palette.surface, lineWidth: 1.5)
                            )
                    }
                }
                .padding(DS.Space.xs)
            }
        }
        .accessibilityHidden(true)
    }

    /// 酷我 / 哔哩 / 类型词：同色系渐变底 + 大号半透明主题图形 + 白色主图标。
    /// 三个维度按位置轮换（8 套配色 × 6 个水印 × N 个分类图标），一屏之内不重样；
    /// 不再出现「纯色块 + 一个字 / 一个系统符号」。
    private var illustrationPoster: some View {
        ZStack {
            LinearGradient(colors: [palette.top, palette.bottom],
                           startPoint: .topLeading, endPoint: .bottomTrailing)

            Image(systemName: motif)
                .resizable()
                .scaledToFit()
                .frame(width: DS.Space.xxxl, height: DS.Space.xxxl)
                .foregroundStyle(DS.Palette.watermark)
                .padding(DS.Space.xs)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)

            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .frame(width: DS.Space.xl, height: DS.Space.xl)
                .foregroundStyle(DS.Palette.onIllustration)
                .padding(DS.Space.s)
                // L0 插画层：实色语义填充（白 0.22），不是玻璃 —— 不给卡片内部带高光/阴影
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                        .fill(DS.Palette.watermark)
                )
                .padding(DS.Space.xs)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityHidden(true)
    }

    // MARK: - 视觉参数（按位置轮换，顺序稳定）

    private var palette: (top: Color, bottom: Color) {
        Self.palettes[index % Self.palettes.count]
    }

    private var motif: String {
        Self.motifs[index % Self.motifs.count]
    }

    /// 分类图标：模板站 / 类型词常落到通用网格，兜底时按位置换一个，别让一屏全是同一个图形
    private var symbol: String {
        let base = tile.icon == "square.grid.2x2"
            ? Self.fallbackIcons[index % Self.fallbackIcons.count]
            : tile.icon
        return Self.filledAliases[base] ?? base
    }

    /// 同色系渐变对：全部用系统语义色，随深色 / 高对比度自动适配（不写死 RGB）
    private static let palettes: [(top: Color, bottom: Color)] = [
        (.indigo, .blue), (.purple, .pink), (.teal, .green), (.orange, .red),
        (.blue, .cyan), (.pink, .purple), (.green, .mint), (.brown, .orange),
    ]

    /// 大号水印图形（半透明压在右下角）
    private static let motifs = [
        "circle.hexagongrid.fill", "square.stack.3d.up.fill", "waveform.path",
        "circle.dashed", "point.3.connected.trianglepath.dotted", "hexagon.fill",
    ]

    /// 图标兜底池（分类认不出时按位置取，保证一屏有区分度）
    private static let fallbackIcons = [
        "square.stack.3d.up.fill", "circle.grid.cross.fill", "seal.fill",
        "rectangle.3.group.fill", "hexagon.fill", "circle.hexagongrid.fill",
    ]

    /// 有实心变体的换成 .fill（插画感更强）；没有 .fill 的保持原样（表里只放确定存在的符号）
    private static let filledAliases: [String: String] = [
        "books.vertical": "books.vertical.fill",
        "book.closed": "book.closed.fill",
        "building.columns": "building.columns.fill",
        "building.2": "building.2.fill",
        "heart": "heart.fill",
        "shield": "shield.fill",
        "cloud": "cloud.fill",
        "mic": "mic.fill",
        "film": "film.fill",
        "house": "house.fill",
        "car": "car.fill",
        "flag": "flag.fill",
        "flame": "flame.fill",
        "graduationcap": "graduationcap.fill",
        "gamecontroller": "gamecontroller.fill",
        "person.text.rectangle": "person.text.rectangle.fill",
    ]
}

/// 三列小书卡：封面 + 标题两行 + 主播 + 播放量，卡固定 88 宽（对齐摸鱼）。
/// 尺寸常量给 BrowseView 的网格列 / 容器复用
struct GridPosterCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let width: CGFloat = 88
    static let columnSpacing: CGFloat = 16
    /// 3*88 + 2*16：容器 328 扣掉两边 16 内边距
    static let contentWidth: CGFloat = 296
    static let containerWidth: CGFloat = 328

    let card: SharedBridge.BookCard

    /// 【规范 1.2】把这张卡登记成「卡片展开」转场的源。传了列表页的 Namespace 才生效；
    /// 不传（默认 nil）= 与改动前完全一致。列表页只需多传一个参数：
    ///   GridPosterCard(card: card, transitionSource: cardNS)
    /// 另一端在 AlbumView.cardTransition，两边用同一个 id（card.stableId）配对。
    var transitionSource: Namespace.ID? = nil

    /// 高音质书单按 albumId 建索引：HqBooksStore.all.first 是 42 项线性扫描，
    /// 每张卡每次重绘都跑一遍（网格滚动热点）。静态建一次字典，查表 O(1)。
    private static let hqByAlbum: [Int64: HqBook] = Dictionary(
        HqBooksStore.all.map { ($0.album, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    /// 这本书在不在高音质书单里（无损 / 高码率）
    private var hq: HqBook? {
        card.albumId > 0 ? Self.hqByAlbum[card.albumId] : nil
    }

    /// 播放量文案：沿用全站同一个 CountFmt.play（1.1亿 / 3930.0万 / 12.5万），
    /// 只把「3930.0万」这种没必要的 .0 收掉，贴近喜马「▷1489万」的写法。
    private var playText: String {
        CountFmt.play(card.playCount)
            .replacingOccurrences(of: ".0万", with: "万")
            .replacingOccurrences(of: ".0亿", with: "亿")
    }

    /// 主播：优先真实 narrator，没有才退回 author（旧数据 / 非喜马源）
    private var narrator: String {
        card.narrator.isEmpty ? card.author : card.narrator
    }

    /// 集数：0 = 上游没给，整段不显示
    private var trackText: String? {
        card.trackCount > 0 ? "共\(card.trackCount)集" : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            CoverImage(card.coverUrl, cornerRadius: DS.Radius.s)
                .aspectRatio(0.72, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if let hq {
                        Text(hq.isLossless ? "无损" : "\(Int(hq.maxKbps))k")
                            .font(DS.Font.minimum)
                            .monospacedDigit()   // 规范 2.4：96k / 320k 位数不同也不横向抖
                            .padding(.horizontal, DS.Space.xs)
                            .padding(.vertical, DS.Space.xxs)
                            .background(Capsule().fill(hq.isLossless ? DS.Palette.warning : DS.Palette.primary))
                            .foregroundStyle(DS.Palette.onPrimary)
                            .padding(DS.Space.xs)
                    }
                }
                // 完结 / 连载：isFinished 为 nil（上游没给）时不显示角标，不猜
                .overlay(alignment: .topTrailing) {
                    if let finished = card.isFinished {
                        Text(finished ? "完结" : "连载中")
                            .font(DS.Font.minimum)
                            .foregroundStyle(DS.Palette.onIllustration)
                            .padding(.horizontal, DS.Space.xs)
                            .padding(.vertical, DS.Space.xxs)
                            // 封面角标同理是 L0：scrim 实色胶囊 + 白字，不用玻璃
                            .background(Capsule(style: .continuous).fill(DS.Palette.scrim))
                            .padding(DS.Space.xs)
                    }
                }
            Text(card.title)
                .font(DS.Font.footnote)
                // 【X2 性能】固定占两行高度：以前每张卡高度随标题长度变动，
                // LazyVGrid 每行都要按最长标题重新测量，2100 本时滑动会反复布局。
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(narrator.isEmpty ? " " : narrator)
                .font(DS.Font.minimum)
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            // 播放量 / 集数：各自缺失就整段不渲染（不写「0」）
            if card.playCount > 0 || trackText != nil {
                HStack(spacing: DS.Space.xs) {
                    if card.playCount > 0 {
                        HStack(spacing: DS.Space.xxs) {
                            Image(systemName: "play.fill")
                                .font(DS.Font.minimum)
                            Text(playText)
                                .font(DS.Font.minimum)
                                .monospacedDigit()
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("播放量 \(playText)")
                    }
                    Spacer(minLength: 0)
                    if let trackText {
                        Text(trackText)
                            .font(DS.Font.minimum)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(DS.Palette.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity)
        // 【规范 1.2】源端登记（iOS 18+ 才有效；iOS 17 恒等返回）
        .modifier(CardTransitionSource(id: card.stableId, namespace: transitionSource))
    }
}

/// 【规范 1.2】卡片 → 详情 zoom 转场的**源端**。
///
/// 与 AlbumView 里的 `CardZoomTransition`（目标端）配对：两端必须用同一个 Namespace 和同一个 id。
/// iOS 18 起才有 `matchedTransitionSource`；部署目标 17.0，所以这里 `#available` 分支，
/// 17 上恒等返回 —— 不会因为缺 API 编译失败，也不会退化成假动画。
private struct CardTransitionSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let ns = namespace {
            content.matchedTransitionSource(id: id, in: ns)
        } else {
            content
        }
    }
}
