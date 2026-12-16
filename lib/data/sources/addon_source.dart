import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_settings.dart';
import '../catalog/meta_addons.dart';
import '../net.dart';
import 'addons.dart';
import 'plugins/js_plugins.dart';
import 'plugins/plugin_catalogs.dart';
import 'source_utils.dart' show getTmdbMetadata;
import 'torrents.dart';

const stremioAddonUserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';

const addonJsonHeaders = {'User-Agent': stremioAddonUserAgent, 'Accept': 'application/json'};

Future<Object?> getAddonJson(String url, {http.Client? client}) async {
  final r = await (client ?? netClient).get(Uri.parse(url), headers: addonJsonHeaders).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
  return decodeJsonBytes(r.bodyBytes);
}

/// [torrents]: ones only a debrid service set up in the addon could turn into links.
typedef AddonStreams = ({List<AddonStream> streams, int torrents});

enum CatalogPicker {
  rows,

  plugins,
}

@immutable
class AddonActions {
  const AddonActions({required this.remove, required this.remote, this.configure, this.pick, this.log = false});

  final bool remove;

  final bool remote;

  final String? configure;

  final CatalogPicker? pick;

  final bool log;
}

sealed class AddonSource {
  const AddonSource(this.addon);

  factory AddonSource.of(Addon a) {
    if (a.plugins) return PluginRepoSource(a);
    if (a.builtIn) return TmdbSource(a);
    return StremioSource(a, health: (h) => Addons.setHealth(a.manifestUrl, h));
  }

  final Addon addon;

  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome});

  Future<Object?> catalogPage(AddonCatalog c, {String? genre, String? search, int skip = 0});

  Future<Object?> meta(String type, String id);

  AddonActions get actions;

  Future<Addon> reread();

  Future<void> forget() async {}

  /// Links name episodes by IMDb's numbering, when known.
  (int?, int?) linkNumbers(AddonTarget t) => (t.imdbSeason ?? t.season, t.imdbEpisode ?? t.episode);

  Setting<bool>? get homeRows;

  ({String key, String label, String feed}) catalogGroup(AddonCatalog c) => (
    key: '${addon.manifestUrl}|addon',
    label: addon.name,
    feed: c.name.isNotEmpty ? c.name : MetaAddons.typeLabel(c.type),
  );
}

final class StremioSource extends AddonSource {
  StremioSource(super.addon, {http.Client? client, void Function(AddonHealth)? health}) : _client = client ?? netClient, _health = health;

  final http.Client _client;
  final void Function(AddonHealth)? _health;

  static Future<Map<String, dynamic>> manifest(String url, {http.Client? client}) async {
    final r = await (client ?? netClient).get(Uri.parse(url), headers: addonJsonHeaders).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
    return json.decode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Object?> _get(String url) => getAddonJson(url, client: _client);

  @override
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) async {
    final a = addon;
    final id = t.idFor(a.streamPrefixes);
    if (id == null || !t.typeOk(a.streamTypes)) return null;
    try {
      final r = await _client.get(Uri.parse('${a.base}/stream/${t.type}/$id.json'), headers: addonJsonHeaders).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
      _health?.call(AddonHealth.ok);
      final j = await decodeJsonBytes(r.bodyBytes);
      final list = (j is Map ? (j['streams'] as List?) ?? const [] : const []).whereType<Map<String, dynamic>>().toList();
      return (
        streams: [for (final s in list) ?AddonStream.parse(a, s)],
        torrents: Torrents.supported ? 0 : list.where((s) => s['infoHash'] != null && s['url'] == null).length,
      );
    } catch (_) {
      _health?.call(AddonHealth.unreachable);
      rethrow;
    }
  }

  @override
  Future<Object?> catalogPage(AddonCatalog c, {String? genre, String? search, int skip = 0}) =>
      _get(MetaAddons.catalogUrl(addon, c, genre: genre, search: search, skip: skip));

  @override
  Future<Object?> meta(String type, String id) => _get('${addon.base}/meta/${MetaAddons.segment(type)}/${MetaAddons.segment(id)}.json');

  @override
  AddonActions get actions => AddonActions(
    remove: true,
    remote: true,
    configure: addon.configurable ? '${addon.base}/configure' : null,
    pick: CatalogPicker.rows,
  );

  @override
  Future<Addon> reread() async => Addon.fromManifest(addon.manifestUrl, await manifest(addon.manifestUrl, client: _client));

  @override
  Setting<bool> get homeRows => AppSettings.homeAddonRows;
}

final class PluginRepoSource extends AddonSource {
  const PluginRepoSource(super.addon, {this.host = const DevicePlugins()});

  final PluginHost host;

  @override
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) async {
    final a = addon;
    if (!t.typeOk(a.streamTypes)) return null;
    final ask = await _ask(t);
    if (ask == null) return null;
    List<AddonStream> streams(List<PluginHit> hits) => [for (final h in hits) streamOf(a, h)];
    final hits = ask.plugin != null
        ? await host.findFor(a.manifestUrl, ask.query, only: ask.plugin)
        : await host.find(a.manifestUrl, ask.query, onSome: onSome == null ? null : (l) => onSome(streams(l)));
    return (streams: streams(hits), torrents: 0);
  }

  Future<({Map<String, Object?> query, String? plugin})?> _ask(AddonTarget t) async {
    final repo = addon.manifestUrl;
    // (an episode of its own goes by its own id; a show of its own whose episodes came from TMDB,
    // by the show's and TMDB's numbers)
    final own = PluginCatalogs.unwrap(repo, t.video) ?? PluginCatalogs.unwrap(repo, t.raw);
    final shorts = t.type == 'shorts' || t.type == 'short';
    if (own != null) {
      final series = t.isSeriesType;
      return (
        query: <String, Object?>{
          'ownId': own.own,
          'type': series ? 'tv' : 'movie',
          'isTv': series,
          'isShorts': shorts,
          'season': series ? t.season : null,
          'episode': series ? t.episode : null,
          'title': t.title,
          'year': t.year,
          'tmdbId': t.tmdb,
          'imdbId': t.imdb,
        },
        plugin: own.plugin,
      );
    }
    final q = await query(t);
    return q == null ? null : (query: q, plugin: null);
  }

  @visibleForTesting
  static Future<Map<String, Object?>?> query(AddonTarget t) async {
    final series = t.isSeriesType;
    final shorts = t.type == 'shorts' || t.type == 'short';
    // (an addon title's episode: where IMDb counts it, which sites go by, when known)
    // (an anime from AniList: where TMDB does, whose id goes with them)
    // (a show from TMDB: by its own numbers, which are TMDB's)
    final (season, episode) = t.anilist != null
        ? (t.tmdbSeason, t.tmdbEpisode)
        : t.raw == null
        ? (t.season, t.episode)
        : (t.imdbSeason ?? t.season, t.imdbEpisode ?? t.episode);
    if (series && (season == null || episode == null)) return null;
    final meta = t.tmdb == null ? null : await getTmdbMetadata('${t.tmdb}', series);
    final title = meta != null && meta.title.isNotEmpty ? meta.title : t.title;
    if (title == null || title.trim().isEmpty) return null;
    return {
      'tmdbId': t.tmdb,
      'imdbId': meta?.imdbId ?? t.imdb,
      'type': series ? 'tv' : 'movie',
      'isTv': series,
      'isShorts': shorts,
      'title': title,
      'originalTitle': meta != null && meta.originalTitle.isNotEmpty ? meta.originalTitle : title,
      'titles': meta != null && meta.titles.isNotEmpty ? meta.titles : [title],
      'isAnime': t.anilist != null || (meta?.isAnime ?? t.anime),
      'year': meta?.year ?? t.year,
      'season': series ? season : null,
      'episode': series ? episode : null,
    };
  }

  @visibleForTesting
  static AddonStream streamOf(Addon a, PluginHit h) {
    final s = h.stream;
    final what = [if (s.quality != 'Auto') s.quality, if (s.server != 'Server') s.server, ?s.audio].join(' · ');
    final description = [if (what.isNotEmpty) what, if (s.label case final l? when l.trim().isNotEmpty) l.trim()].join('\n');
    return AddonStream(
      addon: a,
      url: s.url,
      text: '${h.plugin.name}\n$description',
      name: h.plugin.name,
      description: description,
      headers: s.headers,
      subtitles: s.subtitles,
      qualities: s.qualities,
      thumbsVtt: s.thumbsVtt,
      hls: s.type == 'hls',
    );
  }

  @override
  Future<Object?> catalogPage(AddonCatalog c, {String? genre, String? search, int skip = 0}) =>
      PluginCatalogs.page(addon, c, genre: genre, search: search, skip: skip, host: host);

  @override
  Future<Object?> meta(String type, String id) => PluginCatalogs.meta(addon, type, id, host: host);

  @override
  AddonActions get actions => const AddonActions(remove: true, remote: true, pick: CatalogPicker.plugins, log: true);

  @override
  Future<Addon> reread() async => Addon.ofPlugins(await host.install(addon.manifestUrl), browse: addon.browse);

  @override
  Future<void> forget() => host.remove(addon.manifestUrl);

  /// (plugins are asked for a show from TMDB by TMDB's numbers, and name their links by them)
  @override
  (int?, int?) linkNumbers(AddonTarget t) => t.raw == null && t.anilist == null ? (t.season, t.episode) : super.linkNumbers(t);

  @override
  Setting<bool> get homeRows => AppSettings.homePluginRows;

  @override
  ({String key, String label, String feed}) catalogGroup(AddonCatalog c) {
    final at = c.id.indexOf('/');
    if (at < 0) return super.catalogGroup(c);
    final key = '${addon.manifestUrl}|plugin:${c.id.substring(0, at)}';
    final sep = c.name.indexOf(' · ');
    if (sep > 0) return (key: key, label: c.name.substring(0, sep).trim(), feed: c.name.substring(sep + 3).trim());
    final plain = PluginCatalogs.plainName(c.name);
    return (
      key: key,
      label: plain.isNotEmpty ? plain : addon.name,
      feed: c.name.isNotEmpty ? c.name : MetaAddons.typeLabel(c.type),
    );
  }
}

final class TmdbSource extends AddonSource {
  const TmdbSource(super.addon);

  @override
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) async => null;

  @override
  Future<Object?> catalogPage(AddonCatalog c, {String? genre, String? search, int skip = 0}) async => const {'metas': []};

  @override
  Future<Object?> meta(String type, String id) async => const {'meta': null};

  @override
  AddonActions get actions => const AddonActions(remove: false, remote: false);

  @override
  Future<Addon> reread() async => addon;

  @override
  Setting<bool>? get homeRows => null;
}
