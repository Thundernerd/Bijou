part of 'search_page.dart';

class _Idle extends StatefulWidget {
  const _Idle({super.key, required this.onPick});
  final ValueChanged<String> onPick;

  @override
  State<_Idle> createState() => _IdleState();
}

class _IdleState extends State<_Idle> {
  CatalogRef? get _source => Addons.tmdbOn
      ? null
      : [
          for (final r in MetaAddons.catalogs)
            if (r.catalog.board && AddonHome.isAllowedOnHome(r.addon, r.catalog)) r,
        ].firstOrNull;
  late CatalogRef? _from = _source;
  late bool _tmdb = Addons.tmdbOn;
  late Future<List<Media>> _trending = _load();

  Future<List<Media>> _load() => _tmdb
      ? HomeFeed.instance.trendingToday()
      : (_from == null ? Future.value(const <Media>[]) : MetaAddons.page(_from!.addon, _from!.catalog).catchError((Object _) => const <Media>[]));

  void _onAddons() {
    if (!mounted || (Addons.tmdbOn == _tmdb && _source == _from)) return;
    if (afterBuild(_onAddons)) return;
    setState(() {
      _tmdb = Addons.tmdbOn;
      _from = _source;
      _trending = _load();
    });
  }

  @override
  void initState() {
    super.initState();
    Addons.list.addListener(_onAddons);
    AppSettings.showAdultHomeCatalogs.addListener(_onAddons);
  }

  @override
  void dispose() {
    AppSettings.showAdultHomeCatalogs.removeListener(_onAddons);
    Addons.list.removeListener(_onAddons);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inset = Layout.inset(context);
    final phone = Layout.isPhone(context);
    final right = phone ? 16.0 : 40.0;
    final landW = tvLook ? 196.0 : (phone ? 240.0 : (MediaQuery.sizeOf(context).width * .2).clamp(250.0, 360.0));

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ValueListenableBuilder<List<String>>(
        valueListenable: RecentSearches.items,
        builder: (context, recent, _) => AnimatedSize(
          duration: const Duration(milliseconds: 260),
          alignment: Alignment.topLeft,
          child: recent.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: EdgeInsets.fromLTRB(inset, 0, right, 26),
                  child: _ChipSection(
                    title: 'Recent',
                    icon: Icons.history_rounded,
                    children: [
                      for (final (i, r) in recent.indexed)
                        FadeSlideIn(
                          key: ValueKey('recent/$r'),
                          delay: Duration(milliseconds: 30 * i),
                          offset: 6,
                          child: _SuggestionChip(
                            label: r,
                            railEntry: i == 0,
                            onTap: () => widget.onPick(r),
                            onRemove: () => RecentSearches.remove(r),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
      FutureBuilder<List<Media>>(
        future: _trending,
        builder: (context, snap) {
          final picks = (snap.data ?? const <Media>[]).take(10).toList();
          return AnimatedSize(
            duration: const Duration(milliseconds: 300),
            alignment: Alignment.topLeft,
            child: picks.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, right, 30),
                    child: _ChipSection(
                      title: 'Try searching',
                      icon: Icons.trending_up_rounded,
                      children: [
                        for (final (i, m) in picks.indexed)
                          FadeSlideIn(
                            delay: Duration(milliseconds: 30 * i),
                            offset: 6,
                            child: _SuggestionChip(label: m.title, railEntry: i == 0, onTap: () => widget.onPick(m.title)),
                          ),
                      ],
                    ),
                  ),
          );
        },
      ),
      if (_tmdb) ...[
        Shelf<Media>(
          title: 'Trending today',
          load: () => _trending,
          itemWidth: landW,
          itemHeight: landW * 9 / 16 + (tvLook ? TvCard.textHeight(context, subtitle: true) : 0),
          itemBuilder: (_, m, _) => LandscapeCard(media: m),
        ),
        const GenreGrid(),
        const _GenreMix(),
      ] else if (_from == null)
        const NoMetadata(compact: true)
      else ...[
        Shelf<Media>(
          key: ValueKey(_from!.key),
          title: _from!.title,
          load: () async => [for (final m in await _trending) if (m.backdropPath != null) m],
          itemWidth: landW,
          itemHeight: landW * 9 / 16 + (tvLook ? TvCard.textHeight(context, subtitle: true) : 0),
          itemBuilder: (_, m, _) => LandscapeCard(media: m),
        ),
        const AddonGenreGrid(),
      ],
    ]);
  }
}

class _ChipSection extends StatelessWidget {
  const _ChipSection({required this.title, required this.icon, required this.children, this.trailing, this.lead});
  final String title;
  final IconData icon;
  final List<Widget> children;

  final Widget? trailing;

  final Widget? lead;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: tvLook ? 18 : 15, color: VyseColors.textFaint),
          SizedBox(width: tvLook ? 8 : 6),
          Text(title,
              style: tvLook
                  ? Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)
                  : TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
          if (trailing != null) ...[const Spacer(), trailing!],
        ]),
        SizedBox(height: tvLook ? 14 : 10),
        if (lead != null) ...[lead!, SizedBox(height: tvLook ? 14 : 10)],
        // (the TV look: room for a chip to grow under focus)
        // One rail, entered on its first chip: otherwise Down from the search box lands on whichever chip
        // sits under the middle of the box.
        DpadRail(child: Wrap(spacing: tvLook ? 12 : 8, runSpacing: tvLook ? 12 : 8, children: children)),
      ]);
}

class _GenreMix extends StatefulWidget {
  const _GenreMix();

  @override
  State<_GenreMix> createState() => _GenreMixState();
}

class _GenreMixState extends State<_GenreMix> {
  DiscoverQuery _q = const DiscoverQuery();

  DiscoverQuery? _shown;

  ({DiscoverQuery q, int total, int found})? _count;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _set(DiscoverQuery q) {
    setState(() => _q = q);
    // (a few taps in a row ask once, for where they end)
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _shown = q.hasGenres ? q : null);
    });
  }

  Future<List<Media>> _load(DiscoverQuery q) async {
    final r = await fetchDiscover(q, 1);
    final found = [for (final m in r.items) if (m.posterPath != null) m];
    if (mounted) setState(() => _count = (q: q, total: r.total, found: found.length));
    return found;
  }

  void _seeAll(DiscoverQuery q) => openDiscover(
        context,
        title: 'Mixed genres',
        subtitle: switch (q.type) {
          MediaType.movie => 'Movies',
          MediaType.tv => 'TV shows',
          MediaType.all => 'Movies and TV shows',
        },
        query: q,
      );

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final inset = Layout.inset(context);
    final right = phone ? 16.0 : 40.0;
    final tv = tvLook;
    final posterW = tv ? 124.0 : switch (ff) {
      FormFactor.phone => 112.0,
      FormFactor.tablet => 132.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .1).clamp(140.0, 184.0),
    };
    final q = _q, shown = _shown;
    final count = _count != null && _count!.q == shown ? _count : null;

    Widget link(String label, VoidCallback onTap) => Pressable(
          onTap: onTap,
          builder: (context, hovered, _) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.accent)),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(inset, 0, right, shown == null ? 30 : 18),
        child: _ChipSection(
          title: 'Mix genres',
          icon: Icons.tune_rounded,
          trailing: q == const DiscoverQuery() ? null : link('Clear', () => _set(const DiscoverQuery())),
          lead: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final (t, label) in const [(MediaType.all, 'All'), (MediaType.movie, 'Movies'), (MediaType.tv, 'TV Shows')])
                FilterChipPill(label: label, selected: q.type == t, onTap: () => _set(q.copyWith(type: t).availableGenresOnly())),
            ]),
            SizedBox(height: tv ? 14 : 10),
            const GenreLegend(),
          ]),
          children: [
            for (final g in discoverGenres)
              if (q.genreAvailable(g)) GenreChip(label: g.name, mode: q.genreMode(g.name), onTap: () => _set(q.cycleGenre(g.name))),
          ],
        ),
      ),
      if (shown != null)
        Shelf<Media>(
          key: ValueKey(shown),
          title: shown.genreSummary,
          titleWidget: Row(children: [
            Expanded(
              child: Row(children: [
                Flexible(child: Text(shown.genreSummary, maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (count != null && count.total > 0)
                  Text('  ·  ${fmtThousands(count.total)} titles', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: VyseColors.textDim)),
              ]),
            ),
            link('All', () => _seeAll(shown)),
          ]),
          load: () => _load(shown),
          itemWidth: posterW,
          itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
          itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/mix/${m.key}'),
        ),
      if (count != null && count.found == 0)
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 0, right, 30),
          child: Text('Nothing has all of these. Try fewer must-haves or exclusions.', style: TextStyle(fontSize: 14, color: VyseColors.textDim)),
        ),
    ]);
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.label, required this.onTap, this.onRemove, this.railEntry = false});
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  final bool railEntry;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    final remove = onRemove;
    if (tvLook) {
      return remove == null
          ? TvChip(label: label, onTap: onTap, railEntry: railEntry)
          : Row(mainAxisSize: MainAxisSize.min, children: [
              TvChip(label: label, icon: Icons.history_rounded, onTap: onTap, railEntry: railEntry),
              const SizedBox(width: 4),
              TvIconButton(icon: Icons.close_rounded, label: 'Remove $label', onTap: remove, size: 32),
            ]);
    }
    return M3Chip(
      label: label,
      icon: remove == null ? null : Icons.history_rounded,
      onTap: onTap,
      trailing: remove == null
          ? null
          : Pressable(
              onTap: remove,
              tooltip: 'Remove',
              focusRadius: 9,
              builder: (context, h, _) => Icon(Icons.close_rounded, size: 18, color: h ? VyseColors.text : VyseColors.textDim),
            ),
    );
  }

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        railEntry: railEntry,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .95 : 1,
          duration: TvTheme.colourChange,
          child: AnimatedContainer(
            duration: TvTheme.colourChange,
            padding: EdgeInsets.fromLTRB(12, 7, onRemove == null ? 12 : 6, 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: VyseColors.ink.withValues(alpha: hovered ? .12 : .05),
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .18 : .07)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : const Color(0xFFC3C7D4))),
              if (onRemove != null) ...[
                const SizedBox(width: 4),
                Pressable(
                  onTap: onRemove,
                  builder: (context, h, _) =>
                      Icon(Icons.close_rounded, size: 14, color: h ? VyseColors.text : VyseColors.textFaint),
                ),
              ],
            ]),
          ),
        ),
      );
}
