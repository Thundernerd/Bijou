package com.vyse.player.exoplayer

import android.media.AudioDeviceInfo
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.AuxEffectInfo
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.util.Clock
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.analytics.PlayerId
import androidx.media3.exoplayer.audio.AudioSink
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicInteger

/**
 * Routes TrueHD (#1804) and DTS-HD MA (#1988) through an IEC 61937 carrier: Android won't bitstream
 * them raw on the measured TV routes. The carrier is a bit-exact byte stream shaped like PCM, so it
 * gets its own delegate with an empty [AudioProcessorChain]; any sample mutation turns it into
 * full-scale noise. [carrierSink] must be built with no processors and `ENCODING_IEC61937` output.
 */
@OptIn(UnstableApi::class)
internal class IecCarrierSink(
  private val defaultSink: AudioSink,
  private val carrierSink: AudioSink,
  /** Per format: a route carrying the tuple does not necessarily advertise every codec riding it. */
  private val carrierRouteAvailable: (Format) -> Boolean,
  private val directOutputBlocked: (Format) -> Boolean,
  private val log: ((String, String, String) -> Unit)? = null
) : AudioSink {

  private val matPacker = TrueHdMatPacker()
  private val dtsHdPacker = DtsHdIecPacker()

  private var activePacker: IecCarrierPacker = matPacker

  private var active: AudioSink = defaultSink
  private var carrierActive = false
  private var loggedCoreStrip = false

  /** A refused burst must be placed before any further input is consumed. */
  private var pendingBurst: ByteBuffer? = null
  private var pendingBurstTimeUs: Long = 0

  /**
   * Timestamps derive from the carrier-frame cadence, not the closing unit's PTS (which the sink reports
   * as a discontinuity on nearly every burst). Frames, not bursts: a DTS-HD burst is 10666.67us.
   */
  private var carrierAnchorUs: Long = C.TIME_UNSET
  private var carrierFramesSinceAnchor: Long = 0

  private var playbackParameters: PlaybackParameters = PlaybackParameters.DEFAULT
  private var sinkListener: AudioSink.Listener? = null

  /**
   * Deliberately outlives [flush] and [reset]: media3 resets the outgoing renderer mid-handover, and
   * both audio renderers share this sink. Only [beginMediaItem] clears it. A generation, not a flag,
   * so a late buffer from the outgoing stream can't poison its successor across threads.
   */
  private val mediaGeneration = AtomicInteger(0)

  private var configuredGeneration = 0

  @Volatile
  private var mismatchGeneration = -1

  /** Speed changes are excluded: a bitstream cannot be resampled. Rate family comes from the format, since the packer learns it too late. */
  private fun shouldUseCarrier(format: Format): Boolean {
    if (!isTrueHd(format) && !isDtsHd(format)) return false
    if (mismatchGeneration == mediaGeneration.get()) return false
    if (!isCarrierRateFamily(format.sampleRate)) return false
    if (playbackParameters.speed != 1f) return false
    if (directOutputBlocked(format)) return false
    return carrierRouteAvailable(format)
  }

  private fun isCarrierRateFamily(sampleRate: Int): Boolean = sampleRate == 48_000 || sampleRate == 96_000 || sampleRate == 192_000

  private fun carrierFormat(): Format = Format.Builder()
    .setSampleMimeType(MimeTypes.AUDIO_RAW)
    .setPcmEncoding(C.ENCODING_PCM_16BIT)
    .setChannelCount(IecCarrier.CHANNEL_COUNT)
    .setSampleRate(IecCarrier.SAMPLE_RATE)
    .build()

  /** TrueHD is deliberately binary (carrier or decoded PCM): media3's raw TrueHD path at the stream rate is #1804. */
  private fun isTrueHd(format: Format): Boolean = format.sampleMimeType == MimeTypes.AUDIO_TRUEHD

  /**
   * Binary only while a carrier route exists: on such routes raw `ENCODING_DTS_HD` is the silent #1988 path.
   * DTS Express (`;profile=lbr`) deliberately stays off the carrier.
   */
  private fun isDtsHd(format: Format): Boolean = format.sampleMimeType == MimeTypes.AUDIO_DTS_HD

  override fun supportsFormat(format: Format): Boolean = when {
    shouldUseCarrier(format) -> true
    isTrueHd(format) -> false
    isDtsHd(format) && carrierRouteAvailable(format) -> false
    else -> defaultSink.supportsFormat(format)
  }

  override fun getFormatSupport(format: Format): Int = when {
    shouldUseCarrier(format) -> AudioSink.SINK_FORMAT_SUPPORTED_DIRECTLY
    isTrueHd(format) -> AudioSink.SINK_FORMAT_UNSUPPORTED
    isDtsHd(format) && carrierRouteAvailable(format) -> AudioSink.SINK_FORMAT_UNSUPPORTED
    else -> defaultSink.getFormatSupport(format)
  }

  override fun configure(audioSinkConfig: AudioSink.AudioSinkConfig) {
    val inputFormat = audioSinkConfig.format
    val useCarrier = shouldUseCarrier(inputFormat)
    if (useCarrier != carrierActive) {
      log?.invoke(
        "info",
        "audio",
        if (useCarrier) {
          "${carrierCodecName(inputFormat)} via IEC 61937 carrier at ${IecCarrier.SAMPLE_RATE}Hz/" +
            "${IecCarrier.CHANNEL_COUNT}ch"
        } else {
          "Leaving the IEC 61937 carrier; audio returns to the normal sink"
        }
      )
    }
    carrierActive = useCarrier
    configuredGeneration = mediaGeneration.get()
    activePacker = if (isDtsHd(inputFormat)) dtsHdPacker else matPacker
    active = if (useCarrier) carrierSink else defaultSink
    loggedCoreStrip = false
    discardCarrierState()

    if (useCarrier) {
      val carrierConfig = AudioSink.AudioSinkConfig.Builder(carrierFormat())
        .setPreferredBufferSizeOverride(audioSinkConfig.preferredBufferSizeOverride)
        .setTimeline(audioSinkConfig.timeline)
        .setMediaPeriodId(audioSinkConfig.mediaPeriodId)
        .build()
      carrierSink.configure(carrierConfig)
    } else {
      defaultSink.configure(audioSinkConfig)
    }
  }

  private fun carrierCodecName(format: Format): String = if (isDtsHd(format)) "DTS-HD" else "TrueHD (MAT)"

  override fun handleBuffer(buffer: ByteBuffer, presentationTimeUs: Long, encodedAccessUnitCount: Int): Boolean {
    if (!carrierActive) return defaultSink.handleBuffer(buffer, presentationTimeUs, encodedAccessUnitCount)

    // A refused burst must be placed before consuming more input, or the carrier loses a frame.
    pendingBurst?.let { burst ->
      if (!carrierSink.handleBuffer(burst, pendingBurstTimeUs, 1)) return false
      pendingBurst = null
    }
    if (!buffer.hasRemaining()) return true
    if (carrierAnchorUs == C.TIME_UNSET) carrierAnchorUs = presentationTimeUs

    // media3 re-delivers the same buffer when this returns false, so unpacked units stay in it for the retry.
    val remaining = ByteArray(buffer.remaining())
    buffer.duplicate().get(remaining)

    var offset = 0
    while (offset < remaining.size) {
      val length = activePacker.accessUnitLength(remaining, offset, remaining.size)
      if (activePacker.unsupportedStream) return latchMismatch()
      if (length == 0) {
        // Resynchronising mid-carrier would splice a frame.
        buffer.position(buffer.limit())
        return true
      }
      val burst = activePacker.packAccessUnit(remaining, offset, length)
      if (activePacker.unsupportedStream) return latchMismatch()
      offset += length
      buffer.position(buffer.position() + length)
      if (burst == null) continue
      if (activePacker === dtsHdPacker && dtsHdPacker.strippedToCore && !loggedCoreStrip) {
        loggedCoreStrip = true
        log?.invoke(
          "warn",
          "audio",
          "DTS-HD MA bitrate exceeds the IEC 61937 carrier; sending the DTS core substream for ~60s"
        )
      }

      val burstTimeUs = carrierAnchorUs + carrierFramesSinceAnchor * 1_000_000L / IecCarrier.SAMPLE_RATE
      carrierFramesSinceAnchor += burst.remaining().toLong() / IecCarrier.BYTES_PER_FRAME
      if (!carrierSink.handleBuffer(burst, burstTimeUs, 1)) {
        pendingBurst = burst
        pendingBurstTimeUs = burstTimeUs
        return false
      }
    }
    return true
  }

  /** Leaves the unit in the buffer and asks for reselection so the decoder receives it, rather than turning it into silence. */
  private fun latchMismatch(): Boolean {
    if (mismatchGeneration != configuredGeneration) {
      mismatchGeneration = configuredGeneration
      log?.invoke(
        "warn",
        "audio",
        if (activePacker === dtsHdPacker) {
          "DTS-HD bitstream cannot ride the 192kHz carrier (44.1kHz-family core or non-standard framing); " +
            "leaving the carrier so it decodes"
        } else {
          "TrueHD bitstream announced a 44.1kHz-family rate its container did not; " +
            "leaving the carrier so it decodes"
        }
      )
      sinkListener?.onAudioCapabilitiesChanged()
    }
    return false
  }

  override fun getCurrentPositionUs(sourceEnded: Boolean): Long = active.getCurrentPositionUs(sourceEnded)

  override fun playToEndOfStream() {
    active.playToEndOfStream()
  }

  override fun isEnded(): Boolean = active.isEnded()

  override fun hasPendingData(): Boolean = pendingBurst != null || active.hasPendingData()

  override fun handleDiscontinuity() {
    discardCarrierState()
    active.handleDiscontinuity()
  }

  override fun play() = active.play()

  override fun pause() = active.pause()

  override fun flush() {
    discardCarrierState()
    active.flush()
  }

  override fun getAudioTrackBufferSizeUs(): Long = active.getAudioTrackBufferSizeUs()

  private fun discardCarrierState() {
    matPacker.reset()
    dtsHdPacker.reset()
    pendingBurst = null
    carrierAnchorUs = C.TIME_UNSET
    carrierFramesSinceAnchor = 0
  }

  override fun setListener(listener: AudioSink.Listener) {
    sinkListener = listener
    defaultSink.setListener(listener)
    carrierSink.setListener(listener)
  }

  override fun setPlayerId(playerId: PlayerId?) {
    defaultSink.setPlayerId(playerId)
    carrierSink.setPlayerId(playerId)
  }

  override fun setClock(clock: Clock) {
    defaultSink.setClock(clock)
    carrierSink.setClock(clock)
  }

  override fun setPlaybackParameters(playbackParameters: PlaybackParameters) {
    val wasUnitSpeed = this.playbackParameters.speed == 1f
    val isUnitSpeed = playbackParameters.speed == 1f
    this.playbackParameters = playbackParameters
    defaultSink.setPlaybackParameters(playbackParameters)
    carrierSink.setPlaybackParameters(
      if (isUnitSpeed) playbackParameters else PlaybackParameters.DEFAULT
    )

    // The renderer only re-asks on capability invalidation, and DefaultTrackSelector skips it when
    // rebuilt parameters compare equal; this route-change path reaches onRendererCapabilitiesChanged.
    if (wasUnitSpeed != isUnitSpeed && (carrierActive || isUnitSpeed)) {
      log?.invoke(
        "info",
        "audio",
        "Playback speed ${if (isUnitSpeed) "returned to" else "left"} 1.0x; re-evaluating the bitstream carrier"
      )
      sinkListener?.onAudioCapabilitiesChanged()
    }
  }

  val isCarrierActive: Boolean
    get() = carrierActive

  /** Reporting the delegate's pinned 1x would make the player adopt it and undo the user's speed change. */
  override fun getPlaybackParameters(): PlaybackParameters = if (carrierActive) playbackParameters else active.getPlaybackParameters()

  override fun setSkipSilenceEnabled(skipSilenceEnabled: Boolean) {
    // Dropping "silent" carrier bytes would break the frame cadence.
    defaultSink.setSkipSilenceEnabled(skipSilenceEnabled)
  }

  override fun getSkipSilenceEnabled(): Boolean = defaultSink.getSkipSilenceEnabled()

  override fun setAudioAttributes(audioAttributes: AudioAttributes) {
    defaultSink.setAudioAttributes(audioAttributes)
    carrierSink.setAudioAttributes(audioAttributes)
  }

  override fun getAudioAttributes(): AudioAttributes? = active.audioAttributes

  override fun setAudioSessionId(audioSessionId: Int) {
    defaultSink.setAudioSessionId(audioSessionId)
    carrierSink.setAudioSessionId(audioSessionId)
  }

  override fun setAuxEffectInfo(auxEffectInfo: AuxEffectInfo) {
    defaultSink.setAuxEffectInfo(auxEffectInfo)
    carrierSink.setAuxEffectInfo(auxEffectInfo)
  }

  override fun setPreferredDevice(audioDeviceInfo: AudioDeviceInfo?) {
    defaultSink.setPreferredDevice(audioDeviceInfo)
    carrierSink.setPreferredDevice(audioDeviceInfo)
  }

  override fun setOutputStreamOffsetUs(outputStreamOffsetUs: Long) {
    defaultSink.setOutputStreamOffsetUs(outputStreamOffsetUs)
    carrierSink.setOutputStreamOffsetUs(outputStreamOffsetUs)
  }

  override fun setVolume(volume: Float) {
    defaultSink.setVolume(volume)
    carrierSink.setVolume(volume)
  }

  override fun enableTunnelingV21() {
    defaultSink.enableTunnelingV21()
  }

  override fun disableTunneling() {
    defaultSink.disableTunneling()
  }

  override fun reset() {
    discardCarrierState()
    defaultSink.reset()
    carrierSink.reset()
  }

  fun beginMediaItem() {
    mediaGeneration.incrementAndGet()
  }

  override fun release() {
    mediaGeneration.incrementAndGet()
    discardCarrierState()
    defaultSink.release()
    carrierSink.release()
  }
}
