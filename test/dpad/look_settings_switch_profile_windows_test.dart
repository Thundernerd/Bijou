import 'dart:io';
import 'dart:math' as math;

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

/// Where the header's buttons sit: beside the name in [lines] lines, [tall] from the first's top to
/// the last's bottom, or [under] the avatar row as on a phone.
({bool under, int lines, double tall, double avatar}) _shape(WidgetTester t) {
  final avatar = t.getRect(_inPage(find.byWidgetPredicate((w) => w is Pressable && w.tooltip == 'Change avatar')).first);
  final rects = [for (final (_, r) in _headerButtons(t)) r];
  final top = rects.map((r) => r.top).reduce(math.min);
  return (
    under: top >= avatar.bottom,
    lines: rects.map((r) => r.top.round()).toSet().length,
    tall: rects.map((r) => r.bottom).reduce(math.max) - top,
    avatar: avatar.height,
  );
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
          final s = _shape(t);
          expect(s.under || (s.lines <= 2 && s.tall <= s.avatar), isTrue, reason: '$tab: beside the name in two lines at most, or under it: $s');
        }
      });
      expect(overflows, isEmpty);
      await Bed.picture(t, 'settings_switch_profile/look_$style');

      await t.tap(_switch);
      await Bed.settle(t, rounds: 4);
      expect(find.byType(WhoIsWatchingPage), findsOneWidget, reason: 'a click opens the picker');
    }, variant: OnScreens([Screens.desktop, Screens.laptop, const Screen('narrow', Size(900, 700)), const Screen('narrow', Size(680, 700))]));

    // A window can be made as narrow as 400; from 640 up the avatar row has its buttons beside it.
    // With nobody to switch to, the header there is the one Row it always was.
    for (final server in [false, true]) {
      testWidgets('with no profiles, a narrow window ($style, ${server ? 'signed out with a server' : 'no server'}) keeps the header one Row', (t) async {
        AppSettings.themeStyle.set(style);
        addTearDown(() => AppSettings.themeStyle.set('glow'));
        final address = AccountServer.address.value;
        AccountServer.address.value = server ? 'https://account.test' : '';
        addTearDown(() => AccountServer.address.value = address);

        final overflows = await Bed.overflows(() async {
          await _openTab(t, 'Account');
          expect(_switch, findsNothing);
          final header = _headerButtons(t);
          expect(header.map((b) => b.$1).toList(), server ? ['Create account', 'Sign in'] : ['Connect a server']);
          final s = _shape(t);
          expect(s.under, isFalse, reason: 'beside the avatar and the name: $s');
          expect(s.lines, 1, reason: 'on one line: $s');
          final name = t.getRect(_inPage(find.text('Ayman')).first);
          final size = t.widget<Text>(_inPage(find.text('Ayman')).first).style!.fontSize!;
          expect(name.height < 2 * size, isTrue, reason: 'the name is on one line: $name');
          for (final (label, r) in header) {
            expect(r.left >= name.right, isTrue, reason: '$label right of the name');
          }
        });
        expect(overflows, isEmpty);
        await Bed.picture(t, 'settings_switch_profile/look_none_${style}_${server ? 'server' : 'plain'}');
      }, variant: OnScreens([const Screen('narrow', Size(680, 700)), const Screen('narrow', Size(720, 700))]));
    }
  }
}
