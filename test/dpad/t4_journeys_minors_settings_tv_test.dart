import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/nav_sections.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/meta_addons.dart';
import 'package:vyse_tv/data/lan_sync/lan_bubble_sync.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/plugins/js_plugins.dart';
import 'package:vyse_tv/screens/profile/account_sheet.dart';
import 'package:vyse_tv/screens/profile/avatar_picker.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/widgets/common.dart' show Pressable;

import 'bed/fake_addons.dart';
import 'bed/phase6_pages.dart' show pressOn;
import 'bed/phase8_pages.dart';
import 'harness.dart';

/// `--dart-define=STAGE=before` names the pictures for the code before the fix.
const _stage = String.fromEnvironment('STAGE', defaultValue: 'after');
const _pics = 'minors/settings';

String _pic(String name) => '$_pics/${name}_$_stage';

/// The addon lists Lantern offers fail while this is on.
bool _listsDown = false;

/// The plugin list can't be read while this is on.
bool _pluginsDown = false;

const _plugins = 'https://plugins.test/tr/manifest.json';

final _pluginFile = jsonEncode({
  'name': 'Turkish plugins',
  'scrapers': [
    {
      'id': 'turk',
      'name': '!Turk',
      'filename': 'turk.js',
      'version': '1',
      'supportedTypes': ['movie', 'tv'],
      'enabled': true,
      'resources': ['catalog', 'stream'],
      'catalogs': [
        {'id': 'new', 'name': 'Yeni Filmler', 'type': 'movie'},
      ],
    },
  ],
});

Future<void> _focusButton(WidgetTester t, String label) async {
  Focus.of(t.element(find.text(label))).requestFocus();
  await Bed.settle(t, rounds: 2);
}

Finder _inProfile(String text) => find.descendant(of: find.byType(ProfilePage), matching: find.text(text));

void main() {
  late Directory dir;
  setUpAll(() async {
    await Bed.boot(
      as: TargetPlatform.android,
      route: (method, uri) {
        if (uri.host == 'plugins.test') {
          if (_pluginsDown) return const FakeReply(500, <int>[]);
          return switch (uri.path) {
            '/tr/manifest.json' => FakeReply(200, utf8.encode(_pluginFile), type: 'application/json'),
            '/tr/turk.js' => FakeReply(200, utf8.encode('// TURK\nmodule.exports = {};'), type: 'text/javascript'),
            _ => const FakeReply(404, <int>[]),
          };
        }
        if (_listsDown && uri.path.startsWith('/addon_catalog/')) return const FakeReply(500, <int>[]);
        return fakeAddons(method, uri);
      },
    );
    await TvDetectionService.getInstance(forceTv: true);
  });
  setUp(() {
    dir = Directory.systemTemp.createTempSync('minors_settings_');
    PluginRepos.debugDir = dir;
    PluginRepos.debugReset();
  });
  tearDown(() {
    PluginRepos.debugDir = null;
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });
  final tv = OnScreens([Screens.tv]);

  void lantern() {
    MetaAddons.debugReset();
    final l = Addons.withBuiltIns([Addon.fromManifest(lanternUrl, lanternManifest)]);
    AppSettings.addons.set(jsonEncode([for (final a in l) a.toJson()]));
    Addons.list.value = l;
    addTearDown(() {
      Addons.list.value = const [];
      AppSettings.addons.set('[]');
    });
  }

  testWidgets('Settings tabs: Right from a focused tab that is not the selected one goes into that tab', (t) async {
    await openProfile(t);
    await Bed.dpadMode(t);
    final tab = find.descendant(of: find.byType(ProfilePage), matching: find.widgetWithText(Pressable, 'Sources'));
    await Bed.focus(t, tab.first);
    expect(find.text('Profile and sign-in'), findsOneWidget, reason: 'Account is still the selected tab');
    await Bed.picture(t, _pic('tabs_1_on_sources'));
    await Bed.right(t);
    await Bed.settle(t, rounds: 3);
    await Bed.picture(t, _pic('tabs_2_after_right'));
    expect(Bed.focused(), contains('Addons'), reason: "Right lands in Sources' content, not Account's (on ${Bed.focused()})");
    expect(find.text('Profile and sign-in'), findsNothing);
    expect(Bed.focusInView(), isTrue);
  }, variant: tv);

  testWidgets('the sign-in form: Back with something typed asks first; Keep editing keeps it, Discard closes', (t) async {
    await openProfile(t);
    await Bed.dpadMode(t);
    showAccountSheet(t.element(find.byType(ProfilePage))).ignore();
    await Bed.settle(t, rounds: 3);
    await t.enterText(find.byType(TextField).first, 'someone@example.com');
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    // Back from a button: a focused field takes the first Back itself
    await _focusButton(t, 'Forgot password?');
    await Bed.picture(t, _pic('signin_1_typed'));
    await Bed.back(t);
    await Bed.picture(t, _pic('signin_2_after_back'));
    expect(find.text('Discard what you typed?'), findsOneWidget, reason: 'Back asks before the typing is thrown away');
    expect(Focus.of(t.element(find.text('Keep editing'))).hasPrimaryFocus, isTrue, reason: 'the safe answer has focus');
    await Bed.ok(t);
    expect(find.text('Discard what you typed?'), findsNothing);
    expect(find.text('someone@example.com'), findsOneWidget, reason: 'Keep editing keeps the form and what is in it');
    await _focusButton(t, 'Forgot password?');
    await Bed.back(t);
    await _focusButton(t, 'Discard');
    await Bed.ok(t);
    expect(find.text('Welcome back'), findsNothing, reason: 'Discard closes the form');

    showAccountSheet(t.element(find.byType(ProfilePage))).ignore();
    await Bed.settle(t, rounds: 3);
    await _focusButton(t, 'Forgot password?');
    await Bed.back(t);
    expect(find.text('Welcome back'), findsNothing, reason: 'an empty form closes on Back without asking');
    expect(find.text('Discard what you typed?'), findsNothing);
  }, variant: tv);

  testWidgets('Find addons: Set up shows a QR code on a TV', (t) async {
    lantern();
    await openSettings(t, 'Sources', part: 'Addons');
    final scroll = find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).first;
    await t.scrollUntilVisible(_inProfile('Find addons'), 200, scrollable: scroll);
    await Bed.realIo(t, until: () => _inProfile('Needs Setup').evaluate().isNotEmpty);
    await t.scrollUntilVisible(_inProfile('Needs Setup'), 200, scrollable: scroll);
    await Bed.settle(t, rounds: 2);
    await pressOn(t, find.ancestor(of: _inProfile('Set up'), matching: find.byType(Pressable)).first);
    await Bed.picture(t, _pic('addons_1_set_up'));
    expect(find.text('Open it on your phone'), findsOneWidget, reason: 'a TV has no browser: Set up is a QR code');
    expect(find.text('setup.test'), findsOneWidget);
    await Bed.back(t);
  }, variant: tv);

  testWidgets('Find addons: a list that fails to load offers Try again', (t) async {
    lantern();
    _listsDown = true;
    addTearDown(() => _listsDown = false);
    MetaAddons.debugReset();
    await openSettings(t, 'Sources', part: 'Addons');
    await t.scrollUntilVisible(_inProfile('Find addons'), 200, scrollable: find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).first);
    await Bed.settle(t, rounds: 3);
    await Bed.picture(t, _pic('addons_2_list_failed'));
    final again = find.ancestor(of: _inProfile('Try again'), matching: find.byType(Pressable));
    expect(again, findsOneWidget, reason: 'the error offers Try again');
    _listsDown = false;
    await pressOn(t, again);
    await Bed.realIo(t, until: () => _inProfile('Needs Setup').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    expect(_inProfile('Needs Setup'), findsOneWidget, reason: 'Try again loads the list');
  }, variant: tv);

  testWidgets('Catalogs to browse: first focus waits for the rows', (t) async {
    await t.runAsync(() => Addons.install(_plugins));
    addTearDown(() {
      Addons.list.value = const [];
      AppSettings.addons.set('[]');
    });
    PluginRepos.debugReset();
    dir.deleteSync(recursive: true);
    dir.createSync();
    await openSettings(t, 'Sources', part: 'Addons');
    final browse = find.ancestor(of: _inProfile('Catalogs to browse'), matching: find.byType(Pressable)).first;
    await t.scrollUntilVisible(browse, 200, scrollable: find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).first);
    await pressOn(t, browse);
    await Bed.realIo(t, until: () => find.text('Turk').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('catalogs_1_loaded'));
    expect(Bed.focused(), contains('Turk'), reason: 'first focus waited for the first row, not Done (on ${Bed.focused()})');
    await Bed.back(t);
  }, variant: tv);

  testWidgets('Catalogs to browse: a failed read offers Try again', (t) async {
    await t.runAsync(() => Addons.install(_plugins));
    addTearDown(() {
      Addons.list.value = const [];
      AppSettings.addons.set('[]');
    });
    await openSettings(t, 'Sources', part: 'Addons');
    final browse = find.ancestor(of: _inProfile('Catalogs to browse'), matching: find.byType(Pressable)).first;
    await t.scrollUntilVisible(browse, 200, scrollable: find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).first);

    PluginRepos.debugReset();
    dir.deleteSync(recursive: true);
    dir.createSync();
    _pluginsDown = true;
    addTearDown(() => _pluginsDown = false);
    await pressOn(t, browse);
    await Bed.realIo(t, until: () => find.textContaining("Couldn't read").evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('catalogs_2_failed'));
    final again = find.ancestor(of: find.text('Try again'), matching: find.byType(Pressable));
    expect(again, findsOneWidget, reason: 'the error offers Try again');
    _pluginsDown = false;
    await pressOn(t, again);
    await Bed.realIo(t, until: () => find.text('Turk').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('catalogs_3_try_again'));
    expect(find.text('Turk'), findsOneWidget, reason: 'Try again reads the plugins');
    await Bed.back(t);
  }, variant: tv);

  testWidgets('the 6-digit code dialog: first focus is on the address, and the keypad is three across', (t) async {
    await openSettings(t, 'LAN Sync');
    await pressOn(t, find.ancestor(of: _inProfile('6-Digit Code'), matching: find.byType(Pressable)).first);
    await Bed.picture(t, _pic('code_1_landing'));
    final field = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>();
    expect(field?.decoration?.labelText, contains('address'), reason: 'the address is filled in first (on ${Bed.focused()})');
    final five = find.ancestor(of: find.text('5'), matching: find.byType(Pressable));
    await Bed.focus(t, five);
    await Bed.up(t);
    expect(Bed.focused(), contains("'2'"), reason: 'Up from 5 is 2, in the same column');
    await Bed.down(t, times: 2);
    expect(Bed.focused(), contains("'8'"), reason: 'Down from 5 is 8');
    await Bed.down(t);
    expect(Bed.focused(), contains("'0'"), reason: 'Down from 8 is 0');
    await Bed.picture(t, _pic('code_2_keypad'));
    expect(find.bySemanticsLabel('Delete last digit'), findsOneWidget, reason: 'the ⌫ key has a label');
    await Bed.back(t);
  }, variant: tv);

  testWidgets('the last navbar section shown says why it stays on', (t) async {
    for (final s in NavLayout.all.skip(1)) {
      NavLayout.setOn(s, false);
    }
    addTearDown(NavLayout.reset);
    await openSettings(t, 'Appearance', part: 'Navigation');
    await Bed.picture(t, _pic('navbar_locked'));
    expect(find.text('At least one section stays on'), findsOneWidget, reason: 'the reason the switch does nothing is shown');
  }, variant: tv);

  testWidgets('the subtitle font dialog starts on the current font, and says when no font matches', (t) async {
    await openSettings(t, 'Subtitles');
    final font = find.descendant(of: find.byType(ProfilePage), matching: find.widgetWithText(Pressable, 'Go Noto (default)'));
    await pressOn(t, font.first);
    await Bed.picture(t, _pic('font_1_landing'));
    expect(Bed.focused(), contains('Go Noto'), reason: 'the dialog starts on the current font (on ${Bed.focused()})');
    await t.enterText(find.byType(TextField).last, 'zzzz');
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('font_2_no_match'));
    expect(find.text('No fonts match "zzzz"'), findsOneWidget);
    Navigator.of(t.element(find.text('Subtitle font'))).pop();
    await Bed.settle(t, rounds: 2);
  }, variant: tv);

  testWidgets('the avatar picker names the focused avatar', (t) async {
    await openProfile(t);
    await Bed.dpadMode(t);
    showAvatarPicker(t.element(find.byType(ProfilePage))).ignore();
    await Bed.settle(t, rounds: 6);
    await Bed.realIo(t, until: () => find.text('A Series of Unfortunate Events').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.focus(t, find.byTooltip('Lemony Snicket').first);
    await Bed.picture(t, _pic('avatar_name'));
    expect(find.descendant(of: find.byType(Dialog), matching: find.text('Lemony Snicket')), findsOneWidget, reason: 'the focused avatar says who it is');
    Navigator.of(t.element(find.text('Choose avatar'))).pop();
    await Bed.settle(t, rounds: 2);
  }, variant: tv);

  testWidgets('Phone QR gives the phone steps in the order they are done', (t) async {
    await openSettings(t, 'LAN Sync');
    await pressOn(t, find.ancestor(of: _inProfile('Phone QR'), matching: find.byType(Pressable)).first);
    await Bed.realIo(t, until: () => find.textContaining('phone camera').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('phone_qr'));
    expect(find.text('Scan with your phone camera'), findsOneWidget);
    expect(find.textContaining('Scan it, then in Bijou on that phone copy the bubble invite, paste it'), findsOneWidget, reason: 'scan first, then copy and paste');
    await Bed.back(t);
    await Bed.realIo(t, until: () => find.text('Scan with your phone camera').evaluate().isEmpty);
    // (opening the session turned LAN sync on, whose timers outlive the page)
    await t.runAsync(() => LanBubbleSync.instance.setEnabled(false));
    await Bed.settle(t, rounds: 4);
  }, variant: tv);
}
