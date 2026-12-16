import 'dart:async';

import '../../data/account/account_sync.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/profiles/profiles.dart';
import '../player/player_page.dart' show MiniPlayer;

Future<void> switchProfile(String id) async {
  if (id == Profiles.active.value) return;
  MiniPlayer.close();
  // pause syncing while the data changes hands, so nothing of one profile reaches the other's account
  AccountSync.pause();
  LanBubbleSync.pause();
  try {
    await Profiles.swapTo(id);
  } finally {
    AccountSync.resume();
    await LanBubbleSync.resume();
  }
}
