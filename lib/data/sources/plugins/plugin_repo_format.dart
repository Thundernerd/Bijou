import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../source_utils.dart';
import 'plugin_types.dart';

const _maxPlugins = 100;

@immutable
class PluginCatalog {
  const PluginCatalog({
    required this.id,
    required this.name,
    this.type = 'movie',
    this.filter,
    this.genres = const [],
    this.search = false,
    this.searchOnly = false,
    this.genreRequired = false,
  });

  final String id;
  final String name;

  final String type;

  final String? filter;

  final List<String> genres;
  final bool genreRequired;

  final bool search, searchOnly;

  String get kind => type == 'tv' || type == 'series' || type == 'show' ? 'series' : type;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'filter': ?filter,
    if (genres.isNotEmpty) 'genres': genres,
    if (search) 'search': true,
    if (searchOnly) 'searchOnly': true,
    if (genreRequired) 'genreRequired': true,
  };

  static PluginCatalog? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || (j['id'] as String).isEmpty) return null;
    return PluginCatalog(
      id: j['id'] as String,
      name: '${j['name'] ?? j['id']}',
      type: '${j['type'] ?? 'movie'}',
      filter: j['filter'] is String ? j['filter'] as String : null,
      genres: [for (final g in j['genres'] is List ? j['genres'] as List : const []) '$g'],
      search: j['search'] == true,
      searchOnly: j['searchOnly'] == true,
      genreRequired: j['genreRequired'] == true,
    );
  }
}

bool isAdultMetadataText(String text) {
  final low = text.toLowerCase();
  if (low.contains('18+') || low.contains('+18') || low.contains('nsfw')) return true;
  return _adultWordRe.hasMatch(low);
}

final _adultWordRe = RegExp(
  r'\b(adult|adults|hentai|hanime|xxx|porn|pornhub|eporner|xvideos|xnxx|xhamster|spankbang|missav|javhd|javgg|jav|r18|r-18|erotic|erotica|ecchi|doujin|doujinshi|nhentai|e-hentai|hentaihaven|rule34|uncensored|onlyfans|chaturbate)\b',
);

/// Bumping this re-downloads Vega providers and scraper entries kept in an older format.
const _catalogFormat = 2;

@immutable
class PluginEntry {
  const PluginEntry({
    required this.id,
    required this.name,
    required this.url,
    this.version = '',
    this.note = '',
    this.types = const ['movie', 'tv'],
    this.vega = false,
    this.scraper = false,
    this.catalogs = const [],
    this.details = false,
    this.format = 1,
    this.adult = false,
    this.lang = '',
    this.site = '',
    this.iconUrl = '',
  });

  final String id;
  final String name;

  final String url;
  final String version, note;

  final List<String> types;

  final bool vega;

  final bool scraper;

  final List<PluginCatalog> catalogs;
  final bool details;

  final int format;


  final bool adult;
  final String lang, site, iconUrl;

  bool get isAdult => adult || isAdultMetadataText('$id $name $note $site $url ${types.join(' ')}');

  bool get isShorts =>
      types.contains('shorts') || catalogs.any((c) => c.type == 'shorts' || c.type == 'short');

  bool get isShortsOnly =>
      isShorts &&
      ((catalogs.isNotEmpty && catalogs.every((c) => c.type == 'shorts' || c.type == 'short')) ||
          (!types.contains('movie') && !types.contains('tv') && !types.contains('anime')));

  bool get stale => (vega || scraper) && format < _catalogFormat;

  PluginEntry withCatalogs(List<PluginCatalog> catalogs, {required bool details}) => PluginEntry(
    id: id,
    name: name,
    url: url,
    version: version,
    note: note,
    types: types,
    vega: vega,
    scraper: scraper,
    catalogs: catalogs,
    details: details,
    format: format,
    adult: adult,
    lang: lang,
    site: site,
    iconUrl: iconUrl,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'version': version,
    'note': note,
    'types': types,
    if (vega) 'vega': true,
    if (scraper) 'scraper': true,
    if (catalogs.isNotEmpty) 'catalogs': [for (final c in catalogs) c.toJson()],
    if (details) 'details': true,
    if (format != 1) 'format': format,
    if (adult) 'adult': true,
    if (lang.isNotEmpty) 'lang': lang,
    if (site.isNotEmpty) 'site': site,
    if (iconUrl.isNotEmpty) 'iconUrl': iconUrl,
  };

  static PluginEntry? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String || j['url'] is! String) return null;
    if (j['novel'] == true || j['comic'] == true || (j['vega'] == true && _isReadingPlugin([j['note']])) || _isReadingPlugin(j['types'])) return null;
    final types = _types(j['types']);
    return PluginEntry(
      id: j['id'] as String,
      name: j['name'] as String,
      url: j['url'] as String,
      version: '${j['version'] ?? ''}',
      note: '${j['note'] ?? ''}',
      types: types,
      vega: j['vega'] == true,
      scraper: j['scraper'] == true,
      catalogs: [for (final c in j['catalogs'] is List ? j['catalogs'] as List : const []) ?PluginCatalog.fromJson(c)],
      details: j['details'] == true,
      format: j['format'] is int ? j['format'] as int : 1,
      adult: j['adult'] == true || j['nsfw'] == true,
      lang: '${j['lang'] ?? ''}',
      site: '${j['site'] ?? ''}',
      iconUrl: '${j['iconUrl'] ?? ''}',
    );
  }
}

bool _isReadingPlugin(Object? types) => types is List && types.any(isReadingType);

List<String> _types(Object? v) {
  final t = <String>{
    if (v is List)
      for (final x in v)
        if (x == 'movie')
          'movie'
        else if (x == 'shorts' || x == 'short')
          'shorts'
        else if (x == 'anime')
          'anime'
        else if (x == 'tv' || x == 'series')
          'tv',
  }.toList();
  return t.isEmpty ? const ['movie', 'tv'] : t;
}

@immutable
class PluginRepoInfo {
  const PluginRepoInfo({required this.url, required this.name, required this.plugins});

  final String url;
  final String name;
  final List<PluginEntry> plugins;
}

class RepoGone extends FormatException {
  RepoGone(String url) : super('That link is gone (404): the repository file was deleted or moved.', url);
}

String normalizeRepoUrl(String input) {
  var u = input.trim();
  final parsed = Uri.tryParse(u);
  if (parsed != null && (parsed.scheme == 'bijou' || parsed.scheme == 'vyse' || parsed.scheme == 'vysetv') && parsed.host == 'plugin') {
    final target = (parsed.queryParameters['repo'] ?? parsed.queryParameters['url'] ?? '').trim();
    if (target.isNotEmpty) u = target;
  }
  final blob = RegExp(r'^https?://github\.com/([^/]+)/([^/]+)/blob/(.+)$').firstMatch(u);
  if (blob != null) return 'https://raw.githubusercontent.com/${blob[1]}/${blob[2]}/${blob[3]}';
  final bare = RegExp(r'^https?://github\.com/([^/]+)/([^/#?]+?)(?:\.git)?/?$').firstMatch(u);
  if (bare != null) return 'https://raw.githubusercontent.com/${bare[1]}/${bare[2]}/HEAD/repo.json';
  return u;
}

bool isPluginRepo(Object? j) =>
    (j is Map && (j['plugins'] is List || j['scrapers'] is List)) ||
    (j is List && j.isNotEmpty && _isVegaManifest(j));

bool _isVegaManifest(List<Object?> l) => l.every((p) => p is Map && p['value'] is String);

const scraperMarker = '// @scraper ';

({String name, List<PluginEntry> plugins}) _parseScraperList(Map<Object?, Object?> j, String manifestUrl) {
  final base = Uri.parse(manifestUrl);
  final out = <PluginEntry>[];
  final seen = <String>{};
  for (final p in j['scrapers'] as List) {
    if (p is! Map || p['filename'] is! String || p['enabled'] == false) continue;
    if (_isReadingPlugin(p['supportedTypes']) || _isReadingPlugin(p['types'])) continue;
    final url = base.resolve(p['filename'] as String);
    if (url.scheme != 'https' && url.scheme != 'http') continue;
    final id = '${p['id'] ?? ''}'.trim();
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(id) || !seen.add(id)) continue;
    final langs = [for (final l in p['contentLanguage'] is List ? p['contentLanguage'] as List : const []) '$l'.toUpperCase()];
    final resources = [for (final r in p['resources'] is List ? p['resources'] as List : const []) r is Map ? '${r['name']}' : '$r'];
    out.add(PluginEntry(
      id: id,
      name: '${p['name'] ?? id}',
      url: '$url',
      version: '${p['version'] ?? ''}',
      note: langs.join(' · '),
      types: _types(p['supportedTypes'] ?? p['types']),
      scraper: true,
      catalogs: _scraperCatalogs(p['catalogs']),
      details: resources.contains('meta'),
      format: _catalogFormat,
      adult: p['adult'] == true || p['nsfw'] == true,
    ));
    if (out.length >= _maxPlugins) break;
  }
  return (name: '${j['name'] ?? ''}'.trim(), plugins: out);
}

List<PluginCatalog> _scraperCatalogs(Object? v) {
  final out = <PluginCatalog>[];
  final seen = <String>{};
  for (final c in v is List ? v : const []) {
    if (c is! Map) continue;
    final id = '${c['id'] ?? ''}'.trim();
    if (id.isEmpty || id.length > 120 || !seen.add(id)) continue;
    final extra = [for (final e in c['extra'] is List ? c['extra'] as List : const []) if (e is Map && e['name'] != null) e];
    bool has(String n) => extra.any((e) => e['name'] == n);
    bool required(String n) => extra.any((e) => e['name'] == n && e['isRequired'] == true);
    final genre = extra.where((e) => e['name'] == 'genre').firstOrNull;
    final name = '${c['name'] ?? ''}'.trim();
    out.add(PluginCatalog(
      id: id,
      name: name.isEmpty ? id : name,
      type: '${c['type'] ?? 'movie'}'.trim(),
      genres: genre != null && genre['options'] is List ? [for (final o in genre['options'] as List) '$o'] : const [],
      search: has('search'),
      searchOnly: required('search'),
      genreRequired: required('genre'),
    ));
    if (out.length >= 40) break;
  }
  return out;
}

String composeScraperPlugin(String id, String version, String code) =>
    '$scraperMarker$id\n// @scraper-version $version\n'
    '__scrapers.load(${jsonEncode(id)}, function (module, exports, require) {\n$code\n});\n'
    'var getStreams = __scrapers.getStreams;\n';

const _vegaSkip = {'torrentio', 'youtube', 'durbinLive', 'liveTgTv'};

const vegaMarker = '// @vega-provider ';

({String name, List<PluginEntry> plugins}) _parseVegaManifest(List<Object?> list, String manifestUrl) {
  final clean = manifestUrl.split(RegExp(r'[?#]')).first;
  final base = clean.substring(0, clean.lastIndexOf('/'));
  final out = <PluginEntry>[];
  final seen = <String>{};
  for (final p in list) {
    if (p is! Map || p['value'] is! String) continue;
    final value = (p['value'] as String).trim();
    if (p['disabled'] == true || _vegaSkip.contains(value) || !RegExp(r'^[A-Za-z0-9_.-]{1,60}$').hasMatch(value)) continue;
    final id = 'vega-$value';
    if (!seen.add(id)) continue;
    final kind = '${p['type'] ?? ''}';
    if (_isReadingPlugin([kind])) continue;
    out.add(
      PluginEntry(
        id: id,
        name: '${p['display_name'] ?? value}',
        url: '$base/dist/$value',
        version: '${p['version'] ?? ''}',
        note: kind,
        vega: true,
        format: _catalogFormat,
        adult: p['adult'] == true || p['nsfw'] == true,
      ),
    );
    if (out.length >= _maxPlugins) break;
  }
  return (name: 'Vega providers', plugins: out);
}

Future<String> composeVegaPlugin(String distUrl, String version, Future<String> Function(String url) fetch) async {
  final value = distUrl.substring(distUrl.lastIndexOf('/') + 1);
  final base = distUrl.substring(0, distUrl.length - '/dist/$value'.length);
  final b = StringBuffer('$vegaMarker$value\n// @vega-version $version\n__vega.source(${jsonEncode(base)}, ${jsonEncode(value)});\n');
  const modules = ['posts', 'meta', 'stream', 'episodes', 'catalog'];
  final codes = await Future.wait([
    for (final m in modules)
      fetch('$distUrl/$m.js').then<String?>((c) => c, onError: (Object e) {
        if ((m == 'episodes' || m == 'catalog') && e is HttpError && e.status == 404) return null;
        throw e;
      }),
  ]);
  for (final (i, m) in modules.indexed) {
    if (codes[i] case final code?) b.write('__vega.module(${jsonEncode(m)}, function (exports, module, require, __awaiter, providerGlobal) {\n$code\n});\n');
  }
  return b.toString();
}

({String name, List<PluginEntry> plugins}) parseRepoFile(String text, String repoUrl) {
  final Object? j;
  try {
    j = jsonDecode(text);
  } catch (_) {
    throw const FormatException('That link is not a JSON file.');
  }
  if (j is List) {
    if (_isVegaManifest(j)) return _parseVegaManifest(j, repoUrl);
    throw const FormatException('Not a supported plugin list.');
  }
  if (j is Map && j['plugins'] is! List && j['scrapers'] is List) return _parseScraperList(j, repoUrl);
  // a "plugins" list in scraper-list form (WizardOfXerox's VyseTV-Extensions bundle): read as the
  // scraper list it is
  if (j is Map && j['plugins'] is List) {
    final entries = (j['plugins'] as List).whereType<Map<Object?, Object?>>();
    if (entries.isNotEmpty && entries.every((p) => p['url'] is! String && p['filename'] is String)) {
      return _parseScraperList({...j, 'scrapers': j['plugins']}, repoUrl);
    }
  }
  if (j is! Map || j['plugins'] is! List) throw const FormatException('Not a plugin repository: it has no "plugins" list.');
  final base = Uri.parse(repoUrl);
  final out = <PluginEntry>[];
  final seen = <String>{};
  for (final p in j['plugins'] as List) {
    if (p is! Map || p['url'] is! String) continue;
    final url = base.resolve(p['url'] as String);
    if (url.scheme != 'https' && url.scheme != 'http') continue;
    final id = '${p['id'] ?? ''}'.trim().isEmpty ? url.pathSegments.last.replaceAll(RegExp(r'\.js$'), '') : '${p['id']}'.trim();
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(id) || !seen.add(id)) continue;
    if (p['novel'] == true || p['comic'] == true || _isReadingPlugin(p['types'])) continue;
    final lang = '${p['lang'] ?? ''}'.trim();
    final site = '${p['site'] ?? ''}'.trim();
    final iconRaw = '${p['iconUrl'] ?? p['icon'] ?? ''}'.trim();
    final iconUrl = iconRaw.isEmpty ? '' : '${base.resolve(iconRaw)}';
    out.add(PluginEntry(
      id: id,
      name: '${p['name'] ?? id}',
      url: '$url',
      version: '${p['version'] ?? ''}',
      note: '${p['note'] ?? ''}',
      types: _types(p['types']),
      adult: p['adult'] == true || p['nsfw'] == true,
      lang: lang,
      site: site,
      iconUrl: iconUrl,
    ));
    if (out.length >= _maxPlugins) break;
  }
  return (name: '${j['name'] ?? ''}'.trim(), plugins: out);
}
