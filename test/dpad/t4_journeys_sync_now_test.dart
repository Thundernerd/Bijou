import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sync_now.dart';
import 'package:vyse_tv/screens/library/history_page.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';

import 'bed/fake_sync_now.dart';
import 'harness.dart';

Finder _inList(Finder f) => find.descendant(of: find.byType(MyListPage), matching: f);
Finder _inHistory(Finder f) => find.descendant(of: find.byType(HistoryPage), matching: f);

/// Sync now in My List's and Watch History's headers, on a desktop: at rest, while it syncs, the toast
/// after, with the lists empty, and not there at all when nothing is set up to sync from.
void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows));
  final fake = FakeSyncNow();
  setUp(() {
    fake.runs = 0;
    fake.use();
  });
  tearDown(fake.done);
  final desktop = OnScreens([Screens.desktop]);

  testWidgets('My List: Sync now sits left of Can\'t decide?, and says Syncing… until it ends', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    final button = _inList(find.text('Sync now'));
    expect(button, findsOneWidget);
    expect(t.getRect(button).right, lessThan(t.getRect(_inList(find.text("Can't decide?"))).left));
    await Bed.picture(t, 'sync_now/list_rest');

    await t.tap(button);
    await Bed.settle(t, rounds: 2);
    expect(_inList(find.text('Syncing…')), findsOneWidget);
    expect(fake.runs, 1);
    await Bed.picture(t, 'sync_now/list_syncing');

    await t.tap(_inList(find.text('Syncing…')));
    await Bed.settle(t, rounds: 2);
    expect(fake.runs, 1, reason: 'a second press starts nothing');

    fake.finish();
    await Bed.settle(t, rounds: 2);
    expect(_inList(find.text('Sync now')), findsOneWidget);
    expect(find.text('Up to date'), findsOneWidget);
    await Bed.picture(t, 'sync_now/toast_up_to_date');
    await Bed.settle(t, rounds: 12);
  }, variant: desktop);

  testWidgets('My List: an offline account says so', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    await t.tap(_inList(find.text('Sync now')));
    await Bed.settle(t, rounds: 2);
    fake.finish(SyncOutcome.offline);
    await Bed.settle(t, rounds: 2);
    expect(find.text("Couldn't reach your account · you're offline"), findsOneWidget);
    await Bed.picture(t, 'sync_now/toast_offline');
    await Bed.settle(t, rounds: 24);
  }, variant: desktop);

  testWidgets('Watch History: Sync now sits left of Clear all', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'history');
    await Bed.settle(t, rounds: 4);
    final button = _inHistory(find.text('Sync now'));
    expect(button, findsOneWidget);
    expect(t.getRect(button).right, lessThan(t.getRect(_inHistory(find.text('Clear all'))).left));
    await Bed.picture(t, 'sync_now/history_rest');

    await t.tap(button);
    await Bed.settle(t, rounds: 2);
    expect(_inHistory(find.text('Syncing…')), findsOneWidget);
    await Bed.picture(t, 'sync_now/history_syncing');
    fake.finish();
    await Bed.settle(t, rounds: 12);
    expect(_inHistory(find.text('Sync now')), findsOneWidget);
  }, variant: desktop);

  testWidgets('with nothing saved or watched, Sync now is still there', (t) async {
    final list = MyList.items.value, watched = WatchProgress.entries.value;
    addTearDown(() {
      MyList.items.value = list;
      WatchProgress.entries.value = watched;
    });
    MyList.items.value = const [];
    WatchProgress.entries.value = const [];
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    expect(_inList(find.text('Sync now')), findsOneWidget, reason: 'an empty list on a new device is why you press it');
    expect(_inList(find.text('Find something')), findsOneWidget);
    await Bed.picture(t, 'sync_now/list_empty');

    await Bed.openSection(t, 'history');
    await Bed.settle(t, rounds: 4);
    expect(_inHistory(find.text('Sync now')), findsOneWidget);
    expect(_inHistory(find.text('Clear all')), findsNothing);
    await Bed.picture(t, 'sync_now/history_empty');
  }, variant: desktop);

  testWidgets('with nothing set up to sync from, neither page shows it', (t) async {
    SyncNow.debugSources(null);
    expect(SyncNow.available, isFalse, reason: 'the bed is signed out, unpaired and has no trackers');
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    expect(_inList(find.text('Sync now')), findsNothing);
    expect(_inList(find.text("Can't decide?")), findsOneWidget);
    await Bed.picture(t, 'sync_now/list_none');

    await Bed.openSection(t, 'history');
    await Bed.settle(t, rounds: 4);
    expect(_inHistory(find.text('Sync now')), findsNothing);
    await Bed.picture(t, 'sync_now/history_none');
  }, variant: desktop);
}
