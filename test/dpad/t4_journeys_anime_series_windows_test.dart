// The series offer of BIJO-4 on Windows: the classic look's Save button while it checks, the dialog, and
// Escape, which closes only the dialog (Escape on an anime's page otherwise leaves the page).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_series.dart';
import 'package:vyse_tv/data/anime/anime_tmdb.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/trackers/tracker_hub.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/widgets/dialogs/series_offer.dart';

import 'bed/anime_series_fakes.dart';
import 'harness.dart';

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows, route: (method, uri) => seriesRoute(method, uri, () => Bed.http.bodies.last.$2)));
  final desktop = OnScreens(const [Screens.desktop]);

  setUp(() {
    MyList.removeAll({...MyList.saved.value});
    AnimeSeriesLookup.debugReset();
    AnimeTmdb.debugReset();
    // (futures cached by an earlier test wait on that test's clock, which no longer runs)
    AniList.debugResetDetails();
    AnimeExtras.debugReset();
    Bed.http.delay = null;
  });

  Finder dialog() => find.byType(SeriesOfferDialog);

  Future<void> pressSave(WidgetTester t, int id) async {
    await Bed.pumpShell(t);
    await Bed.push(t, AnimeDetailsPage(anime: seriesCard(id)));
    await Bed.settle(t, rounds: 4);
    Bed.http.delay = (uri) => uri.path == '/3/tv/$slfShow' ? const Duration(seconds: 3) : Duration.zero;
    await t.tap(find.text('Save'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Save checks, offers the series, and Escape closes only the dialog', (t) async {
    await pressSave(t, slf3);
    expect(find.text('Checking…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsWidgets, reason: 'the classic look spins in place of the heart');
    await Bed.picture(t, 'anime_series/desktop_checking');

    await Bed.settle(t, rounds: 14);
    expect(dialog(), findsOneWidget);
    expect(find.text('Save the whole series?'), findsOneWidget);
    expect(find.text('2023  ·  2 seasons'), findsOneWidget);
    await Bed.picture(t, 'anime_series/desktop_offer');

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await Bed.settle(t, rounds: 4);
    expect(dialog(), findsNothing);
    expect(find.byType(AnimeDetailsPage), findsOneWidget, reason: 'Escape closed the dialog, not the page');
    expect(MyList.saved.value, isNot(contains('anime/$slf3')));
    expect(MyList.saved.value, isNot(contains('tv/$slfShow')));
  }, variant: desktop);

  testWidgets('with the series saved, the dialog says so', (t) async {
    TrackerHub.myListAdd(const Media(id: slfShow, title: 'Shangri-La Frontier', isTv: true));
    await pressSave(t, slf2);
    await Bed.settle(t, rounds: 14);
    expect(find.text('Shangri-La Frontier is already in My List'), findsOneWidget);
    await Bed.picture(t, 'anime_series/desktop_already_saved');
    await t.tap(find.text('Save this season too'));
    await Bed.settle(t, rounds: 2);
    expect(MyList.saved.value, containsAll(['tv/$slfShow', 'anime/$slf2']));
    expect(find.text('Saved'), findsOneWidget);
  }, variant: desktop);
}
