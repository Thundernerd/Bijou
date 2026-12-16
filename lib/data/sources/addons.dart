import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../anime/anilist.dart';
import '../anime/anime_tmdb.dart';
import '../app_settings.dart';
import 'addon_source.dart';
import 'source_utils.dart' show getTmdbMetadata, fetchText, HttpError;
import 'plugins/js_plugins.dart';
import '../net.dart';
import 'sources.dart' show StreamSource;
import '../playback/stream_proxy.dart';
import '../subtitles/subtitles.dart' show SubtitleTrack, subtitleTrack;
import '../catalog/imdb_numbers.dart';
import '../catalog/meta_addons.dart';
import '../catalog/tmdb.dart';
import 'addon_models.dart';
import 'addon_stream.dart';
import 'addon_stream_prefs.dart';
import 'addon_target.dart';

export 'addon_models.dart';
export 'addon_stream.dart';
export 'addon_stream_prefs.dart';
export 'addon_target.dart';

enum AddonHealth { unknown, ok, unreachable }

class Addons {
  static final list = ValueNotifier<List<Addon>>(const []);
  static final health = ValueNotifier<Map<String, AddonHealth>>(const {});
  static bool _started = false;

  static void setHealth(String manifestUrl, AddonHealth status) {
    if (health.value[manifestUrl] == status) return;
    health.value = {...health.value, manifestUrl: status};
  }

  static void start() {
    if (_started) return;
    _started = true;
    AppSettings.addons.addListener(_load);
    _load();
    unawaited(_rehydrateLocalPlugins());
    if (AppSettings.addonsAutoUpdate.value) unawaited(refresh());
  }

  static Future<void> _rehydrateLocalPlugins() async {
    final cur = [...list.value];
    var changed = false;
    for (var i = 0; i < cur.length; i++) {
      final a = cur[i];
      if (!a.plugins) continue;
      final info = await PluginRepos.local(a.manifestUrl);
      if (info == null) continue;
      final rebuilt = Addon.ofPlugins(info, browse: a.browse)
          .copyWith(enabled: a.enabled, catalogsOff: a.catalogsOff);
      final sameTypes =
          rebuilt.streamTypes.length == a.streamTypes.length &&
          rebuilt.streamTypes.every((t) => a.streamTypes.contains(t));
      if (!sameTypes || rebuilt.streams != a.streams || rebuilt.meta != a.meta) {
        cur[i] = rebuilt;
        changed = true;
      }
    }
    if (!changed) return;
    _save([for (final a in cur) if (!a.builtIn) a]);
  }

  static Future<void> refresh({bool force = false}) async {
    if (!force && !AppSettings.addonsAutoUpdate.value) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - AppSettings.addonsRefreshed.value < const Duration(days: 1).inMilliseconds) return;
    AppSettings.addonsRefreshed.set(now);
    final fresh = <String, Addon>{};
    await Future.wait([
      for (final a in list.value)
        if (a.source.actions.remote)
          () async {
            try {
              fresh[a.manifestUrl] = await a.source.reread();
              setHealth(a.manifestUrl, AddonHealth.ok);
            } catch (_) {
              setHealth(a.manifestUrl, AddonHealth.unreachable);
            }
          }(),
    ]);
    if (fresh.isEmpty) return;
    _save([for (final a in list.value) fresh[a.manifestUrl]?.copyWith(enabled: a.enabled, catalogsOff: a.catalogsOff) ?? a]);
  }

  static void _load() {
    List<Addon> saved;
    try {
      saved = [
        for (final j in (json.decode(AppSettings.addons.value) as List).cast<Map<String, dynamic>>()) ?Addon.fromJson(j),
      ];
    } catch (_) {
      saved = const [];
    }
    list.value = withBuiltIns(saved);
    for (final a in list.value) {
      if (!a.builtIn && !a.plugins && !a.catalogsRead && _reread.add(a.manifestUrl)) unawaited(_readAgain(a));
    }
  }

  static final _reread = <String>{};

  static Future<void> _readAgain(Addon old) async {
    try {
      final fresh = await old.source.reread();
      final l = [...list.value];
      final i = l.indexWhere((x) => x.manifestUrl == old.manifestUrl);
      if (i < 0) return;
      l[i] = fresh.copyWith(enabled: l[i].enabled, catalogsOff: l[i].catalogsOff);
      _save(l);
    } catch (_) {}
  }

  static List<Addon> withBuiltIns(List<Addon> saved) {
    Addon? builtIn(Addon a) => Addon.builtIns.where((b) => b.manifestUrl == a.manifestUrl).firstOrNull;
    return [
      for (final a in saved)
        if (!a.builtIn) a else if (builtIn(a) != null) builtIn(a)!.copyWith(enabled: a.enabled),
      for (final b in Addon.builtIns)
        if (!saved.any((a) => a.manifestUrl == b.manifestUrl)) b,
    ];
  }

  static void _save(List<Addon> l) {
    list.value = l;
    AppSettings.addons.set(json.encode([for (final a in l) a.toJson()]));
  }

  static List<Addon> get streamAddons => [
    for (final a in list.value)
      if (a.enabled && a.streams) a,
  ];

  static List<Addon> get subtitleAddons => [for (final a in list.value) if (a.enabled && a.subtitles) a];

  static bool get tmdbOn => list.value.where((a) => a.manifestUrl == Addon.tmdb.manifestUrl).firstOrNull?.enabled ?? true;

  static List<Addon> get metaAddons => [for (final a in list.value) if (a.enabled && !a.builtIn && a.metadata) a];

  static List<Addon> get catalogAddons => [for (final a in metaAddons) if (a.catalogs.isNotEmpty) a];

  static bool get addonsOnly => !tmdbOn;

  static String normalize(String input) {
    var u = input.trim();
    if (u.startsWith('stremio://')) u = 'https://${u.substring(10)}';
    if (!u.startsWith('http')) u = 'https://$u';
    u = u.replaceFirst(RegExp(r'/configure/?$'), '');
    if (!u.endsWith('/manifest.json')) u = '${u.replaceFirst(RegExp(r'/+$'), '')}/manifest.json';
    return u;
  }

  static bool isAdultRepo(String text) => isAdultMetadataText(text);

  static bool isAnimeIdentifier(String text) {
    final low = text.toLowerCase();
    return low.contains('anime') || low.contains('donghua') || RegExp(r'\bhentai\b').hasMatch(low);
  }

  static Future<Addon> install(String input) async {
    final given = normalizeRepoUrl(input);
    if (given.startsWith('http') && RegExp(r'\.json(\?|#|$)').hasMatch(given)) {
      Object? j;
      String? text;
      try {
        text = await fetchText(given, timeout: const Duration(seconds: 20));
        j = json.decode(text);
      } catch (e) {
        if (!given.endsWith('/manifest.json')) {
          throw e is HttpError && (e.status == 404 || e.status == 410)
              ? "That link is gone (404): the file was deleted or moved."
              : "Couldn't read that link. Check it (a repo.json, or an addon's manifest.json).";
        }
      }
      if (isPluginRepo(j)) return _installPlugins(given, text!);
    }
    final url = normalize(input);
    final Map<String, dynamic> j;
    try {
      j = await StremioSource.manifest(url);
    } catch (_) {
      throw "Couldn't read that addon. Check the link (it ends in manifest.json).";
    }
    final a = Addon.fromManifest(url, j);
    if ((j['behaviorHints'] is Map) && (j['behaviorHints'] as Map)['configurationRequired'] == true) {
      throw '${a.name} needs setting up first: open its configure page, then paste the link it gives you.';
    }
    if (!a.streams && !a.subtitles && !a.metadata && a.addonCatalogs.isEmpty) {
      throw "${a.name} doesn't offer catalogs, details, streams or subtitles, so it has nothing to add here.";
    }
    final l = [...list.value];
    final i = l.indexWhere((x) => x.manifestUrl == url || x.id == a.id);
    if (i >= 0) {
      l[i] = a.copyWith(enabled: l[i].enabled);
    } else if (a.catalogs.isNotEmpty) {
      final t = l.indexWhere((x) => x.manifestUrl == Addon.tmdb.manifestUrl);
      l.insert(t < 0 ? l.length : t, a);
    } else {
      l.add(a);
    }
    _save(l);
    return a;
  }

  static Future<Addon> _installPlugins(String url, String text) async {
    final PluginRepoInfo info;
    try {
      info = await PluginRepos.install(url, text: text);
    } on FormatException catch (e) {
      throw e.message;
    }
    final l = [...list.value];
    final i = l.indexWhere((x) => x.manifestUrl == url);
    final a = Addon.ofPlugins(
      info,
      browse: i >= 0 ? l[i].browse : null,
    );
    if (i >= 0) {
      l[i] = a.copyWith(enabled: l[i].enabled);
    } else if (a.catalogs.isNotEmpty) {
      final t = l.indexWhere((x) => x.manifestUrl == Addon.tmdb.manifestUrl);
      l.insert(t < 0 ? l.length : t, a);
    } else {
      l.add(a);
    }
    _save(l);
    return a;
  }

  static void setCatalogsOff(Addon a, List<String> off) {
    final l = [...list.value];
    final i = l.indexWhere((x) => x.manifestUrl == a.manifestUrl);
    if (i < 0) return;
    l[i] = l[i].copyWith(catalogsOff: off);
    _save(l);
  }

  static Future<void> setBrowse(Addon a, List<String> on) async {
    final info = await PluginRepos.local(a.manifestUrl) ?? await PluginRepos.install(a.manifestUrl);
    final l = [...list.value];
    final i = l.indexWhere((x) => x.manifestUrl == a.manifestUrl);
    if (i < 0) return;
    l[i] = Addon.ofPlugins(
      info,
      browse: on,
    ).copyWith(enabled: l[i].enabled);
    _save(l);
  }

  static void remove(Addon a) {
    final s = a.source;
    if (!s.actions.remove) return setEnabled(a, false);
    unawaited(s.forget());
    _save([for (final x in list.value) if (x.manifestUrl != a.manifestUrl) x]);
  }
  static void setEnabled(Addon a, bool on) => _save([for (final x in list.value) x.manifestUrl == a.manifestUrl ? x.copyWith(enabled: on) : x]);

  static void move(Addon a, int by) {
    final l = [...list.value];
    final i = l.indexWhere((x) => x.manifestUrl == a.manifestUrl);
    final j = i + by;
    if (i < 0 || j < 0 || j >= l.length) return;
    l.insert(j, l.removeAt(i));
    _save(l);
  }

  static Future<AddonTarget> target(Media m, {int? season, int? episode, Anime? anime}) async {
    if (m.isAddon && anime == null) return MetaAddons.target(m, season: season, episode: episode);
    if (anime != null) {
      return _animeTarget(anime, anime.isMovie ? null : episode ?? 1);
    }
    final imdb = await ImdbNumbers.imdbOf(m.id, tv: m.isTv);
    final at = m.isTv ? await _imdbNumbers(m.id, imdb, season, episode) : null;
    return AddonTarget(
      type: m.isTv ? 'series' : 'movie',
      imdb: imdb,
      tmdb: m.id,
      season: season,
      episode: episode,
      imdbSeason: at?.$1,
      imdbEpisode: at?.$2,
      title: m.title,
      year: int.tryParse(m.year ?? ''),
    );
  }

  static Future<(int, int)?> _imdbNumbers(int? tmdb, String? imdb, int? season, int? episode) async =>
      tmdb == null || imdb == null || season == null || episode == null ? null : await ImdbNumbers.of(tmdb, season, episode, imdb: imdb);

  /// Kitsu counts as AniList; IMDb's numbers are TheTVDB's (TMDB's when unknown). What can't be found is left out, never guessed.
  static Future<AddonTarget> _animeTarget(Anime a, int? episode) async {
    final x = await AnimeExtras.of(a.id);
    final spot = await AnimeTmdb.find(a, episode ?? 1).timeout(const Duration(seconds: 10), onTimeout: () => null);
    final tv = !a.isMovie;
    final meta = spot == null ? null : await getTmdbMetadata('${spot.tmdbId}', tv);
    final imdb = meta?.imdbId ?? (spot == null ? null : await ImdbNumbers.imdbOf(spot.tmdbId, tv: tv)) ?? x.imdbId;
    final e = episode == null ? null : x.episodes[episode];
    final tvdb = (e?.tvdbSeason ?? 0) > 0 && e?.tvdbEpisode != null;
    return AddonTarget(
      type: tv ? 'series' : 'movie',
      anime: true,
      anilist: a,
      imdb: imdb,
      kitsu: x.kitsuId,
      tmdb: spot?.tmdbId,
      episode: episode,
      absolute: e?.absolute,
      imdbSeason: tvdb ? e!.tvdbSeason : spot?.season,
      imdbEpisode: tvdb ? e!.tvdbEpisode : spot?.episode,
      tmdbSeason: spot?.season,
      tmdbEpisode: spot?.episode,
      title: meta != null && meta.title.isNotEmpty ? meta.title : a.title,
      year: meta?.year ?? a.year,
    );
  }

  /// Re-looked up per episode: the season an anime's or TMDB show's episode is in elsewhere differs by episode.
  static Future<AddonTarget> episodeOf(AddonTarget t, int? season, int? episode) async {
    if (t.anilist != null) return _animeTarget(t.anilist!, episode);
    final at = t.raw == null && t.isSeriesType ? await _imdbNumbers(t.tmdb, t.imdb, season, episode) : null;
    return t.withEpisode(season, episode, imdbNumbers: at);
  }

  static Future<AddonStreams?> streams(Addon a, AddonTarget t, {void Function(List<AddonStream> soFar)? onSome}) =>
      a.source.streams(t, onSome: onSome);

  static Future<List<SubtitleTrack>> subtitles(AddonTarget t, {String? filename, int? size}) async {
    final extra = [
      if (size != null && size > 0) 'videoSize=$size',
      if (filename != null && filename.isNotEmpty) 'filename=${Uri.encodeComponent(filename)}',
    ].join('&');
    final all = await Future.wait([
      for (final a in subtitleAddons)
        () async {
          final id = t.idFor(a.subtitlePrefixes);
          if (id == null || !t.typeOk(a.subtitleTypes)) return const <SubtitleTrack>[];
          try {
            final r = await netClient
                .get(Uri.parse('${a.base}/subtitles/${t.type}/$id${extra.isEmpty ? '' : '/$extra'}.json'), headers: {'User-Agent': stremioAddonUserAgent, 'Accept': 'application/json'})
                .timeout(const Duration(seconds: 15));
            if (r.statusCode != 200) return const <SubtitleTrack>[];
            final j = json.decode(utf8.decode(r.bodyBytes));
            final subs = j is Map ? (j['subtitles'] as List?) ?? const [] : const [];
            return [
              for (final (i, s) in subs.whereType<Map>().indexed)
                if ('${s['url'] ?? ''}'.startsWith('http'))
                  subtitleTrack(
                    'addon-${a.id}-$i',
                    a.name,
                    '${s['lang'] ?? 'eng'}',
                    '${s['url']}',
                    format: RegExp(r'\.(vtt|ass|ssa)(\?|$)').firstMatch('${s['url']}')?.group(1) ?? 'srt',
                  ),
            ];
          } catch (_) {
            return const <SubtitleTrack>[];
          }
        }(),
    ]);
    return [for (final l in all) ...l];
  }

  static StreamSource sourceOf(AddonPick p) {
    final s = p.stream.toSource();
    if (s.headers.isNotEmpty) {
      StreamProxy.instance.useHeaders(s.url, s.headers);
      for (final q in s.qualities) {
        StreamProxy.instance.useHeaders(q.url, s.headers);
      }
    }
    return s;
  }
}
