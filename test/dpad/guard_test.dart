import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'bed/source_scan.dart';

const donePhase = 10;

class Reviewed {
  const Reviewed(this.file, this.line, this.count, this.why);
  final String file;
  final String line;
  final int count;
  final String why;
}

const rawTaps = [
  Reviewed('lib/widgets/common.dart', 'child: GestureDetector(', 3,
      'Pressable itself (the mechanism), and the two toasts: a toast comes and goes by itself and is never a focus stop (plan 3.5).'),
  Reviewed('lib/widgets/section_chrome.dart', 'child: GestureDetector(', 1,
      'The search box: a click anywhere in the box puts the caret in its text field. The text field is the focus stop.'),
  Reviewed('lib/screens/search/search_bar.dart', 'child: GestureDetector(', 2,
      'Search\'s own box: the same. A click anywhere in it puts the caret in the text field, which is the focus stop.'),
  Reviewed('lib/screens/search/search_bar.dart', 'return GestureDetector(', 1,
      'The same box in the TV look (TV M3\'s search field): a click anywhere in it puts the caret in the text field, the focus stop.'),
  Reviewed('lib/screens/details/episode_timeline.dart', 'child: GestureDetector(', 1,
      'The episode timeline: a pointer taps or drags along it to pick an episode. A D-pad picks with Left and Right (the explorer\'s own keys) from the Play button above it.'),
  Reviewed('lib/screens/details/episode_timeline.dart', 'return GestureDetector(', 1,
      'The window on a long season\'s timeline, dragged by a pointer. It follows the picked episode, which a D-pad moves with Left and Right.'),
  Reviewed('lib/screens/details/person_photos.dart', 'itemBuilder: (_, i) => GestureDetector(', 1,
      'The photo viewer: a click beside the photo closes it. With a D-pad, Back closes it and its close button is a focus stop.'),
  Reviewed('lib/screens/details/person_photos.dart', 'child: GestureDetector(', 1,
      'The photo itself swallowing clicks so they do not close the viewer. Nothing to press.'),
  Reviewed('lib/screens/player/player_rail.dart', 'child: GestureDetector(', 1,
      'The seek bar: a pointer clicks or drags along it. It is a focus stop of its own (Left and Right seek, further when held).'),
  Reviewed('lib/screens/player/player_episodes.dart', 'child: GestureDetector(', 1,
      'The episode list swallowing clicks on its background so they do not reach the picture behind. Nothing to press.'),
  Reviewed('lib/screens/player/player_menus.dart', 'child: GestureDetector(', 1,
      'The settings menu\'s card, swallowing clicks on its background so they do not close it. Nothing to press.'),
  Reviewed('lib/screens/player/tv_menus.dart', 'Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {}, child: child)),', 1,
      'A TV\'s full-screen menus (the player\'s menus, Episodes, Subtitle sync), swallowing clicks on their background so they do not reach the picture behind. Nothing to press.'),
  Reviewed('lib/screens/player/subtitle_sync_panel.dart', 'child: GestureDetector(', 1,
      'The subtitle sync panel swallowing clicks on its background. Nothing to press.'),
  Reviewed('lib/screens/player/player_page.dart', 'child: GestureDetector(', 1,
      'The picture: a click shows or hides the controls, a double click is full screen, a swipe is volume or brightness; with keys that is OK, F and the volume keys.'),
  Reviewed('lib/screens/player/mini_window.dart', 'child: GestureDetector(', 1,
      'The small window: a tap shows its buttons, which focus shows too.'),
  Reviewed('lib/screens/player/mini_window.dart', 'child: GestureDetector(behavior: HitTestBehavior.translucent, onDoubleTap: widget.onExpand, child: const SizedBox.expand()),', 1,
      'Picture-in-picture on a desktop: a double click on the small window brings the full one back. Its "Back to the full window" button is a focus stop, and Escape does the same.'),
  Reviewed('lib/screens/shell/intro_screen.dart', 'child: GestureDetector(', 1,
      'The intro: a tap anywhere skips it. So does OK, Space or Back.'),
  Reviewed('lib/screens/home/home_page.dart', 'child: Listener(', 1,
      'Home\'s pointer scrolling (wheel, drag, trackpad) and the idle timer. No taps: a D-pad scrolls Home by moving focus.'),
  Reviewed('lib/screens/shell/shell.dart', 'child: GestureDetector(', 1,
      'The shade behind the open rail: a touch outside closes the rail. With a D-pad the rail closes when focus leaves it.'),
];

const passedOver = [
  Reviewed('lib/widgets/shelf.dart', 'focusable: false,', 1, 'A row\'s paging arrows. A D-pad pages a row by moving along it.'),
  Reviewed('lib/widgets/hero_actions.dart', 'focusable: false,', 1, 'The hero\'s slide dots (4 px each). Slides are browsed in the spotlight: Up from the hero, then Left and Right.'),
  Reviewed('lib/screens/home/continue_watching.dart', 'focusable: false,', 1,
      'The ✓ and × on a Continue watching card, shown under the mouse. Holding OK on the card opens a menu with the same two (t2_controls_test).'),
  Reviewed('lib/screens/player/player_episodes.dart', 'focusable: false,', 1,
      'The tick at the end of an episode row (watched or not), for a pointer. Holding OK on the row marks it (t4_journeys_watched_test).'),
  Reviewed('lib/widgets/tv.dart', 'focusable: false,', 1, 'TV M3\'s carousel dots (8 dp each), for a mouse. Slides are browsed in the spotlight: Up from the hero, then Left and Right.'),
];

const autofocus = <Reviewed>[
  Reviewed('lib/screens/details/details_page.dart', 'autofocus: true,', 1,
      'The page-wide key handler (Escape and Backspace leave the page) holding focus while a mouse is in charge. It is not a focus stop: in D-pad mode focus goes to Play.'),
  Reviewed('lib/screens/details/anime_details_page.dart', 'autofocus: true,', 1, 'The same handler on an anime\'s page.'),
  Reviewed('lib/screens/details/details_actions.dart', '? TvButton(icon: icon, label: label, onTap: onTap, autofocus: true, minWidth: 96)', 1,
      'Play in the TV look (TV M3\'s button, a Pressable): a title\'s page starts on Play, as _Pill\'s own autofocus does elsewhere.'),
  Reviewed('lib/screens/details/person_page.dart', 'autofocus: true,', 1,
      'The same handler on a person\'s page, and the photo viewer\'s (Left and Right turn photos, Escape closes).'),
  Reviewed('lib/screens/details/person_photos.dart', 'autofocus: true,', 1,
      'The same handler on a person\'s page, and the photo viewer\'s (Left and Right turn photos, Escape closes).'),
  Reviewed('lib/screens/player/sources_page.dart', 'autofocus: true,', 1, 'The same handler on the sources page.'),
  Reviewed('lib/screens/player/sources_page.dart', "_Primary(label: 'Add addons', icon: Icons.add_rounded, onTap: _openAddons, autofocus: true),", 1,
      'No addons installed: the page starts on Add addons, the only way forward, not on Back.'),
  Reviewed('lib/screens/player/sources_page.dart', "_Secondary(label: 'Try again', onTap: _askAgain, autofocus: true),", 1,
      'Every addon failed or the title lookup did: the page starts on Try again, the way forward the note names.'),
  Reviewed('lib/screens/profile/account_sheet.dart', 'autofocus: true,', 2,
      'The sign-in sheet opens with the caret in its first box (the code, or the new password), as a form should. Arrows leave the box.'),
  Reviewed('lib/screens/profile/account_sheet.dart', "TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),", 1,
      'Discard what you typed? (Back from the sign-in form on a TV): the safe answer is the one Enter gives, as Leave Bijou? does.'),
  Reviewed('lib/screens/shell/shell.dart', "TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),", 1,
      'Leave Bijou? (an LG or a Samsung TV, Back at Home): the safe answer is the one Enter gives.'),
  Reviewed('lib/screens/downloads/downloads_page.dart', "TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx), child: const Text('Close')),", 1,
      'Where it is (a download\'s path, when no folder opens): the box starts on Close, not on the path or Copy (t4_journeys_tv_minors_details_test).'),
  Reviewed('lib/screens/player/player_chrome.dart', 'autofocus: true,', 1,
      'Play: where a D-pad lands when the controls of the player come up. The picture holds focus until then, so it takes nothing by itself.'),
  Reviewed('lib/screens/player/player_overlays.dart', 'autofocus: true,', 1,
      'The Play button a narrow screen has in the middle of the picture, as on player_chrome.dart.'),
  Reviewed('lib/screens/player/player_page.dart', 'autofocus: true,', 2,
      'Picture-in-picture on a desktop: the key handler of the small window (Escape, Space). And the player\'s own key handler, which holds focus while the controls are hidden; neither of those is a focus stop.'),
  Reviewed('lib/screens/player/subtitle_sync_panel.dart', 'autofocus: true,', 1,
      'The Play button of the sync panel: where a D-pad lands when the panel opens. Inside a region it is only a mark.'),
  Reviewed('lib/screens/player/subtitle_sync_panel.dart', '? _findBox(autofocus: true)', 1,
      'On a short screen the "find a line" box replaces a row when its button is pressed: the caret goes into the box that was asked for.'),
  Reviewed('lib/screens/shell/intro_screen.dart', 'autofocus: true,', 1,
      'The intro listening for the keys that skip it. Not a focus stop: there is nothing on it to press.'),
  Reviewed('lib/screens/profile/settings/account_tab.dart', 'autofocus: true,', 1,
      'The new display name: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/profile/settings/catalogue_rows.dart', 'autofocus: true,', 1,
      'A text setting from the catalogue, edited: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/profile/settings/network_section.dart', 'autofocus: true,', 1,
      'Your own DNS-over-HTTPS server: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/profile/settings/torrent_section.dart', 'autofocus: true,', 1,
      'Your torrent trackers: the box is about one text field, and opens with the caret in it (Down leaves it with the caret at the end).'),
  Reviewed('lib/screens/profile/settings/tmdb_key_section.dart', 'autofocus: true,', 1,
      'Your TMDB key: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/profile/settings/danger_tab.dart', 'autofocus: true,', 1,
      'The word that confirms deleting the account: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/profile/avatar_picker.dart', 'autofocus: true,', 1,
      'The link of a picture: the box is about one text field, and opens with the caret in it.'),
  Reviewed('lib/screens/library/my_list_page.dart',
      "TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: Text('Cancel', style: TextStyle(color: VyseColors.text))),", 1,
      'Remove titles from My List?: the safe answer is the one Enter gives, as Leave Bijou? does.'),
  Reviewed('lib/screens/search/open_link.dart', "TextButton(autofocus: true, onPressed: cancel, child: const Text('Cancel')),", 1,
      'The busy link dialog (Finding peers, Asking the debrid): Cancel is its only control, so it starts there.'),
];

void _check(String kind, List<Reviewed> reviewed, {required bool everyFile}) {
  final all = scanInterface();
  final problems = <String>[];
  for (final entry in all.entries) {
    final file = entry.key;
    final phase = phaseOf(file);
    if (!everyFile && phase > donePhase) continue;
    final hits = entry.value.where((h) => h.kind == kind).toList();
    final byLine = <String, List<Hit>>{};
    for (final h in hits) {
      (byLine[h.text] ??= []).add(h);
    }
    for (final group in byLine.entries) {
      final allowed = reviewed.where((r) => r.file == file && r.line == group.key).fold<int>(0, (n, r) => n + r.count);
      if (group.value.length > allowed) {
        problems.add('$file: ${group.value.length} x "${group.key}" (lines ${group.value.map((h) => h.line).join(', ')}), $allowed reviewed');
      }
    }
  }
  for (final r in reviewed) {
    final found = (all[r.file] ?? const <Hit>[]).where((h) => h.kind == kind && h.text == r.line).length;
    if (found < r.count) problems.add('${r.file}: the reviewed "${r.line}" is listed ${r.count} x but is there $found x (take it off the list)');
  }
  expect(problems, isEmpty, reason: 'Unreviewed "$kind" in the interface. Make it a Pressable (lib/widgets/common.dart), or list it in test/dpad/guard_test.dart with its reason:\n${problems.join('\n')}');
}

void main() {
  test('every interface file belongs to a phase of the plan', () {
    final lost = [for (final f in interfaceFiles()) if (phaseOf(f) == 0) f];
    expect(lost, isEmpty, reason: 'Say which phase handles these (test/dpad/bed/source_scan.dart)');
  });

  test('no tap detector but Pressable, in the files of finished phases', () => _check('raw tap', rawTaps, everyFile: false));

  test('every control a D-pad passes over is listed with what it uses instead', () => _check('passed over', passedOver, everyFile: true));

  test('no unreviewed autofocus, in the files of finished phases', () => _check('autofocus', autofocus, everyFile: false));

  test('the focus kit never fades or blurs (the video is a hole those would paint over)', () {
    final bad = <String>[];
    for (final f in Directory('lib/dpad').listSync().whereType<File>()) {
      final src = f.readAsStringSync();
      for (final w in const ['Opacity(', 'AnimatedOpacity(', 'FadeTransition(', 'BackdropFilter(', 'ShaderMask(', 'saveLayer(']) {
        if (src.contains(w)) bad.add('${f.path}: $w');
      }
    }
    expect(bad, isEmpty);
  });

  test('the tests and the kit keep out of lib/services and lib/models', () {
    final bad = <String>[];
    for (final root in const ['test/dpad', 'lib/dpad', 'tool']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        for (final line in f.readAsLinesSync()) {
          if (line.startsWith('import') && (line.contains('vyse_tv/services/') || line.contains('vyse_tv/models/') || line.contains("'../../services/") || line.contains("'../../models/"))) {
            bad.add('${f.path}: $line');
          }
        }
      }
    }
    expect(bad, isEmpty);
  });
}
