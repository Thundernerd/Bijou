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

  testWidgets('a TV: the player has no Minimize, and M does nothing', (t) async {
    expect(playersCanMinimize, isFalse);
    await Bed.openPlayer(t);
    await Bed.dpadMode(t);
    await Bed.ok(t);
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
