package com.local.audiobook.core

import kotlinx.atomicfu.atomic

/**
 * 酷我 / B站 的登录态暂存（2026-12-02）。
 *
 * 为什么单独放两个对象而不是塞进 SourceRegistry 的构造参数：
 *  · 壳（Swift）在登录成功后随时可能更新 cookie，引擎侧的源实例是长生命周期的；
 *  · 用 @Volatile 的全局持有者，登录/退出立刻对所有已存在的源生效，不用重建 registry。
 *
 * 线程：写入发生在主线程（登录回调），读取发生在 IO 协程 —— @Volatile 足够。
 */
object KuwoSessionCookie {
    // commonMain 没有 @Volatile（那是 JVM 注解），用 atomicfu —— 与 KuwoSource 里 kwToken 同一套。
    private val ref = atomic<String?>(null)
    var value: String?
        get() = ref.value
        set(v) { ref.value = v }
}

object BiliSessionCookie {
    private val ref = atomic<String?>(null)
    var value: String?
        get() = ref.value
        set(v) { ref.value = v }
}
