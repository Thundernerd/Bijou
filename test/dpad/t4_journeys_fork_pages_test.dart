// The pages that came with WizardOfXerox's fork (2026-12-09), with a remote on a TV: Radio,
// and Settings > LAN Sync, Backup & Restore and AI Translation. Each is reached and walked with arrows, the ring
// stays on screen, Back works everywhere, and a pushed page has one Back, never two.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/dpad/focusable_wrapper.dart';

import 'bed/fake_fork.dart';
import 'bed/fork_pages.dart';
import 'bed/phase8_pages.dart' show openSettings;
import 'harness.dart';

/// Walks [steps] arrows, and says where the ring went (each control once: cards alike in
/// words are told apart by which they are).
Future<List<String>> _walk(WidgetTester t, List<Future<void> Function(WidgetTester)> steps) async {
  String here() => '${Bed.focused()} #${identityHashCode(_focus)}';
  final seen = <String>[here()];
  for (final s in steps) {
    await s(t);
    seen.add(here());
    expect(Bed.focusInView(), isTrue, reason: 'the ring stays on screen: ${seen.last}');
  }
  return seen;
}

/// The focus node of the button or card around [text] (its words) or of the button with
/// [tooltip] (a Pressable's tooltip is round the button).
FocusNode _node(WidgetTester t, {String? text, String? tooltip}) => text != null
    ? Bed.nodeOf(t, find.ancestor(of: find.text(text), matching: find.byType(FocusableWrapper)).first)
    : Bed.nodeOf(t, find.byTooltip(tooltip!).first);

FocusNode? get _focus => FocusManager.instance.primaryFocus;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android, route: fakeRadio);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('Radio: Down reaches the categories, Right goes along them, Down reaches the stations', (t) async {
    await Bed.pumpShell(t);
    await openRadio(t);
    await Bed.dpadMode(t);
    expect(find.text('Back'), findsOneWidget);
    final seen = await _walk(t, [Bed.down, Bed.down, Bed.right, Bed.right, Bed.left, Bed.down, Bed.right, Bed.down]);
    expect(seen.toSet().length, greaterThan(3), reason: 'the arrows move the ring: $seen');
    await Bed.picture(t, 'fork/radio_tv');
  }, variant: tv);

  testWidgets('Radio with a station playing: Up from the categories reaches its controls, they are a row', (t) async {
    showFakeStation();
    await Bed.pumpShell(t);
    await openRadio(t);
    await Bed.dpadMode(t);
    // its controls (Play or Pause as the stand-in engine has it)
    final deck = [
      for (final tip in const ['Play', 'Pause', 'Add to favorites', 'Sleep timer (15, 30, 60 minutes)', 'Stop'])
        if (find.byTooltip(tip).evaluate().isNotEmpty) _node(t, tooltip: tip),
    ];
    // (play or pause, favorite, sleep timer, stop: "Play on another device" went with the fork's
    // casting, 2026-12-10)
    expect(deck.length, 4, reason: 'the station playing shows its controls');
    expect(find.byTooltip('Play on another device'), findsNothing);
    for (var i = 0; i < 4 && !deck.contains(_focus); i++) {
      await Bed.up(t);
    }
    expect(deck, contains(_focus), reason: 'Up reaches the station playing: ${Bed.focused()}');
    final first = _focus;
    await _walk(t, [Bed.right, Bed.right, Bed.right]);
    expect(deck, contains(_focus), reason: 'Right keeps to its controls: ${Bed.focused()}');
    expect(_focus, isNot(first), reason: 'Right goes along them');
    await Bed.picture(t, 'fork/radio_playing_tv');
    await stopRadio(t);
  }, variant: tv);

  for (final tab in const ['LAN Sync', 'Backup & Restore', 'AI Translation']) {
    testWidgets('Settings > $tab: Right goes into it, Down walks it', (t) async {
      await openSettings(t, tab);
      await Bed.dpadMode(t);
      await Bed.right(t);
      expect(Bed.focused(), isNot(contains('_SideItem')), reason: 'Right goes into what the tab shows');
      final seen = await _walk(t, [Bed.down, Bed.down, Bed.down, Bed.down, Bed.down, Bed.down, Bed.up]);
      expect(seen.toSet().length, greaterThan(3), reason: 'Down moves the ring: $seen');
      await Bed.picture(t, 'fork/settings_${tab.split(' ').first.toLowerCase()}_tv');
    }, variant: tv);
  }
}
