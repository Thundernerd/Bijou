part of 'my_list_page.dart';

class _Header extends StatelessWidget {
  const _Header({required this.items, required this.inProgress, required this.top, required this.side, required this.right, required this.onPick});
  final List<SavedTitle> items;
  final int inProgress;
  final double top;
  final double side;
  final double right;
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final films = items.where((s) => !s.media.isTv && !s.media.anime).length;
    final anime = items.where((s) => s.media.anime).length;
    final backdrop = items.map((s) => s.media.backdrop('w780')).whereType<String>().firstOrNull;
    final stats = [
      '${items.length} ${items.length == 1 ? 'title' : 'titles'}',
      if (films > 0) '$films ${films == 1 ? 'film' : 'films'}',
      if (items.length - films - anime > 0) '${items.length - films - anime} series',
      if (anime > 0) '$anime anime',
      if (inProgress > 0) '$inProgress in progress',
    ];
    if (tvLook) return _tv(stats);
    return Stack(children: [
      if (backdrop != null)
        Positioned.fill(
          // Clipped: the blur spreads past the header, and below it (where the mask doesn't reach) it laid a
          // grey band with a hard top edge behind the toolbar.
          child: ClipRect(child: RepaintBoundary(
            // Lean: the same wash without the three offscreen buffers, as plain draws of veils in the page's colour.
            child: Lean.on
                ? Stack(fit: StackFit.expand, children: [
                    ArtWash(url: backdrop, sigma: 36, filter: ArtWash.veil(VyseColors.bg.withValues(alpha: .55))),
                    Scrim.bottom(alphas: [1, 0], stops: [0, .85]),
                  ])
                : ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.white, Colors.transparent],
                stops: [.15, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: Opacity(
                opacity: .45,
                child: ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36, tileMode: TileMode.decal),
                  child: CachedNetworkImage(
                    imageUrl: backdrop,
                    httpHeaders: NetImage.effectiveHeaders(backdrop),
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 500),
                  ),
                ),
              ),
            ),
          )),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(side, top, right, phone ? 18 : 24),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: phone ? 36 : 42,
                  height: phone ? 36 : 42,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: LinearGradient(colors: [VyseColors.accent, VyseColors.accent.withValues(alpha: .55)]),
                    boxShadow: Lean.weak ? null : [BoxShadow(color: VyseColors.accent.withValues(alpha: .35), blurRadius: 16)],
                  ),
                  child: Icon(Icons.bookmark_rounded, size: phone ? 20 : 24, color: Colors.black),
                ),
                const SizedBox(width: 12),
                Text('My List', style: TextStyle(fontSize: phone ? 26 : 34, fontWeight: FontWeight.w900, letterSpacing: -.8)),
              ]),
              const SizedBox(height: 8),
              Text(
                items.isEmpty ? 'Titles you save show up here' : stats.join('  ·  '),
                style: TextStyle(fontSize: phone ? 12.5 : 14, color: VyseColors.textDim, fontWeight: FontWeight.w500),
              ),
            ]),
          ),
          if (onPick != null) _PickButton(onTap: onPick!, compact: phone),
        ]),
      ),
    ]);
  }

  /// A TV's header is the one Anime's and Discover's pages have: the title and a line under it, no wash or
  /// badge, with Can't decide? as an outlined TV button like their Filters.
  Widget _tv(List<String> stats) => Padding(
        // (+2: their pages start 26 below the chrome, and the toolbar below adds 4 to the 16 under it, their 20)
        padding: EdgeInsets.fromLTRB(side, top + 2, right, 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('My List', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.05)),
              const SizedBox(height: 6),
              Text(
                items.isEmpty ? 'Titles you save show up here' : stats.join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: VyseColors.textDim, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
          if (onPick != null) TvButton.outlined(icon: Icons.casino_rounded, label: "Can't decide?", onTap: onPick!),
        ]),
      );
}

class _PickButton extends StatelessWidget {
  const _PickButton({required this.onTap, required this.compact});
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Pick something from your list',
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : (hovered ? 1.03 : 1),
      duration: TvTheme.colourChange,
      child: AnimatedContainer(
        duration: TvTheme.colourChange,
        padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: compact ? 9 : 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .92),
          boxShadow: [if (hovered) BoxShadow(color: VyseColors.ink.withValues(alpha: .25), blurRadius: 18)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.casino_rounded, size: 18, color: Colors.black),
          if (!compact) ...[
            const SizedBox(width: 8),
            const Text("Can't decide?", style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: Colors.black)),
          ],
        ]),
      ),
    ),
  );
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    super.key,
    required this.search,
    required this.filter,
    required this.sort,
    required this.grid,
    required this.phone,
    required this.counts,
    required this.onFilter,
    required this.onSort,
    required this.onGrid,
    required this.onSelect,
    this.selectFocus,
  });
  final TextEditingController search;
  final _Filter filter;
  final _Sort sort;
  final bool grid;
  final bool phone;
  final Map<_Filter, int> counts;
  final ValueChanged<_Filter> onFilter;
  final ValueChanged<_Sort> onSort;
  final ValueChanged<bool> onGrid;
  final VoidCallback onSelect;
  final FocusNode? selectFocus;

  @override
  Widget build(BuildContext context) => tvLook ? _tv() : _other();

  /// A TV's bar is built from the TV widgets Anime's and Discover's bars use (outlined TV buttons for
  /// the tools, Discover's search box, and [_FilterTabs] in a row of their own under it), so it looks
  /// and focuses as theirs do.
  Widget _tv() => Row(children: [
        SizedBox(width: 240, child: VyseSearchField(controller: search, hint: 'Search your list', height: 40)),
        const Spacer(),
        _SortMenu(sort: sort, onSort: onSort, compact: false),
        const SizedBox(width: 10),
        // One button that switches between the two, named for the one in use.
        TvButton.outlined(
          icon: grid ? Icons.grid_view_rounded : Icons.view_agenda_outlined,
          label: grid ? 'Posters' : 'Rows',
          onTap: () => onGrid(!grid),
        ),
        const SizedBox(width: 10),
        TvButton.outlined(icon: Icons.checklist_rounded, label: 'Select', onTap: onSelect, focusNode: selectFocus),
      ]);

  Widget _other() {
    final searchBox = SizedBox(
      height: 40,
      child: TextField(
        controller: search,
        style: const TextStyle(fontSize: 13.5),
        cursorColor: VyseColors.accent,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search your list',
          hintStyle: TextStyle(fontSize: 13.5, color: VyseColors.textDim),
          prefixIcon: Icon(Icons.search_rounded, size: 19, color: VyseColors.textFaint),
          suffixIcon: withVoiceSearch(
            search.text.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close_rounded, size: 17, color: VyseColors.textDim),
                    onPressed: search.clear,
                  ),
            controller: search,
            prompt: 'Search your list',
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
          filled: true,
          fillColor: VyseColors.ink.withValues(alpha: .06),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
        ),
      ),
    );
    final tools = Row(mainAxisSize: MainAxisSize.min, children: [
      _SortMenu(sort: sort, onSort: onSort, compact: phone),
      const SizedBox(width: 6),
      _ViewToggle(grid: grid, onGrid: onGrid, compact: phone),
      const SizedBox(width: 6),
      // Labelled like the Sort pill: a tooltip doesn't show on D-pad focus.
      phone
          ? _RoundTool(icon: Icons.checklist_rounded, tooltip: 'Select', onTap: onSelect, focusNode: selectFocus)
          : _PillTool(icon: Icons.checklist_rounded, label: 'Select', onTap: onSelect, focusNode: selectFocus),
    ]);
    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final f in _Filter.values)
          if (f == _Filter.all || (counts[f] ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _Chip(label: f.label, count: counts[f] ?? 0, selected: f == filter, onTap: () => onFilter(f)),
            ),
      ]),
    );
    if (phone) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Expanded(child: searchBox), const SizedBox(width: 8), tools]),
        const SizedBox(height: 10),
        chips,
      ]);
    }
    return Row(children: [
      // 200, not 260: the labelled tools take room, and the chip strip needs enough of it that a chip
      // DpadReveal snaps to the strip's start (near it, it scrolls right back to 0) still fits whole.
      SizedBox(width: 200, child: searchBox),
      const SizedBox(width: 14),
      Expanded(child: chips),
      const SizedBox(width: 10),
      tools,
    ]);
  }
}

/// A TV's filters: TV tabs as Anime's sorts are, the width of the page and scrolled sideways where
/// they don't fit. OK picks one. Under the toolbar, and under the select bar in its place.
class _FilterTabs extends StatelessWidget {
  const _FilterTabs({required this.filter, required this.counts, required this.onFilter});
  final _Filter filter;
  final Map<_Filter, int> counts;
  final ValueChanged<_Filter> onFilter;

  @override
  Widget build(BuildContext context) {
    final filters = [for (final f in _Filter.values) if (f == _Filter.all || (counts[f] ?? 0) > 0) f];
    return TvTabRow(
      tabs: [for (final f in filters) '${f.label}  ${counts[f] ?? 0}'],
      selected: filters.indexOf(filter),
      onSelect: (i) => onFilter(filters[i]),
      selectOnFocus: false,
      scroll: true,
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.count, required this.selected, required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: TvTheme.colourChange,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: selected ? LinearGradient(colors: [VyseColors.accent.withValues(alpha: .24), VyseColors.accent.withValues(alpha: .08)]) : null,
        color: selected ? null : VyseColors.ink.withValues(alpha: hovered ? .09 : .05),
        border: Border.all(color: selected ? VyseColors.accent.withValues(alpha: .45) : Colors.transparent),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: selected ? Colors.white : VyseColors.textDim)),
        const SizedBox(width: 6),
        Text('$count', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: selected ? VyseColors.accent : VyseColors.textDim)),
      ]),
    ),
  );
}

class _RoundTool extends StatelessWidget {
  const _RoundTool({required this.icon, required this.tooltip, required this.onTap, this.focusNode, this.size = 40});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    focusNode: focusNode,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: TvTheme.colourChange,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: VyseColors.ink.withValues(alpha: hovered ? .12 : .06),
      ),
      child: Icon(icon, size: 19, color: VyseColors.text),
    ),
  );
}

class _PillTool extends StatelessWidget {
  const _PillTool({required this.icon, required this.label, required this.onTap, this.focusNode});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    focusNode: focusNode,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: TvTheme.colourChange,
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: VyseColors.ink.withValues(alpha: hovered ? .12 : .06)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 17),
        const SizedBox(width: 7),
        Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
      ]),
    ),
  );
}

/// Off the phone one segment carries its name: the focused one, else the active one. So the label
/// reads on D-pad focus (where a tooltip doesn't show) and the pill keeps about the same width.
class _ViewToggle extends StatefulWidget {
  const _ViewToggle({required this.grid, required this.onGrid, required this.compact});
  final bool grid;
  final ValueChanged<bool> onGrid;
  final bool compact;

  @override
  State<_ViewToggle> createState() => _ViewToggleState();
}

class _ViewToggleState extends State<_ViewToggle> {
  bool? _focused;

  @override
  Widget build(BuildContext context) {
    final named = _focused ?? widget.grid;
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .06), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (g, icon, tip) in const [(true, Icons.grid_view_rounded, 'Posters'), (false, Icons.view_agenda_outlined, 'Rows')])
          Pressable(
            tooltip: tip,
            onTap: () => widget.onGrid(g),
            onFocusChange: (f) => setState(() => _focused = f ? g : (_focused == g ? null : _focused)),
            builder: (context, hovered, _) {
              final on = widget.grid == g;
              final colour = on ? Colors.white : VyseColors.textDim;
              final label = !widget.compact && named == g;
              return AnimatedContainer(
                duration: TvTheme.colourChange,
                constraints: const BoxConstraints(minWidth: 36),
                padding: EdgeInsets.symmetric(horizontal: label ? 11 : 0),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  color: on ? VyseColors.ink.withValues(alpha: .16) : Colors.transparent,
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 17, color: colour),
                  if (label) ...[
                    const SizedBox(width: 6),
                    Text(tip, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: colour)),
                  ],
                ]),
              );
            },
          ),
      ]),
    );
  }
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.sort, required this.onSort, required this.compact});
  final _Sort sort;
  final ValueChanged<_Sort> onSort;
  final bool compact;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    alignmentOffset: const Offset(0, 6),
    style: MenuStyle(
      backgroundColor: WidgetStatePropertyAll(VyseColors.bg.withValues(alpha: 0.97)),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: VyseColors.ink.withValues(alpha: .08))),
      ),
    ),
    menuChildren: [
      for (final s in _Sort.values)
        DpadStart(
          start: s == sort,
          child: MenuItemButton(
            onPressed: () => onSort(s),
            leadingIcon: Icon(s.icon, size: 17, color: s == sort ? VyseColors.accent : VyseColors.textDim),
            trailingIcon: s == sort ? Icon(Icons.check_rounded, size: 17, color: VyseColors.accent) : null,
            style: const ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(210, 42))),
            child: Text(s.label, style: TextStyle(fontSize: 13.5, fontWeight: s == sort ? FontWeight.w800 : FontWeight.w500)),
          ),
        ),
    ],
    builder: (context, controller, _) => ValueListenableBuilder<bool>(
      valueListenable: LatestRelease.busy,
      builder: (context, busy, _) {
        final syncing = busy && sort == _Sort.released;
        void open() => controller.isOpen ? controller.close() : controller.open();
        if (tvLook) return TvButton.outlined(icon: syncing ? Icons.sync_rounded : sort.icon, label: sort.label, onTap: open);
        return Pressable(
          tooltip: syncing ? 'Checking for new episodes…' : 'Sort',
          onTap: open,
          builder: (context, hovered, _) => AnimatedContainer(
            duration: TvTheme.colourChange,
            height: 40,
            padding: EdgeInsets.symmetric(horizontal: compact ? 11 : 14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: VyseColors.ink.withValues(alpha: hovered ? .12 : .06)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              syncing
                  ? SizedBox.square(dimension: 17, child: Padding(
                      padding: const EdgeInsets.all(1.5),
                      child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.accent),
                    ))
                  : Icon(sort.icon, size: 17),
              if (!compact) ...[
                const SizedBox(width: 7),
                Text(sort.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                const SizedBox(width: 2),
                Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: VyseColors.textDim),
              ],
            ]),
          ),
        );
      },
    ),
  );
}

class _SelectBar extends StatelessWidget {
  const _SelectBar({
    required this.count,
    required this.total,
    required this.doneFocus,
    required this.onAll,
    required this.onNone,
    required this.onRemove,
    required this.onCancel,
  });
  final int count;
  final int total;
  final FocusNode doneFocus;
  final VoidCallback onAll;
  final VoidCallback onNone;
  final VoidCallback? onRemove;
  final VoidCallback onCancel;

  @override
  // 40 high like the toolbar it replaces, so the grid below doesn't jump entering select mode.
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.symmetric(horizontal: 3),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: LinearGradient(colors: [VyseColors.accent.withValues(alpha: .18), VyseColors.accent.withValues(alpha: .05)]),
      border: Border.all(color: VyseColors.accent.withValues(alpha: .3)),
    ),
    child: Row(children: [
      _RoundTool(icon: Icons.close_rounded, tooltip: 'Done', onTap: onCancel, focusNode: doneFocus, size: 32),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          count == 0 ? 'Select titles' : '$count selected',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      // Stays in place once everything is picked (as Select none), so focus isn't dropped onto Remove.
      if (total > 0)
        TextButton(
          onPressed: count < total ? onAll : onNone,
          child: Text(count < total ? 'Select all' : 'Select none', style: TextStyle(color: VyseColors.text, fontWeight: FontWeight.w700)),
        ),
      const SizedBox(width: 4),
      Pressable(
        onTap: onRemove,
        builder: (context, hovered, _) => AnimatedOpacity(
          opacity: onRemove == null ? .4 : 1,
          duration: TvTheme.colourChange,
          child: AnimatedContainer(
            duration: TvTheme.colourChange,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: VyseColors.danger.withValues(alpha: hovered ? .3 : .18),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.delete_outline_rounded, size: 17, color: VyseColors.danger),
              const SizedBox(width: 6),
              Text('Remove', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: VyseColors.dangerSoft)),
            ]),
          ),
        ),
      ),
    ]),
  );
}
