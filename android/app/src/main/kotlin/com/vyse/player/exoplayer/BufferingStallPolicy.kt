package com.vyse.player.exoplayer

/**
 * Watchdog for a player stuck buffering with data and a frozen clock (e.g. an AudioTrack that never
 * initializes, #1790), a hole no other watchdog or media3 check covers. Starved buffers are left alone.
 */
internal object BufferingStallPolicy {

  const val CHECK_INTERVAL_MS = 2_000L

  /** Only time spent above [MIN_BUFFER_AHEAD_MS] counts. */
  const val STALL_TIMEOUT_MS = 12_000L

  const val PROGRESS_EPSILON_MS = 250L

  /**
   * Fallback until media3 answers; must clear DefaultLoadControl's own start bar or the watchdog
   * indicts it for obeying it. Playout time, not media time, since shouldStartPlayback divides by speed.
   */
  const val MIN_BUFFER_AHEAD_MS = LoadControlPolicy.BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS + 2_000L

  enum class Verdict {
    HEALTHY,
    WAITING,
    STARVED,
    STALLED
  }

  /**
   * Signals may only permit an indictment, never veto one: a stale veto would wedge the watchdog shut.
   * A `false` [loadControlReady] is treated as no answer, since it is never revised once a renderer is stuck.
   */
  fun evaluate(
    elapsedMs: Long,
    baselinePositionMs: Long,
    currentPositionMs: Long,
    bufferedPositionMs: Long,
    playbackSpeed: Float = 1f,
    loadControlReady: Boolean? = null,
    loading: Boolean = true
  ): Verdict {
    val speed = if (playbackSpeed > 0f) playbackSpeed else 1f
    val bufferedPlayoutMs = ((bufferedPositionMs - currentPositionMs) / speed).toLong()
    val readyToPlay = loadControlReady == true || !loading || bufferedPlayoutMs >= MIN_BUFFER_AHEAD_MS
    return when {
      currentPositionMs - baselinePositionMs >= PROGRESS_EPSILON_MS -> Verdict.HEALTHY
      !readyToPlay -> Verdict.STARVED
      elapsedMs < STALL_TIMEOUT_MS -> Verdict.WAITING
      else -> Verdict.STALLED
    }
  }

  /** Without a restart a long rebuffer accrues the whole timeout while starved. */
  fun resetsStallClock(verdict: Verdict): Boolean = verdict == Verdict.HEALTHY || verdict == Verdict.STARVED
}
