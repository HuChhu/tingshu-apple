import SwiftUI
import WebKit

/// 源管理（2026-11-29 多书源）：
///   · 启用 = 搜索用，可同时开多个，搜索时所有启用源并发查，结果标明来源；
///   · 主页源 = 发现页 / 分类页用，恰好一个。
struct SourcesView: View {

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var all: [SharedBridge.SourceItem] = []
    /// 源表是否已经加载过（冷启动构造期间 all 为空，不能当成「一个源都没有」）
    @State private var loaded = false
    @State private var enabledIds: Set<String> = SourceSettings.enabled
    @State private var homeId: String = SourceSettings.defaultHome
    @State private var filter: SourceFilter = .all
    /// 正在登录哪个源（nil = 没有登录页）。三个源共用一套 WebView 流程，只换地址和标题。
    @State private var loginTarget: SourceLogin?
    /// [回归D R1] 行内按钮紧挨启用 Toggle，以前点一下"已登录"就直接登出，误触率很高。
    /// 改成二次确认；顶部账号卡的「退出登录」也走同一个确认（2026-12-02 真机：一点就退）。
    @State private var logoutTarget: SourceLogin?
    @State private var loggedIn = SharedBridge.loggedIn
    /// 酷我 / B站 的登录态只保存在本机（引擎侧还没有 cookieProvider），单独记一份
    @State private var savedLogins: Set<SourceLogin> = []

    enum SourceFilter: String, CaseIterable {
        case all = "全部"
        case native = "原生"
        case template = "模板站"
        case login = "需登录"
    }

    /// 三个可登录的源（2026-12-02 真机：只给喜马做了登录入口）。
    ///
    /// 纪律：喜马有引擎注入（SharedBridge.injectCookie / invalidateSession）；
    /// 酷我 / B站 引擎侧**还没有** cookieProvider（KuwoSource/BilibiliSource 自己造 kw_token / buvid3），
    /// 所以这两家只把 cookie 落到本机 + 日志注明「engine=pending」，界面上也不假装已接入。
    enum SourceLogin: String, Identifiable, CaseIterable {
        case ximalaya, kuwo, bilibili

        var id: String { rawValue }

        var name: String {
            switch self {
            case .ximalaya: return "喜马拉雅"
            case .kuwo: return "酷我"
            case .bilibili: return "哔哩哔哩"
            }
        }

        var loginTitle: String { "登录" + name }

        /// 判本地登录态 / 清 cookie 时看的域
        var cookieDomains: [String] {
            switch self {
            case .ximalaya: return ["ximalaya.com", "xmly.com"]
            case .kuwo: return ["kuwo.cn"]
            case .bilibili: return ["bilibili.com"]
            }
        }

        /// 登录 token 的 cookie 名。kuwo 的 kw_token 匿名也会发（播放器 csrf 用），
        /// 拿它当登录标志会误判成「已登录」，所以只认账号相关的几个。
        var loginCookieNames: [String] {
            switch self {
            case .ximalaya: return ["1&_token", "xmly"]
            case .kuwo: return ["userid", "nickname", "kw_uid"]
            case .bilibili: return ["SESSDATA", "DedeUserID"]
            }
        }

        /// 引擎是否真的接了这家登录态（只有喜马）
        var engineWired: Bool { self == .ximalaya }

        var urls: [URL] {
            switch self {
            case .ximalaya: return LoginEndpoints.candidates
            case .kuwo: return LoginEndpoints.kuwo
            case .bilibili: return LoginEndpoints.bilibili
            }
        }
    }

    /// 已启用的源（按源清单顺序），主页源只能从这里选
    private var enabledSources: [SharedBridge.SourceItem] {
        all.filter { enabledIds.contains($0.id) }
    }

    /// 一期看到的类型（模板站/蜻蜓/网易云被收窄后不会出现，筛选项跟着消失）
    private var availableFilters: [SourceFilter] {
        let kinds = Set(all.map { $0.kind })
        return SourceFilter.allCases.filter { f in
            switch f {
            case .all: return true
            case .native: return kinds.contains("native")
            case .template: return kinds.contains("template")
            case .login: return kinds.contains("login")
            }
        }
    }

    /// 当前筛选如果已经不可用（比如上次停在「模板站」），退回「全部」，别给用户一个空列表
    private var effectiveFilter: SourceFilter {
        availableFilters.contains(filter) ? filter : .all
    }

    private var shown: [SharedBridge.SourceItem] {
        switch effectiveFilter {
        case .all: return all
        case .native: return all.filter { $0.kind == "native" }
        case .template: return all.filter { $0.kind == "template" }
        case .login: return all.filter { $0.kind == "login" }
        }
    }

    var body: some View {
        // 【FK】页面级底部占位：直接挂在 content（List）上
        content
            .modifier(MiniBarSpacerModifier())
            // 两个退出入口（顶部账号卡 / 行内按钮）共用同一个二次确认
            .confirmationDialog(
                logoutTarget.map { "要退出「" + $0.name + "」的登录吗？" } ?? "要退出登录吗？",
                isPresented: Binding(
                    get: { logoutTarget != nil },
                    set: { if !$0 { logoutTarget = nil } }
                ),
                titleVisibility: .visible,
                presenting: logoutTarget
            ) { target in
                Button("退出登录", role: .destructive) { performLogout(target) }
                Button("取消", role: .cancel) { logoutTarget = nil }
            } message: { target in
                Text(target.engineWired
                     ? "退出后需要重新登录才能听会员内容。"
                     : "退出后会清除本机保存的「" + target.name + "」登录态（引擎侧尚未接入，不影响搜索与播放）。")
            }
    }

    @ViewBuilder
    private var content: some View {
        List {
            // 【S1】冷启动源表还在后台构造：先给转圈，别让用户看到空白列表
            if all.isEmpty && !loaded {
                Section {
                    HStack(spacing: DS.Space.s) {
                        ProgressView()
                        Text("正在加载书源…")
                            .font(DS.Font.footnote)
                            .foregroundStyle(DS.Palette.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Space.l)
                }
            }
            // 账号统一在这里：哪个源要登录就在对应行处理；喜马状态放最上面。
            // 2026-12-02 排版：标题行 / 状态行 / 操作行三段式，操作按钮和批量操作同宽同款，
            // 不再把「已登录 / 退出登录」挤在标题右边。
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(DS.Font.headline)
                            .foregroundStyle(loggedIn ? Theme.accent : DS.Palette.onSurfaceVariant)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("喜马拉雅账号")
                                .font(.subheadline.weight(.semibold))
                            Text(loggedIn ? "已登录 · 搜索与专辑接口可直连"
                                          : "未登录 · 会员内容与部分接口不可用")
                                .font(.caption)
                                .foregroundStyle(loggedIn ? DS.Palette.success : DS.Palette.onSurfaceVariant)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        if loggedIn {
                            // 【2026-12-10】退出登录不可逆（要重新扫码）：长按 1.2s 确认
                            HoldConfirmButton(action: { performLogout(.ximalaya) }) {
                                Text("退出登录")
                                    .frame(maxWidth: .infinity)
                                    .foregroundStyle(DS.Palette.error)
                            }
                        } else {
                            Button {
                                loginTarget = .ximalaya
                            } label: {
                                Text("登录").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(GlassButtonStyle(prominent: true))
                        }
                    }
                }
                .padding(.vertical, DS.Space.xxs)
            }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用的源会同时参与搜索，结果会标明来源。")
                        Text("发现页和分类页只用主页源。")
                    }
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                }

                Section {
                    homeRow
                } header: {
                    Text("主页源（发现 / 分类）")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                }

                Section {
                    // 三个按钮等宽：label 各自 maxWidth: .infinity，HStack 才会平分
                    HStack(spacing: 8) {
                        Button {
                            guard !all.isEmpty else { return }
                            SourceSettings.setEnabled(Set(all.map { $0.id }))
                        } label: {
                            Text("全选").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button {
                            SourceSettings.setEnabled([])
                        } label: {
                            Text("清空").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassButtonStyle())

                        Button {
                            SourceSettings.setEnabled(SourceSettings.defaultEnabled)
                        } label: {
                            Text("恢复默认").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(GlassButtonStyle(prominent: true))
                    }
                    .frame(maxWidth: .infinity)
                } header: {
                    Text("批量操作")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    if enabledIds.isEmpty {
                        Text("一个源都没启用，这样搜不到任何书。")
                            .foregroundStyle(Theme.accent)
                    }
                }

                // 只有一种类型时不显示筛选条（一期全是原生源，两个页签长得一模一样）
                if availableFilters.count > 2 {
                    Section {
                        Picker("筛选", selection: $filter) {
                            ForEach(availableFilters, id: \.self) { f in
                                Text(f.rawValue).tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }

                Section {
                    ForEach(shown, id: \.id) { src in
                        sourceRow(src)
                    }
                } header: {
                    Text("已启用 \(enabledIds.count) / \(all.count)").monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, PanelRow.leading)
                        .background(DS.Palette.surfaceDim)
                        .listRowInsets(EdgeInsets())
                } footer: {
                    Text("源来自第三方站点，稳定性与本 App 无关。关了不影响已收藏的书。")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(DS.Palette.surfaceDim.ignoresSafeArea())
            .navigationTitle("源管理")
            .sheet(item: $loginTarget) { target in
                loginSheet(target)
                    .presentationBackground(Color(uiColor: .systemBackground))
            }
            .onAppear { loggedIn = SharedBridge.loggedIn }
            .onAppear { refreshSavedLogins() }
            .onAppear { reload() }
            .task { await ensureSourcesLoaded() }
            .onReceive(NotificationCenter.default.publisher(for: SourceSettings.changed)) { _ in
                reload()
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
                .padding(.horizontal, DS.Space.gapTitle)
                .padding(.vertical, DS.Space.gapBar)
                // 【LG7】主页源是 Menu 的**可点 label**（L1 控件）：走全 App 唯一玻璃入口，
                // 不再手写材质/描边；几何（10/6 内边距、Layout.radiusImage）原样不动。
                .dsGlass(.control, radius: Layout.radiusImage)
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
                        .padding(.horizontal, 5)  // 微调，非尺度档位
                        .padding(.vertical, 1)  // 微调，非尺度档位
                        .background(
                            Capsule(style: .continuous)
                                .fill(SourceStyle.color(for: src.kind).opacity(0.14))
                        )
                }
                HStack(spacing: 6) {
                    Text(src.desc)
                        .font(.caption)
                        .foregroundStyle(DS.Palette.onSurfaceVariant)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                        .layoutPriority(1)
                    if let health = SourceSpeed.healthLabel(sourceId: src.id) {
                        Text(health)
                            .font(.caption2)
                            .foregroundStyle(health == "健康" ? DS.Palette.success : (health == "冷却中" ? DS.Palette.warning : DS.Palette.onSurfaceVariant))
                    }
                }
                Text(src.capabilityText)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            // 登录统一放在源管理：喜马 / 酷我 / B站 各一行入口
            if let login = SourceLogin(rawValue: src.id) {
                let on = isLoggedIn(login)
                Button(on ? "已登录" : "登录") {
                    if on {
                        logoutTarget = login          // 二次确认，不再一点就退
                    } else {
                        loginTarget = login
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(on ? DS.Palette.success : DS.Palette.primary)
                .buttonStyle(.plain)
                .padding(.trailing, DS.Space.xs)
            }

            Toggle("", isOn: Binding(
                get: { enabledIds.contains(src.id) },
                set: { on in setEnabled(src.id, on) }
            ))
            .labelsHidden()
        }
    }

    // MARK: - 登录

    /// 登录页：三个源同一套 WebView 流程，只换地址 / 标题 / 成功后的落库动作。
    ///
    /// 没有直接复用 WebViewContainer 的原因：它的标题写死「登录喜马拉雅」，
    /// 且成功判定只认喜马 cookie（CookieStore.isLoggedInNow）—— 酷我/B站登录完它不会回调。
    /// 底层仍是同一个 WebViewRepresentable（WKWebView 配置、失效地址自动切换都没变）。
    @ViewBuilder
    private func loginSheet(_ target: SourceLogin) -> some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text(target.engineWired
                     ? "登录时如果弹出拼图块，按住滑块拖到最右即可。滑块小的话可以双指放大页面。"
                     : "登录成功后点右上角「我已完成」。登录态会保存在本机；引擎侧尚未接入，暂不影响搜索与播放。")
                    .font(.caption2)
                    .foregroundStyle(DS.Palette.onSurfaceVariant)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, DS.Space.m)
                    .padding(.vertical, DS.Space.gapBar)
                    .frame(maxWidth: .infinity)
                    .background(DS.Palette.surface)

                WebViewRepresentable(urls: target.urls, onLoggedIn: { finishLogin(target) })
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle(target.loginTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { loginTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("我已完成") { finishLogin(target) }
                }
            }
        }
    }

    /// 本地是否已有这个源的登录态
    private func isLoggedIn(_ t: SourceLogin) -> Bool {
        switch t {
        case .ximalaya: return loggedIn
        case .kuwo, .bilibili: return savedLogins.contains(t)
        }
    }

    /// 登录完成：喜马走原来的注入路径（引擎立刻可用）；
    /// 酷我/B站只把 cookie 从 WKWebView 取出来落到本机，并在日志里注明引擎侧待接入。
    private func finishLogin(_ t: SourceLogin) {
        if t.engineWired {
            SharedBridge.invalidateSession()
            loggedIn = SharedBridge.loggedIn
            loginTarget = nil
            return
        }
        // WKWebView 的 cookie 不在 HTTPCookieStorage 里，必须显式拷出来（和 CookieStore 同一条纪律）。
        // 这里直接读 app 级 cookie store：登录页用的就是 .default()，两边是同一份。
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let mine = cookies.filter { c in t.cookieDomains.contains { c.domain.contains($0) } }
            for c in mine { HTTPCookieStorage.shared.setCookie(c) }
            CrashLog.write("LOGIN", "\(t.rawValue) cookie saved=\(mine.count)")
            DispatchQueue.main.async {
                // [复核4 R1] 只落盘不注入 = 本次进程内等于没登录（引擎要重启才拿到）。
                // 这里补注入：injectCookie 会读三个域并分别灌进喜马/酷我/B站 的 provider。
                SharedBridge.injectCookie()
                refreshSavedLogins()
                loginTarget = nil
            }
        }
    }

    /// 只认登录 token：kuwo 的 kw_token 匿名也会发，拿它当登录标志会误判
    private func refreshSavedLogins() {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        var next: Set<SourceLogin> = []
        for t in SourceLogin.allCases where !t.engineWired {
            let hit = cookies.contains { c in
                t.cookieDomains.contains { c.domain.contains($0) }
                    && t.loginCookieNames.contains { c.name == $0 }
                    && !c.value.isEmpty
            }
            if hit { next.insert(t) }
        }
        if next != savedLogins { savedLogins = next }
    }

    /// 退出登录：喜马清喜马域的 cookie 并让引擎重读；酷我/B站只删本公司域的 cookie
    private func performLogout(_ t: SourceLogin) {
        logoutTarget = nil
        if t.engineWired {
            CookieStore.clearAll()
            SharedBridge.invalidateSession()
            loggedIn = false
            // 【B19】清喜马只动了喜马域；酷我/B站的登录态还在 HTTPCookieStorage 里，
            // 重算一次，避免它们的「已登录」显示因为这次登出被误标成未登录（或反之）而漂移。
            refreshSavedLogins()
            return
        }
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        for c in cookies where t.cookieDomains.contains(where: { c.domain.contains($0) }) {
            HTTPCookieStorage.shared.deleteCookie(c)
        }
        CrashLog.write("LOGIN", "\(t.rawValue) cookie cleared")
        // [复核4 R2] 退出后必须重灌，否则引擎在本进程内继续带旧 cookie 发请求。
        SharedBridge.injectCookie()
        savedLogins.remove(t)
    }

    // MARK: - 状态

    /// 开关落下立刻写盘并刷新本页；SourceSettings 会发通知，别的页面自己监听
    private func setEnabled(_ id: String, _ on: Bool) {
        SourceSettings.setEnabled(id, on)
        reload()
    }

    /// 冷启动源表还没热：等一次后台构造，别让用户看到空列表（复审 A）
    private func ensureSourcesLoaded() async {
        if !all.isEmpty { loaded = true; return }
        let list = await Task.detached { SharedBridge.allSources() }.value
        all = phaseOneOnly(list)
        enabledIds = SourceSettings.enabled
        homeId = SourceSettings.homeSourceId
        loaded = true
    }

    private func reload() {
        all = phaseOneOnly(SharedBridge.sourcesIfReady ?? [])
        enabledIds = SourceSettings.enabled
        homeId = SourceSettings.homeSourceId
        refreshSavedLogins()
    }

    /// 一期只列白名单里的源：模板站 / 蜻蜓 / 网易云的实现都还在 registry 里，只是不出现在这里
    private func phaseOneOnly(_ list: [SharedBridge.SourceItem]) -> [SharedBridge.SourceItem] {
        list.filter { SourceSettings.isPhaseOne($0.id) }
    }
}
