import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/discover.dart';
import 'package:vyse_tv/screens/anime/anime_filters.dart';
import 'package:vyse_tv/screens/anime/anime_page.dart';
import 'package:vyse_tv/screens/discover/discover_page.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/media_rows.dart' show CardName, OutlineCard;

import 'bed/phase6_pages.dart' show pressOn;
import 'harness.dart';

/// `flutter test --dart-define=STAGE=before` keeps the pictures of the code before a change apart.
const _stage = String.fromEnvironment('STAGE', defaultValue: 'after');
String _pic(String name) => 'majors/anime_discover/${_stage}_$name';

/// Whether a progress bar on the page has its ticker running (one at no opacity still repaints every frame).
bool _barTicking(WidgetTester t) =>
    find.byType(LinearProgressIndicator).evaluate().any((e) => TickerMode.valuesOf(e).enabled);

bool get _onCard => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<OutlineCard>() != null;

Future<void> _downToCard(WidgetTester t) async {
  for (var i = 0; i < 6 && !_onCard; i++) {
    await Bed.down(t);
  }
  expect(_onCard, isTrue, reason: 'Down from the bars reaches the first row of cards');
  await Bed.right(t);
  await Bed.settle(t, rounds: 3);
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('Top rated opens on its own sort, Top rated, not on the first one', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'top');
    await Bed.settle(t, rounds: 5);
    await Bed.dpadMode(t);
    await Bed.settle(t, rounds: 3);
    debugPrint('Top rated: focus on ${Bed.focused()}');
    await Bed.picture(t, _pic('top_rated_start'));
    expect(Bed.focused(), contains("'Top rated'"), reason: 'the selected sort is where the page starts');
    // Seven sorts beside a 240 wide search box and Filters don't fit 960: the row scrolls, and each sort comes into view.
    final overflows = await Bed.overflows(() async {
      for (var i = 0; i < 5; i++) {
        await Bed.right(t);
        expect(Bed.focusInView(), isTrue, reason: 'the sort under the ring (${Bed.focused()}) is in view');
      }
    });
    expect(overflows, isEmpty);
    expect(Bed.focused(), contains("'Oldest'"), reason: 'Right goes along the sorts to the last');
    await Bed.picture(t, _pic('top_rated_last_sort'));
    await Bed.left(t, times: 5);
    expect(Bed.focused(), contains("'Top rated'"));
    await _downToCard(t);
    await Bed.picture(t, _pic('top_rated_card'));
  }, variant: tv);

  testWidgets('a pushed genre page does not start on Back, so one OK does not leave it', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'movies');
    await Bed.settle(t, rounds: 3);
    await Bed.dpadMode(t);
    await Bed.push(t, const DiscoverPage(title: 'Action', initial: DiscoverQuery(type: MediaType.movie, genres: {'Action'})));
    await Bed.settle(t, rounds: 5);
    debugPrint('genre page: focus on ${Bed.focused()}');
    await Bed.picture(t, _pic('genre_start'));
    expect(Bed.focused(), isNot(contains('Back')));
    expect(Bed.focused(), contains("'Popular'"), reason: 'it starts on its sort, Popular');
    await Bed.ok(t);
    expect(find.text('Action'), findsWidgets, reason: 'OK did not leave the page');
  }, variant: tv);

  testWidgets('Discover and Anime keep no animation running while idle', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'movies');
    await Bed.settle(t, rounds: 12);
    expect(_barTicking(t), isFalse, reason: 'the progress bar does not tick while nothing reloads');
    expect(t.hasRunningAnimations, isFalse, reason: 'nothing repaints every frame on an idle Discover page');
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 12);
    expect(find.byType(AnimePage), findsOneWidget);
    expect(_barTicking(t), isFalse);
    expect(t.hasRunningAnimations, isFalse, reason: 'nor on an idle Anime page');
  }, variant: tv);

  testWidgets('Anime: a tag picked and then excluded keeps the focus on that tag', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    await Bed.dpadMode(t);
    await Bed.right(t);
    await Bed.settle(t, rounds: 2);
    await Bed.picture(t, _pic('anime_start'));
    await _downToCard(t);
    await Bed.picture(t, _pic('anime_card'));

    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
    expect(find.byType(AnimeFilters), findsOneWidget);
    // Every made-up tag is a Theme, so 'e' finds all six, in order: Coming of Age is second, and
    // picking it moves it to the front, ahead of Found Family.
    await t.enterText(find.descendant(of: find.byType(AnimeFilters), matching: find.byType(TextField)), 'e');
    await Bed.settle(t, rounds: 3);
    const tag = 'Coming of Age';
    await Bed.focus(t, find.descendant(of: find.byType(AnimeFilters), matching: find.widgetWithText(Pressable, tag)));
    expect(Bed.focused(), contains(tag));
    await Bed.ok(t);
    await Bed.picture(t, _pic('tag_included'));
    expect(Bed.focused(), contains(tag), reason: 'one OK includes $tag and the ring stays on it');
    await Bed.ok(t);
    expect(Bed.focused(), contains(tag), reason: 'the second OK excludes $tag, still under the ring');
    expect(find.text('Not $tag'), findsOneWidget, reason: 'and it was $tag that was excluded');
    await Bed.picture(t, _pic('tag_excluded'));
  }, variant: tv);

  // A ★ under a card overflowed CardName's fixed height on a real TV: Roboto has none, and the symbol font
  // Android draws it from sits taller. The bed's font hides that, so the lines are checked for such characters too.
  testWidgets('Anime and Discover grids: a remote walks the cards with no overflow, and the lines under them use only the app font', (t) async {
    // (Latin, its accents and the punctuation the lines use: what Roboto and Inter draw themselves)
    final plain = RegExp(r'^[\u0020-\u024F\u2013\u2014\u2019]*$');
    for (final section in ['anime', 'movies', 'top']) {
      final found = await Bed.overflows(() async {
        await Bed.pumpShell(t);
        await Bed.openSection(t, section);
        await Bed.settle(t, rounds: 5);
        await Bed.dpadMode(t);
        await _downToCard(t);
        for (var i = 0; i < 6; i++) {
          await (i < 3 ? Bed.right(t) : Bed.down(t));
          await Bed.settle(t, rounds: 2);
          expect(_onCard, isTrue);
        }
      });
      expect(found, isEmpty, reason: '$section: no overflow under the cards');
      final names = t.widgetList<CardName>(find.byType(CardName)).toList();
      expect(names, isNotEmpty);
      final scored = names.where((n) => (n.detail ?? '').contains(RegExp(r'\d+%|/10'))).toList();
      expect(scored, isNotEmpty, reason: '$section: the score is in the line under the cards');
      for (final n in names) {
        expect(n.detail ?? '', matches(plain), reason: '$section: "${n.detail}" needs a font the app does not have');
      }
    }
    await Bed.picture(t, _pic('top_rated_scores'));
  }, variant: tv);
}
