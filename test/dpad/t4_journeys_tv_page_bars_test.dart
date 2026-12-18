import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/nav.dart' show openDiscover;
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/discover.dart' show DiscoverQuery, MediaType;
import 'package:vyse_tv/data/catalog/meta_addons.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';
import 'package:vyse_tv/widgets/section_chrome.dart' show VyseSearchField;
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_addons.dart';
import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  // Every browsing page on a TV has the same two rows under its header: the search box with the page's buttons,
  // then its tabs at full width.
  for (final section in ['movies', 'tv', 'anime', 'list']) {
    testWidgets('on a TV, $section has the search box and buttons in one row and the tabs at full width under it', (t) async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, section);
      await Bed.settle(t, rounds: 5);

      final box = t.getRect(find.byType(VyseSearchField).last);
      final tabs = t.getRect(find.byType(TvTabRow).last);
      expect(tabs.top, greaterThanOrEqualTo(box.bottom), reason: 'the tabs are under the search box');
      expect(tabs.left, moreOrLessEquals(box.left, epsilon: 20), reason: 'and start where it does');
      expect(tabs.width, greaterThan(box.width * 2.5), reason: 'and have the full width');

      final buttons = [
        for (final e in find.byType(TvButton).evaluate())
          if ((t.getRect(find.byWidget(e.widget)).center.dy - box.center.dy).abs() < 12) t.getRect(find.byWidget(e.widget)),
      ];
      expect(buttons, isNotEmpty, reason: "the page's buttons share the search box's row");
      for (final b in buttons) {
        expect(b.left, greaterThan(box.right), reason: 'right of the search box');
      }
    }, variant: tv);
  }

  testWidgets("on a TV, TV shows' sources sit at the header's right, as My List's Can't decide? does", (t) async {
    // (an addon with a series catalog gives TV shows a second source to pick)
    final was = Bed.http.route;
    Bed.http.route = (m, u) => fakeAddons(m, u) ?? was(m, u);
    MetaAddons.debugReset();
    Addons.list.value = Addons.withBuiltIns([Addon.fromManifest(lanternUrl, lanternManifest)]);
    addTearDown(() {
      Bed.http.route = was;
      Addons.list.value = const [];
      AppSettings.addons.value = '[]';
      MetaAddons.debugReset();
    });
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'tv');
    await Bed.settle(t, rounds: 5);
    final rows = find.byType(TvTabRow);
    expect(rows, findsNWidgets(2), reason: 'the sources and the sorts');
    final sources = t.getRect(rows.first);
    final box = t.getRect(find.byType(VyseSearchField).last);
    final title = t.getRect(find.text('TV Shows').first);
    expect(sources.bottom, lessThanOrEqualTo(box.top), reason: 'above the search box');
    expect(sources.left, greaterThan(title.right), reason: 'beside the title, not a row of their own');
    final filters = t.getRect(find.widgetWithText(TvButton, 'Filters'));
    expect(sources.right - 8, moreOrLessEquals(filters.right, epsilon: 2), reason: 'their last tab ends where Filters does');
  }, variant: tv);

  testWidgets('on a TV, a browsing page opened over another has no Back link: the remote goes back', (t) async {
    await Bed.pumpShell(t);
    unawaited(openDiscover(t.element(find.byType(Scaffold).first), title: 'Pushed', query: const DiscoverQuery(type: MediaType.tv)));
    await Bed.settle(t, rounds: 5);
    expect(find.text('Pushed'), findsWidgets);
    expect(find.text('Back'), findsNothing);
    await Bed.back(t);
    expect(find.text('Pushed'), findsNothing, reason: "the remote's Back leaves it");
  }, variant: tv);

  testWidgets("on a TV, My List's header is plain, with Can't decide? as an outlined TV button", (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 5);
    Finder inList(Finder f) => find.descendant(of: find.byType(MyListPage), matching: f);

    expect(inList(find.widgetWithText(TvButton, "Can't decide?")), findsOneWidget);
    expect(inList(find.byIcon(Icons.bookmark_rounded)), findsNothing, reason: 'no icon badge');
    expect(inList(find.byType(ImageFiltered)), findsNothing,
        reason: 'no blurred backdrop');
    expect(inList(find.byType(ShaderMask)), findsNothing, reason: 'no backdrop wash');
  }, variant: tv);
}
