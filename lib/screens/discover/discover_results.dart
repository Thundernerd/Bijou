part of 'discover_page.dart';

class _Results extends StatelessWidget {
  const _Results({
    required this.controller,
    required this.scroll,
    required this.top,
    required this.header,
    required this.searchController,
    required this.searchHint,
    required this.onSearchSubmit,
    required this.onClearSearch,
    required this.onApply,
    required this.onOpenFilters,
    this.sources,
    this.extensionFeeds,
    this.selectedGenre,
    this.onPickFeed,
    this.onPickGenre,
  });

  final DiscoverController controller;
  final ScrollController scroll;
  final double top;
  final Widget? header;
  final TextEditingController searchController;
  final String searchHint;
  final ValueChanged<String> onSearchSubmit;
  final VoidCallback onClearSearch;
  final void Function(DiscoverQuery q, {bool debounce}) onApply;
  final VoidCallback? onOpenFilters;

  final Widget? sources;

  final List<({CatalogRef ref, String label})>? extensionFeeds;
  final String? selectedGenre;
  final ValueChanged<CatalogRef>? onPickFeed;
  final ValueChanged<String?>? onPickGenre;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final q = c.query;
    final cat = c.catalog;
    final phone = Layout.isPhone(context);
    final ff = Layout.of(context);
    final side = phone ? 16.0 : Layout.inset(context);
    final right = phone ? 16.0 : 40.0;

    final maxExtent = switch (ff) {
      FormFactor.phone => 128.0,
      FormFactor.tablet => 160.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .11).clamp(160.0, 210.0),
    };

    return PageScrollbar(
      controller: scroll,
      child: CustomScrollView(controller: scroll, slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, top, right, 0),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // (on a TV the sources sit at the header's right, where My List has Can't decide?, so every page has
              // the same three rows)
              if (header != null) ...[
                tvLook && sources != null
                    ? Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Flexible(child: header!),
                        const SizedBox(width: 16),
                        // (a tab's own 8 px gap after it is pulled past the edge, so the last one ends where the
                        // buttons below do; many sources shrink to fit rather than overflow)
                        Flexible(
                          child: Transform.translate(
                            offset: const Offset(8, 0),
                            child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: sources!),
                          ),
                        ),
                      ])
                    : header!,
                const SizedBox(height: 20),
              ],
              if (sources != null && !(tvLook && header != null)) ...[sources!, const SizedBox(height: 12)],
              // On a TV every browsing page has the same two rows: the search box and the page's buttons, then the
              // tabs at full width.
              if (tvLook) ...[
                Row(children: [
                  SizedBox(width: 240, child: _search(c, 40)),
                  const Spacer(),
                  if (onOpenFilters != null) _filters(q, cat),
                ]),
                const SizedBox(height: 12),
                _tabs(q, cat),
              ] else
                Row(children: [
                  Expanded(child: _tabs(q, cat)),
                  if (!phone) ...[const SizedBox(width: 10), SizedBox(width: 240, child: _search(c, 40))],
                  if (onOpenFilters != null) ...[const SizedBox(width: 10), _filters(q, cat)],
                ]),
              if (phone) ...[const SizedBox(height: 10), _search(c, 44)],
              if (cat == null)
                _ActiveFilters(query: q, onChanged: onApply)
              else if (selectedGenre != null)
                _ExtensionActiveFilters(
                  genre: selectedGenre!,
                  required: cat.catalog.genreRequired,
                  onClear: () => onPickGenre?.call(null),
                  onOpenFilters: onOpenFilters,
                ),
              const SizedBox(height: 16),
              // (on a TV its ticker stops while nothing reloads: an indeterminate bar at no opacity still repaints every
              // frame. Elsewhere it is as it was: its frames also let the cards' slide-in finish before the next arrow,
              // and the windows crawl's walk is paced by them)
              TickerMode(
                enabled: c.reloading || !tvLook,
                child: AnimatedOpacity(
                  opacity: c.reloading ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: ClipRRect(
                    borderRadius: BorderRadius.all(Radius.circular(2)),
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: VyseColors.accent,
                      backgroundColor: VyseColors.stroke,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ]),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, right, 0),
          sliver: ValueListenableBuilder<bool>(
            valueListenable: PosterNames.changes,
            builder: (context, _, _) => _grid(context, maxExtent),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 24, right, phone ? 110 + MediaQuery.paddingOf(context).bottom : 48),
            child: _footer(context),
          ),
        ),
      ]),
    );
  }

  Widget _tabs(DiscoverQuery q, CatalogRef? cat) => cat == null
      ? _SortBar(sort: q.sort, onChanged: (s) => onApply(q.copyWith(sort: s)))
      : _FeedBar(feeds: extensionFeeds ?? const [], selected: cat, onPick: onPickFeed!);

  Widget _search(DiscoverController c, double height) => VyseSearchField(
        controller: searchController,
        hint: searchHint,
        height: height,
        busy: c.reloading && c.search.isNotEmpty,
        onSubmit: onSearchSubmit,
      );

  Widget _filters(DiscoverQuery q, CatalogRef? cat) => _FiltersButton(
        count: cat == null ? q.activeFilters : (selectedGenre != null ? 1 : 0),
        onTap: onOpenFilters!,
      );

  Widget _grid(BuildContext context, double maxExtent) {
    final c = controller;
    // An addon catalog of square or landscape pictures gets cards of that shape.
    final shape = c.catalog == null ? 'poster' : MetaAddons.shapeOf(c.catalog!);
    // Same height under every card so the rows stay level.
    final named = PosterNames.on;
    final nameH = named ? CardName.heightOf(context) : 0.0;
    final delegate = PosterGridDelegate(
      maxCrossAxisExtent: maxExtent * switch (shape) { 'landscape' => 1.8, 'square' => 1.15, _ => 1.0 },
      aspectRatio: switch (shape) { 'landscape' => 16 / 9, 'square' => 1.0, _ => 2 / 3 },
      extra: nameH,
      // (on a TV a focused card grows by a tenth and wears a ring: 16 keeps both clear of its neighbours)
      mainAxisSpacing: tvLook ? 16 : 14,
      crossAxisSpacing: tvLook ? 16 : 12,
    );

    if (c.initialLoading || (c.items.isEmpty && c.loading)) {
      return SliverGrid(
        gridDelegate: delegate,
        delegate: SliverChildBuilderDelegate(
          (_, i) => FadeSlideIn(
            delay: Duration(milliseconds: 20 * (i % 12)),
            offset: 6,
            child: PosterSkeleton(extra: nameH),
          ),
          childCount: 18,
        ),
      );
    }

    final cat = c.catalog;
    if (c.items.isEmpty && c.error == null && c.search.isNotEmpty) {
      return SliverToBoxAdapter(
        child: _Message(
          icon: Icons.search_off_rounded,
          title: 'Nothing matches "${c.search}"',
          body: cat != null ? '${cat.addon.name} found no matching titles.' : 'Try another search term or adjust filters.',
          action: 'Clear search',
          onAction: onClearSearch,
        ),
      );
    }

    if (c.items.isEmpty && cat != null) {
      if (c.error != null) {
        return SliverToBoxAdapter(
          child: _Message(
            icon: Icons.wifi_off_rounded,
            title: "Couldn't reach ${cat.addon.name}",
            body: 'Check your connection and try again.',
            action: 'Retry',
            onAction: c.retry,
          ),
        );
      }
      // (asking again for an empty list brings the same list: what helps is a wider genre, or another one)
      final clearable = c.genre != null && !cat.catalog.genreRequired;
      return SliverToBoxAdapter(
        child: _Message(
          icon: Icons.travel_explore_rounded,
          title: 'Nothing here',
          body: '${cat.addon.name} lists nothing here${c.genre == null ? '' : ' for ${c.genre}'}.',
          action: clearable ? 'Clear filters' : (onOpenFilters != null ? 'Change filters' : null),
          onAction: clearable ? () => onPickGenre?.call(null) : onOpenFilters,
        ),
      );
    }

    if (c.items.isEmpty) {
      return SliverToBoxAdapter(
        child: c.error != null
            ? ValueListenableBuilder<bool>(
                // With no network at all it says so: nothing VyseTV changes would help.
                valueListenable: TmdbReach.offline,
                builder: (context, offline, _) => _Message(
                  icon: Icons.wifi_off_rounded,
                  title: offline ? "You're offline" : "Couldn't reach TMDB",
                  body: offline ? 'Connect to the internet and try again.' : 'Check your connection and try again.',
                  action: 'Retry',
                  onAction: c.retry,
                ),
              )
            : _Message(
                icon: Icons.travel_explore_rounded,
                title: 'Nothing matches these filters',
                body: 'Try widening the years, lowering the rating, or removing a genre.',
                action: 'Clear filters',
                onAction: () => onApply(c.query.cleared()),
              ),
      );
    }

    return SliverAnimatedOpacity(
      opacity: c.reloading ? .35 : 1,
      duration: Lean.time(const Duration(milliseconds: 220)),
      sliver: SliverGrid(
        gridDelegate: delegate,
        delegate: SliverChildBuilderDelegate(
          (_, i) {
            final m = c.items[i];
            return FadeSlideIn(
              key: ValueKey('${c.generation}/${m.key}'),
              delay: Duration(milliseconds: 22 * (i % 20)),
              offset: 12,
              child: _DiscoverCard(media: m, showKind: cat == null && c.query.type == MediaType.all, named: named),
            );
          },
          childCount: c.items.length,
        ),
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final c = controller;
    if (c.items.isEmpty) return const SizedBox.shrink();
    if (c.error != null) {
      return Center(child: TextButton(onPressed: c.retry, child: const Text("Couldn't load more · Retry")));
    }
    if (c.loading && !c.reloading) {
      return Center(
        child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.accent)),
      );
    }
    if (!c.hasMore) {
      return Center(
        child: Text("That's everything", style: TextStyle(color: VyseColors.textFaint, fontSize: 12)),
      );
    }
    return const SizedBox(height: 22);
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body, required this.action, required this.onAction});
  final IconData icon;
  final String title;
  final String body;

  /// None when nothing on the page would help.
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 70),
          child: Column(children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.ink.withValues(alpha: .05)),
              child: Icon(icon, size: 28, color: VyseColors.textDim),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
            if (action != null && onAction != null) ...[
              const SizedBox(height: 18),
              _Chip(label: action!, selected: true, onTap: onAction!),
            ],
          ]),
        ),
      );
}

class _DiscoverCard extends StatelessWidget {
  const _DiscoverCard({required this.media, required this.showKind, this.named = false});
  final Media media;
  final bool showKind;

  final bool named;

  @override
  Widget build(BuildContext context) {
    final tag = 'discover/${media.key}';
    final tv = tvLook && named;
    return OutlineCard(
      label: media.title,
      onTap: () => openDetails(context, media, heroTag: tag),
      // (on a TV the line under the card is all the text a card has, so the score is there too; no ★: the app's
      // font has none, and the taller symbol font Android draws it from overflows CardName's fixed height)
      below: named
          ? CardName(title: media.title, detail: tv && media.rating > 0 ? '${media.year ?? media.kind} · ${media.rating.toStringAsFixed(1)}/10' : media.year ?? media.kind)
          : null,
      builder: (hovered) => Stack(fit: StackFit.expand, children: [
        // Decoded at the card's size (an addon's poster can be 2000px wide), worked out outside the Hero so its flight
        // back keeps this copy.
        LayoutBuilder(
          builder: (context, c) => Hero(
            tag: tag,
            child: media.poster() == null
                ? Container(
                    color: VyseColors.surfaceHi,
                    padding: const EdgeInsets.all(12),
                    alignment: Alignment.center,
                    child: Text(media.title,
                        textAlign: TextAlign.center,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: VyseColors.textDim)),
                  )
                : CachedNetworkImage(
                    imageUrl: media.poster()!,
                    httpHeaders: NetImage.effectiveHeaders(media.poster()!),
                    fit: BoxFit.cover,
                    memCacheWidth: NetImage.note(media.poster()!, decodeWidth(context, coverWidth(c))),
                    fadeInDuration: const Duration(milliseconds: 300),
                    placeholder: (_, _) => ColoredBox(color: VyseColors.surface),
                    errorWidget: (_, _, _) => ColoredBox(color: VyseColors.surface),
                  ),
          ),
        ),
        if (!tv) AnimatedOpacity(
          opacity: hovered ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.center,
                colors: [Color(0xF0000000), Color(0x00000000)],
              ),
            ),
          ),
        ),
        if (!tv) Positioned(
          left: 10,
          right: 10,
          bottom: 9,
          child: AnimatedOpacity(
            opacity: hovered ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: AnimatedSlide(
              offset: Offset(0, hovered ? 0 : .3),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                if (!named) ...[
                  Text(media.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, height: 1.2)),
                  const SizedBox(height: 3),
                ],
                Row(children: [
                  if (!named) Text(media.year ?? '—', style: TextStyle(fontSize: 10.5, color: VyseColors.textDim)),
                  const Spacer(),
                  const Icon(Icons.star_rounded, size: 12, color: VyseColors.star),
                  const SizedBox(width: 2),
                  Text(media.rating.toStringAsFixed(1), style: const TextStyle(fontSize: 10.5, color: VyseColors.star)),
                ]),
              ]),
            ),
          ),
        ),
        if (showKind && media.isTv)
          Positioned(
            top: 7,
            left: 7,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(4)),
              child: Text('SERIES', style: TextStyle(fontSize: tv ? 12 : 8.5, fontWeight: FontWeight.w800, letterSpacing: .4, color: Colors.white)),
            ),
          ),
      ]),
    );
  }
}
