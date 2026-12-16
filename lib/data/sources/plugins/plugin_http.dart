import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../net.dart';
import '../source_utils.dart';

const _maxBody = 8 * 1024 * 1024;

@visibleForTesting
bool isPrivateAddress(InternetAddress a) {
  if (a.isLoopback || a.isLinkLocal || a.isMulticast) return true;
  final b = a.rawAddress;
  if (a.type == InternetAddressType.IPv4) {
    return b[0] == 10 || b[0] == 0 || (b[0] == 172 && b[1] >= 16 && b[1] <= 31) || (b[0] == 192 && b[1] == 168) || (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
  }
  if (b.length == 16) {
    if ((b[0] & 0xfe) == 0xfc) return true; // fc00::/7
    // ::ffff:a.b.c.d
    if (b.sublist(0, 10).every((x) => x == 0) && b[10] == 0xff && b[11] == 0xff) {
      return isPrivateAddress(InternetAddress.fromRawAddress(Uint8List.fromList(b.sublist(12))));
    }
  }
  return false;
}

Future<void> _checkHost(Uri u) async {
  if (u.scheme != 'http' && u.scheme != 'https') throw StateError('only http and https links');
  if (isPlainlyLocalUrl(u)) throw StateError("this device's network is off limits");
  final host = u.host.toLowerCase();
  final literal = InternetAddress.tryParse(host);
  // (with Encrypted DNS on, the addresses the request will be sent to: the chosen server's)
  final addrs = literal != null ? [literal] : await EncryptedDns.lookup(host);
  if (addrs.isEmpty || addrs.any(isPrivateAddress)) throw StateError("this device's network is off limits");
}

bool isPlainlyLocalUrl(Uri u) {
  final host = u.host.toLowerCase();
  if (host.isEmpty || host == 'localhost' || host.endsWith('.local') || host.endsWith('.localhost') || host.endsWith('.internal')) return true;
  final literal = InternetAddress.tryParse(host);
  return literal != null && isPrivateAddress(literal);
}

@visibleForTesting
void addPluginHeaderDefaults(Map<String, String> headers, Map<String, String> defaults) {
  final have = {for (final k in headers.keys) k.toLowerCase()};
  for (final e in defaults.entries) {
    if (!have.contains(e.key.toLowerCase())) headers[e.key] = e.value;
  }
}

Future<Map<String, Object?>> pluginHttpRequest(String url, Map<String, dynamic> opts) async {
  var u = Uri.parse(url);
  final method = '${opts['method'] ?? 'GET'}'.toUpperCase();
  final headers = <String, String>{
    if (opts['headers'] is Map)
      for (final e in (opts['headers'] as Map).entries) '${e.key}': '${e.value}',
  };
  addPluginHeaderDefaults(headers, {'User-Agent': sdkUA});
  String? reqReferer;
  for (final e in headers.entries) {
    if (e.key.toLowerCase() == 'referer' && e.value.isNotEmpty) {
      reqReferer = e.value;
      learnHotlinkReferer(u.host, reqReferer);
      break;
    }
  }
  String? body;
  if (opts['formEntries'] is List) {
    final pairs = <String>[];
    for (final entry in opts['formEntries'] as List) {
      if (entry is Map && entry['key'] != null) {
        pairs.add('${Uri.encodeQueryComponent('${entry['key']}')}=${Uri.encodeQueryComponent('${entry['value'] ?? ''}')}');
      }
    }
    body = pairs.join('&');
    if (!headers.keys.any((k) => k.toLowerCase() == 'content-type')) {
      headers['Content-Type'] = 'application/x-www-form-urlencoded;charset=UTF-8';
    }
  } else if (opts['body'] != null) {
    body = opts['body'] is String ? opts['body'] as String : jsonEncode(opts['body']);
  }
  final textEncoding = '${opts['textEncoding'] ?? ''}'.trim().toLowerCase();
  final binary = opts['binary'] == true;
  final timeout = Duration(milliseconds: ((opts['timeout'] as num?)?.toInt() ?? 15000).clamp(1000, 30000));
  http.Response? res;
  // redirects are followed here, so each hop is checked
  for (var hop = 0; hop < 6; hop++) {
    await _checkHost(u);
    final rq = http.Request(hop == 0 ? method : 'GET', u)
      ..followRedirects = false
      ..headers.addAll(headers);
    if (hop == 0 && body != null) rq.body = body;
    final streamed = await netClient.send(rq).timeout(timeout);
    // (bytes as bytes: a list of ints would take eight times the answer's size)
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in streamed.stream.timeout(timeout)) {
      bytes.add(chunk);
      if (bytes.length > _maxBody) throw StateError('answer too large');
    }
    res = http.Response.bytes(bytes.takeBytes(), streamed.statusCode, headers: streamed.headers, request: rq);
    final loc = res.headers['location'];
    if (res.statusCode >= 300 && res.statusCode < 400 && loc != null) {
      u = u.resolve(loc);
      continue;
    }
    break;
  }
  final r = res!;
  final text = switch (textEncoding) {
    'latin1' || 'iso-8859-1' => latin1.decode(r.bodyBytes, allowInvalid: true),
    'ascii' => ascii.decode(r.bodyBytes, allowInvalid: true),
    _ => utf8.decode(r.bodyBytes, allowMalformed: true),
  };
  return {
    'status': r.statusCode,
    'url': '$u',
    'headers': {for (final e in r.headers.entries) e.key.toLowerCase(): e.value},
    'text': text,
    if (binary) 'base64': base64Encode(r.bodyBytes),
  };
}
