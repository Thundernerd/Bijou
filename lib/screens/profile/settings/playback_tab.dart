

import '../../../data/sources/addons.dart';
import '../../../data/sources/torrents.dart';
import '../../../core/platform/tizen_tv.dart';
import '../../../data/playback/playback_report.dart';
import '../../../data/playback/player_engine.dart';
import '../../player/player_info.dart' show showReportCard;
import '../recent_playbacks.dart';

import 'package:flutter/material.dart';

import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/nav_sections.dart';
import '../../../data/downloads/download_folder.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';
import 'subtitles_tab.dart';
import 'downloads_section.dart';
import 'network_section.dart';
import 'torrent_section.dart';

typedef _C = SettingsCatalogue;

/// Settings > Playback > Controllers: game controllers drive the app as a remote does
/// (dpad/gamepad.dart).
class _ControllersSection extends StatelessWidget {
  const _ControllersSection();

  @override
  Widget build(BuildContext context) => SettingsSection(title: 'Controllers', children: [CatalogueRow(_C.gamepad)]);
}

/// Settings → Playback. Each part is a thin view: which of the settings catalogue's entries it
/// shows, in what order; their words, controls and platform rules are the catalogue's.
class PlaybackTab extends StatelessWidget {
  const PlaybackTab({super.key, this.open});
  final ({String? part, int n})? open;

  @override
  Widget build(BuildContext context) => SettingsParts(
    tab: 'Playback',
    open: open,
    parts: [
      SettingsPart('Player', 'The engine, autoplay, picture-in-picture and brightness', Icons.play_circle_outline_rounded, (context) => SettingsSection(
        title: 'Player',
        children: [
          if (_C.engine.available) const _EngineRow(),
          if (_C.autoPip.available) CatalogueRow(_C.autoPip),
          if (_C.preferExternalPlayer.available) CatalogueRow(_C.preferExternalPlayer),
          if (_C.externalPlayerName.available) CatalogueRow(_C.externalPlayerName),
          // (a Samsung TV: what it can't play as it is goes through the converter in the app)
          if (TizenTv.isTv) CatalogueRow(_C.tvConverter),
          CatalogueRow(_C.autoplayBest),
          CatalogueRow(_C.autoSourceSwap),
          CatalogueRow(_C.hideCamStreams),
          CatalogueRow(_C.p2pStreaming),
          CatalogueRow(_C.brightness, scroll: true),
          const _RecentPlaybacksRow(),
        ],
      )),
      SettingsPart('Quality and sound', 'The quality a video starts in, and its language', Icons.high_quality_outlined, (context) => SettingsSection(
        title: 'Quality and sound',
        children: [
          CatalogueRow(_C.preferredQuality),
          CatalogueRow(_C.audioLanguage),
          // (only with a language picked: with "The video's own" there is nothing to look for)
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.audioLanguage,
            builder: (context, l, _) => l.isEmpty ? const SizedBox.shrink() : CatalogueRow(_C.audioServers),
          ),
        ],
      )),
      SettingsPart('Subtitles', 'The language they start in, how they look, and their timing', Icons.closed_caption_outlined, (context) => const SubtitlesTab()),
      SettingsPart('Episodes', 'Next episode, its countdown, skip buttons and seeking', Icons.video_library_outlined, (context) => SettingsSection(
        title: 'Episodes',
        children: [
          CatalogueRow(_C.autoNext),
          CatalogueRow(_C.autoNextSeconds),
          CatalogueRow(_C.seekSeconds),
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

/// Settings → Playback → Player engine (Android TV): Media3 or mpv, from the next video on, and
/// what goes with the engine.
class _EngineRow extends StatelessWidget {
  const _EngineRow();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PlayerEngine.changes,
    builder: (context, _) => Column(
      children: [
        CatalogueRow(_C.engine),
        // (only Media3 hands a video over)
        if (_C.mpvHandOver.available) CatalogueRow(_C.mpvHandOver),
        if (_C.videoDecoding.available) CatalogueRow(_C.videoDecoding),
        CatalogueRow(_C.avoidSoftwareAv1),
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
/// player offers, as the catalogue's four switches (SettingsCatalogue.skips) drawn in one row.
/// Each is on or off by itself; a part whose button is off just plays.
class _SkipButtons extends StatelessWidget {
  const _SkipButtons();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.skipButtonsOff,
    builder: (context, _, _) => SettingsRow(
      title: _C.skipButtons.title,
      subtitle: _C.skipButtons.subtitle,
      below: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(10)),
        child: Wrap(spacing: 2, runSpacing: 2, children: [
          for (final skip in _C.skips)
            Pressable(
              tooltip: '${skip.read() ? 'Stop offering' : 'Offer'} ${skip.spoken}',
              onTap: () => skip.write(!skip.read()),
              builder: (context, hovered, _) {
                final on = skip.read();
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
                    Text(skip.title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
                  ]),
                );
              },
            ),
        ]),
      ),
    ),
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
