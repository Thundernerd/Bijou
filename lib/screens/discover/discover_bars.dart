part of 'discover_page.dart';

class _CatalogBar extends StatelessWidget {
  const _CatalogBar({required this.groups, required this.tmdb, required this.selectedGroup, required this.onPickGroup});
  final List<DiscoverCatalogGroup> groups;
  final bool tmdb;
  final DiscoverCatalogGroup? selectedGroup;
  final ValueChanged<DiscoverCatalogGroup?> onPickGroup;

  @override
  Widget build(BuildContext context) => _PillRow(
        options: [
          if (tmdb) (key: 'tmdb', label: 'TMDB', note: null),
          for (final g in groups) (key: g.key, label: g.label, note: g.note),
        ],
        selected: selectedGroup?.key ?? 'tmdb',
        onPick: (k) => onPickGroup(k == 'tmdb' ? null : groups.firstWhere((g) => g.key == k)),
        // (on a TV it sits at the header's right, only as wide as its tabs)
        scroll: false,
      );
}

class _FeedBar extends StatelessWidget {
  const _FeedBar({required this.feeds, required this.selected, required this.onPick});
  final List<({CatalogRef ref, String label})> feeds;
  final CatalogRef selected;
  final ValueChanged<CatalogRef> onPick;

  @override
  Widget build(BuildContext context) {
    if (feeds.isEmpty) return const SizedBox.shrink();
    return _PillRow(
      options: [
        for (final f in feeds) (key: f.ref.key, label: f.label, note: null),
      ],
      selected: selected.key,
      onPick: (k) => onPick(feeds.firstWhere((f) => f.ref.key == k).ref),
    );
  }
}

class _PillRow extends StatelessWidget {
  const _PillRow({required this.options, required this.selected, required this.onPick, this.scroll = true});
  final List<({String key, String label, String? note})> options;
  final String selected;
  final ValueChanged<String> onPick;
  final bool scroll;

  @override
  Widget build(BuildContext context) => tvLook
      ? _tvTabs(
          [for (final o in options) o.note == null ? o.label : '${o.label}  ${o.note}'],
          options.indexWhere((o) => o.key == selected),
          (i) => onPick(options[i].key),
          scroll: scroll,
        )
      : Align(
    alignment: Alignment.centerLeft,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: VyseColors.ink.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: VyseColors.ink.withValues(alpha: .06)),
        ),
        child: DpadRail(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final o in options)
              Pressable(
                onTap: () => onPick(o.key),
                railEntry: o.key == selected,
                autofocusFallback: o.key == selected,
                builder: (context, hovered, pressed) {
                  final on = o.key == selected;
                  return AnimatedContainer(
                    duration: Lean.time(const Duration(milliseconds: 220)),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      color: on ? VyseColors.surfaceHi : VyseColors.ink.withValues(alpha: hovered ? .05 : 0),
                      boxShadow: on && !Lean.weak ? [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 3))] : null,
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AnimatedContainer(
                        duration: Lean.time(const Duration(milliseconds: 220)),
                        width: on ? 6 : 0,
                        height: 6,
                        margin: EdgeInsets.only(right: on ? 7 : 0),
                        decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle),
                      ),
                      Text(
                        o.label,
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                          color: on || hovered ? VyseColors.text : VyseColors.textDim,
                        ),
                      ),
                      if (o.note != null) ...[
                        const SizedBox(width: 6),
                        Text(o.note!, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: VyseColors.textFaint)),
                      ],
                    ]),
                  );
                },
              ),
          ]),
        ),
      ),
    ),
  );
}

/// A TV's row of choices: TV tabs, which start the page on the one chosen, scrolled sideways where they don't fit.
/// OK picks one; only moving along them doesn't, as each pick loads the page again.
Widget _tvTabs(List<String> labels, int selected, ValueChanged<int> onPick, {bool scroll = true}) =>
    TvTabRow(tabs: labels, selected: selected, onSelect: onPick, selectOnFocus: false, scroll: scroll);

class _SortBar extends StatelessWidget {
  const _SortBar({required this.sort, required this.onChanged});
  final SortBy sort;
  final ValueChanged<SortBy> onChanged;

  @override
  Widget build(BuildContext context) => tvLook
      ? _tvTabs([for (final s in SortBy.values) s.label], SortBy.values.indexOf(sort), (i) => onChanged(SortBy.values[i]))
      : Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: VyseColors.ink.withValues(alpha: .05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: VyseColors.ink.withValues(alpha: .06)),
            ),
            child: DpadRail(child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final s in SortBy.values)
                Pressable(
                  onTap: () => onChanged(s),
                  autofocusFallback: s == sort,
                  builder: (context, hovered, pressed) {
                    final on = s == sort;
                    return AnimatedContainer(
                      duration: Lean.time(const Duration(milliseconds: 220)),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        color: on ? VyseColors.surfaceHi : VyseColors.ink.withValues(alpha: hovered ? .05 : 0),
                        boxShadow: on && !Lean.weak ? [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 10, offset: const Offset(0, 3))] : null,
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        AnimatedContainer(
                          duration: Lean.time(const Duration(milliseconds: 220)),
                          width: on ? 6 : 0,
                          height: 6,
                          margin: EdgeInsets.only(right: on ? 7 : 0),
                          decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle),
                        ),
                        AnimatedDefaultTextStyle(
                          duration: Lean.time(const Duration(milliseconds: 220)),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                            color: on || hovered ? VyseColors.text : VyseColors.textDim,
                          ),
                          child: Text(s.label),
                        ),
                      ]),
                    );
                  },
                ),
            ])),
          ),
        ),
      );
}

class _FiltersButton extends StatelessWidget {
  const _FiltersButton({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => tvLook
      ? TvButton.outlined(icon: Icons.tune_rounded, label: count == 0 ? 'Filters' : 'Filters · $count', onTap: onTap, tabular: true)
      : Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .94 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
              border: Border.all(color: VyseColors.stroke),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.tune_rounded, size: 16),
              const SizedBox(width: 6),
              const Text('Filters', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                child: count == 0
                    ? const SizedBox.shrink()
                    : Container(
                        margin: const EdgeInsets.only(left: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(10)),
                        child: Text('$count',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: VyseColors.onAccent)),
                      ),
              ),
            ]),
          ),
        ),
      );
}

class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.query, required this.onChanged});
  final DiscoverQuery query;
  final void Function(DiscoverQuery q, {bool debounce}) onChanged;

  @override
  Widget build(BuildContext context) {
    final q = query;
    (String, DiscoverQuery, GenreMode) genre(String g, String label, GenreMode m) => (label, q.withGenre(g, GenreMode.off), m);
    final pills = <(String, DiscoverQuery, GenreMode)>[
      for (final g in q.genres) genre(g, g, GenreMode.or),
      for (final g in q.genresAnd) genre(g, 'Must have $g', GenreMode.and),
      for (final g in q.genresNot) genre(g, 'Not $g', GenreMode.not),
      if (q.hasYears) (_yearLabel(q.yearFrom, q.yearTo), q.copyWith(yearFrom: null, yearTo: null), GenreMode.off),
      if (q.upcoming) ('Incl. upcoming', q.copyWith(upcoming: false), GenreMode.off),
      if (q.hasRating) (_ratingLabel(q.minRating, q.maxRating), q.copyWith(minRating: 0, maxRating: 10), GenreMode.off),
      if (q.minVotes != null) ('${_short(q.minVotes!)}+ ratings', q.copyWith(minVotes: null), GenreMode.off),
      if (q.language != null) (languageName(q.language), q.copyWith(language: null), GenreMode.off),
      for (final p in q.providers) (_providerNames[p] ?? 'Provider', q.copyWith(providers: {...q.providers}..remove(p)), GenreMode.off),
    ];

    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: pills.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final (label, next, mode) in pills)
                  FadeSlideIn(
                    key: ValueKey(label),
                    offset: 0,
                    dx: -8,
                    child: _RemovablePill(label: label, genre: mode, onRemove: () => onChanged(next)),
                  ),
                Pressable(
                  onTap: () => onChanged(q.cleared()),
                  builder: (context, hovered, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Text('Clear all',
                        style: TextStyle(
                            fontSize: tvLook ? 14 : 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.accent : VyseColors.textDim)),
                  ),
                ),
              ]),
            ),
    );
  }
}

final _providerNames = <int, String>{};

class _RemovablePill extends StatelessWidget {
  const _RemovablePill({required this.label, required this.onRemove, this.genre = GenreMode.off});
  final String label;
  final VoidCallback onRemove;

  final GenreMode genre;

  @override
  Widget build(BuildContext context) {
    final tint = genre == GenreMode.off ? VyseColors.accent : GenreChip.tone(genre);
    final mark = GenreChip.mark(genre);
    return Pressable(
      onTap: onRemove,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: Lean.time(const Duration(milliseconds: 150)),
        // (on a TV at least 32 tall, the size of a TV chip)
        constraints: tvLook ? const BoxConstraints(minHeight: 32) : null,
        padding: EdgeInsets.fromLTRB(mark == null ? 10 : 7, 5, 6, 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: tint.withValues(alpha: hovered ? .24 : .14),
          border: Border.all(color: tint.withValues(alpha: .35)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (mark != null) ...[Icon(mark, size: tvLook ? 16 : 13, color: tint), const SizedBox(width: 3)],
          Text(label, style: TextStyle(fontSize: tvLook ? 14 : 12, fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          Icon(Icons.close_rounded, size: tvLook ? 16 : 14, color: hovered ? VyseColors.text : VyseColors.textDim),
        ]),
      ),
    );
  }
}

class _ExtensionActiveFilters extends StatelessWidget {
  const _ExtensionActiveFilters({
    required this.genre,
    required this.required,
    required this.onClear,
    this.onOpenFilters,
  });
  final String genre;
  final bool required;
  final VoidCallback onClear;
  final VoidCallback? onOpenFilters;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          FadeSlideIn(
            key: ValueKey('ext_genre:$genre'),
            offset: 0,
            dx: -8,
            child: required
                ? Pressable(
                    onTap: onOpenFilters ?? () {},
                    builder: (context, hovered, _) => AnimatedContainer(
                      duration: Lean.time(const Duration(milliseconds: 150)),
                      constraints: tvLook ? const BoxConstraints(minHeight: 32) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: VyseColors.accent.withValues(alpha: hovered ? .24 : .14),
                        border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(genre, style: TextStyle(fontSize: tvLook ? 14 : 12, fontWeight: FontWeight.w600)),
                        if (onOpenFilters != null) ...[
                          const SizedBox(width: 4),
                          Icon(Icons.tune_rounded, size: 13, color: hovered ? VyseColors.text : VyseColors.textDim),
                        ],
                      ]),
                    ),
                  )
                : _RemovablePill(label: genre, onRemove: onClear),
          ),
        ]),
      );
}
