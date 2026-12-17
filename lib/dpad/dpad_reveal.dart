// VyseTV addition. Never uses Scrollable.ensureVisible: it jumps every list at once.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show CacheExtentStyle, RenderAbstractViewport, RenderViewportBase;

import '../core/interface_scale.dart' show InterfaceScale;
import 'focus_theme.dart';

class DpadInsets extends InheritedWidget {
  const DpadInsets({super.key, required this.insets, required super.child});

  final EdgeInsets insets;

  /// Read when focus moves, not while building: the caller does not rebuild when it changes.
  static EdgeInsets of(BuildContext context) => context.getInheritedWidgetOfExactType<DpadInsets>()?.insets ?? EdgeInsets.zero;

  @override
  bool updateShouldNotify(DpadInsets oldWidget) => oldWidget.insets != insets;
}

class DpadRevealBlock extends StatelessWidget {
  const DpadRevealBlock({super.key, this.overInner = false, required this.child});

  final Widget child;

  /// Also for what sits in a block of its own inside this one (a row's): revealing it shows this
  /// block from its top as far as the view allows, as long as the item itself still fits below that
  /// top. A Person page's name and its Known for row, on a TV.
  final bool overInner;

  @override
  Widget build(BuildContext context) => child;
}

abstract final class DpadReveal {
  static const double margin = 12;

  static const double snapToEnd = 72;

  /// Nodes whose owner reveals them itself (FocusableWrapper), so the app-wide fallback leaves them alone.
  static final ownerReveals = Expando<bool>('ownerReveals');

  static final startsPage = Expando<bool>('startsPage');

  static final startsPageElse = Expando<bool>('startsPageElse');

  static final entersRail = Expando<bool>('entersRail');

  static Rect? _globalRect(RenderObject? object) {
    if (object is! RenderBox || !object.attached || !object.hasSize) return null;
    return MatrixUtils.transformRect(object.getTransformTo(null), Offset.zero & object.size);
  }

  /// A control in the overlay (a menu opened in place) isn't drawn inside its page's lists: scrolling them wouldn't reveal it.
  static bool _carries(RenderObject? list, RenderObject? object) {
    for (RenderObject? r = object; r != null; r = r.parent) {
      if (identical(r, list)) return true;
    }
    return false;
  }

  static Rect _window(BuildContext context) {
    final view = View.maybeOf(context);
    if (view == null) return Rect.largest;
    final size = view.physicalSize / view.devicePixelRatio;
    // VyseTV: the insets are the app's points, the window the screen's; at an Interface size
    // other than 100% they differ
    return (DpadInsets.of(context) * InterfaceScale.factor).deflateRect(Offset.zero & size);
  }

  static Rect visibleArea(BuildContext context) {
    final object = context.findRenderObject();
    var area = _window(context);
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      final list = scrollable.context.findRenderObject();
      final box = _globalRect(list);
      if (box != null && _carries(list, object)) area = area.intersect(box);
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    return area;
  }

  static void reveal(BuildContext context, {double alignment = 0.5, bool comfortable = false}) {
    if (!context.mounted) return;
    final object = context.findRenderObject();
    var item = _globalRect(object);
    if (item == null) return;
    final window = _window(context);

    Element? blockElement, outerElement;
    context.visitAncestorElements((element) {
      final w = element.widget;
      if (blockElement == null) {
        if (w is DpadRevealBlock) blockElement = element;
        return true;
      }
      // past the item's block, up to its list: one that is over the blocks inside it
      if (w is DpadRevealBlock && w.overInner) {
        outerElement = element;
        return false;
      }
      return w is! Scrollable;
    });
    var block = _globalRect(blockElement?.findRenderObject());
    var outer = _globalRect(outerElement?.findRenderObject());

    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      final position = scrollable.position;
      final list = scrollable.context.findRenderObject();
      final box = _globalRect(list);
      if (box != null && _carries(list, object) && position.hasContentDimensions && position.maxScrollExtent.isFinite && position.maxScrollExtent > position.minScrollExtent) {
        final seen = box.intersect(window);
        final vertical = position.axis == Axis.vertical;
        double delta;
        if (vertical) {
          // a tall block starting above the view: show from its top so a Hero returns cleanly to the start
          final inThisList = blockElement != null && Scrollable.maybeOf(blockElement!) == scrollable;
          final outerHere = outerElement != null && outer != null && Scrollable.maybeOf(outerElement!) == scrollable;
          if (outerHere && item!.bottom - outer.top + margin * 2 <= seen.height) {
            final shown = item.top >= seen.top + margin && item.bottom <= seen.bottom - margin;
            delta = outer.height + margin * 2 <= seen.height
                ? _towards(outer.top, outer.bottom, seen.top, seen.bottom, alignment, comfortable)
                : (shown ? 0 : (outer.top - margin) - seen.top);
          } else if (inThisList && block != null && block.height + margin * 2 <= seen.height) {
            delta = _towards(block.top, block.bottom, seen.top, seen.bottom, alignment, comfortable);
          } else if (inThisList && block != null && block.top < seen.top && (item!.bottom - block.top + margin * 2) <= seen.height) {
            delta = (block.top - margin) - seen.top;
          } else {
            delta = _towards(item!.top, item.bottom, seen.top, seen.bottom, alignment, comfortable);
          }
        } else {
          delta = _justEnough(item!.left, item.right, seen.left, seen.right);
        }
        if (axisDirectionIsReversed(position.axisDirection)) delta = -delta;

        var to = (position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent);
        if (to < position.pixels && to - position.minScrollExtent <= snapToEnd) to = position.minScrollExtent;
        if (to > position.pixels && position.maxScrollExtent - to <= snapToEnd) to = position.maxScrollExtent;
        final moved = to - position.pixels;
        if (moved.abs() > 0.5) {
          position.animateTo(
            to,
            duration: vertical ? const Duration(milliseconds: 200) : FocusTheme.navigationScrollDuration(),
            curve: Curves.easeOutCubic,
          );
          final shift = axisDirectionIsReversed(position.axisDirection) ? moved : -moved;
          final by = vertical ? Offset(0, shift) : Offset(shift, 0);
          item = item!.shift(by);
          block = block?.shift(by);
          outer = outer?.shift(by);
        }
      }
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
  }

  /// Never so far that the control leaves what the list keeps built (it would be thrown away, and focus with it).
  static (ScrollPosition, double)? scrollOn(BuildContext context, TraversalDirection direction) {
    if (!context.mounted) return null;
    final object = context.findRenderObject();
    final item = _globalRect(object);
    if (item == null) return null;
    final vertical = direction == TraversalDirection.up || direction == TraversalDirection.down;
    final onward = direction == TraversalDirection.down || direction == TraversalDirection.right;
    var scrollable = Scrollable.maybeOf(context);
    while (scrollable != null) {
      final position = scrollable.position;
      final list = scrollable.context.findRenderObject();
      if ((position.axis == Axis.vertical) == vertical && _carries(list, object) && position.hasContentDimensions && position.hasViewportDimension) {
        // the list's viewport: a list that builds lazily is drawn by one, with its cache (its own
        // is the outermost below it: a list inside it that runs the same way has one too)
        RenderViewportBase? viewport;
        for (RenderObject? r = object; r != null && !identical(r, list); r = r.parent) {
          if (r is RenderViewportBase && r.axis == position.axis) viewport = r;
        }
        final box = _globalRect(viewport);
        if (viewport != null && box != null) {
          // (in pixels, or in screens; the webOS build's Flutter has no scrollCacheExtent)
          // ignore: deprecated_member_use
          final style = viewport.cacheExtentStyle;
          // ignore: deprecated_member_use
          final extent = viewport.cacheExtent;
          final cache = style == CacheExtentStyle.viewport ? (extent ?? 0) * position.viewportDimension : (extent ?? RenderAbstractViewport.defaultCacheExtent);
          final forward = onward != axisDirectionIsReversed(position.axisDirection);
          final beyond = forward ? position.maxScrollExtent - position.pixels : position.pixels - position.minScrollExtent;
          final lead = switch (direction) {
            TraversalDirection.down => item.bottom - box.top,
            TraversalDirection.up => box.bottom - item.top,
            TraversalDirection.right => item.right - box.left,
            TraversalDirection.left => box.right - item.left,
          };
          final by = math.min(math.min(position.viewportDimension, beyond), lead + cache - margin);
          if (beyond > cache + 1 && by > margin) {
            final to = forward ? position.pixels + by : position.pixels - by;
            position.animateTo(
              to,
              duration: vertical ? const Duration(milliseconds: 200) : FocusTheme.navigationScrollDuration(),
              curve: Curves.easeOutCubic,
            );
            return (position, to);
          }
        }
      }
      scrollable = Scrollable.maybeOf(scrollable.context);
    }
    return null;
  }

  /// Nothing when close enough already (moving sideways along a row must not nudge the page).
  static double _towards(double lo, double hi, double from, double to, double alignment, bool comfortable) {
    final size = hi - lo, room = to - from;
    final inView = lo >= from + margin && hi <= to - margin;
    if (size + margin * 2 > room) return _justEnough(lo, hi, from, to);
    if (comfortable && lo >= from + room * 0.2 && hi <= to - room * 0.2) return 0;
    final delta = lo - (from + (room - size) * alignment);
    if (inView && delta.abs() < math.max(size / 2, margin)) return 0;
    return delta;
  }

  static double _justEnough(double lo, double hi, double from, double to) {
    final a = lo - margin, b = hi + margin;
    if (b - a > to - from) return a - from;
    if (a < from) return a - from;
    if (b > to) return b - to;
    return 0;
  }
}
