import 'package:flutter/foundation.dart';

import '../../data/catalog/meta_addons.dart';
import '../../data/sources/addons.dart';

@immutable
class DiscoverCatalogGroup {
  const DiscoverCatalogGroup({
    required this.key,
    required this.label,
    required this.addon,
    required this.feeds,
    required this.note,
  });

  final String key;
  final String label;
  final Addon addon;
  final List<({CatalogRef ref, String label})> feeds;
  final String? note;

  CatalogRef get defaultCatalog => feeds.first.ref;

  bool contains(CatalogRef? c) => c != null && feeds.any((f) => f.ref == c);

  static int _feedRank(String rawLabel) {
    final low = rawLabel.trim().toLowerCase();
    if (low == 'popular' || low.startsWith('popular ') || low == 'trending' || low.startsWith('trending ') || low == 'hot' || low == 'featured') {
      return 0;
    }
    if (low == 'top rated' || low == 'top' || low.startsWith('top ') || low == 'best' || low == 'highest rated') {
      return 1;
    }
    if (low == 'latest' ||
        low.startsWith('latest ') ||
        low == 'recent' ||
        low.startsWith('recent') ||
        low == 'newest' ||
        low == 'new' ||
        low.startsWith('new ')) {
      return 2;
    }
    if (low == 'a-z' || low == 'a–z' || low == 'alphabetical') {
      return 3;
    }
    if (low == 'oldest') {
      return 4;
    }
    return 5;
  }

  static List<DiscoverCatalogGroup> group(List<CatalogRef> catalogs) {
    if (catalogs.isEmpty) return const [];
    final buckets = <String, ({String label, Addon addon, List<({CatalogRef ref, String feed})> items})>{};
    final order = <String>[];
    for (final r in catalogs) {
      final (:key, label: groupLabel, feed: feedLabel) = r.addon.source.catalogGroup(r.catalog);
      final existing = buckets[key];
      if (existing == null) {
        order.add(key);
        buckets[key] = (label: groupLabel, addon: r.addon, items: [(ref: r, feed: feedLabel)]);
      } else {
        existing.items.add((ref: r, feed: feedLabel));
      }
    }

    final distinctRepos = {for (final k in order) buckets[k]!.addon.manifestUrl}.length;
    final out = <DiscoverCatalogGroup>[];
    for (final key in order) {
      final b = buckets[key]!;
      final counts = <String, int>{};
      for (final item in b.items) {
        final low = item.feed.toLowerCase();
        counts[low] = (counts[low] ?? 0) + 1;
      }
      final indexed = [
        for (var i = 0; i < b.items.length; i++)
          (
            index: i,
            rank: _feedRank(b.items[i].feed),
            ref: b.items[i].ref,
            label: (counts[b.items[i].feed.toLowerCase()] ?? 0) > 1
                ? '${b.items[i].feed} · ${MetaAddons.typeLabel(b.items[i].ref.catalog.type)}'
                : b.items[i].feed,
          ),
      ]..sort((a, c) => a.rank != c.rank ? a.rank.compareTo(c.rank) : a.index.compareTo(c.index));

      final showNote = distinctRepos > 1 && !b.addon.name.toLowerCase().contains(b.label.toLowerCase());
      out.add(
        DiscoverCatalogGroup(
          key: key,
          label: b.label,
          addon: b.addon,
          feeds: [for (final e in indexed) (ref: e.ref, label: e.label)],
          note: showNote ? b.addon.name : null,
        ),
      );
    }
    return out;
  }
}
