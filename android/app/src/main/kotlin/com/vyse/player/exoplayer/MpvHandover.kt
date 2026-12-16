package com.vyse.player.exoplayer

import com.vyse.player.mpv.MpvPlayerCore
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

internal class MediaOpenRequest(
  val mediaGeneration: Int,
  val uri: String,
  val headers: Map<String, String>?,
  val startPositionMs: Long,
  val hasStartPosition: Boolean,
  /**
   * Mutable: a play/pause arriving while this request waits behind a backend handover has no player
   * to reach, so the latest intent is recorded here or the open would undo it.
   */
  var autoPlay: Boolean,
  val isLive: Boolean,
  val externalSubtitles: List<Map<String, Any?>>?,
  val contentFrameRate: Float,
  private val result: MethodChannel.Result?
) {
  private val completed = AtomicBoolean(false)

  fun success() {
    if (completed.compareAndSet(false, true)) result?.success(null)
  }

  fun error(code: String, message: String) {
    if (completed.compareAndSet(false, true)) result?.error(code, message, null)
  }
}

internal sealed class PendingMpvSignal {
  data class Property(val id: Int, val value: Any?) : PendingMpvSignal()
  data class Event(val name: String, val data: Map<String, Any>?) : PendingMpvSignal()
}

internal data class MpvSignalGate(
  val core: MpvPlayerCore,
  val mediaGeneration: Int,
  val signals: MutableList<PendingMpvSignal> = mutableListOf()
)

internal object MpvLoadOptions {
  fun appendExternalSubtitleOptions(
    options: MutableList<String>,
    externalSubtitles: List<Map<String, Any?>>?
  ) {
    val escapedUris = externalSubtitles.orEmpty()
      .mapNotNull { it["uri"] as? String }
      .filter { it.isNotEmpty() }
      .distinct()
      .map(::escapeMpvPathListEntry)
      .toList()

    if (escapedUris.isEmpty()) return

    val pathList = escapedUris.joinToString(":")
    options.add("sub-files=%${pathList.toByteArray(Charsets.UTF_8).size}%$pathList")
  }

  private fun escapeMpvPathListEntry(value: String): String = value.replace("\\", "\\\\").replace(":", "\\:")

  fun appendHttpHeaderOptions(options: MutableList<String>, headers: Map<String, String>?) {
    if (headers.isNullOrEmpty()) return

    options.add("http-header-fields-clr=")
    headers.forEach { (key, value) ->
      val header = "$key: $value"
      options.add("http-header-fields-append=%${header.toByteArray(Charsets.UTF_8).size}%$header")
    }
  }
}
