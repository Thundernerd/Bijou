// What the sources are asked for an anime from AniList (Addons.target): Kitsu's id and number,
// IMDb's id with TheTVDB's season and episode, TMDB's with its own, and for torrents the show's
// name with both ways of counting. The databases and addons are made up; nothing is fetched.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/knaben.dart';

import 'dpad/bed/fake_net.dart';

/// The third cour of a show: AniList counts it from 1. TheTVDB has it as season 3 from episode
/// 13, TMDB as one long season from 50.
const _cour = Anime(id: 501, romaji: 'Kami no Suisei 3', english: 'Paper Comets Season 3 Part 2', format: 'TV', episodes: 10);
const _film = Anime(id: 502, romaji: 'Kami no Suisei Movie', english: 'Paper Comets the Movie', format: 'MOVIE', episodes: 1);
const _unknown = Anime(id: 503, romaji: 'Shiranai', english: 'Nobody Knows It', format: 'TV', episodes: 12);

/// Only Kitsu knows it.
const _kitsuOnly = Anime(id: 504, romaji: 'Kitsu dake', english: 'Kitsu Alone', format: 'TV', episodes: 12);

String _day(int n) => DateTime.utc(2019, 4, 29).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10);

FakeReply? _route(String method, Uri uri) {
  final p = uri.path;
  if (uri.host == 'api.ani.zip') {
    return switch (uri.queryParameters['anilist_id']) {
      '501' => FakeReply.json({
        'mappings': {'kitsu_id': 4242, 'imdb_id': 'tt0000501', 'themoviedb_id': '77'},
        'episodes': {
          for (var n = 1; n <= 10; n++)
            '$n': {'airDate': _day(n), 'absoluteEpisodeNumber': 49 + n, 'seasonNumber': 3, 'episodeNumber': 12 + n, 'title': {'en': 'Part $n'}},
        },
      }),
      '502' => FakeReply.json({
        'mappings': {'kitsu_id': 4343, 'imdb_id': 'tt0000502', 'themoviedb_id': '78'},
        'episodes': <String, Object>{},
      }),
      '504' => FakeReply.json({
        'mappings': {'kitsu_id': 4444},
        'episodes': <String, Object>{},
      }),
      _ => FakeReply.notFound,
    };
  }
  if (uri.host == 'api.themoviedb.org') {
    if (p == '/3/tv/77') {
      return FakeReply.json({
        'id': 77,
        'name': 'Paper Comets',
        'original_name': 'Kami no Suisei',
        'first_air_date': '2013-04-07',
        'original_language': 'ja',
        'genres': [
          {'id': 16},
        ],
        'seasons': [
          {'season_number': 1, 'episode_count': 59, 'air_date': '2013-04-07'},
        ],
        'external_ids': {'imdb_id': 'tt7700000'},
      });
    }
    if (p == '/3/tv/77/season/1') {
      return FakeReply.json({
        'episodes': [
          for (var n = 1; n <= 59; n++) {'episode_number': n, 'air_date': n < 50 ? '2013-05-01' : _day(n - 49)},
        ],
      });
    }
    if (p == '/3/movie/78') {
      return FakeReply.json({'id': 78, 'title': 'Paper Comets: The Movie', 'release_date': '2021-02-03', 'imdb_id': 'tt0000502', 'genres': <Object>[]});
    }
    return FakeReply.json({'results': <Object>[], 'tv_results': <Object>[], 'movie_results': <Object>[]});
  }
  if (uri.host.endsWith('streams.test')) {
    return FakeReply.json({
      'streams': [
        {'url': 'https://files.test${uri.path}.mkv', 'name': '1080p'},
      ],
    });
  }
  return null;
}

Addon _addon(String name, List<String> prefixes) => Addon(
  manifestUrl: 'https://$name.streams.test/manifest.json',
  id: name,
  name: name,
  streams: true,
  streamTypes: const ['movie', 'series'],
  streamPrefixes: prefixes,
);

void main() {
  late FakeHttp net;
  setUpAll(() => HttpOverrides.global = net = FakeHttp(_route));
  setUp(() => net.seen.clear());

  final kitsu = _addon('kitsu', const ['kitsu']), imdb = _addon('imdb', const ['tt']), tmdb = _addon('tmdb', const ['tmdb:']), both = _addon('both', const ['tt', 'kitsu']);
  Future<AddonTarget> target(Anime a, [int? episode]) => Addons.target(a.media, season: 0, episode: episode, anime: a);
  List<String> asked() => [for (final r in net.seen) if (r.contains('streams.test')) r.split('/stream/').last];

  test("an episode goes by each database's own id and number", () async {
    final t = await target(_cour, 1);
    expect((t.imdbSeason, t.imdbEpisode), (3, 13), reason: "TheTVDB's numbers, which IMDb ids go by");
    expect((t.tmdb, t.tmdbSeason, t.tmdbEpisode), (77, 1, 50));
    expect((t.title, t.absolute, t.episode), ('Paper Comets', 50, 1));
    for (final a in [kitsu, imdb, tmdb, both]) {
      expect((await Addons.streams(a, t))?.streams, hasLength(1), reason: a.name);
    }
    expect(asked(), [
      'series/kitsu:4242:1.json',
      'series/tt7700000:3:13.json', // the show's IMDb id, as TMDB has it
      'series/tmdb:77:1:50.json',
      'series/kitsu:4242:1.json', // Kitsu first: it counts as AniList does
    ]);
  });

  test("plugins are asked by TMDB's id, name and numbers", () async {
    final q = await Addons.pluginQuery(await target(_cour, 2));
    expect((q!['tmdbId'], q['type'], q['season'], q['episode']), (77, 'tv', 1, 51));
    expect((q['title'], q['originalTitle'], q['isAnime'], q['imdbId']), ('Paper Comets', 'Kami no Suisei', true, 'tt7700000'));
  });

  test('the next episode is looked up afresh, from the same addon', () async {
    final t = await target(_cour, 1);
    for (final a in [imdb, tmdb, kitsu]) {
      final pick = AddonPick((await Addons.streams(a, t))!.streams.single, t);
      net.seen.clear();
      final next = await Addons.follow(pick, 0, 2);
      expect(next?.target.episode, 2);
      expect(asked().single, switch (a.name) { 'imdb' => 'series/tt7700000:3:14.json', 'tmdb' => 'series/tmdb:77:1:51.json', _ => 'series/kitsu:4242:2.json' });
    }
  });

  test('a film has no season or episode', () async {
    final t = await target(_film);
    expect((t.type, t.episode, t.title, t.year), ('movie', null, 'Paper Comets: The Movie', 2021));
    for (final a in [kitsu, imdb, tmdb]) {
      await Addons.streams(a, t);
    }
    expect(asked(), ['movie/kitsu:4343.json', 'movie/tt0000502.json', 'movie/tmdb:78.json']);
    expect((await Addons.pluginQuery(t))?['type'], 'movie');
  });

  test("what isn't known is not guessed: nothing to ask, and no error", () async {
    final t = await target(_unknown, 4);
    for (final a in [kitsu, imdb, tmdb, Addon.knaben]) {
      expect(await Addons.streams(a, t), isNull, reason: a.name);
    }
    expect(await Addons.pluginQuery(t), isNull);
    expect(await Addons.best(t), isEmpty);
    expect(asked(), isEmpty);

    final k = await target(_kitsuOnly, 4);
    expect(k.idFor(const ['kitsu']), 'kitsu:4444:4');
    expect(k.idFor(const ['tt']), isNull);
  });

  test("a torrent's file: by the databases' numbers when the stream names none", () async {
    final t = await target(_cour, 1);
    AddonStream s({int? fileIdx}) => AddonStream(addon: both, url: '', text: 'x', infoHash: 'a' * 40, fileIdx: fileIdx);
    expect(t.fileNumbers(s()), (3, 13));
    expect(t.fileNumbers(s(fileIdx: 4)), (null, 1), reason: 'the addon said which');
  });

  test('torrents: this season and episode, or the number counted from the start; never another', () {
    KnabenHit h(String name) => KnabenHit(name: name, infoHash: name, seeders: 1);
    List<String> kept(int season, int episode, int? absolute, List<String> names) => [
      for (final k in Knaben.filter([for (final n in names) h(n)], title: 'Paper Comets', series: true, season: season, episode: episode, anime: true, absolute: absolute)) k.name,
    ]..sort();
    expect(
      kept(3, 13, 50, [
        'Paper.Comets.S03E13.1080p.WEB-DL.x264',
        'Paper.Comets.S03.1080p.BluRay.x265',
        '[Group] Paper Comets - 50 [1080p]',
        '[Group] Paper Comets S3 - 13 (1080p) [ABCD1234].mkv',
        '[Group] Paper Comets (Season 3) [1080p]',
        '[Group] Paper Comets (Season 2) [1080p]',
        '[Group] Paper Comets - 13 [1080p]', // episode 13 of the first season
        'Paper.Comets.S01E13.1080p.WEB-DL.x264',
        'Paper Comets 1080p BluRay', // which season it doesn't say
      ]),
      ['Paper.Comets.S03.1080p.BluRay.x265', 'Paper.Comets.S03E13.1080p.WEB-DL.x264', '[Group] Paper Comets (Season 3) [1080p]', '[Group] Paper Comets - 50 [1080p]', '[Group] Paper Comets S3 - 13 (1080p) [ABCD1234].mkv'],
    );
    expect(kept(1, 13, null, ['[Group] Paper Comets - 13 [1080p]', '[Group] Paper Comets - 12 [1080p]']), ['[Group] Paper Comets - 13 [1080p]']);
  });
}
