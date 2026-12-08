package com.local.audiobook.core.engine

import com.local.audiobook.core.Episode
import kotlinx.serialization.json.JsonObject

// 对拍基准：bridge api.py normalize_track 回退链 + 曲目索引数学（baseIndex=(page-1)*pageSize）
// bridge 缺陷修正③（M2 实录发现，待回写 bridge）：上游 duration 是「秒」，bridge 直接存进
// durationMs 字段名下（单位误导）。本引擎统一换算 ×1000，对拍差异按单位修正解释。
object TrackNormalizer {

    /** 只接受真正能播的直链（网页地址不算） */
    private fun firstPlayableUrl(vararg candidates: String): String? =
        candidates.firstOrNull { it.isNotEmpty() && AudioUrlHeaders.isPlayableAudioOrRelay(it) }

    /** 供调用方判断：这个 track 是否已经带直链（免登录源不用再去换） */
    fun directAudio(t: JsonObject): String? = firstPlayableUrl(
        AlbumNormalizer.str(t, "playUrl64", "playUrl32", "playUrl", "src", "url", "downloadUrl")
    )

    fun indexAt(page: Int, pageSize: Int, i: Int): Int = (page - 1) * pageSize + i + 1

    fun maxPage(trackCount: Long, pageSize: Int): Long =
        if (pageSize <= 0 || trackCount <= 0) 0 else (trackCount + pageSize - 1) / pageSize

    /**
     * Episode.url 的语义：**播放时要交给 audio() 的入参**，不是音频地址。
     *
     * 旧实现固定给 DetailRoutes.soundUrl(trackId)，就是 https://www.ximalaya.com/sound/{id} ——
     * 这是**网页**。真机上它被当成音频直链交给 AVPlayer，报 -12847。
     *
     * 现在优先取上游自带的直链（免登录移动端接口就会返回 playUrl64/playUrl32）；
     * 没有直链才退回 /sound/{id} 让 audio() 去换 —— 但播放器层的出口闸会拦住它，不会再把网页当音频。
     */
    /**
     * 放行规则（**唯一一处定义**，别在别处再写一遍）。
     *
     * TrackNormalizer 对「没有直链」的轨道给 playable=false，但那只说明「mobwsa 没给地址」，
     * **不等于**「这一集播不了」—— 会员集的地址只有客户端通道 `track/baseInfo` 能给。
     * 如果上游把 playable 判死，Player 的 `guard ep.playable` 会直接拒播，那条通道就永远走不到。
     *
     * 所以：带 trackId 就放行（清空可能是网页的 url），权限由 extractor 的 isAuthorized 判。
     *
     * 【2026-11-26】这条规则之前散在三个地方各写一遍，修一处漏两处，连续三轮没修全。
     * 现在收敛成这一个函数，三个调用点都必须用它。
     */
    fun allowRetry(e: Episode): Episode {
        if (e.playable) return e
        // 有 trackId → 放行，让它去客户端通道换地址。
        // url 清空是**必须的**：TrackNormalizer 对没直链的轨道会把 url 留成空串，
        // 而历史版本可能残留 /sound/{id} 网页地址；不清空 Player 会把它当音频喂给 AVPlayer（-12847）。
        if (e.trackId > 0L) return e.copy(playable = true, url = "")
        // 没 trackId：换不了地址，只能靠 url。url 非空就保留它（别把数据清掉），
        // 空就维持不可播 —— 这时候确实没有任何办法。
        return e
    }

    fun normalizeTrack(t: JsonObject, index: Int, sourceId: String): Episode {
        val trackId = AlbumNormalizer.lng(t, "trackId", "id")
        val direct = firstPlayableUrl(
            AlbumNormalizer.str(t, "playUrl64", "playUrl32", "playUrl", "src", "url", "downloadUrl")
        )
        // ---- P0 2026-11-25：「搜出来的书播不了」的直接成因 ----
        // 喜马 VIP / 付费轨在 mobwsa 里 playUrl64 和 playUrl32 都是**空串**，只有：
        //   isPaid=true, price=0.2, displayPrice="0.20喜点/集", sampleDuration=90
        // 这里以前 url = direct ?: soundUrl(trackId)，把 /sound/{id} 这个网页塞给播放器，
        // 播放器出口闸拦下后报「只给了网页地址」——用户完全看不出是「要钱」。
        // 现在直链为空就留空 + 打标，UI 能直接说清楚。
        val paid = AlbumNormalizer.bool(t, "isPaid", "is_paid")
        val sample = AlbumNormalizer.lng(t, "sampleDuration")
        val displayPrice = AlbumNormalizer.str(t, "displayPrice")
        val hint = when {
            direct != null -> ""
            // 注意：mobwsa 是匿名接口，**登录了且是会员**时这里拿到的 playUrl 同样是空的，
            // 但 Player 会带 Cookie 走官方 extract 拿到会员直链，功能不受影响。
            // 所以文案不能把话说死成「你得去开通会员」—— 已经是会员的人会以为坏了。
            // 【2026-11-25 纠正文案】上一版写「已开通会员会自动走会员通道」是**错的**。
            // 实测这批 VIP 专辑（在暴雪时分 / 雪中悍刀行 / 唐朝诡事录）全是 priceTypeId=1，
            // 即「按集购买」：会员不豁免，要逐集用喜点买。说会员能解只会让用户白折腾。
            // 【2026-11-25 再次更正，这次是有实测依据的】
            // 用户实测：免费账号能听前 20 集，第 21 集起上锁；开通白金会员后 67 集全畅听。
            // 所以这是标准 VIP 专辑（免费引流 + 会员解锁），**不是**「按集购买、会员不豁免」。
            // 上一版文案写成「需逐集用喜点购买」是错的，会误导用户去买喜点。
            paid -> "本集需要会员" +
                (if (sample > 0) "（可试听前 " + sample + " 秒）" else "") +
                "；登录并开通喜马拉雅会员后可完整收听"
            else -> "该源没给这一集的音频地址（可能已下架或需要登录）"
        }
        // 直链字段可能同时是 64k / 32k 两档（mobwsa 的 playUrl64 / playUrl32 都给时）。
        // 先取一次，下面两个字段共用，避免同一套回退链写两遍后漂移。
        val quality64 = AlbumNormalizer.str(t, "playUrl64")
        val quality32 = AlbumNormalizer.str(t, "playUrl32")
        return Episode(
            title = AlbumNormalizer.str(t, "title", "trackTitle"),
            url = direct ?: "",                     // 空 = 没直链；绝不填网页地址
            trackId = trackId,
            index = index,
            durationMs = AlbumNormalizer.lng(t, "duration", "length") * 1000L,   // 秒→毫秒（③）
            coverUrl = SearchRoutes.coverUrl(
                AlbumNormalizer.str(t, "cover", "coverLarge", "coverMiddle",
                    "cover_path", "coverPath", "albumCoverPath")
            ),
            playable = direct != null,
            hint = hint,
            pageNo = AlbumNormalizer.lng(t, "pageNo", "page_no").toInt(),
            orderNo = AlbumNormalizer.lng(t, "orderNo", "order_no").toInt(),
            bitrateOptions = buildList {
                // 旧字段同样过出口闸：上游把 playUrl64 填成 /sound/{id} 时，
                // 面板会从这条兼容路径漏进一个点了 404 的假档位（review-quality-a S3）。
                if (AudioUrlHeaders.isPlayableAudioOrRelay(quality64)) add("64k|" + quality64)
                if (AudioUrlHeaders.isPlayableAudioOrRelay(quality32) && quality32 != quality64) add("32k|" + quality32)
            }.joinToString(","),
            // 真实音质档位（详情阶段只可能有 mobwsa 给的这两档）。
            // 【不许在这里凑 320k】128k/320k 只有登录态打 play/v1/audio 才知道，
            // 而且是**播放时**探测（见 XimalayaAudioExtractor）。详情阶段写死高档位，
            // 面板上就会出现「点了播不了」的假选项 —— 这条纪律比「看起来档位多」重要。
            qualityOptions = QualityOptions.encode(
                buildList {
                    if (quality64.isNotBlank()) add(QualityLevel("64k", quality64))
                    if (quality32.isNotBlank() && quality32 != quality64) add(QualityLevel("32k", quality32))
                }
            ),
        )
    }
}
