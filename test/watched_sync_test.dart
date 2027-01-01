import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/trackers/tracker.dart';
import 'package:vyse_tv/data/trackers/watched_sync.dart';

void main() {
  late List<TrackerId> fetched;
  late Map<TrackerId, Completer<int>> hold;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fetched = [];
    hold = {};
    WatchedSync.debugFetch = (id) async {
      fetched.add(id);
      if (hold[id] case final c?) return c.future;
      if (id == TrackerId.simkl) throw StateError('Simkl is down');
      return 2;
    };
  });
  tearDown(() => WatchedSync.debugFetch = null);

  bool both(TrackerId id) => id == TrackerId.trakt || id == TrackerId.simkl;

  test('says how each service went', () async {
    final r = await WatchedSync.pullReport(on: both, force: true);
    expect(r.services, {TrackerId.trakt: PullOutcome.ok, TrackerId.simkl: PullOutcome.failed});
    expect(r.added, 2);
  });

  test('leaves out a service it is not on for, and says when it skipped one', () async {
    var r = await WatchedSync.pullReport(on: (id) => id == TrackerId.trakt, force: true);
    expect(r.services, {TrackerId.trakt: PullOutcome.ok});
    r = await WatchedSync.pullReport(on: (id) => id == TrackerId.trakt);
    expect(r.services, {TrackerId.trakt: PullOutcome.skipped}, reason: 'it pulled less than 15 minutes ago');
  });

  test('pull while one runs still returns at once, having done nothing', () async {
    hold[TrackerId.trakt] = Completer<int>();
    final first = WatchedSync.pull(on: both, force: true);
    await Future<void>.delayed(Duration.zero);
    expect(await WatchedSync.pull(on: both, force: true), 0);
    expect(fetched, [TrackerId.trakt]);
    hold[TrackerId.trakt]!.complete(1);
    expect(await first, 1);
  });

  test('waitIfBusy waits for the one running, then pulls', () async {
    hold[TrackerId.trakt] = Completer<int>();
    final first = WatchedSync.pull(on: (id) => id == TrackerId.trakt, force: true);
    await Future<void>.delayed(Duration.zero);
    final second = WatchedSync.pullReport(on: (id) => id == TrackerId.trakt, force: true, waitIfBusy: true);
    await Future<void>.delayed(Duration.zero);
    expect(fetched, [TrackerId.trakt], reason: 'not before the first one ends');
    final c = hold.remove(TrackerId.trakt)!;
    c.complete(1);
    await first;
    final r = await second;
    expect(fetched, [TrackerId.trakt, TrackerId.trakt]);
    expect(r.services, {TrackerId.trakt: PullOutcome.ok});
  });
}
