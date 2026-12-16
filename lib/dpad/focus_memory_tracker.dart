// From upstream (lib/focus/focus_memory_tracker.dart, GPL-3.0). Kept as upstream wrote it so the two can be
// compared; anything changed for VyseTV is marked "VyseTV".
import 'package:flutter/material.dart';

class FocusMemoryTracker {
  final Map<String, FocusNode> _nodes = {};
  final Set<String> _focused = {};
  final VoidCallback? _onFocusChanged;
  final String _debugLabelPrefix;
  String? _lastFocusedKey;

  // VyseTV: the names given the long way (the webOS build's Dart has no private named parameters)
  FocusMemoryTracker({VoidCallback? onFocusChanged, String debugLabelPrefix = 'focus'})
    : _onFocusChanged = onFocusChanged,
      _debugLabelPrefix = debugLabelPrefix;

  FocusNode get(String key, {String? debugLabel}) {
    return _nodes.putIfAbsent(key, () {
      final node = FocusNode(debugLabel: debugLabel ?? '${_debugLabelPrefix}_$key');
      node.addListener(() {
        final wasFocused = _focused.contains(key);
        if (node.hasFocus && !wasFocused) {
          _focused.add(key);
          _lastFocusedKey = key;
          _onFocusChanged?.call();
        } else if (!node.hasFocus && wasFocused) {
          _focused.remove(key);
          _onFocusChanged?.call();
        }
      });
      return node;
    });
  }

  String? get lastFocusedKey => _lastFocusedKey;

  bool isFocused(String key) => _focused.contains(key);

  FocusNode? nodeFor(String key) => _nodes[key];

  bool restoreFocus({String? fallbackKey}) {
    if (_lastFocusedKey != null) {
      final node = _nodes[_lastFocusedKey];
      if (node != null) {
        node.requestFocus();
        return true;
      }
    }
    if (fallbackKey != null) {
      final node = _nodes[fallbackKey];
      if (node != null) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  void pruneExcept(Set<String> validKeys) {
    final toRemove = _nodes.keys.where((k) => !validKeys.contains(k)).toList();
    for (final key in toRemove) {
      _nodes[key]?.dispose();
      _nodes.remove(key);
      _focused.remove(key);
    }
    if (_lastFocusedKey != null && !validKeys.contains(_lastFocusedKey)) {
      _lastFocusedKey = null;
    }
  }

  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _nodes.clear();
    _focused.clear();
  }
}
