import 'dart:async';


import '../../../data/sources/torrents.dart';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../widgets/common.dart';
import '../../../data/settings_catalogue.dart';
import 'catalogue_rows.dart';
import 'settings_kit.dart';

typedef _C = SettingsCatalogue;

/// Settings → Playback → Torrents: how the torrent engine runs on this device (memory, what
/// loads before playing, connections, uploading) and the trackers added to every torrent.
class TorrentSection extends StatelessWidget {
  const TorrentSection({super.key});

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
  Widget build(BuildContext context) => SettingsSection(
    title: 'Torrents',
    subtitle: 'For torrent sources, with P2P streaming on. Changes apply from the next torrent you play',
    children: [
      CatalogueRow(_C.torrentMemory),
      CatalogueRow(_C.torrentPreload),
      CatalogueRow(_C.torrentConnections),
      CatalogueRow(_C.torrentUpload),
      CatalogueRow(_C.publicTrackers),
      // (the catalogue's words; typed into a box of its own here)
      ValueListenableBuilder<String>(
        valueListenable: AppSettings.torrentTrackers,
        builder: (context, _, _) {
          final yours = Torrents.yourTrackers.length;
          return SettingsRow(
            title: _C.trackers.title,
            subtitle: _C.trackers.subtitle,
            trailing: SettingsSmallButton(label: yours == 0 ? 'Add' : 'Edit', icon: yours == 0 ? Icons.add_rounded : Icons.edit_outlined, onTap: () => _editTrackers(context)),
          );
        },
      ),
    ],
  );
}
