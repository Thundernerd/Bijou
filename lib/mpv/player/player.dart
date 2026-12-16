import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../support/audio_channel_limit.dart';
import '../models.dart';
import 'audio_rendering_mode.dart';
import 'platform/player_android.dart';
import 'platform/player_android_mpv.dart';
import 'platform/player_apple_mpv.dart';
import 'player_native.dart';
import 'player_state.dart';
import 'player_streams.dart';
import 'platform/player_linux.dart';
import 'platform/player_tizen.dart';
import 'platform/player_webos.dart';
import 'platform/player_windows.dart';
import '../../core/platform/tizen_tv.dart';
import '../../core/platform/webos.dart';
import 'vyse_extras.dart' show SubPicture;
import 'video_decoder_hold.dart';

export 'player_base.dart';
export 'vyse_extras.dart' show SubPicture;
export 'video_decoder_hold.dart';

abstract class Player {
  PlayerState get state;

  PlayerStreams get streams;

  /// Updated on every native tick; [PlayerState.position] only refreshes at ~4Hz.
  Duration get currentPosition;

  /// A gapless advance retargets [state] at the new source immediately, so finalising the outgoing item reads here.
  Duration? get outgoingSourcePosition => null;

  /// Positions this player reports or accepts are timeline time; raw backend reads (mpv `time-pos`) are source time,
  /// this much earlier.
  Duration get timelineOffset;

  /// A non-1.0 [setRate] tears passthrough down, so transient rate adjusters must check this first.
  bool get audioPassthroughActive;

  String get playerType;

  /// [media]'s start is timeline time. [timelineOffset] lays a stacked multi-file item's source on one timeline.
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> playOrPause();

  Future<void> stop();

  Future<void> seek(Duration position);

  /// Gapless-audio primitive: the backend auto-advances into [media] and emits [PlayerStreams.trackTransition]
  /// instead of `completed`. No-op on video backends.
  Future<void> setNext(Media? media);

  Future<void> selectAudioTrack(AudioTrack track);

  Future<void> selectSubtitleTrack(SubtitleTrack track);

  /// mpv backends only.
  Future<void> selectSecondarySubtitleTrack(SubtitleTrack track);

  bool get supportsSecondarySubtitles;

  /// If true, `container-fps` appears only a few frames after playback starts; retry the read.
  bool get detectsFpsAfterRender;

  /// True for mpv on Android, where MediaCodec can stall against the reconfigured surface.
  bool get needsDecoderRefreshAfterDisplaySwitch;

  bool get providesNativeStats;

  /// 0 muted, 100 unchanged, above 100 a boost up to [maxVolume].
  Future<void> setVolume(double volume);

  /// 130 on mpv (its `volume-max`), 100 on engines that can't boost (Media3, LG, Samsung).
  double get maxVolume;

  Future<void> setRate(double rate);

  Future<void> setAudioDevice(AudioDevice device);

  Future<void> setProperty(String name, String value);

  Future<String?> getProperty(String name);

  Future<void> setLogLevel(String level);

  Future<void> command(List<String> args);

  /// Apple TV only: resolves once the HDMI mode switch mpv's stream triggered has settled; immediate elsewhere.
  Future<void> awaitDisplayModeSwitch({int extraDelayMs = 0});

  /// Android mpv: holds the decoder until the display is ready, since one created before an HDMI mode switch can stay
  /// bound to the old mode (#2998). Call right before [open]; null where unsupported.
  VideoDecoderHold? holdVideoDecoderAtPreload();

  Future<void> configureSubtitleFonts();

  /// Loudness normalization takes precedence: passthrough stays off while it is on.
  Future<void> setAudioPassthrough(bool enabled);

  Future<AudioRenderingMode?> getAudioRenderingMode();

  /// A filter can't process a bitstream, so passthrough is off while this is on.
  Future<void> setAudioNormalization(bool enabled);

  /// Stereo decodes every track (no passthrough). ExoPlayer has only the stereo fold and plays surround51 as original.
  Future<void> setAudioChannelLimit(AudioChannelLimit limit, {required int centerBoostDb, required bool normalize});

  /// macOS only. [restoreOnWindowVisible] restores the layer when AppKit reports the window visible, not on resume.
  Future<bool> setVisible(bool visible, {bool restoreOnWindowVisible = false});

  Future<void> updateFrame();

  /// A query because on Linux it varies with the monitor and compositor.
  Future<bool> isHdrOutputSupported();

  /// Returns true if a display mode switch started and the platform will resume playback once it settles; otherwise
  /// the caller starts playback itself.
  Future<bool> setVideoFrameRate(
    double fps,
    int durationMs, {
    int extraDelayMs = 0,
    int videoWidth = 0,
    int videoHeight = 0,
    bool matchResolution = false,
  });

  Future<void> clearVideoFrameRate();

  /// ExoPlayer renders subtitles natively, so styling must be pushed after [open]; no-op on mpv.
  Future<void> setSubtitleStyle({
    required double fontSize,
    required String textColor,
    required double borderSize,
    required String borderColor,
    required String bgColor,
    required int bgOpacity,
    int subtitlePosition = 100,
    bool bold = false,
    bool italic = false,
    bool anchorToScreen = false,
  });

  /// 0=FIT, 1=ZOOM/cover, 2=FILL/stretch; no-op on mpv, which uses `panscan`/`video-aspect-override`.
  Future<void> setBoxFitMode(int mode);

  Future<void> setAllowMpvFallback(bool allow);

  /// On Apple, mpv's `video-zoom` would force vo_avfoundation's Core Image path and break HDR/Dolby Vision, so the
  /// container is scaled instead.
  Future<void> setVideoZoom(double scale);

  Future<Map<String, dynamic>> getStats();

  /// Unlike [playerType], reflects runtime fallbacks (e.g. 'mpv' after ExoPlayer hit an unsupported format).
  Future<String> runtimePlayerType();

  Future<bool> requestAudioFocus();

  Future<void> abandonAudioFocus();

  bool get disposed;

  String get currentSubText;
  Stream<String> get subText;
  SubPicture? get currentSubPicture;
  Stream<SubPicture?> get subPicture;
  (int, int) get currentVideoSize;
  Stream<(int, int)> get videoSize;
  Stream<(double, double)> get secondaryLines;

  /// mpv's own properties and commands only mean something while this is true.
  bool get mpvCore;

  /// Android Media3 only, after handing over to mpv: 'audio', 'video', 'stream', 'format', 'stuck' or 'error'.
  ({String kind, String reason})? get handOver;

  Map<String, Object?>? get handOverFacts;

  /// True when this backend took it (Android Media3 and its fallback, which have no `sub-add`).
  Future<bool> addSubtitleFile(String uri, {String? title, String? language});

  /// [preserveDisplayMode] keeps the display-mode hint while a replacement video route opens.
  Future<void> dispose({bool preserveDisplayMode = false});

  /// [hardwareDecoding] picks the Android mpv backend's initial video output (#2010).
  factory Player({bool? useExoPlayer, bool hardwareDecoding = true}) {
    // Tests run on a PC; this gives them ExoPlayer's Dart side.
    if (useExoPlayer == true && debugExoOnAnyPlatform) return PlayerAndroid();
    // LG runs Linux, so this comes first.
    if (WebOS.isTv) return PlayerWebos();
    // Tizen also says it is Linux.
    if (TizenTv.isTv) return PlayerTizen();
    if (Platform.isAndroid) {
      final useExo = useExoPlayer ?? false;
      if (useExo) {
        return PlayerAndroid();
      }
      return PlayerAndroidMpv(hardwareDecoding: hardwareDecoding);
    }
    if (Platform.isMacOS || Platform.isIOS) {
      return PlayerAppleMpv();
    }
    if (Platform.isWindows) {
      return PlayerWindows();
    }
    if (Platform.isLinux) {
      return PlayerLinux();
    }
    throw UnsupportedError('Player is not supported on this platform');
  }

  @visibleForTesting
  static bool debugExoOnAnyPlatform = false;

  /// Its own native core and channels so it never contends with the video pipeline; it decodes sound to a file
  /// (`ao=pcm`) for subtitle sync by ear.
  factory Player.audio() {
    // LG and Samsung have nothing that decodes sound to a file: this player hears nothing.
    if (WebOS.isTv) return PlayerWebos.audio();
    if (TizenTv.isTv) return PlayerTizen.audio();
    if (Platform.isAndroid || Platform.isMacOS || Platform.isIOS || Platform.isWindows || Platform.isLinux) {
      return PlayerNative.audio();
    }
    throw UnsupportedError('Player is not supported on this platform');
  }
}
