// What the player tries when a source doesn't play (lib/screens/player/source_recovery.dart),
// through PlayerController and its recovery, with a fake engine and the test's own clock: a
// stall swapped for the next source after 20 seconds, an engine error moved on from, a source
// that never starts, a source flagged bad, the line running out (which ends on the failure said
// on screen), and a hand pick starting a fresh fallback run (against the test bed's made-up Brook
// addon).
//
// The sources are your addons' (made-up links that open as they are); which comes next is the
// queue's (source_queue_test.dart), opening them the opener's (stream_opener_test.dart).
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/source_queue.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;
import 'package:vyse_tv/screens/player/source_recovery.dart';

import 'dpad/bed/fake_addons.dart';
import 'dpad/bed/fake_net.dart';
import 'fake_player.dart';

const _addon = Addon(manifestUrl: 'https://addon.test/manifest.json', id: 'addon.test', name: 'TestAddon', streams: true);
const _target = AddonTarget(type: 'movie', imdb: 'tt0000001');
final _film = Media.fromJson({'id': 1, 'title': 'A Film', 'release_date': '2020-01-01'}, tv: false);

AddonStream _s(String quality, String tag) => AddonStream(
  addon: _addon,
  url: 'https://cdn.test/$quality-$tag.mkv',
  name: 'TestAddon $quality',
  description: 'Film.2026.$quality.WEB-DL',
  text: 'Film.2026.$quality.WEB-DL',
);

const _notFound = pz.PlayerError('HTTP 404 Not Found', cause: pz.PlayerError.serverHttp404);

void _reset() {
  ReportedBadStreams.clearAll();
  AppSettings.autoSourceSwap.set(false);
  AppSettings.autoplayBest.set(false);
  AppSettings.preferExternalPlayer.set(false);
}

void main() {
  // (the HTTP the controller asks along the way, the skippable parts, is answered 400)
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakePlayer engine;
  late PlayerController c;
  late List<RecoveryEvent> events;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    WatchProgress.entries.value = const [];
    _reset();
    AppSettings.autoSourceSwap.set(true);
    engine = FakePlayer();
  });

  tearDown(() {
    if (!c.disposed) c.dispose();
    _reset();
  });

  /// Runs [body] on a clock and timers that move only when it says ([FakeAsync.elapse]).
  void recoveryTest(String name, void Function(FakeAsync async) body) => test(name, () => fakeAsync(body));

  /// A player on [list]'s [first] picked by hand, the ones below it lined up behind it.
  void pickFrom(List<AddonStream> list, {int first = 0}) {
    c = PlayerController(fullScreen: true, media: _film, pick: SourceQueue.pickFrom(list, list[first], _target), player: engine);
    events = [];
    c.recovery.events.listen(events.add);
  }

  /// A load of what is picked, as the page starts one.
  void load(FakeAsync async) {
    final id = c.startLoad().id;
    c.recovery.playPicked(id);
    async.flushMicrotasks();
  }

  String? openedLast() => engine.opened.lastOrNull?.uri;

  /// The engine has the video and shows its first frame.
  void plays(FakeAsync async) {
    engine.state = const pz.PlayerState(duration: Duration(minutes: 40));
    engine
      ..durationController.add(const Duration(minutes: 40))
      ..bufferingController.add(false)
      ..playingController.add(true);
    async.flushMicrotasks();
    engine.positionController.add(const Duration(seconds: 1));
    async.flushMicrotasks();
    expect(c.started, isTrue);
  }

  void fails(FakeAsync async, [pz.PlayerError e = _notFound]) {
    engine.errorController.add(e);
    async.flushMicrotasks();
  }

  recoveryTest('the picked source opens, and the page is told as it goes', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b')];
    pickFrom(list);
    load(async);

    expect(openedLast(), list[0].url);
    expect(c.loadingSources, isFalse);
    expect(c.sources.single.url, list[0].url);
    expect(events.whereType<OpeningSource>().single.src.url, list[0].url);
    expect(events.whereType<PickedOpened>().single.id, c.loadId);
  });

  recoveryTest('a stall swaps to the next source of the same quality after 20 seconds', (async) {
    final list = [_s('1080p', 'a'), _s('720p', 'b'), _s('1080p', 'c')];
    pickFrom(list);
    load(async);
    plays(async);
    async.elapse(const Duration(minutes: 1));
    engine.positionController.add(const Duration(minutes: 1));
    async.flushMicrotasks();

    engine.bufferingController.add(true);
    async.elapse(const Duration(seconds: 19));
    expect(engine.opened, hasLength(1), reason: 'not yet: a stop to load is not a stall');

    async.elapse(const Duration(seconds: 2));
    expect(openedLast(), list[2].url, reason: '1080p for 1080p, before the 720p above it');
    expect(events.whereType<SourceSwapped>().single, isA<SourceSwapped>().having((e) => e.stalled, 'stalled', isTrue).having((e) => e.label, 'label', 'another 1080p source'));
    expect(c.resumeOverride, const Duration(minutes: 1), reason: 'the next load carries on from where it stalled');
  });

  recoveryTest('a stop to load that ends in time swaps nothing, nor does one with the swap off', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b')];
    pickFrom(list);
    load(async);
    plays(async);

    engine.bufferingController.add(true);
    async.elapse(const Duration(seconds: 10));
    engine.bufferingController.add(false);
    async.elapse(const Duration(minutes: 1));
    expect(engine.opened, hasLength(1));

    AppSettings.autoSourceSwap.set(false);
    engine.bufferingController.add(true);
    async.elapse(const Duration(minutes: 1));
    expect(engine.opened, hasLength(1));
  });

  recoveryTest('an engine error moves on to the next source, and the one that failed is not tried again', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b'), _s('1080p', 'c')];
    pickFrom(list);
    load(async);

    fails(async);
    expect(openedLast(), list[1].url);
    expect(c.error, isNull);
    expect(c.failureNow, isNull);
    expect(events.whereType<EngineError>().single.error, _notFound, reason: 'for the report card');

    fails(async);
    expect(openedLast(), list[2].url);
    expect(engine.opened.map((m) => m.uri), [for (final s in list) s.url]);
  });

  recoveryTest('a source that never starts is swapped after 25 seconds', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b')];
    pickFrom(list);
    load(async);

    async.elapse(const Duration(seconds: 24));
    expect(engine.opened, hasLength(1));
    async.elapse(const Duration(seconds: 2));
    expect(openedLast(), list[1].url);
    expect(events.whereType<SourceSwapped>().single.stalled, isFalse);
  });

  recoveryTest('a source you flag as bad is reported, and the next one plays', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b')];
    pickFrom(list);
    load(async);
    plays(async);

    expect(c.recovery.reportBad(), isTrue);
    async.flushMicrotasks();
    expect(ReportedBadStreams.isBad(list[0]), isTrue);
    expect(openedLast(), list[1].url);

    expect(c.recovery.reportBad(), isFalse, reason: 'nothing left: you choose another');
    expect(ReportedBadStreams.isBad(list[1]), isTrue);
  });

  recoveryTest('running out of sources ends on the failure, said on screen', (async) {
    final list = [_s('1080p', 'a'), _s('1080p', 'b')];
    pickFrom(list);
    load(async);

    fails(async);
    expect(openedLast(), list[1].url);
    fails(async);

    expect(engine.opened, hasLength(2));
    expect(c.failureNow, isNotNull);
    expect(c.error, isNotNull);
    expect(c.loadingSources, isFalse);
    expect(c.recovery.veiled, isFalse);
    expect(events.whereType<GaveUp>(), hasLength(1));

    async.elapse(const Duration(minutes: 1));
    expect(engine.opened, hasLength(2), reason: 'the start watch was let go with it');
  });

  group('the Brook addon (made up)', () {
    late FakeHttp net;
    setUpAll(() => HttpOverrides.global = net = FakeHttp(fakeAddons));
    tearDownAll(() => HttpOverrides.global = null);
    setUp(() {
      Addons.list.value = const [
        Addon(manifestUrl: brookUrl, id: 'test.brook', name: 'Brook', streams: true, streamTypes: ['movie', 'series'], streamPrefixes: ['tt', 'kite']),
      ];
      net.seen.clear();
    });
    tearDown(() => Addons.list.value = const []);

    const ferry = AddonTarget(type: 'series', imdb: 'tt3000001', season: 1, episode: 1, title: 'Ferry Lights');
    final show = Media.fromJson({'id': 2, 'name': 'Ferry Lights', 'first_air_date': '2021-01-01'}, tv: true);

    /// Brook's release [group] of the first episode, picked by hand with nothing below it.
    AddonPick brook(FakeAsync async, String group) {
      List<AddonStream>? all;
      Addons.streams(Addons.list.value.single, ferry).then((r) => all = r!.streams);
      async.flushMicrotasks();
      return AddonPick(all!.firstWhere((s) => s.bingeGroup == 'brook-$group'), ferry);
    }

    /// It plays, then stops to load for good.
    void stalls(FakeAsync async) {
      plays(async);
      engine.bufferingController.add(true);
      async.elapse(const Duration(seconds: 21));
    }

    recoveryTest("regression (2c81f99): a hand pick starts a fresh run: its episode's others are looked up again", (async) {
      c = PlayerController(fullScreen: true, media: show, episode: const PlayerEpisode(season: 1, number: 1), pick: brook(async, 'web'), player: engine);
      events = [];
      c.recovery.events.listen(events.add);
      load(async);
      expect(openedLast(), contains('.web.'));

      stalls(async);
      expect(openedLast(), contains('.bluray.'), reason: "the episode's others looked up: the other 1080p");

      // you pick the 720p one from the Sources overlay, the last on its list
      expect(c.recovery.handPick(brook(async, 'small')), isTrue);
      load(async);
      expect(openedLast(), contains('.small.'));
      stalls(async);
      expect(openedLast(), isNot(contains('.small.')), reason: 'looked up again for the hand pick, and swapped');
      expect(events.whereType<SourceSwapped>(), hasLength(2));
    });
  });
}
