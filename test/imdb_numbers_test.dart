// A TMDB show whose episodes IMDb counts differently (data/catalog/imdb_numbers.dart): TMDB has
// one long season, IMDb two. Each database's id goes out with its own numbers. The databases and
// addons are made up; nothing is fetched.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/imdb_numbers.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/sources/addon_source.dart' show PluginRepoSource;
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/source_queue.dart';

import 'dpad/bed/fake_net.dart';

const _show = Media(id: 900, title: 'Paper Lanterns', isTv: true, year: '2023');
const _plainShow = Media(id: 901, title: 'Nobody Lists It', isTv: true);

String _day(int n) => DateTime.utc(2023, 10, 22).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10);

FakeReply? _route(String method, Uri uri) {
  final p = uri.path;
  if (uri.host == 'api.themoviedb.org') {
    return switch (p) {
      '/3/tv/900/external_ids' => FakeReply.json({'imdb_id': 'tt9000000'}),
      '/3/tv/901/external_ids' => FakeReply.json({'imdb_id': 'tt9010000'}),
      '/3/tv/900/season/1' => FakeReply.json({
        'episodes': [for (var n = 1; n <= 48; n++) {'episode_number': n, 'name': 'Night $n', 'air_date': _day(n)}],
      }),
      _ => FakeReply.notFound,
    };
  }
  if (uri.host == 'v3-cinemeta.strem.io') {
    if (p != '/meta/series/tt9000000.json') return FakeReply.notFound;
    return FakeReply.json({
      'meta': {
        'videos': [
          for (var n = 1; n <= 48; n++)
            {'season': n <= 24 ? 1 : 2, 'episode': n <= 24 ? n : n - 24, 'name': 'Night $n', 'released': '${_day(n)}T14:00:00.000Z'},
        ],
      },
    });
  }
  if (uri.host.endsWith('streams.test')) {
    return FakeReply.json({
      'streams': [{'url': 'https://files.test${uri.path}.mkv', 'name': '1080p'}],
    });
  }
  return null;
}

Addon _addon(String name, List<String> prefixes, {bool plugins = false}) => Addon(
  manifestUrl: 'https://$name.streams.test/manifest.json',
  id: name,
  name: name,
  streams: true,
  streamTypes: const ['movie', 'series'],
  streamPrefixes: prefixes,
  plugins: plugins,
);

NumberedEpisode _ep(int season, int episode, String? aired, [String name = '']) =>
    (season: season, episode: episode, name: name, aired: aired == null ? null : DateTime.parse(aired));

void main() {
  late FakeHttp net;
  setUpAll(() => HttpOverrides.global = net = FakeHttp(_route));
  setUp(() => net.seen.clear());

  final imdb = _addon('imdb', const ['tt']), tmdb = _addon('tmdb', const ['tmdb:']);
  List<String> asked() => [for (final r in net.seen) if (r.contains('streams.test')) r.split('/stream/').last];

  test("an episode goes out under each database's own numbers", () async {
    final t = await Addons.target(_show, season: 1, episode: 25);
    expect((t.season, t.episode), (1, 25), reason: "the app's own numbers stay TMDB's");
    expect((t.imdbSeason, t.imdbEpisode), (2, 1));
    await Addons.streams(imdb, t);
    await Addons.streams(tmdb, t);
    expect(asked(), ['series/tt9000000:2:1.json', 'series/tmdb:900:1:25.json']);
    final q = await PluginRepoSource.query(t);
    expect((q!['tmdbId'], q['season'], q['episode']), (900, 1, 25), reason: "plugins go by TMDB's id");
  });

  test('the next episode is looked up afresh, over the season break too', () async {
    final t = await Addons.target(_show, season: 1, episode: 24);
    expect((t.imdbSeason, t.imdbEpisode), (1, 24));
    final next = await SourceQueue.follow(AddonPick((await Addons.streams(imdb, t))!.streams.single, t), 1, 25);
    expect((next?.target.season, next?.target.episode), (1, 25));
    expect(asked().last, 'series/tt9000000:2:1.json');
  });

  test('releases are told apart by the numbers their source was asked by', () async {
    final t = await Addons.target(_show, season: 1, episode: 25);
    AddonStream release(String file, {bool plugins = false}) =>
        AddonStream.parse(_addon('x', const ['tt'], plugins: plugins), {'url': 'https://f.test/a.mkv', 'name': 'x', 'behaviorHints': {'filename': file}})!;
    expect(t.matchesStream(release('Paper.Lanterns.S02E01.1080p.mkv')), isTrue);
    expect(t.matchesStream(release('Paper.Lanterns.S01E01.1080p.mkv')), isFalse);
    expect(t.matchesStream(release('Paper.Lanterns.S01E25.1080p.mkv', plugins: true)), isTrue);
    expect(t.fileNumbers(release('a.mkv')), (2, 1));
  });

  test("a show Cinemeta doesn't list keeps its numbers", () async {
    final t = await Addons.target(_plainShow, season: 2, episode: 3);
    await Addons.streams(imdb, t);
    expect(asked(), ['series/tt9010000:2:3.json']);
  });

  group('match', () {
    test('the same episode keeps its numbers, a day apart (time zones) or by name', () {
      expect(ImdbNumbers.match([_ep(2, 3, '2020-01-01')], [_ep(2, 2, '2020-01-01'), _ep(2, 3, '2020-01-02')], 2, 3), (2, 3));
      expect(ImdbNumbers.match([_ep(2, 3, '2020-01-01', 'Pilot')], [_ep(2, 3, '2020-03-01', 'pilot!')], 2, 3), (2, 3));
    });

    test('two out on one day are told apart by order, or by name', () {
      final ours = [_ep(1, 25, '2020-01-01', 'A'), _ep(1, 26, '2020-01-01', 'B')];
      expect(ImdbNumbers.match(ours, [_ep(2, 1, '2020-01-01'), _ep(2, 2, '2020-01-01')], 1, 26), (2, 2));
      expect(ImdbNumbers.match(ours, [_ep(2, 1, '2020-01-01', 'B'), _ep(2, 2, '2020-01-01', 'A')], 1, 26), (2, 1));
    });

    test("nothing is guessed: no date, no such day, or a day that doesn't line up", () {
      expect(ImdbNumbers.match([_ep(1, 25, null)], [_ep(2, 1, '2020-01-01')], 1, 25), isNull);
      expect(ImdbNumbers.match([_ep(1, 25, '2021-01-01')], [_ep(2, 1, '2020-01-01')], 1, 25), isNull);
      expect(ImdbNumbers.match([_ep(1, 25, '2020-01-01')], [_ep(2, 1, '2020-01-01'), _ep(2, 2, '2020-01-01')], 1, 25), isNull);
      expect(ImdbNumbers.match([_ep(1, 25, '2020-01-01')], [_ep(0, 1, '2020-01-01')], 1, 25), isNull, reason: 'a special is never it');
    });
  });
}
