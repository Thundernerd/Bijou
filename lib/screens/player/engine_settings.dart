import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/scheduler.dart';

import '../../data/subtitles/subtitle_style.dart';
import '../../mpv/mpv.dart' as pz;
import 'picture_shape.dart';

/// One adapter per kind of engine (mpv, Media3, a TV's own player): the page asks what's offered and hands settings
/// over without knowing which engine plays.
abstract class EngineSettings {
  factory EngineSettings(pz.Player player, {TargetPlatform? os, pz.DisplayMatch? display}) {
    final host = os ?? _hostOs();
    final screen = display ?? pz.DisplayMatch(player);
    return switch (player.playerType) {
      'exoplayer' => _Media3Settings(player, host, screen),
      'webos' || 'tizen' => _TvSettings(player, host, screen),
      _ => _MpvSettings(player, host, screen),
    };
  }

  EngineSettings._(this._player, this._os, this._display);

  final pz.Player _player;
  final TargetPlatform _os;
  final pz.DisplayMatch _display;

  static TargetPlatform _hostOs() {
    if (Platform.isWindows) return TargetPlatform.windows;
    if (Platform.isLinux) return TargetPlatform.linux;
    if (Platform.isMacOS) return TargetPlatform.macOS;
    if (Platform.isIOS) return TargetPlatform.iOS;
    return TargetPlatform.android;
  }

  bool get _apple => _os == TargetPlatform.iOS || _os == TargetPlatform.macOS;

  static Future<void> _safe(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {}
  }

  bool get soundOffered => true;

  List<(String, String)> get channelOptions => const [('original', 'Original'), ('surround51', '5.1'), ('stereo', 'Stereo')];

  String channelShown(String id) => id;

  bool get passthroughOffered => _os != TargetPlatform.iOS;

  bool get shadersOffered => false;

  bool get snapshotOffered => false;

  /// Otherwise dimming is a shade the page draws over the picture, and it can't be made brighter.
  bool get adjustsBrightness => false;

  bool get hdrOffered => _os == TargetPlatform.windows || _os == TargetPlatform.linux;

  bool get refreshMatchOffered => _os == TargetPlatform.windows || _os == TargetPlatform.android;

  bool get engineDrawsSubtitles => true;

  bool get stylesSubtitlesPerVideo => false;

  /// The engine's own queue settles the order (levelling and stereo turn passthrough off).
  Future<void> applySound({required int delayMs, required String channels, required bool levelling, required bool passthrough, required bool hdr}) async {
    await setAudioDelay(delayMs);
    await _safe(() => _player.setAudioChannelLimit(_channelLimit(channels), centerBoostDb: 0, normalize: true));
    await _safe(() => _player.setAudioNormalization(levelling));
    await _safe(() => _player.setAudioPassthrough(passthrough));
    // Linux keeps HDR off until asked; "yes" only allows it, sent as HDR when the desktop and screen take it.
    if (hdrOffered) await _safe(() => _player.setProperty('hdr-enabled', hdr ? 'yes' : 'no'));
  }

  Future<void> setAudioDelay(int ms) => _safe(() => _player.setProperty('audio-delay', (ms / 1000).toStringAsFixed(3)));

  static pz.AudioChannelLimit _channelLimit(String id) => switch (id) {
    'surround51' => pz.AudioChannelLimit.surround51,
    'stereo' => pz.AudioChannelLimit.stereo,
    _ => pz.AudioChannelLimit.original,
  };

  Future<void> setBrightness(int percent) async {}

  Future<void> applyPicture({required pz.Upscaler upscaler, required bool ambient, double? videoAspect}) async {}

  Future<void> setZoom(int percent) async {
    // Apple scales its video layer; elsewhere mpv zooms (video-zoom is log2).
    await _safe(() => _player.setVideoZoom(percent / 100));
    if (!_apple) await _safe(() => _player.setProperty('video-zoom', (math.log(percent / 100) / math.ln2).toStringAsFixed(4)));
  }

  final _shapeSent = <String, String>{};

  /// Media3's picture frame first, then mpv's properties, which Media3's plugin also reads the forced shape from.
  Future<void> applyShape(PictureShape shape, {Size? box, required int zoomPercent, bool fresh = false}) async {
    if (fresh) _shapeSent.clear();
    final want = {
      'fit': '${shape.boxFit}',
      'video-aspect-override': shape.aspectOverride(box),
      'panscan': shape.panscan,
      'sub-ass-force-margins': shape.forceMargins(zoomPercent: zoomPercent) ? 'yes' : 'no',
    };
    for (final MapEntry(:key, :value) in want.entries) {
      if (_shapeSent[key] == value) continue;
      _shapeSent.remove(key); // (a write that fails is tried again next time)
      try {
        if (key == 'fit') {
          await _player.setBoxFitMode(shape.boxFit);
        } else {
          await _player.setProperty(key, value);
        }
        _shapeSent[key] = value;
      } catch (_) {}
    }
  }

  Future<void> snapshot(String path) => _player.command(['screenshot-to-file', path, 'subtitles']);

  double _subPos = 100;

  Future<void> applySubtitleStyle() async {
    if (!engineDrawsSubtitles) return;
    await SubtitleStyle.apply(_player);
    // apply() put sub-pos back to its resting place: the next [placeSubtitles] writes it again.
    _subPos = -1;
  }

  /// Only a change is written, and only the last of a frame's.
  void placeSubtitles(double pos) {
    if (!engineDrawsSubtitles) return;
    final p = pos.clamp(40.0, 100.0).roundToDouble();
    if (p == _subPos) return;
    _subPos = p;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_subPos != p) return;
      unawaited(_safe(() => _player.setProperty('sub-pos', p.toStringAsFixed(0))));
    });
  }

  bool _displayTried = false; // once per video

  int get _fpsTries => 1;

  void newVideo() => _displayTried = false;

  Future<void> matchDisplay({required bool fullscreen, required ({Duration duration, int width, int height})? Function() video}) async {
    if (_displayTried) return;
    if (_os == TargetPlatform.windows && !fullscreen) return;
    _displayTried = true;
    var fps = 0.0;
    for (var tries = 0; tries < _fpsTries && fps <= 0; tries++) {
      if (tries > 0) await Future<void>.delayed(const Duration(seconds: 1));
      if (video() == null) return;
      String? raw;
      try {
        raw = await _player.getProperty('container-fps');
      } catch (_) {}
      fps = double.tryParse(raw ?? '') ?? 0;
    }
    final now = video();
    if (now == null || fps <= 0) return;
    await _display.match(fps: fps, duration: now.duration, width: now.width, height: now.height);
  }

  Future<void> restoreDisplay() => _display.restore();
}

class _MpvSettings extends EngineSettings {
  _MpvSettings(super.player, super.os, super.display) : super._();

  late final _effects = pz.PictureEffects(_player);

  @override
  bool get shadersOffered => true;

  @override
  bool get snapshotOffered => true;

  @override
  bool get adjustsBrightness => true;

  /// Mostly gamma, so black bars stay black.
  @override
  Future<void> setBrightness(int percent) async {
    final b = percent.clamp(50, 200);
    final gamma = ((b - 100) * .5).round().clamp(-50, 50);
    final bright = b < 100 ? ((b - 100) * .2).round() : 0;
    try {
      await _player.setProperty('gamma', '$gamma');
      await _player.setProperty('brightness', '$bright');
    } catch (_) {}
  }

  @override
  Future<void> applyPicture({required pz.Upscaler upscaler, required bool ambient, double? videoAspect}) =>
      _effects.apply(upscaler: upscaler, ambient: ambient, videoAspect: videoAspect);
}

class _Media3Settings extends EngineSettings {
  _Media3Settings(super.player, super.os, super.display) : super._();

  @override
  List<(String, String)> get channelOptions => const [('original', 'Original'), ('stereo', 'Stereo')];

  @override
  String channelShown(String id) => id == 'surround51' ? 'original' : id;

  @override
  bool get stylesSubtitlesPerVideo => true;

  /// Media3 works the rate out from frames shown, so it's asked again for a few seconds.
  @override
  int get _fpsTries => 6;
}

class _TvSettings extends EngineSettings {
  _TvSettings(super.player, super.os, super.display) : super._();

  @override
  bool get soundOffered => false;

  /// It says it is Linux; its player and panel do HDR by themselves.
  @override
  bool get hdrOffered => false;

  @override
  bool get refreshMatchOffered => false;

  @override
  bool get engineDrawsSubtitles => false;

  @override
  Future<void> applySound({required int delayMs, required String channels, required bool levelling, required bool passthrough, required bool hdr}) async {}

  @override
  Future<void> setAudioDelay(int ms) async {}

  @override
  Future<void> setZoom(int percent) => EngineSettings._safe(() => _player.setVideoZoom(percent / 100));

  @override
  int get _fpsTries => 6;
}
