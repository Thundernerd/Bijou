import 'dart:async';

import 'core/accent.dart';
import 'data/account/account_sync.dart';
import 'data/lan_sync/lan_bubble_sync.dart';
import 'data/sources/addons.dart' show Addons;
import 'data/sources/badges.dart' show Badges;
import 'data/discord/discord_presence.dart' show DiscordPresence;
import 'data/usage/usage_count.dart';
import 'data/app_settings.dart';
import 'data/net.dart' show EncryptedDns;
import 'data/catalog/tmdb_key.dart' show TmdbKey;
import 'data/downloads/downloads.dart';
import 'data/sources/torrents.dart' show Torrents;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'core/frame_timing.dart';
import 'core/selftest.dart';
import 'core/platform/smooth_motion.dart';
import 'core/interface_scale.dart';
import 'core/layout.dart';
import 'core/platform/window_background.dart';
import 'core/lean.dart';
import 'core/nav.dart' show rootNavigatorKey;
import 'core/logs/perf.dart';
import 'core/logs/stalls.dart';
import 'core/logs/start_log.dart';
import 'core/theme.dart';
import 'core/tv_theme.dart' show tvLook;
import 'dpad/dpad_root.dart';
import 'dpad/gamepad.dart';
import 'dpad/input_mode_tracker.dart';
import 'core/platform/apple_tv.dart';
import 'core/platform/computer_prefs.dart';
import 'core/platform/device_performance.dart';
import 'core/platform/platform_detector.dart' show PlatformDetector, TvDetectionService;
import 'core/platform/webos.dart';
import 'core/platform/tizen_tv.dart';
import 'core/platform/tv_secrets.dart';
import 'core/platform/webos_window.dart';
import 'screens/shell/intro_screen.dart';
import 'screens/shell/shell.dart' show WindowBarLayer;
import 'data/profiles/profile_stores.dart';
import 'data/profiles/profiles.dart';
import 'app_stores.dart';
import 'widgets/common.dart' show showToast;
import 'widgets/section_chrome.dart' show NetImage;

void _hideSystemBars() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

/// A step of the start that must never keep the app from opening: what goes wrong in it, at
/// once or later, is logged and the start goes on.
void _safely(FutureOr<void> Function() step) {
  try {
    final started = step();
    if (started is Future<void>) unawaited(started.then<void>((_) {}, onError: _startFailed));
  } catch (e, s) {
    _startFailed(e, s);
  }
}

void _startFailed(Object e, StackTrace s) => StartLog.failed('a part of the start', e, s);

Future<void> main() async {
  final selfTest = SelfTest.asked;
  if (selfTest != null) await SelfTest.run(selfTest);
  VyseBinding.ensureInitialized();
  // Nothing in here may stop the start: on desktop the window only shows once a page is drawn, so a failure
  // here meant no window at all.
  try {
    await _prepare();
  } catch (e, s) {
    StartLog.failed('the start', e, s);
  }
  runApp(const ProviderScope(child: VyseApp()));
  Gamepad.instance.start();
  // LG: the remote's Back key must be requested again once the first page is up.
  if (WebOS.isTv) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(WebosWindow.keepBackKey()));
  confirmRendererOnceDrawn();
  startPerfLog();
  StallLog.start(); // freezes of 1s or more, to %TEMP%\vyse_stalls.log
  Timer(const Duration(seconds: 6), DiscordPresence.startForApp);
  _tellOfRepair();
}

Future<void> _prepare() async {
  // Before anything reads a setting.
  ComputerPrefs.install();
  // An LG TV older than webOS 24 has no key service for sign-ins and keys: see the class.
  if (LinuxTv.isTv) TvSecrets.install();
  AppleTv.install();
  registerAppStores();
  // Before anything reads profile data.
  await Profiles.prepare();
  // Known before anything is drawn, so the app opens in D-pad mode with the ring on its first control.
  if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.android || LinuxTv.isTv || AppleTv.isTv)) {
    // Upstream's lighter tier for weak boxes (32-bit, ~2 GB RAM): no glow, unanimated focus, smaller caches.
    await Future.wait([
      TvDetectionService.getInstance().then((_) {}, onError: (Object _) {}),
      DevicePerformance.getInstance().then((_) {}, onError: (Object _) {}),
    ]);
  }
  // (an Apple TV says it is iOS, and has no system bars)
  if (!kIsWeb && !AppleTv.isTv && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS)) {
    _hideSystemBars();
    unawaited(SystemChrome.setSystemUIChangeCallback((barsShowing) async {
      if (barsShowing) Future.delayed(const Duration(seconds: 3), _hideSystemBars);
    }));
    AppLifecycleListener(onResume: _hideSystemBars);
  }
  await StartLog.step('the settings', () => ProfileStores.load(StoreLoad.first));
  _safely(SmoothMotion.start);
  // Before anything else goes online, so long-lived HttpClients get the chosen DNS server too.
  _safely(EncryptedDns.start);
  _safely(NetImage.installCache);
  _safely(Lean.decide);
  await StartLog.step('the torrent engine', Torrents.initialize);
  _safely(Downloads.instance.initialize);
  _safely(Addons.start);
  _safely(Badges.start);
  // Read in parallel: none depends on another's data, and serial keychain reads each cost an Android round trip.
  await Future.wait([
    for (final step in <Future<Object?>>[
      ...ProfileStores.loading(StoreLoad.withFirstFrame),
      TmdbKey.initialize(),
    ])
      step.then<void>((_) {}, onError: _startFailed),
  ]);
  _safely(UsageCount.start);
  await AccountSync.initialize(ProfileStores.syncSources).then<void>((_) {}, onError: _startFailed);
  unawaited(LanBubbleSync.initialize(ProfileStores.syncSources));
  unawaited(ProfileStores.load(StoreLoad.afterSync));

  // Backdrops are ~15 MB each at 1440p; the default 100 MB cache re-decoded them mid-animation (200-800 ms stalls).
  final cache = PaintingBinding.instance.imageCache;
  if (isDesktopNative || kIsWeb) {
    cache.maximumSizeBytes = 768 << 20;
    cache.maximumSize = 3000;
    // The GPU texture cache is sized from the screen (~175 MB at 1440p); otherwise images re-upload on every
    // spotlight transition.
    if (isDesktopNative) {
      unawaited(SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', 1024 << 20));
    }
  } else if (DevicePerformance.isReduced) {
    // Upstream's figure for weak boxes.
    cache.maximumSize = 400;
    cache.maximumSizeBytes = 64 << 20;
  } else if (PlatformDetector.isTV()) {
    // TV boxes share memory with the decoder's 4K buffers; upstream keeps 64-128 MB.
    cache.maximumSize = 500;
    cache.maximumSizeBytes = 128 << 20;
  } else {
    cache.maximumSizeBytes = 256 << 20;
  }

  if (isDesktopNative) {
    await windowManager.ensureInitialized();
    final options = WindowOptions(
      title: 'Bijou',
      size: const Size(1440, 900),
      minimumSize: const Size(400, 640),
      center: true,
      backgroundColor: VyseColors.bg,
      titleBarStyle: TitleBarStyle.hidden,
    );
    unawaited(windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
      if (isMacNative) macFullScreen.value = await windowManager.isFullScreen();
    }));
    if (isMacNative) windowManager.addListener(_MacFullScreenWatch());
    if (hasCustomWindowButtons) windowManager.addListener(_FullScreenWatch());
  }
}

void _tellOfRepair() {
  final repair = ComputerPrefs.repair;
  if (repair == null) return;
  final what = switch (repair.kind) {
    PrefsRepairKind.salvaged => "Bijou's settings file was damaged. What could be read from it was kept.",
    PrefsRepairKind.fromCopy => "Bijou's settings file was damaged. An earlier copy of it was put back.",
    PrefsRepairKind.startedNew => "Bijou's settings file was damaged and couldn't be read, so Bijou started as new.",
  };
  var tries = 0;
  Timer.periodic(const Duration(seconds: 3), (t) {
    final context = rootNavigatorKey.currentContext;
    if (++tries < 3 || context == null) {
      if (tries > 20) t.cancel();
      return;
    }
    t.cancel();
    try {
      showToast(context, Text(what), icon: Icons.build_circle_outlined, stay: const Duration(seconds: 10));
    } catch (_) {}
  });
}

class VyseApp extends StatelessWidget {
  const VyseApp({super.key, this.home = const IntroScreen()});

  final Widget home;

  @override
  Widget build(BuildContext context) => InputModeTracker(
        child: SystemColors(
          builder: (light, dark) => ListenableBuilder(
            listenable: Listenable.merge([AppSettings.themeId, AppSettings.themeMode, AppSettings.themeStyle]),
            builder: (context, _) => MaterialApp(
              title: 'Bijou',
              navigatorKey: rootNavigatorKey,
              navigatorObservers: [WindowBarLayer.pages],
              debugShowCheckedModeBanner: false,
              theme: buildVyseTheme(brightness: Brightness.light, system: light),
              darkTheme: buildVyseTheme(brightness: Brightness.dark, system: dark),
              themeMode: switch (tvLook ? 'dark' : AppSettings.themeMode.value) {
                'light' => ThemeMode.light,
                'system' => ThemeMode.system,
                _ => ThemeMode.dark,
              },
              scrollBehavior: const VyseScrollBehavior(),
              home: home,
              builder: (context, child) {
                if (VyseColors.use(Theme.of(context).colorScheme)) {
                  WidgetsBinding.instance.addPostFrameCallback((_) => rebuildForTheme());
                }
                WindowBackground.follow(VyseColors.bg);
                return FrameTimingReadout(
                  child: InterfaceScale(
                    child: _TvTextSize(
                      child: MacFullScreenScope(child: withThemeAccent(DpadRoot(onBack: () => rootNavigatorKey.currentState?.maybePop(), child: WindowBarLayer(child: child ?? const SizedBox.shrink())))),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
}

/// Samsung passes the TV's font-size setting in as a text scale of up to 2.5, overflowing the layout, so LG and
/// Samsung use the app's own size; Android TV keeps its scale.
class _TvTextSize extends StatelessWidget {
  const _TvTextSize({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!LinuxTv.isTv) return child;
    return MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling), child: child);
  }
}

class _MacFullScreenWatch with WindowListener {
  @override
  void onWindowEnterFullScreen() => macFullScreen.value = true;

  @override
  void onWindowLeaveFullScreen() => macFullScreen.value = false;
}

class _FullScreenWatch with WindowListener {
  @override
  void onWindowEnterFullScreen() => windowFullScreen.value = true;

  @override
  void onWindowLeaveFullScreen() => windowFullScreen.value = false;
}
