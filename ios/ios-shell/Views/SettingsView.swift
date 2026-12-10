import SwiftUI
import UIKit

/// 设置页：登录状态 / 登录 / 登出 / 缓存清理。
/// 引擎限速与预算状态也在这里展示，方便判断当前是否被风控降级。
struct SettingsView: View {
    @State private var loggedIn = SharedBridge.loggedIn
    @State private var showLogin = false
    @State private var cookieNames: [String] = []
    @State private var prefs = LocalStore.loadPlayPrefs()
    /// P1-10：缓存占用的触发号 —— 清缓存后 +1，让「已用空间」那一行重读磁盘，
    /// 同时发通知让书架/专辑页的缓存角标跟着刷新（原来是写完没人读的死状态）
    @State private var cacheRefresh = 0
    @State private var cacheBytes: Int64 = AudioCache.totalBytes()
    /// 引擎 Cookie 同步状态：0 = 未同步；>0 = 已同步字符数。
    /// 之前直接读 SharedBridge.engineCookieLength 当视图值用 —— 它是普通计算属性，
    /// 没有 @State 驱动，同步完界面永远停在旧值（要切页回来才刷新），
    /// 用户看上去就是「点了重试没反应，过好久自己好了」。
    @State private var engineCookieLen: Int = 0
    @State private var syncing = false
    /// 下载管理入口的计数要跟着下载进度变，所以观察同一个单例
    @ObservedObject private var downloads = DownloadManager.shared
    /// 【P1】实验性真液态玻璃（Metal layerEffect）。默认关：每帧多次纹理采样，滚动会掉帧。
    @AppStorage("ting.glass.experimental.v1") private var glassExperimental = false
    /// 【Z2-B】热门书库索引：构建中标记 + 上次构建时间（只用于「X 天前」，不显示本数）
    @State private var buildingHotLib = false
    @State private var hotLibBuiltAt: Date?

    /// 【Z2-B】副标题：有索引显示「上次更新：X 天前」，没有就「尚未建立」
    private var hotLibSubtitle: String {
        guard let at = hotLibBuiltAt else { return "尚未建立" }
        let days = max(0, Calendar.current.dateComponents([.day], from: at, to: Date()).day ?? 0)
        if days == 0 { return "上次更新：今天" }
        return "上次更新：\(days) 天前"
    }

    /// 【Z2-B】建立/重建：后台跑，期间只转圈（数据层没有进度回调）
    private func startBuildHotLibrary() {
        guard !buildingHotLib else { return }
        buildingHotLib = true
        Task {
            let built = await SharedBridge.buildHotLibrary(categoryId: 3, topN: 60)
            if !built.isEmpty {
                // 【2026-12-09 主线程保护】编码 + 原子写 41 万本 ≈ 217MB，放主线程会冻结数秒。
                // 挪到后台；LibraryDBWriter 自己已有串行队列，双写照旧。
                await Task.detached(priority: .utility) {
                    HotLibraryStore.save(built)
                    LibraryDBWriter.save(built, topicId: nil)   // 双写，同 BrowseView；topicId 暂无来源
                }.value
            }
            // 只读时间，不再整份 decode（原来 load() 会把 217MB 解一遍）
            hotLibBuiltAt = HotLibraryStore.builtAt()
            buildingHotLib = false
        }
    }

    var body: some View {
        // 首列竖线统一 16：Form(insetGrouped) 的行起始是 20，与书架/下载/队列（16）差 4pt。
        // 改 .plain 后由我们自己的 inset 决定左边缘，而不是让系统按列表样式猜。
        List {
                // 【Z2-B】热门书库：入口 + 状态副标题 + 建立/重建。
                // 没有进度回调，所以只转圈，**不显示百分比、不显示本数**。
                Section {
                    LabeledContent("热门书库", value: hotLibSubtitle)
                    Button {
                        startBuildHotLibrary()
                    } label: {
                        HStack(spacing: DS.Space.s) {
                            if buildingHotLib {
                                ProgressView().controlSize(.small)
                            }
                            Text(buildingHotLib ? "正在建立…" : (hotLibBuiltAt == nil ? "建立" : "重建"))
                        }
                    }
                    .disabled(buildingHotLib)
                } header: {
                    Text("索引")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("热门书库在后台建立，用于「分类」页的推荐区块；建立期间可以正常使用其它功能。")
                        .font(.caption)
                }

                Section {
                    Toggle(isOn: $glassExperimental) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("真液态玻璃（实验）")
                            Text("底部迷你条与 dock 做实时折射。画面更好看，但滚动时更吃 GPU；卡顿就关掉。")
                                .font(.caption)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                    }
                } header: {
                    Text("外观")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                }

                Section("播放设置") {
                    Picker("快进快退秒数", selection: Binding(
                        get: { prefs.seekSeconds },
                        set: { prefs.seekSeconds = $0; LocalStore.savePlayPrefs(prefs) }
                    )) {
                        ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) 秒").monospacedDigit().tag($0) }
                    }

                    Picker("恢复播放后退", selection: Binding(
                        get: { prefs.resumeRewindSeconds },
                        set: { prefs.resumeRewindSeconds = $0; LocalStore.savePlayPrefs(prefs) }
                    )) {
                        Text("关闭").tag(0)
                        // 默认值是 15（LocalStore），Picker 必须包含它，否则选中态空白、无法回选
                        ForEach([3, 5, 10, 15], id: \.self) { Text("后退 \($0) 秒").monospacedDigit().tag($0) }
                    }

                    // 【2026-12-09 假开关清理】这两项以前只写 UserDefaults，全仓没有人读它来决定行为
                    // （autoPlayOnOpen 0 个消费者；skipSilence 唯一的副作用是把音高算法换 .timeDomain，
                    //  那不等于「跳过无声」）。按规范：不能让它看起来能用 —— 灰掉 + 写清为什么。
                    Toggle("进入播放页自动播放", isOn: Binding(
                        get: { prefs.autoPlayOnOpen },
                        set: { prefs.autoPlayOnOpen = $0; LocalStore.savePlayPrefs(prefs) }
                    ))
                    .disabled(true)
                    Text("当前版本未接入：这个开关只记录状态，进入播放页仍然需要手动点播放。")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)

                    Toggle("跳过无声部分", isOn: Binding(
                        get: { prefs.skipSilence },
                        set: { prefs.skipSilence = $0; LocalStore.savePlayPrefs(prefs) }
                    ))
                    .disabled(true)
                    Text("当前版本未实现静音跳过：AVPlayer 不提供该能力，需要自建音频处理管线逐段检测音量。开关已停用。")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }

                audioEffectSection

                Section("下载") {
                    NavigationLink {
                        DownloadView()
                    } label: {
                        HStack {
                            Label("下载管理", systemImage: "arrow.down.circle")
                            Spacer()
                            Text(downloads.records.isEmpty
                                 ? "暂无"
                                 : "\(downloads.records.filter { $0.state == .done }.count) 集")
                                .font(.caption)
                                .foregroundStyle(DS.Palette.onSurfaceVariant)
                        }
                    }
                    Text("在专辑页右上角「下载」下载整本，或长按章节下载单集。")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }

                Section("缓存") {
                    LabeledContent("已用空间", value: AudioCache.humanSize(cacheBytes))
                    Button("清除所有音频缓存", role: .destructive) {
                        AudioCache.clearAll()
                        // P1-10：cacheRefresh 从「只写不读」改成真实触发点：
                        // 值一变 → 下面的 reloadTask 跑一次 → 重读磁盘 + 通知别的页
                        cacheRefresh += 1
                    }
                    .disabled(cacheBytes == 0)
                    if cacheBytes == 0 {
                        Text("当前没有缓存音频").font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                }

                Section("风控纪律") {
                    LabeledContent("请求限速", value: "1 次 / 秒")
                    LabeledContent("网页搜索预算", value: "3 次，冷却 30 秒")
                    Text("触发风控时引擎降级返回提示，不硬冲、不重试。")
                        .font(.caption).foregroundStyle(DS.Palette.onSurfaceVariant)
                }

                Section("数据") {
                    NavigationLink {
                        BackupView()
                    } label: {
                        Label("备份与恢复", systemImage: "externaldrive")
                    }
                    Text("导出收藏/进度/设置；导入是合并，不会覆盖本机数据。不含登录、缓存、下载。")
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                }

                Section("关于") {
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
                }

                Section("设备") {
                    LabeledContent("机型", value: DeviceInfo.modelName)
                    LabeledContent("系统", value: DeviceInfo.systemVersion)
                    LabeledContent("屏幕", value: DeviceInfo.screenText)
                    LabeledContent("App 最低要求", value: DeviceInfo.minOS)
                }
            }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(DS.Palette.surfaceDim.ignoresSafeArea())
        // 【V6 高1】从「我的」push 出来的页面：父页 inset 不会带过来，dock 是 overlay 直接盖在内容上
        .modifier(MiniBarSpacerModifier())
        .navigationTitle("设置")
        // 【Z2-B】进页面读一次索引时间（只读本地文件，瞬时）
        // 只读时间，不解码整份快照：hot_index.json 有 41 万本 ≈ 217MB，
        // 以前这里为了一个 Date 把整份 decode 一遍，进设置页会冻结数秒。
        .task { hotLibBuiltAt = HotLibraryStore.builtAt() }
            .onAppear { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: .loginStateChanged)) { _ in
                loggedIn = SharedBridge.loggedIn
                engineCookieLen = SharedBridge.engineCookieLength
            }
            // P1-10：cacheRefresh 一变就重读缓存占用，并广播给书架/专辑页
            .task(id: cacheRefresh) {
                guard cacheRefresh > 0 else { return }
                cacheBytes = AudioCache.totalBytes()
                NotificationCenter.default.post(name: .audioCacheCleared, object: nil)
            }
    }

    /// [回归E R1] DSP 整套做好了却没有任何 UI 入口，用户永远只能听原声。
    /// 这里给一个最朴素的入口：进播放设置就能选。
    private var audioEffectSection: some View {
        Section {
            // [审查3 R1] 正在用喜马音效时，上面的 preset 会返回 .original，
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
            Text("音效")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PanelRow.leading)
                .background(DS.Palette.surfaceDim)
                .listRowInsets(EdgeInsets())
        } footer: {
            Text("原声 = 不做任何处理。切到其它预设会实时生效，只影响听感，不改音频文件。\n音效质量只影响带官方 IR 的音效（08/13/14）：「高」用满 4096 taps，混响尾巴更完整，CPU 大约翻倍；老机型建议「标准」。")
        }
    }

    private func refresh() {
        loggedIn = SharedBridge.loggedIn
        cookieNames = CookieStore.flatMap().keys.sorted()
        cacheBytes = AudioCache.totalBytes()   // 进页面/登出后重读缓存占用
        // 每次进页面都重试一次同步：首帧 Cookie 可能还在从 WKWebView 往
        // HTTPCookieStorage 拷（SPA 异步写），一次读不到很正常
        if loggedIn { syncNow() } else { engineCookieLen = SharedBridge.engineCookieLength }
    }

    /// 把 Cookie 灌进引擎，并把结果写回 @State 让界面立刻变绿。
    private func syncNow() {
        syncing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            SharedBridge.injectCookie()
            engineCookieLen = SharedBridge.engineCookieLength
            syncing = false
            NotificationCenter.default.post(name: .loginStateChanged, object: nil)
        }
    }
}

/// 设备信息：用于确认包跑在什么机器上、系统是不是够新
enum DeviceInfo {
    /// 从 utsname 拿真实机型标识（如 iPhone17,1），再翻成市场名
    static var modelName: String {
        var sys = utsname()
        uname(&sys)
        let id = withUnsafeBytes(of: &sys.machine) { raw -> String in
            let bytes = raw.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
        return "\(friendlyName(id)) (\(id))"
    }

    static var systemVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    /// 屏幕逻辑尺寸与倍率（从 App 主 window 取，避免 UIScreen.main 废弃问题）
    static var screenText: String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let screen = scenes.first?.screen
        let b = screen?.bounds.size ?? CGSize(width: 0, height: 0)
        let scale = screen?.scale ?? 0
        return "\(Int(b.width))×\(Int(b.height)) @\(Int(scale))x"
    }

    /// 装在机器上的系统版本必须 >= 这个值
    static var minOS: String {
        (Bundle.main.infoDictionary?["MinimumOSVersion"] as? String) ?? "-"
    }

    /// 机型标识 → 市场名。只覆盖已知机型，未知时原样显示标识。
    private static func friendlyName(_ id: String) -> String {
        let table: [String: String] = [
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17",
            "iPhone18,4": "iPhone Air",
            "iPhone19,1": "iPhone 18 Pro",
            "iPhone19,2": "iPhone 18 Pro Max",
            "iPhone19,3": "iPhone 18",
            "iPhone19,4": "iPhone 18 Plus",
        ]
        return table[id] ?? id
    }
}

// MARK: - 统一空态（2026-12-09 表面精修）

/// 各页「暂无内容 / 加载失败」的统一表达。
///
/// 本轮之前：有的是居中一行灰字（榜单/书单），有的是图标 + 文案 + 重试按钮（各页各写一套），
/// 同一种状态三种样子。现在全部走这一个组件；底层仍是系统的 `ContentUnavailableView`（iOS 17），
/// 不自建第二套视觉，动态字体 / 无障碍行为原样保留。
///
/// 放在本文件而不是新文件：pbxproj 由 Lead 统一维护，本轮约定不新增文件。
struct SurfaceEmptyState: View {
    let icon: String
    let title: String
    /// 次要说明（可不传）
    var detail: String?
    /// 有动作时传按钮标题 + 闭包
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            if let detail = detail, !detail.isEmpty {
                Text(detail)
            }
        } actions: {
            if let actionTitle = actionTitle, let action = action {
                Button(actionTitle, action: action)
            }
        }
    }
}

extension Notification.Name {
    /// 音频缓存被清空（P1-10）：书架/专辑页收到后重读缓存占用
    static let audioCacheCleared = Notification.Name("tingshu.audioCacheCleared")
    /// 书架搜索失败 → 「用其他源搜」：把关键词送到浏览页
    static let browseSearchKeyword = Notification.Name("tingshu.browseSearchKeyword")
    /// 【2026-12-09】首页右上角放大镜 → 打开全网搜索（切到分类页签并聚焦搜索框）
    static let openGlobalSearch = Notification.Name("tingshu.openGlobalSearch")
    /// 登录态变化：各页面收到后刷新「引擎接管」与登录状态
    static let loginStateChanged = Notification.Name("tingshu.loginStateChanged")
}

// 【2026-12-09】去掉 private：CrashLog 的崩溃报告抬头也要用同一个格式。
// 两处各写一份的话，用户报上来的版本号可能和设置页显示的不一致。
extension Bundle {
    var versionText: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}
