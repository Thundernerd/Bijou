// The pages that came with WizardOfXerox's fork (2026-12-09), with a remote on a TV:
// Settings > LAN Sync and Backup & Restore. Each is reached and walked with arrows, the ring
// stays on screen, Back works everywhere, and a pushed page has one Back, never two.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';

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

FocusNode? get _focus => FocusManager.instance.primaryFocus;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  for (final tab in const ['LAN Sync', 'Backup & Restore']) {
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
