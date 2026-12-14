import '../player_native.dart';
import '../video_rect_support.dart';

/// VyseTV addition: upstream's iOS/macOS mpv backend, plus [VideoRectSupport].
///
/// Upstream's Apple video layer always fills the window; VyseTV also shows video
/// inside a tile (the Live TV browser's preview), so the layer follows the [Video] widget's bounds
/// (`setVideoRect` / `vyseSetVideoRect` in Runner/MpvPlayer, marked "VyseTV").
class PlayerAppleMpv extends PlayerNative with VideoRectSupport {
  PlayerAppleMpv();
}
