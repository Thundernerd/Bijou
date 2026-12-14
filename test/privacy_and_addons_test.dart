import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/debrid/debrid.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.initialize();
  });

  test('Privacy toggle gates Debrid cleanly', () {
    AppSettings.debridProvider.set(DebridProvider.realDebrid.id);
    AppSettings.debridOn.set(true);
    Debrid.keyed.value = {DebridProvider.realDebrid};
    expect(Debrid.active, isTrue);

    AppSettings.disableTorrentDebrid.set(true);
    expect(Debrid.active, isFalse);

    AppSettings.disableTorrentDebrid.set(false);
    Debrid.keyed.value = const {};
    AppSettings.debridProvider.set('');
  });

  test('Debrid syncSnapshot returns empty unless syncDebridKeys opt-in is enabled', () async {
    AppSettings.syncDebridKeys.set(false);
    expect(await Debrid.syncSnapshot(), isEmpty);
  });

  test('Spoiler guard and Copy/Download privacy flags default off and persist', () {
    expect(AppSettings.hideSpoilers.value, isFalse);
    expect(AppSettings.hideCopyAndDownload.value, isFalse);
    expect(AppSettings.addonsAutoUpdate.value, isTrue);

    AppSettings.hideSpoilers.set(true);
    AppSettings.hideCopyAndDownload.set(true);
    AppSettings.addonsAutoUpdate.set(false);

    expect(AppSettings.hideSpoilers.value, isTrue);
    expect(AppSettings.hideCopyAndDownload.value, isTrue);
    expect(AppSettings.addonsAutoUpdate.value, isFalse);

    AppSettings.hideSpoilers.set(false);
    AppSettings.hideCopyAndDownload.set(false);
    AppSettings.addonsAutoUpdate.set(true);
  });
}
