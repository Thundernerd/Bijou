part of 'player_page.dart';

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final url = media.backdrop(Layout.isPhone(context) ? 'w1280' : 'original');
    return Stack(fit: StackFit.expand, children: [
      if (url != null)
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          memCacheWidth: screenDecodeWidth(context),
          fadeInDuration: const Duration(milliseconds: 500),
          placeholder: (_, _) => media.backdrop() == null
              ? const ColoredBox(color: Colors.black)
              : Image(image: ResizeImage(CachedNetworkImageProvider(media.backdrop()!), width: screenDecodeWidth(context)), fit: BoxFit.cover),
          errorWidget: (_, _, _) => const ColoredBox(color: Colors.black),
        ),
      ColoredBox(color: Colors.black.withValues(alpha: .55)),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
            stops: [0, .2, .65, 1],
          ),
        ),
      ),
    ]);
  }
}

class _SkipBadge extends StatelessWidget {
  const _SkipBadge({required this.forward, required this.seconds});
  final bool forward;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, size: 22, color: Colors.white);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(28)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!forward) ...[icon, const SizedBox(width: 6)],
          Text(
            '${forward ? '+' : '−'}${seconds}s',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (forward) ...[const SizedBox(width: 6), icon],
        ]),
      ),
    );
  }
}

class _FastBadge extends StatelessWidget {
  const _FastBadge();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(18)),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Text('2x', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
        SizedBox(width: 4),
        Icon(Icons.fast_forward_rounded, size: 18, color: Colors.white),
      ]),
    ),
  );
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.note});
  final String? note;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(
        dimension: 46,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: note == null
            ? const SizedBox(width: 0)
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(note!, style: const TextStyle(fontSize: 13, color: VyseDark.textDim)),
              ),
      ),
    ]),
  );
}

class PlaybackProblem extends StatelessWidget {
  const PlaybackProblem({super.key, required this.title, required this.why, required this.hint});
  final String title;
  final String why;
  final String hint;

  static String _sentence(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 260 || box.maxWidth < 300) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              why.isEmpty ? title : '$title: $why',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline_rounded, size: 34, color: Colors.white),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
              for (final line in [why, hint])
                if (line.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_sentence(line), textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: VyseDark.textDim)),
                  ),
            ]),
          ),
        );
      },
    ),
  );
}

class _PhoneTransport extends StatelessWidget {
  const _PhoneTransport({required this.paused, required this.buffering, required this.note, required this.onPause, required this.onSeek, required this.position});
  final bool paused;
  final bool buffering;
  final String? note;
  final VoidCallback onPause;
  final ValueChanged<Duration> onSeek;
  final ValueListenable<Duration> position;

  @override
  Widget build(BuildContext context) {
    final seek = AppSettings.seekSeconds.value;
    final (back, fwd) = switch (seek) {
      5 => (Icons.replay_5_rounded, Icons.forward_5_rounded),
      10 => (Icons.replay_10_rounded, Icons.forward_10_rounded),
      30 => (Icons.replay_30_rounded, Icons.forward_30_rounded),
      _ => (Icons.fast_rewind_rounded, Icons.fast_forward_rounded),
    };
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        _IconBtn(icon: back, tooltip: 'Back ${seek}s', size: 30, onTap: () => onSeek(position.value - Duration(seconds: seek))),
        const SizedBox(width: 36),
        Pressable(
          onTap: onPause,
          autofocus: true,
          builder: (context, _, pressed) => AnimatedScale(
            scale: pressed ? .92 : 1,
            duration: const Duration(milliseconds: 120),
            child: SizedBox.square(
              dimension: 72,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: buffering && !paused
                      ? const SizedBox.square(
                          key: ValueKey('wait'),
                          dimension: 46,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
                        )
                      : Container(
                          key: const ValueKey('button'),
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                          child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 36, color: Colors.black),
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 36),
        _IconBtn(icon: fwd, tooltip: 'Forward ${seek}s', size: 30, onTap: () => onSeek(position.value + Duration(seconds: seek))),
      ]),
      if (note != null) ...[
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Text(note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: VyseDark.textDim)),
        ),
      ],
    ]);
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({required this.icon, required this.tooltip, required this.onTap, this.size = 24});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .88 : (hovered ? 1.12 : 1),
      duration: const Duration(milliseconds: 130),
      child: SizedBox.square(
        dimension: size + 20,
        child: Icon(icon, size: size, color: hovered ? Colors.white : const Color(0xFFE8E9F0)),
      ),
    ),
  );
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({
    super.key,
    required this.segment,
    required this.position,
    required this.duration,
    required this.compact,
    required this.onTap,
    this.lit = false,
  });
  final Segment segment;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final bool compact;
  final VoidCallback onTap;

  /// Focus rests on the picture, where OK presses this button: it wears the ring as if focused.
  final bool lit;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    lit: lit,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : (hovered ? 1.03 : 1),
      duration: const Duration(milliseconds: 140),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 22 : 26),
        child: Container(
          decoration: BoxDecoration(
            color: hovered ? const Color(0xF51A1C26) : const Color(0xE6101118),
            border: Border.all(color: Colors.white.withValues(alpha: hovered ? .28 : .14)),
            borderRadius: BorderRadius.circular(compact ? 22 : 26),
          ),
          child: Stack(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 16 : 20, compact ? 10 : 13, compact ? 14 : 18, compact ? 10 : 13),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  segment.kind.action,
                  style: TextStyle(fontSize: compact ? 13.5 : 15, fontWeight: FontWeight.w800, letterSpacing: -.1),
                ),
                const SizedBox(width: 8),
                Icon(Icons.fast_forward_rounded, size: compact ? 18 : 20, color: VyseColors.accent),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<Duration>(
                valueListenable: position,
                builder: (context, p, _) {
                  final end = segment.end ?? duration.value;
                  final span = (end - segment.start).inMilliseconds;
                  final f = span <= 0 ? 0.0 : ((p - segment.start).inMilliseconds / span).clamp(0.0, 1.0);
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: f,
                      child: Container(height: 2.5, color: VyseColors.accent.withValues(alpha: .85)),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

class _UnlockButton extends StatelessWidget {
  const _UnlockButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Unlock',
    onTap: onTap,
    builder: (context, _, pressed) => AnimatedScale(
      scale: pressed ? .92 : 1,
      duration: const Duration(milliseconds: 120),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 18, 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(28)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.lock_rounded, size: 22),
          const SizedBox(width: 8),
          Text(tvMenus ? 'Press Back to unlock' : 'Tap to unlock', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        ]),
      ),
    ),
  );
}

class _SwipeHud extends StatelessWidget {
  const _SwipeHud({required this.brightness, required this.value, this.maxVolume = fullVolume});
  final bool brightness;

  final double value;
  final double maxVolume;

  @override
  Widget build(BuildContext context) {
    final percent = brightness ? value * 100 : value;
    final boosted = !brightness && volumeBoosted(percent);
    final icon = brightness
        ? (value < .35 ? Icons.brightness_low_rounded : (value < .7 ? Icons.brightness_medium_rounded : Icons.brightness_high_rounded))
        : (value == 0 ? Icons.volume_off_rounded : (value < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded));
    final boost = !brightness && maxVolume > fullVolume;
    return Container(
      width: 200,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        Icon(icon, size: 20, color: boosted ? VyseColors.accent : null),
        const SizedBox(width: 12),
        Expanded(
          child: LevelBar(
            value: brightness ? value : value / maxVolume,
            mark: boost ? fullVolume / maxVolume : null,
          ),
        ),
        const SizedBox(width: 12),
        // as wide as "100%" at any text size, so the number never drops to a second line
        Stack(alignment: Alignment.centerRight, children: [
          const Opacity(opacity: 0, child: Text('100%', softWrap: false, style: _number)),
          Text(
            '${percent.round()}%',
            softWrap: false,
            semanticsLabel: brightness ? 'Brightness ${percent.round()}%' : 'Volume ${percent.round()}%',
            style: boosted ? _number.copyWith(color: VyseColors.accent) : _number,
          ),
        ]),
      ]),
    );
  }

  static const _number = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
}
