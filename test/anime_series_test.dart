import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_series.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/trackers/outbox.dart';
import 'package:vyse_tv/data/trackers/tracker.dart';
import 'package:vyse_tv/data/trackers/tracker_hub.dart';

// Shangri-La Frontier's seasons on AniList, as they are: S1 and S2 map to TMDB's show, S3 (not out yet) to nothing.
const s1 = 151970, s2 = 176508, s3 = 189323, show = 205050;

AnimeRelation rel(String type, int id, {String format = 'TV', String kind = 'ANIME'}) => AnimeRelation(type, Anime(id: id, format: format, type: kind));

Anime tv(int id, [List<AnimeRelation> relations = const [], String format = 'TV']) => Anime(id: id, english: 'Anime $id', format: format, relations: relations);

Map<String, dynamic> tmdbShow(int id, {List<int> genres = const [16, 10759], int? seasons = 2}) => {
  'id': id,
  'name': 'Shangri-La Frontier',
  'first_air_date': '2023-10-01',
  'poster_path': '/slf.jpg',
  'number_of_seasons': ?seasons,
  'seasons': [
    {'season_number': 0, 'episode_count': 3},
    {'season_number': 1, 'episode_count': 25},
    {'season_number': 2, 'episode_count': 25},
  ],
  'genres': [for (final g in genres) {'id': g, 'name': 'Genre $g'}],
};

/// Answers from maps and writes down every call it gets.
class FakeSource {
  final anime = <int, Anime>{};
  final maps = <int, int>{};
  final shows = <int, Map<String, dynamic>>{};
  int? searchHit;
  final log = <String>[];

  void add(Anime a) => anime[a.id] = a;

  late final source = AnimeSeriesSource(
    details: (id) async {
      log.add('details $id');
      return anime[id] ?? (throw StateError('no anime $id'));
    },
    mapped: (id) async {
      log.add('mapped $id');
      return maps[id];
    },
    search: (a) async {
      log.add('search ${a.id}');
      return searchHit;
    },
    show: (id) async {
      log.add('show $id');
      return shows[id];
    },
  );

  Iterable<String> calls(String kind) => log.where((l) => l.startsWith('$kind '));
}

FakeSource shangriLa() => FakeSource()
  ..add(tv(s1, [rel('SEQUEL', s2)]))
  ..add(tv(s2, [rel('PREQUEL', s1), rel('SEQUEL', s3)]))
  ..add(tv(s3, [rel('PREQUEL', s2)]))
  ..maps.addAll({s1: show, s2: show})
  ..shows[show] = tmdbShow(show);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(AnimeSeriesLookup.debugReset);

  group('which series', () {
    test('the entry\'s own mapping wins, and no relation is looked up', () async {
      final f = shangriLa();
      final got = await AnimeSeriesLookup.resolve(Anime(id: s1, format: 'TV'), source: f.source);
      expect(got?.show.key, 'tv/$show');
      expect(got?.how, 'own');
      expect(f.log, ['details $s1', 'mapped $s1', 'show $show']);
    });

    test('season 3, with no mapping yet, is found through its prequel, season 2, with no AniList request for it', () async {
      final f = shangriLa();
      final got = await AnimeSeriesLookup.resolve(Anime(id: s3, format: 'TV'), source: f.source);
      expect(got?.show.key, 'tv/$show');
      expect(got?.how, 'prequel');
      expect(f.log, isNot(contains('details $s2')));
      expect(f.calls('mapped'), ['mapped $s3', 'mapped $s2']);
    });

    test('season 2 maps by itself', () async {
      final got = await AnimeSeriesLookup.resolve(Anime(id: s2, format: 'TV'), source: shangriLa().source);
      expect(got?.how, 'own');
    });

    test('with no prequel mapped, a sequel\'s mapping', () async {
      final f = FakeSource()
        ..add(tv(1, [rel('PREQUEL', 2), rel('SEQUEL', 3)]))
        ..add(tv(2))
        ..maps[3] = show
        ..shows[show] = tmdbShow(show);
      final got = await AnimeSeriesLookup.resolve(tv(1), source: f.source);
      expect(got?.how, 'sequel');
      expect(f.calls('mapped'), ['mapped 1', 'mapped 2', 'mapped 3']);
    });

    test('with nothing mapped, the name search', () async {
      final f = FakeSource()
        ..add(tv(1, [rel('SEQUEL', 2)]))
        ..add(tv(2))
        ..searchHit = show
        ..shows[show] = tmdbShow(show);
      final got = await AnimeSeriesLookup.resolve(tv(1), source: f.source);
      expect(got?.how, 'search');
      expect(f.log.last, 'show $show');
    });

    test('nothing anywhere: no series', () async {
      final f = FakeSource()
        ..add(tv(1, [rel('SEQUEL', 2)]))
        ..add(tv(2));
      expect(await AnimeSeriesLookup.resolve(tv(1), source: f.source), isNull);
      expect(f.calls('search'), ['search 1']);
    });

    test('the walk goes three prequels back, no further', () async {
      FakeSource chain(int mappedAt) => FakeSource()
        ..add(tv(10, [rel('PREQUEL', 11)]))
        ..add(tv(11, [rel('PREQUEL', 12)]))
        ..add(tv(12, [rel('PREQUEL', 13)]))
        ..add(tv(13, [rel('PREQUEL', 14)]))
        ..add(tv(14))
        ..maps[mappedAt] = show
        ..shows[show] = tmdbShow(show);

      final far = chain(14);
      expect(await AnimeSeriesLookup.resolve(tv(10), source: far.source), isNull);
      expect(far.log, isNot(contains('mapped 14')));
      expect(far.log, isNot(contains('details 13')), reason: 'the last hop needs no relations of its own');

      final third = chain(13);
      expect((await AnimeSeriesLookup.resolve(tv(10), source: third.source))?.how, 'prequel');
    });

    test('a loop of prequels ends', () async {
      final f = FakeSource()
        ..add(tv(20, [rel('PREQUEL', 21)]))
        ..add(tv(21, [rel('PREQUEL', 20)]));
      expect(await AnimeSeriesLookup.resolve(tv(20), source: f.source), isNull);
      expect(f.calls('mapped'), ['mapped 20', 'mapped 21']);
    });

    test('a prequel AniList won\'t give the relations of is a dead end, not the end of the walk', () async {
      final f = FakeSource()
        ..add(tv(50, [rel('PREQUEL', 51), rel('SEQUEL', 52)]))
        ..maps[52] = show
        ..shows[show] = tmdbShow(show);
      final got = await AnimeSeriesLookup.resolve(tv(50), source: f.source);
      expect(got?.how, 'sequel');
      expect(f.log, contains('details 51'));
    });

    test('at most ${AnimeSeriesLookup.maxLookups} mappings are asked for, the entry\'s own included', () async {
      final f = FakeSource()
        ..add(tv(30, [for (var id = 31; id <= 40; id++) rel('PREQUEL', id)]))
        ..maps[40] = show
        ..shows[show] = tmdbShow(show);
      for (var id = 31; id <= 40; id++) {
        f.add(tv(id));
      }
      expect(await AnimeSeriesLookup.resolve(tv(30), source: f.source), isNull);
      expect(f.calls('mapped'), hasLength(AnimeSeriesLookup.maxLookups));
      expect(f.calls('search'), ['search 30'], reason: 'the name search is still tried');
    });

    test('a mapped show TMDB doesn\'t answer for, or that isn\'t animated, is passed over', () async {
      final f = FakeSource()
        ..add(tv(1, [rel('PREQUEL', 2), rel('PREQUEL', 3)]))
        ..maps.addAll({1: 901, 2: 902, 3: show})
        ..shows[902] = tmdbShow(902, genres: const [18])
        ..shows[show] = tmdbShow(show);
      final got = await AnimeSeriesLookup.resolve(tv(1), source: f.source);
      expect(got?.show.id, show);
      expect(got?.how, 'prequel');
      expect(f.calls('show'), ['show 901', 'show 902', 'show $show']);
    });
  });

  group('which titles are looked up at all', () {
    Future<void> none(Anime entry, {Anime? loaded}) async {
      final f = FakeSource()..add(loaded ?? entry);
      expect(await AnimeSeriesLookup.resolve(entry, source: f.source), isNull);
      expect(f.calls('mapped'), isEmpty);
      expect(f.calls('search'), isEmpty);
    }

    test('a film: not even its details', () async {
      final f = FakeSource();
      expect(await AnimeSeriesLookup.resolve(tv(1, const [], 'MOVIE'), source: f.source), isNull);
      expect(f.log, isEmpty);
      expect(AnimeSeriesLookup.qualifies(tv(1, [rel('SEQUEL', 2)], 'MOVIE')), isFalse);
    });

    test('a show whose only relations are a side story and a parent', () => none(tv(1, [rel('SIDE_STORY', 2), rel('PARENT', 3)])));

    test('a prequel that is a manga, a film or an OVA', () async {
      await none(tv(1, [rel('PREQUEL', 2, kind: 'MANGA', format: 'MANGA')]));
      await none(tv(2, [rel('PREQUEL', 3, format: 'MOVIE')]));
      await none(tv(3, [rel('SEQUEL', 4, format: 'OVA')]));
    });

    test('a TV_SHORT or ONA sequel counts', () {
      expect(AnimeSeriesLookup.qualifies(tv(1, [rel('SEQUEL', 2, format: 'TV_SHORT')])), isTrue);
      expect(AnimeSeriesLookup.qualifies(tv(1, [rel('PREQUEL', 2, format: 'ONA')])), isTrue);
    });

    test('the page\'s card has no relations yet: the details are fetched', () async {
      final f = shangriLa();
      expect((await AnimeSeriesLookup.resolve(Anime(id: s3, format: 'TV'), source: f.source))?.show.id, show);
      expect(f.log.first, 'details $s3');
    });
  });

  group('the series it gives', () {
    test('keyed tv/<id>, with TMDB\'s genres, title, year and season count', () {
      final s = AnimeSeries.fromTv(tmdbShow(show), 'own')!;
      expect(s.show.key, 'tv/$show');
      expect(s.show.isTv, isTrue);
      expect(s.show.anime, isFalse);
      expect(s.show.genreIds, [16, 10759]);
      expect(s.show.title, 'Shangri-La Frontier');
      expect(s.show.year, '2023');
      expect(s.seasons, 2);
    });

    test('without number_of_seasons, the regular seasons are counted', () {
      expect(AnimeSeries.fromTv(tmdbShow(show, seasons: null), 'own')!.seasons, 2);
    });
  });

  group('within the time limit', () {
    test('an error is no series', () async {
      final f = FakeSource();
      expect(await AnimeSeriesLookup.within(tv(77), source: f.source), isNull);
      expect(f.log, ['details 77']);
    });

    test('a lookup that never ends is no series after ${AnimeSeriesLookup.timeout.inSeconds} s', () {
      fakeAsync((async) {
        final never = Completer<Anime>();
        final source = AnimeSeriesSource(details: (_) => never.future, mapped: (_) async => null, search: (_) async => null, show: (_) async => null);
        var done = false;
        AnimeSeries? got = AnimeSeries.fromTv(tmdbShow(show), 'own');
        unawaited(AnimeSeriesLookup.within(tv(78), source: source).then((s) {
          done = true;
          got = s;
        }));
        async.elapse(const Duration(seconds: 7));
        expect(done, isFalse);
        async.elapse(const Duration(seconds: 2));
        expect(done, isTrue);
        expect(got, isNull);
      });
    });

    test('a hit is kept: the second time asks nothing', () async {
      final f = shangriLa();
      expect((await AnimeSeriesLookup.within(tv(s3), source: f.source))?.show.id, show);
      f.log.clear();
      expect((await AnimeSeriesLookup.within(tv(s3), source: f.source))?.show.id, show);
      expect(f.log, isEmpty);
    });

    test('a miss isn\'t kept (offline looks like one)', () async {
      final f = FakeSource()
        ..add(tv(1, [rel('SEQUEL', 2)]))
        ..add(tv(2));
      expect(await AnimeSeriesLookup.within(tv(1), source: f.source), isNull);
      f.log.clear();
      expect(await AnimeSeriesLookup.within(tv(1), source: f.source), isNull);
      expect(f.log, isNotEmpty);
    });
  });

  group('adding to My List', () {
    final series = AnimeSeries.fromTv(tmdbShow(show), 'own')!.show;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      MyList.removeAll({...MyList.saved.value});
    });

    test('myListAdd adds, and never removes', () {
      TrackerHub.myListAdd(series);
      expect(MyList.has(series), isTrue);
      TrackerHub.myListAdd(series);
      expect(MyList.has(series), isTrue);
    });

    test('saving the series queues a Trakt list add for the TMDB show', () {
      AppSettings.traktList.value = true;
      TrackerHub.states.value = {
        TrackerId.anilist: const TrackerState(),
        TrackerId.simkl: const TrackerState(),
        TrackerId.trakt: const TrackerState(configured: true, connected: true),
      };
      addTearDown(() => TrackerHub.states.value = const {});
      TrackerHub.myListAdd(series);
      expect(Outbox.find(TrackerId.trakt, 'listAdd', 'tv/$show'), isNotNull);
    });
  });
}
