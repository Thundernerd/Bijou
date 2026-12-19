import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/up_next.dart';
import 'package:vyse_tv/screens/library/my_list_page.dart';

/// A My List holding one title of each kind, with the badge each card should show (null: none).
final _now = DateTime.now();
String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

Map<String, dynamic> _media(int id, String title, {bool tv = true, bool anime = false, String date = '2020-01-01'}) => {
  'id': id,
  'title': title,
  'tv': tv,
  'overview': '',
  'poster_path': null,
  'backdrop_path': null,
  'vote_average': 7.0,
  'genre_ids': <int>[],
  'date': date,
  if (anime) 'anime': true,
};

String _key(Map<String, dynamic> m) => m['anime'] == true ? 'anime/${m['id']}' : '${m['tv'] == true ? 'tv' : 'movie'}/${m['id']}';

Map<String, dynamic> _watched(
  Map<String, dynamic> m, {
  int? s,
  int? e,
  int position = 47,
  Duration ago = const Duration(days: 1),
  bool hidden = false,
  Map<String, double> episodes = const {},
}) => {
  'media': m,
  's': ?s,
  'e': ?e,
  'p': position * 60000,
  'd': 47 * 60000,
  'u': _now.subtract(ago).millisecondsSinceEpoch,
  if (hidden) 'h': true,
  if (episodes.isNotEmpty) 'x': episodes,
};

Map<String, dynamic> _answer(String after, {(int, int)? next, DateTime? out, DateTime? airs}) => {
  'a': after,
  't': _now.millisecondsSinceEpoch,
  if (next case (final s, final e)) 'n': {'s': s, 'e': e},
  if (out != null) 'o': out.millisecondsSinceEpoch,
  if (airs != null) 'w': airs.millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final film = _media(1, 'Film', tv: false);
  final partway = _media(2, 'Partway');
  final nextOut = _media(3, 'Next out');
  final hidden = _media(4, 'Taken off Continue watching');
  final old = _media(5, 'Watched long ago');
  final undated = _media(6, 'Caught up, no date');
  final fresh = _media(7, 'Not started');
  final premiere = _media(8, 'Not premiered', date: _ymd(_now.add(const Duration(days: 40))));
  final ended = _media(9, 'All watched');
  final anime = _media(10, 'Anime not started', anime: true);
  final unmarked = _media(11, 'Marked unwatched');
  final dated = _media(12, 'Caught up, dated');
  final synced = _media(13, 'Synced at the start');

  /// Title -> badge (null: none), and which of them had none before this fix.
  final expected = <String, String?>{
    'Film': null, // films: their progress line says it
    'Partway': 'S2:E8 · 42%',
    'Next out': 'Next S1:E2',
    'Taken off Continue watching': 'Next S1:E5', // was none: hidden entries were skipped
    'Watched long ago': 'Next S2:E2', // was none: past Up next's 90-day window
    'Caught up, no date': 'S3:E1 · TBA', // was none: no known release date
    'Not started': null, // not started: no badge
    'Not premiered': null, // not started either
    'All watched': null, // nothing after it
    'Anime not started': null,
    'Marked unwatched': 'Next S1:E3', // was none: last episode marked unwatched again
    'Caught up, dated': 'S2:E5 · ',
    'Synced at the start': 'Next S4:E25', // was none: watched episode with its place back at 0 (as synced)
  };

  Future<void> seed() async {
    final all = [film, partway, nextOut, hidden, old, undated, fresh, premiere, ended, anime, unmarked, dated, synced];
    SharedPreferences.setMockInitialValues({
      'mylist.items': json.encode([
        for (final (i, m) in all.indexed) {'m': m, 'a': _now.subtract(Duration(minutes: i)).millisecondsSinceEpoch},
      ]),
      'watch.progress': json.encode([
        _watched(film, position: 20),
        _watched(partway, s: 2, e: 8, position: 20),
        _watched(nextOut, s: 1, e: 1, episodes: {'S1E1': 1}),
        _watched(hidden, s: 1, e: 4, hidden: true, episodes: {'S1E4': 1}),
        _watched(old, s: 2, e: 1, ago: const Duration(days: 200), episodes: {'S2E1': 1}),
        _watched(undated, s: 2, e: 10, episodes: {'S2E10': 1}),
        _watched(ended, s: 3, e: 8, episodes: {'S3E8': 1}),
        _watched(unmarked, s: 1, e: 3, position: 0, episodes: {'S1E1': 1, 'S1E2': 1}),
        _watched(dated, s: 2, e: 4, episodes: {'S2E4': 1}),
        _watched(synced, s: 4, e: 24, position: 0, ago: const Duration(days: 13), episodes: {'S4E23': 1, 'S4E24': 1}),
      ]),
      'watch.upNext': json.encode({
        _key(nextOut): _answer('S1E1', next: (1, 2)),
        _key(hidden): _answer('S1E4', next: (1, 5)),
        _key(old): _answer('S2E1', next: (2, 2)),
        _key(undated): _answer('S2E10', next: (3, 1), out: _now.add(const Duration(days: 7))),
        _key(ended): _answer('S3E8'),
        _key(synced): _answer('S4E24', next: (4, 25)),
        _key(dated): _answer('S2E4', next: (2, 5), out: _now.add(const Duration(days: 3)), airs: _now.add(const Duration(days: 3))),
      }),
    });
    await AppSettings.initialize();
    await MyList.initialize();
    await WatchProgress.initialize();
    await UpNext.reload();
  }

  Future<void> pumpList(WidgetTester t, {required bool grid}) async {
    await seed();
    AppSettings.myListGrid.set(grid);
    t.view.physicalSize = const Size(1920, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MyListPage())));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Some text on the page holds [text] (a row's detail line shows the badge after its icon, a part-watched one's with
  /// the time left).
  bool shows(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(text)).evaluate().isNotEmpty;

  for (final grid in [true, false]) {
    testWidgets('every series with a next episode gets its badge (${grid ? 'posters' : 'rows'})', (t) async {
      await pumpList(t, grid: grid);
      for (final MapEntry(key: title, value: badge) in expected.entries) {
        if (badge == null) continue;
        // (a row's detail line for a part-watched one adds the time left)
        final text = !grid && title == 'Partway' ? 'S2:E8  ·  42%' : badge;
        expect(shows(text), isTrue, reason: '$title: $badge');
      }
      // none for the film, the show with nothing after it, or shows not started
      expect(shows('Next S3:E9') || shows('S3:E9'), isFalse);
      expect(shows('Start') || shows('S1:E1 · '), isFalse);
      await t.pumpWidget(const SizedBox());
      UpNext.debugReset();
    });
  }
}
