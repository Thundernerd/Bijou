// The source queue (lib/data/sources/source_queue.dart) through its interface: the order
// sources are tried in, which may play by themselves, reported-bad streams, the next source
// close to a quality, and following on to the next episode on the same addon and release.
// Plain lists of streams; where it fetches, the test bed's made-up Brook addon answers.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/source_queue.dart';

import 'dpad/bed/fake_addons.dart';
import 'dpad/bed/fake_net.dart';

const _addon = Addon(manifestUrl: 'https://addon.test/manifest.json', id: 'addon.test', name: 'TestAddon', streams: true);
const _film = AddonTarget(type: 'movie', imdb: 'tt0000001');

AddonStream _s(String quality, {String release = 'WEB-DL', bool torrent = false, String? link, String? tag}) => AddonStream(
  addon: _addon,
  url: torrent || link != null ? '' : 'https://cdn.test/$quality-$release${tag ?? ''}.mkv',
  infoHash: torrent ? (quality.hashCode.toRadixString(16) * 8).substring(0, 40) : null,
  external: link,
  name: 'TestAddon $quality',
  description: 'Film.2026.$quality.$release',
  text: 'Film.2026.$quality.$release',
);

void _reset() {
  ReportedBadStreams.clearAll();
  AppSettings.autoplayBest.set(false);
  AppSettings.autoSourceSwap.set(false);
  AppSettings.p2pStreaming.set(false);
  AppSettings.disableTorrentDebrid.set(false);
  AppSettings.hideCamStreams.set(false);
  AppSettings.autoplayOrder.set('');
}

void main() {
  setUp(_reset);
  tearDown(_reset);

  group('ordering', () {
    test('best first: 4K over 1080p over 720p, a cinema recording last, links left out', () {
      final uhd = _s('2160p'), fhd = _s('1080p'), hd = _s('720p'), cam = _s('1080p', release: 'HDTS'), page = _s('1080p', link: 'https://watch.test');
      expect(SourceQueue.rank([hd, cam, page, fhd, uhd]), [uhd, fhd, hd, cam]);
      expect(SourceQueue.bestOf([hd, page, fhd]), fhd);
    });

    test('a reported bad stream sorts last, and the list shows it below what plays but above links', () {
      final uhd = _s('2160p'), fhd = _s('1080p'), page = _s('1080p', link: 'https://watch.test');
      ReportedBadStreams.report(uhd);
      expect([uhd, fhd]..sort(SourceQueue.byBest), [fhd, uhd]);
      expect(SourceQueue.badLast([page, uhd, fhd]), [fhd, uhd, page]);
    });

    test('your autoplay order leads, and with only your steps counting the rest is left out', () {
      final uhd = _s('2160p'), fhd = _s('1080p');
      AutoplayOrder.save(const [AutoplayStep(quality: '1080p')]);
      expect(SourceQueue.rank([uhd, fhd]), [fhd, uhd]);
      AppSettings.autoplayRest.set(false);
      addTearDown(() => AppSettings.autoplayRest.set(true));
      expect(SourceQueue.rank([uhd, fhd]), [fhd]);
      expect(SourceQueue.bestOf([uhd, fhd]), fhd);
    });
  });

  group('eligibility', () {
    test('a torrent plays by itself only peer to peer once allowed (or through debrid)', () {
      final t = _s('1080p', torrent: true);
      expect(SourceQueue.eligible(t), isFalse, reason: 'P2P not allowed, no debrid');
      AppSettings.p2pStreaming.set(true);
      expect(SourceQueue.eligible(t), isTrue);
    });

    test('regression: Torrent & Debrid sources disabled rules torrents out even with P2P on', () {
      final picked = _s('2160p'), torrent = _s('1080p', torrent: true), direct = _s('720p');
      AppSettings.p2pStreaming.set(true);
      AppSettings.disableTorrentDebrid.set(true);
      expect(SourceQueue.eligible(torrent), isFalse);
      expect(SourceQueue.listed(torrent), isFalse);
      // a hand pick's rest: the ones below it that may play by themselves
      expect(SourceQueue.pickFrom([picked, torrent, direct], picked, _film).rest, [direct]);
    });

    test('links, reported bad streams and hidden cinema recordings never play by themselves', () {
      final page = _s('1080p', link: 'https://watch.test'), bad = _s('1080p'), cam = _s('720p', release: 'HDTS');
      ReportedBadStreams.report(bad);
      expect(SourceQueue.eligible(page), isFalse);
      expect(SourceQueue.eligible(bad), isFalse);
      expect(SourceQueue.eligible(cam), isTrue);
      AppSettings.hideCamStreams.set(true);
      expect(SourceQueue.eligible(cam), isFalse);
    });

    test("a hand pick's rest is only what's below it on the list", () {
      final a = _s('2160p'), b = _s('1080p'), c = _s('720p');
      expect(SourceQueue.pickFrom([a, b, c], b, _film).rest, [c]);
      expect(SourceQueue.pickFrom([a, b], c, _film).rest, isEmpty, reason: 'not on the list');
    });
  });

  group('falling back', () {
    Future<SourceQueue> picked(List<AddonStream> list) async {
      final q = SourceQueue(pick: SourceQueue.pickFrom(list, list.first, _film));
      expect(await q.load(null, null, live: () => true), SourceLoad.same);
      return q;
    }

    test('nothing falls back by itself unless auto-swap is on (or it was chosen for you)', () async {
      final q = await picked([_s('2160p'), _s('1080p')]);
      expect(q.next(), isNull);
      AppSettings.autoSourceSwap.set(true);
      expect(q.next()?.stream.quality, '1080p');
      expect(q.chosenForYou, isFalse);
    });

    test('the next source skips streams reported bad since they lined up', () async {
      AppSettings.autoSourceSwap.set(true);
      final a = _s('2160p'), b = _s('1080p'), c = _s('720p');
      final q = await picked([a, b, c]);
      ReportedBadStreams.report(b);
      expect(q.next()?.stream, c);
      expect(q.next(), isNull, reason: 'the line ran out');
    });

    test('marking what plays bad reports it and moves on', () async {
      AppSettings.autoSourceSwap.set(true);
      final a = _s('2160p'), b = _s('1080p');
      final q = await picked([a, b]);
      expect(q.markBad()?.stream, b);
      expect(ReportedBadStreams.isBad(a), isTrue);
      expect(q.current?.stream, b);
    });

    test('the next source keeps close to the quality playing, else in line order', () async {
      AppSettings.autoSourceSwap.set(true);
      final first = _s('1080p', tag: 'first'), uhd = _s('2160p'), hd = _s('720p'), sd = _s('480p'), fhd = _s('1080p', tag: 'second');
      final q = await picked([first, uhd, hd, sd, fhd]);
      expect(q.next(like: '1080p')?.stream, fhd, reason: 'the same size first');
      expect(q.next(like: '1080p')?.stream, hd, reason: 'then the nearest size');
      expect(q.next(like: '1080p')?.stream, uhd, reason: '4K and 480p are as far: the line decides');
      expect(q.next(like: 'Auto')?.stream, sd, reason: 'no quality to keep to');
    });

    test('it tries at most four times', () async {
      AppSettings.autoSourceSwap.set(true);
      final q = await picked([for (var i = 0; i < 8; i++) _s('1080p', tag: '$i')]);
      for (var i = 0; i < SourceQueue.maxTries; i++) {
        expect(q.next(), isNotNull);
      }
      expect(q.next(), isNull);
    });

    test('a pick by hand starts a new line', () async {
      AppSettings.autoSourceSwap.set(true);
      final q = await picked([_s('2160p'), _s('1080p')]);
      final other = _s('720p');
      q.handPick(AddonPick(other, _film));
      expect(q.current?.stream, other);
      expect(q.next(), isNull, reason: 'nothing lined up behind it');
    });
  });

  test('regression: a pick by hand after four fallbacks can still fall back', () async {
    AppSettings.autoSourceSwap.set(true);
    final list = [for (var i = 0; i < 6; i++) _s('1080p', tag: '$i')];
    final q = SourceQueue(pick: SourceQueue.pickFrom(list, list.first, _film));
    await q.load(null, null, live: () => true);
    for (var i = 0; i < SourceQueue.maxTries; i++) {
      expect(q.next(), isNotNull);
    }
    final again = [_s('720p', tag: 'a'), _s('720p', tag: 'b')];
    q.handPick(SourceQueue.pickFrom(again, again.first, _film));
    await q.load(null, null, live: () => true);
    expect(q.next()?.stream, again.last);
  });

  group('the next episode (Brook, made up)', () {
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

    const show = AddonTarget(type: 'series', imdb: 'tt3000001', season: 1, episode: 1, title: 'Ferry Lights');
    Future<AddonPick> pickOf(String group) async {
      final all = (await Addons.streams(Addons.list.value.single, show))!.streams;
      return AddonPick(all.firstWhere((s) => s.bingeGroup == 'brook-$group'), show);
    }

    test('follows on to the same release on the same addon', () async {
      final q = SourceQueue(pick: await pickOf('small'));
      expect(await q.load(1, 2, live: () => true), SourceLoad.followed);
      expect(q.current?.stream.bingeGroup, 'brook-small');
      expect(q.current?.stream.description, contains('S01E02'));
      expect(q.current?.target.episode, 2);
      expect(q.chosenForYou, isFalse);
    });

    test('Next with "Autoplay the best source": the best, your release among equals', () async {
      AppSettings.autoplayBest.set(true);
      final q = SourceQueue(pick: await pickOf('web'));
      var finding = false;
      expect(await q.load(1, 2, viaNext: true, live: () => true, findingBest: () => finding = true), SourceLoad.best);
      expect(finding, isTrue);
      expect(q.current?.stream.bingeGroup, 'brook-web', reason: 'BluRay ranks as high: the release you had leads');
      expect(q.chosenForYou, isTrue);
      // what's lined up behind it plays by itself (chosen for you)
      expect(q.next()?.stream.bingeGroup, 'brook-bluray');
    });

    test('a load the player has moved on from changes nothing', () async {
      AppSettings.autoplayBest.set(true);
      final pick = await pickOf('web');
      final q = SourceQueue(pick: pick);
      expect(await q.load(1, 2, viaNext: true, live: () => false), isNull);
      expect(q.current, same(pick));
    });

    test("a stalled hand pick looks up the episode's others once, close to its quality", () async {
      AppSettings.autoSourceSwap.set(true);
      final ep2 = (await SourceQueue.follow(await pickOf('small'), 1, 2))!;
      final q = SourceQueue(pick: ep2);
      final next = await q.swap(1, 2, like: '720p', live: () => true);
      expect(next?.stream.quality, '1080p', reason: 'no other 720p: the nearest');
      expect(next?.stream.sameAs(ep2.stream), isFalse);
      final asked = net.seen.length;
      await q.swap(1, 2, live: () => true);
      expect(net.seen.length, asked, reason: 'looked up once for the episode');
    });
  });
}
