package com.vyse.player.exoplayer

import androidx.media3.extractor.ExtractorOutput
import androidx.media3.extractor.SeekMap
import androidx.media3.extractor.TrackOutput
import androidx.media3.extractor.mkv.MatroskaExtractor

private const val CODEC_ID_ACM = "A_MS/ACM"

/** MatroskaExtractor.init is final and extractorOutput private, so outputs are swapped in via reflection. */
internal val matroskaExtractorOutputField by lazy {
  MatroskaExtractor::class.java.getDeclaredField("extractorOutput").apply {
    isAccessible = true
  }
}

/** WAVE_FORMAT_MPEG_LOAS. */
private const val WAVE_FORMAT_MPEG_LOAS = 0x1602

/** ffmpeg muxes aac_latm as A_MS/ACM (Matroska has no native ID); wFormatTag is CodecPrivate's first 2 bytes (LE). */
fun isLoasAcmTrack(codecId: String?, codecPrivate: ByteArray?): Boolean = codecId == CODEC_ID_ACM &&
  codecPrivate != null &&
  codecPrivate.size >= 2 &&
  ((codecPrivate[0].toInt() and 0xFF) or ((codecPrivate[1].toInt() and 0xFF) shl 8)) == WAVE_FORMAT_MPEG_LOAS

/** Call [markNextTrackLatm] before the parent extractor creates the track (before super.endMasterElement(ID_TRACK_ENTRY)). */
class LatmExtractorOutputWrapper(
  private val delegate: ExtractorOutput
) : ExtractorOutput {

  private var nextTrackIsLatm = false
  private val latmOutputs = mutableListOf<LatmTrackOutput>()

  fun markNextTrackLatm() {
    nextTrackIsLatm = true
  }

  fun resetTracks() {
    latmOutputs.forEach { it.reset() }
  }

  override fun track(id: Int, type: Int): TrackOutput {
    val original = delegate.track(id, type)
    if (!nextTrackIsLatm) return original
    nextTrackIsLatm = false
    return LatmTrackOutput(original, id).also { latmOutputs.add(it) }
  }

  override fun endTracks() = delegate.endTracks()
  override fun seekMap(seekMap: SeekMap) = delegate.seekMap(seekMap)
}
