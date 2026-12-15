// The stores of saved data, each declared once, next to its own code (WatchProgress.store,
// MyList.store, AppSettings.store, ...), and registered together as the app starts
// (profile_store_list.dart). Everything that has to know "every store" reads it from here:
//
// - a profile's own data ([owns]): what Profiles sets aside and puts back on a switch
//   (data/profiles/profiles.dart), and copies nothing else of;
// - reading it again after a switch ([reloadAll], screens/profiles/profile_switch.dart);
// - loading it as the app starts ([load], main.dart);
// - syncing it ([syncSources]: AccountSync, LanBubbleSync) and backing it up (SettingsBackup),
//   which works whether LAN sync has started or not.
//
// A store left out of the list is left out everywhere at once, and a store in it can't be
// forgotten by one of them.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_sync.dart' show SyncSource;

/// When a store reads its saved data as the app starts (main.dart).
enum StoreLoad {
  /// Before anything else: what the rest of the start reads (the settings).
  first,

  /// All together, before the first frame.
  withFirstFrame,

  /// Once syncing has its sources, not waited for.
  afterSync,
}

/// Data of a store kept outside the saved preferences (the keychain, a file), set aside with a
/// profile under [name] in the profile's file and put back with it.
class AsideData {
  const AsideData({required this.name, required this.take, required this.put});

  /// Its name in the profile's file. Never rename: profiles already set aside are read by it.
  final String name;

  /// What there is now (JSON), to keep with the profile going away.
  final Future<Object?> Function() take;

  /// Puts what the profile coming in kept in its place (null: it had none).
  final Future<void> Function(Object? saved) put;
}

/// One store of saved data: which saved keys of it are a profile's own, how it loads and reads
/// them again, and how it syncs.
class ProfileStore {
  const ProfileStore({
    required this.name,
    this.keys = const {},
    this.prefixes = const {},
    this.aside = const [],
    this.load,
    this.loadAt = StoreLoad.withFirstFrame,
    this.reload,
    this.reloadOrder = 2,
    this.sync,
    this.signIn = false,
  });

  /// For logs and tests.
  final String name;

  /// The saved keys that are a profile's own, and the prefixes of the ones it makes up as it
  /// goes (one per account, one per service). None: the store is the device's.
  final Set<String> keys;
  final Set<String> prefixes;

  /// What else a profile keeps of it, outside the saved keys.
  final List<AsideData> aside;

  /// Reads it as the app starts, at [loadAt].
  final Future<void> Function()? load;
  final StoreLoad loadAt;

  /// Reads it again (another profile's is in place). Stores of a lower [reloadOrder] are read
  /// first; those of the same, together.
  final Future<void> Function()? reload;
  final int reloadOrder;

  /// How it travels to the account and to the devices nearby, and into a backup.
  final SyncSource? sync;

  /// Its keys belong to the account signed in: forgotten when the device moves to another
  /// account server ([Profiles.forgetSignIns]).
  final bool signIn;

  /// Whether saved key [k] is this store's, and a profile's own.
  bool owns(String k) => keys.contains(k) || prefixes.any(k.startsWith);
}

abstract final class ProfileStores {
  static final _stores = <String, ProfileStore>{};

  /// Every store, in the order registered.
  static List<ProfileStore> get all => List.unmodifiable(_stores.values);

  /// Adds [stores] (once each, by name: registering one again replaces it).
  static void register(Iterable<ProfileStore> stores) {
    for (final s in stores) {
      _stores[s.name] = s;
    }
  }

  /// Whether saved key [k] is a profile's own (set aside and put back with it) rather than
  /// the device's.
  static bool owns(String k) => _stores.values.any((s) => s.owns(k));

  /// Whether saved key [k] belongs to the account a profile is signed in with.
  static bool ownsSignIn(String k) => _stores.values.any((s) => s.signIn && s.owns(k));

  /// What every store keeps outside the saved keys.
  static Iterable<AsideData> get aside => _stores.values.expand((s) => s.aside);

  /// How every store that syncs does it.
  static List<SyncSource> get syncSources => [for (final s in _stores.values) ?s.sync];

  /// Each store that loads at [at], loading (the caller decides what a failure does).
  static List<Future<void>> loading(StoreLoad at) => [
    for (final s in _stores.values)
      if (s.load != null && s.loadAt == at) s.load!(),
  ];

  /// Every store that loads at [at], loaded.
  static Future<void> load(StoreLoad at) => Future.wait(loading(at));

  /// Every store reads its data again (another profile's is in place), in [ProfileStore.reloadOrder].
  /// One that fails stays as it was; the rest carry on.
  static Future<void> reloadAll() async {
    final orders = {for (final s in _stores.values) if (s.reload != null) s.reloadOrder}.toList()..sort();
    for (final o in orders) {
      await Future.wait([
        for (final s in _stores.values)
          if (s.reload != null && s.reloadOrder == o) Future.sync(s.reload!).catchError((Object e, StackTrace st) => _logged(s)(e, st)),
      ]);
    }
  }

  static void Function(Object e, StackTrace st) _logged(ProfileStore s) => (e, _) => debugPrint('Profiles: ${s.name}: $e');

  /// Tests: no stores.
  @visibleForTesting
  static void debugReset() => _stores.clear();
}
