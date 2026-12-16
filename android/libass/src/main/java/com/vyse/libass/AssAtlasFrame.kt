package com.vyse.libass

/**
 * Pages are stacked in the atlas buffer (page `p` at byte `p * atlasWidth * atlasMaxHeight`) and
 * each page's quads form one contiguous run in the vertex stream. In [MODE_COMPOSITE] the frame
 * is one premultiplied RGBA rect of [atlasWidth] × `pageHeights[0]`, drawn as a single quad.
 *
 * Built in Kotlin from the native header (`writeAtlasHeader` in AssKt.c), never from JNI, so the
 * minifier may obfuscate it. [changed]: 0 = none, 1 = positions, 2 = content. [mode] must match
 * ASS_PACK_MODE_* in AssPack.h.
 */
class AssAtlasFrame(
  val atlasWidth: Int,
  val pageHeights: IntArray,
  val pageQuadCounts: IntArray,
  val quadCount: Int,
  val changed: Int,
  val truncated: Int,
  val requiredPages: Int,
  val hasOutput: Boolean,
  val mode: Int = MODE_ATLAS
) {
  companion object {
    const val MODE_ATLAS = 0

    const val MODE_COMPOSITE = 1
  }

  val pageCount: Int get() = pageHeights.size

  val atlasHeight: Int get() = if (pageHeights.isNotEmpty()) pageHeights[0] else 0

  constructor(
    atlasWidth: Int,
    atlasHeight: Int,
    quadCount: Int,
    changed: Int,
    truncated: Int,
    hasOutput: Boolean
  ) : this(atlasWidth, intArrayOf(atlasHeight), intArrayOf(quadCount), quadCount, changed, truncated, 1, hasOutput)

  constructor(
    atlasWidth: Int,
    atlasHeight: Int,
    quadCount: Int,
    changed: Int,
    truncated: Int
  ) : this(atlasWidth, atlasHeight, quadCount, changed, truncated, quadCount > 0)
}
