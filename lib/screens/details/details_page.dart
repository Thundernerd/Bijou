import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../anime/anime_page.dart';
import '../../data/catalog/episode_source.dart';
import '../home/up_next.dart';
import '../player/player_page.dart';

import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/lean.dart';
import '../../core/tv_theme.dart';
import '../../data/anime/anilist.dart';
import '../../data/anime/anime_series.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/discover.dart';
import '../../data/catalog/franchise.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/random_episode.dart';
import '../../data/catalog/tmdb.dart';
import '../../dpad/dpad_reveal.dart' show DpadRevealBlock;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/focus_chrome.dart' show FocusRingTarget;
import '../../widgets/common.dart';
import 'details_providers.dart';
import 'episode_explorer.dart';
import '../../widgets/hero_carousel.dart' show backdropSize, screenDecodeWidth;
import '../../widgets/media_rows.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show NetImage, pageRight;
import '../../widgets/watched_marks.dart';
import '../../widgets/m3.dart';
import '../../widgets/dialogs/link_qr.dart' show showLinkQr;
import '../../widgets/dialogs/series_offer.dart' show offerSeries;
import '../../widgets/tv.dart';
import '../../data/trackers/tracker_hub.dart';

part 'anime_details_page.dart';
part 'details_header.dart';
part 'details_actions.dart';
part 'details_sections.dart';

class DetailsPage extends ConsumerStatefulWidget {
  const DetailsPage({super.key, required this.media, this.heroTag});
  final Media media;
  final String? heroTag;

  @override
  ConsumerState<DetailsPage> createState() => _DetailsPageState();
}

class _DetailsPageState extends ConsumerState<DetailsPage> {
  final _scroll = ScrollController();

  String? _section;

  /// On wide screens the gap above is sized so this block sits on the first screen's bottom edge.
  double? _blockH;

  /// Measures of the block so far: only the first (the page settling) slides the gap; later ones
  /// (details arriving while Play has focus) jump, so the header doesn't glide under the ring.
  int _measures = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _back() => Navigator.of(context).maybePop();

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final inset = Layout.inset(context);
    final right = pageRight(context);
    final details = ref.watch(detailsProvider(widget.media));
    // On a refetch the old value stays until the new one is in; an error shows only the error.
    final d = details.hasError ? null : details.value;
    final current = d?.media ?? widget.media;
    // Watched here, not in _sections, which runs in a LayoutBuilder after build.
    final franchise = d != null && AppSettings.franchise.value && d.parts.isEmpty && !d.media.isTv ? ref.watch(franchiseProvider(widget.media)).value : null;

    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) _back();
        },
        child: ColoredBox(
          color: VyseColors.bg,
          child: Stack(
            children: [
              Positioned.fill(
                child: _Backdrop(media: current, scroll: _scroll),
              ),
              PageScrollbar(
                controller: _scroll,
                child: LayoutBuilder(
                  builder: (context, _) {
                    final top = Layout.topChrome(context) + (phone ? 10 : 22);
                    final bottom = phone ? 100 + MediaQuery.paddingOf(context).bottom : 32.0;
                    final block = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // A block, so revealing Play brings the whole header (title, meta, overview) into view
                        // rather than centring Play and leaving the title above the screen.
                        DpadRevealBlock(
                          child: Padding(
                            padding: EdgeInsets.only(left: inset, right: right),
                            child: _Header(media: current, details: d, heroTag: widget.heroTag),
                          ),
                        ),
                        SizedBox(height: phone ? 28 : 34),
                        if (details.hasError)
                          _LoadError(onRetry: () => ref.invalidate(detailsProvider(widget.media)))
                        else if (d == null)
                          const _CastSkeleton()
                        else
                          ..._sections(context, d, franchise),
                      ],
                    );
                    final free = MediaQuery.sizeOf(context).height - top - bottom - 48 - (_blockH ?? 0);
                    return ListView(
                      controller: _scroll,
                      padding: EdgeInsets.only(top: top, bottom: bottom),
                      children: [
                        Padding(
                          padding: EdgeInsets.only(left: inset - 8),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _BackButton(onTap: _back),
                          ),
                        ),
                        if (phone) ...[
                          const SizedBox(height: 8),
                          block,
                        ] else ...[
                          AnimatedContainer(
                            duration: _measures > 1 ? Duration.zero : Lean.time(const Duration(milliseconds: 380)),
                            curve: Curves.easeOutCubic,
                            height: _blockH == null ? MediaQuery.sizeOf(context).height * .2 : free.clamp(24.0, double.infinity),
                          ),
                          _MeasureSize(
                            onChange: (size) {
                              if (mounted && size.height != _blockH) {
                                setState(() {
                                  _blockH = size.height;
                                  _measures++;
                                });
                              }
                            },
                            child: block,
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, MediaDetails d, Franchise? franchise) {
    final ff = Layout.of(context);
    final tv = tvLook;
    final gap = tv ? tvRowGap : 14.0;
    final posterW = tv ? 124.0 : switch (ff) {
      FormFactor.phone => 108.0,
      FormFactor.tablet => 128.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .1).clamp(136.0, 180.0),
    };
    final videoW = tv ? 260.0 : (ff == FormFactor.phone ? 240.0 : 300.0);

    final inset = Layout.inset(context);
    final right = pageRight(context);
    String count(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';

    final tabs = <(String, Widget)>[
      if (d.parts.isNotEmpty)
        (
          'Films',
          Shelf<Media>(
            title: count(d.parts.length, 'film'),
            load: () async => d.parts,
            maxItems: 60,
            itemWidth: posterW,
            itemHeight: posterW * 1.5 + (tvLook ? TvCard.textHeight(context) : (PosterNames.on ? CardName.height : 0)),
            spacing: 14,
            itemBuilder: (_, m, _) => PosterCard(media: m, heroTag: 'part/${d.media.key}/${m.key}', named: PosterNames.on),
          ),
        ),
      if (d.seasons.any((s) => s.episodes > 0))
        (
          'Episodes',
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 6, right, 34),
            child: EpisodeExplorer(key: ValueKey(d.seasons), source: ref.watch(episodesProvider(d.media)), seasons: [for (final s in d.seasons) if (s.episodes > 0) s], lastOut: d.lastOut),
          ),
        ),
      if (d.cast.isNotEmpty && !d.media.isAddon)
        (
          'Cast',
          Shelf<CastMember>(
            title: 'Starring',
            load: () async => d.cast,
            maxItems: 16,
            itemWidth: tv ? 124 : 116,
            itemHeight: tv ? 124 * 1.5 + TvCard.textHeight(context, subtitle: true) : 212,
            spacing: gap,
            itemBuilder: (_, c, _) => _CastTile(member: c, heroTag: 'cast/${d.media.key}/${c.id}'),
          ),
        ),
      if (d.videos.isNotEmpty)
        (
          'Trailers',
          Shelf<Video>(
            title: count(d.videos.length, 'video'),
            load: () async => d.videos,
            itemWidth: videoW,
            itemHeight: videoW * 9 / 16 + (tv ? TvCard.textHeight(context, subtitle: true) : 0),
            spacing: gap,
            itemBuilder: (_, v, _) => _VideoCard(video: v),
          ),
        ),
      if (franchise != null)
        (
          'Franchise',
          Shelf<Media>(
            title: '${franchise.name.isEmpty ? 'The whole series' : franchise.name} · ${count(franchise.films.length, 'film')}, in release order',
            load: () async => franchise.films,
            maxItems: 60,
            itemWidth: posterW,
            itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context, subtitle: true) : CardName.height),
            spacing: gap,
            itemBuilder: (_, m, i) => _FranchiseCard(
              media: m,
              number: i + 1,
              viewing: m.key == d.media.key,
              crossover: franchise.crossovers.contains(m.key),
              heroTag: 'franchise/${d.media.key}/${m.key}',
            ),
          ),
        ),
      if (d.recommendations.isNotEmpty)
        (
          'More like this',
          Shelf<Media>(
            title: 'Picked from what fans of this also watch',
            load: () async => d.recommendations,
            itemWidth: posterW,
            itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : (PosterNames.on ? CardName.height : 0)),
            spacing: gap,
            itemBuilder: (_, m, _) => PosterCard(media: m, heroTag: 'more/${d.media.key}/${m.key}', named: PosterNames.on),
          ),
        ),
      (
        'Details',
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 4, right, 30),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _FactsPanel(media: d.media, details: d),
          ),
        ),
      ),
    ];
    final sel = tabs.indexWhere((t) => t.$1 == _section).clamp(0, tabs.length - 1);

    return [
      Padding(
        padding: EdgeInsets.fromLTRB(inset, 0, right, 0),
        child: Container(
          decoration: tv ? null : BoxDecoration(border: Border(bottom: BorderSide(color: VyseColors.ink.withValues(alpha: .08)))),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            // Each tab keyed by name, so one arriving later (Franchise) takes no other's place or focus.
            child: DpadRail(child: Row(children: [
              for (final (i, t) in tabs.indexed)
                _SectionTab(key: ValueKey(t.$1), label: t.$1, selected: i == sel, onTap: () => setState(() => _section = t.$1)),
            ])),
          ),
        ),
      ),
      SizedBox(height: tv ? 12 : 22),
      if (Lean.on)
        KeyedSubtree(key: ValueKey(tabs[sel].$1), child: tabs[sel].$2)
      else
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
          child: KeyedSubtree(key: ValueKey(tabs[sel].$1), child: tabs[sel].$2),
        ),
    ];
  }
}

class _SectionTab extends StatelessWidget {
  const _SectionTab({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  // On TV, tabs are picked as focus reaches them; the sections are already loaded, so it costs little.
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? Padding(padding: const EdgeInsets.only(right: 8), child: tvTab(context, label: label, selected: selected, onSelect: onTap))
      : M3Tab(label: label, selected: selected, onTap: onTap);

  Widget _vyse(BuildContext context) => Pressable(
    onTap: onTap,
    railEntry: selected,
    // The ring round the word evenly, not round the gap to the next tab or the line under it.
    focusInset: const EdgeInsets.fromLTRB(-10, -6, 18, 8),
    builder: (context, hovered, _) => Padding(
      padding: const EdgeInsets.only(right: 28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected || hovered ? VyseColors.text : VyseColors.textDim,
            ),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          height: 2,
          width: selected ? 28 : 0,
          decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(1)),
        ),
      ]),
    ),
  );
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  const _MeasureSize({required this.onChange, required super.child});
  final ValueChanged<Size> onChange;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureSize(onChange);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureSize renderObject) => renderObject.onChange = onChange;
}

class _RenderMeasureSize extends RenderProxyBox {
  _RenderMeasureSize(this.onChange);
  ValueChanged<Size> onChange;
  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size == _last) return;
    _last = size;
    final s = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onChange(s));
  }
}
