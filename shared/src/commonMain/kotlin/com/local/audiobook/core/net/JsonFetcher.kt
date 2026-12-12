package com.local.audiobook.core.net

/**
 * 一次抓取的结果。
 *
 * 【2026-12-01 扩展】Ok 增加 [headers] 与 [contentLength]（都有默认值，既有构造点零改动）：
 *  · headers  —— 需要读 `Set-Cookie` 的站点（酷我 kw_token 就只走响应头）没有它就实现不了；
 *  · contentLength —— 判断"拿到的到底是不是正片"（酷我对无版权曲目会回 11 秒版权提示音，
 *    实测 181 KB；正片通常几 MB）。没有长度就只能靠猜。
 * 两个字段都是**可选信息**：拿不到就是空表 / -1，调用方必须按"未知"处理。
 */
sealed interface FetchOutcome {
    data class Ok(
        val httpStatus: Int,
        val text: String,
        val headers: Map<String, String> = emptyMap(),
        val contentLength: Long = -1L,
    ) : FetchOutcome
    data class Failed(val kind: String, val detail: String) : FetchOutcome
}

interface JsonFetcher {
    suspend fun get(url: String, headers: Map<String, String>): FetchOutcome

    /**
     * POST 表单。默认实现退回 GET（iOS 壳的 IosJsonFetcher 尚未实现 POST 时
     * 至少不会编译不过 —— 调用方拿到的结果会像"没登录/接口拒绝"一样被跳过）。
     */
    suspend fun post(url: String, headers: Map<String, String>, form: Map<String, String>): FetchOutcome =
        get(url, headers)

    /**
     * JSON POST（`Content-Type: application/json`，body 原样）。
     * 默认不支持 —— 平台实现必须覆盖（jvm/ios 的 Ktor 实现已覆盖）。
     * 单独开一个方法是因为 [post] 的签名是表单（Map），把 JSON 塞进表单字段会被服务器当表单解析。
     */
    suspend fun postJson(url: String, headers: Map<String, String>, jsonBody: String): FetchOutcome =
        FetchOutcome.Failed("Unsupported", "postJson")

    /**
     * 只取响应元信息（Content-Length / Content-Type），不下载正文。
     * 默认返回 null = 这个平台没实现，调用方按"量不到"处理，**不能**当成失败。
     *
     * 用途：酷我 anti.s 回落时判断是不是 11 秒版权提示音（<300 KB）。
     * 拿不到长度也要能播 —— 所以这是可选能力，不是契约要求。
     */
    suspend fun head(url: String, headers: Map<String, String>): FetchOutcome? = null
}
