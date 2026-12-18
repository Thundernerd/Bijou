import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/anime/anime_filters.dart';
import 'package:vyse_tv/screens/anime/anime_page.dart';
import 'package:vyse_tv/screens/discover/discover_page.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/media_rows.dart' show OutlineCard;
import 'package:vyse_tv/widgets/tv.dart' show TvButton;

import 'bed/phase6_pages.dart' show pressOn;
import 'harness.dart';

String _pic(String name) => 'minors/anime_discover/after_$name';

FocusNode? get _node => FocusManager.instance.primaryFocus;

bool get _onCard => _node?.context?.findAncestorWidgetOfExactType<OutlineCard>() != null;

bool get _inTextField => _node?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

TextField _searchField(WidgetTester t) => t.widget<TextField>(find.descendant(of: find.byType(AnimePage), matching: find.byType(TextField)).first);

/// Types [text] in the search box in Anime's bar and searches for it.
Future<void> _openSearch(WidgetTester t, String text) async {
  final box = find.descendant(of: find.byType(AnimePage), matching: find.byType(TextField)).first;
  await Bed.dpadMode(t);
  t.widget<EditableText>(find.descendant(of: box, matching: find.byType(EditableText))).focusNode.requestFocus();
  await Bed.settle(t, rounds: 3);
  expect(_inTextField, isTrue, reason: 'the search box is a stop in the bar');
  await t.enterText(box, text);
  await t.testTextInput.receiveAction(TextInputAction.search);
  await Bed.settle(t, rounds: 4);
}

/// Answers AniList's browse with nothing at all.
FakeRoute _anilistEmpty(FakeRoute was) => (m, u) => u.host == 'graphql.anilist.co'
    ? FakeReply.json({
        'data': {
          'Page': {'pageInfo': {'total': 0, 'hasNextPage': false}, 'media': <Object>[]},
        },
      })
    : was(m, u);

/// With a card under the ring, the gaps from the focused card to the next one on its right and to the one below it.
Future<(double, double)> _gaps(WidgetTester t) async {
  for (var i = 0; i < 6 && !_onCard; i++) {
    await Bed.down(t);
  }
  expect(_onCard, isTrue, reason: 'Down from the bars reaches the first row of cards');
  await Bed.settle(t, rounds: 2);
  final focused = _node!.rect;
  final cards = [for (final e in find.byType(OutlineCard).evaluate()) t.getRect(find.byWidget(e.widget))];
  final right = cards.where((r) => (r.top - focused.top).abs() < 1 && r.left > focused.left).reduce((a, b) => a.left < b.left ? a : b);
  final below = cards.where((r) => (r.left - focused.left).abs() < 1 && r.top > focused.top).reduce((a, b) => a.top < b.top ? a : b);
  return (right.left - focused.right, below.top - focused.bottom);
}

/// The font features on the TV Show button's label.
List<FontFeature>? _showFigures(WidgetTester t) =>
    t.widget<Text>(find.descendant(of: find.byType(TvButton), matching: find.textContaining('Show ')).last).style?.fontFeatures;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets("Anime: on a TV its search box is in the bar, as Discover's is; Back with something typed clears it", (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    expect(find.byTooltip('Search anime'), findsNothing, reason: 'no round search button in the header');
    Bed.http.seen.clear();
    await _openSearch(t, 'Frieren');
    expect(Bed.http.seen.where((r) => r.contains('anilist')), isNotEmpty, reason: 'Anime searched for it');
    _searchField(t).focusNode!.requestFocus();
    await Bed.settle(t, rounds: 3);
    await Bed.back(t);
    await Bed.picture(t, _pic('anime_search_after_back'));
    expect(_searchField(t).controller!.text, isEmpty, reason: 'Back clears the box, as in Discover');
  }, variant: tv);

  testWidgets('Anime: with only a search to blame, the empty page offers Clear search, which clears it', (t) async {
    final was = Bed.http.route;
    addTearDown(() => Bed.http.route = was);
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    await Bed.dpadMode(t);
    Bed.http.route = _anilistEmpty(was);
    await _openSearch(t, 'zzz');
    await Bed.picture(t, _pic('anime_search_empty'));
    expect(find.text('Nothing matches'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing, reason: 'there are no filters to clear');
    expect(find.text('Clear search'), findsOneWidget);
    Bed.http.route = was;
    await t.tap(find.text('Clear search'));
    await Bed.settle(t, rounds: 4);
    expect(_searchField(t).controller!.text, isEmpty, reason: 'Clear search empties the box');
    expect(find.text('Nothing matches'), findsNothing, reason: 'and the titles come back');
  }, variant: tv);

  testWidgets("Anime filters: on a TV the tag hint speaks of OK, and the focused tag's description shows under the tags", (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    expect(find.byType(AnimeFilters), findsOneWidget);
    expect(find.text('OK once to include, twice to exclude'), findsOneWidget);
    expect(find.textContaining('Tap once'), findsNothing);
    await t.enterText(find.descendant(of: find.byType(AnimeFilters), matching: find.byType(TextField)), 'e');
    await Bed.settle(t, rounds: 3);
    expect(find.text('A made-up tag.'), findsNothing, reason: 'nothing under the ring, no caption');
    await Bed.focus(t, find.descendant(of: find.byType(AnimeFilters), matching: find.widgetWithText(Pressable, 'Coming of Age')));
    expect(find.text('A made-up tag.'), findsOneWidget, reason: "the focused tag's description is a caption");
    await Bed.picture(t, _pic('anime_sheet_tag_caption'));
    await Bed.ok(t);
    await Bed.focus(t, find.descendant(of: find.byType(AnimeFilters), matching: find.widgetWithText(Pressable, 'Action')));
    await Bed.ok(t);
    await Bed.picture(t, _pic('anime_sheet_genre_on'));
    // (the sheet's Show button keeps 27 or more from the bottom edge)
    final show = t.getRect(find.ancestor(of: find.textContaining('Show '), matching: find.byType(Pressable)).last);
    debugPrint('Show button bottom gap: ${540 - show.bottom}');
    expect(_showFigures(t), contains(const FontFeature.tabularFigures()), reason: "the Show button's count keeps one width per digit");
    expect(540 - show.bottom, greaterThanOrEqualTo(27));
    await Bed.back(t);
    await Bed.settle(t, rounds: 3);
    await Bed.picture(t, _pic('anime_pills'));
    for (final label in ['Action', 'Coming of Age']) {
      final pill = find.ancestor(of: find.text(label), matching: find.byType(AnimatedContainer)).first;
      expect(t.getSize(pill).height, greaterThanOrEqualTo(32), reason: 'the $label pill is 32 tall or more');
    }
  }, variant: tv);

  testWidgets('Discover filters: the sheet opens on the type in use, and a focused streaming service is named', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'movies');
    await Bed.settle(t, rounds: 5);
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    debugPrint('sheet lands on ${Bed.focused()}');
    await Bed.picture(t, _pic('discover_sheet_open'));
    expect(Bed.focused(), contains("'Movies'"), reason: 'Movies is the type in use');
    final show = t.getRect(find.ancestor(of: find.textContaining('Show '), matching: find.byType(Pressable)).last);
    debugPrint('Show button bottom gap: ${540 - show.bottom}');
    expect(_showFigures(t), contains(const FontFeature.tabularFigures()), reason: "the Show button's count keeps one width per digit");
    expect(540 - show.bottom, greaterThanOrEqualTo(27));
    final tile = find.descendant(of: find.byType(BottomSheet), matching: find.byWidgetPredicate((w) => w is Pressable && w.tooltip != null && w.tooltip!.isNotEmpty));
    expect(tile, findsWidgets);
    final name = t.widget<Pressable>(tile.first).tooltip!;
    await Bed.focus(t, tile.first);
    await t.ensureVisible(tile.first);
    await Bed.settle(t, rounds: 2);
    expect(find.text(name), findsOneWidget, reason: 'the focused logo is named under the tiles');
    await Bed.picture(t, _pic('discover_sheet_provider_caption'));
  }, variant: tv);

  testWidgets('Discover filters: a year menu opens on the year chosen', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'movies');
    await Bed.settle(t, rounds: 5);
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    await pressOn(t, find.widgetWithText(Pressable, '2000s'));
    await pressOn(t, find.widgetWithText(Pressable, '2000'));
    debugPrint('year menu opens on ${Bed.focused()}');
    await Bed.picture(t, _pic('discover_year_menu'));
    expect(Bed.focused(), contains("'2000'"), reason: 'the From menu starts on 2000, not on Any');
    expect(Bed.focusInView(), isTrue);
  }, variant: tv);

  testWidgets("Discover filters: streaming services that couldn't load say so, with a Retry that loads them", (t) async {
    final was = discoverProviders;
    addTearDown(() => discoverProviders = was);
    discoverProviders = () => Future<List<WatchProvider>>.error(Exception('offline'));
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'movies');
    await Bed.settle(t, rounds: 5);
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    final retry = find.widgetWithText(Pressable, 'Retry');
    await t.ensureVisible(retry);
    await Bed.settle(t, rounds: 2);
    expect(find.text("Couldn't load the streaming services"), findsOneWidget, reason: 'no skeleton forever');
    expect(retry, findsOneWidget);
    await Bed.picture(t, _pic('discover_providers_failed'));
    // (an answer already in hand: one first asked for inside a test may not arrive on its clock)
    discoverProviders = () async => const [WatchProvider(8, 'Netflix', '/netflix.png'), WatchProvider(9, 'Prime Video', '/prime.png')];
    await Bed.focus(t, retry);
    debugPrint('on Retry: ${Bed.focused()}');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(retry, findsNothing);
    expect(find.byWidgetPredicate((w) => w is Pressable && w.tooltip == 'Netflix'), findsOneWidget, reason: 'Retry loads the services');
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Pressable>()?.tooltip, 'Netflix',
        reason: 'the ring moves from the Retry chip to the first service, not off to Show');
    debugPrint('after Retry: ${Bed.focused()}');
    await Bed.picture(t, _pic('discover_providers_retried'));
  }, variant: tv);

  testWidgets('Anime and Discover grids: a focused card keeps 16 or more from its neighbours', (t) async {
    for (final section in ['anime', 'movies']) {
      await Bed.pumpShell(t);
      await Bed.openSection(t, section);
      await Bed.settle(t, rounds: 5);
      await Bed.dpadMode(t);
      final (across, down) = await _gaps(t);
      debugPrint('$section: gap across $across, down $down');
      // (less a hair: a card's width needn't be a whole number, so a gap of exactly the 16 spacing can come out a
      // rounding error under it)
      expect(across, greaterThanOrEqualTo(16 - 1e-6), reason: '$section: the gap to the card on the right');
      expect(down, greaterThanOrEqualTo(16 - 1e-6), reason: '$section: the gap to the card below');
      await Bed.picture(t, _pic('${section}_grid_focused'));
    }
  }, variant: tv);
}
