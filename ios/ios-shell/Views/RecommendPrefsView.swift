import SwiftUI

/// 推荐偏好设置页（2026-12-06 扩充：20 个大类，按「题材 / 内容类型」分组）。
///
/// 交互（与上一版一致）：
///   · 大类**单选**：点新的，旧大类和它的细分一起清掉；
///   · 细分跟着当前大类换列表，可多选，不属于当前大类的不出现；
///   · 什么都不选 = 全部热门；右上角「清空」。
///
/// 视觉一律走设计令牌（DS.Font / DS.Space / DS.Radius / DS.Palette / DS.Motion），不写死字号圆角颜色。
struct RecommendPrefsView: View {
    @Environment(\.dismiss) private var dismiss
    /// 【G-04】「降低透明度」：saveBar 的贴底材质要跟着降级
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var selected: Set<String> = RecommendPrefs.selected

    /// 当前大类（单选）
    private var currentMajor: String? {
        RecommendPrefs.majors.first { selected.contains($0) }
    }

    private var summary: String {
        let picked = RecommendPrefs.ordered(selected)
        return picked.isEmpty ? "未选择 = 首页按全部热门出内容" : "已选：" + picked.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    // 当前选择摘要：选了什么都写在这一行，不用回翻
                    Text(summary)
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.Space.l)

                    ForEach(RecommendPrefs.majorGroups) { group in
                        tagSection(title: group.title,
                                   tags: group.majors,
                                   isMajor: true,
                                   minWidth: 64)
                    }

                    if let major = currentMajor {
                        tagSection(title: "「\(major)」的细分（可多选）",
                                   tags: RecommendPrefs.subs(for: major),
                                   isMajor: false,
                                   minWidth: 76)
                    } else {
                        Text("先选一个大类，这里会列出属于它的小类。")
                            .font(DS.Font.footnote)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .padding(.horizontal, DS.Space.l)
                    }

                    Text("选了大类，首页会按这个类型出内容（标题写着「为你推荐 · …」）；细分用来把口味收得更窄。换大类会自动清掉不属于新大类的细分。")
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .padding(.horizontal, DS.Space.l)
                }
                .padding(.vertical, DS.Space.xl)
            }
            .background(DS.Palette.surfaceDim)
            .navigationTitle("推荐偏好")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") {
                        withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                            selected.removeAll()
                        }
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                saveBar
            }
        }
    }

    private var saveBar: some View {
        Button {
            RecommendPrefs.save(selected)
            dismiss()
        } label: {
            Text("保存")
                .font(DS.Font.title)
                .frame(maxWidth: .infinity)
                .frame(minHeight: DS.hitTarget)
        }
        .buttonStyle(.borderedProminent)
        .tint(DS.Palette.primary)
        .padding(.horizontal, DS.Space.l)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.s)
        // 【LG7】saveBar 是 safeAreaInset(edge: .bottom) 的**贴底结构底**，不是浮动玻璃控件：
        // 只取 DS.Glass 的材质令牌，不加圆角/高光/阴影，几何与按钮样式不动。
        // 【G-04】「降低透明度」：这层贴底材质也要降级成不透明语义底（与 dsGlass 控件一致）。
        // Color 与 Material 不能放进同一个 `?:`（类型不同），所以用 if/else。
        .background {
            if reduceTransparency {
                Rectangle().fill(DS.Palette.surface)
            } else {
                Rectangle().fill(DS.Glass.blur(.container))
            }
        }
    }

    /// 一组 chip（大类或某一类的细分）
    @ViewBuilder
    private func tagSection(title: String, tags: [String], isMajor: Bool, minWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            Text(title)
                .font(DS.Font.title)
                .foregroundStyle(DS.Palette.onSurface)
                .padding(.horizontal, DS.Space.l)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: DS.Space.s)],
                      alignment: .leading,
                      spacing: DS.Space.s) {
                ForEach(tags, id: \.self) { tag in
                    chip(tag, isMajor: isMajor)
                }
            }
            .padding(.horizontal, DS.Space.l)
        }
    }

    /// 一个题材 chip：选中 = 主色容器底 + 主色描边；大类选中用更实的底色
    private func chip(_ tag: String, isMajor: Bool) -> some View {
        let on = selected.contains(tag)
        // 选中统一用主色容器底 + 主色描边；大类再加粗字重，不再自造淡色
        let fill: Color = on ? DS.Palette.primaryContainer : DS.Palette.surface
        return Button {
            withAnimation(DS.Motion.adaptive(DS.Motion.snappy)) {
                toggle(tag)
            }
        } label: {
            Text(tag)
                .font(DS.Font.footnote)
                .fontWeight(isMajor && on ? .semibold : .regular)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, DS.Space.m)
                .frame(maxWidth: .infinity)
                .frame(minHeight: DS.hitTarget)
                .background(Capsule(style: .continuous).fill(fill))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(on ? DS.Palette.primary : DS.Palette.outline, lineWidth: 1)
                )
                .foregroundStyle(on ? DS.Palette.onPrimaryContainer : DS.Palette.onSurface)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// 点大类 = 单选 + 清掉旧大类的细分；点细分 = 多选
    private func toggle(_ tag: String) {
        if RecommendPrefs.majors.contains(tag) {
            if selected.contains(tag) {
                selected.remove(tag)
                for sub in RecommendPrefs.subs(for: tag) { selected.remove(sub) }
                return
            }
            for major in RecommendPrefs.majors where major != tag {
                selected.remove(major)
                for sub in RecommendPrefs.subs(for: major) { selected.remove(sub) }
            }
            selected.insert(tag)
            return
        }
        if selected.contains(tag) {
            selected.remove(tag)
        } else if currentMajor != nil {
            selected.insert(tag)
        }
    }
}
