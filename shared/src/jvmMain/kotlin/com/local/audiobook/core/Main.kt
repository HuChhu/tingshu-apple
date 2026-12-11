package com.local.audiobook.core

import com.local.audiobook.core.engine.*
import com.local.audiobook.data.ximalaya.ErrorClassifier
import com.local.audiobook.data.ximalaya.RequestThrottle
import com.local.audiobook.core.net.KtorJsonFetcher
import io.ktor.client.*
import io.ktor.client.engine.cio.CIO
import io.ktor.client.plugins.*
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import java.io.FileOutputStream
import java.io.PrintStream
import java.nio.file.Files
import java.nio.file.Path

private val out = PrintStream(FileOutputStream(java.io.FileDescriptor.out), true, "UTF-8")

// M2 spike 命令行（验收表 M2：打印可播 URL；URL HTTP 200 且音频 Content-Type）
//   search <关键词> [页码]
//   discover [类目ID] [页码] [条数]
//   detail <albumId|bookUrl> [全翻页 true/false]   —— 动作二（需登录 Cookie）
//   extract <trackId|soundUrl|audioUrl>            —— 动作三（级1→级3）
//   fixture <文件> <classify|category|tracks|play> —— 离线对拍（fixtures/ 与 fixtures/constructed/）
suspend fun main(args: Array<String>) {
    val mode = args.getOrNull(0) ?: return out.print(usage())
    if (mode == "fixture") return fixture(args.getOrElse(1) { "" }, args.getOrElse(2) { "" },
        args.getOrNull(3)?.toIntOrNull() ?: 1, args.getOrNull(4)?.toIntOrNull() ?: 30)

    val client = HttpClient(CIO) {
        followRedirects = true
        install(HttpTimeout) { requestTimeoutMillis = 15_000 }
    }
    val now = { System.nanoTime() / 1_000_000L }
    val cookieProvider = BridgeCookieProvider()
    val engine = SearchEngine(
        fetcher = KtorJsonFetcher(client),
        throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
        budget = WebSearchBudget(now = now),
        nowMs = { System.currentTimeMillis() },
        cookieProvider = cookieProvider,
    )
    when (mode) {
        "vip" -> runCatching {
            // 实测入口：java -jar ... vip [cookie]（不传 cookie = 匿名）
            val ck = args.getOrNull(1)
            val st = com.local.audiobook.core.engine.VipStatusResolver.resolve(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000L, clock = now),
                cookies = object : com.local.audiobook.core.CookieProvider {
                    override suspend fun cookie(): String? = ck
                    override suspend fun refresh() {}
                },
            )
            out.println("VIP tier=" + st.tier + " expire=" + st.expireDate +
                " nick=" + st.nickname + " level=" + st.rawVipLevel + " src=" + st.source)
        }.onFailure { out.println("VIP ERROR " + it::class.simpleName + " " + it.message) }

        "sources" -> runCatching {
            val reg = com.local.audiobook.core.SourceRegistry(KtorJsonFetcher(client), now)
            val op = args.getOrNull(1) ?: "list"
            when (op) {
                "list" -> {
                    val all = reg.list()
                    out.println("SOURCES total=" + all.size)
                    for (s0 in all) out.println("  [" + s0.kind + "] " + s0.id + "  " + s0.name)
                }
                "search" -> {
                    val id = args.getOrElse(2) { "ximalaya-open" }
                    val kw = args.getOrElse(3) { "三体" }
                    val r = reg.search(id, kw, 1)
                    out.println("SRC_SEARCH id=" + id + " books=" + r.books.size + " hint=" + (r.hint ?: ""))
                    for (b in r.books.take(5)) out.println("  " + b.title.take(36) + " | " + b.bookUrl.take(50))
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "tpl" -> runCatching {
            val op = args.getOrNull(1) ?: "list"
            when (op) {
                "list" -> {
                    out.println("模板站共 " + com.local.audiobook.core.engine.TemplateSites.all.size + " 个：")
                    for (c in com.local.audiobook.core.engine.TemplateSites.all) {
                        out.println("  [" + c.key + "] " + c.name + "  " + c.base + "  分类:" + c.cats.size)
                    }
                }
                "cat" -> {
                    val key = args.getOrElse(2) { "qmtsw" }
                    val site = com.local.audiobook.core.engine.TemplateSites.byKey(key, KtorJsonFetcher(client), RequestThrottle(minIntervalMs = 1_000, clock = now))
                        ?: throw IllegalStateException("没有这个站: " + key)
                    val books = site.categoryBooks(0)
                    out.println("TPL_CAT " + key + " books=" + books.size)
                    for (b in books.take(8)) out.println("  " + b.title.take(36) + " | " + b.bookUrl)
                }
                "detail" -> {
                    val key = args.getOrElse(2) { "qmtsw" }
                    val url = args.getOrElse(3) { "" }
                    val site = com.local.audiobook.core.engine.TemplateSites.byKey(key, KtorJsonFetcher(client), RequestThrottle(minIntervalMs = 1_000, clock = now))
                        ?: throw IllegalStateException("没有这个站: " + key)
                    val d = site.bookDetail(url, true, false)
                    out.println("TPL_DETAIL title=" + d.book.title + " eps=" + d.episodes.size)
                    for (e in d.episodes.take(3)) out.println("  #" + e.index + " " + e.url)
                }
                "audio" -> {
                    val key = args.getOrElse(2) { "qmtsw" }
                    val url = args.getOrElse(3) { "" }
                    val site = com.local.audiobook.core.engine.TemplateSites.byKey(key, KtorJsonFetcher(client), RequestThrottle(minIntervalMs = 1_000, clock = now))
                        ?: throw IllegalStateException("没有这个站: " + key)
                    val a = site.audioExtractor().extract(url)
                    out.println("TPL_AUDIO url=" + a.url)
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "netease" -> runCatching {
            val n = com.local.audiobook.core.engine.NeteaseSource(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
            )
            when (args.getOrNull(1) ?: "search") {
                "search" -> {
                    val r = n.search(args.getOrElse(2) { "三体" }, 1)
                    out.println("NE_SEARCH books=" + r.books.size)
                    for (x in r.books.take(5)) out.println("  " + x.title.take(40) + " | " + x.author)
                }
                "play" -> {
                    val a = n.audioExtractor().extract(args.getOrElse(2) { "" })
                    out.println("NE_PLAY url=" + a.url)
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "bili" -> runCatching {
            val b = com.local.audiobook.core.engine.BilibiliSource(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
            )
            when (args.getOrNull(1) ?: "search") {
                "search" -> {
                    val r = b.search(args.getOrElse(2) { "三体" }, 1)
                    out.println("BILI_SEARCH books=" + r.books.size)
                    for (x in r.books.take(5)) out.println("  " + x.title.take(40) + " | " + x.author + " | " + x.bookUrl)
                }
                "detail" -> {
                    val d = b.bookDetail(args.getOrElse(2) { "" }, true, false)
                    out.println("BILI_DETAIL title=" + d.book.title + " eps=" + d.episodes.size)
                    for (e in d.episodes.take(3)) out.println("  #" + e.index + " " + e.title + " url=" + e.url)
                }
                "play" -> {
                    val a = b.audioExtractor().extract(args.getOrElse(2) { "" })
                    out.println("BILI_PLAY url=" + a.url)
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "playpage" -> runCatching {
            // 线上实测喜马 playpage：签名 → 请求 → 解密 playUrlList
            val tid = args.getOrElse(1) { "665497021" }.toLong()
            val probe = com.local.audiobook.core.engine.XimalayaPlaypageProbe(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
                cookieProvider = cookieProvider,
                nowMs = { System.currentTimeMillis() },
            )
            val levels = probe.probe(tid, args.getOrNull(2), args.getOrNull(3)?.toIntOrNull() ?: 2, args.getOrNull(4) ?: "www2")
            out.println("PLAYPAGE track=" + tid + " levels=" + levels.size)
            for (l in levels.take(8)) {
                val u = l.url
                out.println("  FULL " + l.label + " " + u)
            }
        }.onFailure { out.println("PLAYPAGE ERROR " + it::class.simpleName + " " + it.message) }
        "kuwo" -> runCatching {
            val kw = com.local.audiobook.core.engine.KuwoSource(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
            )
            val op = args.getOrNull(1) ?: "search"
            when (op) {
                "search" -> {
                    val r = kw.search(args.getOrElse(2) { "三体" }, 1)
                    out.println("KUWO_SEARCH books=" + r.books.size)
                    for (b in r.books.take(5)) out.println("  [" + b.albumId + "] " + b.title + " | " + b.author + " | 集数:" + b.trackCount)
                }
                "detail" -> {
                    // 第4参 full=true 时翻页取全量（真机走的正是 loadFullPages=true）
                    val full = args.getOrNull(3)?.toBooleanStrictOrNull() ?: false
                    val d = kw.bookDetail(args.getOrElse(2) { "98108239" }, true, full)
                    out.println("KUWO_DETAIL title=" + d.book.title + " author=" + d.book.author +
                        " trackCount=" + d.book.trackCount + " eps=" + d.episodes.size + " full=" + full)
                    out.println("  first=" + d.episodes.firstOrNull()?.let { "#" + it.index + " " + it.title } +
                        " last=" + d.episodes.lastOrNull()?.let { "#" + it.index + " " + it.title })
                    val idx = d.episodes.map { it.index }
                    out.println("  index asc=" + (idx == idx.sorted()) + " min=" + (idx.minOrNull()) + " max=" + (idx.maxOrNull()) + " distinct=" + idx.distinct().size)
                    for (e in d.episodes.take(3)) out.println("  #" + e.index + " " + e.title + " (" + e.durationMs/1000 + "s) rid=" + e.trackId)
                }
                "cat" -> {
                    val cid = args.getOrElse(2) { "44" }.toLong()
                    val page = args.getOrElse(3) { "1" }.toInt()
                    val p = kw.categoryAlbums(cid, page, 30)
                    out.println("KUWO_CAT classifyId=" + cid + " page=" + page + " books=" + p.books.size + " total=" + p.total + " maxPage=" + p.maxPage)
                    for (b in p.books.take(5)) out.println("  " + b.title.take(40) + " | 集数:" + b.trackCount)
                }
                "play" -> {
                    val a = kw.audioExtractor().extract(args.getOrElse(2) { "" })
                    out.println("KUWO_PLAY url=" + a.url)
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "open" -> runCatching {
            // 免登录源测试：open search <kw> | open detail <albumId>
            val op = args.getOrNull(1) ?: "search"
            val openEngine = com.local.audiobook.core.engine.XimalayaOpenSource(
                fetcher = KtorJsonFetcher(client),
                throttle = RequestThrottle(minIntervalMs = 1_000, clock = now),
                // 真机走 SourceRegistry，那里传的是 PlatformClock.nowMs()；CLI 必须同样传，
                // 否则 xm-sign 时间戳=0，服务端必拒（我第一版就踩了这个坑）。
                clock = { System.currentTimeMillis() },
            )
            when (op) {
                "search" -> {
                    val kw = args.getOrElse(2) { "三体" }
                    val r = openEngine.search(kw, 1)
                    out.println("OPEN_SEARCH kw=" + kw + " books=" + r.books.size + " maxPage=" + r.maxPage)
                    for (b in r.books.take(10)) {
                        out.println("  [" + b.albumId + "] " + b.title + " | 主播:" + b.author +
                            " | 播放:" + b.playCount + " | 集数:" + b.trackCount)
                    }
                    if (r.books.isEmpty()) out.println("  hint=" + r.hint)
                }
                "detail" -> {
                    val aid = args.getOrElse(2) { "41682166" }
                    val d = openEngine.bookDetail(aid, loadEpisodes = true, loadFullPages = true)
                    out.println("OPEN_DETAIL albumId=" + d.book.albumId + " title=" + d.book.title +
                        " author=" + d.book.author + " trackCount=" + d.book.trackCount +
                        " episodes=" + d.episodes.size)
                    for (e in d.episodes.take(5)) {
                        out.println("  #" + e.index + " " + e.title + " (" + (e.durationMs / 1000) + "s)")
                        out.println("     url=" + e.url)
                    }
                }
                "audio" -> {
                    val u = args.getOrElse(2) { "" }
                    val a = openEngine.audioExtractor().extract(u)
                    out.println("OPEN_AUDIO url=" + a.url)
                    out.println("OPEN_AUDIO headers=" + a.headers)
                }
            }
        }.onFailure { out.println("ERROR " + it::class.simpleName + " " + it.message) }
        "search" -> out.print(render(engine.search(args.getOrElse(1) { "三体" }, args.getOrNull(2)?.toIntOrNull() ?: 1)))
        "discover" -> out.print(render(engine.discover(
            categoryId = args.getOrNull(1)?.toLongOrNull() ?: 3L,
            pageNum = args.getOrNull(2)?.toIntOrNull() ?: 1,
            pageSize = args.getOrNull(3)?.toIntOrNull() ?: 12,
        )))
        "detail" -> runCatching {
            val full = args.getOrNull(2)?.toBooleanStrictOrNull() ?: false
            val d = engine.bookDetail(args.getOrElse(1) { "" }, loadEpisodes = true, loadFullPages = full)
            out.println("DETAIL albumId=" + d.book.albumId + " title=" + d.book.title +
                " author=" + d.book.author + " trackCount=" + d.book.trackCount +
                " playCount=" + d.book.playCount + " isFinished=" + d.book.isFinished +
                " introLen=" + d.book.intro.length +
                " loaded=" + d.episodes.size + " cookieNames=" + cookieProvider.loadedCookieNames())
            for (e in d.episodes.take(10)) out.println(trackRow(e))
            if (d.episodes.size > 10) out.println("TRACK ... 共 " + d.episodes.size + " 条")
        }.onFailure { out.println("ERROR kind=" + (it as? SourceErrors)?.let { e -> e::class.simpleName } + " reason=" + ((it as? SourceErrors)?.let { e -> e.toString() } ?: it.message)) }
        "extract" -> runCatching {
            val x = engine.audioExtractor().extract(args.getOrElse(1) { "" })
            out.println("EXTRACT url=" + x.url)
            out.println("EXTRACT headerKeys=" + x.headers.keys.joinToString(", "))
            out.println("EXTRACT expiresInSeconds=" + x.expiresInSeconds)
        }.onFailure { out.println("ERROR kind=" + (it as? SourceErrors)?.let { e -> e::class.simpleName } + " reason=" + ((it as? SourceErrors)?.let { e -> e.toString() } ?: it.message)) }
        else -> out.print(usage())
    }
}

private fun usage() = "用法: search <kw> [page] | discover [cat] [page] [size] | detail <albumId> [full] | extract <trackId|url> | fixture <file> <mode>\n"

private fun row(b: Book) = "BOOK albumId=" + b.albumId + "\ttitle=" + b.title.replace("\t", " ") +
    "\tauthor=" + b.author.replace("\t", " ") + "\tcover=" + b.coverUrl +
    "\ttrackCount=" + b.trackCount + "\tplayCount=" + b.playCount + "\n"

private fun trackRow(e: Episode) = "TRACK trackId=" + e.trackId + "\tindex=" + e.index +
    "\ttitle=" + e.title.replace("\t", " ") + "\tdurationMs=" + e.durationMs + "\tcover=" + e.coverUrl + "\n"

private fun render(r: SearchResult): String {
    val sb = StringBuilder()
    sb.append("RESULT source=" + r.source + " page=" + r.page + " maxPage=" + r.maxPage + "\n")
    if (r.hint != null) sb.append("HINT " + r.hint + "\n")
    for (b in r.books) sb.append(row(b))
    sb.append("COUNT books=" + r.books.size + "\n")
    return sb.toString()
}

private fun fixture(file: String, fm: String, page: Int, pageSize: Int) {
    if (file.isEmpty()) return out.print("fixture: 缺文件参数\n")
    val text = Files.readString(Path.of(file))
    val json = runCatching { Json.parseToJsonElement(text) as? JsonObject }.getOrNull()
        ?: return out.print("fixture: 非JSON对象\n")
    when (fm) {
        "category" -> dumpBooks(AlbumExtractor.fromCategory(json, "fixture-src"), "category")
        "tracks" -> {
            val tp = TrackExtractor.fromDetail(json["data"] as? JsonObject ?: JsonObject(emptyMap()), page, pageSize, "fixture-src")
            for (e in tp.episodes) out.print(trackRow(e))
            out.println("COUNT tracks=" + tp.episodes.size + " page=" + page + " pageSize=" + pageSize +
                " totalCount=" + tp.totalCount + " maxPageId=" + tp.maxPageId +
                " computedMaxPage=" + TrackNormalizer.maxPage(tp.totalCount, pageSize))
        }
        "play" -> {
            val inner = json["data"] as? JsonObject
            val audioUrl = AlbumNormalizer.str(inner, "src", "url", "playUrl")
            val hs = AudioUrlHeaders.headersFor(audioUrl)
            out.println("EXTRACT url=" + audioUrl)
            out.println("EXTRACT headerKeys=" + hs.keys.joinToString(", "))
            out.println("EXTRACT expiresInSeconds=" + if (audioUrl.isEmpty()) 0 else 3600)
        }
        "classify" -> {
            val (status, err) = ErrorClassifier.classifyJson(200, json)
            out.println("CLASSIFY status=" + status + " error=" + (err?.let { it::class.simpleName } ?: "null"))
        }
        else -> out.print("fixture mode: classify|category|tracks|play\n")
    }
}

private fun dumpBooks(books: List<Book>, mode: String) {
    for (b in books) out.print(row(b))
    out.print("COUNT books=" + books.size + " mode=" + mode + "\n")
}
