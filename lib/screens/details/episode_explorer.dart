import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/lean.dart';
import '../../core/nav_sections.dart' show NavLayout;
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../data/app_settings.dart';
import '../../data/catalog/episode_source.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/downloads/episode_batch.dart';
import '../../data/playback/watch_progress.dart';
import '../../dpad/dpad_traversal.dart' show Dpad, DpadRail, DpadStart;
import '../home/up_next.dart';
import '../player/player_page.dart';
import '../../widgets/common.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import '../../widgets/tv.dart' show TvButton;
import '../../widgets/watched_marks.dart';
import 'episode_timeline.dart';

part 'episode_season_controls.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class EpisodeExplorer extends StatefulWidget {
  const EpisodeExplorer({super.key, required EpisodeSource this.source, required this.seasons, this.lastOut})
    : episodes = null,
      backdrop = null,
      onPlay = null,
      marks = null;

  const EpisodeExplorer.list({super.key, required Future<List<Episode>> this.episodes, this.backdrop, this.onPlay, this.marks})
    : source = null,
      seasons = const [],
      lastOut = null;

  final EpisodeSource? source;
  Media? get show => source?.show;
  final List<Season> seasons;

  /// TMDB's last episode aired ([MediaDetails.lastOut]): one the seasons count after it isn't where they open.
  final EpisodeSpot? lastOut;
  final Future<List<Episode>>? episodes;
  final void Function(Episode episode)? onPlay;

  final String? backdrop;

  /// List mode: the title the episodes are marked watched under (season 0).
  final Media? marks;

  @override
  State<EpisodeExplorer> createState() => _EpisodeExplorerState();
}

class _EpisodeExplorerState extends State<EpisodeExplorer> with SingleTickerProviderStateMixin {
  Season? _season;
  late Future<List<Episode>> _episodes;
  int _picked = 0;

  /// The episodes open where the show carries on (TMDB's own season and number, in the order tried); [_placed] once
  /// the season showing has been placed on one. Asked again as Up next answers, until the viewer moves.
  List<EpisodeSpot> _aims = const [];
  bool _placed = true;
  bool _moved = false;

  /// Back from a page that covered this one (the player, its sources): what was played there moves the episodes on,
  /// even with the ring in them (focus comes back to the Play that opened it) or after the viewer browsed. Until the
  /// progress has had its say ([_again]) or a few seconds have gone by.
  bool _away = false;
  ValueListenable<bool>? _ticking;
  Timer? _awayEnds;
  bool _window = false;
  bool _found = false;
  FocusNode? _was;
  int _start = 0;
  int _size = 1 << 30;
  final _focus = FocusNode();
  final _goto = TextEditingController();

  // Keyed "<preview no>/<button>" so the explorer's own keys can carry the ring to the same button of the next
  // preview; a new set per preview, since the old one fades out and a held arrow can return to it.
  final _buttons = <String, FocusNode>{};
  int _shownNo = 0;
  String? _shownKey;
  FocusNode _button(String which) => _buttons.putIfAbsent('$_shownNo/$which', () => FocusNode(debugLabel: 'episode $which'));

  void _counted(String key) {
    if (key == _shownKey) return;
    _shownKey = key;
    _shownNo++;
    _buttons.removeWhere((k, n) {
      final old = int.parse(k.split('/').first) < _shownNo - 30;
      if (old) n.dispose();
      return old;
    });
  }

  late final _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))..addListener(() => setState(() {}));
  double _from = 0, _to = 0;

  double get _shown => _slide.isAnimating ? _from + (_to - _from) * Curves.easeOutCubic.transform(_slide.value) : _start.toDouble();

  @override
  void initState() {
    super.initState();
    final (season, aims) = _opening();
    _season = season;
    _aims = aims;
    _placed = aims.isEmpty;
    _episodes = widget.episodes ?? _load(season!);
    UpNext.answered.addListener(_again);
    WatchProgress.entries.addListener(_again);
    FocusManager.instance.addListener(_focusMoved);
    final entry = _entry;
    if (entry != null && UpNext.couldHaveNext(entry) && UpNext.of(entry) == null && !UpNext.asking(entry)) {
      UpNext.lookUp(WatchProgress.entries.value);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ticking = TickerMode.getNotifier(context);
    if (ticking == _ticking) return;
    _ticking?.removeListener(_coveredOrBack);
    _ticking = ticking..addListener(_coveredOrBack);
  }

  /// Another page covering this one turns its tickers off; they come back on as that page goes.
  void _coveredOrBack() {
    _awayEnds?.cancel();
    if (!_ticking!.value) {
      _away = true;
      return;
    }
    if (!_away) return;
    // showing again: what was played up there is looked at now, and again as the player's last save lands
    WidgetsBinding.instance.addPostFrameCallback((_) => _again());
    _awayEnds = Timer(const Duration(seconds: 3), () => _away = false);
  }

  WatchEntry? get _entry => switch (widget.show ?? widget.marks) {
    final title? => WatchProgress.find(title),
    null => null,
  };

  /// The episode the details' Play pill would play (UpNext.landing), else the last one played, in a season this list
  /// has (a layout can show it under another); none of them: season 1's first.
  (Season?, List<EpisodeSpot>) _opening() {
    final entry = _entry;
    final last = entry == null || entry.blank || entry.season == null || entry.episode == null ? null : (entry.season!, entry.episode!);
    final next = switch (entry == null ? null : UpNext.landing(entry, seasons: widget.seasons, lastOut: widget.lastOut)) {
      final e? => (e.season, e.number),
      null => null,
    };
    final aims = [?next, if (last != next) ?last];
    final seasons = widget.seasons;
    if (seasons.isEmpty) return (null, aims);
    final show = widget.show;
    for (final (i, aim) in aims.indexed) {
      final number = show == null ? aim.$1 : SeasonLayouts.shown(show, aim.$1, aim.$2).$1;
      final season = seasons.where((s) => s.number == number).firstOrNull;
      if (season != null) return (season, aims.sublist(i));
    }
    return (seasons.firstWhere((s) => s.number == 1, orElse: () => seasons.first), const []);
  }

  /// Up next answered, or the progress moved on: placed again, unless the viewer has moved or is in the episodes. Back
  /// from a page that covered this one (the player) it is placed again all the same, the ring going along.
  void _again() {
    if (!mounted) return;
    if (_away && !(_ticking?.value ?? true)) return; // covered: looked at on the way back
    final back = _away;
    // (on the way back the ring is still up there: where it lands is what this page's scope remembers)
    final ringHere = _inHere(FocusManager.instance.primaryFocus) || (back && _inHere(FocusScope.of(context).focusedChild));
    if (!back && (_moved || ringHere)) return;
    final (season, aims) = _opening();
    final first = aims.firstOrNull;
    if (season == _season && first == _aims.firstOrNull) return;
    _slide.stop();
    if (back && ringHere) {
      // the ring goes along, onto the Play of the episode now showing
      WidgetsBinding.instance.addPostFrameCallback((_) => _ringOnPlay());
    }
    setState(() {
      _moved = false;
      _aims = aims;
      _placed = aims.isEmpty;
      if (season != _season) {
        _season = season;
        _episodes = _load(season!);
      }
      _picked = 0;
      _start = 0;
      _found = false;
    });
  }

  void _ringOnPlay([int tries = 8]) {
    if (!mounted) return;
    final play = _buttons['$_shownNo/play'];
    if (play != null && play.context != null && play.canRequestFocus) {
      play.requestFocus();
    } else if (tries > 0) {
      // (the season's episodes may still be on their way)
      WidgetsBinding.instance.addPostFrameCallback((_) => _ringOnPlay(tries - 1));
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  bool _inHere(FocusNode? n) => n?.context?.findAncestorStateOfType<_EpisodeExplorerState>() == this;

  /// Down into the seasons (the kit enters a column at its top): on a TV the ring goes on to the episode placed, once
  /// it's where the show carries on and the viewer hasn't moved.
  void _focusMoved() {
    final now = FocusManager.instance.primaryFocus, was = _was;
    _was = now;
    if (!tvLook || _moved || !_found || now == null || was == null || was.context == null || now.context == null) return;
    if (!_inHere(now) || _inHere(was) || now.context!.findAncestorWidgetOfExactType<_SeasonNumber>() == null) return;
    if (was.rect.bottom > now.rect.top + 1) return;
    final shown = _shownNo;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final n = _buttons['$shown/play'];
      if (!mounted || _moved || n == null || n.context == null || !n.canRequestFocus || FocusManager.instance.primaryFocus != now) return;
      Dpad.giveFocus(n);
    });
  }

  void _moveTo(int start, {bool glide = true}) {
    _moved = true;
    if (!glide || Lean.on) {
      _slide.stop();
      setState(() => _start = start);
      return;
    }
    _from = _shown;
    _to = start.toDouble();
    _start = start;
    _slide.forward(from: 0);
  }

  void _select(int i, int count) {
    _moved = true;
    final picked = i.clamp(0, count - 1);
    var start = _start;
    if (picked < start) start = picked;
    if (picked >= start + _size) start = picked - _size + 1;
    setState(() => _picked = picked);
    if (start != _start) _moveTo(start);
  }

  /// A failed season shows an error with Try again (picking the same season again does nothing).
  Future<List<Episode>> _load(Season s) => widget.source!.season(s.number);

  void _retry() {
    final season = _season;
    if (season == null) return;
    setState(() => _episodes = _load(season));
  }

  void _pickSeason(Season s) {
    if (s == _season) return;
    _slide.stop();
    _moved = _placed = true;
    setState(() {
      _season = s;
      _episodes = _load(s);
      _picked = 0;
      _start = 0;
    });
  }

  @override
  void dispose() {
    UpNext.answered.removeListener(_again);
    WatchProgress.entries.removeListener(_again);
    _ticking?.removeListener(_coveredOrBack);
    _awayEnds?.cancel();
    FocusManager.instance.removeListener(_focusMoved);
    _slide.dispose();
    _focus.dispose();
    _goto.dispose();
    for (final n in _buttons.values) {
      n.dispose();
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e, List<Episode> eps) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final count = eps.length;
    final from = _picked.clamp(0, count - 1);
    if (e.logicalKey == LogicalKeyboardKey.arrowRight && _picked < count - 1) {
      _select(_picked + 1, count);
    } else if (e.logicalKey == LogicalKeyboardKey.arrowLeft && _picked > 0) {
      _select(_picked - 1, count);
    } else {
      return KeyEventResult.ignored;
    }
    if (_picked != from) _carry();
    return KeyEventResult.handled;
  }

  /// Left to the kit, focus went to the nearest button, and a shorter title moved Play's spot onto the mark.
  void _carry() {
    final was = _shownNo;
    final which = [for (final w in const ['play', 'mark']) if (_buttons['$was/$w']?.hasPrimaryFocus ?? false) w].firstOrNull;
    if (which == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _shownNo == was) return;
      // An episode not out yet has no mark and its Play takes no focus: the kit decides then.
      for (final w in [which, 'play']) {
        final n = _buttons['$_shownNo/$w'];
        if (n != null && n.context != null && n.canRequestFocus && n.context!.mounted) {
          Dpad.giveFocus(n);
          return;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final seasons = widget.seasons;

    // Back from the episode lands on the season showing, not whichever season is level with it.
    final index = phone
        ? DpadRail(
            child: SizedBox(
              height: 74,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final s in seasons)
                    _SeasonNumber(season: s, selected: s == _season, horizontal: true, onTap: () => _pickSeason(s)),
                ],
              ),
            ),
          )
        : DpadRail(
            axis: Axis.vertical,
            child: SizedBox(
              width: 180,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: EdgeFade(
                  shader: (r) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0, .88, 1],
                  ).createShader(r),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: 30),
                    children: [
                      for (final s in seasons) _SeasonNumber(season: s, selected: s == _season, onTap: () => _pickSeason(s)),
                    ],
                  ),
                ),
              ),
            ),
          );

    final stage = FutureBuilder<List<Episode>>(
      future: _episodes,
      builder: (context, snap) {
        if (snap.hasError && snap.connectionState == ConnectionState.done) {
          final canRetry = _season != null && widget.source != null;
          return SizedBox(
            height: 200,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _season == null ? "Couldn't load the episodes." : "Couldn't load this season's episodes.",
                    style: TextStyle(color: VyseColors.textDim),
                  ),
                  if (canRetry) ...[
                    const SizedBox(height: 14),
                    tvLook ? TvButton(icon: Icons.refresh_rounded, label: 'Try again', onTap: _retry) : TextButton(onPressed: _retry, child: const Text('Try again')),
                  ],
                ],
              ),
            ),
          );
        }
        final eps = snap.data;
        if (eps == null) {
          return SizedBox(
            height: 320,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: VyseColors.textDim)),
          );
        }
        if (eps.isEmpty) {
          return SizedBox(
            height: 200,
            child: Center(
              child: Text(
                _season == null ? 'No episodes listed yet.' : 'No episodes listed for this season yet.',
                style: TextStyle(color: VyseColors.textDim),
              ),
            ),
          );
        }
        if (!_placed) {
          // Placed once its episodes are here, the window round it once its size is known (no glide).
          _placed = true;
          for (final aim in _aims) {
            final k = eps.indexWhere((e) => (e.season, e.number) == aim);
            if (k < 0) continue;
            _picked = k;
            _window = _found = true;
            break;
          }
        }
        final i = _picked.clamp(0, eps.length - 1);
        _counted('${_season?.number}/${eps[i].shownNumber}');
        final title = widget.show ?? widget.marks;
        return ValueListenableBuilder<List<WatchEntry>>(
          valueListenable: WatchProgress.entries,
          builder: (context, _, _) {
            final entry = title == null ? null : WatchProgress.find(title);
            bool seen(Episode e) => entry?.seen(WatchProgress.itemKey(season: e.season, episode: e.number)) ?? false;
            EpisodeMark mark(Episode e) => (season: e.season, number: e.number, name: e.name, runtime: e.runtime);
            final out = [for (final e in eps) if (!e.upcoming) e];
            final seenOut = out.where(seen).length;
            final whole = seenOut == out.length;
            final focusBlock = Focus(
          focusNode: _focus,
          onKeyEvent: (n, e) => _onKey(n, e, eps),
          child: DpadRail(
           axis: Axis.vertical,
           child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                // Lean: the next episode replaces this one outright, as the details tabs do.
                duration: Lean.time(const Duration(milliseconds: 260)),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(.015, 0), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                layoutBuilder: (current, previous) =>
                    Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
                child: _Preview(
                  key: ValueKey('${_season?.number}/${eps[i].shownNumber}'),
                  show: widget.show,
                  season: _season,
                  episode: eps[i],
                  backdrop: widget.backdrop,
                  onPlay: widget.onPlay,
                  compact: phone,
                  seen: seen(eps[i]),
                  onMark: title == null || eps[i].upcoming ? null : () {
                    _moved = true;
                    setEpisodesWatched(context, title, [mark(eps[i])], watched: !seen(eps[i]));
                  },
                  playNode: _button('play'),
                  markNode: _button('mark'),
                ),
              ),
              const SizedBox(height: 26),
              LayoutBuilder(
                builder: (context, box) {
                  // About one stop per 34px, 12-30 stops; anything longer gets the zoom window.
                  _size = phone ? 12 : (box.maxWidth / 34).floor().clamp(12, 30);
                  final long = eps.length > _size;
                  final last = math.max(0, eps.length - _size);
                  if (_window) {
                    _window = false;
                    _slide.stop();
                    _start = (i - _size ~/ 2).clamp(0, last);
                  }
                  final target = long ? _start.clamp(0, last) : 0;
                  // mid-glide the window sits between two episodes: one extra stop slides in
                  final pos = long ? _shown.clamp(0.0, last.toDouble()) : 0.0;
                  final start = pos.floor();
                  final shift = pos - start;
                  final end = long ? math.min(eps.length, start + _size + (shift > 0 ? 1 : 0)) : eps.length;
                  void pick(int k) {
                    _moved = true;
                    if (k != _picked) setState(() => _picked = k);
                    _focus.requestFocus();
                  }

                  final timeline = EpisodeTimeline(
                    episodes: eps.sublist(start, end),
                    offset: start,
                    slots: long ? _size : eps.length,
                    shift: shift,
                    picked: i,
                    onPick: pick,
                    seen: {for (final e in eps) if (seen(e)) e.shownNumber},
                  );
                  if (!long) return timeline;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EpisodeRangeBar(
                        total: eps.length,
                        start: target,
                        size: _size,
                        picked: i,
                        goto: _goto,
                        onMove: (v) => _moveTo(v, glide: false),
                        onStep: _moveTo,
                        onJump: (k) => _select(k, eps.length),
                      ),
                      const SizedBox(height: 10),
                      timeline,
                    ],
                  );
                },
              ),
            ],
          ),
          ),
        );
            if (title == null || out.isEmpty) return focusBlock;
            // Outside the explorer's own keys: Left and Right here don't change the episode.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                focusBlock,
                const SizedBox(height: 16),
                _SeasonMarks(
                  seen: seenOut,
                  out: out.length,
                  whole: _season != null,
                  done: whole,
                  onTap: () {
                    _moved = true;
                    setEpisodesWatched(
                      context,
                      title,
                      [for (final e in out) mark(e)],
                      watched: !whole,
                      what: _season == null ? 'All episodes' : _season!.label,
                    );
                  },
                  onDownloadBatch: NavLayout.downloadsHere && widget.show != null && _season != null
                      ? () => _downloadSeasonBatch(context, widget.show!, _season!, out, seen)
                      : null,
                ),
              ],
            );
          },
        );
      },
    );

    if (seasons.isEmpty) return stage;
    final show = widget.show;
    final layouts = show != null && SeasonLayouts.groups(show).isNotEmpty ? _LayoutMenu(show: show) : null;
    if (phone) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (layouts != null) ...[layouts, const SizedBox(height: 12)],
        index,
        const SizedBox(height: 18),
        stage,
      ]);
    }
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        index,
        Container(width: 1, height: 400, margin: const EdgeInsets.symmetric(horizontal: 34), color: VyseColors.ink.withValues(alpha: .07)),
        Expanded(child: stage),
      ],
    );
    if (layouts == null) return body;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [layouts, const SizedBox(height: 18), body]);
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    super.key,
    required this.show,
    required this.season,
    required this.episode,
    required this.compact,
    this.backdrop,
    this.onPlay,
    this.seen = false,
    this.onMark,
    this.playNode,
    this.markNode,
  });
  final Media? show; // null: played by [onPlay] (anime)
  final bool seen;

  final FocusNode? playNode;
  final FocusNode? markNode;

  final VoidCallback? onMark;
  final Season? season; // null: numbered straight through
  final Episode episode;
  final String? backdrop;
  final void Function(Episode episode)? onPlay;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final e = episode;
    final s = season, show = this.show;
    final code = s == null
        ? 'EPISODE ${e.shownNumber.toString().padLeft(2, '0')}'
        : 'S${s.number.toString().padLeft(2, '0')}  ·  E${e.shownNumber.toString().padLeft(2, '0')}';
    final art = e.stillUrl('w780') ?? show?.backdrop() ?? backdrop;
    final still = AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: VyseColors.surfaceHi,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 30, offset: const Offset(0, 14))],
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (art != null)
              LayoutBuilder(
                builder: (context, c) => CachedNetworkImage(
                  imageUrl: art,
                  httpHeaders: NetImage.effectiveHeaders(art),
                  fit: BoxFit.cover,
                  memCacheWidth: NetImage.decodeWidthFor(context, c.maxWidth, most: 3840),
                  fadeInDuration: const Duration(milliseconds: 250),
                  placeholder: (_, _) => ColoredBox(color: VyseColors.surfaceHi),
                ),
              ),
            Positioned(
              right: 14,
              bottom: -6,
              child: Text(
                e.shownNumber.toString().padLeft(2, '0'),
                style: TextStyle(
                  fontSize: compact ? 64 : 96,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -4,
                  color: VyseColors.ink.withValues(alpha: .18),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(code, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.6, color: VyseColors.accent)),
        const SizedBox(height: 8),
        Text(
          e.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: compact ? 22 : 28, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.1),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (e.aired != null)
              Text(
                '${e.upcoming ? 'Airs ' : ''}${e.aired!.day} ${_months[e.aired!.month - 1]} ${e.aired!.year}',
                style: TextStyle(fontSize: 13, color: VyseColors.textSoft),
              ),
            if (e.runtime != null && e.runtime! > 0)
              Text(fmtRuntime(e.runtime!), style: TextStyle(fontSize: 13, color: VyseColors.textSoft)),
            if (e.rating > 0 && !AppSettings.hideSpoilers.value)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.star_rounded, size: 15, color: VyseColors.star),
                  const SizedBox(width: 3),
                  Text(
                    e.rating.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: VyseColors.star),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder<bool>(
          valueListenable: AppSettings.hideSpoilers,
          builder: (context, hide, _) => Text(
            hide ? 'Episode synopsis hidden by Spoiler Guard.' : (e.overview.isEmpty ? 'No synopsis yet.' : e.overview),
            maxLines: compact ? 4 : 5,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, height: 1.6, color: VyseColors.textSoft),
          ),
        ),
        if (show != null && s != null) ...[
          const SizedBox(height: 18),
          // Listed dates are sometimes wrong and sources may have it already, so a future episode can still be tried.
          _PlayEpisode(
            focusNode: playNode,
            label: e.upcoming ? 'Try E${e.shownNumber}' : 'Play E${e.shownNumber}',
            enabled: true,
            onTap: () => openPlayer(
              context,
              show,
              episode: PlayerEpisode(season: e.season, number: e.number, name: e.name, runtime: e.runtime),
            ),
          ),
        ] else if (onPlay != null) ...[
          const SizedBox(height: 18),
          _PlayEpisode(focusNode: playNode, label: e.upcoming ? 'Try E${e.shownNumber}' : 'Play E${e.shownNumber}', enabled: true, onTap: () => onPlay!(e)),
        ],
        // Under Play, not beside it: Left and Right from Play change the episode.
        if (onMark != null) ...[
          const SizedBox(height: 10),
          _MarkEpisode(seen: seen, onTap: onMark!, focusNode: markNode),
        ],
      ],
    );

    if (compact) return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [still, const SizedBox(height: 18), info]);
    return LayoutBuilder(
      builder: (context, c) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: math.min(560, c.maxWidth * .52), child: still),
          const SizedBox(width: 30),
          Expanded(child: info),
        ],
      ),
    );
  }
}

class _PlayEpisode extends StatelessWidget {
  const _PlayEpisode({required this.label, required this.enabled, required this.onTap, this.focusNode});
  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  // On a TV a TvButton: the near-white pill below is what focus looks like there, so at rest it
  // read as focused. Outlined, so it is plainly filled only under focus.
  @override
  Widget build(BuildContext context) => tvLook
      ? TvButton.outlined(
          icon: enabled ? Icons.play_arrow_rounded : Icons.schedule_rounded,
          label: label,
          onTap: enabled ? onTap : null,
          focusNode: focusNode,
          railEntry: true,
        )
      : Pressable(
    onTap: enabled ? onTap : null,
    focusNode: focusNode,
    railEntry: true,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : 1,
      duration: const Duration(milliseconds: 120),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 42,
        padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
        decoration: BoxDecoration(
          color: !enabled ? VyseColors.ink.withValues(alpha: .08) : (hovered ? Colors.white : const Color(0xFFF1F1F5)),
          borderRadius: BorderRadius.circular(21),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: enabled ? VyseColors.accent : VyseColors.ink.withValues(alpha: .24), shape: BoxShape.circle),
              child: Icon(enabled ? Icons.play_arrow_rounded : Icons.schedule_rounded, size: 18, color: Colors.black),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: enabled ? Colors.black : VyseColors.textDim),
            ),
          ],
        ),
      ),
    ),
  );
}
