import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/lean.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/tv_theme.dart';
import '../data/catalog/discover.dart';
import '../data/catalog/tmdb.dart';
import '../dpad/dpad_reveal.dart';
import 'common.dart';
import 'media_rows.dart';

class PlatformTile extends StatelessWidget {
  const PlatformTile({super.key, required this.provider});
  final WatchProvider provider;

  @override
  Widget build(BuildContext context) => OutlineCard(
    label: provider.name,
    radius: 10,
    onTap: () => openDiscover(
      context,
      title: provider.name,
      subtitle: 'Streaming now in the US',
      query: DiscoverQuery(providers: {provider.id}),
    ),
    builder: (hovered) => ColoredBox(
      color: hovered ? VyseColors.surfaceHi : VyseColors.bg,
      child: LayoutBuilder(
        builder: (context, c) {
          final logo = (c.maxHeight * .48).clamp(36.0, 58.0);
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: hovered ? 1.08 : 1,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: provider.logo == null
                    ? SizedBox.square(
                        dimension: logo,
                        child: Icon(Icons.live_tv_rounded, color: VyseColors.textFaint),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(logo * .24),
                        child: CachedNetworkImage(imageUrl: provider.logo!, width: logo, height: logo, fit: BoxFit.cover, memCacheWidth: decodeWidth(context, logo)),
                      ),
              ),
              const SizedBox(height: 9),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class GenreGrid extends StatelessWidget {
  const GenreGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final genres = homeGenres.take(FanGrid.columns(context) * 2).toList();
    return FanGrid(
      title: 'Explore genres',
      tiles: [
        for (final g in genres)
          FanTile(
            label: g.name,
            load: () => HomeFeed.instance.genre(g.id),
            onTap: () => openDiscover(
              context,
              title: g.name,
              query: DiscoverQuery(genres: {DiscoverGenre.byName(g.name)?.name ?? g.name}),
            ),
          ),
      ],
    );
  }
}

class FanGrid extends StatelessWidget {
  const FanGrid({super.key, required this.title, required this.tiles});
  final String title;
  final List<Widget> tiles;

  static int columns(BuildContext context) => switch (Layout.of(context)) {
    FormFactor.phone => 2,
    FormFactor.tablet => 3,
    FormFactor.desktop => 4,
  };

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final inset = Layout.inset(context);
    final cols = columns(context);
    final gap = tvLook ? tvRowGap : 12.0;

    return DpadRevealBlock(
      child: Padding(
      padding: EdgeInsets.only(bottom: ff == FormFactor.phone ? 22 : 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShelfHeader(title: title),
          Padding(
            padding: EdgeInsets.fromLTRB(inset, tvLook ? 12 : 4, ff == FormFactor.phone ? 16 : 40, 0),
            child: LayoutBuilder(
              builder: (context, c) {
                final w = (c.maxWidth - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (var i = 0; i < tiles.length; i++)
                      SizedBox(
                        width: w,
                        height: (w * .52).clamp(110.0, 170.0),
                        child: FadeSlideIn(
                          delay: Duration(milliseconds: 40 * math.min(i, 12)),
                          offset: 10,
                          child: tiles[i],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class FanTile extends StatefulWidget {
  const FanTile({super.key, required this.label, required this.load, required this.onTap});
  final String label;

  final Future<List<Media>> Function() load;
  final VoidCallback onTap;

  @override
  State<FanTile> createState() => _FanTileState();
}

class _FanTileState extends State<FanTile> {
  late final _posters = widget.load();

  @override
  Widget build(BuildContext context) => OutlineCard(
    label: widget.label,
    radius: 10,
    onTap: widget.onTap,
    builder: (hovered) => ColoredBox(
      color: VyseColors.bg,
      child: LayoutBuilder(
        builder: (context, c) {
          final ph = c.maxHeight * .62;
          final pw = ph / 1.5;
          return Stack(
            children: [
              Positioned.fill(
                child: FutureBuilder<List<Media>>(
                  future: _posters,
                  builder: (context, snap) {
                    final posters = (snap.data ?? const <Media>[]).where((m) => m.posterPath != null).take(3).toList();
                    return Align(
                      alignment: const Alignment(0, -.45),
                      child: SizedBox(
                        width: pw,
                        height: ph,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = posters.length - 1; i >= 0; i--)
                              AnimatedSlide(
                                duration: const Duration(milliseconds: 340),
                                curve: Curves.easeOutBack,
                                offset: Offset((i - 1) * (hovered ? .62 : .42), 0),
                                child: AnimatedRotation(
                                  duration: const Duration(milliseconds: 340),
                                  curve: Curves.easeOutBack,
                                  turns: (i - 1) * (hovered ? .03 : .018),
                                  child: Container(
                                    width: pw,
                                    height: ph,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(5),
                                      // (none where the interface is lean: a blur per poster)
                                      boxShadow: Lean.on
                                          ? null
                                          : [
                                              BoxShadow(color: Colors.black.withValues(alpha: .6), blurRadius: 10, offset: const Offset(0, 4)),
                                            ],
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: CachedNetworkImage(imageUrl: posters[i].poster('w185')!, fit: BoxFit.cover, memCacheWidth: decodeWidth(context, pw)),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 10,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: hovered ? VyseColors.text : VyseColors.textDim),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// TMDB studio/network logos are drawn for light backgrounds, so they sit on a soft light tile.
class StudioLogo extends StatelessWidget {
  const StudioLogo({super.key, required this.url, this.height = 56});
  final String url;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: EdgeInsets.symmetric(horizontal: height * .32, vertical: height * .2),
    decoration: BoxDecoration(
      color: const Color(0xFFEDEEF3),
      borderRadius: BorderRadius.circular(height * .22),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .35), blurRadius: 18, offset: const Offset(0, 8))],
    ),
    child: CachedNetworkImage(imageUrl: url, fit: BoxFit.contain, memCacheHeight: decodeWidth(context, height * .6), fadeInDuration: const Duration(milliseconds: 250)),
  );
}

class StudioTile extends StatelessWidget {
  const StudioTile({super.key, required this.studio});
  final Studio studio;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: OutlineCard(
          label: studio.name,
          radius: 12,
          onTap: () => openStudio(context, studio),
          builder: (hovered) => AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            color: studio.logo == null
                ? (hovered ? VyseColors.surfaceHi : VyseColors.bg)
                : (hovered ? Colors.white : const Color(0xFFE6E8EF)),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            alignment: Alignment.center,
            child: studio.logo == null
                ? Text(
                    studio.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: VyseColors.textDim),
                  )
                : AnimatedScale(
                    scale: hovered ? 1.06 : 1,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    child: LayoutBuilder(
                      builder: (context, c) => CachedNetworkImage(imageUrl: studio.logo!, fit: BoxFit.contain, memCacheWidth: decodeWidth(context, c.maxWidth)),
                    ),
                  ),
          ),
        ),
      ),
      const SizedBox(height: 7),
      Text(
        studio.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      Text([studio.kind, ?studio.country].join(' · '), maxLines: 1, style: TextStyle(fontSize: 11, color: VyseColors.textFaint)),
    ],
  );
}
