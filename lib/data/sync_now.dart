import 'dart:async';

import 'package:flutter/material.dart';

import 'account/account.dart';
import 'account/account_sync.dart';
import 'app_settings.dart';
import 'lan_sync/lan_bubble_sync.dart';
import 'trackers/tracker.dart';
import 'trackers/tracker_hub.dart';
import 'trackers/watched_sync.dart';

enum SyncOutcome { ok, offline, failed, nobodyNearby, skipped, cancelled }

/// One thing Sync now brings this device up to date from.
class SyncNowSource {
  const SyncNowSource({required this.name, required this.listens, required this.setUp, required this.run, this.failedAs});

  /// What the toast calls it, and the key of its result.
  final String name;

  /// What [setUp] depends on, so the button shows and hides as it changes.
  final List<Listenable> listens;

  /// Whether this device has it set up (only those run).
  final bool Function() setUp;

  /// How each part of it went, by name.
  final Future<Map<String, SyncOutcome>> Function() run;

  /// What it reports when [run] throws or takes too long; `{name: failed}` when not given.
  final Map<String, SyncOutcome> Function()? failedAs;
}

/// How one Sync now went, and the toast that says so.
class SyncReport {
  SyncReport(Map<String, SyncOutcome> parts) : parts = Map.unmodifiable(parts), _toast = _toastFor(parts);

  final Map<String, SyncOutcome> parts;
  final ({String text, IconData icon, bool failed})? _toast;

  /// Null when there is nothing worth saying (every part skipped or cancelled).
  String? get message => _toast?.text;
  IconData get icon => _toast?.icon ?? Icons.cloud_done_rounded;

  /// Stays up longer: something didn't sync.
  bool get failed => _toast?.failed ?? false;

  static String _either(List<String> names, String last) =>
      names.length == 1 ? names.single : '${names.sublist(0, names.length - 1).join(', ')} $last ${names.last}';

  static ({String text, IconData icon, bool failed})? _toastFor(Map<String, SyncOutcome> all) {
    final parts = {
      for (final e in all.entries)
        if (e.value != SyncOutcome.skipped && e.value != SyncOutcome.cancelled) e.key: e.value,
    };
    if (parts.isEmpty) return null;
    final account = parts[SyncNow.account];
    if (account == SyncOutcome.offline) {
      return (text: "Couldn't reach your account · you're offline", icon: Icons.cloud_off_rounded, failed: true);
    }
    if (account == SyncOutcome.failed) return (text: "Couldn't sync with your account", icon: Icons.error_outline, failed: true);
    final nobody = parts[SyncNow.nearby] == SyncOutcome.nobodyNearby;
    if (nobody && parts.length == 1) {
      return (text: 'No other devices found nearby', icon: Icons.devices_other_rounded, failed: true);
    }
    final failed = [for (final e in parts.entries) if (e.value == SyncOutcome.failed || e.value == SyncOutcome.offline) e.key];
    final anyOk = parts.values.contains(SyncOutcome.ok);
    if (failed.isNotEmpty && !anyOk) return (text: "Couldn't reach ${_either(failed, 'or')}", icon: Icons.error_outline, failed: true);
    if (failed.isNotEmpty) {
      return (text: "Synced · ${_either(failed, 'and')} couldn't be reached", icon: Icons.error_outline, failed: true);
    }
    if (nobody) return (text: 'Synced · no other devices found nearby', icon: Icons.cloud_done_rounded, failed: false);
    return (text: 'Up to date', icon: Icons.cloud_done_rounded, failed: false);
  }
}

/// Brings this device up to date from every sync it has set up (the account, paired devices nearby,
/// Trakt and Simkl), all at once, with the rules those syncs already have.
abstract final class SyncNow {
  static const account = 'your account';
  static const nearby = 'nearby devices';

  static final running = ValueNotifier<bool>(false);

  /// The longest any one source is waited for.
  @visibleForTesting
  static Duration timeout = const Duration(seconds: 60);

  static List<SyncNowSource>? _debug;
  static List<SyncNowSource>? _real;
  static List<SyncNowSource> get _sources => _debug ?? (_real ??= _realSources());

  static List<SyncNowSource>? _changesFor;
  static Listenable? _changes;

  /// Changes when [running] or [available] may have.
  static Listenable get changes {
    final s = _sources;
    if (!identical(s, _changesFor)) {
      _changesFor = s;
      _changes = Listenable.merge([running, for (final src in s) ...src.listens]);
    }
    return _changes!;
  }

  /// Whether anything is set up to sync from (the button shows only then).
  static bool get available => _sources.any((s) => s.setUp());

  /// Null when a sync was already running (this one started nothing).
  static Future<SyncReport?> run() async {
    if (running.value) return null;
    running.value = true;
    try {
      final on = [for (final s in _sources) if (s.setUp()) s];
      final results = await Future.wait([for (final s in on) _one(s)]);
      return SyncReport({for (final r in results) ...r});
    } finally {
      running.value = false;
    }
  }

  static Future<Map<String, SyncOutcome>> _one(SyncNowSource s) {
    Map<String, SyncOutcome> failed([Object? _]) => s.failedAs?.call() ?? {s.name: SyncOutcome.failed};
    return Future.sync(s.run).timeout(timeout).then((r) => r, onError: failed);
  }

  /// Null puts back the real sources.
  @visibleForTesting
  static void debugSources(List<SyncNowSource>? sources) {
    _debug = sources;
    running.value = false;
  }

  static const _trackers = [TrackerId.trakt, TrackerId.simkl];

  static List<SyncNowSource> _realSources() => [
    SyncNowSource(
      name: account,
      listens: [Account.user],
      setUp: () => Account.signedIn,
      run: () async => {
        account: switch (await AccountSync.syncNow()) {
          AccountSyncResult.synced => SyncOutcome.ok,
          AccountSyncResult.offline => SyncOutcome.offline,
          AccountSyncResult.failed => SyncOutcome.failed,
          AccountSyncResult.skipped => SyncOutcome.skipped,
          AccountSyncResult.cancelled => SyncOutcome.cancelled,
        },
      },
    ),
    SyncNowSource(
      name: nearby,
      // (not isRunning: nothing says when its server starts or stops)
      listens: [LanBubbleSync.instance.config],
      setUp: () => LanBubbleSync.instance.config.value.enabled && LanBubbleSync.instance.config.value.paired,
      run: () async => {nearby: await LanBubbleSync.instance.syncAllPeers() > 0 ? SyncOutcome.ok : SyncOutcome.nobodyNearby},
    ),
    SyncNowSource(
      name: 'Trakt or Simkl',
      listens: [TrackerHub.states, AppSettings.traktScrobble, AppSettings.simklScrobble],
      setUp: () => _trackers.any(TrackerHub.watchedOn),
      run: () async {
        final r = await WatchedSync.pullReport(on: TrackerHub.watchedOn, force: true, waitIfBusy: true);
        return {
          for (final MapEntry(key: id, value: o) in r.services.entries)
            id.label: switch (o) {
              PullOutcome.ok => SyncOutcome.ok,
              PullOutcome.failed => SyncOutcome.failed,
              PullOutcome.skipped => SyncOutcome.skipped,
            },
        };
      },
      failedAs: () => {for (final id in _trackers) if (TrackerHub.watchedOn(id)) id.label: SyncOutcome.failed},
    ),
  ];
}
