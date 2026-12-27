part of 'details_page.dart';

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.media, required this.scroll});
  final Media media;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final bg = VyseColors.bg;
    final size = Layout.isPhone(context) ? 'w780' : backdropSize;
    final url = media.backdrop(size) ?? (media.isAddon ? media.poster(size) : null);
    final posterFallback = media.isAddon && url != media.poster(size) ? media.poster(size) : null;
    final placeholderUrl = media.backdrop() ?? (media.isAddon ? media.poster() : null);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Dimmed through the picture's colour filter rather than one more full-screen layer to blend.
        if (url != null)
          ScrollVeil(
            scroll: scroll,
            base: .58,
            builder: (context, dim) => TweenAnimationBuilder<double>(
            // At 1 the picture is drawn with no layer of its own.
            tween: Tween(begin: Lean.on ? 1.0 : 1.06, end: 1.0),
            duration: Lean.on ? Duration.zero : const Duration(milliseconds: 1600),
            curve: Curves.easeOutCubic,
            builder: (_, s, child) => Transform.scale(scale: s, child: child),
            child: CachedNetworkImage(
              imageUrl: url,
              httpHeaders: NetImage.effectiveHeaders(url),
              fit: BoxFit.cover,
              alignment: const Alignment(.4, -.3),
              memCacheWidth: screenDecodeWidth(context),
              filterQuality: FilterQuality.low,
              fadeInDuration: Lean.on ? Duration.zero : const Duration(milliseconds: 500),
              color: dim,
              colorBlendMode: BlendMode.srcOver,
              // The home hero already cached the w1280 copy: show it while the big one loads.
              placeholder: (_, _) => placeholderUrl == null
                  ? ColoredBox(color: bg)
                  : Image(
                      image: NetImage.decodedCopy(placeholderUrl) ??
                          ResizeImage(CachedNetworkImageProvider(placeholderUrl, headers: NetImage.effectiveHeaders(placeholderUrl)), width: screenDecodeWidth(context)),
                      fit: BoxFit.cover,
                      color: dim,
                      colorBlendMode: BlendMode.srcOver,
                    ),
              errorWidget: (_, _, _) => posterFallback == null
                  ? ColoredBox(color: bg)
                  : CachedNetworkImage(
                      imageUrl: posterFallback,
                      httpHeaders: NetImage.effectiveHeaders(posterFallback),
                      fit: BoxFit.cover,
                      alignment: const Alignment(.4, -.3),
                      memCacheWidth: screenDecodeWidth(context),
                      filterQuality: FilterQuality.low,
                      color: dim,
                      colorBlendMode: BlendMode.srcOver,
                      errorWidget: (_, _, _) => ColoredBox(color: bg),
                    ),
            ),
          ),
          ),
        Scrim.left(alphas: [.75, .2, 0], stops: [0, .45, .8]),
        Scrim.bottom(alphas: [1, .6, 0], stops: [0, .3, .65]),
        if (!Lean.on)
          IgnorePointer(
          child: ListenableBuilder(
            listenable: scroll,
            builder: (context, _) {
              final t = scroll.hasClients ? (scroll.offset / 500).clamp(0.0, 1.0) : 0.0;
              return ColoredBox(color: bg.withValues(alpha: .55 * t));
            },
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.media, required this.details, required this.heroTag});
  final Media media;
  final MediaDetails? details;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final info = _InfoColumn(media: media, details: details);

    switch (ff) {
      case FormFactor.desktop:
      case FormFactor.tablet:
        return Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: info),
        );
      case FormFactor.phone:
        final w = MediaQuery.sizeOf(context).width;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: _Poster(media: media, heroTag: heroTag, width: (w * .56).clamp(170.0, 250.0)),
            ),
            const SizedBox(height: 22),
            _TitleBlock(media: media, details: details, compact: true, centered: true),
            const SizedBox(height: 16),
            _Body(media: media, details: details, compact: true, centered: true),
          ],
        );
    }
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.media, required this.heroTag, required this.width});
  final Media media;
  final String? heroTag;
  final double width;

  @override
  Widget build(BuildContext context) {
    final small = media.poster();
    final poster = Container(
      width: width,
      height: width * 1.5,
      decoration: BoxDecoration(
        color: VyseColors.surface,
        borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .55), blurRadius: 34, offset: const Offset(0, 16))],
      ),
      clipBehavior: Clip.antiAlias,
      child: media.poster('w500') == null
          ? Icon(Icons.movie_outlined, color: VyseColors.textFaint)
          : CachedNetworkImage(
              imageUrl: media.poster('w500')!,
              httpHeaders: NetImage.effectiveHeaders(media.poster('w500')!),
              fit: BoxFit.cover,
              memCacheWidth: decodeWidth(context, width),
              fadeInDuration: Duration.zero,
              // The card's w342 copy is already cached: no blank frame during the flight.
              placeholder: (_, _) => small == null ? const SizedBox() : Image(image: NetImage.copyFor(context, small, width), fit: BoxFit.cover),
              errorWidget: (_, _, _) => Icon(Icons.movie_outlined, color: VyseColors.textFaint),
            ),
    );
    if (heroTag == null) return FadeSlideIn(offset: 14, child: poster);
    return Hero(tag: heroTag!, child: poster);
  }
}

class _InfoColumn extends StatelessWidget {
  const _InfoColumn({required this.media, required this.details});
  final Media media;
  final MediaDetails? details;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _TitleBlock(media: media, details: details),
      SizedBox(height: tvLook ? 16 : 18),
      _Body(media: media, details: details),
    ],
  );
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({required this.media, required this.details, this.compact = false, this.centered = false});
  final Media media;
  final MediaDetails? details;
  final bool compact;
  final bool centered;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      FadeSlideIn(
        delay: const Duration(milliseconds: 60),
        offset: 12,
        child: Text(
          media.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: tvLook
              ? const TextStyle(fontSize: 36, height: 1.12, fontWeight: FontWeight.w600, letterSpacing: -.5)
              : TextStyle(
                  fontSize: compact ? 26 : 34,
                  height: 1.08,
                  fontWeight: FontWeight.w800,
                  letterSpacing: compact ? -.6 : -1,
                  shadows: const [Shadow(color: Colors.black45, blurRadius: 20)],
                ),
        ),
      ),
      const SizedBox(height: 12),
      FadeSlideIn(
        delay: const Duration(milliseconds: 110),
        offset: 10,
        child: _MetaLine(media: media, details: details, centered: centered),
      ),
      const SizedBox(height: 12),
      // Lean: no AnimatedSize at all (a zero-length one re-dirties itself in layout).
      (Lean.on
          ? (Widget c) => Align(alignment: centered ? Alignment.topCenter : Alignment.topLeft, heightFactor: 1, child: c)
          : (Widget c) => AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              alignment: centered ? Alignment.topCenter : Alignment.topLeft,
              child: c,
            ))(
        details == null || details!.genres.isEmpty
            ? const SizedBox(width: double.infinity)
            : FadeSlideIn(
                offset: 6,
                child: Wrap(
                  alignment: centered ? WrapAlignment.center : WrapAlignment.start,
                  spacing: tvLook ? 8 : 6,
                  runSpacing: tvLook ? 8 : 6,
                  children: [for (final g in details!.genres) _GenreChip(label: g, media: media)],
                ),
              ),
      ),
    ],
  );
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.media, required this.details, this.centered = false});
  final Media media;
  final MediaDetails? details;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: VyseColors.textDim, fontSize: tvLook ? 14 : 13);
    final d = details;
    final films = d?.parts.length ?? 0;
    final parts = <Widget>[
      if (media.year != null) Text(media.year!, style: dim),
      Text(films > 0 ? 'Collection' : media.kind, style: dim),
      if (films > 0) Text('$films film${films == 1 ? '' : 's'}', style: dim),
      if (d?.runtime != null) Text(fmtRuntime(d!.runtime!, perEpisode: media.isTv), style: dim),
      if (d?.seasonCount != null) Text('${d!.seasonCount} season${d.seasonCount == 1 ? '' : 's'}', style: dim),
    ];
    return Wrap(
      alignment: centered ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) Text('·', style: TextStyle(color: VyseColors.textFaint, fontSize: 13)),
          parts[i],
        ],
        const SizedBox(width: 2),
        // An addon title with no rating: no "0.0".
        if (!media.isAddon || media.rating > 0)
        ValueListenableBuilder<bool>(
          valueListenable: AppSettings.hideSpoilers,
          builder: (context, hide, _) => hide
              ? const SizedBox.shrink()
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.star_rounded, color: VyseColors.star, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      media.rating.toStringAsFixed(1),
                      style: dim.copyWith(color: VyseColors.star, fontWeight: FontWeight.w600, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    if (d != null && d.voteCount > 0) ...[
                      const SizedBox(width: 4),
                      Text('(${fmtCompact(d.voteCount)})', style: dim.copyWith(color: VyseColors.textFaint)),
                    ],
                  ],
                ),
        ),
        if (d?.certification != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: VyseColors.ink.withValues(alpha: .3)),
            ),
            child: Text(
              d!.certification!,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: VyseColors.textDim),
            ),
          ),
      ],
    );
  }
}

class _GenreChip extends StatelessWidget {
  const _GenreChip({required this.label, required this.media});
  final String label;
  final Media media;

  bool get isTv => media.isTv;

  CatalogRef? get _catalog {
    final kind = media.addonType;
    final all = [
      for (final r in MetaAddons.catalogs)
        if (r.catalog.browsable && r.catalog.genres.any((g) => g.toLowerCase() == label.toLowerCase())) r,
    ];
    return all.where((r) => r.catalog.type == kind).firstOrNull ?? all.firstOrNull;
  }

  void _open(BuildContext context) {
    final g = DiscoverGenre.byName(label);
    if (g == null) return comingSoon(context, label);
    openDiscover(
      context,
      title: g.name,
      subtitle: isTv ? 'Series' : 'Movies',
      query: DiscoverQuery(genres: {g.name}, type: isTv ? MediaType.tv : MediaType.movie),
    );
  }

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    if (media.isAddon) {
      final r = _catalog;
      if (r == null) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: VyseColors.ink.withValues(alpha: .16))),
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
        );
      }
      final genre = r.catalog.genres.firstWhere((g) => g.toLowerCase() == label.toLowerCase());
      void open() => openCatalog(context, r, genre: genre);
      return tvLook ? TvChip(label: label, onTap: open) : M3Chip(label: label, onTap: open);
    }
    return tvLook ? TvChip(label: label, onTap: () => _open(context)) : M3Chip(label: label, onTap: () => _open(context));
  }

  Widget _vyse(BuildContext context) {
    if (media.isAddon) {
      final r = _catalog;
      final chip = AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: VyseColors.ink.withValues(alpha: .08)),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
      );
      if (r == null) return chip;
      final genre = r.catalog.genres.firstWhere((g) => g.toLowerCase() == label.toLowerCase());
      return Pressable(
        onTap: () => openCatalog(context, r, genre: genre),
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: VyseColors.ink.withValues(alpha: hovered ? .16 : .08)),
          child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim)),
        ),
      );
    }
    return _tmdbChip(context);
  }

  Widget _tmdbChip(BuildContext context) => Pressable(
    onTap: () => _open(context),
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: VyseColors.ink.withValues(alpha: hovered ? .16 : .08),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim),
      ),
    ),
  );
}

class _Body extends StatelessWidget {
  const _Body({required this.media, required this.details, this.compact = false, this.centered = false});
  final Media media;
  final MediaDetails? details;
  final bool compact;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final tagline = details?.tagline;
    final align = centered ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        if (tagline != null) ...[
          FadeSlideIn(
            offset: 8,
            child: Text(
              tagline,
              textAlign: align,
              style: TextStyle(color: VyseColors.text, fontSize: tvLook ? 16 : 14, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(height: 8),
        ],
        FadeSlideIn(
          delay: const Duration(milliseconds: 170),
          offset: 10,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ValueListenableBuilder<bool>(
              valueListenable: AppSettings.hideSpoilers,
              builder: (context, hide, _) {
                final text = hide ? 'Overview hidden by Spoiler Guard.' : (media.overview.isEmpty ? 'No overview yet.' : media.overview);
                if (tvLook && !hide && media.overview.isNotEmpty) return _TvOverview(title: media.title, text: text);
                return Text(
                  text,
                  textAlign: align,
                  // Four lines on TV so the buttons and tabs stay on the first screen.
                  maxLines: tvLook ? 4 : null,
                  overflow: tvLook ? TextOverflow.ellipsis : null,
                  style: tvLook ? _TvOverview.style(context) : TextStyle(color: VyseColors.textDim, fontSize: compact ? 13.5 : 14, height: 1.65),
                );
              },
            ),
          ),
        ),
        SizedBox(height: tvLook ? 24 : 22),
        FadeSlideIn(
          delay: const Duration(milliseconds: 230),
          offset: 10,
          child: _Actions(media: media, details: details, centered: centered),
        ),
      ],
    );
  }
}

/// The overview on a TV: four lines, so the buttons and tabs stay on the first screen. When it runs longer it is a
/// focus stop (Up from Play) that opens the whole text; Back closes it and focus returns here.
class _TvOverview extends StatelessWidget {
  const _TvOverview({required this.title, required this.text});
  final String title;
  final String text;

  static const _lines = 4;

  static TextStyle style(BuildContext context) => TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 15, height: 1.5);

  @override
  Widget build(BuildContext context) {
    final style = _TvOverview.style(context);
    final shown = Text(text, maxLines: _lines, overflow: TextOverflow.ellipsis, style: style);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: _lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();
        if (!cut) return shown;
        return Pressable(
          onTap: () => _showOverview(context, title, text),
          tooltip: 'Read the full overview',
          focusRadius: 10,
          focusInset: const EdgeInsets.fromLTRB(-10, -6, -10, -6),
          builder: (context, _, _) => shown,
        );
      },
    );
  }
}

/// The whole of a text a TV page cuts short (an overview, a person's other names), in a dialog whose Up and Down scroll it.
Future<void> showFullText(BuildContext context, String title, String text) => _showOverview(context, title, text);

Future<void> _showOverview(BuildContext context, String title, String text) => showDialog<void>(
  context: context,
  useRootNavigator: true,
  barrierColor: Colors.black.withValues(alpha: .6),
  builder: (_) => _OverviewDialog(title: title, text: text),
);

class _OverviewDialog extends StatefulWidget {
  const _OverviewDialog({required this.title, required this.text});
  final String title;
  final String text;

  @override
  State<_OverviewDialog> createState() => _OverviewDialogState();
}

class _OverviewDialogState extends State<_OverviewDialog> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Close is the only stop, so Up and Down scroll a text too long for the box.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    final key = e.logicalKey;
    if (e is KeyUpEvent || (key != LogicalKeyboardKey.arrowDown && key != LogicalKeyboardKey.arrowUp) || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final p = _scroll.position;
    final to = (p.pixels + p.viewportDimension * .6 * (key == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(p.minScrollExtent, p.maxScrollExtent);
    if ((to - p.pixels).abs() < 1) return KeyEventResult.ignored;
    _scroll.animateTo(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOutCubic);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    void close() => Navigator.of(context, rootNavigator: true).pop();
    return Dialog(
      backgroundColor: VyseColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 27),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: VyseColors.stroke)),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.2)),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    child: Text(widget.text, style: TextStyle(fontSize: 15, height: 1.55, color: VyseColors.textSoft)),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: TvButton(label: 'Close', onTap: close),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
