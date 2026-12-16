import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import 'tv_theme.dart' show tvLook;

/// Settings > Appearance > Interface size: the app is laid out at [AppSettings.uiScale] percent of
/// the screen's points and drawn scaled to fill it.
class InterfaceScale extends StatelessWidget {
  const InterfaceScale({super.key, required this.child});
  final Widget child;

  static const steps = [75, 85, 100, 115, 130, 150];

  static double get factor => AppSettings.uiScale.value / 100;

  /// The app is drawn scaled from the top left, so a window point maps into app space divided by
  /// the scale; menus placed at the raw point open away from what was pressed.
  static Offset inApp(Offset window) {
    final s = factor.clamp(.5, 2.0);
    return s == 1 ? window : window / s;
  }

  static void step(int dir) {
    final now = AppSettings.uiScale.value;
    final next = dir > 0 ? steps.where((s) => s > now) : steps.reversed.where((s) => s < now);
    if (next.isNotEmpty) AppSettings.uiScale.set(next.first);
  }

  static bool get _keys =>
      !kIsWeb &&
      !tvLook &&
      switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    SingleActivator key(LogicalKeyboardKey k, {bool shift = false}) => SingleActivator(k, control: !mac, meta: mac, shift: shift);
    // The same widgets at every size, so changing it rebuilds nothing beneath.
    return CallbackShortcuts(
      bindings: !_keys
          ? const {}
          : {
              key(LogicalKeyboardKey.equal): () => step(1),
              key(LogicalKeyboardKey.equal, shift: true): () => step(1),
              key(LogicalKeyboardKey.add): () => step(1),
              key(LogicalKeyboardKey.numpadAdd): () => step(1),
              key(LogicalKeyboardKey.minus): () => step(-1),
              key(LogicalKeyboardKey.numpadSubtract): () => step(-1),
              key(LogicalKeyboardKey.digit0): () => AppSettings.uiScale.set(100),
              key(LogicalKeyboardKey.numpad0): () => AppSettings.uiScale.set(100),
            },
      child: ValueListenableBuilder<int>(
        valueListenable: AppSettings.uiScale,
        builder: (context, percent, _) {
          final s = (percent / 100).clamp(.5, 2.0);
          final mq = MediaQuery.of(context);
          final size = mq.size / s;
          return MediaQuery(
            data: s == 1
                ? mq
                : mq.copyWith(
                    size: size,
                    devicePixelRatio: mq.devicePixelRatio * s,
                    padding: mq.padding / s,
                    viewPadding: mq.viewPadding / s,
                    viewInsets: mq.viewInsets / s,
                    systemGestureInsets: mq.systemGestureInsets / s,
                  ),
            // A FittedBox, not a Transform over an OverflowBox: that kept hit-testing at the screen's size,
            // so below 100% taps near the bottom or right edge reached nothing.
            child: FittedBox(
              fit: BoxFit.fill,
              alignment: Alignment.topLeft,
              child: SizedBox(width: size.width, height: size.height, child: child),
            ),
          );
        },
      ),
    );
  }
}
