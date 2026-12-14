// The pages of phase 7 (Manga), each opened ready to be walked or photographed. Shared by the
// Windows and the Android files. The bed must have content (Bed.withContent): favourite manga.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/nav.dart';
import 'package:vyse_tv/screens/manga/manga_details_page.dart';
import 'package:vyse_tv/screens/manga/manga_reader_page.dart';

import '../harness.dart';

typedef Opener = Future<void> Function(WidgetTester t);

Future<void> _section(WidgetTester t, String id) async {
  await Bed.pumpShell(t);
  await Bed.openSection(t, id);
  await Bed.settle(t, rounds: 5);
}

Future<void> _over(WidgetTester t, Widget page) async {
  rootNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page));
  await Bed.settle(t, rounds: 5);
}

/// Brings the manga reader's bar up the way a remote does: OK held (a short OK changes the
/// fit). The ring is then on the bar.
Future<void> readerBar(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.enter);
  await t.pump(const Duration(milliseconds: 700));
  await t.sendKeyUpEvent(LogicalKeyboardKey.enter);
  await Bed.settle(t, rounds: 2);
}

final Map<String, Opener> phase7Pages = {
  'Manga': (t) => _section(t, 'manga'),
  'Manga, a series': (t) async {
    await Bed.pumpShell(t);
    await Bed.push(t, MangaDetailsPage(manga: Bed.manga[0]));
  },
  'Manga, the reader': (t) async {
    await Bed.pumpShell(t);
    await _over(t, MangaReaderPage(manga: Bed.manga[0], chapters: Bed.chapters, index: 1));
  },
};
