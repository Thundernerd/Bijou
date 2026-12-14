// Subtitle sync by ear must not cost the film its own download (2026-11-26).
// Listen to the smallest stream available and stop listening when playback buffers.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/playback/stream_proxy.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/source_utils.dart';
import 'package:vyse_tv/data/subtitles/sound_sync.dart';
import 'package:vyse_tv/mpv/mpv.dart' show Player;

import 'harness.dart';
import 't4_journeys_autosync_test.dart' show filmLines, retimed, srt;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);
  final own = filmLines(61, until: 1800);
  late FakeRoute route;
  late String file;
  setUp(() {
    PlayerEngine.debugOffered = true;
    Player.debugExoOnAnyPlatform = true;
    AppSettings.playerEngine.set('');
    file = srt(retimed(own, 2.4, 62));
    route = Bed.http.route;
    Bed.http.route = (method, uri) => switch (uri.host) {
      'files.test' => const FakeReply(206, [0, 0, 0, 0], type: 'video/mp4'),
      'subs.test' => FakeReply(200, utf8.encode(file), type: 'text/plain; charset=utf-8'),
      _ => route(method, uri),
    };
  });
  tearDown(() {
    PlayerEngine.debugOffered = null;
    Player.debugExoOnAnyPlatform = false;
    AppSettings.playerEngine.set('');
    Bed.streams = null;
    Bed.http.route = route;
    Bed.exoAnswers.clear();
  });

  /// What the listener's mpv was asked to open, oldest first.
  List<String> listenedTo() => [
    for (final c in Bed.audioCalls)
      if (c.startsWith('mpv_audio_listener command') && c.contains('loadfile')) RegExp(r'files\.test/([\w.]+)').firstMatch(c)?[1] ?? c,
  ];

  /// What Media3 was asked to open.
  List<String> opened() => [
    for (final c in Bed.exoCalls)
      if (c.startsWith('open ')) RegExp(r'files\.test/([\w.]+)').firstMatch(c)?[1] ?? c,
  ];

  /// Opens a film with a French subtitle file on, Media3 saying its picture is [width] wide, and
  /// plays it to half a minute in. Then [seconds] go by.
  Future<void> play(WidgetTester t, {required int width, required int height, int seconds = 12}) async {
    final film = Bed.freshTitle();
    WatchProgress.record(
      film,
      position: const Duration(seconds: 4),
      duration: const Duration(minutes: 100),
      subtitle: const {'id': 'fr-7', 'provider': 'OpenSubtitles', 'lang': 'fr', 'language': 'French', 'release': '', 'url': 'http://subs.test/ear.fr.srt', 'format': 'srt'},
    );
    Bed.exoAnswers['getStats'] = {'videoWidth': width, 'videoHeight': height};
    Bed.exoCalls.clear();
    Bed.audioCalls.clear();
    await Bed.openPlayer(t, media: film);
    // (the subtitle file is fetched and written to disk: real time)
    for (var i = 0; i < 30; i++) {
      await Bed.settle(t, rounds: 1);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await Bed.exoEvent(t, 'playback-restart'); // (Media3 shows a frame, and is asked the picture's size)
    await Bed.exoProperty(t, 'duration', 1800.0);
    await Bed.exoProperty(t, 'pause', false);
    await Bed.exoProperty(t, 'paused-for-cache', false);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    await Bed.exoProperty(t, 'time-pos', 30.0);
    for (var i = 0; i < seconds; i++) {
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
  }

  Future<void> close(WidgetTester t) async {
    await Bed.closePlayer(t);
    t.takeException(); // (progress saved as the page goes: see t4_journeys_autosync_test.dart)
    await t.pump(const Duration(seconds: 31));
  }

  testWidgets('a 4K link whose server also has a 480p version: the 4K plays, and the 480p is what is listened to', (t) async {
    Bed.streams = [
      FoundStream(
        url: 'http://files.test/film.2160.mp4',
        type: 'mp4',
        quality: '3840x2160',
        qualities: [
          (label: '4K', url: 'http://files.test/film.2160.mp4'),
          (label: '1080p', url: 'http://files.test/film.1080.mp4'),
          (label: '480p', url: 'http://files.test/film.480.mp4'),
        ],
      ),
    ];
    await play(t, width: 3840, height: 2160);
    expect(opened().first, 'film.2160.mp4', reason: "the link's own size plays first, not 1080p: ${opened()}");
    expect(listenedTo(), isNotEmpty, reason: 'the listener: ${Bed.audioCalls.take(8)}');
    expect(listenedTo().toSet(), {'film.480.mp4'}, reason: 'never the 4K one');
    await close(t);
  }, variant: tv);

  testWidgets('a 4K stream with no smaller version, on a TV: not listened to at all', (t) async {
    Bed.streams = [
      FoundStream(url: 'http://files.test/film.2160.mp4', type: 'mp4'),
    ];
    await play(t, width: 3840, height: 2160, seconds: 20);
    expect(opened(), ['film.2160.mp4']);
    expect(listenedTo(), isEmpty, reason: 'it would take as much again as the film itself');
    expect(Bed.audioCalls.where((c) => c.startsWith('mpv_audio_listener')), isEmpty, reason: "the listener's player is never even made");
    await close(t);
  }, variant: tv);

  testWidgets('a 1080p stream on a TV is listened to, until the film has to stop to load: then never again for that film', (t) async {
    Bed.streams = [
      FoundStream(url: 'http://files.test/film.1080.mp4', type: 'mp4'),
    ];
    await play(t, width: 1920, height: 1080);
    expect(listenedTo(), ['film.1080.mp4'], reason: 'the first stretch is being fetched: ${Bed.audioCalls.take(8)}');
    // (the page tells a stop to load from a seek's own loading by the real clock: three seconds)
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3200)));
    await Bed.exoProperty(t, 'paused-for-cache', true); // the film stops to load
    await Bed.settle(t, rounds: 2);
    expect(Bed.audioCalls.where((c) => c.startsWith('mpv_audio_listener dispose')), hasLength(1), reason: 'the listener lets go at once');
    await Bed.exoProperty(t, 'paused-for-cache', false);
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(listenedTo(), ['film.1080.mp4'], reason: 'and does not start again');
    await close(t);
  }, variant: tv);

  // ── the pieces ──

  test('the smallest version of a stream, by size and then by bitrate', () {
    const v4k = StreamVariant(url: 'a', name: '4K'), v1080 = StreamVariant(url: 'b', name: '1080p'), v480 = StreamVariant(url: 'c', name: '480p');
    expect(StreamVariant.lightest(const [v4k, v1080, v480])?.url, 'c');
    expect(StreamVariant.lightest(const [v480, v4k])?.url, 'c');
    expect(
      StreamVariant.lightest(const [StreamVariant(url: 'hi', width: 1280, height: 720, bandwidth: 4000000), StreamVariant(url: 'lo', width: 1280, height: 720, bandwidth: 2000000)])?.url,
      'lo',
    );
    expect(StreamVariant.lightest(const [StreamVariant(url: 'x', name: 'Auto')]), isNull, reason: 'a name that is not a size says nothing');
    expect((StreamVariant.linesOf('4K'), StreamVariant.linesOf('1080p'), StreamVariant.linesOf('Auto')), (2160, 1080, 0));
  });

  test('on a TV nothing taller than 1080p is listened to; elsewhere anything is', () {
    expect(tooHeavyToHear(lines: 2160, tv: true), isTrue);
    expect(tooHeavyToHear(lines: 1440, tv: true), isTrue);
    expect(tooHeavyToHear(lines: 1080, tv: true), isFalse);
    expect(tooHeavyToHear(lines: 0, tv: true), isFalse, reason: 'a size not known yet is not held against it');
    expect(tooHeavyToHear(lines: 2160, tv: false), isFalse, reason: 'a phone or a PC has the room');
  });
}
