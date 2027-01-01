import 'package:flutter/material.dart';

import '../../core/lean.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show TvTheme;
import '../../data/sync_now.dart';
import '../../widgets/common.dart';
import '../../widgets/tv.dart' show TvButton;

/// Sync now, for a page's header: nothing at all when no sync is set up, else the button and a [gap]
/// after it (so the space to its neighbour comes and goes with it).
class SyncNowButton extends StatelessWidget {
  const SyncNowButton({super.key, required this.compact, this.tv = false, this.gap = 10});

  /// Icon only (phones), with its name as the tooltip.
  final bool compact;

  /// A TV's outlined button, as in its browse headers.
  final bool tv;
  final double gap;

  static const _idle = 'Sync now', _busy = 'Syncing…';

  static Future<void> _press(BuildContext context) async {
    final r = await SyncNow.run();
    final text = r?.message;
    if (r == null || text == null) return;
    // (the page may be gone by now: the toast still shows, once)
    final c = context.mounted ? context : rootNavigatorKey.currentContext;
    if (c == null || !c.mounted) return;
    showToast(c, Text(text), icon: r.icon, stay: r.failed ? const Duration(seconds: 4) : null);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: SyncNow.changes,
    builder: (context, _) {
      if (!SyncNow.available) return const SizedBox.shrink();
      final running = SyncNow.running.value;
      // (onTap is never null, even while syncing: a null one would take D-pad focus off it)
      final Widget button = tv
          ? TvButton.outlined(icon: Icons.sync_rounded, label: running ? _busy : _idle, minWidth: 104, onTap: () => _press(context))
          : _Pill(running: running, compact: compact, onTap: () => _press(context));
      return Row(mainAxisSize: MainAxisSize.min, children: [button, if (gap > 0) SizedBox(width: gap)]);
    },
  );
}

class _Pill extends StatelessWidget {
  const _Pill({required this.running, required this.compact, required this.onTap});
  final bool running;
  final bool compact;
  final VoidCallback onTap;

  static double _labelWidth(BuildContext context, TextStyle style) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    var w = 0.0;
    for (final s in const [SyncNowButton._idle, SyncNowButton._busy]) {
      final p = TextPainter(
        text: TextSpan(text: s, style: base),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      if (p.width > w) w = p.width;
      p.dispose();
    }
    return w.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800);
    return Pressable(
      tooltip: running ? SyncNowButton._busy : SyncNowButton._idle,
      onTap: onTap,
      builder: (context, hovered, pressed) => AnimatedScale(
        scale: pressed ? .96 : 1,
        duration: TvTheme.colourChange,
        child: AnimatedContainer(
          duration: TvTheme.colourChange,
          padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 18, vertical: compact ? 9 : 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: VyseColors.ink.withValues(alpha: hovered ? .14 : .07),
            border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? .16 : .06)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            _Spin(on: running, child: Icon(Icons.sync_rounded, size: 18, color: VyseColors.text)),
            if (!compact) ...[
              const SizedBox(width: 8),
              // as wide as the wider of its two labels, so the header doesn't shift between them
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: _labelWidth(context, style)),
                child: Text(running ? SyncNowButton._busy : SyncNowButton._idle, style: style.copyWith(color: VyseColors.text)),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Turns its child once every 1.2 s while [on], unless motion is kept down (Lean, reduce motion).
class _Spin extends StatefulWidget {
  const _Spin({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  // made the first time it spins, so a button at rest has no ticker at all
  AnimationController? _turn;

  bool get _spinning => widget.on && !Lean.on && !MediaQuery.disableAnimationsOf(context);

  void _follow() {
    if (_spinning) {
      final t = _turn ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));
      if (!t.isAnimating) {
        t
          ..value = 0
          ..repeat();
      }
    } else {
      _turn?.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(_Spin old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _turn?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final turn = _turn;
    if (!_spinning || turn == null) return widget.child;
    return RepaintBoundary(child: RotationTransition(turns: turn, child: widget.child));
  }
}
