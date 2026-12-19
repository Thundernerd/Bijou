import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../details/details_page.dart' show airsIn;
import '../player/player_page.dart' show PlayerEpisode;

/// Where a show on My List stands, worded once for both the poster's badge and the row's detail line.
enum TileBadgeKind {
  /// Part-watched: the episode and how far in ("S2:E8 · 42%").
  watching,

  /// Caught up and the next isn't out yet: it and when ("S2:E5 · 3d 4h").
  airing,

  /// Finished the last one played and the next is out ("Next S1:E2").
  next,

  /// Not started: where it starts ("Start S1:E1"), as Play starts it.
  start,
}

typedef TileBadge = ({TileBadgeKind kind, String text});

/// [progress] is the unfinished episode, [airing] Up next's caught-up answer, [next] its out-already one, [start] the
/// first episode of a show not started; checked in that order (airing first, so an answer that also counts as out
/// still says when). An airing answer with no known date says "TBA" rather than guess one. Films get none: their
/// progress line says it. [gap] joins a part-watched episode to its percent, so the row's detail line can match its own
/// spacing. Asked inside a [SeasonLayouts.changed] listener, as the labels follow the layout shown.
TileBadge? tileBadge(
  Media m, {
  WatchEntry? progress,
  ({PlayerEpisode next, DateTime? at})? airing,
  PlayerEpisode? next,
  PlayerEpisode? start,
  String gap = ' · ',
}) {
  if (progress != null) {
    final (s, e) = (progress.season, progress.episode);
    if (s == null || e == null) return null;
    return (kind: TileBadgeKind.watching, text: [SeasonLayouts.label(m, s, e), ?watchedPercent(progress.fraction)].join(gap));
  }
  if (airing != null) {
    final at = airing.at;
    return (kind: TileBadgeKind.airing, text: '${SeasonLayouts.label(m, airing.next.season, airing.next.number)} · ${at == null ? 'TBA' : airsIn(at)}');
  }
  if (next != null) return (kind: TileBadgeKind.next, text: 'Next ${SeasonLayouts.label(m, next.season, next.number)}');
  if (start != null) return (kind: TileBadgeKind.start, text: 'Start ${SeasonLayouts.label(m, start.season, start.number)}');
  return null;
}

/// Where a saved show stands when Up next has nothing to say about it: [airing] when it hasn't premiered yet (its first
/// air date, from the list's own copy), else [start] when nothing of it is played, or [next] when the episode last
/// played was marked unwatched again (Play carries on there, as [UpNext.carryOn] does); one that's still counted as
/// watched is Up next's to answer. [entry] is its watch entry.
/// The first episode is the shown layout's first when it's known, else S1 E1 (an anime's E1), as Play starts.
({({PlayerEpisode next, DateTime? at})? airing, PlayerEpisode? next, PlayerEpisode? start}) listedFallback(Media m, WatchEntry? entry, {DateTime? now}) {
  const none = (airing: null, next: null, start: null);
  if (!m.isTv) return none;
  if (entry != null && !entry.blank) {
    final (s, e) = (entry.season, entry.episode);
    if (s == null || e == null || entry.finished || entry.position > Duration.zero) return none;
    if (entry.seen(WatchProgress.itemKey(season: s, episode: e))) return none;
    return (airing: null, next: PlayerEpisode(season: s, number: e, name: entry.episodeName), start: null);
  }
  final first = switch (SeasonLayouts.known(m)?.order) {
    final o? when o.isNotEmpty => PlayerEpisode(season: o.first.$1, number: o.first.$2),
    _ => PlayerEpisode(season: m.anime ? 0 : 1, number: 1),
  };
  final premiere = DateTime.tryParse(m.date);
  if (premiere != null && premiere.isAfter(now ?? DateTime.now())) return (airing: (next: first, at: premiere), next: null, start: null);
  return (airing: null, next: null, start: first);
}

/// Whole percent watched; null under one (a few seconds in reads as nothing, not "0%"). Never reaches 100: past
/// [WatchProgress.finishedAt] the episode counts as finished and isn't shown as part-watched.
String? watchedPercent(double fraction) {
  final pct = (fraction * 100).floor();
  return pct < 1 ? null : '$pct%';
}
