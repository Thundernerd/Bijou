import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/shell/side_rail.dart';
import 'package:vyse_tv/widgets/common.dart' show BijouMark;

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

  testWidgets('the TV rail keeps its icons, pill and mark inside the overscan margin, clear of the page', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    final rail = find.byType(SideRail);
    final icons = find.descendant(of: rail, matching: find.byType(NavIcon));
    expect(icons, findsWidgets);
    for (final e in icons.evaluate()) {
      final r = t.getRect(find.byWidget(e.widget));
      expect(r.left, greaterThanOrEqualTo(48), reason: 'icon at $r is inside the 48 px margin');
      expect(r.right, lessThan(96), reason: 'icon at $r runs into the page');
    }
    final mark = t.getRect(find.descendant(of: rail, matching: find.byType(BijouMark)));
    expect(mark.left, greaterThanOrEqualTo(48));
    expect(mark.top, greaterThanOrEqualTo(27));
    expect(t.getSize(rail).width, lessThanOrEqualTo(96), reason: 'the collapsed rail ends before the page content');
    // the focus pill of the first entry
    await Bed.left(t, times: 2);
    await Bed.settle(t, rounds: 4);
    expect(Bed.focused(), contains('_RailItem'));
    final pill = find.descendant(of: rail, matching: find.byType(DecoratedBox)).evaluate().map((e) => t.getRect(find.byWidget(e.widget))).where((r) => r.height == 40);
    expect(pill, isNotEmpty);
    for (final r in pill) {
      expect(r.left, greaterThanOrEqualTo(48), reason: 'pill at $r is inside the 48 px margin');
    }
    await Bed.picture(t, _name('3_rail_open'));
  }, variant: tv);

}
