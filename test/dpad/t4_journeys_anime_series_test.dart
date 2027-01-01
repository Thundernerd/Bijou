// Saving one AniList season of an anime offers the whole TMDB series (BIJO-4): Shangri-La Frontier's
// seasons 1, 2 and 3 are three AniList entries and one TMDB show, tv/205050. On a TV and a phone.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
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
  setUpAll(() => Bed.boot(as: TargetPlatform.android, route: (method, uri) => seriesRoute(method, uri, () => Bed.http.bodies.last.$2)));
  final both = OnScreens(const [Screens.tv, Screens.phone]);
  // The offer also on a 320-wide phone: there its buttons stack full width and must not wrap mid-label.
  final offerScreens = OnScreens(const [Screens.tv, Screens.phone, Screen('small', Size(320, 568))]);
  final tv = OnScreens(const [Screens.tv]);
  final phone = OnScreens(const [Screens.phone]);
  bool onTv() => OnScreens.current == Screens.tv;

  setUp(() {
    MyList.removeAll({...MyList.saved.value});
    AnimeSeriesLookup.debugReset();
    AnimeTmdb.debugReset();
    // (futures cached by an earlier test wait on that test's clock, which no longer runs)
    AniList.debugResetDetails();
    AnimeExtras.debugReset();
    Bed.http.delay = null;
  });

  Future<void> open(WidgetTester t, int id) async {
    TvDetectionService.debugReset();
    if (onTv()) await t.runAsync(() => TvDetectionService.getInstance(forceTv: true));
    addTearDown(TvDetectionService.debugReset);
    await Bed.pumpShell(t);
    await Bed.push(t, AnimeDetailsPage(anime: seriesCard(id)));
    await Bed.settle(t, rounds: 4);
  }

  Finder save() => find.text('Save');
  Finder dialog() => find.byType(SeriesOfferDialog);
  Media season(int id) => seriesCard(id).media;

  /// Opens [id]'s page and presses Save (on a TV with the remote, from Play), the series answer held back for a moment.
  Future<void> pressSave(WidgetTester t, int id) async {
    await open(t, id);
    Bed.http.delay = (uri) => uri.path == '/3/tv/$slfShow' ? const Duration(seconds: 3) : Duration.zero;
    if (onTv()) {
      await Bed.dpadMode(t);
      expect(Bed.focused(), contains("'Play'"));
      await Bed.right(t);
      expect(Bed.focused(), contains("'Save'"));
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
    } else {
      await t.ensureVisible(save()); // (below the fold on the 568-tall phone)
      await t.pump();
      await t.tap(save());
    }
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> untilDialog(WidgetTester t) async {
    await Bed.settle(t, rounds: 14);
    expect(dialog(), findsOneWidget);
  }

  testWidgets('Save on season 3 checks, then offers the whole series', (t) async {
    await pressSave(t, slf3);
    expect(find.text('Checking…'), findsOneWidget);
    if (onTv()) expect(Bed.focused(), contains('Checking'), reason: 'the ring stays on the button while it looks');
    await Bed.picture(t, 'anime_series/checking');

    await untilDialog(t);
    expect(find.text('Save the whole series?'), findsOneWidget);
    expect(find.text('Shangri-La Frontier'), findsWidgets);
    expect(find.text('2023  ·  2 seasons'), findsOneWidget);
    expect(find.textContaining('is one season of', findRichText: true), findsOneWidget);
    expect(find.text('Save'), findsWidgets, reason: 'the button is back to Save before the dialog opens');
    await Bed.picture(t, 'anime_series/offer');
    if (!onTv()) {
      for (final label in const ['Save series', 'Save this season only', 'Cancel']) {
        final text = t.renderObject<RenderParagraph>(find.descendant(of: dialog(), matching: find.text(label)));
        expect(text.didExceedMaxLines, isFalse, reason: '$label fits on its button');
        expect(text.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length)).map((b) => b.top).toSet(), hasLength(1), reason: '$label stays on one line');
      }
    }
    if (onTv()) {
      expect(Bed.focused(), contains("'Save series'"), reason: 'focus starts on the primary action');
      await Bed.left(t);
      expect(Bed.focused(), contains("'Save this season only'"));
      await Bed.left(t);
      expect(Bed.focused(), contains("'Cancel'"));
      await Bed.right(t, times: 2);
      expect(Bed.focused(), contains("'Save series'"));
    }
    Navigator.of(t.element(dialog())).pop();
    await Bed.settle(t, rounds: 2);
  }, variant: offerScreens);

  testWidgets('Save series saves the TMDB show, not the season', (t) async {
    await pressSave(t, slf3);
    await untilDialog(t);
    await t.tap(find.text('Save series'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(MyList.saved.value, contains('tv/$slfShow'));
    expect(MyList.saved.value, isNot(contains('anime/$slf3')));
    expect(find.text('Saved Shangri-La Frontier to My List'), findsOneWidget);
    expect(dialog(), findsNothing);
    expect(save(), findsOneWidget, reason: 'the season itself is not in the list');
    await Bed.picture(t, 'anime_series/saved_series');
    await Bed.settle(t, rounds: 8);
  }, variant: both);

  testWidgets('Save this season only saves the AniList season as before', (t) async {
    await pressSave(t, slf3);
    await untilDialog(t);
    await t.tap(find.text('Save this season only'));
    await Bed.settle(t, rounds: 2);
    expect(MyList.saved.value, contains('anime/$slf3'));
    expect(MyList.saved.value, isNot(contains('tv/$slfShow')));
    expect(find.text('Saved'), findsOneWidget);
  }, variant: both);

  testWidgets('Cancel, Back and a tap outside save nothing and leave the page open', (t) async {
    final before = {...MyList.saved.value};
    await pressSave(t, slf3);
    await untilDialog(t);
    if (onTv()) {
      await Bed.left(t, times: 2);
      expect(Bed.focused(), contains("'Cancel'"));
      await Bed.ok(t);
    } else {
      await t.tap(find.text('Cancel'));
      await Bed.settle(t, rounds: 2);
    }
    expect(dialog(), findsNothing);
    expect(MyList.saved.value, before);
    if (onTv()) expect(Bed.focused(), contains("'Save'"), reason: 'focus comes back to Save');

    if (onTv()) {
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
    } else {
      await t.tap(save());
    }
    await untilDialog(t);
    if (onTv()) {
      await Bed.back(t);
    } else {
      await t.tapAt(const Offset(5, 5));
      await Bed.settle(t, rounds: 4);
    }
    expect(dialog(), findsNothing);
    expect(MyList.saved.value, before);
    expect(find.byType(AnimeDetailsPage), findsOneWidget, reason: 'only the dialog closed');
    if (onTv()) expect(Bed.focused(), contains("'Save'"), reason: 'focus comes back to Save');
  }, variant: both);

  testWidgets('with the series already saved, each season says so and can still be added', (t) async {
    TrackerHub.myListAdd(const Media(id: slfShow, title: 'Shangri-La Frontier', isTv: true));
    for (final id in const [slf1, slf2, slf3]) {
      await pressSave(t, id);
      await untilDialog(t);
      expect(find.text('Shangri-La Frontier is already in My List'), findsOneWidget, reason: 'for $id');
      expect(find.text('Save this season only'), findsNothing);
      if (onTv()) expect(Bed.focused(), contains("'Cancel'"), reason: 'focus starts on Cancel');
      if (id == slf3) await Bed.picture(t, 'anime_series/already_saved');
      await t.tap(find.text('Save this season too'));
      await Bed.settle(t, rounds: 2);
      expect(MyList.saved.value, containsAll(['tv/$slfShow', 'anime/$id']));
    }
  }, variant: tv);

  testWidgets('seasons 1 and 2 find the same series', (t) async {
    for (final id in const [slf1, slf2]) {
      AnimeSeriesLookup.debugReset();
      await pressSave(t, id);
      await untilDialog(t);
      expect(find.text('Save the whole series?'), findsOneWidget);
      await t.tap(find.text('Save series'));
      await Bed.settle(t, rounds: 8);
      expect(MyList.saved.value, contains('tv/$slfShow'));
      expect(MyList.saved.value, isNot(contains('anime/$id')));
      MyList.removeAll({'tv/$slfShow'});
    }
  }, variant: phone);

  testWidgets('a standalone show and a film save at once, with no dialog', (t) async {
    for (final id in const [standalone, film]) {
      await open(t, id);
      final asked = Bed.http.seen.length;
      await t.tap(save());
      await t.pump();
      expect(MyList.saved.value, contains('anime/$id'), reason: 'saved on the tap itself');
      expect(find.text('Checking…'), findsNothing);
      await Bed.settle(t, rounds: 4);
      expect(dialog(), findsNothing);
      expect(Bed.http.seen.skip(asked).where((r) => r.contains('ani.zip') || r.contains('graphql')), isEmpty, reason: 'nothing asked for $id');
    }
  }, variant: both);

  testWidgets('a lookup that fails saves the season, with no dialog and no error', (t) async {
    await open(t, failing);
    await t.tap(save());
    await Bed.settle(t, rounds: 8);
    expect(MyList.saved.value, contains('anime/$failing'));
    expect(dialog(), findsNothing);
    expect(find.textContaining('My List'), findsNothing, reason: 'no toast');
    expect(t.takeException(), isNull);
  }, variant: phone);

  testWidgets('a lookup that takes longer than 8 s saves the season, with no dialog', (t) async {
    await open(t, slow);
    Bed.http.delay = (uri) => uri.host == 'api.ani.zip' && uri.queryParameters['anilist_id'] == '$slowPrequel' ? const Duration(seconds: 30) : Duration.zero;
    await t.tap(save());
    await t.pump();
    expect(find.text('Checking…'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(MyList.saved.value, isNot(contains('anime/$slow')), reason: 'still looking at 7 s');
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(MyList.saved.value, contains('anime/$slow'));
    expect(find.text('Saved'), findsOneWidget);
    expect(dialog(), findsNothing);
    await t.pump(const Duration(seconds: 30));
    await Bed.settle(t, rounds: 2);
    expect(dialog(), findsNothing, reason: 'the late answer opens nothing');
  }, variant: phone);

  testWidgets('a second press while it checks opens one dialog and asks once', (t) async {
    final asked = Bed.http.seen.length;
    await pressSave(t, slf3);
    expect(find.text('Checking…'), findsOneWidget);
    await t.tap(find.text('Checking…'));
    await t.pump(const Duration(milliseconds: 300));
    await untilDialog(t);
    expect(Bed.http.seen.skip(asked).where((r) => r.contains('/3/tv/$slfShow?') || r.endsWith('/3/tv/$slfShow')), hasLength(1));
    Navigator.of(t.element(dialog())).pop();
    await Bed.settle(t, rounds: 2);
    expect(dialog(), findsNothing);
  }, variant: phone);

  testWidgets('Saved removes the season with no lookup', (t) async {
    TrackerHub.myListAdd(season(slf3));
    await open(t, slf3);
    final asked = Bed.http.seen.length;
    await t.tap(find.text('Saved'));
    await Bed.settle(t, rounds: 2);
    expect(MyList.saved.value, isNot(contains('anime/$slf3')));
    expect(dialog(), findsNothing);
    expect(Bed.http.seen.skip(asked).where((r) => r.contains('ani.zip') || r.contains('graphql') || r.contains('/3/tv/')), isEmpty);
  }, variant: phone);
}
