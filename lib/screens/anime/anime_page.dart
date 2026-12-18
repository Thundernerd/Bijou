import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/lean.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../data/anime/anilist.dart';
import '../../data/app_settings.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart';
import '../../widgets/back_link.dart';
import '../../widgets/common.dart';
import '../../widgets/voice_search.dart';
import '../../widgets/media_rows.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show GenreChip, VyseSearchField;
import '../../widgets/section_chrome.dart' as chrome show BackLink;
import '../../widgets/tv.dart' show TvButton, TvTabRow;
import 'anime_card.dart';
import 'anime_filters.dart';

export 'anime_card.dart';

part 'anime_bars.dart';

class AnimePage extends StatefulWidget {
  const AnimePage({super.key, this.title = 'Anime', this.initial = const AnimeQuery()});
  final String title;
  final AnimeQuery initial;

  @override
  State<AnimePage> createState() => _AnimePageState();
}

class _AnimePageState extends State<AnimePage> {
  late var _q = widget.initial;
  final _items = <Anime>[];
  final _ids = <int>{};
  var _page = 0;
  var _hasMore = true;
  var _total = 0;
  var _loading = false;
  var _reloading = false;
  Object? _error;
  var _generation = 0; // pages from an older result set are dropped
  Timer? _debounce;
  var _searching = false;
  final _changed = ValueNotifier<int>(0);
  final _scroll = ScrollController();
  final _filterScroll = ScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.hasClients && _scroll.position.extentAfter < 1000) {
        _fills = 0;
        _more();
      }
    });
    // AniList names streaming services; its filter takes their ids
    AniList.streamingSites().then((sites) {
      for (final s in sites) {
        AnimeQuery.streamingIds[s.name] = s.ids;
      }
    }, onError: (Object _) {});
    AniList.tags().then((tags) => _adultTags.addAll([for (final t in tags) if (t.adult) t.name]), onError: (Object _) {});
    AppSettings.animeAdult.addListener(_adultChanged);
    _load();
  }

  static final _adultTags = <String>{};

  /// Never anything adult while the switch is off.
  AnimeQuery get _sent => AppSettings.animeAdult.value ? _q : _q.withoutAdult(_adultTags);

  void _adultChanged() {
    if (!AppSettings.animeAdult.value) _apply(_q.withoutAdult(_adultTags));
  }

  @override
  void dispose() {
    AppSettings.animeAdult.removeListener(_adultChanged);
    _debounce?.cancel();
    _changed.dispose();
    _scroll.dispose();
    _filterScroll.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _notify() {
    if (mounted) setState(() {});
    _changed.value++;
  }

  // Any-of genres beyond what AniList is asked per page are checked here (genrePlan), so a page can come back too
  // short to scroll; the next few pages come by themselves.
  var _fills = 0;
  void _fill() {
    if (_loading || !_hasMore || _error != null || _fills >= 4) return;
    if (!_sent.genrePlan.check && _items.isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _loading || !_scroll.hasClients || _scroll.position.extentAfter >= 1000) return;
      _fills++;
      _more();
    });
  }

  Future<void> _load() async {
    final gen = ++_generation;
    _fills = 0;
    _loading = true;
    _reloading = _items.isNotEmpty;
    _error = null;
    _notify();
    try {
      final r = await AniList.browse(_sent);
      if (!mounted || gen != _generation) return;
      _items
        ..clear()
        ..addAll(r.items);
      _ids
        ..clear()
        ..addAll(r.items.map((a) => a.id));
      _page = 1;
      _hasMore = r.hasMore;
      _total = r.total;
    } catch (e) {
      if (!mounted || gen != _generation) return;
      _error = e;
    }
    _loading = _reloading = false;
    _notify();
    _fill();
  }

  Future<void> _more() async {
    if (_loading || !_hasMore || _error != null || _items.isEmpty) return;
    final gen = _generation;
    _loading = true;
    _notify();
    try {
      final r = await AniList.browse(_sent, page: _page + 1);
      if (!mounted || gen != _generation) return;
      var added = 0;
      for (final a in r.items) {
        if (_ids.add(a.id)) {
          _items.add(a);
          added++;
        }
      }
      _page++;
      _hasMore = r.hasMore && (added > 0 || (_sent.genrePlan.check && r.items.isNotEmpty));
    } catch (e) {
      if (!mounted || gen != _generation) return;
      _error = e;
    }
    _loading = false;
    _notify();
    _fill();
  }

  void _retry() {
    if (_items.isEmpty) {
      _load();
    } else {
      _error = null;
      _more();
    }
  }

  void _apply(AnimeQuery q, {bool debounce = false}) {
    _q = q;
    _notify();
    _debounce?.cancel();
    if (debounce) {
      _debounce = Timer(const Duration(milliseconds: 450), _load);
    } else {
      _load();
    }
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  void _toggleSearch() {
    if (_searching) {
      _closeSearch();
    } else {
      setState(() => _searching = true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
    }
  }

  /// Empties the search and loads again, leaving the box open.
  void _clearSearch() {
    _search.clear();
    _apply(_q.copyWith(search: ''));
  }

  void _closeSearch() {
    final had = _search.text.isNotEmpty;
    _search.clear();
    setState(() => _searching = false);
    if (had) _apply(_q.copyWith(search: ''));
  }

  Widget _showButton(BuildContext context, VoidCallback close, {double radius = 23}) => ValueListenableBuilder<int>(
        valueListenable: _changed,
        builder: (context, _, _) => tvLook
            ? TvButton(label: _loading && (_reloading || _items.isEmpty) ? 'Loading…' : 'Show ${_countLabel(_total)}', onTap: close, minWidth: double.infinity, tabular: true)
            : Pressable(
          onTap: close,
          builder: (context, hovered, pressed) => AnimatedScale(
            scale: pressed ? .97 : 1,
            duration: const Duration(milliseconds: 120),
            child: Container(
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: VyseColors.pill(hovered, rest: const Color(0xFFF1F1F5), lit: Colors.white), borderRadius: BorderRadius.circular(radius)),
              child: _loading && (_reloading || _items.isEmpty)
                  ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.onPill))
                  : Text('Show ${_countLabel(_total)}',
                      style: TextStyle(color: VyseColors.onPill, fontWeight: FontWeight.w700, fontSize: 14, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
        ),
      );

  void _openFilterDrawer() {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Filters',
      barrierColor: Colors.black.withValues(alpha: .45),
      transitionDuration: const Duration(milliseconds: 340),
      transitionBuilder: (_, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
      pageBuilder: (panel, _, _) => Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: VyseColors.surface,
          child: Container(
            width: 420,
            decoration: BoxDecoration(border: Border(left: BorderSide(color: VyseColors.stroke))),
            child: Column(children: [
              Padding(
                padding: EdgeInsets.fromLTRB(24, Layout.topChrome(context) + 8, 12, 4),
                child: ValueListenableBuilder<int>(
                  valueListenable: _changed,
                  builder: (context, _, _) => Row(children: [
                    Icon(Icons.tune_rounded, size: 20, color: VyseColors.accent),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Filters', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                    if (_q.activeFilters > 0) TextButton(onPressed: () => _apply(_q.cleared()), child: const Text('Clear all')),
                    IconButton(onPressed: () => Navigator.pop(panel), icon: Icon(Icons.close_rounded, color: VyseColors.textDim)),
                  ]),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _filterScroll,
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: ValueListenableBuilder<int>(
                    valueListenable: _changed,
                    builder: (context, _, _) => AnimeFilters(query: _q, onChanged: _apply),
                  ),
                ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 20), child: _showButton(context, () => Navigator.pop(panel))),
            ]),
          ),
        ),
      ),
    );
  }

  void _openFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // Inside the section the bar covers its Show button.
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: .6),
      builder: (sheet) => DraggableScrollableSheet(
        initialChildSize: .86,
        minChildSize: .5,
        maxChildSize: .95,
        builder: (context, sc) => Container(
          decoration: BoxDecoration(
            color: VyseColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(top: BorderSide(color: VyseColors.stroke)),
          ),
          child: Column(children: [
            Expanded(
              child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(18, 10, 18, 18), children: [
                Center(
                  child: Container(width: 38, height: 4, decoration: BoxDecoration(color: VyseColors.strokeHi, borderRadius: BorderRadius.circular(2))),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: _changed,
                  builder: (context, _, _) => AnimeFilters(query: _q, onChanged: _apply),
                ),
              ]),
            ),
            SafeArea(
              top: false,
              // (on a TV the button keeps clear of the screen's bottom edge, which an overscanning set may crop)
              child: Padding(padding: EdgeInsets.fromLTRB(18, 8, 18, tvLook ? 28 : 14), child: _showButton(context, () => Navigator.pop(sheet), radius: 12)),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final ff = Layout.of(context);
    final side = phone ? 16.0 : Layout.inset(context);
    final right = phone ? 16.0 : 40.0;
    final top = Layout.topChrome(context) + (phone ? 12 : 26);
    final maxExtent = switch (ff) {
      FormFactor.phone => 128.0,
      FormFactor.tablet => 160.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .11).clamp(160.0, 210.0),
    };

    return ColoredBox(
      color: VyseColors.bg,
      child: PageScrollbar(
        controller: _scroll,
        child: CustomScrollView(controller: _scroll, slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, top, right, 0),
            sliver: SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (Navigator.of(context).canPop()) ...[
                        // (a TV's Back is a TV button, which lines up with the title as it is)
                        tvLook
                            ? chrome.BackLink(onTap: () => Navigator.of(context).maybePop())
                            : Transform.translate(offset: const Offset(-8, 0), child: BackLink(onTap: () => Navigator.of(context).maybePop())),
                        const SizedBox(height: 10),
                      ],
                      Text(widget.title, style: TextStyle(fontSize: phone ? 28 : 32, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.05)),
                      const SizedBox(height: 6),
                      Text(
                        _total > 0 ? 'From AniList  ·  ${_countLabel(_total)}' : 'From AniList',
                        style: TextStyle(color: VyseColors.textDim, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ]),
                  ),
                  // (a TV has the search box in the row below instead)
                  if (!tvLook) _RoundButton(
                    icon: _searching ? Icons.close_rounded : Icons.search_rounded,
                    tooltip: _searching ? 'Close search' : 'Search anime',
                    active: _searching,
                    onTap: _toggleSearch,
                  ),
                ]),
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topLeft,
                  child: !_searching
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: _SearchField(
                            controller: _search,
                            focus: _searchFocus,
                            onChanged: (v) => _apply(_q.copyWith(search: v), debounce: true),
                            onClose: _closeSearch,
                          ),
                        ),
                ),
                const SizedBox(height: 18),
                // On a TV every browsing page has the same two rows: the search box and the page's buttons, then the
                // tabs at full width.
                if (tvLook) ...[
                  Row(children: [
                    SizedBox(
                      width: 240,
                      child: VyseSearchField(
                        controller: _search,
                        hint: 'Search anime',
                        height: 40,
                        busy: _reloading && _q.search.trim().isNotEmpty,
                        onSubmit: (v) => _apply(_q.copyWith(search: v)),
                      ),
                    ),
                    const Spacer(),
                    _FiltersButton(count: _q.activeFilters, onTap: ff == FormFactor.desktop ? _openFilterDrawer : _openFilterSheet),
                  ]),
                  const SizedBox(height: 12),
                  _SortBar(
                    sort: _q.sort,
                    searching: _q.search.trim().isNotEmpty,
                    onChanged: (s) => _apply(_q.copyWith(sort: s)),
                  ),
                ] else
                  Row(children: [
                    Expanded(
                      child: _SortBar(
                        sort: _q.sort,
                        searching: _q.search.trim().isNotEmpty,
                        onChanged: (s) => _apply(_q.copyWith(sort: s)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _FiltersButton(count: _q.activeFilters, onTap: ff == FormFactor.desktop ? _openFilterDrawer : _openFilterSheet),
                  ]),
                _ActiveFilters(query: _q, onChanged: _apply),
                const SizedBox(height: 16),
                // (on a TV its ticker stops while nothing reloads: an indeterminate bar at no opacity still repaints every
                // frame. Elsewhere it is as it was: its frames also let the cards' slide-in finish before the next arrow,
                // and the windows crawl's walk is paced by them)
                TickerMode(
                  enabled: _reloading || !tvLook,
                  child: AnimatedOpacity(
                    opacity: _reloading ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                      child: LinearProgressIndicator(minHeight: 2, color: VyseColors.accent, backgroundColor: VyseColors.stroke),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ]),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(side, 0, right, 0),
            sliver: ValueListenableBuilder<bool>(valueListenable: PosterNames.changes, builder: (context, _, _) => _grid(maxExtent)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 24, right, phone ? 110 + MediaQuery.paddingOf(context).bottom : 48),
              child: _footer(),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _grid(double maxExtent) {
    // Same height under every cover so the rows stay level.
    final named = PosterNames.on;
    final nameH = named ? CardName.heightOf(context) : 0.0;
    final delegate = PosterGridDelegate(
      maxCrossAxisExtent: maxExtent,
      extra: nameH,
      // (on a TV a focused card grows by a tenth and wears a ring: 16 keeps both clear of its neighbours)
      mainAxisSpacing: tvLook ? 16 : 14,
      crossAxisSpacing: tvLook ? 16 : 12,
    );
    if (_items.isEmpty && _loading) {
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
    if (_items.isEmpty) {
      return SliverToBoxAdapter(
        child: _error != null
            ? _Message(
                icon: Icons.wifi_off_rounded,
                title: "Couldn't reach AniList",
                body: 'Check your connection and try again.',
                action: 'Retry',
                onAction: _retry,
              )
            // (with only a search to blame, clearing the filters would change nothing: it offers to clear the search)
            : _q.activeFilters == 0 && _q.search.trim().isNotEmpty
                ? _Message(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing matches',
                    body: 'Try another name.',
                    action: 'Clear search',
                    onAction: _clearSearch,
                  )
                : _Message(
                    icon: Icons.travel_explore_rounded,
                    title: 'Nothing matches',
                    body: _q.search.trim().isNotEmpty ? 'Try another name, or fewer filters.' : 'Try removing a filter or widening a range.',
                    action: 'Clear filters',
                    onAction: () => _apply(_q.cleared()),
                  ),
      );
    }
    return SliverAnimatedOpacity(
      opacity: _reloading ? .35 : 1,
      duration: Lean.time(const Duration(milliseconds: 220)),
      sliver: SliverGrid(
        gridDelegate: delegate,
        delegate: SliverChildBuilderDelegate(
          (_, i) {
            final a = _items[i];
            return FadeSlideIn(
              key: ValueKey('$_generation/${a.id}'),
              delay: Duration(milliseconds: 22 * (i % 20)),
              offset: 12,
              child: AnimeCard(anime: a, heroTag: 'anime/${a.id}', named: named),
            );
          },
          childCount: _items.length,
        ),
      ),
    );
  }

  Widget _footer() {
    if (_items.isEmpty) return const SizedBox.shrink();
    if (_error != null) return Center(child: TextButton(onPressed: _retry, child: const Text("Couldn't load more · Retry")));
    if (_loading && !_reloading) {
      return Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.accent)));
    }
    if (!_hasMore) return Center(child: Text("That's everything", style: TextStyle(color: VyseColors.textFaint, fontSize: 12)));
    return const SizedBox(height: 22);
  }
}

/// AniList stops counting at 5,000.
String _countLabel(int n) => n >= 5000 ? '5,000+ titles' : '${fmtThousands(n)} title${n == 1 ? '' : 's'}';

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => Pressable(
        tooltip: tooltip,
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .92 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? VyseColors.accent.withValues(alpha: .22) : VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
              border: Border.all(color: active ? VyseColors.accent.withValues(alpha: .5) : VyseColors.stroke),
            ),
            child: Icon(icon, size: 21, color: active ? VyseColors.accent : VyseColors.text),
          ),
        ),
      );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.focus, required this.onChanged, required this.onClose});
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  /// On a TV, Back with something typed only leaves the field and keeps the search; the round button clears it.
  void _back() {
    if (!tvLook || controller.text.isEmpty) {
      onClose();
    } else if (!Dpad.stepOut(focus)) {
      focus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: backBindings(_back),
        child: TextField(
          controller: controller,
          focusNode: focus,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          decoration: InputDecoration(
            hintText: 'Search anime by name (English, romaji or Japanese)',
            hintStyle: TextStyle(color: VyseColors.textFaint),
            prefixIcon: Icon(Icons.search_rounded, color: VyseColors.textDim),
            suffixIcon: withVoiceSearch(
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, v, _) => v.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () {
                          controller.clear();
                          onChanged('');
                          focus.requestFocus();
                        },
                        icon: Icon(Icons.close_rounded, size: 18, color: VyseColors.textDim),
                      ),
              ),
              controller: controller,
              onHeard: onChanged,
              prompt: 'Search anime',
            ),
            filled: true,
            fillColor: VyseColors.ink.withValues(alpha: .06),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VyseColors.stroke)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VyseColors.stroke)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .6))),
          ),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.body, required this.action, required this.onAction});
  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: Center(
          child: Column(children: [
            Icon(icon, size: 40, color: VyseColors.textFaint),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
            const SizedBox(height: 14),
            TextButton(onPressed: onAction, child: Text(action)),
          ]),
        ),
      );
}
