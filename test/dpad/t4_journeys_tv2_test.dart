import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/playback/intro_db.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/widgets/common.dart';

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
}
