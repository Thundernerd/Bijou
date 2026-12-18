import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/data/settings_catalogue.dart';
import 'package:vyse_tv/data/trackers/tracker_hub.dart';
import 'package:vyse_tv/screens/profile/settings/catalogue_rows.dart';

final film = Media.fromJson({'id': 1, 'title': 'A Film', 'release_date': '2020-01-01'}, tv: false);
final show = Media.fromJson({'id': 2, 'name': 'A Show', 'first_air_date': '2021-01-01'}, tv: true);

/// Plays [m] to [pct] percent of a 100-minute film (or episode S1E[ep]).
void playTo(Media m, int pct, {int? ep}) => WatchProgress.record(
  m,
  position: Duration(minutes: pct),
  duration: const Duration(minutes: 100),
  season: ep == null ? null : 1,
  episode: ep,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.initialize();
    AppSettings.watchedAt.value = AppSettings.watchedAt.fallback;
    WatchProgress.entries.value = const [];
  });

  group('when a title counts as watched', () {
    test('by default at 95%, as before the setting', () {
      expect(AppSettings.watchedAt.value, 95);
      expect(WatchProgress.finishedAt, .95);
      expect(TrackerHub.finishedPct, closeTo(95, 1e-9));
      playTo(film, 90);
      expect(WatchProgress.find(film)!.finished, isFalse);
      expect(WatchProgress.continueWatching.map((e) => e.media.key), [film.key]);
      playTo(film, 95);
      expect(WatchProgress.find(film)!.finished, isTrue);
      expect(WatchProgress.continueWatching, isEmpty);
    });

    test('follows the setting: at 85%, a film played to 90% is watched and off Continue watching', () {
      AppSettings.watchedAt.value = 85;
      expect(WatchProgress.finishedAt, .85);
      expect(TrackerHub.finishedPct, closeTo(85, 1e-9));
      playTo(film, 84);
      expect(WatchProgress.find(film)!.finished, isFalse);
      playTo(film, 90);
      expect(WatchProgress.find(film)!.finished, isTrue);
      expect(WatchProgress.isSeen(film), isTrue);
      expect(WatchProgress.continueWatching, isEmpty);
      expect(WatchProgress.resumeSeconds(film), 0, reason: 'a watched film starts again from the top');
    });

    test('episodes get their tick at the chosen point', () {
      AppSettings.watchedAt.value = 80;
      playTo(show, 82, ep: 1);
      playTo(show, 60, ep: 2);
      final e = WatchProgress.find(show)!;
      expect(e.seen('S1E1'), isTrue);
      expect(e.seen('S1E2'), isFalse);
      expect(e.episodesFinished, 1);
    });

    test('a higher point takes a tick back that only a lower one gave', () {
      AppSettings.watchedAt.value = 70;
      playTo(film, 75);
      expect(WatchProgress.isSeen(film), isTrue);
      AppSettings.watchedAt.value = 95;
      expect(WatchProgress.isSeen(film), isFalse);
      expect(WatchProgress.find(film)!.inContinue, isTrue);
    });

    test('a value out of range reads as 95%', () {
      AppSettings.watchedAt.value = 12;
      expect(WatchProgress.finishedAt, .95);
      AppSettings.watchedAt.value = 140;
      expect(WatchProgress.finishedAt, .95);
    });

    test('changing it tells everything watching the history to look again', () async {
      await WatchProgress.initialize(); // starts following the setting
      playTo(film, 90);
      var told = 0;
      void listener() => told++;
      WatchProgress.entries.addListener(listener);
      AppSettings.watchedAt.set(85);
      WatchProgress.entries.removeListener(listener);
      expect(told, 1);
      expect(WatchProgress.find(film)!.finished, isTrue);
    });
  });

  group('the setting', () {
    test('is kept on the device (per profile) and read back', () async {
      AppSettings.watchedAt.set(80);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('play.watchedAt'), 80);

      AppSettings.watchedAt.value = 95; // as if the app started again
      await AppSettings.initialize();
      expect(AppSettings.watchedAt.value, 80);

      await prefs.remove('play.watchedAt'); // another profile, never set
      AppSettings.reload();
      expect(AppSettings.watchedAt.value, 95);
    });

    test('travels with the synced settings and is reset to 95%', () {
      expect(AppSettings.synced, contains(AppSettings.watchedAt));
      AppSettings.watchedAt.set(75);
      AppSettings.resetPreferences();
      expect(AppSettings.watchedAt.value, 95);
    });

    test('is in the Playback catalogue with the six choices', () {
      expect(SettingsCatalogue.all, contains(SettingsCatalogue.watchedAt));
      expect(SettingsCatalogue.watchedAt.options, [70, 75, 80, 85, 90, 95]);
    });

    testWidgets('draws its six choices in the Settings row, and a pick changes it', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Material(child: SingleChildScrollView(child: CatalogueRow(SettingsCatalogue.watchedAt))),
        ),
      );
      expect(find.text('Counts as watched at'), findsOneWidget);
      expect(find.text('A film or an episode is marked watched once you are 95% of the way through'), findsOneWidget);
      for (final p in AppSettings.watchedAtChoices) {
        expect(find.text('$p%'), findsOneWidget);
      }
      await t.tap(find.text('85%'));
      await t.pumpAndSettle();
      expect(AppSettings.watchedAt.value, 85);
      expect(find.text('A film or an episode is marked watched once you are 85% of the way through'), findsOneWidget);
    });
  });
}
