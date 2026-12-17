import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/screens/details/person_page.dart';
import 'package:vyse_tv/widgets/common.dart' show SkeletonBox;

import 'harness.dart';

/// `--dart-define=SHOT=before` names the pictures as the look before the change.
const _shot = String.fromEnvironment('SHOT', defaultValue: 'after');

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await Bed.withContent();
  });

  // (each screen its own person, whose details take five seconds on the test's clock)
  final screens = [Screens.tv, Screens.laptop, Screens.desktop, Screens.phone];
  setUp(() => Bed.http.delay = (uri) => uri.path.contains('/person/90') ? const Duration(seconds: 5) : Duration.zero);
  tearDown(() => Bed.http.delay = null);

  for (final screen in screens) {
    final id = 9001 + screens.indexOf(screen);
    testWidgets("a Person page still loading: its placeholders fit the width and don't overflow", (t) async {
      final tv = screen == Screens.tv;
      debugDefaultTargetPlatformOverride = Screens.android.contains(screen) ? TargetPlatform.android : TargetPlatform.windows;
      TvDetectionService.debugReset();
      await t.runAsync(() => TvDetectionService.getInstance(forceTv: tv));
      addTearDown(TvDetectionService.debugReset);

      final bad = await Bed.overflows(() async {
        await Bed.pumpShell(t);
        await Bed.push(t, PersonPage(id: id, name: 'Nadia Quell', profilePath: '/f$id.jpg'));
        await Bed.settle(t, rounds: 4);
        expect(find.byType(PersonPage), findsOneWidget);
        expect(find.byType(SkeletonBox), findsWidgets, reason: 'the page is still loading');
        await Bed.picture(t, 'leftovers/person_loading/$_shot');
      });
      expect(bad, isEmpty, reason: 'overflows while loading on ${screen.tag}');
      // (lets the details arrive, so no timer outlives the test)
      await t.pump(const Duration(seconds: 6));
      await Bed.settle(t, rounds: 4);
    }, variant: OnScreens([screen]));
  }
}
