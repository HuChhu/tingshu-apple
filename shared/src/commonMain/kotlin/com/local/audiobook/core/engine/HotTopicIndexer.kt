package com.local.audiobook.core.engine

import com.local.audiobook.core.Book
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch

/**
 * 热门题材预索引（Z1 2026-12-08）。
 *
 * 背景（实测）：服务端的「2100 本」上限是**按查询条件**算的，不是全局 ——
 * 换题材首条完全不同、6 个题材去重重叠仅 0.53%、528 个叶子题材 total 求和 136 万。
 * 所以「多条件各取一份再合并去重」能突破单条件 2100 的上限。
 *
 * 流程：按 total 降序取前 [TOP_N] 个题材 → 每题材翻 pageId 1..[MAX_PAGE]
 *      → total 超过 [SPLIT_THRESHOLD] 的题材，按 付费/免费 × 完结/连载 拆 4 个互斥子分片
 *      → 跨题材按 albumId 去重。
 *
 * 并发上限 [CONCURRENCY]（=3）：50 题材 ≈ 750 请求 ≈ 40 秒；全程可取消。
 */
data class HotTopic(val id: Long, val name: String, val total: Long)

/** 一次翻页请求：picks 为空 = 该题材全量；非空 = 某个互斥子分片 */
data class HotQuery(val topicId: Long, val topicName: String, val picks: List<XmFilterPick>, val pageId: Int)

data class HotIndexResult(
    val books: List<Book>,
    val queries: Int,
    val topics: Int,
    /** 抓到的原始条数（去重前） */
    val fetched: Int,
)

object HotTopicPlanner {

    const val TOP_N = 50
    const val PAGE_SIZE = 100
    const val MAX_PAGE = 21
    /** 单条件上限（实测 2100），超过就要拆子分片 */
    const val SPLIT_THRESHOLD = 2100L
    /** 超过它就 4 片也打不住，要用 12 维 */
    const val BIG_THRESHOLD = 8400L
    const val CONCURRENCY = 3

    /** 单条件 4 分片：付费(132) × 完本(131) */
    val SHARDS_4: List<List<XmFilterPick>> = listOf(
        listOf(XmFilterPick(132, 2560), XmFilterPick(131, 2560)),
        listOf(XmFilterPick(132, 2560), XmFilterPick(131, 2559)),
        listOf(XmFilterPick(132, 2559), XmFilterPick(131, 2560)),
        listOf(XmFilterPick(132, 2559), XmFilterPick(131, 2559)),
    )

    /**
     * 超大题材（total > 8400，4 片也打不住）再乘「播讲形式」(11050)：
     * 多人 4363 / 双人 4362 / 单人 4361 → 12 个互斥维度。
     * 半数以上的 50 题材属于这一类，额外约 2000 请求，换来真正抓满。
     */
    val SHARDS_12: List<List<XmFilterPick>> = SHARDS_4.flatMap { base ->
        listOf(4363L, 4362L, 4361L).map { speaker -> base + XmFilterPick(11050, speaker) }
    }

    /** 取 total 最高的前 N 个题材（同 total 时按 id 升序，保证可复现） */
    fun topTopics(all: List<HotTopic>, n: Int = TOP_N): List<HotTopic> =
        all.sortedWith(compareByDescending<HotTopic> { it.total }.thenBy { it.id }).take(n)

    /** 某题材需要翻多少页（按 total 估，最少 1 页、最多 MAX_PAGE） */
    fun pagesFor(total: Long, pageSize: Int = PAGE_SIZE): Int {
        if (total <= 0L) return 1
        val pages = ((total + pageSize - 1) / pageSize).toInt()
        return pages.coerceIn(1, MAX_PAGE)
    }

    /** 展开成完整请求计划 */
    fun plan(topics: List<HotTopic>, pageSize: Int = PAGE_SIZE): List<HotQuery> {
        val out = ArrayList<HotQuery>()
        for (t in topics) {
            // 题材本身作为一个 metadatas 组：11510:<topicId>
            val topicPick = XmFilterPick(11510L, t.id)
            val shards: List<List<XmFilterPick>> = when {
                t.total > BIG_THRESHOLD -> SHARDS_12.map { it + topicPick }
                t.total > SPLIT_THRESHOLD -> SHARDS_4.map { it + topicPick }
                else -> listOf(listOf(topicPick))
            }
            for (shard in shards) {
                // 拆片后每片约 total/4，页数按分片估；不拆时按 total 估
                val per = if (shards.size > 1) t.total / shards.size else t.total
                val pages = pagesFor(per, pageSize)
                for (p in 1..pages) out.add(HotQuery(t.id, t.name, shard, p))
            }
        }
        return out
    }

    /** 跨题材按 albumId 去重（albumId<=0 的保留，不误杀） */
    fun dedupe(books: List<Book>): List<Book> {
        val seen = HashSet<Long>()
        val out = ArrayList<Book>(books.size)
        for (b in books) {
            if (b.albumId > 0L && !seen.add(b.albumId)) continue
            out.add(b)
        }
        return out
    }
}

/**
 * 执行器：把计划跑完。
 * [fetchPage] 由调用方注入（生产= XimalayaV2CategorySource.albums，测试=假数据），
 * 这样索引逻辑能在 jvmTest 里全覆盖，不用真打网络。
 */
class HotTopicIndexer(private val fetchPage: suspend (HotQuery) -> List<Book>) {

    suspend fun build(
        topics: List<HotTopic>,
        pageSize: Int = HotTopicPlanner.PAGE_SIZE,
        isCancelled: () -> Boolean = { false },
        onProgress: (done: Int, total: Int) -> Unit = { _, _ -> },
    ): HotIndexResult {
        val plan = HotTopicPlanner.plan(topics, pageSize)
        if (plan.isEmpty()) return HotIndexResult(emptyList(), 0, topics.size, 0)
        val collected = ArrayList<Book>()
        // 【Z3 修复】Kotlin/Native 没有 synchronized()，改用跨平台的 Mutex
        val mutex = Mutex()
        var done = 0
        val sem = Semaphore(HotTopicPlanner.CONCURRENCY)
        coroutineScope {
            for (q in plan) {
                if (isCancelled()) break
                launch {
                    sem.withPermit {
                        if (isCancelled()) return@withPermit
                        val got = runCatching { fetchPage(q) }.getOrDefault(emptyList())
                        val snapshot = mutex.withLock {
                            collected.addAll(got)
                            done++
                            done to plan.size
                        }
                        onProgress(snapshot.first, snapshot.second)
                    }
                }
            }
        }
        val deduped = HotTopicPlanner.dedupe(collected)
        return HotIndexResult(deduped, plan.size, topics.size, collected.size)
    }
}
