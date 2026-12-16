package com.vyse.player.exoplayer

import androidx.media3.ui.AspectRatioFrameLayout
import kotlin.math.roundToInt

internal data class SubtitleViewDimensions(val width: Int, val height: Int)

internal object SubtitleViewLayout {
  fun textDimensions(
    containerWidth: Int,
    containerHeight: Int,
    videoWidth: Int,
    videoHeight: Int,
    pixelRatio: Float,
    resizeMode: Int,
    zoomScale: Float,
    anchorToScreen: Boolean = false
  ): SubtitleViewDimensions? {
    val videoAspect = videoAspect(videoWidth, videoHeight, pixelRatio) ?: return null
    if (containerWidth <= 0 || containerHeight <= 0) return null

    // Anchor-to-screen (#1730): size to the full container so cues can render in the letterbox bars.
    if (anchorToScreen || resizeMode != AspectRatioFrameLayout.RESIZE_MODE_FIT) {
      return SubtitleViewDimensions(containerWidth, containerHeight)
    }

    val base = fit(containerWidth, containerHeight, videoAspect)
    return when {
      zoomScale < 0.999f -> scale(base, zoomScale)
      zoomScale > 1.001f -> SubtitleViewDimensions(containerWidth, containerHeight)
      else -> base
    }
  }

  fun bitmapDimensions(
    containerWidth: Int,
    containerHeight: Int,
    videoWidth: Int,
    videoHeight: Int,
    pixelRatio: Float,
    planeAspect: Float?
  ): SubtitleViewDimensions? {
    if (containerWidth <= 0 || containerHeight <= 0) return null
    val videoAspect = videoAspect(videoWidth, videoHeight, pixelRatio) ?: return null
    val visibleVideoBounds = fit(containerWidth, containerHeight, videoAspect)
    val layoutAspect = planeAspect?.takeIf { it.isFinite() && it > 0f }
      ?: return visibleVideoBounds

    // Bitmap cue geometry is relative to the composition plane, which can differ from a cropped video.
    return fit(visibleVideoBounds.width, visibleVideoBounds.height, layoutAspect)
  }

  fun bitmapPlaneAspect(
    bitmapWidth: Int,
    bitmapHeight: Int,
    cueWidthFraction: Float,
    cueHeightFraction: Float
  ): Float? {
    if (bitmapWidth <= 0 || bitmapHeight <= 0) return null
    if (!cueWidthFraction.isFinite() || cueWidthFraction <= 0f) return null
    if (!cueHeightFraction.isFinite() || cueHeightFraction <= 0f) return null

    // cueWidth = bitmapWidth / planeWidth and cueHeight = bitmapHeight / planeHeight.
    val aspect = bitmapWidth.toDouble() * cueHeightFraction.toDouble() /
      (bitmapHeight.toDouble() * cueWidthFraction.toDouble())
    return aspect.toFloat().takeIf { it.isFinite() && it > 0f }
  }

  private fun videoAspect(videoWidth: Int, videoHeight: Int, pixelRatio: Float): Float? {
    if (videoWidth <= 0 || videoHeight <= 0 || pixelRatio <= 0f) return null
    val aspect = (videoWidth * pixelRatio) / videoHeight
    return if (aspect.isFinite() && aspect > 0f) aspect else null
  }

  // Shared by SubtitleView sizing and the libass FIT-mode margins so both agree on the video dst rect.
  fun letterbox(containerWidth: Int, containerHeight: Int, videoAspect: Float): Pair<Float, Float> {
    val containerAspect = containerWidth.toFloat() / containerHeight
    return if (videoAspect > containerAspect) {
      containerWidth.toFloat() to containerWidth / videoAspect
    } else {
      containerHeight * videoAspect to containerHeight.toFloat()
    }
  }

  /** Top, bottom, left, right. */
  fun assMargins(
    containerWidth: Int,
    containerHeight: Int,
    videoAspect: Float,
    resizeMode: Int,
    zoomScale: Float
  ): IntArray {
    val containerAspect = containerWidth.toFloat() / containerHeight

    // Mirror AspectRatioFrameLayout.onMeasure: aspect mismatches <= 1% are
    // absorbed by stretching to the container instead of resizing.
    val (baseWidth, baseHeight) = if (kotlin.math.abs(videoAspect / containerAspect - 1f) <= 0.01f) {
      containerWidth.toFloat() to containerHeight.toFloat()
    } else {
      when (resizeMode) {
        AspectRatioFrameLayout.RESIZE_MODE_ZOOM ->
          if (videoAspect > containerAspect) {
            containerHeight * videoAspect to containerHeight.toFloat()
          } else {
            containerWidth.toFloat() to containerWidth / videoAspect
          }
        AspectRatioFrameLayout.RESIZE_MODE_FILL ->
          containerWidth.toFloat() to containerHeight.toFloat()
        else -> letterbox(containerWidth, containerHeight, videoAspect)
      }
    }

    // videoAspectContainer is centered and zoom-scaled about its center.
    val videoWidth = Math.round(baseWidth * zoomScale)
    val videoHeight = Math.round(baseHeight * zoomScale)
    val left = (containerWidth - videoWidth) / 2
    val top = (containerHeight - videoHeight) / 2
    val right = containerWidth - videoWidth - left
    val bottom = containerHeight - videoHeight - top

    return intArrayOf(top, bottom, left, right)
  }

  private fun fit(containerWidth: Int, containerHeight: Int, videoAspect: Float): SubtitleViewDimensions {
    val (width, height) = letterbox(containerWidth, containerHeight, videoAspect)
    return SubtitleViewDimensions(
      width.roundToInt().coerceAtLeast(1),
      height.roundToInt().coerceAtLeast(1)
    )
  }

  private fun scale(dimensions: SubtitleViewDimensions, scale: Float): SubtitleViewDimensions {
    val safeScale = scale.coerceAtLeast(0.001f)
    return SubtitleViewDimensions(
      (dimensions.width * safeScale).roundToInt().coerceAtLeast(1),
      (dimensions.height * safeScale).roundToInt().coerceAtLeast(1)
    )
  }
}
