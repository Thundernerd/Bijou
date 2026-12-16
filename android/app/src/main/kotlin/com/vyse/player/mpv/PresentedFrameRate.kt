package com.vyse.player.mpv

// Field output doubles container-fps (#2322); a MediaCodec decoder that deinterlaces itself (Tegra, Amlogic) is only visible in the measured cadence. Mirrors Dart `PlayerOutputFormat.read`.
internal object PresentedFrameRate {
  // Band absorbs Matroska ms timestamp rounding and one duplicated timestamp per ten frames, but rejects 3.0/0.5/1.25 cadences. Same band as Dart's `presentsFields`.
  fun presentsFields(containerFps: Double, estimatedFps: Double?, deinterlaceActive: Boolean): Boolean {
    if (deinterlaceActive) return true
    if (containerFps <= 0.0 || estimatedFps == null || estimatedFps <= 0.0) return false
    val ratio = estimatedFps / containerFps
    return ratio > 1.7 && ratio < 2.3
  }

  fun rateFactor(containerFps: Double, estimatedFps: Double?, deinterlaceActive: Boolean, ivtcActive: Boolean): Float = when {
    ivtcActive -> IVTC_RATE_FACTOR
    presentsFields(containerFps, estimatedFps, deinterlaceActive) -> 2f
    else -> 1f
  }

  // 3:2 pulldown: four film frames in five video frames.
  const val IVTC_RATE_FACTOR = 0.8f
}
