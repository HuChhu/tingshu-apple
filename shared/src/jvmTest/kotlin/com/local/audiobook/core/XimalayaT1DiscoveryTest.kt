package com.local.audiobook.core

import com.local.audiobook.core.engine.XmAlbumBadge
import com.local.audiobook.core.engine.XmAlbumMapper
import com.local.audiobook.core.engine.XmFilterPick
import com.local.audiobook.core.engine.XmMetadatas
import com.local.audiobook.core.engine.XimalayaAlbumInfoSource
import com.local.audiobook.core.engine.XimalayaCategoryBannerSource
import com.local.audiobook.core.engine.XimalayaFilterDictionarySource
import com.local.audiobook.core.engine.XimalayaRankSource
import com.local.audiobook.core.engine.XimalayaSearchSource
import com.local.audiobook.core.engine.XimalayaV2CategorySource
import com.local.audiobook.core.engine.XimalayaJsonPoster
import com.local.audiobook.core.net.FetchOutcome
import com.local.audiobook.core.net.JsonFetcher
import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** T1：v2 分类 / 榜单 / 筛选字典 / search / banner 的硬规则与解析（2026-12-07 封口规格） */
class XimalayaT1DiscoveryTest {

    private fun obj(s: String): JsonObject = Json.parseToJsonElement(s) as JsonObject
    private fun throttle0() = RequestThrottle(minIntervalMs = 0L, clock = { 0L })

    private class Rec(private val body: String?, private val answer: (String) -> FetchOutcome? = { null }) : JsonFetcher {
        val seen = java.util.concurrent.CopyOnWriteArrayList<String>()
        override suspend fun get(url: String, headers: Map<String, String>): FetchOutcome {
            seen.add(url)
            answer(url)?.let { return it }
            return body?.let { FetchOutcome.Ok(200, it) } ?: FetchOutcome.Failed("HTTP", "400")
        }
    }

    private fun pageJson(albumJson: String, total: Int = 42) =
        """{"data":{"totalCount":$total,"pageId":1,"albums":[$albumJson]}}"""

    /** albumSubscript 实测是「字符串里套 JSON」—— 这里照真实形状写 */
    private val album1 =
        """{"albumId":123,"title":"测试专辑","nickname":"主播A","playsCounts":4743128403,"tracks":2813,
            "coverMiddle":"//fdfs.xmcdn.com/a.jpg","intro":"简介","tags":"玄幻,热血",
            "serialState":2,"isPaid":true,
            "albumSubscript":"{\"albumSubscriptValue\":2,\"trackingId\":\"2\",\"url\":\"http://imagev2.xmcdn.com/badge_vip.png\"}",
            "vipFreeType":1,"priceTypeEnum":2,"score":9.2,"trackTitle":"第2813集"}"""

    // ---------- metadatas 编码 ----------

    @Test fun metadatasBecomesRepeatedParams() {
        val e = XmMetadatas.entries(listOf(XmFilterPick(11510, 5162), XmFilterPick(132, 2560)))
        assertEquals(listOf("11510:5162", "132:2560"), e)
        // 逗号形式（兼容/备用）
        assertEquals("11510:5162,132:2560", XmMetadatas.encode(listOf(XmFilterPick(11510, 5162), XmFilterPick(132, 2560))))
    }

    @Test fun metadatasRejectsSameGroupTwice() {
        assertNull(XmMetadatas.encode(listOf(XmFilterPick(132, 2560), XmFilterPick(132, 2559))))
    }

    @Test fun negativeValueMeansAll() {
        assertEquals("", XmMetadatas.encode(listOf(XmFilterPick(132, -1))))
        assertEquals("11510:5162", XmMetadatas.encode(listOf(XmFilterPick(11510, 5162), XmFilterPick(132, -1))))
        assertEquals("", XmMetadatas.encode(emptyList()))
    }

    // ---------- v2 分类源 ----------

    @Test fun v2UrlCarriesDeviceAndVersionAndMetadatas() = runBlocking {
        val f = Rec(pageJson(album1))
        val src = XimalayaV2CategorySource(f, throttle0())
        val page = src.albums(3, "hot", 2, 20, listOf(XmFilterPick(11510, 5162), XmFilterPick(132, 2560)))
        assertEquals(1, page.books.size)
        assertEquals(42L, page.totalCount)
        val u = f.seen.single()
        assertTrue(u.contains("device=android") && u.contains("version=9.5.31.3"), u)
        assertTrue(u.contains("calcDimension=hot") && u.contains("pageId=2") && u.contains("pageSize=20"), u)
        // 重复参数（每组一个值）
        assertTrue(u.contains("metadatas=11510:5162") && u.contains("metadatas=132:2560"), u)
    }

    /** 同组多值：本地拒绝，**不发请求** */
    @Test fun v2RejectsDuplicateGroupWithoutRequest() = runBlocking {
        val f = Rec(pageJson(album1))
        val src = XimalayaV2CategorySource(f, throttle0())
        val page = src.albums(3, "hot", 1, 20, listOf(XmFilterPick(132, 2560), XmFilterPick(132, 2559)))
        assertEquals(0, page.books.size)
        assertTrue(f.seen.isEmpty(), "同组多值不能发请求: " + f.seen)
    }

    /** pageSize/pageId 超限：本地返回空且不发请求 */
    @Test fun v2ClampsPaginationLocally() = runBlocking {
        val f = Rec(pageJson(album1))
        val src = XimalayaV2CategorySource(f, throttle0())
        assertEquals(0, src.albums(3, "hot", 101, 20).books.size)
        assertEquals(0, src.albums(3, "hot", 1, 101).books.size)
        assertTrue(f.seen.isEmpty(), "超限不能发请求: " + f.seen)
        // 边界值 100 允许
        src.albums(3, "hot", 100, 100)
        assertEquals(1, f.seen.size)
    }

    @Test fun calcDimensionOnlyHotOrClassic() {
        assertEquals("classic", XimalayaV2CategorySource.dimension("classic"))
        assertEquals("hot", XimalayaV2CategorySource.dimension("whatever"))
    }

    // ---------- 角标/付费映射 ----------

    @Test fun badgeAndPaymentMapping() {
        val b = XmAlbumMapper.toBook(obj(album1))
        assertNotNull(b)
        assertEquals(123L, b.albumId)
        assertEquals(2813L, b.trackCount)
        assertEquals(4743128403L, b.playCount)
        assertEquals(true, b.isFinished)          // serialState=2
        assertEquals("vip", b.paymentType)        // isPaid=true
        assertEquals("https://fdfs.xmcdn.com/a.jpg", b.coverUrl)
        val badge = XmAlbumMapper.toBadge(obj(album1))
        assertEquals(2, badge.subscriptValue)                       // 从 JSON 字符串里取 albumSubscriptValue
        assertEquals("http://imagev2.xmcdn.com/badge_vip.png", badge.subscriptUrl)
        assertEquals(1, badge.vipFreeType)
        assertEquals(2, badge.priceType)
        assertEquals(2, badge.serialState)
        assertEquals(9.2, badge.score)
    }

    @Test fun badgeFallbacksWhenPaidFieldsMissing() {
        val o = """{"albumId":9,"title":"t","albumSubscript":4,"serialState":1}"""
        val b = XmAlbumMapper.toBook(obj(o))!!
        assertEquals("paid", b.paymentType)        // 只有角标 4=付费
        assertEquals(false, b.isFinished)          // serialState=1 连载
        assertEquals("", XmAlbumMapper.toBook(obj("""{"albumId":10,"title":"t"}"""))!!.paymentType)
        assertEquals(-1.0, XmAlbumMapper.toBadge(obj("""{"albumId":10}""")).score)   // 缺失不显示
    }

    // ---------- 榜单两步 ----------

    /**
     * 【B1/M3】真实形状：根级 list[]，**每项一个分类**，榜挂在 list[i].rankingList[]。
     * list[0].categoryId=0（163/62 是别的分类的榜），只有 categoryId=3 才是 432/488/534。
     */
    private val tabsJson =
        """{"msg":"成功","ret":0,"list":[
             {"categoryId":0,"name":"推荐","rankingList":[
               {"rankingListId":163,"displayName":"免费榜","rankingRule":"free"},
               {"rankingListId":62,"displayName":"付费榜","rankingRule":"paid"}]},
             {"categoryId":3,"name":"有声书","rankingList":[
               {"rankingListId":432,"displayName":"热播榜","rankingRule":"hotPlay"},
               {"rankingListId":488,"displayName":"畅销榜","rankingRule":"totalProfit"},
               {"rankingListId":534,"displayName":"口碑榜","rankingRule":"publicPraise"}]}]}"""

    @Test fun rankTwoStepChain() = runBlocking {
        val f = Rec(null) { url ->
            when {
                url.contains("rankGroup/categories") -> FetchOutcome.Ok(200, tabsJson)
                url.contains("rankingList/album") -> FetchOutcome.Ok(200, pageJson(album1, total = 100))
                else -> null
            }
        }
        val src = XimalayaRankSource(f, throttle0())
        val tabs = src.tabs(3)
        // 【B1】必须非空，且三榜 432/488/534 都在（线上 Tab 空就是这里读错根）
        assertEquals(3, tabs.size)
        assertEquals(listOf(432L, 488L, 534L), tabs.map { it.rankingListId })
        assertEquals("热播榜", tabs[0].displayName)
        // list[0]（categoryId=0）的 163/62 必须被排除；该分类不存在时返回空，不 fallback
        assertTrue(tabs.none { it.rankingListId == 163L || it.rankingListId == 62L }, "不能取 list[0] 的榜")
        assertTrue(src.parseTabs(obj(tabsJson), 99L).isEmpty(), "找不到分类必须返回空")
        val page = src.albums(432, 1, 20)
        assertEquals(100L, page.totalCount)
        assertEquals(1, page.books.size)
        val rankUrl = f.seen.first { it.contains("rankingList/album") }
        assertTrue(rankUrl.contains("device=android") && rankUrl.contains("version=9.5.31.3"), rankUrl)
        assertTrue(rankUrl.contains("target=main") && rankUrl.contains("rankingListId=432"), rankUrl)
        val groupUrl = f.seen.first { it.contains("rankGroup/categories") }
        assertTrue(groupUrl.contains("msg_type=366") && groupUrl.contains("category_id=3"), groupUrl)
    }

    // ---------- 筛选字典 ----------

    @Test fun filterDictionaryParsesGroups() = runBlocking {
        // 真实形状：根级 metadatas，选项在 metadataValues[]，label 在 displayName（name 可能是 true/false）
        val body = """{"msg":"成功","ret":0,"metadatas":[
            {"id":11510,"displayName":"小说分类","name":"xx","metadataValues":[
              {"id":5162,"displayName":"男频","name":"男频"},{"id":5163,"displayName":"女频","name":"女频"}]},
            {"id":132,"displayName":"是否付费","name":"是否付费","metadataValues":[
              {"id":2560,"displayName":"付费","name":"true"},{"id":2559,"displayName":"免费","name":"false"}]}]}"""
        val f = Rec(body)
        val groups = XimalayaFilterDictionarySource(f, throttle0()).fetch(3)
        assertEquals(2, groups.size)
        assertEquals(11510L, groups[0].id)
        // 11510 有子层 → 拍平到叶子；这里只有一层且有 metadatas 才叫容器，故男频/女频原样保留
        assertEquals(listOf("男频", "女频"), groups[0].values.map { it.name })
        assertEquals(listOf("付费", "免费"), groups[1].values.map { it.name })
        assertTrue(f.seen.single().endsWith("categoryId=3"))
    }

    /** 拍平：11510 小说分类 的容器值（男频→男频→玄幻…）必须落到题材层，而不是只剩 男频/女频 */
    @Test fun facetsFlattenContainersToTopics() = runBlocking {
        val body = """{"metadatas":[
            {"id":11510,"displayName":"小说分类","metadataValues":[
              {"id":5162,"displayName":"男频","metadatas":[
                 {"id":11486,"displayName":"男频","metadataValues":[
                    {"id":1274,"displayName":"玄幻"},{"id":1271,"displayName":"都市"}]}]},
              {"id":5163,"displayName":"女频","metadatas":[
                 {"id":11487,"displayName":"女频","metadataValues":[
                    {"id":5178,"displayName":"现代言情"}]}]}]},
            {"id":132,"displayName":"是否付费","metadataValues":[
              {"id":2560,"displayName":"付费"},{"id":2559,"displayName":"免费"}]}]}"""
        val groups = XimalayaFilterDictionarySource(Rec(body), throttle0()).fetch(3)
        val novel = groups.first { it.id == 11510L }
        // 只剩题材层：玄幻/都市/现代言情；不能出现「男频/女频」容器
        assertEquals(listOf("玄幻", "都市", "现代言情"), novel.values.map { it.name })
        assertEquals(1274L, novel.values.first().id)
        val paid = groups.first { it.id == 132L }
        assertEquals(listOf("付费", "免费"), paid.values.map { it.name })
    }

    /** 容器不当叶子：男频/女频 这种容器必须被下钻掉，options 里不能再出现它们 */
    @Test fun flattenNeverEmitsContainerNames() {
        val body = """{"metadatas":[{"id":11510,"displayName":"小说分类","metadataValues":[
            {"id":5162,"displayName":"男频","metadatas":[
               {"id":11486,"displayName":"男频","metadataValues":[
                  {"id":1274,"displayName":"玄幻"},{"id":1271,"displayName":"都市"},{"id":1276,"displayName":"悬疑"}]}]}]}]}"""
        val g = XimalayaFilterDictionarySource(Rec(body), throttle0()).run {
            parse(obj(body), 3L)
        }.first { it.id == 11510L }
        assertEquals(listOf("玄幻", "都市", "悬疑"), g.values.map { it.name })
        assertTrue(g.values.none { it.name == "男频" || it.name == "小说分类" }, "容器不能进 options")
    }

    /** 叶子 id 直接进 metadatas=11510:<id>，URL 形状要对（重复参数、带 device/version） */
    @Test fun flattenLeafIdGoesStraightIntoMetadatas() = runBlocking {
        val body = """{"metadatas":[{"id":11510,"displayName":"小说分类","metadataValues":[
            {"id":5162,"displayName":"男频","metadatas":[
               {"id":11486,"displayName":"男频","metadataValues":[{"id":1274,"displayName":"玄幻"}]}]}]}]}"""
        val leaf = XimalayaFilterDictionarySource(Rec(body), throttle0())
            .parse(obj(body), 3L).first().values.first()
        assertEquals(1274L, leaf.id)
        val f = Rec(pageJson(album1, total = 14243))
        XimalayaV2CategorySource(f, throttle0())
            .albums(3, "hot", 3, 20, listOf(XmFilterPick(11510, leaf.id)))
        val u = f.seen.single()
        assertTrue(u.contains("metadatas=11510:1274"), u)
        assertTrue(u.contains("pageId=3") && u.contains("device=android") && u.contains("version=9.5.31.3"), u)
    }

    /** 【M1】去重**只按 id**：同名但不同 id（男频/女频各有一份）都要保留，同 id 只留一次 */
    @Test fun flattenDedupesByIdNotByName() {
        val body = """{"metadatas":[{"id":11510,"displayName":"小说分类","metadataValues":[
            {"id":5162,"displayName":"男频","metadatas":[
               {"id":11486,"displayName":"男频","metadataValues":[{"id":1274,"displayName":"玄幻"}]}]},
            {"id":5163,"displayName":"女频","metadatas":[
               {"id":11487,"displayName":"女频","metadataValues":[{"id":9999,"displayName":"玄幻"}]}]}]}]}"""
        val vals = XimalayaFilterDictionarySource(Rec(body), throttle0())
            .parse(obj(body), 3L).first().values
        // 同名不同 id → 两份都留（按名字去重会把女频那份吃掉，正是 M1 的问题）
        assertEquals(listOf(1274L, 9999L), vals.map { it.id })
        // 同 id 重复只留一次
        val dup = """{"metadatas":[{"id":11510,"displayName":"小说分类","metadataValues":[
            {"id":5162,"displayName":"男频","metadatas":[
               {"id":11486,"displayName":"男频","metadataValues":[
                  {"id":1274,"displayName":"玄幻"},{"id":1274,"displayName":"玄幻"}]}]}]}]}"""
        val once = XimalayaFilterDictionarySource(Rec(dup), throttle0()).parse(obj(dup), 3L).first().values
        assertEquals(1, once.size)
    }

    /** 叶子筛选后 total 明显小于全量（mock 两个 total，不打真接口） */
    @Test fun leafFilterTotalIsFarSmallerThanAll() = runBlocking {
        val f = Rec(null) { url ->
            val total = if (url.contains("metadatas=")) 14243 else 807737
            FetchOutcome.Ok(200, pageJson(album1, total = total))
        }
        val src = XimalayaV2CategorySource(f, throttle0())
        val all = src.albums(3, "hot", 3, 20, emptyList())
        val leaf = src.albums(3, "hot", 3, 20, listOf(XmFilterPick(11510, 1274)))
        assertEquals(807737L, all.totalCount)
        assertEquals(14243L, leaf.totalCount)
        assertTrue(leaf.totalCount * 10 < all.totalCount, "叶子 total 应远小于全量")
    }

    /** 【H1】album/info 是顶层扁平对象（没有 data 包一层） */
    @Test fun albumInfoParsesFlatRoot() = runBlocking {
        val flat = """{"albumId":2991915,"title":"测试专辑","nickname":"有声的紫襟","tracks":851,
                       "playTimes":1545296952,"serialState":2,"isPaid":false,
                       "coverLarge":"//fdfs.xmcdn.com/c.jpg","intro":"简介","trackTitle":"第851集"}"""
        val book = XimalayaAlbumInfoSource(Rec(flat), throttle0()).fetch(2991915)
        assertNotNull(book, "顶层扁平对象必须能解析（旧代码读 json[data] 恒 null）")
        assertEquals("有声的紫襟", book.narrator)
        assertEquals(851L, book.trackCount)
        assertEquals(1545296952L, book.playCount)   // 播放量字段是 playTimes
        assertEquals(true, book.isFinished)
    }

    /** 【H2】search 的总数在 data.header.extraInfo.totalCount，另有 data.hasMore */
    @Test fun searchReadsTotalFromHeaderExtraInfo() = runBlocking {
        val body = """{"data":{"hasMore":true,"header":{"extraInfo":{"totalCount":807740}},
                        "body":[{"refId":18743094,"title":"测试专辑","nickname":"主播","tracks":10}]}}"""
        val p = Poster(body)
        val page = XimalayaSearchSource(p, throttle0()).search(3, 4, pageId = 1, pageSize = 20)
        assertEquals(807740L, page.totalCount)
        assertTrue(page.hasMore)
        assertEquals(1, page.books.size)
        assertEquals(18743094L, page.books.first().albumId)   // 取 refId
    }

    /** 【H3】布尔组 {displayName:"付费", name:"true"} → chip 文案必须是「付费」 */
    @Test fun booleanGroupUsesDisplayName() {
        val body = """{"metadatas":[{"id":132,"displayName":"是否付费","metadataValues":[
            {"id":2560,"displayName":"付费","name":"true"},
            {"id":2559,"displayName":"免费","name":"false"}]}]}"""
        val g = XimalayaFilterDictionarySource(Rec(body), throttle0()).parse(obj(body), 3L).first()
        assertEquals(listOf("付费", "免费"), g.values.map { it.name })
    }

    /** 【M1】属性容器（情节/恋爱…）不当题材；女频题材不被同名去重吃掉 */
    @Test fun flattenSkipsAttributeContainersAndKeepsBothGenders() {
        // 两级：男频(5162) 下的 6 个子节点各成一行；男频行里 11486 是同名包装 → chips 是它的子层
        val body = """{"metadatas":[{"id":11510,"displayName":"小说分类","metadataValues":[
            {"id":5162,"displayName":"男频","metadatas":[
               {"id":11486,"displayName":"男频","metadataValues":[
                  {"id":1274,"displayName":"玄幻"},{"id":3484,"displayName":"历史"}]},
               {"id":11505,"displayName":"情节","metadataValues":[
                  {"id":1280,"displayName":"穿越"},{"id":1325,"displayName":"重生"}]}]},
            {"id":5163,"displayName":"女频","metadatas":[
               {"id":11487,"displayName":"女频","metadataValues":[
                  {"id":5178,"displayName":"现代言情"}]},
               {"id":11511,"displayName":"情节","metadataValues":[
                  {"id":1280,"displayName":"穿越"}]}]}]}]}"""
        val g = XimalayaFilterDictionarySource(Rec(body), throttle0()).parse(obj(body), 3L).first()
        assertEquals(0, g.values.size, "多行组不该有单层 values")
        assertEquals(listOf("男频", "情节", "女频", "情节"), g.subGroups.map { it.name })
        assertEquals(listOf(2, 2, 1, 1), g.subGroups.map { it.values.size })
        assertEquals(listOf("玄幻", "历史"), g.subGroups[0].values.map { it.name })
        assertEquals(listOf("穿越", "重生"), g.subGroups[1].values.map { it.name })
    }

    /** 【failed】请求失败要显式 failed=true，不能伪装成 total=0 的正常空页 */
    @Test fun networkFailureMarksPageFailed() = runBlocking {
        val f = Rec(null) { FetchOutcome.Failed("Timeout", "boom") }
        val page = XimalayaV2CategorySource(f, throttle0()).albums(3, "hot", 1, 20)
        assertTrue(page.failed, "失败必须标 failed")
        assertEquals(0, page.books.size)
        // 空页（成功但无数据）不能是 failed
        val ok = XimalayaV2CategorySource(Rec("""{"ret":0,"list":[]}"""), throttle0()).albums(3, "hot", 1, 20)
        assertTrue(!ok.failed, "成功但无数据 ≠ 失败")
    }

    /** 【FC】真实字典：11510 小说分类 = **12 个子分组（行）**，不是拍平的 17 个 */
    @Test fun realDictionarySplitsNovelGroupIntoTwelveRows() {
        val text = java.io.File("src/jvmTest/resources/ximalaya_metadatas_cat3.json")
            .readText(Charsets.UTF_8)
        val groups = XimalayaFilterDictionarySource(Rec(text), throttle0()).parse(obj(text), 3L)
        val novel = groups.first { it.id == 11510L }
        // 12 行：男频/情节/恋爱/角色/风格/背景 × 男女频
        assertEquals(12, novel.subGroups.size, "11510 应有 12 个子分组，实际=" + novel.subGroups.map { it.name })
        assertEquals(
            listOf(12, 100, 4, 59, 20, 29, 5, 77, 38, 75, 28, 20),
            novel.subGroups.map { it.values.size },
            "各行 chip 数量",
        )
        assertEquals(
            listOf(11486L, 11505L, 11506L, 11507L, 11508L, 11509L, 11487L, 11511L, 11512L, 11513L, 11514L, 11515L),
            novel.subGroups.map { it.id },
        )
        // 男频行前 5 个题材、女频行
        assertEquals(
            listOf("玄幻", "奇幻", "武侠", "仙侠", "科幻"),
            novel.subGroups.first { it.id == 11486L }.values.take(5).map { it.name },
        )
        assertEquals(listOf("现代言情", "古风言情", "幻想言情", "爱情悬疑", "纯爱小说"),
            novel.subGroups.first { it.id == 11487L }.values.map { it.name })
        // 单层组保持单层
        assertEquals(3, groups.first { it.id == 11050L }.values.size)
        // 其它组 label 必须来自 displayName
        val byId = groups.associateBy { it.id }
        assertEquals(listOf("付费", "免费"), byId.getValue(132L).values.map { it.name })
        assertEquals(listOf("完结", "连载中"), byId.getValue(131L).values.map { it.name })
        assertEquals(listOf("新品"), byId.getValue(218L).values.map { it.name })
        assertEquals(listOf("限免"), byId.getValue(10668L).values.map { it.name })
        assertEquals(listOf("多人", "双人", "单人"), byId.getValue(11050L).values.map { it.name })
    }

    /** 读 fixture 并解析成 groups */
    private fun realGroups(cat: Int): List<com.local.audiobook.core.engine.XmFilterGroup> {
        val text = java.io.File("src/jvmTest/resources/ximalaya_metadatas_cat" + cat + ".json")
            .readText(Charsets.UTF_8)
        return XimalayaFilterDictionarySource(Rec(text), throttle0()).parse(obj(text), cat.toLong())
    }

    /** 【F7】其它 4 个分类：**每一组都不能空**（规则误删会直接把组删掉），并抽查具体值 */
    @Test fun otherCategoriesKeepEveryGroupNonEmpty() {
        val cat5 = realGroups(5)
        assertTrue(cat5.isNotEmpty())
        assertTrue(cat5.all { it.values.isNotEmpty() }, "cat5 有组被清空: " + cat5.map { it.id to it.values.size })
        val lang = cat5.first { it.id == 11064L }.values.map { it.name }
        listOf("意大利语", "西班牙语", "俄语", "德语", "泰语", "法语").forEach {
            assertTrue(lang.any { n -> n.contains(it) }, "11064 语言缺 " + it + "，实际=" + lang)
        }
        val level = cat5.first { it.id == 11065L }.values.map { it.name }
        listOf("启蒙", "初级", "中级", "高级", "零基础").forEach {
            assertTrue(level.any { n -> n.contains(it) }, "11065 能力等级缺 " + it + "，实际=" + level)
        }
        // 同名包装组（11054 外语分类）下钻后应是叶子，而不是容器名本身
        val foreign = cat5.first { it.id == 11054L }.values.map { it.name }
        assertTrue(foreign.isNotEmpty(), "11054 下钻后不能空")
        assertTrue(foreign.none { it == "外语分类" }, "11054 不能把容器名当叶子")

        val cat1061 = realGroups(1061)
        assertTrue(cat1061.all { it.values.isNotEmpty() }, "cat1061 有组被清空: " + cat1061.map { it.id to it.values.size })
        val horror = cat1061.first { it.id == 11415L }.values.map { it.name }
        // 真实文案带说明：0星（无恐怖情节）、2星 （轻度恐怖）… → 用前缀匹配
        listOf("0星", "1星", "2星", "3星", "4星", "5星").forEach {
            assertTrue(horror.any { n -> n.startsWith(it) }, "11415 恐怖分级缺 " + it + "，实际=" + horror)
        }
        val award = cat1061.first { it.id == 11256L }.values.map { it.name }
        listOf("卡夫卡文学奖", "芥川奖", "布克文学奖").forEach {
            assertTrue(award.contains(it), "11256 奖项缺 " + it)
        }

        val cat1065 = realGroups(1065)
        assertTrue(cat1065.all { it.values.isNotEmpty() }, "cat1065 有组被清空: " + cat1065.map { it.id to it.values.size })
        assertEquals(20, cat1065.first { it.id == 10661L }.values.size, "10661 热点话题应 20 个")
        assertTrue(cat1065.first { it.id == 11559L }.values.any { it.name.contains("汽车评测") }, "11559 缺 汽车评测")

        val cat1001 = realGroups(1001)
        assertTrue(cat1001.all { it.values.isNotEmpty() }, "cat1001 有组被清空: " + cat1001.map { it.id to it.values.size })
        val honor = cat1001.first { it.id == 11561L }.values.map { it.name }
        listOf("豆瓣top250", "名家名作", "微信年度榜").forEach {
            assertTrue(honor.any { n -> n.contains(it) }, "11561 书籍荣誉缺 " + it + "，实际=" + honor)
        }
    }

    /**
     * 【F8】表驱动：18 个 fixture / 34 组，逐组断言 options 数量（终审实跑值）。
     * 规则一改、哪组被删空或漏出容器，这里立刻红。
     */
    @Test fun allThirtyFourGroupsMatchExpectedCounts() {
        // (categoryId, groupId, 期望 options 数)
        val table = listOf(
            Triple(2L, 10972L, 16),
            // 11510 是两级：12 个子分组（男频12/情节100/恋爱4/角色59/风格20/背景29 + 女频5/情节77/恋爱38/角色75/风格28/背景20）
            Triple(3L, 11510L, 12), Triple(3L, 11050L, 3), Triple(3L, 132L, 2),
            Triple(3L, 131L, 2), Triple(3L, 218L, 1), Triple(3L, 10668L, 1),
            Triple(4L, 10998L, 33),
            Triple(5L, 11054L, 51), Triple(5L, 11064L, 9), Triple(5L, 11065L, 5),
            Triple(6L, 11173L, 44),
            Triple(8L, 10885L, 26),
            Triple(9L, 10817L, 55),
            // cat12 相声评书也是两级：表演者28/表演机构5/表演类型4/表演者25/题材12
            Triple(12L, 10960L, 5),
            Triple(13L, 11186L, 10),
            Triple(15L, 11158L, 24), Triple(15L, 11256L, 21),
            Triple(1001L, 11245L, 25), Triple(1001L, 11561L, 5),
            Triple(1002L, 10788L, 41), Triple(1002L, 11256L, 21),
            Triple(1005L, 10902L, 23),
            Triple(1006L, 11067L, 30),
            Triple(1054L, 11270L, 3), Triple(1054L, 11256L, 21),
            Triple(1061L, 11412L, 15), Triple(1061L, 11415L, 6), Triple(1061L, 11256L, 21),
            Triple(1062L, 11405L, 28), Triple(1062L, 11256L, 21),
            Triple(1065L, 11517L, 30), Triple(1065L, 11559L, 1), Triple(1065L, 10661L, 20),
        )
        assertEquals(34, table.size, "表必须是 34 组")
        val cache = HashMap<Long, List<com.local.audiobook.core.engine.XmFilterGroup>>()
        val containers = setOf("情节", "恋爱", "角色", "风格", "背景", "表演者", "表演机构", "表演类型", "题材", "曲种")
        var checked = 0
        for ((cat, gid, expect) in table) {
            val groups = cache.getOrPut(cat) { realGroups(cat.toInt()) }
            val g = groups.firstOrNull { it.id == gid }
            assertNotNull(g, "cat" + cat + " 缺少组 " + gid)
            // 两级组按「行数」断言；单层组按 chips 数断言
            val actual = if (g.subGroups.isNotEmpty()) g.subGroups.size else g.values.size
            assertEquals(expect, actual, "cat" + cat + " 组 " + gid + "(" + g.name + ") " +
                (if (g.subGroups.isNotEmpty()) "子分组数" else "options 数"))
            // 单层组的 chips 不得漏出容器名；两级组的行名就是官方可见的「情节/恋爱…」，不算泄漏
            if (g.subGroups.isEmpty()) {
                val leaked = g.values.map { it.name }.filter { it in containers }
                assertTrue(leaked.isEmpty(), "cat" + cat + " 组 " + gid + " 漏出容器: " + leaked)
            }
            checked++
        }
        assertEquals(34, checked)
    }

    /** 【V8】banner：真数据在**字符串化的 ext** 里（focusImages.data[]），必须二次 parse */
    @Test fun bannerParsesStringifiedExt() {
        val inner = """{"focusImages":{"data":[
            {"adId":1002153477,"cover":"http://fdfs.xmcdn.com/a.jpg","realLink":"iting://open?album_id=132112608"},
            {"adId":1002153262,"cover":"http://fdfs.xmcdn.com/b.jpg","link":"http://ad.ximalaya.com/x"},
            {"adId":1002153247,"realLink":"iting://open?album_id=1"}]}}"""
        // ext 是 JSON **字符串**（二次转义）
        val extLiteral = inner.replace("\"", "\\\"")
        val body = """{"data":{"cards":[{"data":{"body":[
            {"ext":"$extLiteral"},
            {"ext":"{\"focusImages\":{\"data\":[]}}"}
        ]}}]}}"""
        val banners = XimalayaCategoryBannerSource(Rec("{}"), throttle0()).parse(obj(body))
        assertEquals(2, banners.size, "只有 2 条同时有 cover+落地页；缺图的要跳过而不是整体为空")
        assertTrue(banners.all { it.imageUrl.isNotBlank() && it.landingPage.isNotBlank() })
        assertEquals(1002153477L, banners[0].id)
        assertEquals("http://fdfs.xmcdn.com/a.jpg", banners[0].imageUrl)
    }

    /** 【V8】cat12 相声评书：相声/评书 的子节点全是属性层 → 它们自身是题材，不能变成 5 行 */
    @Test fun cat12StaysFlatTopicsNotRows() {
        val g = realGroups(12).first { it.id == 10960L }
        assertTrue(g.subGroups.isEmpty(), "相声评书不该有子分组，实际=" + g.subGroups.map { it.name })
        assertEquals(5, g.values.size, "应为 5 个题材，实际=" + g.values.map { it.name })
        assertTrue(g.values.none { it.name in setOf("表演者", "表演机构", "表演类型", "题材", "曲种") })
    }

    // ---------- search ----------

    private class Poster(private val body: String?) : XimalayaJsonPoster {
        val sent = java.util.concurrent.CopyOnWriteArrayList<String>()
        override suspend fun postJson(url: String, headers: Map<String, String>, jsonBody: String): FetchOutcome {
            sent.add(jsonBody)
            return body?.let { FetchOutcome.Ok(200, it) } ?: FetchOutcome.Failed("HTTP", "400")
        }
    }

    @Test fun searchSendsSortType2AndBody() = runBlocking {
        val p = Poster(pageJson(album1))
        val src = XimalayaSearchSource(p, throttle0())
        src.search(categoryId = 3, sortType = 2, pageId = 1, pageSize = 20)
        val body = p.sent.single()
        assertTrue(body.contains("\"sortType\":2"), body)   // 最近更新
        assertTrue(body.contains("\"categoryId\":3"), body)
        assertTrue(body.contains("\"tags\":[]"), body)
    }

    @Test fun searchCapsTotalDepthAt2000() {
        assertEquals(100, XimalayaSearchSource.maxPageId(20))    // 2000/20+1=101 → 钳 100
        assertEquals(11, XimalayaSearchSource.maxPageId(200))    // 2000/200+1=11
        assertEquals(41, XimalayaSearchSource.maxPageId(50))     // 2000/50+1=41
    }

    @Test fun searchRejectsPastDepthWithoutRequest() = runBlocking {
        val p = Poster(pageJson(album1))
        val src = XimalayaSearchSource(p, throttle0())
        // pageSize=200 → max 11 页；第 12 页本地拒绝
        val page = src.search(3, 4, pageId = 12, pageSize = 200)
        assertEquals(0, page.books.size)
        assertTrue(p.sent.isEmpty(), "超深不能发请求")
    }

    @Test fun searchPageSizeClampedTo200() = runBlocking {
        val p = Poster(pageJson(album1))
        val src = XimalayaSearchSource(p, throttle0())
        src.search(3, 4, pageId = 1, pageSize = 500)
        assertTrue(p.sent.single().contains("\"pageSize\":200"), p.sent.single())
    }

    // ---------- banner ----------

    @Test fun bannerNeedsDeviceVersionAndCapsAt9() = runBlocking {
        val items = (1..12).joinToString(",") {
            """{"id":$it,"title":"t$it","subTitle":"s$it","imageUrl":"//fdfs.xmcdn.com/$it.jpg","landingPage":"ximalaya://album/$it"}"""
        }
        val body = """{"data":{"cards":[{"data":{"body":[$items]}}]}}"""
        val f = Rec(body)
        val banners = XimalayaCategoryBannerSource(f, throttle0()).fetch(3)
        assertEquals(9, banners.size)
        assertEquals("https://fdfs.xmcdn.com/1.jpg", banners[0].imageUrl)
        val u = f.seen.single()
        assertTrue(u.contains("device=android") && u.contains("version=9.5.31.3"), u)
        assertTrue(u.contains("preview=0"), u)
    }

    @Test fun bannerDropsIncompleteItems() {
        val body = """{"data":{"cards":[{"data":{"body":[
            {"id":1,"title":"no image","landingPage":"a"},
            {"id":2,"imageUrl":"//x/y.jpg"}]}}]}}"""
        val src = XimalayaCategoryBannerSource(Rec(body), throttle0())
        assertEquals(0, src.parse(obj(body)).size, "缺 image 或 landing 的项必须丢掉")
    }
}
