// After upstream lib/focus/focusable_text_field.dart (GPL-3.0).
// Tells MainActivity whether a text box has focus: some Android TVs bind the on-screen keyboard only to a
// view claiming to be a text editor, and without this typing never reaches the box.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/platform/platform_detector.dart';

abstract final class TvTextInput {
  static const _channel = MethodChannel('vyse/text_input');
  static bool _sent = false;

  static bool get applies => !kIsWeb && defaultTargetPlatform == TargetPlatform.android && PlatformDetector.isTV();

  static void focused(bool typing) {
    if (typing == _sent || !applies) return;
    _sent = typing;
    unawaited(_tell(typing));
  }

  static Future<void> _tell(bool typing) async {
    try {
      await _channel.invokeMethod<void>('setNativeTextInputFocused', typing);
    } on MissingPluginException {
      // (no activity to tell: tests, other platforms)
    } on PlatformException {
      // a hint to the keyboard, not something to fail over
    }
  }
}
