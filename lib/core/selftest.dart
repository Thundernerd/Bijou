// VYSE_SELFTEST is set by CI (.github/workflows/build.yml) to check the build starts; it reads the
// "VYSE_SELFTEST" stdout lines and the exit code.

import 'dart:io';

abstract final class SelfTest {
  static String? get asked {
    try {
      final what = Platform.environment['VYSE_SELFTEST'];
      return what == null || what.trim().isEmpty ? null : what;
    } catch (_) {
      return null;
    }
  }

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
