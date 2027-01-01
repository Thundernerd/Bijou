// A release goes out platform by platform (scripts/publish_release.py): latest.json names the
// ones still being built under "pending", and a copy on one of those must not be offered it yet.

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/updates/updater.dart';

void main() {
  final file = {
    'urls': ['https://example.com/f'],
    'sha256': 'a' * 64,
    'size': 1,
  };
  UpdateInfo info(Object? pending) => UpdateInfo.fromJson({
    'version': '9.9.9',
    'files': {'linux-x64': file},
    'pending': ?pending,
  });

  test('a platform still being built waits; one that is listed does not', () {
    final u = info(['macos', 'linux-x64']);
    expect(u.waitsFor('macos'), isTrue);
    expect(u.waitsFor('linux-x64'), isFalse);
  });

  test('a platform the release has nothing for still goes to its page', () {
    expect(info(['macos']).waitsFor('tvos'), isFalse);
  });

  test('a list without pending, or with a broken one, keeps nobody waiting', () {
    expect(info(null).waitsFor('macos'), isFalse);
    expect(info('macos').waitsFor('macos'), isFalse);
  });
}
