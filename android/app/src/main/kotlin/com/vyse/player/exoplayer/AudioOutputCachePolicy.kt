package com.vyse.player.exoplayer

/**
 * Only decoded PCM outputs may be parked: a direct/passthrough AudioTrack holds the HDMI HAL's
 * (often single) direct output, so a parked AC3 track blocks the next one from being created (#1790).
 */
internal object AudioOutputCachePolicy {

  /** `AudioTrack.flush()` only reliably resets a stopped track from N MR1 onwards. */
  const val MIN_SDK_INT = 25

  fun mayCache(encoding: Int, isOffload: Boolean, sdkInt: Int): Boolean {
    if (sdkInt < MIN_SDK_INT) return false
    if (isOffload) return false
    return isPcmEncoding(encoding)
  }
}
