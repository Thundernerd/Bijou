part of 'episode_explorer.dart';

class _LayoutMenu extends StatefulWidget {
  const _LayoutMenu({required this.show});
  final Media show;

  @override
  State<_LayoutMenu> createState() => _LayoutMenuState();
}

class _LayoutMenuState extends State<_LayoutMenu> {
  late final Future<SeasonLayout?> _layout = SeasonLayouts.of(widget.show);

  @override
  Widget build(BuildContext context) => FutureBuilder<SeasonLayout?>(
    future: _layout,
    builder: (context, snap) {
      final now = snap.data?.id ?? SeasonLayouts.own;
      final choices = [
        (SeasonLayouts.own, 'TMDB default', null),
        for (final g in SeasonLayouts.groups(widget.show)) (g.id, g.name, '${g.groups} ${g.groups == 1 ? 'part' : 'parts'}  ·  ${g.episodes} episodes'),
      ];
      return MenuAnchor(
        alignmentOffset: const Offset(0, 6),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(VyseColors.bg.withValues(alpha: 0.97)),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
          maximumSize: const WidgetStatePropertyAll(Size(360, 420)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: VyseColors.ink.withValues(alpha: .08))),
          ),
        ),
        menuChildren: [
          for (final (id, name, detail) in choices)
            DpadStart(
              start: id == now,
              child: MenuItemButton(
                onPressed: () => SeasonLayouts.pick(widget.show, id),
                trailingIcon: id == now ? Icon(Icons.check_rounded, size: 17, color: VyseColors.accent) : null,
                style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(230, 46))),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 270),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: id == now ? FontWeight.w800 : FontWeight.w500)),
                      if (detail != null) Text(detail, style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
                    ],
                  ),
                ),
              ),
            ),
        ],
        builder: (context, controller, _) => tvLook
            ? Tooltip(
                message: 'Episode order',
                child: TvButton.outlined(
                  icon: Icons.layers_outlined,
                  label: choices.where((c) => c.$1 == now).firstOrNull?.$2 ?? 'TMDB default',
                  onTap: () => controller.isOpen ? controller.close() : controller.open(),
                ),
              )
            : Pressable(
          tooltip: 'Episode order',
          onTap: () => controller.isOpen ? controller.close() : controller.open(),
          builder: (context, hovered, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: VyseColors.ink.withValues(alpha: hovered ? .12 : .06)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.layers_outlined, size: 16),
                const SizedBox(width: 7),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    choices.where((c) => c.$1 == now).firstOrNull?.$2 ?? 'TMDB default',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: VyseColors.textDim),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SeasonNumber extends StatelessWidget {
  const _SeasonNumber({required this.season, required this.selected, required this.onTap, this.horizontal = false});
  final Season season;
  final bool selected;
  final bool horizontal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = season.number == 0 ? 'SP' : season.number.toString().padLeft(2, '0');
    // The gap to the next season sits outside the Pressable, and the room round the row inside it
    // is even: with the whole gap inside, the ring wrapped it and the row sat at the top of its ring.
    return Padding(
      padding: EdgeInsets.only(bottom: horizontal ? 0 : 2, right: horizontal ? 20 : 0),
      child: Pressable(
        tooltip: season.name,
        onTap: onTap,
        railEntry: selected,
        builder: (context, hovered, _) {
          final numeral = Text(
            label,
            style: selected
                ? TextStyle(fontSize: 46, height: 1, fontWeight: FontWeight.w900, letterSpacing: -2, color: VyseColors.text)
                : TextStyle(
                    fontSize: 46,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -2,
                    foreground: Paint()
                      ..style = PaintingStyle.stroke
                      // At rest about 5:1 on the page (V1): a thin outline needs the margin.
                      ..strokeWidth = 2
                      ..color = VyseColors.ink.withValues(alpha: hovered ? .85 : .5),
                  ),
          );
          final meta = AnimatedOpacity(
            opacity: selected || hovered ? 1 : 0,
            duration: Lean.time(const Duration(milliseconds: 180)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // A named season's title, readable from the D-pad rather than only in the tooltip.
                if (season.named) Text(season.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                Text(
                  season.number == 0 ? 'Specials' : '${season.episodes} episodes',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                if (season.year != null)
                  Text(season.year!, style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
              ],
            ),
          );
          final row = Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: Lean.time(const Duration(milliseconds: 220)),
                curve: Curves.easeOutCubic,
                width: 3,
                height: selected ? 30 : 0,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(2)),
              ),
              numeral,
              const SizedBox(width: 10),
              // (a horizontal list gives unbounded width: Flexible only in the vertical one)
              if (horizontal) meta else Flexible(child: meta),
            ],
          );
          return horizontal ? row : Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: row);
        },
      ),
    );
  }
}

class _MarkEpisode extends StatelessWidget {
  const _MarkEpisode({required this.seen, required this.onTap, this.focusNode});
  final bool seen;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => tvLook
      ? TvButton.outlined(
          icon: seen ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
          label: seen ? 'Watched' : 'Mark watched',
          onTap: onTap,
          focusNode: focusNode,
        )
      : Pressable(
    onTap: onTap,
    focusNode: focusNode,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 34,
        padding: const EdgeInsets.fromLTRB(9, 0, 15, 0),
        decoration: BoxDecoration(
          color: seen ? watchedGreen.withValues(alpha: hovered ? .2 : .12) : Colors.white.withValues(alpha: hovered ? .14 : .06),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: seen ? watchedGreen.withValues(alpha: .4) : Colors.white.withValues(alpha: hovered ? .22 : .08)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            WatchedTick(seen: seen, hovered: hovered),
            const SizedBox(width: 8),
            Text(seen ? 'Watched' : 'Mark watched', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    ),
  );
}

class _SeasonMarks extends StatelessWidget {
  const _SeasonMarks({required this.seen, required this.out, required this.whole, required this.done, required this.onTap, this.onDownloadBatch});
  final int seen;
  final int out;
  final bool whole; // a season (false: an anime's run, numbered straight through)
  final bool done;
  final VoidCallback onTap;
  final VoidCallback? onDownloadBatch;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        '$seen of $out watched',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: seen > 0 ? watchedGreen : VyseColors.textFaint),
      ),
      if (tvLook)
        TvButton.outlined(
          icon: done ? Icons.remove_done_rounded : Icons.done_all_rounded,
          label: 'Mark ${whole ? 'season' : 'all'} ${done ? 'unwatched' : 'watched'}',
          onTap: onTap,
        )
      else
      Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: hovered ? .13 : .05),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: Colors.white.withValues(alpha: hovered ? .2 : .08)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(done ? Icons.remove_done_rounded : Icons.done_all_rounded, size: 15, color: VyseColors.textDim),
              const SizedBox(width: 6),
              Text(
                'Mark ${whole ? 'season' : 'all'} ${done ? 'unwatched' : 'watched'}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
      if (onDownloadBatch != null && tvLook)
        TvButton.outlined(icon: Icons.download_rounded, label: 'Download episodes…', onTap: onDownloadBatch)
      else if (onDownloadBatch != null)
        Pressable(
          onTap: onDownloadBatch!,
          builder: (context, hovered, pressed) => AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: hovered ? .13 : .05),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.white.withValues(alpha: hovered ? .2 : .08)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.download_rounded, size: 15, color: VyseColors.textDim),
                const SizedBox(width: 6),
                const Text('Download episodes…', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
    ],
  );
}

Future<void> _downloadSeasonBatch(
  BuildContext context,
  Media show,
  Season season,
  List<Episode> episodes,
  bool Function(Episode) seen,
) async {
  final unwatched = {for (final e in episodes) if (!seen(e)) e.shownNumber};
  final selected = unwatched.isNotEmpty ? {...unwatched} : {for (final e in episodes) e.shownNumber};
  final confirmed = await showDialog<List<Episode>>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        backgroundColor: VyseColors.surfaceHi,
        title: Text('Download ${season.label}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 420,
          height: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(label: const Text('All'), onPressed: () => setState(() => selected.addAll(episodes.map((e) => e.shownNumber)))),
                  if (unwatched.isNotEmpty)
                    ActionChip(label: const Text('Unwatched'), onPressed: () => setState(() => selected..clear()..addAll(unwatched))),
                  ActionChip(label: const Text('Clear'), onPressed: () => setState(selected.clear)),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  itemCount: episodes.length,
                  itemBuilder: (_, idx) {
                    final e = episodes[idx];
                    final on = selected.contains(e.shownNumber);
                    return CheckboxListTile(
                      dense: true,
                      value: on,
                      onChanged: (v) => setState(() => v == true ? selected.add(e.shownNumber) : selected.remove(e.shownNumber)),
                      title: Text('E${e.shownNumber.toString().padLeft(2, '0')} · ${e.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: selected.isEmpty ? null : () => Navigator.pop(ctx, [for (final e in episodes) if (selected.contains(e.shownNumber)) e]),
            child: Text('Download ${selected.length}'),
          ),
        ],
      ),
    ),
  );
  if (confirmed == null || confirmed.isEmpty || !context.mounted) return;
  showToast(context, Text('Finding streams for ${confirmed.length} episode(s)…', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.download_rounded);
  // A season of the list can hold episodes of several TMDB seasons.
  var res = (queued: 0, skipped: 0, failed: 0);
  for (final own in {for (final e in confirmed) e.season}) {
    final r = await queueEpisodeDownloads(
      show,
      own,
      [for (final e in confirmed) if (e.season == own) (number: e.number, name: e.name, runtime: e.runtime)],
    );
    res = (queued: res.queued + r.queued, skipped: res.skipped + r.skipped, failed: res.failed + r.failed);
  }
  if (!context.mounted) return;
  final parts = [
    if (res.queued > 0) '${res.queued} queued',
    if (res.skipped > 0) '${res.skipped} already in Downloads',
    if (res.failed > 0) '${res.failed} had no direct source',
  ];
  showToast(
    context,
    Text(parts.isEmpty ? 'Nothing queued' : parts.join(' · '), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    icon: res.queued > 0 ? Icons.download_done_rounded : Icons.info_outline_rounded,
  );
}
