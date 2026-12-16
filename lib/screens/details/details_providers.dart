/// What a title's page shows that has to be fetched first: its details, and a film's franchise.
///
/// This is how a screen loads its data (with flutter_riverpod, no code generation). A screen
/// used to hold a `late Future` of its own, draw it with a FutureBuilder, swap in a new one with
/// setState to retry, and check `mounted` after every await. Here instead:
///
/// - each thing a page fetches is a `FutureProvider.autoDispose.family`, keyed by what the page
///   is of (here the [Media] it was opened on). The page `ref.watch`es it and draws the
///   [AsyncValue] it gets: loading, the data, or the error. It is fetched when the first page
///   asks for it and dropped when the last one that did is closed (autoDispose), so nothing is
///   kept that no page shows; the caches that outlive pages stay where they were (HomeFeed's).
/// - Retry is `ref.invalidate(provider(key))`: fetched again, the old value or error shown
///   until the new one is in, as FutureBuilder did with a new future.
/// - something saved that the fetch depends on (a store, a setting: a [Listenable]) stays as it
///   is. A small provider reads it and [ListenTo.listenTo]s it, and the fetch `ref.watch`es that
///   provider: fetched again when what it reads really changes, and only then.
/// - one fetch built on another (the franchise on the details) `ref.watch`es the other's
///   `.future`, and follows it when it is fetched again.
/// - no `mounted`: a page that is gone has stopped listening, and a provider that is gone
///   is never written to.
///
/// What a page only keeps for itself while it is open (the tab that is showing, a scroll
/// position) stays in its own State, with setState, as before.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/catalog/episode_source.dart';
import '../../data/catalog/franchise.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart';

/// A provider that failed is not fetched again by itself: the page shows the error, with its
/// own Retry (Riverpod would otherwise try again up to ten times, a little later each time).
Duration? noRetry(int _, Object _) => null;

extension ListenTo on Ref {
  /// Builds this provider again each time [listenable] notifies, for as long as it is in use.
  /// For a provider that reads one of the app's stores or settings, which tell their changes
  /// with a [Listenable] of their own.
  void listenTo(Listenable listenable) {
    listenable.addListener(invalidateSelf);
    onDispose(() => listenable.removeListener(invalidateSelf));
  }
}

/// The split of a show's episodes into seasons that is picked for it (Settings > Seasons, or
/// one picked on its page): another one picked, and its details are fetched again with their
/// seasons that way. Null for a film, whose details have no seasons to split.
///
/// ([SeasonLayouts.changed] tells of more than this show's choice, but only a different
/// choice is passed on: a provider whose new value is == its old one wakes nobody.)
final seasonLayoutProvider = Provider.autoDispose.family<String?, Media>((ref, media) {
  if (!media.isTv) return null;
  ref.listenTo(SeasonLayouts.changed);
  return SeasonLayouts.choice(media);
});

/// The title's details (TMDB's, or the metadata addon's it came from): its seasons, cast,
/// videos, the films of a collection and the rest. The page's header is drawn from the [Media]
/// it was opened on until these are in.
///
/// (Keyed by that [Media] object, which has no == of its own: each page opened on a title
/// fetches for itself, as it always did. The fetch itself is shared, HomeFeed keeps it.)
final detailsProvider = FutureProvider.autoDispose.family<MediaDetails, Media>((ref, media) {
  ref.watch(seasonLayoutProvider(media));
  return HomeFeed.instance.details(media);
}, retry: noRetry);

/// A show's seasons and episodes (episode_source.dart), shared by its Episodes tab and its
/// buttons (Play, Mark all watched, Random episode) while its page is open: each season is
/// fetched once for all of them. Made again for another split of the seasons. Its episodes are
/// asked for as they are needed, so this is no FutureProvider: how a failure shows is up to
/// each one that asks.
final episodesProvider = Provider.autoDispose.family<EpisodeSource, Media>((ref, media) {
  ref.watch(seasonLayoutProvider(media));
  return ShowEpisodes(media);
});

/// A film's whole series (Settings > Appearance > Complete franchise): its Franchise tab, once
/// its details are in and the series is worked out. Null: it has none. Only fetched for a page
/// that asks for it (a film's, with the setting on).
///
/// It only ever adds a tab, so a lookup that fails is no error to show: the page reads
/// `.value`, null then.
final franchiseProvider = FutureProvider.autoDispose.family<Franchise?, Media>((ref, media) async {
  final d = await ref.watch(detailsProvider(media).future);
  return Franchises.of(d);
}, retry: noRetry);
