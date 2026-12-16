import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'webos.dart';

/// Dart reports Tizen as Linux, so the build is told apart by --dart-define=VYSE_TIZEN=true.
abstract final class TizenTv {
  static const _build = bool.fromEnvironment('VYSE_TIZEN');

  @visibleForTesting
  static bool? debugIs;

  static bool get isTv => debugIs ?? _build;

  static const packageId = 'net.tnrd.bijou';

  /// The Tizen API the package targets (6.0, 6.5 or 10.0); updates pick the package by it.
  static const packageApi = String.fromEnvironment('VYSE_TIZEN_API', defaultValue: '6.5');

  /// By full path: nothing promises a TV searches the app's own folder for a bare library name.
  static String? library(String name) {
    for (final dir in _libraryDirs()) {
      final path = '$dir/$name';
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  static List<String>? _dirs;

  static List<String> _libraryDirs() => _dirs ??= [
    if (_resourceDir() case final res?) '${Directory(res).parent.path}/lib',
    '/opt/usr/globalapps/$packageId/lib',
    '/opt/usr/apps/$packageId/lib',
    '/usr/apps/$packageId/lib',
  ];

  /// Either a sales name (UE43T5300) or a chassis code; tizen_film_plan.dart only reads sales names.
  static String? get modelName {
    if (!isTv) return null;
    final known = _model;
    if (known != null) return known.isEmpty ? null : known;
    String found = '';
    try {
      final lib = DynamicLibrary.open('libcapi-system-info.so.0');
      final get = lib.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>), int Function(Pointer<Utf8>, Pointer<Pointer<Utf8>>)>('system_info_get_platform_string');
      final key = 'http://tizen.org/system/model_name'.toNativeUtf8();
      final out = malloc<Pointer<Utf8>>()..value = nullptr;
      try {
        if (get(key, out) == 0 && out.value != nullptr) {
          found = out.value.toDartString().trim();
          malloc.free(out.value); // (the system hands over a copy made with malloc)
        }
      } finally {
        malloc.free(key);
        malloc.free(out);
      }
    } catch (_) {
      // No such library: not a TV.
    }
    _model = found;
    return found.isEmpty ? null : found;
  }

  static String? _model;

  static String? _resourceDir() {
    try {
      final lib = DynamicLibrary.open('libcapi-appfw-app-common.so.0');
      final get = lib.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('app_get_resource_path');
      final p = get();
      if (p == nullptr) return null;
      final path = p.toDartString();
      malloc.free(p); // (the framework hands over a copy made with malloc)
      return path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    } catch (_) {
      return null;
    }
  }
}

abstract final class LinuxTv {
  static bool get isTv => WebOS.isTv || TizenTv.isTv;
}
