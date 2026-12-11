import SwiftUI
import UIKit
import Foundation

/// 「我的」：账号 + 二级入口（源管理、播放设置、缓存、日志、关于）。
/// 设计原则（按用户反馈）：设置项收进二级页，首页只留一级入口，一眼能扫完。
struct MineView: View {
    @State private var loggedIn = SharedBridge.loggedIn
    // 初值不要在主线程扫盘：Root 每秒因播放位置重建 MineView，会每秒遍历缓存/日志目录
    @State private var cacheBytes: Int64 = 0
    @State private var logBytes: Int64 = 0
    @State private var favCount = 0
    /// 正在后台扫盘；每轮重扫 seq +1，只有最新一轮的结果写回
    @State private var diskStatsLoading = false
    @State private var diskStatsSeq = 0
    /// 会员状态：先读缓存立刻显示，再后台探测（探测走 WebView 读会员页 DOM）
    @State private var vip: VipStatus = VipStatusStore.cached()?.status ?? VipStatus()
    @State private var probingVip = false
    /// 「听书统计」那一行要显示的今日时长
    @State private var listeningStats = LocalStore.loadListeningStats()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // 登录已统一到「源管理」：这里只保留设置入口，不再单独展示喜马会员
                    NavigationLink {
                        SettingsView()
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "gearshape")
                                .font(DS.Font.display)
                                .frame(width: 36)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("设置").font(.headline)
                                Text("播放 / 外观 / 设备信息").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                            }
                        }
                        .padding(.vertical, DS.Space.xs)
                    }
                }

                // 内容与服务（方案 §3.6：首屏最多 5 个入口；收藏/历史已在书架，这里不重复）
                // [2026-12-02 真机反馈 排版] 原来 section 标题和行标题都叫「听书统计」，重复且显乱。
                // 去掉重复标题，改成「今日已听 X」跟在行尾，和「缓存管理 77.5 MB」同一套尾值样式。
                Section {
                    NavigationLink {
                        ListeningStatsPage()
                    } label: {
                        HStack(spacing: 12) {
                            Label("听书统计", systemImage: "chart.bar.xaxis")
                                .labelStyle(.titleAndIcon)
                            Spacer(minLength: 8)
                            Text("今日 " + LocalStore.humanDuration(listeningStats.todayMs)).monospacedDigit()
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                    }
                }

                Section("内容与服务") {
                    NavigationLink {
                        SourcesView()
                    } label: {
                        Label("书源管理", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    NavigationLink {
                        CachePage()
                    } label: {
                        HStack {
                            Label("缓存管理", systemImage: "internaldrive")
                            Spacer()
                            Text(byteText(cacheBytes)).monospacedDigit().foregroundStyle(DS.Palette.onSurfaceVariant).font(.caption)
                        }
                    }
                    // 关注与书签：都是"用户自己攒的东西"，放在内容与服务里，
                    // 不和收藏/历史抢书架，也不塞进设置。
                    NavigationLink {
                        FollowedAnchorsView()
                    } label: {
                        Label("关注的主播", systemImage: "person.2")
                    }
                    NavigationLink {
                        BookmarksView()
                    } label: {
                        Label("书签", systemImage: "bookmark")
                    }
                }

                // 「账号与通用」不在这里重复：账号卡本身已经是指向它的 NavigationLink，
                // 再加一行就是两个入口通同一个页面（方案 §3.6：账号卡本身可点击，不再额外加行）
                Section("偏好") {
                    NavigationLink {
                        PlaybackSettingsPage()
                    } label: {
                        Label("播放设置", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        ThemePage()
                    } label: {
                        HStack {
                            Label("外观配色", systemImage: "paintpalette")
                            Spacer()
                            Text(Theme.current.name)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                                .font(.caption)
                        }
                    }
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
                } header: {
                    Text("支持")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("闪退或播放出错时导出日志；分享前请检查隐私信息。")
                        .font(.caption2)
                }
            }
            // 【FK】页面级底部占位：List 所在的这一层
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .modifier(MiniBarSpacerModifier())
            .navigationTitle("我的")
            // Y2：Tab 根不透明底
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .onAppear {
                loggedIn = SharedBridge.loggedIn
                reloadDiskStats()
                listeningStats = LocalStore.loadListeningStats()
                // [复查K R3] 会员卡已从"我的"移除，VIP 探测结果没有任何 UI 消费。
                // 以前这里每次进页都会打一次 vipStatus，接口给不出结论时还会起 WKWebView 探测（12s）。
                // 先停掉这条无人消费的链路；等会员区回来时再一起接上。
                // refreshVipIfNeeded(force: false)
            }
            // 登录/登出后，旧的会员缓存必然失效
            .onReceive(NotificationCenter.default.publisher(for: .loginStateChanged)) { _ in
                loggedIn = SharedBridge.loggedIn
                VipStatusStore.clear()
                vip = VipStatus()
                // 同上：无 UI 消费，停止无谓探测
                // refreshVipIfNeeded(force: true)
            }
            // 下拉刷新：强制重扫一次（不等还在飞的那一轮）
            .refreshable {
                loggedIn = SharedBridge.loggedIn
                reloadDiskStats(force: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: .audioCacheCleared)) { _ in
                reloadDiskStats(force: true)
            }
        }
    }

    // MARK: - 账号卡文案（会员状态）

    private var accountTitle: String {
        guard loggedIn else { return "未登录" }
        switch vip.tier {
        case .unknown: return "已登录喜马拉雅"
        case .none: return "未开通会员"
        default: return vip.tier.title
        }
    }

    private var accountSubtitle: String {
        guard loggedIn else { return "登录后可听会员专辑" }
        if probingVip && vip.tier == .unknown { return "正在查询会员状态…" }
        return vip.subtitle
    }

    private var accountIcon: String {
        guard loggedIn else { return "person.crop.circle.badge.questionmark" }
        switch vip.tier {
        case .unknown, .none: return "person.crop.circle"
        case .child: return "figure.and.child.holdinghands"
        case .master, .platinum: return "seal.fill"
        case .standard: return "checkmark.seal.fill"
        }
    }

    private var accountColor: Color {
        guard loggedIn else { return .secondary }
        switch vip.tier {
        case .unknown, .none: return .secondary
        case .standard, .platinum, .master, .child: return .green
        }
    }

    /// 缓存新鲜就不探测；否则后台跑一次 WebView 探针。
    /// 探测失败 → 保持「会员状态未知」，绝不回落到「可听会员内容」那种默认值。
    private func refreshVipIfNeeded(force: Bool) {
        guard loggedIn else { return }
        if !force, let c = VipStatusStore.cached(), VipStatusStore.isFresh(c.at) {
            vip = c.status
            return
        }
        if probingVip { return }
        probingVip = true
        Task {
            // 【2026-11-25】先走接口。接口能明确回答「是 / 不是会员」时就不再开 WebView ——
            // 会员页的 innerText 里人人都有「开通会员」，靠它判会员就是碰运气。
            let api = await SharedBridge.vipStatus()
            let s: VipStatus
            switch api.tier {
            case "standard":
                s = VipStatus(tier: .standard, expireDate: parseExpire(api.expire),
                              evidence: "api:" + api.source)
            case "none":
                s = VipStatus(tier: .none, evidence: "api:" + api.source)
            case "notLoggedIn":
                s = VipStatus(tier: .unknown, evidence: "api:未登录")
            default:
                // 接口没给出结论 → 才去看页面
                s = await VipStatusProbe.shared.probe()
            }
            await MainActor.run {
                probingVip = false
                // 探测出 unknown 时不覆盖已有缓存（可能是网络抖，旧值更可信）
                if s.tier != .unknown {
                    vip = s
                    VipStatusStore.save(s)
                } else if !force {
                    vip = VipStatus(tier: .unknown, evidence: s.evidence)
                }
                CrashLog.write("VIP", "tier=\(vip.tier.title) evidence=\(s.evidence.prefix(60))")
            }
        }
    }

    /// 接口给的到期日是 "2026-03-01" 这种；解析不出来就返回 nil（不编日期）。
    /// 2026-11-25：1900 年以前的值一律丢弃 —— 后端用 0 表示“没有到期时间”，
    /// 换算成 epoch 就是 1970-01-01，界面上会写成「有效期至 1970-01-01」，等于胡说。
    private func parseExpire(_ t: String) -> Date? {
        let s = String(t.prefix(10))
        guard s.count == 10 else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        guard let d = f.date(from: s) else { return nil }
        guard d.timeIntervalSince1970 > 1_000_000_000 else { return nil }   // 2001 年前不可能是真到期日
        return d
    }
    /// 后台扫盘：缓存目录 / 日志目录 / 收藏表都不放主线程（totalBytes 是整目录递归遍历）。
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
            let favs = LocalStore.loadFavorites().count
            await MainActor.run {
                guard seq == diskStatsSeq else { return }
                cacheBytes = cache
                logBytes = log
                favCount = favs
                diskStatsLoading = false
            }
        }
    }

    private func byteText(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}

/// 缓存管理（原「下载管理」占位页）。
/// 之前标题写「下载管理」但只有一句自动缓存说明 —— 等于展示了一个不存在的能力。
/// 现在按方案 §3.6 诚实命名为「缓存管理」：列真实目录大小、可单删、可全清。
struct CachePage: View {
    @State private var entries: [LocalStore.CacheEntry] = []
    @State private var total: Int64 = 0
    @State private var autoCacheNext = AudioCache.loadSettings().autoCacheNext
    @State private var maxPerBook = AudioCache.loadSettings().maxEpisodesPerBook
    @State private var maxTotalMB = AudioCache.loadSettings().maxTotalMB
    @State private var wifiOnly = AudioCache.loadSettings().wifiOnly
    @State private var frequency = AudioCache.loadSettings().frequency

    var body: some View {
        List {
            Section {
                LabeledContent("已用空间", value: AudioCache.humanSize(total))
                if entries.isEmpty {
                    Text("还没有缓存音频。播放时开启「自动缓存」会把接下来几集存到本机。")
                        .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }
            } header: {
                Text("总览")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PanelRow.leading)
                    .background(DS.Palette.surfaceDim)
                    .listRowInsets(EdgeInsets())
            }

            if !entries.isEmpty {
                Section("按专辑") {
                    ForEach(entries) { e in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.title).font(.body).lineLimit(1)
                                Text("\(e.files) 个文件").font(.caption2).monospacedDigit().foregroundStyle(DS.Palette.onSurfaceVariant)
                            }
                            Spacer()
                            Text(AudioCache.humanSize(e.bytes))
                                .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant).monospacedDigit()
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                AudioCache.removeDir(named: e.id)
                                reload()
                            } label: { Label("删除", systemImage: "trash") }
                        }
                    }
                }
            }

            Section("自动缓存") {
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
                Text("新建缓存按这里设置清理，已有缓存下次播放时再按新值收敛。")
                    .font(.caption2).foregroundStyle(DS.Palette.onSurfaceVariant)
            }

            Section {
                // 【2026-12-10】不可逆（缓存删了就没了）：长按 1.2s 确认代替弹窗
                HoldConfirmButton(action: {
                    AudioCache.clearAll()
                    NotificationCenter.default.post(name: .audioCacheCleared, object: nil)
                    reload()
                }) {
                    Text("清除所有缓存")
                        .foregroundStyle(DS.Palette.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(total == 0)
            } footer: {
                Text("清除后不影响收藏与播放进度，下次播放会重新下载。")
                    .font(.caption2)
            }
        }
                // 【V6 高1】从「我的」push 出来的页面：父页 inset 不会带过来，dock 是 overlay 直接盖在内容上，
        // 所以每页自己要挂一次底部占位（否则最后几行被盖住且点不到）。
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("缓存管理")
        .onAppear { reload() }

    }

    /// 把磁盘目录还原成「书名」：目录名是 hash，用收藏/最近/进度里记过的 bookUrl 反查
    private func reload() {
        let known = LocalStore.knownBookUrls()
        var byName: [String: (bookUrl: String, title: String)] = [:]
        for k in known {
            byName[AudioCache.stableName(k.bookUrl)] = (k.bookUrl, k.title)
        }
        var out: [LocalStore.CacheEntry] = []
        var sum: Int64 = 0
        for d in AudioCache.listDirs() {
            let hit = byName[d.dirName]
            // 反查不到书名的目录也要列出来（否则用户看着总占用和列表对不上）
            if hit == nil {
                CrashLog.write("CACHE", "orphan dir=\(d.dirName) bytes=\(d.bytes)")
            }
            out.append(LocalStore.CacheEntry(
                id: d.dirName,
                bookUrl: hit?.bookUrl ?? "",
                title: hit?.title ?? "其他专辑",
                bytes: d.bytes,
                files: d.fileCount))
            sum += d.bytes
        }
        entries = out.sorted { $0.bytes > $1.bytes }
        total = sum
        let s = AudioCache.loadSettings()
        autoCacheNext = s.autoCacheNext
        maxPerBook = s.maxEpisodesPerBook
    }
}

/// 播放设置（从设置页拆出来的一级页面）
struct PlaybackSettingsPage: View {
    @State private var prefs = LocalStore.loadPlayPrefs()

    var body: some View {
        // 首列竖线统一 16：Form/insetGrouped 的行起始是 20，与书架/队列（16）差 4pt。
        // 改 .plain 后左边缘由 Layout 的 16 决定，不再由列表样式决定。
        List {
            Section("快进快退") {
                Picker("秒数", selection: Binding(
                    get: { prefs.seekSeconds },
                    set: { prefs.seekSeconds = $0; LocalStore.savePlayPrefs(prefs) }
                )) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) 秒").monospacedDigit().tag($0) }
                }
            }

            Section("倍速") {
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
            }

            Section("跳过") {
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
            }

            Section("其它") {
                Toggle("恢复播放后退", isOn: Binding(
                    get: { prefs.resumeRewindSeconds > 0 },
                    // 与 SettingsView/Picker 的默认值一致：打开 = 回退 15 秒
                    set: { prefs.resumeRewindSeconds = $0 ? 15 : 0; LocalStore.savePlayPrefs(prefs) }
                ))
                // 同设置页：两个开关没有真正接上引擎，灰掉并说明（见 SettingsView 同处注释）
                Toggle("进入播放页自动播放", isOn: Binding(
                    get: { prefs.autoPlayOnOpen },
                    set: { prefs.autoPlayOnOpen = $0; LocalStore.savePlayPrefs(prefs) }
                ))
                .disabled(true)
                Text("当前版本未接入：开关只记录状态，进播放页仍需手动点播放。")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                Toggle("跳过无声部分", isOn: Binding(
                    get: { prefs.skipSilence },
                    set: { prefs.skipSilence = $0; LocalStore.savePlayPrefs(prefs) }
                ))
                .disabled(true)
                Text("当前版本未实现静音跳过（AVPlayer 无此能力），开关已停用。")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
            }
        }
                // 【V6 高1】从「我的」push 出来的页面：父页 inset 不会带过来，dock 是 overlay 直接盖在内容上，
        // 所以每页自己要挂一次底部占位（否则最后几行被盖住且点不到）。
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("播放设置")
    }
}

/// 日志查看 / 分享
struct LogViewerPage: View {
    @State private var text = ""
    @State private var showShare = false

    var body: some View {
        Group {
            if text.isEmpty {
                // 统一空态：全 App 只用 SurfaceEmptyState（规则 3），不再各页手写 ContentUnavailableView
                SurfaceEmptyState(icon: "doc.text", title: "还没有日志",
                                  detail: "这个 App 还没写入过日志")
            } else {
                ScrollView {
                    Text(text)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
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
                    } label: { Label("清空", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("更多操作")   // 【无障碍 2026-12-09】纯图标 Menu，否则只念「按钮」
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [text])
        }
        .onAppear {
            drainEngineLog()
            text = CrashLog.merged()
        }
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

/// 外观配色：四套方案即时切换（选中即生效，不需要保存按钮）
struct ThemePage: View {
    @ObservedObject private var store = ThemeStore.shared

    var body: some View {
        List {
            Section {
                ForEach(AppTheme.allCases) { t in
                    Button {
                        store.key_ = t.rawValue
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
                            if store.theme == t {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                    }
                    .accessibilityLabel(t.name)
                }
            } header: {
                Text("强调色")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, PanelRow.leading)
                    .background(DS.Palette.surfaceDim)
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text("播放页是深色界面，配色会自动换成浅色版本，保证图标清晰。")
            }
        }
                // 【V6 高1】从「我的」push 出来的页面：父页 inset 不会带过来，dock 是 overlay 直接盖在内容上，
        // 所以每页自己要挂一次底部占位（否则最后几行被盖住且点不到）。
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("外观配色")
        .navigationBarTitleDisplayMode(.inline)
    }
}


/// 听书统计：累计/今日时长 + 最近 7 天柱状图。
/// 数据只来自播放器真实的媒体时间前进（见 Player.recordListeningTick），不做估算。
struct ListeningStatsPage: View {
    @State private var stats = LocalStore.loadListeningStats()

    private var days: [(day: String, ms: Int64)] { LocalStore.last7Days(stats) }

    private var maxMs: Int64 { max(1, days.map { $0.ms }.max() ?? 0) }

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
            }

            Section("最近 7 天") {
                HStack(alignment: .bottom, spacing: 10) {
                    ForEach(days, id: \.day) { item in
                        VStack(spacing: 6) {
                            // 柱高按当天最大值归一；0 也留 2pt，不然那一天看起来像缺数据
                            RoundedRectangle(cornerRadius: DS.Radius.xs)
                                .fill(item.ms > 0 ? DS.Palette.primary.opacity(0.75) : DS.Palette.skeletonFill)
                                .frame(height: max(2, 90 * CGFloat(item.ms) / CGFloat(maxMs)))
                            Text(shortDay(item.day))
                                .font(.caption2)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 130, alignment: .bottom)
                .padding(.vertical, DS.Space.gapBar)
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

    /// yyyy-MM-dd → M/d
    private func shortDay(_ key: String) -> String {
        let parts = key.split(separator: "-")
        guard parts.count == 3 else { return key }
        return "\(Int(parts[1]) ?? 0)/\(Int(parts[2]) ?? 0)"
    }
}
