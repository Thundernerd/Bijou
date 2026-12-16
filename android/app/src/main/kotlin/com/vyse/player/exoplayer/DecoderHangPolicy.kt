package com.vyse.player.exoplayer

/**
 * The hang clock only runs while the decoder is fed (input queued and enough media ahead): on slow
 * hosts the first frames can take several seconds to arrive, and a fixed 5s check misfired.
 */
internal object DecoderHangPolicy {

  const val CHECK_INTERVAL_MS = 1_000L

  const val HANG_TIMEOUT_MS = 5_000L

  const val MIN_BUFFER_AHEAD_MS: Long = LoadControlPolicy.BUFFER_FOR_PLAYBACK_MS.toLong()

  enum class Verdict {
    DECODING,
    STARVED,
    WAITING,
    HUNG
  }

  fun isFed(inputQueued: Int, bufferedAheadMs: Long): Boolean = inputQueued > 0 && bufferedAheadMs >= MIN_BUFFER_AHEAD_MS

  /** @param fedForMs how long [isFed] has held without a break; 0 when it does not hold now. */
  fun evaluate(fedForMs: Long, inputQueued: Int, outputTotal: Int, bufferedAheadMs: Long): Verdict = when {
    outputTotal > 0 -> Verdict.DECODING
    !isFed(inputQueued, bufferedAheadMs) -> Verdict.STARVED
    fedForMs < HANG_TIMEOUT_MS -> Verdict.WAITING
    else -> Verdict.HUNG
  }
}
