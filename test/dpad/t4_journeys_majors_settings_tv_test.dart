import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/addon_stream_prefs.dart';
import 'package:vyse_tv/data/subtitles/subtitle_style.dart';
import 'package:vyse_tv/screens/profile/avatar_picker.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/screens/profile/settings/catalogue_rows.dart';
import 'package:vyse_tv/screens/profile/settings/settings_kit.dart';
import 'package:vyse_tv/widgets/common.dart' show Pressable;

import 'bed/phase8_pages.dart';
import 'harness.dart';

const _pics = 'majors/settings';

/// TMDB's trending lists fail while this is on (the avatar picker's "Couldn't load shows").
bool _trendingDown = false;

List<String> _order() => [for (final s in AutoplayOrder.steps) s.label];

void main() {
  setUpAll(() async {
    await Bed.boot(
      as: TargetPlatform.android,
      route: (method, uri) => _trendingDown && uri.host == 'api.themoviedb.org' && uri.path.contains('/trending/') ? const FakeReply(500, <int>[]) : null,
    );
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('autoplay order: Try it sooner moves the step up, focus goes with it, and a second OK moves it further, not back', (t) async {
    AutoplayOrder.save(const [AutoplayStep(quality: '4K'), AutoplayStep(quality: '1080p'), AutoplayStep(quality: '720p')]);
    addTearDown(() => AutoplayOrder.save(const []));
    await openSettings(t, 'Playback', part: 'Autoplay order');
    await Bed.dpadMode(t);
    await Bed.focus(t, find.byTooltip('Try it sooner').last);
    await Bed.picture(t, '$_pics/autoplay_1_on_third_step');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 2);
    expect(_order(), ['4K', '720p', '1080p'], reason: 'the third step moved up one');
    await Bed.picture(t, '$_pics/autoplay_2_after_one_ok');
    final node = FocusManager.instance.primaryFocus!;
    final moved = t.getRect(find.text('720p').first);
    expect(node.rect.center.dy, closeTo(moved.center.dy, 30), reason: 'focus is on the row that moved (now second), on ${Bed.focused()}');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 2);
    expect(_order(), ['720p', '4K', '1080p'], reason: 'a second OK moves it further up, not back down');
    expect(Bed.focused(), isNot('nothing'), reason: 'at the top its Try it sooner is inert but keeps focus');
  }, variant: tv);

  testWidgets('a stepper at its limit: OK on − at the minimum keeps focus on −', (t) async {
    final was = AppSettings.subtitleSize.value;
    addTearDown(() => AppSettings.subtitleSize.value = was);
    AppSettings.subtitleSize.value = captionSizeMin + captionSizeStep;
    await openSettings(t, 'Subtitles');
    final row = find.ancestor(of: find.text('Text size'), matching: find.byType(SettingsRow)).first;
    final minus = find.ancestor(of: find.descendant(of: row, matching: find.byIcon(Icons.remove_rounded)), matching: find.byType(Pressable)).first;
    await Bed.dpadMode(t);
    await Bed.focus(t, minus);
    final node = Bed.nodeOf(t, minus);
    await Bed.ok(t);
    expect(AppSettings.subtitleSize.value, captionSizeMin);
    await Bed.picture(t, '$_pics/stepper_at_minimum');
    expect(node.hasPrimaryFocus, isTrue, reason: 'focus stays on − at the minimum (it is on ${Bed.focused()})');
    await Bed.ok(t);
    expect(AppSettings.subtitleSize.value, captionSizeMin, reason: 'and − does nothing more');
    expect(node.hasPrimaryFocus, isTrue);
    expect(find.descendant(of: find.byType(CatalogueStepper), matching: find.text('${captionSizeMin}px')), findsWidgets);
  }, variant: tv);

  // (first: the picker keeps its Netflix sets in a static future, which a test after one
  // that started it would wait on for ever)
  testWidgets('the avatar picker: a letter jumps the Netflix sets to that letter, and Top or Back comes back to the top', (t) async {
    await openProfile(t);
    await Bed.dpadMode(t);
    showAvatarPicker(t.element(find.byType(ProfilePage))).ignore();
    await Bed.settle(t, rounds: 6);
    await Bed.realIo(t, until: () => find.text('A Series of Unfortunate Events').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, '$_pics/avatar_netflix');
    final top = find.byKey(const ValueKey('avatar jump top'));
    expect(top, findsOneWidget, reason: 'a letter jump beside the sets');
    await Bed.focus(t, top);
    for (var i = 0; i < 30 && !Bed.focused().contains("'W'"); i++) {
      await Bed.down(t);
    }
    expect(Bed.focused(), contains("'W'"), reason: 'Down walks the letters to W');
    expect(Bed.focusInView(), isTrue);
    await Bed.picture(t, '$_pics/avatar_jump_on_w');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text('Wednesday S1'), findsOneWidget, reason: 'W shows the first set that starts with W');
    expect(Bed.focusInView(), isTrue);
    final title = t.getRect(find.text('Wednesday S1'));
    final at = FocusManager.instance.primaryFocus!.rect;
    expect(at.top, greaterThan(title.bottom - 2), reason: 'focus is on an avatar of that set, on ${Bed.focused()}');
    expect(at.top, lessThan(title.bottom + 40));
    await Bed.picture(t, '$_pics/avatar_after_jump_w');
    for (var i = 0; i < 4; i++) {
      await Bed.left(t);
    }
    expect(Bed.focused(), contains("'W'"), reason: 'Left from the set comes back to its letter');
    await Bed.back(t);
    expect(Bed.focused(), contains("'Top'"), reason: 'Back from down the list goes back to the top, on Top');
    expect(find.text('A Series of Unfortunate Events'), findsOneWidget, reason: 'with the first set showing');
    expect(Bed.focusInView(), isTrue);
    await Bed.picture(t, '$_pics/avatar_back_to_top');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(t.getRect(find.text('A Series of Unfortunate Events')).bottom, lessThan(FocusManager.instance.primaryFocus!.rect.top + 2), reason: 'Top lands on the first set, on ${Bed.focused()}');
    await Bed.back(t);
    expect(find.text('Choose avatar'), findsNothing, reason: 'Back at the top closes the picker');
  }, variant: tv);

  testWidgets('the avatar picker: when TMDB fails, Try again is there to focus and loads the shows', (t) async {
    _trendingDown = true;
    addTearDown(() => _trendingDown = false);
    await openProfile(t);
    await Bed.dpadMode(t);
    showAvatarPicker(t.element(find.byType(ProfilePage))).ignore();
    await Bed.settle(t, rounds: 5);
    await Bed.focus(t, find.ancestor(of: find.text('TMDB'), matching: find.byType(Pressable)).first);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text("Couldn't load shows"), findsOneWidget);
    await Bed.picture(t, '$_pics/avatar_load_error');
    final again = find.ancestor(of: find.text('Try again'), matching: find.byType(Pressable));
    expect(again, findsOneWidget, reason: 'the error offers Try again');
    _trendingDown = false;
    await Bed.focus(t, again);
    expect(Bed.focused(), contains('Try again'));
    expect(Bed.focusInView(), isTrue, reason: 'the error scrolls to show Try again');
    await Bed.picture(t, '$_pics/avatar_on_try_again');
    await Bed.ok(t);
    await Bed.realIo(t, until: () => find.text("Couldn't load shows").evaluate().isEmpty);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, '$_pics/avatar_after_try_again');
    expect(find.text("Couldn't load shows"), findsNothing, reason: 'Try again loads the shows');
    await Bed.back(t);
    await Bed.back(t);
  }, variant: tv);

  testWidgets('backup and LAN sync on a TV offer no clipboard or typed-path buttons, and lead with the QR codes', (t) async {
    Finder button(String label) => find.descendant(of: find.byType(ProfilePage), matching: find.text(label));
    await openSettings(t, 'Backup & Restore');
    for (final gone in ['Save As...', 'Copy JSON', 'Paste JSON', 'Open File']) {
      expect(button(gone), findsNothing, reason: '$gone has no use on a TV');
    }
    expect(button('Browser QR'), findsOneWidget, reason: 'a backup goes out by Browser QR');
    expect(button('Save Backup'), findsOneWidget, reason: 'or is saved on the TV');
    expect(t.getRect(button('Browser QR')).left, lessThan(t.getRect(button('Save Backup')).left), reason: 'Browser QR comes first');
    await Bed.picture(t, '$_pics/backup_top');
    final scroll = find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).last;
    await t.scrollUntilVisible(find.text('Import & Restore'), 200, scrollable: scroll);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, '$_pics/backup_restore');
    expect(button('Receive QR'), findsOneWidget, reason: 'a backup comes in by Receive QR');
    await Bed.back(t);
    await Bed.settle(t, rounds: 2);
    expect(find.textContaining('the clipboard'), findsNothing, reason: 'nor does the part’s row offer the clipboard');
    expect(find.textContaining('by QR code, or saved on this TV'), findsOneWidget);
    await openSettings(t, 'LAN Sync');
    expect(button('Phone QR'), findsOneWidget, reason: 'a bubble is joined by Phone QR');
    expect(button('6-Digit Code'), findsOneWidget, reason: 'or a 6-digit code');
    expect(button('Paste a link'), findsNothing);
    expect(find.textContaining('bijou://bubble'), findsNothing);
    await Bed.picture(t, '$_pics/lan_sync_top');
    await t.scrollUntilVisible(find.text('What this device syncs'), 200, scrollable: find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)).last);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, '$_pics/lan_sync_join');
    await openSettings(t, 'Appearance', part: 'Navigation');
    await Bed.picture(t, '$_pics/navbar_badges');
  }, variant: tv);
}
