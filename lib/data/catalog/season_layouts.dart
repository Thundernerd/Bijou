// VyseTV addition (not in upstream).
//
// How a show's episodes are split into seasons. TMDB has its own split, and for many shows
// others beside it, which it calls episode groups: The Apothecary Diaries is one season of 60 on
// TMDB itself, with a "Seasons" group of 24, 24 and 12 and a "Cours" group. Settings >
// Appearance > Title pages takes a show's Seasons group where it has one; the menu over its
// episode list picks any, for that show.
//
// A layout only changes what is shown. An episode goes by TMDB's own season and number
// everywhere else (watch progress, trackers, what addons are asked), so changing the layout
// moves no progress: [SeasonLayouts.shown] says what to call it.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_settings.dart';
import 'tmdb.dart';

/// One of the splits TMDB offers for a show.
typedef SeasonGroup = ({String id, String name, int type, int groups, int episodes});

/// A season and an episode's number in it.
typedef EpisodeSpot = (int season, int episode);

/// A show's episodes split as one of its [SeasonGroup]s has them.
class SeasonLayout {
  SeasonLayout._(this.id, this.name, this.seasons, this._episodes, this.complete) {
    for (final s in seasons) {
      for (final (i, e) in _episodes[s.number]!.indexed) {
        final own = ownSpot(e);
        if (_shown.containsKey(own)) continue; // (listed twice: the first place counts)
        _shown[own] = (s.number, i + 1);
        order.add(own);
      }
    }
  }

  final String id;
  final String name;
  final List<Season> seasons;

  /// Whether the group itself had a place for every episode.
  final bool complete;
  final Map<int, List<Map<String, dynamic>>> _episodes;
  final _shown = <EpisodeSpot, EpisodeSpot>{};

  /// Every episode by TMDB's own numbers, in this layout's order.
  final order = <EpisodeSpot>[];

  /// The episodes of this layout's season [number], as TMDB describes them (with its own numbers).
  List<Map<String, dynamic>> episodes(int number) => _episodes[number] ?? const [];

  /// Where this layout has TMDB's episode [own]; null when it doesn't.
  EpisodeSpot? shown(EpisodeSpot own) => _shown[own];

  static EpisodeSpot ownSpot(Map<String, dynamic> e) => ((e['season_number'] as num?)?.toInt() ?? 0, (e['episode_number'] as num?)?.toInt() ?? 0);

  static final _numbered = RegExp(r'^season\s*0*(\d+)\b', caseSensitive: false);
  static final _specials = RegExp(r'\b(specials?|ovas?|oads?|extras?)\b', caseSensitive: false);

  /// The layout of the group [j] (TMDB's answer for it). [all]: the show's own regular episodes,
  /// so none goes missing when the group has no place for it: ones that carry straight on from
  /// the group's last go in its last season, others in a season of their own.
  static SeasonLayout? build(Map<String, dynamic> j, {List<Map<String, dynamic>> all = const []}) {
    int at(Map m) => (m['order'] as num?)?.toInt() ?? 0;
    final groups = [for (final g in (j['groups'] as List? ?? const []).whereType<Map<String, dynamic>>()) g]..sort((a, b) => at(a) - at(b));
    final parts = <({String name, List<Map<String, dynamic>> episodes})>[];
    for (final g in groups) {
      final name = '${g['name'] ?? ''}'.trim();
      final episodes = [for (final e in (g['episodes'] as List? ?? const []).whereType<Map<String, dynamic>>()) if (e['episode_number'] is num) e]
        ..sort((a, b) => at(a) - at(b));
      // (specials are left out, as they are of TMDB's own seasons)
      if (episodes.isEmpty || (_specials.hasMatch(name) && episodes.every((e) => ownSpot(e).$1 == 0))) continue;
      parts.add((name: name, episodes: episodes));
    }
    if (parts.isEmpty) return null;

    final placed = {for (final p in parts) for (final e in p.episodes) ownSpot(e)};
    final left = [for (final e in all) if (!placed.contains(ownSpot(e))) e];
    if (left.isNotEmpty) {
      final last = parts.last.episodes.last;
      DateTime? day(Map e) => DateTime.tryParse('${e['air_date'] ?? ''}');
      final from = day(last), to = day(left.first);
      final (ls, le) = ownSpot(last);
      final after = left.every((e) {
        final (s, n) = ownSpot(e);
        return s > ls || (s == ls && n > le);
      });
      final goesOn = after && (to == null || (from != null && to.difference(from).inDays <= 60));
      if (goesOn) {
        parts.last.episodes.addAll(left);
      } else {
        parts.add((name: 'Other episodes', episodes: left));
      }
      return _of(j, parts, complete: goesOn);
    }
    return _of(j, parts, complete: true);
  }

  static SeasonLayout _of(Map<String, dynamic> j, List<({String name, List<Map<String, dynamic>> episodes})> parts, {required bool complete}) {
    // "Season 3" is season 3; names that don't all say a number of their own are counted
    final said = [for (final p in parts) int.tryParse(_numbered.firstMatch(p.name)?.group(1) ?? '')];
    final usable = said.every((n) => n != null && n > 0) && said.toSet().length == said.length;
    final seasons = <Season>[];
    final episodes = <int, List<Map<String, dynamic>>>{};
    for (final (i, p) in parts.indexed) {
      final number = usable ? said[i]! : i + 1;
      final date = '${p.episodes.first['air_date'] ?? ''}';
      seasons.add(Season(number, p.name.isEmpty ? 'Season $number' : p.name, p.episodes.length, date.length >= 4 ? date.substring(0, 4) : null, null, named: !usable));
      episodes[number] = p.episodes;
    }
    return SeasonLayout._('${j['id'] ?? ''}', '${j['name'] ?? ''}', seasons, episodes, complete);
  }
}

/// What TMDB said of a show: the splits it offers, and the size of its own seasons.
class _Show {
  _Show(Map<String, dynamic> j)
    : groups = [
        for (final g in ((j['episode_groups'] as Map?)?['results'] as List? ?? const []).whereType<Map>())
          if (g['id'] is String && ((g['episode_count'] as num?) ?? 0) > 0)
            (
              id: g['id'] as String,
              name: '${g['name'] ?? ''}'.trim(),
              type: (g['type'] as num?)?.toInt() ?? 0,
              groups: (g['group_count'] as num?)?.toInt() ?? 0,
              episodes: (g['episode_count'] as num?)?.toInt() ?? 0,
            ),
      ],
      seasons = {
        for (final s in (j['seasons'] as List? ?? const []).whereType<Map>())
          if (s['season_number'] case final num n when n > 0) n.toInt(): (s['episode_count'] as num?)?.toInt() ?? 0,
      };
  final List<SeasonGroup> groups;
  final Map<int, int> seasons;
}

abstract final class SeasonLayouts {
  static final _shows = <int, Future<_Show>>{};
  static final _layouts = <String, Future<SeasonLayout?>>{};

  /// The layout each show has now, and the choice it was worked out for.
  static final _now = <int, (String, SeasonLayout?)>{};
  static final _groups = <int, List<SeasonGroup>>{};
  static final _asking = <(int, String)>{};
  static final _arrived = ValueNotifier<int>(0);

  /// Tells when what [shown] says may have changed.
  static final Listenable changed = Listenable.merge([_arrived, AppSettings.preferSeasonGroups, AppSettings.seasonLayouts]);

  /// The choice for a show that is TMDB's own split.
  static const own = '';

  /// Whether [m] has TMDB's seasons (an anime from AniList or an addon's title has its own).
  static bool _ours(Media m) => m.isTv && !m.anime && !m.isAddon;

  static Map<String, dynamic> get _picked {
    try {
      final j = json.decode(AppSettings.seasonLayouts.value);
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }

  /// What was picked for the show [id]: a group's id, [own], or null for what Settings says.
  static String? picked(int id) => _picked['$id'] as String?;

  /// Picks the split for [m]: one of [groups], or [own].
  static void pick(Media m, String group) => AppSettings.seasonLayouts.set(json.encode({..._picked, '${m.id}': group}));

  /// What [m]'s split goes by now: it changes when another is picked, here or in Settings.
  static String choice(Media m) => _choice(m.id);
  static String _choice(int id) => picked(id) ?? (AppSettings.preferSeasonGroups.value ? '*' : own);

  /// The splits TMDB offers for [m], once its page or episodes have been opened.
  static List<SeasonGroup> groups(Media m) => _ours(m) ? _groups[m.id] ?? const [] : const [];

  /// Keeps what a show's details ([j], asked with its episode_groups) say, so it isn't asked twice.
  static void keep(int id, Map<String, dynamic> j) {
    if (!j.containsKey('episode_groups')) return;
    final s = _Show(j);
    _groups[id] = s.groups;
    _shows[id] = Future.value(s);
  }

  static Future<_Show> _show(int id) => _shows[id] ??= Tmdb.get('/tv/$id', {'append_to_response': 'episode_groups'}).then((j) {
    final s = _Show(j);
    _groups[id] = s.groups;
    return s;
  }, onError: (Object e, StackTrace t) {
    _shows.remove(id)?.ignore(); // (asked again next time)
    Error.throwWithStackTrace(e, t);
  });

  /// The split [m]'s episodes are shown in; null for TMDB's own (also when it can't be had).
  static Future<SeasonLayout?> of(Media m) async {
    if (!_ours(m)) return null;
    final id = m.id, choice = _choice(id);
    if (choice == own) return null;
    final known = _now[id];
    if (known != null && known.$1 == choice) return known.$2;
    SeasonLayout? layout;
    try {
      final show = await _show(id);
      if (choice != '*') {
        layout = await _layout(id, show, choice);
      } else {
        for (final g in seasonGroups(show.groups)) {
          final l = await _layout(id, show, g.id);
          if (l == null || !l.complete) continue; // (out of date, or something else by that name)
          layout = l;
          break;
        }
      }
    } catch (_) {
      return null;
    }
    _now[id] = (choice, layout);
    if (layout != null) _arrived.value++;
    return layout;
  }

  /// The groups that are a show's seasons, the likeliest first. Only ones called just that
  /// ("Seasons", "TV Seasons"): "Netflix Seasons" and "Seasons + OVAs" are something else.
  @visibleForTesting
  static List<SeasonGroup> seasonGroups(List<SeasonGroup> groups) {
    const beside = {'tv', 'by', 'order', 'original', 'official', 'production', 'broadcast', 'aired', 'the'};
    bool isSeasons(SeasonGroup g) {
      final words = g.name.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty && !beside.contains(w)).toList();
      return g.name.contains('+') == false && words.length == 1 && (words.single == 'seasons' || words.single == 'season');
    }

    int rank(SeasonGroup g) => g.name.toLowerCase() == 'seasons' ? 0 : 1;
    return [for (final g in groups) if (isSeasons(g)) g]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : b.episodes - a.episodes);
  }

  static Future<SeasonLayout?> _layout(int id, _Show show, String group) => _layouts['$id/$group'] ??= () async {
    try {
      final j = await Tmdb.get('/tv/episode_group/$group');
      // a season of TMDB's with more episodes than the group has of it: the rest are asked for
      final has = <int, Set<int>>{};
      for (final g in (j['groups'] as List? ?? const []).whereType<Map>()) {
        for (final e in (g['episodes'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
          final (s, n) = SeasonLayout.ownSpot(e);
          (has[s] ??= {}).add(n);
        }
      }
      final short = [for (final MapEntry(key: s, value: n) in show.seasons.entries) if ((has[s]?.length ?? 0) < n) s]..sort();
      final rest = await Future.wait([for (final s in short) Tmdb.get('/tv/$id/season/$s')]);
      return SeasonLayout.build(j, all: [
        for (final (i, r) in rest.indexed)
          for (final e in (r['episodes'] as List? ?? const []).whereType<Map<String, dynamic>>())
            if (e['episode_number'] is num) {...e, 'season_number': short[i]},
      ]);
    } catch (_) {
      _layouts.remove('$id/$group')?.ignore(); // (asked again next time)
      rethrow;
    }
  }();

  /// [details] with its seasons as [m]'s layout has them.
  static Future<MediaDetails> apply(Media m, MediaDetails details) async {
    final l = await of(m);
    return l == null ? details : details.withSeasons(l.seasons);
  }

  /// The layout [m] is known to have right now. Asks for it when it isn't known yet, and tells
  /// [changed] when it is.
  static SeasonLayout? _known(Media m) {
    if (!_ours(m)) return null;
    final choice = _choice(m.id);
    if (choice == own) return null;
    final known = _now[m.id];
    if (known != null && known.$1 == choice) return known.$2;
    // (once: a show TMDB can't be asked about now isn't asked for at every frame)
    if (_asking.add((m.id, choice))) of(m).ignore();
    return null;
  }

  /// What to call TMDB's episode [season] x [episode] of [m] on screen.
  static EpisodeSpot shown(Media m, int season, int episode) => _known(m)?.shown((season, episode)) ?? (season, episode);

  /// "S2:E5" for an episode of [m], as its layout numbers it.
  static String label(Media m, int? season, int episode, {String gap = ':'}) {
    if (season == null) return episodeLabel(season, episode, gap: gap);
    final (s, e) = shown(m, season, episode);
    return episodeLabel(s, e, gap: gap);
  }

  /// "S02E05" for an episode of [m], as its layout numbers it ("E05" for a run with no seasons).
  static String code(Media m, int season, int episode) {
    final (s, e) = shown(m, season, episode);
    return '${s == 0 ? '' : 'S${s.toString().padLeft(2, '0')}'}E${e.toString().padLeft(2, '0')}';
  }

  @visibleForTesting
  static void debugReset() {
    _shows.clear();
    _layouts.clear();
    _now.clear();
    _groups.clear();
    _asking.clear();
  }
}
