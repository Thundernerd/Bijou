// From upstream (lib/focus/dpad_navigator.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

extension KeyEventActionable on KeyEvent {
  bool get isActionable => this is KeyDownEvent || this is KeyRepeatEvent;
  bool get isPhysicalKeyboardEvent => deviceType == ui.KeyEventDeviceType.keyboard;
  // The tvOS engine reports synthesized Siri Remote presses with deviceType=keyboard, so select must never count as keyboard Enter.
  bool get isPhysicalKeyboardEnter =>
      deviceType == ui.KeyEventDeviceType.keyboard &&
      (logicalKey == LogicalKeyboardKey.enter || logicalKey == LogicalKeyboardKey.numpadEnter);

  bool get isTvSelectEvent {
    if (logicalKey == LogicalKeyboardKey.select || logicalKey == LogicalKeyboardKey.gameButtonA) return true;
    if (isPhysicalKeyboardEvent) return false;
    return logicalKey == LogicalKeyboardKey.enter || logicalKey == LogicalKeyboardKey.numpadEnter;
  }
}

final _dpadDirectionKeys = {
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
};

final _selectKeys = {
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.gameButtonA,
};

final _backKeys = {
  LogicalKeyboardKey.escape,
  LogicalKeyboardKey.goBack,
  LogicalKeyboardKey.browserBack,
  LogicalKeyboardKey.gameButtonB,
};

final _contextMenuKeys = {LogicalKeyboardKey.contextMenu, LogicalKeyboardKey.gameButtonX};

extension DpadKeyExtension on LogicalKeyboardKey {
  bool get isDpadDirection => _dpadDirectionKeys.contains(this);
  bool get isSelectKey => _selectKeys.contains(this);
  bool get isBackKey => _backKeys.contains(this);
  bool get isContextMenuKey => _contextMenuKeys.contains(this);

  /// Not evidence the viewer wants focus navigation (`eventRequestsFocusNavigation` is): conflating them made Enter switch the app to keyboard mode.
  bool get isReservedControlKey =>
      isDpadDirection || isSelectKey || isBackKey || isContextMenuKey || this == LogicalKeyboardKey.tab;

  bool get isLeftKey => this == LogicalKeyboardKey.arrowLeft;
  bool get isRightKey => this == LogicalKeyboardKey.arrowRight;
  bool get isUpKey => this == LogicalKeyboardKey.arrowUp;
  bool get isDownKey => this == LogicalKeyboardKey.arrowDown;
}

/// Suppression ends with the physical press's KeyUp; with [consumeKeyDowns] unset, a matching KeyDown means that KeyUp was lost, so it clears and passes.
class _KeyUpSuppressor {
  final bool Function(LogicalKeyboardKey) _keyMatcher;

  final bool consumeKeyDowns;

  _KeyUpSuppressor(this._keyMatcher, {this.consumeKeyDowns = true});

  bool _suppressed = false;

  void suppress() {
    // Re-registered on every arm because flutter_test's clearState() drops handlers between tests.
    HardwareKeyboard.instance
      ..removeHandler(_observeKeyUp)
      ..addHandler(_observeKeyUp);
    _suppressed = true;
  }

  bool _observeKeyUp(KeyEvent event) {
    if (_suppressed && event is KeyUpEvent && _keyMatcher(event.logicalKey)) {
      // The hardware phase runs before the same event's focus dispatch;
      // clearing in a microtask keeps the armed state visible to the KeyUp's
      // focus-phase consumers while ending it before any later event.
      scheduleMicrotask(clearSuppression);
    }
    return false;
  }

  void clearSuppression() => _suppressed = false;

  bool consumeIfSuppressed(KeyEvent event) {
    if (!_suppressed) return false;
    if (!_keyMatcher(event.logicalKey)) return false;
    if (event is KeyUpEvent) _suppressed = false;
    if (event is KeyDownEvent && !consumeKeyDowns) {
      _suppressed = false;
      return false;
    }
    return true;
  }
}

/// The key simulator (gamepad, companion remote, Apple TV touch) bypasses [HardwareKeyboard], so its KeyUps must be fed here.
void observeSimulatedKeyEvent(KeyEvent event) {
  SelectKeyUpSuppressor._instance._observeKeyUp(event);
  BackKeyUpSuppressor._instance._observeKeyUp(event);
}

class SelectKeyUpSuppressor {
  static final _instance = _KeyUpSuppressor((k) => k.isSelectKey);

  static void suppressSelectUntilKeyUp() => _instance.suppress();
  static void clearSuppression() => _instance.clearSuppression();
  static bool consumeIfSuppressed(KeyEvent event) => _instance.consumeIfSuppressed(event);
}

class BackKeyUpSuppressor {
  static final _instance = _KeyUpSuppressor((k) => k.isBackKey, consumeKeyDowns: false);

  static void suppressBackUntilKeyUp() => _instance.suppress();

  static void clearSuppression() => _instance.clearSuppression();

  static bool consumeIfSuppressed(KeyEvent event) => _instance.consumeIfSuppressed(event);
}

class BackKeyPressTracker {
  static bool _isBackKeyDown = false;

  /// Also checks [HardwareKeyboard.instance.logicalKeysPressed] in case our tracking drifted.
  static bool get isBackKeyDown {
    if (_isBackKeyDown) return true;
    return HardwareKeyboard.instance.logicalKeysPressed.any((key) => key.isBackKey);
  }

  static bool handleKeyEvent(KeyEvent event) {
    if (event.logicalKey.isBackKey) {
      _isBackKeyDown = event is! KeyUpEvent;
    }
    return false;
  }
}
