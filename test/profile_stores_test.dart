// The registry of stores (lib/data/profiles/profile_stores.dart), tested through what reads it:
// Profiles setting a profile's data aside and putting another's in place, and the backup.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/account/account_sync.dart' show SyncSource;
import 'package:vyse_tv/data/account/settings_backup.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/lan_sync/lan_bubble_sync.dart';
import 'package:vyse_tv/data/lan_sync/lan_sync_models.dart';
import 'package:vyse_tv/data/profiles/profile_stores.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';

/// A store kept in one saved key and keys under a prefix, with a blob outside the saved keys.
class _FakeStore {
  _FakeStore(this.name, {this.order = 2});
  final String name;
  final int order;
  final reloads = <String>[];
  final changed = ValueNotifier(0);
  Object? blob;

  /// Who reloaded, in order, across every fake.
  static final log = <String>[];

  ProfileStore get store => ProfileStore(
    name: name,
    keys: {'$name.data'},
    prefixes: {'$name.per.'},
    aside: [AsideData(name: '$name.blob', take: () async => blob, put: (v) async => blob = v)],
    reload: () async {
      reloads.add(name);
      log.add(name);
    },
    reloadOrder: order,
    sync: SyncSource(
      kind: name,
      snapshot: () async => {
        'one': {'v': name},
      },
      apply: (k, d) async {},
      changes: changed,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyse_profile_stores');
    Profiles.debugDir = dir;
    ProfileStores.debugReset();
    _FakeStore.log.clear();
  });
  tearDown(() async {
    Profiles.debugDir = null;
    ProfileStores.debugReset();
    await dir.delete(recursive: true);
  });

  /// "You" and "Kid", with "You" in use.
  Future<(String, String)> twoProfiles() async {
    await Profiles.prepare();
    final kid = await Profiles.add('Kid', copySettings: false, youName: 'You');
    return (Profiles.active.value!, kid!.id);
  }

  test('switching profiles swaps the data of every registered store and has each read it again, in order', () async {
    final first = _FakeStore('alpha', order: 0);
    final second = _FakeStore('beta');
    ProfileStores.register([second.store, first.store]);
    SharedPreferences.setMockInitialValues({
      'alpha.data': 'mine',
      'alpha.per.u1': 'mine too',
      'beta.data': 'also mine',
      'shared.thing': 'everyone',
    });
    first.blob = {'secret': 1};
    final (me, kid) = await twoProfiles();
    final prefs = await SharedPreferences.getInstance();

    await Profiles.swapTo(kid);
    expect(prefs.getString('alpha.data'), isNull);
    expect(prefs.getString('alpha.per.u1'), isNull);
    expect(prefs.getString('beta.data'), isNull);
    expect(prefs.getString('shared.thing'), 'everyone');
    expect(first.blob, isNull, reason: 'what is kept outside the saved keys is swapped too');
    expect(first.reloads, ['alpha']);
    expect(second.reloads, ['beta']);
    expect(_FakeStore.log, ['alpha', 'beta'], reason: 'a lower reloadOrder reads first');

    await prefs.setString('beta.data', "kid's");
    await Profiles.swapTo(me);
    expect(prefs.getString('alpha.data'), 'mine');
    expect(prefs.getString('alpha.per.u1'), 'mine too');
    expect(prefs.getString('beta.data'), 'also mine');
    expect(first.blob, {'secret': 1});
    expect(first.reloads, ['alpha', 'alpha']);

    final saved = json.decode(await File('${dir.path}/profiles/$kid.json').readAsString()) as Map;
    expect((saved['prefs'] as Map)['beta.data'], "kid's");
    expect(saved.containsKey('alpha.blob'), isTrue, reason: 'kept under the name the store gave it');
  });

  test('a store that fails to read its data again leaves the others reading theirs', () async {
    final ok = _FakeStore('ok');
    ProfileStores.register([
      ProfileStore(name: 'broken', keys: const {'broken.data'}, reload: () async => throw StateError('no')),
      ok.store,
    ]);
    SharedPreferences.setMockInitialValues({});
    final (_, kid) = await twoProfiles();
    await Profiles.swapTo(kid);
    expect(ok.reloads, ['ok']);
  });

  test("mine() covers every registered store's keys, and nothing else", () {
    final a = _FakeStore('alpha');
    final b = _FakeStore('beta');
    ProfileStores.register([a.store, b.store, AppSettings.store]);
    for (final s in ProfileStores.all) {
      for (final k in s.keys) {
        expect(Profiles.mine(k), isTrue, reason: '${s.name}: $k');
      }
      for (final p in s.prefixes) {
        expect(Profiles.mine('${p}anything'), isTrue, reason: '${s.name}: $p');
      }
    }
    for (final k in ['gamma.data', 'alpha', 'shared.thing', 'vyse.profiles.list', 'device.lan.identity']) {
      expect(Profiles.mine(k), isFalse, reason: k);
    }
  });

  test('a device-scoped setting is not swapped; a profile\'s setting and its name are', () async {
    ProfileStores.register([AppSettings.store]);
    expect(AppSettings.videoBrightness.scope, SettingScope.device);
    SharedPreferences.setMockInitialValues({
      AppSettings.videoBrightness.key: 120,
      AppSettings.preferredQuality.key: '720',
      AppSettings.displayName.key: 'Ayman',
    });
    final (me, kid) = await twoProfiles();
    final prefs = await SharedPreferences.getInstance();
    await Profiles.swapTo(kid);
    expect(prefs.getInt(AppSettings.videoBrightness.key), 120, reason: "the device's own stays");
    expect(prefs.getString(AppSettings.preferredQuality.key), isNull);
    expect(prefs.getString(AppSettings.displayName.key), isNull);
    await prefs.setInt(AppSettings.videoBrightness.key, 80);
    await Profiles.swapTo(me);
    expect(prefs.getInt(AppSettings.videoBrightness.key), 80, reason: 'one for every profile');
    expect(prefs.getString(AppSettings.preferredQuality.key), '720');
    expect(prefs.getString(AppSettings.displayName.key), 'Ayman');
  });

  test('forgetting sign-ins takes off only what the sign-in stores own', () async {
    ProfileStores.register([
      const ProfileStore(name: 'session', keys: {'session.data'}, signIn: true),
      const ProfileStore(name: 'known', prefixes: {'known.'}, signIn: true),
      _FakeStore('alpha').store,
    ]);
    SharedPreferences.setMockInitialValues({'session.data': 's', 'known.u1': 'k', 'alpha.data': 'a'});
    await Profiles.forgetSignIns();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'alpha.data'});
  });

  test('the backup exports every registered kind without LAN sync started', () async {
    final stores = [_FakeStore('progress'), _FakeStore('settings'), _FakeStore('debrid_keys')];
    ProfileStores.register([for (final s in stores) s.store]);
    SharedPreferences.setMockInitialValues({});
    expect(LanBubbleSync.instance.attachedSources, isEmpty, reason: 'LAN sync has not started');
    final scopes = {for (final s in ProfileStores.syncSources) LanSyncCategories.categoryForKind(s.kind)};
    final doc = await VyseBackupService.instance.exportDocument(scopes: scopes);
    final kinds = {for (final c in doc.categories.values) ...c.keys};
    expect(kinds, {'progress', 'settings', 'debrid_keys'});
  });

  group('settings declare their scope', () {
    // The scope used to be read from the key ('device.', 'profile.'). It is declared now, and the
    // saved keys did not change: each still says what it always said.
    test('each setting is declared as its saved key always said', () {
      for (final s in AppSettings.all) {
        final was = s.key.startsWith('device.')
            ? SettingScope.device
            : s.key.startsWith('profile.')
            ? SettingScope.identity
            : SettingScope.synced;
        expect(s.scope, was, reason: s.key);
      }
      expect({for (final s in AppSettings.all) if (s.keepOnReset) s.key}, {'profile.name', 'profile.avatar', 'profile.avatarLabel', 'addons.list'});
      expect({for (final s in AppSettings.synced) s.key}, AppSettings.preferenceKeys);
    });

    test('every setting declared is in the list the rest reads', () {
      final source = File('lib/data/app_settings.dart').readAsStringSync();
      final declared = RegExp(r'static final \w+ = Setting<').allMatches(source).length;
      expect(AppSettings.all.length, declared, reason: 'a setting left out of AppSettings._all is never loaded, swapped or synced');
      expect({for (final s in AppSettings.all) s.key}.length, declared, reason: 'no two settings share a key');
    });
  });
}
