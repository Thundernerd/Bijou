package com.vyse.player.exoplayer

/**
 * Auto `targetBufferBytes` (#1618): a byte cap collapses at high bitrate (64 MiB is 5.2s of a 103
 * Mbit/s remux) and can starve passthrough audio. Not bitrate-aware: built before any media opens.
 */
internal object LoadControlPolicy {
  private const val MIB = 1024 * 1024

  /** media3's own `calculateTargetBufferBytes` for video + audio. A ceiling, never exceeded here. */
  const val MEDIA3_DEFAULT_TARGET_BYTES = 2200 * 64 * 1024

  /** Wins over the budgets: going under it reintroduces the starvation this policy prevents. */
  const val MIN_TARGET_BYTES = 32 * MIB

  const val BUFFER_FOR_PLAYBACK_MS = 1_000

  /** Below this the player is supposed to stay buffering; see [BufferingStallPolicy]. */
  const val BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS = 5_000

  /** Matches the Buffer Size setting's warning threshold (`value > heapMB / 4`). */
  private const val BUDGET_DIVISOR = 4

  /** `availMem` MiB. */
  private const val LOW_MEMORY_MB = 2048

  /** Values that shipped before #1816. */
  private const val AUTO_MIN_BUFFER_LOW_MEMORY_MS = 15_000
  private const val AUTO_MAX_BUFFER_LOW_MEMORY_MS = 50_000
  private const val AUTO_MIN_BUFFER_MS = 30_000
  private const val AUTO_MAX_BUFFER_MS = 60_000

  /**
   * Named tiers rather than a duration: `targetBufferBytes` stops the loader regardless, so a duration
   * would be a promise. Values match jellyfin-androidtv/jellyfin-android.
   */
  enum class BufferTier(val minBufferMs: Int, val maxBufferMs: Int) {
    AUTO(0, 0),
    LARGE(50_000, 120_000),
    EXTRA_LARGE(80_000, 240_000);

    companion object {
      /** An unknown value means Dart/Kotlin skew; [AUTO] is the only safe reading. */
      fun fromWire(value: String?): BufferTier = when (value) {
        "large" -> LARGE
        "extra_large" -> EXTRA_LARGE
        else -> AUTO
      }
    }
  }

  data class BufferDurations(val minBufferMs: Int, val maxBufferMs: Int)

  /**
   * The ordering media3 asserts on is enforced here: Guava Preconditions throw (not elided by R8).
   * @param availableMB non-positive when unknown, treated as low memory.
   */
  fun bufferDurations(tier: BufferTier, availableMB: Int): BufferDurations {
    val playStartFloor = maxOf(BUFFER_FOR_PLAYBACK_MS, BUFFER_FOR_PLAYBACK_AFTER_REBUFFER_MS)
    val (rawMin, rawMax) = if (tier == BufferTier.AUTO) {
      if (availableMB <= LOW_MEMORY_MB) {
        AUTO_MIN_BUFFER_LOW_MEMORY_MS to AUTO_MAX_BUFFER_LOW_MEMORY_MS
      } else {
        AUTO_MIN_BUFFER_MS to AUTO_MAX_BUFFER_MS
      }
    } else {
      tier.minBufferMs to tier.maxBufferMs
    }
    val minBufferMs = rawMin.coerceAtLeast(playStartFloor)
    return BufferDurations(minBufferMs, rawMax.coerceAtLeast(minBufferMs))
  }

  /** @param largeHeapMB `largeMemoryClass`, the heap ceiling bounding `DefaultAllocator`. */
  fun autoTargetBufferBytes(largeHeapMB: Int, availableMB: Int): Int {
    var budget = MEDIA3_DEFAULT_TARGET_BYTES.toLong()
    if (largeHeapMB > 0) budget = minOf(budget, largeHeapMB.toLong() / BUDGET_DIVISOR * MIB)
    if (availableMB > 0) budget = minOf(budget, availableMB.toLong() / BUDGET_DIVISOR * MIB)
    return maxOf(budget, MIN_TARGET_BYTES.toLong()).toInt()
  }

  fun readAheadSeconds(targetBufferBytes: Int, bitrateBps: Long): Double? {
    if (bitrateBps <= 0L) return null
    return targetBufferBytes * 8.0 / bitrateBps
  }
}
