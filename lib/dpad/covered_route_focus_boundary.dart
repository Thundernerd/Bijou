import 'package:flutter/widgets.dart';

/// Excludes focus from a subtree while its route is covered (a nested route still reports `isCurrent` under a root-navigator cover),
/// recording the focus path at cover and restoring its deepest surviving node on uncover, since Flutter's own restoration cannot.
class CoveredRouteFocusBoundary extends StatefulWidget {
  const CoveredRouteFocusBoundary({super.key, required this.child});

  final Widget child;

  /// While covered, holds the request and replays it after the uncover restore instead of dropping it.
  static void requestInitialFocus(BuildContext context, FocusNode node) {
    final nodeContext = node.context;
    final holder = _coveredBoundaryAbove(nodeContext != null && nodeContext.mounted ? nodeContext : context);
    if (holder == null) {
      node.requestFocus();
      return;
    }
    holder._heldRequests
      ..remove(node)
      ..add(node);
  }

  /// `_covered` outlives the route's own currency until the next frame.
  static _CoveredRouteFocusBoundaryState? _coveredBoundaryAbove(BuildContext context) {
    _CoveredRouteFocusBoundaryState? covered;
    context.visitAncestorElements((element) {
      if (element is StatefulElement) {
        final state = element.state;
        if (state is _CoveredRouteFocusBoundaryState && state._covered) {
          covered = state;
          return false;
        }
      }
      return true;
    });
    return covered;
  }

  @override
  State<CoveredRouteFocusBoundary> createState() => _CoveredRouteFocusBoundaryState();
}

class _CoveredRouteFocusBoundaryState extends State<CoveredRouteFocusBoundary> {
  final _scope = FocusScopeNode(debugLabel: 'CoveredRouteFocusBoundary');
  bool _covered = false;

  List<FocusNode> _focusPathAtCover = const [];

  final _heldRequests = <FocusNode>[];

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  List<FocusNode> _focusPathBelowScope() {
    if (!_scope.hasFocus) return const [];
    return [
      for (FocusNode? node = FocusManager.instance.primaryFocus; node != null && node != _scope; node = node.parent)
        node,
    ];
  }

  /// Walks [FocusNode.parent] rather than the cached `ancestors`, which can
  /// still list [_scope] for a node whose subtree has since been detached.
  bool _isAttachedBelowScope(FocusNode node) {
    for (FocusNode? ancestor = node.parent; ancestor != null; ancestor = ancestor.parent) {
      if (identical(ancestor, _scope)) return true;
    }
    return false;
  }

  /// Never an intermediate non-scope node, which would park focus on a bare wrapper.
  FocusNode _restoreTarget(List<FocusNode> path) {
    for (final node in path) {
      if (!identical(node, path.first) && node is! FocusScopeNode) continue;
      if (_isAttachedBelowScope(node) && node.canRequestFocus) return node;
    }
    return _scope;
  }

  /// Gives up the focus the exclusion parked on the covered route's scope, so the navigator refocuses the route on top.
  void _yieldFocusToCover(NavigatorState? navigator) {
    if (!mounted || !_covered) return;
    final navigatorScope = navigator?.focusNode.enclosingScope;
    if (navigatorScope == null) return;
    FocusScopeNode? routeScope = _scope.enclosingScope;
    while (routeScope != null && !identical(routeScope.enclosingScope, navigatorScope)) {
      routeScope = routeScope.enclosingScope;
    }
    routeScope?.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  @override
  Widget build(BuildContext context) {
    // ModalRoute.of subscribes to the route's status, so this rebuilds on
    // every isCurrent flip. Outside any route the subtree is never covered.
    final route = ModalRoute.of(context);
    final covered = !(route?.isCurrent ?? true);
    if (!_covered && covered) {
      // This build runs before any descendant rebuilt in the same frame can
      // unmount the focused node, so the path is still whole here.
      _focusPathAtCover = _focusPathBelowScope();
      // The exclusion applies in this build's didUpdateWidget; post-frame
      // callbacks run before the focus change it requested is applied.
      if (_focusPathAtCover.isNotEmpty) {
        final navigator = route?.navigator;
        WidgetsBinding.instance.addPostFrameCallback((_) => _yieldFocusToCover(navigator));
      }
    } else if (_covered && !covered) {
      final path = _focusPathAtCover;
      _focusPathAtCover = const [];
      // The exclusion lifts in didUpdateWidget, after the pop parked focus on the route scope; restore once it has, then replay held requests.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (!_scope.hasFocus) _restoreTarget(path).requestFocus();
        final held = List.of(_heldRequests);
        _heldRequests.clear();
        for (final node in held) {
          if (_isAttachedBelowScope(node)) CoveredRouteFocusBoundary.requestInitialFocus(context, node);
        }
      });
    }
    _covered = covered;
    return ExcludeFocus(
      excluding: covered,
      child: FocusScope(node: _scope, child: widget.child),
    );
  }
}
