import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/dpad/focus_chrome.dart';
import 'package:vyse_tv/dpad/focus_theme.dart';
import 'package:vyse_tv/widgets/m3.dart';

import 'harness.dart';

// An on switch is filled with the accent, the colour of the focus ring: the ring painted on it vanished,
// and with a remote there was no telling whether the on switch had focus.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
  });

  Widget page(bool value) => Bed.app(Scaffold(
    body: Center(child: M3Switch(value: value, onChanged: (_) {})),
  ));

  FocusChrome chrome(WidgetTester t) => t.widget<FocusChrome>(find.byType(FocusChrome));

  testWidgets('an on switch wears a ring that stands out from its accent fill, outside it', (t) async {
    await t.pumpWidget(page(true));
    await Bed.settle(t, rounds: 2);
    final context = t.element(find.byType(M3Switch));
    final accent = Theme.of(context).colorScheme.primary;

    expect(chrome(t).color, FocusTheme.activatedRingColor(context));
    expect(chrome(t).color, isNot(accent), reason: 'the accent ring is lost on the accent track');
    expect(chrome(t).inset, FocusTheme.activatedRingInset, reason: 'framing the track, not overprinting it');
  });

  testWidgets('an on switch in a colour of its own (the anime filters\' accent) wears the same ring', (t) async {
    await t.pumpWidget(Bed.app(Scaffold(
      body: Center(child: M3Switch(value: true, color: const Color(0xFFFFA53A), onChanged: (_) {})),
    )));
    await Bed.settle(t, rounds: 2);
    final context = t.element(find.byType(M3Switch));

    expect(chrome(t).color, FocusTheme.activatedRingColor(context));
    expect(chrome(t).inset, FocusTheme.activatedRingInset);
  });

  testWidgets('an off switch keeps the theme ring where it was', (t) async {
    await t.pumpWidget(page(false));
    await Bed.settle(t, rounds: 2);
    final context = t.element(find.byType(M3Switch));

    expect(chrome(t).color, isNot(FocusTheme.activatedRingColor(context)));
    expect(chrome(t).inset, EdgeInsets.zero);
  });
}
