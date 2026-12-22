import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/baked_gradient.dart';
import '../core/platform/tizen_tv.dart';
import '../core/theme.dart';
import '../core/lean.dart';
import '../core/tv_theme.dart' show tvLook;
import '../data/net.dart' show learnedHotlinkHeaders;
import '../dpad/dpad_traversal.dart' show DpadLoading;
import '../dpad/focus_theme.dart';
import '../dpad/focusable_wrapper.dart';
import '../dpad/input_mode_tracker.dart';
import 'm3.dart';
import 'tv.dart' show TvButton;

Map<String, String>? netImageHeaders(String u) => learnedHotlinkHeaders(u);

/// A tappable surface that is also a D-pad focus stop: the focused one wears the ring, OK taps, and [builder] sees focus as hover.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.builder,
    this.onTap,
    this.tooltip,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
    this.autofocusFallback = false,
    this.railEntry = false,
    this.focusable = true,
    this.focusRadius,
    this.focusScale = 1,
    this.focusInset = EdgeInsets.zero,
    this.focusGlow = true,
    this.focusColor,
    this.focusBorderWidth,
    this.onFocusChange,
    this.lit = false,
    this.activated = false,
    this.onNavigateUp,
    this.onNavigateDown,
    this.onNavigateLeft,
    this.onNavigateRight,
  });

  final Widget Function(BuildContext context, bool hovered, bool pressed) builder;
  final VoidCallback? onTap;
  final String? tooltip;

  final VoidCallback? onLongPress;

  final FocusNode? focusNode;

  final bool autofocus;

  final bool autofocusFallback;

  final bool railEntry;

  final bool focusable;

  final double? focusRadius;

  /// Paint-only growth while focused (1 = none; cards use about 1.03).
  final double focusScale;

  /// How far inside the control's edges the ring sits; negative draws it outside.
  final EdgeInsets focusInset;

  final bool focusGlow;

  /// Transparent: no ring, for a control whose colour shows its focus. Null: the theme's.
  final Color? focusColor;
  final double? focusBorderWidth;

  final ValueChanged<bool>? onFocusChange;

  /// With a D-pad, wears the ring (and [builder] sees hover) though focus rests elsewhere: for the
  /// control OK presses from there, such as the player's Skip intro while focus is on the picture.
  final bool lit;

  /// An on toggle filled with the accent: its ring turns [FocusTheme.activatedRingColor] and stands just
  /// outside, following the track's curve, else the accent ring is lost on the accent fill. Ignored where [focusColor] or [focusInset] is set.
  final bool activated;

  /// An arrow pressed while it has focus: it goes here instead of to the next stop that way.
  final VoidCallback? onNavigateUp, onNavigateDown, onNavigateLeft, onNavigateRight;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  Timer? _keyPress;

  @override
  void dispose() {
    _keyPress?.cancel();
    super.dispose();
  }

  void _select() {
    _keyPress?.cancel();
    setState(() => _pressed = true);
    _keyPress = Timer(const Duration(milliseconds: 110), () {
      if (mounted) setState(() => _pressed = false);
    });
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final keys = InputModeTracker.isKeyboardMode(context);
    final focusShown = (_focused || widget.lit) && keys;
    Widget child = FocusableWrapper(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      autofocusFallback: widget.autofocusFallback,
      railEntry: widget.railEntry,
      canRequestFocus: widget.focusable && (widget.onTap != null || widget.onLongPress != null),
      onSelect: widget.onTap == null ? null : _select,
      onLongPress: widget.onLongPress,
      enableLongPress: widget.onLongPress != null,
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        widget.onFocusChange?.call(focused);
      },
      borderRadius: widget.focusRadius ?? FocusTheme.defaultBorderRadius,
      matchChildShape: widget.focusRadius == null,
      disableScale: widget.focusScale == 1,
      focusScale: widget.focusScale,
      focusInset: widget.activated && widget.focusInset == EdgeInsets.zero ? FocusTheme.activatedRingInset : widget.focusInset,
      concentricRing: widget.activated,
      useFocusGlow: widget.focusGlow,
      focusColor: widget.focusColor ?? (widget.activated ? FocusTheme.activatedRingColor(context) : null),
      focusBorderWidth: widget.focusBorderWidth,
      lit: widget.lit,
      onNavigateUp: widget.onNavigateUp,
      onNavigateDown: widget.onNavigateDown,
      onNavigateLeft: widget.onNavigateLeft,
      onNavigateRight: widget.onNavigateRight,
      child: MouseRegion(
        cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          // While a D-pad is in charge a pointer lights nothing up: a parked air mouse or touchpad left the
          // card under it lit beside the one the remote was on.
          child: widget.builder(context, keys ? focusShown : _hovered, _pressed),
        ),
      ),
    );
    if (widget.tooltip != null) child = Tooltip(message: widget.tooltip!, child: child);
    return child;
  }
}

const discordInvite = 'https://discord.gg/4y9bnav8hx';

Future<void> openDiscord(BuildContext context) async {
  final ok = await launchUrl(Uri.parse(discordInvite), mode: LaunchMode.externalApplication).catchError((Object _) => false);
  if (!ok && context.mounted) {
    showToast(context, const Text("Couldn't open Discord. The invite is discord.gg/4y9bnav8hx", style: TextStyle(fontSize: 13)), icon: Icons.error_outline);
  }
}

void comingSoon(BuildContext context, String what) => showToast(
      context,
      Text.rich(
        TextSpan(children: [
          TextSpan(text: what, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: '  is coming soon', style: TextStyle(color: VyseColors.textDim)),
        ]),
        style: TextStyle(fontSize: 13, color: VyseColors.text),
      ),
    );

/// Puts the on-screen keyboard away; a text box's "tapped outside" handler (an iPhone has no key or
/// gesture of its own for that).
void dismissKeyboard([PointerDownEvent? _]) => FocusManager.instance.primaryFocus?.unfocus();

void showToast(BuildContext context, Widget message, {IconData icon = Icons.auto_awesome_rounded, VoidCallback? onTap, Duration? stay}) {
  // A snack bar is drawn by the page's Scaffold, and only the main pages have one: from the
  // player or a dialog it would come up underneath, unseen. There the toast goes
  // on top of everything instead.
  final above = Scaffold.maybeOf(context) == null ? Overlay.maybeOf(context, rootOverlay: true) : null;
  if (above != null) {
    _toastAbove(above, message, icon: icon, onTap: onTap, stay: stay);
    return;
  }
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  // Solid, not see-through: toasts also pop up over bright video.
  final Widget panel = Glass(
    radius: 14,
    solid: true,
    borderColor: VyseColors.ink.withValues(alpha: .14),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(children: [
      Icon(icon, size: 18, color: VyseColors.accent),
      const SizedBox(width: 10),
      // The SnackBar's own text style is dark (made for a light bar); ours is a dark panel.
      Expanded(
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
          child: message,
        ),
      ),
      if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: VyseColors.textDim),
    ]),
  );
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.transparent,
      elevation: 0,
      duration: stay ?? Duration(milliseconds: onTap == null ? 1600 : 4500),
      width: 340,
      content: onTap == null
          ? panel
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  messenger.hideCurrentSnackBar();
                  onTap();
                },
                child: panel,
              ),
            ),
    ),
  );
}

OverlayEntry? _toastEntry;
Timer? _toastTimer;

void _toastAbove(OverlayState overlay, Widget message, {required IconData icon, VoidCallback? onTap, Duration? stay}) {
  void clear() {
    _toastTimer?.cancel();
    _toastTimer = null;
    _toastEntry?.remove();
    _toastEntry = null;
  }

  clear();
  final Widget panel = Glass(
    radius: 14,
    solid: true,
    borderColor: VyseColors.ink.withValues(alpha: .14),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 18, color: VyseColors.accent),
      const SizedBox(width: 10),
      Flexible(
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
          child: message,
        ),
      ),
      if (onTap != null) ...[const SizedBox(width: 6), Icon(Icons.chevron_right_rounded, size: 18, color: VyseColors.textDim)],
    ]),
  );
  final entry = OverlayEntry(
    builder: (context) => Positioned(
      top: MediaQuery.viewPaddingOf(context).top + 18,
      left: 16,
      right: 16,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          // It slides in; nothing over the video may fade (the video is a native surface
          // behind Flutter's).
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: -1.4, end: 0),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (_, t, child) => FractionalTranslation(translation: Offset(0, t), child: child),
            child: Material(
              type: MaterialType.transparency,
              child: onTap == null
                  ? IgnorePointer(child: panel)
                  : MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          clear();
                          onTap();
                        },
                        child: panel,
                      ),
                    ),
            ),
          ),
        ),
      ),
    ),
  );
  _toastEntry = entry;
  overlay.insert(entry);
  _toastTimer = Timer(stay ?? Duration(milliseconds: onTap == null ? 2600 : 4500), () {
    if (_toastEntry == entry) clear();
  });
}

class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.opacity = .55,
    this.blur = 22,
    this.borderColor,
    this.solid = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double opacity;
  final double blur;
  final Color? borderColor;

  /// No blur: over video, which is a native surface behind Flutter that a BackdropFilter can't see.
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final light = lightEffects || solid;
    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: r,
        color: VyseColors.surface.withValues(alpha: light ? (opacity + .35).clamp(0, .96) : opacity),
        border: Border.all(color: borderColor ?? VyseColors.stroke),
      ),
      child: child,
    );
    if (light) return panel;
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: panel),
    );
  }
}

/// Android: no live background blurs; re-blurring behind a panel every frame is costly on a phone.
final bool lightEffects = !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || LinuxTv.isTv); // (an LG or a Samsung TV's chip is a phone's too)

/// A gradient of the page's colour over a picture, laid only as far as it reaches: a gradient over
/// the whole picture re-blends all of it every frame.
class Scrim extends StatelessWidget {
  const Scrim.left({super.key, required this.alphas, required this.stops, this.color})
    : _from = Alignment.centerLeft,
      _to = Alignment.centerRight;
  const Scrim.bottom({super.key, required this.alphas, required this.stops, this.color})
    : _from = Alignment.bottomCenter,
      _to = Alignment.topCenter;
  const Scrim.top({super.key, required this.alphas, required this.stops, this.color})
    : _from = Alignment.topCenter,
      _to = Alignment.bottomCenter;

  final List<double> alphas;

  final List<double> stops;

  final Color? color;
  final Alignment _from, _to;

  @override
  Widget build(BuildContext context) {
    assert(alphas.last == 0 && alphas.length == stops.length);
    final reach = stops.last;
    final across = _from.y == 0;
    return FractionallySizedBox(
      alignment: _from,
      widthFactor: across ? reach : null,
      heightFactor: across ? null : reach,
      child: GradientBox(
        gradient: LinearGradient(
          begin: _from,
          end: _to,
          colors: [for (final a in alphas) (color ?? VyseColors.bg).withValues(alpha: a)],
          stops: [for (final s in stops) s / reach],
        ),
      ),
    );
  }
}

/// A picture as a soft wash of its colours: decoded a few dozen pixels wide and stretched, instead of
/// a real ImageFiltered blur that redraws off-screen every frame (too costly on a TV box).
class ArtWash extends StatelessWidget {
  const ArtWash({super.key, required this.url, this.sigma = 40, this.filter, this.alignment = Alignment.center});
  final String? url;

  final double sigma;

  final ColorFilter? filter;
  final Alignment alignment;

  static ColorFilter veil(Color color) => ColorFilter.mode(color, BlendMode.srcOver);

  static ColorFilter matrixThenVeil(List<double> m, Color color) {
    final a = color.a, k = 1 - a;
    final add = [color.r, color.g, color.b];
    return ColorFilter.matrix([
      for (var row = 0; row < 3; row++) ...[
        for (var col = 0; col < 4; col++) m[row * 5 + col] * k,
        m[row * 5 + 4] * k + add[row] * 255 * a,
      ],
      ...m.sublist(15),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final u = url;
    if (u == null || u.isEmpty) return const SizedBox.expand();
    return DecoratedBox(
      decoration: BoxDecoration(
        image: DecorationImage(
          image: ResizeImage(CachedNetworkImageProvider(u, headers: netImageHeaders(u)), width: (1600 / sigma).round().clamp(16, 48)),
          fit: BoxFit.cover,
          alignment: alignment,
          colorFilter: filter,
          onError: (_, _) {},
        ),
      ),
      child: const SizedBox.expand(),
    );
  }
}

/// The dim over a backdrop picture, as a colour filter. Lean (a TV): it also deepens with [scroll], in
/// steps too small to see, replacing a full-screen see-through box that re-blended every frame.
class ScrollVeil extends StatefulWidget {
  const ScrollVeil({super.key, required this.scroll, required this.base, required this.builder});
  final ScrollController scroll;
  final double base;
  final Widget Function(BuildContext context, Color veil) builder;

  // (as the pages' own darkening box: up to .55 more, over the first 500 pixels)
  static const _deepen = .55, _over = 500.0, _steps = 32;

  @override
  State<ScrollVeil> createState() => _ScrollVeilState();
}

class _ScrollVeilState extends State<ScrollVeil> {
  int _step = 0;

  int _read() {
    final s = widget.scroll;
    if (!Lean.on || !s.hasClients) return 0;
    return ((s.offset / ScrollVeil._over).clamp(0.0, 1.0) * ScrollVeil._steps).round();
  }

  void _moved() {
    final step = _read();
    if (step != _step && mounted) setState(() => _step = step);
  }

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_moved);
    _step = _read();
  }

  @override
  void didUpdateWidget(ScrollVeil old) {
    super.didUpdateWidget(old);
    if (old.scroll == widget.scroll) return;
    old.scroll.removeListener(_moved);
    widget.scroll.addListener(_moved);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_moved);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final more = Lean.on ? ScrollVeil._deepen * _step / ScrollVeil._steps : 0.0;
    return widget.builder(context, VyseColors.bg.withValues(alpha: 1 - (1 - widget.base) * (1 - more)));
  }
}

/// A scrolling list that melts away at its ends ([shader]). Lean (a TV): cut at its edge, as the melt
/// is an off-screen copy of the whole list every frame.
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.shader, required this.child});
  final ShaderCallback shader;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Lean.on ? child : ShaderMask(blendMode: BlendMode.dstIn, shaderCallback: shader, child: child);
}

class BijouMark extends StatelessWidget {
  const BijouMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(
        dimension: size,
        child: Stack(fit: StackFit.expand, children: [
          SvgPicture.asset('assets/brand/ticket.svg'),
          SvgPicture.asset('assets/brand/spark.svg'),
        ]),
      );
}

class VyseWordmark extends StatelessWidget {
  const VyseWordmark({super.key, this.fontSize = 20});
  final double fontSize;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Bijou'),
        ]),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w900, letterSpacing: -.6),
      );
}

class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.offset = 18, this.dx = 0});
  final Widget child;
  final Duration delay;
  final double offset;

  final double dx;

  /// How many entrances are waiting out their delay or still moving. For the D-pad test bed:
  /// a walk waits for this to reach zero after a press, so a card is looked at where it ends up.
  @visibleForTesting
  static int get moving => _moving;
  static int _moving = 0;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _timer;
  bool _counted = false;

  // Lean (a TV): it is simply there. A row fading up is its whole width drawn through an
  // off-screen buffer for forty frames, and a page of rows did that one after the other.
  final _plain = Lean.on;

  @override
  void initState() {
    super.initState();
    if (_plain) return;
    _counted = true;
    FadeSlideIn._moving++;
    _timer = Timer(widget.delay, () => mounted ? _c.forward().whenCompleteOrCancel(_arrived) : null);
  }

  void _arrived() {
    if (!_counted) return;
    _counted = false;
    FadeSlideIn._moving--;
  }

  @override
  void dispose() {
    _arrived();
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _plain
      ? widget.child
      : AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (_, child) => Opacity(
          opacity: _t.value,
          child: Transform.translate(
            offset: Offset(widget.dx * (1 - _t.value), widget.offset * (1 - _t.value)),
            child: child,
          ),
        ),
      );
}

class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  // Lean (a TV): the blocks stand still. The sheen is an off-screen buffer redrawn for every
  // frame for as long as anything is loading, and on a slow network that is most of the time.
  late final AnimationController? _c = Lean.on ? null : (AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat());

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  // (marked as loading for a D-pad: a first focus waits for what this stands in for, rather
  // than going to a control further down the page)
  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return DpadLoading(child: widget.child);
    return _sheen(c);
  }

  Widget _sheen(AnimationController c) => DpadLoading(
        child: AnimatedBuilder(
          animation: c,
          child: widget.child,
          builder: (_, child) => ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) {
              final dx = bounds.width * 3 * c.value - bounds.width;
              return LinearGradient(
                colors: [VyseColors.surface, VyseColors.surfaceHi, VyseColors.surface],
                stops: const [.35, .5, .65],
                transform: _Slide(dx),
              ).createShader(Rect.fromLTWH(0, 0, bounds.width, bounds.height));
            },
            child: child,
          ),
        ),
      );
}

class _Slide extends GradientTransform {
  const _Slide(this.dx);
  final double dx;
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) => Matrix4.translationValues(dx, 0, 0);
}

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, required this.width, required this.height, this.radius = 12});
  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: VyseColors.surface, borderRadius: BorderRadius.circular(radius)),
      );
}

class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.label, this.onTap, this.size = 44});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
        tooltip: label,
        onTap: onTap ?? () => comingSoon(context, label),
        builder: (context, hovered, pressed) => AnimatedScale(
          scale: pressed ? .92 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: VyseColors.ink.withValues(alpha: hovered ? .2 : .1),
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .35 : .14)),
            ),
            child: Icon(icon, size: size * .45, color: VyseColors.text),
          ),
        ),
      );
}

class PillButton extends StatelessWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.icon,
    this.primary = false,
    this.onTap,
    this.expand = false,
    this.accent,
  });

  final String label;
  final IconData icon;
  final bool primary;

  final Color? accent;

  final bool expand;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    final tap = onTap ?? () => comingSoon(context, label);
    if (tvLook) {
      return primary ? TvButton(icon: icon, label: label, onTap: tap) : TvButton.outlined(icon: icon, label: label, onTap: tap);
    }
    return M3Button(icon: icon, label: label, onTap: tap, expand: expand, kind: primary ? M3Kind.filled : M3Kind.tonal);
  }

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap ?? () => comingSoon(context, label),
        builder: (context, hovered, pressed) {
          final a = primary ? accent : null;
          final fg = a != null ? (a.computeLuminance() > .3 ? Colors.black : Colors.white) : (primary ? VyseColors.onPill : VyseColors.text);
          return AnimatedScale(
            scale: pressed ? .95 : (hovered ? 1.03 : 1),
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: a != null
                    ? (hovered ? Color.lerp(a, Colors.white, .15) : a)
                    : primary
                    ? VyseColors.pill(hovered, rest: const Color(0xFFF1F1F5), lit: Colors.white)
                    : VyseColors.ink.withValues(alpha: hovered ? .2 : .1),
                border: primary ? null : Border.all(color: VyseColors.ink.withValues(alpha: .14)),
                boxShadow: primary && hovered
                    ? [BoxShadow(color: (a ?? Colors.white).withValues(alpha: a != null ? .45 : .25), blurRadius: 24)]
                    : null,
              ),
              child: Row(
                mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: fg),
                  const SizedBox(width: 8),
                  Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14)),
                ],
              ),
            ),
          );
        },
      );
}
