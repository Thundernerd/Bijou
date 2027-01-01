import 'dart:async';

import 'package:vyse_tv/data/sync_now.dart';

/// A sync that is always set up and ends only when the test says, so "Syncing…" holds still for a
/// picture. [use] puts it in place of the real ones; [done] puts those back.
class FakeSyncNow {
  int runs = 0;
  Completer<Map<String, SyncOutcome>>? _answer;

  bool get waiting => _answer != null && !_answer!.isCompleted;

  void use() => SyncNow.debugSources([
    SyncNowSource(
      name: SyncNow.account,
      listens: const [],
      setUp: () => true,
      run: () {
        runs++;
        return (_answer = Completer<Map<String, SyncOutcome>>()).future;
      },
    ),
  ]);

  /// Ends the sync running, as [outcome].
  void finish([SyncOutcome outcome = SyncOutcome.ok]) {
    if (waiting) _answer!.complete({SyncNow.account: outcome});
  }

  void done() {
    finish();
    SyncNow.debugSources(null);
  }
}
