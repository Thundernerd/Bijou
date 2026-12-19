import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/up_next.dart';

const _show = Media(id: 902, title: 'Glass Harbour', isTv: true);
const _film = Media(id: 903, title: 'One Night', isTv: false);

WatchEntry _watched(Media m, {int season = 2, int episode = 4, bool done = true, Duration ago = const Duration(days: 1), bool hidden = false}) =>
    WatchEntry(
      media: m,
      position: Duration(minutes: done ? 47 : 12),
      duration: const Duration(minutes: 47),
      updated: DateTime.now().subtract(ago),
      season: m.isTv ? season : null,
      episode: m.isTv ? episode : null,
      hidden: hidden,
    );

/// Up next's cached answer for [m], as it keeps them on the device: the episode after S2 E4.
Future<void> _answer(Media m, {int? next = 5, DateTime? out, DateTime? airs, String? after}) async {
  SharedPreferences.setMockInitialValues({
    'watch.upNext': json.encode({
      m.key: {
        'a': after ?? WatchProgress.itemKey(season: 2, episode: 4),
        't': DateTime.now().millisecondsSinceEpoch,
        if (next != null) 'n': {'s': 2, 'e': next},
        if (out != null) 'o': out.millisecondsSinceEpoch,
        if (airs != null) 'w': airs.millisecondsSinceEpoch,
      },
    }),
  });
  await UpNext.reload();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final soon = DateTime.now().add(const Duration(days: 3));
  final past = DateTime.now().subtract(const Duration(days: 1));

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('caught up with a known release: the next episode and when', () async {
    await _answer(_show, out: soon, airs: soon);
    final a = UpNext.airing(_watched(_show));
    expect(a, isNotNull);
    expect((a!.next.season, a.next.number), (2, 5));
    expect(a.at, DateTime.fromMillisecondsSinceEpoch(soon.millisecondsSinceEpoch));
  });

  test('the next episode already out: not caught up', () async {
    await _answer(_show, out: past, airs: past);
    expect(UpNext.airing(_watched(_show)), isNull);
  });

  test('only a guessed date (none known): nothing shown', () async {
    await _answer(_show, out: soon);
    expect(UpNext.airing(_watched(_show)), isNull);
  });

  test('nothing after it (ended or unknown): nothing shown', () async {
    await _answer(_show, next: null);
    expect(UpNext.airing(_watched(_show)), isNull);
  });

  test('last episode part-watched: not caught up', () async {
    await _answer(_show, out: soon, airs: soon);
    expect(UpNext.airing(_watched(_show, done: false)), isNull);
  });

  test('an answer for an earlier episode does not count', () async {
    await _answer(_show, out: soon, airs: soon, after: WatchProgress.itemKey(season: 2, episode: 3));
    expect(UpNext.airing(_watched(_show)), isNull);
  });

  test('films never', () async {
    await _answer(_film, out: soon, airs: soon, after: WatchProgress.itemKey());
    expect(UpNext.airing(_watched(_film)), isNull);
  });

  group('for My List (listed)', () {
    test('taken off Continue watching: still its next episode', () async {
      await _answer(_show, out: past);
      final e = _watched(_show, hidden: true);
      expect(UpNext.of(e), isNull, reason: 'Continue watching keeps it off');
      expect((UpNext.of(e, listed: true)?.season, UpNext.of(e, listed: true)?.number), (2, 5));
    });

    test('older than the window: still its next episode', () async {
      await _answer(_show, out: past);
      final e = _watched(_show, ago: UpNext.window + const Duration(days: 30));
      expect(UpNext.of(e), isNull);
      expect(UpNext.of(e, listed: true)?.number, 5);
    });

    test('its place back at the start but the episode counted watched (synced or imported): finished', () async {
      await _answer(_show, out: past);
      final e = WatchEntry(
        media: _show,
        position: Duration.zero,
        duration: const Duration(minutes: 47),
        updated: DateTime.now().subtract(const Duration(days: 1)),
        season: 2,
        episode: 4,
        episodes: const {'S2E4': 1},
      );
      expect(UpNext.of(e), isNull, reason: 'Continue watching unchanged');
      expect(UpNext.of(e, listed: true)?.number, 5);
      expect(UpNext.of(WatchEntry(media: _show, position: Duration.zero, duration: e.duration, updated: e.updated, season: 2, episode: 4)), isNull);
    });

    test('caught up with no known date: the next one, without a date', () async {
      await _answer(_show, out: soon);
      final n = UpNext.notOut(_watched(_show), listed: true);
      expect((n?.next.number, n?.at), (5, null));
      expect(UpNext.airing(_watched(_show)), isNull, reason: 'airing still never guesses');
    });

    test('caught up with a known date: when', () async {
      await _answer(_show, out: soon, airs: soon);
      expect(UpNext.notOut(_watched(_show, hidden: true), listed: true)?.at, isNotNull);
    });

    test('out already, or nothing after it: not "not out"', () async {
      await _answer(_show, out: past, airs: past);
      expect(UpNext.notOut(_watched(_show), listed: true), isNull);
      await _answer(_show, next: null);
      expect(UpNext.notOut(_watched(_show), listed: true), isNull);
    });
  });
}
