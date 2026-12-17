import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/player/sources_page.dart';
import 'package:vyse_tv/widgets/hero_carousel.dart';
import 'package:vyse_tv/widgets/tv.dart';

import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  final myListButton = find.byWidgetPredicate((w) => w is TvIconButton && w.label.contains('My List'));
  final playButton = find.byWidgetPredicate((w) => w is TvButton && w.label == 'Play');
  bool on(WidgetTester t, Finder f) => Bed.nodeOf(t, f).hasPrimaryFocus;
  List<Media> slides(WidgetTester t) => t.widget<HeroCarousel>(find.byType(HeroCarousel)).items;
  bool inSpotlight(WidgetTester t) => t.getSize(find.byType(HeroCarousel)).height == OnScreens.current.size.height;

  testWidgets('the spotlight opened by idling on the hero’s My List puts the remote on Play: Right then OK plays the slide shown, My List untouched', (t) async {
    await Bed.pumpShell(t);
    expect(find.byType(HeroCarousel), findsOneWidget);
    await Bed.focus(t, myListButton);
    expect(on(t, myListButton), isTrue, reason: 'the remote rests on the hero’s +');
    final saved = MyList.saved.value;

    await t.pump(const Duration(seconds: 11));
    await Bed.settle(t, rounds: 4);
    expect(inSpotlight(t), isTrue, reason: '10 s idle at the top opens the spotlight');
    expect(on(t, playButton), isTrue, reason: 'the spotlight moves the remote to Play');
    expect(find.text('←'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget, reason: 'the hints name what OK does');
    expect(find.text('  play'), findsOneWidget);
    expect(find.text('  more'), findsOneWidget);
    for (final s in ['  browse', '  play', '  more', '←', 'OK', '↓']) {
      expect(t.widget<Text>(find.text(s)).style!.fontSize, greaterThanOrEqualTo(12), reason: '"$s" is legible from the sofa');
    }
    await Bed.picture(t, 'tv_spotlight/1_on_play');

    await Bed.right(t);
    await Bed.settle(t, rounds: 4);
    expect(inSpotlight(t), isTrue);
    final shown = slides(t)[1];
    expect(find.text(shown.title), findsWidgets, reason: 'Right browses to the next slide');
    expect(on(t, playButton), isTrue, reason: 'browsing keeps the remote on Play');

    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(MyList.saved.value, saved, reason: 'OK in the spotlight never toggles My List');
    expect(find.byType(SourcesPage), findsOneWidget, reason: 'OK plays');
    expect(t.widget<SourcesPage>(find.byType(SourcesPage)).media.key, shown.key, reason: 'the slide shown, not the one + was on');
    await Bed.back(t);
    await Bed.settle(t, rounds: 4);
  }, variant: tv);

  testWidgets('Up from the hero’s My List into the spotlight lands on Play too', (t) async {
    await Bed.pumpShell(t);
    await Bed.focus(t, myListButton);
    final saved = MyList.saved.value;
    await Bed.up(t);
    await Bed.settle(t, rounds: 4);
    expect(inSpotlight(t), isTrue);
    expect(on(t, playButton), isTrue);
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    expect(inSpotlight(t), isFalse, reason: 'Down leaves the spotlight');
    expect(MyList.saved.value, saved);
  }, variant: tv);
}
