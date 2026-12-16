import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';

class WindowBar extends StatefulWidget {
  const WindowBar({super.key}) : _layer = false;
  const WindowBar._layer() : _layer = true;
  final bool _layer;

  @override
  State<WindowBar> createState() => _WindowBarState();
}

class _WindowBarState extends State<WindowBar> {
  Route<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget._layer) return;
    _route = ModalRoute.of(context);
    WindowBarLayer._own(_route);
  }

  @override
  void dispose() {
    // (its page gone: let go of it; a page that only put its bar away, in full screen, keeps it)
    final route = _route;
    if (route != null && !route.isActive) WindowBarLayer._owners.remove(route);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: Layout.windowChrome(context),
        child: Row(children: [
          const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
          if (hasCustomWindowButtons) ...[
            _WinButton(icon: Icons.remove_rounded, onTap: () => windowManager.minimize()),
            _WinButton(
              icon: Icons.crop_square_rounded,
              onTap: () async => await windowManager.isMaximized()
                  ? windowManager.unmaximize()
                  : windowManager.maximize(),
            ),
            _WinButton(icon: Icons.close_rounded, danger: true, onTap: () => windowManager.close()),
          ],
        ]),
      );
}

class WindowBarLayer extends StatefulWidget {
  const WindowBarLayer({super.key, required this.child});
  final Widget child;

  static final pages = _WindowPages();

  static final _owners = <Route<dynamic>>{};

  static void _own(Route<dynamic>? route) {
    if (route != null && _owners.add(route)) pages._changed();
  }

  @override
  State<WindowBarLayer> createState() => _WindowBarLayerState();
}

class _WindowPages extends NavigatorObserver with ChangeNotifier {
  final _list = <Route<dynamic>>[];

  Route<dynamic>? get top => _list.isEmpty ? null : _list.last;

  void _changed() => notifyListeners();

  void _add(Route<dynamic>? route) {
    if (route == null || route is PopupRoute) return;
    _list.add(route);
    notifyListeners();
  }

  void _drop(Route<dynamic>? route) {
    if (route == null) return;
    WindowBarLayer._owners.remove(route);
    if (_list.remove(route)) notifyListeners();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _drop(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _drop(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _list.indexOf(oldRoute);
    if (at >= 0 && newRoute != null && newRoute is! PopupRoute) {
      WindowBarLayer._owners.remove(oldRoute);
      _list[at] = newRoute;
      notifyListeners();
    } else {
      _drop(oldRoute);
      _add(newRoute);
    }
  }
}

class _WindowBarLayerState extends State<WindowBarLayer> {
  @override
  void initState() {
    super.initState();
    if (!hasCustomWindowButtons) return;
    WindowBarLayer.pages.addListener(_update);
    windowFullScreen.addListener(_update);
  }

  @override
  void dispose() {
    WindowBarLayer.pages.removeListener(_update);
    windowFullScreen.removeListener(_update);
    super.dispose();
  }

  // (the navigator tells of its pages while it builds: the bar follows once that frame is done)
  void _update() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!hasCustomWindowButtons) return widget.child;
    final top = WindowBarLayer.pages.top;
    final show = top != null && !WindowBarLayer._owners.contains(top) && !windowFullScreen.value;
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      if (show) const Positioned(top: 0, left: 0, right: 0, child: ExcludeFocus(child: WindowBar._layer())),
    ]);
  }
}

class _WinButton extends StatelessWidget {
  const _WinButton({required this.icon, required this.onTap, this.danger = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 40,
          height: 32,
          color: hovered
              ? (danger ? const Color(0xFFE5383B) : VyseColors.ink.withValues(alpha: .08))
              : Colors.transparent,
          child: Icon(icon, size: 13, color: hovered ? (danger ? Colors.white : VyseColors.text) : Color.lerp(VyseColors.textDim, VyseColors.textFaint, .5)),
        ),
      );
}
