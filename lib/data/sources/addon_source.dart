// One installed addon, whatever kind it is, as the rest of the app asks it things: its streams for
// a film or an episode, a page of one of its catalogs, the details of one of its titles, and what
// you may do with it in Settings > Addons. There are three kinds, each an adapter here:
//
// * [StremioSource]: a Stremio addon, asked over HTTP the way Stremio asks
//   (https://github.com/Stremio/stremio-addon-sdk/tree/master/docs/protocol.md).
// * [PluginRepoSource]: a repository of JS plugins (plugins/js_plugins.dart), answering the way a
//   Stremio addon does.
// * [TmdbSource]: TMDB, built into the app (Home's own rows and details pages come from it; it has
//   no streams).
//
// What is saved of an addon stays the [Addon] record (addons.dart): `addon.source` is its adapter.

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

const _ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';

/// An addon's playable streams for one title, and how many torrents it offered that only a
/// debrid service set up in the addon could turn into links.
typedef AddonStreams = ({List<AddonStream> streams, int torrents});

/// How you pick which of an addon's catalogs to browse (Settings > Addons).
enum CatalogPicker {
  /// Catalog by catalog: its "Rows on Home".
  rows,

  /// Plugin by plugin: its "Catalogs to browse".
  plugins,
}

/// What you may do with an addon in Settings > Addons (and on the phone). Turning it on and off
/// and moving it up and down the list: any addon.
@immutable
class AddonActions {
  const AddonActions({required this.remove, required this.remote, this.configure, this.pick, this.log = false});

  /// It can be removed. When not, it is part of the app: it is turned off instead.
  final bool remove;

  /// It lives at a link: read again on "Check updates now", and whether it answers is shown.
  final bool remote;

  /// Its web page for setting it up again, when it has one.
  final String? configure;

  /// How its catalogs are picked; null: they aren't.
  final CatalogPicker? pick;

  /// Its plugins' log can be read.
  final bool log;
}

/// One of your addons, asked for what it gives. `addon.source` ([Addon.source]) is the one for an
/// [Addon]; a test makes one with its own network.
sealed class AddonSource {
  const AddonSource(this.addon);

  /// [a]'s adapter, with this device's network and plugins.
  factory AddonSource.of(Addon a) {
    if (a.plugins) return PluginRepoSource(a);
    if (a.builtIn) return TmdbSource(a);
    return StremioSource(a, health: (h) => Addons.setHealth(a.manifestUrl, h));
  }

  final Addon addon;

  /// Its streams for [t], a film or an episode; null when it doesn't cover that kind of title.
  /// Throws when it fails. [onSome]: the streams so far, each time some more are found (a plugin
  /// repository asks many sites, some slow); others answer all at once.
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome});

  /// One page of its catalog [c] (the first, or after [skip] titles), as a Stremio addon answers:
  /// `{metas: [...]}`. Throws when it fails.
  Future<Object?> catalogPage(AddonCatalog c, {String? genre, String? search, int skip = 0});

  /// The details of its title [id] (of kind [type]), as a Stremio addon answers: `{meta: {...}}`
  /// (the meta null or missing: it has none). Throws when it fails.
  Future<Object?> meta(String type, String id);

  /// What you may do with it.
  AddonActions get actions;

  /// It read again from where it lives (on refresh): what it offers now. Throws when it can't be.
  Future<Addon> reread();

  /// What this device keeps of it is let go: it was removed.
  Future<void> forget() async {}

  /// The season and episode its links name for [t]'s episode: where IMDb counts it, as release
  /// names do, when known.
  (int?, int?) linkNumbers(AddonTarget t) => (t.imdbSeason ?? t.season, t.imdbEpisode ?? t.episode);

  /// The switch in Settings > Appearance > Home that shows or hides its rows on Home; null: they
  /// are always shown.
  Setting<bool>? get homeRows;

  /// Where its catalog [c] is listed among the others on Discover: in a group ([key], [label]) of
  /// its own catalogs, as [feed].
  ({String key, String label, String feed}) catalogGroup(AddonCatalog c) => (
    key: '${addon.manifestUrl}|addon',
    label: addon.name,
    feed: c.name.isNotEmpty ? c.name : MetaAddons.typeLabel(c.type),
  );
}

/// A Stremio addon: asked over HTTP, by [client].
final class StremioSource extends AddonSource {
  /// [health]: told whether it answered, each time it is asked for streams.
  StremioSource(super.addon, {http.Client? client, void Function(AddonHealth)? health}) : _client = client ?? netClient, _health = health;

  final http.Client _client;
  final void Function(AddonHealth)? _health;

  static const _json = {'User-Agent': _ua, 'Accept': 'application/json'};

  /// The manifest at [url] (by [client]: this device's network). Throws when it can't be read.
  static Future<Map<String, dynamic>> manifest(String url, {http.Client? client}) async {
    final r = await (client ?? netClient).get(Uri.parse(url), headers: _json).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
    return json.decode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Object?> _get(String url) async {
    final r = await _client.get(Uri.parse(url), headers: _json).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw StateError('HTTP ${r.statusCode}');
    return decodeJsonBytes(r.bodyBytes);
  }

  @override
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) async {
    final a = addon;
    final id = t.idFor(a.streamPrefixes);
    if (id == null || !t.typeOk(a.streamTypes)) return null;
    try {
      final r = await _client.get(Uri.parse('${a.base}/stream/${t.type}/$id.json'), headers: _json).timeout(const Duration(seconds: 30));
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

/// A repository of JS plugins: each of its plugins asked for streams, and those you browse for
/// their catalogs and their titles' details; by [host] (this device's plugins).
final class PluginRepoSource extends AddonSource {
  const PluginRepoSource(super.addon, {this.host = const DevicePlugins()});

  final PluginHost host;

  /// They look titles up by name (and TMDB and IMDb ids), so a title needs one; a show, a season
  /// and an episode.
  @override
  Future<AddonStreams?> streams(AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) async {
    final a = addon;
    if (!t.typeOk(a.streamTypes)) return null;
    final ask = await _ask(t);
    if (ask == null) return null;
    List<AddonStream> streams(List<PluginHit> hits) => [for (final h in hits) streamOf(a, h)];
    // one of its plugins' own titles: that plugin alone, asked for it by its own id
    final hits = ask.plugin != null
        ? await host.findFor(a.manifestUrl, ask.query, only: ask.plugin)
        : await host.find(a.manifestUrl, ask.query, onSome: onSome == null ? null : (l) => onSome(streams(l)));
    return (streams: streams(hits), torrents: 0);
  }

  /// What its plugins are asked for [t]: one of its plugins' own titles (from its catalogs) by its
  /// own id, that plugin alone ([plugin]); anything else as [query] says, every plugin. Null when
  /// it can't be asked.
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

  /// What plugins are asked for [t] (the plugin contract's query: plugins/README.md). Null when
  /// it can't be asked: no title known, or a show's episode without its numbers.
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

  /// A plugin's link as a stream of [a]: the plugin's name, then its quality, server and language.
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

  /// Its plugins whose version changed are downloaded again.
  @override
  Future<Addon> reread() async => Addon.ofPlugins(await host.install(addon.manifestUrl), browse: addon.browse);

  /// Its scripts leave this device.
  @override
  Future<void> forget() => host.remove(addon.manifestUrl);

  /// (plugins are asked for a show from TMDB by TMDB's numbers, and name their links by them)
  @override
  (int?, int?) linkNumbers(AddonTarget t) => t.raw == null && t.anilist == null ? (t.season, t.episode) : super.linkNumbers(t);

  @override
  Setting<bool> get homeRows => AppSettings.homePluginRows;

  /// Each of its plugins' catalogs (`<plugin>/<catalog>`, named "Plugin · Catalog") with the rest
  /// of that plugin's, as the catalog's own name says.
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

/// TMDB, built into the app: Home's own rows, Discover, details and search come from it while it
/// is on (home_page.dart, meta_addons.dart). As an addon it has no streams, catalogs or details of
/// its own to ask for, and it can't be removed (it is turned off instead).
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
