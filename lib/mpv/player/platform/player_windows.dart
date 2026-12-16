import '../player_native.dart';
import '../video_rect_support.dart';

/// mpv renders into a child HWND behind the Flutter window.
class PlayerWindows extends PlayerNative with VideoRectSupport {}
