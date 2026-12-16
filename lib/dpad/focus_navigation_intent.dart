// From upstream (lib/focus/focus_navigation_intent.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/platform/platform_detector.dart';
import 'dpad_navigator.dart';

/// A node whose owner consumes arrow keys itself (the player seeks with them), so arrows pressed while it
/// has focus must not switch the app into keyboard mode. Only needed for nodes that can gain focus without
/// the viewer navigating to them (autofocus, a focus reclaim).
class DirectionalShortcutFocusNode extends FocusNode {
  DirectionalShortcutFocusNode({required this.consumesDirectionalKeys, super.debugLabel, super.skipTraversal});

  /// Takes the key because a feature can own one axis and not the other.
  final bool Function(LogicalKeyboardKey key) consumesDirectionalKeys;

  static bool ownsDirectionalKeys(FocusNode? node, LogicalKeyboardKey key) =>
      node is DirectionalShortcutFocusNode && node.consumesDirectionalKeys(key);
}

/// The owner vends the selected item's rect so swipe-step pricing doesn't use the screen-wide row rect
/// (which would price a step at the travel cap); null falls back to the fixed step distance.
class LockedFocusRowNode extends FocusNode {
  LockedFocusRowNode({required this.focusedItemRect, super.debugLabel, super.skipTraversal});

  final Rect? Function() focusedItemRect;
}

/// Decides both keyboard-mode switching and handing focus to the player chrome; they must never disagree.
/// Enter and Escape from a physical keyboard act on what is focused and are not navigation.
bool eventRequestsFocusNavigation(KeyEvent event, {FocusNode? focused}) {
  if (event is! KeyDownEvent) return false;
  final key = event.logicalKey;

  if (key == LogicalKeyboardKey.tab) return true;

  if (key.isContextMenuKey) return true;

  // On TV a remote's OK can arrive as a keyboard `enter` (as pin_entry_dialog.dart also handles).
  if (key.isSelectKey) {
    return event.isTvSelectEvent || (PlatformDetector.isTV() && event.isPhysicalKeyboardEnter);
  }

  // A physical keyboard's `escape` and `browserBack` only dismiss, so they don't count.
  if (key.isBackKey) {
    return key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.gameButtonB || !event.isPhysicalKeyboardEvent;
  }

  if (key.isDpadDirection) {
    return !DirectionalShortcutFocusNode.ownsDirectionalKeys(focused ?? FocusManager.instance.primaryFocus, key);
  }

  return false;
}
