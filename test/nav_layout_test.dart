import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/nav_sections.dart';
import 'package:vyse_tv/data/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    AppSettings.navOrder.value = '';
    AppSettings.navOff.value = '';
  });

  test("a saved navbar that names a section this version doesn't have still loads", () {
    AppSettings.navOrder.value = 'shorts,search,home';
    AppSettings.navOff.value = 'shorts,discover';
    final all = [for (final s in NavLayout.all) s.id];
    expect(all, isNot(contains('shorts')));
    expect(all.indexOf('search'), lessThan(all.indexOf('home')), reason: 'the rest of the saved order holds');
    expect(all.toSet(), hasLength(all.length));
    final visible = [for (final s in NavLayout.visible) s.id];
    expect(visible, isNot(contains('discover')));
    expect(visible, containsAll(['search', 'home', 'movies', 'tv']));
    expect(NavLayout.shows('shorts'), isFalse);
  });
}
