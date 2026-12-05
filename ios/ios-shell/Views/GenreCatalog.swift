import SwiftUI

/// 详细分类目录（2026-11-30 重做）。
///
/// 参考摸鱼听书「男生 / 女生 / 相声评书 / 畅销书」的分区，以及飞鸟听书「有声小说 / 音乐 / 相声评书 / 历史 / 影视原声 / 玄幻奇幻 / 武侠仙侠 / 穿越架空 / 都市传说」的题材划分。
/// 旧版只有 18 个官方一级分类，点进去只有少数几个搜索词 chip，用户反馈「两个分类、既不好看也不够详细」。
/// 现在按 7 个分区给出 140+ 个细分题材；点一个题材 = 在当前源按该题材搜书（支持分页），
/// 官方 18 个一级分类仍保留在「官方分类」入口里，用于按官方分类翻页 / 排序。
struct GenreItem: Identifiable, Hashable {
    let name: String
    let icon: String
    var id: String { name }
    var keyword: String { name }
}

struct GenreGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let items: [GenreItem]
}

enum GenreCatalog {
    /// 7 个分区各一个 iOS 系统色，低饱和使用
    static let tints: [Color] = [.indigo, .pink, .orange, .teal, .purple, .green, .blue]

    static let groups: [GenreGroup] = [
        GenreGroup(id: "male", title: "男生频道", subtitle: "热血 · 玄幻 · 都市", items: [
            GenreItem(name: "玄幻", icon: "genre_wand"),
            GenreItem(name: "奇幻", icon: "genre_sparkles"),
            GenreItem(name: "武侠", icon: "genre_sword"),
            GenreItem(name: "仙侠", icon: "genre_cloud"),
            GenreItem(name: "都市", icon: "genre_building-skyscraper"),
            GenreItem(name: "都市异能", icon: "genre_bolt"),
            GenreItem(name: "校园", icon: "genre_school"),
            GenreItem(name: "官场", icon: "genre_building-bank"),
            GenreItem(name: "商战", icon: "genre_chart-line"),
            GenreItem(name: "军事热血", icon: "genre_shield"),
            GenreItem(name: "历史架空", icon: "genre_book"),
            GenreItem(name: "穿越", icon: "genre_clock-play"),
            GenreItem(name: "重生", icon: "genre_refresh"),
            GenreItem(name: "系统流", icon: "genre_settings"),
            GenreItem(name: "无限流", icon: "genre_infinity"),
            GenreItem(name: "末世", icon: "genre_alert-triangle"),
            GenreItem(name: "盗墓", icon: "genre_mountain"),
            GenreItem(name: "悬疑", icon: "genre_search"),
            GenreItem(name: "推理", icon: "genre_bulb"),
            GenreItem(name: "恐怖", icon: "genre_moon"),
            GenreItem(name: "灵异", icon: "genre_moon-stars"),
            GenreItem(name: "科幻", icon: "genre_atom"),
            GenreItem(name: "星际", icon: "genre_rocket"),
            GenreItem(name: "网游", icon: "genre_device-gamepad-2"),
            GenreItem(name: "竞技", icon: "genre_trophy"),
            GenreItem(name: "赘婿", icon: "genre_users"),
            GenreItem(name: "兵王", icon: "genre_star"),
            GenreItem(name: "神医", icon: "genre_stethoscope"),
            GenreItem(name: "高手下山", icon: "genre_hiking"),
            GenreItem(name: "反派逆袭", icon: "genre_masks")
        ]),
        GenreGroup(id: "female", title: "女生频道", subtitle: "言情 · 古言 · 甜宠", items: [
            GenreItem(name: "言情", icon: "genre_heart"),
            GenreItem(name: "现代言情", icon: "genre_heart"),
            GenreItem(name: "古代言情", icon: "genre_crown"),
            GenreItem(name: "穿越言情", icon: "genre_clock-play"),
            GenreItem(name: "重生言情", icon: "genre_refresh"),
            GenreItem(name: "甜宠", icon: "genre_heart"),
            GenreItem(name: "虐恋", icon: "genre_heart-broken"),
            GenreItem(name: "豪门", icon: "genre_building-bank"),
            GenreItem(name: "总裁", icon: "genre_briefcase"),
            GenreItem(name: "宫斗", icon: "genre_crown"),
            GenreItem(name: "宅斗", icon: "genre_home"),
            GenreItem(name: "古言", icon: "genre_scroll"),
            GenreItem(name: "仙侠言情", icon: "genre_cloud"),
            GenreItem(name: "玄幻言情", icon: "genre_wand"),
            GenreItem(name: "校园言情", icon: "genre_school"),
            GenreItem(name: "青春", icon: "genre_sun"),
            GenreItem(name: "婚恋", icon: "genre_users"),
            GenreItem(name: "婆媳", icon: "genre_users"),
            GenreItem(name: "家庭", icon: "genre_home"),
            GenreItem(name: "年代", icon: "genre_calendar"),
            GenreItem(name: "民国", icon: "genre_building"),
            GenreItem(name: "娱乐圈", icon: "genre_movie"),
            GenreItem(name: "女强", icon: "genre_run"),
            GenreItem(name: "种田", icon: "genre_plant"),
            GenreItem(name: "快穿", icon: "genre_arrows-shuffle"),
            GenreItem(name: "先婚后爱", icon: "genre_sparkles"),
            GenreItem(name: "宠文", icon: "genre_message-heart"),
            GenreItem(name: "虐心", icon: "genre_droplet")
        ]),
        GenreGroup(id: "comedy", title: "相声评书", subtitle: "单口 · 评书 · 传统", items: [
            GenreItem(name: "相声", icon: "genre_microphone"),
            GenreItem(name: "单口相声", icon: "genre_microphone"),
            GenreItem(name: "对口相声", icon: "genre_users"),
            GenreItem(name: "群口相声", icon: "genre_users"),
            GenreItem(name: "评书", icon: "genre_books"),
            GenreItem(name: "单田芳评书", icon: "genre_user"),
            GenreItem(name: "袁阔成评书", icon: "genre_user"),
            GenreItem(name: "刘兰芳评书", icon: "genre_user"),
            GenreItem(name: "田连元评书", icon: "genre_user"),
            GenreItem(name: "连丽如评书", icon: "genre_user"),
            GenreItem(name: "隋唐演义", icon: "genre_shield"),
            GenreItem(name: "三国演义", icon: "genre_flag"),
            GenreItem(name: "水浒传", icon: "genre_wave-sine"),
            GenreItem(name: "西游记", icon: "genre_paw"),
            GenreItem(name: "岳飞传", icon: "genre_star"),
            GenreItem(name: "杨家将", icon: "genre_users")
        ]),
        GenreGroup(id: "music", title: "音乐", subtitle: "流行 · 民谣 · 戏曲", items: [
            GenreItem(name: "流行", icon: "genre_music"),
            GenreItem(name: "民谣", icon: "genre_guitar"),
            GenreItem(name: "摇滚", icon: "genre_bolt"),
            GenreItem(name: "古典", icon: "genre_piano"),
            GenreItem(name: "轻音乐", icon: "genre_wind"),
            GenreItem(name: "爵士", icon: "genre_music"),
            GenreItem(name: "戏曲", icon: "genre_masks"),
            GenreItem(name: "京剧", icon: "genre_masks"),
            GenreItem(name: "越剧", icon: "genre_microphone"),
            GenreItem(name: "黄梅戏", icon: "genre_microphone"),
            GenreItem(name: "昆曲", icon: "genre_microphone"),
            GenreItem(name: "评弹", icon: "genre_music"),
            GenreItem(name: "说唱", icon: "genre_waveform"),
            GenreItem(name: "纯音乐", icon: "genre_headphones")
        ]),
        GenreGroup(id: "kids", title: "儿童", subtitle: "睡前 · 童话 · 启蒙", items: [
            GenreItem(name: "睡前故事", icon: "genre_moon-stars"),
            GenreItem(name: "童话", icon: "genre_book"),
            GenreItem(name: "寓言", icon: "genre_tortoise"),
            GenreItem(name: "成语故事", icon: "genre_book"),
            GenreItem(name: "国学启蒙", icon: "genre_building-bank"),
            GenreItem(name: "三字经", icon: "genre_book"),
            GenreItem(name: "弟子规", icon: "genre_book"),
            GenreItem(name: "唐诗", icon: "genre_quote"),
            GenreItem(name: "儿歌", icon: "genre_music"),
            GenreItem(name: "少儿科普", icon: "genre_atom"),
            GenreItem(name: "恐龙", icon: "genre_paw"),
            GenreItem(name: "动物", icon: "genre_paw"),
            GenreItem(name: "英语启蒙", icon: "genre_language"),
            GenreItem(name: "绘本", icon: "genre_photo"),
            GenreItem(name: "亲子", icon: "genre_users"),
            GenreItem(name: "动画", icon: "genre_movie")
        ]),
        GenreGroup(id: "knowledge", title: "知识人文", subtitle: "历史 · 国学 · 成长", items: [
            GenreItem(name: "历史", icon: "genre_book"),
            GenreItem(name: "中国史", icon: "genre_map"),
            GenreItem(name: "世界史", icon: "genre_world"),
            GenreItem(name: "传记", icon: "genre_user"),
            GenreItem(name: "国学", icon: "genre_building-bank"),
            GenreItem(name: "诗词", icon: "genre_quote"),
            GenreItem(name: "哲学", icon: "genre_brain"),
            GenreItem(name: "心理学", icon: "genre_heart"),
            GenreItem(name: "经济学", icon: "genre_chart-bar"),
            GenreItem(name: "商业", icon: "genre_briefcase"),
            GenreItem(name: "管理", icon: "genre_users"),
            GenreItem(name: "职场", icon: "genre_device-desktop"),
            GenreItem(name: "英语", icon: "genre_language"),
            GenreItem(name: "外语", icon: "genre_world"),
            GenreItem(name: "科普", icon: "genre_atom"),
            GenreItem(name: "科技", icon: "genre_cpu"),
            GenreItem(name: "医学健康", icon: "genre_stethoscope"),
            GenreItem(name: "养生", icon: "genre_leaf"),
            GenreItem(name: "法律", icon: "genre_scale"),
            GenreItem(name: "军事历史", icon: "genre_shield"),
            GenreItem(name: "艺术", icon: "genre_palette"),
            GenreItem(name: "宗教", icon: "genre_book")
        ]),
        GenreGroup(id: "bestseller", title: "畅销书", subtitle: "名著 · 文学 · 影视原著", items: [
            GenreItem(name: "畅销", icon: "genre_flame"),
            GenreItem(name: "名著", icon: "genre_books"),
            GenreItem(name: "文学", icon: "genre_book"),
            GenreItem(name: "散文", icon: "genre_align-left"),
            GenreItem(name: "诗歌", icon: "genre_quote"),
            GenreItem(name: "推理小说", icon: "genre_search"),
            GenreItem(name: "科幻小说", icon: "genre_atom"),
            GenreItem(name: "言情小说", icon: "genre_heart"),
            GenreItem(name: "武侠小说", icon: "genre_sword"),
            GenreItem(name: "网络小说", icon: "genre_network"),
            GenreItem(name: "高分好书", icon: "genre_thumb-up"),
            GenreItem(name: "茅盾文学奖作品", icon: "genre_award"),
            GenreItem(name: "诺贝尔文学奖作品", icon: "genre_medal"),
            GenreItem(name: "人民文学出版社", icon: "genre_building-bank"),
            GenreItem(name: "编辑书单", icon: "genre_list"),
            GenreItem(name: "影视原著", icon: "genre_movie")
        ])
    ]
}

/// 细分题材网格：3 列自适应（随屏宽撑满，不再固定 328），白色圆角卡 + 渐变图标。
struct GenreTileGrid: View {
    let items: [GenreItem]
    /// 分区色：每个分区一个低饱和强调色，图标用同一色系，不再给 142 个题材各配一条随机渐变
    var tint: Color = Theme.accent
    var onTap: (GenreItem) -> Void

    private var columns: [GridItem] {
        [GridItem(.flexible(), spacing: 10),
         GridItem(.flexible(), spacing: 10),
         GridItem(.flexible(), spacing: 10)]
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    onTap(item)
                } label: {
                    GenreTile(item: item, tint: tint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Layout.hPadding)
    }
}

private struct GenreTile: View {
    let item: GenreItem
    let tint: Color

    var body: some View {
        VStack(spacing: 6) {
            // 2026-12-01 重设计：去掉彩色渐变块。白色线稿图标压在糖果色渐变上
            // 对比度低、142 格一起看很吵；改成「分区色 12% 淡底 + 同色线稿」，
            // 图标本身用 template 渲染染色，卡片不再有阴影。
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(tint.opacity(0.12))
                .frame(width: 40, height: 40)
                .overlay(
                    Image(item.icon)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(tint)
                )
            Text(item.name)
                .font(DS.Font.footnote.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
    }
}
