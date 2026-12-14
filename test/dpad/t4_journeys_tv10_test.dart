// The tenth round from testers' TVs (2026-11-21). docs/dpad/PLAN.md note 99 has the round.
//
// 3. "The anime section, people are having issues scrolling down on their remote to get to
//    episodes."
// 5. "On skip buttons on playback in profile, whether Credits is ( ✅ or X'd ) an onscreen pop up
//    to the bottom right will display asking to play next episode. [While X'd that popup
//    shouldn't be showing up at all.] Auto next episode (when toggled on) Will play the next
//    episode, but it skips early before the entire episode finishes"
//
// (4, Media3 listing fewer subtitles than mpv, was not reproduced: see the note.)
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/sources/source_utils.dart';
import 'package:vyse_tv/mpv/mpv.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/player/player_episodes.dart';
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/widgets/common.dart' show Pressable;

import 'bed/fake_anilist.dart' show fakeAniList;
import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  // ── 3. an anime's episodes ──

  testWidgets('an anime: Down from Play reaches the Episodes tab, the episode\'s Play and its mark, and Up comes back', (t) async {
    final was = Bed.http.route;
    Bed.http.route = (method, uri) {
      if (uri.host != 'graphql.anilist.co') return was(method, uri);
      final data = fakeAniList();
      final inner = data['data']! as Map<String, Object?>;
      inner['Media'] = {...inner['Media']! as Map<String, Object?>, 'format': 'TV', 'episodes': 13, 'status': 'FINISHED'};
      return FakeReply.json(data);
    };
    addTearDown(() => Bed.http.route = was);
    await Bed.pumpShell(t);
    await Bed.push(t, AnimeDetailsPage(anime: Anime.fromMedia(Bed.catalogue[81])));
    await Bed.settle(t, rounds: 4);
    if (!Bed.focused().contains("'Play'")) await Bed.focus(t, find.ancestor(of: find.text('Play'), matching: find.byType(Pressable)).first);

    await Bed.down(t);
    expect(Bed.focused(), contains("_SectionTab in _MeasureSize 'Episodes'"));
    await Bed.down(t);
    expect(Bed.focused(), contains("'Play E1'"), reason: 'the episode lies under the tabs, although its buttons are at its right');
    expect(Bed.focusInView(), isTrue);
    await Bed.picture(t, 'tv10/anime_episode');
    await Bed.down(t);
    expect(Bed.focused(), contains('_MarkEpisode'));
    await Bed.down(t);
    expect(Bed.focused(), contains('_SeasonMarks'));
    expect(Bed.focusInView(), isTrue);

    await Bed.up(t);
    expect(Bed.focused(), contains('_MarkEpisode'));
    await Bed.up(t);
    expect(Bed.focused(), contains("'Play E1'"));
    await Bed.right(t);
    await Bed.settle(t, rounds: 2);
    expect(Bed.focused(), contains("'Play E2'"), reason: 'Left and Right on it still change the episode');
    await Bed.up(t);
    expect(Bed.focused(), contains("'Episodes'"), reason: 'and Up goes back to the tabs');
  }, variant: tv);

  // ── 5. the next episode, over the credits and at the end ──

  group('the next episode', () {
    late FakeRoute route;
    setUp(() {
      PlayerEngine.debugOffered = true;
      Player.debugExoOnAnyPlatform = true;
      AppSettings.playerEngine.set('');
      Bed.streams = [
        FoundStream(url: 'http://files.test/episode.mkv', type: 'mkv'),
      ];
      route = Bed.http.route;
      Bed.http.route = (method, uri) {
        if (uri.host == 'addon.test' && uri.path.startsWith('/stream/series/')) {
          return FakeReply.json({
            'streams': [
              {'url': 'https://files.test/next.mkv'},
            ],
          });
        }
        if (uri.host == 'files.test') return const FakeReply(206, [0, 0, 0, 0], type: 'video/x-matroska');
        return route(method, uri);
      };
    });
    tearDown(() {
      PlayerEngine.debugOffered = null;
      Player.debugExoOnAnyPlatform = false;
      AppSettings.playerEngine.set('');
      AppSettings.skipButtonsOff.set('');
      AppSettings.autoNext.set(true);
      Bed.streams = null;
      Bed.http.route = route;
    });

    int opens() => Bed.exoCalls.where((c) => c.startsWith('open ')).length;
    UpNextCard? card() => find.byType(UpNextCard).evaluate().isEmpty ? null : find.byType(UpNextCard).evaluate().single.widget as UpNextCard;

    /// The video says where it is. (The engine passes that on at most four times a second, by
    /// a real clock: so a real quarter of a second goes by first.)
    Future<void> reach(WidgetTester t, double seconds) async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
      await Bed.exoProperty(t, 'time-pos', seconds);
      await t.pump(const Duration(milliseconds: 100));
    }

    /// Episode 1 open, 24 minutes long, playing at [at] seconds (no credits from TheIntroDB: the
    /// last 4%, from 23:02, counts as them).
    Future<void> playAt(WidgetTester t, double seconds) async {
      Bed.exoCalls.clear();
      await Bed.openPlayer(t, series: true);
      expect(opens(), 1);
      await Bed.exoProperty(t, 'duration', 1440.0);
      // the next episode is looked up as the episode starts (its season, from TMDB)
      final show = t.widget<PlayerPage>(find.byType(PlayerPage)).media.id;
      for (var i = 0; i < 20 && !Bed.http.seen.any((u) => u.contains('/tv/$show/season/1')); i++) {
        await Bed.settle(t, rounds: 1);
      }
      expect(Bed.http.seen.where((u) => u.contains('/tv/$show/season/1')), isNotEmpty);
      // (a playing video reports where it is many times a second; the card is looked for each time)
      await Bed.settle(t, rounds: 2);
      await reach(t, seconds);
    }

    /// Its Dismiss (×), as a pointer would press it.
    Future<void> dismiss(WidgetTester t) async {
      card()!.onDismiss();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400)); // (it slides away)
    }

    Future<void> theEnd(WidgetTester t) async {
      await reach(t, 1439.9);
      await Bed.exoProperty(t, 'eof-reached', true);
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('Credits on, Auto next on: over the credits it is offered, not played; it plays once the episode has ended', (t) async {
      await playAt(t, 1400);
      expect(card(), isNotNull, reason: 'over the credits, as their skip button');
      expect(card()!.auto, isFalse);
      expect(find.text('Play next'), findsOneWidget);
      await t.pump(const Duration(seconds: 8));
      expect(opens(), 1, reason: 'nothing plays by itself before the end: the credits are the episode\'s too');
      await theEnd(t);
      expect(card()!.auto, isTrue, reason: 'the end: the countdown starts');
      expect(find.text('Playing in 10'), findsOneWidget, reason: 'ten seconds to react (three was too quick)');
      await t.pump(const Duration(seconds: 5));
      expect(opens(), 1, reason: 'still waiting halfway');
      expect(find.text('Playing in 5'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await Bed.settle(t, rounds: 4);
      expect(opens(), 2, reason: 'and the next episode plays');
      await Bed.closePlayer(t);
    }, variant: tv);

    testWidgets('Credits off: nothing over the credits; Auto next still plays the next one at the end', (t) async {
      AppSettings.skipButtonsOff.set('credits');
      await playAt(t, 1400);
      expect(card(), isNull, reason: 'Credits off: the credits play with nothing over them');
      await t.pump(const Duration(seconds: 5));
      expect(card(), isNull);
      await theEnd(t);
      expect(card()?.auto, isTrue);
      await t.pump(const Duration(seconds: 10));
      await Bed.settle(t, rounds: 4);
      expect(opens(), 2);
      await Bed.closePlayer(t);
    }, variant: tv);

    testWidgets('Credits off and Auto next off: nothing over the credits and nothing at the end', (t) async {
      AppSettings.skipButtonsOff.set('credits');
      AppSettings.autoNext.set(false);
      await playAt(t, 1400);
      expect(card(), isNull);
      await theEnd(t);
      expect(card(), isNull, reason: 'no popup at all');
      await t.pump(const Duration(seconds: 6));
      expect(opens(), 1);
      await Bed.closePlayer(t);
    }, variant: tv);

    testWidgets('Credits on and Auto next off: offered over the credits, and it waits for you at the end', (t) async {
      AppSettings.autoNext.set(false);
      await playAt(t, 1400);
      expect(card()?.auto, isFalse);
      await theEnd(t);
      expect(card()?.auto, isFalse, reason: 'no countdown without Auto next');
      await t.pump(const Duration(seconds: 6));
      expect(opens(), 1);
      await Bed.ok(t); // OK on the picture takes what it offers
      await Bed.settle(t, rounds: 4);
      expect(opens(), 2);
      await Bed.closePlayer(t);
    }, variant: tv);

    testWidgets('put away over the credits, it still comes at the end with Auto next on; seeking back before the credits offers it again', (t) async {
      await playAt(t, 1400);
      expect(card(), isNotNull);
      await dismiss(t);
      expect(card(), isNull);
      await reach(t, 1410);
      expect(card(), isNull, reason: 'put away: it stays away over the credits');
      await reach(t, 600);
      expect(card(), isNull);
      await reach(t, 1400);
      expect(card()?.auto, isFalse, reason: 'back before the credits, and there again: offered again');
      await dismiss(t);
      await theEnd(t);
      expect(card()?.auto, isTrue, reason: 'Auto next is for the end, whatever was put away over the credits');
      await dismiss(t);
      await t.pump(const Duration(seconds: 5));
      expect(card(), isNull);
      expect(opens(), 1, reason: 'put away at the end too: nothing plays');
      await Bed.closePlayer(t);
    }, variant: tv);
  });
}
