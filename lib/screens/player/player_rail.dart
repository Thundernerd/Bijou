import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../dpad/dpad_seek.dart';
import '../../dpad/focus_theme.dart' show FocusTheme;
import '../../dpad/focusable_wrapper.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../data/playback/intro_db.dart' show Segment;
import '../../data/playback/seek_thumbs.dart';

@immutable
class PlayerChapter {
  const PlayerChapter(this.start, this.title);
  final Duration start;
  final String title;
}

String formatTime(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  return '$m:${s.toString().padLeft(2, '0')}';
}

PlayerChapter? _chapterAt(List<PlayerChapter> chapters, Duration at) {
  PlayerChapter? now;
  for (final c in chapters) {
    if (c.start > at) break;
    now = c;
  }
  return now;
}

class RailCaption extends StatelessWidget {
  const RailCaption({super.key, required this.position, required this.duration, this.chapters = const [], this.rate = 1});
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final List<PlayerChapter> chapters;
  final double rate;

  static const _time = TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]);
  static const _dim = TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Color(0x99FFFFFF), fontFeatures: [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([position, duration]),
    builder: (context, _) {
      final p = position.value, d = duration.value;
      final chapter = _chapterAt(chapters, p);
      final left = d - p;
      final ends = d > Duration.zero ? DateTime.now().add(left * (1 / (rate <= 0 ? 1 : rate))) : null;
      return Row(
        children: [
          Expanded(
            child: Text(
              chapter?.title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xCCFFFFFF)),
            ),
          ),
          const SizedBox(width: 12),
          Text(formatTime(p), style: _time),
          Text('  /  ${formatTime(d)}', style: _dim),
          if (ends != null) Text('   ·   ends ${TimeOfDay.fromDateTime(ends).format(context)}', style: _dim),
        ],
      );
    },
  );
}

class PlayerRail extends StatefulWidget {
  const PlayerRail({
    super.key,
    required this.position,
    required this.duration,
    required this.buffered,
    required this.onSeek,
    this.chapters = const [],
    this.marks = const [],
    this.thumbs,
    this.seekSeconds = 10,
  });

  final int seekSeconds;
  final SeekThumbTrack? thumbs;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final ValueListenable<Duration> buffered;
  final ValueChanged<Duration> onSeek;
  final List<PlayerChapter> chapters;
  final List<Segment> marks; // intro, recap, credits

  @override
  State<PlayerRail> createState() => _PlayerRailState();
}

class _PlayerRailState extends State<PlayerRail> with SingleTickerProviderStateMixin {
  late final _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 140));
  double? _hover; // 0..1 under the pointer
  double? _drag; // 0..1 while held

  @override
  void dispose() {
    _keys.dispose();
    _grow.dispose();
    super.dispose();
  }

  void _set({double? hover, double? drag, bool clearHover = false, bool clearDrag = false}) {
    setState(() {
      if (hover != null || clearHover) _hover = hover;
      if (drag != null || clearDrag) _drag = drag;
    });
    (_hover != null || _drag != null || _focusShown) ? _grow.forward() : _grow.reverse();
  }

  bool _focused = false;
  bool get _focusShown => _focused && InputModeTracker.currentMode == InputMode.keyboard;
  late final _keys = DpadSeekKeys(
    position: () => widget.position.value,
    duration: () => widget.duration.value,
    onSeek: (to) => widget.onSeek(to),
    stepSeconds: () => widget.seekSeconds,
    onChanged: () {
      if (mounted) setState(() {});
    },
  );

  void _onFocus(bool focused) {
    _focused = focused;
    if (!focused) _keys.reset();
    _set();
  }

  void _seekTo(double f) {
    final total = widget.duration.value;
    if (total > Duration.zero) widget.onSeek(total * f);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final w = c.maxWidth;
      double at(double dx) => (dx / w).clamp(0.0, 1.0);
      final total = widget.duration.value;
      final here = total > Duration.zero && _focusShown ? ((_keys.target ?? widget.position.value).inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0) : null;
      final shown = _drag ?? _hover ?? here;
      final time = shown == null ? null : total * shown;
      final chapter = time == null ? null : _chapterAt(widget.chapters, time);
      // With a D-pad no ring round the whole bar: the moving dot shows focus, ringed (see _RailPainter).
      return FocusableWrapper(
        onKeyEvent: _keys.handle,
        onFocusChange: _onFocus,
        disableScale: true,
        focusColor: const Color(0x00000000),
        borderRadius: 8,
        focusInset: const EdgeInsets.symmetric(horizontal: -8, vertical: 1),
        child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onHover: (e) => _set(hover: at(e.localPosition.dx)),
        onExit: (_) => _set(clearHover: true),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (e) => _seekTo(at(e.localPosition.dx)),
          onHorizontalDragStart: (e) => _set(drag: at(e.localPosition.dx)),
          onHorizontalDragUpdate: (e) => _set(drag: at(e.localPosition.dx)),
          onHorizontalDragEnd: (_) {
            final f = _drag;
            _set(clearDrag: true);
            if (f != null) _seekTo(f);
          },
          onHorizontalDragCancel: () => _set(clearDrag: true),
          child: SizedBox(
            height: 22,
            width: w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _RailPainter(
                        position: widget.position,
                        duration: widget.duration,
                        buffered: widget.buffered,
                        grow: _grow,
                        chapters: widget.chapters,
                        marks: widget.marks,
                        drag: _drag,
                        focused: _focusShown,
                        ring: FocusTheme.getFocusBorderColor(context),
                        target: _focusShown && _keys.target != null && total > Duration.zero ? _keys.target!.inMilliseconds / total.inMilliseconds : null,
                      ),
                    ),
                  ),
                ),
                if (time != null && total > Duration.zero)
                  Positioned(
                    bottom: 26,
                    left: (shown! * w - 90).clamp(0.0, math.max(0.0, w - 180)),
                    width: 180,
                    child: IgnorePointer(
                      child: Center(
                        child: _RailBubble(time: time, chapter: chapter?.title, thumbs: widget.thumbs),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        ),
      );
    },
  );
}

class _RailBubble extends StatelessWidget {
  const _RailBubble({required this.time, this.chapter, this.thumbs});
  final Duration time;
  final String? chapter;
  final SeekThumbTrack? thumbs;

  @override
  Widget build(BuildContext context) {
    final cue = thumbs?.at(time);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xF20E1020),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: VyseDark.stroke),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (cue != null) ...[
            _SeekThumbFrame(track: thumbs!, cue: cue),
            const SizedBox(height: 6),
          ],
          Text(
            formatTime(time),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (chapter != null && chapter!.isNotEmpty)
            Text(
              chapter!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: VyseDark.textDim),
            ),
        ],
      ),
    );
  }
}

class _SeekThumbFrame extends StatefulWidget {
  const _SeekThumbFrame({required this.track, required this.cue});
  final SeekThumbTrack track;
  final SeekThumbCue cue;

  @override
  State<_SeekThumbFrame> createState() => _SeekThumbFrameState();
}

class _SeekThumbFrameState extends State<_SeekThumbFrame> {
  @override
  void initState() {
    super.initState();
    _prime();
  }

  @override
  void didUpdateWidget(covariant _SeekThumbFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cue.imageUrl != widget.cue.imageUrl || oldWidget.track != widget.track) _prime();
  }

  void _prime() {
    if (widget.track.cachedImage(widget.cue.imageUrl) != null) return;
    widget.track.loadImage(widget.cue.imageUrl).then((img) {
      if (mounted && img != null) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final img = widget.track.cachedImage(widget.cue.imageUrl);
    if (img == null) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        width: 152,
        height: 85.5,
        child: CustomPaint(painter: SeekThumbPainter(image: img, crop: widget.cue.crop)),
      ),
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.position,
    required this.duration,
    required this.buffered,
    required this.grow,
    required this.chapters,
    required this.marks,
    required this.drag,
    this.focused = false,
    this.ring = Colors.white,
    this.target,
  }) : super(repaint: Listenable.merge([position, duration, buffered, grow]));
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final ValueListenable<Duration> buffered;
  final Animation<double> grow;
  final List<PlayerChapter> chapters;
  final List<Segment> marks;
  final double? drag;

  final bool focused;

  final Color ring;

  final double? target;

  static const _gap = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final total = duration.value.inMilliseconds;
    final w = size.width;
    final t = grow.value;
    final h = 4 + 3 * t;
    final y = size.height / 2;
    double x(Duration d) => total <= 0 ? 0 : (d.inMilliseconds / total).clamp(0.0, 1.0) * w;

    final points = <double>{
      if (chapters.length <= 60)
        for (final c in chapters) x(c.start),
      for (final m in marks) ...[x(m.start), if (m.end != null) x(m.end!)],
    }.where((v) => v > 0 && v < w).toList()..sort();
    final cuts = <double>[];
    for (final v in points) {
      if (cuts.isEmpty || v - cuts.last >= 4) cuts.add(v); // two that land together make one cut
    }
    final path = Path();
    var from = 0.0;
    for (final cut in [...cuts, w]) {
      final to = cut == w ? w : cut - _gap / 2;
      if (to > from) path.addRRect(RRect.fromLTRBR(from, y - h / 2, to, y + h / 2, Radius.circular(h / 2)));
      from = cut + _gap / 2;
    }
    final played = drag != null ? drag! * w : (target != null ? target!.clamp(0.0, 1.0) * w : x(position.value));
    canvas.save();
    canvas.clipPath(path);
    final top = y - h / 2, bottom = y + h / 2;
    canvas.drawRect(Rect.fromLTRB(0, top, w, bottom), Paint()..color = const Color(0x38FFFFFF));
    canvas.drawRect(Rect.fromLTRB(0, top, x(buffered.value), bottom), Paint()..color = const Color(0x59FFFFFF));
    for (final m in marks) {
      canvas.drawRect(Rect.fromLTRB(x(m.start), top, m.end == null ? w : x(m.end!), bottom), Paint()..color = const Color(0x8CFFE3B8));
    }
    canvas.drawRect(
      Rect.fromLTRB(0, top, played, bottom),
      Paint()
        ..shader = LinearGradient(colors: [VyseColors.accentHot, VyseColors.accent]).createShader(Rect.fromLTRB(0, top, math.max(1, played), bottom)),
    );
    canvas.restore();
    if (focused) {
      final c = Offset(played, y);
      canvas.drawCircle(c, 14 * t, Paint()..color = VyseColors.accent.withValues(alpha: .30));
      canvas.drawCircle(c, 8 * t, Paint()..color = Colors.white);
      canvas.drawCircle(
        c,
        13 * t,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = ring,
      );
    } else if (t > 0) {
      canvas.drawCircle(Offset(played, y), 8.5 * t, Paint()..color = VyseColors.accent.withValues(alpha: .28));
      canvas.drawCircle(Offset(played, y), 5.5 * t, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) => true;
}
