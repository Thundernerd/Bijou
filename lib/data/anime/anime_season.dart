import 'package:flutter/foundation.dart';

import 'anilist.dart';

/// An AniList season of a year, as the Anime tab's Seasonal view shows it.
///
/// "This season" is the calendar quarter in local time (Winter = Jan–Mar … Fall = Oct–Dec): cours start in January,
/// April, July and October. (AniList's docs count December in the next Winter, which would show titles that have not
/// started yet.) Titles keep the season AniList gives them; only the starting season is worked out here.
@immutable
class AnimeSeason implements Comparable<AnimeSeason> {
  const AnimeSeason(this.code, this.year);

  /// WINTER, SPRING, SUMMER or FALL: AniList's MediaSeason.
  final String code;
  final int year;

  static const order = ['WINTER', 'SPRING', 'SUMMER', 'FALL'];

  factory AnimeSeason.of(DateTime local) => AnimeSeason(order[(local.month - 1) ~/ 3], local.year);

  /// (tests set it: today's date decides which season is current, and which is the last)
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static AnimeSeason current() => AnimeSeason.of(clock());

  /// The Year picker's floor.
  static const first = AnimeSeason('WINTER', 1940);

  /// Only the next season has anything listed yet.
  static AnimeSeason get last => current().next;

  int get _rank => year * 4 + order.indexOf(code);

  AnimeSeason get next => code == 'FALL' ? AnimeSeason('WINTER', year + 1) : AnimeSeason(order[order.indexOf(code) + 1], year);
  AnimeSeason get previous => code == 'WINTER' ? AnimeSeason('FALL', year - 1) : AnimeSeason(order[order.indexOf(code) - 1], year);

  bool get hasPrevious => compareTo(first) > 0;
  bool get hasNext => compareTo(last) < 0;
  bool get isCurrent => this == current();

  String get label => '${animeSeasons[code]} $year';

  /// The query as AniList is asked it: one season of one year (sent as `season` + `seasonYear`).
  AnimeQuery applyTo(AnimeQuery q) => q.copyWith(season: code, yearFrom: year, yearTo: year);

  bool operator >(AnimeSeason other) => compareTo(other) > 0;
  bool operator <(AnimeSeason other) => compareTo(other) < 0;

  @override
  int compareTo(AnimeSeason other) => _rank.compareTo(other._rank);

  @override
  bool operator ==(Object other) => other is AnimeSeason && other._rank == _rank;

  @override
  int get hashCode => _rank.hashCode;

  @override
  String toString() => label;
}

/// The Anime tab's two views, kept in [AppSettings.animeView] by [key].
enum AnimeView {
  browse,
  seasonal;

  String get key => name;

  static AnimeView fromKey(String k) => k == 'seasonal' ? seasonal : browse;
}
