import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/audiobooks/audiobook_player.dart';
import 'package:vyse_tv/data/playback/intro_db.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/dpad/dpad_seek.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/music/music_player_page.dart';
import 'package:vyse_tv/widgets/audiobook_widgets.dart' show ActiveMiniPlayer, BookMiniBar, TvNowPlaying;
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/music_widgets.dart' show MiniPlayer;

import 'bed/phase7_pages.dart' show startMusic, startBook, quiet;
import 'bed/phase8_pages.dart' show openSettings;
import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('the upscaler: applied again with nothing changed, mpv is told nothing; a change is one write, never an empty list first', (t) async {
    final player = pz.Player();
    final fx = pz.PictureEffects(player);
    Bed.videoCalls.clear();
    List<String> shaders() => [for (final c in Bed.videoCalls) if (c.contains('glsl-shaders')) c];
    await t.runAsync(() => fx.apply(upscaler: pz.Upscaler.byId('nvscaler'), ambient: false));
    expect(shaders(), hasLength(1), reason: '${Bed.videoCalls}');
    expect(shaders().single, allOf(contains('glsl-shaders, set'), contains('NVScaler.glsl')));
    // an audio track is changed; mpv says the picture's size again; the page applies again
    await t.runAsync(() => fx.apply(upscaler: pz.Upscaler.byId('nvscaler'), ambient: false, videoAspect: 16 / 9));
    await t.runAsync(() => fx.apply(upscaler: pz.Upscaler.byId('nvscaler'), ambient: false, videoAspect: 16 / 9));
    expect(shaders(), hasLength(1),
        reason: 'nothing changed, so nothing is sent (on Android each change of the list moved the picture between two renderers: it shook)');
    await t.runAsync(() => fx.apply(upscaler: pz.Upscaler.byId('artcnn'), ambient: false));
    expect(shaders(), hasLength(2));
    expect(shaders().last, contains('glsl-shaders, set'), reason: 'from one upscaler to another in one write: the list is never empty on the way');
    expect(shaders().where((c) => c.contains('clr')), isEmpty);
    await t.runAsync(() => fx.apply(upscaler: pz.Upscaler.off, ambient: false));
    expect(shaders().last, contains('glsl-shaders, clr'), reason: 'off empties it');
    await t.runAsync(() => player.dispose());
  }, variant: tv);

  testWidgets('Settings > Playback > Skip buttons: each kind is on or off by itself with OK; one turned off is not offered', (t) async {
    AppSettings.skipButtonsOff.set('');
    addTearDown(() => AppSettings.skipButtonsOff.set(''));
    await openSettings(t, 'Playback', part: 'Episodes');
    expect(find.text('Skip buttons'), findsOneWidget);
    Finder chip(String name) => find.ancestor(of: find.text(name), matching: find.byType(Pressable)).first;
    await Bed.dpadMode(t);
    await Bed.focus(t, chip('Recap'));
    await Bed.ok(t);
    expect(AppSettings.skipButtonsOff.value, 'recap');
    expect(skipOffered(SegmentKind.recap), isFalse, reason: 'Skip recap is not offered');
    expect(skipOffered(SegmentKind.intro), isTrue);
    expect(skipOffered(SegmentKind.credits), isTrue);
    await Bed.focus(t, chip('Credits'));
    await Bed.ok(t);
    expect(AppSettings.skipButtonsOff.value, 'recap,credits');
    await Bed.focus(t, chip('Recap'));
    await Bed.ok(t);
    expect(AppSettings.skipButtonsOff.value, 'credits', reason: 'and back on');
    expect(skipOffered(SegmentKind.recap), isTrue);
  }, variant: tv);

  testWidgets('on a TV, Music shows the song playing at its top; OK on it opens the full player, with the seek bar and no volume', (t) async {
    await Bed.pumpShell(t);
    await startMusic(t);
    await Bed.openSection(t, 'music');
    await Bed.settle(t, rounds: 4);
    final bar = find.descendant(of: find.byType(TvNowPlaying), matching: find.byType(MiniPlayer));
    expect(bar, findsOneWidget, reason: 'the song playing, at the top of Music');
    expect(find.byType(ActiveMiniPlayer), findsNothing, reason: 'and still no bar floating over every page');
    await Bed.focus(t, find.descendant(of: bar, matching: find.byType(Pressable)).first);
    await Bed.ok(t);
    expect(find.byType(MusicPlayerPage), findsOneWidget, reason: 'OK opens the full player: the cover and the seek bar');
    expect(find.byType(DpadSeekStop), findsWidgets, reason: 'a seek bar the remote can use');
    expect(find.byWidgetPredicate((w) => w.runtimeType.toString() == '_Volume'), findsNothing, reason: 'the remote sets a TV’s volume');
    await Bed.back(t);
    expect(find.byType(MusicPlayerPage), findsNothing);
    await t.pumpWidget(const SizedBox());
    await quiet(t);
  }, variant: tv);

  testWidgets('a song started while a book plays: the book lets go of its stream, keeps its place, and play picks it up at that second', (t) async {
    await Bed.pumpShell(t);
    await startBook(t);
    expect(AudiobookPlayer.instance.book, isNotNull);
    Bed.audioCalls.clear();
    await startMusic(t);
    await Bed.settle(t, rounds: 2);
    final book = [for (final c in Bed.audioCalls) if (c.startsWith('mpv_audio_player_2 ')) c];
    expect(book.where((c) => c.contains('[stop]')), isNotEmpty,
        reason: 'stopped, not just paused: a paused stream goes on downloading ahead, and on a TV the song that had just started stuttered ($book)');
    expect(AudiobookPlayer.instance.book, isNotNull, reason: 'the book keeps its place in its bar and on its page');
    expect(AudiobookPlayer.instance.playing, isFalse);
    await Bed.openSection(t, 'audiobooks');
    await Bed.settle(t, rounds: 3);
    expect(find.descendant(of: find.byType(TvNowPlaying), matching: find.byType(BookMiniBar)), findsOneWidget, reason: 'on a TV the book shows at the top of Audiobooks');
    await AudiobookPlayer.instance.seek(const Duration(minutes: 3));
    expect(AudiobookPlayer.instance.position.value, const Duration(minutes: 3));
    Bed.audioCalls.clear();
    // (not waited for: the bed's audio engine never says a file has loaded)
    AudiobookPlayer.instance.toggle().ignore();
    await Bed.settle(t, rounds: 2);
    final again = [for (final c in Bed.audioCalls) if (c.startsWith('mpv_audio_player_2 ')) c];
    expect(again.where((c) => c.contains('name: start') && c.contains('180')), isNotEmpty, reason: 'play opens it again at the second it was at ($again)');
    expect(again.where((c) => c.contains('loadfile')), isNotEmpty);
    await t.pumpWidget(const SizedBox());
    await quiet(t);
  }, variant: tv);
}
