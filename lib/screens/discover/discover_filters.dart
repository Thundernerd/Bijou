part of 'discover_page.dart';

class _ExtensionFilterPanel extends StatelessWidget {
  const _ExtensionFilterPanel({
    required this.feeds,
    required this.selected,
    required this.genre,
    required this.onPickFeed,
    required this.onPickGenre,
  });

  final List<({CatalogRef ref, String label})> feeds;
  final CatalogRef selected;
  final String? genre;
  final ValueChanged<CatalogRef> onPickFeed;
  final ValueChanged<String?> onPickGenre;

  @override
  Widget build(BuildContext context) {
    final genres = selected.catalog.genres;
    final required = selected.catalog.genreRequired;
    final canReset = !required && genre != null;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.tune_rounded, size: 16, color: VyseColors.text),
        const SizedBox(width: 8),
        const Text('Filters', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const Spacer(),
        AnimatedOpacity(
          opacity: canReset ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: IgnorePointer(
            ignoring: !canReset,
            child: Pressable(
              focusable: canReset,
              onTap: () => onPickGenre(null),
              builder: (context, hovered, _) => Text(
                'Reset',
                style: TextStyle(
                  fontSize: tvLook ? 14 : 12,
                  fontWeight: FontWeight.w600,
                  color: hovered ? VyseColors.text : VyseColors.accent,
                ),
              ),
            ),
          ),
        ),
      ]),
      if (feeds.length > 1) ...[
        const _Label('Feed'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final f in feeds)
            _Chip(
              label: f.label,
              selected: f.ref == selected,
              onTap: () => onPickFeed(f.ref),
            ),
        ]),
      ],
      if (genres.isNotEmpty) ...[
        const _Label('Genres'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (!required)
            _Chip(
              label: 'All',
              selected: genre == null,
              onTap: () => onPickGenre(null),
            ),
          for (final g in genres)
            _Chip(
              label: g,
              selected: genre == g,
              onTap: () => onPickGenre(!required && genre == g ? null : g),
            ),
        ]),
      ],
    ]);
  }
}

class _FilterPanel extends StatelessWidget {
  const _FilterPanel({required this.query, required this.onChanged});
  final DiscoverQuery query;
  final void Function(DiscoverQuery q, {bool debounce}) onChanged;

  static final _thisYear = DateTime.now().year;

  static final _decades = <(String, int?, int?)>[
    ('This year', _thisYear, _thisYear),
    ('2020s', 2020, 2029),
    ('2010s', 2010, 2019),
    ('2000s', 2000, 2009),
    ('1990s', 1990, 1999),
    ('Older', null, 1989),
  ];

  @override
  Widget build(BuildContext context) {
    final q = query;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.tune_rounded, size: 16, color: VyseColors.text),
        const SizedBox(width: 8),
        const Text('Filters', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const Spacer(),
        AnimatedOpacity(
          opacity: q.activeFilters > 0 ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: IgnorePointer(
            ignoring: q.activeFilters == 0,
            child: Pressable(
              focusable: q.activeFilters > 0, // faded out, it is not a focus stop either
              onTap: () => onChanged(q.cleared()),
              builder: (context, hovered, _) => Text('Reset',
                  style: TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.accent)),
            ),
          ),
        ),
      ]),
      const _Label('Type'),
      _Segmented(
        options: const ['All', 'Movies', 'TV Shows'],
        index: q.type.index,
        // Drop genres the new catalogue can't filter by.
        onChanged: (i) => onChanged(q.copyWith(type: MediaType.values[i]).availableGenresOnly()),
      ),
      const _Label('Genres'),
      const GenreLegend(),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final g in discoverGenres)
          if (q.genreAvailable(g)) GenreChip(label: g.name, mode: q.genreMode(g.name), onTap: () => onChanged(q.cycleGenre(g.name))),
      ]),
      const _Label('Release year'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (label, from, to) in _decades)
          _Chip(
            label: label,
            selected: q.yearFrom == from && q.yearTo == to,
            onTap: () => q.yearFrom == from && q.yearTo == to
                ? onChanged(q.copyWith(yearFrom: null, yearTo: null))
                : onChanged(q.copyWith(yearFrom: from, yearTo: to)),
          ),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: _MenuButton<int?>(
            label: q.yearFrom?.toString() ?? 'From',
            active: q.yearFrom != null,
            fallback: _thisYear,
            options: [(null, 'Any'), for (var y = _thisYear + 2; y >= 1920; y--) (y, '$y')],
            onSelected: (y) => onChanged(q.copyWith(
              yearFrom: y,
              yearTo: y != null && q.yearTo != null && q.yearTo! < y ? y : q.yearTo,
            )),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: Text('to', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
        ),
        Expanded(
          child: _MenuButton<int?>(
            label: q.yearTo?.toString() ?? 'To',
            active: q.yearTo != null,
            fallback: _thisYear,
            options: [(null, 'Any'), for (var y = _thisYear + 2; y >= 1920; y--) (y, '$y')],
            onSelected: (y) => onChanged(q.copyWith(
              yearTo: y,
              yearFrom: y != null && q.yearFrom != null && q.yearFrom! > y ? y : q.yearFrom,
            )),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: Text('Include upcoming releases', style: TextStyle(fontSize: tvLook ? 14 : 12.5, color: VyseColors.textDim)),
        ),
        _Toggle(label: 'Include upcoming releases', value: q.upcoming, onChanged: (v) => onChanged(q.copyWith(upcoming: v))),
      ]),
      const _Label('Rating'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        _Chip(
          label: 'Any score',
          icon: Icons.star_rounded,
          selected: !q.hasRating,
          onTap: () => onChanged(q.copyWith(minRating: 0, maxRating: 10)),
        ),
        for (final r in const [6, 7, 8, 9])
          _Chip(
            label: '$r+',
            icon: Icons.star_rounded,
            selected: q.minRating == r && q.maxRating == 10,
            onTap: () => onChanged(q.copyWith(minRating: r.toDouble(), maxRating: 10)),
          ),
      ]),
      const SizedBox(height: 6),
      if (tvLook) ...[
        // (a RangeSlider's thumbs can't be reached with a remote: a TV gets a From and a To, each its own stop)
        _TvRatingStop(
          label: 'From',
          value: q.minRating,
          text: q.minRating <= 0 ? 'Any' : q.minRating.toStringAsFixed(1),
          onChanged: (v) => onChanged(q.copyWith(minRating: v, maxRating: v > q.maxRating ? v : q.maxRating), debounce: true),
        ),
        const SizedBox(height: 6),
        _TvRatingStop(
          label: 'To',
          value: q.maxRating,
          text: q.maxRating >= 10 ? 'Any' : q.maxRating.toStringAsFixed(1),
          onChanged: (v) => onChanged(q.copyWith(maxRating: v, minRating: v < q.minRating ? v : q.minRating), debounce: true),
        ),
      ] else ...[
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: VyseColors.accent,
            inactiveTrackColor: VyseColors.ink.withValues(alpha: .1),
            thumbColor: Colors.white,
            overlayColor: VyseColors.accent.withValues(alpha: .15),
            rangeThumbShape: const RoundRangeSliderThumbShape(enabledThumbRadius: 7, elevation: 2),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            rangeTrackShape: const RoundedRectRangeSliderTrackShape(),
            showValueIndicator: ShowValueIndicator.never,
            padding: EdgeInsets.zero,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: RangeSlider(
              values: RangeValues(q.minRating, q.maxRating),
              min: 0,
              max: 10,
              divisions: 20,
              onChanged: (v) => onChanged(q.copyWith(minRating: v.start, maxRating: v.end), debounce: true),
            ),
          ),
        ),
        Text(q.hasRating ? _ratingLabel(q.minRating, q.maxRating) : 'Any score',
            style: TextStyle(fontSize: 11.5, color: VyseColors.textFaint)),
      ],
      const _Label('Number of ratings'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (label, v) in const [('Auto', null), ('100+', 100), ('1K+', 1000), ('10K+', 10000)])
          _Chip(label: label, selected: q.minVotes == v, onTap: () => onChanged(q.copyWith(minVotes: v))),
      ]),
      const _Label('Original language'),
      _MenuButton<String?>(
        label: languageName(q.language),
        active: q.language != null,
        options: discoverLanguages,
        onSelected: (code) => onChanged(q.copyWith(language: code)),
      ),
      const _Label('Streaming on'),
      _ProviderPicker(
        selected: q.providers,
        onToggle: (id) {
          final set = {...q.providers};
          if (!set.remove(id)) set.add(id);
          onChanged(q.copyWith(providers: set));
        },
      ),
    ]);
  }
}

/// One end of the rating range on a TV: its name, a slider, and what it is set to. Left and Right step half a star.
class _TvRatingStop extends StatelessWidget {
  const _TvRatingStop({required this.label, required this.value, required this.text, required this.onChanged});
  final String label;
  final double value;
  final String text;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => DpadSlider(
        value: value,
        max: 10,
        step: .5,
        onChanged: onChanged,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            SizedBox(width: 44, child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VyseColors.textDim))),
            Expanded(
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  activeTrackColor: VyseColors.accent,
                  inactiveTrackColor: VyseColors.ink.withValues(alpha: .1),
                  thumbColor: Colors.white,
                  overlayColor: VyseColors.accent.withValues(alpha: .15),
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: Slider(value: value, max: 10, divisions: 20, onChanged: onChanged),
              ),
            ),
            SizedBox(
              width: 64,
              child: Text(
                text,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: text == 'Any' ? VyseColors.textFaint : VyseColors.text,
                ),
              ),
            ),
          ]),
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .93 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: selected ? Colors.white : VyseColors.ink.withValues(alpha: hovered ? .12 : .05),
              border: Border.all(color: selected ? Colors.white : VyseColors.ink.withValues(alpha: .06)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[
                Icon(icon, size: tvLook ? 16 : 13, color: selected ? VyseColors.accentHot : VyseColors.star),
                const SizedBox(width: 4),
              ],
              Text(label,
                  style: TextStyle(
                    fontSize: tvLook ? 14 : 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.black : (hovered ? VyseColors.text : VyseColors.textDim),
                  )),
            ]),
          ),
        ),
      );
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.options, required this.index, required this.onChanged});
  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: VyseColors.ink.withValues(alpha: .05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: VyseColors.ink.withValues(alpha: .05)),
        ),
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth / options.length;
          return Stack(children: [
            AnimatedPositioned(
              duration: Lean.time(const Duration(milliseconds: 320)),
              curve: Curves.easeOutBack,
              left: index * w,
              top: 0,
              bottom: 0,
              width: w,
              child: Container(
                decoration: BoxDecoration(
                  color: VyseColors.ink.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: Lean.weak ? null : [BoxShadow(color: Colors.black.withValues(alpha: .25), blurRadius: 8, offset: const Offset(0, 2))],
                ),
              ),
            ),
            Row(children: [
              for (var i = 0; i < options.length; i++)
                // (on a TV the sheet opens with the ring on the type in use, not on the first)
                _startIf(
                  tvLook && i == index,
                  SizedBox(
                    width: w,
                    child: Pressable(
                      onTap: () => onChanged(i),
                      builder: (context, hovered, _) => Center(
                        child: AnimatedDefaultTextStyle(
                          duration: Lean.time(const Duration(milliseconds: 200)),
                          // (merged into the inherited style: on its own it would drop the app's font)
                          style: DefaultTextStyle.of(context).style.merge(TextStyle(
                            fontSize: tvLook ? 14 : 12.5,
                            fontWeight: FontWeight.w600,
                            color: i == index ? VyseColors.text : (hovered ? VyseColors.text : VyseColors.textFaint),
                          )),
                          child: Text(options[i]),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ]);
        }),
      );
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: value,
        label: label,
        child: Pressable(
          onTap: () => onChanged(!value),
          activated: value,
          builder: (context, hovered, _) => AnimatedContainer(
            duration: Lean.time(const Duration(milliseconds: 220)),
            curve: Curves.easeOutCubic,
            width: 36,
            height: 21,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              color: value ? VyseColors.accent : VyseColors.ink.withValues(alpha: hovered ? .2 : .13),
            ),
            child: AnimatedAlign(
              duration: Lean.time(const Duration(milliseconds: 260)),
              curve: Curves.easeOutBack,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 16,
                height: 16,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 4, offset: Offset(0, 1))],
                ),
              ),
            ),
          ),
        ),
      );
}

Widget _startIf(bool start, Widget child) => start ? DpadStart(child: child) : child;

/// On a TV, the menu item a remote starts on when the menu opens.
class _StartItem<T> extends PopupMenuEntry<T> {
  const _StartItem(this.item);
  final PopupMenuItem<T> item;

  @override
  double get height => item.height;

  @override
  bool represents(T? value) => item.represents(value);

  @override
  State<_StartItem<T>> createState() => _StartItemState<T>();
}

class _StartItemState<T> extends State<_StartItem<T>> {
  @override
  Widget build(BuildContext context) => DpadStart(child: widget.item);
}

class _MenuButton<T> extends StatelessWidget {
  const _MenuButton({required this.label, required this.active, required this.options, required this.onSelected, this.fallback});
  final String label;
  final bool active;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;

  /// Where the menu opens when nothing in it is chosen (a year menu: this year, not the top of a hundred).
  final T? fallback;

  /// The item the menu opens on: the one chosen, else [fallback]'s; -1 for the top.
  int get _start {
    final chosen = options.indexWhere((o) => o.$2 == label);
    return chosen >= 0 || fallback == null ? chosen : options.indexWhere((o) => o.$1 == fallback);
  }

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final topLeft = box.localToGlobal(Offset(0, box.size.height + 4), ancestor: overlay);
    final start = _start;
    final picked = await showMenu<int>(
      context: context,
      initialValue: start >= 0 ? start : null,
      position: RelativeRect.fromRect(topLeft & Size(box.size.width, 0), Offset.zero & overlay.size),
      constraints: BoxConstraints(minWidth: box.size.width, maxWidth: box.size.width + 60, maxHeight: 320),
      color: VyseColors.surfaceHi,
      elevation: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: VyseColors.stroke)),
      items: [
        for (var i = 0; i < options.length; i++)
          if (tvLook && i == start) _StartItem(_item(i)) else _item(i),
      ],
    );
    if (picked != null) onSelected(options[picked].$1);
  }

  PopupMenuItem<int> _item(int i) => PopupMenuItem<int>(
        value: i,
        height: 34,
        child: Text(options[i].$2,
            style: TextStyle(
              fontSize: 13,
              color: options[i].$2 == label ? VyseColors.accent : VyseColors.text,
              fontWeight: options[i].$2 == label ? FontWeight.w700 : FontWeight.w500,
            )),
      );

  @override
  Widget build(BuildContext context) => Builder(
        builder: (context) => Pressable(
          onTap: () => _open(context),
          builder: (context, hovered, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: VyseColors.ink.withValues(alpha: hovered ? .1 : .05),
              border: Border.all(color: active ? VyseColors.accent.withValues(alpha: .5) : VyseColors.ink.withValues(alpha: .06)),
            ),
            child: Row(children: [
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: tvLook ? 14 : 12.5, color: active ? VyseColors.text : VyseColors.textDim)),
              ),
              Icon(Icons.expand_more_rounded, size: 16, color: hovered ? VyseColors.text : VyseColors.textFaint),
            ]),
          ),
        ),
      );
}

class _ProviderPicker extends StatefulWidget {
  const _ProviderPicker({required this.selected, required this.onToggle});
  final Set<int> selected;
  final ValueChanged<int> onToggle;

  @override
  State<_ProviderPicker> createState() => _ProviderPickerState();
}

/// Where the filters get the streaming services from (a test makes it fail).
@visibleForTesting
Future<List<WatchProvider>> Function() discoverProviders = () => HomeFeed.instance.providers();

class _ProviderPickerState extends State<_ProviderPicker> {
  var _providers = discoverProviders();

  /// On a TV, the name of the service under the ring: its tile is only a logo, and a tooltip never shows there.
  final _focused = ValueNotifier<String?>(null);

  /// The first service's tile, where the ring goes when a Retry it was on brings the services.
  final _first = FocusNode(debugLabel: 'first service');
  var _refocus = false;

  @override
  void dispose() {
    _focused.dispose();
    _first.dispose();
    super.dispose();
  }

  void _retry() {
    // (the Retry chip goes once they load: if the ring was on it, it moves to the first tile, not off to Show)
    _refocus = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<_ProviderPickerState>() == this;
    setState(() {
      _providers = discoverProviders();
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<WatchProvider>>(
        future: _providers,
        builder: (context, snap) {
          final list = snap.data;
          if (list == null && snap.hasError) {
            return Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text("Couldn't load the streaming services", style: TextStyle(fontSize: tvLook ? 14 : 12, color: VyseColors.textDim)),
              _Chip(label: 'Retry', selected: false, onTap: _retry),
            ]);
          }
          if (list == null) {
            return Shimmer(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < 10; i++) const SkeletonBox(width: 40, height: 40, radius: 10),
              ]),
            );
          }
          for (final p in list) {
            _providerNames[p.id] = p.name;
          }
          if (_refocus && list.isNotEmpty) {
            _refocus = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              // (given, not just requested: the D-pad root would take a plain request, made after the chip vanished, as a stray)
              if (mounted && _first.context != null) Dpad.giveFocus(_first);
            });
          }
          final tiles = Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in list)
              Pressable(
                tooltip: p.name,
                focusNode: identical(p, list.first) ? _first : null,
                onTap: () => widget.onToggle(p.id),
                onFocusChange: !tvLook
                    ? null
                    : (on) {
                        if (on) {
                          _focused.value = p.name;
                        } else if (_focused.value == p.name) {
                          _focused.value = null;
                        }
                      },
                builder: (context, hovered, pressed) {
                  final on = widget.selected.contains(p.id);
                  return AnimatedScale(
                    scale: pressed ? .9 : (hovered ? 1.06 : 1),
                    duration: const Duration(milliseconds: 160),
                    child: Stack(clipBehavior: Clip.none, children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: on ? Colors.white : VyseColors.ink.withValues(alpha: .06),
                            width: on ? 2 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: AnimatedOpacity(
                          opacity: on || hovered || widget.selected.isEmpty ? 1 : .45,
                          duration: const Duration(milliseconds: 180),
                          child: p.logo == null
                              ? Center(child: Text(p.name.characters.first, style: const TextStyle(fontWeight: FontWeight.w800)))
                              : CachedNetworkImage(imageUrl: p.logo!, fit: BoxFit.cover, memCacheWidth: decodeWidth(context, 40)),
                        ),
                      ),
                      Positioned(
                        right: -4,
                        top: -4,
                        child: AnimatedScale(
                          scale: on ? 1 : 0,
                          duration: Lean.time(const Duration(milliseconds: 220)),
                          curve: Curves.easeOutBack,
                          child: Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: VyseColors.accent,
                              border: Border.all(color: VyseColors.bg, width: 2),
                            ),
                            child: const Icon(Icons.check_rounded, size: 9, color: Colors.black),
                          ),
                        ),
                      ),
                    ]),
                  );
                },
              ),
          ]);
          if (!tvLook) return tiles;
          // (a line kept for it either way, so the sheet doesn't shift as the ring moves on and off the tiles)
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            tiles,
            ValueListenableBuilder<String?>(
              valueListenable: _focused,
              builder: (context, name, _) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 20,
                  child: Text(name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: VyseColors.textDim)),
                ),
              ),
            ),
          ]);
        },
      );
}

String _short(int n) => n >= 1000 ? '${n ~/ 1000}K' : '$n';

String _ratingLabel(double min, double max) =>
    max >= 10 ? '★ ${min.toStringAsFixed(min % 1 == 0 ? 0 : 1)}+' : '★ ${min.toStringAsFixed(1)} – ${max.toStringAsFixed(1)}';

String _yearLabel(int? from, int? to) {
  if (from != null && to != null) return from == to ? '$from' : '$from – $to';
  if (from != null) return 'From $from';
  return 'Before ${to! + 1}';
}
