import SwiftUI

/// 高音质书单：云端普查出来的「真无损 / 高码率」专辑。
/// 数据来自 Resources/HqBooks.json（每次全量普查后重新生成）。
struct HqBook: Decodable, Identifiable {
    let album: Int64
    let title: String
    let cat: String
    let cover: String?
    let maxKbps: Double
    let topLvl: Int
    let topName: String
    var id: Int64 { album }

    /// 无损（qualityLevel 3）还是高码率超高
    var isLossless: Bool { topLvl >= 3 }

    var badge: String {
        isLossless ? "无损 · \(Int(maxKbps)) kbps" : "\(Int(maxKbps)) kbps"
    }

    var card: SharedBridge.BookCard {
        SharedBridge.BookCard(
            bookUrl: "https://www.ximalaya.com/album/\(album)",
            title: title,
            author: "",
            coverUrl: cover ?? "",
            albumId: album,
            trackCount: 0,
            playCount: 0,
            isFinished: nil,
            sourceId: "ximalaya")
    }
}

enum HqBooksStore {
    /// 读取结果：空数据与读失败必须分开。
    /// 【S1/R2】以前 JSON 解析失败也被 try? 吞成 []，页面只说「还没有数据」，用户没有重试入口。
    enum LoadState {
        case loaded([HqBook])
        case failed(String)
    }

    /// 每次调用都**真读** bundle（重试要能重读；不用一次性 static 缓存）
    static func load() -> LoadState {
        guard let url = Bundle.main.url(forResource: "HqBooks", withExtension: "json") else {
            return .failed("App 里没有 HqBooks.json")
        }
        guard let data = try? Data(contentsOf: url) else {
            return .failed("书单文件读取失败")
        }
        do {
            let list = try JSONDecoder().decode([HqBook].self, from: data)
            // 无损排前面，再按码率降序
            return .loaded(list.sorted {
                ($0.isLossless ? 1 : 0, $0.maxKbps) > ($1.isLossless ? 1 : 0, $1.maxKbps)
            })
        } catch {
            return .failed("书单 JSON 解析失败：" + error.localizedDescription)
        }
    }

    /// 其它页面（首页入口条 / 计数）用的静态快照：失败仍按空处理；
    /// **书单页本身**必须走 load() 的三态，不能拿这个静默 [] 当「没有数据」。
    static let all: [HqBook] = {
        if case .loaded(let list) = load() { return list }
        return []
    }()

    /// 首次读取是否失败（一次算好；bundle 运行时不会变）。
    /// 首页入口用它决定要不要露出入口：读失败也要能进页面看原因 + 重试，
    /// 否则 all=[] 会把入口整条藏掉，三态修了也看不到。
    static let initialFailure: String? = {
        if case .failed(let msg) = load() { return msg }
        return nil
    }()

    static var losslessCount: Int { all.filter(\.isLossless).count }
}

/// 高音质书单页
struct HqBooksView: View {
    @State private var state: HqBooksStore.LoadState = .loaded([])
    @State private var loading = true

    private var books: [HqBook] {
        if case .loaded(let list) = state { return list }
        return []
    }

    var body: some View {
        ScrollView {
            if loading {
                ProgressView("正在读取书单…")
                    .padding(.top, 40)  // 结构留白，非尺度档位
            } else if case .failed(let msg) = state {
                // 统一空态（规则 3）：不再各页手写"图标 + 文案 + 重试"
                SurfaceEmptyState(icon: "exclamationmark.triangle",
                                  title: "书单读取失败",
                                  detail: msg,
                                  actionTitle: "重试") {
                    Task { await reload() }
                }
                .padding(.top, 40)  // 结构留白，非尺度档位
                .padding(.horizontal, Layout.hPadding)
            } else if books.isEmpty {
                SurfaceEmptyState(icon: "waveform.badge.plus",
                                  title: "还没有高音质书单数据")
                    .padding(.top, 40)  // 结构留白，非尺度档位
                    .padding(.horizontal, Layout.hPadding)
            } else {
                LazyVStack(spacing: PanelRow.gap) {
                    ForEach(books) { b in
                        NavigationLink {
                            AlbumView(card: b.card, sourceId: "ximalaya")
                        } label: {
                            HqRow(book: b)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(PanelRow.leading)
            }
        }
        // 【FK】页面级底部占位
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("高音质书单")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }

    /// 重试要真重读：load() 每次从 bundle 解码，不走 static 缓存
    private func reload() async {
        loading = true
        state = HqBooksStore.load()
        loading = false
    }
}

private struct HqRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let book: HqBook

    var body: some View {
        // 与「播放队列 / 书签 / 关注主播」三页同一套行规格：PanelCard 外壳 +
        // 首列 48（PanelRow.thumb）+ 内圆角 8（PanelRow.inner）+ 同心卡片圆角（8 + 16 = 24）。
        // 以前这里自带一套 outerRadius(18) + 66 行手写阴影，和另外三页各写各的。
        PanelCard(padding: PanelRow.leading) {
            HStack(spacing: PanelRow.gap) {
                CoverImage(book.cover ?? "", cornerRadius: PanelRow.inner)
                    .frame(width: PanelRow.thumb, height: PanelRow.thumb)
                VStack(alignment: .leading, spacing: DS.Space.xxs) {
                    Text(book.title)
                        .font(DS.Font.title)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    HStack(spacing: DS.Space.gapBar) {
                        Text(book.badge)
                            .font(DS.Font.caption)
                            .padding(.horizontal, DS.Space.gapBar)
                            .padding(.vertical, DS.Space.xxs)
                            .background(Capsule().fill((book.isLossless ? DS.Palette.warningSoft : DS.Palette.primaryContainer)))
                            .foregroundStyle(book.isLossless ? DS.Palette.warning : DS.Palette.primary)
                        Text(book.cat)
                            .font(DS.Font.minimum)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
            .padding(.horizontal, PanelRow.leading)
            .padding(.vertical, PanelRow.vertical)
            .frame(minHeight: PanelRow.minHeight, alignment: .leading)
        }
    }
}

/// 首页顶部入口条
struct HqEntryBanner: View {
    /// 双层阴影（规范 2.3）
    private var bannerShadows: (main: DS.Glass.ShadowSpec, contact: DS.Glass.ShadowSpec) {
        DS.Glass.shadow()
    }

    var body: some View {
        NavigationLink {
            HqBooksView()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "waveform.badge.plus")
                    .font(.title3)
                    .foregroundStyle(DS.Palette.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("高音质书单")
                        .font(.subheadline.weight(.semibold))
                    Text("无损 \(HqBooksStore.losslessCount) 本 · 全部 \(HqBooksStore.all.count) 本")
                        .font(DS.Font.minimum)
                        .monospacedDigit()
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(DS.Space.l)
            .background(DS.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            // 入口条自身没有内嵌圆角控件（图标是字形，不是矩形），外圈保持 16；
            // 同样用双层阴影代替 0.5pt 描边。
            .shadow(color: bannerShadows.main.color, radius: bannerShadows.main.radius, y: bannerShadows.main.y)
            .shadow(color: bannerShadows.contact.color, radius: bannerShadows.contact.radius, y: bannerShadows.contact.y)
            .padding(.horizontal, DS.Space.l)
        }
        .buttonStyle(.plain)
    }
}
