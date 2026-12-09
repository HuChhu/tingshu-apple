package com.local.audiobook.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** W4：L10n 基础设施单测 —— 每条 error.* 在 zh/en 下都必须非空。 */
class L10nTest {

    @Test
    fun everyErrorKeyHasNonEmptyTextInBothLanguages() {
        val zh = L10n.Lang.ZH
        val en = L10n.Lang.EN
        val keys = L10n.keys()
        assertTrue(keys.size >= 20, "错误文案至少 20 条，实际 " + keys.size)
        for (k in keys) {
            assertTrue(k.startsWith("error."), "只迁错误文案，遇到非 error.* key: " + k)
            L10n.current = zh
            val a = L10n.t(k)
            L10n.current = en
            val b = L10n.t(k)
            assertTrue(a.isNotBlank(), "zh 文案为空: " + k)
            assertTrue(b.isNotBlank(), "en 文案为空: " + k)
            assertTrue(a != b || k == "error.cancelled", "zh/en 不应完全相同: " + k)
        }
        L10n.current = zh
    }

    @Test
    fun unknownKeyFallsBackToKey() {
        assertEquals("error.not_a_key", L10n.t("error.not_a_key"))
        assertTrue(!L10n.has("error.not_a_key"))
    }

    @Test
    fun switchingLanguageChangesText() {
        L10n.current = L10n.Lang.ZH
        val zh = L10n.t("error.network")
        L10n.current = L10n.Lang.EN
        val en = L10n.t("error.network")
        assertEquals("网络连接失败", zh)
        assertEquals("Network error", en)
        L10n.current = L10n.Lang.ZH
    }
}
