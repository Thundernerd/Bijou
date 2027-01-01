import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_season.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/trackers/rate_gate.dart' show aniListGate;
import 'package:vyse_tv/screens/anime/anime_filters.dart';
import 'package:vyse_tv/screens/anime/anime_page.dart';
import 'package:vyse_tv/widgets/browse_header.dart';

import 'bed/fake_anilist.dart' show fakeAniList, lastAniListBrowse;
import 'harness.dart';

// The Anime tab's Seasonal view, on a phone and a desktop. Today is pinned to 31 Dec 2026: the last day of Fall,
// whose next season (Winter 2027) is as far as Next goes.

Map<String, Object?> get _asked => lastAniListBrowse(Bed.http.bodies);

Finder get _page => find.byWidgetPredicate((w) => w is AnimePage && w.views);
Finder _onPage(Finder f) => find.descendant(of: _page, matching: f);
/// The header's subtitle (the line under the title).
String get _subtitleText => (find.descendant(of: find.descendant(of: _page, matching: find.byType(BrowseHeader)), matching: find.byType(Text)).evaluate().elementAt(1).widget as Text).data!;

/// Whether the subtitle is drawn whole (not cut with an ellipsis).
bool _subtitleWhole(WidgetTester t) => !t
    .renderObject<RenderParagraph>(find.descendant(of: find.descendant(of: _page, matching: find.byType(BrowseHeader)), matching: find.byType(RichText)).at(1))
    .didExceedMaxLines;

bool get _phone => OnScreens.current == Screens.phone;

/// What the subtitle reads in Seasonal on [season] (a phone has room for the season alone).
String _seasonLine(String season) => _phone ? season : '$season  ·  From AniList';

ScrollPosition _scroll(WidgetTester t) => t.state<ScrollableState>(_onPage(find.byType(Scrollable)).first).position;

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await Bed.settle(t, rounds: 4);
}

Future<void> _openFilters(WidgetTester t) async {
  await _tap(t, _onPage(find.text('Filters')));
  expect(find.byType(AnimeFilters), findsOneWidget);
}

Future<void> _closeFilters(WidgetTester t) async {
  await t.tap(find.textContaining(RegExp(r'^Show ')).last);
  await Bed.settle(t, rounds: 4);
  expect(find.byType(AnimeFilters), findsNothing);
}

Future<void> _pickFormatTv(WidgetTester t) async {
  final chip = find.descendant(of: find.byType(AnimeFilters), matching: find.text('TV'));
  await t.ensureVisible(chip);
  await t.pump();
  await t.tap(chip);
  await Bed.settle(t, rounds: 3);
}

/// The pill for a format in the active-filter row (not the chip in Filters).
Finder get _tvPill => _onPage(find.text('TV'));

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
  });
  setUp(() {
    AnimeSeason.clock = () => DateTime(2026, 12, 31);
    // (the gate counts real time: a walk that steps and filters asks more than 25 times within a real minute)
    aniListGate.limitFromServer = 1000;
    AppSettings.animeView.set('browse');
  });
  tearDown(() {
    AnimeSeason.clock = DateTime.now;
    aniListGate.limitFromServer = null;
    // (persisted and static: left on Seasonal, every later Anime test would open there)
    AppSettings.animeView.set('browse');
  });
  final screens = OnScreens([Screens.phone, Screens.desktop]);

  testWidgets('Seasonal: the switch, the stepper, its filters, each view keeping its own, and the view remembered', (t) async {
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'anime');
      await Bed.settle(t, rounds: 5);

      // Browse first, as before, with the switch beside it
      expect(_onPage(find.text('Browse')), findsOneWidget);
      expect(_onPage(find.text('Seasonal')), findsOneWidget);
      expect(_subtitleText, 'From AniList');
      expect(find.byTooltip('Previous season'), findsNothing, reason: 'no stepper in Browse');
      expect((_asked['sort']! as List).first, 'TRENDING_DESC');
      expect(_asked.keys, isNot(contains('season')));

      // Seasonal opens on this season, popular first
      await _tap(t, _onPage(find.text('Seasonal')));
      expect(_subtitleText, _seasonLine('Fall 2026'));
      expect(_subtitleWhole(t), isTrue, reason: 'the season is not cut');
      expect(_onPage(find.textContaining('titles')), findsWidgets, reason: 'the count shows as in Browse');
      expect(_onPage(find.text('This season')), findsNothing, reason: 'none on the current season');
      expect(_asked['season'], 'FALL');
      expect(_asked['seasonYear'], 2026);
      expect(_asked['isAdult'], false, reason: 'the adult switch is off');
      expect(_asked['sort'], ['POPULARITY_DESC']);
      expect(AppSettings.animeView.value, 'seasonal');
      await Bed.picture(t, 'anime_seasonal/fall');

      // Previous: Summer, from the top
      _scroll(t).jumpTo(40);
      await t.pump();
      await _tap(t, find.byTooltip('Previous season'));
      expect(_onPage(find.text('Summer 2026')), findsWidgets);
      expect(_subtitleText, startsWith('Summer 2026'));
      expect(_subtitleWhole(t), isTrue, reason: 'the season is not cut');
      expect(_asked['season'], 'SUMMER');
      expect(_asked['seasonYear'], 2026);
      expect(_scroll(t).pixels, 0, reason: 'a step scrolls the grid to the top');
      expect(_onPage(find.text('This season')), findsOneWidget);
      await Bed.picture(t, 'anime_seasonal/summer_this_season');

      // This season goes back to Fall, and goes
      await _tap(t, _onPage(find.text('This season')));
      expect(_onPage(find.text('Fall 2026')), findsWidgets);
      expect(_onPage(find.text('This season')), findsNothing);
      expect(_asked['season'], 'FALL');

      // Next: Winter 2027, across the year, and no further
      await _tap(t, find.byTooltip('Next season'));
      expect(_onPage(find.text('Winter 2027')), findsWidgets);
      expect((_asked['season'], _asked['seasonYear']), ('WINTER', 2027));
      final asks = Bed.http.bodies.length;
      await _tap(t, find.byTooltip('Next season'));
      expect(_onPage(find.text('Winter 2027')), findsWidgets, reason: 'Next does nothing on the season after this one');
      expect(Bed.http.bodies.length, asks, reason: 'and asks AniList nothing');

      // Filters: no season or year of their own; a format counts, and Clear all keeps the season
      await _openFilters(t);
      expect(find.descendant(of: find.byType(AnimeFilters), matching: find.text('Season')), findsNothing);
      expect(find.descendant(of: find.byType(AnimeFilters), matching: find.text('From any year')), findsNothing);
      expect(find.descendant(of: find.byType(AnimeFilters), matching: find.text('Airing status')), findsOneWidget);
      await _pickFormatTv(t);
      await _closeFilters(t);
      expect(_tvPill, findsOneWidget, reason: 'the format pill');
      expect(_onPage(find.text('1')), findsOneWidget, reason: 'Filters counts one');
      expect(_onPage(find.text('Winter')), findsNothing, reason: 'no season pill');
      expect(_onPage(find.text('2027')), findsNothing, reason: 'no year pill');
      expect(_asked['format_in'], ['TV']);
      expect(_asked['season'], 'WINTER');
      await _tap(t, _onPage(find.text('Clear all')));
      expect(_tvPill, findsNothing);
      expect(_onPage(find.text('Winter 2027')), findsWidgets, reason: 'Clear all leaves the season');
      expect((_asked['season'], _asked['seasonYear'], _asked['format_in']), ('WINTER', 2027, null));

      // Each view keeps its own search, sort and filters
      await _openFilters(t);
      await _pickFormatTv(t);
      await _closeFilters(t);
      await _tap(t, _onPage(find.text('Browse')));
      expect(_tvPill, findsNothing, reason: "Seasonal's format is not Browse's");
      expect((_asked['sort']! as List).first, 'TRENDING_DESC');
      expect(_asked.keys, isNot(contains('season')));
      expect(_asked.keys, isNot(contains('format_in')));
      await _tap(t, find.byTooltip('Search anime'));
      await t.enterText(_onPage(find.byType(TextField)), 'lantern');
      await Bed.settle(t, rounds: 4);
      expect(_asked['search'], 'lantern');
      await _tap(t, _onPage(find.text('Seasonal')));
      expect(_tvPill, findsOneWidget, reason: "Seasonal's format is back");
      expect(_onPage(find.text('Winter 2027')), findsWidgets, reason: 'and the season it was on');
      expect(_asked['search'], isNull, reason: "Browse's search is not Seasonal's");
      expect(_asked['season'], 'WINTER');
      expect(_asked['format_in'], ['TV']);
      await _tap(t, _onPage(find.text('Browse')));
      expect(t.widget<TextField>(_onPage(find.byType(TextField))).controller!.text, 'lantern', reason: "Browse's search is back");
      expect(_asked['search'], 'lantern');
      expect(_tvPill, findsNothing);
      await _tap(t, _onPage(find.text('Seasonal')));

      // Opened again, it is Seasonal, on this season
      expect(AppSettings.animeView.value, 'seasonal');
      await t.pumpWidget(const SizedBox());
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'anime');
      await Bed.settle(t, rounds: 5);
      expect(_subtitleText, _seasonLine('Fall 2026'), reason: 'the view is remembered; the season is not');
      expect(_asked['season'], 'FALL');

      // A genre page has no switch
      await Bed.push(t, AnimePage(title: 'Action', initial: AnimeQuery(genres: {'Action'})));
      await Bed.settle(t, rounds: 4);
      final genre = find.byWidgetPredicate((w) => w is AnimePage && !w.views);
      expect(genre, findsOneWidget);
      expect(find.descendant(of: genre, matching: find.text('Seasonal')), findsNothing);
      expect(find.byTooltip('Previous season'), findsNothing);
      expect(_asked['genre_in'], ['Action']);
      expect(_asked.keys, isNot(contains('season')));
    });
    expect(overflows, isEmpty);
  }, variant: screens);

  testWidgets('Seasonal: a season with nothing listed offers this season, and a failure offers Retry', (t) async {
    final was = Bed.http.route;
    addTearDown(() => Bed.http.route = was);
    var fail = false;
    Bed.http.route = (method, uri) {
      if (uri.host != 'graphql.anilist.co') return was(method, uri);
      if (fail) return const FakeReply(500, <int>[]);
      final data = fakeAniList();
      (data['data']! as Map<String, Object?>)['Page'] = {
        'pageInfo': {'total': 0, 'hasNextPage': false},
        'media': const <Object>[],
      };
      return FakeReply.json(data);
    };
    AppSettings.animeView.set('seasonal');
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'anime');
      await Bed.settle(t, rounds: 5);
      expect(_subtitleText, _seasonLine('Fall 2026'));
      expect(_onPage(find.text('Nothing listed for Fall 2026')), findsOneWidget);
      expect(_onPage(find.widgetWithText(TextButton, 'Reload')), findsOneWidget, reason: 'This season would do nothing on this season');

      await _tap(t, find.byTooltip('Next season'));
      expect(_onPage(find.text('Nothing listed for Winter 2027')), findsOneWidget);
      expect(_onPage(find.text("AniList hasn't listed anything for it yet.")), findsOneWidget);
      await Bed.picture(t, 'anime_seasonal/empty_next');
      await _tap(t, _onPage(find.widgetWithText(TextButton, 'This season')));
      expect(_onPage(find.text('Nothing listed for Fall 2026')), findsOneWidget);
      expect(_asked['season'], 'FALL');

      fail = true;
      await _tap(t, _onPage(find.widgetWithText(TextButton, 'Reload')));
      expect(_onPage(find.text("Couldn't reach AniList")), findsOneWidget);
      expect(_onPage(find.widgetWithText(TextButton, 'Retry')), findsOneWidget);
    });
    expect(overflows, isEmpty);
  }, variant: screens);
}
