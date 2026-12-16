import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../source_utils.dart';
import 'plugin_http.dart';
import 'plugin_repo_format.dart';
import 'plugin_runtime.dart';

export 'plugin_http.dart' show addPluginHeaderDefaults, isPrivateAddress;
export 'plugin_repo_format.dart';
export 'plugin_runtime.dart' hide pluginRunsAtOnce;

const _maxScript = 512 * 1024;

const _downloadsAtOnce = 8;

class _Run {
  final at = DateTime.now();
  final hits = ValueNotifier<List<PluginHit>>(const []);
  late final Future<List<PluginHit>> done;
}

@immutable
class PluginHit {
  const PluginHit(this.plugin, this.stream, [this.index = 0]);
  final PluginEntry plugin;
  final FoundStream stream;

  final int index;
}

abstract final class PluginRepos {
  @visibleForTesting
  static Directory? debugDir;

  @visibleForTesting
  static void debugReset() {
    _info.clear();
    _scripts.clear();
    _found.clear();
    _failures.clear();
    _listed.clear();
    PluginLog.clear();
  }

  static final _info = <String, PluginRepoInfo?>{};
  static final _scripts = <String, String>{};
  static final _busy = <String, Future<PluginRepoInfo>>{};

  static final _listed = <String, Future<PluginRepoInfo>>{};

  static Future<Directory> _dir(String url) async {
    final root = debugDir ?? Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}plugins');
    return Directory('${root.path}${Platform.pathSeparator}${repoKey(url)}');
  }

  /// Stable across runs, unlike `hashCode`.
  static String repoKey(String url) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(url)) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(36);
  }

  static Future<PluginRepoInfo?> local(String url) async {
    if (_info.containsKey(url)) return _info[url];
    PluginRepoInfo? info;
    try {
      final f = File('${(await _dir(url)).path}${Platform.pathSeparator}index.json');
      if (f.existsSync()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map && j['plugins'] is List) {
          info = PluginRepoInfo(url: url, name: '${j['name'] ?? ''}', plugins: [for (final p in j['plugins'] as List) ?PluginEntry.fromJson(p)]);
        }
      }
    } catch (_) {}
    return _info[url] = info;
  }

  @visibleForTesting
  static ({List<String> keep, List<String> fetch, List<String> drop}) planUpdate(List<PluginEntry> installed, List<PluginEntry> listed) {
    final have = {for (final p in installed) p.id: p};
    final keep = <String>[], fetch = <String>[];
    for (final e in listed) {
      final h = have[e.id];
      if (h != null && e.version.isNotEmpty && h.version == e.version && h.url == e.url && h.format == e.format) {
        keep.add(e.id);
      } else {
        fetch.add(e.id);
      }
    }
    final listedIds = {for (final e in listed) e.id};
    return (keep: keep, fetch: fetch, drop: [for (final p in installed) if (!listedIds.contains(p.id)) p.id]);
  }

  static final installing = ValueNotifier<({String url, int done, int total})?>(null);

  static Future<PluginRepoInfo> install(String url, {String? text}) => _busy[url] ??= () async {
    try {
      return await _install(url, text);
    } finally {
      unawaited(_busy.remove(url));
    }
  }();

  static Future<PluginRepoInfo> _install(String url, String? text) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
      throw const FormatException('Paste a link starting with https://');
    }
    if (text == null) {
      try {
        text = await _readSourceText(url);
      } catch (e) {
        if (e is HttpError && (e.status == 404 || e.status == 410)) throw RepoGone(url);
        throw FormatException('Could not open that link ($e).');
      }
    }
    final parsed = parseRepoFile(text, url);
    if (parsed.plugins.isEmpty) throw const FormatException('That repository lists no plugins.');
    final old = await local(url);
    final plan = planUpdate(old?.plugins ?? const [], parsed.plugins);
    final dir = await _dir(url);
    dir.createSync(recursive: true);
    File file(PluginEntry e) => File('${dir.path}${Platform.pathSeparator}${e.id}.js');
    final entries = parsed.plugins;
    final had = {for (final p in old?.plugins ?? const <PluginEntry>[]) p.id: p};
    final got = <PluginEntry?>[
      for (final e in entries)
        if (plan.keep.contains(e.id) && file(e).existsSync())
          e.vega && had[e.id] != null ? e.withCatalogs(had[e.id]!.catalogs, details: had[e.id]!.details) : e
        else
          null,
    ];
    final todo = [for (var i = 0; i < entries.length; i++) if (got[i] == null) i];
    var next = 0, done = 0;
    installing.value = (url: url, done: 0, total: todo.length);
    Future<void> worker() async {
      while (next < todo.length) {
        final i = todo[next++];
        final e = entries[i];
        try {
          final code = await _download(e);
          if (code.length <= _maxScript) {
            await file(e).writeAsString(code);
            _scripts.remove('$url#${e.id}');
            got[i] = e.vega ? await _describeVega(e, code) : e;
          }
        } catch (_) {
          if (file(e).existsSync()) got[i] = old?.plugins.where((p) => p.id == e.id).firstOrNull ?? e;
        }
        installing.value = (url: url, done: ++done, total: todo.length);
      }
    }

    try {
      await Future.wait([for (var w = 0; w < _downloadsAtOnce; w++) worker()]);
    } finally {
      installing.value = null;
    }
    final kept = [for (final e in got) ?e];
    if (kept.isEmpty) throw const FormatException("None of the repository's scripts could be downloaded.");
    for (final id in plan.drop) {
      try {
        File('${dir.path}${Platform.pathSeparator}$id.js').deleteSync();
      } catch (_) {}
      _scripts.remove('$url#$id');
    }
    final info = PluginRepoInfo(url: url, name: parsed.name.isEmpty ? uri.host : parsed.name, plugins: kept);
    await File('${dir.path}${Platform.pathSeparator}index.json').writeAsString(jsonEncode({
      'url': url,
      'name': info.name,
      'plugins': [for (final p in kept) p.toJson()],
    }));
    _info[url] = info;
    // ignore: unawaited_futures (drops a cached future; nothing to wait for)
    _listed.remove(url);
    _found.removeWhere((k, _) => k.startsWith('$url|'));
    return info;
  }

  static Future<void> remove(String url) async {
    _info.remove(url);
    _scripts.removeWhere((k, _) => k.startsWith('$url#'));
    _found.removeWhere((k, _) => k.startsWith('$url|'));
    try {
      final d = await _dir(url);
      if (d.existsSync()) d.deleteSync(recursive: true);
    } catch (_) {}
  }

  static Future<String?> _script(String url, PluginEntry p, {bool fetch = false}) async {
    final key = '$url#${p.id}';
    if (_scripts[key] case final s?) return s;
    try {
      final d = await _dir(url);
      final f = File('${d.path}${Platform.pathSeparator}${p.id}.js');
      if (f.existsSync()) return _scripts[key] = await f.readAsString();
      if (!fetch || isPlainlyLocalUrl(Uri.parse(p.url))) return null;
      final code = await _download(p);
      if (code.length > _maxScript) return null;
      return _scripts[key] = code;
    } catch (_) {
      return null;
    }
  }

  static Future<Object?> ask(String url, String id, String entry, Map<String, Object?> args) async {
    var info = await local(url) ?? await install(url);
    var p = info.plugins.where((x) => x.id == id).firstOrNull;
    if (p == null) {
      info = await install(url);
      p = info.plugins.where((x) => x.id == id).firstOrNull;
    }
    if (p == null) throw StateError('the repository no longer has that plugin');
    final plugin = p;
    final code = await _script(url, plugin, fetch: true);
    if (code == null) throw StateError("the plugin's script isn't on this device");
    return callPlugin(code, entry, args, name: plugin.name);
  }

  static Future<PluginEntry> _describeVega(PluginEntry e, String code) async {
    try {
      final r = await callPlugin('$_describeStub\n$code', '__vyseDescribe', const {}, name: e.name, bare: true);
      if (r is! Map) return e;
      List<({String title, String filter})> list(Object? v) => [
        for (final x in v is List ? v : const [])
          if (x is Map && x['title'] is String && (x['title'] as String).trim().isNotEmpty) (title: (x['title'] as String).trim(), filter: '${x['filter'] ?? ''}'),
      ];
      final cats = list(r['catalogs']), genres = list(r['genres']);
      String kind(String title) {
        final t = title.toLowerCase();
        if (RegExp(r'\b(movies?|films?)\b').hasMatch(t)) return 'movie';
        if (RegExp(r'\b(series|shows?|tv|seasons?|dramas?|anime|web)\b').hasMatch(t)) return 'series';
        return 'movie';
      }

      return e.withCatalogs([
        for (final (i, c) in cats.take(30).indexed) PluginCatalog(id: 'c$i', name: c.title, type: kind(c.title), filter: c.filter),
        if (genres.isNotEmpty) PluginCatalog(id: 'genre', name: 'Genres', type: 'movie', genres: [for (final g in genres.take(60)) g.title], genreRequired: true),
        if (r['search'] == true) PluginCatalog(id: 'search', name: 'Search', type: 'movie', search: true, searchOnly: true),
      ], details: r['meta'] == true);
    } catch (_) {
      return e;
    }
  }

  static Future<String> _readSourceText(String url) =>
      fetchText(url, timeout: const Duration(seconds: 20));

  static Future<String> _download(PluginEntry e) async => e.vega
      ? await composeVegaPlugin(e.url, e.version, _readSourceText)
      : e.scraper
      ? composeScraperPlugin(e.id, e.version, await _readSourceText(e.url))
      : await _readSourceText(e.url);

  static Future<PluginRepoInfo> _listing(String url) {
    final f = _listed[url] ??= () async {
      final uri = Uri.tryParse(url);
      // (a link from elsewhere: never this device's own network)
      if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || isPlainlyLocalUrl(uri)) throw const FormatException('Not a web link.');
      final parsed = parseRepoFile(await fetchText(url, timeout: const Duration(seconds: 20)), url);
      return PluginRepoInfo(url: url, name: parsed.name.isEmpty ? uri.host : parsed.name, plugins: parsed.plugins);
    }();
    unawaited(f.then<void>((_) {}, onError: (Object _) {
      if (_listed[url] == f) _listed.remove(url);
    }));
    return f;
  }

  static final _found = <String, _Run>{};

  static final _failures = <String, int>{};

  static Future<List<PluginHit>> find(String url, Map<String, Object?> query, {void Function(List<PluginHit> soFar)? onSome}) =>
      _cached('$url|${jsonEncode(query)}', (soFar) => _find(url, query, soFar), onSome);

  static Future<List<PluginHit>> findFor(String url, Map<String, Object?> query, {String? only, String? except}) => _cached(
    '$url|${only ?? ''}|${except ?? ''}|${jsonEncode(query)}',
    (soFar) => _find(url, query, soFar, only: only, except: except, borrow: true, untilFound: except != null),
    null,
  );

  static Future<List<PluginHit>> _cached(String key, Future<List<PluginHit>> Function(ValueNotifier<List<PluginHit>> soFar) start, void Function(List<PluginHit> soFar)? onSome) async {
    final had = _found[key];
    final _Run run;
    if (had != null && DateTime.now().difference(had.at) < const Duration(minutes: 10)) {
      run = had;
    } else {
      run = _found[key] = _Run();
      run.done = start(run.hits);
      unawaited(run.done.then((l) {
        if (l.isEmpty && _found[key] == run) _found.remove(key);
      }, onError: (Object _) {
        if (_found[key] == run) _found.remove(key);
      }));
    }
    if (onSome == null) return run.done;
    void tell() => onSome(run.hits.value);
    if (run.hits.value.isNotEmpty) tell();
    run.hits.addListener(tell);
    try {
      return await run.done;
    } finally {
      run.hits.removeListener(tell);
    }
  }

  static Future<List<PluginHit>> _find(
    String url,
    Map<String, Object?> query,
    ValueNotifier<List<PluginHit>> soFar, {
    String? only,
    String? except,
    bool borrow = false,
    bool untilFound = false,
  }) async {
    var info = await local(url);
    if (borrow && (info == null || (only != null && !info.plugins.any((p) => p.id == only)))) {
      info = await _listing(url);
    }
    info ??= await install(url);
    final tv = query['isTv'] == true;
    final shorts = query['isShorts'] == true || '${query['type'] ?? ''}'.toLowerCase() == 'shorts';
    final plugins = [
      for (final p in info.plugins)
        if ((only != null ||
                (shorts ? p.isShorts : (!p.isShortsOnly && p.types.contains(tv ? 'tv' : 'movie')))) &&
            (only == null || p.id == only) &&
            p.id != except)
          p,
    ];
    int fails(int i) => _failures['$url#${plugins[i].id}'] ?? 0;
    final order = [for (var i = 0; i < plugins.length; i++) i]..sort((a, b) => fails(a) != fails(b) ? fails(a) - fails(b) : a - b);
    final found = List<List<PluginHit>>.filled(plugins.length, const []);
    var next = 0;
    Future<void> worker() async {
      while (next < order.length && !(untilFound && soFar.value.isNotEmpty)) {
        final i = order[next++];
        final p = plugins[i];
        final code = await _script(url, p, fetch: borrow);
        if (code == null) continue;
        try {
          found[i] = [for (final (n, s) in (await runPlugin(code, query, name: p.name)).indexed) PluginHit(p, s, n)];
          _failures.remove('$url#${p.id}');
        } catch (_) {
          _failures['$url#${p.id}'] = fails(i) + 1;
        }
        if (found[i].isNotEmpty) soFar.value = [for (final l in found) ...l];
      }
    }

    await Future.wait([for (var w = 0; w < pluginRunsAtOnce; w++) worker()]);
    return [for (final l in found) ...l];
  }
}

abstract interface class PluginHost {
  Future<PluginRepoInfo?> local(String repo);

  Future<PluginRepoInfo> install(String repo);

  Future<void> remove(String repo);

  Future<List<PluginHit>> find(String repo, Map<String, Object?> query, {void Function(List<PluginHit> soFar)? onSome});

  Future<List<PluginHit>> findFor(String repo, Map<String, Object?> query, {String? only});

  Future<Object?> ask(String repo, String plugin, String entry, Map<String, Object?> args);
}

final class DevicePlugins implements PluginHost {
  const DevicePlugins();

  @override
  Future<PluginRepoInfo?> local(String repo) => PluginRepos.local(repo);

  @override
  Future<PluginRepoInfo> install(String repo) => PluginRepos.install(repo);

  @override
  Future<void> remove(String repo) => PluginRepos.remove(repo);

  @override
  Future<List<PluginHit>> find(String repo, Map<String, Object?> query, {void Function(List<PluginHit> soFar)? onSome}) =>
      PluginRepos.find(repo, query, onSome: onSome);

  @override
  Future<List<PluginHit>> findFor(String repo, Map<String, Object?> query, {String? only}) => PluginRepos.findFor(repo, query, only: only);

  @override
  Future<Object?> ask(String repo, String plugin, String entry, Map<String, Object?> args) => PluginRepos.ask(repo, plugin, entry, args);
}

@visibleForTesting
String get vegaDescribeStub => _describeStub;

const _describeStub = r'''
var __vegaMods = {};
var __vega = { source: function () {}, module: function (n, f) { __vegaMods[n] = f; } };
function __vyseDescribe() {
  var ex = {};
  if (__vegaMods.catalog) {
    var m = { exports: ex };
    try { __vegaMods.catalog(m.exports, m, function () { return {}; }, function () { return Promise.resolve(); }, {}); ex = m.exports || {}; }
    catch (e) { console.log('catalog: ' + ((e && e.message) || e)); }
  }
  function list(v) {
    return Array.isArray(v) ? v.filter(function (x) { return x && typeof x.title === 'string'; })
      .map(function (x) { return { title: x.title, filter: x.filter == null ? '' : String(x.filter) }; }) : [];
  }
  return { catalogs: list(ex.catalog), genres: list(ex.genres), search: !!__vegaMods.posts, meta: !!__vegaMods.meta };
}
''';
