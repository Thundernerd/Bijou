import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_season.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/trackers/rate_gate.dart' show aniListGate;
import 'package:vyse_tv/screens/anime/anime_page.dart';

import 'bed/fake_anilist.dart' show aniListArgs, fakeAniList, lastAniListBrowse;
import 'harness.dart';

// The Seasonal view's guards, which a walk at rest can't see: a page still coming for the season just left, the
// count of the view just left, and the adult filters of the view not shown. Today is pinned to 31 Dec 2026 (Fall).
//
// AniList here answers each browse with titles named for what was asked ("FALL 2026 p2 #3"), so a title in the grid
// tells which season and page it came from, and it lists one adult tag, so turning adult off has a tag to strip.

const _adultTag = 'Bare Skin';
const _total = 90;

Map<String, Object?> _json(String body) => jsonDecode(body) as Map<String, Object?>;

Map<String, Object?> get _asked => lastAniListBrowse(Bed.http.bodies);

/// Every browse request sent, in order: its arguments by name and its page.
List<(Map<String, Object?>, int)> get _browses => [
      for (final (uri, body) in Bed.http.bodies)
        if (uri.host == 'graphql.anilist.co' && body.contains('media(type: ANIME'))
          (aniListArgs(body), ((_json(body)['variables'] as Map?)?['page'] as int?) ?? 1),
    ];

Finder get _page => find.byWidgetPredicate((w) => w is AnimePage && w.views);
Finder _onPage(Finder f) => find.descendant(of: _page, matching: f);
ScrollPosition _scroll(WidgetTester t) => t.state<ScrollableState>(_onPage(find.byType(Scrollable)).first).position;

/// Taps without settling, so whatever is in flight stays in flight.
Future<void> _press(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await t.pump();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await _press(t, f);
  await Bed.settle(t, rounds: 4);
}

/// A failed load that replaces the cards (a step, a switch) leaves none of the old ones: only the error and its Retry.
void _failedLoad() {
  expect(_onPage(find.text("Couldn't reach AniList")), findsOneWidget, reason: 'the load failed');
  expect(_onPage(find.text('Retry')), findsOneWidget);
  expect(_onPage(find.text("Couldn't load more · Retry")), findsNothing, reason: 'there are no cards to load more of');
  expect(_anyCards, findsNothing, reason: "the old cards don't stay under the new label");
}

/// Any card in the grid, whatever season and page it came from.
Finder get _anyCards => _onPage(find.textContaining(RegExp(r' p\d+ #'), skipOffstage: false));

/// Cards of [season] and [page] in the grid, built or not yet scrolled to.
Finder _cards(String seasonYear, int page) => _onPage(find.textContaining('$seasonYear p$page #', skipOffstage: false));

/// The bed's usual answer, with one adult tag among AniList's tags.
Map<String, Object?> _answer() {
  final data = fakeAniList();
  ((data['data']! as Map<String, Object?>)['MediaTagCollection']! as List)
      .add({'name': _adultTag, 'category': 'Sexual Content', 'description': 'A made-up tag.', 'isAdult': true});
  return data;
}

void main() {
  late FakeRoute was;
  var fail = false;
  // (the one request to hold back, when set: the next browse AniList is asked)
  Duration? slowNext;
  var held = 0; // (how many were held back: a held request's body is kept only once it is answered)

  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    // (AniList's tags are fetched once, here: the adult one has to be in that answer)
    final base = Bed.http.route;
    Bed.http.route = (method, uri) => uri.host == 'graphql.anilist.co' ? FakeReply.json(_answer()) : base(method, uri);
    await Bed.withContent();
    Bed.http.route = base;
  });
  setUp(() {
    AnimeSeason.clock = () => DateTime(2026, 12, 31);
    aniListGate.limitFromServer = 1000;
    AppSettings.animeView.set('browse');
    AppSettings.animeAdult.set(false);
    fail = false;
    slowNext = null;
    held = 0;
    was = Bed.http.route;
    Bed.http.delay = (uri) {
      if (uri.host != 'graphql.anilist.co' || slowNext == null) return Duration.zero;
      final d = slowNext!;
      slowNext = null;
      held++;
      return d;
    };
    Bed.http.route = (method, uri) {
      if (uri.host != 'graphql.anilist.co') return was(method, uri);
      if (fail) return const FakeReply(500, <int>[]);
      final data = _answer();
      final root = data['data']! as Map<String, Object?>;
      // (the body is kept before the answer is asked for: the last one is this request's)
      final (_, body) = Bed.http.bodies.last;
      if (body.contains('media(type: ANIME')) {
        final args = aniListArgs(body);
        final page = ((_json(body)['variables'] as Map?)?['page'] as int?) ?? 1;
        final asked = args['season'] == null ? 'ANY' : '${args['season']} ${args['seasonYear']}';
        final media = (root['Page']! as Map<String, Object?>)['media']! as List;
        for (var n = 0; n < media.length; n++) {
          final card = Map<String, Object?>.of(media[n] as Map<String, Object?>);
          final name = '$asked p$page #$n';
          card['id'] = asked.hashCode.abs() % 100000 * 1000 + page * 100 + n;
          card['title'] = {'romaji': name, 'english': name, 'native': ''};
          media[n] = card;
        }
        (root['Page']! as Map<String, Object?>)['pageInfo'] = {'total': _total, 'hasNextPage': page < 3};
      }
      return FakeReply.json(data);
    };
  });
  tearDown(() {
    Bed.http.route = was;
    Bed.http.delay = null;
    AnimeSeason.clock = DateTime.now;
    aniListGate.limitFromServer = null;
    AppSettings.animeView.set('browse');
    AppSettings.animeAdult.set(false);
  });
  final screens = OnScreens([Screens.phone]);

  Future<void> openSeasonal(WidgetTester t) async {
    AppSettings.animeView.set('seasonal');
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'anime');
    await Bed.settle(t, rounds: 5);
    expect(_asked['season'], 'FALL');
    expect(_cards('FALL 2026', 1), findsWidgets);
  }

  testWidgets('Seasonal: a page still coming for the season just left is dropped', (t) async {
    final overflows = await Bed.overflows(() async {
      await openSeasonal(t);

      // Fall's page 2 is asked for, and held back; Previous is pressed before it lands
      slowNext = const Duration(milliseconds: 120);
      final before = _browses.length;
      _scroll(t).jumpTo(_scroll(t).maxScrollExtent);
      await t.pump();
      expect((held, _browses.length), (1, before), reason: "Fall's page 2 is asked for at the end of the grid, and held back");
      _scroll(t).jumpTo(0); // (back up to the stepper, with the page still on its way)
      await t.pump();
      await _press(t, find.byTooltip('Previous season'));
      expect(_onPage(find.text('Summer 2026')), findsWidgets, reason: 'the label changes at once');
      await t.pump(const Duration(milliseconds: 150)); // (Fall's page 2 is in; Summer's load waits 300 ms)
      expect(_browses.length, before + 1, reason: "Fall's page 2 is in, and nothing else has been asked so far");
      expect(_browses.last.$1['season'], 'FALL');
      expect(_browses.last.$2, 2);
      _scroll(t).jumpTo(_scroll(t).maxScrollExtent);
      await t.pump();
      expect(_cards('FALL 2026', 2), findsNothing, reason: "Fall's late page is not added under Summer");

      await Bed.settle(t, rounds: 5);
      expect(_cards('SUMMER 2026', 1), findsWidgets);
      expect(_cards('FALL 2026', 1), findsNothing);
      expect(_cards('FALL 2026', 2), findsNothing);
      expect((_asked['season'], _asked['seasonYear']), ('SUMMER', 2026));
    });
    expect(overflows, isEmpty);
  }, variant: screens);

  testWidgets('Seasonal: no page is asked for while a step waits to load', (t) async {
    final overflows = await Bed.overflows(() async {
      await openSeasonal(t);
      _scroll(t).jumpTo(0);
      await Bed.settle(t, rounds: 3);

      // Nothing in flight: Previous, then scrolling to the end before the new season's first page is asked for
      final before = _browses.length;
      await _press(t, find.byTooltip('Previous season'));
      _scroll(t).jumpTo(_scroll(t).maxScrollExtent);
      await t.pump(const Duration(milliseconds: 100));
      _scroll(t).jumpTo(_scroll(t).maxScrollExtent - 1);
      await t.pump(const Duration(milliseconds: 100));
      expect(_browses.length, before, reason: 'no next page for the old list (nor the new season) during the pause');

      await Bed.settle(t, rounds: 5);
      final asked = _browses.skip(before).toList();
      expect(asked, isNotEmpty);
      expect(asked.first.$2, 1, reason: "the new season's first page is the first thing asked");
      expect((asked.first.$1['season'], asked.first.$1['seasonYear']), ('SUMMER', 2026));
      expect(_cards('FALL 2026', 2), findsNothing);
      expect(_cards('SUMMER 2026', 1), findsWidgets);
    });
    expect(overflows, isEmpty);
  }, variant: screens);

  testWidgets("Switching view hides the other view's count, while it loads and when it fails", (t) async {
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'anime');
      await Bed.settle(t, rounds: 5);
      expect(_onPage(find.text('$_total titles')), findsOneWidget, reason: "Browse's count");

      slowNext = const Duration(seconds: 1);
      await _press(t, _onPage(find.text('Seasonal')));
      expect(_onPage(find.text('$_total titles')), findsNothing, reason: "Browse's count is not Fall 2026's");
      await Bed.settle(t, rounds: 5);
      expect(_onPage(find.text('$_total titles')), findsOneWidget, reason: "Fall 2026's own count, once in");

      fail = true;
      await _tap(t, _onPage(find.text('Browse')));
      _failedLoad();
      expect(_onPage(find.text('$_total titles')), findsNothing, reason: "a failed load leaves no count of Seasonal's under Browse");
      fail = false;
      await _tap(t, _onPage(find.text('Seasonal')));
      expect(_onPage(find.text('$_total titles')), findsOneWidget);
      fail = true;
      await _tap(t, _onPage(find.text('Browse')));
      await _tap(t, _onPage(find.text('Seasonal')));
      _failedLoad();
      expect(_onPage(find.text('$_total titles')), findsNothing);

      // Retry asks for Fall's first page again, with none of Browse's cards to add it to
      fail = false;
      final before = _browses.length;
      await _tap(t, _onPage(find.text('Retry')));
      expect(_browses.skip(before).map((b) => (b.$1['season'], b.$2)).toList(), [('FALL', 1)]);
      expect(_cards('FALL 2026', 1), findsWidgets);
      expect(_cards('ANY', 1), findsNothing, reason: "none of Browse's cards");
      expect(_onPage(find.text('$_total titles')), findsOneWidget);
    });
    expect(overflows, isEmpty);
  }, variant: screens);

  testWidgets('Seasonal: a failed step shows the error, not the old season under the new label; Retry loads the new one', (t) async {
    final overflows = await Bed.overflows(() async {
      await openSeasonal(t);
      _scroll(t).jumpTo(0);
      await Bed.settle(t, rounds: 3);

      fail = true;
      await _tap(t, find.byTooltip('Next season'));
      expect(_onPage(find.text('Winter 2027')), findsWidgets, reason: 'the stepper names the season asked for');
      _failedLoad();
      expect(_cards('FALL 2026', 1), findsNothing, reason: "Fall's cards don't stay under Winter 2027");
      expect(_onPage(find.text('$_total titles')), findsNothing);

      // The network is back: Retry asks for Winter's first page, not its second to add to Fall's
      fail = false;
      final before = _browses.length;
      await _tap(t, _onPage(find.text('Retry')));
      final asked = _browses.skip(before).toList();
      expect(asked.map((b) => (b.$1['season'], b.$1['seasonYear'], b.$2)).toList(), [('WINTER', 2027, 1)]);
      expect(_cards('WINTER 2027', 1), findsWidgets);
      expect(_cards('WINTER 2027', 2), findsNothing, reason: "Winter's first page is the one shown, not its second");
      expect(_cards('FALL 2026', 1), findsNothing);
      expect(_cards('FALL 2026', 2), findsNothing);
      expect(_onPage(find.text('$_total titles')), findsOneWidget);
    });
    expect(overflows, isEmpty);
  }, variant: screens);

  testWidgets("Turning adult off strips the view not shown too, so switching to it brings nothing adult back", (t) async {
    AppSettings.animeAdult.set(true);
    final overflows = await Bed.overflows(() async {
      await Bed.pumpShell(t);
      await Bed.openSection(t, 'anime');
      await Bed.settle(t, rounds: 5);
      // (Browse's own query, as a genre or tag picked in Filters leaves it)
      await Bed.push(t, const AnimePage(views: true, initial: AnimeQuery(genres: {'Hentai', 'Drama'}, tags: {_adultTag}, adult: AdultFilter.only)));
      await Bed.settle(t, rounds: 5);
      final page = find.byWidgetPredicate((w) => w is AnimePage && w.views && w.initial.genres.isNotEmpty);
      Finder on(Finder f) => find.descendant(of: page, matching: f);
      expect(on(find.text('Hentai')), findsOneWidget, reason: 'the adult genre pill, with adult on');
      expect(on(find.text(_adultTag)), findsOneWidget, reason: 'the adult tag pill, with adult on');
      expect(_asked['tag_in'], [_adultTag]);
      expect(_asked['isAdult'], true);

      await _tap(t, on(find.text('Seasonal')));
      expect(_asked['season'], 'FALL');
      AppSettings.animeAdult.set(false);
      await Bed.settle(t, rounds: 5);
      expect(_asked['isAdult'], false);

      await _tap(t, on(find.text('Browse')));
      expect(on(find.text('Hentai')), findsNothing, reason: "Browse's adult genre went when adult was turned off");
      expect(on(find.text(_adultTag)), findsNothing, reason: "and so did its adult tag");
      expect(on(find.text('Drama')), findsOneWidget, reason: 'its other filters stay');
      expect(_asked.keys, isNot(contains('season')));
      expect(_asked['isAdult'], false);
      expect(_asked.keys, isNot(contains('tag_in')));
      expect(_asked['genre_in'], isNot(contains('Hentai')));
    });
    expect(overflows, isEmpty);
  }, variant: screens);
}
