// A title's seasons and episodes (data/catalog/episode_source.dart), through the source's own
// interface: a TMDB show, one split by its season layout, a metadata addon's title and an anime.
// The shows, the addon and the anime databases are made up; nothing is fetched.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/episode_source.dart';
import 'package:vyse_tv/data/catalog/meta_addons.dart';
import 'package:vyse_tv/data/catalog/season_layouts.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

import 'dpad/bed/fake_addons.dart';
import 'dpad/bed/fake_net.dart';

/// Two seasons (3 episodes, then 2) and a special, as TMDB splits them.
const _show = Media(id: 700, title: 'Harbour Nights', isTv: true);

/// The same, but its seasons don't load until [_broken] is put right.
const _flaky = Media(id: 701, title: 'Static', isTv: true);

/// 6 episodes in TMDB's one season; its Seasons group splits them 3 and 3.
const _grouped = Media(id: 702, title: 'Two Tides', isTv: true);

/// 3 episodes; the third not out yet (AniList says so, with no date).
const _anime = Anime(id: 601, romaji: 'Tako no Hi', english: 'Kite Days', format: 'TV', status: 'RELEASING', episodes: 3, nextEpisode: 3);

var _broken = true;

Map<String, Object?> _ep(int n, {int season = 1, int order = 0}) => {
  'season_number': season,
  'episode_number': n,
  'name': 'Night $n',
  'order': order,
  'vote_average': 7.5,
  'still_path': '/s$season$n.jpg',
  'air_date': DateTime.utc(2024, 1, 1).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10),
};

Map<String, Object?> _details(int id, List<(int, int)> seasons, {List<Map<String, Object?>> groups = const []}) => {
  'id': id,
  'name': 'Show $id',
  'seasons': [for (final (n, count) in seasons) {'season_number': n, 'episode_count': count, 'name': n == 0 ? 'Specials' : 'Season $n'}],
  'episode_groups': {'results': groups},
};

FakeReply? _route(String method, Uri uri) {
  if (uri.host == 'api.ani.zip') {
    return uri.queryParameters['anilist_id'] == '601'
        ? FakeReply.json({
            'episodes': {
              for (var n = 1; n <= 2; n++) '$n': {'airDate': '2024-0$n-01', 'title': {'en': 'Kite $n'}},
            },
          })
        : FakeReply.notFound;
  }
  if (uri.host != 'api.themoviedb.org') return fakeAddons(method, uri);
  return switch (uri.path) {
    '/3/tv/700' => FakeReply.json(_details(700, [(0, 1), (1, 3), (2, 2)])),
    '/3/tv/700/season/0' => FakeReply.json({'episodes': [_ep(1, season: 0)]}),
    '/3/tv/700/season/1' => FakeReply.json({'episodes': [for (var n = 1; n <= 3; n++) _ep(n)]}),
    '/3/tv/700/season/2' => FakeReply.json({'episodes': [for (var n = 1; n <= 2; n++) _ep(n, season: 2)]}),
    '/3/tv/701' => FakeReply.json(_details(701, [(1, 2)])),
    '/3/tv/701/season/1' => _broken ? FakeReply.json({'status_message': 'down'}, status: 503) : FakeReply.json({'episodes': [_ep(1), _ep(2)]}),
    '/3/tv/702' => FakeReply.json(_details(702, [(1, 6)], groups: [
      {'id': 'g702', 'name': 'Seasons', 'type': 6, 'group_count': 2, 'episode_count': 6},
    ])),
    '/3/tv/702/season/1' => FakeReply.json({'episodes': [for (var n = 1; n <= 6; n++) _ep(n)]}),
    '/3/tv/episode_group/g702' => FakeReply.json({
      'id': 'g702',
      'name': 'Seasons',
      'groups': [
        {'order': 2, 'name': 'Season 2', 'episodes': [for (var n = 4; n <= 6; n++) _ep(n, order: n - 4)]},
        {'order': 1, 'name': 'Season 1', 'episodes': [for (var n = 1; n <= 3; n++) _ep(n, order: n - 1)]},
      ],
    }),
    _ => null,
  };
}

PlayerEpisode _at(int season, int number) => PlayerEpisode(season: season, number: number);
(int, int)? _spot(Episode? e) => e == null ? null : (e.season, e.number);

void main() {
  late FakeHttp net;
  setUpAll(() => HttpOverrides.global = net = FakeHttp(_route));
  setUp(() {
    net.seen.clear();
    SeasonLayouts.debugReset();
    MetaAddons.debugReset();
    AppSettings.preferSeasonGroups.set(true);
    AppSettings.seasonLayouts.set('{}');
    _broken = true;
  });
  tearDown(() => Addons.list.value = const []);

  List<String> asked(String path) => [for (final r in net.seen) if (r.contains(path)) r];

  test("a TMDB show's season, as TMDB lists it, asked for once", () async {
    final source = ShowEpisodes(_show);
    expect([for (final s in await source.seasons) s.number], [1, 2], reason: "(TMDB's details leave specials out)");
    final first = await source.season(1);
    expect([for (final e in first) (e.season, e.number, e.shownNumber, e.name)], [(1, 1, 1, 'Night 1'), (1, 2, 2, 'Night 2'), (1, 3, 3, 'Night 3')]);
    expect(first.first.rating, 7.5);
    expect(first.first.stillUrl('w780'), 'https://image.tmdb.org/t/p/w780/s11.jpg');
    expect(first.first.upcoming, isFalse);
    expect(first.first.toPlayer().name, 'Night 1');

    await source.season(1);
    await source.seasonOf(_at(1, 2));
    expect(asked('/3/tv/700/season/1'), hasLength(1), reason: 'kept by the source');
  });

  test("an addon's title: its own details list the episodes, and TMDB isn't asked", () async {
    final lantern = Addon.fromManifest(lanternUrl, lanternManifest);
    Addons.list.value = Addons.withBuiltIns([lantern]);
    final show = MetaAddons.media(lanternShow(3), type: 'series', from: lantern)!;
    final source = ShowEpisodes(show);
    final second = await source.season(2);
    expect([for (final e in second) (e.season, e.number, e.name)], [(2, 1, 'Lantern chapter 2.1'), (2, 2, 'Lantern chapter 2.2')]);
    expect(second.first.stillUrl('w780'), 'https://img.test/st321.jpg', reason: "another site's still as it is");
    expect(_spot(await source.after(_at(1, 3))), (2, 1));
    expect(asked('api.themoviedb.org'), isEmpty);
  });

  test("a season layout's split: seasons and numbers as shown, episodes kept by TMDB's own", () async {
    final source = ShowEpisodes(_grouped);
    expect([for (final s in await source.seasons) (s.number, s.episodes)], [(1, 3), (2, 3)]);
    final second = await source.season(2);
    expect([for (final e in second) (e.season, e.number, e.shown)], [(1, 4, (2, 1)), (1, 5, (2, 2)), (1, 6, (2, 3))]);
    expect(second.first.shownNumber, 1);
    expect(second.first.toMark().number, 4, reason: 'marked by its own number');
    expect((await source.seasonOf(_at(1, 5))).first.number, 4, reason: "the season it's shown in");
    expect(_spot(await source.after(_at(1, 3))), (1, 4));
    expect(_spot(await source.before(_at(1, 4))), (1, 3));
    expect(await source.first, isA<PlayerEpisode>().having((e) => (e.season, e.number), 'spot', (1, 1)));
  });

  test('next and previous go over the break between seasons; the last has no next', () async {
    final source = ShowEpisodes(_show);
    expect(_spot(await source.after(_at(1, 2))), (1, 3));
    expect(_spot(await source.after(_at(1, 3))), (2, 1));
    expect(_spot(await source.before(_at(2, 1))), (1, 3));
    expect(await source.after(_at(2, 2)), isNull, reason: 'the last episode');
    expect(await source.before(_at(1, 1)), isNull, reason: 'the first');
    expect(await source.after(_at(0, 1)), isNull, reason: 'specials lead nowhere');
  });

  test("an anime's run: one season, next while there is one, the one not out yet flagged", () async {
    final source = AnimeEpisodes(_anime);
    expect([for (final s in await source.seasons) (s.number, s.episodes)], [(0, 3)]);
    final next = await source.after(_at(0, 1));
    expect((next?.season, next?.number, next?.name, next?.upcoming), (0, 2, 'Kite 2', false));
    final third = await source.after(_at(0, 2));
    expect((third?.number, third?.upcoming), (3, true));
    expect(third?.due, isNotNull, reason: 'a date to show, though nobody knows it');
    expect(await source.after(_at(0, 3)), isNull);
    expect(_spot(await source.before(_at(0, 2))), (0, 1));
  });

  test('a season that fails says so, and the next ask tries again', () async {
    final source = ShowEpisodes(_flaky);
    await expectLater(source.season(1), throwsA(isA<TmdbException>()));
    await expectLater(source.after(_at(1, 1)), throwsA(isA<TmdbException>()));
    _broken = false;
    expect([for (final e in await source.season(1)) e.number], [1, 2]);
    expect(_spot(await source.after(_at(1, 1))), (1, 2));
    expect(asked('/3/tv/701/season/1'), hasLength(3), reason: 'two failures, then one that is kept');
  });
}
