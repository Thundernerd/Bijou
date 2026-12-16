import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'harness.dart';

Finder get _heroes => find.descendant(
  of: find.byType(MyListPage),
  matching: find.byWidgetPredicate((w) => w is Hero && '${w.tag}'.startsWith('mylist/')),
);

/// The card a poster sits in: the nearest Pressable above its Hero.
Finder _card(int i) => find.ancestor(of: _heroes.at(i), matching: find.byType(Pressable)).first;

/// The My List title the focused node is on, or null.
String? _focusedTitle() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context is! Element) return null;
  String? tag;
  void down(Element e) {
    if (tag != null) return;
    final w = e.widget;
    if (w is Hero && '${w.tag}'.startsWith('mylist/')) {
      tag = '${w.tag}';
      return;
    }
    e.visitChildren(down);
  }

  context.visitChildren(down);
  return tag;
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('My List: the card is the only target, arrows move between cards, OK opens the title', (t) async {
    expect(PlatformDetector.isTV(), isTrue);
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    await Bed.dpadMode(t);

    expect(_heroes, findsAtLeastNWidgets(4));
    for (var i = 0; i < 4; i++) {
      final inside = find.descendant(of: _card(i), matching: find.byType(Pressable));
      expect(inside, findsNothing, reason: 'card $i holds no buttons of its own');
    }
    expect(find.descendant(of: find.byType(MyListPage), matching: find.byTooltip('Remove from My List')), findsNothing);

    await Bed.focus(t, _card(0));
    final first = _focusedTitle();
    expect(first, isNotNull, reason: 'focus is on the card itself');

    await Bed.right(t);
    final second = _focusedTitle();
    expect(second, isNotNull, reason: 'Right lands on the next card, not on a button');
    expect(second, isNot(first));

    await Bed.left(t);
    expect(_focusedTitle(), first, reason: 'Left goes back to the first card');

    await Bed.down(t);
    final below = _focusedTitle();
    expect(below, isNotNull, reason: 'Down lands on a card in the next row');
    expect(below, isNot(first));

    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(DetailsPage), findsOneWidget, reason: "OK on the card opens the title's page");
  }, variant: tv);
}
