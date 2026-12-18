import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/player/player_controller.dart';
import 'package:vyse_tv/screens/player/player_page.dart';

import 'harness.dart';

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows));
  final laptop = OnScreens([Screens.laptop]);

  /// A film playing on mpv, up to its last second, then mpv says it reached the end.
  Future<Media> playedToTheEnd(WidgetTester t) async {
    final film = Bed.freshTitle();
    await Bed.openPlayer(t, media: film);
    await Bed.videoProperty(t, 'duration', 600.0);
    await Bed.videoProperty(t, 'pause', false);
    await Bed.videoProperty(t, 'paused-for-cache', false);
    // (the engine tells positions at most 4 times a second, by the wall clock)
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    await Bed.videoProperty(t, 'time-pos', 1.0);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    await Bed.videoProperty(t, 'time-pos', 599.6);
    await Bed.videoProperty(t, 'eof-reached', true);
    return film;
  }

  testWidgets('a film played to its end goes back to where it was opened from, saved as watched', (t) async {
    final film = await playedToTheEnd(t);
    expect(find.byType(PlayerPage), findsOneWidget, reason: 'it stays a moment');
    await t.pump(PlayerController.finishGrace);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(PlayerPage), findsNothing);
    expect(WatchProgress.find(film)?.finished, isTrue);
  }, variant: laptop);

  testWidgets('a press while it has ended keeps the player open', (t) async {
    await playedToTheEnd(t);
    await t.pump(const Duration(seconds: 1));
    await Bed.left(t);
    await t.pump(PlayerController.finishGrace * 2);
    await Bed.settle(t, rounds: 2);
    expect(find.byType(PlayerPage), findsOneWidget);
    await Bed.closePlayer(t);
  }, variant: laptop);
}
