import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/season_layouts.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/up_next.dart';

const _show = Media(id: 901, title: 'Salt Roads', isTv: true);

/// Three seasons of eight, TMDB's numbering.
final _seasons = [for (var s = 1; s <= 3; s++) Season(s, 'Season $s', 8, null, null)];

/// Watched long enough ago that Up next doesn't answer (outside its window): the seasons decide.
WatchEntry _watched(int season, int episode, {bool done = true}) => WatchEntry(
  media: _show,
  position: Duration(minutes: done ? 47 : 12),
  duration: const Duration(minutes: 47),
  updated: DateTime.now().subtract(UpNext.window * 2),
  season: season,
  episode: episode,
  episodeName: 'Chapter $episode',
);

(int, int)? _at(WatchEntry e, {List<Season>? seasons, (int, int)? lastOut}) => switch (UpNext.landing(e, seasons: seasons ?? _seasons, lastOut: lastOut)) {
  final p? => (p.season, p.number),
  null => null,
};

void main() {
  setUp(() {
    SeasonLayouts.debugReset();
    AppSettings.preferSeasonGroups.set(false);
    AppSettings.seasonLayouts.set('{}');
  });

  test('a part-watched episode is where it carries on', () {
    expect(_at(_watched(3, 8, done: false)), (3, 8));
  });

  test('Up next not answering: the rest of the season, then the next season’s first', () {
    expect(_at(_watched(2, 5)), (2, 6));
    expect(_at(_watched(2, 8)), (3, 1));
  });

  test("the show's last episode: that finale again, not S1 E1", () {
    expect(_at(_watched(3, 8)), (3, 8));
  });

  test("an episode counted but not aired yet doesn't follow", () {
    expect(_at(_watched(2, 5), lastOut: (2, 5)), (2, 5), reason: 'the rest of the season is not out');
    expect(_at(_watched(2, 8), lastOut: (2, 8)), (2, 8), reason: 'season 3 is counted but not out');
    expect(_at(_watched(2, 8), lastOut: (3, 1)), (3, 1), reason: 'out by the last aired');
  });

  test('no seasons known yet: the one watched', () {
    expect(_at(_watched(2, 5), seasons: const []), (2, 5));
  });

  test('nothing played: none (Play, from the first)', () {
    expect(UpNext.landing(WatchEntry(media: _show, position: Duration.zero, duration: Duration.zero, updated: DateTime.now())), isNull);
  });
}
