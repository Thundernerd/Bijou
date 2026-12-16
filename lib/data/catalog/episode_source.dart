/// The seasons and episodes of one title, wherever they come from: a TMDB show (split the way
/// its season layout says, season_layouts.dart), a title from a metadata addon (the episodes
/// its details list), or an anime (AniList's run, with ani.zip's titles and stills). The
/// episode explorer, the details pages, the player and Up next all ask one of these.
///
/// What it answers: [EpisodeSource.seasons] (as shown, the layout applied), a season's episodes
/// ([EpisodeSource.season], [EpisodeSource.seasonOf]), and the episode after and before one
/// ([EpisodeSource.after], [EpisodeSource.before]), across seasons.
///
/// Caching and errors are decided here, once, for every kind:
/// - the seasons, and each season's episodes, are asked for once per source; asking again
///   while the first ask is out shares it;
/// - an ask that fails completes with its error and is forgotten, so the next ask tries again.
///   Nothing turns a failure into an empty list: what a caller shows instead (an empty list,
///   a toast, nothing) is its own choice;
/// - a source lives as long as whoever made it keeps it (the details page while it is open,
///   the player, Up next for a few hours). A new one asks again.
library;

import 'package:flutter/foundation.dart';

import '../../screens/player/player_page.dart' show PlayerEpisode;
import '../anime/anilist.dart';
import '../playback/watch_progress.dart' show EpisodeMark;
import 'meta_addons.dart';
import 'season_layouts.dart';
import 'tmdb.dart';

/// One episode, as every screen shows it.
class Episode {
  const Episode(this.season, this.number, this.name, this.overview, this.still, this.runtime, this.aired, {this.rating = 0, this.notOut, this.shown});

  /// TMDB's own season and number for it (an addon's, or for anime season 0 and its number in
  /// the run): what it is played and marked watched by, whatever the layout.
  final int season;
  final int number;
  final String name;
  final String overview;

  /// Its still: a TMDB image path, or a full address.
  final String? still;
  final int? runtime;
  final DateTime? aired;

  /// Out of 10; 0 when unknown.
  final double rating;

  /// Known to be (or not be) out yet; null: go by [aired].
  final bool? notOut;

  /// Where the show's layout has it, when that isn't TMDB's own split (season_layouts.dart).
  final EpisodeSpot? shown;

  /// Its number in the list it's shown in.
  int get shownNumber => shown?.$2 ?? number;

  /// From TMDB's season list. [shown]: its place in a layout that isn't TMDB's own split.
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

  /// When one not out yet is due: its air date, or when nobody knows it (an anime's next
  /// episode), a week from now. Null once it is out.
  DateTime? get due => upcoming ? (aired ?? DateTime.now().add(const Duration(days: 7))) : null;

  /// The still at TMDB's [size] (an address of another site's as it is).
  String? stillUrl([String size = 'w300']) => still == null ? null : (still!.startsWith('http') ? still : 'https://image.tmdb.org/t/p/$size$still');

  PlayerEpisode toPlayer() => PlayerEpisode(season: season, number: number, name: name, runtime: runtime);
  EpisodeMark toMark() => (season: season, number: number, name: name, runtime: runtime);
}

/// The seasons and episodes of [show]. Made as one of its kinds ([ShowEpisodes], [AnimeEpisodes]);
/// see the top of this file for what it answers and how it caches and fails.
abstract class EpisodeSource {
  EpisodeSource(this.show);
  final Media show;

  final _kept = <Object, Future<Object>>{};

  /// Asks [load] once for [key]; a failure is forgotten, so the next ask tries again.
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

  /// How the episodes are split, when that isn't the title's own way: [seasons] and [season]
  /// go by it. Null: no layout (an addon's title, an anime).
  @protected
  Future<SeasonLayout?> get layout async => null;

  /// The seasons, fetched (the kind's own way).
  @protected
  Future<List<Season>> loadSeasons();

  /// Season [n]'s episodes, fetched (the kind's own way).
  @protected
  Future<List<Episode>> loadSeason(int n);

  /// The seasons as shown (the layout applied): real ones first, specials (season 0) last.
  Future<List<Season>> get seasons => _keep('seasons', loadSeasons);

  /// The episodes of season [n] of [seasons].
  Future<List<Episode>> season(int n) => _keep(n, () => loadSeason(n));

  /// The season [e] is in, as [season] has it.
  Future<List<Episode>> seasonOf(PlayerEpisode e) async => season((await layout)?.shown((e.season, e.number))?.$1 ?? e.season);

  /// The episode a show starts on when nothing of it has been watched: the first in its
  /// layout's order, else episode 1 of its first real season (season 0 is usually specials; an
  /// addon's run with no seasons is season 0). Episode 1 of season 1 when the seasons can't be
  /// had.
  Future<PlayerEpisode> get first async {
    if (await layout case final l? when l.order.isNotEmpty) return PlayerEpisode(season: l.order.first.$1, number: l.order.first.$2);
    final all = await seasons.catchError((Object _) => const <Season>[]);
    final s = all.where((s) => s.number > 0).firstOrNull ?? (show.isAddon ? all.firstOrNull : null);
    return PlayerEpisode(season: s?.number ?? 1, number: 1);
  }

  /// The episode [by] places along from [e] in the layout [l].
  Future<Episode?> _along(SeasonLayout l, PlayerEpisode e, int by) async {
    final at = l.order.indexOf((e.season, e.number));
    if (at < 0 || at + by < 0 || at + by >= l.order.length) return null;
    final own = l.order[at + by];
    return (await season(l.shown(own)!.$1)).where((x) => (x.season, x.number) == own).firstOrNull;
  }

  /// The episode after [e]: the next in its season, else the first of the next season
  /// (specials have none after them). Null: [e] is the last.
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

  /// The episode before [e]: the one before it in its season, else the last of the season
  /// before (specials have none before them). Null: [e] is the first.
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

/// A show of TMDB's, or of a metadata addon's: its season layout's split where it has one, else
/// the addon's details for an addon's title, else TMDB's seasons.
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
    // a title from a metadata addon: the episodes its details list
    if (show.isAddon) {
      return [for (final v in (await MetaAddons.meta(show)).season(n)) Episode(n, v.episode, v.name, v.overview, v.thumbnail, v.runtime, v.released)];
    }
    final j = await Tmdb.get('/tv/${show.id}/season/$n');
    return [for (final e in (j['episodes'] as List? ?? const [])) Episode.fromTmdb(n, e as Map<String, dynamic>)];
  }
}

/// An anime's episodes (AniList's count, ani.zip's titles and stills) as one run, season 0.
class AnimeEpisodes extends EpisodeSource {
  AnimeEpisodes(this.anime) : super(anime.media);
  final Anime anime;

  @override
  Future<List<Season>> loadSeasons() async => [Season(0, 'Episodes', anime.episodes ?? 0, anime.year?.toString(), null)];

  /// The whole run, whichever season is asked for.
  @override
  Future<List<Episode>> loadSeason(int n) async => [
    for (final e in await AnimeExtras.episodesOf(anime))
      Episode(0, e.number, e.title, e.overview, e.image, e.runtime, e.aired, rating: e.rating, notOut: e.upcoming),
  ];
}
