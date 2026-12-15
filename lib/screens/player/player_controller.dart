import 'package:flutter/foundation.dart';

import '../../data/playback/player_engine.dart';
import '../../mpv/mpv.dart' as pz;

/// What a player is doing, kept apart from how it is drawn: the engine and the video it has
/// open (how far in, how long, whether it is playing or loading, what went wrong). The page
/// ([PlayerPage]'s state) owns one for its whole life, listens to it, and draws from it; its
/// focus, menus, animations and dialogs stay with the page.
///
/// Anything here that changes what the page shows says so with [notifyListeners], and the
/// page rebuilds. The page may also set these fields itself inside its own setState, as it did
/// when they were its own: either way the next frame shows them.
///
/// Moved out of player_page.dart a piece at a time; what is still there reads and writes these
/// fields through the page's `_c`.
class PlayerController extends ChangeNotifier {
  PlayerController({required this.fullScreen});

  /// Opened as a full-screen player, not in the small window: on an Android TV that is where
  /// Media3 plays (PlayerEngine.forFullScreen), unless Settings says mpv.
  final bool fullScreen;

  bool _disposed = false;

  /// Gone with its page: nothing answering late (a lookup, a timer) touches it any more. The
  /// page's `mounted`, for what has moved here.
  bool get disposed => _disposed;

  /// [notifyListeners], unless the page has gone.
  void changed() {
    if (!_disposed) notifyListeners();
  }

  // ── the engine (lib/mpv); the video is a native surface behind Flutter ──

  /// On an Android TV the engine is Media3 unless Settings says mpv (PlayerEngine). Made the
  /// first time it is asked for, as the page's own was.
  late final player = pz.Player(useExoPlayer: PlayerEngine.forFullScreen && fullScreen);

  /// This player is a Media3 one. Subtitles, seeking and the picture go through what both of its
  /// cores understand (Media3, and the mpv it hands a video to when it can't play it), never
  /// through mpv's own commands; and what only mpv can do stays out of the menus.
  late final bool media3 = player.playerType == 'exoplayer';

  /// This player is a TV's own (an LG TV's, webOS, or a Samsung TV's, Tizen): the TV fetches,
  /// decodes and shows the video itself, and hands subtitle lines over for the app to draw.
  late final bool tvPlayer = player.playerType == 'webos' || player.playerType == 'tizen';

  /// Not mpv itself: Media3, or an LG TV's player. A subtitle file is handed over through the
  /// player's own interface and its tracks are read from what it lists, never through mpv's
  /// properties and commands; HLS is seeked by the engine; and the menus leave out what only
  /// mpv does (its shaders, its second subtitle).
  late final bool notMpv = media3 || tvPlayer;

  // ── the video playing ──

  /// Where the bar is. mpv reports the position every frame; this moves a few times a second
  /// (each change rebuilds the bar), and holds on a seek's target until the player gets there.
  final position = ValueNotifier(Duration.zero);
  final duration = ValueNotifier(Duration.zero);

  /// How far ahead the player has it.
  final buffered = ValueNotifier(Duration.zero);

  bool playing = false;
  bool buffering = true;

  /// The first frame has shown; the backdrop stays away after that.
  bool started = false;

  /// Why it isn't playing, said on screen.
  String? error;

  /// The picture's size, once the engine says (0 until then).
  int videoW = 0, videoH = 0;

  /// Lets go of the engine. The page calls it from its own dispose, where it let go of it before.
  @override
  void dispose() {
    _disposed = true;
    player.dispose();
    position.dispose();
    duration.dispose();
    buffered.dispose();
    super.dispose();
  }
}
