// A show's page with its episodes split as one of TMDB's episode groups
// (data/catalog/season_layouts.dart): its Seasons group by itself, another from the menu over the
// list, and back to TMDB's own.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/season_layouts.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/details/details_page.dart';

import 'harness.dart';

/// One per screen: a show's details are kept for the run, by the test that asked for them.
Media get _show => Media(id: OnScreens.current == Screens.tv ? 990900 : 990901, title: 'Paper Lanterns', isTv: true);

Map<String, Object> _ep(int n, int order) => {
  'season_number': 1,
  'episode_number': n,
  'name': 'Night $n',
  'overview': 'What happened on night $n.',
  'order': order,
  'air_date': DateTime.utc(2023, 10, 22).add(Duration(days: 7 * (n - 1))).toIso8601String().substring(0, 10),
};

Map<String, Object> _part(int order, String name, int from, int to) => {
  'order': order,
  'name': name,
  'episodes': [for (var n = from; n <= to; n++) _ep(n, n - from)],
};

FakeReply? _route(String method, Uri uri) => switch (uri.path) {
  '/3/tv/990900' || '/3/tv/990901' => FakeReply.json({
    'id': 990900,
    'name': 'Paper Lanterns',
    'number_of_seasons': 1,
    'seasons': [
      {'season_number': 1, 'episode_count': 12, 'name': 'Season 1', 'air_date': '2023-10-22'},
    ],
    'episode_groups': {
      'results': [
        {'id': 'seasons', 'name': 'Seasons', 'type': 6, 'group_count': 2, 'episode_count': 12},
        {'id': 'cours', 'name': 'Cours', 'type': 7, 'group_count': 3, 'episode_count': 12},
      ],
    },
  }),
  '/3/tv/990900/season/1' || '/3/tv/990901/season/1' => FakeReply.json({'episodes': [for (var n = 1; n <= 12; n++) _ep(n, n)]}),
  '/3/tv/episode_group/seasons' => FakeReply.json({'id': 'seasons', 'name': 'Seasons', 'groups': [_part(1, 'Season 1', 1, 8), _part(2, 'Season 2', 9, 12)]}),
  '/3/tv/episode_group/cours' => FakeReply.json({'id': 'cours', 'name': 'Cours', 'groups': [_part(1, 'Cour 1', 1, 4), _part(2, 'Cour 2', 5, 8), _part(3, 'Cour 3', 9, 12)]}),
  _ => null,
};

void main() {
  late FakeRoute route;
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    route = Bed.http.route;
    Bed.http.route = (method, uri) => _route(method, uri) ?? route(method, uri);
  });
  tearDownAll(() => Bed.http.route = route);

  testWidgets('the Seasons group by itself; the menu picks another, and TMDB\'s own', (t) async {
    TvDetectionService.debugReset();
    await t.runAsync(() => TvDetectionService.getInstance(forceTv: OnScreens.current == Screens.tv));
    addTearDown(TvDetectionService.debugReset);
    SeasonLayouts.debugReset();
    AppSettings.seasonLayouts.set('{}');
    addTearDown(() => AppSettings.seasonLayouts.set('{}'));

    final problems = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.push(t, DetailsPage(media: _show));
      final menu = find.byTooltip('Episode order');
      Finder using(String name) => find.descendant(of: menu, matching: find.text(name));
      expect(find.text('2 seasons'), findsOneWidget);
      expect(using('Seasons'), findsOneWidget);

      // (a remote walks the menu, which opens on the split in use; a finger taps it)
      if (OnScreens.current == Screens.tv) {
        await Bed.focus(t, menu);
        await Bed.ok(t);
        await Bed.picture(t, 'season_layouts_menu');
        await Bed.down(t);
        await Bed.ok(t);
      } else {
        await t.tap(menu);
        await Bed.settle(t);
        await Bed.picture(t, 'season_layouts_menu');
        await t.tap(find.text('Cours'));
        await Bed.settle(t);
      }
      expect(SeasonLayouts.picked(_show.id), 'cours');
      expect(find.text('3 seasons'), findsOneWidget);
      expect(using('Cours'), findsOneWidget);

      SeasonLayouts.pick(_show, SeasonLayouts.own);
      await Bed.settle(t);
      expect(find.text('1 season'), findsOneWidget);
      expect(using('TMDB default'), findsOneWidget);
    });
    expect(problems, isEmpty);
  }, variant: OnScreens(Screens.android));
}
