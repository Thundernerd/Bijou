// An engine for tests that plays nothing (player_controller_test.dart, subtitle_sync_test.dart).
import 'dart:async';

import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/mpv/player/player_stream_controllers.dart';

/// An engine that plays nothing and counts what it was asked. What it says (playing, the
/// position, the end, a line of its second subtitle) the test says for it, through its stream
/// controllers. The properties it is set are kept, in [props], and each in [sets].
class FakePlayer with PlayerStreamControllersMixin implements pz.Player {
  int stops = 0;
  int disposes = 0;
  final props = <String, String>{};
  final sets = <String>[];
  final secondaryController = StreamController<(double, double)>.broadcast();

  @override
  late final pz.PlayerStreams streams = createStreams();

  @override
  Stream<(double, double)> get secondaryLines => secondaryController.stream;

  @override
  String get playerType => 'fake';

  @override
  bool get mpvCore => false;

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async {
    disposes++;
    await secondaryController.close();
  }

  @override
  Future<void> selectAudioTrack(pz.AudioTrack track) async {}

  @override
  Future<void> setProperty(String name, String value) async {
    props[name] = value;
    sets.add('$name=$value');
  }

  @override
  Future<String?> getProperty(String name) async => props[name];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('FakePlayer: ${invocation.memberName}');
}
