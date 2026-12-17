import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/dpad/focus_chrome.dart';
import 'package:vyse_tv/widgets/m3.dart';

import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
  });

  Widget page(String value) => Bed.app(Scaffold(
    body: Center(
      child: M3Segments<String>(value: value, options: const ['Small', 'Medium', 'Large'], label: (o) => o, onChanged: (_) {}),
    ),
  ));

  // The pill's ends were square fills under a rounded clip: the selected end painted over the outline's curve,
  // and its focus ring and glow were 4px-cornered boxes cut off by (or spilling past) the pill.
  for (final selected in ['Small', 'Medium', 'Large']) {
    testWidgets('with $selected selected, the end segments keep the pill\'s curve for fill and ring', (t) async {
      await t.pumpWidget(page(selected));
      await Bed.settle(t, rounds: 2);
      final chromes = t.renderObjectList<RenderFocusChrome>(find.byType(FocusChrome)).toList();
      expect(chromes, hasLength(3));
      const end = Radius.circular(19);
      expect(ownShape(chromes.first, chromes.first.size)?.radius, const BorderRadius.horizontal(left: end));
      expect(ownShape(chromes.last, chromes.last.size)?.radius, const BorderRadius.horizontal(right: end));
      expect(ownShape(chromes[1], chromes[1].size)?.radius, BorderRadius.zero, reason: 'the middle is square between dividers');
    });
  }
}
