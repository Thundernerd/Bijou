package com.vyse.player.mpv

import android.content.ComponentCallbacks2
import java.util.Locale

// mpv's fixed 150+50 MiB demuxer cache crowds 1 GB TV boxes until the LMK kills the app, so it is tiered by heap class.
// Android never says when pressure ends, so the core polls and widens one rung at a time.
data class DemuxerBudget(val aheadBytes: Long, val backBytes: Long) {
  // demuxer-donate-buffer makes ahead+back the resident ceiling.
  val totalBytes: Long get() = aheadBytes + backBytes

  // Never widens: trim levels are unordered, and a milder one after a harsher one would re-grow into the kill.
  fun narrowedTo(wanted: DemuxerBudget): DemuxerBudget = DemuxerBudget(aheadBytes = minOf(aheadBytes, wanted.aheadBytes), backBytes = minOf(backBytes, wanted.backBytes))

  // Read-ahead first, one rung at a time, then the back cache; never exceeds [steady].
  fun widenedToward(steady: DemuxerBudget): DemuxerBudget? = when {
    aheadBytes < steady.aheadBytes -> {
      val rung = TIERS.firstOrNull { it.aheadBytes > aheadBytes }?.aheadBytes ?: steady.aheadBytes
      copy(aheadBytes = minOf(rung, steady.aheadBytes))
    }
    backBytes < steady.backBytes -> copy(backBytes = steady.backBytes)
    else -> null
  }

  // RESTORE_HEADROOM_FACTOR over the LMK threshold is the hysteresis that keeps a box from re-growing into the kill.
  fun canWiden(next: DemuxerBudget, availMemBytes: Long, thresholdBytes: Long, lowMemory: Boolean): Boolean {
    if (lowMemory) return false
    val threshold = if (thresholdBytes > 0) thresholdBytes else UNKNOWN_THRESHOLD_BYTES
    return availMemBytes - threshold >= RESTORE_HEADROOM_FACTOR * (next.totalBytes - totalBytes)
  }

  fun describe(): String = "demuxer budget -> ${aheadBytes / (1024 * 1024)}MB ahead, " +
    "${backBytes / (1024 * 1024)}MB back"

  fun describe(streamByteRate: Long): String {
    val bounds = describe()
    if (streamByteRate <= 0L) return "$bounds (stream byte rate unknown)"
    return bounds + " (%.1fs at %.1f MB/s)".format(
      Locale.ROOT,
      aheadBytes.toDouble() / streamByteRate,
      streamByteRate / 1_000_000.0
    )
  }

  companion object {
    private val FORWARD_CACHE_BYTES = Regex("\"fw-bytes\"\\s*:\\s*(\\d+)")

    /** mpv has no scalar for forward bytes, only the JSON `demuxer-cache-state`. */
    fun forwardCacheBytes(state: String?): Long = FORWARD_CACHE_BYTES.find(state ?: return 0L)?.groupValues?.get(1)?.toLongOrNull() ?: 0L

    private const val MIB = 1024L * 1024L

    private const val TIGHT_TIER_MAX_MB = 256
    private const val MID_TIER_MAX_MB = 512

    private val TIERS = listOf(
      DemuxerBudget(aheadBytes = 32 * MIB, backBytes = 16 * MIB),
      DemuxerBudget(aheadBytes = 64 * MIB, backBytes = 32 * MIB),
      DemuxerBudget(aheadBytes = 100 * MIB, backBytes = 48 * MIB)
    )

    const val RESTORE_POLL_MS = 30_000L

    // A re-trim restarts this window; that keeps an oscillating box from re-growing straight into pressure.
    const val RESTORE_QUIET_MS = 60_000L

    private const val RESTORE_HEADROOM_FACTOR = 4L

    private const val UNKNOWN_THRESHOLD_BYTES = 256L * 1024L * 1024L

    private const val CRITICAL_AHEAD_BYTES = 32L * 1024L * 1024L

    // Read-ahead is spent in seconds: a 32 MiB clamp cut #2314's 4K remux to 3.4 s and turned server stalls into rebuffers.
    private const val CRITICAL_AHEAD_SECONDS = 6

    // Shorter cached spans (after a seek, or starving) give a noisy rate.
    private const val MIN_MEASURABLE_CACHE_SECONDS = 1.0

    fun forHeapClassMB(largeMemoryClassMB: Int): DemuxerBudget? = when {
      largeMemoryClassMB <= 0 -> null
      largeMemoryClassMB <= TIGHT_TIER_MAX_MB -> TIERS[0]
      largeMemoryClassMB <= MID_TIER_MAX_MB -> TIERS[1]
      else -> TIERS[2]
    }

    // Back cache goes first: the reader never reads it, so dropping it cannot stall playback. Read-ahead is bounded
    // only at critical levels. TRIM_MEMORY_* constants aren't ordered by severity, so match by name.
    fun forTrimLevel(largeMemoryClassMB: Int, level: Int, streamByteRate: Long = 0L): DemuxerBudget? {
      val steady = forHeapClassMB(largeMemoryClassMB) ?: return null
      return when (level) {
        ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL,
        ComponentCallbacks2.TRIM_MEMORY_COMPLETE -> DemuxerBudget(
          aheadBytes = criticalAheadBytes(steady.aheadBytes, streamByteRate),
          backBytes = 0
        )
        ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW,
        ComponentCallbacks2.TRIM_MEMORY_BACKGROUND,
        ComponentCallbacks2.TRIM_MEMORY_MODERATE -> steady.copy(backBytes = 0)
        // Null, not steady: the caller ratchets one way.
        else -> null
      }
    }

    fun criticalAheadBytes(steadyAheadBytes: Long, streamByteRate: Long): Long = minOf(maxOf(CRITICAL_AHEAD_BYTES, streamByteRate * CRITICAL_AHEAD_SECONDS), steadyAheadBytes)

    // File average understates local peaks (#2314: 57.7 Mbps average, 81 Mbps stretches), so the larger rate wins.
    fun streamByteRate(cachedBytes: Long, cachedSeconds: Double, fileBytes: Long, fileSeconds: Double): Long {
      val cached = if (cachedBytes > 0 && cachedSeconds >= MIN_MEASURABLE_CACHE_SECONDS) {
        (cachedBytes / cachedSeconds).toLong()
      } else {
        0L
      }
      val average = if (fileBytes > 0 && fileSeconds > 0.0) (fileBytes / fileSeconds).toLong() else 0L
      return maxOf(cached, average)
    }
  }
}
