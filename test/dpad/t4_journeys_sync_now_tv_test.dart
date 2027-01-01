import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/library/history_page.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_sync_now.dart';
import 'harness.dart';

Finder _inList(Finder f) => find.descendant(of: find.byType(MyListPage), matching: f);
Finder _inHistory(Finder f) => find.descendant(of: find.byType(HistoryPage), matching: f);

/// Sync now on a TV: reached with the D-pad and pressed with OK, keeping focus while it syncs.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final fake = FakeSyncNow();
  setUp(() {
    fake.runs = 0;
    fake.use();
  });
  tearDown(fake.done);
  final tv = OnScreens([Screens.tv]);

  Future<void> syncs(WidgetTester t, Finder Function(String label) button, String page) async {
    await Bed.dpadMode(t);
    await Bed.focus(t, button('Sync now'));
    await Bed.picture(t, 'sync_now_tv/${page}_rest');

    await Bed.ok(t);
    expect(fake.runs, 1);
    expect(button('Syncing…'), findsOneWidget);
    expect(Bed.nodeOf(t, button('Syncing…')).hasPrimaryFocus, isTrue, reason: 'focus stays on it while it syncs');
    await Bed.picture(t, 'sync_now_tv/${page}_syncing');

    await Bed.ok(t);
    expect(fake.runs, 1, reason: 'a second OK starts nothing');

    fake.finish();
    await Bed.settle(t, rounds: 12);
    expect(button('Sync now'), findsOneWidget);
    expect(Bed.nodeOf(t, button('Sync now')).hasPrimaryFocus, isTrue);
  }

  testWidgets("My List: Sync now is an outlined TV button beside Can't decide?", (t) async {
    expect(PlatformDetector.isTV(), isTrue);
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    expect(_inList(find.widgetWithText(TvButton, "Can't decide?")), findsOneWidget);
    await syncs(t, (label) => _inList(find.widgetWithText(TvButton, label)), 'list');
  }, variant: tv);

  testWidgets('Watch History: Sync now is a pill beside Clear all, pressed with OK', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'history');
    await Bed.settle(t, rounds: 4);
    expect(_inHistory(find.text('Clear all')), findsOneWidget);
    await syncs(t, (label) => find.ancestor(of: _inHistory(find.text(label)), matching: find.byType(Pressable)).first, 'history');
  }, variant: tv);
}
