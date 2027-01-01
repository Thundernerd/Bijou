import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/account/account.dart';
import 'package:vyse_tv/data/lan_sync/lan_bubble_sync.dart';
import 'package:vyse_tv/data/lan_sync/lan_sync_models.dart';
import 'package:vyse_tv/data/sync_now.dart';
import 'package:vyse_tv/data/trackers/tracker.dart';
import 'package:vyse_tv/data/trackers/tracker_hub.dart';

class _Fake {
  _Fake(this.name, {this.on = true});
  final String name;
  bool on;
  int runs = 0;
  Completer<Map<String, SyncOutcome>>? answer;

  SyncNowSource get source => SyncNowSource(
    name: name,
    listens: const [],
    setUp: () => on,
    run: () {
      runs++;
      return (answer = Completer<Map<String, SyncOutcome>>()).future;
    },
  );
}

void main() {
  tearDown(() {
    SyncNow.debugSources(null);
    SyncNow.timeout = const Duration(seconds: 60);
  });

  group('run', () {
    test('runs only what is set up, all at once', () async {
      final a = _Fake(SyncNow.account), lan = _Fake(SyncNow.nearby), off = _Fake('Trakt', on: false);
      SyncNow.debugSources([a.source, lan.source, off.source]);
      final done = SyncNow.run();
      await Future<void>.delayed(Duration.zero);
      expect((a.runs, lan.runs, off.runs), (1, 1, 0), reason: 'both started before either is done');
      expect(SyncNow.running.value, isTrue);
      a.answer!.complete({SyncNow.account: SyncOutcome.ok});
      lan.answer!.complete({SyncNow.nearby: SyncOutcome.ok});
      final r = await done;
      expect(r!.parts, {SyncNow.account: SyncOutcome.ok, SyncNow.nearby: SyncOutcome.ok});
      expect(r.message, 'Up to date');
      expect(SyncNow.running.value, isFalse);
    });

    test('a press while it runs starts nothing', () async {
      final a = _Fake(SyncNow.account);
      SyncNow.debugSources([a.source]);
      final first = SyncNow.run();
      await Future<void>.delayed(Duration.zero);
      expect(await SyncNow.run(), isNull);
      expect(a.runs, 1);
      a.answer!.complete({SyncNow.account: SyncOutcome.ok});
      await first;
    });

    test('a source that throws or hangs counts as failed, and it still ends', () async {
      SyncNow.timeout = const Duration(milliseconds: 20);
      final hangs = _Fake('Trakt');
      SyncNow.debugSources([
        hangs.source,
        SyncNowSource(name: 'Simkl', listens: const [], setUp: () => true, run: () async => throw StateError('down')),
      ]);
      final r = await SyncNow.run();
      expect(r!.parts, {'Trakt': SyncOutcome.failed, 'Simkl': SyncOutcome.failed});
      expect(r.message, "Couldn't reach Trakt or Simkl");
      expect(SyncNow.running.value, isFalse);
    });
  });

  group('the toast', () {
    String? say(Map<String, SyncOutcome> parts) => SyncReport(parts).message;
    const a = SyncNow.account, lan = SyncNow.nearby;
    const ok = SyncOutcome.ok, failed = SyncOutcome.failed, nobody = SyncOutcome.nobodyNearby;

    test('says nothing when everything was skipped', () {
      expect(say({a: SyncOutcome.skipped, 'Simkl': SyncOutcome.cancelled}), isNull);
      expect(say({}), isNull);
    });

    test('puts the account first', () {
      final off = SyncReport({a: SyncOutcome.offline, 'Trakt': failed});
      expect(off.message, "Couldn't reach your account · you're offline");
      expect((off.icon, off.failed), (Icons.cloud_off_rounded, true));
      expect(say({a: failed, lan: ok}), "Couldn't sync with your account");
    });

    test('says when no device nearby answered', () {
      final r = SyncReport({lan: nobody});
      expect(r.message, 'No other devices found nearby');
      expect((r.icon, r.failed), (Icons.devices_other_rounded, true));
      final some = SyncReport({a: ok, lan: nobody});
      expect(some.message, 'Synced · no other devices found nearby');
      expect(some.failed, isFalse);
    });

    test('names the trackers that failed', () {
      expect(say({'Trakt': failed}), "Couldn't reach Trakt");
      expect(say({'Trakt': failed, 'Simkl': failed, lan: nobody}), "Couldn't reach Trakt or Simkl");
      expect(say({a: ok, 'Trakt': failed}), "Synced · Trakt couldn't be reached");
      expect(say({a: ok, 'Trakt': failed, 'Simkl': failed}), "Synced · Trakt and Simkl couldn't be reached");
      expect(say({a: ok, 'Trakt': ok, 'Simkl': SyncOutcome.skipped}), 'Up to date', reason: "a skip isn't a failure");
    });

    test('says up to date when all went well', () {
      final r = SyncReport({a: ok, lan: ok, 'Trakt': ok});
      expect(r.message, 'Up to date');
      expect((r.icon, r.failed), (Icons.cloud_done_rounded, false));
    });
  });

  group('available with the real sources', () {
    tearDown(() {
      Account.user.value = null;
      LanBubbleSync.instance.config.value = const LanBubbleConfig();
      TrackerHub.states.value = {};
    });

    test('not by default', () => expect(SyncNow.available, isFalse));

    test('when signed in', () {
      Account.user.value = const AccountUser(id: 'u', email: 'e', username: 'u', name: 'n', verified: true);
      expect(SyncNow.available, isTrue);
    });

    test('when paired with devices nearby', () {
      var notified = 0;
      void heard() => notified++;
      SyncNow.changes.addListener(heard);
      addTearDown(() => SyncNow.changes.removeListener(heard));
      LanBubbleSync.instance.config.value = LanBubbleConfig(bubbleId: 'b', secretHex: '0' * 32);
      expect(SyncNow.available, isTrue);
      expect(notified, greaterThan(0), reason: 'the button hears of it');
    });

    test('when Trakt is connected and scrobbling', () {
      TrackerHub.states.value = {TrackerId.trakt: const TrackerState(configured: true, connected: true)};
      expect(SyncNow.available, isTrue);
    });
  });
}
