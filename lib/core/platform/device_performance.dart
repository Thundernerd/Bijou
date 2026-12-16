import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import 'async_singleton.dart';
import 'device_channel.dart';
import 'platform_detector.dart';
import 'tizen_tv.dart';

enum VisualEffectsSetting { auto, full, reduced }

/// The reduced tier auto-triggers only on low-end Android: a 32-bit process (cheap TV boxes run
/// 32-bit userspace), the low-RAM flag, or ≤ ~2.2 GiB total memory.
class DevicePerformance {
  DevicePerformance._();

  static final AsyncSingleton<DevicePerformance> _singleton = AsyncSingleton();
  @visibleForTesting
  static set debugDetectionGate(Future<void>? value) => _singleton.debugGate = value;

  /// ~2.2 GiB: above what 2 GB boxes report (≤ ~1.95 GiB after kernel
  /// reservations), below 3 GB Shield-class devices (~2.8 GiB).
  static const int _lowMemThresholdBytes = 2252 << 20;

  bool _autoReduced = false;
  VisualEffectsSetting _override = VisualEffectsSetting.auto;

  bool? _is64Bit;
  bool? _isLowRam;
  int? _totalMemBytes;
  String? _renderer, _rendererAutomatic;

  static Future<DevicePerformance> getInstance({VisualEffectsSetting override = VisualEffectsSetting.auto}) =>
      _singleton.getInstance(() => DevicePerformance._().._override = override, (instance) => instance._detect());

  Future<void> _detect() async {
    if (LinuxTv.isTv) return _detectWebOS();
    if (!Platform.isAndroid) return;
    try {
      final result = await deviceChannel.invokeMapMethod<dynamic, dynamic>('getPerformanceSignals');
      if (result == null) return;
      _is64Bit = result['is64Bit'] == true;
      _isLowRam = result['isLowRamDevice'] == true;
      _totalMemBytes = (result['totalMemBytes'] as num?)?.toInt();
      _renderer = result['renderer'] as String?;
      _rendererAutomatic = result['rendererAutomatic'] as String?;
      _autoReduced =
          _is64Bit == false ||
          _isLowRam == true ||
          (_totalMemBytes != null && _totalMemBytes! <= _lowMemThresholdBytes);
      if (_autoReduced) _capSkiaResourceCache();
    } on MissingPluginException {
      // Stale native build: stay on the full tier.
    } on PlatformException {
      // Stay on the full tier.
    }
  }

  /// LG and Samsung TVs all run 32-bit systems, so only memory tells a weak set from a strong one.
  void _detectWebOS() {
    _is64Bit = false;
    try {
      final line = File('/proc/meminfo').readAsLinesSync().firstWhere((l) => l.startsWith('MemTotal:'), orElse: () => '');
      final kb = int.tryParse(RegExp(r'(\d+)').firstMatch(line)?[1] ?? '');
      if (kb != null) _totalMemBytes = kb * 1024;
    } catch (_) {
    }
    _autoReduced = _totalMemBytes != null && _totalMemBytes! <= _lowMemThresholdBytes;
    if (_autoReduced) _capSkiaResourceCache();
  }

  /// Otherwise sized from the surface (hundreds of MB at 4K), driving LMK kills on 2 GB boxes (#1349).
  /// Not a shell arg: FlutterLoader appends its own threshold after it. Impeller ignores it.
  static void _capSkiaResourceCache() {
    SystemChannels.skia.invokeMethod<void>('Skia.setResourceCacheMaxBytes', 48 << 20).ignore();
  }

  static int? get totalMemBytes => _singleton.instance?._totalMemBytes;

  static String? get renderer => _singleton.instance?._renderer;

  static String? get rendererAutomatic => _singleton.instance?._rendererAutomatic;

  /// Hardware only, ignoring the user's effects override. Safe before init.
  static bool get isLowEndHardware => _singleton.instance?._autoReduced ?? false;

  static bool get isReduced {
    final instance = _singleton.instance;
    if (instance == null) return false;
    return switch (instance._override) {
      VisualEffectsSetting.auto => instance._autoReduced,
      VisualEffectsSetting.full => false,
      VisualEffectsSetting.reduced => true,
    };
  }

  static Duration reducedDuration(Duration full) => isReduced ? Duration.zero : full;

  /// ~2.5 GiB: below what 3 GB Shield-class devices report (~2.8 GiB) so they
  /// keep the full display budget, above the 2.2 GiB reduced-tier threshold.
  static const int _fullDisplayBudgetMemBytes = 2560 << 20;

  static double _displayBudgetFactor = 1.0;

  @visibleForTesting
  static double? debugDisplayShortestSideOverride;

  /// Latched by [applyImageCacheBudget]: never probe the display per call, since URL cache keys
  /// derived from it must stay stable for the session.
  static double displayBudgetFactor() => isReduced ? 1.0 : _displayBudgetFactor;

  /// Keeps the previous value until the engine reports metrics, so an early call can't latch 1.0.
  /// Capped at 1.5 below 2.5 GiB: full-budget 4K art is ~33 MB per decoded image.
  static void _detectDisplayBudget() {
    final shortestSide = debugDisplayShortestSideOverride ?? _displayShortestSide();
    if (shortestSide == null || shortestSide <= 0) return;
    var factor = math.min(shortestSide / 1080, 2.0);
    final mem = totalMemBytes;
    if (mem != null && mem < _fullDisplayBudgetMemBytes) factor = math.min(factor, 1.5);
    _displayBudgetFactor = math.max(factor, 1.0);
  }

  static double? _displayShortestSide() {
    try {
      return PlatformDispatcher.instance.implicitView?.display.size.shortestSide;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  static void debugDetectDisplayBudget() => _detectDisplayBudget();

  static void setOverrideSync(VisualEffectsSetting value) {
    _singleton.instance?._override = value;
    applyImageCacheBudget();
  }

  static void applyImageCacheBudget() {
    _detectDisplayBudget();
    final cache = PaintingBinding.instance.imageCache;
    if (PlatformDetector.isDesktopOS()) {
      cache.maximumSize = 1000;
      cache.maximumSizeBytes = 150 << 20;
    } else if (isReduced) {
      // Tiles decode at full TV DPR even on this tier (#2020), so the bytes match the TV baseline.
      cache.maximumSize = 400;
      cache.maximumSizeBytes = 64 << 20;
    } else if (PlatformDetector.isTV()) {
      // Shares RAM with 4K video decode buffers; 4K-surface art carries up to 2x the pixels.
      cache.maximumSize = 500;
      cache.maximumSizeBytes = ((64 << 20) * displayBudgetFactor()).round();
    } else {
      cache.maximumSize = 800;
      cache.maximumSizeBytes = 100 << 20;
    }
  }

  /// Tells a 1080p-composited TV apart from a true 4K surface when artwork looks soft.
  static String describeDisplay() {
    final view = PlatformDispatcher.instance.implicitView;
    if (view == null) return 'unknown';
    final physical = view.physicalSize;
    final dpr = view.devicePixelRatio;
    final logicalWidth = dpr > 0 ? physical.width / dpr : 0;
    final logicalHeight = dpr > 0 ? physical.height / dpr : 0;
    final display = view.display.size;
    final buffer = StringBuffer(
      '${physical.width.round()}x${physical.height.round()} physical, '
      '${logicalWidth.round()}x${logicalHeight.round()} logical @ ${dpr.toStringAsFixed(2)}x',
    );
    if ((display.width - physical.width).abs() > 1 || (display.height - physical.height).abs() > 1) {
      buffer.write(', display ${display.width.round()}x${display.height.round()}');
    }
    buffer.write(' (budget ${displayBudgetFactor().toStringAsFixed(1)}x)');
    return buffer.toString();
  }

  /// Raw signals are always included, even when forced, so a log shows why the tier did or didn't
  /// engage.
  static String describeSync() {
    final instance = _singleton.instance;
    if (instance == null) return 'unknown';
    final tier = isReduced ? 'reduced' : 'full';
    final signals = <String>[
      if (instance._is64Bit != null) (instance._is64Bit! ? '64-bit' : '32-bit'),
      if (instance._isLowRam != null) 'lowRam:${instance._isLowRam}',
      if (instance._totalMemBytes != null) '${(instance._totalMemBytes! / (1024 * 1024 * 1024)).toStringAsFixed(1)}GiB',
    ];
    if (instance._override != VisualEffectsSetting.auto) {
      return signals.isEmpty ? '$tier (forced)' : '$tier (forced; hw: ${signals.join(', ')})';
    }
    return signals.isEmpty ? tier : '$tier (auto: ${signals.join(', ')})';
  }

  @visibleForTesting
  static void debugReset({bool? autoReduced, VisualEffectsSetting? override, int? totalMemBytes}) {
    _displayBudgetFactor = 1.0;
    debugDisplayShortestSideOverride = null;
    if (autoReduced == null && override == null && totalMemBytes == null) {
      _singleton.debugReset();
      return;
    }
    final instance = _singleton.instance ?? DevicePerformance._();
    _singleton.debugReset(instance: instance);
    if (autoReduced != null) instance._autoReduced = autoReduced;
    if (override != null) instance._override = override;
    if (totalMemBytes != null) instance._totalMemBytes = totalMemBytes;
  }
}
