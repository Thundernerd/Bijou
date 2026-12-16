import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show mapEquals, visibleForTesting;
import 'package:flutter/services.dart';

import '../support/audio_channel_limit.dart';
import '../support/player_settings.dart';
import '../support/app_logger.dart';
import '../models.dart';
import 'audio_rendering_mode.dart';
import 'player_base.dart';
import 'video_decoder_hold.dart';

typedef _AudioStateRequest = ({
  bool passthrough,
  bool normalization,
  AudioChannelLimit channelLimit,
  int downmixCenterBoostDb,
  bool downmixNormalize,
  double rate,
});

typedef _AudioStateGenerations = ({int passthrough, int normalization, int downmix, int rate});

class PlayerNative extends PlayerBase {
  /// [hardwareDecoding] lets the Android core pick its initial video output before mpv initializes (#2010).
  // Named the long way: the webOS build's Dart has no private named parameters.
  PlayerNative({bool hardwareDecoding = true})
    : _hardwareDecoding = hardwareDecoding,
      methodChannel = const MethodChannel('vyse/mpv_player'),
      eventChannel = const EventChannel('vyse/mpv_player/events'),
      audioOnly = false;

  PlayerNative.audio()
    : methodChannel = const MethodChannel('vyse/mpv_audio_listener'),
      eventChannel = const EventChannel('vyse/mpv_audio_listener/events'),
      audioOnly = true,
      _hardwareDecoding = true;

  final bool _hardwareDecoding;

  String _dvConversionMode = 'auto';
  String _dvConversionLog = 'no';

  // The native playlist is always [current, next?]. _armedNextUri keeps the original URI (callers match
  // trackTransition against it); _prefetchHeaders are what a prefetch would send (the playing entry's list).
  bool _hasArmedNext = false;
  String? _armedNextUri;
  int? _armedNextFd;
  Map<String, String> _armedNextHeaders = const {};
  Map<String, String>? _prefetchHeaders;

  /// Host tests aren't Android; forces the content:// -> fdclose:// conversion.
  @visibleForTesting
  static bool debugForceContentFdConversion = false;

  @visibleForTesting
  static bool? debugUseLinuxVideoPlane;

  /// The one place the test override is resolved, so production code and host tests agree.
  static bool get usesLinuxVideoPlane => debugUseLinuxVideoPlane ?? Platform.isLinux;

  @visibleForTesting
  static bool? debugUseAppleAudioOutput;

  /// On Apple, passthrough hands AC3/EAC3 to the system Dolby decoder rather than bitstreaming to a device.
  static bool get usesAppleAudioOutput => debugUseAppleAudioOutput ?? (Platform.isIOS || Platform.isMacOS);

  /// The device heap is immutable per process.
  static int? _cachedHeapSizeMB;

  /// Only positive results are memoized, so a transient channel error can't pin 0 for the process lifetime.
  static Future<int> getHeapSize() async {
    final cached = _cachedHeapSizeMB;
    if (cached != null) return cached;
    try {
      const channel = MethodChannel('vyse/mpv_player');
      final result = await channel.invokeMethod<int>('getHeapSize');
      if (result != null && result > 0) _cachedHeapSizeMB = result;
      return result ?? 0;
    } catch (e) {
      return 0;
    }
  }

  @visibleForTesting
  static void debugResetHeapSizeCache() => _cachedHeapSizeMB = null;

  // So open()'s own file-loaded isn't mistaken for a gapless advance (see _handleAudioFileLoaded).
  bool _expectOpenFileLoad = false;

  final bool audioOnly;

  @override
  final MethodChannel methodChannel;

  @override
  final EventChannel eventChannel;

  @override
  String get logPrefix => audioOnly ? 'MPV-audio' : 'MPV';

  @override
  String get playerType => 'mpv';

  @override
  bool get providesNativeStats => Platform.isAndroid;

  // The Android plugin no-ops a dispose whose instanceId is not the core's creator; others don't read it yet.
  @override
  bool get nativeDisposeIsStaleGuarded => Platform.isAndroid;

  /// Structured maps on desktop and Apple, JSON strings on Android.
  static final String _nodeFormat = Platform.isAndroid ? 'string' : 'node';

  static String _normalizeDvConversionMode(String value) {
    return switch (value.toLowerCase()) {
      'disabled' || 'native' => 'disabled',
      'dv81' || 'p8' || 'p7_to_p8' || 'p7-to-p8' => 'dv81',
      'hevc' || 'hevc_strip' || 'p7_to_hevc' || 'p7-to-hevc' => 'hevc_strip',
      _ => 'auto',
    };
  }

  static String _normalizeBoolProperty(String value) {
    return switch (value.toLowerCase()) {
      '1' || 'true' || 'yes' || 'on' => 'yes',
      _ => 'no',
    };
  }

  static String _fixedLengthQuote(String value) {
    return '%${utf8.encode(value).length}%$value';
  }

  static String _uriTail(String uri) {
    final path = uri.split('?').first;
    return path.length <= 40 ? path : '…${path.substring(path.length - 40)}';
  }

  /// mpv's splitter removes only a backslash directly before the separator, so others pass through unchanged.
  static String _escapePathListEntry(String value, String separator) => value.replaceAll(separator, '\\$separator');

  static String? _externalSubtitlesLoadfileOption(List<SubtitleTrack>? externalSubtitles) {
    final separator = Platform.isWindows ? ';' : ':';
    final escapedUris = externalSubtitles
        ?.map((subtitle) => subtitle.uri)
        .whereType<String>()
        .where((uri) => uri.isNotEmpty)
        .toSet()
        .map((uri) => _escapePathListEntry(uri, separator))
        .toList();
    if (escapedUris == null || escapedUris.isEmpty) return null;

    return 'sub-files=${_fixedLengthQuote(escapedUris.join(separator))}';
  }

  /// File-local so the entry opens with its own headers, not whatever list mpv holds (maybe another server's). All
  /// headers ride one list value since repeated keys replace each other (#2511); commas are escaped as `\,`.
  static String _httpHeaderFieldsLoadfileOption(Map<String, String> headers) {
    if (headers.isEmpty) return 'http-header-fields-clr=';
    final items = headers.entries.map((e) {
      final item = '${e.key}: ${e.value}'.replaceAll(',', r'\,');
      return item.endsWith(r'\') ? '$item ' : item;
    });
    return 'http-header-fields=${_fixedLengthQuote(items.join(','))}';
  }

  static String get _hardwareDecoder => Platform.isAndroid
      ? 'mediacodec,mediacodec-copy'
      : (Platform.isIOS || Platform.isMacOS)
          ? 'videotoolbox'
          : 'auto';

  Future<void>? _initFuture;
  Future<void> _audioStateTail = Future<void>.value();
  String _requestedLogLevel = 'warn';
  Future<void> _logLevelTail = Future<void>.value();
  Future<void>? _disposeFuture;
  bool _disposing = false;

  bool get _nativeCoreUnavailable => disposed || _disposing;

  @override
  Future<T?> invoke<T>(String method, [dynamic args]) {
    if (_nativeCoreUnavailable) return Future<T?>.value();
    return super.invoke<T>(method, args);
  }

  double _requestedRate = 1.0;

  Future<void> _ensureInitialized() async {
    if (initialized) return;
    return _initFuture ??= _doInitialize();
  }

  Future<void> _doInitialize() async {
    try {
      // `instanceId` makes a later dispose that lost the ownership race provably stale; handlers that predate any of
      // these arguments ignore them.
      final result = await invoke<Object>('initialize', {
        if (!audioOnly) 'hardwareDecoding': _hardwareDecoding,
        if (!audioOnly && Platform.isAndroid)
          'subtitleRenderScale': PlayerSettings.subtitleRenderResolution.androidRenderScale,
        if (Platform.isAndroid) 'logLevel': _requestedLogLevel,
        'instanceId': nativeInstanceId,
      });
      if (result != true) {
        throw const PlayerInitializationException();
      }
      if (_nativeCoreUnavailable) throw StateError('Player was disposed during initialization');

      // Before flipping `initialized`, so a partial failure isn't treated as ready by the memoized future.
      if (audioOnly) {
        // Only what an audio caller consumes: every observation costs a channel event per edge.
        await observeProperty('time-pos', 'double');
        await observeProperty('duration', 'double');
        await observeProperty('pause', 'flag');
        await observeProperty('eof-reached', 'flag');
        // Freeze point for the outgoing track's final position; advance detection rides file-loaded instead.
        await observeProperty('playlist-pos', _nodeFormat);
        // A mixable session loses iOS Now Playing controls (#1921). iOS only: elsewhere audio-exclusive means exclusive
        // device access. Direct invoke: setProperty() would deadlock on this _doInitialize's memoized future.
        if (Platform.isIOS) {
          await invoke('setProperty', {'name': 'audio-exclusive', 'value': 'yes'});
        }
      } else {
        await observeCoreProperties(trackListFormat: _nodeFormat);
        await observeProperty('secondary-sid', 'string');
        await observeProperty('demuxer-cache-state', _nodeFormat);
        await observeProperty('audio-device-list', _nodeFormat);
        await observeProperty('audio-device', 'string');
        // Upstream asks for hwdec from its own player screen, which VyseTV doesn't use, so without this every video was
        // software-decoded (a few frames a second on a TV box). Direct invoke, as above.
        if (_hardwareDecoding) {
          await invoke('setProperty', {'name': 'hwdec', 'value': _hardwareDecoder});
        }
        // Said explicitly so no build's default caps the boost at 100. Direct invoke, as above.
        await invoke('setProperty', {'name': 'volume-max', 'value': maxVolume.round().toString()});
      }

      if (_nativeCoreUnavailable) throw StateError('Player was disposed during initialization');
      initialized = true;
    } catch (e) {
      _initFuture = null;
      if (!_nativeCoreUnavailable) {
        errorController.add(PlayerError(e.toString(), cause: PlayerError.playerInitFailed));
      }
      rethrow;
    }
  }

  Future<int?> _openContentFd(String contentUri) async {
    try {
      return await invoke<int>('openContentFd', {'uri': contentUri});
    } catch (e) {
      return null;
    }
  }

  /// Fire-and-forget safe: a failure only leaks one fd.
  Future<void> _closeContentFd(int fd, {bool duringDispose = false}) async {
    try {
      if (duringDispose) {
        await super.invoke('closeContentFd', {'fd': fd});
      } else {
        await invoke('closeContentFd', {'fd': fd});
      }
    } catch (e) {
      appLogger.d('$logPrefix: closeContentFd($fd) failed', error: e);
    }
  }

  /// mpv owns the fdclose:// fd and closes it when it opens the entry. [strict] throws instead of falling back to the
  /// raw URI, since mpv can't open content:// and an armed one would stall at the track boundary.
  Future<(String, int?)> _toPlayableUri(String uri, {bool strict = false}) async {
    final convert = (Platform.isAndroid || debugForceContentFdConversion) && uri.startsWith('content://');
    if (!convert) return (uri, null);
    final fd = await _openContentFd(uri);
    if (fd == null) {
      if (strict) throw StateError('openContentFd failed for ${_uriTail(uri)}');
      return (uri, null);
    }
    return ('fdclose://$fd', fd);
  }

  /// Resolves with the mpv playlist entry id `loadfile` created (carried by that entry's events), or null.
  @override
  Future<int?> open(
    Media media, {
    bool play = true,
    bool isLive = false,
    List<SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
    bool startLivePlaylistFromBeginning = false,
  }) async {
    if (_nativeCoreUnavailable) return null;
    await _ensureInitialized();
    if (_nativeCoreUnavailable) return null;
    // `loadfile replace` clears the native playlist, so settle any armed entry's content-fd claim first.
    await _clearArmedNext(adoptIfRolledIn: false);
    final startPosition = media.start ?? timelineOffset;
    // A rejected load leaves the outgoing file playing, so this teardown is undone in the catch.
    final previousState = state;
    final previousPosition = currentPosition;
    final previousTimelineDuration = configuredTimelineDuration;
    final previousTimelineOffset = this.timelineOffset;
    final previousExternalSubtitleMetadata = snapshotExternalSubtitleMetadata();
    configureTimeline(duration: timelineDuration, offset: timelineOffset);
    clearTracks();
    deferTrackListUntilLoadStarts();
    setExternalSubtitleMetadata(externalSubtitles);
    resetPlaybackProgress(startPosition);
    setSeekable(false);

    final int? playlistEntryId;
    try {
      // Only preparation and the load roll back; once mpv accepts the replacement the outgoing file is gone.
      playlistEntryId = await _loadReplacement(
        media,
        startPosition: sourcePositionFor(startPosition),
        play: play,
        isLive: isLive,
        externalSubtitles: externalSubtitles,
        startLivePlaylistFromBeginning: startLivePlaylistFromBeginning,
      );
    } catch (_) {
      // Nothing loaded: the file still playing keeps its frame, tracks, timeline and playhead, and consumers that
      // bound in this window (Watch Together reads `hasRenderedFrame`) must see it.
      if (!_nativeCoreUnavailable) {
        configureTimeline(duration: previousTimelineDuration, offset: previousTimelineOffset);
        restorePlaybackProgress(previousState, position: previousPosition);
        restoreTracks(previousState);
        restoreExternalSubtitleMetadata(previousExternalSubtitleMetadata);
        setSeekable(previousState.seekable);
        resumeTrackListAdoption();
        _expectOpenFileLoad = false;
      }
      rethrow;
    }

    // mpv's pause survives loadfile; unpausing after it means the paused old file never audibly resumes.
    if (play) {
      await setProperty('pause', 'no');
    }
    return playlistEntryId;
  }

  static bool _relayHls(String uri) {
    final u = Uri.tryParse(uri);
    return u != null && u.scheme == 'http' && u.host == '127.0.0.1' && u.path.contains('/hls/');
  }

  Future<int?> _loadReplacement(
    Media media, {
    required Duration startPosition,
    required bool play,
    required bool isLive,
    required List<SubtitleTrack>? externalSubtitles,
    required bool startLivePlaylistFromBeginning,
  }) async {
    if (!audioOnly) await setVisible(true);

    // `change-list` append, since a plain `http-header-fields` write splits on commas inside values (`Mac17,9`).
    // Pipelined without awaits: the channel and native side keep send order.
    final headerCommands = <Future<void>>[
      command(['change-list', 'http-header-fields', 'clr', '']),
    ];
    if (media.headers != null && media.headers!.isNotEmpty) {
      for (final entry in media.headers!.entries) {
        headerCommands.add(command(['change-list', 'http-header-fields', 'append', '${entry.key}: ${entry.value}']));
      }
    }
    // Until the load is accepted no arm may prefetch with this rewritten list.
    if (audioOnly) _prefetchHeaders = null;
    await Future.wait(headerCommands);

    // mpv refuses a default its option parser rejects; that must degrade to mpv's own behaviour, not abort the open.
    try {
      if (startPosition.inSeconds > 0) {
        await setProperty('start', (startPosition.inMilliseconds / 1000.0).toString());
      } else {
        await setProperty('start', 'none');
      }

      // Prevents a race that can freeze the video decoder on Android (#226).
      if (!play) {
        await setProperty('pause', 'yes');
      }
    } catch (e) {
      appLogger.w('MPV: pre-open playback defaults not applied', error: e);
    }

    // The immediate `loadfile replace` consumes the fd, so no claim tracking is needed (unlike setNext).
    final (uri, _) = await _toPlayableUri(media.uri);

    final loadfileArgs = ['loadfile', uri, 'replace'];
    final loadfileOptions = <String>[
      ?_externalSubtitlesLoadfileOption(externalSubtitles),
      // After a gapless advance mpv restores the replaced global list when that entry ends, so the global list alone
      // could open this file with an older track's (another server's) headers.
      if (audioOnly) _httpHeaderFieldsLoadfileOption(media.headers ?? const {}),
      // File-local: writing `sid` while the outgoing file is loaded re-seeded the previous item's tracks (#2323).
      'sid=no',
      'secondary-sid=no',
      // FFmpeg's default live start (-3) can skip much of a server-positioned playlist.
      if (isLive && startLivePlaylistFromBeginning) 'demuxer-lavf-o-append=live_start_index=0',
      // Live arrives at 1x, so mpv's defaults stalled on every late segment (#2711); buffer three 2 s segments as
      // RFC 8216 §6.3.3 asks. A runtime write still overrides it.
      if (isLive) ...const ['cache-pause-initial=yes', 'cache-pause-wait=6'],
      // A relay piece that fails to open is retried, where FFmpeg's default skips it.
      if (!isLive && _relayHls(uri)) 'demuxer-lavf-o-append=seg_max_retry=3',
    ];
    // The 4-argument form needs mpv >= 0.38; every shipped build bundles the pinned libmpv.
    loadfileArgs.addAll(['-1', loadfileOptions.join(',')]);
    if (audioOnly) _expectOpenFileLoad = true;
    // The core can be torn down while the awaits above were suspended.
    if (_nativeCoreUnavailable) return null;
    final loadfileReply = await invoke<Map>('command', {'args': loadfileArgs});
    if (audioOnly) _prefetchHeaders = media.headers ?? const {};
    final playlistEntryId = loadfileReply?['playlistEntryId'];
    return playlistEntryId is int ? playlistEntryId : null;
  }

  @override
  Future<void> play() async {
    if (_nativeCoreUnavailable) return;
    await setProperty('pause', 'no');
  }

  @override
  Future<void> pause() async {
    if (_nativeCoreUnavailable) return;
    await setProperty('pause', 'yes');
  }

  @override
  Future<void> stop() async {
    if (_nativeCoreUnavailable) return;
    // `stop` tears down the playlist without mpv opening the armed entry: settle its fd claim first.
    await _clearArmedNext(adoptIfRolledIn: false);
    await command(['stop']);
    setSeekable(false);
    if (!audioOnly) await invoke('setVisible', {'visible': false});
  }

  @override
  Future<void> seek(Duration position) async {
    if (_nativeCoreUnavailable) return;
    await runSeek(
      position,
      () => command(['seek', (sourcePositionFor(position).inMilliseconds / 1000.0).toString(), 'absolute']),
    );
  }

  @override
  Future<void> setNext(Media? media) async {
    if (_nativeCoreUnavailable || !audioOnly || !initialized) return;

    await _clearArmedNext();
    if (media == null) return;

    // Prefetch so a slow network open never sits on the gapless boundary (audible gap, #1869). Off for local arms
    // (it would consume the fd while playlist-pos still reads 0) and for arms whose headers differ from the playing
    // entry's, which mpv prefetches with (one server's credentials to another).
    final headers = media.headers ?? const <String, String>{};
    final networkArm = media.uri.startsWith('http://') || media.uri.startsWith('https://');
    final prefetch = networkArm && mapEquals(headers, _prefetchHeaders);
    await setProperty('prefetch-playlist', prefetch ? 'yes' : 'no');

    final (loadUri, fd) = await _toPlayableUri(media.uri, strict: true);

    // `gapless-audio=weak` splices the armed entry into the running audio stream when formats match.
    final args = ['loadfile', loadUri, 'append', '-1', _httpHeaderFieldsLoadfileOption(headers)];
    try {
      await command(args);
    } catch (e) {
      // The entry never joined the playlist, so the fd has no consumer.
      if (fd != null) unawaited(_closeContentFd(fd));
      rethrow;
    }
    _hasArmedNext = true;
    _armedNextUri = media.uri;
    _armedNextFd = fd;
    _armedNextHeaders = headers;
    appLogger.d('MPV-audio: armed next ${_uriTail(media.uri)}');
  }

  /// mpv may already have rolled into the armed entry, so playlist-pos is checked before removing index 1. Dart
  /// closes the fd only if the entry provably never opened (playlist-pos 0 before and after); otherwise it leaks one fd
  /// rather than close one mpv holds. Android's bridge never surfaces command failures, so success proves nothing.
  Future<void> _clearArmedNext({bool adoptIfRolledIn = true, bool duringDispose = false}) async {
    if (!_hasArmedNext) return;
    final uri = _armedNextUri;
    final fd = _armedNextFd;
    final headers = _armedNextHeaders;
    _hasArmedNext = false;
    _armedNextUri = null;
    _armedNextFd = null;
    _armedNextHeaders = const {};

    String? pos;
    try {
      pos = duringDispose
          ? await super.invoke<String>('getProperty', {'name': 'playlist-pos'})
          : await getProperty('playlist-pos');
    } catch (_) {
      // Unknown state — fall through to the remove, never close the fd.
    }
    if (pos == '1') {
      appLogger.d('MPV-audio: clear requested but armed entry already playing');
      if (adoptIfRolledIn) _completeArmedAdvance(uri, headers);
      return;
    }

    // Otherwise a frozen position could outlive the arm and be preferred by a later advance.
    discardFrozenOutgoingPosition();
    appLogger.d('MPV-audio: clearing armed entry (playlist-remove 1)');
    try {
      if (duringDispose) {
        await super.invoke('command', {
          'args': ['playlist-remove', '1'],
        });
      } else {
        await command(['playlist-remove', '1']);
      }
    } on PlatformException {
      // Entry 1 vanished in the arm/advance race — mpv rolled into it and
      // the file-loaded handler already rebased. The fd (if any) is mpv's.
      return;
    }
    if (fd == null) return;
    String? postPos;
    try {
      postPos = duringDispose
          ? await super.invoke<String>('getProperty', {'name': 'playlist-pos'})
          : await getProperty('playlist-pos');
    } catch (_) {}
    if (pos == '0' && postPos == '0') {
      unawaited(_closeContentFd(fd, duringDispose: duringDispose));
    }
    // Any other combination is ambiguous (mpv advanced mid-clear, idle
    // playlist, property error): leak on doubt.
  }

  void _completeArmedAdvance(String? uri, Map<String, String> headers) {
    // A seek still in flight against the old source must not land on this one's timeline (#1819).
    takeSourceOwnership();
    _hasArmedNext = false;
    _armedNextUri = null;
    _armedNextFd = null;
    _armedNextHeaders = const {};
    _prefetchHeaders = headers;
    appLogger.d('MPV-audio: armed entry advanced → playlist-remove 0, ${_uriTail(uri ?? '')}');
    unawaited(_removeSpentPlaylistEntry());
    if (uri != null) trackTransitionController.add(uri);
  }

  Future<void> _removeSpentPlaylistEntry() async {
    try {
      await command(['playlist-remove', '0']);
    } catch (error, stackTrace) {
      appLogger.w('MPV-audio: failed to remove spent playlist entry', error: error, stackTrace: stackTrace);
    }
  }

  @override
  void handlePropertyChange(String name, dynamic value, {int? sourceId}) {
    if (audioOnly && name == 'playlist-pos') {
      // The last point ordered ahead of the new source's position reports (same property flow; file-loaded rides events).
      if (_hasArmedNext) freezeOutgoingSourcePosition();
      appLogger.d('MPV-audio: playlist-pos=$value (armed=$_hasArmedNext)');
      return;
    }
    super.handlePropertyChange(name, value, sourceId: sourceId);
  }

  @override
  void handlePlayerEvent(String name, Map? data) {
    if (audioOnly && name == 'file-loaded') _handleAudioFileLoaded();
    super.handlePlayerEvent(name, data);
  }

  /// Rides the `file-loaded` event, not `playlist-pos` edges: mpv coalesces property notifications and the Android
  /// bridge drops them on buffer overflow, which stalled playback at the end of the armed track.
  void _handleAudioFileLoaded() {
    if (_expectOpenFileLoad) {
      _expectOpenFileLoad = false;
      appLogger.d('MPV-audio: file-loaded (open)');
      return;
    }
    if (!_hasArmedNext) {
      appLogger.d('MPV-audio: file-loaded (nothing armed, ignored)');
      return;
    }
    _completeArmedAdvance(_armedNextUri, _armedNextHeaders);
  }

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    _disposing = true;
    final disposal = _disposeNative(preserveDisplayMode: preserveDisplayMode);
    _disposeFuture = disposal;
    return disposal;
  }

  Future<void> _disposeNative({required bool preserveDisplayMode}) async {
    if (disposed) return;
    // Before the base teardown disables invoke().
    if (_hasArmedNext) {
      try {
        await _clearArmedNext(adoptIfRolledIn: false, duringDispose: true);
      } catch (_) {
        // Leak on doubt.
      }
    }
    await _audioStateTail;
    await super.dispose(preserveDisplayMode: preserveDisplayMode);
  }

  @override
  Future<void> selectAudioTrack(AudioTrack track) async {
    if (_nativeCoreUnavailable) return;
    await setProperty('aid', track.id);
  }

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async {
    if (_nativeCoreUnavailable) return;
    await setProperty('sid', track.id);
  }

  @override
  Future<void> selectSecondarySubtitleTrack(SubtitleTrack track) async {
    if (_nativeCoreUnavailable) return;
    await setProperty('secondary-sid', track.id);
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_nativeCoreUnavailable) return;
    final level = volume.clamp(0.0, maxVolume); // (mpv refuses a volume past its volume-max)
    await setProperty('volume', level.toString());
    if (!_nativeCoreUnavailable) setVolumeState(level);
  }

  @override
  Future<void> setRate(double rate) {
    if (_nativeCoreUnavailable) return Future<void>.value();
    _requestedRate = rate;
    return _enqueueAudioStateReconciliation(_rateAudioField);
  }

  @override
  Future<void> setAudioDevice(AudioDevice device) async {
    if (_nativeCoreUnavailable) return;
    await setProperty('audio-device', device.name);
  }

  /// Apple TV on HDMI reports `notApplicable`: unknown, never "not Dolby".
  @override
  Future<AudioRenderingMode?> getAudioRenderingMode() async {
    if (!Platform.isIOS || _nativeCoreUnavailable) return null;
    try {
      final raw = await invoke<Map<Object?, Object?>>('getAudioRenderingMode', const {});
      if (raw == null) return null;
      return AudioRenderingMode(
        name: raw['name'] as String? ?? 'unknown',
        rawValue: (raw['rawValue'] as num?)?.toInt() ?? 0,
        route: raw['route'] as String? ?? 'none',
        outputChannels: (raw['outputChannels'] as num?)?.toInt() ?? 0,
        maxOutputChannels: (raw['maxOutputChannels'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> setProperty(String name, String value) => _setProperty(name, value, synchronizeRate: true);

  Future<void> _setProperty(String name, String value, {required bool synchronizeRate}) async {
    if (_nativeCoreUnavailable) return;
    final updatesDvMode = (Platform.isIOS || Platform.isMacOS) && name == 'dv-conversion-mode';
    final updatesDvLog = (Platform.isIOS || Platform.isMacOS) && name == 'dv-conversion-log';
    if (updatesDvMode) value = _normalizeDvConversionMode(value);
    if (updatesDvLog) value = _normalizeBoolProperty(value);

    await _ensureInitialized();
    try {
      await invoke('setProperty', {'name': name, 'value': value});
    } on PlatformException catch (e) {
      // Dispose began mid-write and the core answered for that teardown; a live player still reports every refusal.
      if (!_nativeCoreUnavailable) rethrow;
      appLogger.d('MPV: $name write ended by player teardown (${e.code})');
      return;
    }
    if (_nativeCoreUnavailable) return;
    if (updatesDvMode) _dvConversionMode = value;
    if (updatesDvLog) _dvConversionLog = value;
    if (synchronizeRate && name == 'speed') {
      final rate = double.tryParse(value);
      if (rate != null && rate.isFinite) {
        _currentRate = rate;
        _requestedRate = rate;
        final accepted = _acceptedAudioState;
        _acceptedAudioState = (
          passthrough: accepted.passthrough,
          normalization: accepted.normalization,
          channelLimit: accepted.channelLimit,
          downmixCenterBoostDb: accepted.downmixCenterBoostDb,
          downmixNormalize: accepted.downmixNormalize,
          rate: rate,
        );
      } else {
        // The bridge may accept custom speed syntax with an unknown numeric value, so the next setRate must write.
        _currentRate = double.nan;
      }
    }
  }

  @override
  Future<String?> getProperty(String name) async {
    if (_nativeCoreUnavailable) return null;
    if ((Platform.isIOS || Platform.isMacOS) && name == 'dv-conversion-mode') {
      return _dvConversionMode;
    }
    if ((Platform.isIOS || Platform.isMacOS) && name == 'dv-conversion-log') {
      return _dvConversionLog;
    }
    await _ensureInitialized();
    return await invoke<String>('getProperty', {'name': name});
  }

  @override
  Future<Map<String, dynamic>> getStats() async {
    if (_nativeCoreUnavailable || !Platform.isAndroid) return super.getStats();
    await _ensureInitialized();
    final result = await invoke<Map>('getStats');
    return Map<String, dynamic>.from(result ?? const {});
  }

  /// Commands that compute their own destination, so Dart never learns where the playhead landed up front (#1819).
  static const _playheadRelocatingCommands = {'sub-seek'};

  @override
  Future<void> command(List<String> args) async {
    if (_nativeCoreUnavailable) return;
    await _ensureInitialized();
    // Re-checked after the await: announcing a jump no command follows would retire a consumer's target for nothing.
    if (_nativeCoreUnavailable) return;
    if (args.isEmpty || !_playheadRelocatingCommands.contains(args.first)) {
      await invoke('command', {'args': args});
      return;
    }

    // Claimed before the announcement so overlapping seeks can't both think they own the playhead.
    final token = beginPlayheadRelocation();
    // Before dispatch, like runSeek: the stale window is the round trip. Destination unknown, hence null.
    announcePlayheadJump(null);
    await invoke('command', {'args': args});
    // Accepted, so the playhead moved even if the read below can't say where.
    commitPlayheadRelocation(token);
    // Relative seeks rebase from the throttled `PlayerState.position`. Nothing is published if the read fails:
    // a guess would be treated as authoritative.
    final seconds = double.tryParse(await invoke<String>('getProperty', {'name': 'time-pos'}) ?? '');
    if (seconds != null && seconds.isFinite && !seconds.isNegative) {
      publishPlayheadRelocation(Duration(milliseconds: (seconds * 1000).round()) + timelineOffset, token: token);
    }
  }

  @override
  bool get needsDecoderRefreshAfterDisplaySwitch => Platform.isAndroid;

  @override
  Future<void> awaitDisplayModeSwitch({int extraDelayMs = 0}) async {
    if (_nativeCoreUnavailable || audioOnly || !Platform.isIOS) return;
    await _ensureInitialized();
    await invoke('awaitDisplayModeSwitch', {'extraDelayMs': extraDelayMs});
  }

  /// So a superseded open's late release can't let go of a newer open's hold.
  int _decoderHoldTokens = 0;

  @override
  VideoDecoderHold? holdVideoDecoderAtPreload() {
    if (_nativeCoreUnavailable || audioOnly || !Platform.isAndroid || !initialized) return null;
    final token = ++_decoderHoldTokens;
    final format = invoke<Map<Object?, Object?>>('holdVideoDecoder', {'token': token}).then<DemuxedVideoFormat?>(
      (answer) => answer == null
          ? null
          : (
              fps: (answer['fps'] as num?)?.toDouble(),
              width: (answer['width'] as num?)?.toInt() ?? 0,
              height: (answer['height'] as num?)?.toInt() ?? 0,
            ),
      onError: (Object e, StackTrace stackTrace) {
        appLogger.w('Video decoder hold failed', error: e, stackTrace: stackTrace);
        return null;
      },
    );
    return VideoDecoderHold(
      format: format,
      release: () async {
        try {
          await invoke<void>('releaseVideoDecoderHold', {'token': token});
        } catch (e, stackTrace) {
          appLogger.w('Video decoder hold release failed', error: e, stackTrace: stackTrace);
        }
      },
    );
  }

  @override
  Future<void> setLogLevel(String level) async {
    if (_nativeCoreUnavailable) return;
    if (Platform.isAndroid) {
      // Carried into native creation even if another operation starts initialization first.
      _requestedLogLevel = level;
      final request = _logLevelTail.then((_) async {
        if (_nativeCoreUnavailable) return;
        await _ensureInitialized();
        await invoke('setLogLevel', {'level': level});
      });
      _logLevelTail = request.catchError((Object _) {});
      return request;
    }
    await _ensureInitialized();
    await invoke('setLogLevel', {'level': level});
  }

  @override
  Future<bool> setVisible(bool visible, {bool restoreOnWindowVisible = false}) async {
    if (_nativeCoreUnavailable) return false;
    final changed = await super.setVisible(visible, restoreOnWindowVisible: restoreOnWindowVisible);
    return changed && !_nativeCoreUnavailable;
  }

  static const int _passthroughAudioField = 1 << 0;
  static const int _normalizationAudioField = 1 << 1;
  static const int _downmixAudioField = 1 << 2;
  static const int _rateAudioField = 1 << 3;

  bool _passthroughRequested = false;
  bool _passthroughActive = false;
  bool _normalizationRequested = false;
  bool _normalizationActive = false;
  AudioChannelLimit _channelLimitRequested = AudioChannelLimit.original;
  AudioChannelLimit _activeChannelLimit = AudioChannelLimit.original;
  int _downmixCenterBoostDb = 0;
  int _activeDownmixCenterBoostDb = 0;
  bool _downmixNormalize = false;
  bool _activeDownmixNormalize = false;
  double _currentRate = 1.0;
  int _passthroughGeneration = 0;
  int _normalizationGeneration = 0;
  int _downmixGeneration = 0;
  int _rateGeneration = 0;
  _AudioStateRequest _acceptedAudioState = const (
    passthrough: false,
    normalization: false,
    channelLimit: AudioChannelLimit.original,
    downmixCenterBoostDb: 0,
    downmixNormalize: false,
    rate: 1.0,
  );

  @override
  bool get audioPassthroughActive => _passthroughActive;

  /// macOS's system Dolby decoder only takes Dolby Digital (Plus). Android doesn't use this: its audiotrack AO only
  /// opens stereo IEC 61937 at 48 kHz, so the plugin derives the value from the route (#1991).
  static String get _passthroughCodecs => usesAppleAudioOutput ? 'ac3,eac3' : 'ac3,eac3,dts,dts-hd,truehd';

  Future<String> _resolvePassthroughCodecs() async {
    if (!Platform.isAndroid && !Platform.isIOS) return _passthroughCodecs;
    try {
      return await invoke<String>('getAudioSpdifCodecs') ?? '';
    } catch (error, stackTrace) {
      appLogger.w('MPV: audio route inspection failed; decoding instead', error: error, stackTrace: stackTrace);
      return '';
    }
  }

  _AudioStateRequest get _requestedAudioState => (
    passthrough: _passthroughRequested,
    normalization: _normalizationRequested,
    channelLimit: _channelLimitRequested,
    downmixCenterBoostDb: _downmixCenterBoostDb,
    downmixNormalize: _downmixNormalize,
    rate: _requestedRate,
  );

  _AudioStateRequest _rebaseAudioState(_AudioStateRequest accepted, _AudioStateRequest requested, int fields) => (
    passthrough: fields & _passthroughAudioField != 0 ? requested.passthrough : accepted.passthrough,
    normalization: fields & _normalizationAudioField != 0 ? requested.normalization : accepted.normalization,
    channelLimit: fields & _downmixAudioField != 0 ? requested.channelLimit : accepted.channelLimit,
    downmixCenterBoostDb: fields & _downmixAudioField != 0
        ? requested.downmixCenterBoostDb
        : accepted.downmixCenterBoostDb,
    downmixNormalize: fields & _downmixAudioField != 0 ? requested.downmixNormalize : accepted.downmixNormalize,
    rate: fields & _rateAudioField != 0 ? requested.rate : accepted.rate,
  );

  void _restoreFailedRequestedFields(_AudioStateRequest previous, int fields, _AudioStateGenerations generations) {
    if (fields & _passthroughAudioField != 0 && generations.passthrough == _passthroughGeneration) {
      _passthroughRequested = previous.passthrough;
    }
    if (fields & _normalizationAudioField != 0 && generations.normalization == _normalizationGeneration) {
      _normalizationRequested = previous.normalization;
    }
    if (fields & _downmixAudioField != 0 && generations.downmix == _downmixGeneration) {
      _channelLimitRequested = previous.channelLimit;
      _downmixCenterBoostDb = previous.downmixCenterBoostDb;
      _downmixNormalize = previous.downmixNormalize;
    }
    if (fields & _rateAudioField != 0 && generations.rate == _rateGeneration) {
      _requestedRate = previous.rate;
    }
  }

  Future<void> _enqueueAudioStateReconciliation(int fields) {
    final requested = _requestedAudioState;
    if (fields & _passthroughAudioField != 0) ++_passthroughGeneration;
    if (fields & _normalizationAudioField != 0) ++_normalizationGeneration;
    if (fields & _downmixAudioField != 0) ++_downmixGeneration;
    if (fields & _rateAudioField != 0) ++_rateGeneration;
    final generations = (
      passthrough: _passthroughGeneration,
      normalization: _normalizationGeneration,
      downmix: _downmixGeneration,
      rate: _rateGeneration,
    );
    final operation = _audioStateTail.then((_) => _reconcileAudioState(requested, fields, generations));
    _audioStateTail = operation.catchError((Object _, StackTrace _) {});
    return operation;
  }

  Future<void> _reconcileAudioState(
    _AudioStateRequest requested,
    int fields,
    _AudioStateGenerations generations,
  ) async {
    if (_nativeCoreUnavailable) return;
    final previous = _acceptedAudioState;
    final target = _rebaseAudioState(previous, requested, fields);
    try {
      await _applyAudioState(target);
      if (_nativeCoreUnavailable) return;
      _acceptedAudioState = target;
    } catch (error, stackTrace) {
      try {
        await _applyAudioState(
          previous,
          forceDownmix: fields & _downmixAudioField != 0,
          forceNormalization: fields & _downmixAudioField != 0,
        );
      } catch (rollbackError, rollbackStackTrace) {
        appLogger.e(
          'MPV: failed to restore accepted audio state',
          error: rollbackError,
          stackTrace: rollbackStackTrace,
        );
      }
      _restoreFailedRequestedFields(previous, fields, generations);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> _applyAudioState(
    _AudioStateRequest target, {
    bool forceDownmix = false,
    bool forceNormalization = false,
  }) async {
    if (_nativeCoreUnavailable) return;
    // Normalization, rate changes and the stereo limit all need decoded PCM; the 5.1 limit only shapes PCM, so a
    // bitstream passes it.
    final passthroughShouldBeActive =
        target.passthrough &&
        target.rate == 1.0 &&
        target.channelLimit != AudioChannelLimit.stereo &&
        !target.normalization;
    final normalizationShouldBeActive = target.normalization;

    // Ordering keeps the normalization filter off a bitstream in both directions.
    if (_passthroughActive && !passthroughShouldBeActive) {
      await _applyPassthrough(false);
    }
    if (_currentRate != target.rate) {
      await _setProperty('speed', target.rate.toString(), synchronizeRate: false);
      _currentRate = target.rate;
    }
    if (forceDownmix ||
        _activeChannelLimit != target.channelLimit ||
        (target.channelLimit != AudioChannelLimit.original &&
            (_activeDownmixCenterBoostDb != target.downmixCenterBoostDb ||
                _activeDownmixNormalize != target.downmixNormalize))) {
      await super.setAudioChannelLimit(
        target.channelLimit,
        centerBoostDb: target.downmixCenterBoostDb,
        normalize: target.downmixNormalize,
      );
      _activeChannelLimit = target.channelLimit;
      _activeDownmixCenterBoostDb = target.downmixCenterBoostDb;
      _activeDownmixNormalize = target.downmixNormalize;
    }
    if (forceNormalization || _normalizationActive != normalizationShouldBeActive) {
      await super.setAudioNormalization(normalizationShouldBeActive);
      _normalizationActive = normalizationShouldBeActive;
    }
    if (passthroughShouldBeActive && !_passthroughActive) {
      await _applyPassthrough(true);
    }
  }

  @override
  Future<void> setAudioPassthrough(bool enabled) {
    if (_nativeCoreUnavailable) return Future<void>.value();
    _passthroughRequested = enabled;
    return _enqueueAudioStateReconciliation(_passthroughAudioField);
  }

  Future<void> _applyPassthrough(bool enabled) async {
    await setProperty('audio-spdif', enabled ? await _resolvePassthroughCodecs() : '');
    if (_nativeCoreUnavailable) return;

    // audio-spdif is the authoritative transition. Publish only after mpv
    // accepts it; audio-exclusive below is an independent device-mode hint.
    _passthroughActive = enabled;
    // Windows/Linux only: on macOS it would push CoreAudio into hog mode, on iOS/tvOS it's set once at playback start,
    // and on Android each change reloads the audio output mid-playback (#2530).
    if (!usesAppleAudioOutput && !Platform.isAndroid) {
      try {
        await setProperty('audio-exclusive', enabled ? 'yes' : 'no');
      } catch (error, stackTrace) {
        appLogger.w('MPV: failed to update exclusive-audio hint', error: error, stackTrace: stackTrace);
      }
    }
  }

  @override
  Future<void> setAudioNormalization(bool enabled) {
    if (_nativeCoreUnavailable) return Future<void>.value();
    _normalizationRequested = enabled;
    return _enqueueAudioStateReconciliation(_normalizationAudioField);
  }

  @override
  Future<void> setAudioChannelLimit(AudioChannelLimit limit, {required int centerBoostDb, required bool normalize}) {
    if (_nativeCoreUnavailable) return Future<void>.value();
    _channelLimitRequested = limit;
    _downmixCenterBoostDb = centerBoostDb;
    _downmixNormalize = normalize;
    return _enqueueAudioStateReconciliation(_downmixAudioField);
  }

  @override
  Future<void> updateFrame() async {
    if (_nativeCoreUnavailable || !initialized) return;
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isLinux) {
      await invoke('updateFrame');
    }
  }

  /// On the avfoundation VO a nonzero `video-zoom` goes through Core Image and destroys HDR/Dolby Vision passthrough.
  @override
  Future<void> setVideoZoom(double scale) async {
    if (_nativeCoreUnavailable || audioOnly || !(Platform.isIOS || Platform.isMacOS) || !initialized) return;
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
    if (_nativeCoreUnavailable || !Platform.isAndroid || !initialized) return false;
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
    if (_nativeCoreUnavailable || !Platform.isAndroid || !initialized) return;
    await invoke('clearVideoFrameRate');
  }

  @override
  Future<bool> requestAudioFocus() async {
    if (_nativeCoreUnavailable) return false;
    if (!Platform.isAndroid) return true;
    await _ensureInitialized();
    return await invoke<bool>('requestAudioFocus') ?? false;
  }

  @override
  Future<void> abandonAudioFocus() async {
    if (_nativeCoreUnavailable || !Platform.isAndroid || !initialized) return;
    await invoke('abandonAudioFocus');
  }

  /// Only Linux asks the native side, where the answer moves with the output; elsewhere it's a platform constant.
  @override
  Future<bool> isHdrOutputSupported() async {
    if (_nativeCoreUnavailable || audioOnly) return false;
    // Through usesLinuxVideoPlane so this and the settings sheet resolve the same way under the test override.
    if (usesLinuxVideoPlane) return await invoke<bool>('isHDRSupported') ?? false;
    return Platform.isIOS || Platform.isMacOS || Platform.isWindows;
  }
}
