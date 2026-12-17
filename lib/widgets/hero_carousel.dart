import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/baked_gradient.dart';
import '../core/layout.dart';
import '../core/nav.dart';
import '../core/logs/perf.dart';
import '../core/theme.dart';
import '../core/lean.dart';
import '../core/platform/tizen_tv.dart' show LinuxTv;
import '../core/tv_theme.dart';
import '../data/app_settings.dart';
import '../data/catalog/tmdb.dart';
import '../screens/player/player_page.dart';

import '../data/trackers/tracker_hub.dart';
import '../core/platform/platform_detector.dart' show PlatformDetector;
import '../dpad/input_mode_tracker.dart' show InputMode, InputModeTracker;
import 'common.dart';
import 'section_chrome.dart' show NetImage;
import 'm3.dart';
import 'tv.dart';

part 'hero_backdrop.dart';
part 'hero_info.dart';
part 'hero_actions.dart';

const _ease = Curves.easeInOutCubic;
const _morph = Duration(milliseconds: 720);

class HeroCarousel extends StatefulWidget {
  const HeroCarousel({
    super.key,
    required this.items,
    required this.scroll,
    required this.immersive,
    required this.height,
  });

  final List<Media> items;
  final ScrollController scroll;
  final bool immersive;
  final double height;

  @override
  State<HeroCarousel> createState() => HeroCarouselState();
}

class HeroCarouselState extends State<HeroCarousel> {
  /// TV M3's 5 s on a TV, 8 s on the weakest (each slide is a full-screen picture to fetch and decode), 9 s elsewhere.
  static Duration get _slide => !tvLook ? const Duration(seconds: 9) : Duration(seconds: Lean.weak ? 8 : 5);
  int _index = 0;
  Timer? _auto;

  bool _held = false;

  /// The TV look's Play button, so the spotlight can put the remote on it: in the spotlight Left and Right change the
  /// slide under whatever button holds focus, so OK must only ever play the slide shown, never toggle My List for it.
  final _play = FocusNode(debugLabel: 'hero Play');

  /// Moves focus to the slide's Play button (the TV look only: elsewhere there is no node to move to). True if it did.
  bool focusPlay() {
    if (!tvLook || _play.context == null) return false;
    _play.requestFocus();
    return true;
  }

  void _onFocus(bool on) {
    if (!tvLook || on == _held) return;
    _held = on;
    on ? _auto?.cancel() : _schedule();
  }

  @override
  void initState() {
    super.initState();
    for (final m in widget.items) {
      HomeFeed.instance.logo(m).ignore();
    }
    _schedule();
  }

  bool _phoneArtWarmed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_phoneArtWarmed && Layout.isPhone(context)) {
      _phoneArtWarmed = true;
      for (final m in widget.items) {
        HomeFeed.instance.phoneArt(m).ignore();
      }
    }
  }

  @override
  void dispose() {
    _auto?.cancel();
    _play.dispose();
    super.dispose();
  }

  void _schedule() {
    _auto?.cancel();
    if (_held) return;
    _auto = Timer(_slide, _autoNext);
  }

  /// Lean (a TV): no step while the hero is scrolled off screen, where a slide is decoded for nobody.
  void _autoNext() {
    final s = widget.scroll;
    if (Lean.on && s.hasClients && s.offset >= widget.height) return _schedule();
    next();
  }

  void next() => go(_index + 1);
  void prev() => go(_index - 1);

  void go(int i) {
    if (!mounted) return;
    final n = widget.items.length;
    perfMark('slide ${(i % n + n) % n}');
    setState(() => _index = (i % n + n) % n);
    _schedule();
    // Warm exactly the image the next slide will show (same URL and decode size), so the
    // crossfade never has to decode a big image mid-animation.
    final phone = Layout.isPhone(context);
    final nextMedia = widget.items[(_index + 1) % n];
    void warm(String? url) {
      if (url == null || !mounted) return;
      precacheImage(ResizeImage(CachedNetworkImageProvider(url, headers: NetImage.effectiveHeaders(url)), width: screenDecodeWidth(context)), context);
    }

    if (phone) {
      HomeFeed.instance.phoneArt(nextMedia).then((u) => warm(u ?? nextMedia.backdrop('w780')));
    } else {
      warm(nextMedia.backdrop(backdropSize));
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final centered = phone || widget.immersive;
    final m = widget.items[_index];

    final inset = Layout.inset(context);
    final tv = tvLook;
    final posterW = tv
        ? 0.0
        : switch (ff) {
            FormFactor.phone => 0.0,
            FormFactor.tablet => 150.0,
            FormFactor.desktop => (size.width * .148).clamp(170.0, 250.0),
          };
    const posterGap = 32.0;
    final showPoster = !centered && posterW > 0;
    final available = size.width - (phone ? 32 : inset + 48);
    final blockW = math.min(
      available - (showPoster ? posterW + posterGap : 0),
      centered ? 660.0 : 560.0,
    );

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onFocus,
      child: GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v.abs() > 200) v < 0 ? next() : prev();
      },
      child: AnimatedContainer(
        duration: _morph,
        curve: _ease,
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Parallax: the backdrop layer only moves; the fade-out is a dark overlay painted on
            // top. (Opacity on a full-screen image forces an off-screen copy every frame, which
            // measured at 20-80 ms per frame on a 1440p / 179 Hz display.)
            ClipRect(
              child: ListenableBuilder(
                listenable: widget.scroll,
                builder: (context, child) {
                  final off = widget.scroll.hasClients
                      ? widget.scroll.offset.clamp(0.0, widget.height)
                      : 0.0;
                  final fade = (off / widget.height).clamp(0.0, 1.0) * .8;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Transform.translate(
                        offset: Offset(0, off * .5),
                        child: child,
                      ),
                      if (fade > 0)
                        ColoredBox(
                          color: VyseColors.bg.withValues(alpha: fade),
                        ),
                    ],
                  );
                },
                // Always laid out at full-window height and clipped to the hero, so growing into
                // the spotlight only moves the clip edge instead of re-rendering the image.
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: size.height,
                  maxHeight: size.height,
                  child: RepaintBoundary(
                    child: _Backdrop(media: m, phone: phone),
                  ),
                ),
              ),
            ),
            RepaintBoundary(child: _Scrims(centered: centered)),
            Positioned(
              left: phone ? 16 : inset,
              right: phone ? 16 : 48,
              bottom: phone ? 24 : math.max(40, widget.height * .07),
              child: AnimatedAlign(
                duration: _morph,
                curve: _ease,
                alignment: centered
                    ? Alignment.bottomCenter
                    : Alignment.bottomLeft,
                child: RepaintBoundary(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (posterW > 0)
                        _FoldingPoster(
                          media: m,
                          width: posterW,
                          gap: posterGap,
                          visible: showPoster,
                        ),
                      _InfoBlock(
                        media: m,
                        width: blockW,
                        centered: centered,
                        compact: phone,
                        index: _index,
                        count: tv ? 0 : widget.items.length,
                        onDot: go,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (tv && !widget.immersive)
              Positioned(
                right: 48,
                bottom: math.max(28, widget.height * .07),
                child: TvIndicatorRow(count: widget.items.length, index: _index, onTap: go),
              ),
            if (!phone && (PlatformDetector.isTV() || InputModeTracker.currentMode == InputMode.keyboard))
              Positioned(
                right: 28,
                bottom: 22,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: widget.immersive ? 1 : 0,
                    duration: const Duration(milliseconds: 400),
                    child: const _KeyHints(),
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }
}
