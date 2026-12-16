/// Asks are shared while in flight; a failed ask is forgotten so the next retries. Failures are never turned into empty lists.
library;

import 'package:flutter/foundation.dart';

import '../../screens/player/player_page.dart' show PlayerEpisode;
import '../anime/anilist.dart';
import '../playback/watch_progress.dart' show EpisodeMark;
import 'meta_addons.dart';
import 'season_layouts.dart';
import 'tmdb.dart';

class Episode {
  const Episode(this.season, this.number, this.name, this.overview, this.still, this.runtime, this.aired, {this.rating = 0, this.notOut, this.shown});

  /// TMDB's own season and number (season 0 for anime): what it's played and marked watched by, whatever the layout.
  final int season;
  final int number;
  final String name;
  final String overview;

  final String? still;
  final int? runtime;
  final DateTime? aired;

  final double rating;

  final bool? notOut;

  final EpisodeSpot? shown;

  int get shownNumber => shown?.$2 ?? number;

  factory Episode.fromTmdb(int season, Map<String, dynamic> j, {EpisodeSpot? shown}) {
    final number = j['episode_number'] as int;
    return Episode(
      season,
      number,
      (j['name'] as String?)?.trim().isNotEmpty == true ? j['name'] as String : 'Episode ${shown?.$2 ?? number}',
      (j['overview'] as String?) ?? '',
      j['still_path'] as String?,
      (j['runtime'] as num?)?.toInt(),
      DateTime.tryParse((j['air_date'] as String?) ?? ''),
      rating: (j['vote_average'] as num?)?.toDouble() ?? 0,
      shown: shown,
    );
  }

  bool get upcoming => notOut ?? (aired != null && aired!.isAfter(DateTime.now()));

  DateTime? get due => upcoming ? (aired ?? DateTime.now().add(const Duration(days: 7))) : null;

  String? stillUrl([String size = 'w300']) => still == null ? null : (still!.startsWith('http') ? still : 'https://image.tmdb.org/t/p/$size$still');

  PlayerEpisode toPlayer() => PlayerEpisode(season: season, number: number, name: name, runtime: runtime);
  EpisodeMark toMark() => (season: season, number: number, name: name, runtime: runtime);
}

abstract class EpisodeSource {
  EpisodeSource(this.show);
  final Media show;

  final _kept = <Object, Future<Object>>{};

  Future<T> _keep<T extends Object>(Object key, Future<T> Function() load) {
    if (_kept[key] case final Future<T> kept) return kept;
    final asked = load();
    _kept[key] = asked;
    // (heard first, before the caller's own handlers: a retry from those asks again)
    asked.then<void>((_) {}, onError: (Object _) {
      if (identical(_kept[key], asked)) _kept.remove(key);
    });
    return asked;
  }

  @protected
  Future<SeasonLayout?> get layout async => null;

  @protected
  Future<List<Season>> loadSeasons();

  @protected
  Future<List<Episode>> loadSeason(int n);

  Future<List<Season>> get seasons => _keep('seasons', loadSeasons);

  Future<List<Episode>> season(int n) => _keep(n, () => loadSeason(n));

  Future<List<Episode>> seasonOf(PlayerEpisode e) async => season((await layout)?.shown((e.season, e.number))?.$1 ?? e.season);

  Future<PlayerEpisode> get first async {
    if (await layout case final l? when l.order.isNotEmpty) return PlayerEpisode(season: l.order.first.$1, number: l.order.first.$2);
    final all = await seasons.catchError((Object _) => const <Season>[]);
    final s = all.where((s) => s.number > 0).firstOrNull ?? (show.isAddon ? all.firstOrNull : null);
    return PlayerEpisode(season: s?.number ?? 1, number: 1);
  }

  Future<Episode?> _along(SeasonLayout l, PlayerEpisode e, int by) async {
    final at = l.order.indexOf((e.season, e.number));
    if (at < 0 || at + by < 0 || at + by >= l.order.length) return null;
    final own = l.order[at + by];
    return (await season(l.shown(own)!.$1)).where((x) => (x.season, x.number) == own).firstOrNull;
  }

  Future<Episode?> after(PlayerEpisode e) async {
    if (await layout case final l?) return _along(l, e, 1);
    final eps = await season(e.season);
    final i = eps.indexWhere((x) => x.number == e.number);
    if (i >= 0 && i + 1 < eps.length) return eps[i + 1];
    if (e.season == 0) return null;
    final later = (await seasons).where((s) => s.number > e.season).toList();
    if (later.isEmpty) return null;
    final next = await season(later.first.number);
    return next.isEmpty ? null : next.first;
  }

  Future<Episode?> before(PlayerEpisode e) async {
    if (await layout case final l?) return _along(l, e, -1);
    final eps = await season(e.season);
    final i = eps.indexWhere((x) => x.number == e.number);
    if (i > 0) return eps[i - 1];
    if (e.season == 0) return null;
    final earlier = (await seasons).where((s) => s.number > 0 && s.number < e.season).toList();
    if (earlier.isEmpty) return null;
    final prev = await season(earlier.last.number);
    return prev.isEmpty ? null : prev.last;
  }
}

class ShowEpisodes extends EpisodeSource {
  ShowEpisodes(super.show);

  /// (Read once: a source made before another layout is picked keeps the one it had.)
  late final Future<SeasonLayout?> _layout = SeasonLayouts.of(show);

  @override
  Future<SeasonLayout?> get layout => _layout;

  @override
  Future<List<Season>> loadSeasons() async {
    final l = await layout;
    final list = [for (final s in l?.seasons ?? (await HomeFeed.instance.details(show)).seasons) if (s.episodes > 0) s];
    list.sort((a, b) => a.number == 0 ? 1 : (b.number == 0 ? -1 : a.number.compareTo(b.number)));
    return list;
  }

  @override
  Future<List<Episode>> loadSeason(int n) async {
    if (await layout case final l?) {
      return [for (final (i, e) in l.episodes(n).indexed) Episode.fromTmdb(SeasonLayout.ownSpot(e).$1, e, shown: (n, i + 1))];
    }
    if (show.isAddon) {
      return [for (final v in (await MetaAddons.meta(show)).season(n)) Episode(n, v.episode, v.name, v.overview, v.thumbnail, v.runtime, v.released)];
    }
    final j = await Tmdb.get('/tv/${show.id}/season/$n');
    return [for (final e in (j['episodes'] as List? ?? const [])) Episode.fromTmdb(n, e as Map<String, dynamic>)];
  }
}

class AnimeEpisodes extends EpisodeSource {
  AnimeEpisodes(this.anime) : super(anime.media);
  final Anime anime;

  @override
  Future<List<Season>> loadSeasons() async => [Season(0, 'Episodes', anime.episodes ?? 0, anime.year?.toString(), null)];

  @override
  Future<List<Episode>> loadSeason(int n) async => [
    for (final e in await AnimeExtras.episodesOf(anime))
      Episode(0, e.number, e.title, e.overview, e.image, e.runtime, e.aired, rating: e.rating, notOut: e.upcoming),
  ];
}
