// PlayerController (lib/screens/player/player_controller.dart) through its actions, with a fake
// engine handed in and no widget tree: a load, a failure, moving to another episode, the
// subtitle timing, and leaving; and what it does with what the engine says (playing, pausing,
// the position moving, the end): progress saved, the Up next card and the skippable parts,
// a seek's target, the first frame.
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/discord/discord_status.dart';
import 'package:vyse_tv/data/playback/intro_db.dart';
import 'package:vyse_tv/data/playback/playback_failure.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/data/subtitles/subtitles.dart' as sub;
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/mpv/player/player_stream_controllers.dart';
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_episodes.dart' show EpisodeInfo;
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

/// An engine that plays nothing and counts what it was asked. What it says (playing, the
/// position, the end) the test says for it, through its stream controllers.
class FakePlayer with PlayerStreamControllersMixin implements pz.Player {
  int stops = 0;
  int disposes = 0;

  @override
  late final pz.PlayerStreams streams = createStreams();

  @override
  String get playerType => 'fake';

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async => disposes++;

  @override
  Future<void> selectAudioTrack(pz.AudioTrack track) async {}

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

  group('what the engine says', () {
    // The rules run on the test's own clock: [now] moves only when a test moves it.
    var now = DateTime(2026, 12, 16, 20);
    final src = StreamSource(url: 'https://x/a.m3u8', server: 'A', quality: '1080p', referrer: '', userAgent: '');
    const next = EpisodeInfo(1, 2, 'Two', '', null, 40, null);

    void engineTest(String name, Future<void> Function() body) => test(name, () => withClock(Clock(() => now), body));

    setUp(() {
      now = DateTime(2026, 12, 16, 20);
      DiscordStatus.debugHere = false;
    });

    tearDown(() {
      DiscordStatus.debugHere = null;
      DiscordStatus.video.clear();
    });

    /// The engine says it is at [p], and the controller has heard it.
    Future<void> at(Duration p) async {
      engine.positionController.add(p);
      await pumpEventQueue();
    }

    /// A load that found [src], [length] long, playing and past its first frame (at [from]).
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
      c.nextInfo = next; // (found ahead of time: scheduleUpNext)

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
      await at(const Duration(seconds: 2)); // the old spot, reported a moment after the seek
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
}
