package com.vyse.player.exoplayer

import java.nio.ByteBuffer

/** 192kHz/7.1 PCM-16 IEC 61937 tuple (Kodi's). The 44.1kHz family would need 176.4kHz and decodes instead. */
internal object IecCarrier {
  const val SAMPLE_RATE = 192_000
  const val CHANNEL_COUNT = 8
  const val BYTES_PER_FRAME = CHANNEL_COUNT * 2
}

/** Not thread safe; the sink drives implementations from the playback thread only. */
internal interface IecCarrierPacker {

  fun accessUnitLength(data: ByteArray, offset: Int, limit: Int): Int

  /** Returned buffers alternate between two owned by the packer: submit or copy before the second following call. */
  fun packAccessUnit(data: ByteArray, offset: Int, length: Int): ByteBuffer?

  val unsupportedStream: Boolean

  /** Bursts must not straddle a discontinuity. */
  fun reset()
}
