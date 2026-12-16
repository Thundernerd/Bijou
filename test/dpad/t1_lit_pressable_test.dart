import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/dpad/focus_chrome.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'harness.dart';

// The player's Skip intro: focus rests on the picture, where OK presses the button, so the button
// wears the ring every focused control wears though focus is not on it.
void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
  });

  final lit = <String, bool>{};

  Widget page({required bool skipLit}) => Bed.app(Scaffold(
    body: Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pressable(
            onTap: () {},
            autofocus: true,
            builder: (_, hovered, _) {
              lit['picture'] = hovered;
              return const SizedBox(width: 80, height: 40);
            },
          ),
          const SizedBox(width: 40),
          Pressable(
            onTap: () {},
            lit: skipLit,
            builder: (_, hovered, _) {
              lit['skip'] = hovered;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(26)),
                child: const Text('Skip intro'),
              );
            },
          ),
        ],
      ),
    ),
  ));

  RenderFocusChrome chromeOf(WidgetTester t, String text) =>
      t.renderObject<RenderFocusChrome>(find.ancestor(of: find.text(text), matching: find.byType(FocusChrome)).first);

  testWidgets('a lit control wears the focus ring with a D-pad while focus stays where it was', (t) async {
    await t.pumpWidget(page(skipLit: true));
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    final picture = Bed.nodeOf(t, find.byType(Pressable).first);
    picture.requestFocus();
    await Bed.settle(t, rounds: 2);

    expect(picture.hasPrimaryFocus, isTrue, reason: 'lighting the button does not take focus');
    expect(Bed.nodeOf(t, find.byType(Pressable).last).hasFocus, isFalse);
    expect(chromeOf(t, 'Skip intro').shown, greaterThan(0), reason: 'the same ring a focused control wears');
    expect(lit['skip'], isTrue, reason: 'and its builder draws its focused look');

    await t.pumpWidget(page(skipLit: false));
    await Bed.settle(t, rounds: 2);
    expect(chromeOf(t, 'Skip intro').shown, 0, reason: 'not lit: no ring');
    expect(lit['skip'], isFalse);
  });

  testWidgets('with a pointer in charge a lit control shows nothing: no ring is drawn anywhere then', (t) async {
    await t.pumpWidget(page(skipLit: true));
    await Bed.settle(t, rounds: 2);
    expect(chromeOf(t, 'Skip intro').shown, 0);
    expect(lit['skip'], isFalse);
  });
}
