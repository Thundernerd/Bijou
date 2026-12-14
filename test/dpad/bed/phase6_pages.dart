// The pages of phase 6 (Anime, Downloads, Servers), each opened ready to be walked or
// photographed. Shared by the Windows and the Android files. The bed must have content
// (Bed.withContent): AniList answers and Downloads holds three downloads.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/widgets/common.dart';

import '../harness.dart';

typedef Opener = Future<void> Function(WidgetTester t);

/// Gives focus to a control and presses OK on it, as a D-pad user would have.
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
  'Servers': (t) => _section(t, 'servers'),
  'Servers, signing in to Jellyfin': (t) async {
    await _section(t, 'servers');
    await pressOn(t, find.widgetWithText(Pressable, 'Jellyfin').first);
    await Bed.realIo(t, until: () => Bed.lookedForServers); // (the box looks for servers on the local network too)
  },
};
