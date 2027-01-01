import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../details/details_page.dart' show airsIn;
import '../player/player_page.dart' show PlayerEpisode;

/// Where a show on My List stands, worded once for both the poster's badge and the row's detail line.
enum TileBadgeKind {
  /// Part-watched: the episode ("S2:E8"); the progress line says how far in.
  watching,

  /// Caught up and the next isn't out yet: it and when ("S2:E5 in 3d 4h").
  airing,

  /// Finished the last one played and the next is out ("Next S1:E2").
  next,
}

typedef TileBadge = ({TileBadgeKind kind, String text});

/// [progress] is the unfinished episode, [airing] Up next's caught-up answer, [next] its out-already one; checked in
/// that order (airing first, so an answer that also counts as out
/// still says when). An airing answer with no known date says "TBA" rather than guess one. Films get none: their
/// progress line says it. Asked inside a [SeasonLayouts.changed] listener, as the labels follow the layout shown.
TileBadge? tileBadge(
  Media m, {
  WatchEntry? progress,
  ({PlayerEpisode next, DateTime? at})? airing,
  PlayerEpisode? next,
}) {
  if (progress != null) {
    final (s, e) = (progress.season, progress.episode);
    if (s == null || e == null) return null;
    return (kind: TileBadgeKind.watching, text: SeasonLayouts.label(m, s, e));
  }
  if (airing != null) {
    final at = airing.at;
    final when = at == null ? 'TBA' : (at.isAfter(DateTime.now()) ? 'in ${airsIn(at)}' : 'now');
    return (kind: TileBadgeKind.airing, text: '${SeasonLayouts.label(m, airing.next.season, airing.next.number)} $when');
  }
  if (next != null) return (kind: TileBadgeKind.next, text: 'Next ${SeasonLayouts.label(m, next.season, next.number)}');
  return null;
}

/// The episode to carry on with when the one last played was marked unwatched again (its place back at the start and
/// not counted watched): Play carries on there, as [UpNext.carryOn] does. Null otherwise, and for shows not started:
/// those get no badge.
PlayerEpisode? unwatchedAgain(Media m, WatchEntry? entry) {
  if (!m.isTv || entry == null || entry.blank) return null;
  final (s, e) = (entry.season, entry.episode);
  if (s == null || e == null || entry.finished || entry.position > Duration.zero) return null;
  if (entry.seen(WatchProgress.itemKey(season: s, episode: e))) return null;
  return PlayerEpisode(season: s, number: e, name: entry.episodeName);
}
