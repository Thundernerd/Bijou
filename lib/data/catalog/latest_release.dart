import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../anime/anilist.dart';
import 'tmdb.dart';

/// When each title on My List last had something released, for the "Recently released" sort.
class LatestRelease {
  /// Looked-up dates by media key: a show's newest aired episode.
  static final dates = ValueNotifier<Map<String, DateTime>>(const {});
  /// Whether a lookup is running.
  static final busy = ValueNotifier<bool>(false);

  static const _key = 'mylist.latest';
  static const _fresh = Duration(hours: 12);

  static final _checked = <String, DateTime>{};
  static SharedPreferences? _prefs;
  static Future<void>? _running;
  static bool _again = false;
  static List<Media> _pending = const [];

  /// The looked-up date for [m], else its saved release date or year.
  static DateTime? of(Media m) {
    final known = dates.value[m.key];
    if (known != null) return known;
    final d = DateTime.tryParse(m.date);
    if (d != null) return d;
    final y = int.tryParse(m.year ?? '');
    return y == null ? null : DateTime(y);
  }

  /// Looks up the shows among [titles] not checked in the last 12 hours.
  static void refresh(List<Media> titles) {
    _pending = titles;
    if (_running != null) {
      _again = true;
      return;
    }
    _running = _run().whenComplete(() {
      _running = null;
      if (_again) {
        _again = false;
        refresh(_pending);
      } else {
        busy.value = false;
      }
    });
  }

  static Future<void> _run() async {
    await _load();
    final now = DateTime.now();
    bool stale(Media m) => !(_checked[m.key]?.isAfter(now.subtract(_fresh)) ?? false);
    final shows = _pending.where((m) => m.isTv && !m.anime && m.tmdbKnown && m.id > 0 && stale(m)).toList();
    final anime = _pending.where((m) => m.anime && stale(m)).toList();
    if (shows.isEmpty && anime.isEmpty) return;
    busy.value = true;

    final found = <String, DateTime>{};
    var next = 0;
    Future<void> worker() async {
      while (next < shows.length) {
        final m = shows[next++];
        try {
          final j = await Tmdb.get('/tv/${m.id}');
          final d = DateTime.tryParse('${j['last_air_date'] ?? ''}') ?? DateTime.tryParse('${j['first_air_date'] ?? ''}');
          if (d != null) found[m.key] = d;
        } catch (_) {}
        _checked[m.key] = now;
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (found.isNotEmpty) _publish(found);

    final aniFound = <String, DateTime>{};
    for (var i = 0; i < anime.length; i += 50) {
      final part = anime.skip(i).take(50).toList();
      try {
        final d = await AniList.query(
          'query (\$ids: [Int]) { Page(perPage: 50) { media(id_in: \$ids, type: ANIME) { '
          'id startDate { year month day } endDate { year month day } nextAiringEpisode { episode airingAt } } } }',
          {'ids': [for (final m in part) m.id]},
        );
        for (final j in ((d['Page'] as Map)['media'] as List).cast<Map<String, dynamic>>()) {
          final at = _animeLatest(j);
          if (at != null) aniFound['anime/${j['id']}'] = at;
        }
      } catch (_) {}
      for (final m in part) {
        _checked[m.key] = now;
      }
    }
    if (aniFound.isNotEmpty) _publish(aniFound);
    await _save();
  }

  static DateTime? _animeLatest(Map<String, dynamic> j) {
    final next = j['nextAiringEpisode'] as Map?;
    if (next != null && (next['episode'] as num? ?? 1) > 1 && next['airingAt'] is num) {
      final due = DateTime.fromMillisecondsSinceEpoch((next['airingAt'] as num).toInt() * 1000);
      final last = due.subtract(const Duration(days: 7));
      final now = DateTime.now();
      return last.isAfter(now) ? now : last;
    }
    return _fuzzy(j['endDate']) ?? _fuzzy(j['startDate']);
  }

  static DateTime? _fuzzy(Object? d) {
    if (d is! Map || d['year'] is! num) return null;
    return DateTime((d['year'] as num).toInt(), (d['month'] as num? ?? 1).toInt(), (d['day'] as num? ?? 1).toInt());
  }

  static void _publish(Map<String, DateTime> found) => dates.value = {...dates.value, ...found};

  static Future<void> _load() async {
    if (_prefs != null) return;
    final p = _prefs = await SharedPreferences.getInstance();
    try {
      final raw = p.getString(_key);
      if (raw == null) return;
      final got = <String, DateTime>{};
      for (final MapEntry(:key, :value) in (json.decode(raw) as Map<String, dynamic>).entries) {
        final v = (value as List).cast<num>();
        got[key] = DateTime.fromMillisecondsSinceEpoch(v[0].toInt());
        _checked[key] = DateTime.fromMillisecondsSinceEpoch(v[1].toInt());
      }
      dates.value = {...got, ...dates.value};
    } catch (_) {}
  }

  static Future<void> _save() async {
    final wanted = {for (final m in _pending) m.key};
    final out = <String, List<int>>{
      for (final MapEntry(:key, :value) in dates.value.entries)
        if (wanted.contains(key))
          if (_checked[key] case final c?) key: [value.millisecondsSinceEpoch, c.millisecondsSinceEpoch],
    };
    await _prefs?.setString(_key, json.encode(out));
  }
}
