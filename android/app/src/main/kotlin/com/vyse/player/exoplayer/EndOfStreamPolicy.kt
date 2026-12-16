package com.vyse.player.exoplayer

import androidx.media3.common.C

/**
 * Media the player refuses to end (#1673, tunneled MTK on Fire TV 4K Max): a stuck report alone can't
 * mean finished (under-declared durations), so the rendered-frame counter must also have stopped.
 * Inputs are the core's bookkeeping since media3 has already stopped the player by report time.
 */
internal object EndOfStreamPolicy {
  const val STALL_TIMEOUT_MS = 10_000

  const val FRAME_STALL_MS = 5_000L

  /** mpv opened at or past the last frame parks at EOF without ever reporting it. */
  const val FALLBACK_END_GUARD_MS = 1_000L

  /** Audio-only playback never moves the frame counter, so there the stuck timeout stands alone. */
  fun isFinishedFile(
    hasPlaybackOutput: Boolean,
    hasVideoOutput: Boolean,
    isLive: Boolean,
    durationMs: Long,
    positionMs: Long,
    frameStallMs: Long
  ): Boolean = hasPlaybackOutput &&
    !isLive &&
    durationMs != C.TIME_UNSET &&
    durationMs > 0L &&
    positionMs >= durationMs &&
    (!hasVideoOutput || frameStallMs >= FRAME_STALL_MS)

  fun fallbackStartPositionMs(positionMs: Long, durationMs: Long, isLive: Boolean): Long {
    if (isLive || durationMs == C.TIME_UNSET || durationMs <= 0L) return positionMs.coerceAtLeast(0L)
    return positionMs.coerceIn(0L, (durationMs - FALLBACK_END_GUARD_MS).coerceAtLeast(0L))
  }
}
