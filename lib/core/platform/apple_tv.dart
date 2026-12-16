import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:shared_preferences_foundation/shared_preferences_foundation.dart';

import 'apple_tv_prefs.dart';
import 'apple_tv_remote.dart';
import 'tv_secrets.dart';

/// To Dart an Apple TV is iOS; the tvOS build is told apart by --dart-define=TVOS_BUILD=true.
abstract final class AppleTv {
  static const _build = bool.fromEnvironment('TVOS_BUILD');

  @visibleForTesting
  static bool? debugIs;

  static bool get isTv => debugIs ?? _build;

  static const _channel = MethodChannel('vyse/apple_tv');

  // tvOS engine channel: whether Menu goes to the system home screen instead of the app.
  static const _navigation = BasicMessageChannel<Object?>('flutter/tvos_system_navigation', JSONMessageCodec());
  static bool? _menuToSystem;

  static void install() {
    if (!isTv) return;
    // Flutter writes no plugin registrant for tvOS, so Dart-registered plugins are registered here.
    SharedPreferencesFoundation.registerWith();
    // Keeps UserDefaults under tvOS's 1 MB limit, past which the system kills the app. Must run before
    // anything reads a preference.
    AppleTvPrefs.install();
    // sqflite has no tvOS build, so cache indexes live in JSON.
    CachedNetworkImageProvider.defaultCacheManager = CacheManager(
      Config(DefaultCacheManager.key, repo: JsonCacheInfoRepository(databaseName: DefaultCacheManager.key)),
    );
    TvSecrets.install();
    AppleTvRemote.instance.start();
  }

  static Config cacheConfig(
    String key, {
    Duration stalePeriod = const Duration(days: 30),
    int maxNrOfCacheObjects = 200,
    FileService? fileService,
  }) => isTv
      ? Config(
          key,
          stalePeriod: stalePeriod,
          maxNrOfCacheObjects: maxNrOfCacheObjects,
          repo: JsonCacheInfoRepository(databaseName: key),
          fileService: fileService ?? HttpFileService(),
        )
      : Config(key, stalePeriod: stalePeriod, maxNrOfCacheObjects: maxNrOfCacheObjects, fileService: fileService ?? HttpFileService());

  /// The press is routed before it arrives, so the shell keeps this updated as focus moves.
  static void setMenuToSystem(bool on) {
    if (!isTv || _menuToSystem == on) return;
    _menuToSystem = on;
    unawaited(_navigation.send({'menuPassthroughEnabled': on}).catchError((Object _) => null));
  }

  static Future<List<String>> externalPlayers() async {
    if (!isTv) return const [];
    try {
      return (await _channel.invokeListMethod<String>('externalPlayers')) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> openExternal(String player, String url) async {
    if (!isTv) return false;
    try {
      return await _channel.invokeMethod<bool>('openExternal', {'player': player, 'url': url}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// wakelock_plus has no tvOS build.
  static Future<void> keepAwake(bool on) async {
    if (!isTv) return;
    try {
      await _channel.invokeMethod<void>('keepAwake', {'on': on});
    } catch (_) {
      // A build without the native side: the screen saver may come.
    }
  }
}
