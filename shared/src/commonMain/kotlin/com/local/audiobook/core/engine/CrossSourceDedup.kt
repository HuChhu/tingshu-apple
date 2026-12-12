package com.local.audiobook.core.engine

import com.local.audiobook.core.Book

/**
 * 跨源作品/版本分组的纯函数。
 *
 * 纪律：
 *  - 只做「作者精确相同」的保守合并；作者为空、--、未知、佚名时不合并。
 *  - 同源同 albumId 仍由调用方按 editionKey 去重；本类不直接丢书。
 *  - 不隐藏版本：每个 BookGroup.editions 保留全部来源，UI 可展示“换源/其他版本”。
 */
data class BookGroup(
    val workKey: String,
    val primary: Book,
    val editions: List<Book>,
) {
    val editionCount: Int get() = editions.size
}

object CrossSourceDedup {

    private val titleNoise = setOf(
        '《', '》', '[', ']', '【', '】', '(', ')', '（', '）',
        ':', '：', '·', '|', '｜', '—', '_', '-', ' ', '\u3000',
    )

    /** 去掉常见推广后缀/书名号/空白；用于 workKey，不用于展示。 */
    fun normalizeTitle(raw: String): String {
        val base = raw.substringBefore('|').substringBefore('｜')
        return base.trim().lowercase()
            .filterNot { it.isWhitespace() || it in titleNoise }
    }

    /** 作者精确归一；空/占位符返回空串，调用方据此拒绝合并。 */
    fun normalizeAuthor(raw: String): String {
        val s = raw.trim().lowercase()
        if (s.isEmpty() || s == "--" || s == "—" || s == "未知" || s == "佚名") return ""
        return s.filterNot { it.isWhitespace() || it in setOf('《', '》', '·', '|', '｜') }
    }

    /** 只有 title 和 author 都非空才产生 workKey；作者必须精确相同。 */
    fun workKey(title: String, author: String): String? {
        val t = normalizeTitle(title)
        val a = normalizeAuthor(author)
        if (t.isEmpty() || a.isEmpty()) return null
        return t + "|" + a
    }

    /** 同一源同一专辑/URL 的稳定 edition key。 */
    fun editionKey(book: Book): String =
        if (book.albumId > 0) book.sourceId + ":album:" + book.albumId
        else book.sourceId + ":url:" + book.bookUrl

    /**
     * 返回分组：有 workKey 的按 workKey 聚；作者空/占位的每本单独一组（workKey 为空串）。
     * 不删任何 Book；primary 只作为展示主版本，editions 保留全部。
     */
    fun groupByWork(books: List<Book>): List<BookGroup> {
        val groups = LinkedHashMap<String, MutableList<Book>>()
        val singles = mutableListOf<BookGroup>()
        for (book in books) {
            val key = workKey(book.title, book.author)
            if (key == null) {
                singles.add(BookGroup("", book, listOf(book)))
            } else {
                groups.getOrPut(key) { mutableListOf() }.add(book)
            }
        }
        val grouped = groups.map { (key, list) ->
            val ordered = list.sortedWith(
                compareByDescending<Book> { infoScore(it) }
                    .thenByDescending { it.trackCount }
            )
            BookGroup(key, ordered.first(), ordered)
        }
        return grouped + singles
    }

    private fun infoScore(book: Book): Int =
        (if (book.title.isNotBlank()) 1 else 0) +
        (if (book.author.isNotBlank()) 1 else 0) +
        (if (book.coverUrl.isNotBlank()) 1 else 0) +
        (if (book.intro.isNotBlank()) 1 else 0) +
        (if (book.trackCount > 0) 1 else 0) +
        (if (book.playCount > 0) 1 else 0) +
        (if (book.narrator.isNotBlank()) 1 else 0)
}
