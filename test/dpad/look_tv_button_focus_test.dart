import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/core/theme.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

String _name(String what) => 'majors/shared/${_shot}_$what';

/// WCAG contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + .05) / (math.min(la, lb) + .05);
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);
  final playButton = find.byWidgetPredicate((w) => w is TvButton && w.label == 'Play');
  final myListButton = find.byWidgetPredicate((w) => w is TvIconButton && w.label.contains('My List'));

  testWidgets('a filled button’s focus is a full inversion, not a shade lighter', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    Color fill() => (t.widget<AnimatedContainer>(find.descendant(of: playButton, matching: find.byType(AnimatedContainer)).first).decoration! as BoxDecoration).color!;
    Color label() => t.widget<DefaultTextStyle>(find.descendant(of: playButton, matching: find.byType(DefaultTextStyle)).last).style.color!;
    await Bed.focus(t, myListButton);
    final rest = fill(), restLabel = label();
    await Bed.picture(t, _name('2_home_play_at_rest'));
    await Bed.focus(t, playButton);
    final lit = fill(), litLabel = label();
    await Bed.picture(t, _name('1_home_play_focused'));
    expect(_contrast(rest, lit), greaterThanOrEqualTo(3), reason: 'focused Play stands out from Play at rest');
    expect(_contrast(restLabel, rest), greaterThanOrEqualTo(4.5));
    expect(_contrast(litLabel, lit), greaterThanOrEqualTo(4.5));
    expect(_contrast(rest, VyseColors.bg), greaterThan(1.5), reason: 'Play at rest is still a filled button');
  }, variant: tv);

}
