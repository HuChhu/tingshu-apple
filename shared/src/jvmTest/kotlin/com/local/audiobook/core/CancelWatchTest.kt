package com.local.audiobook.core

import com.local.audiobook.data.ximalaya.RequestThrottle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlin.system.measureTimeMillis
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * 令牌看门狗 cancelWatched（2026-11-29）：Swift 超时后只是「不等了」，Kotlin 这边必须真的停 ——
 * 在飞的挂起点被取消、限速锁被释放、异常原样透传、不留悬挂协程。
 * 每条可能挂住的等待都套 withTimeout(10_000)，死锁时让 CI 报超时而不是挂死。
 */
class CancelWatchTest {

    /** 可手动置为取消态的令牌（模拟 Swift 侧的 CancelFlag） */
    private class ManualToken : CancelToken {
        @Volatile
        var cancelled: Boolean = false
        override val isCancelled: Boolean get() = cancelled
    }

    @Test
    fun tokenCancelStopsTheRunningBlockQuickly() = runBlocking {
        val token = ManualToken()
        val elapsed = measureTimeMillis {
            val d = async {
                try {
                    cancelWatched(token) {
                        delay(10_000)
                        "late"
                    }
                } catch (e: CancellationException) {
                    "cancelled"
                }
            }
            delay(200)
            token.cancelled = true
            assertEquals("cancelled", withTimeout(10_000) { d.await() })
        }
        assertTrue(elapsed < 1_500, "取消后应在 1.5 秒内结束（看门狗 100ms 看一次），实测 ${elapsed}ms")
    }

    @Test
    fun blockResultIsReturnedAndWatchdogStopsWithIt() = runBlocking {
        assertEquals(42, withTimeout(10_000) { cancelWatched(NeverCancelled) { 42 } })
        // 看门狗若没被取消，coroutineScope 会一直等它循环 —— 「立刻返回」本身就是看门狗已停的证明
        val elapsed = measureTimeMillis {
            assertEquals("ok", withTimeout(10_000) { cancelWatched(ManualToken()) { "ok" } })
        }
        assertTrue(elapsed < 500, "块正常结束后必须立刻返回，实测 ${elapsed}ms")
    }

    @Test
    fun blockExceptionPropagatesUnchanged() = runBlocking {
        val boom = IllegalStateException("boom")
        val hit = assertFailsWith<IllegalStateException> {
            withTimeout(10_000) { cancelWatched(ManualToken()) { throw boom } }
        }
        // JVM 调试模式下 kotlinx.coroutines 会做栈恢复：复制一个同类、同 message 的实例并把原异常挂在 cause 上。
        // 这里两种都认：要么是同一个实例，要么 cause 链里能找到原异常；不能是别的类型 / 别的 message。
        assertTrue(hit === boom || hit.cause === boom, "块抛的异常要原样抛出，不能包装：hit=" + hit + " cause=" + hit.cause)
    }

    @Test
    fun blockCancellationExceptionPropagatesToo() = runBlocking {
        // 块自己抛的 CancellationException（不是令牌触发的）也要原样抛出
        val hit = assertFailsWith<CancellationException> {
            cancelWatched(NeverCancelled) { throw CancellationException("inner") }
        }
        assertEquals("inner", hit.message)
    }

    @Test
    fun alreadyCancelledTokenSkipsTheBlock() = runBlocking {
        val token = ManualToken()
        token.cancelled = true
        var ran = false
        val elapsed = measureTimeMillis {
            assertFailsWith<CancellationException> { cancelWatched(token) { ran = true } }
        }
        assertFalse(ran, "令牌已是取消态时不能跑 block")
        assertTrue(elapsed < 200, "进入即取消应当是立刻的，实测 ${elapsed}ms")
    }

    @Test
    fun cancelledBlockReleasesThrottleLock() = runBlocking {
        // 超时请求真正的危害：throttle.run 的 mutex 被占到 HTTP 超时为止。取消必须在 finally 里放锁，
        // 否则同源下一个请求（用户手动点播、下一页）要排在它后面。
        val throttle = RequestThrottle(minIntervalMs = 0L, clock = { System.currentTimeMillis() })
        val token = ManualToken()
        val d = async {
            try {
                cancelWatched(token) { throttle.run { delay(30_000) } }
                "not cancelled"
            } catch (e: CancellationException) {
                "cancelled"
            }
        }
        delay(200)
        token.cancelled = true
        assertEquals("cancelled", withTimeout(10_000) { d.await() })
        val elapsed = measureTimeMillis {
            assertEquals("ok", withTimeout(1_000) { throttle.run { "ok" } })
        }
        assertTrue(elapsed < 1_000, "取消后锁必须已释放，实测 ${elapsed}ms")
    }
}
