import 'package:flutter/services.dart';
import 'package:flutter/material.dart' show ExcludeFocus, FocusManager, FocusNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/player_engine.dart';
import 'package:vyse_tv/data/sources/source_utils.dart';
import 'package:vyse_tv/dpad/input_mode_tracker.dart';
import 'package:vyse_tv/mpv/mpv.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/player/player_chrome.dart' show PlayerDock, TvDock;
import 'package:vyse_tv/screens/player/player_episodes.dart';
import 'package:vyse_tv/screens/player/player_menus.dart' show PlayerPanel;
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/widgets/common.dart' show Pressable;

import 'bed/fake_anilist.dart' show fakeAniList;
import 'harness.dart';

/// (a TV has its own dock)
bool _controlsUp(WidgetTester t) => !t
    .widget<ExcludeFocus>(find.ancestor(of: find.byWidgetPredicate((w) => w is PlayerDock || w is TvDock), matching: find.byType(ExcludeFocus)).first)
    .excluding;
bool _onPicture() => FocusManager.instance.primaryFocus?.debugLabel == 'player';
bool _panelOpen(WidgetTester t) => t.widget<PlayerPanel>(find.byType(PlayerPanel)).open;

/// Lets the controls time out (they hide four seconds after the last key).
Future<void> _idle(WidgetTester t) async {
  await t.pump(const Duration(seconds: 5));
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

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

    /// The engine passes the position on at most four times a second by the real clock.
    Future<void> reach(WidgetTester t, double seconds) async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 260)));
      await Bed.exoProperty(t, 'time-pos', seconds);
      await t.pump(const Duration(milliseconds: 100));
    }

    /// No credits from TheIntroDB, so the last 4% (from 23:02) counts as them.
    Future<void> playAt(WidgetTester t, double seconds) async {
      Bed.exoCalls.clear();
      await Bed.openPlayer(t, series: true);
      expect(opens(), 1);
      await Bed.exoProperty(t, 'duration', 1440.0);
      final show = t.widget<PlayerPage>(find.byType(PlayerPage)).media.id;
      for (var i = 0; i < 20 && !Bed.http.seen.any((u) => u.contains('/tv/$show/season/1')); i++) {
        await Bed.settle(t, rounds: 1);
      }
      expect(Bed.http.seen.where((u) => u.contains('/tv/$show/season/1')), isNotEmpty);
      await Bed.settle(t, rounds: 2);
      await reach(t, seconds);
    }

    Future<void> dismiss(WidgetTester t) async {
      card()!.onDismiss();
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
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
      await Bed.ok(t);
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

    // Thundernerd/Bijou#121: focus rests on the picture while the card wears the ring, and Up reaches its Dismiss.
    group('Up reaches the card\'s Dismiss', () {
      FocusNode dismissNode(WidgetTester t) => Bed.nodeOf(t, find.byWidgetPredicate((w) => w is Pressable && w.tooltip == 'Dismiss').last);
      bool onDismiss(WidgetTester t) => dismissNode(t).hasPrimaryFocus;
      int seeks() => Bed.exoCalls.where((c) => c.startsWith('seek ')).length;

      /// Over the credits (no countdown), the controls away, a remote in hand.
      Future<void> creditsCard(WidgetTester t) async {
        await playAt(t, 1400);
        await _idle(t);
        await Bed.dpadMode(t);
        expect(card(), isNotNull);
        expect(_onPicture(), isTrue);
        expect(_controlsUp(t), isFalse);
        expect(card()!.lit, isTrue, reason: 'the card wears the ring while focus is on the picture');
      }

      testWidgets('over the credits: Up goes to Dismiss, and the controls stay away', (t) async {
        await playAt(t, 1400);
        await _idle(t);
        expect(InputModeTracker.currentMode, InputMode.keyboard, reason: 'a TV is in D-pad mode from the start (no Bed.dpadMode here)');
        expect(card()!.lit, isTrue);
        await Bed.up(t);
        expect(onDismiss(t), isTrue, reason: 'the first Up of the episode already reaches it');
        await Bed.left(t);
        expect(_onPicture(), isTrue);
        expect(card()!.lit, isTrue);
        await Bed.up(t);
        expect(onDismiss(t), isTrue);
        expect(_controlsUp(t), isFalse, reason: 'Up no longer brings the scrubber up while the card shows');
        expect(card()!.lit, isFalse, reason: 'the ring is on Dismiss now, not on the card');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('at the end, with the countdown running: Up goes to Dismiss', (t) async {
        await creditsCard(t);
        await theEnd(t);
        expect(card()!.auto, isTrue);
        await Bed.up(t);
        expect(onDismiss(t), isTrue);
        expect(_controlsUp(t), isFalse);
        expect(find.textContaining('Playing in'), findsOneWidget, reason: 'the countdown goes on');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('OK on Dismiss over the credits puts the card away and focus back on the picture; it still comes at the end', (t) async {
        await creditsCard(t);
        await Bed.up(t);
        await Bed.ok(t);
        expect(card(), isNull);
        expect(_onPicture(), isTrue);
        expect(opens(), 1, reason: 'Dismiss, not Play');
        await reach(t, 1410);
        expect(card(), isNull, reason: 'put away: it stays away over the credits');
        await theEnd(t);
        expect(card()?.auto, isTrue, reason: 'and still comes at the end, with its countdown');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('OK on Dismiss at the end: nothing plays next', (t) async {
        await creditsCard(t);
        await theEnd(t);
        await Bed.up(t);
        await Bed.ok(t);
        expect(card(), isNull);
        expect(_onPicture() || find.byType(PlayerPage).evaluate().isEmpty, isTrue);
        await t.pump(const Duration(seconds: 10));
        await Bed.settle(t, rounds: 4);
        expect(opens(), 1, reason: 'put away at the end: the next episode does not play');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('Left, Down and Back on Dismiss each go back to the picture, where the card is lit again; Back does not leave', (t) async {
        await creditsCard(t);
        for (final (name, key) in [('Left', LogicalKeyboardKey.arrowLeft), ('Down', LogicalKeyboardKey.arrowDown), ('Back', LogicalKeyboardKey.escape)]) {
          await Bed.up(t);
          expect(onDismiss(t), isTrue);
          await t.sendKeyEvent(key);
          await Bed.settle(t, rounds: 2);
          expect(_onPicture(), isTrue, reason: '$name on Dismiss: back on the picture');
          expect(card()!.lit, isTrue, reason: '$name: the card wears the ring again');
          expect(_controlsUp(t), isFalse, reason: '$name: the controls stay away');
          expect(find.byType(PlayerPage), findsOneWidget, reason: '$name: still in the player');
        }
        expect(seeks(), 0, reason: 'Left on Dismiss did not seek');
        expect(opens(), 1);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('back on the picture, Up goes to Dismiss again and OK plays the next episode', (t) async {
        await creditsCard(t);
        await Bed.up(t);
        await Bed.left(t);
        await Bed.up(t);
        expect(onDismiss(t), isTrue);
        await Bed.left(t);
        expect(_onPicture(), isTrue);
        await Bed.ok(t);
        await Bed.settle(t, rounds: 4);
        expect(opens(), 2);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('no card: Up brings the controls up, as before', (t) async {
        await playAt(t, 600);
        await _idle(t);
        await Bed.dpadMode(t);
        expect(card(), isNull);
        await Bed.up(t);
        expect(_controlsUp(t), isTrue);
        expect(_onPicture(), isFalse);
        expect(Bed.focused(), isNot('nothing'), reason: 'on the controls\' first stop');
        // (the Skip intro button is never up with the card, so Up beside it still opens the controls)
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('with the card: Down still brings the controls up, and OK on the picture still plays the next episode', (t) async {
        await creditsCard(t);
        await Bed.down(t);
        expect(_controlsUp(t), isTrue);
        expect(card(), isNotNull);
        await Bed.back(t);
        expect(_onPicture(), isTrue);
        await Bed.ok(t);
        await Bed.settle(t, rounds: 4);
        expect(opens(), 2);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('on Dismiss the countdown runs out as before: the next episode plays and focus is somewhere', (t) async {
        await creditsCard(t);
        await theEnd(t);
        await Bed.up(t);
        expect(onDismiss(t), isTrue);
        await t.pump(const Duration(seconds: 10));
        await Bed.settle(t, rounds: 4);
        expect(opens(), 2);
        expect(FocusManager.instance.primaryFocus, isNotNull);
        expect(_onPicture() || Bed.focused() != 'nothing', isTrue);
        expect(t.takeException(), isNull);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('on Dismiss, a seek back before the credits takes the card away: focus goes back to the picture', (t) async {
        await creditsCard(t);
        await Bed.up(t);
        await reach(t, 600);
        await t.pump(const Duration(milliseconds: 400));
        expect(card(), isNull);
        expect(_onPicture(), isTrue, reason: 'not left on a Dismiss that is fading away');
        await Bed.up(t);
        expect(_controlsUp(t), isTrue, reason: 'no card: Up is the controls\' again');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('with a menu open over the card, Up stays in the menu', (t) async {
        await creditsCard(t);
        await t.sendKeyEvent(LogicalKeyboardKey.keyS);
        await Bed.settle(t, rounds: 3);
        expect(_panelOpen(t), isTrue);
        await Bed.up(t);
        expect(onDismiss(t), isFalse);
        expect(_panelOpen(t), isTrue);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('the controls\' four seconds do not take focus off Dismiss', (t) async {
        await creditsCard(t);
        await Bed.right(t);
        expect(_controlsUp(t), isTrue, reason: 'a seek over the credits brings the controls up');
        expect(card(), isNotNull);
        await Bed.up(t);
        expect(onDismiss(t), isTrue);
        expect(_controlsUp(t), isFalse, reason: 'and Up to Dismiss puts them away');
        await t.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
        await t.pump(const Duration(milliseconds: 300));
        expect(_controlsUp(t), isTrue, reason: 'a remote\'s own seek key, on Dismiss, brings them up again');
        expect(card(), isNotNull);
        expect(onDismiss(t), isTrue);
        await t.pump(const Duration(seconds: 5));
        expect(_controlsUp(t), isFalse);
        expect(onDismiss(t), isTrue, reason: 'else the next OK would play the episode, not put it away');
        await Bed.ok(t);
        expect(card(), isNull);
        expect(opens(), 1);
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('a held Left from Dismiss stops on the picture: its repeats do not seek', (t) async {
        await creditsCard(t);
        await Bed.up(t);
        await t.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
        for (var i = 0; i < 10; i++) {
          await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
          await t.pump(const Duration(milliseconds: 33));
        }
        await t.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
        await Bed.settle(t, rounds: 2);
        expect(_onPicture(), isTrue);
        expect(seeks(), 0, reason: 'held, it is one press: back to the picture, no seek out of the credits');
        expect(card(), isNotNull);
        await Bed.left(t);
        expect(seeks(), 1, reason: 'a new press on the picture seeks, as before');
        await Bed.closePlayer(t);
      }, variant: tv);

      testWidgets('a card gone and back within its fade, or hidden by the lock: focus never stays on a card going away', (t) async {
        await creditsCard(t);
        await reach(t, 600);
        await reach(t, 1400);
        await t.pump(const Duration(milliseconds: 400));
        expect(card(), isNotNull);
        await Bed.up(t);
        expect(onDismiss(t), isTrue, reason: 'the card on show\'s Dismiss');
        await t.sendKeyEvent(LogicalKeyboardKey.keyL);
        await t.pump(const Duration(milliseconds: 100));
        expect(onDismiss(t), isFalse, reason: 'locked: the card is going');
        await t.sendKeyEvent(LogicalKeyboardKey.keyL);
        await Bed.settle(t, rounds: 4);
        expect(t.takeException(), isNull);
        expect(FocusManager.instance.primaryFocus, isNotNull);
        expect(onDismiss(t), isFalse);
        await Bed.closePlayer(t);
      }, variant: tv);

      // Finding 66: with the controls up the card is a stop above them, as before this change.
      testWidgets('reached from the controls, Dismiss moves as before: Left to the card, Down into the controls', (t) async {
        await creditsCard(t);
        await Bed.down(t);
        expect(_controlsUp(t), isTrue);
        await Bed.up(t, times: 2); // the dock, its rail, then the card above them
        expect(Bed.focused(), contains('UpNextCard'));
        await Bed.right(t);
        expect(onDismiss(t), isTrue);
        await Bed.left(t);
        expect(Bed.focused(), contains('UpNextCard'), reason: 'Left goes back to the card, not to the picture');
        expect(_onPicture(), isFalse);
        expect(_controlsUp(t), isTrue);
        await Bed.right(t);
        expect(onDismiss(t), isTrue);
        await Bed.down(t);
        expect(_controlsUp(t), isTrue);
        expect(_onPicture(), isFalse, reason: 'Down goes into the controls, not onto the picture under them');
        expect(onDismiss(t), isFalse);
        expect(Bed.focused(), isNot(contains('UpNextCard')));
        expect(Bed.focused(), isNot('nothing'));
        expect(seeks(), 0);
        await Bed.closePlayer(t);
      }, variant: tv);
    });
  });
}
