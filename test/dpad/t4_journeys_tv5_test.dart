// The fifth round of feedback from testers' TVs (2026-11-18), item by item. docs/dpad/PLAN.md
// note 90 has the round; the ring round a text link is in t1_ring_room_test.dart and the
// number that dropped back by itself in test/account_sync_test.dart.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/layout.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/mpv/mpv.dart' show Player;
import 'package:vyse_tv/screens/player/player_page.dart';

import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  setUp(() {
    PlayerEngine.debugOffered = true;
    Player.debugExoOnAnyPlatform = true;
    AppSettings.playerEngine.set('');
  });
  tearDown(() {
    PlayerEngine.debugOffered = null;
    Player.debugExoOnAnyPlatform = false;
    AppSettings.playerEngine.set('');
  });
  final tv = OnScreens([Screens.tv]);

  // "The arrow down is for like picture and picture right? The black square plays the film but
  // a portion of the bottom is cutoff, is that needed or was just for android mobile?" It was
  // the small window, which is for a pointer; nothing floats over a TV's pages.
  testWidgets('a TV: the player has no Minimize, and M does nothing', (t) async {
    expect(playersCanMinimize, isFalse);
    await Bed.openPlayer(t);
    await Bed.dpadMode(t);
    await Bed.ok(t); // the controls come up
    await Bed.settle(t, rounds: 2);
    expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Minimize')), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.byIcon(Icons.arrow_back_rounded), findsWidgets, reason: 'Back is still there');
    await t.sendKeyEvent(LogicalKeyboardKey.keyM);
    await Bed.settle(t, rounds: 4);
    expect(MiniPlayer.session.value, isNull);
    expect(find.byType(PlayerPage), findsOneWidget, reason: 'the player is still on its page');
    await Bed.closePlayer(t);
  }, variant: tv);
}
