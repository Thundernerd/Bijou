// The three kinds of addon asked through one interface (lib/data/sources/addon_source.dart):
// a Stremio addon over a faked network, a plugin repository over faked plugins (no JS engine, no
// debug hooks), and TMDB built in. And the saved list of them read as an older version wrote it.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/addon_source.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/plugins/js_plugins.dart';
import 'package:vyse_tv/data/sources/plugins/plugin_catalogs.dart';
import 'package:vyse_tv/data/sources/source_utils.dart' show FoundStream;

const _stremioUrl = 'https://lantern.test/manifest.json';
const _repo = 'https://plugins.test/repo.json';

final _manifest = <String, dynamic>{
  'id': 'test.lantern',
  'name': 'Lantern',
  'version': '1.2.0',
  'resources': ['stream', 'catalog', 'meta'],
  'types': ['movie', 'series'],
  'idPrefixes': ['tt'],
  'catalogs': [
    {'type': 'movie', 'id': 'top', 'name': 'Top', 'extra': [{'name': 'search'}, {'name': 'skip'}]},
  ],
  'behaviorHints': {'configurable': true},
};

/// A network that answers [routes] by path (and records every request).
class _Net {
  _Net(this.routes);
  final Map<String, Object? Function()> routes;
  final asked = <Uri>[];
  late final http.Client client = MockClient((req) async {
    asked.add(req.url);
    final f = routes[req.url.path];
    if (f == null) return http.Response('nope', 404);
    final body = f();
    return body is http.Response ? body : http.Response(json.encode(body), 200);
  });
}

/// Plugins answered from memory: one repository, [plugins] on it, [hits] found, [answers] by
/// entry point.
class _Plugins implements PluginHost {
  _Plugins(this.plugins, {this.hits = const [], this.answers = const {}});
  final List<PluginEntry> plugins;
  final List<PluginHit> hits;
  final Map<String, Object? Function(Map<String, Object?> args)> answers;
  final calls = <String>[];
  final queries = <Map<String, Object?>>[];

  PluginRepoInfo get info => PluginRepoInfo(url: _repo, name: 'Test plugins', plugins: plugins);

  @override
  Future<PluginRepoInfo?> local(String repo) async => repo == _repo ? info : null;

  @override
  Future<PluginRepoInfo> install(String repo) async {
    calls.add('install $repo');
    return info;
  }

  @override
  Future<void> remove(String repo) async => calls.add('remove $repo');

  @override
  Future<List<PluginHit>> find(String repo, Map<String, Object?> query, {void Function(List<PluginHit> soFar)? onSome}) async {
    calls.add('find');
    queries.add(query);
    onSome?.call(hits.take(1).toList());
    return hits;
  }

  @override
  Future<List<PluginHit>> findFor(String repo, Map<String, Object?> query, {String? only}) async {
    calls.add('findFor $only');
    queries.add(query);
    return [for (final h in hits) if (h.plugin.id == only) h];
  }

  @override
  Future<Object?> ask(String repo, String plugin, String entry, Map<String, Object?> args) async {
    calls.add('ask $plugin $entry');
    return answers[entry]!(args);
  }
}

void main() {
  group('Stremio addon', () {
    final addon = Addon.fromManifest(_stremioUrl, _manifest);
    const film = AddonTarget(type: 'movie', imdb: 'tt0000001', title: 'Paper Lanterns', year: 2020);

    test('is asked for streams by the id it takes, and says it answered', () async {
      final net = _Net({
        '/stream/movie/tt0000001.json': () => {
          'streams': [
            {'url': 'https://cdn.test/a.mkv', 'name': 'Lantern\n1080p', 'title': 'Paper.Lanterns.2020.1080p.WEB-DL.mkv'},
            {'nothing': 'playable'},
          ],
        },
      });
      final health = <AddonHealth>[];
      final source = StremioSource(addon, client: net.client, health: health.add);
      final got = (await source.streams(film))!;
      expect(got.streams.single.url, 'https://cdn.test/a.mkv');
      expect(got.streams.single.addon, same(addon));
      expect(got.streams.single.quality, '1080p');
      expect(health, [AddonHealth.ok]);
      expect(net.asked.single.toString(), 'https://lantern.test/stream/movie/tt0000001.json');
    });

    test('is not asked for what it does not cover', () async {
      final net = _Net({});
      final source = StremioSource(addon, client: net.client);
      expect(await source.streams(const AddonTarget(type: 'movie', tmdb: 12, title: 'No IMDb id')), isNull);
      expect(await source.streams(const AddonTarget(type: 'channel', imdb: 'tt0000001')), isNull);
      expect(net.asked, isEmpty);
    });

    test('a failure is thrown, and it is marked unreachable', () async {
      final health = <AddonHealth>[];
      final source = StremioSource(addon, client: _Net({}).client, health: health.add);
      await expectLater(source.streams(film), throwsA(isA<StateError>()));
      expect(health, [AddonHealth.unreachable]);
    });

    test('a catalog page and a title\'s details are read from their Stremio addresses', () async {
      final net = _Net({
        '/catalog/movie/top/search=blue%20hour&skip=20.json': () => {
          'metas': [{'id': 'tt1', 'name': 'Blue Hour', 'type': 'movie'}],
        },
        '/meta/series/tt2:1:1.json': () => {'meta': {'id': 'tt2', 'name': 'Show'}},
      });
      final source = StremioSource(addon, client: net.client);
      final page = await source.catalogPage(addon.catalogs.single, search: 'blue hour', skip: 20) as Map;
      expect(((page['metas'] as List).single as Map)['name'], 'Blue Hour');
      final meta = await source.meta('series', 'tt2:1:1') as Map;
      expect((meta['meta'] as Map)['name'], 'Show');
    });

    test('is read again from its manifest, and may be configured, picked from and removed', () async {
      final net = _Net({'/manifest.json': () => {..._manifest, 'version': '1.3.0'}});
      final source = StremioSource(addon, client: net.client);
      expect((await source.reread()).version, '1.3.0');
      final can = source.actions;
      expect(can.configure, 'https://lantern.test/configure');
      expect(can.remove, isTrue);
      expect(can.remote, isTrue);
      expect(can.pick, CatalogPicker.rows);
      expect(can.log, isFalse);
      expect(source.homeRows, same(AppSettings.homeAddonRows));
    });

    test('names episodes as IMDb counts them, and lists its catalogs together on Discover', () {
      final source = StremioSource(addon, client: _Net({}).client);
      const ep = AddonTarget(type: 'series', imdb: 'tt9', tmdb: 9, season: 1, episode: 25, imdbSeason: 2, imdbEpisode: 1);
      expect(source.linkNumbers(ep), (2, 1));
      final g = source.catalogGroup(addon.catalogs.single);
      expect(g, (key: '$_stremioUrl|addon', label: 'Lantern', feed: 'Top'));
    });
  });

  group('Plugin repository', () {
    const alpha = PluginEntry(
      id: 'alpha',
      name: 'Alpha',
      url: 'alpha.js',
      details: true,
      catalogs: [PluginCatalog(id: 'top', name: 'Top')],
    );
    const beta = PluginEntry(id: 'beta', name: 'Beta', url: 'beta.js');
    final addon = Addon.ofPlugins(const PluginRepoInfo(url: _repo, name: 'Test plugins', plugins: [alpha, beta]));
    final hits = [
      PluginHit(alpha, const FoundStream(url: 'https://a.test/1.m3u8', quality: '1080p', server: 'Fast', type: 'hls')),
      PluginHit(beta, const FoundStream(url: 'https://b.test/2.mp4')),
    ];

    setUp(PluginCatalogs.debugReset);

    test('every plugin is asked for a title by name, and its finds come as they are found', () async {
      final plugins = _Plugins([alpha, beta], hits: hits);
      final source = PluginRepoSource(addon, host: plugins);
      final soFar = <int>[];
      final got = (await source.streams(
        const AddonTarget(type: 'movie', title: 'Paper Lanterns', year: 2020),
        onSome: (l) => soFar.add(l.length),
      ))!;
      expect(plugins.calls, ['find']);
      expect(plugins.queries.single, containsPair('title', 'Paper Lanterns'));
      expect(plugins.queries.single, containsPair('type', 'movie'));
      expect(soFar, [1]);
      expect([for (final s in got.streams) s.name], ['Alpha', 'Beta']);
      expect(got.streams.first.hls, isTrue);
      expect(got.streams.first.description, '1080p · Fast');
      expect(got.torrents, 0);
    });

    test('one of its own titles is asked of its plugin alone, by its own id', () async {
      final plugins = _Plugins([alpha, beta], hits: hits);
      final source = PluginRepoSource(addon, host: plugins);
      final got = (await source.streams(AddonTarget(type: 'movie', raw: PluginCatalogs.wrap(_repo, 'alpha', 'own-1'), title: 'X')))!;
      expect(plugins.calls, ['findFor alpha']);
      expect(plugins.queries.single, containsPair('ownId', 'own-1'));
      expect(got.streams.single.name, 'Alpha');
    });

    test('a title with no name, or an episode without its numbers, is not asked for', () async {
      final plugins = _Plugins([alpha, beta], hits: hits);
      final source = PluginRepoSource(addon, host: plugins);
      expect(await source.streams(const AddonTarget(type: 'movie')), isNull);
      expect(await source.streams(const AddonTarget(type: 'series', title: 'Show', season: 1)), isNull);
      expect(plugins.calls, isEmpty);
    });

    test('its catalogs page through their plugin, the titles made its own', () async {
      final asked = <Map<String, Object?>>[];
      final plugins = _Plugins([alpha, beta], answers: {
        '__scraperCatalog': (args) {
          asked.add(args);
          return args['pageToken'] == null
              ? {'metas': [{'id': 'm1', 'name': 'One', 'type': 'movie'}], 'next': 'p2'}
              : {'metas': [{'id': 'm2', 'name': 'Two', 'type': 'tv'}]};
        },
      });
      final source = PluginRepoSource(addon, host: plugins);
      final catalog = addon.catalogs.single;
      expect(catalog.id, 'alpha/top');
      final first = await source.catalogPage(catalog) as Map;
      final one = (first['metas'] as List).single as Map;
      expect(one['id'], PluginCatalogs.wrap(_repo, 'alpha', 'm1'));
      final second = await source.catalogPage(catalog, skip: 1) as Map;
      final two = (second['metas'] as List).single as Map;
      expect(two['id'], PluginCatalogs.wrap(_repo, 'alpha', 'm2'));
      expect(two['type'], 'series');
      expect(asked.last['pageToken'], 'p2');
      expect(plugins.calls, ['ask alpha __scraperCatalog', 'ask alpha __scraperCatalog']);
    });

    test("a title's details come from its plugin, its episodes made its own", () async {
      final plugins = _Plugins([alpha, beta], answers: {
        '__scraperMeta': (args) => {
          'meta': {
            'id': args['id'],
            'name': 'Show',
            'poster': 'https://a.test/p.jpg',
            'videos': [{'season': 1, 'episode': 1}],
          },
        },
      });
      final source = PluginRepoSource(addon, host: plugins);
      final id = PluginCatalogs.wrap(_repo, 'alpha', 's1');
      final meta = (await source.meta('series', id) as Map)['meta'] as Map;
      expect(meta['id'], id);
      expect(meta['background'], 'https://a.test/p.jpg');
      expect(((meta['videos'] as List).single as Map)['id'], PluginCatalogs.wrap(_repo, 'alpha', 's1:1:1'));
      // (a plugin that gives no details, or a title not its own: none)
      expect((await source.meta('series', PluginCatalogs.wrap(_repo, 'beta', 'x')) as Map)['meta'], isNull);
      expect((await source.meta('series', 'tt1') as Map)['meta'], isNull);
    });

    test('is read again from its repository, keeping the plugins you browse; removed, its scripts go', () async {
      final plugins = _Plugins([alpha, beta]);
      final mine = Addon.ofPlugins(plugins.info, browse: const []);
      final source = PluginRepoSource(mine, host: plugins);
      final again = await source.reread();
      expect(again.browse, isEmpty);
      expect(again.catalogs, isEmpty);
      await source.forget();
      expect(plugins.calls, ['install $_repo', 'remove $_repo']);
    });

    test('what you may do with it, and how it names episodes and groups its catalogs', () {
      final source = PluginRepoSource(addon, host: _Plugins(const []));
      final can = source.actions;
      expect(can.configure, isNull);
      expect(can.remove, isTrue);
      expect(can.remote, isTrue);
      expect(can.pick, CatalogPicker.plugins);
      expect(can.log, isTrue);
      expect(source.homeRows, same(AppSettings.homePluginRows));
      // (a show from TMDB: by TMDB's numbers, as the plugins were asked; an addon's title: IMDb's)
      const fromTmdb = AddonTarget(type: 'series', tmdb: 9, season: 1, episode: 25, imdbSeason: 2, imdbEpisode: 1);
      expect(source.linkNumbers(fromTmdb), (1, 25));
      const fromAddon = AddonTarget(type: 'series', raw: 'tt9', season: 1, episode: 25, imdbSeason: 2, imdbEpisode: 1);
      expect(source.linkNumbers(fromAddon), (2, 1));
      expect(
        source.catalogGroup(addon.catalogs.single),
        (key: '$_repo|plugin:alpha', label: 'Alpha', feed: 'Top'),
      );
    });
  });

  group('TMDB, built in', () {
    const source = TmdbSource(Addon.tmdb);

    test('has no streams, catalogs or details to ask for', () async {
      expect(await source.streams(const AddonTarget(type: 'movie', imdb: 'tt1', title: 'X')), isNull);
      expect(await source.catalogPage(const AddonCatalog(type: 'movie', id: 'x', name: 'X')), {'metas': []});
      expect(await source.meta('movie', 'tt1'), {'meta': null});
      expect(await source.reread(), same(Addon.tmdb));
    });

    test('is turned off, never removed; its rows are always on Home', () {
      final can = source.actions;
      expect(can.remove, isFalse);
      expect(can.remote, isFalse);
      expect(can.configure, isNull);
      expect(can.pick, isNull);
      expect(source.homeRows, isNull);
    });
  });

  test('an addon list saved by an earlier version reads as before, each addon of its kind', () {
    // (Settings' saved list, a backup, the phone and LAN sync all carry this JSON)
    const saved = '''[
      {"url": "https://lantern.test/manifest.json", "id": "test.lantern", "name": "Lantern", "version": "1.2.0",
       "description": "", "streams": true, "subtitles": false, "configurable": true, "st": ["movie"], "sp": ["tt"],
       "ut": [], "up": [], "on": true, "cat": [{"t": "movie", "i": "top", "n": "Top", "s": true}], "meta": true,
       "mt": ["movie"], "cf": ["movie/top"]},
      {"url": "https://plugins.test/repo.json", "id": "plugins.abc", "name": "Test plugins", "version": "",
       "description": "2 plugins: Alpha, Beta", "streams": true, "subtitles": false, "configurable": false,
       "st": ["movie", "series"], "sp": [], "ut": [], "up": [], "on": false, "cat": [], "pl": true, "pb": ["alpha"]},
      {"url": "builtin:tmdb", "id": "vyse.tmdb", "name": "TMDB", "version": "", "description": "", "streams": false,
       "subtitles": false, "configurable": false, "st": [], "sp": [], "ut": [], "up": [], "on": false, "cat": [],
       "meta": true, "mt": ["movie", "series"]}
    ]''';
    final raw = (json.decode(saved) as List).cast<Map<String, dynamic>>();
    final read = [for (final j in raw) Addon.fromJson(j)!];
    expect([for (final a in read) a.source.runtimeType], [StremioSource, PluginRepoSource, TmdbSource]);
    // written again, it is what was saved
    for (final (i, a) in read.indexed) {
      expect(a.toJson(), raw[i], reason: a.name);
    }
    final withTmdb = Addons.withBuiltIns(read);
    expect(withTmdb.last.source, isA<TmdbSource>());
    expect(withTmdb.last.enabled, isFalse);
  });
}
