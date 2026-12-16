package com.vyse.player.exoplayer

import android.net.Uri
import androidx.media3.common.MimeTypes

internal object SubtitleMimeTypes {
  fun fromUri(uri: String): String {
    // Strip query params before checking extension (some URLs have ?token=...)
    val path = Uri.parse(uri).path?.lowercase() ?: uri.lowercase()
    return when {
      path.endsWith(".srt") -> MimeTypes.APPLICATION_SUBRIP
      path.endsWith(".ass") || path.endsWith(".ssa") -> MimeTypes.TEXT_SSA
      path.endsWith(".vtt") -> MimeTypes.TEXT_VTT
      path.endsWith(".ttml") -> MimeTypes.APPLICATION_TTML
      else -> MimeTypes.APPLICATION_SUBRIP
    }
  }

  fun forCodec(codec: String?): String? = when (codec?.lowercase()) {
    "srt", "subrip" -> MimeTypes.APPLICATION_SUBRIP
    "ass", "ssa" -> MimeTypes.TEXT_SSA
    "webvtt", "vtt" -> MimeTypes.TEXT_VTT
    "ttml" -> MimeTypes.APPLICATION_TTML
    else -> null
  }
}
