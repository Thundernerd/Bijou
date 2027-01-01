import 'dart:io';

class Hit {
  const Hit(this.kind, this.file, this.line, this.text);
  final String kind;
  final String file;
  final int line;

  final String text;

  String get at => '$file:$line';
}

const interfaceRoots = ['lib/screens', 'lib/widgets'];

/// The first match wins.
const _phases = <(String, int)>[
  ('lib/widgets/common.dart', 2),
  ('lib/widgets/section_chrome.dart', 2),
  ('lib/widgets/media_rows.dart', 2),
  ('lib/widgets/shelf.dart', 2),
  ('lib/widgets/media_tiles.dart', 2),
  ('lib/screens/home/continue_watching.dart', 2),
  ('lib/screens/home/up_next.dart', 2),
  ('lib/widgets/hero_carousel.dart', 2),
  ('lib/widgets/hero_backdrop.dart', 2),
  ('lib/widgets/hero_info.dart', 2),
  ('lib/widgets/hero_actions.dart', 2),
  ('lib/widgets/tv.dart', 2),
  ('lib/widgets/m3.dart', 2),
  ('lib/widgets/page_scrollbar.dart', 2),
  ('lib/widgets/service_logos.dart', 2),
  ('lib/widgets/voice_search.dart', 2),
  ('lib/widgets/back_link.dart', 3),
  ('lib/widgets/browse_header.dart', 3),
  ('lib/widgets/watched_marks.dart', 4),
  ('lib/screens/shell/shell.dart', 3),
  ('lib/screens/shell/side_rail.dart', 3),
  ('lib/screens/shell/bottom_bar.dart', 3),
  ('lib/screens/shell/window_bar.dart', 3),
  ('lib/screens/shell/floating.dart', 3),
  ('lib/screens/home/home_page.dart', 3),
  ('lib/screens/home/addon_home.dart', 3),
  ('lib/screens/home/home_look.dart', 3),
  ('lib/screens/discover/discover_page.dart', 3),
  ('lib/screens/discover/discover_catalog_group.dart', 3),
  ('lib/screens/discover/discover_results.dart', 3),
  ('lib/screens/discover/discover_bars.dart', 3),
  ('lib/screens/discover/discover_filters.dart', 3),
  ('lib/screens/library/my_list_page.dart', 3),
  ('lib/screens/library/my_list_toolbar.dart', 3),
  ('lib/screens/library/my_list_tiles.dart', 3),
  ('lib/screens/library/my_list_pick.dart', 3),
  ('lib/screens/library/my_list_badge.dart', 3),
  ('lib/screens/library/history_page.dart', 3),
  ('lib/screens/library/sync_now_button.dart', 3),
  ('lib/screens/details/details_page.dart', 4),
  ('lib/screens/details/details_header.dart', 4),
  ('lib/screens/details/details_actions.dart', 4),
  ('lib/screens/details/details_sections.dart', 4),
  ('lib/screens/details/details_providers.dart', 4),
  ('lib/screens/details/anime_details_page.dart', 4),
  ('lib/screens/details/person_page.dart', 4),
  ('lib/screens/details/person_header.dart', 4),
  ('lib/screens/details/person_photos.dart', 4),
  ('lib/screens/details/person_filmography.dart', 4),
  ('lib/screens/details/episode_explorer.dart', 4),
  ('lib/screens/details/episode_season_controls.dart', 4),
  ('lib/screens/details/episode_timeline.dart', 4),
  ('lib/screens/player/sources_page.dart', 4),
  ('lib/screens/player/sources_widgets.dart', 4),
  ('lib/screens/player/source_row.dart', 4),
  ('lib/screens/search/search_page.dart', 4),
  ('lib/screens/search/search_bar.dart', 4),
  ('lib/screens/search/search_idle.dart', 4),
  ('lib/screens/search/search_results.dart', 4),
  ('lib/screens/search/search_result_tiles.dart', 4),
  ('lib/screens/search/open_link.dart', 4),
  ('lib/widgets/dialogs/p2p_consent.dart', 4),
  ('lib/widgets/dialogs/torrent_file_dialog.dart', 4),
  ('lib/widgets/dialogs/update_dialog.dart', 4),
  ('lib/widgets/dialogs/link_qr.dart', 4),
  ('lib/widgets/dialogs/tmdb_help.dart', 4),
  ('lib/widgets/dialogs/series_offer.dart', 4),
  ('lib/screens/profile/account_sheet.dart', 4),
  ('lib/screens/profile/server_setup.dart', 4),
  ('lib/screens/player/', 5),
  ('lib/screens/player/subtitle_sync_panel.dart', 5),
  ('lib/screens/anime/anime_page.dart', 6),
  ('lib/screens/anime/anime_card.dart', 6),
  ('lib/screens/anime/anime_bars.dart', 6),
  ('lib/screens/anime/anime_season_bar.dart', 6),
  ('lib/screens/anime/anime_filters.dart', 6),
  ('lib/screens/downloads/downloads_page.dart', 6),
  ('lib/screens/shell/intro_screen.dart', 6),
  ('lib/screens/profile/profile_page.dart', 8),
  ('lib/screens/profile/profile_avatar.dart', 8),
  ('lib/screens/profile/settings/', 8),
  ('lib/screens/profile/avatar_picker.dart', 8),
  ('lib/screens/profile/phone_edit_dialog.dart', 8),
  ('lib/screens/profile/recent_playbacks.dart', 8),
  ('lib/screens/profile/plugin_index_page.dart', 8),
  ('lib/screens/profiles/', 8),
  ('lib/screens/profile/lan_sync_settings.dart', 8),
  ('lib/screens/profile/lan_bubble_offer.dart', 8),
  ('lib/screens/profile/lan_sync_qr_dialogs.dart', 8),
  ('lib/screens/profile/backup_settings.dart', 8),
  ('lib/screens/profile/backup_dialogs.dart', 8),
  ('lib/screens/profile/panel_kit.dart', 8),
  ('lib/widgets/trackers/', 8),
];


int phaseOf(String file) => _phases.where((p) => file.startsWith(p.$1)).firstOrNull?.$2 ?? 0;

/// A GestureDetector that only drags is not a tap target.
class _Call {
  const _Call(this.kind, this.name, [this.withAny = const []]);
  final String kind;
  final String name;
  final List<String> withAny;
}

const _taps = ['onTap', 'onTapUp', 'onTapDown', 'onDoubleTap'];

final _calls = [
  const _Call('pressable', 'Pressable'),
  const _Call('raw tap', 'GestureDetector', _taps),
  const _Call('raw tap', 'InkWell', _taps),
  const _Call('raw tap', 'InkResponse', _taps),
  const _Call('raw tap', 'Listener', ['onPointerUp']),
  const _Call('long press', 'GestureDetector', ['onLongPress', 'onLongPressStart', 'onSecondaryTap', 'onSecondaryTapUp', 'onSecondaryTapDown']),
  const _Call('drag', 'GestureDetector', ['onPanUpdate', 'onPanStart', 'onHorizontalDragUpdate', 'onHorizontalDragStart', 'onVerticalDragUpdate', 'onVerticalDragStart', 'onScaleUpdate']),
  const _Call('drag', 'Slider'),
  const _Call('drag', 'ReorderableListView'),
  const _Call('drag', 'ReorderableListView.builder'),
  const _Call('drag', 'ReorderableDragStartListener'),
  const _Call('drag', 'Dismissible'),
  const _Call('drag', 'Draggable'),
  const _Call('hover', 'MouseRegion', ['onEnter', 'onExit', 'onHover']),
  const _Call('text box', 'TextField'),
  const _Call('text box', 'TextFormField'),
  const _Call('text box', 'EditableText'),
  const _Call('text box', 'VyseSearchField'),
  const _Call('overlay', 'showDialog'),
  const _Call('overlay', 'showGeneralDialog'),
  const _Call('overlay', 'showModalBottomSheet'),
  const _Call('overlay', 'showBottomSheet'),
  const _Call('overlay', 'showMenu'),
  const _Call('overlay', 'MenuAnchor'),
  const _Call('overlay', 'PopupMenuButton'),
  const _Call('overlay', 'OverlayEntry'),
  const _Call('overlay', 'OverlayPortal'),
  for (final b in const ['TextButton', 'TextButton.icon', 'IconButton', 'IconButton.filled', 'ElevatedButton', 'ElevatedButton.icon', 'FilledButton', 'FilledButton.icon', 'FilledButton.tonal', 'OutlinedButton', 'OutlinedButton.icon', 'MenuItemButton', 'PopupMenuItem', 'Switch', 'Switch.adaptive', 'Checkbox', 'Radio', 'ListTile', 'SwitchListTile', 'CheckboxListTile', 'DropdownButton', 'SegmentedButton', 'FloatingActionButton', 'ActionChip', 'ChoiceChip', 'FilterChip'])
    _Call('material', b),
];

final _patterns = <String, RegExp>{
  'onTap' : RegExp(r'\bonTap:'),
  'hover': RegExp(r'\bonHover:'),
  'long press': RegExp(r'\bonLongPress:'),
  'arrow keys': RegExp(r'LogicalKeyboardKey\.arrow(Up|Down|Left|Right)'),
  'key handler': RegExp(r'\b(onKeyEvent|onKey):|\bKeyboardListener\(|\bCallbackShortcuts\(|\bShortcuts\(|HardwareKeyboard\.instance\.addHandler'),
  'autofocus': RegExp(r'\bautofocus:\s*true'),
  'passed over': RegExp(r'\bfocusable:\s*false'),
  'focus node': RegExp(r'\bFocusNode\('),
};

List<String> interfaceFiles([List<String> roots = interfaceRoots]) {
  final out = <String>[];
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (path.endsWith('.dart')) out.add(path);
    }
  }
  return out..sort();
}

/// The source with comments and string contents blanked (same length, same line breaks), so a
/// word inside a comment or a message is never taken for code.
String _codeOnly(String src) {
  final out = StringBuffer();
  void blank(String s) {
    for (final ch in s.split('')) {
      out.write(ch == '\n' ? '\n' : ' ');
    }
  }

  void put(String s, bool hide) => hide ? blank(s) : out.write(s);

  late int Function(int, bool) string;
  int code(int i, bool hide, bool interpolation) {
    var depth = 0;
    while (i < src.length) {
      final c = src[i];
      if (src.startsWith('//', i)) {
        final nl = src.indexOf('\n', i);
        final end = nl < 0 ? src.length : nl;
        blank(src.substring(i, end));
        i = end;
      } else if (src.startsWith('/*', i)) {
        final close = src.indexOf('*/', i + 2);
        final end = close < 0 ? src.length : close + 2;
        blank(src.substring(i, end));
        i = end;
      } else if (c == "'" || c == '"') {
        i = string(i, hide);
      } else {
        if (interpolation) {
          if (c == '{') {
            depth++;
          } else if (c == '}') {
            if (depth == 0) return i;
            depth--;
          }
        }
        put(c, hide);
        i++;
      }
    }
    return i;
  }

  string = (int i, bool hide) {
    final raw = i > 0 && src[i - 1] == 'r';
    final q = src[i];
    final end = src.startsWith(q * 3, i) ? q * 3 : q;
    put(end, hide);
    i += end.length;
    while (i < src.length && !src.startsWith(end, i)) {
      if (!raw && src[i] == r'\' && i + 1 < src.length) {
        blank(src.substring(i, i + 2));
        i += 2;
      } else if (!raw && src.startsWith(r'${', i)) {
        blank(r'${');
        i = code(i + 2, true, true);
        if (i < src.length) {
          blank('}');
          i++;
        }
      } else {
        blank(src[i]);
        i++;
      }
    }
    if (i < src.length) {
      put(end, hide);
      i += end.length;
    }
    return i;
  };

  code(0, false, false);
  return out.toString();
}

(Set<String>, int) _namedArgs(String code, int open) {
  final names = <String>{};
  var depth = 0;
  var i = open;
  final name = RegExp(r'[A-Za-z_]\w*');
  for (; i < code.length; i++) {
    final c = code[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) break;
    } else if (depth == 1 && c == ':') {
      var j = i - 1;
      while (j > open && code[j] == ' ') {
        j--;
      }
      var k = j;
      while (k > open && RegExp(r'\w').hasMatch(code[k])) {
        k--;
      }
      final word = code.substring(k + 1, j + 1);
      if (name.hasMatch(word)) names.add(word);
    }
  }
  return (names, i);
}

List<Hit> scanFile(String path) {
  final src = File(path).readAsStringSync();
  final code = _codeOnly(src);
  final lines = src.split('\n');
  int lineOf(int offset) => '\n'.allMatches(code.substring(0, offset)).length + 1;
  final hits = <Hit>[];

  for (final call in _calls) {
    final re = RegExp('(?<![\\w.])${RegExp.escape(call.name)}(?:<[^>()]*>)?\\(');
    for (final m in re.allMatches(code)) {
      // a declaration (`const Pressable({…})`, `class Slider(`) is not a use
      final before = code.substring(m.start > 30 ? m.start - 30 : 0, m.start);
      if (RegExp(r'(class|const|factory|extends|implements)\s+$').hasMatch(before) && code.startsWith('{', m.end)) continue;
      if (call.withAny.isNotEmpty) {
        final (names, _) = _namedArgs(code, m.end - 1);
        if (!call.withAny.any(names.contains)) continue;
      }
      final line = lineOf(m.start);
      hits.add(Hit(call.kind, path, line, lines[line - 1].trim()));
    }
  }
  final codeLines = code.split('\n');
  for (var n = 0; n < codeLines.length; n++) {
    for (final p in _patterns.entries) {
      for (final _ in p.value.allMatches(codeLines[n])) {
        hits.add(Hit(p.key, path, n + 1, lines[n].trim()));
      }
    }
  }
  return hits..sort((a, b) => a.line.compareTo(b.line));
}

Map<String, List<Hit>> scanInterface([List<String> roots = interfaceRoots]) => {for (final f in interfaceFiles(roots)) f: scanFile(f)};
