import SwiftUI
import UIKit
import Foundation
import UniformTypeIdentifiers

/// 「我的」= 唯一的设置入口页：只放一屏能扫完的目录，不平铺任何表单。
/// 高频入口直接露（听书统计 / 书源管理 / 关注的主播 / 备份与恢复 / 重置推荐口味 / 运行日志 / 版本）；
/// 低频表单收成四个二级页（播放设置 / 外观与玻璃 / 音效 / 缓存与自动缓存），纯信息收进「关于」页。
/// 原「我的 → 设置」二级页整段并入后删除：同一件事原来两套入口，现在只剩一套。
struct MineView: View {
    // 初值不要在主线程扫盘：Root 每秒因播放位置重建 MineView，会每秒遍历缓存/日志目录
    @State private var cacheBytes: Int64 = 0
    @State private var logBytes: Int64 = 0
    /// 正在后台扫盘；每轮重扫 seq +1，只有最新一轮的结果写回
    @State private var diskStatsLoading = false
    @State private var diskStatsSeq = 0
    /// 「听书统计」那一行要显示的今日时长
    @State private var listeningStats = LocalStore.loadListeningStats()
    /// 「重置推荐口味」的二次确认弹窗（不可逆操作：点一下先问，不再用长按按钮）
    @State private var showTasteResetConfirm = false

    var body: some View {
        NavigationStack {
            List {
                directorySections
            }
            // 【FK】页面级底部占位：List 所在的这一层
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .modifier(MiniBarSpacerModifier())
            .navigationTitle("我的")
            // Y2：Tab 根不透明底
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .onAppear {
                reloadDiskStats()
                listeningStats = LocalStore.loadListeningStats()
            }
            // 下拉刷新：强制重扫一次（不等还在飞的那一轮）
            .refreshable {
                reloadDiskStats(force: true)
            }
            // 清空缓存 / 删掉某张专辑的缓存后，目录页的尾值跟着重读
            .onReceive(NotificationCenter.default.publisher(for: .audioCacheCleared)) { _ in
                reloadDiskStats(force: true)
            }
            .confirmationDialog("重置推荐口味？", isPresented: $showTasteResetConfirm, titleVisibility: .visible) {
                Button("重置", role: .destructive) { TagStore.resetTaste() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("「不感兴趣」的书和你选的题材偏好会全部清空，首页推荐回到默认。收藏、播放进度和下载不受影响。重置后无法撤销。")
            }
        }
    }

    // MARK: - 目录（11 行，一屏扫完）

    /// 内容与服务（方案 §3.6：首屏最多 5 个入口；收藏/历史已在书架，这里不重复）
    @ViewBuilder
    private var directorySections: some View {
        Section {
            // [2026-12-02 真机反馈 排版] 原来 section 标题和行标题都叫「听书统计」，重复且显乱。
            // 去掉重复标题，改成「今日 X」跟在行尾，和「缓存 77.5 MB」同一套尾值样式。
            NavigationLink {
                ListeningStatsPage()
            } label: {
                HStack(spacing: 12) {
                    Label("听书统计", systemImage: "chart.bar.xaxis")
                        .labelStyle(.titleAndIcon)
                    Spacer(minLength: 8)
                    Text("今日 " + LocalStore.humanDuration(listeningStats.todayMs)).monospacedDigit()
                        .font(DS.Font.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            NavigationLink {
                SourcesView()
            } label: {
                Label("书源管理", systemImage: "antenna.radiowaves.left.and.right")
            }
            // 关注的主播：用户自己攒的东西，放在内容与服务里，不和收藏/历史抢书架。
            // 书签已并入书架（书架 → 书签页签），这里不再重复入口。
            NavigationLink {
                FollowedAnchorsView()
            } label: {
                Label("关注的主播", systemImage: "person.2")
            }
            // 【H5】本地音频：手机里已有的音频文件（自己下的评书/小说）导入进来听。
            NavigationLink {
                LocalImportPage()
            } label: {
                Label("本地音频", systemImage: "folder.badge.plus")
            }
        } header: {
            MineSectionHeader(title: "内容与服务")
        }

        Section {
            NavigationLink {
                PlaybackSettingsPage()
            } label: {
                Label("播放设置", systemImage: "play.circle")
            }
            NavigationLink {
                AppearanceSettingsPage()
            } label: {
                Label("外观与玻璃", systemImage: "paintpalette")
            }
            NavigationLink {
                AudioEffectSettingsPage()
            } label: {
                Label("音效", systemImage: "waveform")
            }
            NavigationLink {
                CacheSettingsPage()
            } label: {
                HStack {
                    Label("缓存与自动缓存", systemImage: "internaldrive")
                    Spacer()
                    Text(diskStatsLoading ? "统计中…" : AudioCache.humanSize(cacheBytes))
                        .monospacedDigit().font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
        } header: {
            MineSectionHeader(title: "设置")
        }

        Section {
            NavigationLink {
                BackupView()
            } label: {
                Label("备份与恢复", systemImage: "externaldrive")
            }
            // 【发现页审计 3.5】口味数据（不感兴趣 + 题材偏好）以前没有清理入口
            Button(role: .destructive) {
                showTasteResetConfirm = true
            } label: {
                Text("重置推荐口味")
                    .foregroundStyle(DS.Palette.error)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            MineSectionHeader(title: "数据")
        } footer: {
            Text("备份导出收藏/最近播放/进度/设置，以及书签、关注的主播、题材偏好、单书播放配置、收听统计、不感兴趣；导入是合并，不会覆盖本机数据；不含登录状态、缓存、下载。")
                .font(.caption2)
        }

        Section {
            NavigationLink {
                LogViewerPage()
            } label: {
                HStack {
                    Label("运行日志", systemImage: "doc.text.magnifyingglass")
                    Spacer()
                    Text(byteText(logBytes)).monospacedDigit().foregroundStyle(DS.Palette.onSurfaceVariant).font(.caption)
                }
            }
            NavigationLink {
                AboutPage()
            } label: {
                HStack {
                    Label("关于", systemImage: "info.circle")
                    Spacer()
                    Text(Bundle.main.versionText).monospacedDigit().foregroundStyle(DS.Palette.onSurfaceVariant).font(.caption)
                }
            }
        } header: {
            MineSectionHeader(title: "支持")
        } footer: {
            Text("闪退或播放出错时导出日志；分享前请检查隐私信息。")
                .font(.caption2)
        }
    }

    /// 后台扫盘：缓存目录 / 日志目录都不放主线程（totalBytes 是整目录递归遍历）。
    /// 结果只在主线程写回；seq 落后于最新一轮的丢弃。默认合并并发调用，
    /// force = true 时即使上一轮还在飞也再起一轮（清缓存 / 下拉刷新必须拿到新数）。
    private func reloadDiskStats(force: Bool = false) {
        if !force && diskStatsLoading { return }
        diskStatsSeq += 1
        let seq = diskStatsSeq
        diskStatsLoading = true
        Task.detached(priority: .utility) {
            let cache = AudioCache.totalBytes()
            let log = CrashLog.totalBytes
            await MainActor.run {
                guard seq == diskStatsSeq else { return }
                cacheBytes = cache
                logBytes = log
                diskStatsLoading = false
            }
        }
    }

    private func byteText(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

/// 统一的段头：自带 surfaceDim 底。
/// plain 列表的段头会吸顶，透明底会让滚到它下面的行从字底下透出来，所以每一段都自己垫一层。
/// 「我的」和它的二级页只用这一种段头，不再和系统默认段头混着用。
private struct MineSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PanelRow.leading)
            .background(DS.Palette.surfaceDim)
            .listRowInsets(EdgeInsets())
    }
}

// MARK: - ① 播放设置

/// 快进快退 / 倍速 / 跳过 / 恢复播放后退。
/// 每个控件写的都是同一份 PlayPrefs，改完立刻存，没有保存按钮。
struct PlaybackSettingsPage: View {
    /// 播放偏好会被别的页面改（播放面板的倍速/跳过/睡眠定时、备份恢复）：
    /// 进页重读一次，别拿本页的旧副本把新值写回去
    @State private var prefs = LocalStore.loadPlayPrefs()

    var body: some View {
        List {
            Section {
                Picker("快进快退秒数", selection: Binding(
                    get: { prefs.seekSeconds },
                    set: { prefs.seekSeconds = $0; LocalStore.savePlayPrefs(prefs) }
                )) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) 秒").monospacedDigit().tag($0) }
                }
            } header: {
                MineSectionHeader(title: "快进快退")
            }

            Section {
                HStack {
                    Text("默认倍速")
                    Spacer()
                    Text(String(format: "%.2fx", prefs.defaultSpeed))
                        .foregroundStyle(DS.Palette.onSurfaceVariant).monospacedDigit()
                }
                Slider(value: Binding(
                    get: { prefs.defaultSpeed },
                    set: { prefs.defaultSpeed = $0; LocalStore.savePlayPrefs(prefs) }
                ), in: 0.5...3.0, step: 0.05)
                Toggle("所有专辑用同一倍速", isOn: Binding(
                    get: { prefs.useGlobalSpeed },
                    set: { prefs.useGlobalSpeed = $0; LocalStore.savePlayPrefs(prefs) }
                ))
            } header: {
                MineSectionHeader(title: "倍速")
            }

            Section {
                Stepper("片头 \(prefs.defaultSkipIntroSec) 秒",
                        value: Binding(get: { prefs.defaultSkipIntroSec },
                                       set: { prefs.defaultSkipIntroSec = $0; LocalStore.savePlayPrefs(prefs) }),
                        in: 0...300, step: 5)
                Stepper("片尾 \(prefs.defaultSkipOutroSec) 秒",
                        value: Binding(get: { prefs.defaultSkipOutroSec },
                                       set: { prefs.defaultSkipOutroSec = $0; LocalStore.savePlayPrefs(prefs) }),
                        in: 0...300, step: 5)
                Toggle("按专辑独立设置", isOn: Binding(
                    get: { !prefs.useGlobalSkip },
                    set: { prefs.useGlobalSkip = !$0; LocalStore.savePlayPrefs(prefs) }
                ))
            } header: {
                MineSectionHeader(title: "跳过")
            }

            Section {
                Picker("恢复播放后退", selection: Binding(
                    get: { prefs.resumeRewindSeconds },
                    set: { prefs.resumeRewindSeconds = $0; LocalStore.savePlayPrefs(prefs) }
                )) {
                    Text("关闭").tag(0)
                    // 默认值是 15（LocalStore），Picker 必须包含它，否则选中态空白、无法回选
                    ForEach([3, 5, 10, 15], id: \.self) { Text("后退 \($0) 秒").monospacedDigit().tag($0) }
                }
            } header: {
                MineSectionHeader(title: "恢复播放")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("播放设置")
        .onAppear { prefs = LocalStore.loadPlayPrefs() }
    }
}

// MARK: - ② 外观与玻璃

/// 实验玻璃开关 + 四套配色。选中即生效，不需要保存按钮。
struct AppearanceSettingsPage: View {
    /// 【P1】实验性真液态玻璃（Metal layerEffect）。默认关：每帧多次纹理采样，滚动会掉帧。
    @AppStorage("ting.glass.experimental.v1") private var glassExperimental = false
    @ObservedObject private var themeStore = ThemeStore.shared

    var body: some View {
        List {
            // 【2.7.1 P0】只在系统真的支持 iOS 26 原生液态玻璃时才渲染这一段：
            // iOS 17–25 上这个开关没有任何效果（旧版会开出一块 90% 纯黑死块），不该出现。
            if LiquidGlassNative.isSupported {
            Section {
                Toggle(isOn: $glassExperimental) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("真液态玻璃（实验）")
                        Text("仅 iOS 26 原生液态玻璃生效：底部 dock 与迷你条改用系统原生玻璃（实时折射）。画面更好看，但滚动时更吃 GPU；卡顿就关掉。")
                            .font(.caption)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
            } header: {
                MineSectionHeader(title: "玻璃")
            }
            }

            Section {
                ForEach(AppTheme.allCases) { t in
                    Button {
                        themeStore.key_ = t.rawValue
                    } label: {
                        HStack(spacing: 14) {
                            // 色块预览：直接用该主题的自适应色
                            Circle()
                                .fill(t.color)
                                .frame(width: 28, height: 28)
                                // 色环是"分隔功能"不是廉价边框：保留 0.5pt，但颜色走令牌
                                .overlay(Circle().strokeBorder(DS.Palette.outline, lineWidth: 0.5))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).foregroundStyle(DS.Palette.onSurface)
                                Text(t.subtitle).font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                            }
                            Spacer()
                            if themeStore.theme == t {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .accessibilityLabel(t.name)
                }
            } header: {
                MineSectionHeader(title: "配色")
            } footer: {
                Text("播放页是深色界面，配色会自动换成浅色版本，保证图标清晰。")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("外观与玻璃")
    }
}

// MARK: - ③ 音效

/// 当前音效 / 内置音效 / 音效质量。
/// [回归E R1] DSP 整套做好了却没有任何 UI 入口，用户永远只能听原声；这里给一个最朴素的入口。
struct AudioEffectSettingsPage: View {
    var body: some View {
        List {
            Section {
                // [审查3 R1] 正在用喜马音效时，下面的 preset 会返回 .original，
                // 只显示 Picker 会让用户以为"没开音效"，在 Picker 上动一下还会把它清掉。
                // 这里先给一行真实状态。
                if let xid = AudioEffects.shared.currentXmlyId {
                    HStack {
                        Text("当前音效")
                        Spacer()
                        Text(XmlyEffects.preset(id: xid)?.name ?? ("喜马音效 " + xid))
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }
                Picker("内置音效", selection: Binding(
                    get: { Player.shared.audioEffectPreset },
                    set: { Player.shared.setAudioEffectPreset($0) }
                )) {
                    ForEach(AudioEffectPreset.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                // 引擎早就有 IRQuality（4096/2048 taps）和持久化，但一直没有入口 —— 这里补上
                Picker("音效质量", selection: Binding(
                    get: { AudioEffects.shared.irQuality },
                    set: { AudioEffects.shared.setIRQuality($0) }
                )) {
                    Text("标准").tag(AudioEffects.IRQuality.standard)
                    Text("高").tag(AudioEffects.IRQuality.high)
                }
            } header: {
                MineSectionHeader(title: "音效")
            } footer: {
                Text("原声 = 不做任何处理。切到其它预设会实时生效，只影响听感，不改音频文件。\n音效质量只影响带官方 IR 的音效（08/13/14）：「高」用满 4096 taps，混响尾巴更完整，CPU 大约翻倍；老机型建议「标准」。")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("音效")
    }
}

// MARK: - ④ 缓存与自动缓存

/// 已用空间 / 清除所有音频缓存 / 按专辑明细 / 自动缓存 5 行。
struct CacheSettingsPage: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // 初值不要在主线程扫盘：totalBytes 是整目录递归遍历
    @State private var cacheBytes: Int64 = 0
    /// 正在后台扫盘；每轮重扫 seq +1，只有最新一轮的结果写回
    @State private var diskStatsLoading = false
    @State private var diskStatsSeq = 0
    /// 按专辑的缓存明细：目录名是哈希，用 knownBookUrls() 反查成书名
    @State private var cacheEntries: [LocalStore.CacheEntry] = []
    @State private var autoCacheNext = AudioCache.loadSettings().autoCacheNext
    @State private var maxPerBook = AudioCache.loadSettings().maxEpisodesPerBook
    @State private var maxTotalMB = AudioCache.loadSettings().maxTotalMB
    @State private var wifiOnly = AudioCache.loadSettings().wifiOnly
    @State private var frequency = AudioCache.loadSettings().frequency
    /// 「清除所有音频缓存」的二次确认弹窗（不可逆操作：点一下先问，不再用长按按钮）
    @State private var showClearConfirm = false

    var body: some View {
        List {
            Section {
                LabeledContent("已用空间", value: diskStatsLoading ? "统计中…" : AudioCache.humanSize(cacheBytes))
                // 【2026-12-10】不可逆（缓存删了就没了）：点一下先弹二次确认
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Text("清除所有音频缓存")
                        .foregroundStyle(DS.Palette.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // 扫盘结果回来之前不知道有没有缓存：不能按 0 判定，
                // 否则用户会看到「当前没有缓存音频」闪一下再跳成真实数字
                .disabled(diskStatsLoading || cacheBytes == 0)
                if diskStatsLoading {
                    Text("正在统计缓存占用…").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                } else if cacheBytes == 0 {
                    Text("当前没有缓存音频。播放时开启「自动缓存」会把接下来几集存到本机。")
                        .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            } header: {
                MineSectionHeader(title: "缓存")
            } footer: {
                Text("清除后不影响收藏与播放进度，下次播放会重新下载。")
                    .font(.caption2)
            }

            if !cacheEntries.isEmpty {
                Section {
                    ForEach(cacheEntries) { e in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title).font(.body).lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                                Text("\(e.files) 个文件").font(.caption2).monospacedDigit().foregroundStyle(DS.Palette.onSurfaceVariant)
                            }
                            Spacer()
                            Text(AudioCache.humanSize(e.bytes))
                                .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant).monospacedDigit()
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                AudioCache.removeDir(named: e.id)
                                reload(force: true)
                                // 目录页的「缓存 77.5 MB」尾值和书架/专辑页的缓存角标跟着刷新
                                NotificationCenter.default.post(name: .audioCacheCleared, object: nil)
                            } label: { Label("删除", systemImage: "trash") }
                        }
                    }
                } header: {
                    MineSectionHeader(title: "按专辑")
                }
            }

            Section {
                Toggle("播放时缓存后续章节", isOn: $autoCacheNext)
                    .onChange(of: autoCacheNext) { _, v in
                        var s = AudioCache.loadSettings(); s.autoCacheNext = v; AudioCache.saveSettings(s)
                    }
                Stepper("每本书最多 \(maxPerBook) 集", value: $maxPerBook, in: 1...50)
                    .onChange(of: maxPerBook) { _, v in
                        var s = AudioCache.loadSettings(); s.maxEpisodesPerBook = v; AudioCache.saveSettings(s)
                    }
                Stepper("缓存总上限 \(maxTotalMB) MB", value: $maxTotalMB, in: 100...2000, step: 100)
                    .onChange(of: maxTotalMB) { _, v in
                        var s = AudioCache.loadSettings(); s.maxTotalMB = v; AudioCache.saveSettings(s)
                    }
                Toggle("只在 WiFi 下缓存", isOn: $wifiOnly)
                    .onChange(of: wifiOnly) { _, v in
                        var s = AudioCache.loadSettings(); s.wifiOnly = v; AudioCache.saveSettings(s)
                    }
                Picker("缓存频率", selection: $frequency) {
                    Text("省电").tag(0)
                    Text("标准").tag(1)
                    Text("激进").tag(2)
                }
                .onChange(of: frequency) { _, v in
                    var s = AudioCache.loadSettings(); s.frequency = v; AudioCache.saveSettings(s)
                }
            } header: {
                MineSectionHeader(title: "自动缓存")
            } footer: {
                Text("新建缓存按这里设置清理，已有缓存下次播放时再按新值收敛。")
                    .font(.caption2)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("缓存与自动缓存")
        .onAppear {
            reload()
            // 缓存设置会被别的页面改（备份恢复）：进页重读一次，别拿本页的旧副本把新值写回去
            let s = AudioCache.loadSettings()
            autoCacheNext = s.autoCacheNext
            maxPerBook = s.maxEpisodesPerBook
            maxTotalMB = s.maxTotalMB
            wifiOnly = s.wifiOnly
            frequency = s.frequency
        }
        // 下拉刷新：强制重扫一次（不等还在飞的那一轮）
        .refreshable { reload(force: true) }
        .confirmationDialog("清除所有音频缓存？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清除缓存", role: .destructive) {
                AudioCache.clearAll()
                // force：清完必须拿到清完之后的数，不能被还在飞的那一轮旧结果盖回去
                reload(force: true)
                // 目录页的「缓存 77.5 MB」尾值和书架/专辑页的缓存角标跟着刷新
                NotificationCenter.default.post(name: .audioCacheCleared, object: nil)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已下载的音频会全部删除，无法恢复。收藏、播放进度和下载记录不受影响，下次播放会重新下载。")
        }
    }

    /// 后台扫盘：缓存目录与按专辑明细都不放主线程（totalBytes / listDirs 是整目录递归遍历）。
    /// 结果只在主线程写回；seq 落后于最新一轮的丢弃。默认合并并发调用，
    /// force = true 时即使上一轮还在飞也再起一轮（清缓存 / 删专辑 / 下拉刷新必须拿到新数）。
    private func reload(force: Bool = false) {
        if !force && diskStatsLoading { return }
        diskStatsSeq += 1
        let seq = diskStatsSeq
        diskStatsLoading = true
        Task.detached(priority: .utility) {
            let cache = AudioCache.totalBytes()
            // 按专辑明细：把磁盘目录还原成「书名」—— 目录名是 hash，用收藏/最近/进度里记过的 bookUrl 反查
            var byName: [String: (bookUrl: String, title: String)] = [:]
            for k in LocalStore.knownBookUrls() {
                byName[AudioCache.stableName(k.bookUrl)] = (k.bookUrl, k.title)
            }
            var entries: [LocalStore.CacheEntry] = []
            for d in AudioCache.listDirs() {
                let hit = byName[d.dirName]
                // 反查不到书名的目录也要列出来（否则用户看着总占用和列表对不上）
                if hit == nil {
                    CrashLog.write("CACHE", "orphan dir=\(d.dirName) bytes=\(d.bytes)")
                }
                entries.append(LocalStore.CacheEntry(
                    id: d.dirName,
                    bookUrl: hit?.bookUrl ?? "",
                    title: hit?.title ?? "其他专辑",
                    bytes: d.bytes,
                    files: d.fileCount))
            }
            await MainActor.run {
                guard seq == diskStatsSeq else { return }
                cacheBytes = cache
                cacheEntries = entries.sorted { $0.bytes > $1.bytes }
                diskStatsLoading = false
            }
        }
    }
}

// MARK: - 关于（纯信息）

/// 关于 / 设备 / 合规校验纪律：只读信息，不放任何表单。
struct AboutPage: View {
    var body: some View {
        List {
            Section {
                LabeledContent("版本", value: Bundle.main.versionText)
                LabeledContent("引擎", value: "Kotlin Multiplatform")
                NavigationLink {
                    LicensesView()
                } label: {
                    Label("开源许可", systemImage: "doc.text")
                }
                // 【2026-12-09】崩溃日志入口：以前用户闪退后我们拿不到任何现场。
                // 现在信号崩溃（Swift 运行时）和 NSException 都会落盘，这一页能看、能整份分享。
                NavigationLink {
                    CrashReportPage()
                } label: {
                    Label("崩溃日志", systemImage: "exclamationmark.triangle")
                }
            } header: {
                MineSectionHeader(title: "关于")
            }

            Section {
                LabeledContent("机型", value: DeviceInfo.modelName)
                LabeledContent("系统", value: DeviceInfo.systemVersion)
                LabeledContent("屏幕", value: DeviceInfo.screenText)
                LabeledContent("App 最低要求", value: DeviceInfo.minOS)
            } header: {
                MineSectionHeader(title: "设备")
            }

            Section {
                LabeledContent("请求限速", value: "1 次 / 秒")
                LabeledContent("网页搜索预算", value: "3 次，冷却 30 秒")
                Text("触发风控时引擎降级返回提示，不硬冲、不重试。")
                    .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
            } header: {
                MineSectionHeader(title: "合规校验纪律")
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("关于")
    }
}

/// 日志查看 / 分享
struct LogViewerPage: View {
    /// 首屏只渲染尾部 256KB：merged() 上限 6MB，整份塞进一个 Text 会卡死主线程（B17）。
    private static let tailBytes = 256 * 1024
    /// 每块行数：LazyVStack 按块懒加载，滚动时不会一次测量几万个 Text。
    private static let linesPerChunk = 200

    /// 当前显示（尾部或全文）
    @State private var text = ""
    /// 分享用的完整日志（不受尾部截断影响）
    @State private var fullText = ""
    @State private var chunks: [String] = []
    @State private var showingAll = false
    @State private var showShare = false

    var body: some View {
        Group {
            if text.isEmpty {
                // 统一空态：全 App 只用 SurfaceEmptyState（规则 3），不再各页手写 ContentUnavailableView
                SurfaceEmptyState(icon: "doc.text", title: "还没有日志",
                                  detail: "这个 App 还没写入过日志")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: DS.Space.s) {
                        if !showingAll, fullText.utf8.count > Self.tailBytes {
                            Button {
                                showingAll = true
                                display(fullText)
                            } label: {
                                Text("加载更早的日志（共 \(fullText.utf8.count / 1024) KB）")
                                    .font(DS.Font.footnote.weight(.semibold))
                                    .foregroundStyle(DS.Palette.primary)
                                    .frame(maxWidth: .infinity, minHeight: DS.hitTarget)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("加载更早的日志")
                        }
                        ForEach(Array(chunks.enumerated()), id: \.offset) { item in
                            Text(item.element)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding()
                }
                // 【V6 高1】占位挂在滚动容器自己（ScrollView）上；空态那一支不滚动，不需要
                .modifier(MiniBarSpacerModifier())
            }
        }
        .navigationTitle("运行日志")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showShare = true
                    } label: { Label("分享", systemImage: "square.and.arrow.up") }
                    Button(role: .destructive) {
                        CrashLog.clear()
                        // 引擎缓冲里可能还压着上一批请求：不清掉的话，下次打开日志页会把
                        // 「清空前」的引擎行又倒出来，看着像没清干净。
                        _ = SharedBridge.drainNetLog()
                        text = ""
                        fullText = ""
                        chunks = []
                        showingAll = false
                    } label: { Label("清空", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("更多操作")   // 【无障碍 2026-12-09】纯图标 Menu，否则只念「按钮」
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [fullText])
        }
        .onAppear {
            drainEngineLog()
            fullText = CrashLog.merged()
            showingAll = fullText.utf8.count <= Self.tailBytes
            display(showingAll ? fullText : CrashLog.tail(of: fullText, maxBytes: Self.tailBytes))
        }
    }

    /// 按行切成定长块：LazyVStack 只渲染可见块，6MB 日志也不会一次建几万个 Text。
    private func display(_ value: String) {
        text = value
        guard !value.isEmpty else {
            chunks = []
            return
        }
        var result: [String] = []
        var current: [Substring] = []
        current.reserveCapacity(Self.linesPerChunk)
        for line in value.split(separator: "\n", omittingEmptySubsequences: false) {
            current.append(line)
            if current.count >= Self.linesPerChunk {
                result.append(current.joined(separator: "\n"))
                current.removeAll(keepingCapacity: true)
            }
        }
        if !current.isEmpty {
            result.append(current.joined(separator: "\n"))
        }
        chunks = result
    }

    /// 引擎请求回传：先把引擎那边积攒的一批拉下来落盘，再合并读出整份日志。
    /// 顺序不能反 —— 反了这一批就得等下次打开日志页才看得到。
    private func drainEngineLog() {
        let lines = SharedBridge.drainNetLog()
        guard !lines.isEmpty else { return }
        for line in lines.split(separator: "\n") where !line.isEmpty {
            CrashLog.write("NET", String(line))
        }
        // NET 在高频标签里（逐条 fsync 会把「一次几十条」的批量拉取变成主线程卡顿），
        // 批量写完这里统一刷一次盘。
        CrashLog.flush()
    }
}

/// 系统分享面板包装
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 听书统计：累计/今日时长 + 最近 7/30 天柱状图 + 连续收听/日均。
/// 数据只来自播放器真实的媒体时间前进（见 Player.recordListeningTick），不做估算。
struct ListeningStatsPage: View {
    @State private var stats = LocalStore.loadListeningStats()
    /// 柱状图区间：7 或 30 天（默认 7 天，保持原行为）
    @State private var rangeDays = 7
    /// 【S3】每日收听目标（分钟）。0 = 未设定，不画圆环。
    @AppStorage("dsh.tingshu.stats.dailyGoalMinutes.v1") private var goalMinutes = 30

    private var days: [(day: String, ms: Int64)] { LocalStore.lastNDays(stats, days: rangeDays) }

    private var maxMs: Int64 { max(1, days.map { $0.ms }.max() ?? 0) }

    /// 所选区间总时长
    private var rangeTotalMs: Int64 { days.reduce(Int64(0)) { $0 + $1.ms } }

    /// 所选区间内有记录的天数（日均的分母）
    private var recordedDayCount: Int { days.filter { $0.ms > 0 }.count }

    /// 日均：区间总时长 ÷ 有记录的天数；没有记录显示「—」
    private var averageText: String {
        guard recordedDayCount > 0 else { return "—" }
        return LocalStore.humanDuration(rangeTotalMs / Int64(recordedDayCount))
    }

    /// 连续收听：今天为 0 不算断（从昨天起算），再往前每天都必须 ms > 0。
    /// 读 dailyMs 而不是当前 7/30 天数组，连续天数超过所选区间也能算全。
    private var streakDays: Int {
        let calendar = Calendar(identifier: .gregorian)
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"

        func ms(daysAgo: Int) -> Int64 {
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
            return stats.dailyMs[formatter.string(from: date)] ?? 0
        }

        var count = ms(daysAgo: 0) > 0 ? 1 : 0
        var offset = 1
        // dailyMs 只保留最近 400 天，最多数到 400 天
        while offset <= 400, ms(daysAgo: offset) > 0 {
            count += 1
            offset += 1
        }
        return count
    }

    /// 30 天时柱子收窄到固定列宽；7 天仍按原来的均分整行
    private var barColumnWidth: CGFloat? { rangeDays > 7 ? 22 : nil }

    // MARK: - 【S3】每日目标

    /// 今日进度（0…1）。目标未设定或时长为 0 时返回 0。
    private var goalProgress: Double {
        guard goalMinutes > 0 else { return 0 }
        let target = Double(goalMinutes) * 60_000
        guard target > 0 else { return 0 }
        return min(1, max(0, Double(stats.todayMs) / target))
    }

    private var goalAchieved: Bool { goalMinutes > 0 && goalProgress >= 1 }

    private var dailyGoalRow: some View {
        HStack(spacing: DS.Space.l) {
            // 圆环：底色用骨架灰，进度用主色；达标后整圈填满并换成勾
            ZStack {
                Circle()
                    .stroke(DS.Palette.skeletonFill, lineWidth: 8)
                Circle()
                    .trim(from: 0, to: goalProgress)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(DS.Motion.adaptiveNonNil(DS.Motion.smooth), value: goalProgress)
                if goalAchieved {
                    Image(systemName: "checkmark")
                        .font(DS.Font.title.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                } else {
                    Text("\(Int((goalProgress * 100).rounded()))%")
                        .font(DS.Font.caption.monospacedDigit())
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            }
            .frame(width: 64, height: 64)
            .accessibilityLabel(goalMinutes > 0
                                ? "今日目标完成 \(Int((goalProgress * 100).rounded()))%"
                                : "未设定每日目标")

            VStack(alignment: .leading, spacing: DS.Space.xxs) {
                Text(goalMinutes > 0
                     ? "今日 \(LocalStore.humanDuration(stats.todayMs)) / \(goalMinutes) 分钟"
                     : "今日 \(LocalStore.humanDuration(stats.todayMs))")
                    .font(DS.Font.title)
                    .monospacedDigit()
                Text(goalAchieved ? "今天的目标已经达成，继续保持" : "听书时长达到目标时这里会打勾")
                    .font(DS.Font.minimum)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .lineLimit(2)
            }
            Spacer(minLength: DS.Space.xs)

            Menu {
                Picker("每日目标", selection: $goalMinutes) {
                    Text("不设目标").tag(0)
                    Text("15 分钟").tag(15)
                    Text("30 分钟").tag(30)
                    Text("45 分钟").tag(45)
                    Text("60 分钟").tag(60)
                    Text("90 分钟").tag(90)
                    Text("120 分钟").tag(120)
                }
            } label: {
                Image(systemName: "target")
                    .font(DS.Font.title)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .frame(width: DS.hitTarget, height: DS.hitTarget)
            }
            .accessibilityLabel("设置每日目标")
        }
        .padding(.vertical, DS.Space.xs)
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("累计收听").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                        Text(LocalStore.humanDuration(stats.totalMs)).monospacedDigit()
                            .font(DS.Font.headline)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("今天").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                        Text(LocalStore.humanDuration(stats.todayMs)).monospacedDigit()
                            .font(DS.Font.title)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.vertical, DS.Space.xs)

                Divider()

                HStack {
                    Text("连续收听")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                    Spacer()
                    Text(streakDays > 0 ? "\(streakDays) 天" : "—")
                        .font(DS.Font.title)
                        .monospacedDigit()
                }
                .padding(.vertical, DS.Space.xxs)

                HStack {
                    Text("日均")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                    Spacer()
                    Text(averageText)
                        .font(DS.Font.title)
                        .monospacedDigit()
                }
                .padding(.vertical, DS.Space.xxs)
            }

            Section {
                dailyGoalRow
            } header: {
                Text("每日目标")
            } footer: {
                Text(goalMinutes > 0
                     ? "按真实播放时间统计；达标后圆环变成实心。目标只存本机。"
                     : "设一个每天想听多久的小目标，进度用圆环显示。")
            }

            Section {
                Picker("统计区间", selection: $rangeDays) {
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("统计区间")

                if rangeDays > 7 {
                    // 30 天：固定窄列宽 + 横向滚动，避免 30 根柱子挤成一团
                    ScrollView(.horizontal, showsIndicators: false) {
                        chartBars(columns: days, fixedColumnWidth: barColumnWidth)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    chartBars(columns: days, fixedColumnWidth: nil)
                }
            } header: {
                Text("最近 \(rangeDays) 天")
            }

            if let last = stats.lastPlayedAt {
                Section {
                    LabeledContent("最近一次播放",
                                   value: last.formatted(date: .abbreviated, time: .shortened))
                }
            }

            Section {
                Button(role: .destructive) {
                    LocalStore.clearListeningStats()
                    stats = LocalStore.loadListeningStats()
                } label: {
                    Text("清空听书统计")
                }
                Text("统计只记真实播放时长：暂停、缓冲、被系统挂起的时间都不计入。")
                    .font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
                // 【V6 高1】从「我的」push 出来的页面：父页 inset 不会带过来，dock 是 overlay 直接盖在内容上，
        // 所以每页自己要挂一次底部占位（否则最后几行被盖住且点不到）。
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("听书统计")
        .onAppear { stats = LocalStore.loadListeningStats() }
    }

    /// 柱状图：7 天均分整行；30 天固定 22pt 列宽，由外层 ScrollView 横向滚动。
    private func chartBars(columns: [(day: String, ms: Int64)], fixedColumnWidth: CGFloat?) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(columns.indices, id: \.self) { index in
                VStack(spacing: 6) {
                    // 柱高按当天最大值归一；0 也留 2pt，不然那一天看起来像缺数据
                    RoundedRectangle(cornerRadius: DS.Radius.xs)
                        .fill(columns[index].ms > 0 ? DS.Palette.primary.opacity(0.75) : DS.Palette.skeletonFill)
                        .frame(height: max(2, 90 * CGFloat(columns[index].ms) / CGFloat(maxMs)))
                    Text(showDayLabel(index: index, total: columns.count) ? shortDay(columns[index].day) : " ")
                        .font(.caption2)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        // 【2.7.1】AX 大字号下日期标签保持一行并允许缩到 75%，
                        // 不再折行把柱顶顶出固定高度。
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .frame(width: fixedColumnWidth)
                .frame(maxWidth: fixedColumnWidth == nil ? CGFloat.infinity : nil)
            }
        }
        .frame(maxWidth: fixedColumnWidth == nil ? CGFloat.infinity : nil,
               minHeight: 130, alignment: .bottom)
        .padding(.vertical, DS.Space.gapBar)
    }

    /// 30 天时只显示部分日期标签，避免标签互相覆盖；7 天全部显示
    private func showDayLabel(index: Int, total: Int) -> Bool {
        guard rangeDays > 7 else { return true }
        return index % 5 == 0 || index == total - 1
    }

    /// yyyy-MM-dd → M/d
    private func shortDay(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(Int(parts[1]) ?? 0)/\(Int(parts[2]) ?? 0)"
    }
}

// MARK: - 本地音频导入（H5）

/// 「我的 → 本地音频」：导入手机里的音频文件，按书（文件夹）管理。
///
/// 首版只做「导入 / 浏览 / 播放 / 删除」四件事：
/// · 文件原样拷到 `Documents/我的听书-导入/<书名>/`，不转码、不改名；
/// · 时长不解码（AVAsset 读时长是异步的，首版不需要精确值，列表用「第 N 集」代替）；
/// · 播放走 `Player.shared.playEpisode(..., sourceId: "local")` —— Player 侧对 `file://`
///   有直通分支（不进取址流程），所以本地文件不依赖网络。
struct LocalImportPage: View {
    @State private var books: [LocalStore.ImportedBook] = []
    @State private var showImporter = false
    @State private var importing = false
    @State private var toast: String?
    @State private var pendingDelete: LocalStore.ImportedBook?

    var body: some View {
        Group {
            if books.isEmpty {
                SurfaceEmptyState(icon: "folder.badge.plus",
                                  title: "还没有导入音频",
                                  detail: "点右上角 + 选手机里的音频文件（mp3 / m4a / flac 等），会原样拷进 App 里，之后离线也能听。",
                                  actionTitle: "选择文件") { showImporter = true }
            } else {
                List {
                    Section {
                        ForEach(books) { book in
                            NavigationLink {
                                ImportedTracksPage(book: book)
                            } label: {
                                HStack(spacing: DS.Space.m) {
                                    Image(systemName: "waveform")
                                        .foregroundStyle(DS.Palette.primary)
                                    VStack(alignment: .leading, spacing: DS.Space.xxs) {
                                        Text(book.title)
                                            .font(DS.Font.title)
                                            .lineLimit(2)
                                        Text("\(book.trackCount) 集")
                                            .font(DS.Font.caption)
                                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                                    }
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDelete = book
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    } footer: {
                        Text("导入的文件只存在本机，不占用下载目录；删除会连同文件一起删掉，无法恢复。")
                    }
                }
            }
        }
        .navigationTitle("本地音频")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: {
                    Image(systemName: "plus")
                }
                .disabled(importing)
                .accessibilityLabel("导入音频文件")
            }
        }
        .fileImporter(isPresented: $showImporter,
                      allowedContentTypes: [.audio],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                importFiles(urls)
            case .failure(let error):
                toast = "选择文件失败：" + error.localizedDescription
            }
        }
        .overlay(alignment: .bottom) {
            if importing {
                HStack(spacing: DS.Space.s) {
                    ProgressView()
                    Text("正在导入…").font(DS.Font.caption)
                }
                .padding(.horizontal, DS.Space.m)
                .padding(.vertical, DS.Space.s)
                .dsGlass(.container, radius: DS.Radius.full)
                .padding(.bottom, DS.Space.xl)
            } else if let toast {
                Text(toast)
                    .font(DS.Font.footnote)
                    .padding(.horizontal, DS.Space.m)
                    .padding(.vertical, DS.Space.s)
                    .dsGlass(.container, radius: DS.Radius.full)
                    .padding(.bottom, DS.Space.xl)
                    .transition(.opacity)
            }
        }
        .confirmationDialog("删除《\(pendingDelete?.title ?? "")》？",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            presenting: pendingDelete) { book in
            Button("删除", role: .destructive) {
                LocalStore.removeImportedBook(id: book.id)
                reload()
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: { _ in
            Text("会连同已拷贝的音频文件一起删除，无法恢复。")
        }
        .onAppear { reload() }
    }

    private func reload() {
        books = LocalStore.loadImportedBooks()
    }

    private func importFiles(_ urls: [URL]) {
        importing = true
        toast = nil
        Task {
            // 拷贝是同步 IO：放后台线程，主线程只更新 UI
            let result = await Task.detached(priority: .userInitiated) {
                LocalStore.importAudio(title: "", urls: urls)
            }.value
            await MainActor.run {
                importing = false
                if let book = result.book {
                    toast = "已导入《\(book.title)》\(book.trackCount) 集"
                    reload()
                } else {
                    toast = result.message ?? "导入失败"
                }
                Task {
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    withAnimation(DSCrossfade.driver) { toast = nil }
                }
            }
        }
    }
}

/// 一本导入书的集列表：点一集就从本机文件起播，并把整本设为队列。
private struct ImportedTracksPage: View {
    let book: LocalStore.ImportedBook
    @State private var tracks: [LocalStore.ImportedTrack] = []

    var body: some View {
        List {
            ForEach(tracks) { track in
                Button {
                    play(from: track)
                } label: {
                    HStack(spacing: DS.Space.m) {
                        Text("\(track.index)")
                            .font(DS.Font.caption.monospacedDigit())
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                            .frame(minWidth: 28, alignment: .trailing)
                        Text(track.title)
                            .font(DS.Font.title)
                            .foregroundStyle(DS.Palette.onSurface)
                            .lineLimit(2)
                        Spacer(minLength: DS.Space.s)
                        if Player.shared.currentTrackId == trackId(for: track)
                            && Player.shared.currentSourceId == "local" {
                            Image(systemName: "waveform")
                                .foregroundStyle(DS.Palette.primary)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .navigationTitle(book.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { tracks = LocalStore.importedTracks(bookId: book.id) }
    }

    /// 本地书的 trackId 用集号（1 起）：同一本内唯一，进度键还带 sourceId + bookUrl。
    private func trackId(for track: LocalStore.ImportedTrack) -> Int64 { Int64(track.index) }

    private func play(from track: LocalStore.ImportedTrack) {
        guard !tracks.isEmpty else { return }
        let rows = tracks.compactMap { t -> SharedBridge.EpisodeRow? in
            guard let url = LocalStore.importedFileURL(bookId: book.id, fileName: t.fileName) else { return nil }
            return SharedBridge.episodeRow(title: t.title,
                                           trackId: trackId(for: t),
                                           index: Int32(t.index),
                                           durationMs: t.durationMs,
                                           coverUrl: "",
                                           url: url.absoluteString)
        }
        guard let ep = rows.first(where: { $0.trackId == trackId(for: track) }) ?? rows.first else { return }
        let card = SharedBridge.BookCard(bookUrl: "local://\(book.id)",
                                         title: book.title,
                                         author: "",
                                         coverUrl: "",
                                         albumId: 0,
                                         trackCount: Int64(rows.count),
                                         playCount: 0,
                                         isFinished: nil,
                                         sourceId: "local")
        Player.shared.playEpisode(ep, book: card, sourceId: "local", episodes: rows)
    }
}
