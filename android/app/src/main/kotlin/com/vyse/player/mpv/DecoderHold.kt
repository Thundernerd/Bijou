package com.vyse.player.mpv

import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CompletableDeferred

// Holds the video decoder at on_preloaded until Dart finishes the display-mode switch: a decoder created
// before an HDMI mode switch can stay bound to the old mode (Fire TV 4K Dolby Vision went green, #2998).
// Each arm is answered exactly once.
internal class DecoderHold {
  class Hold(val token: Long, private val onFormat: (Map<String, Any?>?) -> Unit) {
    private val answered = AtomicBoolean(false)

    val released = CompletableDeferred<Unit>()

    var fileStarted = false

    fun answer(format: Map<String, Any?>?) {
      if (answered.compareAndSet(false, true)) onFormat(format)
    }
  }

  private val lock = Any()
  private var armed: Hold? = null
  private var active: Hold? = null
  private var closed = false

  fun arm(token: Long, onFormat: (Map<String, Any?>?) -> Unit) {
    val hold = Hold(token, onFormat)
    val unanswered = synchronized(lock) {
      if (closed) hold else armed.also { armed = hold }
    }
    unanswered?.answer(null)
  }

  fun onFileStarted() {
    synchronized(lock) { armed?.fileStarted = true }
  }

  // Only cancel once the arm's own file started: the previous file ending as the new open replaces it doesn't count.
  fun onFileEnded() {
    val cancelled = synchronized(lock) { armed?.takeIf { it.fileStarted }?.also { armed = null } }
    cancelled?.answer(null)
  }

  fun take(): Hold? = synchronized(lock) {
    armed?.also {
      armed = null
      active = it
    }
  }

  fun finish(hold: Hold) {
    synchronized(lock) { if (active === hold) active = null }
  }

  fun release(token: Long) {
    val (cancelled, held) = synchronized(lock) {
      val cancelled = armed?.takeIf { it.token == token }?.also { armed = null }
      cancelled to active?.takeIf { it.token == token }
    }
    cancelled?.answer(null)
    held?.released?.complete(Unit)
  }

  fun close() {
    val (cancelled, held) = synchronized(lock) {
      closed = true
      (armed to active).also {
        armed = null
        active = null
      }
    }
    cancelled?.answer(null)
    held?.released?.complete(Unit)
  }
}
