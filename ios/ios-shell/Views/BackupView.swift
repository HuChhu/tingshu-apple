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
                Text("包含收藏、最近播放、播放进度、设置。不含登录状态（Cookie）、音频缓存和下载记录 —— 这些和设备绑定，换机后请重新登录/下载。")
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
                Text("导入是**合并**：只补充本机没有的收藏/记录/进度；同一本书保留本机较新的进度；本机改过的设置不会被覆盖。")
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
            Text("收藏 \(c.favorites) 本 · 最近播放 \(c.recents) 条 · 进度 \(c.progress) 本。合并导入，不会覆盖本机已有数据。")
        }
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
        // 书架/首页的收藏封面与列表重读
        NotificationCenter.default.post(name: .favCoversUpdated, object: nil)
        var parts: [String] = []
        parts.append("收藏新增 \(r.favoriteAdded) 本、已存在 \(r.favoriteSkipped) 本")
        parts.append("最近 +\(r.recentAdded) / 更新 \(r.recentUpdated)")
        parts.append("进度 +\(r.progressAdded) / 更新 \(r.progressUpdated)")
        parts.append(r.settingsApplied ? "设置已补全默认项" : "设置保留本机")
        lastResult = parts.joined(separator: "；")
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
