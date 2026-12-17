part of 'details_page.dart';

class _FactsPanel extends StatelessWidget {
  const _FactsPanel({required this.media, required this.details});
  final Media media;
  final MediaDetails? details;

  static const _value = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.35);

  List<(String, Widget)> _rows(MediaDetails d) {
    String? join(List<String> l) => l.isEmpty ? null : l.join(', ');
    final text = <(String, String?)>[
      ('Status', d.status),
      (media.isTv ? 'First aired' : 'Released', d.released == null ? null : fmtDate(d.released!)),
      ('Runtime', d.runtime == null ? null : fmtRuntime(d.runtime!, perEpisode: media.isTv)),
      if (media.isTv) ('Episodes', d.episodeCount?.toString()),
      (media.isTv ? 'Created by' : 'Director', join(d.directors)),
      if (!media.isTv) ('Writers', join(d.writers)),
      if (media.isAddon) ('Starring', join([for (final c in d.cast.take(6)) c.name])),
    ];
    final studios = media.isTv ? d.networks : d.studios;
    final tail = <(String, String?)>[
      ('Country', join(d.countries)),
      ('Language', d.language),
      if (d.budget > 0) ('Budget', fmtMoney(d.budget)),
      if (d.revenue > 0) ('Box office', fmtMoney(d.revenue)),
    ];
    Widget plain(String v) => Text(v, maxLines: 2, overflow: TextOverflow.ellipsis, style: _value);
    return [
      for (final (k, v) in text)
        if (v != null && v.isNotEmpty) (k, plain(v)),
      if (studios.isNotEmpty)
        (
          media.isTv ? 'Network' : 'Studio',
          Wrap(
            // A focused link's ring reaches past its text (FocusTheme.textLinkInset plus the ring):
            // room for it, so it doesn't sit against the next name.
            spacing: 14,
            runSpacing: 6,
            children: [for (final (i, s) in studios.indexed) _StudioLink(studio: s, last: i == studios.length - 1)],
          ),
        ),
      for (final (k, v) in tail)
        if (v != null && v.isNotEmpty) (k, plain(v)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = details;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 900 ? 4 : (c.maxWidth > 520 ? 3 : 2);
        final cellW = (c.maxWidth / cols).floorToDouble();
        Widget cell(String label, Widget value) => Container(
          width: cellW,
          padding: const EdgeInsets.fromLTRB(0, 13, 18, 13),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: VyseColors.ink.withValues(alpha: .08))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
              const SizedBox(height: 4),
              value,
            ],
          ),
        );
        // Lean: no AnimatedSize at all (a zero-length one re-dirties itself in layout).
        final Widget Function(Widget) sized = Lean.on
            ? (c) => c
            : (c) => AnimatedSize(duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic, alignment: Alignment.topLeft, child: c);
        return sized(
          d == null
              ? Shimmer(
                  child: Wrap(
                    children: [for (var i = 0; i < cols * 2; i++) cell('', SkeletonBox(width: cellW * .6, height: 12, radius: 4))],
                  ),
                )
              : Wrap(
                  children: [
                    for (final (i, row) in _rows(d).indexed)
                      FadeSlideIn(
                        delay: Duration(milliseconds: 30 * i),
                        offset: 6,
                        child: cell(row.$1, row.$2),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _StudioLink extends StatelessWidget {
  const _StudioLink({required this.studio, required this.last});
  final Studio studio;
  final bool last;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => openStudio(context, studio),
    tooltip: 'Open ${studio.kind.toLowerCase()}',
    builder: (context, hovered, _) => Text(
      last ? studio.name : '${studio.name},',
      style: _FactsPanel._value.copyWith(
        color: hovered ? VyseColors.accent : VyseColors.text,
        decoration: hovered ? TextDecoration.underline : TextDecoration.none,
        decorationColor: VyseColors.accent,
      ),
    ),
  );
}

class _FranchiseCard extends StatelessWidget {
  const _FranchiseCard({required this.media, required this.number, required this.viewing, required this.crossover, required this.heroTag});
  final Media media;
  final int number;
  final bool viewing;
  final bool crossover;
  final String heroTag;

  @override
  Widget build(BuildContext context) {
    final year = media.year ?? 'Not out yet';
    return PosterCard(
      media: media,
      heroTag: heroTag,
      named: true,
      rank: number,
      detail: crossover ? '$year · Crossover' : year,
      badge: viewing
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .72), borderRadius: BorderRadius.circular(4)),
              child: const Text('Viewing', style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w800, color: Colors.white)),
            )
          : ValueListenableBuilder<List<WatchEntry>>(
              valueListenable: WatchProgress.entries,
              builder: (context, _, _) => WatchProgress.isSeen(media)
                  ? DecoratedBox(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: .55)),
                      child: const WatchedTick(seen: true),
                    )
                  : const SizedBox.shrink(),
            ),
    );
  }
}

class _CastTile extends StatelessWidget {
  const _CastTile({required this.member, required this.heroTag});
  final CastMember member;
  final String heroTag;

  void _openPerson(BuildContext context) => openPerson(context, id: member.id, name: member.name, profilePath: member.profilePath, heroTag: heroTag);

  @override
  Widget build(BuildContext context) => tvLook
      ? TvCard(
          onTap: () => _openPerson(context),
          aspectRatio: 2 / 3,
          title: member.name,
          subtitle: member.character,
          image: member.photo == null
              ? Center(child: Icon(Icons.person_rounded, color: VyseColors.textFaint, size: 32))
              : Hero(
                  tag: heroTag,
                  child: CachedNetworkImage(
                    imageUrl: member.photo!,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    memCacheWidth: (124 * MediaQuery.devicePixelRatioOf(context)).round(),
                    fadeInDuration: Duration.zero,
                    placeholder: (_, _) => const SizedBox(),
                  ),
                ),
        )
      : Pressable(
    onTap: () => _openPerson(context),
    builder: (context, hovered, pressed) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: pressed ? .95 : (hovered ? 1.03 : 1),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: FocusRingTarget(
           child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 104,
            height: 140,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: VyseColors.surfaceHi,
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .4 : .06)),
            ),
            clipBehavior: Clip.antiAlias,
            child: member.photo == null
                ? Icon(Icons.person_rounded, color: VyseColors.textFaint, size: 32)
                : Hero(
                    tag: heroTag,
                    child: CachedNetworkImage(
                      imageUrl: member.photo!,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      // Square: as wide as the tile is tall.
                      memCacheWidth: NetImage.note(member.photo!, decodeWidth(context, 140)),
                      fadeInDuration: const Duration(milliseconds: 250),
                      placeholder: (_, _) => const SizedBox(),
                    ),
                  ),
           ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          member.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.left,
          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textSoft),
        ),
        const SizedBox(height: 2),
        Text(
          member.character,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.left,
          style: TextStyle(fontSize: 10.5, color: VyseColors.textFaint),
        ),
      ],
    ),
  );
}

class _VideoCard extends StatelessWidget {
  const _VideoCard({required this.video});
  final Video video;

  @override
  Widget build(BuildContext context) => tvLook
      ? TvCard(
          onTap: () => _open(context, video.url),
          aspectRatio: 16 / 9,
          title: video.name,
          subtitle: video.type,
          image: Stack(fit: StackFit.expand, children: [
            CachedNetworkImage(
              imageUrl: video.thumbnail,
              fit: BoxFit.cover,
              memCacheWidth: (260 * MediaQuery.devicePixelRatioOf(context)).round(),
              fadeInDuration: Duration.zero,
              placeholder: (_, _) => const SizedBox(),
            ),
            const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white, size: 40)),
          ]),
        )
      : Pressable(
    onTap: () => _open(context, video.url),
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .98 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .05), width: hovered ? 2 : 1),
        ),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), color: VyseColors.surface),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, c) => CachedNetworkImage(
                imageUrl: video.thumbnail,
                fit: BoxFit.cover,
                memCacheWidth: decodeWidth(context, coverWidth(c, 16 / 9)),
                placeholder: (_, _) => const SizedBox(),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.center,
                  colors: [Color(0xE6000000), Color(0x00000000)],
                ),
              ),
            ),
            Center(
              child: AnimatedScale(
                scale: hovered ? 1.12 : 1,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hovered ? Colors.white : Colors.black.withValues(alpha: .5),
                    border: Border.all(color: VyseColors.ink.withValues(alpha: .6)),
                  ),
                  child: Icon(Icons.play_arrow_rounded, color: hovered ? Colors.black : Colors.white, size: 26),
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    video.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  Text(video.type, style: TextStyle(fontSize: 10.5, color: VyseColors.textDim)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CastSkeleton extends StatelessWidget {
  const _CastSkeleton();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: Layout.inset(context)),
    child: Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(width: 60, height: 14, radius: 4),
          const SizedBox(height: 16),
          ClipRect(
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              maxWidth: double.infinity,
              fit: OverflowBoxFit.deferToChild,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 8; i++) ...[
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.surface),
                    ),
                    const SizedBox(width: 24),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: Layout.inset(context)),
    child: Row(
      children: [
        Icon(Icons.wifi_off_rounded, size: 18, color: VyseColors.textFaint),
        const SizedBox(width: 10),
        Text("Couldn't load the full details.", style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
        const SizedBox(width: 8),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
