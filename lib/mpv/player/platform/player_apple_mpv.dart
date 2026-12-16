import '../player_native.dart';
import '../video_rect_support.dart';

/// Upstream only plays full screen; VyseTV also shows video in a tile, so the layer follows the [Video] bounds.
class PlayerAppleMpv extends PlayerNative with VideoRectSupport {
  PlayerAppleMpv();
}
