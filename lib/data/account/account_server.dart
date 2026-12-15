// The account server this device uses: picked on the first start (screens/profile/server_setup.dart)
// or later under Settings > Account, so one public build can work with anyone's own server.
//
// A build can still carry an address of its own (`accountServer` in server_config.dart): it is
// used until the user picks another, and a build that has one never asks.
//
// The address belongs to the device, not to a profile ("device." keys are never swapped between
// profiles, never synced and never in a settings backup). Moving to another server signs every
// profile out, since a sign-in on one server means nothing on another.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../net.dart';
import '../server_config.dart' as config;

/// Why an address can't be used, as [AccountServer.check] finds it.
enum ServerProblem {
  /// Not an http(s) address with a host.
  invalid,

  /// Nothing answered, or it took too long.
  unreachable,

  /// Something answered, but not PocketBase.
  notPocketBase,

  /// PocketBase answered, but without VyseTV's hooks on it.
  notVyse,
}

abstract final class AccountServer {
  static const _key = 'device.accountServer';
  static const _askedKey = 'device.accountServer.asked';
  static const _sessionKey = 'vyse.auth';

  /// The address in use, without a slash at the end; '' for none (no accounts on this device).
  static final address = ValueNotifier<String>(config.accountServer);

  /// The address this build came with ('' for none).
  static String get builtIn => debugBuiltIn ?? config.accountServer;

  /// Tests: the address the build came with, in place of server_config.dart's.
  @visibleForTesting
  static String? debugBuiltIn;

  /// Tests: what asks the server in [check].
  @visibleForTesting
  static http.Client? debugClient;

  static bool _asked = true;

  /// Whether the first start should ask for a server: a build without one of its own, on a
  /// device that hasn't answered yet and isn't signed in from before.
  static bool get needsSetup => !_asked;

  /// Reads the saved address (Account.initialize, before the account client is made).
  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);
    address.value = saved ?? builtIn;
    _asked = saved != null || prefs.getBool(_askedKey) == true || builtIn.isNotEmpty || (prefs.getString(_sessionKey)?.isNotEmpty ?? false);
  }

  /// Saves [value] (already [normalize]d, or '' for none) as the address in use.
  static Future<void> save(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value);
    await prefs.setBool(_askedKey, true);
    _asked = true;
    address.value = value;
  }

  /// The first start: no server for now (one can be set under Settings > Account).
  static Future<void> skip() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_askedKey, true);
    _asked = true;
  }

  /// What was typed, as an address: "https://" added when there is no scheme, the slashes at
  /// the end taken off. Null when it can't be one (another scheme, no host, a query).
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

  /// Whether [address] is a VyseTV account server: PocketBase's health check answers, and so
  /// does the username check that VyseTV's hooks add. Null when it is one.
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

  /// [problem] in words, for the screens that ask for an address.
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
