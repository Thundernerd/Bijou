// The server address belongs to the device ("device." keys are never swapped between profiles, synced or
// backed up). Switching servers signs every profile out: a sign-in means nothing on another server.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../net.dart';
import '../server_config.dart' as config;

enum ServerProblem {
  invalid,
  unreachable,
  notPocketBase,
  notVyse,
}

abstract final class AccountServer {
  static const _key = 'device.accountServer';
  static const _askedKey = 'device.accountServer.asked';
  static const _sessionKey = 'vyse.auth';

  /// No trailing slash; '' for none.
  static final address = ValueNotifier<String>(config.accountServer);

  static String get builtIn => debugBuiltIn ?? config.accountServer;

  @visibleForTesting
  static String? debugBuiltIn;

  @visibleForTesting
  static http.Client? debugClient;

  static bool _asked = true;

  static bool get needsSetup => !_asked;

  /// Must run before the account client is made.
  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    address.value = saved ?? builtIn;
    _asked = saved != null || prefs.getBool(_askedKey) == true || builtIn.isNotEmpty || (prefs.getString(_sessionKey)?.isNotEmpty ?? false);
  }

  static Future<void> save(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value);
    await prefs.setBool(_askedKey, true);
    _asked = true;
    address.value = value;
  }

  static Future<void> skip() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_askedKey, true);
    _asked = true;
  }

  static String? normalize(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || (u.scheme != 'https' && u.scheme != 'http') || u.host.isEmpty) return null;
    if (u.hasQuery || u.hasFragment || u.userInfo.isNotEmpty) return null;
    var out = u.toString();
    while (out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /// Null when [address] is a VyseTV server (PocketBase health check plus the hooks' username check).
  static Future<ServerProblem?> check(String address) async {
    if (normalize(address) != address) return ServerProblem.invalid;
    final client = debugClient ?? netClient;
    const wait = Duration(seconds: 12);
    try {
      final health = await client.get(Uri.parse('$address/api/health')).timeout(wait);
      if (health.statusCode != 200 || !_isJson(health.body)) return ServerProblem.notPocketBase;
      final probe = await client.get(Uri.parse('$address/api/vyse/username/vysetv_server_check')).timeout(wait);
      final j = _json(probe.body);
      if (probe.statusCode != 200 || j == null || !j.containsKey('available')) return ServerProblem.notVyse;
      return null;
    } catch (_) {
      return ServerProblem.unreachable;
    }
  }

  static String describe(ServerProblem problem) => switch (problem) {
    ServerProblem.invalid => 'Enter an address like https://accounts.example.com',
    ServerProblem.unreachable => "Can't reach that address. Check it and your connection.",
    ServerProblem.notPocketBase => "That address answers, but it isn't a PocketBase server.",
    ServerProblem.notVyse => "That's a PocketBase server without VyseTV's account setup on it.",
  };

  static bool _isJson(String body) {
    try {
      json.decode(body);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic>? _json(String body) {
    try {
      final j = json.decode(body);
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }
}
