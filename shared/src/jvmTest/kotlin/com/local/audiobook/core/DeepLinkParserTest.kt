package com.local.audiobook.core

import com.local.audiobook.core.deeplink.DeepLinkParser
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** W3：深链接解析（合法 album / 带 track / 缺 source / albumId=0 / 未知 host / 大小写不敏感） */
class DeepLinkParserTest {

    @Test fun parsesAlbum() {
        val d = DeepLinkParser.parse("tingshu://album/77855794?source=ximalaya")
        assertEquals("album", d?.host)
        assertEquals(77855794L, d?.albumId)
        assertEquals("ximalaya", d?.source)
    }

    @Test fun parsesPlayWithTrack() {
        val d = DeepLinkParser.parse("tingshu://play/77855794?track=123456&source=kuwo")
        assertEquals("play", d?.host)
        assertEquals(77855794L, d?.albumId)
        assertEquals(123456L, d?.trackId)
        assertEquals("kuwo", d?.source)
    }

    @Test fun missingSourceIsAllowed() {
        val d = DeepLinkParser.parse("tingshu://album/123")
        assertEquals(123L, d?.albumId)
        assertEquals("", d?.source)
        // play 不带 track 也合法（0 = 不指定集）
        val p = DeepLinkParser.parse("tingshu://play/123")
        assertEquals(0L, p?.trackId)
    }

    @Test fun albumIdZeroIsInvalid() {
        assertNull(DeepLinkParser.parse("tingshu://album/0"))
        assertNull(DeepLinkParser.parse("tingshu://album/"))
        assertNull(DeepLinkParser.parse("tingshu://album"))
        assertNull(DeepLinkParser.parse("tingshu://play/0?track=5"))
    }

    @Test fun unknownHostIsInvalid() {
        assertNull(DeepLinkParser.parse("tingshu://whatever/123"))
        assertNull(DeepLinkParser.parse("https://ximalaya.com/album/123"))
        assertNull(DeepLinkParser.parse("tingshu://album/abc"))
    }

    @Test fun schemeAndHostAreCaseInsensitive() {
        val d = DeepLinkParser.parse("TINGSHU://ALBUM/77855794?SOURCE=ximalaya")
        assertEquals("album", d?.host)
        assertEquals(77855794L, d?.albumId)
        assertEquals("ximalaya", d?.source)
    }

    @Test fun parsesSearchWithDecodedQuery() {
        val d = DeepLinkParser.parse("tingshu://search?q=%E5%89%91%E6%9D%A5%20%E6%9C%89%E5%A3%B0%E4%B9%A6")
        assertEquals("search", d?.host)
        assertEquals("剑来 有声书", d?.query)
        assertNull(DeepLinkParser.parse("tingshu://search"))
    }

    @Test fun parsesCategory() {
        val d = DeepLinkParser.parse("tingshu://category/3")
        assertEquals("category", d?.host)
        assertEquals(3L, d?.categoryId)
        assertNull(DeepLinkParser.parse("tingshu://category/0"))
    }
}
