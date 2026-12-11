package com.local.audiobook.core.engine

import com.local.audiobook.core.Book

/**
 * 发现页 / 分类页的数据模型（2026-11-29，喜马拉雅官方匿名接口）。
 *
 * 字段名与类型是 Swift 侧的桥接契约（SharedBridge.swift 按这些名字取值），一个都不能改。
 * 接口依据：docs/research/ximalaya-discover-endpoints.md。
 */

/**
 * 分类树节点。官方 allCategory 只有顶层一层（parentId 全 0、children 恒空）；
 * 结构上保留 parentId / children，是为了将来官方真有二级时契约不用动。
 */
data class XmCategory(
    val id: Long,
    val name: String,
    val parentId: Long,
    val children: List<XmCategory>,
)

/**
 * 某分类下的一页专辑。
 * maxPage 固定 50：官方 pageNum 上限就是 50（超出被钳到 50），响应里的 total 恒为 3000 不可信；
 * 这一页为空时 maxPage = page - 1，界面据此停止翻页。
 */
data class XmAlbumPage(
    val categoryId: Long,
    val page: Int,
    val maxPage: Int,
    val total: Long,
    val books: List<Book>,
)

/**
 * 推荐流的一块。
 * kind："rank" 官方榜 / "rail" 官方推荐横滑 / "grid" 猜你喜欢网格。
 * categoryId 是「看更多」要打开的分类（榜单块没有对应分类，给 0）。
 */
data class XmFeedBlock(
    val id: String,
    val kind: String,
    val title: String,
    val subtitle: String,
    val categoryId: Long,
    val books: List<Book>,
)

/**
 * 一个官方榜（rank/v3/element）。接口没有分页，一次给 6 个榜 × 各前 10 条；飙升榜（rankId=103）质量差，不在这里。
 * 榜单块的「看更多」用 SourceRegistry.rankBoard() 拿全部。
 * 字段名是 Swift 侧的桥接契约（一个都不能改）：rankId 可用于服务端 / 排障，subtitle 是榜单副标题（没有就空串）。
 */
data class XmRankList(
    val rankId: Long,
    val title: String,
    val subtitle: String,
    val books: List<Book>,
)

/** 推荐流的一页。同一个 seed 的同一页内容确定（上游数据不变的前提下）；换 seed = 换一批。 */
data class XmDiscoverPage(
    val seed: Long,
    val page: Int,
    val hasMore: Boolean,
    val blocks: List<XmFeedBlock>,
    val hotWords: List<String>,
)
