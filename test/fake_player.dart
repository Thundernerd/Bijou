// The engine the player's tests hand PlayerController: it plays nothing, keeps what it was
// asked, and says what a real one would only when the test says it for it.
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/mpv/player/player_stream_controllers.dart';

/// An engine that plays nothing and counts what it was asked. What it says (playing, the
/// position, the end, an error) the test says for it, through its stream controllers; what it
/// reports when asked ([state]) the test sets.
class FakePlayer with PlayerStreamControllersMixin implements pz.Player {
  int stops = 0;
  int disposes = 0;

  /// The videos it was handed, in order.
  final opened = <pz.Media>[];

  /// The properties it was last set to.
  final props = <String, String>{};

  @override
  late final pz.PlayerStreams streams = createStreams();

  @override
  pz.PlayerState state = const pz.PlayerState();

  @override
  String get playerType => 'fake';

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose({bool preserveDisplayMode = false}) async => disposes++;

  @override
  Future<void> selectAudioTrack(pz.AudioTrack track) async {}

  @override
  Future<void> setProperty(String name, String value) async => props[name] = value;

  @override
  Future<String?> getProperty(String name) async => props[name];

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
