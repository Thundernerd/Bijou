// An engine for tests that plays nothing (player_controller_test.dart, subtitle_sync_test.dart,
// source_recovery_test.dart): it keeps what it was asked, and says what a real one would only
// when the test says it for it.
import 'dart:async';

import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/mpv/player/player_stream_controllers.dart';

/// An engine that plays nothing and counts what it was asked. What it says (playing, the
/// position, the end, an error, a line of its second subtitle) the test says for it, through
/// its stream controllers; what it reports when asked ([state]) the test sets. The properties
/// it is set are kept, in [props], and each in [sets]; the videos it is handed, in [opened].
class FakePlayer with PlayerStreamControllersMixin implements pz.Player {
  int stops = 0;
  int disposes = 0;
  final props = <String, String>{};
  final sets = <String>[];

  /// The videos it was handed, in order.
  final opened = <pz.Media>[];
  final secondaryController = StreamController<(double, double)>.broadcast();

  @override
  late final pz.PlayerStreams streams = createStreams();

  @override
  pz.PlayerState state = const pz.PlayerState();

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

  // the engine's own calls for the picture and the sound, said in [sets] too
  @override
  Future<void> setVideoZoom(double scale) async => sets.add('zoom=$scale');

  @override
  Future<void> setBoxFitMode(int mode) async => sets.add('fit=$mode');

  @override
  Future<void> setAudioChannelLimit(pz.AudioChannelLimit limit, {required int centerBoostDb, required bool normalize}) async =>
      sets.add('channels=${limit.name}');

  @override
  Future<void> setAudioNormalization(bool enabled) async => sets.add('levelling=$enabled');

  @override
  Future<void> setAudioPassthrough(bool enabled) async => sets.add('passthrough=$enabled');

  @override
  Future<void> command(List<String> args) async {}

  @override
  Future<Map<String, dynamic>> getStats() async => const {};

  @override
  Future<void> open(
    pz.Media media, {
    bool play = true,
    bool isLive = false,
    List<pz.SubtitleTrack>? externalSubtitles,
    Duration? timelineDuration,
    Duration timelineOffset = Duration.zero,
  }) async =>
      opened.add(media);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('FakePlayer: ${invocation.memberName}');
}
