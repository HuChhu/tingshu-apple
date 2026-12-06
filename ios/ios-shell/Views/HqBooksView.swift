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
    static let all: [HqBook] = {
        guard let url = Bundle.main.url(forResource: "HqBooks", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        let list = (try? JSONDecoder().decode([HqBook].self, from: data)) ?? []
        // 无损排前面，再按码率降序
        return list.sorted { ($0.isLossless ? 1 : 0, $0.maxKbps) > ($1.isLossless ? 1 : 0, $1.maxKbps) }
    }()

    static var losslessCount: Int { all.filter(\.isLossless).count }
}

/// 高音质书单页
struct HqBooksView: View {
    private let books = HqBooksStore.all

    var body: some View {
        ScrollView {
            if books.isEmpty {
                Text("还没有高音质书单数据")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(books) { b in
                        NavigationLink {
                            AlbumView(card: b.card, sourceId: "ximalaya")
                        } label: {
                            HqRow(book: b)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Layout.hPadding)
            }
        }
        // 【FK】页面级底部占位
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("高音质书单")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HqRow: View {
    let book: HqBook

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(book.cover ?? "", cornerRadius: Layout.radiusThumb)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(DS.Font.subheadline.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(book.badge)
                        .font(DS.Font.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill((book.isLossless ? Color.orange : Theme.accent).opacity(0.15)))
                        .foregroundStyle(book.isLossless ? Color.orange : Theme.accent)
                    Text(book.cat)
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(DS.Space.m)
        .background(DS.Palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous).strokeBorder(DS.Palette.outline, lineWidth: 0.5))
    }
}

/// 首页顶部入口条
struct HqEntryBanner: View {
    var body: some View {
        NavigationLink {
            HqBooksView()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "waveform.badge.plus")
                    .font(.title3)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("高音质书单")
                        .font(.subheadline.weight(.semibold))
                    Text("无损 \(HqBooksStore.losslessCount) 本 · 全部 \(HqBooksStore.all.count) 本")
                        .font(DS.Font.minimum)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(DS.Space.l)
            .background(DS.Palette.surface)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous).strokeBorder(DS.Palette.outline, lineWidth: 0.5))
            .padding(.horizontal, DS.Space.l)
        }
        .buttonStyle(.plain)
    }
}
