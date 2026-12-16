package com.vyse.player.exoplayer

import android.net.Uri
import androidx.media3.common.PlaybackException
import androidx.media3.datasource.HttpDataSource

internal object PlaybackErrorText {
  /** Fallback for stacks that only stringify the status instead of raising
   *  [HttpDataSource.InvalidResponseCodeException]. */
  private val RESPONSE_CODE_PATTERN = Regex("""\bResponse code: (\d{3})\b""")

  private val ADDRESS_PATTERN = Regex("""[a-zA-Z][a-zA-Z0-9+.-]*://[^\s,;)\]}"']+""")
  private const val MAX_DETAIL_CHARS = 400

  /** [text] with every address cut down to its host: links carry tokens and sign-ins. */
  fun scrubbed(text: String): String = ADDRESS_PATTERN.replace(text) { m ->
    runCatching { Uri.parse(m.value).host }.getOrNull()?.takeIf { it.isNotEmpty() } ?: "(address)"
  }.take(MAX_DETAIL_CHARS)

  fun fallbackKindFor(error: PlaybackException, rendererMimeType: String?): String = when (error.errorCode) {
    in 2000..2999 -> "stream"
    in 3000..3999 -> "format"
    in 4000..4999 -> when {
      rendererMimeType?.startsWith("video/") == true -> "video"
      rendererMimeType?.startsWith("audio/") == true -> "audio"
      else -> "error"
    }
    in 5000..5999 -> "audio"
    else -> "error"
  }

  fun playerErrorDetail(error: PlaybackException, httpStatus: Int?, slowLinkGivenUp: String?): String {
    var root: Throwable? = error.cause
    while (root?.cause != null) root = root.cause
    val rootText = root?.let { "${it.javaClass.name.substringAfterLast('.')}: ${it.message}" }
    return listOfNotNull(
      "${PlaybackException.getErrorCodeName(error.errorCode)} (${error.errorCode})",
      httpStatus?.let { "HTTP $it" },
      error.message?.takeIf { it.isNotBlank() },
      rootText,
      slowLinkGivenUp?.takeIf { error.errorCode in 2000..2999 }
    ).joinToString(" · ")
  }

  fun redactUri(uri: String): String {
    return try {
      val parsed = Uri.parse(uri)
      val params = parsed.queryParameterNames
      if (params.isEmpty()) return uri
      val builder = parsed.buildUpon().clearQuery()
      for (name in params) {
        val lower = name.lowercase()
        if (lower.contains("token") || lower.contains("key") || lower.contains("auth")) {
          builder.appendQueryParameter(name, "[REDACTED]")
        } else {
          builder.appendQueryParameter(name, parsed.getQueryParameter(name))
        }
      }
      builder.build().toString()
    } catch (_: Exception) {
      uri
    }
  }

  fun resolveHttpStatus(error: PlaybackException, causeChain: String): Int? {
    var cause: Throwable? = error
    while (cause != null) {
      if (cause is HttpDataSource.InvalidResponseCodeException) return cause.responseCode
      cause = cause.cause
    }
    return RESPONSE_CODE_PATTERN.find(causeChain)?.groupValues?.get(1)?.toIntOrNull()
      ?: error.message?.let { RESPONSE_CODE_PATTERN.find(it)?.groupValues?.get(1)?.toIntOrNull() }
  }
}
