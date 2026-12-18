import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/anime/anilist.dart' show Anime, AnimeTarget;
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/episode_source.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/discord/discord_status.dart';
import 'package:vyse_tv/data/playback/intro_db.dart';
import 'package:vyse_tv/data/playback/playback_failure.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/data/subtitles/subtitles.dart' as sub;
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

import 'fake_player.dart';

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
      expect(c.sync.autoOffset, 1.5);
      expect(c.sync.autoOffsetFor, 'https://subs/x.srt');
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

      c.error = 'something else';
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

  group('next and previous episode', () {
    PlayerController over(EpisodeSource episodes, PlayerEpisode at) =>
        c = PlayerController(fullScreen: true, media: show, episode: at, player: engine, episodes: episodes);

    test('ask the episode source, over the break between seasons', () async {
      over(_Episodes(show), const PlayerEpisode(season: 1, number: 2));
      expect(c.store, isA<_Episodes>());
      final next = await c.episodeAfter();
      expect((next?.season, next?.number, next?.name), (2, 1, 'S2E1'));
      expect((await c.episodeBefore())?.number, 1);
      c.moveTo(next!);
      expect(((await c.episodeBefore())?.season, (await c.episodeBefore())?.number), (1, 2));
    });

    test("none after the last, nor one that isn't out yet; none before the first", () async {
      over(_Episodes(show), const PlayerEpisode(season: 2, number: 1));
      expect(await c.episodeAfter(), isNull, reason: 'S2E2 airs later');
      c.moveTo(const PlayerEpisode(season: 1, number: 1));
      expect(await c.episodeBefore(), isNull);
    });

    test("a list that can't be had is no next episode", () async {
      over(_Episodes(show, fails: true), const PlayerEpisode(season: 1, number: 1));
      expect(await c.episodeAfter(), isNull);
      expect(await c.episodeBefore(), isNull);
    });

    test('an anime opened without a list goes by its count', () async {
      final anime = AnimeTarget(const Anime(id: 9, english: 'Kite Days', format: 'MOVIE', episodes: 2), episodes: 2, names: const {2: 'Two'});
      c = PlayerController(fullScreen: true, media: film, episode: const PlayerEpisode(season: 0, number: 1), anime: anime, player: engine);
      expect(c.store, isNull);
      final next = await c.episodeAfter();
      expect((next?.season, next?.number, next?.name), (0, 2, 'Two'));
      c.moveTo(next!);
      expect(await c.episodeAfter(), isNull, reason: 'the last of its count');
      expect(await c.episodeBefore(), isNull);
    });
  });

  group('what the engine says', () {
    // The rules run on the test's own clock: [now] moves only when a test moves it.
    var now = DateTime(2026, 12, 16, 20);
    final src = StreamSource(url: 'https://x/a.m3u8', server: 'A', quality: '1080p', referrer: '', userAgent: '');
    const next = Episode(1, 2, 'Two', '', null, 40, null);

    void engineTest(String name, Future<void> Function() body) => test(name, () => withClock(Clock(() => now), body));

    setUp(() {
      now = DateTime(2026, 12, 16, 20);
      DiscordStatus.debugHere = false;
    });

    tearDown(() {
      DiscordStatus.debugHere = null;
      DiscordStatus.video.clear();
    });

    Future<void> at(Duration p) async {
      engine.positionController.add(p);
      await pumpEventQueue();
    }

    Future<void> playing(Duration length, {Duration from = const Duration(seconds: 1)}) async {
      c.startLoad();
      c.found(src);
      engine
        ..durationController.add(length)
        ..bufferingController.add(false)
        ..playingController.add(true);
      await pumpEventQueue();
      await at(from);
      expect(c.started, isTrue);
    }

    Duration? saved(Media m) => WatchProgress.find(m)?.position;

    engineTest("its state is the controller's, and the page is told", () async {
      c = controller(film);
      final playingSaid = <bool>[], bufferingSaid = <bool>[];
      c.playingChanges.listen(playingSaid.add);
      c.bufferingChanges.listen(bufferingSaid.add);
      engine
        ..playingController.add(true)
        ..bufferingController.add(false)
        ..durationController.add(const Duration(minutes: 40))
        ..bufferController.add(const Duration(minutes: 2))
        ..tracksController.add(const pz.Tracks(audio: [pz.AudioTrack.auto, pz.AudioTrack(id: '1', language: 'en'), pz.AudioTrack(id: '2', language: 'ja')]))
        ..trackController.add(const pz.TrackSelection(audio: pz.AudioTrack(id: '2', language: 'ja')));
      await pumpEventQueue();

      expect(c.playing, isTrue);
      expect(c.buffering, isFalse);
      expect(c.duration.value, const Duration(minutes: 40));
      expect(c.buffered.value, const Duration(minutes: 2));
      expect(c.audioTracks.map((t) => t.id), ['1', '2'], reason: "the engine's Auto and Off aren't sounds");
      expect(c.audioNow?.id, '2');
      expect(playingSaid, [true]);
      expect(bufferingSaid, [false]);
      expect(notified, greaterThanOrEqualTo(4));
    });

    engineTest('progress is saved every 10 seconds of playing, not with every position', () async {
      c = controller(film);
      await playing(const Duration(minutes: 40));
      expect(saved(film), isNull, reason: 'nothing had shown when the first position came');

      now = now.add(const Duration(seconds: 4));
      await at(const Duration(seconds: 5));
      expect(saved(film), const Duration(seconds: 5));

      now = now.add(const Duration(seconds: 5));
      await at(const Duration(seconds: 10));
      expect(saved(film), const Duration(seconds: 5), reason: 'not 10 seconds since');

      now = now.add(const Duration(seconds: 6));
      await at(const Duration(seconds: 16));
      expect(saved(film), const Duration(seconds: 16));
    });

    engineTest('a pause saves where it is, at once', () async {
      c = controller(film);
      await playing(const Duration(minutes: 40));
      now = now.add(const Duration(seconds: 1));
      await at(const Duration(minutes: 2));
      expect(saved(film), const Duration(minutes: 2));
      now = now.add(const Duration(seconds: 3));
      await at(const Duration(minutes: 2, seconds: 3));
      expect(saved(film), const Duration(minutes: 2));

      engine.playingController.add(false);
      await pumpEventQueue();

      expect(c.playing, isFalse);
      expect(saved(film), const Duration(minutes: 2, seconds: 3));
    });

    engineTest('Discord hears of playing and pausing once the picture has shown', () async {
      DiscordStatus.debugHere = true;
      c = controller(film);
      c.startLoad();
      c.found(src);
      engine
        ..durationController.add(const Duration(minutes: 40))
        ..playingController.add(true);
      await pumpEventQueue();
      expect(DiscordStatus.video.value, isNull, reason: 'nothing on screen yet');

      engine.bufferingController.add(false);
      await at(const Duration(seconds: 1));
      expect(DiscordStatus.video.value?.paused, isFalse);

      engine.playingController.add(false);
      await pumpEventQueue();
      expect(DiscordStatus.video.value?.paused, isTrue);

      engine.playingController.add(true);
      await pumpEventQueue();
      expect(DiscordStatus.video.value?.paused, isFalse);
    });

    engineTest('the Up next card comes with the credits and goes when you seek back before them', () async {
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 1));
      await playing(const Duration(minutes: 40));
      c.nextInfo = next;

      await at(const Duration(minutes: 20));
      expect(c.upNext, isNull);

      await at(const Duration(minutes: 39)); // the last 4%: 96 seconds
      expect(c.upNext, same(next));
      expect(c.upNextAtEnd, isFalse, reason: 'it never counts down before the end');

      await at(const Duration(minutes: 10));
      expect(c.upNext, isNull);
    });

    engineTest('at the end the page is told first, then the card for the end is looked for', () async {
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 1));
      await playing(const Duration(minutes: 40));
      c.nextInfo = next;
      await at(const Duration(minutes: 20));
      final atEndWhenTold = <bool>[];
      c.ends.listen((_) => atEndWhenTold.add(c.atEnd));

      engine.completedController.add(true);
      await pumpEventQueue();

      expect(atEndWhenTold, [false]);
      expect(c.atEnd, isTrue);
      expect(c.upNext, same(next));
      expect(c.upNextAtEnd, isTrue, reason: 'Auto next episode is on');
    });

    engineTest('a skippable part is offered while it plays', () async {
      c = controller(show, episode: const PlayerEpisode(season: 1, number: 1));
      await playing(const Duration(minutes: 40));
      const intro = Segment(SegmentKind.intro, Duration(minutes: 1), Duration(minutes: 2));
      c.segments = const [intro];

      await at(const Duration(seconds: 90));
      expect(c.segNow, same(intro));
      await at(const Duration(minutes: 3));
      expect(c.segNow, isNull);
    });

    engineTest('the first frame is taken once per load', () async {
      c = controller(film);
      final frames = <bool>[];
      c.firstFrames.listen((_) => frames.add(c.started));
      c.startLoad();
      c.found(src);

      engine.bufferingController.add(true);
      await at(const Duration(seconds: 1));
      expect(frames, isEmpty, reason: 'still loading');

      engine.bufferingController.add(false);
      await at(Duration.zero);
      expect(frames, isEmpty, reason: 'nothing has played yet');

      await at(const Duration(seconds: 1));
      await at(const Duration(seconds: 2));
      await at(const Duration(seconds: 3));
      expect(frames, [true]);

      c.startLoad();
      expect(c.started, isFalse);
      await at(const Duration(seconds: 1));
      expect(frames, [true, true]);
    });

    engineTest("the bar holds on a seek's target until the player gets there", () async {
      c = controller(film);
      await playing(const Duration(minutes: 40));
      final heard = <Duration>[];
      c.positions.listen(heard.add);
      c.holdAt(const Duration(minutes: 10));

      now = now.add(const Duration(seconds: 1));
      await at(const Duration(seconds: 2));
      expect(c.position.value, const Duration(minutes: 10));
      expect(heard, isEmpty, reason: 'the page hears nothing from before the seek');

      await at(const Duration(minutes: 10, milliseconds: 500));
      expect(c.seekTarget, isNull);
      expect(c.position.value, const Duration(minutes: 10, milliseconds: 500));
      expect(heard, [const Duration(minutes: 10, milliseconds: 500)]);
    });

    engineTest("a seek's target that is never reached lets go after 15 seconds", () async {
      c = controller(film);
      await playing(const Duration(minutes: 40));
      c.holdAt(const Duration(minutes: 10));
      now = now.add(const Duration(seconds: 16));
      await at(const Duration(minutes: 5));
      expect(c.seekTarget, isNull);
      expect(c.position.value, const Duration(minutes: 5));
    });

    engineTest('gone, it listens no more', () async {
      c = controller(film);
      c.dispose();
      engine
        ..playingController.add(true)
        ..positionController.add(const Duration(seconds: 5));
      await pumpEventQueue();
      expect(notified, 0);
    });
  });

  group('played to the end', () {
    final src = StreamSource(url: 'https://x/a.m3u8', server: 'A', quality: '1080p', referrer: '', userAgent: '');
    const next = Episode(1, 2, 'Two', '', null, 40, null);
    const length = Duration(minutes: 40);
    late List<WatchEntry?> savedWhenFinished;

    void endTest(String name, void Function(FakeAsync async) body) => test(name, () {
      final autoNext = AppSettings.autoNext.value;
      try {
        fakeAsync(body);
      } finally {
        AppSettings.autoNext.value = autoNext;
      }
    });

    void at(FakeAsync async, Duration p) {
      engine.positionController.add(p);
      async.flushMicrotasks();
    }

    /// Plays [m] up to its last second and listens for the close the way the page does (progress saved, then gone).
    void playingNearTheEnd(FakeAsync async, Media m, {PlayerEpisode? episode, Episode? after}) {
      c = controller(m, episode: episode);
      savedWhenFinished = [];
      c.finishes.listen((_) {
        c.saveProgress();
        savedWhenFinished.add(WatchProgress.find(m));
      });
      c.startLoad();
      c.found(src);
      engine
        ..durationController.add(length)
        ..bufferingController.add(false)
        ..playingController.add(true);
      async.flushMicrotasks();
      at(async, const Duration(seconds: 1));
      expect(c.started, isTrue);
      c.nextInfo = after;
      at(async, length - const Duration(milliseconds: 400));
    }

    void ends(FakeAsync async) {
      engine.completedController.add(true);
      async.flushMicrotasks();
    }

    endTest('a film closes once the grace has passed, its progress saved as finished first', (async) {
      playingNearTheEnd(async, film);
      ends(async);
      async.elapse(PlayerController.finishGrace - const Duration(milliseconds: 1));
      expect(savedWhenFinished, isEmpty, reason: 'still in the grace');
      async.elapse(const Duration(milliseconds: 1));
      expect(savedWhenFinished, hasLength(1));
      expect(savedWhenFinished.single!.finished, isTrue);
    });

    endTest('the last episode closes; so does any episode with Auto next episode off', (async) {
      playingNearTheEnd(async, show, episode: const PlayerEpisode(season: 1, number: 2));
      ends(async);
      async.elapse(PlayerController.finishGrace);
      expect(savedWhenFinished, hasLength(1));
      c.dispose();

      AppSettings.autoNext.value = false;
      playingNearTheEnd(async, show, episode: const PlayerEpisode(season: 1, number: 1), after: next);
      ends(async);
      expect(c.upNextAtEnd, isFalse);
      async.elapse(PlayerController.finishGrace);
      expect(savedWhenFinished, hasLength(1));
    });

    endTest("the end's Up next card counts down to the next episode instead; dismissed, the player closes", (async) {
      playingNearTheEnd(async, show, episode: const PlayerEpisode(season: 1, number: 1), after: next);
      ends(async);
      expect(c.upNextAtEnd, isTrue);
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty);

      c
        ..endDismissed = true
        ..upNext = null
        ..upNextAtEnd = false
        ..endCardDismissed();
      async.elapse(PlayerController.finishGrace);
      expect(savedWhenFinished, hasLength(1));
    });

    endTest('a press in the grace keeps it open, as does a seek back or a new load', (async) {
      playingNearTheEnd(async, film);
      ends(async);
      async.elapse(const Duration(seconds: 1));
      c.stayAtEnd();
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'a press while ended');

      ends(async);
      c.holdAt(const Duration(minutes: 5));
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'a seek');

      at(async, length - const Duration(milliseconds: 400));
      expect(c.seekTarget, isNull);
      ends(async);
      engine.completedController.add(false);
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'no longer at the end');

      // (it would have closed here: the new load is what keeps it open)
      ends(async);
      async.elapse(PlayerController.finishGrace - const Duration(seconds: 1));
      expect(savedWhenFinished, isEmpty);
      c.startLoad();
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'another load');
    });

    endTest('not an error, nor a stream cut short, nor a sleep timer set to pause at the end', (async) {
      playingNearTheEnd(async, film);
      c.error = 'it broke';
      ends(async);
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'an error');
      c.dispose();

      playingNearTheEnd(async, film);
      at(async, const Duration(minutes: 12));
      ends(async);
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'ended 28 minutes early');
      c.dispose();

      playingNearTheEnd(async, film);
      c.sleepMinutes = -1;
      ends(async);
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty, reason: 'it pauses there instead');
    });

    endTest('gone, it closes nothing', (async) {
      playingNearTheEnd(async, film);
      ends(async);
      c.dispose();
      async.elapse(const Duration(seconds: 30));
      expect(savedWhenFinished, isEmpty);
    });
  });
}

class _Episodes extends EpisodeSource {
  _Episodes(super.show, {this.fails = false});
  final bool fails;

  @override
  Future<List<Season>> loadSeasons() async => const [Season(1, 'Season 1', 2, null, null), Season(2, 'Season 2', 2, null, null)];

  @override
  Future<List<Episode>> loadSeason(int n) async {
    if (fails) throw Exception('offline');
    return [
      for (var e = 1; e <= 2; e++) Episode(n, e, 'S${n}E$e', '', null, 40, n == 2 && e == 2 ? DateTime.now().add(const Duration(days: 3)) : DateTime(2026)),
    ];
  }
}
