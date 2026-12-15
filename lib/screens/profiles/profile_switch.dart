// Changing profile while VyseTV runs (the user, 2026-12-04: "why do we need an app restart? can
// we make it not restart and smooth"). What plays stops, syncing pauses, the profile's data is
// put in place (data/profiles/profiles.dart), every part of the app that keeps its data in
// memory reads it again, and the account it is signed in with takes over. The pages are then
// built afresh by the caller (Home, for the new profile).

import 'dart:async';

import '../../data/account/account_sync.dart';
import '../../data/lan_sync/lan_bubble_sync.dart';
import '../../data/profiles/profiles.dart';
import '../player/player_page.dart' show MiniPlayer;

/// Puts profile [id]'s data in place while the app runs. Nothing of one profile reaches the
/// other's account or lists on the way.
Future<void> switchProfile(String id) async {
  if (id == Profiles.active.value) return;
  // what plays stops
  MiniPlayer.close();
  // no syncing while the data changes hands
  AccountSync.pause();
  LanBubbleSync.pause();
  try {
    // (and every store reads its data again: data/profiles/profile_stores.dart)
    await Profiles.swapTo(id);
  } finally {
    AccountSync.resume();
    await LanBubbleSync.resume();
  }
}
