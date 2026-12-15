// PlayerController (lib/screens/player/player_controller.dart) through its actions, with a fake
// engine handed in and no widget tree: a load, a failure, moving to another episode, the
// subtitle timing, and leaving.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/playback_failure.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/data/subtitles/subtitles.dart' as sub;
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

/// An engine that plays nothing and counts what it was asked.
class FakePlayer implements pz.Player {
  int stops = 0;
  int disposes = 0;

  @override
  String get playerType => 'fake';

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async => disposes++;

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('FakePlayer: ${invocation.memberName}');
}

final show = Media.fromJson({'id': 2, 'name': 'A Show', 'first_air_date': '2021-01-01'}, tv: true);
final film = Media.fromJson({'id': 1, 'title': 'A Film', 'release_date': '2020-01-01'}, tv: false);

WatchEntry left(Media m, {int? season, int? episode, required int minute, int of = 40, Map<String, dynamic>? subtitle, double subDelay = 0}) =>
    WatchEntry(
      media: m,
      season: season,
      episode: episode,
      position: Duration(minutes: minute),
      duration: Duration(minutes: of),
      updated: DateTime(2026, 12, 1),
      subtitle: subtitle,
      subDelay: subDelay,
    );

void main() {
  late FakePlayer engine;
  late PlayerController c;
  late int notified;

  PlayerController controller(Media m, {PlayerEpisode? episode}) {
    final made = PlayerController(fullScreen: true, media: m, episode: episode, player: engine);
    notified = 0;
    made.addListener(() => notified++);
    return made;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WatchProgress.entries.value = const [];
    engine = FakePlayer();
  });

  tearDown(() {
    if (!c.disposed) c.dispose();
  });

  test('the engine handed in is the one it plays with', () {
    c = controller(film);
    expect(c.player, same(engine));
    expect(c.media3, isFalse);
    expect(c.notMpv, isFalse);
  });

  group('loading an episode', () {
    test('resets session state and picks the resume position from WatchProgress', () {
      WatchProgress.entries.value = [left(show, season: 1, episode: 3, minute: 12)];
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 3));
      // what an earlier load left behind
      c
        ..loadingSources = false
        ..started = true
        ..error = 'it broke'
        ..loadNote = 'Getting it…'
        ..sources = [StreamSource(url: 'https://x/a.m3u8', server: 'A', quality: '1080p', referrer: '', userAgent: '')]
        ..source = 0
        ..embeddedSid = '3'
        ..subsChosen = true
        ..subPath = '/tmp/a.srt'
        ..subsLoading = false
        ..addonSubs = [const sub.SubtitleTrack(id: 'a', provider: 'p', lang: 'en', language: 'English', release: '', url: 'u', format: 'srt')]
        ..subFailed.add('u')
        ..buffered.value = const Duration(minutes: 1);
      final before = c.loadId;

      final load = c.startLoad();

      expect(load.id, before + 1);
      expect(c.loadId, load.id);
      expect(load.viaNext, isFalse);
      expect(c.resumeAt, const Duration(minutes: 12));
      expect(engine.stops, 1, reason: 'what played before stops');
      expect(c.loadingSources, isTrue);
      expect(c.started, isFalse);
      expect(c.error, isNull);
      expect(c.loadNote, isNull);
      expect(c.sources, isEmpty);
      expect(c.embeddedSid, isNull);
      expect(c.subsChosen, isFalse);
      expect(c.subPath, isNull);
      expect(c.subsLoading, isTrue);
      expect(c.addonSubs, isEmpty);
      expect(c.subFailed, isEmpty);
      expect(c.buffered.value, Duration.zero);
      expect(notified, 1);
    });

    test('another episode than the one left starts from the top', () {
      WatchProgress.entries.value = [left(show, season: 1, episode: 3, minute: 12)];
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 4));
      c.startLoad();
      expect(c.resumeAt, isNull);
      expect(c.restoreSub, isNull);
    });

    test('a finished one starts from the top', () {
      WatchProgress.entries.value = [left(film, minute: 39)];
      c = controller(film);
      c.startLoad();
      expect(c.resumeAt, isNull);
    });

    test('a source switched mid-video carries on from where it was, once', () {
      WatchProgress.entries.value = [left(film, minute: 12)];
      c = controller(film);
      c.resumeOverride = const Duration(minutes: 30);
      c.startLoad();
      expect(c.resumeAt, const Duration(minutes: 30));
      expect(c.resumeOverride, isNull);
      c.startLoad();
      expect(c.resumeAt, const Duration(minutes: 12));
    });

    test('the subtitle you had comes back with its timing, and the auto-sync\'s stays its own', () {
      final had = {'url': 'https://subs/x.srt', 'lang': 'en', 'autoSync': true};
      WatchProgress.entries.value = [left(film, minute: 12, subtitle: had, subDelay: 1.5)];
      c = controller(film);
      c.startLoad();
      expect(c.restoreSub, had);
      expect(c.subOffset, 1.5);
      expect(c.autoOffset, 1.5);
      expect(c.autoOffsetFor, 'https://subs/x.srt');
    });

    test('Next is taken by the one load it was pressed for', () {
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 1));
      c.queue.pressNext();
      expect(c.startLoad().viaNext, isTrue);
      expect(c.queue.takeNextPress(), isFalse, reason: 'the load took it');
      expect(c.startLoad().viaNext, isFalse);
    });

    test('an older load is no longer current', () {
      c = controller(film);
      final first = c.startLoad().id;
      expect(c.current(first), isTrue);
      final second = c.startLoad().id;
      expect(c.current(first), isFalse);
      expect(c.current(second), isTrue);
    });
  });

  group('loading, errors and failures', () {
    test('a failure sets the error and notifies listeners', () {
      c = controller(film);
      c.startLoad();
      c.note('Getting it from Real-Debrid…');
      expect(c.loadNote, 'Getting it from Real-Debrid…');
      notified = 0;

      c.failed("Real-Debrid couldn't get this one. Try another source.");

      expect(c.error, "Real-Debrid couldn't get this one. Try another source.");
      expect(c.loadingSources, isFalse);
      expect(c.loadNote, isNull);
      expect(notified, 1);
    });

    test('the player giving up says why, until the error is cleared or replaced', () {
      c = controller(film);
      c.startLoad();
      c.buffering = true;
      const w = (title: 'No sound', why: "this device can't play this audio track", hint: 'Pick another source');

      c.showFailure(w);
      expect(c.error, PlaybackFailure.line(w));
      expect(c.failureNow, w);
      expect(c.loadingSources, isFalse);
      expect(c.buffering, isFalse);

      c.error = 'something else'; // (the next source's search says its own)
      expect(c.failureNow, isNull);

      c.showFailure(w);
      c.clearError();
      expect(c.error, isNull);
      expect(c.failureNow, isNull);
    });

    test('a picture that went leaves the loading as it was', () {
      c = controller(film);
      c.startLoad();
      c.buffering = true;
      const w = (title: 'No picture', why: "this device can't decode this video's picture", hint: 'Pick another source');
      c.showFailure(w, stopped: false);
      expect(c.failureNow, w);
      expect(c.loadingSources, isTrue);
      expect(c.buffering, isTrue);
    });

    test('the source found ends the search', () {
      c = controller(film);
      c.startLoad();
      final src = StreamSource(url: 'https://x/a.m3u8', server: 'A', quality: '1080p', referrer: '', userAgent: '');
      notified = 0;
      c.found(src);
      expect(c.sources, [src]);
      expect(c.source, 0);
      expect(c.loadingSources, isFalse);
      expect(notified, 1);
    });

    test('a page that has gone hears nothing more', () {
      c = controller(film);
      c.dispose();
      expect(engine.disposes, 1);
      c.failed('late');
      expect(notified, 0);
    });
  });

  group('subtitle timing', () {
    test('set by hand, it is yours: the auto-sync\'s delay is forgotten', () {
      c = controller(film);
      c
        ..autoOffset = .8
        ..subOffset = .8;
      c.subOffsetByHand(-1.2);
      expect(c.subOffset, -1.2);
      expect(c.autoOffset, isNull);
      expect(notified, 1);
    });

    test("a new file drops the auto-sync's delay set for the one before, not yours", () {
      c = controller(film);
      c
        ..autoOffset = .8
        ..autoOffsetFor = 'old'
        ..subOffset = .8;
      expect(c.dropAutoOffsetFor('old'), isFalse, reason: 'the same file keeps it');
      expect(c.dropAutoOffsetFor('new'), isTrue);
      expect(c.subOffset, 0);
      expect(c.autoOffset, isNull);

      c.subOffsetByHand(2);
      expect(c.dropAutoOffsetFor('newer'), isFalse);
      expect(c.subOffset, 2);
    });

    test('cleared, it says whether there was one', () {
      c = controller(film);
      expect(c.clearSubOffset(), isFalse);
      c.subOffset = 1;
      expect(c.clearSubOffset(), isTrue);
      expect(c.subOffset, 0);
    });
  });

  test('moving to another episode drops the card and the subtitle delay', () {
    c = controller(show, episode: const PlayerEpisode(season: 1, number: 1));
    c.subOffset = 1.5;
    c.moveTo(const PlayerEpisode(season: 1, number: 2));
    expect(c.ep?.number, 2);
    expect(c.upNext, isNull);
    expect(c.subOffset, 0);
    expect(notified, 1);
  });
}
