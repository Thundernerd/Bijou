import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anime_season.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/trackers/rate_gate.dart' show aniListGate;
import 'package:vyse_tv/screens/anime/anime_page.dart';
import 'package:vyse_tv/widgets/media_rows.dart' show OutlineCard;
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_anilist.dart' show lastAniListBrowse;
import 'harness.dart';

// The Anime tab's Seasonal view with a remote, at 100 % and at 130 %. Today is pinned to 31 Dec 2026: the last day of
// Fall, so the first Next (Winter 2027) is already as far as Next goes.

Map<String, Object?> get _asked => lastAniListBrowse(Bed.http.bodies);

bool get _onCard => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<OutlineCard>() != null;

/// Whether the ring is on the navbar's entry for [id] (keyed by it; on a TV it is named by its glyph).
bool _onRailEntry(String id) {
  var found = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
    found = e.widget.key == ValueKey(id);
    return !found;
  });
  return found;
}

Finder _label(String season) => find.descendant(of: find.byType(AnimePage), matching: find.text(season));

Future<void> _until(WidgetTester t, Future<void> Function(WidgetTester) press, String stop, {int times = 8}) async {
  for (var i = 0; i < times && !Bed.focused().contains(stop); i++) {
    await press(t);
    expect(Bed.focusInView(), isTrue, reason: 'the ring (${Bed.focused()}) is in view');
  }
  expect(Bed.focused(), contains(stop));
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  setUp(() {
    AnimeSeason.clock = () => DateTime(2026, 12, 31);
    aniListGate.limitFromServer = 1000; // (the gate counts real time; the walk asks often within a real minute)
    AppSettings.animeView.set('browse');
  });
  tearDown(() {
    AnimeSeason.clock = DateTime.now;
    aniListGate.limitFromServer = null;
    AppSettings.animeView.set('browse'); // (persisted and static: it would open every later Anime test on Seasonal)
    AppSettings.uiScale.set(100);
  });
  final tv = OnScreens([Screens.tv]);

  for (final scale in [100, 130]) {
    testWidgets('at $scale%, a remote switches to Seasonal, steps a season and comes back to this one, focus never lost', (t) async {
      AppSettings.uiScale.set(scale);
      final overflows = await Bed.overflows(() async {
        await Bed.pumpShell(t);
        await Bed.openSection(t, 'anime');
        await Bed.settle(t, rounds: 5);
        await Bed.dpadMode(t);
        await Bed.settle(t, rounds: 3);
        expect(Bed.focused(), contains("'Trending'"), reason: 'Browse still starts on its sort, not on the views');
        expect(find.byType(TvTabRow), findsNWidgets(2), reason: 'the views and the sorts');
        if (scale == 130) {
          final views = t.getRect(find.byType(TvTabRow).first);
          final filters = t.getRect(find.widgetWithText(TvButton, 'Filters'));
          // (a tab's own gap after it, 8 scaled, is past the edge)
          expect(views.right - 8 * scale / 100, moreOrLessEquals(filters.right, epsilon: 1), reason: 'the views end where Filters does');
        }
        await Bed.picture(t, 'anime_seasonal/tv_${scale}_browse');

        // Up to the views, and OK on Seasonal
        await _until(t, Bed.up, '_ViewSwitch');
        await _until(t, Bed.right, "'Seasonal'", times: 2);
        await Bed.ok(t);
        await Bed.settle(t, rounds: 4);
        expect(Bed.focused(), contains("'Seasonal'"), reason: 'the ring stays on Seasonal');
        expect(_label('Fall 2026'), findsWidgets, reason: 'the stepper shows this season');
        expect(find.textContaining('Fall 2026  ·  From AniList'), findsOneWidget);
        expect((_asked['season'], _asked['seasonYear']), ('FALL', 2026));
        await Bed.picture(t, 'anime_seasonal/tv_${scale}_seasonal');

        // Down to Next, OK: Winter 2027 is as far as it goes, so the ring moves to Previous
        await _until(t, Bed.down, "'Next season'", times: 1);
        await Bed.ok(t);
        await Bed.settle(t, rounds: 4);
        expect(_label('Winter 2027'), findsWidgets);
        expect((_asked['season'], _asked['seasonYear']), ('WINTER', 2027));
        expect(Bed.focused(), contains("'Previous season'"), reason: 'Next is off at its limit: the ring went to Previous');
        expect(Bed.focusInView(), isTrue);
        await Bed.picture(t, 'anime_seasonal/tv_${scale}_winter');

        // This season comes back, left of the arrows, and goes once pressed: the ring moves to Next
        await _until(t, Bed.left, "'This season'", times: 3);
        await Bed.ok(t);
        await Bed.settle(t, rounds: 4);
        expect(_label('Fall 2026'), findsWidgets);
        expect(find.widgetWithText(TvButton, 'This season'), findsNothing);
        expect(Bed.focused(), contains("'Next season'"), reason: 'This season went: the ring is on Next');

        // Down past the search and Filters to the sorts (Popular here), then the cards
        await _until(t, Bed.down, "'Popular'", times: 4);
        for (var i = 0; i < 4 && !_onCard; i++) {
          await Bed.down(t);
        }
        expect(_onCard, isTrue, reason: 'Down from the sorts reaches the cards');
        expect(Bed.focusInView(), isTrue);

        // Back: from the page to the navbar, as on the Anime tab before
        await Bed.back(t);
        expect(Bed.focused(), contains('_RailItem in SideRail'));
        expect(_onRailEntry('anime'), isTrue, reason: "on the navbar's Anime");
        expect(find.byType(AnimePage), findsOneWidget);
      });
      expect(overflows, isEmpty);
    }, variant: tv);
  }
}
