// AniList gives each season of an anime its own entry; TMDB keeps the show as one series with all its
// seasons. This finds that TMDB series for an AniList season, so saving the season can offer the whole
// series instead. Tried surest first: the entry's own mapping, then its prequels', then its sequels',
// then TMDB's name search.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../catalog/tmdb.dart' show Media;
import 'anilist.dart';
import 'anime_tmdb.dart';

/// The TMDB series an AniList season belongs to.
class AnimeSeries {
  const AnimeSeries({required this.show, required this.seasons, required this.how});

  /// The TMDB show, keyed `tv/<id>`.
  final Media show;

  /// How many regular seasons TMDB lists now; null when it doesn't say.
  final int? seasons;

  /// How it was found: 'own', 'prequel', 'sequel' or 'search'.
  final String how;

  static const _animation = 16;

  /// From TMDB's `/tv/<id>` reply; null when it isn't an animated show.
  static AnimeSeries? fromTv(Map<String, dynamic> j, String how) {
    if (j['id'] is! num) return null;
    final genres = [
      for (final g in j['genres'] as List? ?? const [])
        if (g is Map && g['id'] is num) (g['id'] as num).toInt(),
    ];
    if (!genres.contains(_animation)) return null;
    final regular = (j['seasons'] as List? ?? const []).whereType<Map>().where((s) => s['season_number'] is num && (s['season_number'] as num) > 0).length;
    final count = (j['number_of_seasons'] as num?)?.toInt();
    return AnimeSeries(
      show: Media.fromJson({...j, 'id': (j['id'] as num).toInt(), 'genre_ids': genres}, tv: true),
      seasons: count ?? (regular > 0 ? regular : null),
      how: how,
    );
  }

  @override
  String toString() => 'series ${show.key} ($how)';
}

/// Where the lookup gets what it needs; the live one asks AniList, ani.zip and TMDB.
class AnimeSeriesSource {
  const AnimeSeriesSource({required this.details, required this.mapped, required this.search, required this.show});

  /// The AniList entry with its relations.
  final Future<Anime> Function(int anilistId) details;

  /// The TMDB show the databases link this AniList entry to, with no name search.
  final Future<int?> Function(int anilistId) mapped;

  /// TMDB's animated show named like this anime.
  final Future<int?> Function(Anime a) search;

  /// TMDB's `/tv/<id>`.
  final Future<Map<String, dynamic>?> Function(int tmdbId) show;

  static final live = AnimeSeriesSource(
    details: AniList.details,
    mapped: (id) async => AnimeTmdb.mappedShowId(await AnimeExtras.of(id)),
    search: AnimeTmdb.searchShow,
    show: AnimeTmdb.tvShow,
  );
}

abstract final class AnimeSeriesLookup {
  /// After this, saving goes on as if nothing was found.
  static const timeout = Duration(seconds: 8);

  /// How far along prequels, then sequels, the walk goes.
  static const hops = 3;

  /// At most this many entries' mappings are asked for, the entry's own included.
  static const maxLookups = 8;

  /// What counts as another season: not a film, an OVA or a special.
  static const seasonFormats = {'TV', 'TV_SHORT', 'ONA'};

  static bool isFilm(Anime a) => a.isMovie;

  static bool _season(AnimeRelation r, String type) => r.type == type && r.anime.type == 'ANIME' && seasonFormats.contains(r.anime.format);

  /// Whether [loaded] (with its relations) is one season among several: not a film, with a TV, TV_SHORT
  /// or ONA prequel or sequel.
  static bool qualifies(Anime loaded) => !isFilm(loaded) && loaded.relations.any((r) => _season(r, 'PREQUEL') || _season(r, 'SEQUEL'));

  /// The TMDB series [a] is one season of, or null. May throw.
  static Future<AnimeSeries?> resolve(Anime a, {AnimeSeriesSource? source}) async {
    final src = source ?? AnimeSeriesSource.live;
    if (isFilm(a)) return null;
    final d = await src.details(a.id);
    if (!qualifies(d)) return null;

    var lookups = 0;
    Future<AnimeSeries?> mappedOf(int anilistId, String how) async {
      lookups++;
      final id = await src.mapped(anilistId);
      if (id == null) return null;
      final j = await src.show(id);
      return j == null ? null : AnimeSeries.fromTv(j, how);
    }

    final own = await mappedOf(d.id, 'own');
    if (own != null) return own;

    final visited = {d.id};
    for (final (type, how) in const [('PREQUEL', 'prequel'), ('SEQUEL', 'sequel')]) {
      // Level one is d's own relations, which already carry each node's id: no AniList request.
      var level = [for (final r in d.relations) if (_season(r, type)) r.anime];
      for (var hop = 1; hop <= hops && level.isNotEmpty; hop++) {
        final fresh = [for (final node in level) if (visited.add(node.id)) node];
        for (final node in fresh) {
          if (lookups >= maxLookups) return _searched(src, d);
          final hit = await mappedOf(node.id, how);
          if (hit != null) return hit;
        }
        if (hop == hops) break;
        final next = <Anime>[];
        for (final node in fresh) {
          try {
            final full = await src.details(node.id);
            next.addAll([for (final r in full.relations) if (_season(r, type)) r.anime]);
          } catch (_) {
            // (AniList didn't answer for this one: the walk goes on without what lies behind it)
          }
        }
        level = next;
      }
    }
    return _searched(src, d);
  }

  static Future<AnimeSeries?> _searched(AnimeSeriesSource src, Anime d) async {
    final id = await src.search(d);
    if (id == null) return null;
    final j = await src.show(id);
    return j == null ? null : AnimeSeries.fromTv(j, 'search');
  }

  static final _found = <int, AnimeSeries>{};

  /// [resolve], bounded by [timeout]: null on any error or when it takes too long. Never throws.
  /// Hits are kept per AniList id (a lookup that ends after its timeout still keeps one); misses aren't,
  /// since being offline looks like a miss.
  static Future<AnimeSeries?> within(Anime a, {AnimeSeriesSource? source}) async {
    final known = _found[a.id];
    if (known != null) return known;
    final running = resolve(a, source: source).then((s) {
      if (s != null) _found[a.id] = s;
      return s;
    });
    running.ignore();
    try {
      return await running.timeout(timeout);
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static void debugReset() => _found.clear();
}
