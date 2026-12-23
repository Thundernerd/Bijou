import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/account/account_server.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/phone_edit/phone_session.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/screens/profile/settings/settings_kit.dart';
import 'package:vyse_tv/screens/profiles/profiles_page.dart';
import 'package:vyse_tv/screens/shell/shell.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'bed/phase6_pages.dart' show pressOn;
import 'bed/phase8_pages.dart' show openProfile, openSettings, settingsTabs;
import 'harness.dart';

String _tip() => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Pressable>()?.tooltip ?? '';

/// Real time for what really waits (files, saved settings), a frame after each turn.
Future<void> _until(WidgetTester t, bool Function() done, {int turns = 40}) async {
  for (var i = 0; i < turns && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await Bed.settle(t, rounds: 1);
  }
}

Finder _inPage(Finder f) => find.descendant(of: find.byType(ProfilePage), matching: f);

final _switch = _inPage(find.widgetWithText(SettingsSmallButton, 'Switch profile'));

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

/// Settings on [tab] alone (no part opened), scrolled back to the top: picking a tab with the
/// remote scrolls the header out of view, as it always has.
Future<void> _openTab(WidgetTester t, String tab) async {
  await openProfile(t);
  final control = _inPage(find.widgetWithText(Pressable, tab));
  if (OnScreens.current.size.width < 640) {
    final row = _inPage(find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right));
    await t.scrollUntilVisible(find.descendant(of: row.first, matching: find.text(tab)), 120, scrollable: row.first);
    await t.pump(const Duration(milliseconds: 300));
  }
  await pressOn(t, control.first);
  await _top(t);
}

Future<void> _top(WidgetTester t) async {
  t.state<ScrollableState>(_inPage(find.byType(Scrollable)).first).position.jumpTo(0);
  await Bed.settle(t, rounds: 1);
}

bool _onScreen(Rect r) {
  final screen = Offset.zero & OnScreens.current.size;
  return screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(1, 1));
}

/// "you" (Ayman, in use) and Sam, made the way the picker makes them: files and all.
Future<void> _two(WidgetTester t) async {
  await t.runAsync(() => Profiles.add('Sam', color: 2, copySettings: false, youName: 'Ayman'));
  expect(Profiles.list.value.map((p) => p.name), ['Ayman', 'Sam']);
}

Future<void> _useTv(WidgetTester t, bool tv) async {
  TvDetectionService.debugReset();
  await t.runAsync(() => TvDetectionService.getInstance(forceTv: tv));
  addTearDown(TvDetectionService.debugReset);
}

/// The way the header is reached today: Up from the top tab to the avatar, then Right along the
/// header's buttons.
Future<void> _ringToSwitch(WidgetTester t) async {
  for (var i = 0; i < 8 && !Bed.focused().contains('Change avatar'); i++) {
    await Bed.up(t);
  }
  expect(Bed.focused(), contains('Change avatar'), reason: 'Up from the tabs reaches the header');
  await Bed.right(t);
  expect(Bed.focused(), contains('Switch profile'), reason: 'Right from the avatar: the first header button');
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
  });
  final both = OnScreens(Screens.android);
  final tv = OnScreens([Screens.tv]);
  final phone = OnScreens([Screens.phone]);
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyse_switch_profile');
    Profiles.debugDir = dir;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    AppSettings.displayName.set('Ayman');
  });
  tearDown(() async {
    Profiles.debugDir = null;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    AppSettings.displayName.set('Guest');
    await dir.delete(recursive: true);
  });

  testWidgets('with two profiles, every tab of Settings shows Switch profile first in the header, in view', (t) async {
    await _useTv(t, OnScreens.current == Screens.tv);
    await _two(t);
    await openProfile(t);
    expect(_switch, findsOneWidget, reason: 'as Settings opens');
    expect(_onScreen(t.getRect(_switch)), isTrue, reason: 'in view as Settings opens: ${t.getRect(_switch)}');
    for (final tab in settingsTabs) {
      await _openTab(t, tab);
      expect(_switch, findsOneWidget, reason: '$tab: without opening a part');
      final r = t.getRect(_switch);
      expect(_onScreen(r), isTrue, reason: '$tab: on screen: $r');
      final button = t.widget<SettingsSmallButton>(_switch);
      expect(button.icon, Icons.switch_account_rounded);
      expect(button.primary, isFalse, reason: 'Sign in stays the one filled button');
      final header = _headerButtons(t);
      expect(header.first.$1, 'Switch profile', reason: '$tab: first of ${header.map((b) => b.$1)}');
      for (final (label, rect) in header.skip(1)) {
        expect(r.left < rect.left || r.bottom <= rect.top, isTrue, reason: '$tab: before $label');
      }
    }
    await Bed.picture(t, 'settings_switch_profile/1_header');
  }, variant: both);

  testWidgets('with no profile or one, there is nobody to switch to: no button, and the Profiles row is as it was', (t) async {
    await _useTv(t, OnScreens.current == Screens.tv);
    await openSettings(t, 'Account');
    final before = _headerButtons(t).map((b) => b.$1).toList();
    expect(_switch, findsNothing, reason: 'no profiles');
    expect(before, isNot(contains('Switch profile')));

    Profiles.list.value = const [Profile(id: 'a', name: 'Ayman')];
    Profiles.active.value = 'a';
    await Bed.settle(t, rounds: 2);
    expect(_switch, findsNothing, reason: 'one profile');
    expect(_headerButtons(t).map((b) => b.$1).toList(), before, reason: 'the other buttons are as they were');

    Profiles.list.value = const [];
    Profiles.active.value = null;
    await Bed.settle(t, rounds: 2);
    // (openSettings opens Account's one part, Profile and sign-in, as the other journeys do)
    final row = _inPage(find.widgetWithText(SettingsSmallButton, 'Add a profile'));
    expect(row, findsOneWidget, reason: "the Profiles row's own button");
    await pressOn(t, row);
    expect(find.byType(WhoIsWatchingPage), findsOneWidget, reason: 'and it still opens the picker');
  }, variant: both);

  testWidgets('the button comes and goes with the profiles while Settings is open', (t) async {
    await _useTv(t, OnScreens.current == Screens.tv);
    await openSettings(t, 'Playback');
    expect(_switch, findsNothing);
    Profiles.list.value = const [Profile(id: 'a', name: 'Ayman'), Profile(id: 'b', name: 'Sam', color: 2)];
    Profiles.active.value = 'a';
    await Bed.settle(t, rounds: 2);
    expect(_switch, findsOneWidget, reason: 'a second profile: someone to switch to');
    Profiles.list.value = const [];
    await Bed.settle(t, rounds: 2);
    expect(_switch, findsNothing, reason: 'and gone again');
  }, variant: both);

  testWidgets("on a phone, a tap on Switch profile opens Who's watching?", (t) async {
    await _useTv(t, false);
    await _two(t);
    await openSettings(t, 'Appearance');
    await t.ensureVisible(_switch);
    await t.pump();
    await t.tap(_switch);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(WhoIsWatchingPage), findsOneWidget);
    await Bed.picture(t, 'settings_switch_profile/2_picker_from_tap');
  }, variant: phone);

  testWidgets('on a TV: the remote reaches Switch profile, OK opens the picker on Ayman, and Back comes home to the button', (t) async {
    await _useTv(t, true);
    await _two(t);
    await openSettings(t, 'Account');
    await Bed.dpadMode(t);
    await Bed.focus(t, _inPage(find.widgetWithText(Pressable, 'Account')).first);
    await _ringToSwitch(t);
    expect(Bed.focusInView(), isTrue);

    // along the header: Right leaves it for the next button, Left comes back
    await Bed.right(t);
    final next = Bed.focused();
    expect(next, isNot(contains('Switch profile')), reason: 'Right goes on to the next header button');
    expect(_headerButtons(t).map((b) => b.$1).skip(1).any(next.contains), isTrue, reason: 'one of the header buttons: $next');
    await Bed.left(t);
    expect(Bed.focused(), contains('Switch profile'), reason: 'and Left comes back');
    await Bed.picture(t, 'settings_switch_profile/3_focused');

    await Bed.ok(t);
    expect(find.byType(WhoIsWatchingPage), findsOneWidget);
    expect(_tip(), 'Ayman', reason: 'the ring starts on the profile in use');
    await Bed.picture(t, 'settings_switch_profile/4_picker');

    await Bed.back(t);
    expect(find.byType(WhoIsWatchingPage), findsNothing);
    expect(find.byType(ProfilePage), findsOneWidget, reason: 'back in Settings');
    expect(Bed.focused(), contains('Switch profile'), reason: 'Back lands on the button that opened it');

    await Bed.ok(t);
    expect(_tip(), 'Ayman');
    await Bed.ok(t);
    await _until(t, () => find.byType(WhoIsWatchingPage).evaluate().isEmpty, turns: 80);
    expect(find.byType(ProfilePage), findsOneWidget, reason: 'OK on the profile in use is Back too');
    expect(Profiles.active.value, Profiles.list.value.first.id, reason: 'no switch');
    expect(Bed.focused(), contains('Switch profile'));
  }, variant: tv);

  testWidgets('on a TV at 130%, where the buttons sit under the avatar: the remote reaches Switch profile, walks the buttons, and Back comes home to it', (t) async {
    await _useTv(t, true);
    final address = AccountServer.address.value;
    AccountServer.address.value = 'https://account.test';
    PhoneSession.testFactory = () => throw UnimplementedError('not opened here');
    addTearDown(() {
      AccountServer.address.value = address;
      PhoneSession.testFactory = null;
      AppSettings.uiScale.set(100);
    });
    AppSettings.uiScale.set(130);
    await _two(t);
    await _openTab(t, 'Account');
    final s = _shape(t);
    expect(s.under, isTrue, reason: 'the stacked header, buttons under the avatar row: $s');
    final labels = _headerButtons(t).map((b) => b.$1).toList();
    expect(labels, ['Switch profile', 'Edit on your phone', 'Create account', 'Sign in']);

    // Up from the top tab: the buttons sit right above it, so the first is Switch profile
    await Bed.dpadMode(t);
    await Bed.focus(t, _inPage(find.widgetWithText(Pressable, 'Account')).first);
    for (var i = 0; i < 8 && !Bed.focused().contains('Switch profile') && !Bed.focused().contains('Change avatar'); i++) {
      await Bed.up(t);
    }
    expect(Bed.focused(), contains('Switch profile'), reason: 'Up from the tabs reaches the buttons under the avatar first');
    expect(Bed.focusInView(), isTrue);
    // Up again is the avatar, and Down from the avatar comes back to the buttons
    await Bed.up(t);
    expect(Bed.focused(), contains('Change avatar'), reason: 'the avatar row is above the buttons');
    await Bed.down(t);
    expect(Bed.focused(), contains('Switch profile'), reason: 'Down from the avatar: the first button');

    // along the row of buttons, Right to the last and Left back to the first
    for (final label in labels.skip(1)) {
      await Bed.right(t);
      expect(Bed.focused(), contains(label), reason: 'Right along the buttons');
      expect(Bed.focusInView(), isTrue, reason: label);
    }
    for (final label in labels.reversed.skip(1)) {
      await Bed.left(t);
      expect(Bed.focused(), contains(label), reason: 'Left back along the buttons');
    }
    await Bed.picture(t, 'settings_switch_profile/6_stacked_focused_130');

    await Bed.ok(t);
    expect(find.byType(WhoIsWatchingPage), findsOneWidget);
    expect(_tip(), 'Ayman', reason: 'the ring starts on the profile in use');
    await Bed.back(t);
    expect(find.byType(WhoIsWatchingPage), findsNothing);
    expect(find.byType(ProfilePage), findsOneWidget, reason: 'back in Settings');
    expect(Bed.focused(), contains('Switch profile'), reason: 'Back lands on the button that opened it');
    expect(Bed.focusInView(), isTrue);
  }, variant: tv);

  testWidgets('on a TV: Sam from the header switches to Sam and goes Home, as the Profiles row does', (t) async {
    await _useTv(t, true);
    await _two(t);
    final sam = Profiles.list.value.last.id;
    await openSettings(t, 'Sources');
    await Bed.dpadMode(t);
    await Bed.focus(t, _switch);
    await Bed.ok(t);
    for (var i = 0; i < 4 && _tip() != 'Sam'; i++) {
      await Bed.right(t);
    }
    expect(_tip(), 'Sam');
    await Bed.ok(t);
    await t.pump(const Duration(milliseconds: 120));
    if (find.byType(WhoIsWatchingPage).evaluate().isNotEmpty) {
      expect(find.text('Switching to Sam'), findsOneWidget, reason: 'a moment with its name');
    }
    await _until(t, () => find.byType(WhoIsWatchingPage).evaluate().isEmpty, turns: 80);
    expect(Profiles.active.value, sam, reason: 'Sam is in place');
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(ProfilePage), findsNothing, reason: 'and the app goes on, on Home');
  }, variant: tv);

  testWidgets('the busiest TV header lays out with room for the name, at every Interface size from 100% to 150%', (t) async {
    await _useTv(t, true);
    final address = AccountServer.address.value;
    AccountServer.address.value = 'https://account.test';
    PhoneSession.testFactory = () => throw UnimplementedError('not opened here');
    addTearDown(() {
      AccountServer.address.value = address;
      PhoneSession.testFactory = null;
      AppSettings.uiScale.set(100);
    });

    Future<void> check(String what, List<String> want, {bool oneLine = false, bool? under}) async {
      await _top(t);
      final header = _headerButtons(t);
      expect(header.map((b) => b.$1).toList(), want, reason: what);
      final name = t.getRect(_inPage(find.text('Ayman')).first);
      final size = t.widget<Text>(_inPage(find.text('Ayman')).first).style!.fontSize!;
      expect(name.height < 2 * size * AppSettings.uiScale.value / 100, isTrue, reason: '$what: the name is on one line: $name');
      final screen = Offset.zero & OnScreens.current.size;
      for (final (label, r) in header) {
        expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight - const Offset(1, 1)), isTrue, reason: '$what: $label on screen: $r');
        expect(r.overlaps(name), isFalse, reason: '$what: $label clear of the name');
      }
      // never a column of buttons beside the name: two lines at most, no taller than the avatar, or else under it
      final s = _shape(t);
      expect(s.under || (s.lines <= 2 && s.tall <= s.avatar), isTrue, reason: '$what: beside the name in two lines at most, or under it: $s');
      if (under != null) expect(s.under, under, reason: '$what: $s');
      if (oneLine) {
        expect(header.map((b) => b.$2.top).toSet().length, 1, reason: "$what: today's buttons stay on one line");
      }
    }

    // As on mine, today's three buttons stay on one line beside the name at 100% and 115%. At 130% and
    // 150% that left the name a sliver, so they go under the avatar.
    for (final scale in [100, 115, 130, 150]) {
      AppSettings.uiScale.set(scale);
      Profiles.list.value = const [];
      final none = await Bed.overflows(() async {
        await _openTab(t, 'Account');
        await check('$scale%, no profiles', ['Edit on your phone', 'Create account', 'Sign in'], oneLine: scale <= 115, under: scale >= 130);
      });
      expect(none, isEmpty, reason: '$scale%, no profiles');

      Profiles.list.value = const [Profile(id: 'a', name: 'Ayman'), Profile(id: 'b', name: 'Sam', color: 2)];
      Profiles.active.value = 'a';
      final busy = await Bed.overflows(() async {
        await Bed.settle(t, rounds: 2);
        await check('$scale%, two profiles', ['Switch profile', 'Edit on your phone', 'Create account', 'Sign in'], under: scale > 100);
      });
      expect(busy, isEmpty, reason: '$scale%, two profiles');
      await Bed.picture(t, 'settings_switch_profile/5_busiest_$scale');
    }
  }, variant: tv);

  testWidgets('the button goes while the picker is up: Back lands on a real stop, not nowhere', (t) async {
    await _useTv(t, true);
    Profiles.list.value = const [Profile(id: 'a', name: 'Ayman'), Profile(id: 'b', name: 'Sam', color: 2)];
    Profiles.active.value = 'a';
    await openSettings(t, 'Account');
    await Bed.dpadMode(t);
    await Bed.focus(t, _switch);
    await Bed.ok(t);
    expect(find.byType(WhoIsWatchingPage), findsOneWidget);
    Profiles.list.value = const [];
    await Bed.settle(t, rounds: 1);
    await Bed.back(t);
    await Bed.settle(t, rounds: 2);
    expect(find.byType(WhoIsWatchingPage), findsNothing);
    expect(_switch, findsNothing);
    expect(Bed.focused(), isNot('nothing'), reason: 'the ring is somewhere');
    expect(Bed.focusInView(), isTrue);
    final was = Bed.focused();
    expect(was, contains('Account'), reason: 'the page start: the tab Settings is on');
    await Bed.down(t);
    expect(Bed.focused(), isNot('nothing'));
    expect(Bed.focused(), isNot(was), reason: 'and the remote goes on from there');
    expect(Bed.focusInView(), isTrue);
  }, variant: tv);
}
