package com.vyse.player.exoplayer

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.util.Log
import androidx.media3.common.Format
import com.edde746.mpv.MediaCodecQuery

internal object CodecSupport {
  private const val TAG = "ExoPlayerCore"

  // Codec capability caches — codec support doesn't change at runtime
  private val hwAudioDecoderCache = HashMap<String, Boolean>()
  private val tunneledPlaybackCache = HashMap<String, Boolean>()

  fun hasHardwareAudioDecoder(mimeType: String): Boolean {
    hwAudioDecoderCache[mimeType]?.let { return it }
    val result = try {
      val decoder = MediaCodecQuery.findHardwareDecoder(mimeType)
      if (decoder == null) {
        Log.d(TAG, "No hardware audio decoder for $mimeType — app decoder may handle it")
        false
      } else {
        Log.d(TAG, "Found hardware audio decoder for $mimeType: ${decoder.name}")
        true
      }
    } catch (e: Exception) {
      Log.w(TAG, "Failed to query audio decoders for $mimeType: ${e.message}")
      false
    }
    hwAudioDecoderCache[mimeType] = result
    return result
  }

  fun videoCodecSupportsTunneledPlayback(mimeType: String): Boolean {
    tunneledPlaybackCache[mimeType]?.let { return it }
    val result = try {
      val decoder = MediaCodecQuery.findHardwareDecoder(mimeType) { info, type ->
        info.getCapabilitiesForType(type).isFeatureSupported(
          MediaCodecInfo.CodecCapabilities.FEATURE_TunneledPlayback
        )
      }
      if (decoder != null) {
        Log.d(TAG, "Hardware video decoder ${decoder.name} supports tunneled playback for $mimeType")
        true
      } else {
        Log.d(TAG, "No hardware video decoder supports tunneled playback for $mimeType")
        false
      }
    } catch (e: Exception) {
      Log.w(TAG, "Failed to query video decoders for tunneling support ($mimeType): ${e.message}")
      false
    }
    tunneledPlaybackCache[mimeType] = result
    return result
  }

  fun videoDecoderName(videoFormat: Format?): String? {
    if (videoFormat == null) return null
    val mimeType = videoFormat.sampleMimeType ?: return null

    return try {
      MediaCodecQuery.findHardwareDecoder(mimeType, MediaCodecList.ALL_CODECS)?.name ?: "Software"
    } catch (e: Exception) {
      null
    }
  }
}
