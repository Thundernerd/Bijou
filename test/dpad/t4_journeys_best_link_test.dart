import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/sources/source_utils.dart';
import 'package:vyse_tv/screens/player/player_page.dart';

import 'harness.dart';

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows));
  final laptop = OnScreens([Screens.laptop]);

  setUp(() {
    AppSettings.autoSourceSwap.set(true);
    Bed.streams = const [
      FoundStream(url: 'http://files.test/big.mkv', quality: '4K'),
      FoundStream(url: 'http://files.test/mid.mkv', quality: '1080p'),
      FoundStream(url: 'http://files.test/small.mkv', quality: '720p'),
    ];
    Bed.videoCalls.clear();
  });
  tearDown(() {
    Bed.streams = null;
    AppSettings.autoSourceSwap.set(AppSettings.autoSourceSwap.fallback);
  });

  /// The links mpv was asked to open, oldest first.
  List<String> opened() => [
    for (final c in Bed.videoCalls)
      if (c.startsWith('command') && c.contains('loadfile')) RegExp(r'files\.test/(\w+)\.mkv').firstMatch(c)?[1] ?? c,
  ];

  /// mpv gives the file up as it opens it: "unrecognized file format" (its error -17).
  Future<void> gaveUp(WidgetTester t) async {
    await Bed.videoProperty(t, 'paused-for-cache', false);
    await Bed.videoEvent(t, 'end-file', {'reason': 4, 'error': -17});
    await Bed.settle(t, rounds: 5);
  }

  testWidgets('a link mpv cannot read is moved on from, to the next best, and the next; nothing is said meanwhile', (t) async {
    await Bed.openPlayer(t);
    await Bed.settle(t, rounds: 4);
    expect(opened(), ['big']);
    await gaveUp(t);
    expect(opened(), ['big', 'mid'], reason: 'the next best link that had answered');
    expect(find.byType(PlaybackProblem), findsNothing, reason: 'something else is opening: nothing to say');
    expect(find.textContaining('Pick another source'), findsNothing);
    await gaveUp(t);
    expect(opened(), ['big', 'mid', 'small']);
    expect(find.textContaining('Pick another source'), findsNothing);
    // the last one too: now there is nothing left, and the screen says why
    await gaveUp(t);
    expect(opened(), ['big', 'mid', 'small']);
    expect(find.textContaining('Pick another source'), findsWidgets, reason: 'nothing else to try: said, with the controls up');
    await Bed.closePlayer(t);
  }, variant: laptop);

  testWidgets('with Auto-swap off the chosen addon stream stays selected on failure', (t) async {
    AppSettings.autoSourceSwap.set(false);
    await Bed.openPlayer(t);
    await gaveUp(t);
    expect(opened(), ['big']);
    expect(find.textContaining('Pick another source'), findsWidgets);
    await Bed.closePlayer(t);
  }, variant: laptop);
}
