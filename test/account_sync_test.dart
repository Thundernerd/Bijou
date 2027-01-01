import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:vyse_tv/data/account/account_sync.dart';

void main() {
  late ValueNotifier<int> value;
  late List<(int, int, Completer<void>)> sent;

  setUp(() {
    value = ValueNotifier<int>(12);
    sent = [];
    AccountSync.debugSources([
      SyncSource(
        kind: 'test_settings',
        snapshot: () async => {
          'lift': {'v': value.value},
        },
        apply: (key, data) async => value.value = (data!['v'] as num).toInt(),
        changes: value,
      ),
    ]);
    AccountSync.debugSignIn('someone', send: (kind, key, body) {
      final answer = Completer<void>();
      sent.add((((body['data'] as Map)['v'] as num).toInt(), body['updated_ms'] as int, answer));
      return answer.future;
    });
  });
  tearDown(() {
    AccountSync.debugSignIn(null);
    AccountSync.requestTimeout = const Duration(seconds: 20);
  });

  Future<void> wait([int ms = 400]) => Future<void>.delayed(Duration(milliseconds: ms));

  test("the account's news of this device's own change is never put back over a newer one", () async {
    value.value = 13;
    await wait();
    expect(sent.map((s) => s.$1), [13], reason: '13 is on its way, and its answer is slow');

    value.value = 14;
    AccountSync.debugRemote('test_settings', 'lift', {'v': 13}, sent[0].$2);
    await wait(0);
    expect(value.value, 14, reason: 'the news of 13 is this device hearing itself');

    sent[0].$3.complete();
    await wait();
    expect(sent.map((s) => s.$1), [13, 14], reason: '14 goes out once 13 has been answered: one at a time');
    AccountSync.debugRemote('test_settings', 'lift', {'v': 13}, sent[0].$2);
    AccountSync.debugRemote('test_settings', 'lift', {'v': 14}, sent[1].$2);
    await wait(0);
    expect(value.value, 14);
    sent[1].$3.complete();
  });

  test("another device's later change still arrives", () async {
    value.value = 13;
    await wait();
    sent[0].$3.complete();
    await wait(0);
    AccountSync.debugRemote('test_settings', 'lift', {'v': 30}, sent[0].$2 + 5000);
    await wait(0);
    expect(value.value, 30);
    await wait();
    expect(sent.map((s) => s.$1), [13], reason: 'and is not sent straight back');
  });

  test('a change that could not be sent goes out again with the next one', () async {
    value.value = 13;
    await wait();
    sent[0].$3.completeError(StateError('no network'));
    await wait(0);
    value.value = 14;
    await wait();
    expect(sent.map((s) => s.$1), [13, 14]);
    sent[1].$3.complete();
    value.value = 15;
    await wait();
    expect(sent.map((s) => s.$1), [13, 14, 15]);
    sent[2].$3.complete();
  });

  group('a kind that combines', () {
    Map<String, dynamic> both(Map<String, dynamic> a, Map<String, dynamic> b) => {
      'eps': ({...(a['eps'] as List), ...(b['eps'] as List)}.toList()..sort()),
      't': [a['t'] as int, b['t'] as int].reduce((x, y) => x > y ? x : y),
    };
    late ValueNotifier<Map<String, dynamic>> show;
    late List<Map<String, dynamic>> pushed;

    setUp(() {
      show = ValueNotifier<Map<String, dynamic>>({'eps': [1], 't': 10});
      pushed = [];
      AccountSync.debugSources([
        SyncSource(
          kind: 'test_progress',
          snapshot: () async => {'show': show.value},
          apply: (key, data) async => show.value = both(show.value, data!),
          changes: show,
          timeOf: (d) => (d['t'] as num?)?.toInt(),
          merge: both,
        ),
      ]);
      AccountSync.debugSignIn('someone', send: (kind, key, body) async {
        if (kind == 'test_progress') pushed.add(Map<String, dynamic>.from(body['data'] as Map));
      });
    });

    test('an older copy from the account is combined, and the result goes up', () async {
      show.value = {'eps': [1], 't': 10};
      await wait();
      expect(pushed, hasLength(1));
      AccountSync.debugRemote('test_progress', 'show', {'eps': [2], 't': 5}, 5);
      await wait();
      expect(show.value, {'eps': [1, 2], 't': 10}, reason: 'its episode 2 is kept here');
      expect(pushed.last, {'eps': [1, 2], 't': 10}, reason: 'and the account gets both');
      final n = pushed.length;
      AccountSync.debugRemote('test_progress', 'show', {'eps': [1, 2], 't': 10}, 10);
      await wait();
      expect(pushed, hasLength(n), reason: 'its own news coming back sends nothing more');
    });
  });

  group('sync now', () {
    Map<String, dynamic> both(Map<String, dynamic> a, Map<String, dynamic> b) => {
      'eps': ({...(a['eps'] as List), ...(b['eps'] as List)}.toList()..sort()),
      't': [a['t'] as int, b['t'] as int].reduce((x, y) => x > y ? x : y),
    };
    late ValueNotifier<Map<String, Map<String, dynamic>>> list;
    late ValueNotifier<Map<String, dynamic>> show;
    late List<RecordModel> rows;
    late List<(String, String, Map<String, dynamic>)> pushed;
    late int fetches, subscribes, unsubscribes;
    late RecordSubscriptionFunc? onEvent;
    Completer<void>? holdFetch;
    Completer<UnsubscribeFunc>? holdSubscribe;
    Object? fetchError, subscribeError;
    void Function()? duringSnapshot;

    RecordModel row(String kind, String key, Map<String, dynamic> data, int t, {bool deleted = false}) =>
        RecordModel({'id': '$kind-$key', 'kind': kind, 'key': key, 'data': data, 'updated_ms': t, 'deleted': deleted});

    void signIn(String? user, {Future<void> Function(String kind, String key, Map<String, dynamic> body)? send}) => AccountSync.debugSignIn(
      user,
      send: send ??
          (kind, key, body) async {
            pushed.add((kind, key, Map<String, dynamic>.from(body['data'] as Map)));
          },
      fetch: () async {
        fetches++;
        if (holdFetch != null) await holdFetch!.future;
        if (fetchError != null) throw fetchError!;
        return rows;
      },
      subscribe: (f) async {
        subscribes++;
        if (subscribeError != null) throw subscribeError!;
        if (holdSubscribe != null) return holdSubscribe!.future;
        onEvent = f;
        return () async => unsubscribes++;
      },
    );

    setUp(() {
      list = ValueNotifier({});
      show = ValueNotifier({'eps': [1], 't': 10});
      rows = [];
      pushed = [];
      fetches = subscribes = unsubscribes = 0;
      onEvent = null;
      holdFetch = null;
      holdSubscribe = null;
      fetchError = subscribeError = null;
      duringSnapshot = null;
      AccountSync.debugSources([
        SyncSource(
          kind: 'now_list',
          snapshot: () async {
            final s = {...list.value};
            duringSnapshot?.call();
            return s;
          },
          apply: (key, data) async => list.value = {...list.value..remove(key), key: ?data},
          changes: list,
          timeOf: (d) => (d['a'] as num?)?.toInt(),
        ),
        SyncSource(
          kind: 'now_progress',
          snapshot: () async => {'show': show.value},
          apply: (key, data) async => show.value = both(show.value, data!),
          changes: show,
          timeOf: (d) => (d['t'] as num?)?.toInt(),
          merge: both,
        ),
      ]);
      signIn('someone');
    });

    Iterable<(String, Map<String, dynamic>)> pushedOf(String kind) => [for (final p in pushed) if (p.$1 == kind) (p.$2, p.$3)];

    test('brings in what the account has that no event brought, and sends up what it lacks', () async {
      list.value = {'here': {'a': 50}};
      rows = [row('now_list', 'there', {'a': 100}, 100)];
      expect(await AccountSync.syncNow(), AccountSyncResult.synced);
      expect(list.value.keys, containsAll(['here', 'there']), reason: "the other device's title is on this one");
      expect(pushedOf('now_list').map((p) => p.$1), ['here'], reason: 'and this one went up');
      expect(AccountSync.status.value, 'Synced');
    });

    test('keeps the rules it has: the newer side wins, and a combining kind combines', () async {
      list.value = {
        'mine': {'a': 200, 'v': 'here'},
        'theirs': {'a': 100, 'v': 'here'},
      };
      rows = [
        row('now_list', 'mine', {'a': 150, 'v': 'there'}, 150),
        row('now_list', 'theirs', {'a': 300, 'v': 'there'}, 300),
        row('now_progress', 'show', {'eps': [2], 't': 5}, 5),
      ];
      await AccountSync.syncNow();
      expect(list.value['mine'], {'a': 200, 'v': 'here'});
      expect(list.value['theirs'], {'a': 300, 'v': 'there'});
      expect(pushedOf('now_list').map((p) => p.$1), ['mine']);
      expect(show.value, {'eps': [1, 2], 't': 10}, reason: 'episode 2 from the other device is kept');
      expect(pushedOf('now_progress').single.$2, {'eps': [1, 2], 't': 10}, reason: 'and the account gets both');
    });

    test('does nothing when signed out or paused', () async {
      signIn(null);
      expect(await AccountSync.syncNow(), AccountSyncResult.skipped);
      signIn('someone');
      AccountSync.pause();
      expect(await AccountSync.syncNow(), AccountSyncResult.skipped);
      expect(fetches, 0);
    });

    test('two at once read the account once', () async {
      holdFetch = Completer<void>();
      final a = AccountSync.syncNow(), b = AccountSync.syncNow();
      await Future<void>.delayed(Duration.zero);
      holdFetch!.complete();
      expect(await Future.wait([a, b]), [AccountSyncResult.synced, AccountSyncResult.synced]);
      expect(fetches, 1);
    });

    test('says offline when it is, and failed otherwise', () async {
      fetchError = ClientException(statusCode: 0);
      expect(await AccountSync.syncNow(), AccountSyncResult.offline);
      expect(AccountSync.status.value, 'Offline · will sync when back');
      fetchError = StateError('the account broke');
      expect(await AccountSync.syncNow(), AccountSyncResult.failed);
      expect(AccountSync.status.value, 'Sync paused');
    });

    test('opens a fresh realtime subscription, and its events arrive', () async {
      await AccountSync.syncNow();
      expect((subscribes, unsubscribes), (1, 0));
      final old = onEvent!;
      await AccountSync.syncNow();
      expect((subscribes, unsubscribes), (2, 1), reason: 'a new one opened and the old one closed');
      old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'stale', {'a': 800}, 800)));
      onEvent!(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'live', {'a': 900}, 900)));
      await Future<void>.delayed(Duration.zero);
      expect(list.value.keys, contains('live'));
      expect(list.value.keys, isNot(contains('stale')), reason: 'the closed one applies nothing');
    });

    test('an event that comes in during the merge waits for it: no stale push, and not lost', () async {
      // this device removed x: the account and the device both hold its removal
      rows = [row('now_list', 'x', {'a': 100}, 100, deleted: true)];
      await AccountSync.syncNow();
      expect(list.value.keys, isNot(contains('x')));
      final old = onEvent!;
      // another device adds x back, and the news lands after the merge read this device's list
      duringSnapshot = () {
        duringSnapshot = null;
        old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'x', {'a': 500}, 500)));
      };
      expect(await AccountSync.syncNow(), AccountSyncResult.synced);
      await wait();
      expect(pushedOf('now_list').map((p) => p.$1), isNot(contains('x')), reason: "no removal is pushed over the other device's add");
      expect(list.value['x'], {'a': 500}, reason: 'and the add is applied once the merge is done');
    });

    test('an event that comes in while it reads the account is applied after', () async {
      await AccountSync.syncNow();
      holdFetch = Completer<void>();
      final done = AccountSync.syncNow();
      await Future<void>.delayed(Duration.zero);
      onEvent!(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'late', {'a': 700}, 700)));
      await Future<void>.delayed(Duration.zero);
      expect(list.value.keys, isNot(contains('late')), reason: 'held while the merge runs');
      holdFetch!.complete();
      await done;
      await Future<void>.delayed(Duration.zero);
      expect(list.value['late'], {'a': 700});
    });

    test('keeps the old subscription when the new one fails to open', () async {
      await AccountSync.syncNow();
      final old = onEvent!;
      subscribeError = ClientException(statusCode: 0);
      expect(await AccountSync.syncNow(), AccountSyncResult.synced, reason: 'the merge went through, and realtime still runs');
      expect((subscribes, unsubscribes), (2, 0), reason: 'the old one was not closed');
      old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'kept', {'a': 900}, 900)));
      await Future<void>.delayed(Duration.zero);
      expect(list.value.keys, contains('kept'));
    });

    test('with no subscription to keep, a failed open still says offline', () async {
      subscribeError = ClientException(statusCode: 0);
      expect(await AccountSync.syncNow(), AccountSyncResult.offline);
      expect(AccountSync.status.value, 'Offline · will sync when back');
    });

    test('offline, it keeps the subscription it has', () async {
      await AccountSync.syncNow();
      final old = onEvent!;
      fetchError = ClientException(statusCode: 0);
      expect(await AccountSync.syncNow(), AccountSyncResult.offline);
      expect((subscribes, unsubscribes), (1, 0));
      old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'still', {'a': 900}, 900)));
      await Future<void>.delayed(Duration.zero);
      expect(list.value.keys, contains('still'));
    });

    test('lets a send already on its way land before it reads the account', () async {
      final answer = Completer<void>();
      signIn('someone', send: (kind, key, body) {
        pushed.add((kind, key, Map<String, dynamic>.from(body['data'] as Map)));
        return kind == 'now_list' && key == 'early' ? answer.future : Future<void>.value();
      });
      list.value = {'early': {'a': 1}};
      await wait();
      expect(pushedOf('now_list').map((p) => p.$1), ['early']);
      final done = AccountSync.syncNow();
      await wait(50);
      expect(fetches, 0, reason: 'the send has not been answered yet');
      answer.complete();
      expect(await done, AccountSyncResult.synced);
      expect(fetches, 1);
    });

    test('stops when the account changes while it runs', () async {
      holdFetch = Completer<void>();
      final done = AccountSync.syncNow();
      await Future<void>.delayed(Duration.zero);
      AccountSync.debugSignIn(null);
      holdFetch!.complete();
      expect(await done, AccountSyncResult.cancelled);
      expect(subscribes, 0);
    });

    test('a read that fails after signing out is cancelled, not a failure', () async {
      holdFetch = Completer<void>();
      fetchError = StateError('signed out');
      final done = AccountSync.syncNow();
      await Future<void>.delayed(Duration.zero);
      AccountSync.debugSignIn(null);
      holdFetch!.complete();
      expect(await done, AccountSyncResult.cancelled);
    });

    group('a request that never answers', () {
      setUp(() => AccountSync.requestTimeout = const Duration(milliseconds: 50));

      test('a read gives up as offline, keeps the events that came meanwhile, and the next sync reads again', () async {
        await AccountSync.syncNow();
        final old = onEvent!;
        final stuck = holdFetch = Completer<void>(); // the network went mid-read
        final done = AccountSync.syncNow();
        await Future<void>.delayed(Duration.zero);
        old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'during', {'a': 700}, 700)));
        expect(await done, AccountSyncResult.offline);
        expect(AccountSync.status.value, 'Offline · will sync when back');
        await Future<void>.delayed(Duration.zero);
        expect(list.value['during'], {'a': 700}, reason: 'the event held during the stall is applied, not lost');
        expect((subscribes, unsubscribes), (1, 0), reason: 'realtime is kept');
        old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'after', {'a': 800}, 800)));
        await Future<void>.delayed(Duration.zero);
        expect(list.value['after'], {'a': 800}, reason: 'and later events apply straight away again');

        holdFetch = null;
        rows = [row('now_list', 'there', {'a': 900}, 900)];
        expect(await AccountSync.syncNow(), AccountSyncResult.synced, reason: 'a fresh merge, not the stuck one joined');
        expect(fetches, 3);
        expect(list.value.keys, contains('there'));
        stuck.complete(); // the stalled read answering late changes nothing
        await wait(50);
        expect(AccountSync.status.value, 'Synced');
      });

      test('a send gives up as offline, and is sent again by the next sync', () async {
        var stall = true;
        signIn('someone', send: (kind, key, body) {
          pushed.add((kind, key, Map<String, dynamic>.from(body['data'] as Map)));
          return stall ? Completer<void>().future : Future<void>.value();
        });
        list.value = {'here': {'a': 50}};
        expect(await AccountSync.syncNow(), AccountSyncResult.offline);
        final stalled = pushed.single; // sends go one at a time, so the first one stalled the rest
        stall = false;
        expect(await AccountSync.syncNow(), AccountSyncResult.synced);
        final again = pushed.skip(1).map((p) => (p.$1, p.$2));
        expect(again, contains((stalled.$1, stalled.$2)), reason: 'the stalled one went out again');
        expect(again, contains(('now_list', 'here')));
      });

      test('opening realtime keeps the old subscription, and one that opens late closes itself', () async {
        await AccountSync.syncNow();
        final old = onEvent!;
        holdSubscribe = Completer<UnsubscribeFunc>();
        expect(await AccountSync.syncNow(), AccountSyncResult.synced, reason: 'the data merged, and realtime still runs');
        expect((subscribes, unsubscribes), (2, 0));
        old(RecordSubscriptionEvent(action: 'update', record: row('now_list', 'kept', {'a': 900}, 900)));
        await Future<void>.delayed(Duration.zero);
        expect(list.value.keys, contains('kept'));
        var lateCloses = 0;
        holdSubscribe!.complete(() async => lateCloses++);
        await Future<void>.delayed(Duration.zero);
        expect(lateCloses, 1);
      });

      test('opening realtime with none to keep says offline', () async {
        holdSubscribe = Completer<UnsubscribeFunc>();
        expect(await AccountSync.syncNow(), AccountSyncResult.offline);
      });
    });
  });
}
