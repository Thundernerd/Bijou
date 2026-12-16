package com.vyse.libass

import java.nio.ByteBuffer
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

class AssRender(nativeAss: Long, private val lock: ReentrantLock) {

  companion object {

    // Must match ASS_PACK_MAX_PAGES and the header layout in AssPack.h / AssKt.c (`writeAtlasHeader`).
    private const val MAX_ATLAS_PAGES = 4
    private const val HEADER_INTS = 7 + 2 * MAX_ATLAS_PAGES + 1

    @JvmStatic
    external fun nativeAssRenderInit(ass: Long): Long

    @JvmStatic
    external fun nativeAssRenderSetFontScale(render: Long, scale: Float)

    @JvmStatic
    external fun nativeAssRenderSetCacheLimit(render: Long, glyphMax: Int, bitmapMaxSize: Int)

    @JvmStatic
    external fun nativeAssRenderSetStorageSize(render: Long, width: Int, height: Int)

    @JvmStatic
    external fun nativeAssRenderSetFrameSize(render: Long, width: Int, height: Int)

    @JvmStatic
    external fun nativeAssRenderSetMargins(render: Long, top: Int, bottom: Int, left: Int, right: Int)

    @JvmStatic
    external fun nativeAssRenderSetUseMargins(render: Long, use: Boolean)

    // Returns 1 when [header] was written. The frame object is built in Kotlin so JNI never constructs it (R8-safe).
    @JvmStatic
    external fun nativeAssRenderFrameAtlas(
      render: Long,
      track: Long,
      time: Long,
      atlasBuf: ByteBuffer,
      atlasMaxWidth: Int,
      atlasMaxHeight: Int,
      vertexBuf: ByteBuffer,
      header: IntArray
    ): Int

    @JvmStatic
    external fun nativeAssRenderDeinit(render: Long)
  }

  private var nativeRender: Long = nativeAssRenderInit(nativeAss)

  // Safe to reuse: [renderFrameAtlas] calls are serialized by [lock].
  private val frameHeader = IntArray(HEADER_INTS)

  @Volatile
  var released = false
    private set

  private var track: AssTrack? = null

  // Bumped on every renderer-state mutation so render-ahead can discard frames rendered against stale state.
  private val generation = java.util.concurrent.atomic.AtomicInteger(0)

  val stateGeneration: Int get() = generation.get()

  private inline fun withNative(block: (Long) -> Unit) {
    lock.withLock {
      if (!released && nativeRender != 0L) block(nativeRender)
    }
  }

  fun setTrack(track: AssTrack?) {
    generation.incrementAndGet()
    lock.withLock { this.track = track }
  }

  val hasTrack: Boolean get() = lock.withLock { track != null }

  fun setFontScale(scale: Float) {
    generation.incrementAndGet()
    withNative { nativeAssRenderSetFontScale(it, scale) }
  }

  fun setCacheLimit(glyphMax: Int, bitmapMaxSize: Int) = withNative { nativeAssRenderSetCacheLimit(it, glyphMax, bitmapMaxSize) }

  fun setStorageSize(width: Int, height: Int) {
    generation.incrementAndGet()
    withNative { nativeAssRenderSetStorageSize(it, width, height) }
  }

  fun setFrameSize(width: Int, height: Int) {
    generation.incrementAndGet()
    withNative { nativeAssRenderSetFrameSize(it, width, height) }
  }

  // Offsets of the video rect within the frame; negative when the video extends beyond it (zoom / cover).
  fun setMargins(top: Int, bottom: Int, left: Int, right: Int) {
    generation.incrementAndGet()
    withNative { nativeAssRenderSetMargins(it, top, bottom, left, right) }
  }

  // mpv's sub-ass-force-margins.
  fun setUseMargins(use: Boolean) {
    generation.incrementAndGet()
    withNative { nativeAssRenderSetUseMargins(it, use) }
  }

  @Volatile
  var lastLockWaitMs: Long = 0
    private set

  // Each page is uploaded to its own texture and drawn in turn to preserve blend order; UVs are
  // page-local. When the frame needs more pages than [atlasBuf] holds, the caller must grow it
  // (see [AssAtlasFrame.requiredPages]) and re-render. Vertex stream is 192 bytes per quad.
  fun renderFrameAtlas(
    time: Long,
    atlasBuf: ByteBuffer,
    atlasMaxW: Int,
    atlasMaxH: Int,
    vertexBuf: ByteBuffer
  ): AssAtlasFrame? {
    val tQueue = System.nanoTime()
    lock.withLock {
      lastLockWaitMs = (System.nanoTime() - tQueue) / 1_000_000
      if (released || nativeRender == 0L) return null
      val t = track ?: return null
      if (t.released || t.nativeAssTrack == 0L) return null
      val header = frameHeader
      val status =
        nativeAssRenderFrameAtlas(nativeRender, t.nativeAssTrack, time, atlasBuf, atlasMaxW, atlasMaxH, vertexBuf, header)
      if (status == 0) return null
      val pageCount = header[6]
      return AssAtlasFrame(
        atlasWidth = header[0],
        pageHeights = IntArray(pageCount) { header[7 + it] },
        pageQuadCounts = IntArray(pageCount) { header[7 + MAX_ATLAS_PAGES + it] },
        quadCount = header[1],
        changed = header[2],
        truncated = header[3],
        requiredPages = header[4],
        hasOutput = header[5] != 0,
        mode = header[7 + 2 * MAX_ATLAS_PAGES]
      )
    }
  }

  fun release() {
    lock.withLock {
      if (released) return
      released = true
      track = null
      if (nativeRender != 0L) {
        nativeAssRenderDeinit(nativeRender)
        nativeRender = 0
      }
    }
  }

  protected fun finalize() {
    release()
  }
}
