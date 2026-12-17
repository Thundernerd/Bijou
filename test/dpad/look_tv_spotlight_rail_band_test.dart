import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/baked_gradient.dart';
import 'package:vyse_tv/core/layout.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/widgets/hero_carousel.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

String _name(String what) => 'majors/shared/${_shot}_$what';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);
  final myListButton = find.byWidgetPredicate((w) => w is TvIconButton && w.label.contains('My List'));

  testWidgets('in the spotlight a band of the page colour stays behind the rail’s icons', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.focus(t, myListButton);
    await t.pump(const Duration(seconds: 11));
    await Bed.settle(t, rounds: 4);
    expect(t.getSize(find.byType(HeroCarousel)).height, OnScreens.current.size.height, reason: 'in the spotlight');
    final band = find.descendant(
      of: find.byType(HeroCarousel),
      matching: find.byWidgetPredicate((w) => w is Positioned && w.left == 0 && w.width == Layout.railCollapsed + 40),
    );
    expect(band, findsOneWidget);
    final g = t.widget<GradientBox>(find.descendant(of: band, matching: find.byType(GradientBox))).gradient as LinearGradient;
    expect(g.colors.first.a, greaterThanOrEqualTo(.8), reason: 'dark enough for ≥ 3:1 icons over a white picture');
    expect(g.colors[1].a, g.colors.first.a, reason: 'full strength across the whole rail');
    expect(g.stops![1] * (Layout.railCollapsed + 40), moreOrLessEquals(Layout.railCollapsed, epsilon: .5));
    await Bed.picture(t, _name('4_spotlight'));
  }, variant: tv);
}
