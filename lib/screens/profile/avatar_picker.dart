import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, rootBundle;

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/account/account.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/tmdb.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart' show Dpad, DpadRail;
import '../../widgets/common.dart';
import '../../widgets/section_chrome.dart';
import '../../widgets/tv.dart' show TvChip;
import '../../data/account/image_links.dart';
import 'profile_page.dart';

const _img = 'https://image.tmdb.org/t/p/w185';

class _Show {
  const _Show(this.id, this.title, this.tv);
  final int id;
  final String title;
  final bool tv;
}

class _Character {
  const _Character(this.name, this.photo);
  final String name;
  final String photo;
}

class _NetflixSet {
  const _NetflixSet(this.title, this.icons);
  final String title;
  final List<_Character> icons;
}

Future<void> showAvatarPicker(BuildContext context) =>
    showDialog<void>(context: context, barrierColor: Colors.black.withValues(alpha: .6), builder: (_) => const _AvatarPicker());

class _AvatarPicker extends StatefulWidget {
  const _AvatarPicker();

  @override
  State<_AvatarPicker> createState() => _AvatarPickerState();
}

class _AvatarPickerState extends State<_AvatarPicker> {
  static Future<List<_Show>>? _popular;
  static final _casts = <String, Future<List<_Character>>>{};
  static Future<List<_NetflixSet>>? _netflixSets;

  int _source = 0; // 0 Netflix, 1 TMDB, 2 image link
  bool get _netflix => _source == 0;
  String? _link;
  bool _saving = false;
  late final Future<List<_NetflixSet>> _netflixAll = _netflixSets ??= _loadNetflix();

  static Future<List<_NetflixSet>> _loadNetflix() async {
    final raw = json.decode(await rootBundle.loadString('assets/avatars/netflix.json')) as List;
    return [
      for (final g in raw.cast<Map<String, dynamic>>())
        _NetflixSet(g['s'] as String, [for (final i in (g['i'] as List).cast<List>()) _Character(i[0] as String, i[1] as String)]),
    ];
  }

  List<_NetflixSet> _filterNetflix(List<_NetflixSet> all) {
    final q = _query.toLowerCase();
    if (q.isEmpty) return all;
    return [
      for (final s in all)
        if (s.title.toLowerCase().contains(q))
          s
        else if (s.icons.where((c) => c.name.toLowerCase().contains(q)).toList() case final hits when hits.isNotEmpty)
          _NetflixSet(s.title, hits),
    ];
  }

  void _chooseNetflix(_Character c, _NetflixSet s) {
    AppSettings.avatarUrl.set(c.photo);
    AppSettings.avatarLabel.set('${c.name}  ·  ${s.title}');
    Navigator.pop(context);
  }

  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  late Future<List<_Show>> _shows = _popular ??= _loadPopular();

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
        final q = _search.text.trim();
        if (q == _query || !mounted) return;
        setState(() {
          _query = q;
          _shows = q.isEmpty ? (_popular ??= _loadPopular()) : _searchShows(q);
        });
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _netflixScroll.dispose();
    _railScroll.dispose();
    _topNode.dispose();
    super.dispose();
  }

  // On a TV, a rail of first letters beside the Netflix sets (about a thousand avatars in a
  // hundred sets) jumps to a set, and Top goes back to the first. So does Back from down the
  // list; Back at the top closes the picker.
  final _netflixScroll = ScrollController();
  final _railScroll = ScrollController();
  final _topNode = FocusNode(debugLabel: 'avatar jump top');
  final _setKeys = <String, GlobalKey>{};
  String? _jumpedTo;

  GlobalKey _setKey(String title) => _setKeys.putIfAbsent(title, GlobalKey.new);

  static String _letterOf(String title) {
    final c = title.isEmpty ? '#' : title[0].toUpperCase();
    return RegExp('[A-Z]').hasMatch(c) ? c : '#';
  }

  /// The list builds only the sets near what shows, so it is moved by what the built ones
  /// measure until the set is built; then it is put at the top and its first avatar focused.
  Future<void> _jumpTo(List<_NetflixSet> sets, int index, String letter) async {
    setState(() => _jumpedTo = letter);
    final target = _setKey(sets[index].title);
    for (var tries = 0; tries < 12 && mounted && target.currentContext == null && _netflixScroll.hasClients; tries++) {
      var first = -1, last = -1;
      var height = 0.0;
      for (var i = 0; i < sets.length; i++) {
        final box = _setKeys[sets[i].title]?.currentContext?.findRenderObject();
        if (box is! RenderBox || !box.hasSize) continue;
        if (first < 0) first = i;
        last = i;
        height += box.size.height;
      }
      if (first < 0) break;
      final each = height / (last - first + 1);
      final p = _netflixScroll.position;
      final by = index > last ? (index - last) * each : (index - first) * each;
      p.jumpTo((p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    final at = target.currentContext;
    if (!mounted || at == null || !at.mounted) return;
    if (index == 0) {
      _netflixScroll.jumpTo(0);
    } else {
      await Scrollable.ensureVisible(at);
    }
    if (!at.mounted) return;
    final group = Focus.maybeOf(at, scopeOk: true, createDependency: false);
    final avatar = group?.traversalDescendants.where(Dpad.isStop).firstOrNull;
    avatar?.requestFocus();
  }

  bool _backToTop() {
    if (!tvLook || !_netflix) return false;
    double at(ScrollController c) => c.hasClients ? c.offset : 0;
    if (at(_netflixScroll) <= 0 && at(_railScroll) <= 0) return false;
    if (_netflixScroll.hasClients) _netflixScroll.jumpTo(0);
    if (_railScroll.hasClients) _railScroll.jumpTo(0);
    setState(() => _jumpedTo = null);
    // (on its way: the letter that had focus scrolls away first, and focus is not healed meanwhile)
    Dpad.choose(_topNode);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Dpad.giveFocus(_topNode);
    });
    return true;
  }

  Widget _jumpRail(List<_NetflixSet> sets) {
    final letters = <String, int>{};
    for (var i = 0; i < sets.length; i++) {
      letters.putIfAbsent(_letterOf(sets[i].title), () => i);
    }
    return SizedBox(
      width: 92,
      child: DpadRail(
        axis: Axis.vertical,
        child: ListView(
          controller: _railScroll,
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TvChip(
                key: const ValueKey('avatar jump top'),
                focusNode: _topNode,
                label: 'Top',
                icon: Icons.vertical_align_top_rounded,
                railEntry: _jumpedTo == null || !letters.containsKey(_jumpedTo),
                onTap: () => unawaited(_jumpTo(sets, 0, 'top')),
              ),
            ),
            for (final MapEntry(key: letter, value: i) in letters.entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TvChip(
                    key: ValueKey('avatar jump $letter'),
                    label: letter,
                    railEntry: _jumpedTo == letter,
                    onTap: () => unawaited(_jumpTo(sets, i, letter)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  static List<_Show> _parse(Map<String, dynamic> json, {bool? tv}) => [
    for (final r in (json['results'] as List).cast<Map<String, dynamic>>())
      if (tv != null || r['media_type'] == 'tv' || r['media_type'] == 'movie')
        _Show(r['id'] as int, (r['name'] ?? r['title'] ?? '') as String, tv ?? r['media_type'] == 'tv'),
  ];

  static Future<List<_Show>> _loadPopular() async {
    final res = await Future.wait([Tmdb.get('/trending/tv/week'), Tmdb.get('/trending/movie/week')]);
    final tv = _parse(res[0], tv: true), movies = _parse(res[1], tv: false);
    final out = <_Show>[];
    for (var i = 0; out.length < 18 && (i < tv.length || i < movies.length); i++) {
      if (i < tv.length) out.add(tv[i]);
      if (i % 2 == 1 && i ~/ 2 < movies.length) out.add(movies[i ~/ 2]);
    }
    return out;
  }

  static Future<List<_Show>> _searchShows(String q) async => _parse(await Tmdb.get('/search/multi', {'query': q, 'include_adult': 'false'})).take(10).toList();

  static Future<List<_Character>> _cast(_Show s) => _casts.putIfAbsent('${s.tv}/${s.id}', () async {
    final json = await Tmdb.get('/${s.tv ? 'tv' : 'movie'}/${s.id}/credits');
    return [
      for (final c in (json['cast'] as List).cast<Map<String, dynamic>>())
        if (c['profile_path'] != null) _Character(_characterName(c), '$_img${c['profile_path']}'),
    ].take(16).toList();
  });

  static String _characterName(Map<String, dynamic> c) {
    final role = (c['character'] as String? ?? '').split('/').first.trim();
    return role.isEmpty ? c['name'] as String : role;
  }

  void _choose(_Character c, _Show s) {
    AppSettings.avatarUrl.set(c.photo);
    AppSettings.avatarLabel.set('${c.name}  ·  ${s.title}');
    Navigator.pop(context);
  }

  Future<void> _useLink(String url) async {
    setState(() => _saving = true);
    try {
      // signed in: the server checks it first, so a bad link never half-saves
      if (Account.signedIn) await Account.updateProfile({'avatarUrl': url, 'avatarLabel': 'Image link'});
      AppSettings.avatarUrl.set(url);
      AppSettings.avatarLabel.set('Image link');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showToast(
          context,
          Text(Account.describe(e), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  Widget _linkTab() {
    final current = AppSettings.avatarUrl.value ?? '';
    final host = Uri.tryParse(current)?.host ?? '';
    final custom = current.isNotEmpty && host != 'image.tmdb.org' && !host.endsWith('.nflxso.net');
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ImageLinkEditor(initial: custom ? current : '', onValid: (v) => setState(() => _link = v)),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
                  onPressed: _link == null || _saving ? null : () => _useLink(_link!),
                  child: _saving
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                      : const Text('Use this image', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final size = MediaQuery.sizeOf(context);
    final dialog = Dialog(
      backgroundColor: VyseColors.bg,
      insetPadding: EdgeInsets.all(phone ? 12 : 40),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: VyseColors.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 820,
        height: size.height * .82,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 14, 0),
              child: Row(
                children: [
                  const ProfileAvatar(size: 44),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Text('Choose avatar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      AppSettings.avatarUrl.set(null);
                      AppSettings.avatarLabel.set(null);
                    },
                    icon: Icon(Icons.restart_alt_rounded, size: 18, color: VyseColors.textDim),
                    label: Text(
                      'Reset',
                      style: TextStyle(color: VyseColors.textDim, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: VyseColors.textDim),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
              child: _SourceSwitch(source: _source, onChanged: (v) => setState(() => _source = v)),
            ),
            if (_source == 2)
              Expanded(child: _linkTab())
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
                child: VyseSearchField(
                  controller: _search,
                  hint: _netflix ? 'Search Netflix shows or characters…' : 'Search characters or shows…',
                  autofocus: !phone,
                ),
              ),
              if (_netflix)
                Expanded(
                  child: FutureBuilder<List<_NetflixSet>>(
                    future: _netflixAll,
                    builder: (context, snap) {
                      final all = snap.data;
                      if (all == null) return Center(child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.textDim));
                      final sets = _filterNetflix(all);
                      if (sets.isEmpty) {
                        return EmptyState(icon: Icons.search_off_rounded, title: 'Nothing found', body: 'No Netflix avatars match "$_query".');
                      }
                      final list = ListView.builder(
                        controller: _netflixScroll,
                        padding: EdgeInsets.fromLTRB(tvLook ? 12 : 22, 8, 22, 24),
                        itemCount: sets.length,
                        itemBuilder: (context, i) {
                          final group = _AvatarGroup(
                            key: ValueKey('nf/${sets[i].title}/${sets[i].icons.length}'),
                            title: sets[i].title,
                            icons: sets[i].icons,
                            rounded: 8,
                            onPick: (c) => _chooseNetflix(c, sets[i]),
                          );
                          if (!tvLook) return group;
                          // (a node of its own, never a stop, holding the set's avatars: a jump
                          // focuses the first of them)
                          return Focus(
                            key: ValueKey('nf/${sets[i].title}'),
                            canRequestFocus: false,
                            skipTraversal: true,
                            child: KeyedSubtree(key: _setKey(sets[i].title), child: group),
                          );
                        },
                      );
                      if (!tvLook) return list;
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(padding: const EdgeInsets.only(left: 18), child: _jumpRail(sets)),
                          Expanded(child: list),
                        ],
                      );
                    },
                  ),
                )
              else
                Expanded(
                  child: FutureBuilder<List<_Show>>(
                    future: _shows,
                    builder: (context, snap) {
                      if (snap.hasError) {
                        // (scrolls: the dialog leaves it little room on a TV)
                        return SingleChildScrollView(
                          child: EmptyState(
                            icon: Icons.wifi_off_rounded,
                            title: "Couldn't load shows",
                            body: 'Check your connection and try again.',
                            // a failed load is kept for every picker after it, so it is let go
                            action: ('Try again', () => setState(() {
                              _shows = _popular = _loadPopular();
                            })),
                          ),
                        );
                      }
                      final shows = snap.data;
                      if (shows == null) return Center(child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.textDim));
                      if (shows.isEmpty) {
                        return EmptyState(icon: Icons.search_off_rounded, title: 'Nothing found', body: 'No shows match "$_query".');
                      }
                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
                        itemCount: shows.length,
                        itemBuilder: (context, i) => _ShowCast(
                          key: ValueKey('${shows[i].tv}/${shows[i].id}'),
                          show: shows[i],
                          cast: _cast(shows[i]),
                          onPick: (c) => _choose(c, shows[i]),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    if (!tvLook) return dialog;
    final back = backBindings(() {}).keys.whereType<SingleActivator>().map((k) => k.trigger).toSet();
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => event is KeyDownEvent && back.contains(event.logicalKey) && _backToTop() ? KeyEventResult.handled : KeyEventResult.ignored,
      child: dialog,
    );
  }
}

class _ShowCast extends StatelessWidget {
  const _ShowCast({super.key, required this.show, required this.cast, required this.onPick});
  final _Show show;
  final Future<List<_Character>> cast;
  final ValueChanged<_Character> onPick;

  @override
  Widget build(BuildContext context) {
    final tile = Layout.isPhone(context) ? 74.0 : 86.0;
    return FutureBuilder<List<_Character>>(
      future: cast,
      builder: (context, snap) {
        final list = snap.data;
        if (list != null && list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                show.title,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: VyseColors.textDim),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (list == null)
                    for (var i = 0; i < 8; i++)
                      Shimmer(
                        child: SkeletonBox(width: tile, height: tile, radius: 10),
                      )
                  else
                    for (final c in list)
                      Pressable(
                        tooltip: c.name,
                        onTap: () => onPick(c),
                        builder: (context, hovered, pressed) => AnimatedScale(
                          scale: pressed ? .94 : (hovered ? 1.05 : 1),
                          duration: const Duration(milliseconds: 160),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: tile,
                            height: tile,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              color: VyseColors.surfaceHi,
                              border: Border.all(color: hovered ? Colors.white : Colors.transparent, width: 2),
                            ),
                            child: _Named(
                              name: c.name,
                              shown: hovered,
                              child: CachedNetworkImage(
                                imageUrl: c.photo,
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                                memCacheWidth: NetImage.decodeWidthFor(context, tile),
                                fadeInDuration: const Duration(milliseconds: 200),
                                errorWidget: (_, _, _) => Icon(Icons.person_rounded, color: VyseColors.textFaint),
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A TV shows no tooltips: the focused avatar says who it is, along its bottom.
class _Named extends StatelessWidget {
  const _Named({required this.name, required this.shown, required this.child});
  final String name;
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!tvLook || !shown) return child;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(4, 3, 4, 4),
            color: Colors.black.withValues(alpha: .78),
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _SourceSwitch extends StatelessWidget {
  const _SourceSwitch({required this.source, required this.onChanged});
  final int source;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (v, label, sub, dot) in [
            (0, 'Netflix', 'Profile icons', Color(0xFFE50914)),
            (1, 'TMDB', 'Cast photos', Color(0xFF01B4E4)),
            (2, 'Link', 'Any image URL', VyseColors.accent),
          ])
            Pressable(
              onTap: () => onChanged(v),
              builder: (context, hovered, _) => AnimatedContainer(
                duration: const Duration(milliseconds: 170),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: source == v ? VyseColors.ink.withValues(alpha: .14) : (hovered ? VyseColors.ink.withValues(alpha: .05) : Colors.transparent),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.only(right: 7),
                          decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
                        ),
                        Text(
                          label,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: source == v ? Colors.white : VyseColors.textDim),
                        ),
                      ],
                    ),
                    Text(sub, style: TextStyle(fontSize: tvLook ? 12 : 10.5, color: tvLook ? VyseColors.textDim : VyseColors.textFaint)),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _AvatarGroup extends StatelessWidget {
  const _AvatarGroup({super.key, required this.title, required this.icons, required this.onPick, this.rounded = 10});
  final String title;
  final List<_Character> icons;
  final ValueChanged<_Character> onPick;
  final double rounded;

  @override
  Widget build(BuildContext context) {
    final tile = Layout.isPhone(context) ? 74.0 : 86.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: VyseColors.textDim),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in icons)
                Pressable(
                  tooltip: c.name,
                  onTap: () => onPick(c),
                  builder: (context, hovered, pressed) => AnimatedScale(
                    scale: pressed ? .94 : (hovered ? 1.06 : 1),
                    duration: const Duration(milliseconds: 160),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: tile,
                      height: tile,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(rounded),
                        color: VyseColors.surfaceHi,
                        border: Border.all(color: hovered ? Colors.white : Colors.transparent, width: 2),
                      ),
                      child: _Named(
                        name: c.name,
                        shown: hovered,
                        child: CachedNetworkImage(
                          imageUrl: c.photo,
                          fit: BoxFit.cover,
                          memCacheWidth: 220,
                          fadeInDuration: const Duration(milliseconds: 200),
                          errorWidget: (_, _, _) => Icon(Icons.person_rounded, color: VyseColors.textFaint),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImageLinkEditor extends StatefulWidget {
  const _ImageLinkEditor({this.initial = '', required this.onValid});
  final String initial;
  final ValueChanged<String?> onValid;

  @override
  State<_ImageLinkEditor> createState() => _ImageLinkEditorState();
}

enum _Check { empty, checking, ok, bad }

class _ImageLinkEditorState extends State<_ImageLinkEditor> {
  late final _c = TextEditingController(text: widget.initial);
  Timer? _debounce;
  _Check _state = _Check.empty;
  String? _note;
  String _loaded = '';
  ImageStream? _stream;
  ImageStreamListener? _listener;

  static const _size = Size(128, 128);

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
    if (widget.initial.isNotEmpty) _check(widget.initial);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _stopListening();
    _c.dispose();
    super.dispose();
  }

  void _stopListening() {
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  void _changed() {
    _debounce?.cancel();
    final url = _c.text.trim();
    if (url == _loaded && _state == _Check.ok) return;
    widget.onValid(null);
    if (url.isEmpty) {
      _stopListening();
      setState(() {
        _state = _Check.empty;
        _note = null;
      });
      return;
    }
    final problem = ImageLinks.problem(url);
    if (problem != null) {
      _stopListening();
      setState(() {
        _state = _Check.bad;
        _note = problem;
      });
      return;
    }
    setState(() {
      _state = _Check.checking;
      _note = null;
    });
    _debounce = Timer(const Duration(milliseconds: 500), () => _check(url));
  }

  void _check(String url) {
    _stopListening();
    final provider = CachedNetworkImageProvider(ImageLinks.sized(url, width: _size.width.round(), height: _size.height.round()));
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (_, _) {
        if (!mounted || _c.text.trim() != url) return;
        setState(() {
          _state = _Check.ok;
          _loaded = url;
          _note = ImageLinks.warning(url);
        });
        widget.onValid(url);
      },
      onError: (_, _) {
        if (!mounted || _c.text.trim() != url) return;
        setState(() {
          _state = _Check.bad;
          _note = "That link doesn't open as an image.";
        });
      },
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  @override
  Widget build(BuildContext context) {
    const w = 112.0, h = 112.0;
    final frame = Container(
      width: w,
      height: h,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: VyseColors.ink.withValues(alpha: .05),
        shape: BoxShape.circle,
        border: Border.all(color: _state == _Check.bad ? const Color(0xFFFF8A8C).withValues(alpha: .5) : VyseColors.stroke),
      ),
      child: switch (_state) {
        _Check.checking => SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.textDim)),
        _Check.bad => const Icon(Icons.broken_image_outlined, color: Color(0xFFFF8A8C)),
        _Check.empty => Icon(Icons.image_outlined, color: VyseColors.textFaint),
        _Check.ok => const SizedBox.shrink(),
      },
    );
    final preview = _state == _Check.ok
        ? ClipOval(
            child: CachedNetworkImage(
              imageUrl: ImageLinks.sized(_loaded, width: (w * MediaQuery.devicePixelRatioOf(context)).round(), height: (h * MediaQuery.devicePixelRatioOf(context)).round()),
              width: w,
              height: h,
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 160),
              placeholder: (_, _) => frame,
              errorWidget: (_, _, _) => frame,
            ),
          )
        : frame;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: KeyedSubtree(key: ValueKey('$_state$_loaded'), child: preview),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          onTapOutside: dismissKeyboard,
          controller: _c,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          maxLength: ImageLinks.maxLength,
          style: const TextStyle(fontSize: 14),
          cursorColor: VyseColors.accent,
          decoration: InputDecoration(
            counterText: '',
            hintText: 'https://i.imgur.com/….png',
            hintStyle: TextStyle(color: VyseColors.textFaint),
            prefixIcon: Icon(Icons.link_rounded, size: 19, color: VyseColors.textFaint),
            filled: true,
            fillColor: VyseColors.ink.withValues(alpha: .05),
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: VyseColors.ink.withValues(alpha: .06)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7), width: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _note ??
              switch (_state) {
                _Check.ok => 'Looks good. This is how it will look.',
                _Check.checking => 'Checking the link…',
                _ => 'Paste a direct link to a JPG, PNG, GIF or WebP. GIFs stay animated.',
              },
          style: TextStyle(
            fontSize: 12.5,
            color: _state == _Check.bad
                ? const Color(0xFFFF8A8C)
                : (_note != null ? VyseColors.star : (_state == _Check.ok ? const Color(0xFF3DDC97) : VyseColors.textDim)),
          ),
        ),
      ],
    );
  }
}
