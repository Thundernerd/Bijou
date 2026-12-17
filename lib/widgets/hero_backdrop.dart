part of 'hero_carousel.dart';

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.media, required this.phone});
  final Media media;
  final bool phone;

  @override
  Widget build(BuildContext context) => Lean.on
      ? _picture(context)
      : AnimatedSwitcher(
    duration: Duration(milliseconds: _still ? 500 : 1000),
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    // Clean cross-fade without competing zoom/scale transforms that cause subpixel shimmer.
    transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: _picture(context),
  );

  /// Lean (a TV): a cut, not a cross-fade, which draws the whole screen twice through an opacity layer.
  Widget _picture(BuildContext context) => phone
        ? FutureBuilder<String?>(
            key: ValueKey(media.id),
            future: HomeFeed.instance.phoneArt(media),
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return ColoredBox(color: VyseColors.bg);
              final art = snap.data;
              return art == null
                  ? _Drift(url: media.backdrop('w780'))
                  : _Drift(url: art, alignment: const Alignment(0, -.2));
            },
          )
        : _Drift(
            key: ValueKey(media.id),
            url: media.backdrop(backdropSize),
          );
}

/// Decode width for full-screen images: the screen's physical width, not the file's
/// (TMDB originals can be 4K+, which is a lot of texture to push every frame).
int screenDecodeWidth(BuildContext context) {
  final mq = MediaQuery.of(context);
  final w = (mq.size.width * mq.devicePixelRatio).round().clamp(640, 3840);
  // the weakest TV boxes, and LG and Samsung TVs: no wider than the file they are given ([backdropSize])
  if (Lean.weak || LinuxTv.isTv) return math.min(w, 1280);
  // Any other TV: 1920 at most. Some hand the app a 4K surface, where a slide is 33 MB decoded (66 MB
  // with the next one warmed) out of a 128 MB image cache; at 1920 it is 8 MB.
  return PlatformDetector.isTV() ? math.min(w, 1920) : w;
}

/// TMDB's original, or its 1280-wide copy on the weakest TV boxes and LG/Samsung TVs: a 4K original
/// is megabytes to fetch and a long decode, and LG/Samsung TVs share memory with their player.
String get backdropSize => Lean.weak || LinuxTv.isTv ? 'w1280' : 'original';

/// Holds still on a TV: the slow push-in redrew the whole screen every frame, which a TV pays for
/// twice (app texture over the video, then composited again).
bool get _still => PlatformDetector.isTV();

class _Drift extends StatelessWidget {
  const _Drift({super.key, required this.url, this.alignment = const Alignment(.5, -.4)});
  final String? url;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    if (url == null) return ColoredBox(color: VyseColors.surface);
    return RepaintBoundary(
      child: CachedNetworkImage(
        imageUrl: url!,
        httpHeaders: NetImage.effectiveHeaders(url!),
        fit: BoxFit.cover,
        alignment: alignment,
        memCacheWidth: screenDecodeWidth(context),
        filterQuality: FilterQuality.medium,
        fadeInDuration: const Duration(milliseconds: 400),
        placeholder: (_, _) => ColoredBox(color: VyseColors.bg),
        errorWidget: (_, _, _) => ColoredBox(color: VyseColors.surface),
      ),
    );
  }
}

class _Scrims extends StatelessWidget {
  const _Scrims({required this.centered});
  final bool centered;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: centered ? 1 : 0),
    duration: _morph,
    curve: _ease,
    builder: (context, t, _) {
      final bg = VyseColors.bg;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (t < 1) Scrim.left(alphas: [.88 * (1 - t), .55 * (1 - t), 0], stops: const [0, .38, .68]),
          Scrim.bottom(alphas: [1, .78 - .18 * t, 0], stops: [0, .22 + .06 * t, .6]),
          const Scrim.top(alphas: [.45, 0], stops: [0, .22]),
          // On a TV the side rail stays over the spotlight, whose left scrim is gone: a band of the
          // page's colour keeps its icons legible over a bright picture (the rail's icons over
          // it are ≥ 3:1 against white). One gradient, no blur.
          if (tvLook && t > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: Layout.railCollapsed + 40,
              child: GradientBox(
                gradient: LinearGradient(
                  colors: [bg.withValues(alpha: .85 * t), bg.withValues(alpha: .85 * t), bg.withValues(alpha: 0)],
                  stops: const [0, Layout.railCollapsed / (Layout.railCollapsed + 40), 1],
                ),
              ),
            ),
          if (t > 0)
            GradientBox(
              gradient: RadialGradient(
                center: const Alignment(0, .75),
                radius: .9,
                colors: [
                  bg.withValues(alpha: .55 * t),
                  bg.withValues(alpha: 0),
                ],
              ),
            ),
        ],
      );
    },
  );
}
