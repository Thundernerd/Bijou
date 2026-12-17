import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout.dart';
import '../../core/nav.dart' show openStremioLink;
import '../../core/theme.dart';
import '../../core/tv_theme.dart' show tvLook;
import '../../core/platform/apple_tv.dart' show AppleTv;
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/platform/tizen_tv.dart' show LinuxTv;
import '../../core/lean.dart';
import '../../data/anime/anilist.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/source_queue.dart';
import '../../data/sources/debrid/debrid.dart' show Debrid;
import '../../data/sources/badges.dart';
import '../../data/sources/last_source.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/sources/torrents.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/dialogs/link_qr.dart';
import '../../widgets/dialogs/p2p_consent.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import '../../data/catalog/episode_source.dart';
import 'player_page.dart';
import '../profile/profile_page.dart';
import '../../core/interface_scale.dart' show InterfaceScale;
import 'source_row.dart';

export 'source_row.dart' show AddonLogo, BadgeRow;

part 'sources_widgets.dart';

/// [again]: the source it was last played from (Continue watching), played again once its addon answers with it.
Future<void> openSources(BuildContext context, Media media, {PlayerEpisode? episode, int? runtime, AnimeTarget? anime, LastSource? again}) =>
    Navigator.of(context, rootNavigator: true).push(_fade(SourcesPage(media: media, episode: episode, runtime: runtime, anime: anime, again: again), name: SourcesPage.route));

PageRouteBuilder<void> _fade(Widget page, {String? name}) => PageRouteBuilder(
  settings: RouteSettings(name: name),
  transitionDuration: const Duration(milliseconds: 320),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, a, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
    child: child,
  ),
);

enum _Sort {
  addon('Addon order'),
  seeders('Most seeded'),
  largest('Largest first'),
  smallest('Smallest first'),
  quality('Highest quality');

  const _Sort(this.label);
  final String label;
}

enum _Size {
  small('Under 2 GB', 0, 2e9),
  medium('2–10 GB', 2e9, 10e9),
  large('10–30 GB', 10e9, 30e9),
  huge('Over 30 GB', 30e9, double.infinity);

  const _Size(this.label, this.min, this.max);
  final String label;
  final double min;
  final double max;
  bool has(AddonStream s) => s.size != null && s.size! >= min && s.size! < max;
}

enum _Kind {
  instant('Instant'),
  p2p('Peer to peer');

  const _Kind(this.label);
  final String label;
  bool has(AddonStream s) => this == p2p ? s.torrent : !s.torrent;
}

String _bucket(AddonStream s) => s.bucket;

const _qualities = ['4K', '1080p', '720p', 'SD'];
const _sourceTypes = ['Remux', 'BluRay', 'WEB-DL', 'WEBRip', 'HDTV', 'DVD', 'Cam'];

class _Result {
  bool loading = true;
  bool covered = true;
  String? error;
  List<AddonStream> streams = const [];
  int torrents = 0;
}

class _Info {
  const _Info({required this.title, required this.show, this.episode, this.overview = '', this.art, this.meta = const []});
  final String title;
  final String show;
  final String? episode;
  final String overview;
  final String? art;
  final List<String> meta;
}

class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.media, this.episode, this.runtime, this.anime, this.overlay = false, this.playing, this.onPick, this.onClose, this.again});
  final Media media;

  final LastSource? again;

  final PlayerEpisode? episode;
  final int? runtime;
  final AnimeTarget? anime;

  /// Inside the player, over the video still playing: see-through, no art.
  final bool overlay;

  final AddonStream? playing;
  final ValueChanged<AddonPick>? onPick;
  final VoidCallback? onClose;

  /// A player minimized from a source picked here takes this page with it.
  static const route = 'sources';

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  // (growable: the addon whose details carry streams of their own joins it)
  late final List<Addon> _addons = [...Addons.streamAddons];
  late final Map<String, _Result> _results = {
    for (final a in _addons)
      a.manifestUrl: _initialResult(a),
  };

  _Result _initialResult(Addon a) {
    final prelimType = widget.anime != null ? (widget.anime!.anime.isMovie ? 'movie' : 'series') : (_m.addonType ?? (_m.isTv ? 'series' : 'movie'));
    final prelimAnime = widget.anime != null || MetaAddons.isAnimeOrigin(_m);
    final ok = AddonTarget.typeMatches(prelimType, anime: prelimAnime, streamTypes: a.streamTypes);
    return _Result()
      ..loading = ok
      ..covered = ok;
  }
  AddonTarget? _target;

  /// The title couldn't be looked up, so no addon was asked.
  bool _lookupFailed = false;
  late final Future<_Info> _info = _loadInfo();
  late final Future<String?> _logo = widget.anime != null ? Future.value() : HomeFeed.instance.logo(widget.media);

  String? _addon;
  _Sort _sort = _Sort.addon;
  String? _quality;
  String? _language;
  String? _source;
  _Size? _size;
  _Kind? _kind;

  PlayerEpisode? get _ep => widget.episode;

  /// "Season 2 · Episode 5", as the show's layout numbers it.
  String _where(PlayerEpisode ep) {
    final (s, e) = SeasonLayouts.shown(_m, ep.season, ep.number);
    return 'Season $s · Episode $e';
  }

  Media get _m => widget.media;

  @override
  void initState() {
    super.initState();
    Badges.list.addListener(_badgesChanged);
    _ask();
    _lookForAgain();
  }

  @override
  void dispose() {
    Badges.list.removeListener(_badgesChanged);
    unawaited(Torrents.forgetPrepared());
    super.dispose();
  }

  void _badgesChanged() {
    if (mounted) setState(() {});
  }

  bool _picked = false;

  bool _againDone = false;

  void _say(String text, IconData icon) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
  });

  void _lookForAgain() {
    final a = widget.again;
    if (a == null || _addons.any(a.from)) return;
    _againDone = true;
    _say("${a.addonName} isn't one of your addons anymore, so pick another source", Icons.info_outline_rounded);
  }

  void _answered(Addon addon, {bool failed = false}) {
    final a = widget.again;
    if (a == null || _againDone || _picked || !a.from(addon) || !mounted) return;
    _againDone = true;
    final r = _results[addon.manifestUrl];
    final s = failed || r == null ? null : a.find(r.streams, season: _ep?.season, episode: _ep?.number, target: _target);
    if (s == null) {
      _say(failed ? "${a.addonName} didn't answer, so pick another source" : "The source you watched it on (${a.label}) isn't there anymore. Pick another", Icons.info_outline_rounded);
      return;
    }
    _say('Playing from ${a.label}, as last time', Icons.play_circle_outline_rounded);
    unawaited(_play(s));
  }

  /// Asks every addon again, after the title lookup failed or every addon did.
  void _askAgain() {
    setState(() {
      _lookupFailed = false;
      for (final a in _addons) {
        _results[a.manifestUrl] = _initialResult(a);
      }
    });
    _ask();
  }

  Future<void> _ask() async {
    final AddonTarget t;
    try {
      // (the badge template too, a few seconds at most: rows listed before it is in jump when their badges arrive)
      final badges = Badges.ready.timeout(const Duration(seconds: 3), onTimeout: () {});
      t = await Addons.target(_m, season: _ep?.season, episode: _ep?.number, anime: widget.anime?.anime);
      await badges;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _lookupFailed = true;
        for (final r in _results.values) {
          r
            ..loading = false
            ..error = 'not asked';
        }
      });
      return;
    }
    if (!mounted) return;
    // Stremio's `streams` on a video, listed first as that addon's own.
    final from = t.inlineFrom;
    final inline = from == null ? const <AddonStream>[] : [for (final s in t.inline) ?AddonStream.parse(from, s)];
    setState(() {
      _target = t;
      if (inline.isNotEmpty && !_addons.any((a) => a.manifestUrl == from!.manifestUrl)) {
        _addons.insert(0, from!);
        _results[from.manifestUrl] = _Result()
          ..loading = false
          ..streams = inline;
      }
      for (final a in _addons) {
        final r = _results[a.manifestUrl]!;
        final ok = a.manifestUrl == from?.manifestUrl || t.typeOk(a.streamTypes);
        r.covered = ok;
        if (!ok) r.loading = false;
      }
      if (_addon != null && !(_results[_addon]?.covered ?? false)) _addon = null;
    });
    for (final a in [..._addons]) {
      final r = _results[a.manifestUrl]!;
      if (!r.covered || !a.streams) {
        r.loading = false;
        continue;
      }
      final own = a.manifestUrl == from?.manifestUrl ? inline : const <AddonStream>[];
      unawaited(
        Addons.streams(
          a,
          t,
          onSome: (l) {
            if (!mounted) return;
            setState(() => r.streams = [...own, ...l]);
          },
        ).then(
          (got) {
            // start the engine now, so peers are warm by the time one is picked
            if (got != null && got.streams.any((s) => s.torrent)) Torrents.warmUp();
            if (!mounted) return;
            setState(() {
              r
                ..loading = false
                ..covered = got != null || own.isNotEmpty
                ..streams = [...own, ...?got?.streams]
                ..torrents = got?.torrents ?? 0;
            });
            _answered(a);
          },
          onError: (Object e) {
            if (!mounted) return;
            setState(() {
              r
                ..loading = false
                ..error = e is TimeoutException ? 'took too long' : "didn't answer";
            });
            _answered(a, failed: true);
          },
        ),
      );
    }
  }

  Future<_Info> _loadInfo() async {
    final ep = _ep;
    final a = widget.anime?.anime;
    String? mins(int? m) => m == null || m <= 0 ? null : (m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m');
    if (a != null) {
      final x = await AnimeExtras.of(a.id).catchError((Object _) => const AnimeExtras());
      final e = ep == null ? null : x.episodes[ep.number];
      return _Info(
        title: ep == null ? a.title : (e?.title ?? ep.name ?? 'Episode ${ep.number}'),
        show: ep == null ? '' : a.title,
        episode: ep == null ? null : 'Episode ${ep.number}',
        overview: (e?.overview.isNotEmpty ?? false) ? e!.overview : a.description,
        art: x.fanart ?? a.banner ?? e?.image ?? a.cover,
        meta: [?a.year?.toString(), ?mins(e?.runtime ?? a.duration), if (a.score != null) '${(a.score! / 10).toStringAsFixed(1)} / 10'],
      );
    }
    if (ep != null) {
      final eps = await ShowEpisodes(_m).seasonOf(ep).catchError((Object _) => const <Never>[]);
      final e = eps.where((x) => x.season == ep.season && x.number == ep.number).firstOrNull;
      return _Info(
        title: e?.name ?? ep.name ?? 'Episode ${ep.number}',
        show: _m.title,
        episode: _where(ep),
        overview: (e?.overview.isNotEmpty ?? false) ? e!.overview : _m.overview,
        art: _m.backdrop('w1280') ?? e?.stillUrl('w1280'),
        meta: [if (e?.aired != null) '${e!.aired!.year}' else ?_m.year, ?mins(e?.runtime), if (_m.rating > 0) '${_m.rating.toStringAsFixed(1)} / 10'],
      );
    }
    final d = await HomeFeed.instance.details(_m).then<MediaDetails?>((d) => d, onError: (Object _) => null);
    return _Info(
      title: _m.title,
      show: '',
      overview: d?.media.overview.isNotEmpty == true ? d!.media.overview : _m.overview,
      art: _m.backdrop('w1280'),
      meta: [?_m.year, ?mins(d?.runtime ?? widget.runtime), if (_m.rating > 0) '${_m.rating.toStringAsFixed(1)} / 10', ...?d?.genres.take(2)],
    );
  }

  List<AddonStream> get _everything => [for (final a in _addons) ..._results[a.manifestUrl]!.streams];

  Iterable<AddonStream> get _fromAddon sync* {
    for (final a in _addons) {
      if (_addon == null || _addon == a.manifestUrl) yield* _results[a.manifestUrl]!.streams;
    }
  }

  bool _passes(AddonStream s) =>
      SourceQueue.listed(s) &&
      (_quality == null || _bucket(s) == _quality) &&
      (_language == null || s.languages.contains(_language)) &&
      (_source == null || s.source == _source) &&
      (_size == null || _size!.has(s)) &&
      (_kind == null || _kind!.has(s));

  /// Streams keep their place as more come in, so the row about to be picked (or under the remote's
  /// ring) never moves; a new sort, filter or tab reorders the whole list.
  List<String> _order = const [];
  Object? _orderFor;

  static String _key(AddonStream s) => '${s.addon.manifestUrl}|${s.infoHash ?? ''}|${s.fileIdx ?? ''}|${s.url}|${s.name}|${s.description}';

  List<AddonStream> get _shown {
    final view = (_sort, _addon, _quality, _language, _source, _size, _kind);
    if (view != _orderFor) {
      _orderFor = view;
      _order = const [];
    }
    // (two streams alike in every way are told apart by their turn)
    final seen = <String, int>{};
    final keyed = <(String, AddonStream)>[
      for (final st in _sorted)
        () {
          final k = _key(st);
          final n = seen[k] = (seen[k] ?? 0) + 1;
          return (n == 1 ? k : '$k#$n', st);
        }(),
    ];
    final byKey = {for (final (k, st) in keyed) k: st};
    final before = _order.toSet();
    _order = [
      for (final k in _order)
        if (byKey.containsKey(k)) k,
      for (final (k, _) in keyed)
        if (!before.contains(k)) k,
    ];
    return [for (final k in _order) byKey[k]!];
  }

  List<AddonStream> get _sorted {
    final l = [
      for (final s in _fromAddon)
        if (_passes(s)) s,
    ];
    switch (_sort) {
      case _Sort.addon:
        break;
      case _Sort.seeders:
        l.sort((a, b) => (b.seeders ?? -1).compareTo(a.seeders ?? -1));
      case _Sort.largest:
        l.sort((a, b) => (b.size ?? 0).compareTo(a.size ?? 0));
      case _Sort.smallest:
        l.sort((a, b) => (a.size ?? 1 << 62).compareTo(b.size ?? 1 << 62));
      case _Sort.quality:
        l.sort(SourceQueue.byBest);
    }
    return SourceQueue.badLast(l);
  }

  bool get _loading => _results.values.any((r) => r.loading);

  /// The addons that were to be asked, when not one of them answered.
  List<Addon>? get _allFailed {
    final asked = [for (final a in _addons) if (_results[a.manifestUrl]!.covered) a];
    if (asked.isEmpty) return null;
    return asked.every((a) => _results[a.manifestUrl]!.error != null && _results[a.manifestUrl]!.streams.isEmpty) ? asked : null;
  }
  int get _torrents => _results.values.fold(0, (n, r) => n + r.torrents);
  bool get _filtered => _quality != null || _language != null || _source != null || _size != null || _kind != null;

  void _clear() => setState(() {
    _quality = _language = _source = null;
    _size = null;
    _kind = null;
  });

  // ── playing ──

  Future<void> _play(AddonStream s) async {
    final t = _target;
    if (t == null) return;
    unawaited(HapticFeedback.selectionClick());
    if (s.notice) return _showNotice(s);
    if (!s.playable) return _openLink(s.external!);
    // with debrid on, torrents come from the service: nothing peer to peer to agree to
    final p2p = s.torrent && !Debrid.active;
    if (p2p && !await allowP2p(context)) return;
    if (!mounted) return;
    _picked = true;
    final pick = SourceQueue.pickFrom(_shown, s, t);
    if (widget.overlay) return widget.onPick?.call(pick);
    Navigator.of(context).push(_fade(PlayerPage(media: _m, episode: _ep, runtime: widget.runtime, anime: widget.anime, pick: pick)));
  }

  void _toggleBad(AddonStream s) {
    final bad = ReportedBadStreams.toggle(s);
    setState(() {});
    showToast(
      context,
      Text(
        bad ? 'Reported bad source (moved to bottom & skipped in autoplay)' : 'Removed bad source flag',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: bad ? Icons.flag_rounded : Icons.flag_outlined,
    );
  }

  /// On a TV a page is a QR code to open on a phone: TV browsers open and shut again, or don't exist.
  Future<void> _openLink(String link) async {
    if (await openStremioLink(context, link)) return;
    final tv = PlatformDetector.isTV() || LinuxTv.isTv || AppleTv.isTv;
    final youTube = link.contains('youtube.com/') || link.contains('youtu.be/');
    if (tv && (LinuxTv.isTv || AppleTv.isTv || !youTube)) {
      if (mounted) await showLinkQr(context, link);
      return;
    }
    final ok = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication).catchError((Object _) => false);
    if (ok || !mounted) return;
    if (tv) return showLinkQr(context, link);
    showToast(context, const Text("Couldn't open the link", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
  }

  Future<void> _showNotice(AddonStream s) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: VyseDark.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('${s.addon.name} says', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Text(s.text.isEmpty ? 'Nothing more than that.' : s.text, style: TextStyle(color: VyseDark.textDim, height: 1.5)),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );

  void _close() => widget.overlay ? widget.onClose?.call() : Navigator.of(context).maybePop();

  bool _isPlaying(AddonStream s) {
    final p = widget.playing;
    if (p == null) return false;
    return p.sameAs(s);
  }

  void _openAddons() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfilePage(addons: true)));

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, e) {
      if (e is KeyDownEvent && (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.backspace)) {
        _close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: Material(
      color: widget.overlay ? Colors.transparent : VyseDark.bg,
      child: _Backdrop(
        on: widget.overlay,
        child: FutureBuilder<_Info>(
          future: _info,
          builder: (context, snap) {
            final ep = _ep;
            final info =
                snap.data ??
                _Info(
                  title: ep == null ? _m.title : (ep.name ?? 'Episode ${ep.number}'),
                  show: ep == null ? '' : _m.title,
                  episode: ep == null ? null : (widget.anime != null ? 'Episode ${ep.number}' : _where(ep)),
                  art: _m.backdrop('w1280'),
                );
            return Layout.isPhone(context) ? _phone(info) : _desktop(info);
          },
        ),
      ),
    ),
  );

  Widget _phone(_Info info) {
    final top = MediaQuery.paddingOf(context).top;
    final list = _shown;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 250 + top,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!widget.overlay) _Art(url: info.art),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x8C000000), Color(0x00000000), Color(0xE6121212), VyseDark.bg],
                      stops: [0, .32, .82, 1],
                    ),
                  ),
                ),
                Positioned(
                  top: top + 6,
                  left: 6,
                  child: _Back(onTap: _close),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 4,
                  child: _Heading(info: info, logo: _logo, compact: true),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(padding: const EdgeInsets.fromLTRB(18, 18, 18, 0), child: _controls(phone: true)),
        ),
        ..._listSlivers(list, const EdgeInsets.fromLTRB(12, 12, 12, 0), phone: true),
        SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }

  Widget _desktop(_Info info) {
    final size = MediaQuery.sizeOf(context);
    final top = Layout.windowChrome(context) + 26;
    final inset = Layout.inset(context);
    final listW = math.min(720.0, size.width * .52);
    final gutter = tvLook ? 24.0 : 0.0;
    final list = _shown;
    // "Play best" is what autoplay would pick
    final best = SourceQueue.bestOf(list);
    return Stack(
      children: [
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: size.width * .66,
          // (lean: the same picture without the off-screen buffers, _LeanArt)
          child: Lean.on
              ? (widget.overlay ? const SizedBox.shrink() : _LeanArt(url: info.art))
              : ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0xFFFFFFFF)], stops: [0, .35, .7]).createShader(r),
            blendMode: BlendMode.dstIn,
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                stops: [0, .55, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: widget.overlay ? const SizedBox.shrink() : Opacity(opacity: .5, child: _Art(url: info.art)),
            ),
          ),
        ),
        Padding(
          // The list's scroller reaches [gutter] into the margin and its contents come back by as much: a
          // focused tab, whose ring starts left of the line, is not cut off by the scroller's edge.
          padding: EdgeInsets.fromLTRB(inset - gutter, top, inset, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: listW + gutter,
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(padding: EdgeInsets.only(left: gutter), sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _Back(onTap: _close),
                              const SizedBox(width: 12),
                              const Text('Sources', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
                              const SizedBox(width: 12),
                              if (_loading)
                                const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: VyseDark.textDim))
                              else
                                Text(
                                  '${_everything.length}',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: VyseDark.textFaint, fontFeatures: [FontFeature.tabularFigures()]),
                                ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          _controls(phone: false),
                        ],
                      ),
                    )),
                    ..._listSlivers(list, EdgeInsets.only(top: 14, left: gutter), phone: false),
                    const SliverToBoxAdapter(child: SizedBox(height: 40)),
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                // (a TV's 960 points have less than 30% left beside the list after its insets)
                width: math.max(0.0, math.min(math.min(420.0, size.width * .3), size.width - 2 * inset - listW - 24)),
                child: Padding(
                  padding: EdgeInsets.only(top: size.height * .16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Heading(info: info, logo: _logo, compact: false),
                      if (info.overview.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          info.overview,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, height: 1.55, color: Color(0xD9F4F5FB)),
                        ),
                      ],
                      const SizedBox(height: 24),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (best != null) _Primary(label: 'Play best', onTap: () => _play(best)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _controls({required bool phone}) {
    if (_addons.isEmpty) return const SizedBox.shrink();
    final all = _everything;
    final langs = <String, int>{};
    for (final s in all) {
      for (final l in s.languages) {
        langs[l] = (langs[l] ?? 0) + 1;
      }
    }
    final langList = langs.keys.toList()..sort((a, b) => langs[b]!.compareTo(langs[a]!));
    int count(bool Function(AddonStream) f) => all.where(f).length;
    final kinds = all.any((s) => s.torrent) && all.any((s) => !s.torrent);
    final filters = <Widget>[
      _Dropdown<_Sort>(
        icon: Icons.swap_vert_rounded,
        label: _sort.label,
        active: _sort != _Sort.addon,
        value: _sort,
        options: [for (final s in _Sort.values) (s, s.label, null)],
        onPick: (s) => setState(() => _sort = s ?? _Sort.addon),
        nullable: false,
      ),
      _Dropdown<String>(
        label: _quality ?? 'Quality',
        active: _quality != null,
        value: _quality,
        options: [for (final q in _qualities) (q, q, count((s) => _bucket(s) == q))],
        onPick: (q) => setState(() => _quality = q),
      ),
      _Dropdown<String>(
        label: _source ?? 'Source',
        active: _source != null,
        value: _source,
        options: [
          for (final t in _sourceTypes)
            if (all.any((s) => s.source == t)) (t, t, count((s) => s.source == t)),
        ],
        onPick: (t) => setState(() => _source = t),
      ),
      _Dropdown<_Size>(
        label: _size?.label ?? 'Size',
        active: _size != null,
        value: _size,
        options: [for (final z in _Size.values) (z, z.label, count(z.has))],
        onPick: (z) => setState(() => _size = z),
      ),
      // Their room is kept while there is nothing to pick, so the bar never grows and pushes the list down.
      if (langList.isNotEmpty || !phone)
        _Kept(
          shown: langList.isNotEmpty,
          child: _Dropdown<String>(
            label: _language ?? 'Language',
            active: _language != null,
            value: _language,
            options: [for (final l in langList) (l, l, langs[l])],
            onPick: (l) => setState(() => _language = l),
          ),
        ),
      if (kinds || !phone)
        _Kept(
          shown: kinds,
          child: _Dropdown<_Kind>(
            label: _kind?.label ?? 'Type',
            active: _kind != null,
            value: _kind,
            options: [for (final k in _Kind.values) (k, k.label, count(k.has))],
            onPick: (k) => setState(() => _kind = k),
          ),
        ),
      if (_filtered) _ClearButton(onTap: _clear),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // On a TV each tab's word sits 16 in from its focus ring's edge, so the row is pulled
        // back and the first word stays on the line the title and the list start on.
        Transform.translate(
          offset: Offset(tvLook ? -20 : 0, 0),
          child: SizedBox(
          height: tvLook ? 46 : 34,
          child: DpadRail(child: ListView(
            scrollDirection: Axis.horizontal,
            // (room for the focused tab to grow at the row's ends; the 20 above is this 4 and the tab's 16)
            padding: EdgeInsets.symmetric(horizontal: tvLook ? 4 : 0),
            children: [
              _Tab(label: 'All', count: all.length, loading: _loading, selected: _addon == null, onTap: () => setState(() => _addon = null)),
              for (final a in _addons)
                if (_results[a.manifestUrl]!.covered)
                  _Tab(
                    label: a.name,
                    count: _results[a.manifestUrl]!.streams.length,
                    loading: _results[a.manifestUrl]!.loading,
                    error: _results[a.manifestUrl]!.error,
                    selected: _addon == a.manifestUrl,
                    onTap: () => setState(() => _addon = a.manifestUrl),
                  ),
            ],
          )),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: VyseDark.stroke),
        const SizedBox(height: 14),
        phone
            ? SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: filters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => filters[i],
                ),
              )
            : Wrap(spacing: 8, runSpacing: 8, children: filters),
      ],
    );
  }

  List<Widget> _listSlivers(List<AddonStream> list, EdgeInsets pad, {required bool phone}) {
    Widget one(Widget child) => SliverPadding(
      padding: pad,
      sliver: SliverToBoxAdapter(child: child),
    );
    final visibleAddons = [for (final a in _addons) if (_results[a.manifestUrl]!.covered) a];
    // (an anime no database could place: the addons are fine, there is just nothing to ask them)
    final unplaced = widget.anime != null && _addons.any((a) => _target?.typeOk(a.streamTypes) ?? false);
    if (_addons.isEmpty || (visibleAddons.isEmpty && !_loading && list.isEmpty && !unplaced)) {
      final category = _target?.type ?? _m.addonType ?? (_m.isTv ? 'series' : 'movie');
      return [
        one(
          _Note(
            title: _addons.isEmpty ? 'No source addons' : 'No addons for $category',
            text: _addons.isEmpty
                ? 'Install a Stremio addon in Settings › Sources › Addons and its sources show up here.'
                : 'None of your enabled addons cover $category sources. Enable or install a $category extension in Settings › Sources › Addons.',
            actions: [
              // (the only way forward from here: where the page starts, not Back)
              _Primary(label: 'Add addons', icon: Icons.add_rounded, onTap: _openAddons, autofocus: true),
            ],
          ),
        ),
      ];
    }
    if (list.isEmpty && _loading) {
      // (marked as loading: an arrow toward the rows to come waits for them, instead of scrolling
      // the page to look for a stop among the placeholders and back again)
      return [
        SliverPadding(
          padding: pad,
          sliver: SliverList.list(children: [for (var i = 0; i < 5; i++) const DpadLoading(child: _Skeleton())]),
        ),
      ];
    }
    final failed = _allFailed;
    if (list.isEmpty && !_loading && (_lookupFailed || failed != null)) {
      return [
        one(
          _Note(
            title: _lookupFailed ? "Couldn't look this title up" : 'No addon answered',
            text: _lookupFailed
                ? 'Without it there is nothing to ask your addons. Check the connection and try again.'
                : '${[for (final a in failed!) '${a.name} ${_results[a.manifestUrl]!.error}'].join(' · ')}. Check the connection and try again.',
            actions: [
              _Secondary(label: 'Try again', onTap: _askAgain, autofocus: true),
            ],
          ),
        ),
      ];
    }
    if (list.isEmpty) {
      final t = _torrents;
      return [
        one(
          _Note(
            title: _filtered ? 'Nothing matches these filters' : 'No sources',
            text: _filtered
                ? 'Loosen a filter to see more.'
                : t > 0
                ? 'Your addons found $t torrents, but this device can only play them through a debrid service set up in the addon.'
                : 'Your addons have nothing for this right now.',
            actions: [
              if (_filtered) _Secondary(label: 'Clear filters', onTap: _clear),
            ],
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: pad,
        sliver: SliverList.builder(
          itemCount: list.length,
          // (the first row is where the page starts: listed, it takes the remote, so OK plays it straight away)
          itemBuilder: (context, i) => SourceRow(
            stream: list[i],
            phone: phone,
            playing: _isPlaying(list[i]),
            onTap: () => _play(list[i]),
            onReportBad: () => _toggleBad(list[i]),
            autofocus: i == 0,
          ),
        ),
      ),
    ];
  }
}
