import SwiftUI

/// 源管理（2026-11-29 多书源）：
///   · 启用 = 搜索用，可同时开多个，搜索时所有启用源并发查，结果标明来源；
///   · 主页源 = 发现页 / 分类页用，恰好一个。
struct SourcesView: View {

    @State private var all: [SharedBridge.SourceItem] = []
    @State private var enabledIds: Set<String> = SourceSettings.enabled
    @State private var homeId: String = SourceSettings.defaultHome
    @State private var filter: SourceFilter = .all

    enum SourceFilter: String, CaseIterable {
        case all = "全部"
        case native = "原生"
        case template = "模板站"
        case login = "需登录"
    }

    /// 已启用的源（按源清单顺序），主页源只能从这里选
    private var enabledSources: [SharedBridge.SourceItem] {
        all.filter { enabledIds.contains($0.id) }
    }

    private var shown: [SharedBridge.SourceItem] {
        switch filter {
        case .all: return all
        case .native: return all.filter { $0.kind == "native" }
        case .template: return all.filter { $0.kind == "template" }
        case .login: return all.filter { $0.kind == "login" }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用的源会同时参与搜索，结果会标明来源。")
                        Text("发现页和分类页只用主页源。")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Section {
                    homeRow
                } header: {
                    Text("主页源（发现 / 分类）")
                }

                Section {
                    HStack(spacing: 8) {
                        Button("全选") {
                            guard !all.isEmpty else { return }
                            SourceSettings.setEnabled(Set(all.map { $0.id }))
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button("清空") {
                            SourceSettings.setEnabled([])
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button("恢复默认") {
                            SourceSettings.setEnabled(SourceSettings.defaultEnabled)
                        }
                        .buttonStyle(GlassButtonStyle(prominent: true))
                    }
                    .frame(maxWidth: .infinity)
                } header: {
                    Text("批量操作")
                } footer: {
                    if enabledIds.isEmpty {
                        Text("一个源都没启用，这样搜不到任何书。")
                            .foregroundStyle(Theme.accent)
                    }
                }

                Section {
                    Picker("筛选", selection: $filter) {
                        ForEach(SourceFilter.allCases, id: \.self) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    ForEach(shown, id: \.id) { src in
                        sourceRow(src)
                    }
                } header: {
                    Text("已启用 \(enabledIds.count) / \(all.count)")
                } footer: {
                    Text("源来自第三方站点，稳定性与本 App 无关。关了不影响已收藏的书。")
                }
            }
            .navigationTitle("源管理")
            .onAppear { reload() }
            .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
                reload()
            }
        }
    }

    // MARK: - 主页源

    /// 主页源名字：先查本页缓存的源清单，查不到再走 SourceSettings.displayName
    private var homeName: String {
        let norm = SourceSettings.normalize(homeId)
        if let hit = all.first(where: { $0.id == norm }) { return hit.name }
        return SourceSettings.displayName(norm)
    }

    private var homeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "house.fill")
                .foregroundStyle(Theme.accent)
                .frame(width: 24)
            Text("主页源")
            Spacer()
            Menu {
                if enabledSources.isEmpty {
                    Text("没有启用的源")
                } else {
                    ForEach(enabledSources, id: \.id) { src in
                        Button(src.name) {
                            SourceSettings.setHome(src.id)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(homeName)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                }
                .font(.subheadline)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: Layout.radiusImage, style: .continuous)
                        .fill(.ultraThinMaterial)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Layout.radiusImage, style: .continuous)
                        .stroke(Color.secondary.opacity(0.15), lineWidth: 0.5)
                )
            }
            .disabled(enabledSources.isEmpty)
        }
    }

    // MARK: - 源行

    private func sourceRow(_ src: SharedBridge.SourceItem) -> some View {
        HStack(spacing: 12) {
            Image(systemName: SourceStyle.icon(for: src.kind))
                .foregroundStyle(SourceStyle.color(for: src.kind))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(src.name).font(.body)
                    Text(SourceStyle.badge(for: src.kind))
                        .font(.caption2)
                        .foregroundStyle(SourceStyle.color(for: src.kind))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule(style: .continuous)
                                .fill(SourceStyle.color(for: src.kind).opacity(0.14))
                        )
                }
                HStack(spacing: 6) {
                    Text(src.desc)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let health = SourceSpeed.healthLabel(sourceId: src.id) {
                        Text(health)
                            .font(.caption2)
                            .foregroundStyle(health == "健康" ? Color.green : (health == "冷却中" ? Color.orange : Color.secondary))
                    }
                }
                Text(src.capabilityText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { enabledIds.contains(src.id) },
                set: { on in setEnabled(src.id, on) }
            ))
            .labelsHidden()
        }
    }

    // MARK: - 状态

    /// 开关落下立刻写盘并刷新本页；SourceSettings 会发通知，别的页面自己监听
    private func setEnabled(_ id: String, _ on: Bool) {
        SourceSettings.setEnabled(id, on)
        reload()
    }

    private func reload() {
        all = SharedBridge.allSources()
        enabledIds = SourceSettings.enabled
        homeId = SourceSettings.homeSourceId
    }
}
