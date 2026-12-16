// The player's picture, sound and display settings as its engine takes them: one adapter for
// each kind of engine (mpv, Android's Media3, a TV's own player), so the page asks what is
// offered and hands the settings over without knowing which engine plays.
import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/scheduler.dart';

import '../../data/subtitles/subtitle_style.dart';
import '../../mpv/mpv.dart' as pz;
import 'picture_shape.dart';

/// What the player's picture, sound and display settings become on its engine, and which of them
/// the engine offers at all. The page asks the getters what to show in its menus, and calls the
/// setters with the settings as they stand; each engine's adapter decides what that means:
///
/// - mpv (the desktop, Apple TV and phones, an Android TV set to mpv): everything, through its
///   properties and its shaders (upscaling, ambient lighting).
/// - Media3 (an Android TV): the sound and the picture's shape as mpv's properties, which its
///   plugin takes or keeps for the mpv it may hand a video to; no shaders, no snapshot, no 5.1
///   limit, and a dimmer picture is a shade the page draws.
/// - a TV's own player (an LG TV's, a Samsung TV's): none of the sound (the TV decodes or passes
///   it on as its own settings say), and it draws no subtitles of a file (the app does).
///
/// Made once per player ([PlayerController.engineSettings]); [os] (the host system) and
/// [display] can be handed in for a test.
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

  // ── what is offered ──

  /// Audio sync, the channel limit, levelling and passthrough (the Audio tab's sound rows).
  bool get soundOffered => true;

  /// The channel limits offered, as Settings keeps them with their labels.
  List<(String, String)> get channelOptions => const [('original', 'Original'), ('surround51', '5.1'), ('stereo', 'Stereo')];

  /// The channel limit [id] (Settings') as this engine plays it.
  String channelShown(String id) => id;

  /// Passthrough (Dolby and DTS sent on untouched): not on an iPhone or iPad.
  bool get passthroughOffered => _os != TargetPlatform.iOS;

  /// Upscaling and ambient lighting: mpv's shaders.
  bool get shadersOffered => false;

  /// Saving the frame showing as a picture.
  bool get snapshotOffered => false;

  /// The engine changes the picture's brightness itself, both ways. Otherwise dimming is a shade
  /// the page draws over the picture, and it can't be made brighter.
  bool get adjustsBrightness => false;

  /// Real HDR on an HDR screen, or mapped to SDR: Windows and Linux, where mpv is told.
  bool get hdrOffered => _os == TargetPlatform.windows || _os == TargetPlatform.linux;

  /// Switching the screen to the video's frame rate: Windows (full screen) and Android.
  bool get refreshMatchOffered => _os == TargetPlatform.windows || _os == TargetPlatform.android;

  /// The engine draws the subtitles, styled by Settings > Subtitles. Otherwise the app does,
  /// from the lines the engine hands over (caption_overlay.dart).
  bool get engineDrawsSubtitles => true;

  /// The engine takes its subtitle style only once a video is open: say it again on each one.
  bool get stylesSubtitlesPerVideo => false;

  // ── sound ──

  /// Lip-sync, channel limit, levelling, passthrough and HDR output, as the engine takes them.
  /// Its own queue settles the order (levelling and stereo turn passthrough off).
  Future<void> applySound({required int delayMs, required String channels, required bool levelling, required bool passthrough, required bool hdr}) async {
    await setAudioDelay(delayMs);
    await _safe(() => _player.setAudioChannelLimit(_channelLimit(channels), centerBoostDb: 0, normalize: true));
    await _safe(() => _player.setAudioNormalization(levelling));
    await _safe(() => _player.setAudioPassthrough(passthrough));
    // (Linux too: its player keeps HDR off until it is asked for, and was never asked. There
    // "yes" allows it: the picture is only sent as HDR when the desktop and the screen take it.)
    if (hdrOffered) await _safe(() => _player.setProperty('hdr-enabled', hdr ? 'yes' : 'no'));
  }

  /// Plays the sound [ms] later (earlier when negative).
  Future<void> setAudioDelay(int ms) => _safe(() => _player.setProperty('audio-delay', (ms / 1000).toStringAsFixed(3)));

  static pz.AudioChannelLimit _channelLimit(String id) => switch (id) {
    'surround51' => pz.AudioChannelLimit.surround51,
    'stereo' => pz.AudioChannelLimit.stereo,
    _ => pz.AudioChannelLimit.original,
  };

  // ── picture ──

  /// The picture's brightness in percent (100: as it comes), where [adjustsBrightness].
  Future<void> setBrightness(int percent) async {}

  /// The upscaler, and ambient lighting for a picture of [videoAspect], where [shadersOffered].
  Future<void> applyPicture({required pz.Upscaler upscaler, required bool ambient, double? videoAspect}) async {}

  /// Zooms the picture to [percent].
  Future<void> setZoom(int percent) async {
    // Apple scales its video layer; everywhere else mpv zooms (video-zoom is log2)
    await _safe(() => _player.setVideoZoom(percent / 100));
    if (!_apple) await _safe(() => _player.setProperty('video-zoom', (math.log(percent / 100) / math.ln2).toStringAsFixed(4)));
  }

  /// What the engine was last given of the shape, so a size change or a new file writes only
  /// what changed.
  final _shapeSent = <String, String>{};

  /// Tells the engine the picture's [shape] in [box], as upstream's player does: Media3's picture
  /// frame first, then mpv's properties (which Media3's plugin also takes the forced shape from,
  /// and keeps for the mpv it may hand the video to). [fresh]: a new file is open, so everything
  /// is said again.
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

  /// Saves the frame showing, with its subtitles, as a PNG at [path], where [snapshotOffered].
  /// Throws when the engine couldn't.
  Future<void> snapshot(String path) => _player.command(['screenshot-to-file', path, 'subtitles']);

  // ── subtitles: their style and where they sit ──

  /// Where the subtitles sit (`sub-pos`, % of the height) as last written.
  double _subPos = 100;

  /// Settings > Subtitles as the engine's style for plain-text subtitles (SRT, VTT), where
  /// [engineDrawsSubtitles]. Styled ASS keeps its own look.
  Future<void> applySubtitleStyle() async {
    if (!engineDrawsSubtitles) return;
    await SubtitleStyle.apply(_player);
    // apply() put sub-pos back to its resting place: the next [placeSubtitles] writes it again
    _subPos = -1;
  }

  /// Puts the subtitles at [pos] (% of the height, kept between 40 and 100) after this frame,
  /// where [engineDrawsSubtitles]. Only a change is written, and only the last of a frame's.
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

  // ── the display's refresh rate ──

  bool _displayTried = false; // refresh-rate matching runs once per video

  /// How many times the frame rate is asked for, a second apart, before giving up.
  int get _fpsTries => 1;

  /// A new video, or matching asked for again (turned on, full screen again): the next
  /// [matchDisplay] tries once more.
  void newVideo() => _displayTried = false;

  /// Switches the screen to the frame rate of the video playing, once per video (see [newVideo]),
  /// and on Windows only in [fullscreen]. [video] says what is playing now, or null once it is no
  /// longer the video this was asked for (the page has gone, another one is loading).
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

  /// Puts the screen back the way it was.
  Future<void> restoreDisplay() => _display.restore();
}

/// mpv: everything, through its own properties and shaders.
class _MpvSettings extends EngineSettings {
  _MpvSettings(super.player, super.os, super.display) : super._();

  late final _effects = pz.PictureEffects(_player);

  @override
  bool get shadersOffered => true;

  @override
  bool get snapshotOffered => true;

  @override
  bool get adjustsBrightness => true;

  /// mpv draws it itself, on the GPU: mostly gamma, so black bars stay black, and a little
  /// brightness when dimming.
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

/// Android's Media3: mpv's sound and shape properties (its plugin takes them, and keeps them for
/// the mpv it may hand a video to), no shaders.
class _Media3Settings extends EngineSettings {
  _Media3Settings(super.player, super.os, super.display) : super._();

  /// (Media3 has no 5.1 limit: it plays that choice as Original)
  @override
  List<(String, String)> get channelOptions => const [('original', 'Original'), ('stereo', 'Stereo')];

  @override
  String channelShown(String id) => id == 'surround51' ? 'original' : id;

  /// Media3 styles its subtitles once a video is open.
  @override
  bool get stylesSubtitlesPerVideo => true;

  /// Media3 works the rate out from the frames it has shown: asked again for a few seconds.
  @override
  int get _fpsTries => 6;
}

/// A TV's own player (an LG TV's, a Samsung TV's): it fetches, decodes and shows the video
/// itself, with the TV's own sound settings, and hands subtitle lines over for the app to draw.
class _TvSettings extends EngineSettings {
  _TvSettings(super.player, super.os, super.display) : super._();

  @override
  bool get soundOffered => false;

  /// (it says it is Linux; its player and panel do HDR by themselves)
  @override
  bool get hdrOffered => false;

  @override
  bool get refreshMatchOffered => false;

  @override
  bool get engineDrawsSubtitles => false;

  /// It takes none of the sound settings: it decodes or sends the sound on as the TV's own sound
  /// settings say, and has no delay, channel limit or levelling to set.
  @override
  Future<void> applySound({required int delayMs, required String channels, required bool levelling, required bool passthrough, required bool hdr}) async {}

  @override
  Future<void> setAudioDelay(int ms) async {}

  /// It places and scales its own picture window: no mpv property to send.
  @override
  Future<void> setZoom(int percent) => EngineSettings._safe(() => _player.setVideoZoom(percent / 100));

  @override
  int get _fpsTries => 6;
}
