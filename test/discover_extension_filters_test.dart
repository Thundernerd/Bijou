import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/discover.dart';
import 'package:vyse_tv/data/catalog/meta_addons.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/screens/discover/discover_page.dart';
import 'package:vyse_tv/widgets/section_chrome.dart' show VyseSearchField;
import 'package:vyse_tv/screens/home/addon_home.dart' show NoMetadata;

void main() {
  test('DiscoverCatalogGroup collapses multi-feed extensions and ranks sort feeds', () {
    const hstreamAddon = Addon(
      manifestUrl: 'https://example.com/hstream/repo.json',
      id: 'plugins.hstream',
      name: 'HStream Extension',
      streams: true,
      plugins: true,
      meta: true,
    );
    const hmAddon = Addon(
      manifestUrl: 'https://example.com/hm/repo.json',
      id: 'plugins.hm',
      name: 'HentaiMama Extension',
      streams: true,
      plugins: true,
      meta: true,
    );
    const mixedAddon = Addon(
      manifestUrl: 'https://example.com/mixed/repo.json',
      id: 'plugins.mixed',
      name: 'CineRepo',
      streams: true,
      plugins: true,
      meta: true,
    );

    final refs = [
      const CatalogRef(
        hstreamAddon,
        AddonCatalog(type: 'series', id: 'hstream/recent', name: 'HStream · Recently Uploaded', genres: ['4K', 'Comedy']),
      ),
      const CatalogRef(
        hstreamAddon,
        AddonCatalog(type: 'series', id: 'hstream/popular', name: 'HStream · Popular', genres: ['3D', '4K', 'Comedy']),
      ),
      const CatalogRef(
        hmAddon,
        AddonCatalog(type: 'series', id: 'hm/uncensored', name: 'HentaiMama · Uncensored'),
      ),
      const CatalogRef(
        hmAddon,
        AddonCatalog(type: 'series', id: 'hm/latest', name: 'HentaiMama · Latest'),
      ),
      const CatalogRef(
        mixedAddon,
        AddonCatalog(type: 'movie', id: 'kiss/pop_m', name: 'KissAsian · Popular'),
      ),
      const CatalogRef(
        mixedAddon,
        AddonCatalog(type: 'series', id: 'kiss/pop_s', name: 'KissAsian · Popular'),
      ),
    ];

    final groups = DiscoverCatalogGroup.group(refs);
    expect(groups.map((g) => g.label), equals(['HStream', 'HentaiMama', 'KissAsian']));

    // HStream: Popular ranks ahead of Recently Uploaded, no redundant self-note.
    expect(groups[0].feeds.map((f) => f.label), equals(['Popular', 'Recently Uploaded']));
    expect(groups[0].defaultCatalog.catalog.id, equals('hstream/popular'));
    expect(groups[0].note, isNull);

    // HentaiMama: Latest ranks ahead of Uncensored.
    expect(groups[1].feeds.map((f) => f.label), equals(['Latest', 'Uncensored']));

    // KissAsian: Duplicate feed names across Movie/Series are disambiguated, distinct repo note kept.
    expect(groups[2].feeds.map((f) => f.label), equals(['Popular · Movies', 'Popular · Series']));
    expect(groups[2].note, equals('CineRepo'));
  });

  testWidgets('Discover shows one pill per extension, feeds in sort bar, and genres inside Filters', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final prevAddons = Addons.list.value;
    addTearDown(() {
      Addons.list.value = prevAddons;
    });

    const extAddon = Addon(
      manifestUrl: 'https://example.com/ext/repo.json',
      id: 'plugins.ext',
      name: 'Demo Extension',
      streams: true,
      plugins: true,
      meta: true,
      catalogs: [
        AddonCatalog(type: 'series', id: 'demo/popular', name: 'Demo · Popular', genres: ['Action', 'Comedy']),
        AddonCatalog(type: 'series', id: 'demo/recent', name: 'Demo · Recently Uploaded', genres: ['Action', 'Drama']),
      ],
    );

    Addons.list.value = [
      Addon.tmdb.copyWith(enabled: false),
      extAddon,
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiscoverPage(
            catalog: CatalogRef(extAddon, extAddon.catalogs.first),
          ),
        ),
      ),
    );
    await tester.pump();

    // Feed pills sit in Row 2 (sort bar slot), genres are NOT dumped inline on Row 2.
    expect(find.text('Popular'), findsOneWidget);
    expect(find.text('Recently Uploaded'), findsOneWidget);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Comedy'), findsNothing);

    // Tapping Filters opens the extension Filter sheet/drawer containing Feed and Genres.
    await tester.tap(find.text('Filters'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Feed'), findsOneWidget);
    expect(find.text('Genres'), findsOneWidget);
    expect(find.text('Action'), findsOneWidget);
    expect(find.text('Comedy'), findsOneWidget);

    // Picking a genre inside the panel shows it as an active filter pill with badge count 1.
    await tester.tap(find.text('Comedy'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('1'), findsOneWidget);
    expect(find.text('Comedy'), findsWidgets);
  });

  testWidgets('Discover, Movies, TV Shows, and Top Rated each render an independent tab search field', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Addons.list.value = [Addon.tmdb.copyWith(enabled: true)];

    for (final tab in [
      (title: 'Discover', query: const DiscoverQuery(), catalog: null as CatalogRef?),
      (title: 'Movies', query: const DiscoverQuery(type: MediaType.movie), catalog: null as CatalogRef?),
      (title: 'TV Shows', query: const DiscoverQuery(type: MediaType.tv), catalog: null as CatalogRef?),
      (title: 'Top Rated', query: const DiscoverQuery(sort: SortBy.topRated), catalog: null as CatalogRef?),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiscoverPage(
              key: ValueKey(tab.title),
              title: tab.title,
              initial: tab.query,
              catalog: tab.catalog,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(VyseSearchField), findsOneWidget, reason: '${tab.title} must expose its own search box');

      await tester.enterText(find.byType(TextField), 'heavens');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.text('heavens'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
    }
  });

  testWidgets("an addon's 'shorts' or 'short' catalog shows under TV Shows, not under Movies", (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final type in ['shorts', 'short']) {
      Addons.list.value = [
        Addon.tmdb.copyWith(enabled: false),
        Addon(
          manifestUrl: 'https://example.com/$type/manifest.json',
          id: 'example.$type',
          name: 'Example Addon',
          meta: true,
          catalogs: [AddonCatalog(type: type, id: 'trending', name: 'Trending Shorts')],
        ),
      ];
      for (final (page, shown) in const [(MediaType.tv, true), (MediaType.movie, false)]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DiscoverPage(key: ValueKey('$type $page'), title: 'Page', initial: DiscoverQuery(type: page)),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(NoMetadata), shown ? findsNothing : findsOneWidget, reason: '$type on $page');
        expect(find.text('From Example Addon'), shown ? findsOneWidget : findsNothing, reason: '$type on $page');
        await tester.pump(const Duration(milliseconds: 400));
      }
    }
  });
}
