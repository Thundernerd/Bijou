// TV Material 3 components (androidx.tv.material3) on the D-pad engine's Pressable. Nothing here
// makes a layer, an opacity or a blur.
import 'package:flutter/material.dart';

import '../core/layout.dart' show Layout;
import '../core/tv_theme.dart';
import '../dpad/dpad_traversal.dart' show DpadRail;
import '../dpad/focus_chrome.dart' show FocusRingTarget;
import 'common.dart' show Pressable;

const _clear = Color(0x00000000);

/// [style] without its colour, so text takes the surface's (`copyWith(color: null)` keeps the colour).
TextStyle _shape(TextStyle? style, {FontWeight? fontWeight}) => TextStyle(
      fontSize: style?.fontSize,
      fontWeight: fontWeight ?? style?.fontWeight,
      height: style?.height,
      letterSpacing: style?.letterSpacing,
    );

class TvSurface extends StatelessWidget {
  const TvSurface({
    super.key,
    required this.child,
    required this.onTap,
    required this.radius,
    this.container = _clear,
    this.content,
    this.focusedContainer,
    this.focusedContent,
    this.restingBorder,
    this.scale,
    this.ring = false,
    this.padding = EdgeInsets.zero,
    this.height,
    this.width,
    this.onLongPress,
    this.onFocusChange,
    this.focusNode,
    this.autofocus = false,
    this.autofocusFallback = false,
    this.railEntry = false,
    this.focusable = true,
    this.tooltip,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius radius;
  final Color container;
  final Color? content, focusedContainer, focusedContent;

  final BorderSide? restingBorder;
  final double? scale;
  final bool ring;
  final EdgeInsets padding;
  final double? height, width;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onFocusChange;
  final FocusNode? focusNode;
  final bool autofocus, autofocusFallback, railEntry, focusable;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tv = TvTheme.maybeOf(context);
    return Pressable(
      onTap: onTap,
      onLongPress: onLongPress,
      onFocusChange: onFocusChange,
      focusNode: focusNode,
      autofocus: autofocus,
      autofocusFallback: autofocusFallback,
      railEntry: railEntry,
      focusable: focusable,
      tooltip: tooltip,
      focusScale: scale ?? tv?.surfaceScale ?? 1.1,
      focusGlow: false,
      focusColor: ring ? null : _clear,
      builder: (context, focused, pressed) {
        final fg = focused ? (focusedContent ?? scheme.onInverseSurface) : (content ?? scheme.onSurface);
        return AnimatedContainer(
          duration: TvTheme.colourChange,
          width: width,
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: focused ? (focusedContainer ?? scheme.inverseSurface) : container,
            borderRadius: radius,
            border: !focused && restingBorder != null ? Border.fromBorderSide(restingBorder!) : null,
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: fg),
            child: DefaultTextStyle.merge(style: TextStyle(color: fg), child: child),
          ),
        );
      },
    );
  }
}

class TvButton extends StatelessWidget {
  const TvButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.outlined = false,
    this.subtitle,
    this.focusNode,
    this.autofocus = false,
    this.railEntry = false,
    this.minWidth = 0,
    this.tabular = false,
  });

  const TvButton.outlined({super.key, required this.label, required this.onTap, this.icon, this.focusNode, this.autofocus = false, this.railEntry = false, this.minWidth = 0, this.tabular = false})
      : outlined = true,
        subtitle = null;

  const TvButton.wide({super.key, required this.label, required this.onTap, this.icon, required String this.subtitle, this.focusNode, this.autofocus = false, this.railEntry = false, this.minWidth = 0, this.tabular = false})
      : outlined = false;

  final String label;
  final String? subtitle;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool outlined;
  final FocusNode? focusNode;
  final bool autofocus;

  final bool railEntry;
  final double minWidth;

  /// Gives the label's digits one width each, for a label holding a count that changes, so the
  /// text doesn't jiggle as it ticks.
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final wide = subtitle != null;
    TextStyle figures(TextStyle s) => tabular ? s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]) : s;
    final h = wide ? 56.0 : 40.0;
    return TvSurface(
      onTap: onTap,
      focusNode: focusNode,
      autofocus: autofocus,
      railEntry: railEntry,
      radius: BorderRadius.circular(wide ? 12 : h / 2),
      height: h,
      scale: TvTheme.maybeOf(context)?.buttonScale,
      padding: EdgeInsets.symmetric(horizontal: wide ? 16 : (icon == null ? 20 : 16)),
      // (filled: a tonal fill at rest that turns solid under focus, as the icon buttons and chips
      // do. A light fill going a shade lighter was all focus said on Play. Opaque, so its label
      // reads the same over any backdrop.)
      container: outlined
          ? _clear
          : wide
              ? scheme.onSurface.withValues(alpha: .1)
              : Color.alphaBlend(scheme.onSurface.withValues(alpha: .16), scheme.surfaceContainerHighest),
      content: scheme.onSurface,
      focusedContainer: scheme.onSurface,
      focusedContent: scheme.onInverseSurface,
      restingBorder: outlined ? BorderSide(color: scheme.outline.withValues(alpha: .6)) : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: minWidth),
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
          if (wide)
            Flexible(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: figures(_shape(text.titleSmall))),
                Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: _shape(text.bodySmall)),
              ]),
            )
          else
            Text(label, maxLines: 1, style: figures(_shape(text.labelLarge, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}

class TvIconButton extends StatelessWidget {
  const TvIconButton({super.key, required this.icon, required this.label, required this.onTap, this.outlined = true, this.size = 40, this.focusNode});
  final IconData icon;

  final String label;
  final VoidCallback? onTap;
  final bool outlined;
  final double size;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TvSurface(
      onTap: onTap,
      focusNode: focusNode,
      tooltip: label,
      radius: BorderRadius.circular(size / 2),
      width: size,
      height: size,
      scale: TvTheme.maybeOf(context)?.buttonScale,
      container: outlined ? _clear : scheme.surfaceContainerHighest.withValues(alpha: .8),
      content: scheme.onSurface,
      focusedContainer: scheme.onSurface,
      focusedContent: scheme.onInverseSurface,
      restingBorder: outlined ? BorderSide(color: scheme.outline.withValues(alpha: .6)) : null,
      child: Center(child: Icon(icon, size: size * .5)),
    );
  }
}

/// Cards grow by 5 % on each side without anything moving: leave gaps of about 10 % of a card's
/// width (TV M3's grid: 20 dp) and as much above and below.
class TvCard extends StatelessWidget {
  const TvCard({
    super.key,
    required this.image,
    required this.onTap,
    this.title,
    this.subtitle,
    this.aspectRatio,
    this.below = true,
    this.onLongPress,
    this.label,
    this.focusNode,
    this.autofocus = false,
  });

  final Widget image;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? title, subtitle;

  final double? aspectRatio;

  final bool below;

  final String? label;
  final FocusNode? focusNode;
  final bool autofocus;

  static const radius = BorderRadius.all(Radius.circular(12));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget frame = FocusRingTarget(
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(color: scheme.surfaceContainerHigh, child: image),
      ),
    );
    if (aspectRatio != null) frame = AspectRatio(aspectRatio: aspectRatio!, child: frame);
    final words = [
      if (title != null)
        Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, strutStyle: strut(text.titleSmall), style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
      if (subtitle != null)
        Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, strutStyle: strut(text.bodySmall), style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
    ];
    return Semantics(
      label: title == null ? label : null,
      child: Pressable(
        onTap: onTap,
        onLongPress: onLongPress,
        focusNode: focusNode,
        autofocus: autofocus,
        focusScale: TvTheme.maybeOf(context)?.cardScale ?? 1.1,
        focusGlow: false,
        focusRadius: 12,
        builder: (context, focused, pressed) => words.isEmpty
            ? frame
            : below
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (aspectRatio != null) frame else Expanded(child: frame),
                    const SizedBox(height: 8),
                    ...words,
                  ])
                : Row(children: [
                    frame,
                    const SizedBox(width: 16),
                    Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: words)),
                  ]),
      ),
    );
  }

  /// A line of the words under a card, exactly as tall as [textHeight] counts it: a glyph the font
  /// lacks (a ★, a Japanese title) is drawn from a taller fallback font and grew its line past the
  /// room the row gave it.
  static StrutStyle strut(TextStyle? style) =>
      StrutStyle(fontSize: style?.fontSize ?? _lineSize, height: style?.height ?? _lineHeight, forceStrutHeight: true);

  static const _lineSize = 14.0, _lineHeight = 1.4;

  static double textHeight(BuildContext context, {bool subtitle = false}) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    // (each line rounded up: the text engine rounds a line to whole pixels, 15.96 to 16, and a row a
    // hair shorter than its text overflows)
    double line(TextStyle? s) => (scaler.scale(s?.fontSize ?? _lineSize) * (s?.height ?? _lineHeight)).ceilToDouble();
    return 8 + line(text.titleSmall) + (subtitle ? line(text.bodySmall) : 0);
  }
}

class TvListItem extends StatelessWidget {
  const TvListItem({
    super.key,
    required this.headline,
    required this.onTap,
    this.supporting,
    this.leading,
    this.trailing,
    this.selected = false,
    this.dense = false,
    this.focusNode,
    this.autofocus = false,
    this.autofocusFallback = false,
    this.content,
  });

  final String headline;
  final String? supporting;
  final Widget? leading, trailing;
  final VoidCallback? onTap;
  final bool selected, dense;
  final FocusNode? focusNode;
  final bool autofocus;

  final bool autofocusFallback;

  final Color? content;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final h = supporting == null ? (dense ? 40.0 : 48.0) : (dense ? 56.0 : 64.0);
    return TvSurface(
      onTap: onTap,
      focusNode: focusNode,
      autofocus: autofocus,
      autofocusFallback: autofocusFallback,
      radius: BorderRadius.circular(8),
      height: h,
      scale: TvTheme.maybeOf(context)?.listScale,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      container: selected ? scheme.secondaryContainer : _clear,
      content: content ?? (selected ? scheme.onSecondaryContainer : null),
      child: Row(children: [
        if (leading != null) ...[IconTheme.merge(data: const IconThemeData(size: 24), child: leading!), const SizedBox(width: 16)],
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: _shape((dense ? text.titleSmall : text.titleMedium))),
            // (the content colour, not an Opacity: that would be a layer per row at rest)
            if (supporting != null) Text(supporting!, maxLines: 1, overflow: TextOverflow.ellipsis, style: _shape(text.bodySmall)),
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: 16), trailing!],
      ]),
    );
  }
}

class TvChip extends StatelessWidget {
  const TvChip({super.key, required this.label, required this.onTap, this.selected = false, this.icon, this.focusNode, this.railEntry = false});
  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final FocusNode? focusNode;

  /// Where a DpadRail of chips is entered from across it (see FocusableWrapper.railEntry).
  final bool railEntry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TvSurface(
      onTap: onTap,
      focusNode: focusNode,
      railEntry: railEntry,
      // (TV M3's chips keep their size under focus: the light fill says it, and a long chip
      // grown by a tenth would cover its neighbours)
      scale: 1,
      radius: BorderRadius.circular(8),
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      container: selected ? scheme.secondaryContainer : _clear,
      content: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
      restingBorder: selected ? null : BorderSide(color: scheme.outline.withValues(alpha: .5)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (selected || icon != null) ...[Icon(selected ? Icons.check_rounded : icon, size: 18), const SizedBox(width: 8)],
        Text(label, style: _shape(Theme.of(context).textTheme.labelLarge)),
      ]),
    );
  }
}

class TvTabRow extends StatelessWidget {
  const TvTabRow({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    this.selectOnFocus = true,
    this.underline = false,
    this.scroll = false,
    this.startsPage = true,
  });
  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onSelect;
  final bool selectOnFocus;

  final bool underline;

  /// Scrolled sideways where the tabs don't fit, from the left of the space given.
  final bool scroll;

  /// Whether the selected tab may be where the page starts (a page with tabs in its header, beside its own sort
  /// tabs, still starts on the sorts).
  final bool startsPage;

  /// How far past the scroller's box a focused tab may draw: it grows from its middle (TvSurface's
  /// scale), and the scroller's own clip cut the first tab's left end, and every tab's top and bottom, square.
  /// Not to the right, where the page puts its next control (Filters): there the room is padding instead.
  static const growRoom = EdgeInsets.fromLTRB(16, 4, 0, 4);

  @override
  Widget build(BuildContext context) {
    final row = _row(context);
    if (!scroll) return row;
    return Align(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        clipper: const _InflatedClip(growRoom),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          // Room for the last tab's growth when scrolled to the end.
          padding: const EdgeInsets.only(right: 16),
          child: row,
        ),
      ),
    );
  }

  Widget _row(BuildContext context) => DpadRail(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < tabs.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: tvTab(context, label: tabs[i], selected: i == selected, onSelect: () => onSelect(i), selectOnFocus: selectOnFocus, underline: underline, startsPage: startsPage),
            ),
        ]),
      );
}

class _InflatedClip extends CustomClipper<Rect> {
  const _InflatedClip(this.room);
  final EdgeInsets room;

  @override
  Rect getClip(Size size) => room.inflateRect(Offset.zero & size);

  @override
  Rect getApproximateClipRect(Size size) => getClip(size);

  @override
  bool shouldReclip(_InflatedClip old) => old.room != room;
}

Widget tvTab(
  BuildContext context, {
  required String label,
  required bool selected,
  required VoidCallback onSelect,
  bool selectOnFocus = true,
  bool underline = false,
  bool startsPage = true,
}) {
  final scheme = Theme.of(context).colorScheme;
  final text = Theme.of(context).textTheme;
  return TvSurface(
    onTap: onSelect,
    onFocusChange: selectOnFocus ? (on) => on && !selected ? onSelect() : null : null,
    autofocusFallback: selected && startsPage,
    railEntry: selected,
    radius: BorderRadius.circular(20),
    height: 36,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    container: !underline && selected ? scheme.onSurface.withValues(alpha: .12) : _clear,
    content: selected ? scheme.onSurface : scheme.onSurfaceVariant,
    child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(label, style: _shape(text.titleSmall, fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
      if (underline) ...[
        const SizedBox(height: 3),
        Container(height: 2, width: 20, color: selected ? scheme.primary : _clear),
      ],
    ]),
  );
}

class TvIndicatorRow extends StatelessWidget {
  const TvIndicatorRow({super.key, required this.count, required this.index, this.onTap});
  final int count, index;

  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < count; i++)
          Pressable(
            onTap: onTap == null ? null : () => onTap!(i),
            focusable: false,
            builder: (context, hovered, _) => Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: i == index ? 1 : (hovered ? .6 : .3))),
                child: const SizedBox.square(dimension: 8),
              ),
            ),
          ),
      ]);
}

/// A function, not a widget: the rail's entries keep their own names where focus is described
/// ("_RailItem in SideRail"), as the D-pad tests read them.
Widget tvRailEntry(
  BuildContext context, {
  required VoidCallback onTap,
  required double height,
  required bool open,
  required String label,
  required Widget Function(Color color) icon,
  bool selected = false,
  FocusNode? focusNode,
}) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const pill = 40.0;
    return Pressable(
      onTap: onTap,
      focusNode: focusNode,
      focusScale: TvTheme.maybeOf(context)?.listScale ?? 1.05,
      focusGlow: false,
      focusColor: _clear,
      builder: (context, focused, pressed) {
        final fg = focused ? scheme.onInverseSurface : (selected ? scheme.onSurface : scheme.onSurfaceVariant);
        return SizedBox(
          height: height,
          child: Center(
            child: AnimatedContainer(
              duration: TvTheme.colourChange,
              height: pill,
              margin: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: focused ? scheme.inverseSurface : (selected ? scheme.secondaryContainer : _clear),
                borderRadius: BorderRadius.circular(pill / 2),
              ),
              child: Row(children: [
                SizedBox(width: Layout.railCollapsed - 24, child: Center(child: icon(fg))),
                Expanded(
                  child: AnimatedOpacity(
                    opacity: open ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleMedium?.copyWith(color: fg, fontWeight: selected ? FontWeight.w600 : FontWeight.w500),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );
}
