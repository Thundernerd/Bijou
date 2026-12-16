package com.vyse.player.exoplayer

import android.content.Context
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import androidx.annotation.OptIn
import androidx.annotation.RequiresApi
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.common.util.Util
import androidx.media3.exoplayer.audio.AudioCapabilities

@OptIn(UnstableApi::class)
internal object AudioRouteProbe {
  data class TrueHdDirectOutputDecision(
    val blockDirectOutput: Boolean,
    val decisionSource: String,
    val platformProbe: String,
    val media3Probe: String,
    val routeSummary: String
  )

  fun evaluateTrueHdDirectOutput(context: Context, format: Format?): TrueHdDirectOutputDecision {
    val probeFormat = trueHdProbeFormat(format)
    val audioAttributes = buildMovieAudioAttributes()
    val platformAttributes = audioAttributes.getPlatformAudioAttributes()

    var platformSupported: Boolean? = null
    val platformProbe = try {
      when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> {
          val platformFormat = buildTrueHdAudioFormat(probeFormat)
          val support = AudioManager.getDirectPlaybackSupport(platformFormat, platformAttributes)
          val bitstream = (support and AudioManager.DIRECT_PLAYBACK_BITSTREAM_SUPPORTED) != 0
          platformSupported = bitstream
          "api=${Build.VERSION.SDK_INT}, direct=${describeDirectPlaybackSupport(support)}, bitstream=$bitstream"
        }
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> {
          val platformFormat = buildTrueHdAudioFormat(probeFormat)
          val direct = isDirectPlaybackSupportedApi29(platformFormat, platformAttributes)
          platformSupported = direct
          "api=${Build.VERSION.SDK_INT}, direct=$direct"
        }
        else -> "api=${Build.VERSION.SDK_INT}, direct=unknown"
      }
    } catch (e: Exception) {
      "api=${Build.VERSION.SDK_INT}, direct=error(${e.javaClass.simpleName}: ${e.message})"
    }

    var media3Supported: Boolean? = null
    val media3Probe = try {
      media3Supported = AudioCapabilities
        .getCapabilities(context, audioAttributes, null)
        .isPassthroughPlaybackSupported(probeFormat, audioAttributes)
      "media3Passthrough=$media3Supported"
    } catch (e: Exception) {
      "media3Passthrough=error(${e.javaClass.simpleName}: ${e.message})"
    }

    // Match the Media3 sink selection path first; Android's direct bitstream flag can
    // disagree on TV routes and incorrectly force TrueHD/Atmos to decoded PCM.
    val (blockDirectOutput, decisionSource) = when {
      media3Supported == true -> false to "media3-passthrough"
      media3Supported == false -> true to "media3-passthrough"
      platformSupported == true -> false to "platform-direct"
      platformSupported == false -> true to "platform-direct"
      else -> false to "unknown-allow"
    }

    return TrueHdDirectOutputDecision(
      blockDirectOutput = blockDirectOutput,
      decisionSource = decisionSource,
      platformProbe = platformProbe,
      media3Probe = media3Probe,
      routeSummary = summarizeAudioOutputRoutes(context, audioAttributes)
    )
  }

  fun trueHdProbeFormat(format: Format?): Format = if (format?.sampleMimeType == MimeTypes.AUDIO_TRUEHD) {
    format
  } else {
    Format.Builder()
      .setSampleMimeType(MimeTypes.AUDIO_TRUEHD)
      .setChannelCount(8)
      .setSampleRate(48_000)
      .build()
  }

  fun buildMovieAudioAttributes(): androidx.media3.common.AudioAttributes = androidx.media3.common.AudioAttributes.Builder()
    .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
    .setUsage(C.USAGE_MEDIA)
    .build()

  private fun buildTrueHdAudioFormat(format: Format): AudioFormat {
    val channelCount = if (format.channelCount > 0) format.channelCount else 8
    val channelMask = Util.getAudioTrackChannelConfig(channelCount).takeIf { it != 0 }
      ?: AudioFormat.CHANNEL_OUT_7POINT1_SURROUND
    val sampleRate = if (format.sampleRate > 0) format.sampleRate else 48_000
    return AudioFormat.Builder()
      .setEncoding(AudioFormat.ENCODING_DOLBY_TRUEHD)
      .setChannelMask(channelMask)
      .setSampleRate(sampleRate)
      .build()
  }

  /** Whether the route can bitstream [mimeType] at all (direct or IEC carrier); if not, it decodes regardless of passthrough. */
  fun routeCanBitstreamDts(context: Context, mimeType: String): Boolean {
    if (mimeType == MimeTypes.AUDIO_DTS_HD && supportsDtsHdIecCarrier(context)) return true
    val audioAttributes = buildMovieAudioAttributes()
    return try {
      AudioCapabilities
        .getCapabilities(context, audioAttributes, null)
        .isPassthroughPlaybackSupported(dtsProbeFormat(mimeType), audioAttributes)
    } catch (e: Exception) {
      // Unanswerable probes bias toward FFmpeg decode: a wrong "can" leaves the silent platform decoder reachable.
      false
    }
  }

  fun dtsProbeFormat(mimeType: String): Format = Format.Builder()
    .setSampleMimeType(mimeType)
    .setChannelCount(6)
    .setSampleRate(48_000)
    .build()

  @RequiresApi(Build.VERSION_CODES.Q)
  @Suppress("DEPRECATION")
  private fun isDirectPlaybackSupportedApi29(
    audioFormat: AudioFormat,
    audioAttributes: android.media.AudioAttributes
  ): Boolean = AudioTrack.isDirectPlaybackSupported(audioFormat, audioAttributes)

  private fun describeDirectPlaybackSupport(support: Int): String {
    if (support == AudioManager.DIRECT_PLAYBACK_NOT_SUPPORTED) return "none"
    val parts = mutableListOf<String>()
    if ((support and AudioManager.DIRECT_PLAYBACK_BITSTREAM_SUPPORTED) != 0) parts.add("bitstream")
    if ((support and AudioManager.DIRECT_PLAYBACK_OFFLOAD_SUPPORTED) != 0) parts.add("offload")
    if ((support and AudioManager.DIRECT_PLAYBACK_OFFLOAD_GAPLESS_SUPPORTED) != 0) parts.add("offload-gapless")
    if (parts.isEmpty()) parts.add("0x${support.toString(16)}")
    return parts.joinToString("+")
  }

  private fun summarizeAudioOutputRoutes(context: Context, audioAttributes: androidx.media3.common.AudioAttributes): String = try {
    val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val routedDevices = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      audioManager.getAudioDevicesForAttributes(audioAttributes.getPlatformAudioAttributes())
    } else {
      emptyList()
    }
    val devices = if (routedDevices.isNotEmpty()) {
      routedDevices
    } else {
      audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS).toList()
    }
    val source = if (routedDevices.isNotEmpty()) "routed" else "outputs"
    if (devices.isEmpty()) {
      "$source=none"
    } else {
      val extra = if (devices.size > 3) ";+${devices.size - 3}" else ""
      "$source=${devices.take(3).joinToString(";") { describeAudioDevice(it) }}$extra"
    }
  } catch (e: Exception) {
    "error(${e.javaClass.simpleName}: ${e.message})"
  }

  private fun describeAudioDevice(device: AudioDeviceInfo): String {
    val encodings = device.encodings.takeIf { it.isNotEmpty() }
      ?.joinToString("|") { audioEncodingName(it) }
      ?: "any/unknown"
    val channels = device.channelCounts.takeIf { it.isNotEmpty() }
      ?.joinToString("|")
      ?: "unknown"
    val name = device.productName?.toString()?.take(32) ?: "unknown"
    return "${audioDeviceTypeName(device.type)}($name,enc=$encodings,ch=$channels)"
  }

  private fun audioEncodingName(encoding: Int): String = when (encoding) {
    AudioFormat.ENCODING_PCM_16BIT -> "pcm16"
    AudioFormat.ENCODING_PCM_FLOAT -> "pcm-float"
    AudioFormat.ENCODING_AC3 -> "ac3"
    AudioFormat.ENCODING_E_AC3 -> "eac3"
    AudioFormat.ENCODING_E_AC3_JOC -> "eac3-joc"
    AudioFormat.ENCODING_DTS -> "dts"
    AudioFormat.ENCODING_DTS_HD -> "dts-hd"
    AudioFormat.ENCODING_DOLBY_TRUEHD -> "truehd"
    else -> encoding.toString()
  }

  private fun audioDeviceTypeName(type: Int): String = when (type) {
    AudioDeviceInfo.TYPE_BUILTIN_SPEAKER -> "speaker"
    AudioDeviceInfo.TYPE_HDMI -> "hdmi"
    AudioDeviceInfo.TYPE_HDMI_ARC -> "hdmi-arc"
    AudioDeviceInfo.TYPE_HDMI_EARC -> "hdmi-earc"
    AudioDeviceInfo.TYPE_LINE_DIGITAL -> "line-digital"
    AudioDeviceInfo.TYPE_LINE_ANALOG -> "line-analog"
    AudioDeviceInfo.TYPE_USB_DEVICE -> "usb-device"
    AudioDeviceInfo.TYPE_USB_HEADSET -> "usb-headset"
    AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> "bt-a2dp"
    AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> "bt-sco"
    AudioDeviceInfo.TYPE_UNKNOWN -> "unknown"
    else -> "type-$type"
  }
}
