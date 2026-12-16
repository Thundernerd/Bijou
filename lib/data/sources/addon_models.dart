import 'package:flutter/foundation.dart';

import 'addon_source.dart';
import 'addons.dart' show Addons;
import 'plugins/js_plugins.dart';
import 'plugins/plugin_catalogs.dart';

@immutable
class AddonCatalog {
  const AddonCatalog({
    required this.type,
    required this.id,
    required this.name,
    this.genres = const [],
    this.genreRequired = false,
    this.search = false,
    this.searchOnly = false,
    this.skip = false,
    this.otherRequired = false,
    this.adult = false,
  });

  final String type;
  final String id;
  final String name;

  final List<String> genres;

  final bool genreRequired;

  final bool search;
  final bool searchOnly;

  final bool skip;

  /// Needs something we can't give it (the ids of what you follow): never asked.
  final bool otherRequired;

  final bool adult;

  bool get isAdult => adult || Addons.isAdultRepo('$type $id $name ${genres.join(' ')}');

  bool get board => !genreRequired && !searchOnly && !otherRequired;

  bool get browsable => !searchOnly && !otherRequired && (!genreRequired || genres.isNotEmpty);

  /// Reads both `extra` and the older `extraSupported` / `extraRequired` / `genres` forms.
  static AddonCatalog? fromManifest(Object? j) {
    if (j is! Map || j['type'] == null || j['id'] == null) return null;
    List<String> strings(Object? v) => [for (final x in (v is List ? v : const [])) '$x'];
    final extra = [for (final e in (j['extra'] is List ? j['extra'] as List : const [])) if (e is Map && e['name'] != null) e];
    final supported = {...strings(j['extraSupported']), for (final e in extra) '${e['name']}'};
    final required = {...strings(j['extraRequired']), for (final e in extra) if (e['isRequired'] == true) '${e['name']}'};
    final genre = extra.where((e) => e['name'] == 'genre').firstOrNull;
    final genres = genre != null && genre['options'] is List ? strings(genre['options']) : strings(j['genres']);
    final name = '${j['name'] ?? ''}'.trim();
    final hints = j['behaviorHints'] is Map ? j['behaviorHints'] as Map : const {};
    return AddonCatalog(
      type: '${j['type']}',
      id: '${j['id']}',
      name: name.isEmpty ? '${j['id']}' : name,
      genres: genres,
      genreRequired: required.contains('genre'),
      search: supported.contains('search'),
      searchOnly: required.contains('search'),
      skip: supported.contains('skip'),
      otherRequired: required.any((n) => n != 'genre' && n != 'search' && n != 'skip'),
      adult: j['adult'] == true || j['nsfw'] == true || hints['adult'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    't': type,
    'i': id,
    'n': name,
    if (genres.isNotEmpty) 'g': genres,
    if (genreRequired) 'gr': true,
    if (search) 's': true,
    if (searchOnly) 'so': true,
    if (skip) 'k': true,
    if (otherRequired) 'x': true,
    if (adult) 'ad': true,
  };

  static AddonCatalog? fromJson(Object? j) {
    if (j is! Map || j['t'] is! String || j['i'] is! String) return null;
    return AddonCatalog(
      type: j['t'] as String,
      id: j['i'] as String,
      name: '${j['n'] ?? j['i']}',
      genres: [for (final g in (j['g'] is List ? j['g'] as List : const [])) '$g'],
      genreRequired: j['gr'] == true,
      search: j['s'] == true,
      searchOnly: j['so'] == true,
      skip: j['k'] == true,
      otherRequired: j['x'] == true,
      adult: j['ad'] == true,
    );
  }
}

@immutable
class Addon {
  const Addon({
    required this.manifestUrl,
    required this.id,
    required this.name,
    this.version = '',
    this.description = '',
    this.logo,
    this.streams = false,
    this.subtitles = false,
    this.configurable = false,
    this.streamTypes = const [],
    this.streamPrefixes = const [],
    this.subtitleTypes = const [],
    this.subtitlePrefixes = const [],
    this.enabled = true,
    this.catalogs = const [],
    this.meta = false,
    this.metaTypes = const [],
    this.metaPrefixes = const [],
    this.catalogsRead = true,
    this.addonCatalogs = const [],
    this.needsSetup = false,
    this.plugins = false,
    this.browse,
    this.catalogsOff = const [],
    this.adult = false,
  });

  final String manifestUrl;
  final String id;
  final String name;
  final String version;
  final String description;
  final String? logo;
  final bool streams;
  final bool subtitles;
  final bool configurable;
  final List<String> streamTypes; // empty: any
  final List<String> streamPrefixes; // the ids it understands ("tt", "kitsu"); empty: IMDb's
  final List<String> subtitleTypes;
  final List<String> subtitlePrefixes;
  final bool enabled;

  final List<AddonCatalog> catalogs;

  final bool meta;
  final List<String> metaTypes;
  final List<String> metaPrefixes;

  /// Saved by a version that reads catalogs. One saved before then is read again once (an
  /// addon installed for its streams may have had catalogs all along).
  final bool catalogsRead;

  final List<AddonCatalog> addonCatalogs;

  final bool needsSetup;

  final bool plugins;

  final List<String>? browse;

  final List<String> catalogsOff;

  final bool adult;

  bool get isAdult =>
      adult ||
      Addons.isAdultRepo('$name $description $manifestUrl ${streamTypes.join(' ')}');

  static String catalogKey(AddonCatalog c) => '${c.type}/${c.id}';

  bool catalogOn(AddonCatalog c) => !catalogsOff.contains(catalogKey(c));

  bool get metadata => catalogs.isNotEmpty || meta;

  bool metaFor(String type, String id) =>
      meta && (metaTypes.isEmpty || metaTypes.contains(type)) && (metaPrefixes.isEmpty || metaPrefixes.any(id.startsWith));

  String get base => manifestUrl.replaceFirst(RegExp(r'/manifest\.json$'), '');

  AddonSource get source => AddonSource.of(this);

  List<({String label, bool adult})> get categoryTags {
    final hay = '$name $description'.toLowerCase();
    bool hasWord(List<String> keys) => keys.any(hay.contains);
    final catTypes = {for (final c in catalogs) c.type.toLowerCase()};
    final out = <({String label, bool adult})>[];
    final is18Plus = isAdult || catalogs.any((c) => c.isAdult);
    if (is18Plus) out.add((label: '18+', adult: true));

    final isAnime =
        streamTypes.contains('anime') ||
        catTypes.contains('anime') ||
        (streams && (hasWord(const ['anime', 'donghua']) || RegExp(r'\bhentai\b').hasMatch(hay)));
    if (isAnime) out.add((label: 'Anime', adult: false));

    final isAsianDrama = hasWord(const ['asian drama', 'kdrama', 'k-drama', 'cdrama', 'c-drama']);
    if (isAsianDrama) out.add((label: 'Asian Drama', adult: false));

    final broadNeeded = streamTypes.contains('movie') || streamTypes.contains('series') || (!isAnime && !isAsianDrama);
    if (broadNeeded) {
      if (streamTypes.contains('movie') || catTypes.contains('movie') || metaTypes.contains('movie')) {
        out.add((label: 'Movies', adult: false));
      }
      if (streamTypes.contains('series') || catTypes.contains('series') || metaTypes.contains('series')) {
        out.add((label: 'Series', adult: false));
      }
    }
    return out;
  }

  bool get builtIn => manifestUrl.startsWith('builtin:');

  static const tmdb = Addon(
    manifestUrl: 'builtin:tmdb',
    id: 'vyse.tmdb',
    name: 'TMDB',
    description: 'Built in. Home, Discover, details and search from The Movie Database. Turn it off to browse only your metadata addons.',
    meta: true,
    metaTypes: ['movie', 'series'],
  );

  static const builtIns = [tmdb];

  Addon copyWith({bool? enabled, List<String>? catalogsOff}) => Addon(
    manifestUrl: manifestUrl,
    id: id,
    name: name,
    version: version,
    description: description,
    logo: logo,
    streams: streams,
    subtitles: subtitles,
    configurable: configurable,
    streamTypes: streamTypes,
    streamPrefixes: streamPrefixes,
    subtitleTypes: subtitleTypes,
    subtitlePrefixes: subtitlePrefixes,
    enabled: enabled ?? this.enabled,
    catalogs: catalogs,
    meta: meta,
    metaTypes: metaTypes,
    metaPrefixes: metaPrefixes,
    catalogsRead: catalogsRead,
    addonCatalogs: addonCatalogs,
    needsSetup: needsSetup,
    plugins: plugins,
    browse: browse,
    catalogsOff: catalogsOff ?? this.catalogsOff,
    adult: adult,
  );

  factory Addon.ofPlugins(
    PluginRepoInfo r, {
    List<String>? browse,
  }) {
    final on = browse ?? [for (final p in r.plugins) if (!p.vega && p.catalogs.isNotEmpty) p.id];
    final videoPlugins = r.plugins;
    final hasVideo = videoPlugins.isNotEmpty;
    final derivedTypes = <String>{};
    final allAnimePlugins =
        hasVideo &&
        videoPlugins.every((p) {
          if (p.isShorts) return false;
          final low = '${p.id} ${p.name} ${r.name} ${r.url}'.toLowerCase();
          return p.types.contains('anime') ||
              p.catalogs.any((c) => c.type.toLowerCase() == 'anime') ||
              Addons.isAnimeIdentifier(low);
        });
    if (allAnimePlugins) {
      derivedTypes.add('anime');
    } else {
      for (final p in videoPlugins) {
        if (p.isShorts) derivedTypes.add('shorts');
        if (!p.isShortsOnly) {
          for (final t in p.types) {
            if (t == 'movie') derivedTypes.add('movie');
            if (t == 'tv' || t == 'series') derivedTypes.add('series');
            if (t == 'anime') derivedTypes.add('anime');
          }
          for (final c in p.catalogs) {
            if (c.type == 'movie') derivedTypes.add('movie');
            if (c.type == 'series') derivedTypes.add('series');
            if (c.type == 'anime') derivedTypes.add('anime');
          }
        }
      }
    }
    return Addon(
      manifestUrl: r.url,
      id: 'plugins.${PluginRepos.repoKey(r.url)}',
      name: r.name,
      description: pluginsAbout(r.plugins),
      streams: hasVideo,
      streamTypes: !hasVideo
          ? const []
          : (derivedTypes.isEmpty ? const ['movie', 'series'] : derivedTypes.toList()),
      plugins: true,
      catalogs: [
        for (final p in r.plugins)
          if (on.contains(p.id))
            for (final c in p.catalogs) PluginCatalogs.addonCatalog(p, c),
      ],
      // (its titles' details stay, with their catalogs off: they are in your history)
      meta: r.plugins.any((p) => p.catalogs.isNotEmpty),
      metaPrefixes: hasVideo ? [PluginCatalogs.prefix(r.url)] : const [],
      browse: on,
      adult: Addons.isAdultRepo('${r.name} ${r.url}') ||
          (videoPlugins.isNotEmpty && videoPlugins.every((p) => p.isAdult)),
    );
  }

  static String pluginsAbout(List<PluginEntry> l) {
    final names = l.map((p) => p.name).toList();
    final shown = names.take(3).join(', ');
    return '${l.length} plugin${l.length == 1 ? '' : 's'}: $shown${names.length > 3 ? ' and ${names.length - 3} more' : ''}';
  }

  factory Addon.fromManifest(String url, Map<String, dynamic> j) {
    final resources = (j['resources'] as List?) ?? const [];
    List<String> strings(Object? v) => [for (final x in (v as List?) ?? const []) '$x'];
    final rootTypes = strings(j['types']);
    final rootPrefixes = strings(j['idPrefixes']);
    Map<dynamic, dynamic>? res(String n) => resources.whereType<Map>().where((r) => r['name'] == n).firstOrNull;
    bool has(String n) => resources.any((r) => r == n) || res(n) != null;
    List<String> types(String n) => res(n)?['types'] != null ? strings(res(n)!['types']) : rootTypes;
    List<String> prefixes(String n) => res(n)?['idPrefixes'] != null ? strings(res(n)!['idPrefixes']) : rootPrefixes;
    final hints = j['behaviorHints'] is Map ? j['behaviorHints'] as Map : const {};
    final logo = '${j['logo'] ?? ''}';
    return Addon(
      manifestUrl: url,
      id: '${j['id'] ?? url}',
      name: '${j['name'] ?? 'Addon'}'.trim(),
      version: '${j['version'] ?? ''}',
      description: '${j['description'] ?? ''}'.trim(),
      logo: logo.startsWith('http') ? logo : null,
      streams: has('stream'),
      subtitles: has('subtitles'),
      configurable: hints['configurable'] == true,
      streamTypes: types('stream'),
      streamPrefixes: prefixes('stream'),
      subtitleTypes: types('subtitles'),
      subtitlePrefixes: prefixes('subtitles'),
      catalogs: [for (final c in (j['catalogs'] is List ? j['catalogs'] as List : const [])) ?AddonCatalog.fromManifest(c)],
      meta: has('meta'),
      metaTypes: types('meta'),
      metaPrefixes: prefixes('meta'),
      addonCatalogs: [for (final c in (j['addonCatalogs'] is List ? j['addonCatalogs'] as List : const [])) ?AddonCatalog.fromManifest(c)],
      needsSetup: hints['configurationRequired'] == true,
      adult: hints['adult'] == true || j['adult'] == true || rootTypes.any(Addons.isAdultRepo),
    );
  }

  Map<String, dynamic> toJson() => {
    'url': manifestUrl,
    'id': id,
    'name': name,
    'version': version,
    'description': description,
    'logo': ?logo,
    'streams': streams,
    'subtitles': subtitles,
    'configurable': configurable,
    'st': streamTypes,
    'sp': streamPrefixes,
    'ut': subtitleTypes,
    'up': subtitlePrefixes,
    'on': enabled,
    'cat': [for (final c in catalogs) c.toJson()],
    if (meta) 'meta': true,
    if (metaTypes.isNotEmpty) 'mt': metaTypes,
    if (metaPrefixes.isNotEmpty) 'mp': metaPrefixes,
    if (addonCatalogs.isNotEmpty) 'ac': [for (final c in addonCatalogs) c.toJson()],
    if (plugins) 'pl': true,
    'pb': ?browse,
    if (catalogsOff.isNotEmpty) 'cf': catalogsOff,
    if (adult) 'ad': true,
  };

  static Addon? fromJson(Map<String, dynamic> j) {
    try {
      List<String> l(String k) => [for (final x in (j[k] as List?) ?? const []) '$x'];
      return Addon(
        manifestUrl: j['url'] as String,
        id: j['id'] as String,
        name: j['name'] as String,
        version: j['version'] as String? ?? '',
        description: j['description'] as String? ?? '',
        logo: j['logo'] as String?,
        streams: j['streams'] == true,
        subtitles: j['subtitles'] == true,
        configurable: j['configurable'] == true,
        streamTypes: l('st'),
        streamPrefixes: l('sp'),
        subtitleTypes: l('ut'),
        subtitlePrefixes: l('up'),
        enabled: j['on'] != false,
        catalogs: [for (final c in (j['cat'] is List ? j['cat'] as List : const [])) ?AddonCatalog.fromJson(c)],
        meta: j['meta'] == true,
        metaTypes: l('mt'),
        metaPrefixes: l('mp'),
        catalogsRead: j.containsKey('cat'),
        addonCatalogs: [for (final c in (j['ac'] is List ? j['ac'] as List : const [])) ?AddonCatalog.fromJson(c)],
        plugins: j['pl'] == true,
        browse: j['pb'] is List ? [for (final x in j['pb'] as List) '$x'] : null,
        catalogsOff: l('cf'),
        adult: j['ad'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
