/// One `FutureProvider.autoDispose.family` per fetch, keyed by the page's [Media]; retry with `ref.invalidate`;
/// store and setting dependencies go through a small provider using [ListenTo.listenTo].
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/catalog/episode_source.dart';
import '../../data/catalog/franchise.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart';

/// Riverpod would otherwise retry up to ten times; the page shows the error with its own Retry.
Duration? noRetry(int _, Object _) => null;

extension ListenTo on Ref {
  void listenTo(Listenable listenable) {
    listenable.addListener(invalidateSelf);
    onDispose(() => listenable.removeListener(invalidateSelf));
  }
}

/// Only a different choice is passed on: an == value wakes nobody.
final seasonLayoutProvider = Provider.autoDispose.family<String?, Media>((ref, media) {
  if (!media.isTv) return null;
  ref.listenTo(SeasonLayouts.changed);
  return SeasonLayouts.choice(media);
});

/// Keyed by the [Media] object, which has no ==, so each page fetches for itself (HomeFeed shares the fetch).
final detailsProvider = FutureProvider.autoDispose.family<MediaDetails, Media>((ref, media) {
  ref.watch(seasonLayoutProvider(media));
  return HomeFeed.instance.details(media);
}, retry: noRetry);

/// Not a FutureProvider: episodes are fetched as needed, and each caller handles its own failures.
final episodesProvider = Provider.autoDispose.family<EpisodeSource, Media>((ref, media) {
  ref.watch(seasonLayoutProvider(media));
  return ShowEpisodes(media);
});

/// Only ever adds a tab, so a failed lookup shows no error: the page reads `.value`.
final franchiseProvider = FutureProvider.autoDispose.family<Franchise?, Media>((ref, media) async {
  final d = await ref.watch(detailsProvider(media).future);
  return Franchises.of(d);
}, retry: noRetry);
