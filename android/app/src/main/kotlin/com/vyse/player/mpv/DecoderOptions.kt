package com.vyse.player.mpv

// mpv's vd-lavc-o has no append form, so every write replaces the list: compose app keys then user text,
// since FFmpeg keeps the last duplicate key and a raw user write would drop `async` and DV routing.
internal class DecoderOptions {
  private val app = LinkedHashMap<String, String>()
  private var user: String? = null

  fun put(vararg entries: Pair<String, String?>) = putAll(entries.asIterable())

  fun putAll(entries: Iterable<Pair<String, String?>>) {
    for ((key, value) in entries) {
      if (value == null) app.remove(key) else app[key] = value
    }
  }

  fun setUser(text: String?) {
    user = text?.trim()?.takeIf { it.isNotEmpty() }
  }

  fun compose(): String {
    val own = app.entries.joinToString(",") { "${it.key}=${it.value}" }
    return listOfNotNull(own.takeIf { it.isNotEmpty() }, user).joinToString(",")
  }
}
