import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/phone_edit/phone_session.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/plugins/plugin_runtime.dart' show PluginLog;
import 'package:vyse_tv/screens/profile/settings/addon_catalogs.dart' show showPluginLog;
import 'package:vyse_tv/widgets/common.dart' show Pressable;

import 'bed/fake_addons.dart';
import 'bed/phase8_pages.dart' show openSettings;
import 'harness.dart';

/// Settings > Sources on a TV: the addon list, Install and Save, the plugin log.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
    PhoneSession.testFactory = () => PhoneSession(server: 'https://relay.test');
  });
  tearDownAll(() => PhoneSession.testFactory = null);
  final tv = OnScreens([Screens.tv]);
  const pictures = 'majors/sources';

  late FakeRoute route;
  setUp(() {
    route = Bed.http.route;
    final lantern = Addon.fromManifest(lanternUrl, lanternManifest);
    final kite = Addon.fromManifest(kiteUrl, kiteManifest);
    AppSettings.addons.set(json.encode([lantern.toJson(), kite.toJson()]));
    Addons.list.value = Addons.withBuiltIns([lantern, kite]);
  });
  tearDown(() {
    Bed.http.route = route;
    Bed.http.delay = null;
    Addons.list.value = const [];
    AppSettings.addons.set('[]');
    AppSettings.debridProvider.set('');
    PluginLog.lines.value = const [];
  });

  List<String> order() => [for (final a in Addons.list.value) a.name];

  Finder row(String name) => find.ancestor(of: find.text(name), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_AddonRow')).first;

  /// An addon's own action button on a TV, by its key (an icon, named by its label to TalkBack).
  Finder control(String addon, String label) => find.descendant(of: row(addon), matching: find.byKey(ValueKey('addon-action:$label'))).first;

  /// The line beside an addon's icons that names the focused one.
  Finder caption(String addon) => find.descendant(of: row(addon), matching: find.byKey(const ValueKey('addon-action-caption')));
  String captionText(WidgetTester t, String addon) => t.widget<Text>(caption(addon)).data!;

  /// The settings section headed [title] (its title starts with it).
  Finder keySection(String title) =>
      find.ancestor(of: find.textContaining(title), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'SettingsSection')).first;

  Future<void> typeIn(WidgetTester t) async {
    t.state<EditableTextState>(find.byType(EditableText).first).widget.focusNode.requestFocus();
    await Bed.settle(t, rounds: 2);
  }

  bool focusIn(WidgetTester t, Finder f) {
    final node = FocusManager.instance.primaryFocus;
    return node != null && t.getRect(f).contains(node.rect.center);
  }

  testWidgets('Move up and Move down: the ring goes with the addon that moved, so a second OK does not move it back', (t) async {
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    expect(order().take(2), ['Lantern', 'Kite']);
    await Bed.focus(t, control('Kite', 'Move up'));
    await Bed.picture(t, '$pictures/move_1_on_kite_move_up');
    await Bed.ok(t);
    expect(order().take(2), ['Kite', 'Lantern'], reason: 'Kite moved up');
    await Bed.picture(t, '$pictures/move_2_after_ok');
    expect(focusIn(t, row('Kite')), isTrue, reason: 'the ring is still on Kite (it is on ${Bed.focused()})');
    expect(focusIn(t, control('Kite', 'Move up')), isTrue);
    await Bed.ok(t);
    expect(order().take(2), ['Kite', 'Lantern'], reason: 'Kite is first: a second OK moves nothing, and never Lantern back');
    expect(focusIn(t, row('Kite')), isTrue);

    await Bed.focus(t, control('Kite', 'Move down'));
    await Bed.ok(t);
    expect(order().take(2), ['Lantern', 'Kite']);
    expect(focusIn(t, row('Kite')), isTrue, reason: 'Move down too (the ring is on ${Bed.focused()})');
    expect(focusIn(t, control('Kite', 'Move down')), isTrue);
  }, variant: tv);

  testWidgets('an addon row on a TV names each icon to TalkBack, and Remove asks first', (t) async {
    Addons.setHealth(lanternUrl, AddonHealth.ok);
    Addons.setHealth(kiteUrl, AddonHealth.unreachable);
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    await Bed.focus(t, control('Lantern', 'Move down'));
    await Bed.picture(t, '$pictures/row_labels');
    final semantics = t.ensureSemantics();
    await t.pump();
    for (final label in ['Move up', 'Move down', 'Rows on Home', 'Remove']) {
      expect(find.descendant(of: control('Lantern', label), matching: find.byTooltip(label)), findsOneWidget, reason: 'the icon carries its name');
      expect(find.semantics.byPredicate((n) => n.tooltip == label), findsAny, reason: 'TalkBack reads "$label"');
    }
    semantics.dispose();
    final reachable = t.widget<Text>(find.text('Reachable'));
    expect(reachable.style!.fontSize, greaterThanOrEqualTo(12));

    await Bed.focus(t, control('Lantern', 'Remove'));
    await Bed.ok(t);
    expect(order(), contains('Lantern'), reason: 'one OK does not remove it');
    expect(find.text('Remove Lantern?'), findsOneWidget);
    await Bed.picture(t, '$pictures/remove_asks');
    expect(Bed.focused(), contains('Cancel'), reason: 'the ring starts on Cancel');
    await Bed.ok(t);
    expect(order(), contains('Lantern'), reason: 'Cancel keeps it');
    expect(find.text('Remove Lantern?'), findsNothing);
    expect(focusIn(t, control('Lantern', 'Remove')), isTrue, reason: 'back on its Remove (the ring is on ${Bed.focused()})');

    await Bed.ok(t);
    await Bed.right(t);
    expect(Bed.focused(), contains('Remove'));
    await Bed.ok(t);
    expect(order(), isNot(contains('Lantern')), reason: 'Remove removes it');
  }, variant: tv);

  testWidgets('the compact action row: the focused icon is named beside the row, and the row never changes height', (t) async {
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    double height() => t.getSize(row('Kite')).height;
    expect(captionText(t, 'Kite'), isEmpty, reason: 'nothing named while the ring is elsewhere');
    final was = height();
    await Bed.focus(t, control('Kite', 'Move up'));
    await Bed.picture(t, 'minors/sources-buttons/after_kite_move_up');
    final labels = ['Move up', 'Move down', 'Rows on Home', 'Remove'];
    for (final (i, label) in labels.indexed) {
      if (i > 0) await Bed.right(t);
      expect(focusIn(t, control('Kite', label)), isTrue, reason: 'the ring is on $label (${Bed.focused()})');
      expect(captionText(t, 'Kite'), label, reason: 'the line names the focused icon');
      expect(captionText(t, 'Lantern'), isEmpty, reason: "and only in that addon's row");
      expect(height(), was, reason: 'focus inside the row moves nothing');
    }
    final style = t.widget<Text>(caption('Kite')).style!;
    expect(style.fontSize, greaterThanOrEqualTo(12));
    await Bed.picture(t, 'minors/sources-buttons/after_kite_remove');

    final remove = t.getRect(control('Kite', 'Remove'));
    final rows = t.getRect(control('Kite', 'Rows on Home'));
    expect(remove.left - rows.right, greaterThanOrEqualTo(8), reason: 'a 1.1 scale leaves a gap between neighbours');

    await Bed.focus(t, find.ancestor(of: find.text('Install'), matching: find.byType(Pressable)).first);
    expect(captionText(t, 'Kite'), isEmpty, reason: 'the ring left the row: its line empties');
    expect(height(), was, reason: 'and still nothing moves');
  }, variant: tv);

  testWidgets('Install keeps the ring while it works and after', (t) async {
    Bed.http.delay = (uri) => uri.host == 'slow.test' && uri.path.endsWith('manifest.json') ? const Duration(seconds: 2) : Duration.zero;
    Bed.http.route = (method, uri) => uri.host == 'slow.test' ? FakeReply.json({...lanternManifest, 'id': 'test.slow', 'name': 'Slowpoke'}) : route(method, uri);
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    await t.enterText(find.byType(TextField).first, 'https://slow.test/manifest.json');
    await Bed.settle(t, rounds: 1);
    final install = find.ancestor(of: find.text('Install'), matching: find.byType(Pressable)).first;
    await Bed.focus(t, install);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await Bed.picture(t, '$pictures/install_busy');
    expect(order(), isNot(contains('Slowpoke')), reason: 'still installing');
    expect(Bed.focused(), contains('Install'), reason: 'the ring stays on the button while it works (it is on ${Bed.focused()})');
    await Bed.settle(t, rounds: 20);
    expect(order(), contains('Slowpoke'), reason: find.textContaining('Slowpoke').evaluate().map((e) => (e.widget as Text).data).join());
    expect(Bed.focused(), contains('Install'), reason: 'and after (it is on ${Bed.focused()})');
    await Bed.picture(t, '$pictures/install_done');
    Bed.http.delay = null;
    await Bed.settle(t, rounds: 12);
  }, variant: tv);

  testWidgets('Debrid Save keeps the ring while it checks the key and after', (t) async {
    AppSettings.debridProvider.set('real-debrid');
    Bed.http.delay = (uri) => uri.host.contains('real-debrid') ? const Duration(seconds: 2) : Duration.zero;
    await openSettings(t, 'Debrid');
    await Bed.dpadMode(t);
    await t.enterText(find.byType(TextField).first, 'NOTAREALKEY0123456789');
    await Bed.settle(t, rounds: 1);
    final save = find.ancestor(of: find.text('Save'), matching: find.byType(Pressable)).first;
    await Bed.focus(t, save);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await Bed.picture(t, '$pictures/debrid_busy');
    expect(Bed.focused(), contains('Sav'), reason: 'the ring stays on the button while it checks (it is on ${Bed.focused()})');
    await Bed.settle(t);
    expect(Bed.focused(), contains('Save'), reason: 'and after (it is on ${Bed.focused()})');
    await Bed.picture(t, '$pictures/debrid_done');
  }, variant: tv);

  testWidgets('the debrid key: Edit on your phone beside the field, and Type or paste', (t) async {
    AppSettings.debridProvider.set('real-debrid');
    await openSettings(t, 'Debrid');
    await Bed.dpadMode(t);
    await typeIn(t);
    await Bed.picture(t, '$pictures/debrid_key');
    expect(find.descendant(of: keySection('Real-Debrid key'), matching: find.text('Edit on your phone')), findsOneWidget);
    expect(find.descendant(of: keySection('Real-Debrid key'), matching: find.textContaining('Type or paste')), findsOneWidget);
  }, variant: tv);

  testWidgets('Addons and the TMDB key: Edit on your phone beside the fields', (t) async {
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    await Bed.focus(t, find.ancestor(of: find.text('Add your key'), matching: find.byType(Pressable)).first);
    await Bed.ok(t);
    await Bed.picture(t, '$pictures/tmdb_dialog');
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('Type or paste')), findsOneWidget);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('Edit on your phone')), findsOneWidget);
    Navigator.of(t.element(find.byType(AlertDialog))).pop();
    await Bed.settle(t, rounds: 2);
    expect(find.byType(AlertDialog), findsNothing);
    await typeIn(t);
    await Bed.picture(t, '$pictures/addon_link');
    expect(find.descendant(of: keySection('Add an addon'), matching: find.text('Edit on your phone')), findsOneWidget);
    expect(find.descendant(of: keySection('Add an addon'), matching: find.textContaining('Type or paste')), findsOneWidget);
  }, variant: tv);

  testWidgets('the plugin log: the ring starts on Close, and Up and Down scroll the log', (t) async {
    PluginLog.lines.value = [for (var i = 0; i < 80; i++) '12:00:${(i % 60).toString().padLeft(2, '0')} [Plugin] line $i'];
    await openSettings(t, 'Addons');
    await Bed.dpadMode(t);
    unawaited(showPluginLog(FocusManager.instance.primaryFocus!.context!));
    await Bed.settle(t);
    await Bed.picture(t, '$pictures/log_1_open');
    expect(Bed.focused(), contains('Close'), reason: 'not on Clear, where one stray OK wipes the log');
    final list = t.state<ScrollableState>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).first).position;
    final was = list.pixels;
    expect(find.text('12:00:00 [Plugin] line 0'), findsNothing, reason: 'the newest lines show first');
    for (var i = 0; i < 40 && find.text('12:00:00 [Plugin] line 0').evaluate().isEmpty; i++) {
      await Bed.up(t);
    }
    expect(list.pixels, isNot(was), reason: 'Up scrolled the log');
    expect(find.text('12:00:00 [Plugin] line 0'), findsOneWidget, reason: 'to the oldest line');
    await Bed.picture(t, '$pictures/log_2_scrolled_up');
    await Bed.down(t);
    expect(Bed.focused(), contains('Close'), reason: 'the ring stays on Close as the log scrolls');
    expect(PluginLog.lines.value, hasLength(80));
    await Bed.back(t);
  }, variant: tv);
}
