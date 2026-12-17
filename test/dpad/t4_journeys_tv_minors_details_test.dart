import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/downloads/downloads.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/dpad/dpad_traversal.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/details/person_page.dart';
import 'package:vyse_tv/screens/home/up_next.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'bed/fake_anilist.dart' show fakeAniList;
import 'harness.dart';

/// People (600 to 609) with more credits than the filmography shows at first, and other names too long for
/// three lines. Each test has its own: a person's details are kept per id, and a test cannot wait on a load
/// begun in another.
const _manyCredits = 600;
var _next = _manyCredits;

/// A trending title long enough to be wider than the "If you like" menu.
const _longTitle = "The Extraordinarily Long and Winding Chronicle of the Lighthouse Keeper's Daughter";

Map<String, dynamic> _json(FakeReply r) => jsonDecode(utf8.decode(r.body)) as Map<String, dynamic>;

FakeReply? _route(String method, Uri uri) {
  if (uri.host != 'api.themoviedb.org') return null;
  if (uri.path == '/3/trending/all/week') {
    final j = _json(fakeTmdb(method, uri)!);
    final first = (j['results'] as List).first as Map<String, dynamic>;
    first['title'] = _longTitle;
    first['name'] = _longTitle;
    return FakeReply.json(j);
  }
  final id = int.tryParse(uri.path.replaceFirst('/3/person/', ''));
  if (id == null || id < _manyCredits || id >= _manyCredits + 10) return null;
  final j = _json(fakeTmdb(method, uri.replace(path: '/3/person/500'))!);
  j['id'] = id;
  j['also_known_as'] = [
    'Margaret Anne Ellison-Whitcombe of the Northern Riding and the Western Isles, sometime of Leeds, Harrogate and the Old Vic in Bristol',
    'Maggie “The Lamp” Ellison, as she was billed through the early repertory years in the north and on the long summer tours of the coast',
    'M. A. Ellison-Whitcombe (credited so on the stage adaptations, the radio plays and the audiobooks)',
  ];
  j['combined_credits'] = {
    'cast': [
      for (var i = 0; i < 60; i++) {...fakeTitle(i, tv: i.isOdd, mediaType: true), 'character': 'Role ${i + 1}'},
    ],
    'crew': [
      for (var i = 0; i < 4; i++) {...fakeTitle(70 + i, tv: false, mediaType: true), 'job': 'Director', 'department': 'Directing'},
      for (var i = 0; i < 3; i++) {...fakeTitle(80 + i, tv: false, mediaType: true), 'job': 'Writer', 'department': 'Writing'},
    ],
  };
  return FakeReply.json(j);
}

Future<void> _person(WidgetTester t) async {
  await Bed.pumpShell(t);
  await Bed.dpadMode(t);
  await Bed.push(t, PersonPage(id: _next++, name: 'Mara Ellison', profilePath: '/f500.jpg'));
  await Bed.realIo(t, until: () => find.text('Known for').evaluate().isNotEmpty);
  await Bed.settle(t, rounds: 6);
}

/// Down from the landing until [what] has focus.
Future<void> _downTo(WidgetTester t, String what, {int most = 12}) async {
  final seen = <String>[];
  for (var i = 0; i < most && !Bed.focused().contains(what); i++) {
    await Bed.down(t);
    seen.add(Bed.focused());
  }
  expect(Bed.focused(), contains(what), reason: 'Down reaches $what: $seen');
}

/// Whether focus is on the button reading [label] (by where it is: the bed's label for a stop reads the first
/// words in its row).
bool _on(WidgetTester t, String label) {
  final words = find.text(label);
  return words.evaluate().length == 1 && FocusManager.instance.primaryFocus!.rect.contains(t.getRect(words).center);
}

Finder _pressable(String tooltip) => find.byWidgetPredicate((w) => w is Pressable && w.tooltip == tooltip);

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android, route: _route);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('Person: Back is a TV button, and Down from Photos lands on the department in use, not the nearest chip', (t) async {
    await _person(t);
    expect(find.widgetWithText(TvButton, 'Back'), findsOneWidget, reason: 'the TV button the details page uses, not a 13 px link');
    await _downTo(t, 'Photo');
    await Bed.down(t);
    expect(Bed.focused(), contains('Acting'), reason: 'the chips are one rail entered on the department in use (it was Writing, under the photo)');
    expect(Bed.focusInView(), isTrue);
    await Bed.right(t);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 3);
    expect(Bed.focused(), contains('Directing'));
    await Bed.down(t);
    expect(Bed.focused(), contains('_CreditRow'));
    await Bed.up(t);
    expect(Bed.focused(), contains('Directing'), reason: 'Up from the list comes back to the department in use');
  }, variant: tv);

  testWidgets('Person: Show all keeps its button in view; Back to top returns to the chips, and Show less keeps its button in view', (t) async {
    await _person(t);
    await _downTo(t, 'Show all 60', most: 40);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(_on(t, 'Show less'), isTrue, reason: 'focus stays on the button');
    expect(Bed.focusInView(), isTrue, reason: 'the button, now under 60 rows, is scrolled into view');
    await Bed.right(t);
    expect(_on(t, 'Back to top'), isTrue);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(Bed.focused(), contains('Acting'), reason: 'Back to top goes to the department in use');
    expect(Bed.focusInView(), isTrue);
    for (var i = 0; i < 70 && !_on(t, 'Show less') && !_on(t, 'Back to top'); i++) {
      await Bed.down(t);
    }
    expect(_on(t, 'Back to top') || _on(t, 'Show less'), isTrue, reason: 'Down at the end of the list reaches the buttons under it');
    if (_on(t, 'Back to top')) await Bed.left(t);
    expect(_on(t, 'Show less'), isTrue, reason: 'Down from the chips reaches Show less again: ${Bed.focused()}');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(_on(t, 'Show all 60'), isTrue);
    expect(Bed.focusInView(), isTrue, reason: 'the button, back under 25 rows, is scrolled into view');
    expect(find.text('Back to top'), findsNothing);
  }, variant: tv);

  testWidgets('Person: a long Also known as is a stop that opens all of it, and Back closes it', (t) async {
    await _person(t);
    await _downTo(t, 'Photo');
    final value = _pressable('Read all of Also known as');
    expect(value, findsOneWidget, reason: 'the other names run past three lines');
    await Bed.focus(t, value);
    expect(Bed.focusInView(), isTrue);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 3);
    expect(find.textContaining('and the audiobooks)'), findsWidgets, reason: 'the dialog shows the whole of it');
    expect(Bed.focused(), contains('Close'));
    await Bed.back(t);
    expect(find.textContaining('and the audiobooks)'), findsOneWidget, reason: 'Back closed the dialog');
    expect(identical(FocusManager.instance.primaryFocus, Bed.nodeOf(t, value)), isTrue, reason: 'focus is back on the names');
  }, variant: tv);

  testWidgets('Person photos: on the last photo there is no invisible stop; Left and Right page and the arrows find only Close', (t) async {
    await _person(t);
    await _downTo(t, 'Photo');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.textContaining(' / 6'), findsOneWidget);
    await Bed.right(t, times: 6);
    await Bed.settle(t, rounds: 3);
    expect(find.text('6 / 6'), findsOneWidget, reason: 'Right pages to the last photo');
    for (final icon in [Icons.chevron_left_rounded, Icons.chevron_right_rounded]) {
      final node = Focus.of(t.element(find.byIcon(icon).last)); // (the lightbox's: it is on top)
      expect(node.canRequestFocus, isFalse, reason: 'on a TV the chevrons are no stops: Left and Right page');
    }
    final closeIcon = find.byIcon(Icons.close_rounded).last;
    bool onClose() => FocusManager.instance.primaryFocus!.rect.contains(t.getRect(closeIcon).center);
    for (final step in [Bed.up, Bed.down, Bed.left, Bed.right]) {
      await step(t);
      expect(Bed.focused() == 'nothing' || onClose(), isTrue, reason: 'never a hidden chevron: ${Bed.focused()}');
    }
    await Bed.up(t);
    expect(onClose(), isTrue, reason: 'Close is the one stop');
    final close = FocusManager.instance.primaryFocus!.rect;
    expect(close.right, lessThanOrEqualTo(960 - 48), reason: 'Close is inside the overscan margin: $close');
    expect(close.top, greaterThanOrEqualTo(27));
    expect(find.bySemanticsLabel('Close'), findsWidgets);
    await Bed.back(t);
    expect(find.text('6 / 6'), findsNothing);
  }, variant: tv);

  testWidgets('Anime: genres are TV chips, and Open on AniList shows a QR code instead of opening nothing', (t) async {
    final anime = Anime.fromMedia(Bed.catalogue[81]);
    await Bed.pumpShell(t);
    await Bed.push(t, AnimeDetailsPage(anime: anime));
    await Bed.settle(t, rounds: 4);
    await Bed.dpadMode(t);
    expect(find.widgetWithText(TvChip, 'Action'), findsOneWidget);
    final aniList = find.byWidgetPredicate((w) => w is TvIconButton && w.label == 'Open on AniList');
    await Bed.focus(t, aniList);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 3);
    expect(find.text('Open it on your phone'), findsOneWidget);
    await Bed.back(t);
    expect(find.text('Open it on your phone'), findsNothing);
  }, variant: tv);

  for (final (watched, expected) in const [(12, 12), (5, 6)])
    testWidgets('Anime: E$watched watched to the end, the Play pill offers E$expected, where the episodes sit${watched == 12 ? ' (not E1 after the finale)' : ''}', (t) async {
      final was = Bed.http.route;
      Bed.http.route = (method, uri) {
        if (uri.host != 'graphql.anilist.co') return was(method, uri);
        final data = fakeAniList();
        final inner = data['data']! as Map<String, Object?>;
        // (an id of its own: the bed's AniList answers every title with one, and what a test began loading for it
        // can't be waited on in another)
        inner['Media'] = {...inner['Media']! as Map<String, Object?>, 'id': 9500 + watched, 'format': 'TV', 'episodes': 12, 'status': 'FINISHED'};
        return FakeReply.json(data);
      };
      addTearDown(() => Bed.http.route = was);
      final saved = WatchProgress.entries.value;
      addTearDown(() => WatchProgress.entries.value = saved);
      UpNext.debugReset();
      addTearDown(UpNext.debugReset);
      final anime = Anime.fromMedia(Bed.catalogue[watched == 12 ? 83 : 84]);
      final details = await t.runAsync(() => AniList.details(anime.id));
      WatchProgress.record(details!.media, position: const Duration(minutes: 23, seconds: 50), duration: const Duration(minutes: 24), season: 0, episode: watched);
      expect(WatchProgress.find(details.media)?.finished, isTrue);

      await Bed.pumpShell(t);
      await Bed.push(t, AnimeDetailsPage(anime: anime));
      await Bed.settle(t, rounds: 8);
      // (until the list below is in, and Up next has answered)
      await Bed.realIo(t, until: () => find.widgetWithText(TvButton, 'Play E$expected').evaluate().length > 1, wait: const Duration(seconds: 2));
      await Bed.settle(t, rounds: 4);
      final labels = [for (final b in t.widgetList<TvButton>(find.byType(TvButton))) b.label];
      expect(labels.where((l) => l == 'Play E$expected'), hasLength(2), reason: 'the pill, and the episode the list below sits on: $labels');
      expect(labels, isNot(contains('Play')), reason: 'not the first episode again');
    }, variant: tv);

  testWidgets('Home: in the "If you like" menu the ring round a title stays inside the menu, even with a long title in it', (t) async {
    await Bed.pumpShell(t);
    await Bed.down(t, times: 2);
    await Bed.focus(t, find.descendant(of: find.byType(MenuAnchor), matching: find.byType(Pressable)).first);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text(_longTitle), findsWidgets, reason: 'the long title is in the menu');
    final panel = t.getRect(find.ancestor(of: find.byType(MenuItemButton).first, matching: find.byType(UnconstrainedBox)).first);
    for (var i = 0; i < 12; i++) {
      final node = FocusManager.instance.primaryFocus!;
      expect(Dpad.menuOf(node), isNotNull, reason: 'focus is in the menu');
      final ring = node.rect;
      expect(ring.left >= panel.left - .5 && ring.right <= panel.right + .5, isTrue, reason: 'the ring $ring lies inside the menu $panel');
      await Bed.down(t);
    }
    await Bed.back(t);
  }, variant: tv);

  // (last: it deletes)
  testWidgets('Downloads: Where it is starts on Close with no Copy; after Delete focus is on the next card’s first button', (t) async {
    await Bed.pumpShell(t);
    await Bed.openSection(t, 'downloads');
    await Bed.settle(t, rounds: 5);
    await Bed.dpadMode(t);
    // (the bed runs on this computer, whose card says Open folder; with no folder to open it says where it is)
    await Bed.focus(t, find.widgetWithText(Pressable, 'Open folder').last);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text('Where it is'), findsOneWidget);
    expect(Bed.focused(), contains('Close'), reason: 'the dialog starts on Close, not on the path');
    expect(find.text('Copy'), findsNothing, reason: 'a TV has no clipboard to copy to');
    expect(find.byType(SelectableText), findsNothing);
    await Bed.back(t);
    expect(find.text('Where it is'), findsNothing);

    final before = Downloads.instance.items.length;
    await Bed.focus(t, _pressable('Delete').first);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 3);
    await Bed.right(t);
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(Downloads.instance.items.length, before - 1, reason: 'Delete deleted it');
    final node = FocusManager.instance.primaryFocus!;
    final on = node.context?.findAncestorWidgetOfExactType<Pressable>();
    expect(on?.tooltip, isNot(anyOf('Delete', 'Remove')), reason: "focus is not on the next card's Delete: ${Bed.focused()}");
    expect(Bed.focused(), contains('Resume'), reason: "it is on the next card's first button");
    expect(Bed.focusInView(), isTrue);
  }, variant: tv);
}
