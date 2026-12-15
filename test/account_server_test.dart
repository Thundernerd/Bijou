// The account server picked on the device (lib/data/account/account_server.dart): what an
// address may be, how a server is checked before it is used, when the first start asks for
// one, and every profile signed out when the device moves to another.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/app_stores.dart';
import 'package:vyse_tv/data/account/account_server.dart';
import 'package:vyse_tv/data/profiles/profile_stores.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';

void main() {
  setUp(() => AccountServer.debugBuiltIn = '');
  tearDown(() {
    AccountServer.debugBuiltIn = null;
    AccountServer.debugClient = null;
  });

  group('an address', () {
    test('gets https:// when it has no scheme, and loses the slashes at its end', () {
      expect(AccountServer.normalize('accounts.example.org'), 'https://accounts.example.org');
      expect(AccountServer.normalize('  https://accounts.example.org/// '), 'https://accounts.example.org');
      expect(AccountServer.normalize('http://10.0.0.5:8090'), 'http://10.0.0.5:8090');
      expect(AccountServer.normalize('https://example.org/vyse/'), 'https://example.org/vyse');
    });

    test("can't be empty, another scheme, without a host, or carry a query or a login", () {
      for (final bad in ['', '   ', 'ftp://example.org', 'https://', 'https://example.org/?a=1', 'https://example.org/#x', 'https://me:pw@example.org']) {
        expect(AccountServer.normalize(bad), isNull, reason: bad);
      }
    });
  });

  group('checking a server', () {
    void serve(http.Response Function(http.Request r) answer) => AccountServer.debugClient = MockClient((r) async => answer(r));

    test("a VyseTV server: PocketBase's health check and VyseTV's username check both answer", () async {
      final asked = <String>[];
      serve((r) {
        asked.add(r.url.path);
        return switch (r.url.path) {
          '/api/health' => http.Response('{"message":"API is healthy.","code":200,"data":{}}', 200),
          _ => http.Response('{"available":true}', 200),
        };
      });
      expect(await AccountServer.check('https://accounts.example.org'), isNull);
      expect(asked, ['/api/health', '/api/vyse/username/vysetv_server_check']);
    });

    test('a web page that is not PocketBase', () async {
      serve((r) => http.Response('<html>hello</html>', 200));
      expect(await AccountServer.check('https://example.org'), ServerProblem.notPocketBase);
    });

    test("PocketBase without VyseTV's hooks", () async {
      serve((r) => r.url.path == '/api/health'
          ? http.Response('{"message":"API is healthy.","code":200,"data":{}}', 200)
          : http.Response('{"message":"The requested resource wasn\'t found.","status":404,"data":{}}', 404));
      expect(await AccountServer.check('https://pb.example.org'), ServerProblem.notVyse);
    });

    test('nothing answering', () async {
      AccountServer.debugClient = MockClient((_) => throw const SocketException('refused'));
      expect(await AccountServer.check('https://nowhere.example.org'), ServerProblem.unreachable);
    });

    test('an address that was not normalized first', () async {
      expect(await AccountServer.check('accounts.example.org/'), ServerProblem.invalid);
    });
  });

  group('the first start', () {
    test('asks on a build without a server, once', () async {
      SharedPreferences.setMockInitialValues({});
      await AccountServer.initialize();
      expect(AccountServer.needsSetup, isTrue);
      expect(AccountServer.address.value, '');

      await AccountServer.skip();
      expect(AccountServer.needsSetup, isFalse);
      await AccountServer.initialize();
      expect(AccountServer.needsSetup, isFalse, reason: 'skipping is remembered');
      expect(AccountServer.address.value, '');
    });

    test('keeps the address picked', () async {
      SharedPreferences.setMockInitialValues({});
      await AccountServer.initialize();
      await AccountServer.save('https://accounts.example.org');
      await AccountServer.initialize();
      expect(AccountServer.needsSetup, isFalse);
      expect(AccountServer.address.value, 'https://accounts.example.org');
    });

    test("doesn't ask on a build with a server of its own, and uses it until another is picked", () async {
      AccountServer.debugBuiltIn = 'https://built.in';
      SharedPreferences.setMockInitialValues({});
      await AccountServer.initialize();
      expect(AccountServer.needsSetup, isFalse);
      expect(AccountServer.address.value, 'https://built.in');

      await AccountServer.save('');
      await AccountServer.initialize();
      expect(AccountServer.address.value, '', reason: '"no server" picked by hand beats the built-in one');
    });

    test("doesn't ask a device that was signed in before this screen existed", () async {
      SharedPreferences.setMockInitialValues({'vyse.auth': '{"token":"t"}'});
      await AccountServer.initialize();
      expect(AccountServer.needsSetup, isFalse);
    });
  });

  group('moving to another server', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('vyse_server');
      Profiles.debugDir = dir;
      // what the app's stores say is a profile's own, and which of it is the account's (their
      // saved keys only, not their reading)
      ProfileStores.debugReset();
      ProfileStores.register([for (final s in appStores) ProfileStore(name: s.name, keys: s.keys, prefixes: s.prefixes, signIn: s.signIn)]);
    });
    tearDown(() async {
      ProfileStores.debugReset();
      Profiles.debugDir = null;
      await dir.delete(recursive: true);
    });

    test("signs every profile out and forgets what each knew of its account; nothing else goes", () async {
      SharedPreferences.setMockInitialValues({
        'vyse.auth': '{"token":"me"}',
        'sync.known.u1': '{}',
        'mylist.items': '[42]',
      });
      await Profiles.prepare();
      final kid = await Profiles.add('Kid', youName: 'Me');
      final me = Profiles.active.value!;
      await Profiles.swapTo(kid!.id);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('vyse.auth', '{"token":"kid"}');
      await prefs.setString('sync.known.u2', '{}');
      await prefs.setString('mylist.items', '[7]');

      await Profiles.forgetSignIns();
      expect(prefs.getString('vyse.auth'), isNull);
      expect(prefs.getString('sync.known.u2'), isNull);
      expect(prefs.getString('mylist.items'), '[7]');

      final saved = json.decode(await File('${dir.path}${Platform.pathSeparator}profiles${Platform.pathSeparator}$me.json').readAsString()) as Map;
      expect((saved['prefs'] as Map).keys, isNot(contains('vyse.auth')), reason: "the other profile's sign-in too");

      await Profiles.swapTo(me);
      expect(prefs.getString('vyse.auth'), isNull);
      expect(prefs.getString('sync.known.u1'), isNull);
      expect(prefs.getString('mylist.items'), '[42]', reason: 'its list stays');
    });
  });
}
