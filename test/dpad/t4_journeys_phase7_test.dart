// Journeys for the kit's own pieces, with arrows, OK and Back only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/dpad/dpad_root.dart';
import 'package:vyse_tv/dpad/dpad_seek.dart';
import 'package:vyse_tv/dpad/input_mode_tracker.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'harness.dart';

String _label() => FocusManager.instance.primaryFocus?.debugLabel ?? '';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.windows);
    await Bed.withContent();
  });
  final screen = OnScreens([Screens.desktop]);

  group('the kit’s pieces by themselves', () {
    testWidgets('a slider is one stop: Left and Right change it by a step within its ends; Up and Down move on', (t) async {
      var value = 50.0;
      await t.pumpWidget(Bed.app(Scaffold(
        body: Center(
          child: StatefulBuilder(
            builder: (context, set) => Column(mainAxisSize: MainAxisSize.min, children: [
              Pressable(onTap: () {}, builder: (_, _, _) => const SizedBox(width: 200, height: 50, child: Center(child: Text('above')))),
              SizedBox(
                width: 300,
                child: DpadSlider(
                  value: value,
                  max: 100,
                  step: 20,
                  onChanged: (v) => set(() => value = v),
                  child: Slider(value: value, max: 100, onChanged: (v) => set(() => value = v)),
                ),
              ),
              Pressable(onTap: () {}, builder: (_, _, _) => const SizedBox(width: 200, height: 50, child: Center(child: Text('below')))),
            ]),
          ),
        ),
      )));
      await t.pump(const Duration(milliseconds: 300));
      await Bed.dpadMode(t);
      final slider = Bed.nodeOf(t, find.byType(DpadSlider));
      expect(Bed.focused(), contains('above'), reason: 'the page starts on its first control');
      await Bed.down(t);
      expect(slider.hasPrimaryFocus, isTrue);
      await Bed.right(t, times: 2);
      expect(value, 90);
      await Bed.right(t, times: 3);
      expect(value, 100, reason: 'it stops at its end');
      await Bed.left(t);
      expect(value, 80);
      expect(slider.hasPrimaryFocus, isTrue);
      await Bed.down(t);
      expect(Bed.focused(), contains('below'));
      await Bed.up(t);
      expect(slider.hasPrimaryFocus, isTrue);
      await Bed.up(t);
      expect(Bed.focused(), contains('above'));
      // a mouse still drags it
      final box = t.getRect(find.byType(Slider));
      await t.tapAt(Offset(box.left + box.width * .25, box.center.dy));
      await t.pump(const Duration(milliseconds: 300));
      expect(value, closeTo(25, 6));
    }, variant: screen);

    testWidgets('a page with pages of its own inside it answers Back first', (t) async {
      final inner = GlobalKey<NavigatorState>();
      await t.pumpWidget(Bed.app(Scaffold(
        body: DpadBackScope(
          onBack: () {
            final nav = inner.currentState!;
            if (!nav.canPop()) return false;
            nav.pop();
            return true;
          },
          child: Navigator(
            key: inner,
            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Center(child: Text('first'))),
          ),
        ),
      )));
      await t.pump(const Duration(milliseconds: 300));
      expect(DpadBackScope.handle(), isFalse, reason: 'nothing of its own to go back from');
      inner.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Center(child: Text('second'))));
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('second'), findsOneWidget);
      expect(DpadBackScope.handle(), isTrue);
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('second'), findsNothing);
      expect(find.text('first'), findsOneWidget);
      expect(DpadBackScope.handle(), isFalse);
    }, variant: screen);
  });
}
