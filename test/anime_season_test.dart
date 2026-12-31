// The Anime tab's Seasonal view: which season is "this season", stepping between seasons, and what AniList is asked.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_season.dart';

Map<String, Object> _args(AnimeQuery q) => {for (final (name, _, value) in q.arguments()) name: value};

void main() {
  tearDown(() => AnimeSeason.clock = DateTime.now);

  test('this season is the calendar quarter, in local time, of the same year', () {
    final cases = {
      DateTime(2026, 1, 1): const AnimeSeason('WINTER', 2026),
      DateTime(2026, 3, 31, 23, 59): const AnimeSeason('WINTER', 2026),
      DateTime(2026, 4, 1): const AnimeSeason('SPRING', 2026),
      DateTime(2026, 6, 30, 23, 59): const AnimeSeason('SPRING', 2026),
      DateTime(2026, 7, 1): const AnimeSeason('SUMMER', 2026),
      DateTime(2026, 9, 30, 23, 59): const AnimeSeason('SUMMER', 2026),
      DateTime(2026, 10, 1): const AnimeSeason('FALL', 2026),
      // (AniList's docs would count December in the next Winter, whose titles haven't started)
      DateTime(2026, 12, 31, 23, 59): const AnimeSeason('FALL', 2026),
    };
    cases.forEach((day, season) {
      final got = AnimeSeason.of(day);
      expect((got.code, got.year), (season.code, season.year), reason: '$day');
    });
    AnimeSeason.clock = () => DateTime(2026, 12, 31, 23, 59);
    expect(AnimeSeason.current(), const AnimeSeason('FALL', 2026));
  });

  test('previous and next step one season and cross years', () {
    expect(const AnimeSeason('WINTER', 2027).previous, const AnimeSeason('FALL', 2026));
    expect(const AnimeSeason('FALL', 2026).next, const AnimeSeason('WINTER', 2027));
    expect(const AnimeSeason('SPRING', 2026).next, const AnimeSeason('SUMMER', 2026));
    expect(const AnimeSeason('SUMMER', 2026).previous, const AnimeSeason('SPRING', 2026));
    expect(const AnimeSeason('WINTER', 2027) > const AnimeSeason('FALL', 2026), isTrue);
  });

  test('the stepper reaches from Winter 1940 to the season after this one', () {
    AnimeSeason.clock = () => DateTime(2026, 12, 31);
    expect(AnimeSeason.last, const AnimeSeason('WINTER', 2027));
    expect(const AnimeSeason('WINTER', 2027).hasNext, isFalse);
    expect(const AnimeSeason('FALL', 2026).hasNext, isTrue);
    expect(AnimeSeason.first.hasPrevious, isFalse);
    expect(const AnimeSeason('SPRING', 1940).hasPrevious, isTrue);
    expect(const AnimeSeason('FALL', 2026).isCurrent, isTrue);
    expect(const AnimeSeason('WINTER', 2027).isCurrent, isFalse);
    // (a page left open past midnight moves its limit with the date)
    AnimeSeason.clock = () => DateTime(2027, 1, 1);
    expect(const AnimeSeason('WINTER', 2027).hasNext, isTrue);
    expect(const AnimeSeason('WINTER', 2027).isCurrent, isTrue);
  });

  test('labels and the remembered view', () {
    expect(const AnimeSeason('FALL', 2026).label, 'Fall 2026');
    expect(const AnimeSeason('WINTER', 1940).label, 'Winter 1940');
    expect(AnimeView.fromKey('seasonal'), AnimeView.seasonal);
    expect(AnimeView.fromKey('browse'), AnimeView.browse);
    expect(AnimeView.fromKey('junk'), AnimeView.browse);
    expect(AnimeView.seasonal.key, 'seasonal');
  });

  test('a season asks AniList for its season and seasonYear, popular first, nothing adult', () {
    final q = const AnimeSeason('FALL', 2026).applyTo(const AnimeQuery(sort: AnimeSort.popular).withoutAdult({}));
    final args = _args(q);
    expect(args['season'], 'FALL');
    expect(args['seasonYear'], 2026);
    expect(args['isAdult'], false);
    expect(args['sort'], ['POPULARITY_DESC']);
    expect(args.keys, isNot(contains('startDate_greater')));
    expect(args.keys, isNot(contains('startDate_lesser')));
    // and the request names them as AniList's arguments
    final r = AniList.browseRequest(q, 1);
    final names = q.arguments().map((a) => a.$1).toList();
    final season = names.indexOf('season'), year = names.indexOf('seasonYear');
    expect(r.query, contains('season: \$a$season'));
    expect(r.query, contains('seasonYear: \$a$year'));
    expect(r.variables['a$season'], 'FALL');
    expect(r.variables['a$year'], 2026);
  });

  test("Seasonal's filters count, and clear, without the season", () {
    final q = const AnimeQuery(sort: AnimeSort.popular).copyWith(formats: {'TV'});
    expect(q.activeFilters, 1, reason: 'the season is not one of the filters');
    final cleared = q.cleared();
    expect(cleared.activeFilters, 0);
    expect(cleared.sort, AnimeSort.popular, reason: 'Clear all keeps the sort');
    final args = _args(const AnimeSeason('WINTER', 2027).applyTo(cleared));
    expect((args['season'], args['seasonYear']), ('WINTER', 2027), reason: 'and the shown season is still sent');
  });
}
