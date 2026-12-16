package com.vyse.player.exoplayer

import java.nio.ByteBuffer

/**
 * Packs DTS-HD MA access units into IEC 61937 DTS type IV bursts (#1988): Fire TV routes advertise
 * `ENCODING_DTS_HD` but render raw MA as silence, while carrying the 192kHz/7.1 IEC carrier fine.
 * Port of FFmpeg's `spdif_header_dts4` (spdifenc.c, n8.1) at `dtshd_rate=768000`, including its
 * 60s core-only fallback on overflow. Not thread safe.
 */
internal class DtsHdIecPacker : IecCarrierPacker {

  internal companion object {
    private const val BURST_HEADER_SIZE = 8
    private const val SYNCWORD1 = 0xF872
    private const val SYNCWORD2 = 0x4E1F
    private const val IEC61937_DTSHD = 0x11

    private const val SYNC_CORE = 0x7FFE8001
    private const val SYNC_EXSS = 0x64582025

    /** No period mapping for these framings (FFmpeg refuses them too), so they latch unsupported. */
    private const val SYNC_CORE_LE = 0xFE7F0180.toInt()
    private const val SYNC_CORE_14B_BE = 0x1FFFE800
    private const val SYNC_CORE_14B_LE = 0xFF1F00E8.toInt()

    /** `period = 768000 * coreSamples / coreRate` 4-byte frames: the byte rate of 8ch at 192kHz. */
    private const val CARRIER_IEC958_RATE = 768_000

    /** Core SFREQ index to Hz (`ff_dca_sample_rates`); zero marks invalid indices. */
    private val CORE_SAMPLE_RATES = intArrayOf(
      0, 8000, 16000, 32000, 0, 0, 11025, 22050, 44100, 0, 0, 12000, 24000, 48000, 96000, 192000
    )

    private val START_CODE = byteArrayOf(0x01, 0, 0, 0, 0, 0, 0, 0, 0xFE.toByte(), 0xFE.toByte())

    private const val HD_STRIP_SECONDS = 60

    private const val MIN_CORE_HEADER_LENGTH = 9

    private fun subtypeForPeriod(period: Long): Int = when (period) {
      512L -> 0
      1024L -> 1
      2048L -> 2
      4096L -> 3
      8192L -> 4
      16384L -> 5
      else -> -1
    }

    private fun readSyncWord(data: ByteArray, offset: Int): Int = ((data[offset].toInt() and 0xFF) shl 24) or
      ((data[offset + 1].toInt() and 0xFF) shl 16) or
      ((data[offset + 2].toInt() and 0xFF) shl 8) or
      (data[offset + 3].toInt() and 0xFF)

    private fun readBits(data: ByteArray, bitPosition: Int, count: Int): Int {
      var result = 0
      var position = bitPosition
      var remaining = count
      while (remaining > 0) {
        val byte = data[position ushr 3].toInt() and 0xFF
        val bitsLeftInByte = 8 - (position and 7)
        val take = minOf(bitsLeftInByte, remaining)
        result = (result shl take) or ((byte shr (bitsLeftInByte - take)) and ((1 shl take) - 1))
        position += take
        remaining -= take
      }
      return result
    }

    private fun coreBlocks(data: ByteArray, offset: Int): Int {
      val word = ((data[offset + 4].toInt() and 0xFF) shl 8) or (data[offset + 5].toInt() and 0xFF)
      return ((word shr 2) and 0x7F) + 1
    }

    private fun coreFrameSize(data: ByteArray, offset: Int): Int {
      val bits = ((data[offset + 5].toInt() and 0xFF) shl 16) or
        ((data[offset + 6].toInt() and 0xFF) shl 8) or
        (data[offset + 7].toInt() and 0xFF)
      return ((bits shr 4) and 0x3FFF) + 1
    }

    private fun coreSampleRate(data: ByteArray, offset: Int): Int = CORE_SAMPLE_RATES[((data[offset + 8].toInt() and 0xFF) shr 2) and 0x0F]

    /** At most 75 header bits after the sync, so 10 bytes cover every shape. */
    private fun extensionSubstreamSize(data: ByteArray, offset: Int, limit: Int): Int {
      if (offset + 10 > limit) return 0
      val base = offset shl 3
      val wide = readBits(data, base + 42, 1) == 1
      val sizeFieldPosition = base + 43 + if (wide) 12 else 8
      return readBits(data, sizeFieldPosition, if (wide) 20 else 16) + 1
    }
  }

  private var burstBytes = 0

  private var burstBacking = Array(2) { ByteArray(0) }
  private var burstBuffers = Array(2) { ByteBuffer.wrap(burstBacking[it]) }
  private var burstIndex = 0

  private val dirtyEnd = intArrayOf(0, 0)

  private var payloadScratch = ByteArray(0)

  private var hdStripRemaining = 0

  var strippedToCore = false
    private set

  override var unsupportedStream = false
    private set

  override fun reset() {
    // Leaving the flag latched across streams would silence every later stream.
    hdStripRemaining = 0
    strippedToCore = false
    unsupportedStream = false
  }

  override fun accessUnitLength(data: ByteArray, offset: Int, limit: Int): Int {
    if (offset + 4 > limit) return 0
    when (readSyncWord(data, offset)) {
      SYNC_CORE -> Unit
      SYNC_EXSS -> {
        // A stray HD frame without its core, seen at stream starts; consumed and dropped, as FFmpeg does.
        val size = extensionSubstreamSize(data, offset, limit)
        return if (size < 4 || offset + size > limit) 0 else size
      }
      SYNC_CORE_LE, SYNC_CORE_14B_BE, SYNC_CORE_14B_LE -> {
        unsupportedStream = true
        return 0
      }
      else -> return 0
    }

    if (offset + MIN_CORE_HEADER_LENGTH > limit) return 0
    val coreSize = coreFrameSize(data, offset)
    var end = offset + coreSize
    if (coreSize < MIN_CORE_HEADER_LENGTH || end > limit) return 0
    while (end + 4 <= limit && readSyncWord(data, end) == SYNC_EXSS) {
      val size = extensionSubstreamSize(data, end, limit)
      if (size < 4 || end + size > limit) return 0
      end += size
    }
    return end - offset
  }

  override fun packAccessUnit(data: ByteArray, offset: Int, length: Int): ByteBuffer? {
    if (length < MIN_CORE_HEADER_LENGTH) return null
    when (readSyncWord(data, offset)) {
      SYNC_CORE -> Unit
      SYNC_EXSS -> return null
      else -> return null
    }

    val blocks = coreBlocks(data, offset)
    val coreSize = coreFrameSize(data, offset)
    val sampleRate = coreSampleRate(data, offset)
    if (sampleRate == 0) {
      unsupportedStream = true
      return null
    }

    val coreSamples = blocks shl 5
    val periodProduct = CARRIER_IEC958_RATE.toLong() * coreSamples
    val period = periodProduct / sampleRate
    val newSubtype = if (periodProduct % sampleRate != 0L) -1 else subtypeForPeriod(period)
    if (newSubtype < 0) {
      // 44.1kHz-family cores map to no IEC 61937-11 period at this rate; FFmpeg refuses them too.
      unsupportedStream = true
      return null
    }
    setBurstGeometry((period * 4).toInt())

    // FFmpeg's overflow answer: strip to core for ~60s so the receiver doesn't flap between core and MA.
    if (START_CODE.size + 2 + length > burstBytes - BURST_HEADER_SIZE) {
      hdStripRemaining = sampleRate * HD_STRIP_SECONDS / coreSamples
    }
    var payloadSize = length
    if (hdStripRemaining > 0 && coreSize <= length) {
      payloadSize = coreSize
      hdStripRemaining--
      strippedToCore = true
    }
    val payloadBytes = START_CODE.size + 2 + payloadSize
    if (payloadBytes > burstBytes - BURST_HEADER_SIZE) {
      unsupportedStream = true
      return null
    }

    START_CODE.copyInto(payloadScratch, 0)
    payloadScratch[START_CODE.size] = (payloadSize ushr 8).toByte()
    payloadScratch[START_CODE.size + 1] = (payloadSize and 0xFF).toByte()
    data.copyInto(payloadScratch, START_CODE.size + 2, offset, offset + payloadSize)
    // Lone final byte: its swap partner must be zero, not stale scratch.
    if (payloadBytes and 1 == 1) payloadScratch[payloadBytes] = 0

    burstIndex = burstIndex xor 1
    val backing = burstBacking[burstIndex]
    putLittleEndianShort(backing, 0, SYNCWORD1)
    putLittleEndianShort(backing, 2, SYNCWORD2)
    putLittleEndianShort(backing, 4, IEC61937_DTSHD or (newSubtype shl 8))
    // (Pd & 0xF) == 0x8 alignment some receivers require; FFmpeg and Kodi apply it too.
    putLittleEndianShort(backing, 6, ((payloadBytes + 0x17) and 0x0F.inv()) - BURST_HEADER_SIZE)

    var source = 0
    var destination = BURST_HEADER_SIZE
    val swappedPayload = payloadBytes + (payloadBytes and 1)
    while (source < swappedPayload) {
      backing[destination] = payloadScratch[source + 1]
      backing[destination + 1] = payloadScratch[source]
      source += 2
      destination += 2
    }
    if (destination < dirtyEnd[burstIndex]) {
      java.util.Arrays.fill(backing, destination, dirtyEnd[burstIndex], 0)
    }
    dirtyEnd[burstIndex] = destination

    val burst = burstBuffers[burstIndex]
    burst.limit(burstBytes)
    burst.position(0)
    return burst
  }

  private fun setBurstGeometry(newBurstBytes: Int) {
    if (newBurstBytes == burstBytes) return
    burstBytes = newBurstBytes
    burstBacking = Array(2) { ByteArray(newBurstBytes) }
    burstBuffers = Array(2) { ByteBuffer.wrap(burstBacking[it]).order(java.nio.ByteOrder.LITTLE_ENDIAN) }
    dirtyEnd[0] = 0
    dirtyEnd[1] = 0
    payloadScratch = ByteArray(newBurstBytes)
  }

  private fun putLittleEndianShort(target: ByteArray, offset: Int, value: Int) {
    target[offset] = (value and 0xFF).toByte()
    target[offset + 1] = ((value shr 8) and 0xFF).toByte()
  }
}
