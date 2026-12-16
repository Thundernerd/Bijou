import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';

import '../harness.dart';
import 'phase8_pages.dart' show movedTabs, openProfile, openSettings;

Future<void> tapOn(WidgetTester t, Finder finder) async {
  await t.tap(finder.first);
  await Bed.settle(t);
}

final Map<String, Future<void> Function(WidgetTester t)> forkLooks = {
  'settings_lan': (t) => openSettingsTab(t, 'LAN Sync'),
  'settings_backup': (t) => openSettingsTab(t, 'Backup & Restore'),
};

Future<void> openSettingsTab(WidgetTester t, String tab) async {
  if (OnScreens.current.size.width >= 640) return openSettings(t, tab);
  final (to, part) = movedTabs[tab] ?? (tab, null);
  await openProfile(t);
  final row = find.descendant(of: find.byType(ProfilePage), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right)).first;
  final label = find.descendant(of: row, matching: find.text(to));
  await t.scrollUntilVisible(label, 120, scrollable: row);
  await t.pump(const Duration(milliseconds: 300));
  await t.tap(label);
  await Bed.settle(t, rounds: 4);
  if (part != null) {
    await t.tap(find.descendant(of: find.byType(ProfilePage), matching: find.text(part)).last);
    await Bed.settle(t, rounds: 4);
  }
}
