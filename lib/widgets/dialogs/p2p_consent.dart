import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/app_settings.dart';

Future<bool> allowP2p(BuildContext context) async {
  if (AppSettings.p2pStreaming.value) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: VyseColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Allow P2P streaming?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 380,
        child: Text(
          'This source streams peer to peer, so you connect '
          'directly to other people sharing it. They can see your IP address and your internet provider.\n\n'
          'Allowing turns on P2P streaming. You can turn it off any time in your Playback settings.',
          style: TextStyle(color: VyseColors.textDim, height: 1.5),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: VyseColors.accent, foregroundColor: VyseColors.onAccent),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Allow', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  AppSettings.p2pStreaming.set(true);
  return true;
}
