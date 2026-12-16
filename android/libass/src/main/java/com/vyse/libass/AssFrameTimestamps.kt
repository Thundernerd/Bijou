package com.vyse.libass

// `EGLExt` lacks the frame-timestamp entry points, so they are resolved natively. Requires
// API 29+; call on the GL thread with the pipeline's EGL context current.
internal object AssFrameTimestamps {
  // Not yet reported by SurfaceFlinger; query again later.
  const val PENDING = -2L

  // Dropped, never presented, or evicted from history.
  const val INVALID = -1L

  // Composition timestamps (no HWC present fence, common on TV SoCs) are ~1 vsync early;
  // a constant bias, harmless to jitter analysis.
  const val SRC_PRESENT = 0
  const val SRC_COMPOSITION_START = 1
  const val SRC_COMPOSITION_LATCH = 2
  const val ERR_NO_SURFACE = -1
  const val ERR_NO_EXTENSION = -2
  const val ERR_NO_PROC = -3
  const val ERR_UNSUPPORTED = -4
  const val ERR_ENABLE_FAILED = -5

  fun sourceLabel(status: Int): String = when (status) {
    SRC_PRESENT -> "present"
    SRC_COMPOSITION_START -> "comp-start"
    SRC_COMPOSITION_LATCH -> "comp-latch"
    ERR_NO_SURFACE -> "off:no-surface"
    ERR_NO_EXTENSION -> "off:no-ext"
    ERR_NO_PROC -> "off:no-proc"
    ERR_UNSUPPORTED -> "off:unsupported"
    ERR_ENABLE_FAILED -> "off:enable-failed"
    else -> "off:$status"
  }

  // Re-resolves the surface each call, so it is safe to re-invoke after surface recreation.
  @JvmStatic external fun nativeInit(): Int

  // Call immediately before `eglSwapBuffers`.
  @JvmStatic external fun nativeGetNextFrameId(): Long

  // `System.nanoTime()` domain; results only arrive a few frames after the swap.
  @JvmStatic external fun nativeGetDisplayPresentTime(frameId: Long): Long
}
