import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/dpad/dpad_seek.dart';
import 'package:vyse_tv/screens/anime/anime_filters.dart';
import 'package:vyse_tv/screens/discover/discover_page.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'bed/phase6_pages.dart' show pressOn;
import 'harness.dart';

FocusNode? get _node => FocusManager.instance.primaryFocus;

DpadSlider? get _slider => _node?.context?.findAncestorWidgetOfExactType<DpadSlider>();

/// Walks Down through a filter sheet from where focus is. On each slider it meets: Left/Right change its value
/// by a step, Up leaves it and Down comes back to it, and Down leaves it again. Returns each slider's (max, step) in order.
Future<List<(double, double)>> _walk(WidgetTester t, {required String pictures}) async {
  final met = <(double, double)>[];
  FocusNode? was;
  for (var i = 0; i < 80; i++) {
    await Bed.down(t);
    final here = _node;
    expect(Bed.focused(), isNot('nothing'), reason: 'Down always lands on a stop');
    if (here == was) break;
    if (was != null && was.context?.findAncestorWidgetOfExactType<DpadSlider>() != null) {
      expect(here, isNot(was), reason: 'Down leaves a slider');
    }
    was = here;
    final s = _slider;
    if (s == null) continue;
    met.add((s.max, s.step));
    expect(Bed.focusInView(), isTrue, reason: 'the slider is scrolled into view');
    final v0 = s.value;
    if (v0 < s.max) {
      await Bed.right(t);
      expect(_slider?.value, v0 + s.step, reason: 'Right steps it up');
      expect(_node, here, reason: 'Right stays on the slider');
      if (met.length.isOdd) await Bed.picture(t, '$pictures/stop_${met.length}');
      await Bed.left(t);
    } else {
      await Bed.left(t);
      expect(_slider?.value, v0 - s.step, reason: 'Left steps it down');
      expect(_node, here, reason: 'Left stays on the slider');
      if (met.length.isOdd) await Bed.picture(t, '$pictures/stop_${met.length}');
      await Bed.right(t);
    }
    expect(_slider?.value, v0, reason: 'and back');
    await Bed.up(t);
    expect(_node, isNot(here), reason: 'Up leaves the slider: no trap');
    expect(Bed.focused(), isNot('nothing'));
    // (above a slider may be a wrapped row of chips, whose shorter last row Down reaches first)
    for (var j = 0; j < 3 && _node != here; j++) {
      await Bed.down(t);
    }
    expect(_node, here, reason: 'Down comes back to it');
  }
  return met;
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets("Anime's filters: tag relevance and both ends of Episodes, Episode length and Average score are stops a remote steps and leaves", (
    t,
  ) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    expect(find.byType(AnimeFilters), findsOneWidget);
    // (pick a tag so the tag relevance slider shows)
    await t.enterText(find.descendant(of: find.byType(AnimeFilters), matching: find.byType(TextField)), 'Magic');
    await Bed.settle(t, rounds: 3);
    await pressOn(t, find.descendant(of: find.byType(AnimeFilters), matching: find.widgetWithText(Pressable, 'Magic')));
    expect(find.byType(DpadSlider), findsNWidgets(7), reason: 'tag relevance, and a From and a To for each of the three ranges');
    await Bed.focus(t, find.descendant(of: find.byType(AnimeFilters), matching: find.widgetWithText(Pressable, 'Magic')));
    final met = await _walk(t, pictures: 'filter_sliders/anime');
    expect(met, [(100.0, 5.0), (150.0, 1.0), (150.0, 1.0), (170.0, 5.0), (170.0, 5.0), (100.0, 5.0), (100.0, 5.0)]);

    // From can't pass To: To comes along.
    final episodesTo = find.byType(DpadSlider).at(2);
    await Bed.focus(t, episodesTo);
    await Bed.left(t, times: 140);
    expect(t.widget<DpadSlider>(episodesTo).value, 10);
    await Bed.up(t);
    expect(_slider?.max, 150, reason: 'Up from To is From');
    await Bed.right(t, times: 12);
    expect(_slider?.value, 12);
    expect(t.widget<DpadSlider>(episodesTo).value, 12, reason: 'From pushed To along');
    expect(find.text('12–12'), findsOneWidget);
    await Bed.picture(t, 'filter_sliders/anime/episodes_12');
  }, variant: tv);

  testWidgets("Discover's filters: the rating's From and To are stops a remote steps and leaves", (t) async {
    await Bed.pumpShell(t);
    await Bed.push(t, const DiscoverPage());
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    expect(find.byType(DpadSlider), findsNWidgets(2));
    final met = await _walk(t, pictures: 'filter_sliders/discover');
    expect(met, [(10.0, .5), (10.0, .5)]);

    final to = find.byType(DpadSlider).at(1);
    await Bed.focus(t, to);
    await Bed.left(t, times: 4);
    expect(t.widget<DpadSlider>(to).value, 8);
    expect(find.text('8.0'), findsOneWidget);
    await Bed.picture(t, 'filter_sliders/discover/to_8');
  }, variant: tv);
}
