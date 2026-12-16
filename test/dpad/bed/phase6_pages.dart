import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/widgets/common.dart';

import '../harness.dart';

typedef Opener = Future<void> Function(WidgetTester t);

Future<void> pressOn(WidgetTester t, Finder control) async {
  await Bed.dpadMode(t);
  await Bed.focus(t, control);
  await Bed.ok(t);
  await Bed.settle(t, rounds: 4);
}

Future<void> _section(WidgetTester t, String id) async {
  await Bed.pumpShell(t);
  await Bed.openSection(t, id);
  await Bed.settle(t, rounds: 5);
}

final Map<String, Opener> phase6Pages = {
  'Anime': (t) => _section(t, 'anime'),
  'Anime, the filters': (t) async {
    await _section(t, 'anime');
    await pressOn(t, find.widgetWithText(Pressable, 'Filters'));
  },
  'Downloads': (t) => _section(t, 'downloads'),
};
