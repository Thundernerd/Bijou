// From upstream (lib/focus/key_event_utils.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/platform/platform_detector.dart';
import 'dpad_navigator.dart';

class BackKeyCoordinator {
  static bool _handledThisFrame = false;
  static bool _clearScheduled = false;
  static int _clearGeneration = 0;

  static void markHandled() {
    _handledThisFrame = true;
    if (_clearScheduled) return;

    _clearScheduled = true;
    final clearGeneration = _clearGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (clearGeneration != _clearGeneration) return;
      _handledThisFrame = false;
      _clearScheduled = false;
    });
    // addPostFrameCallback does not request a frame; without one the one-shot marker could leak.
    WidgetsBinding.instance.scheduleFrame();
  }

  static void clear() {
    _handledThisFrame = false;
    _clearScheduled = false;
    // Invalidate a pending callback so it cannot clear a newer marker.
    _clearGeneration++;
  }

  static bool consumeIfHandled() {
    if (!_handledThisFrame) return false;
    clear();
    return true;
  }
}

/// Consumes KeyDown/KeyRepeat to avoid duplicate actions, runs [onBack] on KeyUp.
KeyEventResult handleBackKeyAction(KeyEvent event, VoidCallback onBack) {
  if (!event.logicalKey.isBackKey) return KeyEventResult.ignored;

  if (BackKeyUpSuppressor.consumeIfSuppressed(event)) {
    return KeyEventResult.handled;
  }

  // Siri Remote Menu arrives as an engine-synthesized escape: act on KeyDown and swallow the KeyUp, which
  // after Navigator.pop lands on the new focus chain and is consumed by this same branch.
  if (PlatformDetector.isAppleTV()) {
    if (event is KeyDownEvent) {
      BackKeyCoordinator.markHandled();
      onBack();
    }
    return KeyEventResult.handled;
  }

  if (event is KeyUpEvent) {
    BackKeyCoordinator.markHandled();
    onBack();
    return KeyEventResult.handled;
  }
  if (event is KeyDownEvent || event is KeyRepeatEvent) {
    return KeyEventResult.handled;
  }
  return KeyEventResult.ignored;
}

KeyEventResult handleBackKeyNavigation<T>(BuildContext context, KeyEvent event, {T? result}) {
  if (!Navigator.canPop(context)) {
    return KeyEventResult.ignored;
  }
  // An overlay on top handles its own dismissal via DismissAction.
  if (ModalRoute.of(context)?.isCurrent != true) {
    return KeyEventResult.ignored;
  }
  // On KeyUp: the KeyDown can reach both the popping screen and the returned-to screen.
  return handleBackKeyAction(event, () {
    if (ModalRoute.of(context)?.popDisposition != RoutePopDisposition.doNotPop) {
      Navigator.pop(context, result);
      return;
    }
    // A PopScope refused the pop: deliver it like a system back via maybePop, re-arming the marker afterwards
    // so BackKeyCoordinator doesn't drop it as a duplicate.
    BackKeyCoordinator.clear();
    unawaited(Navigator.maybePop(context, result).whenComplete(BackKeyCoordinator.markHandled));
  });
}

/// Consumes all select events so they don't reach platform handlers; fires on the initial KeyDown only.
KeyEventResult handleOneShotSelect(KeyEvent event, VoidCallback onActivate) {
  if (!event.logicalKey.isSelectKey) return KeyEventResult.ignored;
  if (event is KeyDownEvent) onActivate();
  return KeyEventResult.handled;
}

/// Ancestor handlers must leave keys to a focused field: Backspace's deletion shortcut lives above every
/// screen, so claiming it as back would also stop the deletion (#1741).
bool isTextEditingFocused() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return context.findAncestorStateOfType<EditableTextState>() != null;
}

/// Expands a UTF-16 range to whole grapheme clusters so [String.replaceRange] can't split a character.
TextRange expandToGraphemeRange(String text, TextRange range) {
  if (text.isEmpty) return TextRange.empty;

  final first = range.start.clamp(0, text.length);
  final second = range.end.clamp(0, text.length);
  final start = first <= second ? first : second;
  final end = first <= second ? second : first;
  if (start == end) return TextRange.collapsed(start);

  final boundary = CharacterBoundary(text);
  return TextRange(
    start: boundary.getLeadingTextBoundaryAt(start) ?? 0,
    end: boundary.getTrailingTextBoundaryAt(end - 1) ?? text.length,
  );
}

/// Unmapped directions pass through. [trapHorizontalEdges] consumes unmapped LEFT/RIGHT so focus can't escape
/// a self-contained row into an off-screen black hole (#1181).
FocusOnKeyEventCallback dpadKeyHandler({
  VoidCallback? onUp,
  VoidCallback? onDown,
  VoidCallback? onLeft,
  VoidCallback? onRight,
  VoidCallback? onSelect,
  bool trapHorizontalEdges = false,
}) {
  return (FocusNode _, KeyEvent event) {
    // Before the isActionable filter so KeyUp is also consumed.
    if (onSelect != null) {
      final result = handleOneShotSelect(event, onSelect);
      if (result != KeyEventResult.ignored) return result;
    }

    if (!event.isActionable) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key.isUpKey && onUp != null) {
      onUp();
      return KeyEventResult.handled;
    }
    if (key.isDownKey && onDown != null) {
      onDown();
      return KeyEventResult.handled;
    }
    if (key.isLeftKey) {
      if (onLeft != null) {
        onLeft();
        return KeyEventResult.handled;
      }
      if (trapHorizontalEdges) return KeyEventResult.handled;
    }
    if (key.isRightKey) {
      if (onRight != null) {
        onRight();
        return KeyEventResult.handled;
      }
      if (trapHorizontalEdges) return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  };
}

String describeKeyEvent(KeyEvent event) {
  return 'type=${event.runtimeType} logical=${event.logicalKey.keyLabel}/${event.logicalKey.keyId} '
      'physical=${event.physicalKey.usbHidUsage} deviceType=${event.deviceType} character=${event.character}';
}

/// Suppresses the orphaned back KeyUp after any back-key pop (DismissAction pops dialogs on KeyDown).
class BackKeySuppressorObserver extends NavigatorObserver {
  @override
  void didPop(Route route, Route? previousRoute) {
    // handleBackKeyAction already swallows the KeyUp on Apple TV.
    if (PlatformDetector.isAppleTV()) return;
    if (BackKeyPressTracker.isBackKeyDown) {
      BackKeyUpSuppressor.suppressBackUntilKeyUp();
    }
  }
}
