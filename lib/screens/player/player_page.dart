import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/layout.dart';
import '../../core/nav.dart' show rootNavigatorKey;
import '../../core/logs/sub_log.dart';
import '../../core/theme.dart';
import '../../data/app_settings.dart';
import '../../data/playback/audio_focus.dart';
import '../../data/playback/seek_thumbs.dart';
import '../../data/anime/anilist.dart' show Anime, AniList, AnimeTarget;
import '../../data/sources/addons.dart';
import '../../data/downloads/downloads.dart';
import '../../data/sources/torrents.dart';
import '../../data/anime/anime_tmdb.dart';
import '../../data/playback/intro_db.dart';
import '../../data/playback/outside_play.dart';
import '../../data/playback/playback_report.dart';
import '../../data/playback/player_engine.dart';
import '../../data/sources/sources.dart';
import '../../mpv/mpv.dart' as pz;
import '../../mpv/support/relay_log.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/subtitles/subtitle_style.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/imdb_numbers.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/tmdb.dart' hide Video;
import '../../widgets/common.dart';
import '../../widgets/dialogs/p2p_consent.dart';
import '../../widgets/hero_carousel.dart' show screenDecodeWidth;
import '../shell/shell.dart' show WindowBar;
import '../../dpad/dpad_picture.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/input_mode_tracker.dart';
import 'player_chrome.dart';
import 'engine_settings.dart';
import 'player_controller.dart';
import 'player_episodes.dart';
import 'content_warning_overlay.dart';
import '../../data/sources/last_source.dart';
import '../../data/catalog/content_warning.dart';
import '../../data/catalog/title_facts.dart';
import 'player_info.dart';
import 'player_menus.dart';
import 'caption_overlay.dart';
import 'picture_shape.dart';
import 'seek_burst.dart';
import 'source_recovery.dart';
import 'sources_page.dart';
import 'volume_slider.dart';
import 'subtitle_sync.dart' show SyncNews;
import 'subtitle_sync_panel.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/nav_sections.dart';

class PlayerEpisode {
  const PlayerEpisode({required this.season, required this.number, this.name, this.runtime});
  final int season;
  final int number;
  final String? name;
  final int? runtime;
}

Future<void> openPlayer(BuildContext context, Media media, {PlayerEpisode? episode, int? runtime, bool again = false}) async {
  if (media.anime) {
    // from My List, Continue watching or History: the anime player, with AniList's details
    final Anime a;
    try {
      a = await AniList.details(media.id);
    } catch (_) {
      if (context.mounted) {
        showToast(context, const Text("Couldn't reach AniList", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      }
      return;
    }
    if (!context.mounted) return;
    return openAnimePlayer(context, a, episode: episode?.number ?? 1, again: again);
  }
  // A collection from a metadata addon (TMDB Collections and the like): its first unfinished film plays.
  if (media.isAddon && episode == null) {
    final part = await MetaAddons.partToPlay(media, (p) => WatchProgress.find(p)?.finished ?? false);
    if (!context.mounted) return;
    if (part != null) media = part;
  }
  return openSources(context, media, episode: episode, runtime: runtime, again: again ? LastSource.of(media) : null);
}

Future<void> openAnimePlayer(BuildContext context, Anime a, {int episode = 1, int? episodes, Map<int, String> names = const {}, bool again = false}) {
  final ep = a.isMovie ? null : PlayerEpisode(season: 0, number: episode, name: names[episode]);
  return openSources(
    context,
    a.media,
    episode: ep,
    runtime: a.duration,
    anime: AnimeTarget(a, episodes: episodes ?? a.aired ?? a.episodes, names: names),
    again: again ? LastSource.of(a.media) : null,
  );
}

typedef _Tab = MenuTab;

const _speeds = [.5, .75, 1.0, 1.25, 1.5, 2.0];
const _moreSpeeds = [.25, 1.75, 2.5, 3.0, 4.0, 8.0]; // the player goes 0.25x to 8x

String _speedLabel(double s) => s == 1 ? 'Normal' : '${s == s.roundToDouble() ? s.toInt() : s}×';

class PlayerPage extends StatefulWidget {
  /// Tests: a touch screen, whatever the computer running them is.
  @visibleForTesting
  static bool? debugTouch;

  /// Tests: the test bed's stand-in engine never plays, and its title has no sources.
  @visibleForTesting
  static bool? debugStarted;

  const PlayerPage({
    super.key,
    required this.media,
    this.episode,
    this.runtime,
    this.anime,
    this.pick,
    this.server,
  }) : _session = null;

  PlayerPage._resume(MiniSession session)
    : media = session.page.media,
      episode = session.page.episode,
      runtime = session.page.runtime,
      anime = session.page.anime,
      pick = session.page.pick,
      server = session.page.server,
      _session = session;

  final Media media;
  final MiniSession? _session;

  /// Progress goes back to it instead of VyseTV's history.
  final OutsidePlayback? server;

  final AddonPick? pick;

  final AnimeTarget? anime;
  final PlayerEpisode? episode;

  /// Minutes, for films (episodes carry their own).
  final int? runtime;

  @override
  State<PlayerPage> createState() => _PlayerHostState();
}

/// Its key moves it between the page and the small window without a restart.
class MiniSession {
  MiniSession._(this.page);
  final PlayerPage page;
  final _key = GlobalKey();

  String get title => page.media.title;

  Widget view({required bool mini, VoidCallback? onMinimize}) =>
      _PlayerView(page, key: _key, mini: mini, onMinimize: onMinimize, onRestore: MiniPlayer.restore, onClose: MiniPlayer.close);
}

class MiniPlayer {
  static final session = ValueNotifier<MiniSession?>(null);

  static void minimize(MiniSession s) {
    session.value = s;
  }

  static void restore() {
    final s = session.value, nav = rootNavigatorKey.currentState;
    if (s == null || nav == null) return;
    session.value = null;
    // no fade: a fading page hides the video until it's done (see VyseVideo)
    nav.push(PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => PlayerPage._resume(s),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  static void close() {
    session.value = null;
  }
}

class _PlayerHostState extends State<PlayerPage> {
  late final MiniSession _session = widget._session ?? MiniSession._(widget);
  bool _left = false;

  @override
  void initState() {
    super.initState();
    final other = MiniPlayer.session.value;
    if (other != null && !identical(other, _session)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(MiniPlayer.session.value, other)) MiniPlayer.session.value = null;
      });
    }
  }

  void _minimize() {
    final nav = Navigator.of(context), route = ModalRoute.of(context);
    _left = true;
    MiniPlayer.minimize(_session);
    if (route == null || route.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(route);
    }
    // the sources list it was picked from goes too: minimizing takes you back to the app
    nav.popUntil((r) => r.settings.name != SourcesPage.route);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MiniSession?>(
      valueListenable: MiniPlayer.session,
      builder: (context, mini, _) => _left || identical(mini, _session) ? const SizedBox.shrink() : _session.view(mini: false, onMinimize: playersCanMinimize ? _minimize : null),
    );
  }
}

class _PlayerView extends StatefulWidget {
  _PlayerView(PlayerPage p, {super.key, required this.mini, this.onMinimize, this.onRestore, this.onClose})
    : media = p.media,
      episode = p.episode,
      runtime = p.runtime,
      anime = p.anime,
      pick = p.pick,
      server = p.server;

  final Media media;
  final PlayerEpisode? episode;
  final int? runtime;
  final AnimeTarget? anime;
  final AddonPick? pick;
  final OutsidePlayback? server;
  final bool mini;
  final VoidCallback? onMinimize;
  final VoidCallback? onRestore;
  final VoidCallback? onClose;

  @override
  State<_PlayerView> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<_PlayerView> with WidgetsBindingObserver {
  /// Pauses when Android stops the app (Media3 played on behind the home screen); not in PiP.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused || defaultTargetPlatform != TargetPlatform.android) return;
    if (pz.Pip.active.value || !_c.playing) return;
    unawaited(_c.player.pause());
  }

  late final Future<String?> _logo = widget.server != null
      ? Future.value(widget.server!.logo)
      : widget.anime != null
      ? Future.value()
      : widget.media.isAddon
      ? HomeFeed.instance.logo(widget.media)
      : Tmdb.logo(widget.media).catchError((Object _) => null);
  bool _episodes = false;

  late final _c = PlayerController(
    fullScreen: !widget.mini,
    media: widget.media,
    episode: widget.episode,
    anime: widget.anime,
    pick: widget.pick,
    server: widget.server,
    askP2p: () => allowP2p(context),
    openElsewhere: _openElsewhere,
  );

  void _controllerChanged() {
    if (mounted) setState(() {});
  }

  // One video widget for the page's whole life: PiP moves it, so the native surface never loses its place.
  final _videoKey = GlobalKey();
  final _subs = <StreamSubscription<Object?>>[];

  ContentWarning? _warning;
  bool _warningUp = false;
  String? _warnedFor;
  Timer? _warningTimer;

  SeekThumbTrack? _thumbs;
  bool _sourcesOverlay = false;
  List<PlayerChapter> _chapters = const [];
  Timer? _scanTimer;

  bool _chrome = true;
  bool _typing = false;
  // Controls hidden: Left and Right seek and do not start D-pad mode; OK, Up or Down bring the controls up.
  late final _picture = DpadPicture(
    debugLabel: 'player',
    ownsKey: (key) => key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight,
    onChanged: () {
      if (mounted) setState(() {});
    },
    onKeyOnControls: () {
      if (mounted && _chrome) _poke();
    },
  );
  FocusNode get _keys => _picture.node;

  // Each menu keeps the arrows while open; closing it puts focus back on the control it was opened from.
  final _panelRegion = DpadRegionNode(debugLabel: 'player menu');
  final _syncRegion = DpadRegionNode(debugLabel: 'subtitle sync');
  final _episodesRegion = DpadRegionNode(debugLabel: 'episodes');
  final _sourcesRegion = DpadRegionNode(debugLabel: 'other sources');

  DpadRegionNode? get _openMenu => _sourcesOverlay ? _sourcesRegion : (_panel ? _panelRegion : (_sync ? _syncRegion : (_episodes ? _episodesRegion : null)));

  void _focusPicture() => _picture.toPicture();

  void _enterControls() {
    if (_locked) return;
    _poke();
    _picture.toControls(shown: () => mounted && _chromeUp);
  }

  /// On a remote OK is the button under your thumb when an offer (Skip intro, next episode) comes up.
  void _okOnPicture() {
    if (_openMenu == null && !_locked) {
      final next = _c.upNext;
      if (next != null) return _goTo(next.toPlayer(), next: true);
      if (_c.segNow != null) return _skipSegment();
    }
    _enterControls();
  }

  /// Before the picture is there, and on an error, Back leaves at once.
  void _backKey() {
    if (!_locked && _chrome && _picture.backToPicture(shown: PlayerPage.debugStarted ?? (_c.started && _c.error == null))) {
      _hide?.cancel();
      setState(() => _chrome = false);
      return;
    }
    _back();
  }

  static final _deviceTouch = !kIsWeb && (Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV(); // (a TV has no touchscreen)
  static bool get _touch => PlayerPage.debugTouch ?? _deviceTouch;
  bool _locked = false;
  bool _lockHint = false;
  Timer? _lockTimer;
  String? _hud;
  double _hudValue = 0;
  Timer? _hudTimer;
  double? _brightness;
  bool _brightnessChanged = false;
  bool _dragBrightness = false;
  double _swipeLevel = 0; // where the swipe has the volume, before it rests on 100% (snapToFullVolume)
  bool _panel = false;
  bool _sync = false;
  bool _fullscreen = false;
  _Tab _tab = _Tab.sources;
  Timer? _hide;
  Timer? _noteTimer;
  String? _note;

  EngineSettings get _engine => _c.engineSettings;
  int _zoom = 100; // %, this session only
  int _audioDelayMs = 0;

  PictureShape _shape = PictureShape.remembered(AppSettings.pictureShape.value);

  Size? _shapeBox;

  bool _turned = false;
  DateTime? _sleepAt;
  Timer? _sleepTimer;
  bool _pipOk = false;
  List<pz.ExternalPlayer> _externals = const [];
  bool _panelOverDock = false;
  double _speed = 1;
  double _volume = playersHaveVolume ? 80 : 100; // (on a TV the remote sets the volume)

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.addListener(_controllerChanged);
    _picture.attach();
    AppSettings.videoBrightness.addListener(_pictureBrightnessChanged);
    TitleFacts.language(widget.media).then((l) {
      if (mounted && l != null) setState(() => _c.ownLanguage = l);
    });
    if (!widget.mini) {
      ContentWarning.of(widget.media).then((w) {
        if (!mounted || w == null) return;
        _warning = w;
        if (_c.started) _showWarning();
      });
    }
    SubLog.line('==== player opened: ${widget.media.title}${widget.media.isTv ? ' (show)' : ''}');
    if (SubLog.enabled) unawaited(_c.player.setLogLevel('info').catchError((Object _) {}));
    _poke();
    _c.scheduleUpNext();
    _subs
      ..add(_c.playingChanges.listen((v) {
        if (_pipOk) unawaited(pz.Pip.setAutoReady(v && !widget.mini, width: _c.videoW > 0 ? _c.videoW : 16, height: _c.videoH > 0 ? _c.videoH : 9));
      }))
      ..add(_c.bufferingChanges.listen((v) {
        if (!mounted) return;
        // a seek's own loading is not a stop to load
        if (v && _reportFrame && !_c.reopening && DateTime.now().difference(_c.seekAt) > const Duration(seconds: 3)) _editReport((r) => r.withRebuffer());
      }))
      ..add(_c.firstFrames.listen((_) {
        if (mounted) _showWarning();
      }))
      ..add(_c.ends.listen((_) {
        if (_c.sleepMinutes == -1) _sleepNow();
      }))
      ..add(_c.player.videoSize.listen(_onVideoSize))
      ..add(_c.player.streams.tracks.listen((_) {
        _scanTimer?.cancel();
        _scanTimer = Timer(const Duration(milliseconds: 300), _scanEmbedded);
      }))
      ..add(_c.player.streams.log.listen(_mpvLog))
      ..add(_c.player.streams.log.listen(_watchForTvBasic))
      ..add(_c.recovery.events.listen(_onRecovery))
      ..add(_c.player.streams.playbackRestart.listen((_) {
        _seekBurst.landed();
        _frozen.frame();
        _reportFirstFrame();
      }))
      ..add(_c.player.streams.fileLoaded.listen((_) {
        unawaited(_applyShape(fresh: true));
        if (_engine.stylesSubtitlesPerVideo) unawaited(_applySubtitleStyle());
      }))
      ..add(_c.sync.news.listen(_syncNews))
      ;
    if (_c.media3) {
      _subs
        // Media3 doesn't say when the picture's size changes: asked as each video starts showing
        ..add(_c.player.streams.playbackRestart.listen((_) => unawaited(_readVideoSize())))
        ..add(_c.player.streams.backendSwitched.listen((_) => _handedToMpv()));
      unawaited(_c.player.setAllowMpvFallback(PlayerEngine.handOver));
    }
    // Buffer about three minutes ahead. Not the byte limits on Android: mpv's Android core sizes them
    // from the device's memory class, and a forced 528 MB let 4K remuxes get the app killed on 2 GB TVs.
    {
      final mpv = _c.player;
      final ownBudget = defaultTargetPlatform == TargetPlatform.android;
      for (final (k, v) in [
        ('cache', 'yes'),
        ('cache-secs', '180'),
        ('demuxer-readahead-secs', '180'),
        if (!ownBudget) ('demuxer-max-bytes', '400MiB'),
        if (!ownBudget) ('demuxer-max-back-bytes', '128MiB'),
        ('demuxer-seekable-cache', 'yes'),
        // (Android: wait for 5 s of video after a rebuffer, as Media3 does; mpv's 1 s stuttered on marginal 4K links)
        if (ownBudget) ('cache-pause-wait', '5'),
      ]) {
        unawaited(mpv.setProperty(k, v));
      }
    }
    unawaited(_applySubtitleStyle());
    for (final setting in _subtitleSettings) {
      setting.addListener(_subtitleStyleChanged);
    }
    unawaited(_applySound());
    unawaited(_applyPicture());
    for (final setting in _soundSettings) {
      setting.addListener(_soundChanged);
    }
    for (final setting in _pictureSettings) {
      setting.addListener(_pictureChanged);
    }
    pz.Pip.active.addListener(_pipChanged);
    pz.Pip.isSupported().then((ok) {
      if (mounted && ok) setState(() => _pipOk = true);
    });
    pz.ExternalPlayer.available().then((list) {
      if (mounted) setState(() => _externals = list);
    });
    FocusManager.instance.addListener(_onFocusChange);
    unawaited(_c.player.setVolume(_volume));
    if (_touch) {
      ScreenBrightness.instance.application.then<void>((b) => _brightness = b, onError: (Object _) {});
    }
    _openSideways();
    // A direct addon stream can claim audio focus immediately, notifying the shell.
    scheduleMicrotask(() {
      if (mounted) _loadAndPlay();
    });
    final ep = _c.ep;
    if (_c.store != null && ep != null && ep.name == null) {
      _c.store!.seasonOf(ep).then((eps) {
        final hit = eps.where((x) => x.season == ep.season && x.number == ep.number).firstOrNull;
        if (mounted && hit != null && _c.ep == ep) setState(() => _c.ep = hit.toPlayer());
      }, onError: (Object _) {});
    }
  }

  @override
  void didUpdateWidget(_PlayerView old) {
    super.didUpdateWidget(old);
    if (old.mini != widget.mini) {
      unawaited(_applyShape());
      if (widget.mini) {
        _letGoOfTurn();
      } else {
        _openSideways();
      }
      // Android would shrink the whole app around a player that's already a small window
      if (_pipOk) unawaited(pz.Pip.setAutoReady(_c.playing && !widget.mini, width: _c.videoW > 0 ? _c.videoW : 16, height: _c.videoH > 0 ? _c.videoH : 9));
      if (!widget.mini) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _poke();
          _keys.requestFocus();
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppSettings.videoBrightness.removeListener(_pictureBrightnessChanged);
    _warningTimer?.cancel();
    _c.subCheckTimer?.cancel();
    SubLog.line('==== player closed');
    _letGoOfTurn();
    if (_report.value case final r?) unawaited(PlaybackReport.keep(r.closed(_reportClock.elapsedMilliseconds)));
    for (final setting in _subtitleSettings) {
      setting.removeListener(_subtitleStyleChanged);
    }
    for (final setting in _soundSettings) {
      setting.removeListener(_soundChanged);
    }
    for (final setting in _pictureSettings) {
      setting.removeListener(_pictureChanged);
    }
    pz.Pip.active.removeListener(_pipChanged);
    if (_pipOk) unawaited(pz.Pip.setAutoReady(false));
    // the desktop mini player is the app window itself: give it back its size
    if (pz.Pip.active.value) unawaited(pz.Pip.exit());
    _sleepTimer?.cancel();
    _tapSkipTimer?.cancel();
    unawaited(_engine.restoreDisplay());
    _scanTimer?.cancel();
    _c.leave();
    _hide?.cancel();
    _noteTimer?.cancel();
    _seekBurst.cancel();
    _frozen.stop();
    FocusManager.instance.removeListener(_onFocusChange);
    _picture.dispose();
    _thumbs?.dispose();
    _thumbs = null;
    _panelRegion.dispose();
    _syncRegion.dispose();
    _episodesRegion.dispose();
    _sourcesRegion.dispose();
    _lockTimer?.cancel();
    _hudTimer?.cancel();
    if (_brightnessChanged) ScreenBrightness.instance.resetApplicationScreenBrightness().catchError((Object _) {});
    for (final s in _subs) {
      s.cancel();
    }
    if (_fullscreen && isDesktopNative) windowManager.setFullScreen(false);
    AudioFocus.release(this);
    _c.removeListener(_controllerChanged);
    _c.dispose();
    super.dispose();
  }

  void _onVideoSize((int, int) s) {
    if (!mounted || (s.$1 == _c.videoW && s.$2 == _c.videoH)) return;
    final first = _c.videoW == 0 && s.$1 > 0;
    setState(() {
      _c.videoW = s.$1;
      _c.videoH = s.$2;
    });
    // ambient lighting needs the picture's shape; refresh matching needs it decoding
    if (s.$1 > 0) unawaited(_applyPicture());
    if (first) unawaited(_maybeMatchDisplay());
  }

  Future<void> _readVideoSize() async {
    try {
      final w = double.tryParse(await _c.player.getProperty('dwidth') ?? '')?.round() ?? 0;
      final h = double.tryParse(await _c.player.getProperty('dheight') ?? '')?.round() ?? 0;
      if (w > 0 && h > 0) _onVideoSize((w, h));
    } catch (_) {}
  }

  /// The tracks come again under mpv's own numbers, so a subtitle from inside the file is found again by what it is.
  void _handedToMpv() {
    if (!mounted) return;
    final why = _c.player.handOver;
    SubLog.line('Media3 handed this video to mpv (${why?.kind ?? '?'}: ${why?.reason ?? ''})');
    final facts = _c.player.handOverFacts ?? const <String, Object?>{};
    _reportFrame = false;
    _editReport(
      (r) => r
          .withMedia3((facts['stats'] as Map?)?.cast<String, Object?>() ?? const {})
          .withHandOver(kind: why?.kind ?? 'error', reason: why?.reason ?? '', detail: facts['detail'] as String? ?? '', afterMs: facts['afterMs'] as int? ?? _reportClock.elapsedMilliseconds),
    );
    // (held longer than other notes: it is what a tester reads back to us)
    _switch(PlayerEngine.handOverNote(why), () {}, hold: const Duration(seconds: 5));
    final t = _c.activeSubTrack;
    if (t != null && PlayerController.isBuiltIn(t.url)) {
      _c.embeddedSid = null;
      _c.rePick = (t.lang, t.release);
    }
    _c.recovery.handedToMpv();
  }

  void _seek(Duration to) => _seekTo(to);

  void _seekTo(Duration to) {
    final end = _c.duration.value;
    if (end <= Duration.zero || _c.sources.isEmpty) return;
    final t = to < Duration.zero ? Duration.zero : (to > end ? end : to);
    _c.holdAt(t);
    _poke();
    _seekBurst.request(t);
  }

  late final _seekBurst = SeekBurst(_engineSeek);
  late final _frozen = FrozenPictureWatch(stuckNow: _pictureStuck, reseek: _engineSeek, reopen: (at) => unawaited(_reopenHere(at)));

  void _engineSeek(Duration t) {
    if (!mounted || _c.sources.isEmpty) return;
    _frozen.sent(t);
    if (_c.subPath != null || _c.embeddedSid != null) {
      SubLog.line('SEEK to ${PlayerController.secs(t)} (${_c.stream.seeksByReopening ? 'fMP4: may reopen' : 'plain seek'}) offset=${_c.stream.fileStart}');
    }
    _c.stream.seek(t);
  }

  /// On Media3 this never fires: it reports loading until its first frame, and its own watchdogs recover.
  bool _pictureStuck(Duration to) {
    if (!mounted || !_c.started || _c.reopening || !_c.playing || _c.buffering || _c.sources.isEmpty) return false;
    final at = _c.player.state.position;
    if (at > to + const Duration(milliseconds: 1500)) return false;
    return _c.buffered.value >= to + const Duration(seconds: 2);
  }

  Future<void> _reopenHere(Duration at) async {
    if (!mounted || _c.sources.isEmpty || _c.lastOpened == null) return;
    SubLog.line('the picture did not come back after a seek: opening it again at ${PlayerController.secs(at)}');
    await _c.stream.reopenHere(at);
  }

  void _showWarning() {
    final ep = _c.ep;
    final key = ep == null ? '' : '${ep.season}/${ep.number}';
    if (_warning == null || !AppSettings.contentWarning.value || widget.mini || _warnedFor == key) return;
    _warnedFor = key;
    setState(() => _warningUp = true);
    _warningTimer?.cancel();
    _warningTimer = Timer(const Duration(seconds: 7), () {
      if (mounted) setState(() => _warningUp = false);
    });
  }

  int get _pictureBrightness => AppSettings.videoBrightness.value.clamp(50, 200);

  void _pictureBrightnessChanged() {
    if (!mounted) return;
    if (_engine.adjustsBrightness) {
      unawaited(_engine.setBrightness(_pictureBrightness));
    } else {
      setState(() {});
    }
  }

  void _stepBrightness(int by) {
    final b = by == 0 ? 100 : (_pictureBrightness + by).clamp(50, 200);
    AppSettings.videoBrightness.set(b);
    final note = b == 100
        ? 'Brightness: as it comes'
        : (!_engine.adjustsBrightness && b > 100 ? 'Brighter needs the mpv player (Settings > Playback)' : 'Brightness $b%');
    _switch(note, () {});
  }

  void _setAudioDelay(int ms) {
    final clamped = ms.clamp(-5000, 5000);
    setState(() => _audioDelayMs = clamped);
    unawaited(_engine.setAudioDelay(clamped));
    final sign = clamped > 0 ? '+' : '';
    _switch(clamped == 0 ? 'Audio sync: 0 ms' : 'Audio sync: $sign$clamped ms', () {});
  }

  Future<void> _takeSnapshot() async {
    if (!_engine.snapshotOffered) return;
    try {
      final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vyse_snapshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final name = 'vyse_${DateTime.now().millisecondsSinceEpoch}.png';
      final path = '${dir.path}${Platform.pathSeparator}$name';
      await _engine.snapshot(path);
      if (!mounted) return;
      showToast(context, Text('Saved snapshot: $name', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.camera_alt_rounded);
    } catch (_) {
      if (!mounted) return;
      showToast(context, const Text('Snapshot failed on this video output', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
    }
  }

  bool _externalLaunched = false;

  Future<bool> _tryPreferredExternal(pz.Media m) async {
    final list = _externals.isNotEmpty ? _externals : await pz.ExternalPlayer.available();
    if (list.isEmpty) return false;
    final want = AppSettings.externalPlayerName.value.trim().toLowerCase();
    final chosen = want.isEmpty
        ? list.first
        : (list.where((p) => p.name.toLowerCase() == want).firstOrNull ?? list.first);
    final ep = _c.ep;
    final title = ep == null ? widget.media.title : '${widget.media.title} · ${_code(ep)}';
    final err = await chosen.open(m.uri, start: m.start ?? Duration.zero, title: title, headers: m.headers ?? const {});
    if (!mounted) return err == null;
    if (err == null) {
      _externalLaunched = true;
      showToast(context, Text('Playing in ${chosen.name} · Bijou paused', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.open_in_new_rounded);
      return true;
    }
    showToast(context, Text(err, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
    return false;
  }

  /// Once per load and not from the small window.
  Future<bool> _openElsewhere(pz.Media m) async {
    if (widget.mini || _externalLaunched) return false;
    return _tryPreferredExternal(m);
  }

  Future<void> _pickQuality(int? i, {String? note}) async {
    if (i == _c.variant || _c.sources.isEmpty) return;
    _switch(note ?? (i == null ? 'Picking quality' : 'Switching to ${_c.variants[i].label}'), () {},
        hold: note == null ? const Duration(milliseconds: 2400) : const Duration(seconds: 5));
    await _c.stream.pickQuality(i);
  }

  /// An LG TV's player draws no subtitle file: the app draws the lines (caption_overlay.dart).
  static List<Listenable> get _subtitleSettings => SubtitleStyle.settings;

  void _subtitleStyleChanged() => unawaited(_applySubtitleStyle());

  /// Styled ASS keeps its own look (mpv's default sub-ass-override=scale only scales it).
  Future<void> _applySubtitleStyle() async {
    await _engine.applySubtitleStyle();
    // (it put sub-pos back to its resting place: the next frame places it again if needed)
    if (mounted) setState(() {});
  }

  static final List<Listenable> _soundSettings = [
    AppSettings.audioDelayMs,
    AppSettings.audioPassthrough,
    AppSettings.audioChannels,
    AppSettings.volumeLevelling,
    AppSettings.hdrOutput,
  ];

  void _soundChanged() {
    unawaited(_applySound());
    if (mounted) setState(() {});
  }

  Future<void> _applySound() => _engine.applySound(
    delayMs: AppSettings.audioDelayMs.value,
    channels: AppSettings.audioChannels.value,
    levelling: AppSettings.volumeLevelling.value,
    // (not once this device has refused passthrough: see SourceRecovery._soundDropped)
    passthrough: AppSettings.audioPassthrough.value && !_c.recovery.passthroughGivenUp,
    hdr: AppSettings.hdrOutput.value,
  );

  void _nudgeDelay(int ms) => AppSettings.audioDelayMs.set((AppSettings.audioDelayMs.value + ms).clamp(-5000, 5000));

  String get _delayLabel {
    final ms = AppSettings.audioDelayMs.value;
    if (ms == 0) return 'In sync';
    return '${ms > 0 ? '+' : '−'}${(ms.abs() / 1000).toStringAsFixed(2)} s';
  }

  static final List<Listenable> _pictureSettings = [AppSettings.upscaler, AppSettings.ambientLight];

  void _pictureChanged() {
    unawaited(_applyPicture());
    if (mounted) setState(() {});
  }

  Future<void> _applyPicture() async {
    // (upscaling and ambient lighting are mpv shaders: nothing to do on another engine)
    await _engine.applyPicture(
      upscaler: pz.Upscaler.chosen(AppSettings.upscaler.value),
      // (the glow fills black bars: a cropped or stretched picture has none of its own)
      ambient: AppSettings.ambientLight.value && _shapeNow == PictureShape.fit,
      videoAspect: _c.videoW > 0 && _c.videoH > 0 ? _c.videoW / _c.videoH : null,
    );
  }

  void _setZoom(int percent) {
    final z = percent.clamp(50, 200);
    setState(() => _zoom = z);
    unawaited(_engine.setZoom(z));
    unawaited(_applyShape()); // (subtitles keep to the screen once the picture runs off it)
  }

  PictureShape get _shapeNow => widget.mini || pz.Pip.active.value ? PictureShape.fit : _shape;

  void _setShape(PictureShape s, {bool note = false}) {
    if (s.kept) AppSettings.pictureShape.set(s.id);
    if (note) {
      _switch('Aspect ratio: ${s.label}', () => _shape = s);
    } else {
      setState(() => _shape = s);
    }
    unawaited(_applyShape());
    unawaited(_applyPicture()); // ambient lighting goes with Fit only
  }

  Future<void> _applyShape({bool fresh = false}) async {
    final box = (_videoKey.currentContext?.findRenderObject() as RenderBox?)?.size;
    _shapeBox = box;
    await _engine.applyShape(_shapeNow, box: box, zoomPercent: _zoom, fresh: fresh);
  }

  /// Stays turned even with the rotation lock on (people watch with it on, and wanted a button).
  void _turn() {
    final size = MediaQuery.sizeOf(context);
    _turned = true;
    unawaited(SystemChrome.setPreferredOrientations(
      size.width > size.height ? const [DeviceOrientation.portraitUp] : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    ));
    _poke();
  }

  void _openSideways() {
    if (!_turnable || widget.mini || !AppSettings.playSideways.value) return;
    _turned = true;
    unawaited(SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
  }

  void _letGoOfTurn() {
    if (!_turned) return;
    _turned = false;
    unawaited(SystemChrome.setPreferredOrientations(const []));
  }

  bool get _turnable => (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) && !tvMenus;

  void _setSleep(int minutes) {
    _sleepTimer?.cancel();
    setState(() {
      _c.sleepMinutes = minutes == 0 ? null : minutes;
      _sleepAt = minutes > 0 ? DateTime.now().add(Duration(minutes: minutes)) : null;
    });
    if (minutes > 0) _sleepTimer = Timer(Duration(minutes: minutes), _sleepNow);
  }

  void _sleepNow() {
    _sleepTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _c.sleepMinutes = null;
      _sleepAt = null;
      _c.upNext = null;
    });
    _c.player.pause();
    showToast(context, const Text('Sleep timer: paused', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.bedtime_rounded);
  }

  String get _sleepTitle {
    final at = _sleepAt;
    if (_c.sleepMinutes == -1) return 'Pauses when this episode ends';
    if (at != null) return 'Pauses at ${TimeOfDay.fromDateTime(at).format(context)}';
    return 'Pause playback after';
  }

  Future<void> _maybeMatchDisplay() async {
    if (!AppSettings.matchRefreshRate.value) return;
    final id = _c.loadId;
    await _engine.matchDisplay(
      fullscreen: _fullscreen,
      video: () => !mounted || id != _c.loadId ? null : (duration: _c.duration.value, width: _c.videoW, height: _c.videoH),
    );
  }

  void _pipChanged() {
    if (mounted) setState(() {});
    unawaited(_applyShape()); // (a small window shows the whole picture)
  }

  /// On Windows and Linux the app window itself becomes the small player, so it gets a few controls.
  Widget _pipView() {
    final video = pz.VyseVideo(key: _videoKey, player: _c.player);
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux)) return Material(color: Colors.transparent, child: video);
    return Material(
      color: Colors.transparent,
      child: CallbackShortcuts(
        bindings: {
          ...backBindings(pz.Pip.exit),
          const SingleActivator(LogicalKeyboardKey.space): _togglePause,
        },
        child: Focus(
          autofocus: true,
          child: _MiniPlayer(video: video, playing: _c.playing, onTogglePause: _togglePause, onExpand: pz.Pip.exit),
        ),
      ),
    );
  }

  Future<void> _enterPip() async {
    setState(() {
      _panel = false;
      _chrome = false;
    });
    final err = await pz.Pip.enter(width: _c.videoW > 0 ? _c.videoW : 16, height: _c.videoH > 0 ? _c.videoH : 9);
    if (err != null && mounted) {
      showToast(context, Text(err, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.picture_in_picture_alt_rounded);
    }
  }

  bool get _canCopyLink => _c.playUrl.isNotEmpty && !AppSettings.hideCopyAndDownload.value;

  bool get _linkIsLocal {
    final host = Uri.tryParse(_c.playUrl)?.host ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  bool get _canDownload {
    // (nothing is downloaded on a TV: see NavLayout.downloadsHere)
    if (!NavLayout.downloadsHere || AppSettings.hideCopyAndDownload.value || _c.sources.isEmpty || _c.playUrl.isEmpty || _c.loadingSources) return false;
    final s = widget.server;
    return s == null || (s is DirectPlayback && s.downloadable && !s.isLocal);
  }

  Future<void> _download() async {
    if (!_canDownload) return;
    final src = _c.sources[_c.source];
    final ep = _c.ep;
    final url = _c.playUrl;
    final u = Uri.tryParse(url.split('#').first);
    final detail = ep != null ? [_code(ep), ?ep.name].join(' · ') : (widget.media.year ?? '');
    void say(String text, {IconData icon = Icons.download_rounded}) {
      if (mounted) showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
    }

    try {
      final lookup = await _downloadLookup();
      final meta = <String, Object?>{'lookup': ?lookup};
      final DownloadRequest r;
      final hash = _c.torrent ?? (_linkIsLocal ? u?.queryParameters['link'] : null);
      final index = int.tryParse(u?.queryParameters['index'] ?? '');
      if (hash != null && hash.isNotEmpty && index != null && _linkIsLocal) {
        final file = await Torrents.fileOf(hash, index);
        r = DownloadRequest(
          title: widget.media.title,
          detail: detail,
          poster: widget.media.poster(),
          kind: DownloadKind.torrent,
          url: url,
          torrentHash: hash,
          torrentFile: index,
          trackers: _c.pick?.stream.trackers ?? const [],
          torrentTitle: _c.pick?.stream.release,
          extension: RegExp(r'\.([A-Za-z0-9]{2,4})$').firstMatch(file?.path ?? '')?[1],
          meta: meta,
        );
      } else if (_linkIsLocal || u == null || !u.scheme.startsWith('http')) {
        // a manifest VyseTV wrote for this play: nothing to fetch as it is
        throw const DownloadRefused("This source can't be downloaded. Pick another one from Sources and try again.");
      } else {
        r = DownloadRequest(
          title: widget.media.title,
          detail: detail,
          poster: widget.media.poster(),
          kind: src.hls ? DownloadKind.hls : DownloadKind.file,
          url: url,
          headers: src.headers,
          exactHeaders: widget.server is DirectPlayback,
          audioLanguage: _c.audioNow?.language,
          subtitleLanguage: AppSettings.subtitleLanguage.value,
          meta: meta,
        );
      }
      final item = await Downloads.instance.add(r);
      say('Added to Downloads: ${[widget.media.title, if (ep != null) _code(ep)].join(' · ')}');
      unawaited(_saveSubtitleWith(item));
      if (mounted) setState(() => _panel = false);
    } on DownloadRefused catch (e) {
      say(e.message, icon: Icons.error_outline_rounded);
    } catch (_) {
      say("Couldn't start the download.", icon: Icons.error_outline_rounded);
    }
  }

  /// Not one inside the video: that comes along in the file.
  Future<void> _saveSubtitleWith(DownloadItem d) async {
    try {
      final on = _c.activeSubTrack;
      sub.SubtitleTrack? track = on != null && !PlayerController.cameWithVideo(on) ? on : null;
      if (track == null && on == null) {
        final mine = sub.inLanguage(_c.subtitleTracks, sub.preferredLang()).where((t) => !PlayerController.isBuiltIn(t.url) && t.provider != 'Built in').toList();
        track = mine.where((t) => !t.translated).firstOrNull ?? mine.firstOrNull;
      }
      if (track != null) {
        final content = _c.subCache[track.url] ?? await sub.fetchSubtitleContent(track);
        await Downloads.instance.saveSubtitle(d, content, lang: track.lang, language: track.language);
      }
    } catch (_) {}
  }

  String _code(PlayerEpisode ep) => SeasonLayouts.code(widget.media, ep.season, ep.number);

  /// The subtitle sites go by TMDB's id but IMDb's numbers.
  Future<(int?, int?)> _siteNumbers(PlayerEpisode? ep) async {
    final m = widget.media;
    if (m.isAddon || !m.isTv || ep == null) return MetaAddons.tmdbEpisode(m, ep?.season, ep?.number);
    return ImdbNumbers.of(m.id, ep.season, ep.number);
  }

  Future<Map<String, Object?>?> _downloadLookup() async {
    final ep = _c.ep;
    try {
      final a = widget.anime;
      if (a != null) {
        final spot = await AnimeTmdb.find(a.anime, ep?.number ?? 1).timeout(const Duration(seconds: 6));
        if (spot == null) return null;
        final (s, e) = await _siteNumbersOf(spot);
        return {'tmdb': spot.tmdbId, 'tv': !spot.movie, 'season': ?s, 'episode': ?e};
      }
      if (!widget.media.tmdbKnown || widget.server != null) return null;
      final (s, e) = await _siteNumbers(ep);
      return {'tmdb': widget.media.id, 'tv': widget.media.isTv, 'season': ?s, 'episode': ?e};
    } catch (_) {
      return null;
    }
  }

  Future<void> _copyLink() async {
    if (!_canCopyLink) return;
    await Clipboard.setData(ClipboardData(text: _c.playUrl));
    if (!mounted) return;
    showToast(context, const Text('Link copied', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.link_rounded);
  }

  Future<void> _openExternal(pz.ExternalPlayer p) async {
    if (_c.playUrl.isEmpty) return;
    final ep = _c.ep;
    final title = ep == null ? widget.media.title : '${widget.media.title} · ${_code(ep)}';
    final headers = _c.sources.isEmpty ? const <String, String>{} : _c.sources[_c.source].headers;
    final err = await p.open(_c.playUrl, start: _c.position.value, title: title, headers: headers);
    if (!mounted) return;
    if (err == null) {
      unawaited(_c.player.pause());
      setState(() => _panel = false);
    }
    showToast(
      context,
      Text(err ?? 'Playing in ${p.name} · Bijou is paused', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: err == null ? Icons.open_in_new_rounded : Icons.error_outline_rounded,
    );
  }

  void _applySubDelay() => _c.applySubDelay();

  Future<void> _loadAndPlay() async {
    final (:id, :viaNext) = _c.startLoad();
    _externalLaunched = false;
    final ep = _c.ep;
    setState(() => _chapters = const []);
    if (widget.server != null) return _loadServer(id);
    if (_c.pick != null) return _c.recovery.playPicked(id, viaNext: viaNext);
    _toSources(ep);
  }

  Future<void> _loadServer(int id) async {
    final ServerStream stream;
    try {
      stream = await widget.server!.open(_c.ep);
    } catch (e) {
      if (!_c.current(id)) return;
      _c.subsLoading = false;
      _c.failed(outsideError(e));
      return;
    }
    if (!_c.current(id)) return;
    final src = stream.source;
    _c.found(src);
    _c.resumeAt ??= stream.resumeAt;
    await _c.recovery.play(src, at: _c.resumeAt);
    if (!_c.current(id)) return;
    _loadSubtitles(id, stream.subtitles);
    unawaited(stream.moreSubtitles?.then((more) {
      if (_c.current(id) && more.isNotEmpty) _loadSubtitles(id, [...stream.subtitles, ...more]);
    }));
  }

  /// Also the addons asked with the picked file's name and size, as Stremio asks.
  Future<List<sub.SubtitleTrack>> _addonSubtitles(PlayerEpisode? ep) async {
    final picked = _c.pick?.stream;
    final own = picked?.subtitles ?? const <sub.SubtitleTrack>[];
    if (Addons.subtitleAddons.isEmpty) return own;
    try {
      final t = await Addons.target(widget.media, season: ep?.season, episode: ep?.number, anime: widget.anime?.anime);
      return [...own, ...await Addons.subtitles(t, filename: picked?.filename, size: picked?.sizeBytes)];
    } catch (_) {
      return own;
    }
  }

  /// A title from a metadata addon reaches the sites only once it is matched to TMDB.
  Future<List<sub.SubtitleTrack>> _filmSubtitles(PlayerEpisode? ep) async {
    Future<List<sub.SubtitleTrack>> sites() async {
      if (!widget.media.tmdbKnown) return const [];
      final (s, e) = await _siteNumbers(ep);
      return sub.fetchSubtitles(widget.media, season: s, episode: e);
    }

    final l = await Future.wait([
      sites().catchError((Object _) => <sub.SubtitleTrack>[]),
      _addonSubtitles(ep),
    ]);
    return [...l[0], ...l[1]];
  }

  void _fetchAddonSubs(int id) {
    _addonSubtitles(_c.ep).then((l) {
      if (!mounted || id != _c.loadId || l.isEmpty) return;
      _c.addonSubs = l;
      _useAnimeSubs(id);
    });
    _fetchSiteSubs(id);
  }

  static Future<(int?, int?)> _siteNumbersOf(TmdbSpot spot) async => switch ((spot.season, spot.episode)) {
    (final int s, final int e) when !spot.movie => await ImdbNumbers.of(spot.tmdbId, s, e),
    final own => own,
  };

  /// AniList counts a cour's episodes from 1, TMDB by seasons of the whole show; skip times go by
  /// TMDB's numbers, the sites by IMDb's.
  void _fetchSiteSubs(int id) {
    final a = widget.anime?.anime;
    if (a == null || _c.siteSubsFor == id) return;
    _c.siteSubsFor = id;
    final n = _c.ep?.number ?? 1;
    unawaited(() async {
      try {
        final spot = await AnimeTmdb.find(a, n);
        SubLog.line(spot == null ? 'ANIME on TMDB: episode $n not found' : 'ANIME on TMDB: episode $n is $spot');
        if (spot == null || !mounted || id != _c.loadId) return;
        unawaited(fetchSegments(tmdbId: spot.tmdbId, season: spot.season, episode: spot.episode).then((s) {
          if (mounted && id == _c.loadId) setState(() => _c.segments = s);
        }));
        final (s, e) = await _siteNumbersOf(spot);
        final l = await sub.fetchSubtitlesFor(spot.tmdbId, tv: !spot.movie, season: s, episode: e);
        if (!mounted || id != _c.loadId || l.isEmpty) return;
        _c.siteSubs = l;
        _useAnimeSubs(id);
      } catch (e) {
        SubLog.line('ANIME on TMDB: $e');
      }
    }());
  }

  /// Picture subtitles (PGS, VobSub) are left out: they have no text for the overlay to draw.
  Future<void> _scanEmbedded() async {
    if (!mounted) return;
    final mpv = _c.player;
    final id = _c.loadId;
    Future<String> get(String p) async {
      try {
        return await mpv.getProperty(p) ?? '';
      } catch (_) {
        return '';
      }
    }

    final found = <sub.SubtitleTrack>[];
    if (_c.notMpv) {
      // Media3 (and the mpv it hands over to) and an LG TV's player list tracks under their own ids
      for (final t in _c.player.state.tracks.subtitle) {
        if (t.isExternal || t.id == 'no' || t.id == 'auto') continue;
        final codec = (t.codec ?? '').toLowerCase();
        final lang = t.language ?? '';
        found.add(sub.subtitleTrack(
          'builtin-${t.id}',
          'Built in',
          lang.isEmpty ? 'und' : lang,
          '${_c.sidPrefix}${t.id}',
          release: [if ((t.title ?? '').isNotEmpty) t.title!, if (t.isForced) 'Forced'].join(' · '),
          format: codec.contains('ass') || codec.contains('ssa') ? 'ass' : 'srt',
        ));
      }
    }
    final n = _c.notMpv ? 0 : int.tryParse(await get('track-list/count')) ?? 0;
    for (var i = 0; i < n; i++) {
      if (await get('track-list/$i/type') != 'sub' || await get('track-list/$i/external') == 'yes') continue;
      final codec = (await get('track-list/$i/codec')).toLowerCase();
      if (!const {'subrip', 'srt', 'ass', 'ssa', 'webvtt', 'mov_text', 'text'}.contains(codec)) continue;
      final sid = await get('track-list/$i/id');
      final lang = await get('track-list/$i/lang');
      final title = await get('track-list/$i/title');
      final forced = await get('track-list/$i/forced') == 'yes';
      found.add(sub.subtitleTrack(
        'builtin-$sid',
        'Built in',
        lang.isEmpty ? 'und' : lang,
        'mpv-sid:$sid',
        release: [if (title.isNotEmpty) title, if (forced) 'Forced'].join(' · '),
        format: codec == 'ass' || codec == 'ssa' ? 'ass' : 'srt',
      ));
    }
    if (!mounted || id != _c.loadId) return;
    final chapters = <PlayerChapter>[];
    final count = int.tryParse(await get('chapter-list/count')) ?? 0;
    for (var i = 0; i < count; i++) {
      final at = double.tryParse(await get('chapter-list/$i/time'));
      if (at == null) continue;
      final title = (await get('chapter-list/$i/title')).trim();
      chapters.add(PlayerChapter(Duration(milliseconds: ((at + _c.stream.fileStart) * 1000).round()), title.isEmpty ? 'Chapter ${i + 1}' : title));
    }
    if (!mounted || id != _c.loadId) return;
    final files = _c.builtIn.where((t) => !PlayerController.isBuiltIn(t.url));
    setState(() {
      _c.builtIn = [...found, ...files];
      _chapters = chapters;
    });
    // after Media3 handed over to mpv: the track that was on, under its new id
    final again = _c.rePick;
    if (again != null && found.isNotEmpty) {
      _c.rePick = null;
      final t = found.where((b) => b.lang == again.$1 && b.release == again.$2).firstOrNull ?? found.where((b) => b.lang == again.$1).firstOrNull;
      if (t != null) {
        unawaited(_setSubtitleTrack(t));
        return;
      }
    }
    _pickBuiltIn(id);
    unawaited(_c.sync.arm());
  }

  Future<void> _torrentSubtitles(String hash, int id) async {
    final files = await Torrents.subtitleFiles(hash);
    if (files.isEmpty || !mounted || id != _c.loadId) return;
    final tracks = <sub.SubtitleTrack>[];
    for (final (i, f) in files.indexed) {
      final name = f.path.split(RegExp(r'[/\\]')).last;
      final words = name.replaceFirst(RegExp(r'\.[^.]+$'), '').split(RegExp(r'[\s._\-\[\]()]+')).where((w) => w.isNotEmpty).toList();
      String? lang;
      for (final w in words.reversed.take(3)) {
        lang = sub.exactLanguage(w);
        if (lang != null) break;
      }
      final ext = name.split('.').last.toLowerCase();
      tracks.add(sub.subtitleTrack('torrent-$i', 'Built in', lang ?? 'und', f.url, release: name, format: ext == 'ssa' ? 'ass' : ext));
    }
    if (!mounted || id != _c.loadId) return;
    setState(() => _c.builtIn = [..._c.builtIn.where((t) => PlayerController.isBuiltIn(t.url)), ...tracks]);
    _pickBuiltIn(id);
  }

  /// A built-in track in the Settings language (timed to this very file) beats one found online.
  void _pickBuiltIn(int id) {
    final r = _c.restoreSub;
    if (r != null && !_c.subsChosen && id == _c.loadId) {
      final url = r['url'];
      if (url is String && PlayerController.isBuiltIn(url) && !url.startsWith(_c.sidPrefix)) {
        // remembered under the other engine's number for it: Settings' default takes over
        _c.restoreSub = null;
      } else {
        if (url is String && PlayerController.isBuiltIn(url)) {
          final t = _c.builtIn.where((b) => b.url == url).firstOrNull;
          if (t != null) {
            _c.restoreSub = null;
            _c.subsChosen = true;
            _setSubtitleTrack(t);
          }
        }
        return;
      }
    }
    if (!AppSettings.subtitlesEnabled || _c.subsChosen || id != _c.loadId) return;
    if (_c.activeSubTrack?.provider == 'Built in') return;
    final mine = sub.inLanguage(_c.builtIn, sub.preferredLang());
    final pick = mine.where((t) => !t.release.contains('Forced')).firstOrNull ?? mine.firstOrNull;
    if (pick != null) _setSubtitleTrack(pick);
  }

  void _usePick(AddonPick p) {
    setState(() => _sourcesOverlay = false);
    if (!_c.recovery.handPick(p)) return;
    _switch('Switching to ${p.stream.addon.name}', () {});
    _loadAndPlay();
  }

  void _sayBest(AddonStream s) {
    showToast(
      context,
      Text(
        'Best source: ${[if (s.quality != 'SD') s.quality, ?s.audio, ?s.channels, s.addon.name].join(' · ')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.auto_awesome_rounded,
    );
  }

  void _reportBadCurrentSource() {
    if (_c.pick == null) return;
    if (_c.recovery.reportBad()) {
      showToast(context, const Text('Flagged bad source · switching to next…', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.flag_rounded);
      return;
    }
    setState(() {
      _panel = false;
      _sourcesOverlay = true;
    });
    showToast(context, const Text('Flagged bad source · choose another source', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.flag_rounded);
  }

  void _toSources(PlayerEpisode? ep) {
    if (widget.mini) {
      // the small window has no page of its own to swap for the list
      showToast(
        context,
        Text(
          "Couldn't find a source for ${ep == null ? widget.media.title : SeasonLayouts.label(widget.media, ep.season, ep.number)}",
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        icon: Icons.error_outline_rounded,
      );
      widget.onClose?.call();
      return;
    }
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      settings: const RouteSettings(name: SourcesPage.route),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => SourcesPage(media: widget.media, episode: ep, runtime: widget.runtime, anime: widget.anime),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  void _useAnimeSubs(int id) {
    final seen = <String>{};
    _loadSubtitles(id, [
      for (final t in [..._c.addonSubs, ..._c.siteSubs])
        if (seen.add(t.url)) t,
    ]);
  }

  void _loadSubtitles(int id, List<sub.SubtitleTrack> tracks) {
    try {
      if (!mounted || id != _c.loadId) return;
      setState(() {
        _c.subtitleTracks = _c.withStreamSubs(tracks);
        _c.subsLoading = false;
      });
      if (_c.restoreSub != null && !_c.subsChosen) {
        _resumeSubtitle(id);
      } else if (AppSettings.subtitlesEnabled && !_c.subsChosen && _c.subsPicked != id && _c.activeSubTrack?.provider != 'Built in') {
        // once per episode: later refreshes (anime's addons and sites answering in turn) keep what's on, or off
        final mine = sub.inLanguage(_c.subtitleTracks, sub.preferredLang());
        final pick = mine.where((t) => !t.translated).firstOrNull ?? mine.firstOrNull;
        if (pick != null) {
          _c.subsPicked = id;
          unawaited(_autoSubtitle(id, mine));
        } else if (_c.activeSubTrack == null && _c.subtitle != 'Off') {
          setState(() => _c.subtitle = 'Off');
        }
      }
    } catch (_) {}
  }

  /// Falls through to the next file in your language (up to five) when one won't load.
  Future<void> _autoSubtitle(int id, List<sub.SubtitleTrack> mine) async {
    final real = mine.where((t) => !t.translated).toList();
    final order = real.isNotEmpty ? real : mine.take(1).toList();
    sub.SubtitleTrack? first;
    var tried = 0;
    for (final t in order) {
      if (tried >= 5) break;
      if (_c.subFailed.contains(t.url)) continue;
      tried++;
      first ??= t;
      final seq = _c.subSeq;
      if (await _setSubtitleTrack(t, quiet: true)) return;
      if (!mounted || id != _c.loadId || _c.subsChosen || _c.subSeq != seq + 1) return;
      SubLog.line('  the automatic pick tries the next ${t.language} file');
    }
    if (first == null || !mounted || id != _c.loadId) return;
    showToast(
      context,
      Text(
        tried == 1 ? "Couldn't load ${first.language} subtitles from ${first.provider}. Try another." : "Couldn't load any of $tried ${first.language} subtitles. Try another.",
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.error_outline_rounded,
    );
  }

  Future<void> _resumeSubtitle(int id) async {
    final r = _c.restoreSub;
    if (r == null) return;
    if (r['off'] == true) {
      _c.restoreSub = null;
      _c.subsChosen = true;
      await _setSubtitleTrack(null);
      return;
    }
    final url = '${r['url'] ?? ''}';
    if (url.isEmpty) {
      _c.restoreSub = null;
      return;
    }
    if (PlayerController.isBuiltIn(url)) return; // waits for the file's own tracks (_pickBuiltIn)
    _c.restoreSub = null;
    final listed = _c.subtitleTracks.where((t) => t.url == url || (t.provider == r['provider'] && t.id == r['id'])).firstOrNull;
    final track = listed ??
        sub.SubtitleTrack(
          id: '${r['id'] ?? url}',
          provider: '${r['provider'] ?? 'Subtitles'}',
          lang: '${r['lang'] ?? 'und'}',
          language: '${r['language'] ?? 'Subtitles'}',
          release: '${r['release'] ?? ''}',
          url: url,
          format: '${r['format'] ?? 'srt'}',
          translated: r['translated'] == true,
        );
    _c.subsChosen = true;
    await _setSubtitleTrack(track);
    if (!mounted || id != _c.loadId || _c.activeSubTrack != null) return;
    // gone from where it came from: Settings' default, at no delay
    _c.subsChosen = false;
    if (_c.clearSubOffset()) _applySubDelay();
    _loadSubtitles(id, _c.subtitleTracks);
  }

  Future<bool> _setSubtitleTrack(sub.SubtitleTrack? track, {bool quiet = false}) async {
    final seq = ++_c.subSeq;
    SubLog.line(track == null
        ? 'PICK off'
        : 'PICK ${track.language} · ${track.provider} · ${track.format}${track.translated ? ' · translated' : ''} · ${SubLog.clip(track.release, 50)} · ${SubLog.clip(track.url, 90)}');
    _c.embeddedSid = null;
    if (track != null && PlayerController.isBuiltIn(track.url)) {
      final sid = track.url.substring(8);
      _c.subPath = null;
      _c.sync.leaveAlone();
      try {
        if (_c.notMpv) {
          final t = _c.player.state.tracks.subtitle.where((x) => x.id == sid).firstOrNull;
          if (t != null) await _c.player.selectSubtitleTrack(t);
        } else {
          await _c.player.command(['change-list', 'sub-files', 'clr', '']);
          await _c.player.setProperty('sid', sid);
        }
      } catch (e) {
        SubLog.line('  built-in #$sid FAILED: $e');
      }
      _c.embeddedSid = sid;
      if (mounted) setState(() { _c.activeSubTrack = track; _c.subtitle = track.language; _c.cues = const []; });
      unawaited(_c.checkSubs('after pick'));
      return true;
    }
    if (track == null) {
      _c.subPath = null;
      _c.sync.fileOff();
      if (!_c.notMpv && _c.secondarySubPath == null) {
        await _c.player.command(['change-list', 'sub-files', 'clr', '']);
        await _c.player.selectSubtitleTrack(pz.SubtitleTrack.off);
      } else if (!_c.notMpv) {
        await _c.player.setProperty('sid', 'no');
      } else {
        await _c.player.selectSubtitleTrack(pz.SubtitleTrack.off);
      }
      if (mounted) setState(() { _c.activeSubTrack = null; _c.subtitle = 'Off'; _c.cues = const []; });
      return true;
    }
    try {
      if (track.translated && !_c.subCache.containsKey(track.url) && mounted) {
        showToast(context, Text('Translating subtitles to ${track.language}…', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.translate_rounded);
      }
      final sw = Stopwatch()..start();
      final cached = _c.subCache.containsKey(track.url);
      final content = _c.subCache[track.url] ??= await sub.fetchSubtitleContent(track);
      if (seq != _c.subSeq || !mounted) {
        SubLog.line('  dropped: another subtitle was picked while this one loaded');
        return false;
      }
      final cues = parseCues(content);
      SubLog.line('  ${cached ? 'cached' : 'downloaded in ${sw.elapsedMilliseconds} ms'}: ${content.length} chars, ${cues.length} lines'
          '${cues.isEmpty ? '' : ' from ${cues.first.start.toStringAsFixed(1)}s to ${cues.last.end.toStringAsFixed(1)}s'}, starts "${SubLog.clip(content, 50)}"');
      if (cues.isEmpty) SubLog.line('  WARNING: no lines could be read from it');
      final path = await _c.writeSub(track, content);
      _c.sync.newFile(track.url);
      _c.subPath = path;
      _c.subRetried = null;
      _c.subLooks = 0;
      final mpv = _c.player;
      if (_c.notMpv) {
        // (a video not open yet takes the file with its open: see _open)
        await mpv.addSubtitleFile(Uri.file(path).toString(), title: track.language, language: track.lang);
        SubLog.line('  handed to ${_c.tvPlayer ? "the TV's player" : 'Media3'}: ${path.split(Platform.pathSeparator).last}');
      } else {
        if (_c.secondarySubPath == null) await mpv.setProperty('sub-files', path);
        await mpv.command(['sub-add', path, 'select', track.language, track.lang]);
        SubLog.line('  handed to mpv: ${path.split(Platform.pathSeparator).last}');
        await _c.dropOtherSubs(path);
      }
      if (mounted) setState(() { _c.activeSubTrack = track; _c.subtitle = track.language; _c.cues = cues; });
      _c.sync.fileOn();
      _warnIfShort(cues);
      unawaited(_c.checkSubs('after pick'));
      return true;
    } catch (e) {
      SubLog.line('  FAILED: $e');
      _c.subFailed.add(track.url);
      if (mounted && seq == _c.subSeq && !quiet) {
        showToast(
          context,
          Text("Couldn't load ${track.language} subtitles from ${track.provider}. Try another.", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.error_outline_rounded,
        );
      }
      return false;
    }
  }

  /// A file whose lines stop long before the film ends is for something else (a making-of, a trailer).
  void _warnIfShort(List<SyncCue> cues) {
    final total = _c.duration.value.inMilliseconds / 1000;
    if (cues.isEmpty || total < 600) return;
    final end = cues.last.end;
    if (end >= total * .6) return;
    String clock(double s) => '${s ~/ 3600 > 0 ? '${s ~/ 3600}:' : ''}${((s % 3600) ~/ 60).toString().padLeft(s ~/ 3600 > 0 ? 2 : 1, '0')}:${(s % 60).floor().toString().padLeft(2, '0')}';
    SubLog.line('  WARNING: its lines end at ${end.toStringAsFixed(0)}s of a ${total.toStringAsFixed(0)}s video');
    if (!mounted) return;
    showToast(
      context,
      Text('These subtitles stop at ${clock(end)} of ${clock(total)}. They are probably for another video; try another.', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: Icons.warning_amber_rounded,
    );
  }

  void _syncNews(SyncNews n) {
    if (!mounted) return;
    showToast(context, Text(n.say, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.subtitles_rounded);
    if (n.switchTo case final t?) unawaited(_setSubtitleTrack(t));
  }

  Future<void> _setSecondarySubtitleTrack(sub.SubtitleTrack? track) async {
    if (_c.notMpv) return;
    final mpv = _c.player;
    if (track == null) {
      _c.secondarySubPath = null;
      if (mounted) setState(() => _c.secondarySubTrack = null);
      try {
        await mpv.setProperty('secondary-sid', 'no');
        await mpv.setProperty('secondary-sub-visibility', 'no');
      } catch (_) {}
      return;
    }
    _c.sync.secondTrackWanted();
    try {
      String sid;
      if (PlayerController.isBuiltIn(track.url)) {
        sid = track.url.substring(8);
        _c.secondarySubPath = null;
      } else {
        final content = _c.subCache[track.url] ??= await sub.fetchSubtitleContent(track);
        final path = await _c.writeSub(track, content, second: true);
        _c.secondarySubPath = path;
        await mpv.command(['sub-add', path, 'auto', track.language, track.lang]);
        final n = int.tryParse((await mpv.getProperty('track-list/count')) ?? '') ?? 0;
        final wantNorm = path.replaceAll('\\', '/').toLowerCase();
        String? found;
        for (var i = 0; i < n; i++) {
          if (await mpv.getProperty('track-list/$i/type') != 'sub') continue;
          final extFile = ((await mpv.getProperty('track-list/$i/external-filename')) ?? '').replaceAll('\\', '/').toLowerCase();
          if (extFile == wantNorm) {
            found = await mpv.getProperty('track-list/$i/id');
            break;
          }
        }
        if (found == null || found.isEmpty) throw StateError('Secondary track not registered');
        sid = found;
      }
      await mpv.setProperty('secondary-sub-visibility', 'yes');
      await mpv.setProperty('secondary-sid', sid);
      if (mounted) setState(() => _c.secondarySubTrack = track);
    } catch (_) {
      if (mounted) {
        showToast(context, Text("Couldn't load dual subtitle (${track.language}).", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      }
    }
  }

  /// Owned by the app's window on Windows so it opens in front, even full screen; Android's copies
  /// the file into the cache, so no storage permission is needed.
  Future<String?> _systemSubtitlePicker() => Platform.isWindows
      ? const MethodChannel('vyse/folders').invokeMethod<String>('pickFile', {'title': 'Choose a subtitle file'})
      : const MethodChannel('vyse/files').invokeMethod<String>('pickSubtitle');

  Future<String?> _pickLocalSubtitlePath() async {
    try {
      if (Platform.isWindows) return await _systemSubtitlePicker();
      if (Platform.isMacOS) {
        final r = await Process.run('osascript', ['-e', 'POSIX path of (choose file of type {"srt","vtt","ass","ssa","sub"})']).timeout(const Duration(minutes: 2));
        final out = r.stdout.toString().trim();
        return out.isEmpty ? null : out;
      }
      if (Platform.isLinux) {
        final r = await Process.run('zenity', ['--file-selection', '--title=Select subtitle file', '--file-filter=Subtitles | *.srt *.vtt *.ass *.ssa *.sub']).timeout(const Duration(minutes: 2));
        final out = r.stdout.toString().trim();
        return out.isEmpty ? null : out;
      }
    } catch (_) {}
    return null;
  }

  /// Many TVs have no system picker: there the path is asked for.
  Future<void> _loadLocalSubtitle() async {
    String? picked;
    var asked = false;
    if (Platform.isWindows || Platform.isAndroid) {
      try {
        picked = await _systemSubtitlePicker();
        asked = true;
      } catch (e) {
        SubLog.line('LOCAL: no file picker here ($e), asking for a path');
      }
    }
    if (!asked) picked = await _askSubtitlePath();
    if (!mounted || picked == null || picked.isEmpty) return;
    final file = File(picked);
    if (!file.existsSync()) {
      showToast(context, const Text('Subtitle file not found at that path.', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      return;
    }
    SubLog.line('LOCAL: ${picked.split(RegExp(r'[\\/]')).last} (${file.lengthSync()} bytes)');
    final track = sub.localSubtitleTrack(picked);
    setState(() {
      if (!_c.subtitleTracks.any((t) => t.url == track.url)) {
        _c.subtitleTracks = [track, ..._c.subtitleTracks];
      }
      _c.subsChosen = true;
    });
    await _setSubtitleTrack(track);
  }

  Future<String?> _askSubtitlePath() async {
    final ctl = TextEditingController();
    final canBrowse = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    _typing = true;
    String? picked;
    try {
      picked = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.surfaceHi,
          title: const Text('Load local subtitle', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700)),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: ctl,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'Subtitle file path (.srt, .vtt, .ass)',
                    labelStyle: TextStyle(color: Colors.white70),
                  ),
                ),
                if (canBrowse) ...[
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final path = await _pickLocalSubtitlePath();
                        if (path != null && ctx.mounted) ctl.text = path;
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Browse…'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim().replaceAll('"', '')), child: const Text('Load')),
          ],
        ),
      );
    } finally {
      _typing = false;
      ctl.dispose();
    }
    return picked;
  }

  void _mpvLog(pz.PlayerLog l) {
    if (!SubLog.enabled) return;
    final t = l.text.trim();
    if (t.isEmpty) return;
    final level = l.level.name;
    final subby = l.prefix.contains('sub') || l.prefix.contains('ass') || RegExp(r'\b(Subs|subtitle|sub-|--sid)', caseSensitive: false).hasMatch(t);
    if (subby || level == 'warn' || level == 'error' || level == 'fatal') SubLog.line('mpv [${l.prefix}] $level: ${SubLog.clip(t, 200)}');
  }

  void _watchForTvBasic(pz.PlayerLog l) {
    if (l.prefix != 'tv-basic') return;
    _editReport((r) => r.withTvBasicPlayer(l.text.trim()));
    SubLog.line("the TV's streaming player gave way to its basic player: ${l.text.trim()}");
  }

  void _onRecovery(RecoveryEvent e) {
    if (!mounted) return;
    switch (e) {
      case OpeningSource(:final src):
        AudioFocus.claim(this, _c.player.pause);
        _beginReport(src);
        _seekBurst.cancel();
        _frozen.stop();
        setState(() {
          _engine.newVideo();
          _thumbs?.dispose();
          _thumbs = null;
        });
        if (src.thumbsVtt case final vttUrl?) {
          unawaited(SeekThumbTrack.load(vttUrl, headers: src.headers).then((t) {
            if (!mounted || src.url != _c.sources.elementAtOrNull(_c.source)?.url) {
              t?.dispose();
              return;
            }
            setState(() => _thumbs = t);
          }));
        }
      case PickedOpened(:final id, :final ep):
        if (widget.anime != null) {
          _fetchAddonSubs(id);
          _useAnimeSubs(id);
        } else {
          unawaited(_filmSubtitles(ep).then((tracks) => _loadSubtitles(id, tracks)));
        }
      case TorrentOpened(:final hash, :final id):
        unawaited(_torrentSubtitles(hash, id));
      case BestChosen(:final stream):
        _sayBest(stream);
      case NothingToPlay(:final ep):
        _toSources(ep);
      case SourceSwapped(:final stalled, :final label):
        showToast(
          context,
          Text(stalled ? 'Source stalled · switching to $label…' : "Source didn't start · switching to $label…", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.swap_horiz_rounded,
        );
      case SteppedDown(:final from, :final to, :final why):
        _editReport((r) => r.withStepDown(from: from, to: to, why: why));
        _switch("This TV can't decode $from here · playing $to", () {}, hold: const Duration(seconds: 5));
      case EngineError(:final error):
        final relay = RelayLog.instance;
        _editReport((r) => relay.used ? r.withFailure(error.message).withRelay(relay.line) : r.withFailure(error.message));
      case GaveUp():
        _poke();
      case PartDropped(:final part, :final line):
        _editReport((r) => r.withDropped(part, line));
      case SoundDropped(:final line):
        if (widget.mini) return;
        showToast(
          context,
          Text(line, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.volume_off_rounded,
        );
      case PictureDropped():
        _editReport((r) => r.withFailure('no picture'));
        _poke();
      case ServerBusy(:final line, :final secs):
        _editReport((r) => r.withServerBusy(line));
        _switch('The server is busy · trying again in $secs s', () {}, hold: Duration(seconds: secs < 3 ? 3 : (secs > 65 ? 65 : secs)));
    }
  }

  final _report = ValueNotifier<PlaybackReport?>(null);
  final _reportClock = Stopwatch();
  bool _reportFrame = false;

  void _editReport(PlaybackReport Function(PlaybackReport r) change) {
    final r = _report.value;
    // (not once the page has gone: what was kept as it closed is the last word)
    if (r == null || !mounted) return;
    final next = change(r);
    if (identical(next, r)) return;
    _report.value = next;
    unawaited(PlaybackReport.keep(next));
  }

  void _beginReport(StreamSource src) {
    final addon = _c.pick?.stream.addon.name;
    final ep = _c.ep;
    _reportClock
      ..reset()
      ..start();
    _reportFrame = false;
    _saidLesser = false;
    _report.value = PlaybackReport.begin(
      title: ep == null ? widget.media.title : '${widget.media.title} · ${SeasonLayouts.label(widget.media, ep.season, ep.number)}',
      source: addon ?? widget.server?.label ?? src.server,
      link: _c.torrent != null
          ? 'Torrent'
          : [if (addon != null || widget.server != null) src.server, src.quality].where((x) => x.isNotEmpty).toSet().join(' · '),
      url: src.url,
      // (a Media3 player that has handed one video to mpv plays the next ones on mpv too)
      engine: _c.tvPlayer ? _c.player.playerType : (!_c.media3 ? 'mpv' : (_c.player.mpvCore ? 'mpv-kept' : 'media3')),
    );
    unawaited(PlaybackReport.keep(_report.value!));
    unawaited(PlaybackReport.device().then((caps) => _editReport((r) => r.withDevice(caps))));
  }

  void _reportFirstFrame() {
    if (_reportFrame || _report.value == null) return; // (a seek shows a first frame too)
    _reportFrame = true;
    _editReport((r) => r.withFirstFrame(_reportClock.elapsedMilliseconds));
    unawaited(_refreshReport().then((_) => _sayLesser()));
  }

  bool _saidLesser = false;

  /// The sound output can open a moment after the first frame, so it is read once more when it had nothing yet.
  Future<void> _sayLesser({bool again = true}) async {
    if (!mounted || _saidLesser || widget.mini) return;
    final report = _report.value;
    if (report == null) return;
    final line = report.lesser;
    if (line == null) {
      if (!again || report.heard.isNotEmpty) return;
      final seq = _c.openSeq;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted || seq != _c.openSeq) return;
      await _refreshReport();
      return _sayLesser(again: false);
    }
    _saidLesser = true;
    showToast(
      context,
      Text(line, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: Icons.info_outline_rounded,
    );
  }

  /// Where the engine has no stats call (a desktop).
  static const _reportProperties = [
    'video-codec', 'video-params/w', 'video-params/h', 'video-params/gamma', 'video-bitrate', 'container-fps', 'hwdec-current',
    'audio-codec-name', 'audio-params/samplerate', 'audio-params/hr-channels', 'audio-params/format', 'audio-out-params/hr-channels',
    'current-tracks/audio/codec-profile',
    'current-tracks/audio/demux-channel-count', 'current-tracks/audio/demux-samplerate',
  ];

  Future<void> _refreshReport() async {
    if (_report.value == null) return;
    final media3 = _c.media3 && !_c.player.mpvCore;
    Map<String, Object?> facts;
    try {
      facts = await _c.player.getStats();
      if (!media3 && facts['video-params/w'] == null && _c.player.mpvCore && _c.player.playerType != 'exoplayer') {
        facts = {
          for (final name in _reportProperties) name: await _c.player.getProperty(name),
          'dvSourceProfile': int.tryParse(await _c.player.getProperty('current-tracks/video/dolby-vision-profile') ?? ''),
        };
      }
    } catch (_) {
      facts = const {};
    }
    if (!mounted) return;
    final audio = _c.audioNow;
    final t = _c.activeSubTrack;
    _editReport((r) {
      r = _c.tvPlayer ? r.withTv(facts) : (media3 ? r.withMedia3(facts) : r.withMpv(facts));
      r = r.withSoundSettings(
        passthrough: AppSettings.audioPassthrough.value,
        decodeForced: AppSettings.volumeLevelling.value || AppSettings.audioChannels.value == 'stereo',
      );
      if (audio != null) r = r.withAudio(language: _c.audioName(audio), codec: audio.codec, channels: audio.channels, sampleRate: audio.sampleRate);
      return t == null
          ? r.withSubtitle()
          : r.withSubtitle(
              name: t.release.isEmpty ? t.language : t.release,
              language: t.language,
              origin: t.provider == 'Built in'
                  ? (PlayerController.isBuiltIn(t.url) ? 'Inside the file' : 'A file in the torrent')
                  : (t.translated ? '${t.provider}, translated' : t.provider),
            );
    });
  }

  void _switch(String note, VoidCallback change, {Duration hold = const Duration(milliseconds: 2400)}) {
    setState(() {
      change();
      _note = note;
    });
    _noteTimer?.cancel();
    _noteTimer = Timer(hold, () {
      if (mounted) setState(() => _note = null);
    });
  }

  void _setSpeed(double raw, {bool announce = false}) {
    final clamped = raw.clamp(0.25, 8.0);
    final next = (clamped * 20).roundToDouble() / 20;
    setState(() => _speed = next);
    _c.player.setRate(next);
    if (announce && mounted) {
      showToast(context, Text('Speed ${_speedLabel(next)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.speed_rounded);
    }
  }

  void _openPanel([_Tab? tab]) {
    // On a TV, Settings is three screens side by side: asked for by itself, it opens on the first.
    if (tvMenus) tab ??= _Tab.quality;
    setState(() {
      if (_panel && (tab == null || tab == _tab)) {
        _panel = false;
      } else {
        _panel = true;
        if (tab != null) _tab = tab;
      }
    });
    // (the Audio menu lists what the other links found offer to hear: read when it opens)
    _poke();
  }

  Future<void> _toggleFullscreen() async {
    if (!isDesktopNative) return;
    _fullscreen = !_fullscreen;
    await windowManager.setFullScreen(_fullscreen);
    if (mounted) setState(() {});
    // refresh-rate matching only holds while full screen
    if (_fullscreen) {
      _engine.newVideo();
      unawaited(_maybeMatchDisplay());
    } else {
      unawaited(_engine.restoreDisplay());
    }
  }

  void _openSync() {
    setState(() {
      _panel = false;
      _episodes = false;
      _sync = true;
    });
  }

  void _toggleEpisodes() {
    if (_c.store == null) return;
    setState(() {
      _panel = false;
      _sync = false;
      _episodes = !_episodes;
    });
  }

  void _skipSegment() {
    final s = _c.segNow;
    if (s == null) return;
    setState(() {
      _c.segDismissed.add(s);
      _c.segNow = null;
    });
    final end = s.end;
    if (end == null || end >= _c.duration.value - const Duration(seconds: 2)) {
      if (s.kind == SegmentKind.credits && !widget.media.isTv) _leave();
      return;
    }
    _seek(end);
  }

  /// [next]: from Next or Up next, when "Autoplay the best source" chooses; an episode picked in the
  /// list stays with the source you have.
  void _goTo(PlayerEpisode e, {bool next = false}) {
    _c.moveTo(e, finished: next);
    _switch('Loading ${SeasonLayouts.label(widget.media, e.season, e.number)}', () => _episodes = false);
    _c.scheduleUpNext();
    _poke();
    _c.queue.pressNext(next);
    _loadAndPlay();
  }

  Future<void> _playNext() async {
    if (_c.store == null ? widget.anime == null : _c.ep == null) return;
    final next = await _c.episodeAfter();
    if (!mounted) return;
    if (next == null) {
      showToast(context, const Text("That's the latest episode", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_rounded);
    } else {
      _goTo(next, next: true);
    }
  }

  Future<void> _playPrevious() async {
    if (_c.store == null || _c.ep == null) return;
    final prev = await _c.episodeBefore();
    if (!mounted) return;
    if (prev == null) {
      showToast(context, const Text("That's the first episode", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.first_page_rounded);
    } else {
      _goTo(prev);
    }
  }

  void _back() {
    if (_sourcesOverlay) {
      setState(() => _sourcesOverlay = false);
      return;
    }
    if (_locked) {
      _setLocked(false);
    } else if (_episodes) {
      setState(() => _episodes = false);
    } else if (_sync) {
      setState(() => _sync = false);
    } else if (_panel) {
      setState(() => _panel = false);
    } else if (_fullscreen) {
      _toggleFullscreen();
    } else {
      _leave();
    }
  }

  void _leave() {
    if (widget.mini) return widget.onClose?.call();
    Navigator.of(context).maybePop();
  }

  void _minimize() {
    final go = widget.onMinimize;
    if (go == null || _locked || pz.Pip.active.value) return;
    if (_fullscreen) unawaited(_toggleFullscreen());
    setState(() => _panel = _sync = _episodes = _sourcesOverlay = false);
    _c.saveProgress();
    go();
  }

  Widget _miniView() {
    final next = _c.upNext;
    return Material(
      color: Colors.transparent,
      child: _MiniWindow(
        video: pz.VyseVideo(key: _videoKey, player: _c.player),
        cover: _c.recovery.veiled ? const ColoredBox(color: Colors.black) : (_c.started ? null : RepaintBoundary(child: _Backdrop(media: widget.media))),
        busy: _c.loadingSources || _c.buffering,
        error: _c.error,
        playing: _c.playing,
        position: _c.position,
        duration: _c.duration,
        onTogglePause: _togglePause,
        onRestore: () => widget.onRestore?.call(),
        onClose: () => widget.onClose?.call(),
        next: next == null
            ? null
            : _MiniNext(
                key: ValueKey('${next.season}/${next.number}'),
                label: SeasonLayouts.label(widget.media, next.season, next.number),
                auto: _c.upNextAtEnd,
                onPlay: () => _goTo(next.toPlayer(), next: true),
              ),
      ),
    );
  }

  void _setLocked(bool locked) {
    _lockTimer?.cancel();
    _hide?.cancel();
    setState(() {
      _locked = locked;
      _chrome = !locked;
      _panel = false;
    });
    if (locked) {
      _flashUnlock();
    } else {
      _lockHint = false;
      _poke();
    }
  }

  void _flashUnlock() {
    _lockTimer?.cancel();
    setState(() => _lockHint = true);
    _lockTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _lockHint = false);
    });
  }

  bool get _canSwipe => _touch && !_locked && !_panel && !_sync && !_episodes;

  void _swipeStart(DragStartDetails d, double width) {
    _dragBrightness = d.localPosition.dx < width / 2;
    _swipeLevel = _volume;
    _showHud();
  }

  /// A swipe across 70% of the screen's height covers the whole range.
  void _swipeUpdate(DragUpdateDetails d, double height) {
    final step = -d.delta.dy / (height * .7);
    if (_dragBrightness) {
      final b = ((_brightness ?? .5) + step).clamp(0.0, 1.0);
      _brightness = b;
      _brightnessChanged = true;
      ScreenBrightness.instance.setApplicationScreenBrightness(b).catchError((Object _) {});
    } else {
      final top = volumeTopOf(_c.player);
      _swipeLevel = (_swipeLevel + step * top).clamp(0.0, top);
      _volume = snapToFullVolume(_swipeLevel, top);
      _c.player.setVolume(_volume);
    }
    _showHud();
  }

  void _swipeEnd() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _hud = null);
    });
  }

  void _showHud() {
    _hudTimer?.cancel();
    setState(() {
      _hud = _dragBrightness ? 'brightness' : 'volume';
      _hudValue = _dragBrightness ? (_brightness ?? .5) : _volume;
    });
  }

  void _onFocusChange() {
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (typing != _typing && mounted) setState(() => _typing = typing);
  }

  void _togglePause() {
    if (!_c.playing) AudioFocus.claim(this, _c.player.pause);
    _c.player.playOrPause();
  }

  /// Double-click by hand: onDoubleTap holds every click on the screen (buttons included) for ~300ms.
  DateTime? _lastTap;
  bool _isDoubleTap() {
    final now = DateTime.now();
    final hit = _lastTap != null && now.difference(_lastTap!) < const Duration(milliseconds: 300);
    _lastTap = hit ? null : now;
    return hit;
  }

  int _tapSkip = 0; // the side being skipped by taps: -1 back, 1 forward; 0 none
  int _tapSkips = 0;
  Timer? _tapSkipTimer;
  int _touchSide = 0;
  DateTime? _touchAt;
  bool _chromeBeforeTaps = false;
  bool _held = false;

  void _pictureTap(double x, double width) {
    _keys.requestFocus();
    if (_locked) return _flashUnlock();
    if (_touch && _canSwipe) {
      final side = x < width / 2 ? -1 : 1;
      final now = DateTime.now();
      if (_tapSkip == side) return _skipByTap(side);
      final last = _touchAt;
      if (last != null && side == _touchSide && now.difference(last) < const Duration(milliseconds: 300)) {
        _touchAt = null;
        return _skipByTap(side);
      }
      _touchAt = now;
      _touchSide = side;
      _chromeBeforeTaps = _chrome;
    }
    if (_sync || _episodes) {
      setState(() => _sync = _episodes = false);
    } else if (!_touch && _isDoubleTap()) {
      _toggleFullscreen();
    } else if (_panel) {
      setState(() => _panel = false);
    } else if (_chrome) {
      setState(() => _chrome = false);
    } else {
      _poke();
    }
  }

  void _skipByTap(int side) {
    _seek(_c.position.value + Duration(seconds: AppSettings.seekSeconds.value * side));
    // (the controls stay as they were before the taps)
    if (!_chromeBeforeTaps) _hide?.cancel();
    setState(() {
      _chrome = _chromeBeforeTaps;
      if (_tapSkip != side) _tapSkips = 0;
      _tapSkip = side;
      _tapSkips++;
    });
    if (_chromeBeforeTaps) _poke();
    _tapSkipTimer?.cancel();
    _tapSkipTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _tapSkip = _tapSkips = 0);
    });
  }

  void _holdStart() {
    if (!_canSwipe || _locked || !_c.playing) return;
    HapticFeedback.lightImpact();
    _c.player.setRate(2);
    setState(() => _held = true);
  }

  void _holdEnd() {
    if (!_held) return;
    _c.player.setRate(_speed);
    if (mounted) setState(() => _held = false);
  }

  void _poke() {
    if (_locked) return;
    _hide?.cancel();
    if (!_chrome) setState(() => _chrome = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !_panel && !_sync && !_episodes) {
        setState(() => _chrome = false);
        _focusPicture(); // a control that is no longer shown must not keep focus
      }
    });
  }

  String _value(_Tab t) => switch (t) {
    _Tab.sources => _c.sources.isEmpty ? 'Loading…' : [_c.nowQuality, _c.sources[_c.source].server].where((x) => x.isNotEmpty).join(' · '),
    _Tab.quality => _c.variant != null ? _c.variants[_c.variant!].label : (_c.variants.length > 1 ? 'Auto' : _c.nowQuality),
    _Tab.audio => _c.audioNow == null ? '' : _c.audioName(_c.audioNow!),
    _Tab.subtitles => _c.subOffset == 0 ? _c.subtitle : '${_c.subtitle} · ${_c.subOffset > 0 ? '+' : ''}${_c.subOffset}s',
    _Tab.speed => _speedLabel(_speed),
    _Tab.more => [
        if (_engine.shadersOffered && !pz.Upscaler.chosen(AppSettings.upscaler.value).isOff) pz.Upscaler.chosen(AppSettings.upscaler.value).label,
        if (_shape != PictureShape.fit) _shape.label,
        if (_zoom != 100) '$_zoom%',
        if (_c.sleepMinutes != null) 'Sleep',
      ].join(' · '),
    _Tab.info => _report.value?.title ?? '',
  };

  @override
  Widget build(BuildContext context) {
    if (widget.mini) return _miniView();
    final size = MediaQuery.sizeOf(context);
    // Phone controls apply only to mobile/touch viewports, never narrow desktop windows.
    final phone = PlatformDetector.isMobile(context) && (Layout.isPhone(context) || (_touch && size.shortestSide < 600));
    final top = _fullscreen ? 0.0 : Layout.windowChrome(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final side = phone ? 16.0 : 32.0;
    final dockH = (phone ? 112.0 : 118.0) + bottomInset;
    final barH = dockH + (phone ? 96.0 : 124.0);
    _panelOverDock = _panel && (size.height < 520 || tvMenus);
    if (size.height > 0) _engine.placeSubtitles(SubtitleStyle.basePosition);
    final syncW = tvMenus || size.width < 640 ? size.width : (phone ? math.min(500.0, size.width * .62) : math.min(540.0, size.width * .5));
    final episodesW = tvMenus || size.width < 640 ? size.width : (phone ? math.min(460.0, size.width * .6) : math.min(560.0, math.max(400.0, size.width * .5)));

    // Stretch follows the picture's box (a phone turned, a window resized)
    if (_shape == PictureShape.stretch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = (_videoKey.currentContext?.findRenderObject() as RenderBox?)?.size;
        if (box != null && box != _shapeBox) unawaited(_applyShape());
      });
    }
    // focus follows a menu opened or closed since the last build (after this frame)
    _picture.menuIs(_openMenu, returned: _poke);

    if (pz.Pip.active.value) return _pipView();
    return CallbackShortcuts(
      bindings: _typing
          ? {const SingleActivator(LogicalKeyboardKey.escape): _keys.requestFocus}
          : {
        // Held, it is still one Back.
        const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): _backKey,
        const SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false): _backKey,
        const SingleActivator(LogicalKeyboardKey.browserBack, includeRepeats: false): _backKey,
        const SingleActivator(LogicalKeyboardKey.gameButtonB, includeRepeats: false): _backKey,
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause, includeRepeats: false): _togglePause,
        const SingleActivator(LogicalKeyboardKey.mediaPlay, includeRepeats: false): () {
          if (!_c.playing) _togglePause();
        },
        const SingleActivator(LogicalKeyboardKey.mediaPause, includeRepeats: false): () {
          if (_c.playing) _togglePause();
        },
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () => _seek(_c.position.value + Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaSkipForward): () => _seek(_c.position.value + Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () => _seek(_c.position.value - Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaSkipBackward): () => _seek(_c.position.value - Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext, includeRepeats: false): _playNext,
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious, includeRepeats: false): _playPrevious,
        const SingleActivator(LogicalKeyboardKey.space): _togglePause,
        const SingleActivator(LogicalKeyboardKey.keyS): () => _openPanel(),
        const SingleActivator(LogicalKeyboardKey.keyC): () => _openPanel(_Tab.subtitles),
        const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.keyE): _toggleEpisodes,
        const SingleActivator(LogicalKeyboardKey.keyN): _playNext,
        const SingleActivator(LogicalKeyboardKey.keyP): _playPrevious,
        const SingleActivator(LogicalKeyboardKey.keyA): () {
          _setShape(_shape.next, note: true);
          _poke();
        },
        const SingleActivator(LogicalKeyboardKey.keyL): () => _setLocked(!_locked),
        if (_pipOk) const SingleActivator(LogicalKeyboardKey.keyI, includeRepeats: false): _enterPip,
        const SingleActivator(LogicalKeyboardKey.keyM): _minimize,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => _stepBrightness(-10),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => _stepBrightness(10),
        const SingleActivator(LogicalKeyboardKey.backslash): () => _stepBrightness(0),
        const SingleActivator(LogicalKeyboardKey.comma): () => _setSpeed(_speed - 0.05, announce: true),
        const SingleActivator(LogicalKeyboardKey.period): () => _setSpeed(_speed + 0.05, announce: true),
        // With focus on the picture the arrows are the player's; on a control they move between controls.
        if (_keys.hasPrimaryFocus) ...{
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seek(_c.position.value - Duration(seconds: AppSettings.seekSeconds.value)),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seek(_c.position.value + Duration(seconds: AppSettings.seekSeconds.value)),
          const SingleActivator(LogicalKeyboardKey.arrowUp, includeRepeats: false): _enterControls,
          const SingleActivator(LogicalKeyboardKey.arrowDown, includeRepeats: false): _enterControls,
          const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.numpadEnter, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.select, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.gameButtonA, includeRepeats: false): _okOnPicture,
        },
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        child: Material(
          // Transparent: the video is a native surface behind Flutter (see VyseVideo).
          color: Colors.transparent,
          child: MouseRegion(
            cursor: _chrome || _sync || _episodes ? MouseCursor.defer : SystemMouseCursors.none,
            onHover: (_) => _poke(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: _canSwipe ? (d) => _swipeStart(d, size.width) : null,
              onVerticalDragUpdate: _canSwipe ? (d) => _swipeUpdate(d, size.height) : null,
              onVerticalDragEnd: _canSwipe ? (_) => _swipeEnd() : null,
              onTapUp: (d) => _pictureTap(d.localPosition.dx, size.width),
              onLongPressStart: _touch && _canSwipe ? (_) => _holdStart() : null,
              onLongPressEnd: _touch ? (_) => _holdEnd() : null,
              onLongPressCancel: _touch ? _holdEnd : null,
              child: Stack(children: [
                Positioned.fill(child: pz.VyseVideo(key: _videoKey, player: _c.player)),
                // (Media3 and a TV's player can't change the picture: dimmer is a shade over it)
                if (!_engine.adjustsBrightness && _pictureBrightness < 100)
                  Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: (100 - _pictureBrightness) / 100)))),
                if (_c.recovery.veiled) const Positioned.fill(child: ColoredBox(color: Colors.black)),
                if (!_c.started)
                  Positioned.fill(child: RepaintBoundary(child: _Backdrop(media: widget.media))),
                if (_c.loadingSources || (_c.buffering && (!phone || !_chromeUp)))
                  Center(child: RepaintBoundary(child: _Spinner(note: _c.error ?? _note ?? _c.loadNote ?? (_c.torrent != null ? _c.torrentNote : null))))
                else if (_c.failureNow case final f? when !(phone && _chromeUp))
                  Center(child: RepaintBoundary(child: PlaybackProblem(title: f.title, why: f.why, hint: f.hint))),
                if (_tapSkip != 0)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: _tapSkip < 0 ? side + 24 : null,
                    right: _tapSkip > 0 ? side + 24 : null,
                    child: Center(child: _SkipBadge(forward: _tapSkip > 0, seconds: _tapSkips * AppSettings.seekSeconds.value)),
                  ),
                if (_held) Positioned(top: top + 18, left: 0, right: 0, child: const Center(child: _FastBadge())),
                if (_warning case final w?)
                  Positioned(
                    left: side + 12 + MediaQuery.paddingOf(context).left,
                    top: top + (phone ? 70 : 104),
                    child: AnimatedOpacity(
                      opacity: _warningUp && !_panel && !_episodes && !_sync ? 1 : 0,
                      duration: const Duration(milliseconds: 450),
                      child: ContentWarningOverlay(warning: w, scale: tvMenus ? 1.3 : (phone ? .9 : 1)),
                    ),
                  ),
                _fade(
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: barH + 120,
                      width: double.infinity,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Color(0xE6000000), Color(0xA6000000), Color(0x00000000)],
                            stops: [0, .5, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _fade(
                  const Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: 130,
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x8C000000), Color(0x00000000)]),
                        ),
                      ),
                    ),
                  ),
                ),
                // mpv and Media3 draw their own subtitles; an LG TV's player hands the lines over as text.
                if (!_engine.engineDrawsSubtitles)
                  Positioned.fill(
                    child: CaptionOverlay(
                      lines: _c.player.subText,
                      initial: _c.player.currentSubText,
                      pictureAspect: _shapeNow == PictureShape.fit && _zoom <= 100 && _c.videoW > 0 && _c.videoH > 0 ? _c.videoW / _c.videoH : null,
                      // (a Samsung TV's player hands a Blu-ray's picture subtitles over too)
                      pictures: _c.tvPlayer ? _c.player.subPicture : null,
                      initialPicture: _c.player.currentSubPicture,
                      videoHeight: _c.videoH,
                    ),
                  ),
                _fade(
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side - 10, top + (phone ? 10 : 18), side - 10, 0),
                      child: DpadRail(onEdge: _picture.toWindowBar, child: Row(children: [
                        _IconBtn(icon: Icons.arrow_back_rounded, tooltip: 'Back (Esc)', onTap: _back),
                        const SizedBox(width: 8),
                        if (widget.onMinimize != null)
                          _IconBtn(icon: Icons.keyboard_arrow_down_rounded, tooltip: 'Minimize: keep watching in a small window (M)', size: 28, onTap: _minimize),
                        const Spacer(),
                        if (_touch) _IconBtn(icon: Icons.lock_open_rounded, tooltip: 'Lock', onTap: () => _setLocked(true)),
                      ])),
                    ),
                  ),
                ),
                if (phone && !_c.loadingSources)
                  _fade(
                    Center(
                      child: _PhoneTransport(
                        paused: !_c.playing,
                        buffering: _c.buffering,
                        note: _c.error ?? _note,
                        onPause: _togglePause,
                        onSeek: _seek,
                        position: _c.position,
                      ),
                    ),
                  ),
                _fade(
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 0, side, (phone ? 8 : 12) + bottomInset),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: phone ? double.infinity : size.width * .55),
                            child: NowPlaying(
                              title: widget.media.title,
                              logo: _logo,
                              episode: _c.ep == null ? null : '${SeasonLayouts.label(widget.media, _c.ep!.season, _c.ep!.number)}${_c.ep!.name == null ? '' : '  ·  ${_c.ep!.name}'}',
                              source: _value(_Tab.sources),
                              addon: _c.pick?.stream.addon,
                              badges: _c.nowBadges,
                              phone: phone,
                              onSource: () => _openPanel(_Tab.sources),
                            ),
                          ),
                          SizedBox(height: phone ? 10 : 16),
                          RailCaption(position: _c.position, duration: _c.duration, chapters: _chapters, rate: _speed),
                          PlayerRail(
                            position: _c.position,
                            duration: _c.duration,
                            buffered: _c.buffered,
                            chapters: _chapters,
                            marks: _c.segments,
                            thumbs: _thumbs,
                            onSeek: _seek,
                            seekSeconds: AppSettings.seekSeconds.value,
                          ),
                          if (phone)
                            PhoneTools(
                                subtitlesOn: _c.subtitle != 'Off',
                                onSubtitles: () => _openPanel(_Tab.subtitles),
                                onAudio: () => _openPanel(_Tab.audio),
                                onSpeed: () => _openPanel(_Tab.speed),
                                speedActive: _speed != 1.0,
                                onSettings: _openPanel,
                                onEpisodes: _c.store == null ? null : _toggleEpisodes,
                                onNext: _c.store == null && widget.anime == null ? null : _playNext,
                                onPrevious: _c.store == null ? null : _playPrevious,
                                shapeLabel: _shape == PictureShape.fit ? null : _shape.label,
                                onShape: () {
                                  _setShape(_shape.next, note: true);
                                  _poke();
                                },
                                landscape: size.width > size.height,
                                onRotate: _turnable ? _turn : null,
                              )
                          else if (tvMenus)
                            TvDock(
                              paused: !_c.playing,
                              subtitlesOn: _c.subtitle != 'Off',
                              onPause: _togglePause,
                              onSubtitles: () => _openPanel(_Tab.subtitles),
                              onAudio: () => _openPanel(_Tab.audio),
                              onSources: () => _openPanel(_Tab.sources),
                              onSettings: _openPanel,
                              onInfo: () => _openPanel(_Tab.info),
                              onEpisodes: _c.store == null ? null : _toggleEpisodes,
                              onNext: _c.store == null && widget.anime == null ? null : _playNext,
                              onPrevious: _c.store == null ? null : _playPrevious,
                            )
                          else
                            PlayerDock(
                                paused: !_c.playing,
                                seekSeconds: AppSettings.seekSeconds.value,
                                volume: _volume,
                                maxVolume: volumeTopOf(_c.player),
                                showVolume: playersHaveVolume,
                                subtitlesOn: _c.subtitle != 'Off',
                                fullscreen: _fullscreen,
                                onPause: _togglePause,
                                onBack: () => _seek(_c.position.value - Duration(seconds: AppSettings.seekSeconds.value)),
                                onForward: () => _seek(_c.position.value + Duration(seconds: AppSettings.seekSeconds.value)),
                                onVolume: (v) {
                                  setState(() => _volume = v);
                                  _c.player.setVolume(v);
                                },
                                onSubtitles: () => _openPanel(_Tab.subtitles),
                                onAudio: () => _openPanel(_Tab.audio),
                                onSpeed: () => _openPanel(_Tab.speed),
                                onSources: () => _openPanel(_Tab.sources),
                                onSettings: _openPanel,
                                onEpisodes: _c.store == null ? null : _toggleEpisodes,
                                onNext: _c.store == null && widget.anime == null ? null : _playNext,
                                onPrevious: _c.store == null ? null : _playPrevious,
                                onAspectRatio: () {
                                  _setShape(_shape.next, note: true);
                                  _poke();
                                },
                                shapeActive: _shape != PictureShape.fit,
                                landscape: size.width > size.height,
                                onRotate: _turnable && !widget.mini ? _turn : null,
                                onPip: _pipOk ? _enterPip : null,
                                onFullscreen: isDesktopNative ? _toggleFullscreen : null,
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: ExcludeFocus(
                    excluding: !_panel,
                    child: DpadRegion(
                      node: _panelRegion,
                      child: PlayerPanel(
                        open: _panel,
                        tab: _tab,
                        side: side,
                        top: top,
                        dockH: dockH,
                        onTab: (t) => setState(() => _tab = t),
                        body: _body,
                        bodyOf: _pane,
                        value: _value,
                      ),
                    ),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  top: 0,
                  bottom: 0,
                  width: syncW,
                  right: _sync || tvMenus ? 0 : -syncW,
                  child: IgnorePointer(
                    ignoring: !_sync,
                    child: AnimatedOpacity(
                      opacity: _sync ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: ExcludeFocus(
                        excluding: !_sync,
                        child: DpadRegion(
                        node: _syncRegion,
                        child: SubtitleSyncPanel(
                        cues: _c.cues,
                        position: _c.position,
                        duration: _c.duration,
                        playing: _c.playing,
                        onPlayPause: _togglePause,
                        onSeekBy: (s) => _seek(_c.position.value + Duration(milliseconds: (s * 1000).round())),
                        offset: _c.subOffset,
                        onOffset: _c.sync.byHand,
                        onClose: () => setState(() => _sync = false),
                      ),
                      ),
                      ),
                    ),
                  ),
                ),
                if (_c.store != null && _c.ep != null)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    top: 0,
                    bottom: 0,
                    width: episodesW,
                    right: _episodes || tvMenus ? 0 : -episodesW,
                    child: IgnorePointer(
                      ignoring: !_episodes,
                      child: AnimatedOpacity(
                        opacity: _episodes ? 1 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: TickerMode(
                          enabled: _episodes,
                          child: ExcludeFocus(
                            excluding: !_episodes,
                            child: DpadRegion(
                              node: _episodesRegion,
                              child: EpisodesPanel(
                                store: _c.store!,
                                current: _c.ep!,
                                onPick: (e) => _goTo(e.toPlayer()),
                                onPrevious: _playPrevious,
                                onClose: () => setState(() => _episodes = false),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  right: side,
                  bottom: _chrome && !_locked ? dockH + 10 : 24 + bottomInset,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(.15, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    child: _c.segNow == null || _c.upNext != null || _sync || _episodes || _locked || _panel
                        ? const SizedBox.shrink()
                        : _SkipButton(
                            key: ValueKey(_c.segNow),
                            segment: _c.segNow!,
                            position: _c.position,
                            duration: _c.duration,
                            compact: phone,
                            onTap: _skipSegment,
                          ),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  right: side,
                  left: phone ? side : null,
                  width: phone ? null : 440,
                  bottom: _chrome ? dockH + 10 : 24 + bottomInset,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(.12, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    child: _c.upNext == null || _sync || _episodes || _locked
                        ? const SizedBox.shrink()
                        : UpNextCard(
                            key: ValueKey('${_c.upNext!.season}/${_c.upNext!.number}'),
                            episode: _c.upNext!,
                            auto: _c.upNextAtEnd,
                            compact: phone,
                            countdown: upNextWait,
                            onPlay: () {
                              final next = _c.upNext;
                              if (next != null) _goTo(next.toPlayer(), next: true);
                            },
                            onDismiss: () => setState(() {
                              if (_c.upNextAtEnd) {
                                _c.endDismissed = true;
                              } else {
                                _c.upNextDismissed = true;
                              }
                              _c.upNext = null;
                              _c.upNextAtEnd = false;
                            }),
                          ),
                  ),
                ),
                if (_locked)
                  Positioned(
                    left: side,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IgnorePointer(
                        ignoring: !_lockHint,
                        child: AnimatedOpacity(
                          opacity: _lockHint ? 1 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: _UnlockButton(onTap: () => _setLocked(false)),
                        ),
                      ),
                    ),
                  ),
                if (_hud != null)
                  Align(
                    alignment: const Alignment(0, -.55),
                    child: IgnorePointer(child: _SwipeHud(brightness: _hud == 'brightness', value: _hudValue, maxVolume: volumeTopOf(_c.player))),
                  ),
                if (_sourcesOverlay)
                  Positioned.fill(
                    child: DpadRegion(
                      node: _sourcesRegion,
                      child: SourcesPage(
                        media: widget.media,
                        episode: _c.ep,
                        runtime: widget.runtime,
                        anime: widget.anime,
                        overlay: true,
                        playing: _c.pick?.stream,
                        onClose: () => setState(() => _sourcesOverlay = false),
                        onPick: _usePick,
                      ),
                    ),
                  ),
                if (isDesktopNative && !_fullscreen)
                  Positioned(top: 0, left: 0, right: 0, child: DpadRegion(node: _picture.windowBar, child: const WindowBar())),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  bool get _chromeUp => _chrome && !_sync && !_episodes && !_panelOverDock;

  Widget _fade(Widget child) => IgnorePointer(
    ignoring: !_chromeUp,
    child: ExcludeFocus(
      excluding: !_chromeUp,
      child: AnimatedOpacity(
        opacity: _chromeUp ? 1 : 0,
        duration: Duration(milliseconds: _chromeUp ? 110 : 280),
        child: RepaintBoundary(child: child),
      ),
    ),
  );

  Widget _body(PanelFit fit) => _pane(_tab, fit);

  Widget _pane(_Tab tab, PanelFit fit) => switch (tab) {
    _Tab.sources => SourcesPane(
      now: _c.pick == null
          ? null
          : MenuNow(
              title: _value(_Tab.sources),
              leading: AddonLogo(addon: _c.pick!.stream.addon, size: 30),
              badges: _c.nowBadges.isEmpty ? null : BadgeRow(badges: _c.nowBadges, height: 14),
            ),
      onReportBad: _c.pick != null ? _reportBadCurrentSource : null,
      onMore: _c.pick == null
          ? null
          : () => setState(() {
              _panel = false;
              _sourcesOverlay = true;
            }),
      sources: [
        if (_c.playingFrom case final s?)
          () {
            final i = _c.sources.indexWhere((x) => x.server == s.name);
            return MenuSource(
              name: s.name,
              note: s.note,
              quality: i < 0 ? null : switch (_c.nowQuality) { '' => null, final q => q },
              current: i >= 0 && !_c.loadingSources,
              onTap: () {},
            );
          }(),
      ],
    ),
    _Tab.quality => QualityPane(
      auto: _c.variants.length > 1 && _c.hasAuto
          ? MenuQuality(
              label: 'Auto',
              detail: 'Highest this server has (${_c.variants.first.label})',
              selected: _c.variant == null,
              onTap: () => _pickQuality(null),
            )
          : null,
      only: _c.variants.length > 1
          ? null
          : MenuQuality(
              label: _c.nowQuality.isEmpty ? 'Loading…' : _c.nowQuality,
              detail: [
                if (_c.videoW > 0) '${_c.videoW}×${_c.videoH}',
                if (_c.sources.isNotEmpty) 'the only quality on ${_c.sources[_c.source].server}',
              ].join(' · '),
            ),
      items: [
        if (_c.variants.length > 1)
          for (var i = 0; i < _c.variants.length; i++)
            MenuQuality(
              label: _c.variants[i].label,
              detail: [
                if (_c.variants[i].width > 0) '${_c.variants[i].width}×${_c.variants[i].height}',
                if (_c.variants[i].bandwidth > 0 && _c.variants[i].width > 0) '${(_c.variants[i].bandwidth / 1e6).toStringAsFixed(1)} Mbps',
                if (_c.variants[i].decoderDoubt) "this TV's decoder may not play it",
              ].join(' · '),
              selected: _c.variant == i,
              onTap: () => _pickQuality(i),
            ),
      ],
    ),
    _Tab.audio => AudioPane(
      tracks: [
        for (final t in _c.audioTracks)
          MenuAudio(
            title: _c.audioName(t),
            detail: _c.audioInfo(t, single: _c.audioTracks.length == 1),
            current: t.id == _c.audioNow?.id,
            onTap: () {
              if (t.id == _c.audioNow?.id) return;
              _switch('Switching to ${_c.audioName(t)}', () {});
              _c.audioWanted = _c.audioName(t);
              _c.audioSetFor = _c.openSeq;
              _c.player.selectAudioTrack(t);
            },
          ),
      ],
      // (none of it on an LG TV: the sound is the TV's own to decode or pass on)
      sound: !_engine.soundOffered ? const [] : [
        MenuStepper(
          title: 'Audio sync',
          detail: 'Fixes lip-sync · + plays the sound later',
          label: _delayLabel,
          changed: AppSettings.audioDelayMs.value != 0,
          onMinus: () => _nudgeDelay(-50),
          onPlus: () => _nudgeDelay(50),
          onReset: () => AppSettings.audioDelayMs.set(0),
        ),
        MenuChoice<String>(
          title: 'Channels',
          detail: 'Stereo folds surround down for headphones and TV speakers',
          // (Media3 has no 5.1 limit: it plays that choice as Original)
          value: _engine.channelShown(AppSettings.audioChannels.value),
          options: _engine.channelOptions,
          onChanged: AppSettings.audioChannels.set,
        ),
        MenuToggle(
          title: 'Volume levelling',
          detail: 'Evens out quiet talk and loud action',
          value: AppSettings.volumeLevelling.value,
          onChanged: AppSettings.volumeLevelling.set,
        ),
        if (_engine.passthroughOffered)
          MenuToggle(
            title: 'Passthrough',
            detail: 'Sends Dolby and DTS, Atmos too, untouched to a TV or receiver that takes them · not with levelling, stereo or other speeds',
            value: AppSettings.audioPassthrough.value,
            onChanged: AppSettings.audioPassthrough.set,
          ),
      ],
    ),
    _Tab.subtitles => SubtitlesPane(
      fit: fit,
      offset: _c.subOffset,
      tracks: [..._c.builtIn, ..._c.subtitleTracks],
      loading: _c.subsLoading,
      active: _c.activeSubTrack,
      art: widget.media.backdrop('w780'),
      onTrack: (t) {
        _c.subsChosen = true;
        _setSubtitleTrack(t);
      },
      onSync: _openSync,
      autoSync: AppSettings.autoSyncSubtitles.value,
      autoSyncNote: _c.sync.note,
      onAutoSync: AppSettings.autoSyncSubtitles.set,
      onSyncNow: _c.sync.canSyncNow ? _c.sync.syncNow : null,
      onUndoSync: _c.sync.canUndo ? _c.sync.undo : null,
      onLoadLocal: _loadLocalSubtitle,
      secondaryActive: _c.secondarySubTrack,
      onSecondaryTrack: _c.notMpv ? _setSecondarySubtitleTrack : null,
    ),
    _Tab.speed => SpeedPane(
      speeds: [for (final s in _speeds) (s, _speedLabel(s))],
      more: [for (final s in _moreSpeeds) (s, _speedLabel(s))],
      value: _speed,
      position: _c.position,
      duration: _c.duration,
      onChanged: _setSpeed,
    ),
    _Tab.more => MorePane(
      sections: [
        ('PICTURE', [
          MenuChoice<PictureShape>(
            title: 'Aspect ratio',
            detail: 'Fill crops it to the screen, Stretch pulls it to it. 16:9, 4:3 and 21:9 last until the player closes',
            value: _shape,
            options: [for (final s in PictureShape.values) (s, s.label)],
            onChanged: _setShape,
          ),
          MenuStepper(
            title: 'Zoom',
            detail: 'Crop the black bars, or shrink the picture',
            label: '$_zoom%',
            changed: _zoom != 100,
            onMinus: () => _setZoom(_zoom - 5),
            onPlus: () => _setZoom(_zoom + 5),
            onReset: () => _setZoom(100),
          ),
          MenuStepper(
            title: 'Brightness',
            detail: 'Adjust picture luminance (50%–200%)',
            label: '$_pictureBrightness%',
            changed: _pictureBrightness != 100,
            onMinus: () => _stepBrightness(-10),
            onPlus: () => _stepBrightness(10),
            onReset: () => _stepBrightness(0),
          ),
          if (_engine.shadersOffered)
            MenuToggle(
              title: 'Ambient lighting',
              detail: 'Fills the black bars with a soft glow of the picture',
              value: AppSettings.ambientLight.value,
              onChanged: (on) {
                AppSettings.ambientLight.set(on);
                if (on && _shape != PictureShape.fit) _setShape(PictureShape.fit);
              },
            ),
        ]),
        ('CONTROLS', [
          MenuStepper(
            title: 'Audio sync',
            detail: 'Shift audio forward/back for Bluetooth speakers or headphones',
            label: _audioDelayMs == 0 ? '0 ms' : '${_audioDelayMs > 0 ? '+' : ''}$_audioDelayMs ms',
            changed: _audioDelayMs != 0,
            onMinus: () => _setAudioDelay(_audioDelayMs - 50),
            onPlus: () => _setAudioDelay(_audioDelayMs + 50),
            onReset: () => _setAudioDelay(0),
          ),
          if (_engine.snapshotOffered)
            MenuRow(
              title: 'Take snapshot',
              detail: 'Save the current video frame as a PNG image',
              onTap: _takeSnapshot,
            ),
          MenuRow(
            title: _locked ? 'Unlock controls' : 'Lock screen controls',
            detail: 'Prevent accidental taps or key presses (L)',
            onTap: () {
              setState(() => _panel = false);
              _setLocked(!_locked);
            },
          ),
        ]),
        if (_engine.shadersOffered)
          ('UPSCALING', [
            // (on a TV only the ones its graphics chip runs smoothly: see Upscaler.offered)
            for (final u in pz.Upscaler.offered)
              MenuRow(title: u.label, detail: u.detail, selected: pz.Upscaler.chosen(AppSettings.upscaler.value).id == u.id, start: false, onTap: () => AppSettings.upscaler.set(u.id)),
          ]),
        ('SLEEP TIMER', [
          MenuChoice<int>(
            title: _sleepTitle,
            value: _c.sleepMinutes ?? 0,
            options: const [(0, 'Off'), (15, '15m'), (30, '30m'), (60, '1h'), (90, '1½h'), (-1, 'Episode')],
            onChanged: _setSleep,
          ),
        ]),
        ('DISPLAY', [
          // (an LG TV says it is Linux; its player and panel do HDR by themselves)
          if (_engine.hdrOffered)
            MenuToggle(
              title: 'HDR',
              detail: 'Real HDR on an HDR screen · off maps it to SDR',
              value: AppSettings.hdrOutput.value,
              onChanged: AppSettings.hdrOutput.set,
            ),
          if (_engine.refreshMatchOffered)
            MenuToggle(
              title: 'Match refresh rate',
              detail: Platform.isWindows ? "Switches the screen to the video's frame rate in full screen" : "Switches the screen to the video's frame rate",
              value: AppSettings.matchRefreshRate.value,
              onChanged: (on) {
                AppSettings.matchRefreshRate.set(on);
                setState(() {});
                if (on) {
                  _engine.newVideo();
                  unawaited(_maybeMatchDisplay());
                } else {
                  unawaited(_engine.restoreDisplay());
                }
              },
            ),
        ]),
        ('OPEN', [
          if (_pipOk) MenuRow(title: 'Picture-in-picture', detail: 'Keep watching in a small window', chevron: true, onTap: _enterPip),
          if (_canDownload)
            MenuRow(
              title: 'Download',
              detail: 'Saves it to this device · see Downloads',
              onTap: _download,
            ),
          if (_canCopyLink)
            MenuRow(
              title: 'Copy link',
              detail: _linkIsLocal ? 'Plays on this device only, while Bijou stays open' : 'The stream address, to paste into another app',
              onTap: _copyLink,
            ),
          for (final p in _externals)
            MenuRow(title: 'Open in ${p.name}', detail: 'From where you are · Bijou pauses', chevron: true, onTap: () => _openExternal(p)),
        ]),
        ('THIS VIDEO', [
          MenuRow(
            title: 'Stream info',
            detail: 'What is playing, and a card for reporting a problem',
            chevron: true,
            start: false,
            onTap: () => setState(() => _tab = _Tab.info),
          ),
        ]),
      ],
    ),
    _Tab.info => InfoPane(report: _report, onRefresh: () => unawaited(_refreshReport()), onBack: tvMenus ? null : () => setState(() => _tab = _Tab.more)),
  };
}

class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final url = media.backdrop(Layout.isPhone(context) ? 'w1280' : 'original');
    return Stack(fit: StackFit.expand, children: [
      if (url != null)
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          memCacheWidth: screenDecodeWidth(context),
          fadeInDuration: const Duration(milliseconds: 500),
          placeholder: (_, _) => media.backdrop() == null
              ? const ColoredBox(color: Colors.black)
              : Image(image: ResizeImage(CachedNetworkImageProvider(media.backdrop()!), width: screenDecodeWidth(context)), fit: BoxFit.cover),
          errorWidget: (_, _, _) => const ColoredBox(color: Colors.black),
        ),
      ColoredBox(color: Colors.black.withValues(alpha: .55)),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
            stops: [0, .2, .65, 1],
          ),
        ),
      ),
    ]);
  }
}

class _SkipBadge extends StatelessWidget {
  const _SkipBadge({required this.forward, required this.seconds});
  final bool forward;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, size: 22, color: Colors.white);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(28)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!forward) ...[icon, const SizedBox(width: 6)],
          Text(
            '${forward ? '+' : '−'}${seconds}s',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (forward) ...[const SizedBox(width: 6), icon],
        ]),
      ),
    );
  }
}

class _FastBadge extends StatelessWidget {
  const _FastBadge();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(18)),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Text('2x', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
        SizedBox(width: 4),
        Icon(Icons.fast_forward_rounded, size: 18, color: Colors.white),
      ]),
    ),
  );
}

class _Spinner extends StatelessWidget {
  const _Spinner({this.note});
  final String? note;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(
        dimension: 46,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: note == null
            ? const SizedBox(width: 0)
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(note!, style: const TextStyle(fontSize: 13, color: VyseDark.textDim)),
              ),
      ),
    ]),
  );
}

class PlaybackProblem extends StatelessWidget {
  const PlaybackProblem({super.key, required this.title, required this.why, required this.hint});
  final String title;
  final String why;
  final String hint;

  static String _sentence(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        if (box.maxHeight < 260 || box.maxWidth < 300) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              why.isEmpty ? title : '$title: $why',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline_rounded, size: 34, color: Colors.white),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
              for (final line in [why, hint])
                if (line.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_sentence(line), textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: VyseDark.textDim)),
                  ),
            ]),
          ),
        );
      },
    ),
  );
}

class _PhoneTransport extends StatelessWidget {
  const _PhoneTransport({required this.paused, required this.buffering, required this.note, required this.onPause, required this.onSeek, required this.position});
  final bool paused;
  final bool buffering;
  final String? note;
  final VoidCallback onPause;
  final ValueChanged<Duration> onSeek;
  final ValueListenable<Duration> position;

  @override
  Widget build(BuildContext context) {
    final seek = AppSettings.seekSeconds.value;
    final (back, fwd) = switch (seek) {
      5 => (Icons.replay_5_rounded, Icons.forward_5_rounded),
      10 => (Icons.replay_10_rounded, Icons.forward_10_rounded),
      30 => (Icons.replay_30_rounded, Icons.forward_30_rounded),
      _ => (Icons.fast_rewind_rounded, Icons.fast_forward_rounded),
    };
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        _IconBtn(icon: back, tooltip: 'Back ${seek}s', size: 30, onTap: () => onSeek(position.value - Duration(seconds: seek))),
        const SizedBox(width: 36),
        Pressable(
          onTap: onPause,
          autofocus: true,
          builder: (context, _, pressed) => AnimatedScale(
            scale: pressed ? .92 : 1,
            duration: const Duration(milliseconds: 120),
            child: SizedBox.square(
              dimension: 72,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: buffering && !paused
                      ? const SizedBox.square(
                          key: ValueKey('wait'),
                          dimension: 46,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
                        )
                      : Container(
                          key: const ValueKey('button'),
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                          child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 36, color: Colors.black),
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 36),
        _IconBtn(icon: fwd, tooltip: 'Forward ${seek}s', size: 30, onTap: () => onSeek(position.value + Duration(seconds: seek))),
      ]),
      if (note != null) ...[
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Text(note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: VyseDark.textDim)),
        ),
      ],
    ]);
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({required this.icon, required this.tooltip, required this.onTap, this.size = 24});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .88 : (hovered ? 1.12 : 1),
      duration: const Duration(milliseconds: 130),
      child: SizedBox.square(
        dimension: size + 20,
        child: Icon(icon, size: size, color: hovered ? Colors.white : const Color(0xFFE8E9F0)),
      ),
    ),
  );
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({super.key, required this.segment, required this.position, required this.duration, required this.compact, required this.onTap});
  final Segment segment;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : (hovered ? 1.03 : 1),
      duration: const Duration(milliseconds: 140),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 22 : 26),
        child: Container(
          decoration: BoxDecoration(
            color: hovered ? const Color(0xF51A1C26) : const Color(0xE6101118),
            border: Border.all(color: Colors.white.withValues(alpha: hovered ? .28 : .14)),
            borderRadius: BorderRadius.circular(compact ? 22 : 26),
          ),
          child: Stack(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 16 : 20, compact ? 10 : 13, compact ? 14 : 18, compact ? 10 : 13),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  segment.kind.action,
                  style: TextStyle(fontSize: compact ? 13.5 : 15, fontWeight: FontWeight.w800, letterSpacing: -.1),
                ),
                const SizedBox(width: 8),
                Icon(Icons.fast_forward_rounded, size: compact ? 18 : 20, color: VyseColors.accent),
              ]),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<Duration>(
                valueListenable: position,
                builder: (context, p, _) {
                  final end = segment.end ?? duration.value;
                  final span = (end - segment.start).inMilliseconds;
                  final f = span <= 0 ? 0.0 : ((p - segment.start).inMilliseconds / span).clamp(0.0, 1.0);
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: f,
                      child: Container(height: 2.5, color: VyseColors.accent.withValues(alpha: .85)),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

class _UnlockButton extends StatelessWidget {
  const _UnlockButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Unlock',
    onTap: onTap,
    builder: (context, _, pressed) => AnimatedScale(
      scale: pressed ? .92 : 1,
      duration: const Duration(milliseconds: 120),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 18, 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(28)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_rounded, size: 22),
          SizedBox(width: 8),
          Text('Tap to unlock', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        ]),
      ),
    ),
  );
}

class _SwipeHud extends StatelessWidget {
  const _SwipeHud({required this.brightness, required this.value, this.maxVolume = fullVolume});
  final bool brightness;

  final double value;
  final double maxVolume;

  @override
  Widget build(BuildContext context) {
    final percent = brightness ? value * 100 : value;
    final boosted = !brightness && volumeBoosted(percent);
    final icon = brightness
        ? (value < .35 ? Icons.brightness_low_rounded : (value < .7 ? Icons.brightness_medium_rounded : Icons.brightness_high_rounded))
        : (value == 0 ? Icons.volume_off_rounded : (value < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded));
    final boost = !brightness && maxVolume > fullVolume;
    return Container(
      width: 200,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        Icon(icon, size: 20, color: boosted ? VyseColors.accent : null),
        const SizedBox(width: 12),
        Expanded(
          child: LevelBar(
            value: brightness ? value : value / maxVolume,
            mark: boost ? fullVolume / maxVolume : null,
          ),
        ),
        const SizedBox(width: 12),
        // as wide as "100%" at any text size, so the number never drops to a second line
        Stack(alignment: Alignment.centerRight, children: [
          const Opacity(opacity: 0, child: Text('100%', softWrap: false, style: _number)),
          Text(
            '${percent.round()}%',
            softWrap: false,
            semanticsLabel: brightness ? 'Brightness ${percent.round()}%' : 'Volume ${percent.round()}%',
            style: boosted ? _number.copyWith(color: VyseColors.accent) : _number,
          ),
        ]),
      ]),
    );
  }

  static const _number = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
}

class _MiniPlayer extends StatefulWidget {
  const _MiniPlayer({required this.video, required this.playing, required this.onTogglePause, required this.onExpand});
  final Widget video;
  final bool playing;
  final VoidCallback onTogglePause;
  final Future<void> Function() onExpand;

  @override
  State<_MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<_MiniPlayer> {
  bool _hover = false;

  final _within = FocusNode(debugLabel: 'small player', canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _within.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _hover || (_within.hasFocus && InputModeTracker.isKeyboardMode(context));
    return Focus(
      focusNode: _within,
      onFocusChange: (_) => setState(() {}),
      child: _face(shown),
    );
  }

  Widget _face(bool shown) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.video,
        DragToMoveArea(
          child: GestureDetector(behavior: HitTestBehavior.translucent, onDoubleTap: widget.onExpand, child: const SizedBox.expand()),
        ),
        IgnorePointer(
          ignoring: !shown,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: const Duration(milliseconds: 160),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [Color(0x99000000), Color(0x00000000)]),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: Row(
                    children: [
                      _MiniButton(icon: widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, tip: widget.playing ? 'Pause' : 'Play', onTap: widget.onTogglePause),
                      const SizedBox(width: 4),
                      _MiniButton(icon: Icons.open_in_full_rounded, tip: 'Back to the full window', onTap: () => widget.onExpand()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({required this.icon, required this.tip, required this.onTap, this.size = 34, this.start = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final double size;

  final bool start;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Pressable(
      onTap: onTap,
      autofocus: start,
      builder: (context, hovered, _) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black.withValues(alpha: hovered ? .7 : .5)),
        child: Icon(icon, size: size * .56, color: Colors.white),
      ),
    ),
  );
}

class _MiniWindow extends StatefulWidget {
  const _MiniWindow({
    required this.video,
    required this.busy,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onTogglePause,
    required this.onRestore,
    required this.onClose,
    this.cover,
    this.error,
    this.next,
  });
  final Widget video;
  final Widget? cover;
  final bool busy;
  final String? error;
  final bool playing;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final VoidCallback onTogglePause;
  final VoidCallback onRestore;
  final VoidCallback onClose;
  final Widget? next;

  @override
  State<_MiniWindow> createState() => _MiniWindowState();
}

class _MiniWindowState extends State<_MiniWindow> {
  bool _show = false;
  Timer? _hide;

  final _within = FocusNode(debugLabel: 'mini player', canRequestFocus: false, skipTraversal: true);
  bool get _held => _within.hasFocus && InputModeTracker.currentMode == InputMode.keyboard;

  void _onFocus(bool inside) {
    if (_held) {
      _hide?.cancel();
      if (!_show) setState(() => _show = true);
    } else if (!inside) {
      _conceal();
    }
  }

  void _reveal() {
    _hide?.cancel();
    if (!_show) setState(() => _show = true);
    _hide = Timer(const Duration(seconds: 3), _conceal);
  }

  void _conceal() {
    _hide?.cancel();
    if (_held) return;
    if (mounted && _show) setState(() => _show = false);
  }

  @override
  void dispose() {
    _hide?.cancel();
    _within.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _within,
    onFocusChange: _onFocus,
    child: _window(context),
  );

  Widget _window(BuildContext context) => MouseRegion(
    onEnter: (_) => _reveal(),
    onHover: (_) => _reveal(),
    onExit: (_) => _conceal(),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _show ? _conceal() : _reveal(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.video,
          ?widget.cover,
          if (widget.busy)
            const Center(
              child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white, strokeCap: StrokeCap.round)),
            )
          else if (widget.error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  widget.error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11.5, color: VyseDark.textDim),
                ),
              ),
            ),
          // only the buttons fade: a fade over the picture itself would hide it (see VyseVideo)
          IgnorePointer(
            ignoring: !_show,
            child: AnimatedOpacity(
              opacity: _show ? 1 : 0,
              duration: const Duration(milliseconds: 160),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0x73000000)),
                  Positioned(top: 6, left: 6, child: _MiniButton(icon: Icons.open_in_full_rounded, tip: 'Back to full size', onTap: widget.onRestore)),
                  Positioned(top: 6, right: 6, child: _MiniButton(icon: Icons.close_rounded, tip: 'Close', onTap: widget.onClose)),
                  Center(
                    child: _MiniButton(
                      icon: widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      tip: widget.playing ? 'Pause' : 'Play',
                      size: 44,
                      start: true,
                      onTap: () {
                        widget.onTogglePause();
                        _reveal();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.next != null) Positioned(right: 6, bottom: 8, child: widget.next!),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: ValueListenableBuilder<Duration>(
                valueListenable: widget.position,
                builder: (context, p, _) {
                  final d = widget.duration.value.inMilliseconds;
                  return LinearProgressIndicator(
                    value: d <= 0 ? 0 : (p.inMilliseconds / d).clamp(0.0, 1.0),
                    minHeight: 2.5,
                    color: VyseColors.accent,
                    backgroundColor: const Color(0x33FFFFFF),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MiniNext extends StatefulWidget {
  const _MiniNext({super.key, required this.label, required this.auto, required this.onPlay});
  final String label;
  final bool auto;
  final VoidCallback onPlay;

  @override
  State<_MiniNext> createState() => _MiniNextState();
}

class _MiniNextState extends State<_MiniNext> with SingleTickerProviderStateMixin {
  // a clock, not a flourish: it keeps its length where animations are cut short (core/lean.dart)
  late final _timer = AnimationController(vsync: this, duration: upNextWait, animationBehavior: AnimationBehavior.preserve);

  @override
  void initState() {
    super.initState();
    _timer.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onPlay();
    });
    if (widget.auto) _timer.forward();
  }

  @override
  void didUpdateWidget(_MiniNext old) {
    super.didUpdateWidget(old);
    if (widget.auto && !old.auto) _timer.forward(from: 0);
    if (!widget.auto && old.auto) _timer.reset();
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Play the next episode',
    onTap: widget.onPlay,
    builder: (context, hovered, _) => Container(
      padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: hovered ? .88 : .72), borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 20,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.auto)
                  AnimatedBuilder(
                    animation: _timer,
                    builder: (context, _) => CircularProgressIndicator(value: _timer.value, strokeWidth: 2, color: VyseColors.accent, backgroundColor: const Color(0x33FFFFFF)),
                  ),
                const Icon(Icons.skip_next_rounded, size: 14, color: Colors.white),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(widget.label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white)),
        ],
      ),
    ),
  );
}
