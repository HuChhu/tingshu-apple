import Foundation
import WebKit

/// 触点 3/5：Cookie 显式拷贝（iOS席纪律：两处存储互不相通）。
/// WKWebView 的 Cookie 落在 WKHTTPCookieStore；底层网络层读的是
/// URLSession 共享的 HTTPCookieStorage.shared。方向 1：登录/过码后 WebView → 共享存储；
/// 方向 2：需要 WebView 复用既有登录态时共享存储 → WebView 回灌。
enum CookieStore {
    /// 需要覆盖的域名（与 Kotlin 侧 XimalayaSessionRules.COOKIE_URLS 一致）
    static let hosts = ["www.ximalaya.com", "m.ximalaya.com", "passport.ximalaya.com", "ximalaya.com"]

    /// host 精确匹配：cookie.domain 为 host 本身，或为以 '.' 开头的父域后缀。
    /// 不匹配一律不拷（头部纪律同源：宁缺勿滥）。
    static func domainMatches(_ cookieDomain: String?, _ host: String) -> Bool {
        guard let cd = cookieDomain?.lowercased(), !host.isEmpty else { return false }
        let h = host.lowercased()
        if cd == h { return true }
        if cd.hasPrefix(".") { return h.hasSuffix(cd) || h == String(cd.dropFirst()) }
        return false
    }

    /// WebView → 共享存储，按 host 精确过滤（头部纪律同源：不匹配不拷）
    static func copyFromWebView(_ webView: WKWebView, host: String) async {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        let cookies = await withCheckedContinuation { (c: CheckedContinuation<[HTTPCookie], Never>) in
            store.getAllCookies { c.resume(returning: $0) }
        }
        for cookie in cookies where domainMatches(cookie.domain, host) {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    /// 多 host 全量同步（登录结束调用：passport / www / m 三个域都要拉）
    static func copyAllFromWebView(_ webView: WKWebView) async {
        for h in hosts { await copyFromWebView(webView, host: h) }
    }

    /// 共享存储 → WebView 回灌，按 host 精确过滤
    static func restore(into webView: WKWebView, host: String) async {
        let store = webView.configuration.websiteDataStore.httpCookieStore
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where domainMatches(cookie.domain, host) {
            await store.setCookie(cookie)
        }
    }

    /// 当前共享存储里属于喜马拉雅的 cookie（只读快照）
    static func ximalayaCookies() -> [HTTPCookie] {
        (HTTPCookieStorage.shared.cookies ?? []).filter { c in
            hosts.contains { domainMatches(c.domain, $0) }
        }
    }

    /// 拼成 Cookie 头的扁平字典（name -> value）
    static func flatMap() -> [String: String] {
        var out: [String: String] = [:]
        for c in ximalayaCookies() { out[c.name] = c.value }
        return out
    }

    // MARK: - 酷我 / B站（2026-12-02 登录接入）

    static let kuwoHosts = ["kuwo.cn", "www.kuwo.cn", "passport.kuwo.cn", "m.kuwo.cn"]
    static let biliHosts = ["bilibili.com", "www.bilibili.com", "passport.bilibili.com", "m.bilibili.com"]

    /// 指定域名的 Cookie 头（"k=v; k2=v2"）；没有返回 nil
    static func cookieHeader(hosts: [String]) -> String? {
        let all = HTTPCookieStorage.shared.cookies ?? []
        let picked = all.filter { c in hosts.contains { domainMatches(c.domain, $0) } }
        guard !picked.isEmpty else { return nil }
        return picked.map { $0.name + "=" + $0.value }.joined(separator: "; ")
    }

    /// 退出指定源：只删属于它的域名，别动别的源
    static func clear(hosts: [String]) {
        let all = HTTPCookieStorage.shared.cookies ?? []
        for c in all where hosts.contains(where: { domainMatches(c.domain, $0) }) {
            HTTPCookieStorage.shared.deleteCookie(c)
        }
        // [复核4 R3] 这里**不能**无条件 removeData([.cookies])：
        // 喜马登录 WebView 用的是同一个 .default() 存储，那样会把喜马登录态一起清掉。
        // 这个通用入口只清 HTTPCookieStorage（引擎/网络层读的就是它）；
        // 喜马登出的 WebKit 侧按域删除见 clearAll()。
    }

    /// 清空所有已存的喜马拉雅 cookie（登出）
    static func clearAll() {
        for c in ximalayaCookies() { HTTPCookieStorage.shared.deleteCookie(c) }
        // [回归C R4] 登录 WebView 用的是 .default() 持久数据存储，只清 HTTPCookieStorage
        // 是清不干净的：再点登录时 WKWebView 带着旧 cookie 直接是已登录态，
        // 登录回调又把它抄回 HTTPCookieStorage —— 用户看到"退了又自己登回来"。
        //
        // 【B19】不能再用 removeData(ofTypes: [WKWebsiteDataTypeCookies])：那是不分域的整库删除，
        // 会把同用 .default() 存储的酷我/B站登录态一起清掉。改成按域逐条 delete。
        let store = WKWebsiteDataStore.default().httpCookieStore
        store.getAllCookies { cookies in
            for c in cookies where isXimalayaCookieDomain(c.domain) {
                store.delete(c)
            }
        }
    }

    /// 喜马拉雅系域（含子域）：ximalaya.com / xmly.com。
    private static func isXimalayaCookieDomain(_ domain: String?) -> Bool {
        guard let d = domain?.lowercased(), !d.isEmpty else { return false }
        for base in ["ximalaya.com", "xmly.com"] where d == base || d.hasSuffix("." + base) {
            return true
        }
        return false
    }

    /// 登录态判定（与 Kotlin 侧 XimalayaSessionRules.isLoggedIn 同规则：
    /// 有 1&_token 即登录；或 xmly + 1&_device 同时在。）
    static func isLoggedIn(_ cookies: [String: String]) -> Bool {
        if cookies["1&_token"] != nil { return true }
        return cookies["xmly"] != nil && cookies["1&_device"] != nil
    }

    static var isLoggedInNow: Bool { isLoggedIn(flatMap()) }
}
