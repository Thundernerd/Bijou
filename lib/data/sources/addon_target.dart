import 'package:flutter/foundation.dart';

import '../anime/anilist.dart';
import 'addon_models.dart';
import 'addon_stream.dart';
import 'debrid/utils/parse_torrent_title.dart';

@immutable
class AddonVideoRef {
  const AddonVideoRef({required this.season, required this.episode, required this.id, this.imdbSeason, this.imdbEpisode, this.inline = const []});
  final int season;
  final int episode;
  final String id;
  final int? imdbSeason;
  final int? imdbEpisode;

  final List<Map<String, dynamic>> inline;
}

@immutable
class AddonTarget {
  const AddonTarget({
    required this.type,
    this.imdb,
    this.tmdb,
    this.kitsu,
    this.season,
    this.episode,
    this.anime = false,
    this.anilist,
    this.absolute,
    this.tmdbSeason,
    this.tmdbEpisode,
    this.title,
    this.year,
    this.raw,
    this.video,
    this.imdbSeason,
    this.imdbEpisode,
    this.videos = const [],
    this.inline = const [],
    this.inlineFrom,
  });
  final String type;
  final String? imdb;
  final int? tmdb;
  final int? kitsu;
  final int? season;
  final int? episode; // anime: counted straight through
  final bool anime;

  /// AniList has a title per cour, each counted from 1.
  final Anime? anilist;

  /// That anime's episode counted from the show's first, as many release names do.
  final int? absolute;

  final int? tmdbSeason;
  final int? tmdbEpisode;

  /// For the built-in source, which searches by title (Stremio addons go by the ids above).
  final String? title;
  final int? year;

  final String? raw;
  final String? video;

  /// IMDb's numbering, for addons that only take IMDb ids. For a TMDB show, [season] and [episode] are TMDB's.
  final int? imdbSeason;
  final int? imdbEpisode;

  final List<AddonVideoRef> videos;

  final List<Map<String, dynamic>> inline;
  final Addon? inlineFrom;

  AddonTarget withEpisode(int? season, int? episode, {(int, int)? imdbNumbers}) {
    if (raw != null) {
      final v = videos.where((v) => v.season == season && v.episode == episode).firstOrNull;
      return AddonTarget(
        type: type,
        imdb: imdb,
        tmdb: tmdb,
        season: season,
        episode: episode,
        title: title,
        year: year,
        raw: raw,
        video: v?.id,
        imdbSeason: v?.imdbSeason,
        imdbEpisode: v?.imdbEpisode,
        videos: videos,
        inline: v?.inline ?? const [],
        inlineFrom: inlineFrom,
      );
    }
    return AddonTarget(type: type, imdb: imdb, tmdb: tmdb, kitsu: kitsu, season: season, episode: episode, anime: anime, title: title, year: year, imdbSeason: imdbNumbers?.$1, imdbEpisode: imdbNumbers?.$2);
  }

  String? idFor(List<String> prefixes) {
    bool takes(String id) => prefixes.isEmpty ? id.startsWith('tt') : prefixes.any(id.startsWith);
    if (raw != null) {
      final episodeOf = video != null || (season != null && episode != null);
      final own = video ?? (episodeOf ? '$raw:$season:$episode' : raw!);
      if (takes(own)) return own;
      final s = imdbSeason, e = imdbEpisode;
      final known = !episodeOf || type == 'movie' || (s != null && e != null);
      for (final id in [
        if (imdb != null && known) episodeOf && type != 'movie' ? '$imdb:$s:$e' : imdb!,
        if (tmdb != null && known) episodeOf && type != 'movie' ? 'tmdb:$tmdb:$s:$e' : 'tmdb:$tmdb',
      ]) {
        if (takes(id)) return id;
      }
      return null;
    }
    final series = isSeriesType;
    // (an anime from AniList: IMDb's and TMDB's ids only with their own numbers for the episode)
    // (a show from TMDB: IMDb's id with IMDb's numbers, TMDB's with TMDB's)
    final (ts, te) = anime ? (imdbSeason, imdbEpisode) : (imdbSeason ?? season, imdbEpisode ?? episode);
    final (ms, me) = anime ? (tmdbSeason, tmdbEpisode) : (season, episode);
    final tt = imdb == null || (anime && series && (ts == null || te == null)) ? null : (series ? '$imdb:$ts:$te' : imdb);
    final kt = kitsu == null ? null : (series ? 'kitsu:$kitsu:$episode' : 'kitsu:$kitsu');
    final tm = tmdb == null || (anime && series && (ms == null || me == null)) ? null : (series ? 'tmdb:$tmdb:$ms:$me' : 'tmdb:$tmdb');
    for (final id in anime ? [kt, tt, tm] : [tt, tm]) {
      if (id == null) continue;
      if (prefixes.isEmpty ? id.startsWith('tt') : prefixes.any(id.startsWith)) return id;
    }
    return null;
  }

  (int?, int?) fileNumbers(AddonStream s) {
    // (releases number a show as IMDb does)
    if (anilist == null) return raw != null ? (season, episode) : (imdbSeason ?? season, imdbEpisode ?? episode);
    return s.fileIdx == null && s.filename == null && imdbSeason != null ? (imdbSeason, imdbEpisode) : (null, episode);
  }

  bool get isSeriesType => type == 'series' || type == 'shorts' || type == 'short';

  /// `shorts` never matches plain `series`.
  static bool typeMatches(String mediaType, {required bool anime, required List<String> streamTypes}) {
    if (streamTypes.isEmpty) return true;
    final t = mediaType.toLowerCase();
    if (t == 'shorts' || t == 'short') {
      return streamTypes.contains('shorts') || streamTypes.contains('short');
    }
    return streamTypes.contains(t) || (anime && streamTypes.contains('anime'));
  }

  bool typeOk(List<String> types) => typeMatches(type, anime: anime, streamTypes: types);

  static final _ptt = ParseTorrentTitle();
  static String _plainTitle(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  static final _explicitSeRe = RegExp(r'\bS(\d{1,2})[\s._-]*E(\d{1,3})\b|\b(\d{1,2})x(\d{1,3})\b', caseSensitive: false);
  static final _packWordRe = RegExp(r'\b(complete|season[\s._-]?\d+|s\d{1,2}\b(?!e\d)|e\d{1,3}[\s._-]*[-–][\s._-]*e?\d{1,3})\b', caseSensitive: false);

  bool matchesStream(AddonStream s) {
    final firstDesc = s.description.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => s.text);
    final probe = (s.filename?.trim().isNotEmpty == true ? s.filename! : firstDesc).trim();
    if (probe.isEmpty) return true;

    final (wantSeason, wantEpisode) = s.addon.source.linkNumbers(this);
    if (isSeriesType && wantSeason != null && wantEpisode != null && !anime) {
      final matches = _explicitSeRe.allMatches(probe).toList();
      if (matches.isNotEmpty) {
        final ok = matches.any((m) {
          final ms = int.tryParse(m.group(1) ?? m.group(3) ?? '');
          final me = int.tryParse(m.group(2) ?? m.group(4) ?? '');
          return ms == wantSeason && me == wantEpisode;
        });
        if (!ok) return false;
      }
    }

    if (!s.torrent && (s.filename == null || s.filename!.trim().isEmpty)) {
      return true;
    }
    // (anime releases go by any of its names, in Japanese as often as not)
    if (anilist != null) return true;

    try {
      final p = _ptt.parse(probe);
      final wantTitle = title == null ? '' : _plainTitle(title!);
      final gotTitle = _plainTitle('${p['title'] ?? ''}');
      if (wantTitle.isNotEmpty && gotTitle.isNotEmpty) {
        final minLen = wantTitle.length < gotTitle.length ? wantTitle.length : gotTitle.length;
        final close = minLen >= 4 ? (gotTitle.contains(wantTitle) || wantTitle.contains(gotTitle)) : gotTitle == wantTitle;
        if (!close) return false;
      }

      if (type == 'movie' && year != null) {
        final pYear = p['year'] as int?;
        if (pYear != null && (pYear - year!).abs() > 1) return false;
      }

      if (isSeriesType && !anime && (wantSeason != null || wantEpisode != null)) {
        final pSeason = p['season'] as int?;
        final pEpisode = p['episode'] as int?;
        final range = p['episodeRange'] as List<int>?;
        if (wantSeason != null && pSeason != null && pSeason != wantSeason) return false;
        final inRange = wantEpisode != null && range != null && wantEpisode >= range[0] && wantEpisode <= range[1];
        final isPack = pEpisode == null && _packWordRe.hasMatch(probe);
        // (a release that names no season counts straight through, as TMDB's one long season does)
        final straight = pSeason == null && season == 1 && pEpisode == episode;
        if (wantEpisode != null && pEpisode != null && pEpisode != wantEpisode && !inRange && !isPack && !straight) {
          return false;
        }
      }
    } catch (_) {}
    return true;
  }
}
