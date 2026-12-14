// An anime from the Anime section, played from a Stremio addon with a remote: OK on an episode
// opens its sources, OK on one plays it, the next episode is asked of the same addon, and both
// its place and its source are there to carry on from. The addon knows Kitsu's ids only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/last_source.dart';
import 'package:vyse_tv/mpv/mpv.dart' show Player;
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/screens/player/sources_page.dart';

import 'harness.dart';

const _anime = Anime(id: 9101, romaji: 'Yoru no Fune', english: 'Night Ferry', format: 'TV', status: 'FINISHED', episodes: 12);
const _lost = Anime(id: 9102, romaji: 'Dare mo Shiranai', english: 'Nobody Knows', format: 'TV', status: 'FINISHED', episodes: 12);

FakeReply? _route(String method, Uri uri) {
  if (uri.host == 'api.ani.zip') {
    return uri.queryParameters['anilist_id'] == '${_anime.id}'
        ? FakeReply.json({
            'mappings': {'kitsu_id': 31, 'themoviedb_id': '4100'},
            'episodes': {
              for (var n = 1; n <= 12; n++) '$n': {'absoluteEpisodeNumber': n, 'seasonNumber': 1, 'episodeNumber': n, 'title': {'en': 'Crossing $n'}},
            },
          })
        : FakeReply.notFound;
  }
  if (uri.host == 'ferry.test') {
    return FakeReply.json({
      'streams': [
        {'url': 'https://files.test${uri.path}.mkv', 'name': 'Ferry 1080p', 'description': 'Night Ferry 1080p'},
      ],
    });
  }
  if (uri.host == 'files.test') return const FakeReply(206, [0, 0, 0, 0], type: 'video/x-matroska');
  return null;
}

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.android, route: _route));
  final tv = OnScreens(const [Screens.tv]);

  Future<void> start(WidgetTester t) async {
    TvDetectionService.debugReset();
    await t.runAsync(() => TvDetectionService.getInstance(forceTv: true));
    PlayerEngine.debugOffered = true;
    Player.debugExoOnAnyPlatform = true;
    Bed.exoCalls.clear();
    final saved = WatchProgress.entries.value;
    Addons.list.value = [
      const Addon(manifestUrl: 'https://ferry.test/manifest.json', id: 'ferry', name: 'Ferry', streams: true, streamTypes: ['movie', 'series'], streamPrefixes: ['kitsu']),
    ];
    addTearDown(() {
      TvDetectionService.debugReset();
      PlayerEngine.debugOffered = null;
      Player.debugExoOnAnyPlatform = false;
      Addons.list.value = const [];
      AppSettings.lastSources.set('{}');
      WatchProgress.entries.value = saved;
    });
    await Bed.pumpShell(t);
  }

  Future<void> open(WidgetTester t, Anime a, int episode, {bool again = false}) async {
    openAnimePlayer(t.element(find.byType(Navigator).last), a, episode: episode, again: again).ignore();
    await Bed.settle(t, rounds: 8);
  }

  testWidgets('an episode plays from an addon, the next one too, and it carries on from there', (t) async {
    await start(t);
    await open(t, _anime, 3);
    expect(find.byType(SourcesPage), findsOneWidget, reason: 'its sources first, as for a show');
    expect(Bed.http.seen, contains('GET https://ferry.test/stream/series/kitsu:31:3.json'));

    await t.tap(find.textContaining('Night Ferry 1080p').first);
    await Bed.settle(t, rounds: 6);
    expect(t.widget<PlayerPage>(find.byType(PlayerPage)).episode?.number, 3);
    List<String> opens() => [for (final c in Bed.exoCalls) if (c.startsWith('open ')) c];
    expect(opens().single, contains('kitsu:31:3'));
    await Bed.exoProperty(t, 'paused-for-cache', false);
    await Bed.exoProperty(t, 'duration', 1440.0);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
    await Bed.exoProperty(t, 'time-pos', 400.0);
    await t.pump(const Duration(milliseconds: 100));

    await Bed.closePlayer(t);
    await Bed.back(t);
    expect(WatchProgress.resumeSeconds(_anime.media, season: 0, episode: 3), closeTo(400, 10), reason: 'where it was left');

    // picked up again: from the source it played from, where it was
    Bed.exoCalls.clear();
    expect(LastSource.of(_anime.media)?.addonId, 'ferry');
    await open(t, _anime, 3, again: true);
    expect(find.byType(PlayerPage), findsOneWidget, reason: 'the same source plays without asking');
    expect(opens().single, contains('kitsu:31:3'));
    await Bed.exoProperty(t, 'duration', 1440.0);

    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await Bed.settle(t, rounds: 6);
    expect(t.widget<PlayerPage>(find.byType(PlayerPage)).anime?.anime.id, _anime.id);
    expect(Bed.http.seen, contains('GET https://ferry.test/stream/series/kitsu:31:4.json'));
    expect(opens().last, contains('kitsu:31:4'), reason: 'the next episode, from the same addon');
    await Bed.closePlayer(t);
    await t.pump(const Duration(seconds: 12));
  }, variant: tv);

  testWidgets('a title no database knows says there are no sources', (t) async {
    await start(t);
    await open(t, _lost, 1);
    await t.pump(const Duration(seconds: 12));
    await Bed.settle(t, rounds: 4);
    expect(find.byType(SourcesPage), findsOneWidget);
    expect(find.text('No sources'), findsOneWidget);
    expect(Bed.http.seen.where((r) => r.contains('ferry.test/stream') && !r.contains('kitsu:31')), isEmpty);
    expect(t.takeException(), isNull);
    await Bed.back(t);
    await t.pump(const Duration(seconds: 12));
  }, variant: tv);
}
