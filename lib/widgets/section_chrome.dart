import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

import '../core/baked_gradient.dart';
import '../core/platform/apple_tv.dart';
import '../data/catalog/genre_mode.dart';
import '../data/net.dart' show browserUserAgent, learnHotlinkReferer, netClient;
import '../core/layout.dart';
import '../core/theme.dart';
import '../core/tv_theme.dart' show tvLook;
import 'm3.dart';
import 'tv.dart' show TvButton;
import '../core/lean.dart';
import '../dpad/dpad_root.dart' show backBindings;
import '../dpad/dpad_traversal.dart';
import '../dpad/input_mode_tracker.dart';
import 'common.dart';
import 'voice_search.dart';

// 48 on TV: the same overscan-safe margin as the left inset, so nothing sits in the outer 5%.
double pageRight(BuildContext context) => Layout.isPhone(context) ? 16 : 48;

double pageBottom(BuildContext context) =>
    Layout.isPhone(context) ? 180 + MediaQuery.paddingOf(context).bottom : 110;

class PageGlow extends StatelessWidget {
  const PageGlow({super.key});

  // (not on the weakest TV boxes, core/lean.dart: a third of the screen blended through a gradient
  // every frame)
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

class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, required this.subtitle, this.trailing});
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final canPop = Navigator.of(context).canPop();
    final header = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (canPop) ...[
        Transform.translate(offset: const Offset(-8, 0), child: BackLink(onTap: () => Navigator.of(context).maybePop())),
        const SizedBox(height: 10),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FadeSlideIn(
              offset: 10,
              child: Text(title,
                  style: TextStyle(fontSize: phone ? 28 : 32, fontWeight: FontWeight.w800, letterSpacing: -1, height: 1.05)),
            ),
            const SizedBox(height: 6),
            FadeSlideIn(
              delay: const Duration(milliseconds: 60),
              offset: 8,
              child: Text(subtitle, style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
            ),
          ]),
        ),
        ?trailing,
      ]),
    ]);
    return canPop && trailing != null ? DpadRail(child: header) : header;
  }
}

class BackLink extends StatelessWidget {
  const BackLink({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? TvButton.outlined(icon: Icons.chevron_left_rounded, label: 'Back', onTap: onTap)
      : M3Button(icon: Icons.arrow_back_rounded, label: 'Back', onTap: onTap, kind: M3Kind.text);

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: hovered ? VyseColors.ink.withValues(alpha: .1) : Colors.transparent,
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.chevron_left_rounded, size: 20, color: hovered ? VyseColors.text : VyseColors.textDim),
            Text('Back',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim)),
          ]),
        ),
      );
}

class VyseSearchField extends StatefulWidget {
  const VyseSearchField({
    super.key,
    required this.controller,
    required this.hint,
    this.busy = false,
    this.onSubmit,
    this.autofocus = false,
    this.height,
  });

  final TextEditingController controller;
  final String hint;
  final bool busy;
  final ValueChanged<String>? onSubmit;
  final bool autofocus;
  final double? height;

  @override
  State<VyseSearchField> createState() => _VyseSearchFieldState();
}

class _VyseSearchFieldState extends State<VyseSearchField> {
  final _focus = FocusNode();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() => _focused = _focus.hasFocus));
    widget.controller.addListener(_changed);
    if (widget.autofocus) {
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _clear() {
    widget.controller.clear();
    widget.onSubmit?.call('');
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final hasText = widget.controller.text.isNotEmpty;
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: _focus.requestFocus,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          height: widget.height ?? (phone ? 48 : 52),
          padding: EdgeInsets.symmetric(horizontal: (widget.height ?? 52) < 46 ? 12 : 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: VyseColors.ink.withValues(alpha: _focused ? .09 : (_hovered ? .07 : .05)),
            border: Border.all(
              color: _focused ? VyseColors.accent.withValues(alpha: .55) : VyseColors.ink.withValues(alpha: _hovered ? .14 : .08),
              width: _focused ? 1.5 : 1,
            ),
            boxShadow: [
              BoxShadow(
                color: _focused ? VyseColors.accent.withValues(alpha: .16) : Colors.black.withValues(alpha: .25),
                blurRadius: _focused ? 32 : 18,
                offset: Offset(0, _focused ? 0 : 6),
              ),
            ],
          ),
          child: Row(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: widget.busy
                  ? SizedBox.square(
                      key: ValueKey('busy'),
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.accent),
                    )
                  : Icon(Icons.search_rounded,
                      key: const ValueKey('icon'), size: 20, color: _focused ? VyseColors.accent : VyseColors.textDim),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: CallbackShortcuts(
                bindings: backBindings(() {
                  if (hasText) {
                    _clear();
                  } else if (InputModeTracker.currentMode != InputMode.keyboard || !Dpad.stepOut(_focus)) {
                    _focus.unfocus();
                  }
                }),
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: widget.onSubmit,
                  cursorColor: VyseColors.accent,
                  cursorWidth: 2,
                  cursorRadius: const Radius.circular(2),
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: VyseColors.text),
                  decoration: InputDecoration.collapsed(
                    hintText: widget.hint,
                    hintStyle: TextStyle(fontSize: 15, color: VyseColors.textFaint),
                  ),
                ),
              ),
            ),
            AnimatedScale(
              scale: hasText ? 1 : 0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: Pressable(
                onTap: _clear,
                tooltip: 'Clear (Esc)',
                // scaled to nothing while the box is empty: not a stop then
                focusable: hasText,
                builder: (context, hovered, _) => AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.ink.withValues(alpha: hovered ? .2 : .1)),
                  child: const Icon(Icons.close_rounded, size: 15),
                ),
              ),
            ),
            if (VoiceSearch.offered) ...[
              const SizedBox(width: 8),
              VoiceSearchButton(controller: widget.controller, onHeard: widget.onSubmit, prompt: widget.hint),
            ],
          ]),
        ),
      ),
    );
  }
}

class FilterChipPill extends StatelessWidget {
  const FilterChipPill({super.key, required this.label, required this.selected, required this.onTap, this.icon, this.tab = false});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  final bool tab;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    if (!tvLook) return M3Chip(label: label, selected: selected, icon: icon, onTap: onTap, autofocusFallback: tab && selected);
    return Pressable(
      onTap: onTap,
      autofocusFallback: tab && selected,
      builder: (context, hovered, pressed) {
        final fg = selected ? Colors.black : (hovered ? VyseColors.text : VyseColors.textDim);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.fromLTRB(icon == null ? 14 : 11, 8, 14, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: selected ? Colors.white : VyseColors.ink.withValues(alpha: hovered ? .1 : 0),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg))),
          ]),
        );
      },
    );
  }

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        autofocusFallback: tab && selected,
        builder: (context, hovered, pressed) {
          final fg = selected ? VyseColors.onPill : (hovered ? VyseColors.text : VyseColors.textDim);
          return AnimatedScale(
            scale: pressed ? .94 : 1,
            duration: const Duration(milliseconds: 120),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.fromLTRB(icon == null ? 14 : 11, 8, 14, 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                color: selected ? VyseColors.pill(false) : VyseColors.ink.withValues(alpha: hovered ? .1 : 0),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
                    child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
                  ),
                ),
              ]),
            ),
          );
        },
      );
}

class GenreChip extends StatelessWidget {
  const GenreChip({super.key, required this.label, required this.mode, required this.onTap});
  final String label;
  final GenreMode mode;
  final VoidCallback onTap;

  static Color tone(GenreMode mode) => switch (mode) {
        GenreMode.or => VyseColors.light ? const Color(0xFFB7791F) : const Color(0xFFF5C451),
        GenreMode.and => VyseColors.light ? const Color(0xFF15803D) : const Color(0xFF4ADE80),
        GenreMode.not => VyseColors.light ? const Color(0xFFDC2626) : const Color(0xFFF87171),
        GenreMode.off => VyseColors.textDim,
      };

  static IconData? mark(GenreMode mode) => switch (mode) {
        GenreMode.or => Icons.check_rounded,
        GenreMode.and => Icons.add_rounded,
        GenreMode.not => Icons.remove_rounded,
        GenreMode.off => null,
      };

  static String words(GenreMode mode) => switch (mode) {
        GenreMode.or => 'any of',
        GenreMode.and => 'must have',
        GenreMode.not => 'excluded',
        GenreMode.off => 'off',
      };

  @override
  Widget build(BuildContext context) {
    final on = mode != GenreMode.off;
    final tone = GenreChip.tone(mode);
    final icon = mark(mode);
    return Semantics(
      value: words(mode),
      child: Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .93 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            // (on a TV the size of a TV chip: 32 tall, with a 14 label)
            constraints: tvLook ? const BoxConstraints(minHeight: 32) : null,
            padding: tvLook ? EdgeInsets.fromLTRB(on ? 9 : 12, 6, 12, 6) : EdgeInsets.fromLTRB(on ? 7 : 10, 6, 10, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: on ? tone.withValues(alpha: hovered ? .26 : .16) : VyseColors.ink.withValues(alpha: hovered ? .12 : .05),
              border: Border.all(color: on ? tone.withValues(alpha: .6) : VyseColors.ink.withValues(alpha: .06)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: tvLook ? 16 : 14, color: tone), const SizedBox(width: 3)],
              Text(
                label,
                style: TextStyle(
                  fontSize: tvLook ? 14 : 12,
                  fontWeight: FontWeight.w600,
                  color: on ? tone : (hovered ? VyseColors.text : VyseColors.textDim),
                  decoration: mode == GenreMode.not ? TextDecoration.lineThrough : null,
                  decorationColor: tone,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class GenreLegend extends StatelessWidget {
  const GenreLegend({super.key});

  @override
  Widget build(BuildContext context) {
    Widget item(GenreMode m, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(GenreChip.mark(m), size: 13, color: GenreChip.tone(m)),
          const SizedBox(width: 2),
          Text(text, style: TextStyle(fontSize: tvLook ? 12 : 11, fontWeight: FontWeight.w600, color: GenreChip.tone(m))),
        ]);
    return Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Text(tvLook ? 'OK on a genre:' : 'Tap a genre:', style: TextStyle(fontSize: tvLook ? 12 : 11, color: VyseColors.textFaint)),
      item(GenreMode.or, 'Any (OR)'),
      item(GenreMode.and, 'Must have (AND)'),
      item(GenreMode.not, 'Exclude (NOT)'),
    ]);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.body, this.action, this.actionIcon = Icons.refresh_rounded});
  final IconData icon;
  final String title;
  final String body;
  final (String, VoidCallback)? action;
  final IconData actionIcon;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.ink.withValues(alpha: .05)),
                child: Icon(icon, size: 28, color: VyseColors.textDim),
              ),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(body, textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim, fontSize: 14)),
              if (action != null) ...[
                const SizedBox(height: 16),
                DpadStart(child: PillButton(label: action!.$1, icon: actionIcon, onTap: action!.$2)),
              ],
            ]),
          ),
        ),
      );
}

class NetImage extends StatelessWidget {
  const NetImage({super.key, required this.url, this.fit = BoxFit.cover, this.fallback = Icons.image_not_supported_outlined, this.decodeWidth, this.aspect});
  final String? url;
  final BoxFit fit;
  final IconData fallback;

  /// How wide to decode, in real pixels. Left out, worked out from the box's width, so huge source
  /// posters don't cost a TV box memory and time.
  final int? decodeWidth;

  final double? aspect;

  static int? decodeWidthFor(BuildContext context, double shown, {int most = 1440}) =>
      shown.isFinite && shown > 0 ? (((shown * MediaQuery.devicePixelRatioOf(context)) / 96).ceil() * 96).clamp(96, most) : null;

  static final _widths = <String, List<int>>{};

  static int? note(String url, int? width) {
    if (width == null) return null;
    final list = _widths.remove(url) ?? <int>[];
    if (!list.contains(width)) list.add(width);
    if (list.length > 3) list.removeAt(0);
    _widths[url] = list;
    if (_widths.length > 400) _widths.remove(_widths.keys.first);
    return width;
  }

  /// The widest copy of [url] already decoded (other than [except] wide), so a picture is never blank
  /// while the copy for its new size loads (a Hero flight, a resize).
  static ImageProvider? decodedCopy(String url, {int? except = -1}) {
    final cache = PaintingBinding.instance.imageCache;
    ImageProvider? best;
    var widest = -1;
    for (final w in <int?>[null, ...?_widths[url]]) {
      if (w == except) continue;
      final size = w ?? 1 << 30;
      if (size <= widest) continue;
      final provider = ResizeImage.resizeIfNeeded(w, null, CachedNetworkImageProvider(url, headers: effectiveHeaders(url)));
      var held = false;
      // (the key comes back at once: a network picture's key is the picture itself)
      provider.obtainKey(ImageConfiguration.empty).then((key) {
        final s = cache.statusForKey(key);
        held = s.keepAlive || (s.live && !s.pending);
      });
      if (held) {
        best = provider;
        widest = size;
      }
    }
    return best;
  }

  static ImageProvider copyFor(BuildContext context, String url, double shown) =>
      decodedCopy(url) ??
      ResizeImage.resizeIfNeeded(decodeWidthFor(context, shown), null, CachedNetworkImageProvider(url, headers: effectiveHeaders(url)));

  static void installCache() {
    CachedNetworkImageProvider.defaultCacheManager = VyseImageCacheManager.instance;
  }

  static bool _wide(String url) => url.contains('ytimg.com/');


  static Map<String, String>? effectiveHeaders(String u) => netImageHeaders(u);

  static Map<String, String>? _effectiveHeaders(String u) => netImageHeaders(u);

  @override
  Widget build(BuildContext context) {
    final empty = ColoredBox(
      color: VyseColors.surface,
      child: Center(child: Icon(fallback, color: VyseColors.textFaint, size: 22)),
    );
    if (url == null || url!.isEmpty) return empty;
    final u = url!;
    Widget image(int? width) {
      note(u, width);
      return CachedNetworkImage(
        imageUrl: u,
        httpHeaders: _effectiveHeaders(u),
        fit: fit,
        memCacheWidth: width,
        fadeInDuration: const Duration(milliseconds: 300),
        placeholder: (_, _) {
          final copy = decodedCopy(u, except: width);
          return copy == null ? ColoredBox(color: VyseColors.surface) : Image(image: copy, fit: fit);
        },
        errorWidget: (_, _, _) => empty,
      );
    }

    if (decodeWidth != null) return image(decodeWidth);
    final a = aspect ?? (_wide(u) ? 16 / 9 : 0);
    return LayoutBuilder(
      builder: (context, c) => image(decodeWidthFor(context, math.max(c.maxWidth, fit == BoxFit.cover && c.maxHeight.isFinite ? c.maxHeight * a : 0))),
    );
  }
}

Widget captionedGrid({
  required double maxWidth,
  required double aspect,
  required double caption,
  required int itemCount,
  required IndexedWidgetBuilder itemBuilder,
  double spacing = 12,
  double runSpacing = 16,
}) =>
    SliverGrid.builder(
      gridDelegate: _CaptionedGridDelegate(maxWidth: maxWidth, aspect: aspect, caption: caption, spacing: spacing, runSpacing: runSpacing),
      itemCount: itemCount,
      itemBuilder: itemBuilder,
    );

/// Worked out as the grid is laid out, not in a SliverLayoutBuilder: that rebuilt every cell for
/// every frame of a scroll (its constraints hold the scroll offset).
class _CaptionedGridDelegate extends SliverGridDelegate {
  const _CaptionedGridDelegate({required this.maxWidth, required this.aspect, required this.caption, required this.spacing, required this.runSpacing});
  final double maxWidth, aspect, caption, spacing, runSpacing;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final cross = constraints.crossAxisExtent;
    final cols = math.max(1, ((cross + spacing) / (maxWidth + spacing)).ceil());
    final w = math.max(0.0, cross - spacing * (cols - 1)) / cols;
    final h = w * aspect + caption;
    return SliverGridRegularTileLayout(
      crossAxisCount: cols,
      mainAxisStride: h + runSpacing,
      crossAxisStride: w + spacing,
      childMainAxisExtent: h,
      childCrossAxisExtent: w,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(_CaptionedGridDelegate old) =>
      old.maxWidth != maxWidth || old.aspect != aspect || old.caption != caption || old.spacing != spacing || old.runSpacing != runSpacing;
}

class VyseImageFileService extends HttpFileService {
  VyseImageFileService({http.Client? httpClient}) : super(httpClient: httpClient ?? netClient);

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) async {
    final extra = netImageHeaders(url);
    final merged = extra == null ? headers : <String, String>{...extra, ...?headers};
    final res = await super.get(url, headers: merged);
    if (res.statusCode == 403 || res.statusCode == 401) {
      final uri = Uri.tryParse(url);
      final hasReferer = merged?.keys.any((k) => k.toLowerCase() == 'referer') ?? false;
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && !hasReferer) {
        unawaited(res.content.drain<void>().catchError((Object _) {}));
        final ref = '${uri.origin}/';
        final hasUa = merged?.keys.any((k) => k.toLowerCase() == 'user-agent') ?? false;
        final retryHeaders = <String, String>{
          ...?merged,
          'Referer': ref,
          if (!hasUa) 'User-Agent': browserUserAgent,
        };
        final retry = await super.get(url, headers: retryHeaders);
        if (retry.statusCode >= 200 && retry.statusCode < 300) {
          learnHotlinkReferer(uri.host, ref);
        }
        return retry;
      }
    }
    return res;
  }
}

class VyseImageCacheManager extends CacheManager with ImageCacheManager {
  VyseImageCacheManager._()
      : super(AppleTv.cacheConfig(DefaultCacheManager.key, fileService: VyseImageFileService()));

  static final VyseImageCacheManager instance = VyseImageCacheManager._();
}
