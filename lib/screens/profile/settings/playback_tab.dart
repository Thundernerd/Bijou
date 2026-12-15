

import '../../../data/sources/addons.dart';
import '../../../data/sources/torrents.dart';
import '../../../data/playback/intro_db.dart' show SegmentKind;
import '../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../core/platform/tizen_tv.dart';
import '../../../data/playback/playback_report.dart';
import '../../../data/playback/player_engine.dart';
import '../../player/player_info.dart' show showReportCard;
import '../recent_playbacks.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';

import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/nav_sections.dart';
import '../../../data/downloads/download_folder.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/subtitles/subtitle_style.dart';
import '../../../dpad/gamepad.dart' show Gamepad;
import '../../../widgets/common.dart';
import 'settings_kit.dart';
import 'subtitles_tab.dart';
import 'downloads_section.dart';
import 'network_section.dart';
import 'torrent_section.dart';

/// Settings > Playback > Controllers: game controllers drive the app as a remote does
/// (dpad/gamepad.dart).
class _ControllersSection extends StatelessWidget {
  const _ControllersSection();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: Gamepad.instance.connected,
    builder: (context, name, _) => SettingsSection(
      title: 'Controllers',
      children: [
        SettingsRow(
          title: 'Game controllers',
          subtitle: '${name != null ? '$name connected. ' : ''}A or Cross selects, B or Circle goes back, X or Square opens the menu, '
              'Y or Start plays and pauses, the bumpers skip episodes and the triggers seek',
          trailing: SettingsToggle(AppSettings.gamepad),
        ),
      ],
    ),
  );
}

/// Settings → Playback, on a phone, tablet or Mac: a playing video goes into a small window
/// by itself when you leave it (mpv/extras/pip.dart), or not.
class _AutoPipRow extends StatelessWidget {
  const _AutoPipRow();

  static bool get offered =>
      !kIsWeb &&
      !PlatformDetector.isTV() &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.autoPip,
    builder: (context, on, _) => SettingsRow(
      title: 'Picture-in-picture when you leave',
      subtitle: defaultTargetPlatform == TargetPlatform.macOS
          ? "A playing video carries on in a small window when Bijou's window is covered, minimised or hidden. "
                'Off: it stays where it is'
          : 'A playing video carries on in a small window when you go to the home screen. Off: it stays in the app',
      trailing: SettingsSwitch(value: on, onChanged: AppSettings.autoPip.set),
    ),
  );
}

class PlaybackTab extends StatelessWidget {
  const PlaybackTab({super.key, this.open});
  final ({String? part, int n})? open;

  static const _qualities = ['auto', 'best', '2160', '1080', '720', '480'];

  static String _quality(String q) => switch (q) {
    'best' => 'Best there is',
    '2160' => '4K',
    'auto' => 'Automatic',
    _ => '${q}p',
  };

  @override
  Widget build(BuildContext context) => SettingsParts(
    tab: 'Playback',
    open: open,
    parts: [
      SettingsPart('Player', 'The engine, autoplay, picture-in-picture and brightness', Icons.play_circle_outline_rounded, (context) => SettingsSection(
        title: 'Player',
        children: [
          if (PlayerEngine.offered) const _EngineRow(),
          if (_AutoPipRow.offered) const _AutoPipRow(),
          if (!kIsWeb && !LinuxTv.isTv) ...[
            SettingsRow(
              title: 'Prefer external player',
              subtitle: 'Open streams directly in VLC, MPC-HC, PotPlayer or your device player and keep Bijou paused',
              trailing: SettingsToggle(AppSettings.preferExternalPlayer),
            ),
            ValueListenableBuilder<String>(
              valueListenable: AppSettings.externalPlayerName,
              builder: (context, picked, _) => SettingsRow(
                title: 'External player app',
                subtitle: picked.isEmpty ? 'Automatic (first available app on this device)' : 'Prefers $picked when available',
                trailing: SettingsDropdown<String>(
                  setting: AppSettings.externalPlayerName,
                  options: const ['', 'VLC', 'MPC-HC', 'MPC-BE', 'PotPlayer', 'Infuse', 'Another app'],
                  label: (v) => v.isEmpty ? 'Automatic' : v,
                ),
              ),
            ),
          ],
          // (a Samsung TV: what it can't play as it is goes through the converter in the app)
          if (TizenTv.isTv)
            SettingsRow(
              title: 'Convert films for the TV',
              subtitle: "Film files play the way this TV plays best. Sound it can't play (DTS, TrueHD) becomes Dolby Digital. "
                  'Off: files go to the TV as they are',
              trailing: SettingsToggle(AppSettings.tvConverter),
            ),
          SettingsRow(
            title: 'Autoplay the best source',
            subtitle: 'The Next episode button plays the best match from your addons. '
                'Nothing starts by itself, and opening a title still shows its sources first. '
                'What counts as best is yours to set: Autoplay order',
            trailing: SettingsToggle(AppSettings.autoplayBest),
          ),
          SettingsRow(
            title: 'Auto-swap stalled sources',
            subtitle: 'Move on to the next source automatically when a stream fails to start or stalls while loading',
            trailing: SettingsToggle(AppSettings.autoSourceSwap),
          ),
          SettingsRow(
            title: 'Hide CAM / TS copies',
            subtitle: 'Hide camera and telesync releases from addon source lists and autoplay',
            trailing: SettingsToggle(AppSettings.hideCamStreams),
          ),
          SettingsRow(
            title: 'P2P streaming',
            subtitle: 'Play torrent sources. You connect directly to other people, who can see your IP address',
            trailing: SettingsToggle(AppSettings.p2pStreaming),
          ),
          ValueListenableBuilder<int>(
            valueListenable: AppSettings.videoBrightness,
            builder: (context, b, _) => SettingsRow(
              title: 'Brightness',
              subtitle: b == 100
                  ? 'The picture as it comes. Brighter helps dark films, dimmer helps at night. On this device'
                  : 'The picture at $b%. Also in the player: [ dimmer, ] brighter, \\ as it comes',
              below: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SettingsSegmented<int>(setting: AppSettings.videoBrightness, options: const [70, 85, 100, 115, 130, 160, 200], label: (v) => '$v%'),
              ),
            ),
          ),
          const _RecentPlaybacksRow(),
        ],
      )),
      SettingsPart('Quality and sound', 'The quality a video starts in, and its language', Icons.high_quality_outlined, (context) => SettingsSection(
        title: 'Quality and sound',
        children: [
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.preferredQuality,
            builder: (context, q, _) => SettingsRow(
              title: 'Preferred quality',
              subtitle: switch (q) {
                'auto' => 'Each source starts where it plays best (most on 1080p). The player\'s Quality menu changes it',
                'best' => 'The highest a source has, 4K when there is one',
                _ => '${_quality(q)} when a source has it, or the nearest below',
              },
              trailing: SettingsDropdown<String>(setting: AppSettings.preferredQuality, options: _qualities, label: _quality),
            ),
          ),
          SettingsRow(
            title: 'Audio language',
            subtitle: "The sound a video starts in when it has several. If it doesn't have that language, its own default plays",
            trailing: SettingsDropdown<String>(
              setting: AppSettings.audioLanguage,
              options: const ['', ...subtitleLanguages],
              label: (l) => l.isEmpty ? "The video's own" : l,
            ),
          ),
          // (only with a language picked: with "The video's own" there is nothing to look for)
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.audioLanguage,
            builder: (context, l, _) => l.isEmpty
                ? const SizedBox.shrink()
                : SettingsRow(
                    title: 'Servers in $l first',
                    subtitle: "When a title isn't in $l already, the servers that say they're in it (a dubbed server, a $l link) are tried before the rest",
                    trailing: SettingsToggle(AppSettings.audioServers),
                  ),
          ),
        ],
      )),
      SettingsPart('Subtitles', 'The language they start in, how they look, and their timing', Icons.closed_caption_outlined, (context) => const SubtitlesTab()),
      SettingsPart('Episodes', 'Next episode, its countdown, skip buttons and seeking', Icons.video_library_outlined, (context) => SettingsSection(
        title: 'Episodes',
        children: [
          SettingsRow(title: 'Auto next episode', subtitle: 'Play the next episode when one ends', trailing: SettingsToggle(AppSettings.autoNext)),
          ValueListenableBuilder<int>(
            valueListenable: AppSettings.autoNextSeconds,
            builder: (context, s, _) => SettingsRow(
              title: 'Next episode countdown',
              subtitle: 'The next episode starts ${s}s after the card comes up',
              below: SettingsSegmented<int>(setting: AppSettings.autoNextSeconds, options: const [5, 10, 15, 30, 60], label: (v) => '${v}s'),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: AppSettings.seekSeconds,
            builder: (context, s, _) => SettingsRow(
              title: 'Seek amount',
              subtitle: '${s}s per skip (← → in the player)',
              below: SettingsSegmented<int>(setting: AppSettings.seekSeconds, options: const [5, 10, 15, 30], label: (v) => '${v}s'),
            ),
          ),
          const _SkipButtons(),
        ],
      )),
      SettingsPart('Autoplay order', 'What counts as the best source for the Next episode button', Icons.format_list_numbered_rounded, (context) => const _AutoplayOrder()),
      SettingsPart('Controllers', 'Xbox, PlayStation and other game controllers', Icons.sports_esports_outlined, (context) => const _ControllersSection()),
      if (Torrents.supported) SettingsPart('Torrents', 'The torrent engine and its limits', Icons.swap_vert_rounded, (context) => const TorrentSection()),
      SettingsPart('Network', 'Encrypted DNS', Icons.lan_outlined, (context) => const NetworkSection()),
      if (NavLayout.downloadsHere && DownloadFolder.changeable)
        SettingsPart('Downloads', 'The folder or drive new downloads go in', Icons.download_outlined, (context) => const DownloadsSection()),
    ],
  );
}

/// Settings → Playback → Player engine (Android TV): Media3 or mpv, from the next video on.
class _EngineRow extends StatelessWidget {
  const _EngineRow();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PlayerEngine.changes,
    builder: (context, _) => Column(
      children: [
        SettingsRow(
          title: 'Player engine',
          subtitle: PlayerEngine.isMedia3
              ? "Media3 is Android's own player. "
                    'Upscaling, ambient lighting, the 5.1 limit and some subtitle styling need mpv. Applies from the next video'
              : 'mpv has upscaling, ambient lighting, the 5.1 limit and every subtitle style. Applies from the next video',
          below: SettingsChoice<String>(
            value: PlayerEngine.current,
            options: const [PlayerEngine.media3, PlayerEngine.mpv],
            label: (v) => v == PlayerEngine.media3 ? 'Media3' : 'mpv',
            onChanged: PlayerEngine.choose,
          ),
        ),
        // (only Media3 hands a video over)
        if (PlayerEngine.isMedia3)
          SettingsRow(
            title: "Switch to mpv when Media3 can't play",
            subtitle: 'mpv carries on from the same spot. Off: the video is said not to play, and you pick another source',
            trailing: SettingsToggle(AppSettings.mpvHandOver),
          ),
        if (PlayerEngine.isMedia3)
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.videoDecoding,
            builder: (context, _, _) => SettingsRow(
              title: 'Video decoding',
              subtitle: '${PlayerEngine.decodingNote(PlayerEngine.videoDecoding)}. Applies from the next video',
              below: SettingsChoice<String>(
                value: PlayerEngine.videoDecoding,
                options: PlayerEngine.decodings,
                label: PlayerEngine.decodingLabel,
                onChanged: PlayerEngine.chooseVideoDecoding,
              ),
            ),
          ),
        SettingsRow(
          title: 'Prefer H.264 over software AV1',
          subtitle: 'Automatically skips CPU-heavy 1080p/4K/48fps AV1 streams when this device has no hardware AV1 decoder',
          trailing: SettingsToggle(AppSettings.avoidSoftwareAv1),
        ),
      ],
    ),
  );
}

/// Settings → Playback → Recent playbacks: the report cards of the last few videos opened,
/// kept after the player has closed, so one that never started can still be photographed and
/// reported after another has been tried (the player's own Stream info shows the same while it
/// is open).
class _RecentPlaybacksRow extends StatefulWidget {
  const _RecentPlaybacksRow();

  @override
  State<_RecentPlaybacksRow> createState() => _RecentPlaybacksRowState();
}

class _RecentPlaybacksRowState extends State<_RecentPlaybacksRow> {
  @override
  void initState() {
    super.initState();
    PlaybackReport.load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: PlaybackReport.recent,
    builder: (context, reports, _) => SettingsRow(
      title: 'Recent playbacks',
      subtitle: reports.isEmpty
          ? 'Nothing played yet. The last ${PlaybackReport.keepCount} videos you open are kept here, each with a report card to photograph when one will not play'
          : 'The last ${PlaybackReport.keepCount} videos you opened. Pick one for its report card, and take a photo of it when you report a problem',
      below: reports.isEmpty ? null : RecentPlaybackList(reports: reports, onOpen: (r) => showReportCard(context, r)),
    ),
  );
}

/// Settings → Playback → Skip buttons: which of Skip intro, recap, preview and credits the
/// player offers. Each is on or off by itself; a part whose button is off just plays.
class _SkipButtons extends StatelessWidget {
  const _SkipButtons();

  static const _names = {
    SegmentKind.intro: 'Intro',
    SegmentKind.recap: 'Recap',
    SegmentKind.preview: 'Preview',
    SegmentKind.credits: 'Credits',
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.skipButtonsOff,
    builder: (context, value, _) {
      final off = value.split(',').where((s) => s.isNotEmpty).toSet();
      void flip(SegmentKind k) {
        final next = {...off};
        if (!next.remove(k.name)) next.add(k.name);
        AppSettings.skipButtonsOff.set([for (final x in SegmentKind.values) if (next.contains(x.name)) x.name].join(','));
      }

      return SettingsRow(
        title: 'Skip buttons',
        subtitle: 'Which ones the player offers. A part you turn off just plays',
        below: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(10)),
          child: Wrap(spacing: 2, runSpacing: 2, children: [
            for (final k in SegmentKind.values)
              Pressable(
                tooltip: '${off.contains(k.name) ? 'Offer' : 'Stop offering'} ${k.action}',
                onTap: () => flip(k),
                builder: (context, hovered, _) {
                  final on = !off.contains(k.name);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      color: on ? VyseColors.ink.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: hovered ? .06 : 0),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(on ? Icons.check_rounded : Icons.close_rounded, size: 15, color: on ? VyseColors.accent : VyseColors.textFaint),
                      const SizedBox(width: 6),
                      Text(_names[k]!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
                    ]),
                  );
                },
              ),
          ]),
        ),
      );
    },
  );
}

/// Settings → Playback: your own order for "Autoplay the best source". Each step says what a
/// source has to be (a quality, a sound format, its channels; any of them left open), and the
/// first step your addons have something for is what plays.
class _AutoplayOrder extends StatelessWidget {
  const _AutoplayOrder();

  static const _example = [
    AutoplayStep(quality: '4K'),
    AutoplayStep(quality: '1080p', audio: 'Atmos', channels: '7.1'),
    AutoplayStep(quality: '1080p', audio: 'Dolby Digital', channels: '7.1'),
    AutoplayStep(quality: '1080p', channels: '5.1'),
    AutoplayStep(quality: '1080p'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.autoplayOrder, AppSettings.autoplayRest]),
    builder: (context, _) {
      final steps = AutoplayOrder.steps;
      void move(int from, int to) {
        final next = [...steps];
        next.insert(to, next.removeAt(from));
        AutoplayOrder.save(next);
      }

      return SettingsSection(
        title: 'Autoplay order',
        subtitle: 'What "Autoplay the best source" goes for, from the top down: the first step your addons have a source for plays, '
            "and if that one doesn't play, the next one down does. Leave a box on Any to take whatever it is. "
            'Dolby Digital also takes Dolby Digital+, and DTS takes DTS-HD.',
        children: [
          if (steps.isNotEmpty)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: steps.length,
              // ignore: deprecated_member_use
              onReorder: reorderTo(move),
              proxyDecorator: (child, _, _) => Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF151826),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
                  ),
                  child: child,
                ),
              ),
              itemBuilder: (context, i) => _StepRow(
                key: ValueKey('$i ${steps[i].label}'),
                step: steps[i],
                index: i,
                count: steps.length,
                onChange: (s) => AutoplayOrder.save([...steps]..[i] = s),
                onMove: (d) => move(i, i + d),
                onRemove: () => AutoplayOrder.save([...steps]..removeAt(i)),
              ),
            ),
          SettingsRow(
            title: steps.isEmpty ? 'No steps yet' : 'Another step',
            subtitle: steps.isEmpty ? 'Autoplay decides by itself: 4K first, then the best sound' : 'It goes at the bottom: set it, then move it to where it belongs',
            trailing: SettingsSmallButton(label: 'Add a step', icon: Icons.add_rounded, primary: steps.isEmpty, onTap: () => AutoplayOrder.save([...steps, const AutoplayStep()])),
          ),
          if (steps.isEmpty)
            SettingsRow(
              title: 'Start from an example',
              subtitle: '4K, then 1080p with Atmos 7.1, then with Dolby Digital 7.1, then with 5.1, then any 1080p',
              trailing: SettingsSmallButton(label: 'Use it', icon: Icons.auto_awesome_rounded, onTap: () => AutoplayOrder.save(_example)),
            )
          else ...[
            SettingsRow(
              title: 'When no step has a source',
              subtitle: 'On: play the best of what there is. Off: open the sources list to pick from',
              trailing: SettingsToggle(AppSettings.autoplayRest),
            ),
            SettingsRow(
              title: 'Clear the order',
              subtitle: 'Back to deciding by itself',
              trailing: SettingsSmallButton(label: 'Clear', icon: Icons.restart_alt_rounded, onTap: () => AutoplayOrder.save(const [])),
            ),
          ],
        ],
      );
    },
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step, required this.index, required this.count, required this.onChange, required this.onMove, required this.onRemove});
  final AutoplayStep step;
  final int index;
  final int count;
  final ValueChanged<AutoplayStep> onChange;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final s = step;
    final phone = Layout.isPhone(context);
    final handle = ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.only(right: 10),
          child: Icon(Icons.drag_indicator_rounded, size: 20, color: VyseColors.textFaint),
        ),
      ),
    );
    final badge = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), color: VyseColors.accent.withValues(alpha: .16)),
      child: Text('${index + 1}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: VyseColors.accent)),
    );
    final picks = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _StepPick(
          any: 'Any quality',
          value: s.quality,
          options: AutoplayStep.qualities,
          onPick: (v) => onChange(AutoplayStep(quality: v, audio: s.audio, channels: s.channels)),
        ),
        _StepPick(
          any: 'Any sound',
          value: s.audio,
          options: AutoplayStep.audios,
          label: (a) => a == 'Atmos' ? 'Dolby Atmos' : a,
          onPick: (v) => onChange(AutoplayStep(quality: s.quality, audio: v, channels: s.channels)),
        ),
        _StepPick(
          any: 'Any channels',
          value: s.channels,
          options: AutoplayStep.layouts,
          label: (c) => c == '2.0' ? 'Stereo' : c,
          onPick: (v) => onChange(AutoplayStep(quality: s.quality, audio: s.audio, channels: v)),
        ),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Try it sooner', onTap: index == 0 ? null : () => onMove(-1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Try it later', onTap: index == count - 1 ? null : () => onMove(1)),
        const SizedBox(width: 4),
        SettingsIconAction(icon: Icons.close_rounded, tooltip: 'Remove this step', danger: true, onTap: onRemove),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (index > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [handle, badge, const SizedBox(width: 14), Expanded(child: picks)]),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(children: [handle, badge, const SizedBox(width: 16), Expanded(child: picks), const SizedBox(width: 16), controls]),
        ),
      ],
    );
  }
}

/// One part of a step: a menu of what it can ask for, with "Any" on top.
class _StepPick extends StatelessWidget {
  const _StepPick({required this.any, required this.value, required this.options, required this.onPick, this.label});
  final String any;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onPick;
  final String Function(String)? label;

  String _name(String o) => label?.call(o) ?? o;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '',
    color: VyseColors.surfaceHi,
    initialValue: value ?? '',
    onSelected: (v) => onPick(v.isEmpty ? null : v),
    itemBuilder: (_) => [
      PopupMenuItem(value: '', height: 38, child: Text(any)),
      for (final o in options) PopupMenuItem(value: o, height: 38, child: Text(_name(o))),
    ],
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
      decoration: BoxDecoration(
        color: value == null ? VyseColors.ink.withValues(alpha: .06) : VyseColors.accent.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value == null ? any : _name(value!),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: value == null ? VyseColors.textDim : VyseColors.text),
          ),
          const SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, size: 18, color: VyseColors.textDim),
        ],
      ),
    ),
  );
}
