import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/anime/anime_sources.dart';
import 'package:vyse_tv/data/anime/anilist.dart' show Anime;
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/manga/sites/site_list.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/film_sources/source_settings.dart';
import 'package:vyse_tv/data/sources/plugins/js_plugins.dart';
import 'package:vyse_tv/data/sources/plugins/plugin_index.dart';
import 'package:vyse_tv/screens/manga/manga_page.dart';
import 'package:vyse_tv/screens/profile/plugin_index_page.dart';


class _TestHttpOverrides extends HttpOverrides {}

class _TempPaths extends PathProviderPlatform {
  _TempPaths(this.dir);
  final String dir;

  @override
  Future<String?> getTemporaryPath() async => dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
  @override
  Future<String?> getApplicationCachePath() async => dir;
  @override
  Future<String?> getDownloadsPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('User Sources Only mode (Issue #5)', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.initialize();
      AppSettings.userSourcesOnly.set(false);
    });

    tearDown(() {
      AppSettings.userSourcesOnly.set(false);
    });

    test('hides built-in film, anime, manga, and knaben sources while unwrapping vyse://plugin links', () async {
      expect(normalizeRepoUrl('vyse://plugin?repo=https%3A%2F%2Fexample.com%2Frepo.json'), 'https://example.com/repo.json');
      expect(normalizeRepoUrl('vysetv://plugin?url=https://github.com/user/my-repo'), 'https://raw.githubusercontent.com/user/my-repo/HEAD/repo.json');

      expect(activeFilmSources(), isNotEmpty);
      expect(animeServersFor(const Anime(id: 1, romaji: 'Test')), isNotEmpty);
      expect(MangaSites.active, isNotEmpty);

      Addons.list.value = [
        ...Addon.builtIns,
        const Addon(
          manifestUrl: 'https://user-addon.test/manifest.json',
          id: 'user.addon.test',
          name: 'Custom Addon',
          version: '1.0',
          streams: true,
        ),
      ];
      expect(Addons.streamAddons.any((a) => a.manifestUrl == Addon.knaben.manifestUrl), isTrue);

      AppSettings.userSourcesOnly.set(true);

      expect(activeFilmSources(), isEmpty);
      expect(animeServersFor(const Anime(id: 1, romaji: 'Test')), isEmpty);
      expect(MangaSites.active, isEmpty);
      expect(Addons.streamAddons.any((a) => a.manifestUrl == Addon.knaben.manifestUrl), isFalse);
      expect(Addons.streamAddons.any((a) => a.manifestUrl == 'https://user-addon.test/manifest.json'), isTrue);
    });

    test('installs pure addon_catalog Stremio manifests cleanly', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        SharedPreferences.setMockInitialValues({});
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        try {
          server.listen((req) async {
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.write(json.encode({
              'id': 'community.stremio.stremio-addons-dot-net',
              'version': '1.0.1',
              'name': 'stremio-addons.net',
              'description': 'Community Stremio Addons catalog.',
              'types': ['movie', 'series', 'channel', 'tv'],
              'resources': ['addon_catalog'],
              'catalogs': [],
              'addonCatalogs': [
                {'type': 'all', 'id': 'stremio-addons.net', 'name': 'stremio-addons.net'},
              ],
            }));
            await req.response.close();
          });

          final installed = await Addons.install('http://127.0.0.1:${server.port}/manifest.json');
          expect(installed.name, 'stremio-addons.net');
          expect(installed.addonCatalogs, hasLength(1));
          expect(Addons.list.value.any((a) => a.id == 'community.stremio.stremio-addons-dot-net'), isTrue);
        } finally {
          await server.close(force: true);
        }
      }, _TestHttpOverrides());
    });

    testWidgets('MangaPage home tab renders cleanly without sliver layout errors', (t) async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.initialize();
      final errors = <String>[];
      final prev = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d.exceptionAsString());
      try {
        await t.pumpWidget(const MaterialApp(home: Scaffold(body: MangaPage())));
        await t.pump(const Duration(milliseconds: 100));
        expect(find.text('Manga'), findsOneWidget);
        expect(find.text('Sources'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(seconds: 21));
        expect(errors, isEmpty);
      } finally {
        FlutterError.onError = prev;
      }
    });

    testWidgets('PluginIndex loads server index and shows search bar', (t) async {
      final tmp = Directory.systemTemp.createTempSync('vysetv_idx_server_');
      final prevPaths = PathProviderPlatform.instance;
      final prevOverrides = HttpOverrides.current;
      PathProviderPlatform.instance = _TempPaths(tmp.path);
      PluginIndex.debugDir = tmp;
      PluginIndex.debugReset();
      HttpOverrides.global = _TestHttpOverrides();
      HttpServer? server;
      try {
        server = await t.runAsync(() async {
          final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
          s.listen((req) async {
            req.response.statusCode = 200;
            req.response.headers.contentType = ContentType.json;
            req.response.headers.set(HttpHeaders.connectionHeader, 'close');
            req.response.write(json.encode({
              'repos': [
                {
                  'url': 'https://example.com/demo/manifest.json',
                  'name': 'Demo Anime Extension',
                  'kind': 'scrapers',
                  'types': ['anime', 'series'],
                  'languages': ['en'],
                  'plugins': 1,
                },
                {
                  'url': 'https://example.com/shorts/manifest.json',
                  'name': 'Demo Shorts Repo',
                  'kind': 'scrapers',
                  'types': ['shorts'],
                  'languages': ['en'],
                  'plugins': 1,
                },
              ],
            }));
            await req.response.close();
          });
          return s;
        });
        PluginIndex.debugUrl = 'http://127.0.0.1:${server!.port}/index.json';
        await t.pumpWidget(const MaterialApp(home: PluginIndexPage()));
        for (var i = 0; i < 20 && find.text('Demo Anime Extension').evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await t.pump();
        }
        expect(find.text('Search plugins, sites, languages'), findsOneWidget);
        expect(find.text('Demo Anime Extension'), findsOneWidget);
        await t.enterText(find.byType(TextField), 'shorts');
        await t.pump();
        expect(find.text('Demo Shorts Repo'), findsOneWidget);
        expect(find.text('Demo Anime Extension'), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(seconds: 21));
      } finally {
        PluginIndex.debugReset();
        PluginIndex.debugUrl = null;
        PluginIndex.debugDir = null;
        PathProviderPlatform.instance = prevPaths;
        HttpOverrides.global = prevOverrides;
        if (server != null) await t.runAsync(() => server!.close(force: true));
        try {
          tmp.deleteSync(recursive: true);
        } catch (_) {}
      }
    });
  });
}
