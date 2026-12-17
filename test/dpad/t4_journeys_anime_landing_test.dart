import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/screens/details/details_page.dart';

import 'bed/fake_anilist.dart' show fakeAniList;
import 'harness.dart';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('an anime with a very long overview lands on Play, in view, with the title on the screen', (t) async {
    // One Piece's AniList description runs to several paragraphs; uncapped it pushed Play below the screen.
    final long = List.filled(
      8,
      'Gol D. Roger was known as the Pirate King, the strongest and most infamous being to have sailed the Grand Line. '
      'His capture and execution by the World Government brought a change throughout the world.<br><br>',
    ).join();
    final was = Bed.http.route;
    Bed.http.route = (method, uri) {
      if (uri.host != 'graphql.anilist.co') return was(method, uri);
      final data = fakeAniList();
      final inner = data['data']! as Map<String, Object?>;
      inner['Media'] = {...inner['Media']! as Map<String, Object?>, 'format': 'TV', 'episodes': 24, 'status': 'RELEASING', 'description': long};
      return FakeReply.json(data);
    };
    addTearDown(() => Bed.http.route = was);
    final anime = Anime.fromMedia(Bed.catalogue[81]);
    final details = await AniList.details(anime.id);
    expect(details.description.length, greaterThan(1000), reason: 'the page gets the long overview');

    await Bed.pumpShell(t);
    await Bed.push(t, AnimeDetailsPage(anime: anime));
    await Bed.settle(t, rounds: 4);
    await Bed.picture(t, 'anime_landing/long_overview');

    expect(Bed.focused(), contains("'Play'"), reason: 'first focus is Play');
    expect(Bed.focusInView(), isTrue, reason: 'Play is on the screen, not below it');
    final screen = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
    final title = find.text(details.title).hitTestable();
    expect(title, findsWidgets, reason: 'the title is drawn and not covered');
    final r = t.getRect(title.first);
    expect(r.top >= screen.top && r.bottom <= screen.bottom, isTrue, reason: 'the title is on the screen ($r in $screen)');
  }, variant: tv);
}
