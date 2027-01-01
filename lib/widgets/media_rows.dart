import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;

import '../core/baked_gradient.dart';
import '../core/nav.dart';
import '../core/platform/platform_detector.dart' show PlatformDetector;
import '../core/theme.dart';
import '../core/tv_theme.dart';
import '../data/app_settings.dart';
import '../data/catalog/tmdb.dart';
import 'common.dart';
import 'section_chrome.dart' show NetImage;
import 'tv.dart';
import 'watched_marks.dart' show WatchedCardBadge;

export 'media_tiles.dart';
export 'shelf.dart';

const cardRadius = 7.0;

class OutlineCard extends StatelessWidget {
  const OutlineCard({super.key, required this.label, required this.builder, this.radius = cardRadius, this.onTap, this.onLongPress, this.below});
  final String label;
  final double radius;
  final Widget Function(bool hovered) builder;
  final VoidCallback? onTap;

  final VoidCallback? onLongPress;

  final Widget? below;

  @override
  Widget build(BuildContext context) => tvLook
      ? Semantics(
          label: label,
          child: Pressable(
            onTap: onTap ?? () => comingSoon(context, label),
            onLongPress: onLongPress,
            focusScale: TvTheme.maybeOf(context)?.cardScale ?? 1.1,
            focusGlow: false,
            focusInset: below == null ? EdgeInsets.zero : EdgeInsets.only(bottom: CardName.heightOf(context)),
            builder: (context, lit, _) {
              final card = AnimatedContainer(
                duration: TvTheme.colourChange,
                foregroundDecoration: BoxDecoration(
                  borderRadius: TvCard.radius,
                  border: Border.all(color: lit ? Colors.white : Colors.transparent, width: 2),
                ),
                child: ClipRRect(
                  borderRadius: TvCard.radius,
                  child: ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHigh, child: builder(lit)),
                ),
              );
              return below == null ? card : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: card), below!]);
            },
          ),
        )
      : Pressable(
    onTap: onTap ?? () => comingSoon(context, label),
    onLongPress: onLongPress,
    focusScale: 1.03,
    focusInset: below == null ? EdgeInsets.zero : EdgeInsets.only(bottom: CardName.heightOf(context)),
    builder: (context, hovered, pressed) {
      final card = AnimatedScale(
        scale: pressed ? .98 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .05), width: hovered ? 2 : 1),
          ),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), color: VyseColors.surface),
          clipBehavior: Clip.antiAlias,
          child: builder(hovered),
        ),
      );
      return below == null ? card : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: card), below!]);
    },
  );
}

/// Decode width for a picture shown [shown] logical pixels wide. Addons serve any size: decoded as
/// they came, five addons' rows held 311 MB of pictures on a TV.
int? decodeWidth(BuildContext context, double shown) => NetImage.decodeWidthFor(context, shown);

Widget _art(String? url, {Alignment alignment = Alignment.center, String? title}) {
  // On a TV a title with no picture is written on the card: the one line under it, cut short,
  // was all that told one addon file from the next.
  if (tvLook && title != null) {
    final named = _NamedPlaceholder(title: title, color: VyseColors.surface);
    return url == null ? named : _image(url, alignment: alignment, fallback: named);
  }
  return _image(url, alignment: alignment);
}

class _NamedPlaceholder extends StatelessWidget {
  const _NamedPlaceholder({required this.title, required this.color});
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: color,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Center(
            child: Text(
              // (a file name has no spaces: let it break after its dots and underscores)
              title.replaceAllMapped(RegExp(r'[._]'), (m) => '${m[0]}\u200B'),
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.25, fontWeight: FontWeight.w600, color: VyseColors.textDim),
            ),
          ),
        ),
      );
}

Widget _image(String? url, {Alignment alignment = Alignment.center, double dim = 0, Widget? fallback}) {
  // (what a see-through black box over the picture comes to, painted with the picture itself)
  final veil = dim > 0 ? Colors.black.withValues(alpha: dim) : null;
  Color under(Color c) => veil == null ? c : Color.alphaBlend(veil, c);
  final surface = under(VyseColors.surface);
  return url == null
      ? ColoredBox(
          color: surface,
          child: Center(child: Icon(Icons.image_not_supported_outlined, color: under(VyseColors.textFaint), size: 20)),
        )
      : LayoutBuilder(builder: (context, c) {
          final width = NetImage.note(url, decodeWidth(context, coverWidth(c)));
          return CachedNetworkImage(
            imageUrl: url,
            httpHeaders: NetImage.effectiveHeaders(url),
            fit: BoxFit.cover,
            alignment: alignment,
            memCacheWidth: width,
            color: veil,
            colorBlendMode: BlendMode.srcATop,
            fadeInDuration: const Duration(milliseconds: 300),
            placeholder: (_, _) {
              final copy = NetImage.decodedCopy(url, except: width);
              return copy == null
                  ? ColoredBox(color: surface)
                  : Image(image: copy, fit: BoxFit.cover, alignment: alignment, color: veil, colorBlendMode: BlendMode.srcATop);
            },
            errorWidget: (_, _, _) => fallback ?? ColoredBox(color: surface),
          );
        });
}

double coverWidth(BoxConstraints c, [double aspect = 0]) =>
    math.max(c.maxWidth, c.maxHeight.isFinite ? c.maxHeight * aspect : 0);

Widget _cardImage(String? url, bool hovered, {Alignment alignment = Alignment.center}) =>
    _dimInPicture ? _dimmedImage(url, hovered, alignment: alignment) : _image(url, alignment: alignment);

/// On a TV the dim is a colour filter in the picture's own draw, not one more blended box per card.
bool get _dimInPicture => PlatformDetector.isTV();

Widget _dimmedImage(String? url, bool hovered, {Alignment alignment = Alignment.center}) => TweenAnimationBuilder<double>(
  tween: Tween(end: hovered ? 0 : .08),
  duration: const Duration(milliseconds: 180),
  builder: (context, dim, _) => _image(url, alignment: alignment, dim: dim),
);

Widget _dimmer(bool hovered) => _dimInPicture
    ? const SizedBox.shrink()
    : IgnorePointer(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          color: Colors.black.withValues(alpha: hovered ? 0 : .08),
        ),
      );

class PosterCard extends StatelessWidget {
  const PosterCard({super.key, required this.media, required this.heroTag, this.named = false, this.rank, this.badge, this.detail});
  final Media media;

  final String heroTag;

  final bool named;

  final int? rank;

  final Widget? badge;

  final String? detail;

  @override
  Widget build(BuildContext context) => tvLook
      ? TvCard(
          title: media.title,
          subtitle: detail,
          onTap: () => openDetails(context, media, heroTag: heroTag),
          image: Stack(fit: StackFit.expand, children: [
            Hero(tag: heroTag, child: _art(media.poster(), title: media.title)),
            if (rank != null) Positioned(top: 8, left: 8, child: RankTag(rank: rank!)),
            Positioned(top: 7, right: 7, child: badge ?? WatchedCardBadge(media: media)),
          ]),
        )
      : OutlineCard(
    label: media.title,
    onTap: () => openDetails(context, media, heroTag: heroTag),
    below: named ? CardName(title: media.title, detail: detail ?? media.year ?? media.kind) : null,
    builder: (hovered) => Stack(
      fit: StackFit.expand,
      children: [
        Hero(tag: heroTag, child: _cardImage(media.poster(), hovered)),
        _dimmer(hovered),
        if (rank != null) Positioned(top: 8, left: 8, child: RankTag(rank: rank!)),
        Positioned(top: 7, right: 7, child: badge ?? WatchedCardBadge(media: media)),
      ],
    ),
  );
}

class CardName extends StatelessWidget {
  const CardName({super.key, required this.title, this.detail});
  final String title;
  final String? detail;

  static const height = 38.0;

  static double heightOf(BuildContext context) => tvLook ? TvCard.textHeight(context, subtitle: true) : height;

  @override
  Widget build(BuildContext context) {
    final more = detail != null && detail!.isNotEmpty;
    if (tvLook) {
      final text = Theme.of(context).textTheme;
      return SizedBox(
        height: heightOf(context),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // (each line held to the height TvCard.textHeight counts: see TvCard.strut)
              Text(title,
                  maxLines: 1, overflow: TextOverflow.ellipsis, strutStyle: TvCard.strut(text.titleSmall), style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              if (more)
                Text(detail!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    strutStyle: TvCard.strut(text.bodySmall),
                    style: text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(2, 7, 2, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w600)),
            if (more) Text(detail!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, height: 1.2, color: VyseColors.textFaint)),
          ],
        ),
      ),
    );
  }
}

abstract final class PosterNames {
  static bool get on => tvLook || AppSettings.homeNames.value;

  static ValueListenable<bool> get changes => AppSettings.homeNames;
}

class PosterGridDelegate extends SliverGridDelegate {
  const PosterGridDelegate({
    required this.maxCrossAxisExtent,
    this.aspectRatio = 2 / 3,
    this.extra = 0,
    this.mainAxisSpacing = 0,
    this.crossAxisSpacing = 0,
  });

  final double maxCrossAxisExtent;
  final double aspectRatio;
  final double extra;
  final double mainAxisSpacing;
  final double crossAxisSpacing;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final across = math.max(1, (constraints.crossAxisExtent / (maxCrossAxisExtent + crossAxisSpacing)).ceil());
    final width = math.max(0.0, constraints.crossAxisExtent - crossAxisSpacing * (across - 1)) / across;
    final height = width / aspectRatio + extra;
    return SliverGridRegularTileLayout(
      crossAxisCount: across,
      mainAxisStride: height + mainAxisSpacing,
      crossAxisStride: width + crossAxisSpacing,
      childMainAxisExtent: height,
      childCrossAxisExtent: width,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(PosterGridDelegate oldDelegate) =>
      oldDelegate.maxCrossAxisExtent != maxCrossAxisExtent ||
      oldDelegate.aspectRatio != aspectRatio ||
      oldDelegate.extra != extra ||
      oldDelegate.mainAxisSpacing != mainAxisSpacing ||
      oldDelegate.crossAxisSpacing != crossAxisSpacing;
}

class PosterSkeleton extends StatelessWidget {
  const PosterSkeleton({super.key, this.extra = 0});
  final double extra;

  @override
  Widget build(BuildContext context) => Shimmer(
    child: extra <= 0
        ? const SkeletonBox(width: double.infinity, height: double.infinity, radius: cardRadius)
        : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Expanded(child: SkeletonBox(width: double.infinity, height: double.infinity, radius: cardRadius)),
            SizedBox(
              height: extra,
              child: const Padding(
                padding: EdgeInsets.fromLTRB(2, 9, 2, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FractionallySizedBox(widthFactor: .8, child: SkeletonBox(width: double.infinity, height: 10, radius: 3)),
                  SizedBox(height: 6),
                  FractionallySizedBox(widthFactor: .4, child: SkeletonBox(width: double.infinity, height: 8, radius: 3)),
                ]),
              ),
            ),
          ]),
  );
}

class RankTag extends StatelessWidget {
  const RankTag({super.key, required this.rank});
  final int rank;

  @override
  Widget build(BuildContext context) => Container(
    // The dark tag My List's posters carry: ten accent ones in a row all asked for the eye.
    constraints: const BoxConstraints(minWidth: 24),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .7), borderRadius: BorderRadius.circular(6)),
    child: Text(
      '$rank',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 14, height: 1.15, fontWeight: FontWeight.w600, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
    ),
  );
}

class LandscapeCard extends StatefulWidget {
  const LandscapeCard({super.key, required this.media, this.logo = true, this.standIns = false});
  final Media media;

  final bool logo;

  final bool standIns;

  @override
  State<LandscapeCard> createState() => _LandscapeCardState();
}

class _LandscapeCardState extends State<LandscapeCard> {
  // (not on a TV, where the title is written under the card: one picture less per card)
  late final _logo = tvLook ? Future<String?>.value() : HomeFeed.instance.logo(widget.media);

  bool _noLogo = false;

  @override
  void initState() {
    super.initState();
    if (widget.logo && widget.standIns) {
      void none() {
        if (mounted) setState(() => _noLogo = true);
      }

      _logo.then((url) {
        if (url == null) none();
      }, onError: (Object _) => none()).ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.media;
    final named = !widget.logo || _noLogo;
    final art = m.backdrop('w780') ?? (widget.standIns ? m.poster() : null);
    if (tvLook) {
      return TvCard(
        title: m.title,
        subtitle: [m.year ?? '', m.kind, '★ ${m.rating.toStringAsFixed(1)}'].where((s) => s.isNotEmpty).join('  ·  '),
        onTap: () => openDetails(context, m),
        image: _art(art, alignment: m.backdropPath == null ? const Alignment(0, -.4) : Alignment.center, title: m.title),
      );
    }
    return OutlineCard(
      label: m.title,
      onTap: () => openDetails(context, m),
      builder: (hovered) => Stack(
        fit: StackFit.expand,
        children: [
          _cardImage(art, hovered, alignment: m.backdropPath == null ? const Alignment(0, -.4) : Alignment.center),
          _dimmer(hovered),
          AnimatedOpacity(
            opacity: hovered || named ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: const GradientBox(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.center,
                colors: [Color(0xE6000000), Color(0x00000000)],
              ),
            ),
          ),
          if (named)
            Positioned(
              left: 12,
              right: 12,
              bottom: 10,
              child: AnimatedOpacity(
                opacity: hovered ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: Text(
                  m.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, height: 1.15, letterSpacing: -.1),
                ),
              ),
            )
          else
          Positioned(
            left: 12,
            bottom: 10,
            child: AnimatedOpacity(
              opacity: hovered ? 0 : 1,
              duration: const Duration(milliseconds: 200),
              child: FutureBuilder<String?>(
                future: _logo,
                builder: (context, snap) => snap.data == null
                    ? const SizedBox.shrink()
                    : LayoutBuilder(
                        builder: (context, _) {
                          return ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130, maxHeight: 46),
                            child: CachedNetworkImage(
                              imageUrl: snap.data!,
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomLeft,
                              memCacheWidth: decodeWidth(context, 130),
                              fadeInDuration: const Duration(milliseconds: 300),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: AnimatedOpacity(
              opacity: hovered ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: AnimatedSlide(
                offset: Offset(0, hovered ? 0 : .3),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      m.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [m.year ?? '', m.kind, '★ ${m.rating.toStringAsFixed(1)}'].where((s) => s.isNotEmpty).join('  ·  '),
                      style: TextStyle(fontSize: 10.5, color: VyseColors.textDim),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class Top10Card extends StatelessWidget {
  const Top10Card({super.key, required this.media, required this.rank});
  final Media media;
  final int rank;

  @override
  Widget build(BuildContext context) {
    final tv = tvLook;
    return OutlineCard(
    label: media.title,
    onTap: () => openDetails(context, media),
    builder: (hovered) => Stack(
      fit: StackFit.expand,
      children: [
        _image(media.backdrop('w780')),
        const GradientBox(
          gradient: LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xF0000000), Color(0x55000000), Color(0x00000000)],
            stops: [0, .45, .8],
          ),
        ),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(3)),
            child: Text(
              'TOP 10',
              // (larger on a TV, where a row of backdrops keeps this card: 8.5 is unreadable from the sofa)
              style: TextStyle(fontSize: tv ? 12 : 8.5, fontWeight: FontWeight.w900, color: VyseColors.onAccent, letterSpacing: .3),
            ),
          ),
        ),
        Positioned(
          left: 10,
          right: 10,
          bottom: 6,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$rank',
                style: TextStyle(
                  fontSize: 50,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -2,
                  foreground: Paint()
                    ..style = PaintingStyle.stroke
                    ..strokeWidth = 2
                    ..color = Colors.white,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        media.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: tv ? 14 : 12),
                      ),
                      Text(media.year ?? '', style: TextStyle(fontSize: tv ? 12 : 10, fontWeight: tv ? FontWeight.w500 : null, color: VyseColors.textDim)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  }
}
