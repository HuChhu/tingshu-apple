package com.local.audiobook.core.engine

import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 喜马拉雅多档音质：解析 + 探测。
 *
 * ============ 事实边界（2026-12-01，写代码前先读） ============
 * · 匿名 mobwsa / baseInfo 只有 64k（playUrl64）和 32k（playUrl32）—— 这是实测过的。
 * · 128k / 320k **没有**匿名可达的端点；网页 `revision/play/v1/audio` 是唯一候选，
 *   它被 dws 风控接管，匿名必 404。带登录 Cookie + 桌面 UA + Referer 时才**可能**返回高码率。
 *   所以这条路我们按「尽力而为」实现：成功就升档，失败就回落，绝不让播放失败。
 * · `data` 里到底哪个字段挂着多档列表**没有实测样本**，所以：
 *     一律按「可选字段」解析，认不出就当没有；宁可少一个档位，绝不编造一个。
 *
 * ============ 回退语义 ============
 *   probe() 返回空列表 == 「这个账号/这一集没有更高档位」，调用方照旧走 baseInfo。
 *   probe() 从不抛业务异常（网络/解析/风控一律吞掉），只可能被协程取消打断。
 */
object XimalayaQualityParser {

    /** 可能是「多档列表」的字段名；拼写未知，全部当可选处理 */
    private val LIST_KEYS = listOf(
        "trackQualityList", "trackQualities", "qualityList", "qualities",
        "trackQualitys", "qualityOptions", "qualityLevelList", "audioQualityList",
    )

    /** 可能是「地址」的字段名（同一条轨不同版本用过不同拼写） */
    private val URL_KEYS = listOf("src", "url", "playUrl", "playUrl64", "playUrl32", "srcUrl", "file", "path")

    /** 可能是「展示名」的字段名 */
    private val LABEL_KEYS = listOf("name", "label", "qualityName", "quality", "displayName", "title")

    /** 可能是「码率(kbps)」的字段名 */
    private val KBPS_KEYS = listOf("bitrate", "bitRate", "kbps", "bit", "bizBitrate")

    /** 可能是「档位序号」的字段名（没有码率时才退而用 Qn 表示） */
    private val LEVEL_KEYS = listOf("qualityLevel", "level", "qualityId", "id")

    /**
     * 解析 `revision/play/v1/audio` 的响应。纯函数，无网络、无日志。
     *
     * 只认 ret=200/0（喜马两套写法都有）；其它 ret（404 未登录 / 999 限流 / 风控）
     * 一律返回空 —— 那说明这一档拿不到，调用方必须回落。
     */
    fun parse(json: JsonObject): List<QualityLevel> {
        val ret = (json["ret"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull()
        if (ret != null && ret != 0 && ret != 200) return emptyList()
        val data = json["data"] as? JsonObject ?: return emptyList()

        val out = ArrayList<QualityLevel>()

        // ① 多档列表（字段名未证实 → 逐个试，认不出的条目直接跳过）
        for (key in LIST_KEYS) {
            val arr = data[key] as? JsonArray ?: continue
            for (el in arr) {
                val o = el as? JsonObject ?: continue
                val url = str(o, URL_KEYS) ?: continue
                out.add(QualityLevel(labelOf(o), url))
            }
        }

        // ② 单条主地址：这是**一定有**的那个字段（网页播放器就播它）
        str(data, listOf("src", "playUrl", "playUrl64", "url", "srcUrl"))?.let {
            out.add(QualityLevel(labelOf(data), it))
        }

        return QualityOptions.merge(out)
    }

    /** 展示名：优先真实码率 → 上游给的 name → 档位序号 → 「默认」 */
    private fun labelOf(o: JsonObject): String {
        val raw = num(o, KBPS_KEYS)
        if (raw != null && raw > 0) {
            // 有的接口给 64000（bit/s），有的给 64（kbps）；>1000 按 bit/s 折算
            val kbps = if (raw > 1000) raw / 1000 else raw
            if (kbps in 8..1000) return kbps.toString() + "k"
        }
        str(o, LABEL_KEYS)?.let { if (it.isNotBlank()) return it }
        num(o, LEVEL_KEYS)?.let { return "Q" + it }
        return "默认"
    }

    private fun str(o: JsonObject, keys: List<String>): String? {
        for (k in keys) {
            val v = o[k] ?: continue
            if (v is JsonNull) continue
            val c = (v as? JsonPrimitive)?.content ?: continue
            if (c.isNotBlank()) return c
        }
        return null
    }

    private fun num(o: JsonObject, keys: List<String>): Long? {
        for (k in keys) {
            val v = o[k] as? JsonPrimitive ?: continue
            if (v is JsonNull) continue
            v.content.trim().toLongOrNull()?.let { return it }
        }
        return null
    }

    /** 仅供测试：把任意 JsonElement 收窄成对象 */
    internal fun asObject(el: JsonElement?): JsonObject? = el as? JsonObject
}

/**
 * 登录态多档探测。**只在有 Cookie 时发请求**：
 * 匿名打这个端点必 404（风控），白花一次限速额度还会拖慢播放。
 */
class XimalayaQualityProbe(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val cookieProvider: CookieProvider,
    /**
     * 签名用的时间戳来源。**生产必须传真实时钟**：xm-sign 里前 8 位就是这个毫秒数，
     * 传 0 签出来的串服务端不认（等价于没签）。默认值只服务单测。
     */
    private val nowMs: () -> Long = { 0L },
) {

    /**
     * 拿这一集的真实档位；任何失败都返回空列表（调用方回落 baseInfo）。
     *
     * [cookie] 允许调用方把**已经读到的**登录态传进来：CookieProvider 在 iOS 侧可能要唤醒
     * WKWebView 取 HTTPCookieStorage，一次播放里读两遍既慢又可能拿到不一致的值。
     *
     * 【2026-12-01 真机证据】1080p 版日志里 `quality levels=0`，probe 全挂 —— 因为没带 xm-sign。
     * 现在带签名打，并且**每一步都留 status 日志**（QUALITY probe status=...），
     * 真机再失败时能直接看出是 404（签名不对）/ 风控 / 字段不认识，而不是只有一句"0 档"。
     */
    /**
     * 拿这一集的真实档位；任何失败都返回空列表（调用方回落 baseInfo 的 64k）。
     *
     * 【2026-12-02 换路】主路改成 `mobile-playpage/track/v3/baseInfo`（新版 AES xm-sign +
     * 加密 playUrlList，见 [XimalayaPlaypageProbe]）。老的 `revision/play/v1/audio` 试过两套签名
     * （v1 摘要 / 2022 文章版 md5），真机与命令行**都是 404**，不再白打那两次请求。
     *
     * [cookie] 允许调用方把**已经读到的**登录态传进来：CookieProvider 在 iOS 侧可能要唤醒
     * WKWebView 取 HTTPCookieStorage，一次播放里读两遍既慢又可能拿到不一致的值。
     */
    suspend fun probe(trackId: Long, cookie: String? = null): List<QualityLevel> {
        if (trackId <= 0L) return emptyList()
        val c = cookie ?: runCatching { cookieProvider.cookie() }.getOrNull()
        val levels = XimalayaPlaypageProbe(fetcher, throttle, cookieProvider, nowMs).probe(trackId, c)
        if (levels.isEmpty()) {
            QualityLog.probe("ximalaya", -1, "fallback=baseInfo reason=playpage-empty")
        }
        return levels
    }
}
