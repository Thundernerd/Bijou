package com.vyse.player.shared

import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal object SurfaceCoreMethodCalls {
  /** False when [call] is not one of the [SurfacePlayerCore] methods; [result] is then untouched. */
  fun handle(
    call: MethodCall,
    result: MethodChannel.Result,
    core: () -> SurfacePlayerCore?,
    log: (() -> String) -> Unit
  ): Boolean {
    when (call.method) {
      "setVisible" -> setVisible(call, result, core())
      "updateFrame" -> {
        core()?.updateFrame()
        result.success(null)
      }
      "setVideoFrameRate" -> setVideoFrameRate(call, result, core, log)
      "clearVideoFrameRate" -> {
        log { "clearVideoFrameRate" }
        core()?.clearVideoFrameRate()
        result.success(null)
      }
      "requestAudioFocus" -> {
        log { "requestAudioFocus" }
        val granted = core()?.requestAudioFocus() ?: false
        result.success(granted)
      }
      "abandonAudioFocus" -> {
        log { "abandonAudioFocus" }
        core()?.abandonAudioFocus()
        result.success(null)
      }
      else -> return false
    }
    return true
  }

  private fun setVisible(call: MethodCall, result: MethodChannel.Result, core: SurfacePlayerCore?) {
    val visible = call.argument<Boolean>("visible")

    if (visible == null) {
      result.error("INVALID_ARGS", "Missing 'visible'", null)
      return
    }

    core?.setVisible(visible)
    result.success(null)
  }

  private fun setVideoFrameRate(
    call: MethodCall,
    result: MethodChannel.Result,
    core: () -> SurfacePlayerCore?,
    log: (() -> String) -> Unit
  ) {
    val fps = call.argument<Double>("fps")?.toFloat() ?: 0f
    val duration = call.argument<Number>("duration")?.toLong() ?: 0L
    val extraDelayMs = call.argument<Number>("extraDelayMs")?.toLong() ?: 0L
    val videoWidth = call.argument<Number>("videoWidth")?.toInt() ?: 0
    val videoHeight = call.argument<Number>("videoHeight")?.toInt() ?: 0
    val matchResolution = call.argument<Boolean>("matchResolution") ?: false

    log {
      "setVideoFrameRate: fps=$fps, duration=$duration, extraDelayMs=$extraDelayMs, " +
        "video=${videoWidth}x$videoHeight, matchResolution=$matchResolution"
    }
    val target = core()
    if (target == null) {
      result.success(false)
      return
    }
    target.setVideoFrameRate(fps, duration, extraDelayMs, videoWidth, videoHeight, matchResolution) { switched ->
      result.success(switched)
    }
  }
}
