// The iOS engine runs in the app: without an address it would bind every interface and expose
// its unauthenticated API to the network.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:torrserver_flutter/torrserver_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('torrserver_flutter');

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  test('the iOS engine is started on 127.0.0.1 only', () async {
    Map<Object?, Object?>? sent;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'startServer') {
        sent = call.arguments as Map<Object?, Object?>;
        throw PlatformException(code: 'START_FAILED', message: 'not started in a test');
      }
      return null;
    });
    final dir = await Directory.systemTemp.createTemp('torrserver_ios_test');
    addTearDown(() => dir.delete(recursive: true));

    await expectLater(TorrServerControllerIos().start(port: 1, dataDir: dir), throwsA(isA<TorrServerStartException>()));

    expect(sent?['ip'], '127.0.0.1');
  });
}
