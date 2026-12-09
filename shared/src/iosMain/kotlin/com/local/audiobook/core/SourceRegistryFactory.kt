package com.local.audiobook.core

import com.local.audiobook.core.net.IosJsonFetcher
import com.local.audiobook.core.net.installNetRecorder
import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpTimeout
import io.ktor.client.engine.darwin.Darwin

/**
 * 给 Swift 用的 SourceRegistry 工厂。
 *
 * 【为什么需要】壳的白名单禁止 import Ktor（见 check-whitelist.sh），
 * 所以 HttpClient / Darwin 必须在 Kotlin 侧构好再传出去。
 * Swift 侧只需要：SharedBridge.allSources() / search(...)，不碰 Ktor。
 */
object SourceRegistryFactory {

    /**
     * 由壳注入的真实登录态。
     *
     * 关键修复（装机反馈 2026-11-23）：
     * 之前这里写死返回 null —— 不管用户在设置页登没登录，
     * 引擎永远拿不到 Cookie，登录版永远报「需要登录」。
     * 现在改成可变实现：壳在启动和登录成功后调用 setCookie(...)，
     * 把 CookieStore 里的真实 Cookie 灌进来。
     */
    private var injectedCookie: String? = null

    /**
     * 壳在登录成功 / 启动时刷新的「重读钩子」。
     *
     * 【2026-11-25】以前 refresh() 是空实现，什么都没做。
     * 引擎在 XimalayaAudioExtractor 遇到 need_login 时会调 refresh() 期望重读登录态，
     * 走这条通道就是空转 —— Cookie 过期后同一进程内永远恢复不了，
     * 用户只能杀掉 App 重开。现在把壳的注入动作接上来。
     */
    private var onRefresh: () -> Unit = {}

    var cookieProvider: CookieProvider = object : CookieProvider {
        override suspend fun cookie(): String? = injectedCookie
        override suspend fun refresh() { onRefresh() }
    }

    /** 壳注册：refresh() 被调用时怎么重读 Cookie（一般就是 SharedBridge.injectCookie） */
    fun setRefreshHook(hook: () -> Unit) { onRefresh = hook }

    /** 壳调用：把 HTTPCookieStorage 里的喜马拉雅 Cookie 串灌进引擎 */
    fun setCookie(cookie: String?) {
        injectedCookie = cookie
    }

    /** 供壳查询当前注入状态（排障用） */
    fun currentCookieLength(): Int = injectedCookie?.length ?: 0

    /// [2026-12-02] 酷我 / B站 登录态注入（与喜马分开存，别混用）。
    /// 壳在登录成功后调用；退出时传 null。
    fun setKuwoCookie(cookie: String?) {
        com.local.audiobook.core.KuwoSessionCookie.value = cookie
    }

    fun setBiliCookie(cookie: String?) {
        com.local.audiobook.core.BiliSessionCookie.value = cookie
    }

    private val singleton: SourceRegistry by lazy {
        SourceRegistry(
            fetcher = IosJsonFetcher(
                HttpClient(Darwin) {
                    // [2026-12-02 实测] 喜马 www.ximalaya.com/album/{id} 现在返回 301 ->
                    // m.ximalaya.com/album/{id}?source=pc_jump。Ktor 的 followRedirects 默认 false，
                    // 于是用网页地址形式的专辑会拿到 301 被判失败、详情 0 集。
                    // 桌面 CLI 一直是 true，所以本地能过、真机不能过 —— 这类差异最难查，写死在这里。
                    followRedirects = true
                    // Swift 席 P0-2：默认 60s 会把半死站点卡死在「解析地址…」。
                    // 实测席补充：aj006 播放页要 29.8s 才拉完（247KB 慢站），
                    // 20s 会把本来能播的源判死。
                    // 折中：连接 12s（连不上就是连不上），
                    //       请求 32s（够慢站拉完，又不至于让用户干等一分钟）。
                    install(HttpTimeout) {
                        requestTimeoutMillis = 45_000
                        connectTimeoutMillis = 12_000
                        socketTimeoutMillis = 45_000
                    }
                    // 引擎请求回传（与 TingshuApp 的 client 共用一个 256 条环形缓冲）：
                    // 这个 client 跑的是所有「源」的搜索/详情/取址，真机排障全靠它。
                    installNetRecorder()
                }
            ),
            nowMs = { PlatformClock.nowMs() },
            cookieProvider = cookieProvider,
        )
    }

    /** 全局单例（共用连接池） */
    fun registry(): SourceRegistry = singleton
}
