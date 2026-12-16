import '../player_native.dart';
import '../video_rect_support.dart';

/// Video goes to a `wl_subsurface` below the Flutter surface; a session that can't host it fails `initialize`
/// rather than showing a black rectangle. On X11 mpv draws into a Flutter texture instead ([vyseTextureId]).
class PlayerLinux extends PlayerNative with VideoRectSupport {
  /// Null on the Wayland plane or before the player has started.
  Future<int?> vyseTextureId() async {
    try {
      return await invoke<int>('vyseTextureId');
    } catch (_) {
      return null;
    }
  }
}
