// Checks a build runs on the GitHub machines, before anything is drawn: asked for with the
// environment variable VYSE_SELFTEST (never set where the app is used; see .github/workflows/
// build.yml). Each check prints lines starting "VYSE_SELFTEST" to the program's own output; the
// last says "passed" or "failed", and the app quits with 0 or 1.
//
//   start  the app starts and its Dart code runs (the program, its libraries and the
//          Flutter engine all load).

import 'dart:io';

abstract final class SelfTest {
  /// The checks asked for (comma-separated), or null: the app starts as usual.
  static String? get asked {
    try {
      final what = Platform.environment['VYSE_SELFTEST'];
      return what == null || what.trim().isEmpty ? null : what;
    } catch (_) {
      return null;
    }
  }

  /// Runs the checks in [what], prints how they went and quits.
  static Future<Never> run(String what) async {
    var ok = true;
    for (final check in what.split(',').map((c) => c.trim()).where((c) => c.isNotEmpty)) {
      switch (check) {
        case 'start':
          _say('start: running');
        default:
          _say('unknown check "$check"');
          ok = false;
      }
    }
    _say(ok ? 'passed' : 'failed');
    await stdout.flush();
    exit(ok ? 0 : 1);
  }

  static void _say(String line) => stdout.writeln('VYSE_SELFTEST $line');
}
