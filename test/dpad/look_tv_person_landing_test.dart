import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/details/person_page.dart';

import 'bed/fake_tmdb.dart' show shortBioPerson;
import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

String _name(String what) => 'majors/shared/${_shot}_$what';

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a Person page starts on Read more with the name in view, not on Back; Down reaches Known for; Back still leaves', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.push(t, const PersonPage(id: 500, name: 'Mara Ellison', profilePath: '/f500.jpg'));
    await Bed.realIo(t, until: () => find.text('Known for').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 6);
    expect(Bed.focused(), isNot(contains("'Back'")), reason: 'one OK on landing must not leave the page');
    expect(Bed.focused(), contains('Read more'), reason: 'a long biography’s Read more is where the page starts');
    expect(Bed.focusInView(), isTrue);
    final name = t.getRect(find.text('Mara Ellison').first);
    expect(name.top, greaterThanOrEqualTo(0), reason: 'the name is on screen at landing: $name');
    expect(name.bottom, lessThanOrEqualTo(540), reason: 'the name is on screen at landing: $name');
    final page = t.state<ScrollableState>(find.descendant(of: find.byType(PersonPage), matching: find.byType(Scrollable)).first).position;
    expect(page.pixels, 0, reason: 'the page stays at its top on landing');
    for (final dead in ['IMDb', 'Instagram', 'Share']) {
      expect(find.text(dead), findsNothing, reason: '$dead opens nothing on a TV');
    }
    await Bed.picture(t, _name('5_person_landing'));
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    expect(Bed.focused(), contains('Known for'), reason: 'Down from Read more reaches Known for');
    expect(Bed.focusInView(), isTrue);
    await Bed.picture(t, _name('5c_person_down_to_known_for'));
    await Bed.back(t);
    expect(find.byType(PersonPage), findsNothing, reason: 'Back leaves the page');
  }, variant: tv);

  testWidgets('a Person page with a short biography starts on Known for, with the name still on screen', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.push(t, const PersonPage(id: shortBioPerson, name: 'Clara Voss', profilePath: '/f571.jpg'));
    await Bed.realIo(t, until: () => find.text('Known for').evaluate().isNotEmpty);
    await Bed.settle(t, rounds: 6);
    await Bed.picture(t, _name('5d_person_short_bio_landing'));
    expect(find.text('Read more'), findsNothing, reason: 'the biography is short');
    expect(Bed.focused(), contains('Known for'), reason: 'without Read more the page starts on Known for');
    expect(Bed.focusInView(), isTrue, reason: 'the first card is fully in view');
    final name = t.getRect(find.text('Clara Voss').first);
    final card = FocusManager.instance.primaryFocus!.rect;
    debugPrint('short bio landing: name $name, card $card');
    expect(name.top, greaterThanOrEqualTo(0), reason: 'the name is on screen at landing: $name');
    expect(name.bottom, lessThanOrEqualTo(540));
    expect(card.bottom, lessThanOrEqualTo(540));
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    await Bed.picture(t, _name('5e_person_short_bio_down'));
    await Bed.back(t);
    expect(find.byType(PersonPage), findsNothing, reason: 'Back leaves the page');
  }, variant: tv);

}
