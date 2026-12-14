// The sixth round of feedback from testers' TVs (2026-11-19), item by item. docs/dpad/PLAN.md
// note 91 has the round.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/dpad/dpad_root.dart';
import 'package:vyse_tv/dpad/focus_chrome.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/media_rows.dart' show OutlineCard;
import 'package:vyse_tv/widgets/section_chrome.dart';

import 'harness.dart';

/// A card that opens something and has buttons of its own (a copy and a star), drawn as the
/// app's outlined cards are.
class InfoTile extends StatelessWidget {
  const InfoTile({super.key, required this.title, required this.lines, required this.onTap, this.trailing});
  final String title;
  final List<String> lines;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => OutlineCard(
        label: title,
        radius: 10,
        onTap: onTap,
        builder: (hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                for (final l in lines) Text(l, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            ?trailing,
          ]),
        ),
      );
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  var starred = 0;
  var opened = 0;

  /// Two cards side by side: each opens on OK, and each has two buttons of its own.
  Widget cards() => Bed.app(Scaffold(
    body: Center(
      child: SizedBox(
        width: 860,
        height: 98, // (88 in the page's grid, and 5 of padding each side here)
        child: Row(
          children: [
            for (final name in const ['EELAKQP8D53GQWT', '521112044872436'])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: InfoTile(
                    title: name,
                    lines: const ['http://server.test', 'Two lines of detail'],
                    onTap: () => opened++,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(tooltip: 'Copy login', visualDensity: VisualDensity.compact, onPressed: () {}, icon: const Icon(Icons.copy_rounded, size: 18)),
                        IconButton(tooltip: 'Favorite', visualDensity: VisualDensity.compact, onPressed: () => starred++, icon: const Icon(Icons.star_border_rounded, size: 20)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  ));

  RenderFocusChrome chromeOf(WidgetTester t, String name) =>
      t.renderObject<RenderFocusChrome>(find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byType(FocusChrome)).first);

  /// Whether the card draws itself as under a pointer (its outline goes white).
  bool lit(WidgetTester t, String name) {
    final box = t.widget<AnimatedContainer>(find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byType(AnimatedContainer)).first);
    return ((box.foregroundDecoration! as BoxDecoration).border! as Border).top.color == Colors.white;
  }

  // "my green border is highlighted over my selection, but a white border selection shows
  // across from it like a shadow? And it hovers favorite when not hovered/selected". A remote
  // with a touchpad leaves a mouse pointer on the screen; the card under it stayed lit and
  // its button's tooltip stayed up, beside the card the remote was on.
  testWidgets('a TV: a pointer parked on the screen lights nothing up and opens no tooltip; a click still lands', (t) async {
    PlatformDetector.debugSetIsDesktopOSOverride(false); // a TV box, not the PC the tests run on
    addTearDown(() => PlatformDetector.debugSetIsDesktopOSOverride(null));
    await t.pumpWidget(cards());
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    await Bed.focus(t, find.descendant(of: find.widgetWithText(InfoTile, '521112044872436'), matching: find.byType(Pressable)).first);

    final star = t.getCenter(find.descendant(of: find.widgetWithText(InfoTile, 'EELAKQP8D53GQWT'), matching: find.byIcon(Icons.star_border_rounded)));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: star - const Offset(60, 0));
    await mouse.moveTo(star);
    await t.pump(const Duration(seconds: 2));
    expect(lit(t, 'EELAKQP8D53GQWT'), isFalse, reason: 'the card under the pointer is not drawn as hovered');
    expect(lit(t, '521112044872436'), isTrue, reason: 'the card the remote is on is');
    expect(find.text('Favorite'), findsNothing, reason: 'no tooltip from a parked pointer');
    expect(find.byTooltip('Favorite'), findsNWidgets(2), reason: 'the tooltip is still the button’s name, for a screen reader');
    expect(chromeOf(t, '521112044872436').shown, 1, reason: 'the ring stays where the remote put it');

    starred = 0;
    await mouse.down(star);
    await mouse.up();
    await t.pump(const Duration(milliseconds: 300));
    expect(starred, 1, reason: 'pointing and clicking still works');
    await mouse.removePointer();
    await t.pumpWidget(const SizedBox());
  }, variant: tv);

  // On a PC the arrow keys put the D-pad in charge until the mouse moves again.
  testWidgets('a PC: the control under a still mouse is not lit while the arrows are in charge, and is again when the mouse moves', (t) async {
    await t.pumpWidget(cards());
    await Bed.settle(t, rounds: 2);
    final card = t.getCenter(find.widgetWithText(InfoTile, '521112044872436')) - const Offset(120, 0);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: card - const Offset(30, 0));
    await mouse.moveTo(card);
    await t.pump(const Duration(milliseconds: 300));
    expect(lit(t, '521112044872436'), isTrue, reason: 'a mouse in charge: hover as ever');
    await Bed.dpadMode(t); // (the remote's focus lands on the first card, not this one)
    await t.pump(const Duration(milliseconds: 300));
    expect(lit(t, '521112044872436'), isFalse);
    await mouse.moveTo(card + const Offset(4, 0));
    await t.pump(const Duration(milliseconds: 300));
    expect(lit(t, '521112044872436'), isTrue);
    await mouse.removePointer();
    await t.pumpWidget(const SizedBox());
  }, variant: tv);

  // "the misborder alignments": with focus on a card's star the card kept its own ring and its
  // growth, and the star's ring was drawn where the growth had not moved the star.
  testWidgets('a card is not ringed, or grown, while focus is on a button inside it; the ring is on the button', (t) async {
    await t.pumpWidget(cards());
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    const name = 'EELAKQP8D53GQWT';
    await Bed.focus(t, find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byType(Pressable)).first);
    expect(chromeOf(t, name).shown, 1);

    final star = find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byIcon(Icons.star_border_rounded));
    Focus.of(t.element(star)).requestFocus();
    await Bed.settle(t, rounds: 4);
    expect(chromeOf(t, name).shown, 0, reason: 'the card gives its ring up to its button');
    expect(chromeOf(t, name).isRepaintBoundary, isFalse);
    expect(lit(t, name), isTrue, reason: 'it stays lit, as it does under a pointer on one of its buttons');
    final ring = DpadRoot.debugRingRect!;
    expect((ring.center - t.getCenter(star)).distance, lessThan(1.5), reason: 'the ring is round the star: $ring');
    await Bed.picture(t, 'tv6/card_star');

    // back on the card: its ring again, and none left on the star
    await Bed.focus(t, find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byType(Pressable)).first);
    expect(chromeOf(t, name).shown, 1);
    await t.pumpWidget(const SizedBox());
  }, variant: tv);

  // Eleventh round (2026-11-23): "the pencil (doesn't rename) - the copy icon (doesn't copy...)
  // - the star doesn't favorite either." The card's own OK handler took the key on its way up
  // from the focused button.
  testWidgets('OK on a button inside a card presses that button, not the card; OK on the card still opens it', (t) async {
    starred = 0;
    opened = 0;
    await t.pumpWidget(cards());
    await Bed.settle(t, rounds: 2);
    await Bed.dpadMode(t);
    const name = 'EELAKQP8D53GQWT';
    final star = find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byIcon(Icons.star_border_rounded));
    Focus.of(t.element(star)).requestFocus();
    await Bed.settle(t, rounds: 2);
    await Bed.ok(t);
    expect((starred, opened), (1, 0), reason: 'Enter pressed the star');
    // a remote's own OK key, as an Android TV sends it
    await t.sendKeyEvent(LogicalKeyboardKey.select, platform: 'android');
    await Bed.settle(t, rounds: 2);
    expect((starred, opened), (2, 0), reason: 'select pressed the star');
    await Bed.focus(t, find.descendant(of: find.widgetWithText(InfoTile, name), matching: find.byType(Pressable)).first);
    await Bed.ok(t);
    expect((starred, opened), (2, 1), reason: 'the card itself opens on OK');
    await t.pumpWidget(const SizedBox());
  }, variant: tv);

  // "And it lags? Right?" on a grid of thousands of items. The grid's columns were worked out
  // in a builder that runs again whenever the scroll offset changes, so every cell on screen
  // was built again for every frame of a scroll.
  testWidgets('a captioned grid is not built again as it scrolls, and is laid out as before', (t) async {
    var built = 0;
    final scroll = ScrollController();
    await t.pumpWidget(Bed.app(Scaffold(
      body: SizedBox(
        width: 800,
        height: 400,
        child: CustomScrollView(controller: scroll, slivers: [
          captionedGrid(
            maxWidth: 160,
            aspect: .62,
            caption: 26,
            itemCount: 400,
            itemBuilder: (context, i) {
              built++;
              return SizedBox.expand(key: ValueKey(i));
            },
          ),
        ]),
      ),
    )));
    await t.pump();
    // 800 wide, tiles of at most 160 with 12 between: five to a row, 150.4 by 150.4 * .62 + 26
    final first = t.getRect(find.byKey(const ValueKey(0))), sixth = t.getRect(find.byKey(const ValueKey(5)));
    expect(first.width, closeTo(150.4, .01));
    expect(first.height, closeTo(150.4 * .62 + 26, .01));
    expect(t.getRect(find.byKey(const ValueKey(1))).left - first.left, closeTo(162.4, .01));
    expect(sixth.left, first.left, reason: 'the sixth starts the second row');
    expect(sixth.top - first.top, closeTo(first.height + 16, .01));

    final before = built;
    for (var i = 1; i <= 6; i++) {
      scroll.jumpTo(i * 3.0);
      await t.pump();
    }
    expect(built, before, reason: 'six frames of a short scroll build no cell again');
    scroll.dispose();
    await t.pumpWidget(const SizedBox());
  }, variant: tv);
}
