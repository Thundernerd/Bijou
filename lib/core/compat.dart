import 'package:flutter/widgets.dart';

// Older API forms that LG webOS's pinned Flutter SDK (3.38) still has; drop once it catches up.

// ignore: deprecated_member_use
bool tickersOn(BuildContext context) => TickerMode.of(context);

/// Adapts `onReorder`, whose target index still counts the dragged row and which also fires for a
/// no-op move, to `onReorderItem` semantics.
ReorderCallback reorderTo(void Function(int from, int to) move) => (from, to) {
  if (to > from) to -= 1;
  if (from != to) move(from, to);
};
