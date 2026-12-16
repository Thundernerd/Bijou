/// [fps] is null when the container declares no rate; 0 is an unknown dimension.
typedef DemuxedVideoFormat = ({double? fps, int width, int height});

class VideoDecoderHold {
  // Named the long way: the webOS build's Dart has no private named parameters.
  VideoDecoderHold({required this.format, required Future<void> Function() release}) : _release = release;

  /// Null when nothing was held (no video track, the open failed or was superseded, the player went away).
  final Future<DemuxedVideoFormat?> format;

  final Future<void> Function() _release;

  /// Before the hold was reached, cancels it so it can't hold a later file instead.
  Future<void> release() => _release();
}
