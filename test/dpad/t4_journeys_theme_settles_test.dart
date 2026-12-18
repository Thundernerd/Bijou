import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/lean.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/core/theme.dart';

import 'harness.dart';

/// How many of the next [frames] frames came with the whole app rebuilt from its root.
Future<int> _rootRebuilds(WidgetTester t, int frames) async {
  var rebuilt = 0;
  for (var i = 0; i < frames; i++) {
    final before = VyseColors.scheme;
    await t.pump(const Duration(milliseconds: 16));
    if (!identical(before, VyseColors.scheme)) rebuilt++;
  }
  return rebuilt;
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  tearDown(() => Lean.debugOn = null);

  // A rebuild of the whole app (what switching Lighter interface does) once started a theme animation
  // whose every frame swapped the colour scheme for one a rounding error away, which rebuilt the whole
  // app again, which started the theme animation again: with Lighter interface off the TV ground to a halt.
  // (only off: Lean.debugOn doesn't turn the binding's reduced motion on, as the setting itself does)
  testWidgets('with Lighter interface off, after the whole app is rebuilt its theme settles', (t) async {
    Lean.debugOn = false;
    await t.pumpWidget(Bed.app(const Scaffold(body: SizedBox.expand())));
    await t.pump(const Duration(seconds: 1));
    expect(await _rootRebuilds(t, 30), 0, reason: 'at rest to begin with');

    rebuildForTheme();
    await t.pump(const Duration(seconds: 1));
    expect(await _rootRebuilds(t, 60), 0, reason: 'a second later nothing swaps the colour scheme any more');
  }, variant: OnScreens([Screens.tv]));
}
