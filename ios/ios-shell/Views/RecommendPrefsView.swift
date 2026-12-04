import SwiftUI

/// 推荐偏好设置页（2026-11-30 新增）。
///
/// 只做一件事：勾题材 → 保存 → 通知首页按新口味重拉。
/// 不选任何标签 = 全部热门，保持原来的官方推荐流，所以新用户直接点保存也不会有副作用。
struct RecommendPrefsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<String> = RecommendPrefs.selected

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    ForEach(RecommendPrefs.groups) { group in
                        VStack(alignment: .leading, spacing: Layout.titleGap) {
                            Text(group.title)
                                .font(.headline)
                                .padding(.horizontal, Layout.hPadding)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)],
                                      alignment: .leading, spacing: 8) {
                                ForEach(group.tags, id: \.self) { tag in
                                    chip(tag)
                                }
                            }
                            .padding(.horizontal, Layout.hPadding)
                        }
                    }
                    Text("不选 = 全部热门。选了会按标签搜「最火的」，每次下拉刷新轮换 2 个标签。")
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

    /// 一个题材 chip：选中用主题色描边 + 淡底，不选中用卡片底
    private func chip(_ tag: String) -> some View {
        let on = selected.contains(tag)
        return Button {
            if on {
                selected.remove(tag)
            } else {
                selected.insert(tag)
            }
        } label: {
            Text(tag)
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity)
                .frame(height: 34)
                .background(
                    Capsule().fill(on ? Theme.accent.opacity(0.16) : Layout.cardFill)
                )
                .overlay(
                    Capsule().stroke(on ? Theme.accent : Color.secondary.opacity(0.22), lineWidth: 1)
                )
                .foregroundStyle(on ? Theme.accent : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tag)
    }
}
