package com.local.audiobook.core

import com.local.audiobook.core.playback.ResumeRules
import kotlin.test.Test
import kotlin.test.assertEquals

/** V7：续播回退语义（暂停>10 分钟才回退 15 秒；不足 10 分钟精确续播） */
class ResumeRulesTest {

    private val min = 60_000L
    private val now = 1_800_000_000_000L

    @Test fun pausedNineMinutesDoesNotRewind() {
        assertEquals(0L, ResumeRules.resumeOffset(120_000L, now - 9 * min, now, 15))
    }

    @Test fun pausedElevenMinutesRewindsFifteenSeconds() {
        assertEquals(15_000L, ResumeRules.resumeOffset(120_000L, now - 11 * min, now, 15))
    }

    @Test fun earlyPositionClampsToZero() {
        // 位置只有 8 秒，回退 15 秒 → 只能退到 0
        assertEquals(8_000L, ResumeRules.resumeOffset(8_000L, now - 11 * min, now, 15))
    }

    @Test fun zeroRewindNeverRewinds() {
        assertEquals(0L, ResumeRules.resumeOffset(600_000L, now - 60 * min, now, 0))
        assertEquals(0L, ResumeRules.resumeOffset(600_000L, now - 60 * min, now, -5))
    }

    @Test fun exactlyTenMinutesIsStillPrecise() {
        // 边界：正好 10 分钟 → 「超过」才算，仍精确续播
        assertEquals(0L, ResumeRules.resumeOffset(120_000L, now - 10 * min, now, 15))
        assertEquals(15_000L, ResumeRules.resumeOffset(120_000L, now - 10 * min - 1, now, 15))
    }

    @Test fun defaultRewindIsFifteenSeconds() {
        assertEquals(15, ResumeRules.DEFAULT_REWIND_SECONDS)
    }
}
