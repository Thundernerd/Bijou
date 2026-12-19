import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/library/my_list_badge.dart';
import 'package:vyse_tv/screens/player/player_page.dart' show PlayerEpisode;

const _show = Media(id: 904, title: 'Salt Road', isTv: true);
const _film = Media(id: 905, title: 'Long Night', isTv: false);

WatchEntry _at(Media m, Duration position, {int season = 2, int episode = 8}) => WatchEntry(
  media: m,
  position: position,
  duration: const Duration(minutes: 100),
  updated: DateTime.now(),
  season: m.isTv ? season : null,
  episode: m.isTv ? episode : null,
);

(int, int)? _spot(PlayerEpisode? e) => e == null ? null : (e.season, e.number);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const next = PlayerEpisode(season: 1, number: 2);
  final airing = (next: const PlayerEpisode(season: 2, number: 5), at: DateTime.now().add(const Duration(days: 3, hours: 4)));

  test('part-watched: the episode and how far in', () {
    final b = tileBadge(_show, progress: _at(_show, const Duration(minutes: 42, seconds: 30)));
    expect(b, (kind: TileBadgeKind.watching, text: 'S2:E8 · 42%'));
  });

  test('a few seconds in: no 0%', () {
    expect(tileBadge(_show, progress: _at(_show, const Duration(seconds: 20)))?.text, 'S2:E8');
  });

  test('the row joins with its own gap', () {
    expect(tileBadge(_show, progress: _at(_show, const Duration(minutes: 7)), gap: '  ·  ')?.text, 'S2:E8  ·  7%');
  });

  test('a film part-watched: none (its progress line says it)', () {
    expect(tileBadge(_film, progress: _at(_film, const Duration(minutes: 30))), isNull);
  });

  test('finished and the next is out: the next one', () {
    expect(tileBadge(_show, next: next), (kind: TileBadgeKind.next, text: 'Next S1:E2'));
  });

  test('caught up: airing wins over an out-already answer', () {
    final b = tileBadge(_show, airing: airing, next: next);
    expect(b?.kind, TileBadgeKind.airing);
    expect(b?.text, startsWith('S2:E5 · '));
  });

  test('part-watched wins over both', () {
    expect(tileBadge(_show, progress: _at(_show, const Duration(minutes: 50)), airing: airing, next: next)?.kind, TileBadgeKind.watching);
  });

  test('nothing known: none', () => expect(tileBadge(_show), isNull));

  test('percent floors and never reads 0', () {
    expect(watchedPercent(.004), isNull);
    expect(watchedPercent(.01), '1%');
    expect(watchedPercent(.949), '94%');
  });

  test('caught up with no known date: TBA, never a guessed date', () {
    expect(tileBadge(_show, airing: (next: const PlayerEpisode(season: 3, number: 1), at: null)), (kind: TileBadgeKind.airing, text: 'S3:E1 · TBA'));
  });

  test('not started: where it starts', () {
    expect(tileBadge(_show, start: const PlayerEpisode(season: 1, number: 1)), (kind: TileBadgeKind.start, text: 'Start S1:E1'));
  });

  group('listedFallback', () {
    const anime = Media(id: 906, title: 'Kite Days', isTv: true, anime: true);
    final later = DateTime.now().add(const Duration(days: 30));
    final soonShow = Media(
      id: 907,
      title: 'Coming',
      isTv: true,
      date: '${later.year}-${'${later.month}'.padLeft(2, '0')}-${'${later.day}'.padLeft(2, '0')}',
    );

    test('films: nothing', () => expect(listedFallback(_film, null), (airing: null, next: null, start: null)));

    test('never played: S1 E1, an anime E1', () {
      expect(_spot(listedFallback(_show, null).start), (1, 1));
      expect(_spot(listedFallback(anime, null).start), (0, 1));
    });

    test('not premiered yet: its first episode and when', () {
      final f = listedFallback(soonShow, null);
      expect((f.start, _spot(f.airing?.next)), (null, (1, 1)));
      expect(f.airing?.at, isNotNull);
    });

    test('the last episode marked unwatched again: that one is next', () {
      final e = WatchEntry(
        media: _show,
        position: Duration.zero,
        duration: const Duration(minutes: 45),
        updated: DateTime.now(),
        season: 1,
        episode: 3,
        episodes: const {'S1E1': 1, 'S1E2': 1},
      );
      expect(_spot(listedFallback(_show, e).next), (1, 3));
    });

    test('finished or part-watched: left to Up next and the progress badge', () {
      expect(listedFallback(_show, _at(_show, const Duration(minutes: 100))), (airing: null, next: null, start: null));
      expect(listedFallback(_show, _at(_show, const Duration(minutes: 30))), (airing: null, next: null, start: null));
    });
  });
}
