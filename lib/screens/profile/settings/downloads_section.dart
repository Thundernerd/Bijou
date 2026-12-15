import 'dart:async';



import 'package:flutter/material.dart';

import '../../../data/downloads/download_folder.dart';
import '../../../data/downloads/downloads.dart' show Downloads;
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// Settings → Playback → Downloads: where new downloads go on this device (a tester's ask,
/// 2026-12-10). A computer picks a folder with Windows' own picker; an Android phone or TV picks
/// a drive, a USB drive or memory card while one is plugged in. What was downloaded before
/// stays where it went.
class DownloadsSection extends StatefulWidget {
  const DownloadsSection({super.key});

  @override
  State<DownloadsSection> createState() => _DownloadsSectionState();
}

class _DownloadsSectionState extends State<DownloadsSection> {
  Future<List<DownloadDrive>>? _drives = DownloadFolder.drives ? DownloadFolder.androidDrives() : null;
  String? _inUse; // the folder new downloads go in now
  bool _reachable = true; // the one picked can be written to

  @override
  void initState() {
    super.initState();
    AppSettings.downloadFolder.addListener(_changed);
    _changed();
  }

  @override
  void dispose() {
    AppSettings.downloadFolder.removeListener(_changed);
    super.dispose();
  }

  Future<void> _changed() async {
    final want = AppSettings.downloadFolder.value;
    final ok = await Downloads.reachable(want);
    final root = await Downloads.instance.root();
    if (mounted) {
      setState(() {
        _reachable = ok;
        _inUse = root.path;
      });
    }
  }

  void _said(String text, IconData icon) => showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);

  Future<void> _pick() async {
    final picked = await DownloadFolder.pick(start: _inUse);
    if (picked == null || !mounted) return;
    if (!await Downloads.reachable(picked)) {
      if (mounted) _said("Bijou can't save to that folder. Pick another one", Icons.block_rounded);
      return;
    }
    DownloadFolder.use(picked);
    if (mounted) _said('New downloads go to $picked', Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = AppSettings.downloadFolder.value;
    final note = Text(
      'What was downloaded before stays where it went.${DownloadFolder.drives ? ' A drive keeps Bijou\'s downloads in its own Bijou folder, which Android removes if Bijou is uninstalled' : ''}',
      style: TextStyle(fontSize: 12.5, color: VyseColors.textFaint, height: 1.4),
    );
    return SettingsSection(
      title: 'Downloads',
      children: [
        if (DownloadFolder.picks)
          SettingsRow(
            title: 'Folder',
            subtitle: [
              _inUse ?? '…',
              if (chosen.isEmpty) '(the usual one)',
              if (!_reachable) "· the folder you picked can't be reached now, so the usual one is used",
            ].join(' '),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (chosen.isNotEmpty) ...[
                  SettingsSmallButton(label: 'Usual folder', icon: Icons.undo_rounded, onTap: () => DownloadFolder.use('')),
                  const SizedBox(width: 8),
                ],
                SettingsSmallButton(label: 'Change', icon: Icons.folder_open_rounded, primary: true, onTap: _pick),
              ],
            ),
            below: note,
          ),
        if (DownloadFolder.drives)
          FutureBuilder<List<DownloadDrive>>(
            future: _drives,
            builder: (context, snap) {
              final drives = snap.data ?? const <DownloadDrive>[];
              final known = drives.any((d) => d.path == chosen);
              return SettingsRow(
                title: 'Drive',
                subtitle: !_reachable || (chosen.isNotEmpty && snap.hasData && !known)
                    ? "The drive you picked isn't plugged in, so downloads go on this device until it's back"
                    : drives.length > 1
                    ? 'Where new downloads go'
                    : 'Plug in a USB drive or put in a memory card to save downloads on it',
                trailing: SettingsSmallButton(
                  label: 'Look again',
                  icon: Icons.refresh_rounded,
                  onTap: () => setState(() => _drives = DownloadFolder.androidDrives()),
                ),
                below: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (drives.length > 1)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SettingsChoice<String>(
                          value: chosen,
                          options: [for (final d in drives) d.path],
                          label: (p) => drives.firstWhere((d) => d.path == p).label,
                          onChanged: DownloadFolder.use,
                        ),
                      ),
                    if (drives.length > 1) const SizedBox(height: 12),
                    note,
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
