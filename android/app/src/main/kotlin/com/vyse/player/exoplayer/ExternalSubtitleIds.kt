package com.vyse.player.exoplayer

/**
 * Media3's MergingMediaPeriod prefixes format ids (`1:external_0`, `0:1:external_0`), so only the final
 * `:`-separated segment carries the tag.
 */
internal object ExternalSubtitleIds {
  private const val PREFIX = "external_"

  fun idFor(index: Int): String = "$PREFIX$index"

  fun isExternal(formatId: String?): Boolean = tagOf(formatId) != null

  fun indexOf(formatId: String?): Int? = tagOf(formatId)?.toIntOrNull()

  private fun tagOf(formatId: String?): String? {
    val segment = formatId?.substringAfterLast(':') ?: return null
    return if (segment.startsWith(PREFIX)) segment.removePrefix(PREFIX) else null
  }
}
