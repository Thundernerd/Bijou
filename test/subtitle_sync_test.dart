// The automatic subtitle sync (lib/screens/player/subtitle_sync.dart) through its own interface,
// on a PlayerController with a fake engine, a fake index reader and a fake sound listener, on
// the test's clock: a file timed by the video's index, a run that a newer one replaces, Undo,
// listening that gives way to the film loading, and the timing you set yourself.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/data/subtitles/auto_sync.dart' show Span;
import 'package:vyse_tv/data/subtitles/mkv_subtitle_index.dart';
import 'package:vyse_tv/data/subtitles/sound_listener.dart';
import 'package:vyse_tv/data/subtitles/sound_sync.dart' show Heard;
import 'package:vyse_tv/data/subtitles/subtitles.dart' as sub;
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/stream_opener.dart';
import 'package:vyse_tv/screens/player/subtitle_sync.dart';
import 'package:vyse_tv/screens/player/subtitle_sync_panel.dart' show SyncCue;

import 'fake_player.dart';

/// A made-up film's lines, from 4 s to [until]: a line of 1 to 3.5 s, then a pause.
List<Span> filmLines(int seed, {double until = 1800}) {
  final rnd = math.Random(seed);
  final out = <Span>[];
  var t = 4.0;
  while (t < until) {
    final d = 1 + rnd.nextDouble() * 2.5;
    out.add((t, t + d));
    t += d + const [.1, .2, .4, .8, 1.5, 3, 6][rnd.nextInt(7)];
  }
  return out;
}

/// [film]'s lines as a downloaded file has them: [shift] seconds early.
List<SyncCue> fileOf(List<Span> film, double shift) => [for (final (a, b) in film) SyncCue(a - shift, b - shift, 'Une ligne')];

/// The video's own English track, as its file's index keeps it.
MkvSubtitleTrack indexed(List<Span> film) =>
    MkvSubtitleTrack(number: 2, codec: 'S_TEXT/UTF8', lang: 'eng', name: '', forced: false, hearingImpaired: false, lines: film, timed: true);

/// The speech heard in 45 s of [film] from [at]: speech where it has a line.
Heard heard(List<Span> film, double at) {
  final out = Uint8List(4500);
  for (var i = 0; i < out.length; i++) {
    final t = at + i / 100;
    out[i] = film.any((l) => l.$1 <= t && t < l.$2) ? 1 : 0;
  }
  return Heard(at, out);
}

/// Reads the index as the test says: each read waits for the test to answer it.
class FakeIndex {
  final reads = <Completer<List<MkvSubtitleTrack>?>>[];

  Future<List<MkvSubtitleTrack>?> read(String url, {Map<String, String> headers = const {}}) {
    final c = Completer<List<MkvSubtitleTrack>?>();
    reads.add(c);
    return c.future;
  }
}

/// A sound listener that hears what the test says, when it says it.
class FakeEar implements SoundListener {
  final asked = <(double, Completer<Heard?>)>[];
  int stops = 0;

  @override
  void stop() => stops++;

  @override
  Future<Heard?> hear(String url, Map<String, String> headers, double at, {double length = 45}) {
    final c = Completer<Heard?>();
    asked.add((at, c));
    return c.future;
  }
}

/// The screen a stream is opened on, as far as a direct file needs one.
class FakeHost implements StreamHost {
  @override
  bool get alive => true;

  @override
  void changed() {}

  @override
  Future<void> prepare() async {}

  @override
  Future<void> load(pz.Media media, {bool play = true, Duration timelineOffset = Duration.zero}) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('FakeHost: ${invocation.memberName}');
}

final film = Media.fromJson({'id': 1, 'title': 'A Film', 'release_date': '2020-01-01'}, tv: false);
final src = StreamSource(url: 'http://files.test/film.mkv', server: 'A', quality: '1080p', referrer: '', userAgent: '', hls: false);
const french = sub.SubtitleTrack(id: 'fr-1', provider: 'OpenSubtitles', lang: 'fr', language: 'French', release: '', url: 'http://subs.test/film.fr.srt', format: 'srt');

void main() {
  late FakePlayer engine;
  late FakeIndex index;
  late FakeEar ear;
  late PlayerController c;
  late List<SyncNews> news;
  var now = DateTime(2026, 12, 16, 20);
  final own = filmLines(21);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WatchProgress.entries.value = const [];
    AppSettings.autoSyncSubtitles.set(true);
    AppSettings.subtitleSyncMemory.set('{}');
    now = DateTime(2026, 12, 16, 20);
    engine = FakePlayer();
    index = FakeIndex();
    ear = FakeEar();
  });

  tearDown(() {
    if (!c.disposed) c.dispose();
  });

  void syncTest(String name, Future<void> Function() body) => test(name, () => withClock(Clock(() => now), body));

  /// A film opened on a direct file and playing, 30 minutes long, at [at].
  Future<void> playing({Duration at = const Duration(minutes: 1)}) async {
    c = PlayerController(fullScreen: true, media: film, player: engine, ear: ear, readSubtitleIndex: index.read);
    news = [];
    c.sync.news.listen(news.add);
    c.startLoad();
    c.found(src);
    c.stream.host = FakeHost();
    await c.stream.open(src);
    engine
      ..durationController.add(const Duration(minutes: 30))
      ..bufferingController.add(false)
      ..playingController.add(true)
      ..positionController.add(at);
    await pumpEventQueue();
    expect(c.started, isTrue);
  }

  /// The French file put on, its lines [cues] (as the page does once it is handed to the engine).
  void putOn(List<SyncCue> cues, {sub.SubtitleTrack track = french}) {
    c.sync.newFile(track.url);
    c
      ..activeSubTrack = track
      ..subPath = '/tmp/film.fr.srt'
      ..cues = cues;
    c.sync.fileOn();
  }

  String? delay() => engine.props['sub-delay'];

  syncTest("a file 2.4 s early is timed by the video's index: the delay is set, said once, and kept as the film plays", () async {
    await playing();
    putOn(fileOf(own, 2.4));
    expect(c.sync.note, "Reading the video's own subtitles…");
    expect(c.sync.canSyncNow, isFalse, reason: 'it is at work');

    index.reads.single.complete([indexed(own)]);
    await pumpEventQueue(times: 200);
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20)); // (fitted on another isolate)
    }

    expect(c.subOffset, closeTo(2.4, .05));
    expect(double.parse(delay()!), closeTo(2.4, .05));
    expect(c.sync.autoOffset, c.subOffset);
    expect(c.sync.timedIt, isTrue, reason: 'remembered as the automatic sync\'s');
    expect(c.subMemo?['autoSync'], isTrue);
    expect(c.sync.note, startsWith("Synced by the video's own subtitles (+2."));
    expect(c.sync.canUndo, isTrue);
    expect(news.map((n) => n.say), [startsWith('Subtitles synced to the video (+2.')]);

    final sets = engine.sets.length;
    engine.positionController.add(const Duration(minutes: 5));
    await pumpEventQueue();
    expect(engine.sets, hasLength(sets), reason: 'the same delay: nothing new to say');
    expect(news, hasLength(1));
  });

  syncTest('a run a newer one has replaced is dropped when it answers late', () async {
    await playing();
    putOn(fileOf(own, 2.4));
    final first = index.reads.single;

    // another file, 1 s late, put on before the first read answered
    putOn(fileOf(own, -1), track: const sub.SubtitleTrack(id: 'fr-2', provider: 'OpenSubtitles', lang: 'fr', language: 'French', release: 'other', url: 'http://subs.test/other.fr.srt', format: 'srt'));
    expect(index.reads, hasLength(2), reason: 'the video is read again for the new file');

    first.complete([indexed(own)]);
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(delay(), isNull, reason: 'the first run is no longer the newest: its answer is dropped');
    expect(c.subOffset, 0);

    index.reads.last.complete([indexed(own)]);
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.subOffset, closeTo(-1, .05));
  });

  syncTest('Undo puts back the timing the file had, and only Sync now times it again', () async {
    await playing();
    putOn(fileOf(own, 2.4));
    index.reads.single.complete([indexed(own)]);
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.subOffset, closeTo(2.4, .05));

    c.sync.undo();

    expect(c.subOffset, 0);
    expect(delay(), '0.000');
    expect(c.sync.autoOffset, isNull);
    expect(c.sync.canUndo, isFalse);
    expect(c.sync.note, 'Undone. Sync now to time it again');
    expect(c.sync.canSyncNow, isTrue);
    engine.positionController.add(const Duration(minutes: 6));
    await pumpEventQueue();
    expect(c.subOffset, 0, reason: 'the fit is no longer followed');

    c.sync.syncNow();
    expect(index.reads, hasLength(2), reason: 'timed again from the start');
  });

  syncTest('by ear: the film stopping to load while its sound is heard ends the listening for this video', () async {
    await playing();
    putOn(fileOf(own, 2.4));
    index.reads.single.complete(null); // (no index: by ear)
    for (var i = 0; i < 50 && ear.asked.isEmpty; i++) {
      await pumpEventQueue();
    }
    expect(ear.asked, hasLength(1), reason: 'a first stretch is being heard');
    expect(c.sync.note, startsWith('Listening to the dialogue (1 of '));

    // a seek's own loading is not the film stalling
    c.holdAt(const Duration(minutes: 2));
    engine.bufferingController.add(true);
    await pumpEventQueue();
    expect(c.sync.note, startsWith('Listening to the dialogue (1 of '));

    final stops = ear.stops;
    now = now.add(const Duration(seconds: 5));
    engine.bufferingController.add(true);
    await pumpEventQueue();

    expect(ear.stops, stops + 1, reason: 'the stretch being decoded is let go');
    expect(c.sync.note, 'Stopped while the film loaded. Sync now to try again');
    expect(c.sync.canSyncNow, isTrue);

    ear.asked.single.$2.complete(heard(own, ear.asked.single.$1));
    await pumpEventQueue();
    expect(ear.asked, hasLength(1), reason: 'nothing more is listened to');
    expect(delay(), isNull);
  });

  syncTest('by ear: two stretches heard are enough to time it', () async {
    await playing();
    putOn(fileOf(own, 2.4));
    index.reads.single.complete(null);
    for (var k = 0; k < 2; k++) {
      for (var i = 0; i < 50 && ear.asked.length <= k; i++) {
        await pumpEventQueue();
      }
      final (at, answer) = ear.asked[k];
      answer.complete(heard(own, at));
    }
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(c.subOffset, closeTo(2.4, .1));
    expect(c.sync.note, startsWith('Synced by the dialogue'));
    expect(ear.asked, hasLength(2));
  });

  syncTest('a timing you set yourself comes first: the file is not timed, and the panel\'s timing is yours', () async {
    await playing();
    c.sync.byHand(-1.2);
    expect(c.subOffset, -1.2);
    expect(delay(), '-1.200');
    putOn(fileOf(own, 2.4));
    expect(index.reads, isEmpty);
    expect(c.sync.note, 'Your own timing comes first. Sync now to replace it');
  });

  syncTest("a new file drops the delay the automatic sync set for the one before, not yours", () async {
    await playing();
    putOn(fileOf(own, 2.4));
    index.reads.single.complete([indexed(own)]);
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final auto = c.subOffset;
    c.sync.newFile(french.url);
    expect(c.subOffset, auto, reason: 'the same file keeps it');

    c.sync.newFile('http://subs.test/new.fr.srt');
    expect(c.subOffset, 0);
    expect(delay(), '0.000');
    expect(c.sync.autoOffset, isNull);

    c.sync.byHand(2);
    c.sync.newFile('http://subs.test/newer.fr.srt');
    expect(c.subOffset, 2);
  });

  syncTest('a subtitle that came with the video is never timed, and a delay the sync set leaves with the file', () async {
    await playing();
    putOn(fileOf(own, 2.4));
    index.reads.single.complete([indexed(own)]);
    for (var i = 0; i < 100 && delay() == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    c.activeSubTrack = const sub.SubtitleTrack(id: 'builtin-1', provider: 'Built in', lang: 'en', language: 'English', release: '', url: 'mpv-sid:1', format: 'srt');
    c.sync.leaveAlone();
    expect(c.subOffset, 0);
    expect(c.sync.note, 'Not for built-in subtitles: they came timed for this video');
  });
}
