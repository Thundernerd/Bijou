import 'dart:async';


import '../../../data/sources/torrents.dart';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// Settings → Playback → Torrents: how the torrent engine runs on this device (memory, what
/// loads before playing, connections, uploading) and the trackers added to every torrent.
class TorrentSection extends StatelessWidget {
  const TorrentSection({super.key});

  static String _size(int mb) => mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';

  Future<void> _editTrackers(BuildContext context) async {
    final c = TextEditingController(text: Torrents.yourTrackers.join('\n'));
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Your trackers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: c,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            style: const TextStyle(fontSize: 13.5, height: 1.4),
            decoration: const InputDecoration(hintText: 'One per line, like udp://tracker.example.org:1337/announce'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (text == null) return;
    final list = Torrents.trackersIn(text);
    AppSettings.torrentTrackers.set(list.join('\n'));
    final words = text.split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toSet();
    final bad = words.length - list.length;
    if (!context.mounted) return;
    final saved = list.isEmpty ? 'No trackers of your own' : '${list.length} ${list.length == 1 ? 'tracker' : 'trackers'} saved';
    showToast(
      context,
      Text(bad > 0 ? '$saved. Left out $bad that ${bad == 1 ? "isn't a tracker" : "aren't trackers"}' : saved, style: const TextStyle(fontSize: 13)),
      icon: bad > 0 ? Icons.info_outline_rounded : Icons.check_circle_rounded,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.torrentMemory, AppSettings.torrentPreload, AppSettings.torrentConnections, AppSettings.torrentTrackers]),
    builder: (context, _) {
      final yours = Torrents.yourTrackers.length;
      return SettingsSection(
        title: 'Torrents',
        subtitle: 'For torrent sources, with P2P streaming on. Changes apply from the next torrent you play',
        children: [
          SettingsRow(
            title: 'Memory',
            subtitle: 'How much of the video is kept ready. More plays smoother; too much can close Bijou on a device with little memory',
            below: SettingsChoice<int>(value: Torrents.memory, options: Torrents.memoryChoices, label: _size, onChanged: AppSettings.torrentMemory.set),
          ),
          SettingsRow(
            title: 'Load before playing',
            subtitle: 'More takes longer to start, with fewer stops early on',
            below: SettingsChoice<int>(value: Torrents.preload, options: Torrents.preloadChoices, label: _size, onChanged: AppSettings.torrentPreload.set),
          ),
          SettingsRow(
            title: 'Connections',
            subtitle: 'Peers per torrent at once. Fewer can help a slow router',
            below: SettingsChoice<int>(value: Torrents.connections, options: Torrents.connectionChoices, label: (v) => '$v', onChanged: AppSettings.torrentConnections.set),
          ),
          SettingsRow(title: 'Upload while watching', subtitle: 'Peers send more to those who share. Off: download only', trailing: SettingsToggle(AppSettings.torrentUpload)),
          SettingsRow(title: 'Public trackers', subtitle: 'Add well-known public trackers to every torrent, to find more peers', trailing: SettingsToggle(AppSettings.publicTrackers)),
          SettingsRow(
            title: 'Your trackers',
            subtitle: yours == 0 ? 'Trackers of your own, added to every torrent' : '$yours added to every torrent',
            trailing: SettingsSmallButton(label: yours == 0 ? 'Add' : 'Edit', icon: yours == 0 ? Icons.add_rounded : Icons.edit_outlined, onTap: () => _editTrackers(context)),
          ),
        ],
      );
    },
  );
}
