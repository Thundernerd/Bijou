import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../profiles/profile_stores.dart';
import 'account.dart';

class SyncSource {
  const SyncSource({
    required this.kind,
    required this.snapshot,
    required this.apply,
    required this.changes,
    this.timeOf,
    this.remoteWinsFirst = false,
    this.merge,
  });

  final String kind;

  final Future<Map<String, Map<String, dynamic>>> Function() snapshot;

  final Future<void> Function(String key, Map<String, dynamic>? data) apply;

  final Listenable changes;

  /// The item's own last-changed time in ms, if it has one.
  final int? Function(Map<String, dynamic> data)? timeOf;

  /// On the very first sync with an account, the account's copy beats the device's (settings).
  final bool remoteWinsFirst;

  /// Combines items both sides changed instead of newest-wins; an older account copy is merged, not
  /// ignored, and whatever the device has that the account lacks goes up.
  final Map<String, dynamic> Function(Map<String, dynamic> mine, Map<String, dynamic> theirs)? merge;
}

class _Known {
  const _Known(this.hash, this.time, this.deleted);
  final int hash;
  final int time;
  final bool deleted;

  List<Object> toJson() => [hash, time, if (deleted) 1];
  static _Known fromJson(List<dynamic> j) => _Known(j[0] as int, j[1] as int, j.length > 2);
}

class _Remote {
  const _Remote(this.id, this.data, this.time, this.deleted);
  final String id;
  final Map<String, dynamic> data;
  final int time;
  final bool deleted;

  static _Remote of(RecordModel r) => _Remote(
    r.id,
    Map<String, dynamic>.from((r.data['data'] as Map?) ?? const {}),
    r.getIntValue('updated_ms'),
    r.getBoolValue('deleted'),
  );
}

/// How a full merge with the account ended.
enum AccountSyncResult {
  synced,
  offline,
  failed,

  /// Not signed in, or paused for a profile switch: nothing was tried.
  skipped,

  /// The account changed (signed out, or another one) while it ran.
  cancelled,
}

/// Newest-wins two-way sync. Removals leave a `deleted` row so other devices don't bring them back.
class AccountSync {
  static final _sources = <String, SyncSource>{};
  static final status = ValueNotifier<String>('');
  static String? _user;
  static Map<String, Map<String, _Known>> _known = {};
  static final _ids = <String, String>{}; // "kind/key" -> record id
  static UnsubscribeFunc? _unsub;
  static final _timers = <String, Timer>{};
  static Future<AccountSyncResult>? _merging;

  /// Realtime events that came in during a merge, applied once it ends: applied mid-merge, they
  /// would make the merge's earlier snapshot of this device look like a local edit made now.
  static List<RecordSubscriptionEvent>? _held;
  static SharedPreferences? _prefs;

  /// The longest one request to the account may take: a page of the read, a send, opening realtime.
  /// The client itself never gives up on a stalled connection, and a merge that never ends holds
  /// every realtime event and every send behind it, and every Sync now would join it.
  @visibleForTesting
  static Duration requestTimeout = const Duration(seconds: 20);

  static RecordService get _col => Account.pb.collection('user_items');

  static Future<void> initialize(List<SyncSource> sources) async {
    _prefs = await SharedPreferences.getInstance();
    for (final s in sources) {
      _sources[s.kind] = s;
      s.changes.addListener(() => _onLocal(s.kind));
    }
    Account.user.addListener(_onAccount);
    _onAccount();
  }

  static bool _paused = false;

  static void pause() {
    _paused = true;
    _stop();
    _user = null;
    _merging = null;
  }

  static void resume() {
    _paused = false;
    _onAccount();
  }

  static void _onAccount() {
    if (_paused) return;
    final id = Account.user.value?.id;
    if (id == _user) return;
    _stop();
    _user = id;
    if (id == null) {
      status.value = '';
      return;
    }
    _known = _loadKnown(id);
    _startMerge();
  }

  /// Only the merge that set [_merging] clears it, so an older one ending never hides a newer one.
  static Future<AccountSyncResult> _startMerge() {
    final f = _merge();
    _merging = f;
    f.whenComplete(() {
      if (identical(_merging, f)) _merging = null;
    }).ignore();
    return f;
  }

  /// Runs the full two-way merge again (the one sign-in runs), for the changes no realtime event
  /// brought: while asleep, offline, or after the connection dropped. Joins a merge already running
  /// instead of starting a second one, and does nothing when signed out or paused.
  static Future<AccountSyncResult> syncNow() async {
    if (_paused || _user == null) return AccountSyncResult.skipped;
    final running = _merging;
    if (running != null) return running;
    // sends already on their way land first (they never throw)
    await Future.wait(_sending.values.toList());
    if (_paused || _user == null) return AccountSyncResult.skipped;
    return _merging ?? _startMerge();
  }

  static void _stop() {
    _unsub?.call();
    _unsub = null;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _sending.clear();
    _ids.clear();
  }

  /// Never change: data saved under the old prefix would be read as items removed here.
  static const _knownPrefix = 'sync.known.';

  static final store = ProfileStore(name: 'accountKnown', prefixes: const {_knownPrefix}, signIn: true);

  static Map<String, Map<String, _Known>> _loadKnown(String user) {
    try {
      final raw = _prefs?.getString('$_knownPrefix$user');
      if (raw == null) return {};
      return {
        for (final k in (json.decode(raw) as Map<String, dynamic>).entries)
          k.key: {for (final e in (k.value as Map<String, dynamic>).entries) e.key: _Known.fromJson(e.value as List)},
      };
    } catch (_) {
      return {};
    }
  }

  static Timer? _saveKnownTimer;
  static void _saveKnown() {
    final user = _user;
    if (user == null) return;
    _saveKnownTimer?.cancel();
    _saveKnownTimer = Timer(const Duration(milliseconds: 500), () {
      _prefs?.setString(
        '$_knownPrefix$user',
        json.encode({for (final k in _known.entries) k.key: {for (final e in k.value.entries) e.key: e.value.toJson()}}),
      );
    });
  }

  static Future<AccountSyncResult> _merge() async {
    final user = _user;
    if (user == null) return AccountSyncResult.skipped;
    status.value = 'Syncing…';
    final held = _held = <RecordSubscriptionEvent>[];
    try {
      final rows = await _fetchAll();
      if (_user != user) return AccountSyncResult.cancelled;
      final remote = <String, Map<String, _Remote>>{};
      for (final r in rows) {
        final kind = r.getStringValue('kind'), key = r.getStringValue('key');
        _ids['$kind/$key'] = r.id;
        (remote[kind] ??= {})[key] = _Remote.of(r);
      }

      final ups = <(String, String, Map<String, dynamic>?, int)>[];
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final src in _sources.values) {
        final local = await src.snapshot();
        final known = _known[src.kind] ??= {};
        final first = known.isEmpty;
        final theirs = remote[src.kind] ?? const {};
        for (final key in {...local.keys, ...known.keys, ...theirs.keys}) {
          final l = local[key], k = known[key], r = theirs[key];
          int? tL;
          var goneHere = false;
          if (l != null) {
            final h = _hash(l);
            tL = src.timeOf?.call(l) ?? (k != null && !k.deleted && k.hash == h ? k.time : (first && src.remoteWinsFirst ? 0 : now));
          } else if (k != null) {
            goneHere = true;
            tL = k.deleted ? k.time : now;
          }

          if (r == null) {
            if (l != null) {
              ups.add((src.kind, key, l, tL!));
            } else if (goneHere) {
              known[key] = _Known(0, tL!, true);
            }
            continue;
          }
          if (l == null && !goneHere) {
            await _applyRemote(src, key, r);
            continue;
          }
          final merge = src.merge;
          if (merge != null && l != null && !r.deleted && _hash(l) != _hash(r.data)) {
            final both = merge(l, r.data);
            final t = math.max(tL!, r.time);
            if (_hash(both) != _hash(l)) {
              await _applyRemote(src, key, _Remote(r.id, both, t, false));
            } else {
              known[key] = _Known(_hash(l), t, false);
            }
            if (_hash(both) != _hash(r.data)) ups.add((src.kind, key, both, t));
            continue;
          }
          if (tL! > r.time) {
            ups.add((src.kind, key, goneHere ? null : l, tL));
          } else if (r.time > tL || (l != null && _hash(l) != _hash(r.data))) {
            await _applyRemote(src, key, r);
          } else {
            known[key] = _Known(goneHere ? 0 : _hash(l!), tL, goneHere);
          }
        }
      }
      await _pushMany(ups);
      _saveKnown();
      if (_user != user) return AccountSyncResult.cancelled;
      await _subscribe(user);
      if (_user != user) return AccountSyncResult.cancelled;
      status.value = 'Synced';
      return AccountSyncResult.synced;
    } catch (e) {
      if (_user != user) return AccountSyncResult.cancelled;
      status.value = _offline(e) ? 'Offline · will sync when back' : 'Sync paused';
      return _offline(e) ? AccountSyncResult.offline : AccountSyncResult.failed;
    } finally {
      // a newer merge (another account) keeps its own; this account's events are applied now
      if (identical(_held, held)) {
        _held = null;
        if (_user == user) held.forEach(_onEvent);
      }
    }
  }

  /// A stall counts as offline: the connection is what went, not the account.
  static bool _offline(Object e) => (e is ClientException && e.statusCode == 0) || e is TimeoutException;

  /// Every row of the account, a page at a time, each page under [requestTimeout].
  static Future<List<RecordModel>> _fetchAll() async {
    final fetch = debugFetch;
    if (fetch != null) return fetch().timeout(requestTimeout);
    final rows = <RecordModel>[];
    for (var page = 1; ; page++) {
      final list = await _col.getList(page: page, perPage: 500, skipTotal: true).timeout(requestTimeout);
      rows.addAll(list.items);
      if (list.items.length < list.perPage) return rows;
    }
  }

  static Future<void> _applyRemote(SyncSource src, String key, _Remote r) async {
    final known = _known[src.kind] ??= {};
    // record it first, so the change this causes isn't sent straight back
    known[key] = _Known(r.deleted ? 0 : _hash(r.data), r.time, r.deleted);
    try {
      await src.apply(key, r.deleted ? null : r.data);
    } catch (_) {}
    _saveKnown();
  }

  /// Opens a new subscription, and only then closes the old one: if opening fails (the connection
  /// dropped just now), the old one, which reconnects by itself, keeps bringing changes. Throws only
  /// when there is no old one to keep.
  static Future<void> _subscribe(String user) async {
    // Its own listener with its own [open] flag, so a closed or failed subscription applies nothing
    // even while pocketbase still calls it.
    var open = true;
    void listener(RecordSubscriptionEvent e) {
      if (open) _onEvent(e);
    }

    final UnsubscribeFunc fresh;
    Future<UnsubscribeFunc>? opening;
    try {
      final subscribe = debugSubscribe;
      opening = subscribe != null ? subscribe(listener) : _col.subscribe('*', listener);
      fresh = await opening.timeout(requestTimeout);
    } catch (e) {
      open = false; // a listener the failed open left behind never applies anything
      // one that opens after all, too late, is closed again
      if (e is TimeoutException) opening?.then((close) => close()).ignore();
      if (_unsub == null) rethrow;
      return;
    }
    Future<void> close() {
      open = false;
      return fresh();
    }

    if (_user != user) {
      unawaited(close().catchError((Object _) {}));
      return;
    }
    final old = _unsub;
    _unsub = close;
    try {
      await old?.call();
    } catch (_) {}
  }

  static void _onEvent(RecordSubscriptionEvent e) {
    final held = _held;
    if (held != null) {
      held.add(e);
      return;
    }
    final r = e.record;
    if (r == null || _user == null) return;
    final kind = r.getStringValue('kind'), key = r.getStringValue('key');
    if (!_sources.containsKey(kind)) return;
    if (e.action == 'delete') {
      _ids.remove('$kind/$key');
      return;
    }
    _ids['$kind/$key'] = r.id;
    _onRemote(kind, key, _Remote.of(r));
  }

  static void _onRemote(String kind, String key, _Remote remote) {
    final src = _sources[kind];
    if (src == null || _user == null) return;
    final k = _known[kind]?[key];
    final same = k != null && k.deleted == remote.deleted && (remote.deleted || k.hash == _hash(remote.data));
    if (same) return; // our own change coming back
    if (src.merge == null) {
      if (k != null && remote.time < k.time) return; // older than what we have
      _applyRemote(src, key, remote);
      return;
    }
    // Merge kinds: even an older copy may hold something this device lacks (and vice versa).
    _applyRemote(src, key, remote).then((_) => _onLocal(kind));
  }

  @visibleForTesting
  static void debugRemote(String kind, String key, Map<String, dynamic> data, int time) => _onRemote(kind, key, _Remote('test', data, time, false));

  @visibleForTesting
  static void debugSignIn(
    String? user, {
    Future<void> Function(String kind, String key, Map<String, dynamic> body)? send,
    Future<List<RecordModel>> Function()? fetch,
    Future<UnsubscribeFunc> Function(RecordSubscriptionFunc onEvent)? subscribe,
  }) {
    _stop();
    _user = user;
    _known = {};
    _merging = null;
    _paused = false;
    debugSend = send;
    debugFetch = fetch;
    debugSubscribe = subscribe;
  }

  /// Stands in for reading every row of the account.
  @visibleForTesting
  static Future<List<RecordModel>> Function()? debugFetch;

  /// Stands in for the realtime subscription.
  @visibleForTesting
  static Future<UnsubscribeFunc> Function(RecordSubscriptionFunc onEvent)? debugSubscribe;

  @visibleForTesting
  static Future<void> Function(String kind, String key, Map<String, dynamic> body)? debugSend;

  @visibleForTesting
  static void debugSources(List<SyncSource> sources) {
    for (final s in sources) {
      _sources[s.kind] = s;
      s.changes.addListener(() => _onLocal(s.kind));
    }
  }

  static void _onLocal(String kind) {
    if (_user == null || _paused) return;
    _timers[kind]?.cancel();
    _timers[kind] = Timer(const Duration(milliseconds: 300), () => _pushChanges(kind));
  }

  // One send at a time for each kind: two of the same item, started close together, could
  // reach the account in the wrong order and leave it with the older one.
  static final _sending = <String, Future<void>>{};
  static Future<void> _pushChanges(String kind) =>
      _sending[kind] = (_sending[kind] ?? Future<void>.value()).then((_) => _pushNow(kind)).catchError((Object _) {});

  static Future<void> _pushNow(String kind) async {
    await _merging; // never race the full merge
    final src = _sources[kind];
    if (src == null || _user == null) return;
    final local = await src.snapshot();
    final known = _known[kind] ??= {};
    final now = DateTime.now().millisecondsSinceEpoch;
    final ups = <(String, String, Map<String, dynamic>?, int)>[];
    local.forEach((key, data) {
      final k = known[key];
      if (k == null || k.deleted || k.hash != _hash(data)) ups.add((kind, key, data, src.timeOf?.call(data) ?? now));
    });
    for (final e in known.entries) {
      if (!e.value.deleted && !local.containsKey(e.key)) ups.add((kind, e.key, null, now));
    }
    if (ups.isEmpty) return;
    try {
      await _pushMany(ups);
      _saveKnown();
      status.value = 'Synced';
    } catch (e) {
      status.value = _offline(e) ? 'Offline · will sync when back' : 'Sync paused';
    }
  }

  static Future<void> _pushMany(List<(String, String, Map<String, dynamic>?, int)> ups) async {
    final user = _user;
    if (user == null || ups.isEmpty) return;
    Map<String, dynamic> body(String kind, String key, Map<String, dynamic>? data, int t) => {
      'user': user,
      'kind': kind,
      'key': key,
      'data': data ?? const {},
      'updated_ms': t,
      'deleted': data == null,
    };

    // Mark items known when sent, not on the answer: the account's echo can arrive first and was
    // otherwise applied as another device's change, undoing newer local edits. Forgotten again on failure.
    final mine = <String, _Known>{}, before = <String, _Known?>{};
    void remember(String kind, String key, Map<String, dynamic>? data, int t) {
      final known = _known[kind] ??= {};
      before['$kind/$key'] = known[key];
      known[key] = mine['$kind/$key'] = _Known(data == null ? 0 : _hash(data), t, data == null);
    }

    void forget(String kind, String key) {
      final known = _known[kind];
      if (known == null || !identical(known[key], mine['$kind/$key'])) return; // something newer is recorded
      final was = before['$kind/$key'];
      if (was == null) {
        known.remove(key);
      } else {
        known[key] = was;
      }
    }

    Future<void> one((String, String, Map<String, dynamic>?, int) up) async {
      final (kind, key, data, t) = up;
      remember(kind, key, data, t);
      try {
        await _pushOne(body(kind, key, data, t), kind, key).timeout(requestTimeout);
      } catch (_) {
        forget(kind, key);
        rethrow;
      }
    }

    if (ups.length > 3 && debugSend == null) {
      for (var i = 0; i < ups.length; i += 100) {
        final chunk = ups.skip(i).take(100).toList();
        final batch = Account.pb.createBatch();
        for (final (kind, key, data, t) in chunk) {
          final id = _ids['$kind/$key'];
          if (id != null) {
            batch.collection('user_items').update(id, body: body(kind, key, data, t));
          } else {
            batch.collection('user_items').create(body: body(kind, key, data, t));
          }
          remember(kind, key, data, t);
        }
        void forgetChunk() {
          for (final (kind, key, _, _) in chunk) {
            forget(kind, key);
          }
        }

        try {
          final results = await batch.send().timeout(requestTimeout);
          for (var j = 0; j < chunk.length && j < results.length; j++) {
            final (kind, key, _, _) = chunk[j];
            final b = results[j].body;
            if (b is Map && b['id'] is String) _ids['$kind/$key'] = b['id'] as String;
          }
        } on ClientException catch (e) {
          forgetChunk();
          if (_offline(e)) rethrow;
          // a row may already exist (another device); fall back to one at a time
          for (final up in chunk) {
            await one(up);
          }
        } catch (_) {
          forgetChunk();
          rethrow;
        }
      }
      return;
    }
    for (final up in ups) {
      await one(up);
    }
  }

  static Future<void> _pushOne(Map<String, dynamic> body, String kind, String key) async {
    final send = debugSend;
    if (send != null) return send(kind, key, body);
    final id = _ids['$kind/$key'];
    try {
      final rec = id != null ? await _col.update(id, body: body) : await _col.create(body: body);
      _ids['$kind/$key'] = rec.id;
    } on ClientException catch (e) {
      if (_offline(e)) rethrow;
      // already there (made elsewhere) or gone: find the row by its key and update it
      final existing = await _col
          .getFirstListItem(Account.pb.filter('kind = {:k} && key = {:key}', {'k': kind, 'key': key}))
          .then<RecordModel?>((r) => r, onError: (Object _) => null);
      final rec = existing != null ? await _col.update(existing.id, body: body) : await _col.create(body: body);
      _ids['$kind/$key'] = rec.id;
    }
  }

  static int _hash(Map<String, dynamic> data) {
    final s = json.encode(_canon(data));
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  static Object? _canon(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => '$k').toList()..sort();
      return {for (final k in keys) k: _canon(v[k])};
    }
    if (v is List) return v.map(_canon).toList();
    if (v is double && v == v.roundToDouble() && v.abs() < 1e15) return v.toInt();
    return v;
  }
}
