package com.vyse.player.mpv

import android.os.Build
import com.edde746.mpv.GpuVoPolicy
import com.vyse.player.shared.PlayerDebugLog

internal object MpvCorePolicy {
  private const val TAG = "MpvPlayerCore"

  /** Unlike the library: a display with any HDR type keeps the plane in every mode. */
  fun needsToneMapping(
    gamma: String?,
    displayHdrSupported: Boolean,
    conversionMode: String,
    sdkInt: Int
  ): Boolean = !displayHdrSupported &&
    GpuVoPolicy.needsToneMapping(
      gamma = gamma,
      displayHdrTypes = IntArray(0),
      dolbyVisionDecoder = false,
      hdrOutput = true,
      conversionMode = conversionMode,
      sdkInt = sdkInt
    )

  /** Unlike the library: HEVC Main 10 without a hardware profile stays on hardware decode and mpv's own fallback. */
  fun needsSoftwareDecode(
    codec: String?,
    codecProfile: String?,
    hardwareHigh10: Boolean,
    hardwareAv1: Boolean
  ): Boolean = GpuVoPolicy.needsSoftwareDecode(
    codec,
    codecProfile,
    hardwareHigh10,
    hardwareHevcMain10 = true,
    hardwareAv1 = hardwareAv1
  )

  /** Only options still at mpv's default are replaced, so a user's mpv.conf line wins. */
  fun cheapRenderReplacements(current: (String) -> String?): Map<String, String> {
    val replaced = LinkedHashMap<String, String>()
    for (option in GpuVoPolicy.CHEAP_RENDER_OPTIONS.keys) {
      if (option == "tone-mapping") continue
      val value = current(option)
      if (value == null || !GpuVoPolicy.isDefaultRenderOption(option, value)) {
        PlayerDebugLog.d(TAG) { "Render tier keeps $option=$value (not the mpv default)" }
        continue
      }
      replaced[option] = value
    }
    return replaced
  }

  /**
   * Hardware sessions use vo=mediacodec (no GLES pass; gpu-next under hardware decode breaks on Tegra, #2010).
   * Software sessions use gpu; DV P5 reshaping moves a file to gpu-next (#1902).
   */
  fun initialVideoOutput(hardwareDecoding: Boolean): String = if (hardwareDecoding) "mediacodec,gpu" else "gpu,gpu-next"

  /**
   * `ndk_codec=0`: the NDK wrapper cannot read the crop rectangle below API 28 (stretched picture, #2427).
   * `async=1` from API 31 (Media3's threshold): a slow synchronous decoder stalls mpv's playloop (#2361).
   * `priority=0`: some vendor decoders refuse an operating rate without a priority.
   */
  fun initialDecoderEntries(sdkInt: Int): List<Pair<String, String>> = buildList {
    add("ndk_codec" to "0")
    if (sdkInt >= Build.VERSION_CODES.S) add("async" to "1")
    add("priority" to "0")
  }

  /** Tensor's AV1 decoder declares a 12-frame output delay; decoding ahead on its own thread avoids late frames (#2361). */
  val DECODER_QUEUE_OPTIONS: List<Pair<String, String>> = listOf(
    "vd-queue-enable" to "yes",
    "vd-queue-max-samples" to "12",
    "vd-queue-max-secs" to "0.5",
    "vd-queue-max-bytes" to "48MiB"
  )

  /** Each costs a Lua state and a thread, and delays the first loadfile; nothing in the app reaches them. */
  val UNUSED_BUILTIN_SCRIPT_OPTIONS: List<String> = listOf(
    "load-stats-overlay",
    "load-console",
    "load-auto-profiles",
    "load-select",
    "load-positioning",
    "load-commands",
    "load-context-menu"
  )

  fun wantsHdrSurface(transfer: String?): Boolean = transfer == "smpte2084" || transfer == "arib-std-b67"
}
