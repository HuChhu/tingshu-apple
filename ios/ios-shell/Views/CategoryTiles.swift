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
    /// [分类优化] 离线目录里该分类的本数（0 = 未知，不显示）
    var count: Int = 0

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

/// 三列分类网格：每个 tile 是圆角渐变底 + 图标 + 名称，点一下回调整条。
/// 列宽自适应屏宽（flexible 3 列），不再固定 328 容器。
struct CategoryTileGrid: View {
    let tiles: [CategoryTile]
    var onTap: (CategoryTile) -> Void

    static let tileWidth: CGFloat = 104
    static let tileHeight: CGFloat = 84
    static let iconSize: CGFloat = 52
    static let columnSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 16
    /// 3*104 + 2*8
    static let contentWidth: CGFloat = 328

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
                CategoryTileCell(tile: row.tile, hue: hue(row.offset)) {
                    onTap(row.tile)
                }
            }
        }
        // 撑满可用宽度，两边留 16
        .padding(.horizontal, Layout.hPadding)
        .frame(maxWidth: .infinity)
    }

    /// 按位置给色相：18 个分类一路排开，颜色均匀、顺序稳定（不随机，每次进来都一样）
    private func hue(_ index: Int) -> Double {
        Double(index) / Double(max(tiles.count, 1)) * 0.85
    }
}

/// 单个分类 tile：56pt 圆角渐变方块 + 36pt 图标 + 15pt 名称（一行），整体固定 104×84。整块可点，点按高度 ≥ 44
private struct CategoryTileCell: View {
    let tile: CategoryTile
    let hue: Double
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if tile.covers.isEmpty {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(hue: hue, saturation: 0.5, brightness: 0.92).opacity(0.16))
                        .frame(width: 44, height: 44)
                        .overlay(
                            Image(systemName: tile.icon)
                                .font(.system(size: 21, weight: .regular))
                                .foregroundStyle(Color(hue: hue, saturation: 0.62, brightness: 0.52))
                        )
                } else {
                    // [分类优化] 三张封面错位叠放：一眼看出这个分类装的是什么书
                    ZStack {
                        ForEach(Array(tile.covers.prefix(3).enumerated()), id: \.offset) { item in
                            CoverImage(item.element, cornerRadius: 6)
                                .frame(width: 40, height: 54)
                                .offset(x: CGFloat(item.offset - 1) * 16)
                                .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
                                .zIndex(Double(3 - item.offset))
                        }
                    }
                    .frame(width: 76, height: 56)
                }
                Text(tile.name)
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                if tile.count > 0 {
                    Text("\(tile.count) 本")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: CategoryTileGrid.tileHeight)
            .padding(.vertical, 10)
            // 与题材卡同一套语言：16 圆角、白底、细描边、无阴影
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 三列小书卡：封面 + 标题两行 + 主播一行，卡固定 88 宽（对齐摸鱼）。
/// 比 PosterCard 少一行播放量；尺寸常量给 BrowseView 的网格列 / 容器复用
struct GridPosterCard: View {
    static let width: CGFloat = 88
    static let columnSpacing: CGFloat = 16
    /// 3*88 + 2*16：容器 328 扣掉两边 16 内边距
    static let contentWidth: CGFloat = 296
    static let containerWidth: CGFloat = 328

    let card: SharedBridge.BookCard

    /// 这本书在不在高音质书单里（无损 / 高码率）
    private var hq: HqBook? { HqBooksStore.all.first { $0.album == card.albumId } }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CoverImage(card.coverUrl)
                .aspectRatio(0.72, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if let hq {
                        Text(hq.isLossless ? "无损" : "\(Int(hq.maxKbps))k")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(hq.isLossless ? Color.orange : Theme.accent))
                            .foregroundStyle(.white)
                            .padding(4)
                    }
                }
            Text(card.title)
                .font(.footnote)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(card.author.isEmpty ? " " : card.author)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
