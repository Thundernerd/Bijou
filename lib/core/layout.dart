import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'platform/platform_detector.dart' show PlatformDetector;
import 'platform/tizen_tv.dart';

/// LG and Samsung TVs run Linux too, but have no window.
bool get isDesktopNative =>
    !kIsWeb &&
    !LinuxTv.isTv &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isMacNative => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

bool get hasCustomWindowButtons => isDesktopNative && !isMacNative;

final macFullScreen = ValueNotifier<bool>(false);

final windowFullScreen = ValueNotifier<bool>(false);

class MacFullScreenScope extends InheritedNotifier<ValueNotifier<bool>> {
  MacFullScreenScope({super.key, required super.child}) : super(notifier: macFullScreen);

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MacFullScreenScope>()?.notifier?.value ?? false;
}

enum FormFactor { phone, tablet, desktop }

/// Not on a TV: its remote sets the volume.
bool get playersHaveVolume => !PlatformDetector.isTV();

/// Not on a TV: the video is on its own surface behind the UI, so a small window shows a cropped
/// corner of it, not the picture made smaller.
bool get playersCanMinimize => !PlatformDetector.isTV();

class Layout {
  static const railCollapsed = 72.0;
  static const railExpanded = 280.0;

  static FormFactor of(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = size.width;
    if (w < 640) return FormFactor.phone;
    // Phones in landscape keep phone navigation instead of collapsing vertically into a tablet rail,
    // while unfolded foldables (e.g. Z Fold ~674dp+) and tablets use tablet layout.
    // Never a TV: it is 540 points tall, so any Interface size above about 104% would give it the phone's
    // bottom bar and insets. (The width test above can't catch a TV: at the largest size, 150%, it is 640 wide.)
    if (size.shortestSide < 520 &&
        (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) &&
        !PlatformDetector.isTV()) {
      return FormFactor.phone;
    }
    if (w < 1100) return FormFactor.tablet;
    return FormFactor.desktop;
  }

  static bool isPhone(BuildContext context) => of(context) == FormFactor.phone;

  static double inset(BuildContext context) => switch (of(context)) {
        FormFactor.phone => 16,
        FormFactor.tablet => railCollapsed + 24,
        FormFactor.desktop => railCollapsed + 38,
      };

  static double topChrome(BuildContext context) => windowChrome(context);

  static double windowChrome(BuildContext context) {
    if (hasCustomWindowButtons) return 36;
    if (isMacNative) return MacFullScreenScope.of(context) ? 0 : 28;
    return MediaQuery.paddingOf(context).top;
  }
}
