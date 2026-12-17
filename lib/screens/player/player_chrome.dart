import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../dpad/dpad_traversal.dart' show DpadRail;
import '../../dpad/input_mode_tracker.dart';
import '../../data/sources/addons.dart' show Addon;
import '../../data/sources/badges.dart' show SourceBadge;
import '../../widgets/common.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import 'source_row.dart' show AddonLogo, BadgeRow;
import 'volume_slider.dart';

export 'player_rail.dart';

class NowPlaying extends StatelessWidget {
  const NowPlaying({
    super.key,
    required this.title,
    required this.logo,
    required this.source,
    required this.onSource,
    this.episode,
    this.addon,
    this.badges = const [],
    this.phone = false,
  });
  final String title;
  final Future<String?> logo;
  final String? episode; // "S2:E13  Dark Clouds"
  final String source; // "1080p · Torrentio"
  final Addon? addon;
  final List<SourceBadge> badges;
  final VoidCallback onSource;
  final bool phone;

  static const _chipInset = EdgeInsets.symmetric(horizontal: 10, vertical: 7);
  static const _chipRadius = 10.0;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: phone ? 21 : 30, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.6),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FutureBuilder<String?>(
          future: logo,
          builder: (context, snap) => snap.data == null
              ? name
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: phone ? 40 : 62, maxWidth: phone ? 190 : 300),
                  child: Image(
                    // Decoded no wider than the box's real pixels (a logo can be 2000 wide).
                    image: ResizeImage.resizeIfNeeded(NetImage.decodeWidthFor(context, phone ? 190 : 300), null, CachedNetworkImageProvider(snap.data!)),
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomLeft,
                    errorBuilder: (_, _, _) => name,
                  ),
                ),
        ),
        if (episode != null) ...[
          const SizedBox(height: 7),
          Text(
            episode!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: phone ? 13 : 14.5, fontWeight: FontWeight.w600, color: const Color(0xE6FFFFFF)),
          ),
        ],
        SizedBox(height: phone ? 6 : 4),
        // Off a phone it is a chip with room around it, so the ring reads as a stop of its own; pulled
        // left by its inset so the line still starts under the title.
        Transform.translate(
          offset: Offset(phone ? 0 : -_chipInset.left, 0),
          child: Pressable(
            tooltip: 'Change source',
            onTap: onSource,
            focusRadius: _chipRadius,
            builder: (context, hovered, _) => AnimatedContainer(
              duration: TvTheme.colourChange,
              padding: phone ? EdgeInsets.zero : _chipInset,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_chipRadius),
                color: Colors.white.withValues(alpha: hovered && !phone ? .1 : 0),
              ),
              child: Wrap(
                spacing: 9,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (addon != null) ...[AddonLogo(addon: addon!, size: 18), const SizedBox(width: 7)],
                      Text(
                        source,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: hovered ? Colors.white : const Color(0xB3FFFFFF)),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 16, color: hovered ? Colors.white : const Color(0x80FFFFFF)),
                    ],
                  ),
                  if (badges.isNotEmpty) BadgeRow(badges: badges, height: 14),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class PlayerDock extends StatelessWidget {
  const PlayerDock({
    super.key,
    required this.paused,
    required this.seekSeconds,
    required this.volume,
    required this.subtitlesOn,
    required this.onPause,
    required this.onBack,
    required this.onForward,
    required this.onVolume,
    required this.onSubtitles,
    required this.onAudio,
    required this.onSpeed,
    required this.onSources,
    required this.onSettings,
    this.onEpisodes,
    this.onNext,
    this.onPrevious,
    this.onAspectRatio,
    this.shapeActive = false,
    this.onPip,
    this.onFullscreen,
    this.fullscreen = false,
    this.landscape = false,
    this.onRotate,
    this.showVolume = true,
    this.maxVolume = 100,
  });
  final bool paused;

  /// False on a TV, whose remote sets the volume.
  final bool showVolume;
  final int seekSeconds;
  final double volume;

  final double maxVolume;
  final bool subtitlesOn;
  final bool fullscreen;
  final bool landscape;
  final VoidCallback? onRotate;
  final VoidCallback onPause;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final ValueChanged<double> onVolume;
  final VoidCallback onSubtitles;
  final VoidCallback onAudio;
  final VoidCallback onSpeed;
  final VoidCallback onSources;
  final VoidCallback onSettings;
  final VoidCallback? onEpisodes;
  final VoidCallback? onNext;

  final VoidCallback? onPrevious;

  final VoidCallback? onPip;
  final VoidCallback? onFullscreen;
  final VoidCallback? onAspectRatio;
  final bool shapeActive;

  @override
  Widget build(BuildContext context) {
    final (back, fwd) = switch (seekSeconds) {
      5 => (Icons.replay_5_rounded, Icons.forward_5_rounded),
      10 => (Icons.replay_10_rounded, Icons.forward_10_rounded),
      30 => (Icons.replay_30_rounded, Icons.forward_30_rounded),
      _ => (Icons.fast_rewind_rounded, Icons.fast_forward_rounded), // no numbered icon for 15
    };
    return LayoutBuilder(
      builder: (context, c) {
        final extraWide = c.maxWidth >= 980;
        final wide = c.maxWidth >= 860;
        final mid = c.maxWidth >= 620;
        final capsule = _Capsule(
          children: [
            if (onPrevious != null && mid) _Tool(icon: Icons.skip_previous_rounded, tooltip: 'Previous episode (P)', onTap: onPrevious!),
            if (onNext != null) _Tool(icon: Icons.skip_next_rounded, tooltip: 'Next episode (N)', onTap: onNext!),
            if (onEpisodes != null) _Tool(icon: Icons.video_library_outlined, tooltip: 'Episodes (E)', onTap: onEpisodes!),
            _Tool(
              icon: subtitlesOn ? Icons.closed_caption_rounded : Icons.closed_caption_off_outlined,
              tooltip: 'Subtitles (C)',
              on: subtitlesOn,
              onTap: onSubtitles,
            ),
            if (wide) ...[
              _Tool(icon: Icons.graphic_eq_rounded, tooltip: 'Audio', onTap: onAudio),
              _Tool(icon: Icons.speed_rounded, tooltip: 'Speed', onTap: onSpeed),
              _Tool(icon: Icons.stream_rounded, tooltip: 'Sources', onTap: onSources),
            ],
            if (extraWide && onAspectRatio != null)
              _Tool(icon: Icons.aspect_ratio_rounded, tooltip: 'Aspect ratio (A)', on: shapeActive, onTap: onAspectRatio!),
            _Tool(icon: Icons.tune_rounded, tooltip: 'Settings (S)', onTap: onSettings),
            if (onRotate != null)
              _Tool(icon: landscape ? Icons.stay_current_portrait_rounded : Icons.screen_rotation_rounded, tooltip: landscape ? 'Turn upright' : 'Turn sideways', onTap: onRotate!),
            if (onPip != null && mid) _Tool(icon: Icons.picture_in_picture_alt_rounded, tooltip: 'Picture-in-picture (I)', onTap: onPip!),
            if (onFullscreen != null)
              _Tool(icon: fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, tooltip: 'Full screen (F)', onTap: onFullscreen!),
          ],
        );
        if (!mid) {
          return SizedBox(
            height: 60,
            child: Row(
              children: [
                if (showVolume) ...[
                  _Volume(volume: volume, max: maxVolume, onVolume: onVolume, slider: false),
                  const SizedBox(width: 8),
                ],
                PlayKey(paused: paused, onTap: onPause),
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: capsule),
                  ),
                ),
              ],
            ),
          );
        }
        return SizedBox(
          height: 60,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Row(
                children: [
                  if (showVolume) _Volume(volume: volume, max: maxVolume, onVolume: onVolume, slider: mid),
                  const Spacer(),
                  capsule,
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Skip(icon: back, tooltip: 'Back ${seekSeconds}s', onTap: onBack),
                  const SizedBox(width: 10),
                  PlayKey(paused: paused, onTap: onPause),
                  const SizedBox(width: 10),
                  _Skip(icon: fwd, tooltip: 'Forward ${seekSeconds}s', onTap: onForward),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class TvDock extends StatelessWidget {
  const TvDock({
    super.key,
    required this.paused,
    required this.subtitlesOn,
    required this.onPause,
    required this.onSubtitles,
    required this.onAudio,
    required this.onSources,
    required this.onSettings,
    this.onInfo,
    this.onEpisodes,
    this.onNext,
    this.onPrevious,
    this.sourcesFirst = false,
  });
  final bool paused;
  final bool subtitlesOn;
  /// A link that failed says "Pick another source": Down from the picture lands on Sources then.
  final bool sourcesFirst;
  final VoidCallback onPause;
  final VoidCallback onSubtitles;
  final VoidCallback onAudio;
  final VoidCallback onSources;
  final VoidCallback onSettings;

  final VoidCallback? onInfo;
  final VoidCallback? onEpisodes;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 60,
    // One row to a remote: by position alone, Down from the middle of the full-width seek bar landed on the last key.
    child: DpadRail(
      child: Row(
        children: [
        // The desktop's names, keys and all: they're what a screen reader says.
        _TvKey(icon: paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: 'Play / pause (Space)', onTap: onPause, first: true, start: !sourcesFirst),
        if (onPrevious != null) _TvKey(icon: Icons.skip_previous_rounded, tooltip: 'Previous episode (P)', onTap: onPrevious!),
        if (onNext != null) _TvKey(icon: Icons.skip_next_rounded, tooltip: 'Next episode (N)', onTap: onNext!),
        if (onEpisodes != null) _TvKey(icon: Icons.video_library_outlined, tooltip: 'Episodes (E)', onTap: onEpisodes!),
        _TvKey(
          icon: subtitlesOn ? Icons.closed_caption_rounded : Icons.closed_caption_off_outlined,
          tooltip: 'Subtitles (C)',
          on: subtitlesOn,
          onTap: onSubtitles,
        ),
        _TvKey(icon: Icons.graphic_eq_rounded, tooltip: 'Audio', onTap: onAudio),
        _TvKey(icon: Icons.stream_rounded, tooltip: 'Sources', onTap: onSources, start: sourcesFirst),
        _TvKey(icon: Icons.tune_rounded, tooltip: 'Settings (S)', onTap: onSettings),
        if (onInfo != null) _TvKey(icon: Icons.info_outline_rounded, tooltip: 'Stream info', onTap: onInfo!),
        ],
      ),
    ),
  );
}

class _TvKey extends StatelessWidget {
  const _TvKey({required this.icon, required this.tooltip, required this.onTap, this.on = false, this.first = false, bool? start}) : start = start ?? first;
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool on;

  final bool first;

  /// Where focus enters the dock (Play / pause, unless the link failed).
  final bool start;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Pressable(
      tooltip: tooltip,
      onTap: onTap,
      autofocus: start,
      // On a TV "hovered" is the ring: nothing answers a pointer's hover there.
      builder: (context, lit, pressed) => AnimatedScale(
        scale: pressed ? .92 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 130),
          width: first ? 54 : 48,
          height: first ? 54 : 48,
          decoration: BoxDecoration(shape: BoxShape.circle, color: lit ? Colors.white : Colors.white.withValues(alpha: first ? .16 : 0)),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: first ? 32 : 25, color: lit ? Colors.black : const Color(0xE6FFFFFF)),
              if (on && !lit)
                Positioned(
                  bottom: 6,
                  child: Container(width: 4, height: 4, decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle)),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class PhoneTools extends StatelessWidget {
  const PhoneTools({
    super.key,
    required this.subtitlesOn,
    required this.onSubtitles,
    required this.onAudio,
    required this.onSettings,
    this.onEpisodes,
    this.onNext,
    this.onPrevious,
    this.shapeLabel,
    this.onShape,
    this.onSpeed,
    this.speedActive = false,
    this.landscape = false,
    this.onRotate,
  });
  final bool subtitlesOn;
  final VoidCallback onSubtitles;
  final VoidCallback onAudio;
  final VoidCallback onSettings;
  final VoidCallback? onEpisodes;
  final VoidCallback? onNext;

  final VoidCallback? onPrevious;

  final String? shapeLabel;

  final VoidCallback? onShape;
  final VoidCallback? onSpeed;
  final bool speedActive;

  final bool landscape;

  /// Ignores the phone's own rotation lock.
  final VoidCallback? onRotate;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: _Capsule(
        children: [
          _Tool(icon: subtitlesOn ? Icons.closed_caption_rounded : Icons.closed_caption_off_outlined, tooltip: 'Subtitles', on: subtitlesOn, onTap: onSubtitles),
          _Tool(icon: Icons.graphic_eq_rounded, tooltip: 'Audio', onTap: onAudio),
          if (onSpeed != null) _Tool(icon: Icons.speed_rounded, tooltip: 'Speed', on: speedActive, onTap: onSpeed!),
          _Tool(icon: Icons.tune_rounded, tooltip: 'Settings', onTap: onSettings),
          if (onEpisodes != null) _Tool(icon: Icons.video_library_outlined, tooltip: 'Episodes', onTap: onEpisodes!),
          if (onPrevious != null && landscape) _Tool(icon: Icons.skip_previous_rounded, tooltip: 'Previous episode', onTap: onPrevious!),
          if (onNext != null) _Tool(icon: Icons.skip_next_rounded, tooltip: 'Next episode', onTap: onNext!),
          if (onShape != null) _Tool(icon: Icons.aspect_ratio_rounded, tooltip: 'Aspect ratio', on: shapeLabel != null, onTap: onShape!),
          if (onRotate != null)
            _Tool(icon: landscape ? Icons.stay_current_portrait_rounded : Icons.screen_rotation_rounded, tooltip: landscape ? 'Turn upright' : 'Turn sideways', onTap: onRotate!),
        ],
      ),
    ),
  );
}

class PlayKey extends StatelessWidget {
  const PlayKey({super.key, required this.paused, required this.onTap});
  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Play / pause (Space)',
    onTap: onTap,
    autofocus: true,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .92 : (hovered ? 1.05 : 1),
      duration: const Duration(milliseconds: 120),
      child: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 130),
          child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, key: ValueKey(paused), size: 32, color: Colors.black),
        ),
      ),
    ),
  );
}

class _Skip extends StatelessWidget {
  const _Skip({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .88 : 1,
      duration: const Duration(milliseconds: 120),
      child: SizedBox.square(dimension: 46, child: Icon(icon, size: 29, color: hovered ? Colors.white : const Color(0xE6FFFFFF))),
    ),
  );
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: const Color(0x1FFFFFFF),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x14FFFFFF)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: children),
  );
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.tooltip, required this.onTap, this.on = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedContainer(
      duration: const Duration(milliseconds: 130),
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(11),
        color: Colors.white.withValues(alpha: pressed ? .2 : (hovered ? .13 : 0)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(icon, size: 22, color: hovered || on ? Colors.white : const Color(0xD9FFFFFF)),
          if (on)
            Positioned(
              bottom: 4,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Volume extends StatelessWidget {
  const _Volume({required this.volume, required this.max, required this.onVolume, required this.slider});
  final double volume;
  final double max;
  final ValueChanged<double> onVolume;
  final bool slider;

  @override
  Widget build(BuildContext context) {
    final v = volume;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Pressable(
          tooltip: 'Mute',
          onTap: () => onVolume(v == 0 ? 80 : 0),
          builder: (context, hovered, _) => SizedBox.square(
            dimension: 40,
            child: Icon(
              v == 0 ? Icons.volume_off_rounded : (v < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded),
              size: 24,
              color: volumeBoosted(v) ? VyseColors.accent : (hovered ? Colors.white : const Color(0xE6FFFFFF)),
            ),
          ),
        ),
        if (slider)
          SizedBox(
            width: 96,
            height: 40,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: .25),
                thumbColor: Colors.white,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
              ),
              // A D-pad skips it: it would keep Left and Right for itself and cut the dock in two.
              child: ExcludeFocus(
                excluding: InputModeTracker.isKeyboardMode(context),
                child: VolumeSlider(volume: v, max: max, onChanged: onVolume),
              ),
            ),
          ),
      ],
    );
  }
}
