import 'package:collection/collection.dart';
import 'package:flutter/services.dart';

import '../../../data/app_settings.dart';
import '../../../data/net.dart' show EncryptedDns;
import '../../support/audio_channel_limit.dart';
import '../../support/player_settings.dart';
import '../../models.dart';
import '../player_base.dart';

class PlayerAndroid extends PlayerBase {
  static const _methodChannel = MethodChannel('vyse/exo_player');
  static const _eventChannel = EventChannel('vyse/exo_player/events');

  String _bufferTier = 'auto';
  bool _tunnelingEnabled = false;
  String _dvConversionMode = 'auto';
  bool _audioNormalizationEnabled = false;
  bool _audioPassthroughEnabled = false;
  bool _downmixEnabled = false;
  int _downmixCenterBoostDb = 0;
  bool _downmixNormalize = true;

  /// Rides on `open` because the native side must know it before settling tunneling for the item.
  double? _contentFrameRate;

  bool _lowerQuality = false;

  /// Sticky for the instance lifetime, mirroring the native flag.
  bool _usingMpvFallback = false;

  bool get usingMpvFallback => _usingMpvFallback;

  @override
  bool get mpvCore => _usingMpvFallback;

  ({String kind, String reason})? _handOver;

  @override
  ({String kind, String reason})? get handOver => _usingMpvFallback ? _handOver : null;

  Map<String, Object?>? _handOverFacts;

  @override
  Map<String, Object?>? get handOverFacts => _usingMpvFallback ? _handOverFacts : null;

  /// Media3 only takes subtitle files when it prepares, so it re-prepares at the same spot; with nothing open the
  /// file goes in with [open].
  @override
  Future<bool> addSubtitleFile(String uri, {String? title, String? language}) async {
    if (disposed) return false;
    if (!initialized) return true;
    await invoke('addSubtitleTrack', {'uri': uri, 'title': title, 'language': language, 'select': true});
    return true;
  }

  /// Sticky across media opens, like mpv's global `sub-visibility`.
  bool _subtitlesHidden = false;

  String? _hiddenSubtitleTrackId;

  @override
  MethodChannel get methodChannel => _methodChannel;

  @override
  EventChannel get eventChannel => _eventChannel;

  @override
  String get logPrefix => 'ExoPlayer';

  @override
  String get playerType => 'exoplayer';

  // ExoPlayerPlugin no-ops a dispose whose instanceId is not the core's
  // creator, so a timed-out ownership wait may still force-dispose.
  @override
  bool get nativeDisposeIsStaleGuarded => true;

  @override
  bool get supportsSecondarySubtitles => false;

  // The fallback runs mpv over MediaCodec: same display-switch decoder constraint as PlayerNative on Android.
  @override
  bool get needsDecoderRefreshAfterDisplaySwitch => _usingMpvFallback;

  @override
  bool get detectsFpsAfterRender => true;

  @override
  bool get providesNativeStats => true;

  @override
  bool get audioPassthroughActive => _audioPassthroughEnabled;

  @override
  void handlePlayerEvent(String name, Map? data) {
    if (name == 'backend-switched') {
      // Exo switched to mpv: clear stale ExoPlayer tracks so track selection waits for mpv's track-list.
      final wasUsingMpvFallback = _usingMpvFallback;
      _usingMpvFallback = true;
      final kind = data?['kind'], reason = data?['reason'];
      _handOver = (kind: kind is String && kind.isNotEmpty ? kind : 'error', reason: reason is String ? reason : '');
      final stats = data?['stats'];
      _handOverFacts = {
        'detail': data?['detail'] is String ? data!['detail'] : '',
        'afterMs': data?['afterMs'] is num ? (data!['afterMs'] as num).toInt() : null,
        'stats': stats is Map ? stats.cast<String, Object?>() : const <String, Object?>{},
      };
      if (!wasUsingMpvFallback) {
        clearTracks();
      }
      backendSwitchedController.add(null);
      return;
    }

    super.handlePlayerEvent(name, data);
  }

  // Memoized so concurrent callers share one `invoke('initialize')`.
  Future<void>? _initFuture;
  double _requestedRate = 1.0;

  Future<void> _ensureInitialized() async {
    if (initialized) return;
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    try {
      final result = await invoke<bool>('initialize', {
        'instanceId': nativeInstanceId,
        'bufferTier': _bufferTier,
        'tunnelingEnabled': _tunnelingEnabled,
        'dvConversionMode': _dvConversionMode,
        'audioPassthroughEnabled': _audioPassthroughEnabled,
        // Cheap 32-bit TV boxes run the hardware video path a frame behind the GL subtitle overlay.
        'assVideoLatencyFrames': PlayerSettings.lowEndHardware ? 1 : 0,
        'subtitleRenderScale': PlayerSettings.subtitleRenderResolution.androidRenderScale,
      });
      if (disposed) throw StateError('Player was disposed during initialization');
      if (result != true) {
        throw const PlayerInitializationException();
      }
      await invoke('setAllowMpvFallback', {'allow': _allowMpvFallback});
      // Said again at each open, so a change applies from the next video.
      await _sayVideoDecoding();
      await _sayDns();

      // Before flipping `initialized`, so a partial failure isn't treated as ready by the memoized future.
      await observeCoreProperties(trackListFormat: 'string');
      await observeProperty('demuxer-cache-time', 'double');
      if (disposed) throw StateError('Player was disposed during initialization');

      // The plugin replays queued mpv properties on its fallback core; with no hwdec queued it decoded in software
      // (a 4K film ran at a few frames a second on a TV).
      await invoke('setMpvProperty', {'name': 'hwdec', 'value': 'mediacodec,mediacodec-copy'});
      await invoke('setAudioNormalization', {'enabled': _audioNormalizationEnabled});
      await invoke('setAudioDownmix', {
        'enabled': _downmixEnabled,
        'centerBoostDb': _downmixCenterBoostDb,
        'normalize': _downmixNormalize,
      });
      if (_requestedRate != 1.0) {
        await invoke('setRate', {'rate': _requestedRate});
      }
      if (disposed) throw StateError('Player was disposed during initialization');

      initialized = true;
    } catch (e) {
      _initFuture = null;
      if (!disposed) errorController.add(PlayerError(e.toString(), cause: PlayerError.playerInitFailed));
      rethrow;
    }
  }

  // One requested while an init is in flight is replayed afterwards, unless a newer request superseded it.
  Future<void> _applyWhenInitialized(Future<void> Function() apply, bool Function() stillRequested) async {
    final initFuture = _initFuture;
    if (initialized) {
      await apply();
    } else if (initFuture != null) {
      await initFuture;
      if (!disposed && initialized && stillRequested()) {
        await apply();
      }
    }
  }

  @override
  Future<void> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async {
    if (disposed) return;
    await _ensureInitialized();
    await _sayVideoDecoding();
    await _sayDns();
    final startPosition = media.start ?? timelineOffset;
    final previousState = state;
    final previousPosition = currentPosition;
    final previousTimelineDuration = configuredTimelineDuration;
    final previousTimelineOffset = this.timelineOffset;
    final previousExternalSubtitleMetadata = snapshotExternalSubtitleMetadata();
    configureTimeline(duration: timelineDuration, offset: timelineOffset);
    final sourceStart = sourcePositionFor(startPosition);
    final hasStartPosition = media.start != null && sourceStart > Duration.zero;
    clearTracks();
    setExternalSubtitleMetadata(externalSubtitles);
    resetPlaybackProgress(startPosition);
    setSeekable(false);

    try {
      await setVisible(true);

      await invoke('open', {
        'uri': media.uri,
        'headers': media.headers,
        'startPositionMs': sourceStart.inMilliseconds,
        'hasStartPosition': hasStartPosition,
        'autoPlay': play,
        'isLive': isLive,
        if (_contentFrameRate != null) 'contentFrameRate': _contentFrameRate,
        if (_lowerQuality) 'lowerQuality': true,
        if (externalSubtitles != null && externalSubtitles.isNotEmpty)
          'externalSubtitles': externalSubtitles
              .where((s) => s.uri?.isNotEmpty == true)
              .map(
                (s) => {
                  'uri': s.uri,
                  'title': s.title,
                  'language': s.language,
                  'codec': s.codec,
                  'isDefault': s.isDefault,
                  'isForced': s.isForced,
                  'isContainer': s.isContainer,
                },
              )
              .toList(),
      });
    } catch (_) {
      if (!disposed) {
        configureTimeline(duration: previousTimelineDuration, offset: previousTimelineOffset);
        restorePlaybackProgress(previousState, position: previousPosition);
        restoreTracks(previousState);
        restoreExternalSubtitleMetadata(previousExternalSubtitleMetadata);
        setSeekable(previousState.seekable);
      }
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    await invoke('play');
  }

  @override
  Future<void> pause() async {
    await invoke('pause');
  }

  @override
  Future<void> stop() async {
    if (disposed || !initialized) return;
    await invoke('stop');
    setSeekable(false);
    await setVisible(false);
  }

  @override
  Future<void> seek(Duration position) async {
    await runSeek(position, () => invoke('seek', {'positionMs': sourcePositionFor(position).inMilliseconds}));
  }

  @override
  Future<void> selectAudioTrack(AudioTrack track) async {
    await invoke('selectAudioTrack', {'trackId': track.id});
  }

  /// ExoPlayer has no subtitle visibility switch, so hiding is deselection; a selection made while hidden becomes
  /// what un-hiding restores, like mpv's `sub-visibility` across files (#1779).
  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    if (_subtitlesHidden) {
      _hiddenSubtitleTrackId = track.id == SubtitleTrack.off.id ? null : track.id;
      return _selectSubtitleTrackNatively(SubtitleTrack.off);
    }
    return _selectSubtitleTrackNatively(track);
  }

  Future<void> _selectSubtitleTrackNatively(SubtitleTrack track) async {
    await invoke('selectSubtitleTrack', {'trackId': track.id});
  }

  @override
  Future<void> setVolume(double volume) async {
    await invoke('setVolume', {'volume': volume});
    if (!disposed) setVolumeState(volume);
  }

  @override
  Future<void> setRate(double rate) async {
    _requestedRate = rate;
    if (initialized) {
      await invoke('setRate', {'rate': rate});
    }
    // ExoPlayer emits no `speed` property, so this is the only way the rate reaches PlayerState.
    if (!disposed) setRateState(rate);
  }

  @override
  Future<void> setProperty(String name, String value) async {
    if (disposed) return;
    switch (name) {
      case 'pause':
        if (value == 'yes') {
          await pause();
        } else {
          await play();
        }
        break;
      case 'volume':
        await setVolume(double.tryParse(value) ?? 100);
        break;
      case 'speed':
        await setRate(double.tryParse(value) ?? 1.0);
        break;
      // Not an mpv property: a named ExoPlayer read-ahead depth, not a duration, because the byte cap can bind first (#1816).
      case 'exo-buffer-tier':
        _bufferTier = value;
        break;
      case 'tunneled-playback':
        _tunnelingEnabled = value != 'no';
        break;
      case 'vyse-lower-quality':
        _lowerQuality = value == 'yes';
        break;
      case 'content-frame-rate':
        final fps = double.tryParse(value);
        _contentFrameRate = fps != null && fps > 0 ? fps : null;
        break;
      case 'dv-conversion-mode':
        _dvConversionMode = value;
        await _applyWhenInitialized(
          () => invoke('setDvConversionMode', {'mode': value}),
          () => _dvConversionMode == value,
        );
        break;
      case 'sub-visibility':
        if (value == 'no') {
          if (_subtitlesHidden) break;
          _subtitlesHidden = true;
          final current = state.track.subtitle;
          _hiddenSubtitleTrackId = current != null && current.id != SubtitleTrack.off.id ? current.id : null;
          if (_hiddenSubtitleTrackId != null) {
            await _selectSubtitleTrackNatively(SubtitleTrack.off);
          }
        } else {
          if (!_subtitlesHidden) break;
          _subtitlesHidden = false;
          final storedId = _hiddenSubtitleTrackId;
          _hiddenSubtitleTrackId = null;
          final track = storedId == null ? null : state.tracks.subtitle.firstWhereOrNull((t) => t.id == storedId);
          if (track != null) {
            await _selectSubtitleTrackNatively(track);
          }
        }
        break;
      default:
        await invoke('setMpvProperty', {'name': name, 'value': value});
    }
  }

  @override
  Future<void> setAudioNormalization(bool enabled) async {
    if (disposed) return;
    _audioNormalizationEnabled = enabled;
    await _applyWhenInitialized(
      () => invoke('setAudioNormalization', {'enabled': enabled}),
      () => _audioNormalizationEnabled == enabled,
    );
    // Through setMpvProperty so the plugin's pending-property replay applies it if Exo falls back to mpv.
    await super.setAudioNormalization(enabled);
  }

  @override
  Future<void> setAudioChannelLimit(
    AudioChannelLimit limit, {
    required int centerBoostDb,
    required bool normalize,
  }) async {
    if (disposed) return;
    final effective = limit.onExoPlayer;
    final enabled = effective == AudioChannelLimit.stereo;
    _downmixEnabled = enabled;
    _downmixCenterBoostDb = centerBoostDb;
    _downmixNormalize = normalize;
    await _applyWhenInitialized(
      () => invoke('setAudioDownmix', {'enabled': enabled, 'centerBoostDb': centerBoostDb, 'normalize': normalize}),
      () => _downmixEnabled == enabled && _downmixCenterBoostDb == centerBoostDb && _downmixNormalize == normalize,
    );
    // Through setMpvProperty so the plugin's pending-property replay applies it if Exo falls back to mpv mid-session.
    await super.setAudioChannelLimit(effective, centerBoostDb: centerBoostDb, normalize: normalize);
  }

  @override
  Future<void> setAudioPassthrough(bool enabled) async {
    if (disposed) return;
    _audioPassthroughEnabled = enabled;
    await _applyWhenInitialized(
      () => invoke('setAudioPassthrough', {'enabled': enabled}),
      () => _audioPassthroughEnabled == enabled,
    );
    // No 'audio-spdif' write: the plugin derives it from the audio route when the fallback starts. The raw list would
    // force passthrough with no decode fallback and strand TrueHD/DTS-HD on sinks that can't bitstream them (#1703).
  }

  @override
  Future<String?> getProperty(String name) async {
    if (disposed) return null;
    switch (name) {
      case 'pause':
        return state.playing ? 'no' : 'yes';
      case 'volume':
        return state.volume.toString();
      case 'speed':
        return state.rate.toString();
      case 'time-pos':
        return (state.position.inMilliseconds / 1000.0).toString();
      case 'duration':
        return (state.duration.inMilliseconds / 1000.0).toString();
      case 'seekable':
        return state.seekable ? 'yes' : 'no';
      case 'dv-conversion-mode':
        final stats = await getStats();
        final mode = stats['dvConversionDebugMode'];
        return mode?.toString().toLowerCase();
      // Neither core's frame-rate key is observable, so this takes one stats round trip.
      case 'container-fps':
        final stats = await getStats();
        final fps = stats['container-fps'] ?? stats['videoFps'];
        return fps?.toString();
      case 'estimated-vf-fps':
      case 'deinterlace-active':
      case 'ivtc-active':
        final stats = await getStats();
        return stats[name]?.toString();
      case 'width':
      case 'dwidth':
        final stats = await getStats();
        final width = stats['videoWidth'];
        return width?.toString();
      case 'height':
      case 'dheight':
        final stats = await getStats();
        final height = stats['videoHeight'];
        return height?.toString();
      default:
        return null;
    }
  }

  @override
  Future<Map<String, dynamic>> getStats() async {
    if (disposed) return {};
    try {
      final result = await invoke<Map>('getStats');
      return Map<String, dynamic>.from(result ?? {});
    } catch (e) {
      return {};
    }
  }

  @override
  Future<String> runtimePlayerType() async {
    if (disposed) return 'unknown';
    try {
      final result = await invoke<String>('getPlayerType');
      return result ?? 'unknown';
    } catch (e) {
      return 'unknown';
    }
  }

  /// Raw mpv commands are a no-op on ExoPlayer, including in mpv fallback mode.
  @override
  // ignore: no-empty-block - deliberate no-op, mpv commands target the mpv backend
  Future<void> command(List<String> args) async {}

  @override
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
  }) async {
    if (disposed || !initialized) return;
    await invoke('setSubtitleStyle', {
      'fontSize': fontSize,
      'textColor': textColor,
      'borderSize': borderSize,
      'borderColor': borderColor,
      'bgColor': bgColor,
      'bgOpacity': bgOpacity,
      'subtitlePosition': subtitlePosition,
      'bold': bold,
      'italic': italic,
      'anchorToScreen': anchorToScreen,
    });
  }

  /// AspectRatioFrameLayout resize mode: 0=FIT, 1=ZOOM, 2=FILL.
  @override
  Future<void> setBoxFitMode(int mode) async {
    if (disposed || !initialized) return;
    await invoke('setBoxFitMode', {'mode': mode});
  }

  bool _allowMpvFallback = true;

  String? _saidDecoding;

  Future<void> _sayVideoDecoding() async {
    final mode = AppSettings.videoDecoding.value;
    if (mode == _saidDecoding || disposed) return;
    try {
      await invoke('setVideoDecoding', {'mode': mode});
      _saidDecoding = mode;
    } catch (_) {
      // An older plugin without it decodes as before.
    }
  }

  // Static: the plugin is one per app and starts with none.
  static String _saidDns = '';

  Future<void> _sayDns() async {
    final url = EncryptedDns.server?.toString() ?? '';
    if (url == _saidDns || disposed) return;
    try {
      await invoke('setEncryptedDns', {'url': url});
      _saidDns = url;
    } catch (_) {
      // An older plugin without it uses the network's DNS.
    }
  }

  @override
  Future<void> setAllowMpvFallback(bool allow) async {
    _allowMpvFallback = allow;
    if (disposed || !initialized) return;
    await invoke('setAllowMpvFallback', {'allow': allow});
  }

  @override
  Future<void> setVideoZoom(double scale) async {
    if (disposed || !initialized) return;
    await invoke('setVideoZoom', {'scale': scale});
  }

  @override
  Future<bool> setVideoFrameRate(
    double fps,
    int durationMs, {
    int extraDelayMs = 0,
    int videoWidth = 0,
    int videoHeight = 0,
    bool matchResolution = false,
  }) async {
    if (disposed || !initialized) return false;
    final result = await invoke<bool>('setVideoFrameRate', {
      'fps': fps,
      'duration': durationMs,
      'extraDelayMs': extraDelayMs,
      'videoWidth': videoWidth,
      'videoHeight': videoHeight,
      'matchResolution': matchResolution,
    });
    return result ?? false;
  }

  @override
  Future<void> clearVideoFrameRate() async {
    if (disposed || !initialized) return;
    await invoke('clearVideoFrameRate');
  }

  @override
  Future<void> updateFrame() async {
    if (disposed || !initialized) return;
    await invoke('updateFrame');
  }

  @override
  Future<bool> requestAudioFocus() async {
    if (disposed) return false;
    await _ensureInitialized();
    return await invoke<bool>('requestAudioFocus') ?? false;
  }

  @override
  Future<void> abandonAudioFocus() async {
    if (disposed || !initialized) return;
    await invoke('abandonAudioFocus');
  }

  @override
  Future<void> setLogLevel(String level) async {
    if (disposed) return;
    await invoke('setLogLevel', {'level': level});
  }
}
