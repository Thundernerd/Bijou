import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/app_settings.dart';
import '../data/music/music_player.dart';
import '../dpad/dpad_seek.dart';
import '../core/platform/platform_detector.dart' show PlatformDetector;
import 'music_widgets.dart';

/// Seek slider with elapsed / remaining times, for any player.
class SeekBar extends StatefulWidget {
  const SeekBar({super.key, required this.position, required this.duration, required this.onSeek});
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final ValueChanged<Duration> onSeek;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _drag;

  // D-pad: the bar is one focus stop (DpadSeekStop). Left and Right seek by a step (further
  // when held), Up and Down move on. The slider inside is a mouse's.
  @override
  Widget build(BuildContext context) => DpadSeekStop(
        position: () => widget.position.value,
        duration: () => widget.duration.value,
        onSeek: (to) => widget.onSeek(to),
        stepSeconds: () => AppSettings.seekSeconds.value,
        builder: _bar,
      );

  Widget _bar(BuildContext context, Duration? sentTo) => ValueListenableBuilder<Duration>(
        valueListenable: widget.duration,
        builder: (context, total, _) => ValueListenableBuilder<Duration>(
          valueListenable: widget.position,
          builder: (context, pos, _) {
            final max = total.inMilliseconds.toDouble().clamp(1.0, double.infinity);
            final value = (_drag ?? sentTo?.inMilliseconds.toDouble() ?? pos.inMilliseconds.toDouble()).clamp(0.0, max);
            final left = Duration(milliseconds: (max - value).round());
            final style = TextStyle(fontSize: 11.5, color: VyseColors.textDim, fontFeatures: [FontFeature.tabularFigures()]);
            return Column(children: [
              SliderTheme(
                data: SliderThemeData(
                  trackHeight: 4,
                  activeTrackColor: VyseColors.accent,
                  inactiveTrackColor: VyseColors.ink.withValues(alpha: .14),
                  thumbColor: Colors.white,
                  overlayColor: VyseColors.accent.withValues(alpha: .15),
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                ),
                child: Slider(
                  value: value,
                  max: max,
                  onChanged: total == Duration.zero ? null : (v) => setState(() => _drag = v),
                  onChangeEnd: (v) {
                    widget.onSeek(Duration(milliseconds: v.round()));
                    setState(() => _drag = null);
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Row(children: [
                  Text(fmtClock(Duration(milliseconds: value.round())), style: style),
                  const Spacer(),
                  Text(total == Duration.zero ? '--:--' : '-${fmtClock(left)}', style: style),
                ]),
              ),
            ]);
          },
        ),
      );
}

/// The mini player for what plays.
class ActiveMiniPlayer extends StatelessWidget {
  const ActiveMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) => const MiniPlayer();
}

/// On a TV no bar floats over the pages (there it could not be put away). Music shows what is
/// playing at the top of its own page instead, while something is: OK on it opens the full
/// player (the cover and the seek bar), its buttons pause, skip and close. Elsewhere this is
/// nothing.
class TvNowPlaying extends StatelessWidget {
  const TvNowPlaying({super.key});

  @override
  Widget build(BuildContext context) {
    if (!PlatformDetector.isTV()) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: MusicPlayer.instance,
      builder: (context, _) {
        final on = MusicPlayer.instance.current != null;
        if (!on) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: const MiniPlayer()),
          ),
        );
      },
    );
  }
}
