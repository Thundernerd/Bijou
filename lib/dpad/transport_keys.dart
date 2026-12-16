// From upstream (lib/focus/transport_keys.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'package:flutter/services.dart';

/// `play`/`pause` are directed: a remote with dedicated buttons must not flip the state it asked for.
enum TransportCommand { play, pause, toggle }

/// Excludes the configured play/pause hotkey; callers resolve that to [TransportCommand.toggle] themselves.
TransportCommand? classifyTransportKey(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.mediaPlay) return TransportCommand.play;
  if (key == LogicalKeyboardKey.mediaPause) return TransportCommand.pause;
  if (key == LogicalKeyboardKey.mediaPlayPause) return TransportCommand.toggle;
  return null;
}

enum MediaSeekDirection { forward, backward }

MediaSeekDirection? classifyMediaSeekKey(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.mediaFastForward || key == LogicalKeyboardKey.mediaSkipForward) {
    return MediaSeekDirection.forward;
  }
  if (key == LogicalKeyboardKey.mediaRewind || key == LogicalKeyboardKey.mediaSkipBackward) {
    return MediaSeekDirection.backward;
  }
  return null;
}

MediaSeekDirection? classifyMediaTrackKey(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.mediaTrackNext) return MediaSeekDirection.forward;
  if (key == LogicalKeyboardKey.mediaTrackPrevious) return MediaSeekDirection.backward;
  return null;
}

/// Skip and track keys merged, because a video steps a chapter on the track keys.
MediaSeekDirection? classifyPlayerSkipKey(LogicalKeyboardKey key) =>
    classifyMediaSeekKey(key) ?? classifyMediaTrackKey(key);
