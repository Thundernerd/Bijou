import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_sync.dart' show SyncSource;

enum StoreLoad {
  first,

  withFirstFrame,

  afterSync,
}

class AsideData {
  const AsideData({required this.name, required this.take, required this.put});

  /// Never rename: profiles already set aside are read by it.
  final String name;

  final Future<Object?> Function() take;

  final Future<void> Function(Object? saved) put;
}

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

  final String name;

  final Set<String> keys;
  final Set<String> prefixes;

  final List<AsideData> aside;

  final Future<void> Function()? load;
  final StoreLoad loadAt;

  final Future<void> Function()? reload;
  final int reloadOrder;

  final SyncSource? sync;

  final bool signIn;

  bool owns(String k) => keys.contains(k) || prefixes.any(k.startsWith);
}

abstract final class ProfileStores {
  static final _stores = <String, ProfileStore>{};

  static List<ProfileStore> get all => List.unmodifiable(_stores.values);

  static void register(Iterable<ProfileStore> stores) {
    for (final s in stores) {
      _stores[s.name] = s;
    }
  }

  static bool owns(String k) => _stores.values.any((s) => s.owns(k));

  static bool ownsSignIn(String k) => _stores.values.any((s) => s.signIn && s.owns(k));

  static Iterable<AsideData> get aside => _stores.values.expand((s) => s.aside);

  static List<SyncSource> get syncSources => [for (final s in _stores.values) ?s.sync];

  static List<Future<void>> loading(StoreLoad at) => [
    for (final s in _stores.values)
      if (s.load != null && s.loadAt == at) s.load!(),
  ];

  static Future<void> load(StoreLoad at) => Future.wait(loading(at));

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

  @visibleForTesting
  static void debugReset() => _stores.clear();
}
