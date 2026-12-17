import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/episode_source.dart';
import 'package:vyse_tv/data/catalog/season_layouts.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/up_next.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

import 'dpad/bed/fake_net.dart';

const _show = Media(id: 900, title: 'Paper Lanterns', isTv: true);

Map<String, Object> _ep(int n, {int season = 1, int order = 0, String? day}) => {
  'season_number': season,
  'episode_number': n,
  'name': 'Night $n',
  'order': order,
  'air_date': day ?? DateTime.utc(2023, 10, 22).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10),
};

Map<String, Object> _part(int order, String name, List<Map<String, Object>> episodes) => {'order': order, 'name': name, 'episodes': episodes};
List<Map<String, Object>> _run(int from, int to) => [for (var n = from; n <= to; n++) _ep(n, order: n - from)];

/// 12 episodes in TMDB's one season: seasons of 4, 4 and 4, and cours that stop at 8.
FakeReply? _route(String method, Uri uri) => switch (uri.path) {
  '/3/tv/900' => FakeReply.json({
    'id': 900,
    'name': 'Paper Lanterns',
    'seasons': [
      {'season_number': 0, 'episode_count': 1},
      {'season_number': 1, 'episode_count': 12, 'name': 'Season 1'},
    ],
    'episode_groups': {
      'results': [
        {'id': 'cours', 'name': 'Cours', 'type': 7, 'group_count': 2, 'episode_count': 8},
        {'id': 'seasons', 'name': 'Seasons', 'type': 6, 'group_count': 4, 'episode_count': 13},
        {'id': 'empty', 'name': 'Seasons', 'type': 6, 'group_count': 0, 'episode_count': 0},
      ],
    },
  }),
  '/3/tv/900/season/1' => FakeReply.json({'episodes': _run(1, 12)}),
  '/3/tv/episode_group/seasons' => FakeReply.json({
    'id': 'seasons',
    'name': 'Seasons',
    'groups': [
      _part(0, 'Specials', [_ep(1, season: 0)]),
      _part(3, 'Season 3', _run(9, 12)),
      _part(1, 'Season 1', _run(1, 4)),
      _part(2, 'Season 2', _run(5, 8)),
    ],
  }),
  '/3/tv/episode_group/cours' => FakeReply.json({
    'id': 'cours',
    'name': 'Cours',
    'groups': [_part(1, 'Cour 1', _run(1, 4)), _part(2, 'Cour 2', _run(5, 8))],
  }),
  _ => null,
};

SeasonGroup _group(String name, {int episodes = 10}) => (id: name, name: name, type: 6, groups: 2, episodes: episodes);

void main() {
  late FakeHttp net;
  setUpAll(() => HttpOverrides.global = net = FakeHttp(_route));
  setUp(() {
    net.seen.clear();
    SeasonLayouts.debugReset();
    AppSettings.preferSeasonGroups.set(true);
    AppSettings.seasonLayouts.set('{}');
  });

  test('the Seasons group is used by itself; episodes keep their own numbers', () async {
    final store = ShowEpisodes(_show);
    expect([for (final s in await store.seasons) (s.number, s.label, s.episodes)], [(1, 'Season 1', 4), (2, 'Season 2', 4), (3, 'Season 3', 4)]);
    final second = await store.season(2);
    expect([for (final e in second) e.shownNumber], [1, 2, 3, 4]);
    expect((second.first.season, second.first.number), (1, 5));
    expect(second.first.toMark().number, 5, reason: 'marked by its own number');
    expect(SeasonLayouts.label(_show, 1, 5), 'S2:E1');
    expect(SeasonLayouts.code(_show, 1, 12), 'S03E04');
    expect(SeasonLayouts.shown(_show, 0, 1), (0, 1), reason: 'a special is left as it is');
  });

  test('next and previous go over the break between seasons', () async {
    final store = ShowEpisodes(_show);
    expect((await store.after(const PlayerEpisode(season: 1, number: 4)))?.number, 5);
    expect((await store.before(const PlayerEpisode(season: 1, number: 9)))?.number, 8);
    expect(await store.after(const PlayerEpisode(season: 1, number: 12)), isNull);
    expect(await store.before(const PlayerEpisode(season: 1, number: 1)), isNull);
    expect((await store.seasonOf(const PlayerEpisode(season: 1, number: 6))).first.number, 5);
  });

  test("a show's own pick comes before the setting; TMDB's own split asks for no group", () async {
    SeasonLayouts.pick(_show, SeasonLayouts.own);
    final store = ShowEpisodes(_show);
    expect([for (final s in await store.seasons) s.episodes], [12]);
    expect((await store.season(1)).last.shownNumber, 12);
    expect(SeasonLayouts.label(_show, 1, 5), 'S1:E5');
    expect(net.seen.where((r) => r.contains('episode_group/')), isEmpty);

    AppSettings.preferSeasonGroups.set(false);
    SeasonLayouts.pick(_show, 'cours');
    expect((await SeasonLayouts.of(_show))?.name, 'Cours');
  });

  test("where a finished episode carries on goes by the layout's order, in TMDB's own numbers", () async {
    await SeasonLayouts.of(_show);
    WatchEntry watched(int episode) => WatchEntry(
      media: _show,
      position: const Duration(minutes: 40),
      duration: const Duration(minutes: 40),
      updated: DateTime.now().subtract(UpNext.window * 2),
      season: 1,
      episode: episode,
    );
    // (TMDB counts one season of 12: the layout's own seasons are what the details show)
    const tmdb = [Season(1, 'Season 1', 12, null, null)];
    final after4 = UpNext.landing(watched(4), seasons: tmdb)!;
    expect((after4.season, after4.number), (1, 5));
    expect(SeasonLayouts.label(_show, after4.season, after4.number), 'S2:E1', reason: "the layout's season 2 first");
    final last = UpNext.landing(watched(12), seasons: tmdb)!;
    expect((last.season, last.number), (1, 12), reason: "the layout's last: that finale again");
  });

  test('a group without the newest episodes still shows them', () async {
    SeasonLayouts.pick(_show, 'cours');
    final l = await SeasonLayouts.of(_show);
    expect([for (final s in l!.seasons) (s.label, s.episodes)], [('Cour 1', 4), ('Cour 2', 8)], reason: 'they carry straight on');
    expect(l.shown((1, 9)), (2, 5));
  });

  test("episodes that don't carry on from the group get a season of their own, and it isn't used by itself", () {
    final l = SeasonLayout.build({'id': 'g', 'name': 'Seasons', 'groups': [_part(1, 'Season 1', _run(1, 4))]}, all: [_ep(5, day: '2026-01-01')]);
    expect([for (final s in l!.seasons) s.name], ['Season 1', 'Other episodes']);
    expect(l.complete, isFalse);
  });

  test("only groups called just that are a show's seasons", () {
    final found = SeasonLayouts.seasonGroups([for (final n in ['Netflix Seasons', 'TV Seasons', 'Seasons + OVAs', 'Seasons+OVA', 'Story Arcs', 'Seasons', 'Cours']) _group(n)]);
    expect([for (final g in found) g.name], ['Seasons', 'TV Seasons']);
  });

  test("what isn't a show of TMDB's is left alone", () async {
    const anime = Media(id: 900, title: 'x', isTv: true, anime: true), addon = Media(id: 900, title: 'x', isTv: true, addonId: 'tt1');
    expect(await SeasonLayouts.of(anime), isNull);
    expect(await SeasonLayouts.of(addon), isNull);
    expect(SeasonLayouts.label(anime, 0, 5), 'E5');
    expect(net.seen, isEmpty);
  });
}
