package com.local.audiobook.core.playback

/**
 * 续播回退规则（2026-12-07 V7）。
 *
 * 产品要求（AGENTS.md 第 5 节）：
 *   「暂停（或被杀）超过 **10 分钟**再播，自动往回 **15 秒**；不足 10 分钟则精确续播。」
 *
 * 老实现的两个问题（V1 实测）：
 *   1. 偏好默认值是 0 → 等于「永不回退」，产品要求的那 15 秒根本不会发生；
 *   2. 恢复时**没有时间闸**，只要有偏好值就回退，与「不足 10 分钟精确续播」冲突。
 *
 * 这里写成纯函数（不碰 AVFoundation / UserDefaults），Swift 侧只负责取参数、用它算偏移。
 */
object ResumeRules {

    /** 10 分钟闸门：暂停超过它才回退 */
    const val RESUME_GATE_MS: Long = 10L * 60L * 1000L

    /** 产品默认回退 15 秒 */
    const val DEFAULT_REWIND_SECONDS: Int = 15

    /**
     * 算出「该往回退多少毫秒」。
     *
     * @param lastPositionMs 上次退出时的播放位置（毫秒）
     * @param updatedAtMs 上次进度写入时间（epoch 毫秒）
     * @param nowMs 现在（epoch 毫秒）
     * @param rewindSeconds 设置里的回退秒数（0 = 关闭该功能）
     * @return 回退毫秒数；**不会超过 lastPositionMs**（避免回退成负数）
     */
    fun resumeOffset(
        lastPositionMs: Long,
        updatedAtMs: Long,
        nowMs: Long,
        rewindSeconds: Int,
    ): Long {
        if (rewindSeconds <= 0) return 0L
        // 暂停不足 10 分钟 → 精确续播（产品要求）
        if (nowMs - updatedAtMs <= RESUME_GATE_MS) return 0L
        val want = rewindSeconds.toLong() * 1000L
        val position = if (lastPositionMs > 0L) lastPositionMs else 0L
        return if (want > position) position else want
    }
}
