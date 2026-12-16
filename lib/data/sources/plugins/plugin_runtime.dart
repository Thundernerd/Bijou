// A script can do only what the bridge gives it: http() (never this device's own network),
// crypto.subtle and plain computation.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_js/flutter_js.dart';

import '../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../core/platform/webos.dart';
import '../../../core/platform/tizen_tv.dart';
import '../../net.dart';
import '../../subtitles/subtitles.dart' show SubtitleTrack, streamSubtitle;
import '../source_utils.dart';
import 'plugin_http.dart';
import 'plugin_repo_format.dart';
import 'web_crypto.dart';

const _runTimeout = Duration(seconds: 40);

const _memoryLimit = 96 * 1024 * 1024;

const _tvMemoryLimit = 48 * 1024 * 1024;

const _tvEngines = 2;

bool get _onTv => PlatformDetector.isTV() || LinuxTv.isTv;

int get _memoryHere => _onTv ? _tvMemoryLimit : _memoryLimit;

int get pluginRunsAtOnce => _onTv ? _tvEngines : math.max(3, math.min(8, Platform.numberOfProcessors));

/// On a TV, at most [_tvEngines] QuickJS engines at once: each re-parses ~330 KB of runtime, and
/// one Home section asked for eleven.
abstract final class _Engines {
  static var _running = 0;
  static final _waiting = Queue<Completer<void>>();

  /// The turn passes on when the engine finishes, not when its answer is given up on: it is still
  /// running then.
  static Future<T> run<T>(Future<T> Function() start, Duration limit) async {
    final tv = _onTv;
    if (tv) await _take();
    final Future<T> engine;
    try {
      engine = start();
    } catch (_) {
      if (tv) _give();
      rethrow;
    }
    if (tv) unawaited(engine.then<void>((_) {}, onError: (Object _) {}).whenComplete(_give));
    return engine.timeout(limit);
  }

  static Future<void> _take() async {
    if (_running < _tvEngines) {
      _running++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  static void _give() {
    if (_waiting.isNotEmpty) {
      _waiting.removeFirst().complete();
    } else {
      _running--;
    }
  }
}

/// Kept in-app because a TV's Android log can't be read: Settings > Addons shows it.
abstract final class PluginLog {
  static final lines = ValueNotifier<List<String>>(const []);
  static const _max = 300;

  static void add(String source, List<String> entries) {
    if (entries.isEmpty) return;
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    final tag = source.isEmpty ? '' : '[$source] ';
    final next = [...lines.value, for (final e in entries) '$stamp $tag$e'];
    lines.value = next.length > _max ? next.sublist(next.length - _max) : next;
    if (kDebugMode) {
      for (final e in entries) {
        debugPrint('[plugin${source.isEmpty ? '' : ' $source'}] $e');
      }
    }
  }

  static void clear() => lines.value = const [];
}

const _prelude = r'''
var __cb = {}, __n = 0;
function http(url, opts) {
  return new Promise(function (resolve) {
    var id = ++__n;
    __cb[id] = resolve;
    sendMessage('http', JSON.stringify({ id: id, url: String(url), opts: opts || {} }));
  });
}
function __reply(id, r) { var f = __cb[id]; delete __cb[id]; if (f) f(r); }
// WebCrypto, as a browser has it: crypto.subtle's usual parts (AES-GCM, AES-CBC, AES-CTR, SHA
// digests, HMAC, PBKDF2), done by the app and answered like http() (web_crypto.dart); and
// crypto.getRandomValues. Some scrapers decrypt their links with it.
(function () {
  var c = globalThis.crypto || (globalThis.crypto = {});
  function bytes(d) {
    if (d == null) return new Uint8Array(0);
    if (d instanceof ArrayBuffer) return new Uint8Array(d);
    if (ArrayBuffer.isView(d)) return new Uint8Array(d.buffer, d.byteOffset, d.byteLength);
    if (Array.isArray(d)) return new Uint8Array(d);
    throw new TypeError('crypto.subtle: expected an ArrayBuffer or a typed array');
  }
  function b64(d) { var u = bytes(d), s = ''; for (var i = 0; i < u.length; i += 8192) s += String.fromCharCode.apply(null, u.subarray(i, i + 8192)); return btoa(s); }
  function unb64(s) { var b = atob(s), u = new Uint8Array(b.length); for (var i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u.buffer; }
  function b64url(s) { s = String(s).replace(/-/g, '+').replace(/_/g, '/'); while (s.length % 4) s += '='; return s; }
  function name(a) { return String(typeof a === 'string' ? a : (a && a.name) || '').toUpperCase(); }
  function hashOf(a) { var h = a && a.hash; return h ? name(h) : 'SHA-256'; }
  function key(raw, alg, extractable, usages) { return { type: 'secret', extractable: !!extractable, usages: usages || [], algorithm: typeof alg === 'string' ? { name: alg } : alg, __raw: raw }; }
  function ask(m) {
    return new Promise(function (resolve, reject) {
      var id = ++__n;
      __cb[id] = function (r) { if (!r || r.error) reject(new Error((r && r.error) || 'crypto.subtle failed')); else resolve(unb64(r.data)); };
      m.id = id;
      sendMessage('subtle', JSON.stringify(m));
    });
  }
  function cipher(op, alg, k, data) {
    var n = name(alg), m = { op: op, alg: n, key: k.__raw, data: b64(data) };
    if (n === 'AES-GCM') { m.iv = b64(alg.iv); m.tagLength = alg.tagLength || 128; if (alg.additionalData) m.aad = b64(alg.additionalData); }
    else if (n === 'AES-CBC') m.iv = b64(alg.iv);
    else if (n === 'AES-CTR') m.iv = b64(alg.counter);
    return ask(m);
  }
  if (typeof c.getRandomValues !== 'function') {
    c.getRandomValues = function (a) {
      var u = new Uint8Array(a.buffer, a.byteOffset, a.byteLength);
      for (var i = 0; i < u.length; i++) u[i] = Math.floor(Math.random() * 256);
      return a;
    };
  }
  if (c.subtle) return;
  var s = c.subtle = {
    importKey: function (format, data, alg, extractable, usages) {
      try {
        if (format === 'raw') return Promise.resolve(key(b64(data), alg, extractable, usages));
        if (format === 'jwk' && data && data.k) return Promise.resolve(key(b64url(data.k), alg, extractable, usages));
      } catch (e) { return Promise.reject(e); }
      return Promise.reject(new Error('crypto.subtle: only raw and jwk keys'));
    },
    exportKey: function (format, k) {
      if (format === 'raw') return Promise.resolve(unb64(k.__raw));
      if (format === 'jwk') return Promise.resolve({ kty: 'oct', k: k.__raw.replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, ''), ext: true });
      return Promise.reject(new Error('crypto.subtle: only raw and jwk keys'));
    },
    encrypt: function (alg, k, data) { return cipher('encrypt', alg, k, data); },
    decrypt: function (alg, k, data) { return cipher('decrypt', alg, k, data); },
    digest: function (alg, data) { return ask({ op: 'digest', hash: name(alg), data: b64(data) }); },
    sign: function (alg, k, data) { return ask({ op: 'sign', hash: hashOf(k.algorithm), key: k.__raw, data: b64(data) }); },
    verify: function (alg, k, sig, data) {
      return s.sign(alg, k, data).then(function (mac) {
        var a = new Uint8Array(mac), b = bytes(sig), d = a.length ^ b.length;
        for (var i = 0; i < a.length && i < b.length; i++) d |= a[i] ^ b[i];
        return d === 0;
      });
    },
    deriveBits: function (alg, k, length) {
      if (name(alg) !== 'PBKDF2') return Promise.reject(new Error('crypto.subtle: deriveBits does PBKDF2 only'));
      return ask({ op: 'pbkdf2', hash: hashOf(alg), salt: b64(alg.salt), iterations: alg.iterations, key: k.__raw, length: length || 256 });
    },
    deriveKey: function (alg, k, derived, extractable, usages) {
      return s.deriveBits(alg, k, (derived && derived.length) || 256).then(function (bits) { return key(b64(bits), derived, extractable, usages); });
    }
  };
})();
// timers: the engine's setTimeout gives no id back and has no clearTimeout; these do, over it
(function () {
  var later = typeof setTimeout === 'function' ? setTimeout : null, on = {}, n = 0;
  if (!later) return;
  globalThis.setTimeout = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2), id = ++n;
    on[id] = true;
    later(function () { if (on[id]) { delete on[id]; if (typeof fn === 'function') fn.apply(null, args); } }, ms || 0);
    return id;
  };
  globalThis.clearTimeout = function (id) { delete on[id]; };
  globalThis.setInterval = function (fn, ms) {
    var args = Array.prototype.slice.call(arguments, 2), id = ++n;
    on[id] = true;
    (function tick() { later(function () { if (!on[id]) return; if (typeof fn === 'function') fn.apply(null, args); if (on[id]) tick(); }, ms || 0); })();
    return id;
  };
  globalThis.clearInterval = globalThis.clearTimeout;
})();
var __b64 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
function btoa(s) {
  s = String(s); var o = '';
  for (var i = 0; i < s.length; i += 3) {
    var a = s.charCodeAt(i), b = s.charCodeAt(i + 1), c = s.charCodeAt(i + 2);
    o += __b64[a >> 2] + __b64[((a & 3) << 4) | (b >> 4 || 0)] +
      (isNaN(b) ? '=' : __b64[((b & 15) << 2) | (c >> 6 || 0)]) + (isNaN(c) ? '=' : __b64[c & 63]);
  }
  return o;
}
function atob(s) {
  s = String(s).replace(/[^A-Za-z0-9+\/]/g, ''); var o = '';
  for (var i = 0; i < s.length; i += 4) {
    var a = __b64.indexOf(s[i]), b = __b64.indexOf(s[i + 1]), c = __b64.indexOf(s[i + 2]), d = __b64.indexOf(s[i + 3]);
    o += String.fromCharCode((a << 2) | (b >> 4));
    if (c >= 0) o += String.fromCharCode(((b & 15) << 4) | (c >> 2));
    if (d >= 0) o += String.fromCharCode(((c & 3) << 6) | d);
  }
  return o;
}
function __run(q) {
  try {
    Promise.resolve(getStreams(q)).then(
      function (r) { sendMessage('done', JSON.stringify({ ok: true, streams: r || [] })); },
      function (e) { sendMessage('done', JSON.stringify({ ok: false, error: String((e && e.message) || e) })); });
  } catch (e) { sendMessage('done', JSON.stringify({ ok: false, error: String((e && e.message) || e) })); }
}
// another of the plugin's functions (a catalog page, a title's details), by its global name
function __call(name, q) {
  try {
    var f = globalThis[name];
    if (typeof f !== 'function') { sendMessage('done', JSON.stringify({ ok: false, error: 'no ' + name + ' function' })); return; }
    Promise.resolve(f(q)).then(
      function (r) { sendMessage('done', JSON.stringify({ ok: true, value: r === undefined ? null : r })); },
      function (e) { sendMessage('done', JSON.stringify({ ok: false, error: String((e && e.message) || e) })); });
  } catch (e) { sendMessage('done', JSON.stringify({ ok: false, error: String((e && e.message) || e) })); }
}
// console.log / info / warn / error: kept in the plugin log (a TV has no readable logcat)
console.log = console.info = console.warn = console.error = function () {
  var a = [];
  for (var i = 0; i < arguments.length; i++) a.push(String(arguments[i]));
  sendMessage('plog', JSON.stringify(a.join(' ')));
};
''';

@visibleForTesting
Future<Map<String, Object?>> Function(String code, Map<String, Object?> query)? debugPluginEngine;

@visibleForTesting
Future<Map<String, Object?>> Function(String code, String entry, Map<String, Object?> args)? debugPluginCall;

JavascriptRuntime _newRuntime(int memoryLimit) {
  if (Platform.isAndroid || Platform.isLinux || Platform.isWindows) {
    return QuickJsRuntime2(timeout: 20000, memoryLimit: _canLimitMemory ? memoryLimit : null);
  }
  return getJavascriptRuntime(xhr: false);
}

/// flutter_js's Windows QuickJS (0.8.7) has no memory-limit function: asking for it would fail
/// every plugin.
final bool _canLimitMemory = () {
  try {
    final lib = Platform.isWindows
        ? DynamicLibrary.open('quickjs_c_bridge.dll')
        : Platform.isLinux
        ? DynamicLibrary.open(Platform.environment['LIBQUICKJSC_PATH'] ?? Platform.environment['LIBQUICKJSC_TEST_PATH'] ?? _quickJsLibrary)
        : Platform.isAndroid
        ? DynamicLibrary.open('libfastdev_quickjs_runtime.so')
        : null;
    return lib?.providesSymbol('jsSetMemoryLimit') ?? false;
  } catch (_) {
    return false;
  }
}();

@visibleForTesting
bool get pluginMemoryLimited => _canLimitMemory;

bool _deepBound = false;

/// On LG/Samsung TVs the TV build is loaded by its whole path from the app's lib/: nothing promises
/// the TV searches there by name.
String get _quickJsLibrary => WebOS.isTv
    ? '${File(Platform.resolvedExecutable).parent.path}/lib/libquickjs_c_bridge_plugin.so'
    : (TizenTv.isTv ? (TizenTv.library('libquickjs_c_bridge_plugin.so') ?? 'libquickjs_c_bridge_plugin.so') : 'libquickjs_c_bridge_plugin.so');

/// mpv's bundled libmujs also exports `js_malloc`; without RTLD_DEEPBIND QuickJS's calls land in
/// mujs and crash.
/// Loaded under the name flutter_js asks for, so it gets this already-loaded copy (also how an LG
/// TV finds it).
void _loadQuickJsDeepBound() {
  if (_deepBound || !Platform.isLinux) return;
  _deepBound = true;
  try {
    final dlopen = DynamicLibrary.process().lookupFunction<Pointer<Void> Function(Pointer<Utf8>, Int32), Pointer<Void> Function(Pointer<Utf8>, int)>('dlopen');
    final name = _quickJsLibrary.toNativeUtf8();
    dlopen(name, 0x2 | 0x8); // RTLD_NOW | RTLD_DEEPBIND
    malloc.free(name);
  } catch (_) {}
}

String? _vegaRuntimeJs, _scraperRuntimeJs;

Future<String> _vegaRuntime() async => _vegaRuntimeJs ??= await rootBundle.loadString('assets/plugins/vega_runtime.js');

Future<String> _scraperRuntime() async => _scraperRuntimeJs ??= await rootBundle.loadString('assets/plugins/scraper_runtime.js');

String? _helpersJs;

Future<String> _helpers() async {
  if (_helpersJs != null) return _helpersJs!;
  try {
    return _helpersJs = await rootBundle.loadString('assets/plugins/helpers.js');
  } catch (_) {
    return '';
  }
}

Future<List<FoundStream>> runPlugin(String code, Map<String, Object?> query, {String name = ''}) async {
  final Map<String, Object?> res;
  final engine = debugPluginEngine;
  if (engine != null) {
    res = await engine(code, query);
  } else {
    // its own isolate: a script stuck in a loop would hold up whatever thread runs it
    _loadQuickJsDeepBound();
    final helpers = await _helpers();
    final script = await _withRuntime(code);
    // (decided here: the engine's isolate doesn't know it is on a TV)
    final memory = _memoryHere;
    // (and Encrypted DNS, which the engine's isolate can't read from the settings)
    final dns = EncryptedDns.carry();
    try {
      res = await _Engines.run(() => Isolate.run(() {
        EncryptedDns.adopt(dns);
        return _execute(script, query, helpers, memoryLimit: memory);
      }), _runTimeout + const Duration(seconds: 5));
    } on TimeoutException {
      PluginLog.add(name, ['stopped: no answer in ${(_runTimeout + const Duration(seconds: 5)).inSeconds} s']);
      rethrow;
    }
  }
  final error = res['error'] as String?;
  final streams = parseStreams(res['streams']);
  PluginLog.add(name, [
    ...((res['log'] as List?) ?? const []).map((l) => '$l'),
    if (error != null) 'ERROR: $error' else 'done: ${streams.length} stream${streams.length == 1 ? '' : 's'}',
  ]);
  if (error != null) throw StateError(error);
  return streams;
}

Future<String> _withRuntime(String code) async {
  if (code.startsWith(vegaMarker)) return '${await _vegaRuntime()}\n$code';
  if (code.startsWith(scraperMarker)) return '${await _vegaRuntime()}\n${await _scraperRuntime()}\n$code';
  return code;
}

Future<Object?> callPlugin(
  String code,
  String entry,
  Map<String, Object?> args, {
  String name = '',
  bool bare = false,
}) async {
  final Map<String, Object?> res;
  final hook = debugPluginCall;
  if (hook != null) {
    res = await hook(code, entry, args);
  } else {
    _loadQuickJsDeepBound();
    final helpers = bare ? '' : await _helpers();
    final script = bare ? code : await _withRuntime(code);
    final memory = _memoryHere;
    final dns = EncryptedDns.carry();
    try {
      res = await _Engines.run(() => Isolate.run(() {
        EncryptedDns.adopt(dns);
        return _execute(script, args, helpers, entry: entry, memoryLimit: memory);
      }), _runTimeout + const Duration(seconds: 5));
    } on TimeoutException {
      PluginLog.add(name, ['$entry stopped: no answer in ${(_runTimeout + const Duration(seconds: 5)).inSeconds} s']);
      rethrow;
    }
  }
  final error = res['error'] as String?;
  PluginLog.add(name, [
    ...((res['log'] as List?) ?? const []).map((l) => '$l'),
    if (error != null) '$entry ERROR: $error',
  ]);
  if (error != null) throw StateError(error);
  return res['value'];
}

@visibleForTesting
Future<Map<String, Object?>> executeScriptForTest(
  String code,
  Map<String, Object?> query,
  String helpers, {
  String? entry,
}) {
  _loadQuickJsDeepBound();
  return _execute(code, query, helpers, entry: entry);
}

Future<Map<String, Object?>> _execute(
  String code,
  Map<String, Object?> query,
  String helpers, {
  String? entry,
  int memoryLimit = _memoryLimit,
}) async {
  final logs = <String>[];
  final rt = _newRuntime(memoryLimit);
  final done = Completer<Map<String, dynamic>>();
  var closed = false;
  // the engine runs a promise's next step only when asked: after every call into it, and often
  final pump = Timer.periodic(const Duration(milliseconds: 15), (_) {
    if (!closed) rt.executePendingJob();
  });
  try {
    rt.onMessage('plog', (a) {
      if (a is String && logs.length < 300) logs.add(a.length > 400 ? '${a.substring(0, 400)}…' : a);
      return null;
    });
    rt.onMessage('done', (a) {
      if (!done.isCompleted) done.complete(a is Map ? Map<String, dynamic>.from(a) : {'ok': false, 'error': 'bad answer'});
      return null;
    });
    rt.onMessage('http', (a) {
      if (a is! Map) return null;
      final id = a['id'];
      if (id is! int) return null;
      // (answered later, never inside the call from the script: the engine can't be re-entered)
      unawaited(() async {
        Map<String, Object?> res;
        try {
          res = await pluginHttpRequest('${a['url']}', a['opts'] is Map ? Map<String, dynamic>.from(a['opts'] as Map) : const {});
        } catch (e) {
          res = {'status': 0, 'error': '$e', 'text': '', 'headers': <String, String>{}, 'url': '${a['url']}'};
        }
        if (closed) return;
        rt.evaluate('__reply($id, ${jsonEncode(res)})');
        rt.executePendingJob();
      }());
      return null;
    });
    rt.onMessage('subtle', (a) {
      final id = a is Map ? a['id'] : null;
      if (id is! int) return null;
      Map<String, Object?> res;
      try {
        res = {'data': base64Encode(webCrypto(Map<String, dynamic>.from(a as Map)))};
      } catch (e) {
        res = {'error': '$e'.split('\n').first};
      }
      unawaited(
        Future(() {
          if (closed) return;
          rt.evaluate('__reply($id, ${jsonEncode(res)})');
          rt.executePendingJob();
        }),
      );
      return null;
    });
    final pre = rt.evaluate(_prelude);
    if (pre.isError) throw StateError('engine: ${pre.stringResult}');
    if (helpers.isNotEmpty) {
      final h = rt.evaluate(helpers, sourceUrl: 'helpers.js');
      if (h.isError) throw StateError('helpers: ${h.stringResult}');
    }
    final loaded = rt.evaluate(code, sourceUrl: 'plugin.js');
    if (loaded.isError) throw StateError('script: ${loaded.stringResult}');
    final started = rt.evaluate(
      entry != null
          ? '__call(${jsonEncode(entry)}, ${jsonEncode(query)})'
          : 'typeof getStreams === "function" ? __run(${jsonEncode(query)}) : sendMessage("done", JSON.stringify({ok:false,error:"no getStreams function"}))',
    );
    if (started.isError) throw StateError('script: ${started.stringResult}');
    rt.executePendingJob();
    final r = await done.future.timeout(_runTimeout);
    if (r['ok'] != true) throw StateError('${r['error']}');
    if (entry != null) {
      return {'value': r['value'], 'log': logs};
    }
    return {'streams': r['streams'] is List ? r['streams'] as List : const [], 'log': logs};
  } catch (e) {
    return {if (entry == null) 'streams': const [], 'log': logs, 'error': e.toString().split('\n').first};
  } finally {
    closed = true;
    pump.cancel();
    try {
      rt.dispose();
    } catch (_) {}
  }
}

@visibleForTesting
List<FoundStream> parseStreams(Object? v) {
  if (v is! List) return const [];
  final out = <FoundStream>[];
  for (final s in v) {
    if (s is! Map) continue;
    final url = s['url'];
    if (url is! String || !(url.startsWith('http://') || url.startsWith('https://'))) continue;
    final h = s['headers'];
    final headers = h is Map ? {for (final e in h.entries) '${e.key}': '${e.value}'} : const <String, String>{};
    final server = s['server'] == null ? 'Server' : '${s['server']}';
    final subs = <SubtitleTrack>[];
    if (s['subtitles'] is List) {
      for (final (i, subItem) in (s['subtitles'] as List).indexed) {
        if (subItem is! Map) continue;
        final subUrl = subItem['url'];
        if (subUrl is! String || !(subUrl.startsWith('http://') || subUrl.startsWith('https://'))) continue;
        final subHeaders = subItem['headers'] is Map
            ? {...headers, for (final e in (subItem['headers'] as Map).entries) '${e.key}': '${e.value}'}
            : headers;
        final rawFmt = '${subItem['format'] ?? ''}'.trim().toLowerCase();
        final extMatch = RegExp(r'\.(vtt|ass|ssa|srt)(?:$|\?)', caseSensitive: false).firstMatch(subUrl)?.group(1)?.toLowerCase();
        final fmt = rawFmt.isNotEmpty ? (rawFmt == 'ssa' ? 'ass' : rawFmt) : (extMatch == 'ssa' ? 'ass' : (extMatch ?? 'srt'));
        final rawLang = '${subItem['lang'] ?? subItem['language'] ?? 'en'}'.trim();
        final subLabel = '${subItem['label'] ?? subItem['name'] ?? ''}'.trim();
        subs.add(
          streamSubtitle(
            i,
            server,
            rawLang.isEmpty ? 'en' : rawLang,
            subUrl,
            format: fmt,
            release: subLabel,
            headers: subHeaders,
          ),
        );
      }
    }
    final quals = <({String label, String url})>[];
    if (s['qualities'] is List) {
      for (final q in s['qualities'] as List) {
        if (q is! Map) continue;
        final qUrl = q['url'];
        if (qUrl is! String || !(qUrl.startsWith('http://') || qUrl.startsWith('https://'))) continue;
        final label = '${q['label'] ?? q['quality'] ?? ''}'.trim();
        if (label.isEmpty) continue;
        quals.add((label: label, url: qUrl));
      }
    }
    out.add(
      FoundStream(
        url: url,
        type: s['type'] is String ? s['type'] as String : null,
        quality: s['quality'] == null ? 'Auto' : '${s['quality']}',
        server: server,
        label: s['label'] is String ? s['label'] as String : null,
        audio: audioOf(s['audio']),
        headers: headers,
        qualities: quals.length > 1 ? quals : const [],
        subtitles: subs,
        thumbsVtt: s['thumbsVtt'] is String ? s['thumbsVtt'] as String : null,
      ),
    );
  }
  return out;
}
