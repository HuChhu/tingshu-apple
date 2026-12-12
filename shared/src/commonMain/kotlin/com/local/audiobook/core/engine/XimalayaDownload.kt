package com.local.audiobook.core.engine

import com.local.audiobook.core.CancelToken
import com.local.audiobook.core.CookieProvider
import com.local.audiobook.core.NeverCancelled
import com.local.audiobook.core.SourceErrors
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * 喜马下载能力（引擎侧，2026-12-03）。
 *
 * ============ 事实依据（用户逆向报告 + 本机实测） ============
 * · 档位清单：`GET mobile/download/track/quality/list/ts-<ms>?trackId=<id>`
 *   → `data[{qualityLevel, qualityName, fileSize, hasAuthorized, desc}]`
 *   实测 trackId=2015326：0 标准 853,043B / 1 高清 1,681,400B；
 *   trackId=666248221（VIP）：多了 2 超高 10,844,770B（hasAuthorized=false）。
 * · `download/v2/track` 要 App 进程内 `x-tk` 票据，第三方拿不到（实测 400）→ **不走它**。
 * · 真正能下的地址来自 playpage 的 playUrlList（24k~128k 七档，解密后是
 *   `audiopay.cos.tx.xmcdn.com` 上的真实文件）→ 本文件复用 [XimalayaPlaypageProbe]。
 *
 * ============ 平台边界 ============
 * commonMain 没有 File/InputStream，所以**流式下载用两个注入接口**：
 *   [XimalayaByteSource]（按块读网络）与 [XimalayaDownloadSink]（顺序写文件）。
 * JVM/iOS 各实现一份即可；本文件只负责"档位 → 地址 → 分块落盘 → 校验"的编排。
 */
data class XimalayaDownloadLevel(
    /** 官方档位号：0 标准 / 1 高清 / 2 超高 / 3 无损 */
    val qualityLevel: Int,
    val qualityName: String,
    /** 上游给的字节数；0 = 没给（不能当成 0 字节文件） */
    val fileSize: Long,
    /** 这个账号/这一集能不能下这一档 */
    val hasAuthorized: Boolean,
    val desc: String,
    /** false = 上游 quality/list 里压根没有这一档（界面要显示"源未提供"） */
    val provided: Boolean = true,
)

/** quality/list 解析（纯函数，单测覆盖）。固定返回 0..3 四档，缺的标 provided=false。 */
object XimalayaDownloadQualityParser {

    val ALL_LEVELS = listOf(0, 1, 2, 3)

    fun defaultName(level: Int): String = when (level) {
        0 -> "标准音质"
        1 -> "高清音质"
        2 -> "超高音质"
        3 -> "无损音质"
        else -> "第" + level + "档"
    }

    fun parse(json: JsonObject): List<XimalayaDownloadLevel> {
        val ret = (json["ret"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull()
        val data = json["data"] as? JsonArray
        if ((ret != null && ret != 0) || data == null) {
            return ALL_LEVELS.map {
                XimalayaDownloadLevel(it, "源未提供", 0L, false, "", provided = false)
            }
        }
        val got = LinkedHashMap<Int, XimalayaDownloadLevel>()
        for (el in data) {
            val o = el as? JsonObject ?: continue
            val lvl = (o["qualityLevel"] as? JsonPrimitive)?.content?.trim()?.toIntOrNull() ?: continue
            if (lvl !in ALL_LEVELS) continue
            got[lvl] = XimalayaDownloadLevel(
                qualityLevel = lvl,
                qualityName = (o["qualityName"] as? JsonPrimitive)?.content?.trim()?.takeIf { it.isNotEmpty() }
                    ?: defaultName(lvl),
                fileSize = (o["fileSize"] as? JsonPrimitive)?.content?.trim()?.toLongOrNull() ?: 0L,
                hasAuthorized = (o["hasAuthorized"] as? JsonPrimitive)?.content?.trim() == "true",
                desc = (o["desc"] as? JsonPrimitive)?.content.orEmpty(),
            )
        }
        // 缺档也要给出条目：界面显示「源未提供」，而不是"0 档"或空白
        return ALL_LEVELS.map { lvl ->
            got[lvl] ?: XimalayaDownloadLevel(lvl, "源未提供", 0L, false, "", provided = false)
        }
    }
}

/** 拉取某一集的下载档位清单；失败返回空列表（调用方按"拿不到"处理，绝不编档位）。 */
class XimalayaDownloadQualityList(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val nowMs: () -> Long = { 0L },
) {
    suspend fun fetch(trackId: Long): List<XimalayaDownloadLevel> {
        if (trackId <= 0L) return emptyList()
        val url = OpenRoutes.downloadQualityList(trackId, nowMs())
        val resp = throttle.run {
            fetcher.get(url, mapOf("User-Agent" to OpenRoutes.PLAY_PAGE_UA, "Accept" to "application/json"))
        }
        if (resp !is FetchOutcome.Ok) {
            DownloadLog.qualityFailed(trackId, (resp as? FetchOutcome.Failed)?.kind ?: "?")
            return emptyList()
        }
        val json = runCatching { Json.parseToJsonElement(resp.text) as? JsonObject }.getOrNull()
        if (json == null) {
            DownloadLog.qualityFailed(trackId, "non-json")
            return emptyList()
        }
        val levels = XimalayaDownloadQualityParser.parse(json)
        DownloadLog.quality(trackId, levels)
        return levels
    }
}

/**
 * qualityLevel → playpage 档位（按码率区间取该区间里最高的那一档）。
 *
 * 依据：playpage 实测七档 24/32/64/66/128k；官方档位 0 标准≈24-32k、1 高清≈64k、
 * 2 超高≈128k、3 无损（当前 playpage 源未提供）。**不造档位**：区间里没有就返回 null。
 */
object XimalayaDownloadPlanner {

    /** 档位对应的码率区间（kbps，闭区间）；null = 无损（要求 flac/lossless 标签） */
    fun kbpsRange(level: Int): IntRange? = when (level) {
        0 -> 8..32
        1 -> 33..96
        2 -> 97..192
        else -> null
    }

    fun pick(levels: List<QualityLevel>, level: Int): QualityLevel? {
        if (levels.isEmpty()) return null
        if (level >= 3) {
            // 无损：只认标签里明确写了 flac/lossless/hires 的档
            return levels.filter { QualityOptions.kbpsOf(it.label) >= 1000 }
                .maxByOrNull { QualityOptions.kbpsOf(it.label) }
        }
        val range = kbpsRange(level) ?: return null
        return levels.filter { QualityOptions.kbpsOf(it.label) in range }
            .maxByOrNull { QualityOptions.kbpsOf(it.label) }
    }
}

/** 一次下载的完整参数：地址 + 请求头 + 估算体积 + 实际选中的档位标签 */
data class XimalayaDownloadPlan(
    val trackId: Long,
    val qualityLevel: Int,
    val qualityName: String,
    val url: String,
    val headers: Map<String, String>,
    /** quality/list 给的字节数；0 = 未知（下载时只校验"实际写入 == 数据源回报"） */
    val expectedBytes: Long,
    /** playpage 上真实选中的档位（如 128k / 66k），便于日志对账 */
    val tierLabel: String,
)

/**
 * 组装下载计划：playpage 取真实地址 + quality/list 取档位名与体积。
 *
 * 任一必要环节拿不到就返回 null（调用方提示"这一档拿不到"），**不猜地址**。
 */
class XimalayaDownloadSource(
    private val fetcher: JsonFetcher,
    private val throttle: RequestThrottle,
    private val cookieProvider: CookieProvider,
    private val nowMs: () -> Long = { 0L },
) {
    suspend fun plan(trackId: Long, level: Int, cookie: String? = null): XimalayaDownloadPlan? {
        if (trackId <= 0L) return null
        val tiers = XimalayaPlaypageProbe(fetcher, throttle, cookieProvider, nowMs).probe(trackId, cookie)
        val picked = XimalayaDownloadPlanner.pick(tiers, level)
        DownloadLog.plan(trackId, level, tiers, picked)
        if (picked == null) return null
        // 档位名/体积是"锦上添花"：拿不到也不影响下载，只是 UI 少一个估算体积
        val meta = runCatching { XimalayaDownloadQualityList(fetcher, throttle, nowMs).fetch(trackId) }
            .getOrDefault(emptyList())
            .firstOrNull { it.qualityLevel == level }
        return XimalayaDownloadPlan(
            trackId = trackId,
            qualityLevel = level,
            qualityName = meta?.qualityName ?: XimalayaDownloadQualityParser.defaultName(level),
            url = picked.url,
            headers = AudioUrlHeaders.headersFor(picked.url),
            expectedBytes = meta?.fileSize ?: 0L,
            tierLabel = picked.label,
        )
    }
}

/**
 * 平台注入：按块读网络。实现方负责真正的流式读取（JVM: InputStream/OkHttp，iOS: URLSession dataTask）。
 * 每读到一块就调用 [onChunk]；返回**实际读到的总字节数**。取消时应当抛 CancellationException。
 */
fun interface XimalayaByteSource {
    suspend fun read(
        url: String,
        headers: Map<String, String>,
        onChunk: suspend (buffer: ByteArray, length: Int) -> Unit,
    ): Long
}

/** 平台注入：顺序写文件。实现方负责 handle 的生命周期（close 必须幂等）。 */
interface XimalayaDownloadSink {
    suspend fun write(buffer: ByteArray, offset: Int, length: Int)
    suspend fun close()
}

/**
 * 流式下载器：**分块落盘**，不把整首读进内存；支持取消；校验总字节数。
 *
 * 校验口径：
 *  · `written` 必须等于数据源回报的 `total`（流被截断 → 抛 ParseFailed）；
 *  · `plan.expectedBytes > 0` 时还要求 `total == expectedBytes`（quality/list 的 fileSize）。
 */
class XimalayaDownloader(private val source: XimalayaByteSource) {

    suspend fun download(
        plan: XimalayaDownloadPlan,
        sink: XimalayaDownloadSink,
        cancel: CancelToken = NeverCancelled,
        onProgress: (written: Long, expected: Long) -> Unit = { _, _ -> },
    ): Long {
        DownloadLog.start(plan)
        var written = 0L
        try {
            val total = source.read(plan.url, plan.headers) { buffer, length ->
                if (cancel.isCancelled) {
                    throw kotlinx.coroutines.CancellationException(
                        "download cancelled after " + written + " bytes",
                    )
                }
                if (length > 0) {
                    sink.write(buffer, 0, length)
                    written += length
                    onProgress(written, plan.expectedBytes)
                }
            }
            if (total != written) {
                throw SourceErrors.ParseFailed(
                    "下载数据不完整：写入 " + written + " / 数据源 " + total + " 字节",
                )
            }
            if (plan.expectedBytes > 0L && total != plan.expectedBytes) {
                throw SourceErrors.ParseFailed(
                    "下载体积不符：实际 " + total + " / 清单 " + plan.expectedBytes + " 字节",
                )
            }
            DownloadLog.done(plan, total)
            return total
        } catch (e: Throwable) {
            DownloadLog.failed(plan, written, e::class.simpleName ?: "Error")
            throw e
        } finally {
            runCatching { sink.close() }
        }
    }
}

/** 下载日志：只记 track/档位/字节数，**不打印 url 与 cookie**。 */
object DownloadLog {
    fun quality(trackId: Long, levels: List<XimalayaDownloadLevel>) {
        val s = levels.joinToString(",") { l ->
            l.qualityLevel.toString() + ":" + l.qualityName + (if (l.provided) "(" + l.fileSize + ")" else "(未提供)")
        }
        println("DL quality track=" + trackId + " levels=" + s)
    }

    fun qualityFailed(trackId: Long, reason: String) {
        println("DL quality track=" + trackId + " failed=" + reason)
    }

    fun plan(trackId: Long, level: Int, tiers: List<QualityLevel>, picked: QualityLevel?) {
        println(
            "DL plan track=" + trackId + " level=" + level +
                " tiers=" + tiers.joinToString(",") { it.label } +
                " picked=" + (picked?.label ?: "-"),
        )
    }

    fun start(plan: XimalayaDownloadPlan) {
        println("DL start track=" + plan.trackId + " level=" + plan.qualityLevel +
            " tier=" + plan.tierLabel + " bytes=" + plan.expectedBytes)
    }

    fun done(plan: XimalayaDownloadPlan, bytes: Long) {
        println("DL done track=" + plan.trackId + " level=" + plan.qualityLevel + " bytes=" + bytes)
    }

    fun failed(plan: XimalayaDownloadPlan, written: Long, reason: String) {
        println("DL fail track=" + plan.trackId + " level=" + plan.qualityLevel +
            " written=" + written + " reason=" + reason)
    }
}
