import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/screens/library/history_page.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';

import 'bed/fake_sync_now.dart';
import 'harness.dart';

Finder _inList(Finder f) => find.descendant(of: find.byType(MyListPage), matching: f);
Finder _inHistory(Finder f) => find.descendant(of: find.byType(HistoryPage), matching: f);

/// Sync now on a phone: an icon with its name as the tooltip, beside Can't decide? and Clear all,
/// down to a 320-wide screen.
void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.android));
  final fake = FakeSyncNow();
  setUp(() {
    fake.runs = 0;
    fake.use();
  });
  tearDown(fake.done);
  final phones = OnScreens([Screens.phone, const Screen('small', Size(320, 568))]);

  Future<void> syncs(WidgetTester t, Finder Function(Finder) within, String page) async {
    expect(within(find.text('Sync now')), findsNothing, reason: 'icon only on a phone');
    final button = within(find.byTooltip('Sync now'));
    expect(button, findsOneWidget);
    await Bed.picture(t, 'sync_now_phone/${page}_rest');

    await t.tap(button);
    await Bed.settle(t, rounds: 2);
    expect(within(find.byTooltip('Syncing…')), findsOneWidget);
    await t.tap(within(find.byTooltip('Syncing…')));
    await Bed.settle(t, rounds: 2);
    expect(fake.runs, 1, reason: 'a second press starts nothing');
    await Bed.picture(t, 'sync_now_phone/${page}_syncing');

    fake.finish();
    await Bed.settle(t, rounds: 12);
    expect(within(find.byTooltip('Sync now')), findsOneWidget);
  }

  testWidgets("My List: Sync now is an icon beside Can't decide?", (t) async {
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'list');
      await Bed.settle(t, rounds: 4);
      expect(_inList(find.byTooltip('Pick something from your list')), findsOneWidget);
      await syncs(t, _inList, 'list');
    });
    expect(overflows, isEmpty);
  }, variant: phones);

  testWidgets('Watch History: Sync now is an icon beside Clear all', (t) async {
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'history');
      await Bed.settle(t, rounds: 4);
      expect(_inHistory(find.byTooltip('Clear watch history')), findsOneWidget);
      await syncs(t, _inHistory, 'history');
    });
    expect(overflows, isEmpty);
  }, variant: phones);
}
