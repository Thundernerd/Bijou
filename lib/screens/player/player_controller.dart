import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../../core/logs/sub_log.dart';
import '../../data/app_settings.dart';
import '../../data/anime/anilist.dart' show AnimeTarget;
import '../../data/playback/intro_db.dart';
import '../../data/playback/outside_play.dart';
import '../../data/playback/playback_failure.dart';
import '../../data/playback/player_engine.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/badges.dart';
import '../../data/sources/last_source.dart';
import '../../data/sources/source_queue.dart';
import '../../data/sources/sources.dart';
import '../../data/sources/torrents.dart';
import '../../data/catalog/episode_source.dart';
import '../../data/catalog/season_layouts.dart';
import '../../data/catalog/tmdb.dart' hide Video;
import '../../data/discord/discord_status.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/trackers/media_ref.dart';
import '../../data/trackers/tracker_hub.dart';
import '../../data/subtitles/mkv_subtitle_index.dart';
import '../../data/subtitles/sound_listener.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../mpv/mpv.dart' as pz;
import 'source_recovery.dart';
import 'stream_opener.dart';
import 'player_page.dart' show PlayerEpisode;
import 'subtitle_sync.dart';
import 'subtitle_sync_panel.dart' show SyncCue;

/// What a player is doing, kept apart from how it is drawn: the engine and the video it has
/// open (how far in, how long, whether it is playing or loading, what went wrong). The page
/// ([PlayerPage]'s state) owns one for its whole life, listens to it, and draws from it; its
/// focus, menus, animations and dialogs stay with the page.
///
/// Anything here that changes what the page shows says so with [notifyListeners], and the
/// page rebuilds.
///
/// A load's life goes through actions, each of which changes what it owns and tells the page:
/// [startLoad] (a film or an episode from scratch, the last one's state reset), [note],
/// [found], [failed], [showFailure] and [clearError] (the spinner's line, the source found,
/// what went wrong), [moveTo] (another episode), the subtitle timing ([clearSubOffset],
/// [applySubDelay]) and [leave]. The engine can be handed in (a test's fake); left out, the
/// real one is made. So can what the automatic subtitle sync hears the film with and reads its
/// file's index with.
///
/// The automatic subtitle sync is its [sync] (subtitle_sync.dart): it follows [positions],
/// gives way on [bufferingChanges], sets [subOffset] to the timing it settles on, and keeps the
/// status the subtitle menu shows. The page tells it what happens to the subtitle and what you
/// ask of it.
///
/// It listens to its engine itself, from when it is made until [dispose]: whether it plays or
/// loads, the position, the length, the end, the tracks. What follows from those is decided
/// here: progress saved every 10 seconds and on pause, the trackers and Discord told, the Up
/// next card and the skippable parts looked at, a seek's target held, a load's first frame
/// taken once (see "what the engine says" below). The page hears the moments it still reacts
/// to from [positions], [bufferingChanges], [playingChanges], [firstFrames] and [ends].
///
/// What to try when a source doesn't play is its [recovery] (source_recovery.dart): it opens
/// sources through [stream], moves on from one that never starts, stalls or fails by what
/// [queue] lines up, steps a picture too big for the decoder down, and tells the page what
/// became of them. The page hands in what only it can do: asking you about peer to peer
/// ([askP2p] in the constructor) and opening a video in another app ([openElsewhere]).
///
/// Moved out of player_page.dart a piece at a time. Still in the page: the report card, the
/// embedded subtitles scan, the picture (its size, shape and style), picture-in-picture, the
/// sleep timer and the content warning. What has no action yet the page still reads and
/// writes through its `_c`, inside its own setState.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.fullScreen,
    required this.media,
    PlayerEpisode? episode,
    this.anime,
    AddonPick? pick,
    this.server,
    pz.Player? player,
    Future<bool> Function()? askP2p,
    Future<bool> Function(pz.Media media)? openElsewhere,
    SoundListener? ear,
    SubtitleIndexReader? readSubtitleIndex,
    EpisodeSource? episodes,
  }) : ep = episode,
       _opened = episode,
       _engine = player,
       _episodes = episodes {
    queue = SourceQueue(pick: pick, ownLanguage: () => ownLanguage);
    _listen();
    sync = SubtitleSync(this, ear: ear ?? SoundListener(), readIndex: readSubtitleIndex ?? MkvSubtitleIndex.read);
    recovery = SourceRecovery(this, askP2p: askP2p, openElsewhere: openElsewhere);
    stream.host = recovery;
  }

  /// The automatic subtitle sync (subtitle_sync.dart), from when the player is made until
  /// [dispose]. [ear] (its sound listener) and [readSubtitleIndex] are handed to it; left out,
  /// the real ones.
  late final SubtitleSync sync;

  /// The engine handed in (a test's fake); null: [player] makes the real one.
  final pz.Player? _engine;

  /// The episode the player was opened on: whether it plays a show's episodes ([store]).
  final PlayerEpisode? _opened;

  /// What it plays: see [PlayerPage] for each of these.
  final Media media;
  final AnimeTarget? anime;

  /// Played from outside the catalogue (a link, a download): its stream, subtitles and
  /// episodes, with your progress going back to it instead of the history.
  final OutsidePlayback? server;

  /// Opened as a full-screen player, not in the small window: on an Android TV that is where
  /// Media3 plays (PlayerEngine.forFullScreen), unless Settings says mpv.
  final bool fullScreen;

  bool _disposed = false;

  /// Gone with its page: nothing answering late (a lookup, a timer) touches it any more. The
  /// page's `mounted`, for what has moved here.
  bool get disposed => _disposed;

  /// [notifyListeners], unless the page has gone.
  void changed() {
    if (!_disposed) notifyListeners();
  }

  // ── the engine (lib/mpv); the video is a native surface behind Flutter ──

  /// On an Android TV the engine is Media3 unless Settings says mpv (PlayerEngine). Made the
  /// first time it is asked for, as the page's own was, unless one was handed in.
  late final pz.Player player = _engine ?? pz.Player(useExoPlayer: PlayerEngine.forFullScreen && fullScreen);

  /// This player is a Media3 one. Subtitles, seeking and the picture go through what both of its
  /// cores understand (Media3, and the mpv it hands a video to when it can't play it), never
  /// through mpv's own commands; and what only mpv can do stays out of the menus.
  late final bool media3 = player.playerType == 'exoplayer';

  /// This player is a TV's own (an LG TV's, webOS, or a Samsung TV's, Tizen): the TV fetches,
  /// decodes and shows the video itself, and hands subtitle lines over for the app to draw.
  late final bool tvPlayer = player.playerType == 'webos' || player.playerType == 'tizen';

  /// Not mpv itself: Media3, or an LG TV's player. A subtitle file is handed over through the
  /// player's own interface and its tracks are read from what it lists, never through mpv's
  /// properties and commands; HLS is seeked by the engine; and the menus leave out what only
  /// mpv does (its shaders, its second subtitle).
  late final bool notMpv = media3 || tvPlayer;

  // ── the video playing ──

  /// Where the bar is. mpv reports the position every frame; this moves a few times a second
  /// (each change rebuilds the bar), and holds on a seek's target until the player gets there.
  final position = ValueNotifier(Duration.zero);
  final duration = ValueNotifier(Duration.zero);

  /// How far ahead the player has it.
  final buffered = ValueNotifier(Duration.zero);

  bool playing = false;
  bool buffering = true;

  /// The first frame has shown; the backdrop stays away after that.
  bool started = false;

  /// Why it isn't playing, said on screen.
  String? error;

  /// The picture's size, once the engine says (0 until then).
  int videoW = 0, videoH = 0;

  // ── what plays, and from where ──

  /// The episode being played, when the title is a show. Moves on with Next, the Up next card
  /// and the episodes list.
  PlayerEpisode? ep;

  /// Playing a source picked from your addons: it plays as it is (no server search), and the
  /// next episode comes from the same addon, the same release when it can. Picked by hand, or
  /// chosen for you ([queue]).
  AddonPick? get pick => queue.current;

  /// The title's own language, as TMDB writes it ('en'): the sources' country tags and the
  /// servers in your language (Settings > Playback) go by it.
  String? ownLanguage;

  List<StreamSource> sources = [];
  bool loadingSources = true; // still looking for the first server that plays
  int source = 1; // index into [sources]

  /// Opens the server playing and moves about in it: which quality, seeks, reopens, and where a
  /// trimmed playlist begins in the film (stream_opener.dart).
  late final stream = StreamOpener(
    player,
    engine: () => !notMpv ? OpenEngine.mpv : (tvPlayer ? OpenEngine.tv : (player.mpvCore ? OpenEngine.media3OnMpv : OpenEngine.media3)),
  );
  List<StreamVariant> get variants => stream.variants; // renditions of the current server; empty = just one
  int? get variant => stream.variant; // index into [variants]; null = Auto
  String get playUrl => stream.playUrl; // upstream playlist being played: the source, or one of its variants
  pz.Media? get lastOpened => stream.lastOpened; // what the player opened last (the sound is heard from it)

  Duration? resumeAt; // where this film or episode was left last time
  Duration? resumeOverride; // switching source mid-video: carry on from here

  String? torrent; // info hash of the torrent playing (through our engine)
  String? torrentNote; // "12 peers · 4.1 MB/s", under the spinner while it loads
  String? loadNote; // "Getting it from Real-Debrid…"
  Timer? torrentTimer;

  /// The newest load ([PlayerPage]'s `_loadAndPlay`): anything an older one started that
  /// answers late is dropped.
  int loadId = 0;
  int get openSeq => stream.openSeq; // the newest open; an older one that finishes late is ignored

  Duration? seekTarget; // where the bar stays until the player catches up
  DateTime seekAt = clock.now();

  // ── the addon source playing, and the ones lined up behind it ──
  // "Autoplay the best source" (Settings → Playback) never plays anything by itself. You pick
  // the first source; the Next episode button (the Up next card too) then plays the best match
  // for the next one, by your autoplay order. The queue decides which, and what plays next when
  // one doesn't.

  late final SourceQueue queue;

  /// Opens sources and moves on from one that doesn't play (source_recovery.dart); [stream]'s
  /// host.
  late final SourceRecovery recovery;

  // ── a load: the film or episode [ep] is (re)started from scratch ──

  /// Starts a new load of [ep] (the page's `_loadAndPlay`): everything the last one found (its
  /// sources, subtitles, the skippable parts, an error) goes, the engine stops, and where to
  /// carry on from is looked up in your progress: [resumeOverride] when a source was switched
  /// mid-video, else where you left this film or episode (unless you finished it). The subtitle
  /// you had then, and its timing, come back with it ([restoreSub]).
  ///
  /// Returns the new load's id (anything an older load answers late with is dropped by it) and
  /// whether Next asked for it (SourceQueue.takeNextPress, taken here).
  ({int id, bool viaNext}) startLoad() {
    final id = ++loadId;
    final ep = this.ep;
    final viaNext = queue.takeNextPress(); // only this load: an episode picked in the list isn't "next"
    final saved = server != null ? null : WatchProgress.find(media);
    resumeAt = resumeOverride ??
        (saved != null && saved.season == ep?.season && saved.episode == ep?.number && saved.fraction < WatchProgress.finishedAt ? saved.position : null);
    resumeOverride = null;
    // carrying on with this film or episode: the subtitle and timing you had beat Settings
    final sameEp = saved != null && saved.season == ep?.season && saved.episode == ep?.number;
    final restore = restoreSub = sameEp ? saved.subtitle : null;
    double? timed;
    if (restore != null && restore['off'] != true) {
      subOffset = saved!.subDelay;
      // timed by the automatic sync, not by you: it may be timed again (another source, a later spot)
      if (restore['autoSync'] == true) timed = subOffset;
    }
    // (whatever the automatic sync was timing stops)
    sync.newLoad(timed: timed, timedFor: timed == null ? null : restore!['url'] as String?);
    player.stop();
    subPath = null;
    loadingSources = true;
    started = false;
    error = null;
    failure = null;
    loadNote = null;
    sources = [];
    source = 0;
    segments = const [];
    segNow = null;
    segDismissed.clear();
    buffered.value = Duration.zero;
    subtitleTracks = [];
    builtIn = const [];
    embeddedSid = null;
    subsChosen = false;
    activeSubTrack = null;
    secondarySubTrack = null;
    secondarySubPath = null;
    cues = const [];
    subsLoading = true;
    addonSubs = const [];
    siteSubs = const [];
    subFailed.clear();
    changed();
    return (id: id, viaNext: viaNext);
  }

  /// [id] is still the newest load, and the page is still there to show it.
  bool current(int id) => !_disposed && id == loadId;

  // ── loading, and what went wrong: the line under the spinner, the error in its place ──

  /// Why it did not play, in words for the middle of the screen (PlaybackFailure), when the
  /// player gave it up. [error] holds its one-line form.
  ({String title, String why, String hint})? failure;

  /// [failure] while it is still the trouble on screen: anything that clears or replaces
  /// [error] (a new open, a search for the next link) takes it down with it.
  ({String title, String why, String hint})? get failureNow {
    final f = failure;
    return f != null && error == PlaybackFailure.line(f) ? f : null;
  }

  /// The line under the spinner ("Getting it from Real-Debrid…"); null takes it away.
  void note(String? line) {
    loadNote = line;
    changed();
  }

  /// The load gave up: [why] goes where the spinner was.
  void failed(String why) {
    loadingSources = false;
    loadNote = null;
    error = why;
    changed();
  }

  /// The video is said to have failed, in [words] (PlaybackFailure.words): in the middle of the
  /// screen, the error line with it. [stopped]: the player gave the video up, so nothing is
  /// loading any more either (not so for a picture that went while the sound plays on).
  void showFailure(({String title, String why, String hint}) words, {bool stopped = true}) {
    failure = words;
    error = PlaybackFailure.line(words);
    if (stopped) {
      loadingSources = false;
      loadNote = null;
      buffering = false;
    }
    changed();
  }

  /// The load found what to play: [src], the only source; the spinner's search is over.
  void found(StreamSource src) {
    sources = [src];
    source = 0;
    loadingSources = false;
    loadNote = null;
    changed();
  }

  /// A new open: the error on screen, and the failure behind it, go.
  void clearError() {
    error = null;
    failure = null;
    changed();
  }

  /// What's playing, for the Sources menu: your own server, or the picked addon.
  ({String name, String? note})? get playingFrom => switch ((server, pick?.stream)) {
    (final s?, _) => (name: s.label, note: s.note),
    (_, final s?) => (name: s.addon.name, note: [?s.source, ?s.hdr, ?s.sizeLabel, if (s.cached) 'cached'].join(' · ')),
    _ => null,
  };

  void holdAt(Duration t) {
    seekTarget = t;
    seekAt = clock.now();
    position.value = t;
  }

  /// The quality playing: the picture's own size once it is showing (a server's label can
  /// promise more than it sends: a 1080p film was marked 4K, 2026-12-10), the server's labels
  /// until then.
  String get nowQuality {
    if (videoW > 0) return qualityLabel(videoW, videoH);
    final v = variant;
    if (v != null && v < variants.length) return variants[v].label;
    if (variants.isNotEmpty) return variants.first.label; // Auto: mpv takes the best stream
    return sources.isEmpty ? '' : sources[source].quality;
  }

  /// A master playlist offers "Auto"; separate per-quality streams don't.
  bool get hasAuto => sources.isNotEmpty && sources[source].qualities.isEmpty && variants.length > 1;

  /// The quality to keep to when swapping: the picture's own size once it showed, else what the
  /// source said.
  String get swapQuality {
    if (videoW > 0) return qualityLabel(videoW, videoH);
    return pick?.stream.quality ?? (sources.isEmpty ? '' : sources[source].quality);
  }

  /// The badges for what's on screen: the addon stream's, or the picture size on our own servers.
  List<SourceBadge> get nowBadges {
    final p = pick?.stream;
    if (p != null) return p.badges;
    final w = videoW;
    if (w <= 0) return const [];
    return Badges.of(w >= 3000 ? '2160p' : (w >= 1800 ? '1080p' : (w >= 1200 ? '720p' : '480p')));
  }

  /// Peers and speed for the torrent playing, once a second, for the line under the spinner.
  void watchTorrent(String hash) {
    torrent = hash;
    torrentTimer?.cancel();
    torrentTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (_disposed || torrent != hash || !(buffering || loadingSources)) return;
      final t = await Torrents.stats(hash);
      if (t == null || _disposed || torrent != hash) return;
      final speed = t.downloadSpeed >= 1e6 ? '${(t.downloadSpeed / 1e6).toStringAsFixed(1)} MB/s' : '${(t.downloadSpeed / 1e3).round()} KB/s';
      final note = t.fileStats.isEmpty
          ? (t.activePeers > 0 ? 'Getting the file list from ${t.activePeers} peers…' : 'Finding peers…')
          : '${t.activePeers} peers · $speed';
      if (note != torrentNote) {
        torrentNote = note;
        changed();
      }
    });
  }

  bool get reopening => stream.reopening;

  // ── tracks: the sound, and the subtitles (the menus' lists and what is on) ──

  List<pz.AudioTrack> audioTracks = const [];
  pz.AudioTrack? audioNow;

  /// The sound picked in the Audio menu while watching, by its name; it comes before Settings >
  /// Playback > Audio language for the rest of this sitting.
  String? audioWanted;
  int audioSetFor = -1; // the load whose sound was already put on the language wanted

  List<sub.SubtitleTrack> subtitleTracks = [];
  List<sub.SubtitleTrack> builtIn = const []; // inside the video file, and files in the torrent
  String? embeddedSid; // a track inside the video file is showing (mpv's id for it)
  bool subsChosen = false; // picked by hand: built-in tracks arriving later don't take over
  sub.SubtitleTrack? activeSubTrack;
  sub.SubtitleTrack? secondarySubTrack;
  String? secondarySubPath;
  String? subPath; // the subtitle in use, as a file mpv loads with every open
  double subOffset = 0; // seconds added to subtitle times
  String subtitle =AppSettings.subtitlesEnabled ? AppSettings.subtitleLanguage.value : 'Off';
  List<SyncCue> cues = const []; // lines of the subtitle in use, for the sync panel
  bool subsLoading = true;
  List<sub.SubtitleTrack> addonSubs = const []; // your subtitle addons' files for this video
  List<sub.SubtitleTrack> siteSubs = const []; // anime: the subtitle sites', by the episode's place on TMDB
  int? siteSubsFor; // the load they were asked for (once each)
  final subFailed = <String>{}; // subtitle links that wouldn't load for this video
  final subCache = <String, String>{};

  /// The subtitle you had when you left this film or episode, to put back (WatchEntry.subtitle).
  Map<String, dynamic>? restoreSub;

  int subsPicked = -1; // the load whose subtitle was picked automatically
  int subSeq = 0; // the newest pick; an older one that finishes late is dropped
  String? subRetried; // the subtitle file Media3 was handed a second time (never a third)
  int subLooks = 0; // times Media3 was looked at again for the file just picked, while it reloaded
  (String, String)? rePick; // a built-in subtitle to find again after Media3 handed over to mpv
  Timer? subCheckTimer;

  /// The subtitle timing back to none (another episode, a subtitle gone). Whether it was off.
  bool clearSubOffset() {
    if (subOffset == 0) return false;
    subOffset = 0;
    changed();
    return true;
  }

  /// The engine is told the subtitle timing ([subOffset]), in the opened file's time.
  void applySubDelay() {
    player.setProperty('sub-delay', (subOffset - stream.fileStart).toStringAsFixed(3));
  }

  /// Puts the sound on the language wanted ([audioWanted], or Settings > Playback > Audio
  /// language) once a load's tracks are known, when the video has it and isn't on it already.
  void audioByLanguage(List<pz.AudioTrack> audio) {
    final want = audioWanted ?? AppSettings.audioLanguage.value;
    if (want.isEmpty || audio.length < 2 || audioSetFor == openSeq) return;
    final seq = openSeq;
    final match = audio.where((t) => audioName(t) == want).firstOrNull ??
        audio.where((t) => (t.title ?? '').toLowerCase().contains(want.toLowerCase())).firstOrNull;
    if (match == null) return;
    audioSetFor = seq;
    // (after the track the file starts on is reported, so the change isn't undone by it)
    Timer(const Duration(milliseconds: 250), () {
      if (_disposed || seq != openSeq || audioNow?.id == match.id) return;
      unawaited(player.selectAudioTrack(match).catchError((Object _) {}));
    });
  }

  String audioName(pz.AudioTrack t) {
    final lang = t.language;
    if (lang != null && lang.isNotEmpty && lang != 'und') return sub.languageName(lang);
    final title = t.title;
    if (title != null && title.isNotEmpty) return title;
    return 'Track ${t.id}';
  }

  String audioInfo(pz.AudioTrack t, {required bool single}) {
    final ch = t.channels;
    return [
      if (t.title != null && t.title!.isNotEmpty && t.title != audioName(t)) t.title!,
      switch (ch) { 1 => 'Mono', 2 => 'Stereo', 6 => '5.1', 8 => '7.1', null => null, _ => '$ch channels' },
      if (t.codec != null && t.codec!.isNotEmpty) t.codec!.toUpperCase(),
      if (single) 'the only audio on this server',
    ].whereType<String>().join(' · ');
  }

  /// A subtitle track inside the video file, as the list names it: `mpv-sid:3` (mpv's number
  /// for it), `exo-sid:3_0` (Media3's) or `lgs-sid:tv:0` (an LG TV's). All three are as long:
  /// what follows the first eight characters is the engine's own id.
  static bool isBuiltIn(String url) => url.startsWith('mpv-sid:') || url.startsWith('exo-sid:') || url.startsWith('lgs-sid:');

  /// It came with the video: a track inside its file, or a subtitle file in its torrent. Made for
  /// this very video, so it is in time as it is and the automatic sync never touches it.
  static bool cameWithVideo(sub.SubtitleTrack? t) => t != null && (t.provider == 'Built in' || isBuiltIn(t.url));

  String get sidPrefix => tvPlayer ? 'lgs-sid:' : (media3 ? 'exo-sid:' : 'mpv-sid:');

  /// The subtitle file the video engine is handed, as it was downloaded. [second]: the second
  /// subtitle of two, kept in a file of its own.
  Future<String> writeSub(sub.SubtitleTrack track, String content, {bool second = false}) async {
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vyse_subs');
    await dir.create(recursive: true);
    final ext = content.trimLeft().startsWith('WEBVTT') ? 'vtt' : (content.contains('[Script Info]') ? 'ass' : 'srt');
    final lang = track.lang.split('-').first.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    final file = File('${dir.path}${Platform.pathSeparator}${track.url.hashCode.toUnsigned(32)}${lang.length >= 2 && lang.length <= 3 ? '.$lang' : ''}${second ? '.2' : ''}.$ext');
    await file.writeAsString(content);
    return file.path;
  }

  /// A subtitle file of ours, the way Media3 is handed one.
  pz.SubtitleTrack subFile(String path) => pz.SubtitleTrack.uri(
    Uri.file(path).toString(),
    title: activeSubTrack?.language,
    language: RegExp(r'\.([a-z]{2,3})\.\w+$').firstMatch(path)?[1],
    isDefault: true,
  );

  /// [tracks] with the playing link's own subtitle files first (made
  /// for that very stream), in place of any other link's.
  List<sub.SubtitleTrack> withStreamSubs(List<sub.SubtitleTrack> tracks) {
    final own = sources.isEmpty || source >= sources.length ? const <sub.SubtitleTrack>[] : sources[source].subtitles;
    final rest = tracks.where((t) => !sub.fromStream(t));
    if (own.isEmpty && rest.length == tracks.length) return tracks;
    return [...own, ...rest];
  }

  /// What to remember with your progress: the subtitle on, "off" if you turned them off, or null
  /// when nothing was chosen (Settings decides next time).
  Map<String, dynamic>? get subMemo {
    final t = activeSubTrack;
    if (t != null) {
      return {
        'id': t.id,
        'provider': t.provider,
        'lang': t.lang,
        'language': t.language,
        'release': t.release,
        'url': t.url,
        'format': t.format,
        if (t.translated) 'translated': true,
        // the timing is the automatic sync's, not yours (see startLoad)
        if (sync.timedIt) 'autoSync': true,
      };
    }
    return subsChosen ? const {'off': true} : null;
  }

  /// What mpv has for subtitles, written to the log; and if the file you picked isn't the one
  /// selected (a reload can leave another track on, or none), it's put back.
  Future<void> checkSubs(String why, {bool retried = false}) async {
    if (notMpv) return checkSubsMedia3(why);
    final mpv = player;
    final path = subPath;
    String norm(String x) => x.replaceAll('\\', '/').toLowerCase();
    try {
      Future<String> get(String name) async => (await mpv.getProperty(name)) ?? '';
      final n = int.tryParse(await get('track-list/count')) ?? 0;
      final rows = <String>[];
      String? ours;
      var oursOn = false;
      for (var i = 0; i < n; i++) {
        if (await get('track-list/$i/type') != 'sub') continue;
        final id = await get('track-list/$i/id');
        final ext = await get('track-list/$i/external') == 'yes';
        final file = await get('track-list/$i/external-filename');
        final on = await get('track-list/$i/selected') == 'yes';
        final lang = await get('track-list/$i/lang');
        final codec = await get('track-list/$i/codec');
        final def = await get('track-list/$i/default') == 'yes';
        rows.add('#$id${on ? '(on)' : ''} ${ext ? 'file ${file.split(RegExp(r'[\\/]')).last}' : 'in-stream${def ? ' default' : ''}'} $lang $codec');
        if (path != null && ext && norm(file) == norm(path)) {
          ours = id;
          if (on) oursOn = true;
        }
      }
      SubLog.line('CHECK ($why): sid=${await get('sid')} sub-delay=${await get('sub-delay')} visible=${await get('sub-visibility')} '
          'offset=${stream.fileStart} yours=$subOffset · ${rows.isEmpty ? 'no subtitle tracks' : rows.join(' | ')}');
      if (embeddedSid != null) {
        if (await get('sid') != embeddedSid) {
          SubLog.line('  FIX: built-in #$embeddedSid was not on, selecting it');
          await mpv.setProperty('sid', embeddedSid!);
        }
        return;
      }
      if (path == null) return;
      if (ours == null) {
        // mpv may still be loading it with the video: look again before adding a second copy
        if (!retried) {
          subCheckTimer?.cancel();
          subCheckTimer = Timer(const Duration(milliseconds: 1500), () => checkSubs('look again', retried: true));
          return;
        }
        SubLog.line('  FIX: your subtitle file was not loaded, adding it again');
        await mpv.command(['sub-add', path, 'select']);
      } else if (!oursOn) {
        SubLog.line('  FIX: your subtitle file was loaded but not on, selecting #$ours');
        await mpv.setProperty('sid', ours);
      }
    } catch (e) {
      SubLog.line('CHECK ($why) failed: $e');
    }
  }

  /// The same check on a Media3 player, through what it reports itself: the track that should
  /// be on is on, and with subtitles off nothing is (Media3 turns a file's default track on by
  /// itself).
  Future<void> checkSubsMedia3(String why) async {
    try {
      final tracks = player.state.tracks.subtitle;
      final on = player.state.track.subtitle;
      final onId = on == null || on.id == 'no' ? null : on.id;
      SubLog.line('CHECK ($why, ${tvPlayer ? 'the TV' : 'Media3'}${player.mpvCore ? ' on mpv' : ''}): on=${onId ?? '-'} yours=${embeddedSid ?? subPath?.split(Platform.pathSeparator).last ?? '-'} '
          '· ${tracks.isEmpty ? 'no subtitle tracks' : tracks.map((t) => '#${t.id}${t.isExternal ? ' file' : ''} ${t.language ?? ''}').join(' | ')}');
      final sid = embeddedSid;
      if (sid != null) {
        final t = tracks.where((x) => x.id == sid).firstOrNull;
        if (t != null && onId != sid) await player.selectSubtitleTrack(t);
        return;
      }
      final path = subPath;
      if (path == null) {
        if (onId != null && activeSubTrack == null) await player.selectSubtitleTrack(pz.SubtitleTrack.off);
        return;
      }
      if (tracks.isEmpty && player.state.tracks.audio.isEmpty) return; // nothing is loaded yet
      final uri = Uri.file(path).toString();
      final name = path.split(Platform.pathSeparator).last;
      final ours = tracks.where((x) => x.isExternal && (x.uri == uri || (x.uri ?? '').endsWith(name))).firstOrNull;
      if (ours != null) {
        // (an earlier file can still be attached, and Media3 may have put that one on)
        if (ours.id != onId) await player.selectSubtitleTrack(ours);
      } else if (why == 'after pick' || (buffering && subLooks < 8)) {
        // Media3 is preparing the video again with the file, and still lists the tracks from
        // before: look once that has had time, and again while the video is still loading (a TV
        // reloading slowly isn't a file that failed: handing it over again then started yet
        // another reload). (Handing it over again now, as this did, spent the one retry before
        // there was anything to retry.)
        subLooks++;
        subCheckTimer?.cancel();
        subCheckTimer = Timer(const Duration(milliseconds: 2500), () => checkSubs('look again'));
      } else if (subRetried != path) {
        subRetried = path;
        SubLog.line('  FIX: your subtitle file was not loaded, handing it over again');
        await player.addSubtitleFile(Uri.file(path).toString(), title: activeSubTrack?.language, language: activeSubTrack?.lang);
      }
    } catch (e) {
      SubLog.line('CHECK ($why) failed: $e');
    }
  }

  /// Removes subtitle files mpv still holds from earlier picks (and second copies of [keep]).
  Future<void> dropOtherSubs(String keep) async {
    final mpv = player;
    String norm(String x) => x.replaceAll('\\', '/').toLowerCase();
    try {
      Future<String> get(String name) async => (await mpv.getProperty(name)) ?? '';
      final n = int.tryParse(await get('track-list/count')) ?? 0;
      final drop = <String>[];
      var kept = false;
      final keepSec = secondarySubPath == null ? null : norm(secondarySubPath!);
      for (var i = 0; i < n; i++) {
        if (await get('track-list/$i/type') != 'sub' || await get('track-list/$i/external') != 'yes') continue;
        final id = await get('track-list/$i/id');
        final fileNorm = norm(await get('track-list/$i/external-filename'));
        final mine = fileNorm == norm(keep) || (keepSec != null && fileNorm == keepSec);
        final on = await get('track-list/$i/selected') == 'yes';
        if (mine && (!kept || on) && !drop.contains(id)) {
          kept = true;
          continue;
        }
        drop.add(id);
      }
      for (final id in drop) {
        await mpv.command(['sub-remove', id]);
      }
      if (drop.isNotEmpty) SubLog.line('  removed old subtitle tracks ${drop.map((d) => '#$d').join(', ')}');
    } catch (e) {
      SubLog.line('  removing old tracks failed: $e');
    }
  }

  /// The picture's brightness (Settings > Playback > Player) on mpv, which draws it itself, on
  /// the GPU: mostly gamma, so black bars stay black, and a little brightness when dimming.
  Future<void> mpvBrightness() async {
    final b = AppSettings.videoBrightness.value.clamp(50, 200);
    final gamma = ((b - 100) * .5).round().clamp(-50, 50);
    final bright = b < 100 ? ((b - 100) * .2).round() : 0;
    try {
      await player.setProperty('gamma', '$gamma');
      await player.setProperty('brightness', '$bright');
    } catch (_) {}
  }

  static String secs(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(2)}s';

  // ── progress: Continue watching and History, the trackers, Discord ──

  /// When progress was last saved: the position saves again every 10 seconds of playing.
  DateTime savedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// For the home page's Continue watching row.
  /// Simkl follows what's playing here: start, pause and stop, as they happen.
  void track({bool? playing}) {
    if (server != null) return; // it keeps its own place
    final d = duration.value;
    if (!started || d <= Duration.zero) return;
    final ep = this.ep;
    TrackerHub.playback(
      this,
      MediaRef.playing(media, anime: anime?.anime, season: ep?.season, episode: ep?.number),
      playing: playing ?? this.playing,
      position: position.value,
      duration: d,
    );
  }

  /// Your Discord status, on a computer: what's on, which episode, where, and whether it's
  /// paused (data/discord). Told on play and pause, a landed seek, and with every save.
  void discord() {
    if (!DiscordStatus.here || _disposed || !started) return;
    final m = media, ep = this.ep, server = this.server != null;
    final at = ep == null ? null : SeasonLayouts.shown(m, ep.season, ep.number);
    // (from outside the catalogue, only TMDB's pictures and no page are shown)
    final tmdbPoster = !(m.posterPath ?? 'http').startsWith('http');
    DiscordStatus.video.show(
      this,
      NowWatching(
        title: m.title,
        year: m.year,
        image: server && !tmdbPoster ? null : discordImage(m.poster('w500')),
        link: server || !m.tmdbKnown && !m.anime ? null : m.tmdbUrl,
        show: m.isTv && ep != null,
        anime: m.anime || anime != null,
        // AniList's 18+ mark; an anime played without its details only when adult titles were never allowed
        adult: anime?.anime.isAdult ?? (m.anime && AppSettings.animeAdult.value),
        season: at?.$1,
        episode: at?.$2,
        episodeName: ep?.name,
        position: position.value,
        duration: duration.value,
        paused: !playing,
        at: DateTime.now(),
      ),
    );
  }

  void saveProgress({bool closing = false}) {
    discord();
    if (!started || sources.isEmpty) return;
    final d = duration.value;
    if (d <= Duration.zero) return;
    final server = this.server;
    if (server != null) {
      server.progress(this.position.value, d, paused: !playing);
      savedAt = clock.now();
      return;
    }
    final ep = this.ep;
    // A closing player can be unmounted while Continue watching is still in the tree.
    final media = this.media, position = this.position.value, subtitle = subMemo;
    final delay = subtitle == null ? 0.0 : subOffset;
    void record() => WatchProgress.record(
      media,
      position: position,
      duration: d,
      season: ep?.season,
      episode: ep?.number,
      episodeName: ep?.name,
      subtitle: subtitle,
      subDelay: delay,
    );
    if (closing) {
      scheduleMicrotask(record);
    } else {
      record();
    }
    savedAt = clock.now();
    // an anime episode (or film) watched to VyseTV's "finished" point: AniList
    // hear about it
    final anime = this.anime;
    final n = ep?.number ?? (anime?.anime.isMovie == true ? 1 : null);
    if (anime != null && n != null && this.position.value.inMilliseconds >= d.inMilliseconds * WatchProgress.finishedAt) {
      TrackerHub.animeEpisodeFinished(anime.anime, n);
    }
    track();
  }

  // ── the next episode, and the parts to skip ──

  /// The episodes handed in (a test's); null: [store] makes the title's own.
  final EpisodeSource? _episodes;

  /// A show's episodes (or the outside player's), for Next, Previous, the episodes list and the
  /// Up next card. Null for a film.
  late final EpisodeSource? store = server != null
      ? server!.episodes
      : _opened == null || !media.isTv
      ? null
      : _episodes ?? (anime != null ? AnimeEpisodes(anime!.anime) : ShowEpisodes(media));

  Episode? upNext;
  Episode? nextInfo; // looked up when an episode starts
  bool upNextDismissed = false; // put away over the credits
  bool endDismissed = false; // put away once the episode ended
  bool atEnd = false; // the episode has played to its end (the engine said so)
  bool upNextAtEnd = false; // the card on show is the one for the end, not the credits'
  List<Segment> segments = const []; // intro / recap / credits / preview from TheIntroDB
  Segment? segNow; // the skippable segment playing right now
  final segDismissed = <Segment>{};

  /// The sleep timer (the page runs it): -1 pauses at the end of this episode, so the next
  /// one doesn't play by itself.
  int? sleepMinutes; // null: off

  /// Whether the next episode plays by itself once this one ends.
  bool get autoNext => AppSettings.autoNext.value && sleepMinutes != -1;

  /// Finds the next episode ahead of time; the card itself waits for the end of this one.
  void scheduleUpNext() {
    nextInfo = null;
    upNextDismissed = false;
    endDismissed = false;
    atEnd = false;
    final store = this.store, ep = this.ep;
    if (store == null || ep == null) return;
    store.after(ep).then((next) {
      if (!_disposed && this.ep == ep && next != null && !next.upcoming) nextInfo = next;
    }, onError: (Object _) {});
  }

  /// The card shows for the last stretch of the episode, where the credits usually roll:
  /// 4% of its length, kept between 30 and 90 seconds. Seeking back before that hides it.
  /// Which skippable part is playing. Show credits hand over to the up-next card instead.
  void checkSegment(Duration p) {
    final d = duration.value;
    if (d <= Duration.zero) return;
    Segment? now;
    for (final s in segments) {
      if (segDismissed.contains(s) || !s.covers(p, d) || !skipOffered(s.kind)) continue;
      if (s.kind == SegmentKind.credits && media.isTv && nextInfo != null) continue;
      now = s;
      break;
    }
    if (now != segNow && !_disposed) {
      segNow = now;
      changed();
    }
  }

  /// The next episode is offered in two places. Over the credits, as their skip button, unless
  /// that button is off (Settings > Playback > Skip buttons): then the credits play with nothing
  /// over them. And once the episode has ended: with Auto next episode on, the card counts down
  /// there and plays it. It never counts down before the end: the credits, and any scene after
  /// them, are the episode's too.
  void checkUpNext(Duration p) {
    final next = nextInfo, d = duration.value;
    if (next == null || d <= Duration.zero || seekTarget != null) return;
    final ended = this.atEnd || p >= d - const Duration(seconds: 1);
    // TheIntroDB's credits start when it has one; otherwise the last 4% (30-90s)
    final credits = segments.where((s) => s.kind == SegmentKind.credits && s.start > d * .5).lastOrNull;
    final lead = Duration(milliseconds: (d.inMilliseconds * .04).round().clamp(30000, 90000));
    final inCredits = skipOffered(SegmentKind.credits) && (credits != null ? p >= credits.start : p >= d - lead);
    final show = ended && autoNext ? !endDismissed : inCredits && !upNextDismissed;
    if (!ended && !inCredits) {
      // back before the credits: offered again when they come round
      upNextDismissed = false;
      endDismissed = false;
    }
    final card = show ? next : null;
    final atEnd = show && ended && autoNext;
    if (!identical(card, upNext) || atEnd != upNextAtEnd) {
      upNext = card;
      upNextAtEnd = atEnd;
      changed();
    }
  }

  /// Moving on to the next episode from this one's credits (the Up next card, OK on the
  /// picture, Next): this one counts as watched, as if it had played to the end. It used to be
  /// saved where it was, short of the 95% that counts as finished, so it stayed unwatched and
  /// Continue watching kept it (a tester's Android TV, 2026-12-10). Skipped before its credits,
  /// it is left as it is. Trakt and Simkl hear from the playback itself (it counts from 80%);
  /// AniList hears here, since it is only told at the finish.
  void finishedOnMoving() {
    final ep = this.ep, d = duration.value, p = position.value;
    if (ep == null || !started || d <= Duration.zero) return;
    final lead = Duration(milliseconds: (d.inMilliseconds * .04).round().clamp(30000, 90000));
    final credits = segments.where((s) => s.kind == SegmentKind.credits && s.start > d * .5).lastOrNull;
    final inCredits = upNext != null || p >= (credits?.start ?? d - lead) || p.inMilliseconds >= d.inMilliseconds * WatchProgress.finishedAt;
    if (!inCredits) return;
    final server = this.server;
    if (server != null) {
      server.progress(d, d, paused: true); // (it keeps its own place)
      return;
    }
    WatchProgress.markEpisodes(media, [(season: ep.season, number: ep.number, name: ep.name, runtime: ep.runtime)], watched: true);
    final anime = this.anime;
    if (anime != null) TrackerHub.animeEpisodeFinished(anime.anime, ep.number);
  }

  /// Moves on from this episode to [to] (Next, Previous, the Up next card, the episodes list):
  /// where you are in this one is saved, and with [finished] (moving on from its credits) it
  /// counts as watched ([finishedOnMoving]). The Up next card goes, and [to] starts at no
  /// subtitle delay. Loading it is the next thing: see [startLoad].
  void moveTo(PlayerEpisode to, {bool finished = false}) {
    saveProgress();
    if (finished) finishedOnMoving();
    ep = to;
    upNext = null;
    subOffset = 0;
    changed();
  }

  /// The episode Next plays: the one after this in [store], once it is out. An anime opened
  /// without a list of episodes goes by its count instead: the next number, while there is one.
  /// Null when there is none to play, or the list couldn't be had (the page says it is the
  /// latest). Moving there is [moveTo]'s.
  Future<PlayerEpisode?> episodeAfter() async {
    final store = this.store, ep = this.ep;
    if (store == null) {
      final t = anime;
      final n = (ep?.number ?? 1) + 1;
      if (t == null || ep == null || (t.episodes != null && n > t.episodes!)) return null;
      return PlayerEpisode(season: 0, number: n, name: t.names[n]);
    }
    if (ep == null) return null;
    final next = await store.after(ep).catchError((Object _) => null);
    return next == null || next.upcoming ? null : next.toPlayer();
  }

  /// The episode Previous plays: the one before this in [store] (from a season's first, the
  /// last of the season before). Null when there is none, or the list couldn't be had.
  Future<PlayerEpisode?> episodeBefore() async {
    final store = this.store, ep = this.ep;
    if (store == null || ep == null) return null;
    return (await store.before(ep).catchError((Object _) => null))?.toPlayer();
  }

  /// The player is closing: your place is saved (after the page has gone, see [saveProgress]),
  /// the trackers hear it stopped, and a torrent playing stops downloading.
  void leave() {
    saveProgress(closing: true);
    if (server case final s?) unawaited(s.close()); // lets it save its place
    TrackerHub.playerClosed(this); // (see [track])
    torrentTimer?.cancel();
    if (torrent case final t?) unawaited(Torrents.release(t)); // stop downloading it
  }

  // ── what the engine says: listened to here, from the start to [dispose] ──
  //
  // The rules for when things happen live here: progress saved every 10 seconds of playing and
  // on every pause, the trackers and Discord told on play, the Up next card and the skippable
  // parts looked at as the position moves, a seek's target held until the player gets there,
  // and a load's first frame ([started]) taken once. The page hears the moments it still draws
  // or acts on from the streams below, each told after what it says is set here (so [playing],
  // [buffering], [started] already say so) and before the rules that follow from it run.

  final _engineSubs = <StreamSubscription<Object?>>[];
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _bufferingChanges = StreamController<bool>.broadcast(sync: true);
  final _playingChanges = StreamController<bool>.broadcast(sync: true);
  final _firstFrames = StreamController<void>.broadcast(sync: true);
  final _ends = StreamController<void>.broadcast(sync: true);

  /// Each position the engine reports that counts: none while a reopen swaps streams
  /// ([reopening]), nor while the bar holds on a seek's target that the player hasn't reached
  /// (it lands, or 15 seconds go by). Every report, not the bar's few a second: the automatic
  /// subtitle sync ([sync]) follows the film by it.
  Stream<Duration> get positions => _positions.stream;

  /// The engine stopped to load (true) or went on (false); [buffering] already says so. The
  /// sound the subtitle [sync] listens to gives way to it, and the page's own reactions hang off
  /// it: the report card's rebuffer count, and the source swap armed for a stall.
  Stream<bool> get bufferingChanges => _bufferingChanges.stream;

  /// The engine started (true) or paused (false); [playing] already says so.
  Stream<bool> get playingChanges => _playingChanges.stream;

  /// A load's first frame has shown, once per load ([startLoad] starts the count again);
  /// [started] is already true.
  Stream<void> get firstFrames => _firstFrames.stream;

  /// The video played to its end. Told before the Up next card for the end is looked for.
  Stream<void> get ends => _ends.stream;

  void _listen() {
    final s = player.streams;
    _engineSubs
      ..add(s.playing.listen(_onPlaying))
      ..add(s.buffering.listen(_onBuffering))
      ..add(s.position.listen(_onPosition))
      ..add(s.duration.listen((d) {
        if (!reopening && d > Duration.zero) duration.value = stream.filmDuration(d);
      }))
      ..add(s.completed.listen(_onCompleted))
      ..add(s.buffer.listen((b) => buffered.value = b))
      ..add(s.tracks.listen(_onTracks))
      ..add(s.track.listen((t) {
        audioNow = t.audio;
        changed();
      }));
  }

  void _onPlaying(bool v) {
    playing = v;
    changed();
    _playingChanges.add(v);
    if (v) {
      track(playing: true);
      discord();
    } else {
      saveProgress();
    }
  }

  void _onBuffering(bool v) {
    buffering = v;
    changed();
    _bufferingChanges.add(v);
  }

  void _onPosition(Duration p) {
    if (reopening) return;
    final target = seekTarget;
    if (target != null) {
      // mpv reports the old spot for a moment after a seek; keep the bar on the target
      final landed = (p - target).abs() < const Duration(milliseconds: 1500);
      if (!landed && clock.now().difference(seekAt) < const Duration(seconds: 15)) return;
      seekTarget = null;
      position.value = p; // land the bar right away
      discord(); // (Discord's bar too)
    }
    _positions.add(p);
    if (_disposed) return;
    // mpv reports the position every frame; the bar only needs a few updates a second,
    // and each update rebuilds it
    if ((p - position.value).abs() >= const Duration(milliseconds: 200)) position.value = p;
    checkUpNext(p);
    checkSegment(p);
    if (clock.now().difference(savedAt) > const Duration(seconds: 10)) saveProgress();
    if (!started && !buffering && p > Duration.zero) {
      started = true;
      changed();
      discord();
      _firstFrames.add(null);
      // (where it played from, for picking it up again)
      final pick = this.pick, ep = this.ep;
      if (pick != null) LastSource.remember(media, pick.stream, season: ep?.season, episode: ep?.number);
    }
  }

  void _onCompleted(bool done) {
    if (done) _ends.add(null);
    // (the position stops moving at the end: the card for the end is looked for here)
    atEnd = done;
    if (done) checkUpNext(position.value);
  }

  void _onTracks(pz.Tracks t) {
    final audio = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
    audioTracks = audio;
    changed();
    audioByLanguage(audio);
    // after every load (a reopen for a seek, a quality or server switch), make sure the
    // subtitle you picked is the one showing
    // (on Media3 always: it turns a file's default track on by itself, also with subtitles off)
    if (subPath != null || embeddedSid != null || media3) {
      subCheckTimer?.cancel();
      subCheckTimer = Timer(const Duration(milliseconds: 700), () => checkSubs('tracks changed'));
    }
  }

  /// Lets go of the engine, and stops listening to it. The page calls it from its own dispose,
  /// where it let go of it before.
  @override
  void dispose() {
    _disposed = true;
    for (final s in _engineSubs) {
      unawaited(s.cancel());
    }
    subCheckTimer?.cancel();
    sync.dispose();
    recovery.dispose();
    for (final c in [_positions, _bufferingChanges, _playingChanges, _firstFrames, _ends]) {
      unawaited(c.close());
    }
    player.dispose();
    DiscordStatus.video.hide(this);
    position.dispose();
    duration.dispose();
    buffered.dispose();
    super.dispose();
  }
}
