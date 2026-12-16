// Asked again each time the app comes to the front: the player resets the display mode when a
// video closes. Never on a TV, where a mode change renegotiates HDMI.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/app_settings.dart';
import 'platform_detector.dart';

abstract final class SmoothMotion {
  static const _channel = MethodChannel('vyse/display');

  static bool get offered => !kIsWeb && defaultTargetPlatform == TargetPlatform.android && !PlatformDetector.isTV();

  static void start() {
    if (!offered) return;
    _tell();
    AppSettings.smoothMotion.addListener(_tell);
  }

  static void _tell() => unawaited(_channel.invokeMethod<void>('highRefresh', AppSettings.smoothMotion.value).catchError((Object _) {}));
}
