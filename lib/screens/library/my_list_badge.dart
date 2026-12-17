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
}

typedef TileBadge = ({TileBadgeKind kind, String text});

/// [progress] is the unfinished episode, [airing] Up next's caught-up answer, [next] its out-already one; checked in
/// that order (airing first, so an answer that also counts as out still says when). Films get none: their progress
/// line says it. [gap] joins a part-watched episode to its percent, so the row's detail line can match its own spacing.
/// Asked inside a [SeasonLayouts.changed] listener, as the labels follow the layout shown.
TileBadge? tileBadge(Media m, {WatchEntry? progress, ({PlayerEpisode next, DateTime at})? airing, PlayerEpisode? next, String gap = ' · '}) {
  if (progress != null) {
    final (s, e) = (progress.season, progress.episode);
    if (s == null || e == null) return null;
    return (kind: TileBadgeKind.watching, text: [SeasonLayouts.label(m, s, e), ?watchedPercent(progress.fraction)].join(gap));
  }
  if (airing != null) {
    return (kind: TileBadgeKind.airing, text: '${SeasonLayouts.label(m, airing.next.season, airing.next.number)} · ${airsIn(airing.at)}');
  }
  if (next != null) return (kind: TileBadgeKind.next, text: 'Next ${SeasonLayouts.label(m, next.season, next.number)}');
  return null;
}

/// Whole percent watched; null under one (a few seconds in reads as nothing, not "0%"). Never reaches 100: past
/// [WatchProgress.finishedAt] the episode counts as finished and isn't shown as part-watched.
String? watchedPercent(double fraction) {
  final pct = (fraction * 100).floor();
  return pct < 1 ? null : '$pct%';
}
