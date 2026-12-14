// VyseTV addition (not in upstream).
//
// Where IMDb counts an episode of a TMDB show. The two can differ: TMDB has The Apothecary
// Diaries as one season of 60, IMDb (and TheTVDB, and the releases' own names) as seasons of 24,
// so TMDB's season 1 episode 25 is season 2 episode 1 there. Stream addons asked by an IMDb id,
// torrents and the subtitle sites all go by IMDb's numbers.
//
// IMDb's numbers are read from Cinemeta, the catalog Stremio itself asks its addons by. TMDB's
// numbers stay the app's own (watch progress, trackers, the pages): these are only for asking.

import 'dart:async';

import '../net.dart';
import 'tmdb.dart';

/// An episode as one of the databases lists it.
typedef NumberedEpisode = ({int season, int episode, String name, DateTime? aired});

abstract final class ImdbNumbers {
  static final _episodes = <String, Future<List<NumberedEpisode>>>{};
  static final _tmdbSeasons = <String, Future<List<NumberedEpisode>>>{};
  static final _ids = <String, Future<String?>>{};

  /// The IMDb id of the TMDB show (or film) [tmdb]; null when it has none.
  static Future<String?> imdbOf(int tmdb, {bool tv = true}) => _ids['${tv ? 'tv' : 'movie'}/$tmdb'] ??= Tmdb.get('/${tv ? 'tv' : 'movie'}/$tmdb/external_ids').then(
    (j) {
      final id = '${j['imdb_id'] ?? ''}';
      return id.startsWith('tt') ? id : null;
    },
    onError: (Object _) {
      _ids.remove('${tv ? 'tv' : 'movie'}/$tmdb'); // (asked again next time)
      return null;
    },
  );

  /// Where IMDb counts [season] x [episode] of the TMDB show [tmdb]: the same numbers when the
  /// two agree, or when it can't be told.
  static Future<(int, int)> of(int tmdb, int season, int episode, {String? imdb}) async {
    final same = (season, episode);
    if (season < 1) return same; // (specials are listed in no common order)
    try {
      return await () async {
        final id = imdb ?? await imdbOf(tmdb);
        if (id == null) return same;
        final (theirs, ours) = await (_cinemeta(id), _season(tmdb, season)).wait;
        return match(ours, theirs, season, episode) ?? same;
      }().timeout(const Duration(seconds: 8));
    } catch (_) {
      return same;
    }
  }

  /// The episode of [theirs] that [season] x [episode] of [ours] is. The numbers stay when they
  /// name the same episode in both; otherwise it's the one that aired that day (a day either
  /// side, for time zones), by name when several did. Null when there's no telling.
  static (int, int)? match(List<NumberedEpisode> ours, List<NumberedEpisode> theirs, int season, int episode) {
    final regular = [for (final e in theirs) if (e.season > 0) e];
    final own = ours.where((e) => e.season == season && e.episode == episode).firstOrNull;
    if (own == null || regular.isEmpty) return null;
    final name = _plain(own.name);
    bool named(NumberedEpisode e) => name.isNotEmpty && !_numbered.hasMatch(own.name.trim()) && _plain(e.name) == name;
    final aired = own.aired;
    int? apart(NumberedEpisode e) => aired == null || e.aired == null ? null : _days(aired, e.aired!).abs();

    final there = regular.where((e) => e.season == season && e.episode == episode).firstOrNull;
    if (there != null && ((apart(there) ?? 0) <= 1 || named(there))) return (season, episode);

    if (aired == null) return null;
    final near = [for (final e in regular) if ((apart(e) ?? 99) <= 1) e];
    final byName = near.where(named).toList();
    if (byName.length == 1) return (byName.single.season, byName.single.episode);
    // (episodes out on one day are told apart by their order that day)
    final sameDay = [for (final e in ours) if (e.aired != null && _days(aired, e.aired!) == 0) e]..sort(_order);
    final at = sameDay.indexOf(own);
    for (final days in const [0, 1]) {
      final day = [for (final e in near) if (apart(e) == days) e]..sort(_order);
      if (day.length == sameDay.length) return (day[at].season, day[at].episode);
    }
    return null;
  }

  /// "Episode 7": a name that only says its number.
  static final _numbered = RegExp(r'^(episode|ep\.?|part|chapter)?\s*\d+$', caseSensitive: false);
  static String _plain(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  static int _days(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  static int _order(NumberedEpisode a, NumberedEpisode b) => a.season != b.season ? a.season - b.season : a.episode - b.episode;

  static Future<List<NumberedEpisode>> _cinemeta(String imdb) => _episodes[imdb] ??= () async {
    try {
      final r = await netClient.get(Uri.parse('https://v3-cinemeta.strem.io/meta/series/$imdb.json')).timeout(const Duration(seconds: 6));
      if (r.statusCode == 404) return const <NumberedEpisode>[];
      if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
      final j = await decodeJsonBytes(r.bodyBytes);
      final meta = j is Map ? j['meta'] : null;
      final videos = meta is Map ? meta['videos'] : null;
      return [
        for (final v in (videos is List ? videos : const []).whereType<Map>())
          if ((v['season'], v['episode'] ?? v['number']) case (final num s, final num e))
            (season: s.toInt(), episode: e.toInt(), name: '${v['name'] ?? v['title'] ?? ''}', aired: DateTime.tryParse('${v['released'] ?? v['firstAired'] ?? ''}')),
      ];
    } catch (_) {
      _episodes.remove(imdb)?.ignore(); // (asked again next time)
      rethrow;
    }
  }();

  static Future<List<NumberedEpisode>> _season(int tmdb, int season) => _tmdbSeasons['$tmdb/$season'] ??= () async {
    try {
      final j = await Tmdb.get('/tv/$tmdb/season/$season');
      return [
        for (final e in (j['episodes'] as List? ?? const []).whereType<Map>())
          if (e['episode_number'] case final num n)
            (season: season, episode: n.toInt(), name: '${e['name'] ?? ''}', aired: DateTime.tryParse('${e['air_date'] ?? ''}')),
      ];
    } catch (_) {
      _tmdbSeasons.remove('$tmdb/$season')?.ignore();
      rethrow;
    }
  }();
}
