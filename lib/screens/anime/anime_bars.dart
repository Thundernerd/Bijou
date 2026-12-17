part of 'anime_page.dart';

class _SortBar extends StatelessWidget {
  const _SortBar({required this.sort, required this.searching, required this.onChanged});
  final AnimeSort sort;
  final bool searching; // "Trending" orders by best match while there's a search
  final ValueChanged<AnimeSort> onChanged;

  String _label(AnimeSort s) => searching && s == AnimeSort.trending ? 'Best match' : s.label;

  // (a TV's are TV tabs, scrolled sideways where they don't fit; OK picks one, as each pick loads the page again)
  @override
  Widget build(BuildContext context) => tvLook
      ? Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: TvTabRow(
              tabs: [for (final s in AnimeSort.values) _label(s)],
              selected: AnimeSort.values.indexOf(sort),
              onSelect: (i) => onChanged(AnimeSort.values[i]),
              selectOnFocus: false,
            ),
          ),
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
            child: DpadRail(child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final s in AnimeSort.values)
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
                        Text(
                          _label(s),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: on ? FontWeight.w700 : FontWeight.w600,
                            color: on || hovered ? VyseColors.text : VyseColors.textDim,
                          ),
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
              if (count > 0)
                Container(
                  margin: const EdgeInsets.only(left: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(10)),
                  child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: VyseColors.onAccent)),
                ),
            ]),
          ),
        ),
      );
}

String _range(int? lo, int? hi, String unit) =>
    lo != null && hi != null ? '$lo–$hi$unit' : (lo != null ? '$lo+$unit' : 'up to $hi$unit');

class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.query, required this.onChanged});
  final AnimeQuery query;
  final void Function(AnimeQuery q, {bool debounce}) onChanged;

  @override
  Widget build(BuildContext context) {
    final q = query;
    Set<String> minus(Set<String> s, String x) => {...s}..remove(x);
    final genrePills = <(String, AnimeQuery, GenreMode)>[
      for (final g in q.genres) (g, q.withGenre(g, GenreMode.off), GenreMode.or),
      for (final g in q.genresAnd) ('Must have $g', q.withGenre(g, GenreMode.off), GenreMode.and),
      for (final g in q.genresNot) ('Not $g', q.withGenre(g, GenreMode.off), GenreMode.not),
    ];
    final pills = <(String, AnimeQuery)>[
      for (final t in q.tags) (t, q.copyWith(tags: minus(q.tags, t))),
      for (final t in q.tagsNot) ('Not $t', q.copyWith(tagsNot: minus(q.tagsNot, t))),
      for (final f in q.formats) (animeFormats[f] ?? f, q.copyWith(formats: minus(q.formats, f))),
      for (final s in q.statuses) (animeStatuses[s] ?? s, q.copyWith(statuses: minus(q.statuses, s))),
      if (q.season != null) (animeSeasons[q.season] ?? q.season!, q.copyWith(season: null)),
      if (q.yearFrom != null || q.yearTo != null)
        (
          q.yearFrom == q.yearTo ? '${q.yearFrom}' : (q.yearFrom != null && q.yearTo != null ? '${q.yearFrom}–${q.yearTo}' : (q.yearFrom != null ? '${q.yearFrom} on' : 'Until ${q.yearTo}')),
          q.copyWith(yearFrom: null, yearTo: null),
        ),
      for (final s in q.sources) (animeSources[s] ?? s, q.copyWith(sources: minus(q.sources, s))),
      if (q.country != null) (animeCountries[q.country] ?? q.country!, q.copyWith(country: null)),
      for (final s in q.streaming) ('On $s', q.copyWith(streaming: minus(q.streaming, s))),
      if (q.episodesMin != null || q.episodesMax != null) (_range(q.episodesMin, q.episodesMax, ' episodes'), q.copyWith(episodesMin: null, episodesMax: null)),
      if (q.durationMin != null || q.durationMax != null) (_range(q.durationMin, q.durationMax, ' min'), q.copyWith(durationMin: null, durationMax: null)),
      if (q.scoreMin != null || q.scoreMax != null) ('Score ${_range(q.scoreMin, q.scoreMax, '%')}', q.copyWith(scoreMin: null, scoreMax: null)),
      if (q.doujin) ('Doujin', q.copyWith(doujin: false)),
      if (q.tagRank != null && (q.tags.isNotEmpty || q.tagsNot.isNotEmpty)) ('Tags ${q.tagRank}%+', q.copyWith(tagRank: null)),
      if (q.adult == AdultFilter.only) ('Adult only', q.copyWith(adult: AdultFilter.include)),
      if (q.adult == AdultFilter.include) ('Incl. adult', q.copyWith(adult: AdultFilter.hide)),
    ];
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topLeft,
      child: pills.isEmpty && genrePills.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final (label, next, mode) in [...genrePills, for (final (l, n) in pills) (l, n, GenreMode.off)])
                  Pressable(
                    key: ValueKey(label),
                    onTap: () => onChanged(next),
                    builder: (context, hovered, _) {
                      final tint = mode == GenreMode.off ? VyseColors.accent : GenreChip.tone(mode);
                      final mark = GenreChip.mark(mode);
                      return AnimatedContainer(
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
                          Icon(Icons.close_rounded, size: tvLook ? 16 : 14, color: VyseColors.textDim),
                        ]),
                      );
                    },
                  ),
                Pressable(
                  onTap: () => onChanged(q.cleared()),
                  builder: (context, hovered, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Text('Clear all',
                        style: TextStyle(fontSize: tvLook ? 14 : 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.accent : VyseColors.textDim)),
                  ),
                ),
              ]),
            ),
    );
  }
}
