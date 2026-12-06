package com.local.audiobook.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * 「令牌看门狗」：block 跑在子协程里，另一个协程每 100ms 看一次令牌，取消就真的取消 block。
 *
 * 【为什么需要】Swift 侧 SharedBridge.withTimeout 到点只是「不等了」，Kotlin 协程还在跑：
 * HTTP 请求最长 45 秒（HttpClient 超时），期间 RequestThrottle.run 持有 mutex（单飞）、runBulk 占一个并发位，
 * 同源下一个请求（用户手动点播、下一页）都得排在它后面。Swift 取消不了 Kotlin 协程
 * （suspend fun 导出到 ObjC 返回 void，拿不到 Job），唯一能过桥的信号是 CancelToken。
 * 以前只有 bookDetail 的翻页循环在页间检查它，拦不住在飞的 HTTP；现在由这里统一中止。
 *
 * 语义：
 *  - 进入时令牌已是取消态 → 立刻取消，block 不跑；
 *  - 看门狗看到 isCancelled 为真 → work.cancel(CancellationException)，在飞的挂起点（HTTP / delay）立刻抛，
 *    RequestThrottle 的 finally { release() } 随之执行 —— 这是锁能释放的保证；
 *  - block 正常返回 / 抛错 → 看门狗在 finally 里取消，不留悬挂协程；
 *  - block 的任何异常原样抛出（含 CancellationException），调用方原有的 catch (CancellationException) { throw e } 继续生效。
 *
 * isCancelled 是跨 K/N 桥的调用，有代价，所以 100ms 看一次，不再更频繁。
 */
internal suspend fun <T> cancelWatched(cancel: CancelToken, block: suspend () -> T): T = coroutineScope {
    if (cancel.isCancelled) throw CancellationException("cancelled by caller")
    val work = async { block() }
    val watchdog = launch {
        while (true) {
            delay(WATCH_INTERVAL_MS)
            if (cancel.isCancelled) {
                work.cancel(CancellationException("cancelled by caller"))
                break
            }
        }
    }
    try {
        work.await()
    } finally {
        watchdog.cancel()
    }
}

private const val WATCH_INTERVAL_MS = 100L
