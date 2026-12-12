import SwiftUI
import UniformTypeIdentifiers

/// B3：备份与恢复页。导出 JSON、导入时先给摘要确认，再合并（不覆盖本机数据）。
struct BackupView: View {
    @State private var exporting = false
    @State private var importing = false
    @State private var document: BackupDocument?
    @State private var pending: BackupManager.Payload?
    @State private var showConfirm = false
    @State private var alert: BackupAlert?
    @State private var lastResult: String?
    /// 自动快照清单（进页面时读一次；手动备份后刷新）
    @State private var autoSnapshots: [BackupManager.Snapshot] = []
    @State private var showRestoreAuto = false

    /// 自动备份时间：只到分钟，列表里够用
    private static func dayText(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }

    var body: some View {
        List {
            Section {
                Button {
                    exportBackup()
                } label: {
                    Label("导出备份", systemImage: "square.and.arrow.up")
                        .frame(minHeight: DS.hitTarget)
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .center)
            } header: {
                Text("导出")
            } footer: {
                Text("包含收藏、最近播放、播放进度、设置，以及书签、关注的主播、推荐题材偏好、每本书的播放配置、收听时长统计、不感兴趣。不含登录状态（Cookie）、音频缓存和下载记录 —— 这些和设备绑定，换机后请重新登录/下载。")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }

            Section {
                Button {
                    importing = true
                } label: {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                        .frame(minHeight: DS.hitTarget)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, alignment: .center)
            } header: {
                Text("恢复")
            } footer: {
                Text("导入是**合并**：只补充本机没有的收藏/记录/进度/书签/关注/偏好/单书配置/收听统计；同一本书保留本机较新的进度；本机改过的设置不会被覆盖。")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }

            Section {
                if let latest = autoSnapshots.first {
                    Text("最近一份：" + Self.dayText(latest.date) + "（共 \(autoSnapshots.count) 份）")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                } else {
                    Text("还没有自动备份。App 每次退到后台会自动存一份（10 分钟内只存一次）。")
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    // 【2026-12-11】手动「立即备份」走 BackupManager 的串行入口：
                    // 写快照 + 同步清理都在 autoQueue 上，不卡主线程，
                    // 也不会和进后台的自动快照抢目录；await 回来时清理已经做完，清单自己再读一遍。
                    Task {
                        let url = await BackupManager.autoSnapshotAsync(force: true)
                        let list = BackupManager.snapshots()
                        await MainActor.run {
                            autoSnapshots = list
                            // 【包 D】nil = 空数据 / 间隔内 / 写盘失败：以前不看返回值一律提示
                            // 「已保存一份自动备份」—— 磁盘写失败也报成功（假成功）。
                            if url == nil {
                                alert = BackupAlert(title: "备份失败",
                                                    message: "当前没有可备份的数据，或写入失败")
                            } else {
                                lastResult = "已保存一份自动备份（保留最近 \(BackupManager.autoKeepCount) 份）"
                            }
                        }
                    }
                } label: {
                    Label("立即备份一份", systemImage: "clock.arrow.circlepath")
                        .frame(minHeight: DS.hitTarget)
                }
                .buttonStyle(.bordered)
                Button {
                    showRestoreAuto = true
                } label: {
                    Label("恢复最近自动备份", systemImage: "arrow.counterclockwise")
                        .frame(minHeight: DS.hitTarget)
                }
                .buttonStyle(.bordered)
                .disabled(autoSnapshots.isEmpty)
            } header: {
                Text("自动备份（本机）")
            } footer: {
                Text("存在本机 App 数据目录里，不联网、不需要账号；保留最近 \(BackupManager.autoKeepCount) 份。恢复与导入一样是合并：只补本机没有的，不覆盖较新的进度。")
                    .font(DS.Font.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }

            if let lastResult {
                Section("上次导入结果") {
                    Text(lastResult)
                        .font(DS.Font.footnote)
                        .foregroundStyle(DS.Palette.onSurface)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .task { autoSnapshots = BackupManager.snapshots() }
        .confirmationDialog("恢复最近一份自动备份？", isPresented: $showRestoreAuto, titleVisibility: .visible) {
            Button("恢复并合并") {
                // 【包 D】读盘 + 解码 + 合并整条链在 autoQueue 上（await），不卡主线程。
                Task {
                    let summary = await BackupManager.restoreLatestSnapshot()
                    let list = BackupManager.snapshots()
                    await MainActor.run {
                        if let r = summary {
                            lastResult = "自动备份已合并：" + Self.mergeReceipt(r)
                        } else {
                            alert = BackupAlert(title: "恢复失败", message: "自动备份文件读不出来，可能已被系统清理。")
                        }
                        autoSnapshots = list
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只补本机没有的收藏/记录/书签/关注/偏好/单书配置/收听统计；同一本书保留较新的进度。")
        }
        .modifier(MiniBarSpacerModifier())
        .fileExporter(isPresented: $exporting,
                      document: document,
                      contentType: .json,
                      defaultFilename: BackupManager.suggestedFilename()) { result in
            if case .failure(let error) = result, !isCancelled(error) {
                alert = BackupAlert(title: "导出失败", message: error.localizedDescription)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
        .alert(item: $alert) { a in
            Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("好")))
        }
        .confirmationDialog("导入这份备份？", isPresented: $showConfirm,
                            titleVisibility: .visible, presenting: pending) { p in
            Button("合并导入") { merge(p) }
            Button("取消", role: .cancel) { pending = nil }
        } message: { p in
            let c = BackupManager.counts(of: p)
            Text("收藏 \(c.favorites) 本 · 最近播放 \(c.recents) 条 · 进度 \(c.progress) 本\n"
                 + Self.extraCountsLine(c)
                 + "\n合并导入，不会覆盖本机已有数据。")
        }
    }

    /// 新增 6 类资产的一行式计数（导入确认弹窗用）
    private static func extraCountsLine(_ c: BackupManager.Counts) -> String {
        let stats = c.listeningStats > 0 ? "有" : "无"
        return "书签 \(c.bookmarks) 条 · 关注 \(c.followedAnchors) 位 · 偏好 \(c.recommendPrefs) 项 · 单书配置 \(c.albumPlaybacks) 本 · 收听统计 \(stats) · 不感兴趣 \(c.dislikes) 本"
    }

    /// 合并回执（手动导入 / 恢复最近自动备份共用）
    private static func mergeReceipt(_ r: BackupManager.MergeSummary) -> String {
        var parts: [String] = []
        parts.append("收藏新增 \(r.favoriteAdded) 本、已存在 \(r.favoriteSkipped) 本")
        parts.append("最近 +\(r.recentAdded) / 更新 \(r.recentUpdated)")
        parts.append("进度 +\(r.progressAdded) / 更新 \(r.progressUpdated)")
        parts.append(r.settingsApplied ? "设置已补全默认项" : "设置保留本机")
        parts.append("书签 +\(r.bookmarkAdded) / 已存在 \(r.bookmarkSkipped)")
        parts.append("关注 +\(r.followedAnchorAdded) / 已存在 \(r.followedAnchorSkipped)")
        parts.append(r.recommendPrefsApplied ? "偏好已采用" : "偏好保留本机")
        parts.append("单书配置 +\(r.albumPlaybackAdded) / 更新 \(r.albumPlaybackUpdated)")
        parts.append(r.listeningStatsMerged ? "收听统计已合并" : "收听统计保留本机")
        parts.append("不感兴趣 +\(r.dislikeAdded) 本")
        return parts.joined(separator: "；")
    }

    // MARK: - 导出

    private func exportBackup() {
        do {
            let data = try BackupManager.encode(BackupManager.makePayload())
            document = BackupDocument(data: data)
            exporting = true
        } catch {
            alert = BackupAlert(title: "导出失败", message: error.localizedDescription)
        }
    }

    // MARK: - 导入

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                let payload = try BackupManager.decode(data)
                pending = payload
                showConfirm = true
            } catch {
                alert = BackupAlert(title: "导入失败", message: error.localizedDescription)
            }
        case .failure(let error):
            if !isCancelled(error) {
                alert = BackupAlert(title: "导入失败", message: error.localizedDescription)
            }
        }
    }

    private func merge(_ p: BackupManager.Payload) {
        let r = BackupManager.merge(p)
        // 收藏封面 / 情绪区的重算通知由 `BackupManager.merge` 末尾统一发（包 D），这里不再重复发
        lastResult = Self.mergeReceipt(r)
        pending = nil
        alert = BackupAlert(title: "导入完成", message: lastResult ?? "")
    }

    /// 用户点取消也会走 failure（CocoaError.userCancelled），不弹错误
    private func isCancelled(_ error: Error) -> Bool {
        (error as NSError).code == NSUserCancelledError
    }
}

private struct BackupAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

/// fileExporter 的 JSON 文档包装。
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
