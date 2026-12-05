import SwiftUI

/// 推荐偏好设置页（2026-12-05 重做：大类 → 细分从属）。
///
/// 交互：
///   · 大类**单选**：点一个新的，旧大类和它的细分一起清掉；
///   · 细分跟着当前大类换列表，可多选；不属于当前大类的细分不会出现在这里；
///   · 什么都不选 = 全部热门，首页保持原样。
struct RecommendPrefsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = RecommendPrefs.selected

    /// 当前大类（单选）
    private var currentMajor: String? {
        RecommendPrefs.majors.first { selected.contains($0) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    tagSection(title: "大类（选一个）", tags: RecommendPrefs.majors, isMajor: true)

                    if let major = currentMajor {
                        tagSection(title: "「\(major)」的细分（可多选）",
                                   tags: RecommendPrefs.subs(for: major), isMajor: false)
                    } else {
                        Text("先选一个大类，这里会列出属于它的小类。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, Layout.hPadding)
                    }

                    Text("选了大类，首页会按这个类型出内容（标题写着「为你推荐 · …」）；细分用来把口味收得更窄。换大类会自动清掉不属于新大类的细分。不选 = 全部热门。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Layout.hPadding)
                }
                .padding(.vertical, Layout.sectionSpacing)
            }
            .navigationTitle("推荐偏好")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { selected.removeAll() }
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
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: Layout.hitTarget)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.accent)
        .padding(.horizontal, Layout.hPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    @ViewBuilder
    private func tagSection(title: String, tags: [String], isMajor: Bool) -> some View {
        VStack(alignment: .leading, spacing: Layout.titleGap) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, Layout.hPadding)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                      alignment: .leading, spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    chip(tag, isMajor: isMajor)
                }
            }
            .padding(.horizontal, Layout.hPadding)
        }
    }

    /// 一个题材 chip
    private func chip(_ tag: String, isMajor: Bool) -> some View {
        let on = selected.contains(tag)
        let fill: Color = on
            ? (isMajor ? Theme.accent.opacity(0.28) : Theme.accent.opacity(0.16))
            : Layout.cardFill
        return Button {
            toggle(tag)
        } label: {
            Text(tag)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(Capsule().fill(fill))
                .overlay(
                    Capsule().stroke(on ? Theme.accent : Color.secondary.opacity(0.22), lineWidth: 1)
                )
                .foregroundStyle(on ? Theme.accent : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag)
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
