// A layout only changes what is shown: an episode goes by TMDB's own season and number everywhere else.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../app_settings.dart';
import 'tmdb.dart';

typedef SeasonGroup = ({String id, String name, int type, int groups, int episodes});

typedef EpisodeSpot = (int season, int episode);

class SeasonLayout {
  SeasonLayout._(this.id, this.name, this.seasons, this._episodes, this.complete) {
    for (final s in seasons) {
      for (final (i, e) in _episodes[s.number]!.indexed) {
        final own = ownSpot(e);
        if (_shown.containsKey(own)) continue;
        _shown[own] = (s.number, i + 1);
        order.add(own);
      }
    }
  }

  final String id;
  final String name;
  final List<Season> seasons;

  final bool complete;
  final Map<int, List<Map<String, dynamic>>> _episodes;
  final _shown = <EpisodeSpot, EpisodeSpot>{};

  final order = <EpisodeSpot>[];

  List<Map<String, dynamic>> episodes(int number) => _episodes[number] ?? const [];

  EpisodeSpot? shown(EpisodeSpot own) => _shown[own];

  static EpisodeSpot ownSpot(Map<String, dynamic> e) => ((e['season_number'] as num?)?.toInt() ?? 0, (e['episode_number'] as num?)?.toInt() ?? 0);

  static final _numbered = RegExp(r'^season\s*0*(\d+)\b', caseSensitive: false);
  static final _specials = RegExp(r'\b(specials?|ovas?|oads?|extras?)\b', caseSensitive: false);

  static SeasonLayout? build(Map<String, dynamic> j, {List<Map<String, dynamic>> all = const []}) {
    int at(Map m) => (m['order'] as num?)?.toInt() ?? 0;
    final groups = [for (final g in (j['groups'] as List? ?? const []).whereType<Map<String, dynamic>>()) g]..sort((a, b) => at(a) - at(b));
    final parts = <({String name, List<Map<String, dynamic>> episodes})>[];
    for (final g in groups) {
      final name = '${g['name'] ?? ''}'.trim();
      final episodes = [for (final e in (g['episodes'] as List? ?? const []).whereType<Map<String, dynamic>>()) if (e['episode_number'] is num) e]
        ..sort((a, b) => at(a) - at(b));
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

  static final _now = <int, (String, SeasonLayout?)>{};
  static final _groups = <int, List<SeasonGroup>>{};
  static final _asking = <(int, String)>{};
  static final _arrived = ValueNotifier<int>(0);

  static final Listenable changed = Listenable.merge([_arrived, AppSettings.preferSeasonGroups, AppSettings.seasonLayouts]);

  static const own = '';

  static bool _ours(Media m) => m.isTv && !m.anime && !m.isAddon;

  static Map<String, dynamic> get _picked {
    try {
      final j = json.decode(AppSettings.seasonLayouts.value);
      return j is Map<String, dynamic> ? j : const {};
    } catch (_) {
      return const {};
    }
  }

  static String? picked(int id) => _picked['$id'] as String?;

  static void pick(Media m, String group) => AppSettings.seasonLayouts.set(json.encode({..._picked, '${m.id}': group}));

  static String choice(Media m) => _choice(m.id);
  static String _choice(int id) => picked(id) ?? (AppSettings.preferSeasonGroups.value ? '*' : own);

  static List<SeasonGroup> groups(Media m) => _ours(m) ? _groups[m.id] ?? const [] : const [];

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
    _shows.remove(id)?.ignore();
    Error.throwWithStackTrace(e, t);
  });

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
          if (l == null || !l.complete) continue;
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

  /// Only groups called just that ("Seasons", "TV Seasons"): "Netflix Seasons" and "Seasons + OVAs" are something else.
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
      _layouts.remove('$id/$group')?.ignore();
      rethrow;
    }
  }();

  static Future<MediaDetails> apply(Media m, MediaDetails details) async {
    final l = await of(m);
    return l == null ? details : details.withSeasons(l.seasons);
  }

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

  /// The layout shown for [m] if it's in (asked for once if not); null: TMDB's own seasons, or not here yet.
  static SeasonLayout? known(Media m) => _known(m);

  static EpisodeSpot shown(Media m, int season, int episode) => _known(m)?.shown((season, episode)) ?? (season, episode);

  static String label(Media m, int? season, int episode, {String gap = ':'}) {
    if (season == null) return episodeLabel(season, episode, gap: gap);
    final (s, e) = shown(m, season, episode);
    return episodeLabel(s, e, gap: gap);
  }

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
