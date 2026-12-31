import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/widgets/browse_header.dart';
import 'package:vyse_tv/widgets/section_chrome.dart' show VyseSearchField;
import 'package:vyse_tv/widgets/tv.dart' show TvButton, TvTabRow;

import 'harness.dart';

/// Where a browsing page's header and the rows under it sit, to compare one page with another.
typedef _Marks = ({
  double titleLeft,
  double titleTop,
  double subtitleTop,
  double searchLeft,
  double searchTop,
  double buttonsRight,
  double tabsTop,
  double gridTop,
});

const _sections = {'movies': 'Movies', 'tv': 'TV Shows', 'anime': 'Anime', 'list': 'My List'};

Future<_Marks> _measure(WidgetTester t, String id, String title) async {
  await Bed.openSection(t, id);
  await Bed.settle(t, rounds: 6);
  final header = find.byType(BrowseHeader);
  expect(header, findsOneWidget, reason: '$title has the shared header');
  final titleText = find.descendant(of: header, matching: find.text(title));
  // The subtitle is the header's other Text that isn't the title (the first in its row).
  final subtitle = find.descendant(of: header, matching: find.byType(Text)).evaluate().map((e) => e.widget as Text).firstWhere(
        (w) => w.data != title,
      );
  final search = find.byType(VyseSearchField);
  final searchRect = t.getRect(search);
  // The page's buttons at the right of the search box's row (Filters; Sort, Posters and Select).
  final buttons = [
    for (final e in find.byType(TvButton).evaluate())
      if ((t.getRect(find.byWidget(e.widget)).center.dy - searchRect.center.dy).abs() < 8) t.getRect(find.byWidget(e.widget)).right,
  ];
  final grid = t.renderObject<RenderSliver>(find.byType(SliverGrid).first);
  return (
    titleLeft: t.getRect(titleText).left,
    titleTop: t.getRect(titleText).top,
    subtitleTop: t.getRect(find.descendant(of: header, matching: find.byWidget(subtitle))).top,
    searchLeft: searchRect.left,
    searchTop: searchRect.top,
    buttonsRight: buttons.reduce((a, b) => a > b ? a : b),
    // (the last: a page may also have tabs in its header, as Anime has its views and TV Shows its sources)
    tabsTop: t.getRect(find.byType(TvTabRow).last).top,
    gridTop: grid.constraints.precedingScrollExtent,
  );
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });

  testWidgets('on a TV, Movies, TV Shows, Anime and My List put their header and rows at the same offsets', (t) async {
    AppSettings.myListGrid.set(true);
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    final marks = {for (final MapEntry(key: id, value: title) in _sections.entries) title: await _measure(t, id, title)};
    for (final MapEntry(key: title, value: m) in marks.entries) {
      debugPrint('$title: $m');
    }
    final movies = marks['Movies']!;
    expect(movies.searchTop - movies.subtitleTop, greaterThan(BrowseLayout.headerGap));
    for (final MapEntry(key: title, value: m) in marks.entries) {
      expect(m, movies, reason: "$title's header and rows sit where Movies' do");
    }
  }, variant: OnScreens([Screens.tv]));
}
