import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/baked_gradient.dart';
import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../core/lean.dart';
import '../../data/catalog/discover.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/catalog/tmdb_reach.dart';
import '../../data/sources/addons.dart';
import '../../dpad/dpad_seek.dart' show DpadSlider;
import '../../dpad/dpad_traversal.dart' show Dpad, DpadRail, DpadStart;
import '../../widgets/back_link.dart';
import '../../widgets/common.dart';
import '../../widgets/dialogs/tmdb_help.dart' show installTmdbHelp;
import '../../widgets/media_rows.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show NetImage, GenreChip, GenreLegend, VyseSearchField;
import '../../widgets/section_chrome.dart' as chrome show BackLink;
import '../../widgets/tv.dart' show TvButton, TvTabRow;
import '../home/addon_home.dart' show NoMetadata, afterBuild;
import 'discover_catalog_group.dart';

export 'discover_catalog_group.dart';

part 'discover_results.dart';
part 'discover_bars.dart';
part 'discover_filters.dart';

class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    this.title = 'Discover',
    this.subtitle = 'Movies and TV shows',
    this.initial = const DiscoverQuery(),
    this.logo,
    this.catalog,
    this.genre,
  });

  final String title;
  final String subtitle;
  final DiscoverQuery initial;

  final String? logo;

  final CatalogRef? catalog;
  final String? genre;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  /// Read again when your addons change in Settings (a section's page stays alive while you're away).
  late List<CatalogRef> _catalogs = _fitting();
  late List<DiscoverCatalogGroup> _groups = DiscoverCatalogGroup.group(_catalogs);

  List<CatalogRef> _fitting() {
    final q = widget.initial;
    final tmdbOnly = widget.catalog == null && (widget.logo != null || q.providers.isNotEmpty || q.companies.isNotEmpty || q.networks.isNotEmpty || q.hasGenres);
    if (tmdbOnly && Addons.tmdbOn) return const <CatalogRef>[];
    bool fits(AddonCatalog c) => switch (q.type) {
      MediaType.movie => c.type == 'movie',
      MediaType.tv => c.type != 'movie',
      MediaType.all => true,
    };
    final all = [for (final r in MetaAddons.catalogs) if (r.catalog.browsable && (widget.catalog != null || fits(r.catalog))) r];
    return [if (widget.catalog != null && !all.contains(widget.catalog)) widget.catalog!, ...all];
  }

  late final CatalogRef? _first = widget.catalog ?? (Addons.tmdbOn ? null : _groups.firstOrNull?.defaultCatalog);

  bool get _empty => !Addons.tmdbOn && (_made?.catalog ?? _first) == null && _catalogs.isEmpty;

  DiscoverCatalogGroup? _groupFor(CatalogRef? cat) {
    if (cat == null) return null;
    for (final g in _groups) {
      if (g.contains(cat)) return g;
    }
    return null;
  }

  void _onAddons() {
    if (!mounted) return;
    if (afterBuild(_onAddons)) return;
    setState(() {
      _catalogs = _fitting();
      _groups = DiscoverCatalogGroup.group(_catalogs);
      final made = _made;
      if (made == null) return;
      final cat = made.catalog;
      if (cat != null && !_catalogs.contains(cat)) {
        _browse(Addons.tmdbOn ? null : _groups.firstOrNull?.defaultCatalog);
      } else if (cat == null && !Addons.tmdbOn && _groups.isNotEmpty) {
        _browse(_groups.first.defaultCatalog);
      }
    });
  }

  DiscoverController? _made;
  DiscoverController get _c => _made ??= DiscoverController(
    widget.initial,
    _first,
    widget.genre ?? (_first?.catalog.genreRequired == true ? _first!.catalog.genres.firstOrNull : null),
  );
  final _scroll = ScrollController();
  final _filterScroll = ScrollController();
  final _search = TextEditingController();

  void _browse(CatalogRef? r) {
    _c.browse(r, genre: r != null && r.catalog.genreRequired ? r.catalog.genres.firstOrNull : null);
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  void _pickGroup(DiscoverCatalogGroup? g) {
    if (g == null) {
      _browse(null);
      return;
    }
    if (g.contains(_c.catalog)) return;
    _browse(g.defaultCatalog);
  }

  void _pickFeed(CatalogRef next) {
    final currentGenre = _c.genre;
    final preserved = currentGenre != null && next.catalog.genres.contains(currentGenre) ? currentGenre : null;
    final genre = preserved ?? (next.catalog.genreRequired ? next.catalog.genres.firstOrNull : null);
    _c.browse(next, genre: genre);
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  void _pickGenre(String? g) {
    final r = _c.catalog;
    if (r == null) return;
    _c.browse(r, genre: g);
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  /// A page that failed asks again; one still on its way asks again if it fails.
  void _onReach() {
    final c = _made;
    if (!mounted || c == null || c.catalog != null) return;
    if (c.loading) {
      if (!_waiting) c.addListener(_afterLoad);
      _waiting = true;
    } else if (c.error != null) {
      c.retry();
    }
  }

  bool _waiting = false;
  void _afterLoad() {
    final c = _made;
    if (c == null || c.loading) return;
    c.removeListener(_afterLoad);
    _waiting = false;
    if (mounted && c.error != null) c.retry();
  }

  @override
  void initState() {
    super.initState();
    installTmdbHelp();
    TmdbReach.retry.addListener(_onReach);
    Addons.list.addListener(_onAddons);
    _search.addListener(() => _c.setSearch(_search.text, debounce: true));
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 1000) _c.loadMore();
    });
  }

  @override
  void dispose() {
    TmdbReach.retry.removeListener(_onReach);
    Addons.list.removeListener(_onAddons);
    _made?.dispose();
    _search.dispose();
    _scroll.dispose();
    _filterScroll.dispose();
    super.dispose();
  }

  // Short pages may leave the viewport short of the scroll threshold; auto-load up to a cap.
  int _fillFor = -1, _fills = 0;
  void _fill() {
    final c = _c, q = c.query;
    if (c.loading || !c.hasMore || c.error != null) return;
    final tmdbAuto = c.catalog == null && q.sides.any((tv) => q.genreAsks(tv: tv).check);
    final catAuto = c.catalog != null && _scroll.hasClients && _scroll.position.extentAfter < 1000;
    if (!tmdbAuto && !catAuto) return;
    if (_fillFor != c.generation) {
      _fillFor = c.generation;
      _fills = 0;
    }
    if (_fills >= (c.catalog != null ? 2 : 4)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || c.loading || !_scroll.hasClients || _scroll.position.extentAfter >= 1000) return;
      _fills++;
      c.loadMore();
    });
  }

  void _apply(DiscoverQuery q, {bool debounce = false}) {
    _c.update(q, debounce: debounce);
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    }
  }

  String get _applyButtonLabel {
    if (_c.catalog != null && _c.total == 0) {
      if (_c.items.isEmpty) return 'Show titles';
      return 'Show ${_c.items.length}${_c.hasMore ? '+' : ''} titles';
    }
    return 'Show ${fmtThousands(_c.total)} titles';
  }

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
            width: 400,
            decoration: BoxDecoration(border: Border(left: BorderSide(color: VyseColors.stroke))),
            child: ListenableBuilder(
              listenable: _c,
              builder: (context, _) {
                final cat = _c.catalog;
                final feeds = _groupFor(cat)?.feeds ?? (cat == null ? const [] : [(ref: cat, label: cat.catalog.name)]);
                final canReset = cat == null ? _c.query.activeFilters > 0 : (_c.genre != null && !cat.catalog.genreRequired);
                return Column(children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(24, Layout.topChrome(context) + 8, 12, 4),
                    child: Row(children: [
                      Icon(Icons.tune_rounded, size: 20, color: VyseColors.accent),
                      const SizedBox(width: 10),
                      const Expanded(child: Text('Filters', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                      if (canReset)
                        TextButton(
                          onPressed: () => cat == null ? _apply(_c.query.cleared()) : _pickGenre(null),
                          child: const Text('Clear all'),
                        ),
                      IconButton(
                        onPressed: () => Navigator.pop(panel),
                        icon: Icon(Icons.close_rounded, color: VyseColors.textDim),
                      ),
                    ]),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _filterScroll,
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: cat == null
                          ? _FilterPanel(query: _c.query, onChanged: _apply)
                          : _ExtensionFilterPanel(
                              feeds: feeds,
                              selected: cat,
                              genre: _c.genre,
                              onPickFeed: _pickFeed,
                              onPickGenre: _pickGenre,
                            ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                    child: Pressable(
                      onTap: () => Navigator.pop(panel),
                      builder: (context, hovered, pressed) => AnimatedScale(
                        scale: pressed ? .97 : 1,
                        duration: const Duration(milliseconds: 120),
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: VyseColors.pill(hovered, rest: const Color(0xFFF1F1F5), lit: Colors.white),
                            borderRadius: BorderRadius.circular(23),
                          ),
                          child: _c.initialLoading || _c.reloading
                              ? SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.onPill))
                              : Text(_applyButtonLabel,
                                  style: TextStyle(color: VyseColors.onPill, fontWeight: FontWeight.w700, fontSize: 14, fontFeatures: _figures)),
                        ),
                      ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  void _openFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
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
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) {
              final cat = _c.catalog;
              final feeds = _groupFor(cat)?.feeds ?? (cat == null ? const [] : [(ref: cat, label: cat.catalog.name)]);
              return Column(children: [
                Expanded(
                  child: ListView(controller: sc, padding: const EdgeInsets.fromLTRB(18, 10, 18, 18), children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(color: VyseColors.strokeHi, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    cat == null
                        ? _FilterPanel(query: _c.query, onChanged: _apply)
                        : _ExtensionFilterPanel(
                            feeds: feeds,
                            selected: cat,
                            genre: _c.genre,
                            onPickFeed: _pickFeed,
                            onPickGenre: _pickGenre,
                          ),
                  ]),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    // (on a TV the button keeps clear of the screen's bottom edge, which an overscanning set may crop)
                    padding: EdgeInsets.fromLTRB(18, 8, 18, tvLook ? 28 : 14),
                    child: tvLook
                        ? TvButton(
                            label: _c.initialLoading || _c.reloading ? 'Loading…' : _applyButtonLabel,
                            onTap: () => Navigator.pop(sheet),
                            minWidth: double.infinity,
                            tabular: true,
                          )
                        : Pressable(
                      onTap: () => Navigator.pop(sheet),
                      builder: (context, hovered, pressed) => AnimatedScale(
                        scale: pressed ? .97 : 1,
                        duration: const Duration(milliseconds: 120),
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                          child: _c.initialLoading || _c.reloading
                              ? const SizedBox.square(
                                  dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                              : Text(_applyButtonLabel,
                                  style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 14, fontFeatures: _figures)),
                        ),
                      ),
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = Layout.of(context) == FormFactor.desktop;
    final top = Layout.topChrome(context) + (Layout.isPhone(context) ? 12 : 26);

    if (_empty) {
      final phone = Layout.isPhone(context);
      return ColoredBox(
        color: VyseColors.bg,
        child: ListView(
          padding: EdgeInsets.fromLTRB(phone ? 16.0 : Layout.inset(context), top, phone ? 16.0 : 40.0, 40),
          children: [
            _Header(title: widget.title, subtitle: 'From your addons', total: 0, logo: null),
            NoMetadata(
              compact: true,
              message: 'TMDB is off and none of your metadata addons has a catalog for this page. Turn one on in Settings > Sources > Addons.',
            ),
          ],
        ),
      );
    }

    return ColoredBox(
      color: VyseColors.bg,
      child: Stack(children: [
        const Positioned(top: -220, right: -160, child: _Haze()),
        ListenableBuilder(
          listenable: _c,
          builder: (context, _) {
            _fill();
            final cat = _c.catalog;
            final group = _groupFor(cat);
            final feeds = group?.feeds ?? (cat == null ? const <({CatalogRef ref, String label})>[] : [(ref: cat, label: cat.catalog.name)]);
            final choices = (Addons.tmdbOn && widget.catalog == null ? 1 : 0) + _groups.length;
            final hasFilters = cat == null || cat.catalog.genres.isNotEmpty || feeds.length > 1;
            return _Results(
              controller: _c,
              scroll: _scroll,
              top: top,
              header: _Header(
                title: widget.title,
                subtitle: cat == null ? widget.subtitle : 'From ${group?.label ?? cat.addon.name}',
                total: _c.total,
                logo: widget.logo,
              ),
              searchController: _search,
              searchHint: cat != null ? 'Search ${group?.label ?? cat.addon.name}' : 'Search ${widget.title}',
              onSearchSubmit: (v) => _c.setSearch(v, debounce: false),
              onClearSearch: () {
                _search.clear();
                _c.setSearch('', debounce: false);
              },
              onApply: _apply,
              onOpenFilters: hasFilters ? (desktop ? _openFilterDrawer : _openFilterSheet) : null,
              sources: choices < 2
                  ? null
                  : _CatalogBar(
                      groups: _groups,
                      tmdb: Addons.tmdbOn && widget.catalog == null,
                      selectedGroup: group,
                      onPickGroup: _pickGroup,
                    ),
              extensionFeeds: cat == null ? null : feeds,
              selectedGenre: _c.genre,
              onPickFeed: _pickFeed,
              onPickGenre: _pickGenre,
            );
          },
        ),
      ]),
    );
  }
}

/// Digits of one width, so a count that changes doesn't make its line jump.
const _figures = [FontFeature.tabularFigures()];

class _Haze extends StatelessWidget {
  const _Haze();

  // Not on the weakest TV boxes (see PageGlow).
  @override
  Widget build(BuildContext context) {
    final haze = VyseColors.haze(.12);
    if (Lean.weak || haze == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: SizedBox(
        width: 640,
        height: 640,
        child: GradientBox(shape: BoxShape.circle, gradient: haze),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.subtitle, required this.total, this.logo});
  final String title;
  final String subtitle;
  final int total;
  final String? logo;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final phone = Layout.isPhone(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (canPop) ...[
        // (a TV's Back is a TV button, which lines up with the title as it is)
        tvLook
            ? chrome.BackLink(onTap: () => Navigator.of(context).maybePop())
            : Transform.translate(offset: const Offset(-8, 0), child: BackLink(onTap: () => Navigator.of(context).maybePop())),
        const SizedBox(height: 10),
      ],
      if (logo != null) ...[
        FadeSlideIn(offset: 10, child: StudioLogo(url: logo!, height: phone ? 46 : 56)),
        const SizedBox(height: 14),
      ],
      FadeSlideIn(
        offset: 10,
        child: Text(title,
            style: TextStyle(fontSize: phone ? 28 : 32, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.05)),
      ),
      const SizedBox(height: 6),
      FadeSlideIn(
        delay: const Duration(milliseconds: 60),
        offset: 8,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Text(subtitle,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
          ),
          if (total > 0) ...[
            Text('  ·  ', style: TextStyle(color: VyseColors.textFaint, fontSize: 13)),
            TweenAnimationBuilder<double>(
              tween: Tween(end: total.toDouble()),
              duration: Lean.time(const Duration(milliseconds: 700)),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => Text('${fmtThousands(v.round())} titles',
                  style: TextStyle(color: VyseColors.textFaint, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()])),
            ),
          ],
        ]),
      ),
    ]);
  }
}
