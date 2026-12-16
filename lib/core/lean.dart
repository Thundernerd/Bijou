import 'package:flutter/widgets.dart';

import '../data/app_settings.dart';
import 'platform/device_performance.dart';
import 'platform/platform_detector.dart' show PlatformDetector;

/// Lean drawing for TVs (old GPU, 2M+ pixels): Flutter's reduce-motion on, nothing animating at
/// rest, fewer stacked scrims. On for Android TV unless Settings says otherwise; off elsewhere.
abstract final class Lean {
  static bool get on => debugOn ?? _on;
  static bool _on = false;

  static bool get weak => on && (debugWeak ?? DevicePerformance.isReduced);

  /// Tests: overrides [on]; set `debugSemanticsDisableAnimations` with it for the motion side.
  @visibleForTesting
  static bool? debugOn;

  @visibleForTesting
  static bool? debugWeak;

  static final changes = ValueNotifier<bool>(false);

  static void decide() {
    final was = _on;
    _on = switch (AppSettings.leanMotion.value) {
      'on' => true,
      'off' => false,
      _ => PlatformDetector.isTV(),
    };
    VyseBinding.reduceMotion = _on;
    changes.value = _on;
    if (was != _on) _buildAgain();
  }

  /// Leanness is decided at build time, so a change rebuilds everything.
  static void _buildAgain() {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }

  static void choose(bool lean) {
    AppSettings.leanMotion.set(lean ? 'on' : 'off');
    decide();
  }

  static Duration time(Duration full) => on ? Duration.zero : full;

  /// Lean: stays still, so an idle page draws nothing. Not for spinners: they show work going on.
  static AnimationController loop(AnimationController c, {bool reverse = false}) {
    if (!on) c.repeat(reverse: reverse);
    return c;
  }
}

/// With reduce-motion on, an [AnimationController] not marked preserve runs at 1/20 of its length
/// (Flutter's rule); scrolling and repeating animations are unaffected.
class VyseBinding extends WidgetsFlutterBinding {
  static bool reduceMotion = false;

  static bool _made = false;

  static WidgetsBinding ensureInitialized() {
    if (!_made) {
      _made = true;
      // Never a second binding: if Flutter's was made first, only the shorter animations are lost.
      WidgetsBinding? there;
      try {
        there = WidgetsBinding.instance;
      } catch (_) {
        // None yet: the usual case.
      }
      if (there == null) VyseBinding();
    }
    return WidgetsBinding.instance;
  }

  @override
  bool get disableAnimations => reduceMotion || super.disableAnimations;
}
