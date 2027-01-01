import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../data/anime/anilist.dart';
import '../../data/app_settings.dart';
import '../../dpad/dpad_seek.dart' show DpadSlider;
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../../widgets/common.dart';
import '../../widgets/m3.dart' show M3Switch;
import '../../widgets/voice_search.dart';
import '../../widgets/section_chrome.dart' show GenreChip, GenreLegend;

class AnimeFilters extends StatefulWidget {
  const AnimeFilters({super.key, required this.query, required this.onChanged, this.showSeasonYear = true});
  final AnimeQuery query;
  final void Function(AnimeQuery q, {bool debounce}) onChanged;

  /// Off in the Seasonal view, whose season stepper owns the season and year.
  final bool showSeasonYear;

  @override
  State<AnimeFilters> createState() => _AnimeFiltersState();
}

class _AnimeFiltersState extends State<AnimeFilters> {
  final _tagSearch = TextEditingController();

  /// On a TV, the tag under the ring: its description shows under the tags, as a tooltip never does there.
  final _focusedTag = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _tagSearch.dispose();
    _focusedTag.dispose();
    super.dispose();
  }

  ValueChanged<bool>? _tagFocus(String name) => !tvLook
      ? null
      : (on) {
          if (on) {
            _focusedTag.value = name;
          } else if (_focusedTag.value == name) {
            _focusedTag.value = null;
          }
        };

  AnimeQuery get q => widget.query;
  bool get _adult => AppSettings.animeAdult.value;

  Future<void> _allowAdult() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Adult anime (18+)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: Text(
            'This shows hentai and other titles AniList marks as adult, including explicit cover art. '
            "Only turn it on if you're 18 or older. You can turn it off again here.",
            style: TextStyle(color: VyseColors.textDim, height: 1.5),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: VyseColors.accent, foregroundColor: VyseColors.onAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("I'm 18 or older", style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    AppSettings.animeAdult.set(true);
    _set(q.copyWith(adult: AdultFilter.include));
  }
  void _set(AnimeQuery next, {bool debounce = false}) => widget.onChanged(next, debounce: debounce);

  Set<String> _flip(Set<String> s, String x) => s.contains(x) ? ({...s}..remove(x)) : {...s, x};

  void _cycle(String x) {
    final inc = q.tags, exc = q.tagsNot;
    final (Set<String> i, Set<String> e) = inc.contains(x)
        ? ({...inc}..remove(x), {...exc, x})
        : (exc.contains(x) ? (inc, {...exc}..remove(x)) : ({...inc, x}, exc));
    _set(q.copyWith(tags: i, tagsNot: e));
  }

  int _state(String x) => q.tags.contains(x) ? 1 : (q.tagsNot.contains(x) ? 2 : 0);

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year + 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const _Label('Genres'),
      const GenreLegend(),
      const SizedBox(height: 10),
      _Loaded<List<String>>(
        load: AniList.genres,
        builder: (genres) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final g in genres)
            if (_adult || !adultGenres.contains(g)) GenreChip(label: g, mode: q.genreMode(g), onTap: () => _set(q.cycleGenre(g))),
        ]),
      ),
      _Label('Tags', hint: tvLook ? 'OK once to include, twice to exclude' : 'Tap once to include, twice to exclude'),
      _Loaded<List<AnimeTag>>(
        load: AniList.tags,
        builder: (tags) => ValueListenableBuilder<TextEditingValue>(
          valueListenable: _tagSearch,
          builder: (context, v, _) {
            final picked = [...q.tags, ...q.tagsNot];
            final about = {for (final t in tags) t.name: t.description};
            final find = v.text.trim().toLowerCase();
            final matches = find.isEmpty
                ? const <AnimeTag>[]
                : tags.where((t) => !picked.contains(t.name) && (_adult || !t.adult) && (t.name.toLowerCase().contains(find) || t.category.toLowerCase().contains(find))).take(30).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(
                controller: _tagSearch,
                style: TextStyle(fontSize: tvLook ? 14 : 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Find a tag: isekai, time travel, iyashikei…',
                  hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: tvLook ? 14 : 13),
                  prefixIcon: Icon(Icons.sell_outlined, size: 17, color: VyseColors.textDim),
                  suffixIcon: withVoiceSearch(null, controller: _tagSearch, prompt: 'Find a tag'),
                  filled: true,
                  fillColor: VyseColors.ink.withValues(alpha: .05),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                ),
              ),
              if (picked.isNotEmpty || matches.isNotEmpty) const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                // (keyed by name, and with the same tooltip either way, so a tag that moves from the matches
                // to the picked ones is the same control and keeps the focus)
                for (final t in picked)
                  _TriChip(key: ValueKey(t), label: t, state: _state(t), tooltip: about[t], onTap: () => _cycle(t), onFocusChange: _tagFocus(t)),
                for (final t in matches)
                  _TriChip(key: ValueKey(t.name), label: t.name, state: 0, tooltip: t.description, onTap: () => _cycle(t.name), onFocusChange: _tagFocus(t.name)),
              ]),
              if (tvLook && (picked.isNotEmpty || matches.isNotEmpty))
                // (two lines kept for it either way, so the sheet doesn't shift as the ring moves on and off the tags)
                ValueListenableBuilder<String?>(
                  valueListenable: _focusedTag,
                  builder: (context, name, _) => _Caption(name == null ? null : about[name]),
                ),
              if (find.isNotEmpty && matches.isEmpty)
                Padding(padding: EdgeInsets.only(top: 8), child: Text('No tag by that name', style: TextStyle(fontSize: 12, color: VyseColors.textFaint))),
              if (picked.isNotEmpty)
                _Percent(
                  label: 'Minimum tag relevance',
                  value: q.tagRank ?? 0,
                  onChanged: (v) => _set(q.copyWith(tagRank: v == 0 ? null : v), debounce: true),
                ),
            ]);
          },
        ),
      ),
      const _Label('Format'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final MapEntry(:key, :value) in animeFormats.entries)
          _Chip(label: value, selected: q.formats.contains(key), onTap: () => _set(q.copyWith(formats: _flip(q.formats, key)))),
      ]),
      const _Label('Airing status'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final MapEntry(:key, :value) in animeStatuses.entries)
          _Chip(label: value, selected: q.statuses.contains(key), onTap: () => _set(q.copyWith(statuses: _flip(q.statuses, key)))),
      ]),
      if (widget.showSeasonYear) ...[
        const _Label('Season'),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final MapEntry(:key, :value) in animeSeasons.entries)
            _Chip(label: value, selected: q.season == key, onTap: () => _set(q.copyWith(season: q.season == key ? null : key))),
        ]),
        const _Label('Year'),
        Row(children: [
          Expanded(
            child: _YearPick(
              label: q.yearFrom == null ? 'From any year' : 'From ${q.yearFrom}',
              active: q.yearFrom != null,
              selected: q.yearFrom,
              first: year,
              onPicked: (y) => _set(q.copyWith(yearFrom: y, yearTo: y != null && q.yearTo != null && q.yearTo! < y ? y : q.yearTo)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _YearPick(
              label: q.yearTo == null ? 'To any year' : 'To ${q.yearTo}',
              active: q.yearTo != null,
              selected: q.yearTo,
              first: year,
              onPicked: (y) => _set(q.copyWith(yearTo: y, yearFrom: y != null && q.yearFrom != null && q.yearFrom! > y ? y : q.yearFrom)),
            ),
          ),
        ]),
      ],
      const _Label('Streaming on'),
      _Loaded<List<StreamingSite>>(
        load: AniList.streamingSites,
        builder: (sites) => Wrap(spacing: 6, runSpacing: 6, children: [
          for (final s in sites) _Chip(label: s.name, selected: q.streaming.contains(s.name), onTap: () => _set(q.copyWith(streaming: _flip(q.streaming, s.name)))),
        ]),
      ),
      const _Label('Country of origin'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final MapEntry(:key, :value) in animeCountries.entries)
          _Chip(label: value, selected: q.country == key, onTap: () => _set(q.copyWith(country: q.country == key ? null : key))),
      ]),
      const _Label('Source material'),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final MapEntry(:key, :value) in animeSources.entries)
          _Chip(label: value, selected: q.sources.contains(key), onTap: () => _set(q.copyWith(sources: _flip(q.sources, key)))),
      ]),
      _Range(
        label: 'Episodes',
        max: AnimeQuery.maxEpisodes,
        lo: q.episodesMin,
        hi: q.episodesMax,
        unit: '',
        step: 1,
        onChanged: (lo, hi) => _set(q.copyWith(episodesMin: lo, episodesMax: hi), debounce: true),
      ),
      _Range(
        label: 'Episode length',
        max: AnimeQuery.maxDuration,
        lo: q.durationMin,
        hi: q.durationMax,
        unit: ' min',
        step: 5,
        onChanged: (lo, hi) => _set(q.copyWith(durationMin: lo, durationMax: hi), debounce: true),
      ),
      _Range(
        label: 'Average score',
        max: 100,
        lo: q.scoreMin,
        hi: q.scoreMax,
        unit: '%',
        step: 5,
        onChanged: (lo, hi) => _set(q.copyWith(scoreMin: lo, scoreMax: hi), debounce: true),
      ),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Doujin only', style: TextStyle(fontSize: tvLook ? 14 : 13, fontWeight: FontWeight.w600)),
            SizedBox(height: 2),
            Text('Self-published, unlicensed works', style: TextStyle(fontSize: tvLook ? 12 : 11.5, color: VyseColors.textFaint)),
          ]),
        ),
        M3Switch(value: q.doujin, color: VyseColors.accent, onChanged: (v) => _set(q.copyWith(doujin: v))),
      ]),
      const _Label('Adult content (18+)'),
      if (!_adult)
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Show adult anime', style: TextStyle(fontSize: tvLook ? 14 : 13, fontWeight: FontWeight.w600)),
              SizedBox(height: 2),
              Text('Hentai and other titles AniList marks 18+', style: TextStyle(fontSize: tvLook ? 12 : 11.5, color: VyseColors.textFaint)),
            ]),
          ),
          M3Switch(value: false, color: VyseColors.accent, onChanged: (_) => _allowAdult()),
        ])
      else ...[
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (f, label) in const [(AdultFilter.hide, 'Hide'), (AdultFilter.include, 'Include'), (AdultFilter.only, 'Only adult')])
            _Chip(label: label, selected: q.adult == f, onTap: () => _set(q.copyWith(adult: f))),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: VyseColors.textDim),
            onPressed: () => AppSettings.animeAdult.set(false),
            child: Text('Turn adult content off', style: TextStyle(fontSize: tvLook ? 14 : 12)),
          ),
        ),
      ],
    ]);
  }
}

/// What AniList lists, and when it couldn't be reached, a line saying so with a Retry that asks again.
class _Loaded<T> extends StatefulWidget {
  const _Loaded({required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(T value) builder;

  @override
  State<_Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends State<_Loaded<T>> {
  late var _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, s) {
          if (s.hasData) return widget.builder(s.data as T);
          if (s.hasError) {
            return Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text("Couldn't load these from AniList", style: TextStyle(fontSize: tvLook ? 14 : 12, color: VyseColors.textDim)),
              _Chip(label: 'Retry', selected: false, onTap: () => setState(() {
                _future = widget.load();
              })),
            ]);
          }
          return const Shimmer(child: SkeletonBox(width: double.infinity, height: 64, radius: 8));
        },
      );
}

/// A TV's line under a group of chips telling what the one under the ring is (two lines kept for it).
class _Caption extends StatelessWidget {
  const _Caption(this.text);
  final String? text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          height: 40,
          child: Text(
            text ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, height: 1.3, color: VyseColors.textDim),
          ),
        ),
      );
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.hint});
  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Row(children: [
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
          if (hint != null) ...[
            const SizedBox(width: 8),
            Flexible(child: Text(hint!, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: tvLook ? 12 : 11, color: VyseColors.textFaint))),
          ],
        ]),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _TriChip(label: label, state: selected ? 1 : 0, onTap: onTap);
}

/// 0 off, 1 included, 2 excluded.
class _TriChip extends StatelessWidget {
  const _TriChip({super.key, required this.label, required this.state, required this.onTap, this.tooltip, this.onFocusChange});
  final String label;
  final int state;
  final VoidCallback onTap;
  final String? tooltip;
  final ValueChanged<bool>? onFocusChange;

  @override
  Widget build(BuildContext context) => Pressable(
        tooltip: tooltip == null || tooltip!.isEmpty ? null : tooltip,
        onTap: onTap,
        onFocusChange: onFocusChange,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .93 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: switch (state) {
                1 => Colors.white,
                2 => VyseColors.danger.withValues(alpha: .2),
                _ => VyseColors.ink.withValues(alpha: hovered ? .12 : .05),
              },
              border: Border.all(
                color: switch (state) {
                  1 => Colors.white,
                  2 => VyseColors.danger.withValues(alpha: .6),
                  _ => VyseColors.ink.withValues(alpha: .06),
                },
              ),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (state == 2) ...[Icon(Icons.remove_circle_outline_rounded, size: tvLook ? 16 : 13, color: VyseColors.dangerSoft), const SizedBox(width: 4)],
              Text(
                label,
                style: TextStyle(
                  fontSize: tvLook ? 14 : 12,
                  fontWeight: FontWeight.w600,
                  decoration: state == 2 ? TextDecoration.lineThrough : null,
                  decorationColor: VyseColors.dangerSoft,
                  color: switch (state) {
                    1 => Colors.black,
                    2 => VyseColors.dangerSoft,
                    _ => hovered ? VyseColors.text : VyseColors.textDim,
                  },
                ),
              ),
            ]),
          ),
        ),
      );
}

class _YearPick extends StatelessWidget {
  const _YearPick({required this.label, required this.active, required this.first, required this.onPicked, this.selected});
  final String label;
  final bool active;
  final int first;
  final ValueChanged<int?> onPicked;
  final int? selected;

  /// Where the menu opens: the year picked, else this year (not the top of 80-odd years).
  int get _start => selected ?? DateTime.now().year;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
        tooltip: '',
        initialValue: _start,
        color: VyseColors.surfaceHi,
        constraints: const BoxConstraints(maxHeight: 320, minWidth: 140),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: VyseColors.stroke)),
        onSelected: (y) => onPicked(y == 0 ? null : y),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 0, height: 34, child: Text('Any year', style: TextStyle(fontSize: 13))),
          for (var y = first; y >= 1940; y--)
            if (tvLook && y == _start)
              _StartItem(PopupMenuItem(value: y, height: 34, child: Text('$y', style: const TextStyle(fontSize: 13))))
            else
              PopupMenuItem(value: y, height: 34, child: Text('$y', style: const TextStyle(fontSize: 13))),
        ],
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: VyseColors.ink.withValues(alpha: .05),
            border: Border.all(color: active ? VyseColors.accent.withValues(alpha: .5) : VyseColors.ink.withValues(alpha: .06)),
          ),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: tvLook ? 14 : 12.5, color: active ? VyseColors.text : VyseColors.textDim))),
            Icon(Icons.expand_more_rounded, size: 16, color: VyseColors.textFaint),
          ]),
        ),
      );
}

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

/// 0 means no minimum.
class _Percent extends StatefulWidget {
  const _Percent({required this.label, required this.value, required this.onChanged});
  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_Percent> createState() => _PercentState();
}

class _PercentState extends State<_Percent> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final v = _dragging ?? widget.value.toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(children: [
          Text(widget.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
          const Spacer(),
          Text(v == 0 ? 'Any' : '${v.round()}%+', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: v == 0 ? VyseColors.textFaint : VyseColors.text)),
        ]),
      ),
      SliderTheme(
        data: _sliderLook(context),
        child: _onTv(
          value: v,
          max: 100,
          step: 5,
          onChanged: (x) => widget.onChanged(x.round()),
          child: Slider(
            value: v,
            max: 100,
            divisions: 20,
            onChanged: (x) => setState(() => _dragging = x),
            onChangeEnd: (x) {
              setState(() => _dragging = null);
              widget.onChanged(x.round());
            },
          ),
        ),
      ),
    ]);
  }
}

/// At its ends a side means no limit.
class _Range extends StatefulWidget {
  const _Range({required this.label, required this.max, required this.lo, required this.hi, required this.unit, required this.step, required this.onChanged});
  final String label;
  final int max;

  /// What one press of Left or Right moves a TV stop by.
  final int step;
  final int? lo;
  final int? hi;
  final String unit;
  final void Function(int? lo, int? hi) onChanged;

  @override
  State<_Range> createState() => _RangeState();
}

class _RangeState extends State<_Range> {
  RangeValues? _dragging;

  RangeValues get _values => _dragging ?? RangeValues((widget.lo ?? 0).toDouble(), (widget.hi ?? widget.max).toDouble());

  void _commit(int a, int b) => widget.onChanged(a == 0 ? null : a, b == widget.max ? null : b);

  /// A RangeSlider's thumbs can't be reached with a remote, so a TV gets a From and a To, each its own stop;
  /// moving one past the other takes the other along, like the year pickers.
  List<Widget> _stops(int lo, int hi) {
    final top = widget.max.toDouble();
    return [
      const SizedBox(height: 6),
      _TvStop(
        label: 'From',
        value: lo.toDouble(),
        max: top,
        step: widget.step.toDouble(),
        text: lo == 0 ? 'Any' : '$lo${widget.unit}',
        onChanged: (x) {
          final a = x.round();
          _commit(a, a > hi ? a : hi);
        },
      ),
      const SizedBox(height: 6),
      _TvStop(
        label: 'To',
        value: hi.toDouble(),
        max: top,
        step: widget.step.toDouble(),
        text: hi == widget.max ? 'Any' : '$hi${widget.unit}',
        onChanged: (x) {
          final b = x.round();
          _commit(b < lo ? b : lo, b);
        },
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final v = _values;
    final lo = v.start.round(), hi = v.end.round();
    final any = lo == 0 && hi == widget.max;
    final text = any ? 'Any' : '$lo–${hi == widget.max ? '${widget.max}+' : '$hi'}${widget.unit}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(top: 22),
        child: Row(children: [
          Text(widget.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: VyseColors.textDim)),
          const Spacer(),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: any ? VyseColors.textFaint : VyseColors.text)),
        ]),
      ),
      if (tvLook)
        ..._stops(lo, hi)
      else
        SliderTheme(
          data: _sliderLook(context),
          child: RangeSlider(
            values: v,
            max: widget.max.toDouble(),
            divisions: widget.max,
            onChanged: (r) => setState(() => _dragging = r),
            onChangeEnd: (r) {
              setState(() => _dragging = null);
              _commit(r.start.round(), r.end.round());
            },
          ),
        ),
    ]);
  }
}

SliderThemeData _sliderLook(BuildContext context) => SliderTheme.of(context).copyWith(
      activeTrackColor: VyseColors.accent,
      inactiveTrackColor: VyseColors.ink.withValues(alpha: .1),
      thumbColor: Colors.white,
      overlayColor: VyseColors.accent.withValues(alpha: .15),
      trackHeight: 3,
    );

/// On a TV a Material slider would keep Up and Down too: there it is one stop that Left and Right step.
Widget _onTv({required double value, required double max, required double step, required ValueChanged<double> onChanged, required Widget child}) =>
    tvLook ? DpadSlider(value: value, max: max, step: step, onChanged: onChanged, child: child) : child;

/// One end of a range on a TV: its name, a slider, and what it is set to.
class _TvStop extends StatelessWidget {
  const _TvStop({required this.label, required this.value, required this.max, required this.step, required this.text, required this.onChanged});
  final String label;
  final double value;
  final double max;
  final double step;
  final String text;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    const figures = [FontFeature.tabularFigures()];
    final any = text == 'Any';
    return DpadSlider(
      value: value,
      max: max,
      step: step,
      onChanged: onChanged,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(children: [
          SizedBox(width: 44, child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: VyseColors.textDim))),
          Expanded(
            child: SliderTheme(
              data: _sliderLook(context),
              child: Slider(value: value, max: max, divisions: (max / step).round(), onChanged: onChanged),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              text,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: figures, color: any ? VyseColors.textFaint : VyseColors.text),
            ),
          ),
        ]),
      ),
    );
  }
}
