// VyseTV addition (not in upstream).
//
// Music outside the app, on a phone or tablet: Android's media notification and
// lock screen (android/app/src/main/kotlin/com/vyse/vyse_tv/nowplaying), iOS's Now Playing on
// the lock screen and in Control Center (ios/Runner/NowPlayingCenter.swift). There, the song,
// its cover, play and pause, previous and next, the seek bar and a heart. Headset, Bluetooth, car
// and watch buttons come through the same way. On Android it also keeps the app playing with the
// screen off or the app closed.
// On a Windows computer (since 2026-12-12): Windows' own media box, beside the volume and in the
// notification area, with the keyboard's media keys (windows/runner/now_playing.cpp).
//
// The players stay as they are (mpv, in the app). This says what they play, and what is pressed
// out there comes back to them. Never on a TV: nothing plays outside the app there.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/platform/platform_detector.dart';
import '../../core/platform/tizen_tv.dart';
import '../../models/music/music_track.dart';
import '../music/music_library.dart';
import '../music/music_player.dart';
import '../music/yt_music.dart' show sizedArt;
import 'audio_focus.dart';

abstract final class NowPlaying {
  static const _channel = MethodChannel('vyse/now_playing');

  /// Whether this device shows what plays outside the app: a phone or tablet, and a Windows
  /// computer (its media box beside the volume, and the keyboard's media keys:
  /// windows/runner/now_playing.cpp, since 2026-12-12).
  static bool get supported =>
      !kIsWeb &&
      !LinuxTv.isTv &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows) &&
      !PlatformDetector.isTV();

  static bool _started = false;

  /// Starts following music (main.dart, once).
  static void start() {
    if (_started || !supported) return;
    _started = true;
    _channel.setMethodCallHandler(_command);
    // (the players are made when first played: followed from when they first take the sound)
    AudioFocus.owner.addListener(_ownerChanged);
    MusicLibrary.likesListenable.addListener(_schedule);
    _ownerChanged();
  }

  static MusicPlayer? _music;

  static void _ownerChanged() {
    final o = AudioFocus.owner.value;
    if (o is MusicPlayer && !identical(o, _music)) {
      _music = o
        ..addListener(_schedule)
        ..duration.addListener(_schedule)
        ..position.addListener(_moved);
    }
    _schedule();
  }

  /// What is shown now: the song that has the sound. (Anything else, Live TV or a
  /// video, takes the notification away; it comes back when the song plays again.)
  static MusicPlayer? get _shown {
    final o = AudioFocus.owner.value;
    if (o is MusicPlayer && o.current != null) return o;
    return null;
  }

  // ── telling the phone ──

  static bool _queued = false;
  static bool _cleared = true;
  static int? _itemsSent; // what the list last sent was ([_itemsKey])
  static final _sinceSent = Stopwatch();
  static int _sentAt = 0; // the position last sent (ms)
  static bool _sentPlaying = false;
  static double _sentSpeed = 1;

  static void _schedule() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      unawaited(_send());
    });
  }

  /// The position moved: sent only when it isn't where the phone works it out to be (a seek, a
  /// stall), not with every tick: the phone moves its own clock on while it plays.
  static void _moved() {
    final s = _shown;
    if (s == null || _cleared) return;
    final at = s.position.value;
    final expected = _sentAt + (_sentPlaying ? (_sinceSent.elapsedMilliseconds * _sentSpeed).round() : 0);
    if ((at.inMilliseconds - expected).abs() > (_sentPlaying ? 2000 : 900)) _schedule();
  }

  static Future<void> _send() async {
    final s = _shown;
    if (s == null) {
      if (_cleared) return;
      _cleared = true;
      _itemsSent = null;
      await _quiet(() => _channel.invokeMethod<void>('clear'));
      return;
    }
    final key = _itemsKey(['m', for (final t in s.queue) t.id]);
    final state = _musicState(s, withItems: key != _itemsSent);
    _itemsSent = key;
    _cleared = false;
    _sentAt = state['positionMs'] as int;
    _sentPlaying = state['playing'] == true && state['buffering'] != true;
    _sentSpeed = (state['speed'] as num).toDouble();
    _sinceSent
      ..reset()
      ..start();
    await _quiet(() => _channel.invokeMethod<void>('update', state));
  }

  static int _itemsKey(List<Object?> parts) => Object.hashAll(parts);

  static int _clampMs(int posMs, int durMs) => durMs > 0 ? posMs.clamp(0, durMs) : (posMs < 0 ? 0 : posMs);

  static Map<String, Object?> _musicState(MusicPlayer m, {required bool withItems}) {
    final t = m.current!;
    final durMs = m.duration.value.inMilliseconds;
    return {
      'kind': 'music',
      if (withItems) 'items': [for (final q in m.queue) _song(q)],
      'index': m.index,
      'playing': m.playing || m.resolving,
      'buffering': m.buffering || m.resolving,
      'positionMs': _clampMs(m.position.value.inMilliseconds, durMs),
      'durationMs': durMs,
      'speed': 1.0,
      'canNext': m.hasNext,
      'canPrevious': true,
      'liked': MusicLibrary.isLiked(t.id),
      // (the phone's numbers: 0 off, 1 the one song, 2 the whole queue)
      'repeat': switch (m.repeat) {
        LoopMode.off => 0,
        LoopMode.one => 1,
        LoopMode.all => 2,
      },
      'shuffle': m.shuffle,
      if (m.error != null) 'error': m.error,
    };
  }

  static Map<String, Object?> _song(MusicTrack t) => {
    'id': t.id,
    'title': t.title,
    'artist': t.artist,
    'album': t.album,
    // (a cover big enough for the lock screen: YouTube Music's are small until asked)
    'art': sizedArt(t.coverUrl, 512),
    'durationMs': t.durationSeconds * 1000,
  };

  // ── what was pressed out there ──

  static bool _pausedForFocus = false;

  /// What was pressed: started here and answered at once. (A song can take seconds
  /// to open; the phone hears how it went from the players themselves as it happens.)
  static Future<Object?> _command(MethodCall call) async {
    final music = _shown;
    final arg = call.arguments;
    switch (call.method) {
      case 'play':
        _pausedForFocus = false;
        if (music != null && !music.playing) _go(music.toggle());
      case 'pause':
        _pausedForFocus = false;
        _pause(music);
      case 'toggle':
        _pausedForFocus = false;
        _go(music?.toggle());
      case 'skipTo':
        if (arg is int) _go(music?.jumpTo(arg));
      case 'next':
        _go(music?.next());
      case 'previous':
        _go(music?.previous());
      case 'seek':
        if (arg is num) _go(music?.seek(Duration(milliseconds: arg.toInt())));
      case 'seekBy':
        if (arg is num) {
          if (music != null) _go(music.seek(music.position.value + Duration(seconds: arg.toInt())));
        }
      case 'like':
        final t = music?.current;
        if (t != null) MusicLibrary.setLiked(t, !MusicLibrary.isLiked(t.id));
      case 'repeat':
        if (music != null && arg is int) {
          final want = switch (arg) {
            1 => LoopMode.one,
            2 => LoopMode.all,
            _ => LoopMode.off,
          };
          for (var i = 0; i < LoopMode.values.length && music.repeat != want; i++) {
            music.cycleRepeat();
          }
        }
      case 'shuffle':
        if (music != null && arg is bool && music.shuffle != arg) music.toggleShuffle();
      case 'noisy':
        // (headphones pulled out: before the sound comes out of the speaker)
        _pausedForFocus = false;
        _pause(music);
      case 'focus':
        _focus('$arg', music);
    }
    // (what is shown takes what really happened)
    _schedule();
    return null;
  }

  static void _go(Future<void>? action) {
    if (action != null) unawaited(action.catchError((Object _) {}));
  }

  static void _pause(MusicPlayer? music) {
    if (music != null && (music.playing || music.resolving)) music.pause();
  }

  /// The phone's sound went elsewhere: a call, another app's music. For good, a pause; for a
  /// while, a pause that plays on when it comes back.
  static void _focus(String what, MusicPlayer? music) {
    final playing = music != null && (music.playing || music.resolving);
    switch (what) {
      case 'loss':
        _pausedForFocus = false;
        _pause(music);
      case 'transient':
        if (!playing) return;
        _pausedForFocus = true;
        _pause(music);
      case 'gain':
        if (!_pausedForFocus) return;
        _pausedForFocus = false;
        if (music != null && !music.playing) _go(music.toggle());
    }
  }

  static Future<void> _quiet(Future<void> Function() call) async {
    try {
      await call();
    } catch (_) {
      // (a build without its side of this: nothing outside the app shows it)
    }
  }

  /// Tests: forgets what was sent and followed.
  @visibleForTesting
  static void debugReset() {
    if (_started) {
      AudioFocus.owner.removeListener(_ownerChanged);
      MusicLibrary.likesListenable.removeListener(_schedule);
    }
    for (final p in [?_music]) {
      p
        ..removeListener(_schedule)
        ..duration.removeListener(_schedule)
        ..position.removeListener(_moved);
    }
    _started = false;
    _music = null;
    _queued = false;
    _cleared = true;
    _itemsSent = null;
    _pausedForFocus = false;
  }
}
