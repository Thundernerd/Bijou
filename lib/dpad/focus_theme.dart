// From upstream (lib/focus/focus_theme.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'package:flutter/material.dart';
import '../core/accent.dart';
import '../core/tv_theme.dart';
import '../core/platform/device_performance.dart';
import '../core/platform/platform_detector.dart';
import '../core/platform/tizen_tv.dart' show LinuxTv;

class FocusTheme {
  FocusTheme._();

  static const double focusScale = 1.02;
  static const double fullCardFocusScale = 1.03;

  /// Larger than the card scale, which is imperceptible on a 40px control.
  static const double playerControlFocusScale = 1.12;
  static const double focusBorderWidth = 2;

  /// LG and Samsung lay the app out at 1920x1080 (Android TV at 960x540), so the ring is boosted to look
  /// as thick from the sofa.
  static double get ringBoost {
    if (!LinuxTv.isTv) return 1;
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final ratio = views.isEmpty ? 2.0 : views.first.devicePixelRatio;
    return ratio > 0 ? (2 / ratio).clamp(1.0, 2.0).toDouble() : 1;
  }

  /// Outside the text: drawn inside its edge, the ring cuts through the first and last letters.
  static const EdgeInsets textLinkInset = EdgeInsets.symmetric(horizontal: -5, vertical: -2);
  static const double defaultBorderRadius = 8.0;
  static const double focusGlowInnerBlurRadius = 12;
  static const double focusGlowOuterBlurRadius = 26;
  static const double focusGlowSpreadRadius = 1;

  static Color getFocusBorderColor(BuildContext context) {
    return TvTheme.maybeOf(context)?.border ?? accentOf(context);
  }

  /// VyseTV: an activated toggle is filled with the accent, the ring's own colour, so the usual ring
  /// vanishes on it. There the ring takes the text colour and stands just outside the fill.
  static Color activatedRingColor(BuildContext context) => Theme.of(context).colorScheme.onSurface;

  /// VyseTV: outside the fill with a hair of gap, so the ring frames the track instead of overprinting it.
  static const EdgeInsets activatedRingInset = EdgeInsets.all(-4);

  static Duration getAnimationDuration(BuildContext context) {
    // Each animation frame re-rasterizes the focused card.
    if (DevicePerformance.isReduced) return Duration.zero;
    return const Duration(milliseconds: 150);
  }

  /// Apple TV keeps ~500ms to match the native Siri Remote glide (#2006); D-pad platforms use ~Leanback's
  /// per-step timing, since a 500ms glide trails the focus border and reads as input lag.
  static Duration navigationScrollDuration() =>
      PlatformDetector.isAppleTV() ? const Duration(milliseconds: 500) : const Duration(milliseconds: 150);

  static BoxDecoration focusDecoration(
    BuildContext context, {
    required bool isFocused,
    double borderRadius = defaultBorderRadius,
    BorderRadius? radii,
    double borderStrokeAlign = BorderSide.strokeAlignInside,
    Color? color,
  }) {
    final focusColor = color ?? getFocusBorderColor(context);

    return BoxDecoration(
      borderRadius: radii ?? BorderRadius.circular(borderRadius),
      border: Border.all(
        color: isFocused ? focusColor : Colors.transparent,
        width: focusBorderWidth * ringBoost,
        strokeAlign: borderStrokeAlign,
      ),
    );
  }

  /// Painted by [FocusGlowOverlay] in the root overlay; an in-tree shadow is occluded by later-painted neighbours.
  static List<BoxShadow> focusGlowShadows(Color color) {
    return [
      BoxShadow(
        color: color.withValues(alpha: 0.42),
        blurRadius: focusGlowInnerBlurRadius,
        spreadRadius: focusGlowSpreadRadius,
      ),
      BoxShadow(color: color.withValues(alpha: 0.22), blurRadius: focusGlowOuterBlurRadius),
    ];
  }

  static double get focusGlowExtent => focusGlowOuterBlurRadius * 2 + focusGlowSpreadRadius;

  static const Color onMediaFocusFill = Color(0x33FFFFFF);

  /// The fill derives from `onSurface` so it reads on light themes too (#2929).
  static BoxDecoration focusBackgroundDecoration(
    BuildContext context, {
    required bool isFocused,
    double borderRadius = defaultBorderRadius,
    BorderRadius? radii,
    Color? color,
  }) {
    return BoxDecoration(
      borderRadius: radii ?? BorderRadius.circular(borderRadius),
      color: isFocused ? color ?? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2) : Colors.transparent,
    );
  }
}
