import '../player_native.dart';
import '../video_rect_support.dart';

/// Upstream only plays full screen; VyseTV also shows video in a tile, so the container follows the [Video] bounds.
class PlayerAndroidMpv extends PlayerNative with VideoRectSupport {
  PlayerAndroidMpv({super.hardwareDecoding});
}
