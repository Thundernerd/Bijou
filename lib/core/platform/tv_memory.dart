// On LG and Samsung TVs the TV's player shares the app's memory limit and the TV kills an app
// that exceeds it (seen on Tizen 8 with 4K HEVC), so the image cache shrinks while a film plays.

import 'package:flutter/widgets.dart';

abstract final class TvMemory {
  static int _films = 0;
  static int? _keptBytes;
  static int? _keptCount;

  static const filmBytes = 24 << 20;

  static void filmOpened() {
    if (_films++ > 0) return;
    try {
      final cache = PaintingBinding.instance.imageCache;
      _keptBytes = cache.maximumSizeBytes;
      _keptCount = cache.maximumSize;
      cache.clear();
      cache.maximumSizeBytes = filmBytes;
      cache.maximumSize = 120;
    } catch (_) {
      // No binding in tests that drive a player without one.
    }
  }

  static void filmClosed() {
    if (_films == 0) return;
    if (--_films > 0) return;
    try {
      final cache = PaintingBinding.instance.imageCache;
      if (_keptBytes != null) cache.maximumSizeBytes = _keptBytes!;
      if (_keptCount != null) cache.maximumSize = _keptCount!;
    } catch (_) {}
    _keptBytes = null;
    _keptCount = null;
  }

  @visibleForTesting
  static int get debugFilms => _films;
}
