import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show TvTheme, tvLook;
import '../../core/lean.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/latest_release.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../../dpad/dpad_root.dart' show DpadBackScope;
import '../../dpad/dpad_traversal.dart' show DpadStart;
import '../../widgets/browse_header.dart';
import '../../widgets/common.dart';
import '../../widgets/voice_search.dart';
import '../../widgets/media_rows.dart' show CardName, PosterGridDelegate, PosterNames, coverWidth, decodeWidth;
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart' show NetImage, VyseSearchField;
import '../../widgets/tv.dart' show TvButton, TvTabRow;
import '../../data/trackers/tracker_hub.dart';
import '../home/up_next.dart';
import '../player/player_page.dart';
import 'my_list_badge.dart';

part 'my_list_toolbar.dart';
part 'my_list_tiles.dart';
part 'my_list_pick.dart';

enum _Filter {
  all('All'),
  films('Films'),
  series('Series'),
  anime('Anime'),
  watching('In progress'),
  fresh('Not started');

  const _Filter(this.label);
  final String label;
}

enum _Sort {
  added('Recently added', Icons.schedule_rounded),
  title('Title A–Z', Icons.sort_by_alpha_rounded),
  year('Release year', Icons.calendar_today_rounded),
  rating('Rating', Icons.star_rounded),
  watched('Last watched', Icons.history_rounded),
  released('Recently released', Icons.new_releases_rounded);

  const _Sort(this.label, this.icon);
  final String label;
  final IconData icon;
}

String _left(Duration d) {
  final m = (d.inSeconds / 60).ceil();
  if (m <= 1) return 'Almost done';
  if (m < 60) return '$m min left';
  final r = m % 60;
  return r == 0 ? '${m ~/ 60} h left' : '${m ~/ 60} h $r min left';
}

void _play(BuildContext context, Media m, WatchEntry? progress) => openPlayer(
  context,
  m,
  episode: progress?.season != null && progress?.episode != null
      ? PlayerEpisode(season: progress!.season!, number: progress.episode!, name: progress.episodeName)
      : (m.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
);

class MyListPage extends StatefulWidget {
  const MyListPage({super.key});

  @override
  State<MyListPage> createState() => _MyListPageState();
}

class _MyListPageState extends State<MyListPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  _Filter _filter = _Filter.all;
  bool _selecting = false;
  final _selected = <String>{};

  /// The Select tool and the select bar's Done: focus moves between them as select mode starts and ends,
  /// since the bar replaces the toolbar under the focused control.
  final _selectTool = FocusNode(debugLabel: 'my list select');
  final _doneTool = FocusNode(debugLabel: 'my list done');
  final _bar = FocusNode(debugLabel: 'my list select bar', canRequestFocus: false, skipTraversal: true);

  _Sort get _sort => _Sort.values[AppSettings.myListSort.value.clamp(0, _Sort.values.length - 1)];
  bool get _grid => AppSettings.myListGrid.value;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    // As Continue watching asks: answers it already has are kept, so only new or stale shows are asked, one at a time;
    // asked again as progress or the list changes (a show watched elsewhere, or saved), as Continue watching does.
    WatchProgress.entries.addListener(_lookUp);
    MyList.items.addListener(_lookUp);
    _lookUp();
  }

  void _lookUp() => UpNext.lookUp(WatchProgress.entries.value);

  @override
  void dispose() {
    WatchProgress.entries.removeListener(_lookUp);
    MyList.items.removeListener(_lookUp);
    _scroll.dispose();
    _search.dispose();
    _selectTool.dispose();
    _doneTool.dispose();
    _bar.dispose();
    super.dispose();
  }

  List<SavedTitle> _visible(List<SavedTitle> all, Map<String, WatchEntry> progress) {
    final q = _search.text.trim().toLowerCase();
    final list = all.where((s) {
      final m = s.media;
      if (q.isNotEmpty && !m.title.toLowerCase().contains(q)) return false;
      return switch (_filter) {
        _Filter.all => true,
        _Filter.films => !m.isTv && !m.anime,
        _Filter.series => m.isTv && !m.anime,
        _Filter.anime => m.anime,
        _Filter.watching => progress.containsKey(m.key),
        _Filter.fresh => !progress.containsKey(m.key),
      };
    }).toList();
    switch (_sort) {
      case _Sort.added:
        list.sort((a, b) => b.added.compareTo(a.added));
      case _Sort.title:
        list.sort((a, b) => a.media.title.toLowerCase().compareTo(b.media.title.toLowerCase()));
      case _Sort.year:
        list.sort((a, b) => (b.media.year ?? '').compareTo(a.media.year ?? ''));
      case _Sort.rating:
        list.sort((a, b) => b.media.rating.compareTo(a.media.rating));
      case _Sort.watched:
        _sortByLastWatched(list);
      case _Sort.released:
        _sortByLatestRelease(list, all);
    }
    return list;
  }

  void _sortByLastWatched(List<SavedTitle> list) {
    final seen = <String, DateTime>{};
    for (final e in WatchProgress.entries.value) {
      final t = seen[e.media.key];
      if (t == null || e.updated.isAfter(t)) seen[e.media.key] = e.updated;
    }
    list.sort((a, b) {
      final ta = seen[a.media.key], tb = seen[b.media.key];
      if (ta != null && tb != null) return tb.compareTo(ta);
      if (ta != null || tb != null) return ta != null ? -1 : 1;
      return b.added.compareTo(a.added);
    });
  }

  void _sortByLatestRelease(List<SavedTitle> list, List<SavedTitle> all) {
    LatestRelease.refresh([for (final s in all) s.media]);
    final now = DateTime.now();
    int rank(DateTime? d) => d == null ? 2 : (d.isAfter(now) ? 1 : 0);
    list.sort((a, b) {
      final da = LatestRelease.of(a.media), db = LatestRelease.of(b.media);
      final ra = rank(da), rb = rank(db);
      if (ra != rb) return ra.compareTo(rb);
      return switch (ra) {
        0 => db!.compareTo(da!),
        1 => da!.compareTo(db!),
        _ => b.added.compareTo(a.added),
      };
    });
  }

  void _toggleSelect(String key) => setState(() {
    if (!_selected.remove(key)) _selected.add(key);
    if (_selected.isEmpty) _selecting = false;
  });

  void _startSelect([String? key]) {
    setState(() {
      _selecting = true;
      if (key != null) _selected.add(key);
    });
    // From the Select tool (a long-pressed card keeps its focus): the tool is about to go.
    if (key == null) _focusAfterFrame(_doneTool);
  }

  /// [toTool]: back to the Select tool even when focus isn't in the select bar now (after the Remove dialog).
  void _endSelect({bool toTool = false}) {
    final fromBar = toTool || _bar.hasFocus;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    if (fromBar) _focusAfterFrame(_selectTool);
  }

  void _focusAfterFrame(FocusNode node) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && node.context != null) node.requestFocus();
  });

  Future<void> _confirmRemove() async {
    final keys = {..._selected};
    if (keys.isEmpty) return;
    final n = keys.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: VyseColors.bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Remove ${n == 1 ? 'this title' : '$n titles'} from My List?', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: Text(
          "Your watch progress stays. You can save ${n == 1 ? 'it' : 'them'} again from ${n == 1 ? 'its' : 'their'} page.",
          style: TextStyle(color: VyseColors.textDim, height: 1.4),
        ),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(context, false), child: Text('Cancel', style: TextStyle(color: VyseColors.text))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF4D4F), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    TrackerHub.myListRemove(keys);
    _endSelect(toTool: true);
  }

  /// Back in select mode ends it, as Done does, before it would leave the page.
  bool _onBack() {
    if (!_selecting) return false;
    _endSelect();
    return true;
  }

  @override
  Widget build(BuildContext context) => DpadBackScope(onBack: _onBack, child: _page(context));

  Widget _page(BuildContext context) {
    final phone = Layout.isPhone(context);
    final ff = Layout.of(context);
    final side = BrowseLayout.side(context);
    final right = BrowseLayout.right(context);
    final top = BrowseLayout.top(context);

    return ListenableBuilder(
      listenable: Listenable.merge([MyList.items, WatchProgress.entries, AppSettings.myListGrid, AppSettings.myListSort, LatestRelease.dates, UpNext.answered]),
      builder: (context, _) {
        final all = MyList.items.value;
        // unfinished only: finished titles count as "not started" again here
        final progress = {for (final e in WatchProgress.entries.value) if (!e.finished && e.position > Duration.zero) e.media.key: e};
        final shown = _visible(all, progress);
        // Up next's cached answers, for every saved show (taken off Continue watching or not, however long ago):
        // caught up and the next isn't out yet (when, if known), or finished the last one played and the next is out
        final entries = {for (final e in WatchProgress.entries.value) e.media.key: e};
        final airing = <String, _Airing>{
          for (final e in entries.values) e.media.key: ?UpNext.notOut(e, listed: true),
        };
        final next = <String, PlayerEpisode>{
          for (final e in entries.values) e.media.key: ?UpNext.of(e, listed: true),
        };
        // the rest: not started (where it starts, or when it premieres), or its episode marked unwatched again
        final start = <String, PlayerEpisode>{};
        for (final s in all) {
          final k = s.media.key;
          if (progress.containsKey(k) || airing.containsKey(k) || next.containsKey(k)) continue;
          final f = listedFallback(s.media, entries[k]);
          if (f.airing case final a?) airing[k] = a;
          if (f.next case final n?) next[k] = n;
          if (f.start case final n?) start[k] = n;
        }
        _selected.removeWhere((k) => !all.any((s) => s.media.key == k));

        final posterMax = switch (ff) {
          FormFactor.phone => 120.0,
          FormFactor.tablet => 156.0,
          FormFactor.desktop => (MediaQuery.sizeOf(context).width * .11).clamp(160.0, 205.0),
        };

        final counts = {
          for (final f in _Filter.values)
            f: switch (f) {
              _Filter.all => all.length,
              _Filter.films => all.where((s) => !s.media.isTv && !s.media.anime).length,
              _Filter.series => all.where((s) => s.media.isTv && !s.media.anime).length,
              _Filter.anime => all.where((s) => s.media.anime).length,
              _Filter.watching => all.where((s) => progress.containsKey(s.media.key)).length,
              _Filter.fresh => all.where((s) => !progress.containsKey(s.media.key)).length,
            },
        };

        return PageScrollbar(
          controller: _scroll,
          child: CustomScrollView(controller: _scroll, slivers: [
            SliverToBoxAdapter(
              child: _Header(
                items: all,
                inProgress: all.where((s) => progress.containsKey(s.media.key)).length,
                top: top,
                side: side,
                right: right,
                onPick: all.isEmpty ? null : () => _pickForMe(context, shown.isNotEmpty ? shown : all, progress),
              ),
            ),
            if (all.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 0, right, BrowseLayout.belowTools),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: _selecting
                          ? Focus(
                              key: const ValueKey('select'),
                              focusNode: _bar,
                              child: _SelectBar(
                                count: _selected.length,
                                total: shown.length,
                                doneFocus: _doneTool,
                                onAll: () => setState(() => _selected.addAll(shown.map((s) => s.media.key))),
                                onNone: () => setState(_selected.clear),
                                onRemove: _selected.isEmpty ? null : _confirmRemove,
                                onCancel: () => _endSelect(toTool: true),
                              ),
                            )
                          : _Toolbar(
                              key: const ValueKey('tools'),
                              search: _search,
                              filter: _filter,
                              sort: _sort,
                              grid: _grid,
                              phone: phone,
                              counts: counts,
                              onFilter: (f) => setState(() => _filter = f),
                              onSort: (s) => AppSettings.myListSort.set(s.index),
                              onGrid: (g) => AppSettings.myListGrid.set(g),
                              onSelect: () => _startSelect(),
                              selectFocus: _selectTool,
                            ),
                    ),
                    // (a TV's filters: TV tabs in a row of their own, kept in select mode so the grid doesn't move)
                    if (tvLook) ...[
                      const SizedBox(height: BrowseLayout.rowGap),
                      _FilterTabs(filter: _filter, counts: counts, onFilter: (f) => setState(() => _filter = f)),
                    ],
                  ]),
                ),
              ),
            if (all.isEmpty)
              SliverToBoxAdapter(child: _Empty(side: side, right: right))
            else if (shown.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 40, right, 40),
                  child: Column(children: [
                    Icon(Icons.filter_alt_off_outlined, size: 34, color: VyseColors.textFaint),
                    SizedBox(height: 12),
                    Text('Nothing here matches', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    SizedBox(height: 4),
                    Text('Try another filter or search', style: TextStyle(fontSize: 14, color: VyseColors.textDim)),
                  ]),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 0, right, 0),
                sliver: _grid
                    ? ValueListenableBuilder<bool>(
                        valueListenable: PosterNames.changes,
                        builder: (context, _, _) {
                          final named = PosterNames.on;
                          return SliverGrid(
                            gridDelegate: PosterGridDelegate(
                              maxCrossAxisExtent: posterMax,
                              extra: named ? CardName.heightOf(context) : 0,
                              mainAxisSpacing: 14,
                              crossAxisSpacing: 12,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, i) {
                                final s = shown[i];
                                return FadeSlideIn(
                                  key: ValueKey('g/${s.media.key}'),
                                  delay: Duration(milliseconds: 18 * (i % 14)),
                                  offset: 8,
                                  child: _PosterTile(
                                    item: s,
                                    progress: progress[s.media.key],
                                    airing: airing[s.media.key],
                                    next: next[s.media.key],
                                    start: start[s.media.key],
                                    selecting: _selecting,
                                    selected: _selected.contains(s.media.key),
                                    named: named,
                                    first: i == 0,
                                    onTap: () => _selecting ? _toggleSelect(s.media.key) : openDetails(context, s.media, heroTag: 'mylist/${s.media.key}'),
                                    onLongPress: () => _selecting ? _toggleSelect(s.media.key) : _startSelect(s.media.key),
                                  ),
                                );
                              },
                              childCount: shown.length,
                            ),
                          );
                        },
                      )
                    : SliverGrid(
                        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 760,
                          mainAxisExtent: phone ? 118 : 152,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 14,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            final s = shown[i];
                            return FadeSlideIn(
                              key: ValueKey('r/${s.media.key}'),
                              delay: Duration(milliseconds: 22 * (i % 10)),
                              offset: 8,
                              child: _RowTile(
                                item: s,
                                progress: progress[s.media.key],
                                airing: airing[s.media.key],
                                next: next[s.media.key],
                                start: start[s.media.key],
                                phone: phone,
                                first: i == 0,
                                selecting: _selecting,
                                selected: _selected.contains(s.media.key),
                                onTap: () => _selecting ? _toggleSelect(s.media.key) : openDetails(context, s.media),
                                onLongPress: () => _selecting ? _toggleSelect(s.media.key) : _startSelect(s.media.key),
                              ),
                            );
                          },
                          childCount: shown.length,
                        ),
                      ),
              ),
            SliverToBoxAdapter(child: SizedBox(height: phone ? 110 + MediaQuery.paddingOf(context).bottom : 48)),
          ]),
        );
      },
    );
  }

  void _pickForMe(BuildContext context, List<SavedTitle> pool, Map<String, WatchEntry> progress) => showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Pick for me',
    barrierColor: Colors.black.withValues(alpha: .7),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialog, _, _) => _PickForMe(
      pool: pool,
      progress: progress,
      onPlay: (m, p) {
        Navigator.of(dialog).pop();
        _play(context, m, p);
      },
      onDetails: (m) {
        Navigator.of(dialog).pop();
        openDetails(context, m);
      },
    ),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
    ),
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.side, required this.right});
  final double side;
  final double right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(side, 40, right, 40),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(children: [
          SizedBox(
            height: 150,
            width: 230,
            child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: Lean.weak ? null : [BoxShadow(color: VyseColors.accent.withValues(alpha: .18), blurRadius: 50, spreadRadius: 6)],
                ),
              ),
              for (final side in const [-1.0, 1.0])
                Transform.translate(
                  offset: Offset(side * 44, 8),
                  child: Transform.rotate(
                    angle: side * .16,
                    child: Container(
                      width: 72,
                      height: 108,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [VyseColors.surface, VyseColors.bg],
                        ),
                        border: Border.all(color: VyseColors.ink.withValues(alpha: .07)),
                        boxShadow: Lean.weak ? null : const [BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 6))],
                      ),
                    ),
                  ),
                ),
              Container(
                width: 84,
                height: 126,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF242838), VyseColors.surface],
                  ),
                  border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
                  boxShadow: Lean.weak ? null : const [BoxShadow(color: Color(0xB3000000), blurRadius: 20, offset: Offset(0, 10))],
                ),
                child: Icon(Icons.bookmark_add_rounded, color: VyseColors.accent, size: 32),
              ),
            ]),
          ),
          const SizedBox(height: 22),
          const Text('Your list is empty', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            'Select + or Save on any film or series and it lands here, ready for later.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.4, color: VyseColors.textDim),
          ),
          const SizedBox(height: 18),
          const DpadStart(child: PillButton(label: 'Find something', icon: Icons.search_rounded, onTap: openSearchSection)),
        ]),
      ),
    ),
  );
}
