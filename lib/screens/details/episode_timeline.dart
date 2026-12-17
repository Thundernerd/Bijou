import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/lean.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../data/catalog/episode_source.dart';
import '../../widgets/common.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import '../../widgets/tv.dart' show TvIconButton;
import '../../widgets/watched_marks.dart';

class EpisodeTimeline extends StatefulWidget {
  const EpisodeTimeline({super.key, required this.episodes, required this.picked, required this.onPick, this.offset = 0, int? slots, this.shift = 0, this.seen = const {}})
    : slots = slots ?? episodes.length;

  final Set<int> seen;

  /// [picked] and [onPick] use season indexes, so the chosen episode may sit outside the window.
  final List<Episode> episodes;
  final int offset;
  final int picked;
  final ValueChanged<int> onPick;

  /// During a glide one extra episode is in [episodes], sliding in from the edge.
  final int slots;
  final double shift;

  @override
  State<EpisodeTimeline> createState() => EpisodeTimelineState();
}

class EpisodeTimelineState extends State<EpisodeTimeline> {
  int? _hover;

  int _at(double x, double w) {
    final n = widget.episodes.length, slots = widget.slots;
    if (n == 1 || slots <= 1) return widget.offset;
    return widget.offset + ((x - _pad) / (w - _pad * 2) * (slots - 1) + widget.shift).round().clamp(0, n - 1);
  }

  static const _pad = 14.0;

  static double _edgeFade(double x, double w, int slots) {
    final step = slots <= 1 ? w : (w - _pad * 2) / (slots - 1);
    final out = x < _pad ? _pad - x : (x > w - _pad ? x - (w - _pad) : 0.0);
    return (1 - out / step).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final eps = widget.episodes;
    final n = eps.length;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final slots = widget.slots, shift = widget.shift;
        double xOf(int i) => n == 1 || slots <= 1 ? w / 2 : _pad + (w - _pad * 2) * (i - shift) / (slots - 1);
        final rel = widget.picked - widget.offset; // may be outside 0..n-1
        final fillTo = (rel < 0 ? _pad : (rel >= n ? w - _pad : xOf(rel))).clamp(_pad, w - _pad);
        final hover = _hover == null ? null : _hover! - widget.offset;
        final dense = (w - _pad * 2) / math.max(1, slots - 1) < 26;

        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onHover: (e) => setState(() => _hover = _at(e.localPosition.dx, w)),
          onExit: (_) => setState(() => _hover = null),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => widget.onPick(_at(d.localPosition.dx, w)),
            onHorizontalDragStart: (d) => widget.onPick(_at(d.localPosition.dx, w)),
            onHorizontalDragUpdate: (d) {
              final i = _at(d.localPosition.dx, w);
              setState(() => _hover = i);
              widget.onPick(i);
            },
            onHorizontalDragEnd: (_) => setState(() => _hover = null),
            child: SizedBox(
              height: 92,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: _pad,
                    right: _pad,
                    top: 55,
                    child: Container(height: 2, color: VyseColors.ink.withValues(alpha: .1)),
                  ),
                  AnimatedPositioned(
                    duration: Lean.time(const Duration(milliseconds: 260)),
                    curve: Curves.easeOutCubic,
                    left: _pad,
                    width: math.max(0, fillTo - _pad),
                    top: 55,
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: [VyseColors.accent.withValues(alpha: .2), VyseColors.accent]),
                      ),
                    ),
                  ),
                  for (var i = 0; i < n; i++)
                    if (_edgeFade(xOf(i), w, slots) > 0)
                      Positioned(
                        left: xOf(i) - 14,
                        top: 42,
                        width: 28,
                        height: 50,
                        child: Opacity(
                          opacity: _edgeFade(xOf(i), w, slots),
                          child: _Stop(
                            number: eps[i].shownNumber,
                            picked: i == rel,
                            passed: i < rel,
                            hovered: i == hover,
                            upcoming: eps[i].upcoming,
                            seen: widget.seen.contains(eps[i].shownNumber),
                            showNumber: !dense || i == rel || i == hover || i == 0 || i == n - 1,
                          ),
                        ),
                      ),
                  if (hover != null && hover >= 0 && hover < n && hover != rel)
                    Positioned(
                      left: (xOf(hover) - 110).clamp(0.0, math.max(0.0, w - 220)),
                      top: -6,
                      width: 220,
                      child: IgnorePointer(child: _HoverCard(episode: eps[hover])),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class EpisodeRangeBar extends StatelessWidget {
  const EpisodeRangeBar({
    super.key,
    required this.total,
    required this.start,
    required this.size,
    required this.picked,
    required this.goto,
    required this.onMove,
    required this.onStep,
    required this.onJump,
  });
  final int total;
  final int start;
  final int size;
  final int picked;
  final TextEditingController goto;
  final ValueChanged<int> onMove;
  final ValueChanged<int> onStep;
  final ValueChanged<int> onJump;

  int _clamp(int v) => v.clamp(0, total - size);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(
            'EPISODES ${start + 1}–${start + size}',
            // Tabular, so the label holds still as the window moves.
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              color: VyseColors.accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 8),
          Text('of $total', style: TextStyle(fontSize: 12, color: VyseColors.textFaint, fontFeatures: const [FontFeature.tabularFigures()])),
          const Spacer(),
          _JumpBox(controller: goto, total: total, onJump: onJump),
          const SizedBox(width: 6),
          _StepButton(icon: Icons.chevron_left_rounded, label: 'Previous episodes', onTap: start == 0 ? null : () => onStep(_clamp(start - size))),
          const SizedBox(width: 4),
          _StepButton(
            icon: Icons.chevron_right_rounded,
            label: 'Next episodes',
            onTap: start + size >= total ? null : () => onStep(_clamp(start + size)),
          ),
        ],
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          final unit = w / total;
          final winW = math.max(28.0, size * unit);
          final winX = (start * unit).clamp(0.0, w - winW);
          void moveTo(double x) => onMove(_clamp((x / w * total - size / 2).round()));
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => moveTo(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => moveTo(d.localPosition.dx),
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: SizedBox(
                height: 22,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 8,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .07), borderRadius: BorderRadius.circular(3)),
                      ),
                    ),
                    Positioned(
                      left: (picked * unit).clamp(0.0, w - 2),
                      top: 6,
                      child: Container(width: 2, height: 10, color: VyseColors.text),
                    ),
                    AnimatedPositioned(
                      duration: Lean.time(const Duration(milliseconds: 140)),
                      curve: Curves.easeOutCubic,
                      left: winX,
                      width: winW,
                      top: 2,
                      height: 18,
                      child: Container(
                        decoration: BoxDecoration(
                          color: VyseColors.accent.withValues(alpha: .22),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: VyseColors.accent.withValues(alpha: .85), width: 1.2),
                          boxShadow: [BoxShadow(color: VyseColors.accent.withValues(alpha: .35), blurRadius: 12)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ],
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => tvLook
      ? TvIconButton(icon: icon, label: label, onTap: onTap)
      : Pressable(
    onTap: onTap,
    tooltip: label,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: onTap == null ? Colors.transparent : VyseColors.ink.withValues(alpha: hovered ? .16 : .07),
      ),
      child: Icon(icon, size: 18, color: onTap == null ? VyseColors.textFaint : VyseColors.text),
    ),
  );
}

class _JumpBox extends StatelessWidget {
  const _JumpBox({required this.controller, required this.total, required this.onJump});
  final TextEditingController controller;
  final int total;
  final ValueChanged<int> onJump;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 84,
    height: 28,
    child: TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textInputAction: TextInputAction.go,
      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
      cursorColor: VyseColors.accent,
      onSubmitted: (v) {
        final k = int.tryParse(v);
        if (k != null && k >= 1 && k <= total) onJump(k - 1);
        controller.clear();
      },
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Go to #',
        hintStyle: TextStyle(fontSize: 12, color: VyseColors.textFaint),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        filled: true,
        fillColor: VyseColors.ink.withValues(alpha: .06),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: VyseColors.accent),
        ),
      ),
    ),
  );
}

class _Stop extends StatelessWidget {
  const _Stop({
    required this.number,
    required this.picked,
    required this.passed,
    required this.hovered,
    required this.upcoming,
    required this.showNumber,
    this.seen = false,
  });
  final int number;
  final bool picked;
  final bool passed;
  final bool hovered;
  final bool upcoming;
  final bool showNumber;
  final bool seen;

  @override
  Widget build(BuildContext context) {
    final size = picked ? 16.0 : (hovered ? 12.0 : 8.0);
    return Column(
      children: [
        SizedBox(
          height: 26,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutBack,
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: picked
                    ? VyseColors.accent
                    : upcoming
                        ? Colors.transparent
                        : seen
                            ? watchedGreen.withValues(alpha: hovered ? 1 : .8)
                            : (passed ? VyseColors.accent.withValues(alpha: .55) : VyseColors.ink.withValues(alpha: hovered ? .9 : .35)),
                border: upcoming && !picked ? Border.all(color: VyseColors.ink.withValues(alpha: .4), width: 1.5) : null,
                boxShadow: picked ? [BoxShadow(color: VyseColors.accent.withValues(alpha: .7), blurRadius: 14)] : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        AnimatedOpacity(
          opacity: showNumber ? 1 : 0,
          duration: Lean.time(const Duration(milliseconds: 150)),
          child: Text(
            '$number',
            style: TextStyle(
              fontSize: 12,
              fontWeight: picked ? FontWeight.w800 : FontWeight.w600,
              color: picked ? VyseColors.text : VyseColors.textFaint,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _HoverCard extends StatelessWidget {
  const _HoverCard({required this.episode});
  final Episode episode;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: const Color(0xF2141729),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: VyseColors.ink.withValues(alpha: .1)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 18, offset: const Offset(0, 8))],
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: SizedBox(
            width: 56,
            height: 32,
            child: episode.stillUrl() == null
                ? ColoredBox(color: VyseColors.surfaceHi)
                : CachedNetworkImage(
                    imageUrl: episode.stillUrl()!,
                    httpHeaders: NetImage.effectiveHeaders(episode.stillUrl()!),
                    fit: BoxFit.cover,
                    memCacheWidth: NetImage.decodeWidthFor(context, 56),
                    fadeInDuration: Duration.zero,
                  ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Episode ${episode.shownNumber}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
              Text(
                episode.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
