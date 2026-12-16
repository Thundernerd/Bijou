import 'data/account/account.dart';
import 'data/account/account_sync.dart';
import 'data/app_settings.dart';
import 'data/catalog/tmdb.dart' show MyList;
import 'data/playback/watch_progress.dart';
import 'data/profiles/profile_stores.dart';
import 'data/sources/debrid/debrid.dart' show Debrid;
import 'data/trackers/tracker_hub.dart';
import 'screens/home/up_next.dart' show UpNext;

/// Order is the sync and backup order.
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

void registerAppStores() => ProfileStores.register(appStores);
