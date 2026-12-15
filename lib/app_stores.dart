// Every store of saved data the app has, registered once (data/profiles/profile_stores.dart).
// A store declares itself next to its own code; this list is the one place it is added, and
// from then on it is set aside with a profile, read again after a switch, loaded as the app
// starts, synced and backed up.

import 'data/account/account.dart';
import 'data/account/account_sync.dart';
import 'data/app_settings.dart';
import 'data/catalog/tmdb.dart' show MyList;
import 'data/playback/watch_progress.dart';
import 'data/profiles/profile_stores.dart';
import 'data/sources/debrid/debrid.dart' show Debrid;
import 'data/trackers/tracker_hub.dart';
import 'screens/home/up_next.dart' show UpNext;

/// Every store, in the order they sync (and are backed up).
List<ProfileStore> get appStores => [
  WatchProgress.store,
  MyList.store,
  AppSettings.store,
  Debrid.store,
  Account.store,
  AccountSync.store,
  UpNext.store,
  TrackerHub.store,
];

/// Registers [appStores], as the app starts.
void registerAppStores() => ProfileStores.register(appStores);
