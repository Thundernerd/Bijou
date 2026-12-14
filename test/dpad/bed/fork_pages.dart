// The pages that came with WizardOfXerox's fork, opened the way a person gets to them, for
// the look tests (look_fork_pages_*_test.dart) and the TV walk (t4_journeys_fork_pages_test).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/radio/radio_player.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/screens/radio/radio_page.dart';

import '../harness.dart';
import 'fake_fork.dart';
import 'phase8_pages.dart' show movedTabs, openProfile, openSettings;

/// Radio, its stations loaded.
Future<void> openRadio(WidgetTester t) async {
  await Bed.push(t, const RadioPage());
  await Bed.realIo(t, until: () => find.textContaining('Groove Salad').evaluate().isNotEmpty);
  await Bed.settle(t);
}

/// Presses what [finder] finds, as a pointer does, and lets the page answer.
Future<void> tapOn(WidgetTester t, Finder finder) async {
  await t.tap(finder.first);
  await Bed.settle(t);
}

/// Every page and sheet, by name, for pictures.
final Map<String, Future<void> Function(WidgetTester t)> forkLooks = {
  'radio': openRadio,
  'radio_playing': (t) async {
    showFakeStation();
    await openRadio(t);
  },
  'settings_lan': (t) => openSettingsTab(t, 'LAN Sync'),
  'settings_backup': (t) => openSettingsTab(t, 'Backup & Restore'),
  'settings_ai': (t) => openSettingsTab(t, 'AI Translation'),
};

/// Settings on [tab], as a pointer opens it (on a phone the tabs are a row that slides).
Future<void> openSettingsTab(WidgetTester t, String tab) async {
  if (OnScreens.current.size.width >= 640) return openSettings(t, tab);
  // (an old tab's name: its new tab, and the part in it, since 2026-12-11)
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

/// Puts the radio back to nothing playing (after a test that showed a station).
Future<void> stopRadio(WidgetTester t) async {
  unawaited(RadioPlayer.instance.stop());
  await Bed.settle(t, rounds: 2);
}
