package com.local.audiobook.core

/**
 * 非 UI 层文案表（W4 基础设施，2026-12-08）。
 *
 * 范围说明：**只做错误文案**（error.* 前缀）。站点名/标签/音效名是「数据」不是文案，
 * 不在这里翻译（TemplateSites / RecommendPrefs / XmlyEffects 一律不动）。
 *
 * 用法：
 *   L10n.current = L10n.Lang.EN      // 切换语言（App 启动/设置里调一次）
 *   L10n.t("error.network")          // 当前语言的可读文案
 *
 * 找不到 key 时原样返回 key —— 不会抛、不会返回空串，调用方永远有东西可显示。
 */
object L10n {

    enum class Lang { ZH, EN }

    /** 当前语言。Swift 侧通过 SharedBridge 设置；默认中文。 */
    var current: Lang = Lang.ZH

    /** key → (zh, en) */
    private val table: Map<String, Pair<String, String>> = mapOf(
        // --- 网络 / 传输（最常被用户看到） ---
        "error.network" to ("网络连接失败" to "Network error"),
        "error.network_weak" to ("网络不稳定，请稍后重试" to "Weak network, please retry"),
        "error.offline" to ("当前处于离线状态" to "You are offline"),
        "error.timeout" to ("请求超时" to "Request timed out"),
        "error.rate_limited" to ("请求太频繁，请稍后再试" to "Too many requests, try again later"),
        "error.server_busy" to ("服务器繁忙" to "Server busy"),
        "error.http" to ("服务器返回错误" to "Server error"),

        // --- 权限 / 内容 ---
        "error.auth" to ("需要登录" to "Login required"),
        "error.vip" to ("需要会员" to "Membership required"),
        "error.region" to ("该内容不在当前地区可用" to "Not available in your region"),
        "error.permission" to ("没有权限" to "Permission denied"),
        "error.not_found" to ("没有找到内容" to "Not found"),
        "error.album_missing" to ("专辑不存在" to "Album not found"),
        "error.track_missing" to ("曲目不存在" to "Track not found"),

        // --- 播放地址 / 解析 ---
        "error.parse" to ("解析失败" to "Failed to parse response"),
        "error.empty" to ("没有返回内容" to "Empty response"),
        "error.invalid_url" to ("地址无效" to "Invalid URL"),
        "error.unsupported_source" to ("不支持该来源" to "Unsupported source"),
        "error.audio_unavailable" to ("取不到播放地址" to "No playable audio URL"),
        "error.audio_only_web" to ("只拿到网页地址" to "Only a web page URL available"),
        "error.play_url_expired" to ("播放地址已过期，请重试" to "Playback URL expired, please retry"),
        "error.decrypt" to ("解密失败" to "Failed to decrypt"),

        // --- 本地 / 其它 ---
        "error.storage" to ("存储空间不足" to "Not enough storage"),
        "error.cancelled" to ("已取消" to "Cancelled"),
        "error.unknown" to ("未知错误" to "Unknown error"),
    )

    /** 取当前语言的文案；未知 key 原样返回，保证调用方永远有内容可显示。 */
    fun t(key: String): String {
        val entry = table[key] ?: return key
        return when (current) {
            Lang.ZH -> entry.first
            Lang.EN -> entry.second
        }
    }

    fun has(key: String): Boolean = table.containsKey(key)

    /** 全部 key（单测/自检用）。 */
    fun keys(): Set<String> = table.keys

    /** 某 key 的两种语言（单测用；运行时应一律走 t()）。 */
    fun both(key: String): Pair<String, String>? = table[key]
}
