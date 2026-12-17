import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/baked_gradient.dart';
import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/lean.dart';
import '../../core/tv_theme.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/discover.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/spelling.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/catalog/tmdb_reach.dart';
import '../../data/sources/addons.dart';
import '../../widgets/common.dart';
import '../../widgets/dialogs/tmdb_help.dart' show installTmdbHelp;
import '../../widgets/voice_search.dart';
import '../../widgets/media_rows.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show NetImage, EmptyState, FilterChipPill, pageRight, GenreChip, GenreLegend;
import '../../widgets/m3.dart';
import '../../widgets/tv.dart';
import '../../data/trackers/tracker_hub.dart';
import 'open_link.dart';
import '../home/addon_home.dart' show AddonGenreGrid, AddonHome, NoMetadata, afterBuild;
import '../player/player_page.dart';

part 'search_bar.dart';
part 'search_idle.dart';
part 'search_results.dart';
part 'search_result_tiles.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.query});

  @visibleForTesting
  static Duration spellingPause = const Duration(milliseconds: 700);

  final String? query;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;
  Timer? _remember;
  String _query = '';

  String? _exact;

  String _before = '';
  bool _opening = false;
  PastedLink? get _link => PastedLink.parse(_text.text);

  @override
  void initState() {
    super.initState();
    installTmdbHelp();
    final q = widget.query?.trim() ?? '';
    if (q.isNotEmpty) {
      _text.text = q;
      _before = q;
      _query = q;
      _text.addListener(_onTyped);
      return;
    }
    _text.addListener(_onTyped);
    // Land with the cursor ready, once the page transition has settled.
    Future.delayed(const Duration(milliseconds: 350), () {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _remember?.cancel();
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _typing => _text.text.trim() != _query;

  void _onTyped() {
    final now = _text.text.trim(), before = _before;
    _before = now;
    final link = PastedLink.parse(now);
    if (link != null) {
      _debounce?.cancel();
      _remember?.cancel();
      setState(() => _query = '');
      if (now != before && now.length - before.length > 8 && PastedLink.parse(before) == null) _open(link);
      return;
    }
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () {
      final q = _text.text.trim();
      if (q == _query) return;
      setState(() {
        _query = q;
        if (q != _exact) _exact = null;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _remember?.cancel();
      _remember = Timer(const Duration(milliseconds: 1600), () => RecentSearches.add(q));
    });
  }

  Future<void> _open(PastedLink link) async {
    if (_opening) return;
    _opening = true;
    _focus.unfocus();
    try {
      await playPastedLink(context, link);
    } finally {
      _opening = false;
    }
  }

  void _searchFor(String q) {
    if (PastedLink.parse(q) case final link?) {
      _open(link);
      return;
    }
    _text.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    _debounce?.cancel();
    setState(() => _query = q.trim());
    RecentSearches.add(q);
  }

  void _clear() {
    _text.clear();
    _debounce?.cancel();
    setState(() => _query = '');
    _focus.requestFocus();
  }

  void _searchExactly(String q) {
    _debounce?.cancel();
    setState(() {
      _exact = q;
      _query = q;
    });
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final inset = Layout.inset(context);
    final top = Layout.topChrome(context) + (phone ? 12 : 34);
    final body = switch (_link) {
      final link? => _LinkCard(key: ValueKey('link/${link.isMagnet ? link.magnet!.hash : link.url}'), link: link, onPlay: () => _open(link)),
      _ when _query.isEmpty => _Idle(key: const ValueKey('idle'), onPick: _searchFor),
      _ when _exact == _query => _Results(key: ValueKey('q/$_query/exact'), query: _query, exact: true, onPick: _searchFor, onExact: _searchExactly),
      _ => _Results(key: ValueKey('q/$_query'), query: _query, onPick: _searchFor, onExact: _searchExactly),
    };

    final pushed = widget.query != null && Navigator.of(context).canPop();
    return ColoredBox(
      color: VyseColors.bg,
      child: Stack(children: [
        const Positioned(top: -260, left: 0, right: 0, child: Center(child: _Glow())),
        PageScrollbar(
          controller: _scroll,
          child: CustomScrollView(controller: _scroll, slivers: [
            if (pushed)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(inset - 8, top, 0, 0),
                  child: Align(alignment: Alignment.centerLeft, child: _BackLink(onTap: () => Navigator.of(context).maybePop())),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(inset, pushed ? 10 : top, pageRight(context), phone ? 18 : 30),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: FadeSlideIn(
                      offset: 14,
                      child: _SearchBar(
                        controller: _text,
                        focus: _focus,
                        busy: _link == null && _typing && _text.text.trim().isNotEmpty,
                        onClear: _clear,
                        onSubmit: _searchFor,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Lean.on
                  ? body
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 380),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, .02), end: Offset.zero).animate(a),
                          child: child,
                        ),
                      ),
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
                      child: body,
                    ),
            ),
            SliverToBoxAdapter(child: SizedBox(height: phone ? 110 + MediaQuery.paddingOf(context).bottom : 48)),
          ]),
        ),
      ]),
    );
  }
}

class _BackLink extends StatelessWidget {
  const _BackLink({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: hovered ? Colors.white.withValues(alpha: .1) : Colors.transparent),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.chevron_left_rounded, size: 20, color: hovered ? VyseColors.text : VyseColors.textDim),
        Text('Back', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textDim)),
      ]),
    ),
  );
}

class _LinkCard extends StatelessWidget {
  const _LinkCard({super.key, required this.link, required this.onPlay});
  final PastedLink link;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final magnet = link.isMagnet;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(magnet ? 'MAGNET LINK' : 'LINK', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: VyseColors.accent)),
        const SizedBox(height: 6),
        Text(link.what, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w800)),
        const SizedBox(height: 5),
        Text(
          magnet ? '${link.how}. You pick the file to play.' : '${link.how}. Plays in the player as it is.',
          style: TextStyle(fontSize: 13, height: 1.4, color: VyseColors.textDim),
        ),
      ],
    );
    final icon = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.accent.withValues(alpha: .14)),
      child: Icon(magnet ? Icons.hub_outlined : Icons.link_rounded, color: VyseColors.accent, size: 22),
    );
    final play = PillButton(label: 'Play', icon: Icons.play_arrow_rounded, primary: true, expand: phone, onTap: onPlay);
    return Padding(
      padding: EdgeInsets.fromLTRB(Layout.inset(context), 6, pageRight(context), 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Container(
            padding: EdgeInsets.all(phone ? 16 : 20),
            decoration: BoxDecoration(
              color: VyseColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: VyseColors.stroke),
            ),
            child: phone
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [icon, const SizedBox(width: 14), Expanded(child: details)]),
                      const SizedBox(height: 16),
                      play,
                    ],
                  )
                : Row(children: [icon, const SizedBox(width: 16), Expanded(child: details), const SizedBox(width: 16), play]),
          ),
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow();

  @override
  Widget build(BuildContext context) {
    final haze = VyseColors.haze(.15);
    if (Lean.weak || haze == null) return const SizedBox.shrink();
    return IgnorePointer(
        child: SizedBox(
          width: 900,
          height: 520,
          child: GradientBox(gradient: haze),
        ),
      );
  }
}
