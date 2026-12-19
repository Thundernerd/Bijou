import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/anime/anilist.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/profiles/profile_stores.dart';
import '../../data/catalog/episode_source.dart';
import '../../data/catalog/season_layouts.dart';
import '../player/player_page.dart' show PlayerEpisode;

/// Answers are cached on the device with the episode they follow, so reopening Home asks nothing; asked again only
/// when the show moves on, an unreleased episode is due, or after a few days of "nothing after it".
abstract final class UpNext {
  static const window = Duration(days: 90);

  static const recheck = Duration(days: 3);
  static const overRecheck = Duration(days: 30);

  static const retry = Duration(minutes: 10);

  static const _key = 'watch.upNext';

  static final answered = ValueNotifier<int>(0);

  static final _answers = <String, _Answer>{};
  static SharedPreferences? _prefs;
  static Future<void>? _loading;

  static Future<void> initialize() => _loading ??= () async {
    final p = _prefs = await SharedPreferences.getInstance();
    try {
      final raw = p.getString(_key);
      if (raw == null) return;
      (json.decode(raw) as Map).forEach((k, v) {
        final a = _Answer.fromJson(v as Map);
        if (a != null) _answers['$k'] = a;
      });
      answered.value++;
    } catch (_) {}
  }();

  static Future<void> reload() async {
    _answers.clear();
    _loading = null;
    await initialize();
    answered.value++;
  }

  static final store = ProfileStore(name: 'upNext', keys: const {_key}, load: initialize, reload: reload);

  static bool couldHaveNext(WatchEntry e, [DateTime? now]) => _could(e, now ?? DateTime.now());

  /// [listed]: for My List, which shows where every saved show stands, so neither taking it off Continue watching
  /// ([WatchEntry.hidden]) nor leaving it longer than the [window] loses its next episode there, and an episode it
  /// counts as watched though its place is back at the start (as some synced or imported entries come) is finished.
  static bool _could(WatchEntry e, DateTime now, {bool listed = false}) =>
      e.season != null &&
      e.episode != null &&
      e.media.isTv &&
      (e.finished || (listed && e.position == Duration.zero && e.seen(_item(e)))) &&
      (listed || (!e.hidden && now.difference(e.updated) < window));

  /// The next episode once it's out. [listed]: as My List asks ([_could]).
  static PlayerEpisode? of(WatchEntry e, {bool listed = false}) {
    final now = DateTime.now();
    if (!_could(e, now, listed: listed)) return null;
    final a = _answers[e.media.key];
    if (a == null || a.after != _item(e) || a.next == null) return null;
    final out = a.out;
    return out == null || !out.isAfter(now) ? a.next : null;
  }

  /// Caught up: the last episode played is finished and the one after it isn't out yet, with a known release
  /// [at] (no guessed dates). From the cached answers only, so asks nothing; null when not caught up, unknown or over.
  static ({PlayerEpisode next, DateTime at})? airing(WatchEntry e) => switch (notOut(e)) {
    (:final next, :final DateTime at) => (next: next, at: at),
    _ => null,
  };

  /// Caught up, as [airing], but also when the next episode is known and its release isn't ([at] null: never a guessed
  /// date). [listed]: as My List asks ([_could]).
  static ({PlayerEpisode next, DateTime? at})? notOut(WatchEntry e, {bool listed = false}) {
    final now = DateTime.now();
    if (!_could(e, now, listed: listed)) return null;
    final a = _answers[e.media.key];
    final next = a?.next, out = a?.out, at = a?.airs;
    if (a == null || a.after != _item(e) || next == null) return null;
    if (at != null) return at.isAfter(now) ? (next: next, at: at) : null;
    return out != null && out.isAfter(now) ? (next: next, at: null) : null;
  }

  /// The episode a show carries on at: the last one played if it isn't finished, else the one after it (null: not
  /// known yet, or nothing after it). What the details' Play pill plays and where its episodes open.
  static PlayerEpisode? carryOn(WatchEntry e) {
    if (e.blank || !e.media.isTv || e.season == null || e.episode == null) return null;
    return e.finished ? of(e) : PlayerEpisode(season: e.season!, number: e.episode!, name: e.episodeName);
  }

  /// Where a show's details carry on, for their Play pill and where their episodes open: [carryOn] while it knows.
  /// Past a finished episode with Up next not answering (not asked yet, or out of its [window]), the seasons say: the
  /// next one they count if it's out by [lastOut] (TMDB's last aired), else the one watched, so after the finale Play
  /// offers it again rather than going back to S1 E1. Null: nothing played.
  static PlayerEpisode? landing(WatchEntry e, {List<Season> seasons = const [], EpisodeSpot? lastOut}) {
    final known = carryOn(e);
    if (known != null || e.blank || !e.media.isTv || e.season == null || e.episode == null) return known;
    final watched = (e.season!, e.episode!);
    final next = _following(e.media, watched, seasons);
    if (next == null || (lastOut != null && next.$1 > 0 && _later(next, lastOut))) {
      return PlayerEpisode(season: watched.$1, number: watched.$2, name: e.episodeName);
    }
    return PlayerEpisode(season: next.$1, number: next.$2);
  }

  /// TMDB's own season and number of the episode after [own], as the layout shown orders them, else as [seasons]
  /// count them: the rest of its season, then the next season's first (none after season 0, as [EpisodeSource.after]).
  static EpisodeSpot? _following(Media m, EpisodeSpot own, List<Season> seasons) {
    if (SeasonLayouts.known(m) case final l?) {
      final at = l.order.indexOf(own);
      return at < 0 || at + 1 >= l.order.length ? null : l.order[at + 1];
    }
    final (s, n) = own;
    final count = seasons.where((x) => x.number == s).firstOrNull?.episodes ?? 0;
    if (n < count) return (s, n + 1);
    if (s == 0) return null;
    final later = [for (final x in seasons) if (x.number > s && x.episodes > 0) x.number];
    return later.isEmpty ? null : (later.reduce((a, b) => a < b ? a : b), 1);
  }

  static bool _later(EpisodeSpot a, EpisodeSpot b) => a.$1 != b.$1 ? a.$1 > b.$1 : a.$2 > b.$2;

  static bool asking(WatchEntry e) => _queue.contains(e.media.key) || _inFlight?.$1 == e.media.key;

  static void lookUp(List<WatchEntry> entries) {
    final loaded = _prefs != null;
    if (!loaded) {
      initialize().then((_) => lookUp(WatchProgress.entries.value), onError: (Object _) {});
      return;
    }
    final now = DateTime.now();
    _queue
      ..clear()
      ..addAll([
        for (final e in entries)
          if (_needs(e, now)) e.media.key,
      ]);
    _run();
  }

  static String _item(WatchEntry e) => WatchProgress.itemKey(season: e.season, episode: e.episode);

  static bool _needs(WatchEntry e, DateTime now) {
    if (!_could(e, now, listed: MyList.has(e.media))) return false;
    final key = e.media.key, item = _item(e);
    if (_inFlight == (key, item)) return false;
    final failed = _failed[key];
    if (failed != null && failed.$1 == item && now.difference(failed.$2) < retry) return false;
    final a = _answers[key];
    return a == null || a.after != item || !a.fresh(now);
  }

  static final _queue = <String>[];

  static (String, String)? _inFlight;

  static final _failed = <String, (String, DateTime)>{};

  /// Kept for a while, so after an episode is marked watched on the card the season is already here.
  static final _stores = <String, (EpisodeSource, DateTime)>{};
  static const _storeLife = Duration(hours: 6);

  /// Changes on each [debugReset], so a question from before it is dropped.
  static int _round = 0;
  static bool _busy = false;

  static Future<void> _run() async {
    if (_busy) return;
    _busy = true;
    final round = _round;
    try {
      while (_queue.isNotEmpty && round == _round) {
        final key = _queue.removeAt(0);
        final e = WatchProgress.entries.value.where((x) => x.media.key == key).firstOrNull;
        final now = DateTime.now();
        if (e == null || !_needs(e, now)) continue;
        final item = _item(e);
        _inFlight = (key, item);
        try {
          final a = await _ask(e, now);
          if (round != _round) return;
          _answers[key] = a;
          _failed.remove(key);
          _save();
        } catch (_) {
          if (round != _round) return;
          _failed[key] = (item, DateTime.now());
        } finally {
          if (round == _round) _inFlight = null;
        }
        answered.value++;
      }
    } finally {
      if (round == _round) _busy = false;
    }
  }

  static Future<_Answer> _ask(WatchEntry e, DateTime now) async {
    final key = e.media.key;
    final kept = _stores[key];
    Anime? anime;
    final EpisodeSource store;
    if (kept != null && now.difference(kept.$2) < _storeLife) {
      store = kept.$1;
      if (store is AnimeEpisodes) anime = store.anime;
    } else {
      if (e.media.anime) anime = await AniList.details(e.media.id);
      store = anime != null ? AnimeEpisodes(anime) : ShowEpisodes(e.media);
      _stores[key] = (store, now);
    }
    final next = await store.after(PlayerEpisode(season: e.season!, number: e.episode!));
    return _Answer(
      after: _item(e),
      asked: now,
      next: next?.toPlayer(),
      // (an anime's that isn't out yet has a date even when nobody knows it: a week from now)
      out: next?.due,
      airs: next == null || !next.upcoming
          ? null
          : (anime != null && anime.nextEpisode == next.number ? anime.nextEpisodeAt : null) ?? next.aired,
      over: next == null && await _over(e.media, anime),
    );
  }

  static Future<bool> _over(Media m, Anime? anime) async {
    if (anime != null) return anime.status == 'FINISHED' || anime.status == 'CANCELLED';
    try {
      final status = (await HomeFeed.instance.details(m)).status?.toLowerCase() ?? '';
      return status == 'ended' || status == 'canceled' || status == 'cancelled';
    } catch (_) {
      return false;
    }
  }

  static void _save() {
    final keys = {for (final e in WatchProgress.entries.value) e.media.key};
    _answers.removeWhere((k, _) => !keys.contains(k));
    _stores.removeWhere((k, _) => !keys.contains(k));
    _prefs?.setString(_key, json.encode({for (final MapEntry(:key, :value) in _answers.entries) key: value.toJson()}));
  }

  @visibleForTesting
  static void debugReset() {
    _round++;
    _busy = false;
    _queue.clear();
    _inFlight = null;
    _failed.clear();
    _stores.clear();
    _answers.clear();
    _prefs?.remove(_key);
  }
}

class _Answer {
  const _Answer({required this.after, required this.asked, this.next, this.out, this.airs, this.over = false});

  final String after;
  final DateTime asked;

  final PlayerEpisode? next;

  final DateTime? out;

  /// When [next] is set to release, when that's known ([out] guesses a week ahead when it isn't).
  final DateTime? airs;

  final bool over;

  /// An episode not out yet is asked about again once due (dates move), and "nothing after it" after a few days.
  bool fresh(DateTime now) {
    final age = now.difference(asked);
    if (next == null) return age < (over ? UpNext.overRecheck : UpNext.recheck);
    final due = out;
    return due == null || (now.isBefore(due) && age < UpNext.recheck);
  }

  Map<String, dynamic> toJson() => {
    'a': after,
    't': asked.millisecondsSinceEpoch,
    if (next case final n?) 'n': {'s': n.season, 'e': n.number, 'name': ?n.name, 'r': ?n.runtime},
    if (out case final o?) 'o': o.millisecondsSinceEpoch,
    if (airs case final w?) 'w': w.millisecondsSinceEpoch,
    if (over) 'x': true,
  };

  static _Answer? fromJson(Map j) {
    try {
      final n = j['n'] as Map?;
      return _Answer(
        after: j['a'] as String,
        asked: DateTime.fromMillisecondsSinceEpoch(j['t'] as int),
        next: n == null ? null : PlayerEpisode(season: n['s'] as int, number: n['e'] as int, name: n['name'] as String?, runtime: n['r'] as int?),
        out: j['o'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['o'] as int),
        airs: j['w'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['w'] as int),
        over: j['x'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
