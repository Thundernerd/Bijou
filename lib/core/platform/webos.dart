import 'package:flutter/foundation.dart';

/// webOS reports as Linux to Dart, so the webOS build is marked with `--dart-define=VYSE_WEBOS=true`.
abstract final class WebOS {
  static const _build = bool.fromEnvironment('VYSE_WEBOS');

  @visibleForTesting
  static bool? debugIs;

  static bool get isTv => debugIs ?? _build;
}
