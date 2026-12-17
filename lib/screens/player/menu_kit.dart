import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/lean.dart';
import '../../dpad/dpad_traversal.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../widgets/common.dart';
import 'tv_menus.dart';

abstract final class MenuInk {
  static const title = Color(0xFFF8F8FB);
  static const body = Color(0xE0FFFFFF);
  static const dim = Color(0xA3FFFFFF);
  static const faint = Color(0x66FFFFFF);
  static const hair = Color(0x14FFFFFF);
  static const hover = Color(0x12FFFFFF);

  /// Quick to arrive, slow to settle.
  static const ease = Cubic(.22, 1, .36, 1);
}

bool shortMenus(BuildContext context) => MediaQuery.sizeOf(context).height < 520;

bool get tvMenus => PlatformDetector.isTV();

bool tightMenus(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width < 640 || s.height < 520;
}

class MenuSlide extends StatefulWidget {
  const MenuSlide({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<MenuSlide> createState() => _MenuSlideState();
}

class _MenuSlideState extends State<MenuSlide> {
  double _way = 1;

  @override
  void didUpdateWidget(MenuSlide old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _way = widget.index > old.index ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 280),
    switchInCurve: MenuInk.ease,
    switchOutCurve: Curves.easeOut,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.hardEdge,
      children: [
        for (final p in previous) Positioned(top: 0, left: 0, right: 0, child: p),
        ?current,
      ],
    ),
    transitionBuilder: (child, a) {
      final arriving = child.key == ValueKey(widget.index);
      return FadeTransition(
        opacity: a,
        child: SlideTransition(position: Tween(begin: Offset(.06 * _way * (arriving ? 1 : -1), 0), end: Offset.zero).animate(a), child: child),
      );
    },
    child: KeyedSubtree(key: ValueKey(widget.index), child: widget.child),
  );
}

class Rise extends StatelessWidget {
  const Rise({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = math.min(index, 8) * 22.0;
    final total = 320 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total.round()),
      curve: Interval(delay / total, 1, curve: MenuInk.ease),
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - v) * 10), child: child),
      ),
      child: child,
    );
  }
}

class MenuScroll extends StatelessWidget {
  const MenuScroll({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(8, 6, 8, 12)});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => EdgeFade(
    shader: (r) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Color(0x00FFFFFF), Colors.white, Colors.white, Color(0x00FFFFFF)],
      stops: [0, math.min(.2, 8 / r.height), math.max(.8, 1 - 20 / r.height), 1],
    ).createShader(r),
    child: SingleChildScrollView(
      padding: padding,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );
}

class MenuSegments<T> extends StatelessWidget {
  const MenuSegments({super.key, required this.value, required this.options, required this.onChanged, this.height = 40, this.fontSize = 13, this.start = false});

  /// With a D-pad the menu opens on the selected tab, unless that tab has a current choice to open on.
  final bool start;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final double height;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final at = options.indexWhere((o) => o.$1 == value);
    final radius = height * .34;
    final base = DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, c) {
        final each = c.maxWidth / options.length;
        return Container(
          height: height,
          decoration: BoxDecoration(color: const Color(0x12FFFFFF), borderRadius: BorderRadius.circular(radius)),
          child: Stack(
            children: [
              if (at >= 0)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 360),
                  curve: MenuInk.ease,
                  left: at * each + 3,
                  width: each - 6,
                  top: 3,
                  bottom: 3,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius - 3),
                      color: const Color(0x30FFFFFF),
                      border: Border.all(color: const Color(0x14FFFFFF)),
                      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 10, offset: Offset(0, 3))],
                    ),
                  ),
                ),
              DpadRail(
                child: Row(
                  children: [
                    for (final (v, label) in options)
                      Expanded(
                        child: Pressable(
                          onTap: () => onChanged(v),
                          autofocusFallback: start && v == value,
                          builder: (context, hovered, _) => Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 200),
                              style: base.merge(
                                TextStyle(
                                  fontSize: fontSize,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -.1,
                                  color: v == value ? Colors.white : (hovered ? MenuInk.body : MenuInk.dim),
                                ),
                              ),
                              child: Text(label, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

void stepRightSoon(State state) => WidgetsBinding.instance.addPostFrameCallback((_) {
  if (!state.mounted || InputModeTracker.currentMode != InputMode.keyboard) return;
  FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.right);
});

class MenuCaption extends StatelessWidget {
  const MenuCaption(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
    child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.3, color: MenuInk.dim)),
  );
}

class MenuTag extends StatelessWidget {
  const MenuTag(this.text, {super.key, this.strong = false});
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
    decoration: BoxDecoration(
      color: strong ? VyseColors.accent.withValues(alpha: .17) : const Color(0x17FFFFFF),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700, letterSpacing: .1, color: strong ? VyseColors.accent : MenuInk.dim),
    ),
  );
}

class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.title,
    this.detail,
    this.tags = const [],
    this.selected = false,
    this.live = false,
    this.chevron = false,
    this.value,
    this.leading,
    this.onTap,
    this.titleLines = 1,
    this.detailLines = 1,
    this.start,
    this.entry = false,
    this.trailing,
  });
  final String title;

  final bool entry;

  final Widget? trailing;
  final String? detail;
  final List<Widget> tags;
  final bool selected;

  final bool? start;
  final bool live; // playing right now: moving bars, not a tick
  final bool chevron;
  final String? value;
  final Widget? leading;
  final VoidCallback? onTap;
  final int titleLines;
  final int detailLines;

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    final short = shortMenus(context);
    final inline = short && detail != null && detail!.isNotEmpty;
    final base = DefaultTextStyle.of(context).style;
    return Pressable(
      onTap: onTap,
      autofocus: (start ?? selected) && (TvMenuScope.maybeOf(context)?.start ?? true),
      railEntry: entry,
      builder: (context, hovered, pressed) => AnimatedScale(
        scale: pressed ? .985 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: MenuInk.ease,
          margin: const EdgeInsets.symmetric(vertical: 1),
          padding: EdgeInsets.fromLTRB(hovered && !selected ? 16 : 13, short ? 10 : (tight ? 9 : 11), 12, short ? 10 : (tight ? 9 : 11)),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            color: selected ? null : (hovered ? MenuInk.hover : const Color(0x00FFFFFF)),
            gradient: selected
                ? LinearGradient(
                    colors: [VyseColors.accent.withValues(alpha: .24), VyseColors.accent.withValues(alpha: .09), VyseColors.accent.withValues(alpha: .02)],
                    stops: const [0, .6, 1],
                  )
                : null,
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 11)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 180),
                      style: base.merge(
                        TextStyle(
                          fontSize: tight ? 14 : 14.5,
                          height: 1.28,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                          letterSpacing: -.15,
                          color: selected || hovered ? Colors.white : MenuInk.body,
                        ),
                      ),
                      child: inline
                          ? Text.rich(
                              TextSpan(
                                text: title,
                                children: [
                                  TextSpan(
                                    text: '    $detail',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w400, letterSpacing: 0, color: selected ? MenuInk.body : MenuInk.dim),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : Text(title, maxLines: short ? 1 : titleLines, overflow: TextOverflow.ellipsis),
                    ),
                    if (!inline && detail != null && detail!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          detail!,
                          maxLines: detailLines,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: tight ? 11.5 : 12, height: 1.3, color: selected ? MenuInk.body : MenuInk.dim),
                        ),
                      ),
                    if (tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Wrap(spacing: 5, runSpacing: 4, children: tags),
                      ),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: tight ? 11.5 : 12.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? MenuInk.title : MenuInk.dim,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
              if (selected || chevron)
                SizedBox(
                  width: 32,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: chevron
                        ? Icon(Icons.chevron_right_rounded, size: 21, color: selected ? VyseColors.accent : MenuInk.faint)
                        : (live ? const LiveBars() : Icon(Icons.check_rounded, size: 19, color: VyseColors.accent)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class LiveBars extends StatefulWidget {
  const LiveBars({super.key, this.color, this.height = 14});

  final Color? color;
  final double height;

  @override
  State<LiveBars> createState() => _LiveBarsState();
}

class _LiveBarsState extends State<LiveBars> with SingleTickerProviderStateMixin {
  late final _t = Lean.loop(AnimationController(vsync: this, duration: const Duration(milliseconds: 1800)));

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size(widget.height * 1.1, widget.height), painter: _Bars(_t, widget.color ?? VyseColors.accent)),
  );
}

class _Bars extends CustomPainter {
  _Bars(this.t, this.color) : super(repaint: t);
  final Animation<double> t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 4.6;
    final paint = Paint()..color = color;
    for (var i = 0; i < 3; i++) {
      final a = t.value * math.pi * 2;
      final v = .5 + .28 * math.sin(a * 2 + i * 2.1) + .22 * math.sin(a * 3 + i * 1.3);
      final h = size.height * (.26 + .74 * v.clamp(0.0, 1.0));
      final x = i * w * 1.8;
      canvas.drawRRect(RRect.fromLTRBR(x, size.height - h, x + w, size.height, Radius.circular(w / 2)), paint);
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.color != color;
}

class MenuOnward extends StatelessWidget {
  const MenuOnward({super.key, required this.title, required this.detail, required this.onTap});
  final String title;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .985 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: EdgeInsets.symmetric(vertical: shortMenus(context) ? 2 : 3),
        padding: shortMenus(context) ? const EdgeInsets.fromLTRB(13, 9, 12, 9) : const EdgeInsets.fromLTRB(13, 11, 12, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: Colors.white.withValues(alpha: hovered ? .13 : .07),
          border: Border.all(color: MenuInk.hair),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.28, fontWeight: FontWeight.w700, letterSpacing: -.15, color: MenuInk.title)),
                  if (!shortMenus(context)) ...[
                    const SizedBox(height: 2),
                    Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, height: 1.3, color: MenuInk.dim)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedSlide(
              offset: Offset(hovered ? .16 : 0, 0),
              duration: const Duration(milliseconds: 220),
              curve: MenuInk.ease,
              child: Icon(Icons.arrow_forward_rounded, size: 19, color: VyseColors.accent),
            ),
          ],
        ),
      ),
    ),
  );
}

class MenuToggle extends StatelessWidget {
  const MenuToggle({super.key, required this.title, this.detail, required this.value, required this.onChanged, this.detailLines = 1});
  final String title;
  final String? detail;
  final int detailLines;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) =>
      MenuRow(title: title, detail: detail, detailLines: detailLines, value: value ? 'On' : 'Off', selected: value, start: false, onTap: () => onChanged(!value));
}

class MenuStepper extends StatelessWidget {
  const MenuStepper({super.key, required this.title, this.detail, required this.label, required this.onMinus, required this.onPlus, this.onReset, this.changed = false});
  final String title;
  final String? detail;
  final String label;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback? onReset;
  final bool changed; // away from its default: lit

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(13, tight ? 6 : 8, 6, tight ? 6 : 8),
      child: Row(
        children: [
          Expanded(child: _MenuLabel(title: title, detail: detail)),
          _StepButton(icon: Icons.remove_rounded, onTap: onMinus),
          Pressable(
            onTap: onReset,
            builder: (context, hovered, _) => SizedBox(
              width: tight ? 76 : 86,
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                style: TextStyle(
                  fontSize: tight ? 12.5 : 13.5,
                  fontWeight: FontWeight.w700,
                  color: changed ? VyseColors.accent : (hovered ? MenuInk.title : MenuInk.body),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          _StepButton(icon: Icons.add_rounded, onTap: onPlus),
        ],
      ),
    );
  }
}

class MenuChoice<T> extends StatelessWidget {
  const MenuChoice({super.key, required this.title, this.detail, required this.value, required this.options, required this.onChanged});
  final String title;
  final String? detail;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(13, tight ? 6 : 8, 8, tight ? 8 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _MenuLabel(title: title, detail: detail),
          const SizedBox(height: 8),
          MenuSegments<T>(value: value, height: tight ? 32 : 34, fontSize: 12, options: options, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({required this.title, this.detail});
  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: tight ? 14 : 14.5, height: 1.28, fontWeight: FontWeight.w600, letterSpacing: -.15, color: MenuInk.body),
        ),
        if (detail != null && detail!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(detail!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: tight ? 11.5 : 12, height: 1.3, color: MenuInk.dim)),
          ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 34,
      height: 34,
      decoration: BoxDecoration(shape: BoxShape.circle, color: pressed ? const Color(0x30FFFFFF) : (hovered ? const Color(0x22FFFFFF) : const Color(0x12FFFFFF))),
      child: Icon(icon, size: 18, color: hovered ? Colors.white : MenuInk.body),
    ),
  );
}
