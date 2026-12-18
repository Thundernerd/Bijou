import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/lean.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';
import 'package:vyse_tv/widgets/section_chrome.dart' show VyseSearchField;
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

Finder _inList(Finder f) => find.descendant(of: find.byType(MyListPage), matching: f);

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  tearDown(() => Lean.debugOn = null);
  final tv = OnScreens([Screens.tv]);

  // Lighter interface on and off: the bar is the same TV widgets either way, as Anime's and Discover's are.
  for (final lean in [false, true]) {
    testWidgets('on a TV, My List\'s bar is built as Anime\'s and Discover\'s are (lighter interface ${lean ? 'on' : 'off'})', (t) async {
      Lean.debugOn = lean;
      expect(PlatformDetector.isTV(), isTrue);
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'list');
      await Bed.settle(t, rounds: 4);

      expect(_inList(find.byType(TvTabRow)), findsOneWidget, reason: 'the filters are TV tabs');
      expect(_inList(find.byType(VyseSearchField)), findsOneWidget, reason: "Discover's search box");
      for (final label in ['Select', AppSettings.myListGrid.value ? 'Posters' : 'Rows']) {
        expect(_inList(find.widgetWithText(TvButton, label)), findsOneWidget, reason: '$label is an outlined TV button');
      }
      expect(_inList(find.descendant(of: find.byType(MenuAnchor), matching: find.byType(TvButton))), findsOneWidget,
          reason: 'the sort menu opens from a TV button');
    }, variant: tv);
  }

  testWidgets('on a TV, OK on the view button switches Posters and Rows', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'list');
    await Bed.settle(t, rounds: 4);
    await Bed.dpadMode(t);
    final was = AppSettings.myListGrid.value;
    final button = _inList(find.widgetWithText(TvButton, was ? 'Posters' : 'Rows'));
    await Bed.focus(t, button);
    await Bed.ok(t);
    expect(AppSettings.myListGrid.value, !was);
    expect(_inList(find.widgetWithText(TvButton, was ? 'Rows' : 'Posters')), findsOneWidget);
    AppSettings.myListGrid.set(was);
  }, variant: tv);
}
