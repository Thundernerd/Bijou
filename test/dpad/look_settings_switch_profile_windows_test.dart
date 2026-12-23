import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/account/account_server.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/screens/profile/settings/settings_kit.dart';
import 'package:vyse_tv/screens/profiles/profiles_page.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'bed/phase6_pages.dart' show pressOn;
import 'bed/phase8_pages.dart' show openProfile, settingsTabs;
import 'harness.dart';

Finder _inPage(Finder f) => find.descendant(of: find.byType(ProfilePage), matching: f);

final _switch = _inPage(find.widgetWithText(SettingsSmallButton, 'Switch profile'));

/// Settings on [tab] alone (no part opened), scrolled back to the top: picking a tab with the
/// remote scrolls the header out of view, as it always has.
Future<void> _openTab(WidgetTester t, String tab) async {
  await openProfile(t);
  await pressOn(t, _inPage(find.widgetWithText(Pressable, tab)).first);
  t.state<ScrollableState>(_inPage(find.byType(Scrollable)).first).position.jumpTo(0);
  await Bed.settle(t, rounds: 1);
}

/// The header's buttons, by the keys the header gives them, in reading order.
List<(String, Rect)> _headerButtons(WidgetTester t) {
  final found = [
    for (final k in const ['switch profile', 'edit on phone', 'connect server', 'create account', 'sign in', 'sign out'])
      for (final e in _inPage(find.byKey(ValueKey(k))).evaluate()) ((e.widget as SettingsSmallButton).label, t.getRect(find.byWidget(e.widget))),
  ];
  return found..sort((a, b) => (a.$2.top - b.$2.top).abs() > 4 ? a.$2.top.compareTo(b.$2.top) : a.$2.left.compareTo(b.$2.left));
}

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows));
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyse_switch_profile');
    Profiles.debugDir = dir;
    AppSettings.displayName.set('Ayman');
  });
  tearDown(() async {
    Profiles.debugDir = null;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    AppSettings.displayName.set('Guest');
    await dir.delete(recursive: true);
  });

  for (final style in ['glow', 'solid']) {
    testWidgets('Switch profile on a computer ($style): first in the header on every tab, the name keeps its line, and a click opens the picker', (t) async {
      AppSettings.themeStyle.set(style);
      addTearDown(() => AppSettings.themeStyle.set('glow'));
      final address = AccountServer.address.value;
      AccountServer.address.value = 'https://account.test';
      addTearDown(() => AccountServer.address.value = address);
      await t.runAsync(() => Profiles.add('Sam', color: 2, copySettings: false, youName: 'Ayman'));

      final overflows = await Bed.overflows(() async {
        for (final tab in settingsTabs) {
          await _openTab(t, tab);
          expect(_switch, findsOneWidget, reason: tab);
          final header = _headerButtons(t);
          expect(header.map((b) => b.$1).toList(), ['Switch profile', 'Create account', 'Sign in'], reason: tab);
          final name = t.getRect(_inPage(find.text('Ayman')).first);
          final size = t.widget<Text>(_inPage(find.text('Ayman')).first).style!.fontSize!;
          expect(name.height < 2 * size, isTrue, reason: '$tab: the name is on one line: $name');
          final screen = Offset.zero & OnScreens.current.size;
          for (final (label, r) in header) {
            expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(1, 1)), isTrue, reason: '$tab: $label on screen: $r');
            expect(r.overlaps(name), isFalse, reason: '$tab: $label clear of the name');
          }
        }
      });
      expect(overflows, isEmpty);
      await Bed.picture(t, 'settings_switch_profile/look_$style');

      await t.tap(_switch);
      await Bed.settle(t, rounds: 4);
      expect(find.byType(WhoIsWatchingPage), findsOneWidget, reason: 'a click opens the picker');
    }, variant: OnScreens([Screens.desktop, Screens.laptop, const Screen('narrow', Size(900, 700))]));
  }
}
