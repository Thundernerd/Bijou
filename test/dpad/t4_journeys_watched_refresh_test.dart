import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart' show MyList, SavedTitle;
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/source_utils.dart';
import 'package:vyse_tv/mpv/mpv.dart' show Player;
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/widgets/watched_marks.dart';

import 'harness.dart';

/// Back from the player, the page underneath says what was just watched: no reopening it.
void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.android));
  final tv = OnScreens(const [Screens.tv]);

  Future<void> start(WidgetTester t) async {
    TvDetectionService.debugReset();
    await t.runAsync(() => TvDetectionService.getInstance(forceTv: true));
    PlayerEngine.debugOffered = true;
    Player.debugExoOnAnyPlatform = true;
    Bed.exoCalls.clear();
    Bed.streams = [FoundStream(url: 'http://files.test/film.mkv', type: 'mkv')];
    final route = Bed.http.route;
    Bed.http.route = (method, uri) => uri.host == 'files.test' ? const FakeReply(206, [0, 0, 0, 0], type: 'video/x-matroska') : route(method, uri);
    final saved = WatchProgress.entries.value;
    addTearDown(() {
      TvDetectionService.debugReset();
      PlayerEngine.debugOffered = null;
      Player.debugExoOnAnyPlatform = false;
      Bed.streams = null;
      Bed.http.route = route;
      WatchProgress.entries.value = saved;
    });
    await Bed.pumpShell(t);
  }

  /// Plays what the player opened to [seconds] of [length].
  Future<void> playTo(WidgetTester t, double seconds, {double length = 6000}) async {
    await Bed.exoProperty(t, 'paused-for-cache', false);
    await Bed.exoProperty(t, 'duration', length);
    await Bed.exoProperty(t, 'pause', false);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    await Bed.exoProperty(t, 'time-pos', seconds);
    await t.pump(const Duration(milliseconds: 100));
  }

  String watchedButton(WidgetTester t) {
    final texts = t.widgetList<Text>(find.descendant(of: find.byType(WatchedButton), matching: find.byType(Text)));
    return texts.map((w) => w.data).join();
  }

  testWidgets('a film played past the watched point: back on its details, the button says Watched', (t) async {
    await start(t);
    final film = Bed.freshTitle();
    await Bed.push(t, DetailsPage(media: film));
    expect(watchedButton(t), 'Mark watched');

    await Bed.openPlayer(t, media: film);
    await playTo(t, 5820); // 97%
    await Bed.closePlayer(t);

    expect(find.byType(PlayerPage), findsNothing);
    expect(find.byType(DetailsPage), findsOneWidget, reason: 'back on the details');
    expect(WatchProgress.isSeen(film), isTrue);
    expect(watchedButton(t), 'Watched', reason: 'the button follows at once');
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('a film left half way: back on its details, it says Resume, not Watched', (t) async {
    await start(t);
    final film = Bed.freshTitle();
    await Bed.push(t, DetailsPage(media: film));

    await Bed.openPlayer(t, media: film);
    await playTo(t, 3000);
    await Bed.closePlayer(t);

    expect(WatchProgress.isSeen(film), isFalse);
    expect(watchedButton(t), 'Mark watched');
    expect(find.textContaining('Resume'), findsWidgets);
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('an episode played past the watched point: back on the show, its tick is on and Play moves to the next', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    await Bed.push(t, DetailsPage(media: show));
    expect(find.textContaining('Play E1'), findsWidgets);

    await Bed.openPlayer(t, media: show, series: true, episode: const PlayerEpisode(season: 1, number: 1));
    await playTo(t, 2850, length: 2940); // 97%
    await Bed.closePlayer(t);

    expect(WatchProgress.isSeen(show, season: 1, episode: 1), isTrue);
    expect(find.byType(DetailsPage), findsOneWidget);
    expect(find.textContaining('Play E2'), findsWidgets, reason: 'Play moves on to the next episode');
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('an episode played from the episode list: back on it, the list has moved on to the next one, with the ring', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    await Bed.push(t, DetailsPage(media: show));
    if (!Bed.focused().contains("'Play'")) await Bed.down(t);
    for (var i = 0; i < 12 && !Bed.focused().contains('_SeasonNumber'); i++) {
      await Bed.down(t);
    }
    await Bed.right(t);
    expect(Bed.focused(), contains("'Play E1'"));

    await Bed.openPlayer(t, media: show, series: true, episode: const PlayerEpisode(season: 1, number: 1));
    await playTo(t, 2850, length: 2940); // 97%
    await Bed.closePlayer(t);

    expect(WatchProgress.isSeen(show, season: 1, episode: 1), isTrue);
    expect(find.textContaining('Chapter 2:'), findsWidgets, reason: 'the list shows the episode to carry on with');
    expect(Bed.focused(), contains("'Play E2'"), reason: 'and the ring is on its Play: ${Bed.focused()}');
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('My List: an episode played past the watched point, back on the list its card says Next', (t) async {
    await start(t);
    final show = Bed.freshTitle(series: true);
    final had = MyList.items.value;
    addTearDown(() => MyList.items.value = had);
    MyList.addAll([SavedTitle(show, DateTime.now())]);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    expect(find.byType(MyListPage), findsOneWidget);

    await Bed.openPlayer(t, media: show, series: true, episode: const PlayerEpisode(season: 1, number: 1));
    await playTo(t, 2850, length: 2940); // 97%
    await Bed.closePlayer(t);
    await Bed.settle(t, rounds: 8);

    expect(find.byType(MyListPage), findsOneWidget);
    expect(find.descendant(of: find.byType(MyListPage), matching: find.textContaining(RegExp(r'^Next S1.E2'))), findsWidgets, reason: 'Next: the episode after it');
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('the Watched mark is there as the player starts to go, not once it has gone', (t) async {
    await start(t);
    final film = Bed.freshTitle();
    await Bed.push(t, DetailsPage(media: film));
    await Bed.openPlayer(t, media: film);
    await playTo(t, 5820); // 97%, the last save 10 s ago or more: none since

    // Back until the page starts to close (the first may only bring the controls up)
    for (var i = 0; i < 5 && !WatchProgress.isSeen(film); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(PlayerPage), findsOneWidget, reason: 'still on its way out');
    expect(WatchProgress.isSeen(film), isTrue, reason: 'saved as it started to go');
    await t.pump(const Duration(milliseconds: 16));
    expect(watchedButton(t), 'Watched', reason: 'so the details say so as they come back');
    await Bed.settle(t, rounds: 4);
    expect(find.byType(PlayerPage), findsNothing);
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  /// Plays to the last second and the engine says it reached the end: the player goes back by itself.
  Future<void> playToTheEnd(WidgetTester t, {double length = 6000}) async {
    await playTo(t, length - .4, length: length);
    await Bed.exoProperty(t, 'eof-reached', true);
    await t.pump(PlayerController.finishGrace);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(PlayerPage), findsNothing, reason: 'the player went back by itself');
  }

  testWidgets('a film played to its end: the player goes back by itself and the details say Watched', (t) async {
    await start(t);
    final film = Bed.freshTitle();
    await Bed.push(t, DetailsPage(media: film));
    expect(watchedButton(t), 'Mark watched');
    await Bed.openPlayer(t, media: film);
    await playToTheEnd(t);
    expect(find.byType(DetailsPage), findsOneWidget);
    expect(watchedButton(t), 'Watched');
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);

  testWidgets('an episode played to its end from the list (Auto next off): back by itself, the list on the next one', (t) async {
    await start(t);
    final was = AppSettings.autoNext.value;
    AppSettings.autoNext.value = false;
    addTearDown(() => AppSettings.autoNext.value = was);
    final show = Bed.freshTitle(series: true);
    await Bed.push(t, DetailsPage(media: show));
    if (!Bed.focused().contains("'Play'")) await Bed.down(t);
    for (var i = 0; i < 12 && !Bed.focused().contains('_SeasonNumber'); i++) {
      await Bed.down(t);
    }
    await Bed.right(t);
    expect(Bed.focused(), contains("'Play E1'"));

    await Bed.openPlayer(t, media: show, series: true, episode: const PlayerEpisode(season: 1, number: 1));
    await playToTheEnd(t, length: 2940);

    expect(WatchProgress.isSeen(show, season: 1, episode: 1), isTrue);
    expect(find.textContaining('Chapter 2:'), findsWidgets);
    expect(Bed.focused(), contains("'Play E2'"), reason: Bed.focused());
    await Bed.back(t);
    await t.pump(const Duration(seconds: 4));
  }, variant: tv);
}
