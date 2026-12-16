part of 'my_list_page.dart';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays < 7) return '${d.inDays} d ago';
  if (d.inDays < 60) return '${d.inDays ~/ 7} wk ago';
  return '${d.inDays ~/ 30} mo ago';
}

/// Decoded at the size it's drawn ([width] real pixels, or from the box): an addon's poster can be 2000px wide.
Widget _img(String? url, {int? width}) {
  if (url == null) return ColoredBox(color: VyseColors.surface, child: Center(child: Icon(Icons.movie_outlined, color: VyseColors.textFaint)));
  Widget image(int? w) => CachedNetworkImage(
        imageUrl: url,
        httpHeaders: NetImage.effectiveHeaders(url),
        fit: BoxFit.cover,
        memCacheWidth: NetImage.note(url, w),
        fadeInDuration: const Duration(milliseconds: 250),
        placeholder: (_, _) => ColoredBox(color: VyseColors.surface),
        errorWidget: (_, _, _) => ColoredBox(color: VyseColors.surface),
      );
  return width != null ? image(width) : LayoutBuilder(builder: (context, c) => image(decodeWidth(context, coverWidth(c))));
}

class _Check extends StatelessWidget {
  const _Check({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 150),
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: on ? VyseColors.accent : Colors.black.withValues(alpha: .5),
      border: Border.all(color: on ? VyseColors.accent : VyseColors.ink.withValues(alpha: .7), width: 1.5),
    ),
    child: on ? Icon(Icons.check_rounded, size: 16, color: VyseColors.onAccent) : null,
  );
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) => Stack(children: [
    Container(height: 3, color: VyseColors.ink.withValues(alpha: .18)),
    FractionallySizedBox(
      widthFactor: fraction,
      child: Container(
        height: 3,
        decoration: BoxDecoration(
          color: VyseColors.accent,
          boxShadow: [BoxShadow(color: VyseColors.accent.withValues(alpha: .7), blurRadius: 6)],
        ),
      ),
    ),
  ]);
}

class _PosterTile extends StatelessWidget {
  const _PosterTile({
    required this.item,
    required this.progress,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    this.named = false,
  });
  final SavedTitle item;
  final WatchEntry? progress;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  final bool named;

  @override
  Widget build(BuildContext context) {
    final m = item.media;
    final p = progress;
    return GestureDetector(
      onLongPress: onLongPress,
      child: Pressable(
        onTap: onTap,
        focusInset: named ? EdgeInsets.only(bottom: CardName.heightOf(context)) : EdgeInsets.zero,
        builder: (context, hovered, pressed) => named
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: _poster(m, p, hovered, pressed)),
                CardName(title: m.title, detail: m.year ?? m.kind),
              ])
            : _poster(m, p, hovered, pressed),
      ),
    );
  }

  Widget _poster(Media m, WatchEntry? p, bool hovered, bool pressed) => Builder(
        builder: (context) => AnimatedScale(
          scale: pressed ? .97 : (selecting && !selected ? .96 : 1),
          duration: const Duration(milliseconds: 150),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), color: VyseColors.surface),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: selected ? VyseColors.accent : (hovered ? Colors.white : VyseColors.ink.withValues(alpha: .05)),
                width: selected || hovered ? 2 : 1,
              ),
            ),
            child: Stack(fit: StackFit.expand, children: [
              // The decode width is worked out outside the Hero so its flight back keeps this copy.
              LayoutBuilder(builder: (context, c) => Hero(tag: 'mylist/${m.key}', child: _img(m.poster(), width: decodeWidth(context, coverWidth(c))))),
              AnimatedOpacity(
                opacity: hovered && !selecting ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Color(0xE0000000), Color(0x00000000)]),
                  ),
                ),
              ),
              if (!selecting)
                Positioned(
                  left: 8,
                  right: 8,
                  bottom: p == null ? 8 : 12,
                  child: AnimatedOpacity(
                    opacity: hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    child: IgnorePointer(
                      ignoring: !hovered,
                      child: Row(children: [
                        _TileAction(icon: Icons.play_arrow_rounded, tooltip: p == null ? 'Play' : 'Resume', primary: true, onTap: () => _play(context, m, p)),
                        const Spacer(),
                        _TileAction(icon: Icons.bookmark_remove_outlined, tooltip: 'Remove from My List', onTap: () => TrackerHub.myListRemove({m.key})),
                      ]),
                    ),
                  ),
                ),
              if (p != null) ...[
                if (p.season != null && p.episode != null)
                  Positioned(
                    top: 7,
                    left: 7,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .7), borderRadius: BorderRadius.circular(6)),
                      child: ListenableBuilder(
                        listenable: SeasonLayouts.changed,
                        builder: (_, _) => Text(SeasonLayouts.label(m, p.season, p.episode ?? 0), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                Positioned(left: 0, right: 0, bottom: 0, child: _ProgressLine(fraction: p.fraction)),
              ],
              if (selecting) Positioned(top: 7, right: 7, child: _Check(on: selected)),
            ]),
          ),
        ),
      );
}

class _TileAction extends StatelessWidget {
  const _TileAction({required this.icon, required this.tooltip, required this.onTap, this.primary = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .9 : (hovered ? 1.08 : 1),
      duration: const Duration(milliseconds: 120),
      child: Container(
        width: primary ? 36 : 32,
        height: primary ? 36 : 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: primary ? Colors.white : Colors.black.withValues(alpha: .6),
          border: primary ? null : Border.all(color: VyseColors.ink.withValues(alpha: .3)),
        ),
        child: Icon(icon, size: primary ? 22 : 17, color: primary ? Colors.black : Colors.white),
      ),
    ),
  );
}

class _RowTile extends StatelessWidget {
  const _RowTile({
    required this.item,
    required this.progress,
    required this.phone,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });
  final SavedTitle item;
  final WatchEntry? progress;
  final bool phone;
  final bool selecting;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final m = item.media;
    final p = progress;
    final meta = [
      m.kind,
      if (m.year != null) m.year!,
      if (m.rating > 0) '★ ${m.rating.toStringAsFixed(1)}',
      'added ${_ago(item.added)}',
    ].join('  ·  ');
    return GestureDetector(
      onLongPress: onLongPress,
      child: Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .985 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: selected ? VyseColors.accent.withValues(alpha: .1) : VyseColors.ink.withValues(alpha: hovered ? .07 : .035),
              border: Border.all(color: selected ? VyseColors.accent.withValues(alpha: .6) : VyseColors.ink.withValues(alpha: hovered ? .14 : .05)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Stack(fit: StackFit.expand, children: [
                    _img(m.backdrop('w300') ?? m.poster()),
                    if (p != null) Positioned(left: 0, right: 0, bottom: 0, child: _ProgressLine(fraction: p.fraction)),
                    if (selecting) Positioned(top: 6, left: 6, child: _Check(on: selected)),
                  ]),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text(
                    m.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: phone ? 14.5 : 16, fontWeight: FontWeight.w800, letterSpacing: -.2),
                  ),
                  const SizedBox(height: 3),
                  Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: VyseColors.textFaint)),
                  if (p != null) ...[
                    const SizedBox(height: 6),
                    ListenableBuilder(
                      listenable: SeasonLayouts.changed,
                      builder: (_, _) => Text(
                        [if (p.season != null && p.episode != null) SeasonLayouts.label(m, p.season, p.episode ?? 0), _left(p.left)].join('  ·  '),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VyseColors.accent),
                      ),
                    ),
                  ] else if (!phone && m.overview.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(m.overview, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.35, color: VyseColors.textDim)),
                  ],
                ]),
              ),
              if (!selecting) ...[
                const SizedBox(width: 10),
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _TileAction(icon: Icons.play_arrow_rounded, tooltip: p == null ? 'Play' : 'Resume', primary: true, onTap: () => _play(context, m, p)),
                  if (!phone) ...[
                    const SizedBox(height: 8),
                    _TileAction(icon: Icons.bookmark_remove_outlined, tooltip: 'Remove from My List', onTap: () => TrackerHub.myListRemove({m.key})),
                  ],
                ]),
                const SizedBox(width: 4),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
