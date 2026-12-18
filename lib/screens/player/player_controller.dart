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
import 'engine_settings.dart';
import 'source_recovery.dart';
import 'stream_opener.dart';
import 'player_page.dart' show PlayerEpisode;
import 'subtitle_sync.dart';
import 'subtitle_sync_panel.dart' show SyncCue;

/// Playback state and its rules, apart from drawing: the page owns one for its life and rebuilds on [notifyListeners].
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

  late final SubtitleSync sync;

  final pz.Player? _engine;

  final PlayerEpisode? _opened;

  final Media media;
  final AnimeTarget? anime;

  /// Progress goes back to it instead of the history.
  final OutsidePlayback? server;

  /// On an Android TV the full-screen player is where Media3 plays (PlayerEngine.forFullScreen) unless Settings says mpv.
  final bool fullScreen;

  bool _disposed = false;

  bool get disposed => _disposed;

  void changed() {
    if (!_disposed) notifyListeners();
  }

  late final pz.Player player = _engine ?? pz.Player(useExoPlayer: PlayerEngine.forFullScreen && fullScreen);

  /// Subtitles, seeking and the picture go through what both Media3 and its mpv fallback understand, never mpv's commands.
  late final bool media3 = player.playerType == 'exoplayer';

  late final bool tvPlayer = player.playerType == 'webos' || player.playerType == 'tizen';

  /// Subtitle files go through the player's interface and HLS is seeked by the engine; mpv-only menus are hidden.
  late final bool notMpv = media3 || tvPlayer;

  late final EngineSettings engineSettings = EngineSettings(player);

  /// Updated a few times a second (each change rebuilds the bar), holding on a seek's target until the player gets there.
  final position = ValueNotifier(Duration.zero);
  final duration = ValueNotifier(Duration.zero);

  final buffered = ValueNotifier(Duration.zero);

  bool playing = false;
  bool buffering = true;

  bool started = false;

  String? error;

  int videoW = 0, videoH = 0;

  PlayerEpisode? ep;

  /// An addon pick plays as is (no server search); the next episode comes from the same addon, same release if possible.
  AddonPick? get pick => queue.current;

  /// As TMDB writes it ('en'); source country tags and same-language servers go by it.
  String? ownLanguage;

  List<StreamSource> sources = [];
  bool loadingSources = true;
  int source = 1; // index into [sources]

  late final stream = StreamOpener(
    player,
    engine: () => !notMpv ? OpenEngine.mpv : (tvPlayer ? OpenEngine.tv : (player.mpvCore ? OpenEngine.media3OnMpv : OpenEngine.media3)),
  );
  List<StreamVariant> get variants => stream.variants; // renditions of the current server; empty = just one
  int? get variant => stream.variant; // index into [variants]; null = Auto
  String get playUrl => stream.playUrl; // upstream playlist being played: the source, or one of its variants
  pz.Media? get lastOpened => stream.lastOpened; // what the player opened last (the sound is heard from it)

  Duration? resumeAt;
  Duration? resumeOverride; // switching source mid-video: carry on from here

  String? torrent; // info hash of the torrent playing (through our engine)
  String? torrentNote;
  String? loadNote;
  Timer? torrentTimer;

  /// Anything an older load answers late with is dropped.
  int loadId = 0;
  int get openSeq => stream.openSeq; // the newest open; an older one that finishes late is ignored

  Duration? seekTarget; // where the bar stays until the player catches up
  DateTime seekAt = clock.now();

  // Autoplay never plays anything by itself: you pick the first source, then Next plays the best match for the next
  // episode by your autoplay order.

  late final SourceQueue queue;

  late final SourceRecovery recovery;

  /// Returns the new load's id and whether Next asked for it (SourceQueue.takeNextPress, consumed here).
  ({int id, bool viaNext}) startLoad() {
    final id = ++loadId;
    final ep = this.ep;
    final viaNext = queue.takeNextPress(); // only this load: an episode picked in the list isn't "next"
    stayAtEnd();
    final saved = server != null ? null : WatchProgress.find(media);
    resumeAt = resumeOverride ??
        (saved != null && saved.season == ep?.season && saved.episode == ep?.number && saved.fraction < WatchProgress.finishedAt ? saved.position : null);
    resumeOverride = null;
    // Carrying on with this film or episode: the subtitle and timing you had beat Settings.
    final sameEp = saved != null && saved.season == ep?.season && saved.episode == ep?.number;
    final restore = restoreSub = sameEp ? saved.subtitle : null;
    double? timed;
    if (restore != null && restore['off'] != true) {
      subOffset = saved!.subDelay;
      // timed by the automatic sync, not by you: it may be timed again (another source, a later spot)
      if (restore['autoSync'] == true) timed = subOffset;
    }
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

  bool current(int id) => !_disposed && id == loadId;

  ({String title, String why, String hint})? failure;

  /// Anything that clears or replaces [error] takes it down too.
  ({String title, String why, String hint})? get failureNow {
    final f = failure;
    return f != null && error == PlaybackFailure.line(f) ? f : null;
  }

  void note(String? line) {
    loadNote = line;
    changed();
  }

  void failed(String why) {
    loadingSources = false;
    loadNote = null;
    error = why;
    changed();
  }

  /// [stopped]: the player gave the video up (not so for a picture lost while the sound plays on).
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

  void found(StreamSource src) {
    sources = [src];
    source = 0;
    loadingSources = false;
    loadNote = null;
    changed();
  }

  void clearError() {
    error = null;
    failure = null;
    changed();
  }

  ({String name, String? note})? get playingFrom => switch ((server, pick?.stream)) {
    (final s?, _) => (name: s.label, note: s.note),
    (_, final s?) => (name: s.addon.name, note: [?s.source, ?s.hdr, ?s.sizeLabel, if (s.cached) 'cached'].join(' · ')),
    _ => null,
  };

  void holdAt(Duration t) {
    stayAtEnd();
    seekTarget = t;
    seekAt = clock.now();
    position.value = t;
  }

  /// The picture's own size once showing: a server's label can promise more than it sends.
  String get nowQuality {
    if (videoW > 0) return qualityLabel(videoW, videoH);
    final v = variant;
    if (v != null && v < variants.length) return variants[v].label;
    if (variants.isNotEmpty) return variants.first.label; // Auto: mpv takes the best stream
    return sources.isEmpty ? '' : sources[source].quality;
  }

  bool get hasAuto => sources.isNotEmpty && sources[source].qualities.isEmpty && variants.length > 1;

  String get swapQuality {
    if (videoW > 0) return qualityLabel(videoW, videoH);
    return pick?.stream.quality ?? (sources.isEmpty ? '' : sources[source].quality);
  }

  List<SourceBadge> get nowBadges {
    final p = pick?.stream;
    if (p != null) return p.badges;
    final w = videoW;
    if (w <= 0) return const [];
    return Badges.of(w >= 3000 ? '2160p' : (w >= 1800 ? '1080p' : (w >= 1200 ? '720p' : '480p')));
  }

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

  List<pz.AudioTrack> audioTracks = const [];
  pz.AudioTrack? audioNow;

  /// Picked while watching; beats Settings' audio language for the rest of this sitting.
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
  List<SyncCue> cues = const [];
  bool subsLoading = true;
  List<sub.SubtitleTrack> addonSubs = const [];
  List<sub.SubtitleTrack> siteSubs = const []; // anime: the subtitle sites', by the episode's place on TMDB
  int? siteSubsFor;
  final subFailed = <String>{};
  final subCache = <String, String>{};

  Map<String, dynamic>? restoreSub;

  int subsPicked = -1;
  int subSeq = 0; // the newest pick; an older one that finishes late is dropped
  String? subRetried; // the subtitle file Media3 was handed a second time (never a third)
  int subLooks = 0;
  (String, String)? rePick; // a built-in subtitle to find again after Media3 handed over to mpv
  Timer? subCheckTimer;

  bool clearSubOffset() {
    if (subOffset == 0) return false;
    subOffset = 0;
    changed();
    return true;
  }

  void applySubDelay() {
    player.setProperty('sub-delay', (subOffset - stream.fileStart).toStringAsFixed(3));
  }

  void audioByLanguage(List<pz.AudioTrack> audio) {
    final want = audioWanted ?? AppSettings.audioLanguage.value;
    if (want.isEmpty || audio.length < 2 || audioSetFor == openSeq) return;
    final seq = openSeq;
    final match = audio.where((t) => audioName(t) == want).firstOrNull ??
        audio.where((t) => (t.title ?? '').toLowerCase().contains(want.toLowerCase())).firstOrNull;
    if (match == null) return;
    audioSetFor = seq;
    // After the file's starting track is reported, so the change isn't undone by it.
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

  /// All three prefixes are eight characters; the rest is the engine's own id.
  static bool isBuiltIn(String url) => url.startsWith('mpv-sid:') || url.startsWith('exo-sid:') || url.startsWith('lgs-sid:');

  /// Made for this very video, so it's in time and the automatic sync never touches it.
  static bool cameWithVideo(sub.SubtitleTrack? t) => t != null && (t.provider == 'Built in' || isBuiltIn(t.url));

  String get sidPrefix => tvPlayer ? 'lgs-sid:' : (media3 ? 'exo-sid:' : 'mpv-sid:');

  Future<String> writeSub(sub.SubtitleTrack track, String content, {bool second = false}) async {
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vyse_subs');
    await dir.create(recursive: true);
    final ext = content.trimLeft().startsWith('WEBVTT') ? 'vtt' : (content.contains('[Script Info]') ? 'ass' : 'srt');
    final lang = track.lang.split('-').first.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    final file = File('${dir.path}${Platform.pathSeparator}${track.url.hashCode.toUnsigned(32)}${lang.length >= 2 && lang.length <= 3 ? '.$lang' : ''}${second ? '.2' : ''}.$ext');
    await file.writeAsString(content);
    return file.path;
  }

  pz.SubtitleTrack subFile(String path) => pz.SubtitleTrack.uri(
    Uri.file(path).toString(),
    title: activeSubTrack?.language,
    language: RegExp(r'\.([a-z]{2,3})\.\w+$').firstMatch(path)?[1],
    isDefault: true,
  );

  List<sub.SubtitleTrack> withStreamSubs(List<sub.SubtitleTrack> tracks) {
    final own = sources.isEmpty || source >= sources.length ? const <sub.SubtitleTrack>[] : sources[source].subtitles;
    final rest = tracks.where((t) => !sub.fromStream(t));
    if (own.isEmpty && rest.length == tracks.length) return tracks;
    return [...own, ...rest];
  }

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
        if (sync.timedIt) 'autoSync': true,
      };
    }
    return subsChosen ? const {'off': true} : null;
  }

  /// A reload can leave another track on, or none; the picked file is put back.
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
        // mpv may still be loading it with the video: look again before adding a second copy.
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

  /// Media3 turns a file's default track on by itself, even with subtitles off.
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
      if (tracks.isEmpty && player.state.tracks.audio.isEmpty) return;
      final uri = Uri.file(path).toString();
      final name = path.split(Platform.pathSeparator).last;
      final ours = tracks.where((x) => x.isExternal && (x.uri == uri || (x.uri ?? '').endsWith(name))).firstOrNull;
      if (ours != null) {
        // An earlier file can still be attached, and Media3 may have put that one on.
        if (ours.id != onId) await player.selectSubtitleTrack(ours);
      } else if (why == 'after pick' || (buffering && subLooks < 8)) {
        // Media3 re-prepares with the file and still lists the old tracks: look again once it has had time, and keep looking
        // while it loads (handing it over again started yet another reload on slow TVs).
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

  static String secs(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(2)}s';

  DateTime savedAt = DateTime.fromMillisecondsSinceEpoch(0);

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

  void discord() {
    if (!DiscordStatus.here || _disposed || !started) return;
    final m = media, ep = this.ep, server = this.server != null;
    final at = ep == null ? null : SeasonLayouts.shown(m, ep.season, ep.number);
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
    final anime = this.anime;
    final n = ep?.number ?? (anime?.anime.isMovie == true ? 1 : null);
    if (anime != null && n != null && this.position.value.inMilliseconds >= d.inMilliseconds * WatchProgress.finishedAt) {
      TrackerHub.animeEpisodeFinished(anime.anime, n);
    }
    track();
  }

  final EpisodeSource? _episodes;

  late final EpisodeSource? store = server != null
      ? server!.episodes
      : _opened == null || !media.isTv
      ? null
      : _episodes ?? (anime != null ? AnimeEpisodes(anime!.anime) : ShowEpisodes(media));

  Episode? upNext;
  Episode? nextInfo;
  bool upNextDismissed = false;
  bool endDismissed = false;
  bool atEnd = false; // the episode has played to its end (the engine said so)
  bool upNextAtEnd = false; // the card on show is the one for the end, not the credits'
  List<Segment> segments = const []; // intro / recap / credits / preview from TheIntroDB
  Segment? segNow;
  final segDismissed = <Segment>{};

  /// -1 pauses at the end of this episode.
  int? sleepMinutes; // null: off

  bool get autoNext => AppSettings.autoNext.value && sleepMinutes != -1;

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

  /// Which skippable part is playing; show credits hand over to the Up next card instead.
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

  /// Never counts down before the end: the credits, and any scene after them, are the episode's too.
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

  /// Counts as watched (saved short of the watched point, 95% unless changed, it stayed in Continue watching). AniList hears here since it's only told at
  /// the finish; Trakt and Simkl hear from playback.
  void finishedOnMoving() {
    final ep = this.ep, d = duration.value, p = position.value;
    if (ep == null || !started || d <= Duration.zero) return;
    final lead = Duration(milliseconds: (d.inMilliseconds * .04).round().clamp(30000, 90000));
    final credits = segments.where((s) => s.kind == SegmentKind.credits && s.start > d * .5).lastOrNull;
    final inCredits = upNext != null || p >= (credits?.start ?? d - lead) || p.inMilliseconds >= d.inMilliseconds * WatchProgress.finishedAt;
    if (!inCredits) return;
    final server = this.server;
    if (server != null) {
      server.progress(d, d, paused: true);
      return;
    }
    WatchProgress.markEpisodes(media, [(season: ep.season, number: ep.number, name: ep.name, runtime: ep.runtime)], watched: true);
    final anime = this.anime;
    if (anime != null) TrackerHub.animeEpisodeFinished(anime.anime, ep.number);
  }

  void moveTo(PlayerEpisode to, {bool finished = false}) {
    saveProgress();
    if (finished) finishedOnMoving();
    ep = to;
    upNext = null;
    subOffset = 0;
    changed();
  }

  /// An anime opened without an episode list goes by its count instead.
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

  Future<PlayerEpisode?> episodeBefore() async {
    final store = this.store, ep = this.ep;
    if (store == null || ep == null) return null;
    return (await store.before(ep).catchError((Object _) => null))?.toPlayer();
  }

  void leave() {
    saveProgress(closing: true);
    if (server case final s?) unawaited(s.close()); // lets it save its place
    TrackerHub.playerClosed(this);
    torrentTimer?.cancel();
    if (torrent case final t?) unawaited(Torrents.release(t));
  }

  // Each stream below is told after the state it reports is set, and before the rules that follow from it run.

  final _engineSubs = <StreamSubscription<Object?>>[];
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _bufferingChanges = StreamController<bool>.broadcast(sync: true);
  final _playingChanges = StreamController<bool>.broadcast(sync: true);
  final _firstFrames = StreamController<void>.broadcast(sync: true);
  final _ends = StreamController<void>.broadcast(sync: true);

  /// None while a reopen swaps streams or while the bar holds on an unreached seek target (up to 15 s). Every report,
  /// not the bar's few a second: the subtitle sync follows it.
  Stream<Duration> get positions => _positions.stream;

  Stream<bool> get bufferingChanges => _bufferingChanges.stream;

  Stream<bool> get playingChanges => _playingChanges.stream;

  Stream<void> get firstFrames => _firstFrames.stream;

  /// Told before the Up next card for the end is looked for.
  Stream<void> get ends => _ends.stream;

  final _finishes = StreamController<void>.broadcast(sync: true);
  Timer? _finishTimer;

  /// How long an ended film or episode stays on screen before [finishes] closes it; a press in it keeps it open.
  static const finishGrace = Duration(seconds: 3);

  /// Played to its natural end with nothing carrying on (a film, the last episode, Auto next off, or the end's Up next
  /// card dismissed): the page saves the progress and goes back to where it was opened from. Not on an error, not while
  /// the end's Up next card counts down to the next episode, and not when "pause when this episode ends" is set.
  Stream<void> get finishes => _finishes.stream;

  /// A press, a seek or a new load while ended: the player stays open (a seek to the end you are still moving about in).
  void stayAtEnd() {
    _finishTimer?.cancel();
    _finishTimer = null;
  }

  /// The end's Up next card was dismissed: nothing carries on, so the ended player closes after all.
  void endCardDismissed() => _armFinish();

  /// At the very end (not a stream cut short), with the picture having shown and no error.
  bool get _endedHere {
    final d = duration.value;
    return atEnd && started && error == null && !reopening && d > Duration.zero && d - position.value <= const Duration(seconds: 60);
  }

  void _armFinish() {
    stayAtEnd();
    if (_disposed || upNextAtEnd || !_endedHere) return;
    _finishTimer = Timer(finishGrace, () {
      _finishTimer = null;
      if (!_disposed && !upNextAtEnd && _endedHere) _finishes.add(null);
    });
  }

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
      position.value = p;
      discord();
    }
    _positions.add(p);
    if (_disposed) return;
    // Each bar update rebuilds it; a few a second is enough.
    if ((p - position.value).abs() >= const Duration(milliseconds: 200)) position.value = p;
    checkUpNext(p);
    checkSegment(p);
    if (clock.now().difference(savedAt) > const Duration(seconds: 10)) saveProgress();
    if (!started && !buffering && p > Duration.zero) {
      started = true;
      changed();
      discord();
      _firstFrames.add(null);
      final pick = this.pick, ep = this.ep;
      if (pick != null) LastSource.remember(media, pick.stream, season: ep?.season, episode: ep?.number);
    }
  }

  void _onCompleted(bool done) {
    final pausesHere = sleepMinutes == -1; // (the page's sleep timer clears it as it hears of the end)
    if (done) _ends.add(null);
    // (the position stops moving at the end: the card for the end is looked for here)
    atEnd = done;
    if (done) checkUpNext(position.value);
    if (done && !pausesHere) {
      _armFinish();
    } else {
      stayAtEnd();
    }
  }

  void _onTracks(pz.Tracks t) {
    final audio = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
    audioTracks = audio;
    changed();
    audioByLanguage(audio);
    // After every load make sure the picked subtitle is showing; on Media3 always, since it turns default tracks on.
    if (subPath != null || embeddedSid != null || media3) {
      subCheckTimer?.cancel();
      subCheckTimer = Timer(const Duration(milliseconds: 700), () => checkSubs('tracks changed'));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final s in _engineSubs) {
      unawaited(s.cancel());
    }
    subCheckTimer?.cancel();
    stayAtEnd();
    sync.dispose();
    recovery.dispose();
    for (final c in [_positions, _bufferingChanges, _playingChanges, _firstFrames, _ends, _finishes]) {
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
