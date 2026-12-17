import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/details/episode_explorer.dart';
import 'package:vyse_tv/screens/home/up_next.dart';

import 'harness.dart';

/// A show's details open their episodes at the one to carry on with: the one the header's Play would play.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
  });
  final screen = OnScreens(Screens.android);

  Future<void> start(WidgetTester t) async {
    TvDetectionService.debugReset();
    await t.runAsync(() => TvDetectionService.getInstance(forceTv: OnScreens.current == Screens.tv));
    addTearDown(TvDetectionService.debugReset);
    final saved = WatchProgress.entries.value;
    addTearDown(() => WatchProgress.entries.value = saved);
    UpNext.debugReset();
    addTearDown(UpNext.debugReset);
  }

  void watched(Media show, int season, int episode, {bool done = true}) => WatchProgress.record(
    show,
    position: Duration(minutes: done ? 47 : 12),
    duration: const Duration(minutes: 47),
    season: season,
    episode: episode,
    episodeName: 'Chapter $episode',
  );

  String? onSeason() {
    final f = Bed.focused();
    if (!f.contains('_SeasonNumber')) return null;
    return RegExp(r"'(\d\d)'").firstMatch(f)?.group(1);
  }

  Future<void> open(WidgetTester t, Media show) async {
    await Bed.pumpShell(t);
    await Bed.push(t, DetailsPage(media: show));
    await Bed.settle(t, rounds: 4);
    expect(find.byType(EpisodeExplorer), findsOneWidget);
  }

  void shows(int season, int episode, String why) {
    final code = 'S${season.toString().padLeft(2, '0')}  ·  E${episode.toString().padLeft(2, '0')}';
    expect(find.textContaining(code), findsWidgets, reason: why);
    expect(find.text('Play E$episode'), findsWidgets, reason: why);
  }

  Future<void> intoEpisodes(WidgetTester t) async {
    expect(Bed.focused(), isNot(contains('Play E')), reason: 'the page starts where it did: not in the episodes');
    for (var i = 0; i < 12 && onSeason() == null && !Bed.focused().contains('Play E'); i++) {
      await Bed.down(t);
    }
    await Bed.settle(t, rounds: 2);
  }

  testWidgets('part-way through S3:E5: the episodes open at season 3, episode 5', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    watched(show, 3, 5, done: false);
    await open(t, show);
    shows(3, 5, 'the episode Resume would play');
    if (OnScreens.current == Screens.tv) {
      await intoEpisodes(t);
      expect(Bed.focused(), contains("'Play E5'"), reason: 'Down into the episodes lands on the one to carry on with');
      expect(Bed.focusInView(), isTrue);
      shows(3, 5, 'season 3 showing');
      final picked = [
        for (final w in t.widgetList(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_SeasonNumber')))
          if ((w as dynamic).selected as bool) ((w as dynamic).season as Season).number,
      ];
      expect(picked, [3], reason: 'the seasons show season 3 picked');
      await Bed.picture(t, 'minors/continue-episode/mid_season_3');
    }
  }, variant: screen);

  testWidgets('S3:E5 watched to the end: the episodes open at S3:E6', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    watched(show, 3, 5);
    UpNext.lookUp(WatchProgress.entries.value);
    await open(t, show);
    shows(3, 6, 'the episode after it, as on the Play pill');
    expect(find.textContaining('S3:E6'), findsWidgets, reason: 'the pill and the episodes agree');
  }, variant: screen);

  testWidgets('a season finale watched: the episodes open at the next season’s first', (t) async {
    await start(t);
    final show = Bed.catalogue[80 + sixSeasons % 1000];
    watched(show, 3, 10);
    await open(t, show);
    await Bed.settle(t, rounds: 4);
    shows(4, 1, 'the first of season 4, once Up next has answered');
    expect(find.textContaining('S4:E1'), findsWidgets);
  }, variant: screen);

  testWidgets('the last episode of the show watched, nothing after it: the episodes stay on it', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    watched(show, 3, 8);
    await open(t, show);
    await Bed.settle(t, rounds: 4);
    shows(3, 8, 'nothing comes after the last episode');
  }, variant: screen);

  testWidgets('nothing watched: the episodes open at S1:E1, as before', (t) async {
    await start(t);
    var show = Bed.freshTitle(series: true);
    while (WatchProgress.find(show) != null) {
      show = Bed.freshTitle(series: true);
    }
    await open(t, show);
    shows(1, 1, 'no progress: the first episode');
    if (OnScreens.current == Screens.tv) {
      await intoEpisodes(t);
      expect(onSeason(), '01', reason: 'Down comes to the seasons, on the first, as before');
    }
  }, variant: screen);

  testWidgets('a season the viewer picked is kept when the progress moves on and Up next answers', (t) async {
    await start(t);
    final show = Bed.catalogue[80 + sixSeasons % 1000];
    watched(show, 5, 4, done: false);
    await open(t, show);
    shows(5, 4, 'the episode Resume would play');
    await t.tap(find.descendant(of: find.byType(EpisodeExplorer), matching: find.text('02')).first);
    await Bed.settle(t, rounds: 2);
    shows(2, 1, 'the season picked');
    watched(show, 5, 4);
    UpNext.lookUp(WatchProgress.entries.value);
    await Bed.settle(t, rounds: 6);
    expect(find.textContaining('S5:E5'), findsWidgets, reason: 'Up next answered: the pill moved on');
    shows(2, 1, 'the season picked stays');
  }, variant: OnScreens([Screens.tv]));
}
