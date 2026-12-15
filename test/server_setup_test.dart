// The first start's server screen (lib/screens/profile/server_setup.dart): an address is checked
// before it is used, and going on without one is remembered.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/account/account.dart';
import 'package:vyse_tv/screens/profile/account_sheet.dart' show AccountSubmit;
import 'package:vyse_tv/screens/profile/server_setup.dart';

void main() {
  setUp(() async {
    AccountServer.debugBuiltIn = '';
    SharedPreferences.setMockInitialValues({});
    await AccountServer.initialize();
  });
  tearDown(() {
    AccountServer.debugBuiltIn = null;
    AccountServer.debugClient = null;
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: ServerSetupPage(then: () => const Scaffold(body: Text('the app'))),
    ));
    await t.pumpAndSettle();
  }

  // (typing takes a moment: a tap straight after the field's own would count as its double tap;
  // the server's answers come on the real clock)
  Future<void> connect(WidgetTester t) async {
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byType(AccountSubmit));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pumpAndSettle();
  }

  testWidgets('going on without a server is remembered', (t) async {
    await open(t);
    expect(AccountServer.needsSetup, isTrue);
    await t.tap(find.text('Continue without an account'));
    await t.pumpAndSettle();
    expect(find.text('the app'), findsOneWidget);
    expect(AccountServer.needsSetup, isFalse);
    expect(AccountServer.address.value, '');
  });

  testWidgets("an address that isn't a VyseTV server is refused, with why", (t) async {
    AccountServer.debugClient = MockClient((_) async => http.Response('<html></html>', 200));
    await open(t);
    await t.enterText(find.byType(TextField), 'example.org');
    await connect(t);
    expect(find.text(AccountServer.describe(ServerProblem.notPocketBase)), findsOneWidget);
    expect(find.text('the app'), findsNothing);
    expect(AccountServer.needsSetup, isTrue);
  });

  testWidgets('a VyseTV server is used, and the app goes on', (t) async {
    AccountServer.debugClient = MockClient((r) async => r.url.path == '/api/health'
        ? http.Response('{"message":"API is healthy.","code":200,"data":{}}', 200)
        : http.Response('{"available":true}', 200));
    await Account.initialize();
    await open(t);
    await t.enterText(find.byType(TextField), 'accounts.example.org/');
    await connect(t);
    expect(find.text('the app'), findsOneWidget);
    expect(AccountServer.address.value, 'https://accounts.example.org');
    expect(Account.pb.baseURL, 'https://accounts.example.org');
    expect((await SharedPreferences.getInstance()).getString('device.accountServer'), 'https://accounts.example.org');
  });
}
