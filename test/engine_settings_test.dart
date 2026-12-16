// EngineSettings (lib/screens/player/engine_settings.dart) through its interface: the picture,
// sound and display settings as each engine takes them (mpv's properties, written to the fake
// engine), what Media3 and a TV's own player don't offer, and refresh-rate matching once per
// video.
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/engine_settings.dart';
import 'package:vyse_tv/screens/player/picture_shape.dart';

import 'fake_player.dart';

/// The fake engine, saying it is another kind of engine.
class _Engine extends FakePlayer {
  _Engine(this.playerType);

  @override
  final String playerType;
}

/// The screen: counts the frame rates it is asked to match.
class _Screen extends pz.DisplayMatch {
  _Screen(super.player);

  final matched = <double>[];
  var restored = 0;

  @override
  Future<bool> match({required double fps, required Duration duration, int width = 0, int height = 0}) async {
    matched.add(fps);
    return true;
  }

  @override
  Future<void> restore() async => restored++;
}

Future<void> _sound(EngineSettings s, {int delayMs = 250, String channels = 'stereo', bool hdr = true}) =>
    s.applySound(delayMs: delayMs, channels: channels, levelling: true, passthrough: false, hdr: hdr);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mpv', () {
    late FakePlayer engine;
    setUp(() => engine = FakePlayer());

    EngineSettings on(TargetPlatform os) => EngineSettings(engine, os: os);

    test('offers everything', () {
      final s = on(TargetPlatform.linux);
      expect(s.soundOffered, isTrue);
      expect(s.shadersOffered, isTrue);
      expect(s.snapshotOffered, isTrue);
      expect(s.adjustsBrightness, isTrue);
      expect(s.engineDrawsSubtitles, isTrue);
      expect(s.stylesSubtitlesPerVideo, isFalse);
      expect([for (final (id, _) in s.channelOptions) id], ['original', 'surround51', 'stereo']);
      expect(s.channelShown('surround51'), 'surround51');
    });

    test('zoom reaches mpv as video-zoom (log2), and the video layer as its scale', () async {
      await on(TargetPlatform.linux).setZoom(150);
      expect(engine.props['video-zoom'], '0.5850');
      expect(engine.sets, contains('zoom=1.5'));
      await on(TargetPlatform.windows).setZoom(50);
      expect(engine.props['video-zoom'], '-1.0000');
    });

    test('on Apple only the video layer is scaled (video-zoom would cost HDR)', () async {
      await on(TargetPlatform.macOS).setZoom(150);
      await on(TargetPlatform.iOS).setZoom(120);
      expect(engine.props, isNot(contains('video-zoom')));
      expect(engine.sets, ['zoom=1.5', 'zoom=1.2']);
    });

    test('brightness reaches mpv as gamma, and a little brightness when dimming', () async {
      final s = on(TargetPlatform.linux);
      await s.setBrightness(150);
      expect((engine.props['gamma'], engine.props['brightness']), ('25', '0'));
      await s.setBrightness(70);
      expect((engine.props['gamma'], engine.props['brightness']), ('-15', '-6'));
      await s.setBrightness(300); // (kept to 200%)
      expect((engine.props['gamma'], engine.props['brightness']), ('50', '0'));
    });

    test('the sound reaches mpv: audio-delay in seconds, the channel limit, levelling and passthrough', () async {
      await _sound(on(TargetPlatform.android));
      expect(engine.sets, ['audio-delay=0.250', 'channels=stereo', 'levelling=true', 'passthrough=false']);
      engine.sets.clear();
      await on(TargetPlatform.android).setAudioDelay(-1200);
      expect(engine.sets, ['audio-delay=-1.200']);
    });

    test('HDR output is told on Windows and Linux only', () async {
      await _sound(on(TargetPlatform.windows));
      expect(engine.props['hdr-enabled'], 'yes');
      await _sound(on(TargetPlatform.linux), hdr: false);
      expect(engine.props['hdr-enabled'], 'no');
      engine.props.clear();
      for (final os in [TargetPlatform.android, TargetPlatform.macOS, TargetPlatform.iOS]) {
        await _sound(on(os));
        expect(on(os).hdrOffered, isFalse);
      }
      expect(engine.props, isNot(contains('hdr-enabled')));
    });

    test('passthrough and refresh matching are offered where the system has them', () {
      expect(on(TargetPlatform.iOS).passthroughOffered, isFalse);
      expect(on(TargetPlatform.macOS).passthroughOffered, isTrue);
      expect([for (final os in TargetPlatform.values) if (on(os).refreshMatchOffered) os], [TargetPlatform.android, TargetPlatform.windows]);
    });

    test('the shape is written once until it changes, and all again for a new file', () async {
      final s = on(TargetPlatform.linux);
      await s.applyShape(PictureShape.fill, zoomPercent: 100);
      expect(engine.sets, ['fit=1', 'video-aspect-override=no', 'panscan=1.0', 'sub-ass-force-margins=yes']);
      engine.sets.clear();
      await s.applyShape(PictureShape.fill, zoomPercent: 100);
      expect(engine.sets, isEmpty);
      await s.applyShape(PictureShape.wide, zoomPercent: 100);
      expect(engine.sets, ['fit=0', 'video-aspect-override=16:9', 'panscan=0', 'sub-ass-force-margins=no']);
      engine.sets.clear();
      await s.applyShape(PictureShape.wide, zoomPercent: 100, fresh: true);
      expect(engine.sets, hasLength(4));
    });
  });

  group('not offered on another engine', () {
    for (final type in ['exoplayer', 'webos', 'tizen']) {
      test('$type: no shaders, no snapshot, and the picture is not made brighter', () async {
        final engine = _Engine(type);
        final s = EngineSettings(engine, os: TargetPlatform.android);
        expect(s.shadersOffered, isFalse);
        expect(s.snapshotOffered, isFalse);
        expect(s.adjustsBrightness, isFalse);
        await s.setBrightness(150);
        await s.applyPicture(upscaler: pz.Upscaler.nvscaler, ambient: true, videoAspect: 16 / 9);
        expect(engine.sets, isEmpty);
      });
    }

    test('Media3: no 5.1 limit (played as Original); the sound still goes as mpv properties for its plugin', () async {
      final engine = _Engine('exoplayer');
      final s = EngineSettings(engine, os: TargetPlatform.android);
      expect(s.soundOffered, isTrue);
      expect([for (final (id, _) in s.channelOptions) id], ['original', 'stereo']);
      expect(s.channelShown('surround51'), 'original');
      expect(s.channelShown('stereo'), 'stereo');
      expect(s.engineDrawsSubtitles, isTrue);
      expect(s.stylesSubtitlesPerVideo, isTrue);
      await _sound(s, delayMs: 100);
      expect(engine.sets, ['audio-delay=0.100', 'channels=stereo', 'levelling=true', 'passthrough=false']);
      engine.sets.clear();
      await s.setZoom(150);
      expect(engine.sets, ['zoom=1.5', 'video-zoom=0.5850']);
    });

    for (final type in ['webos', 'tizen']) {
      test('$type: none of the sound, no HDR or refresh switch, and the app draws the subtitles', () async {
        final engine = _Engine(type);
        // (a webOS or Tizen TV says it is Linux)
        final s = EngineSettings(engine, os: TargetPlatform.linux);
        expect(s.soundOffered, isFalse);
        expect(s.hdrOffered, isFalse);
        expect(s.refreshMatchOffered, isFalse);
        expect(s.engineDrawsSubtitles, isFalse);
        await _sound(s);
        await s.setAudioDelay(300);
        await s.applySubtitleStyle();
        expect(engine.sets, isEmpty);
        await s.setZoom(150);
        expect(engine.sets, ['zoom=1.5'], reason: 'it scales its own picture window');
      });
    }
  });

  group('refresh-rate matching', () {
    late FakePlayer engine;
    late _Screen screen;
    ({Duration duration, int width, int height})? playing() => (duration: const Duration(minutes: 90), width: 1920, height: 1080);

    setUp(() {
      engine = FakePlayer()..props['container-fps'] = '23.976';
      screen = _Screen(engine);
    });

    test('runs once per video', () async {
      final s = EngineSettings(engine, os: TargetPlatform.android, display: screen);
      await s.matchDisplay(fullscreen: false, video: playing);
      await s.matchDisplay(fullscreen: false, video: playing);
      expect(screen.matched, [23.976]);
      s.newVideo();
      await s.matchDisplay(fullscreen: false, video: playing);
      expect(screen.matched, [23.976, 23.976]);
      await s.restoreDisplay();
      expect(screen.restored, 1);
    });

    test('on Windows only in full screen, and not counted as tried before', () async {
      final s = EngineSettings(engine, os: TargetPlatform.windows, display: screen);
      await s.matchDisplay(fullscreen: false, video: playing);
      expect(screen.matched, isEmpty);
      await s.matchDisplay(fullscreen: true, video: playing);
      expect(screen.matched, [23.976]);
    });

    test('not for a video that is no longer playing, nor without a frame rate', () async {
      final s = EngineSettings(engine, os: TargetPlatform.android, display: screen);
      await s.matchDisplay(fullscreen: true, video: () => null);
      expect(screen.matched, isEmpty);
      s.newVideo();
      engine.props.remove('container-fps');
      await s.matchDisplay(fullscreen: true, video: playing);
      expect(screen.matched, isEmpty);
    });
  });
}
