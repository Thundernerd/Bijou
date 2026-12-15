import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../data/app_settings.dart';
import '../../data/anime/anilist.dart' show AnimeTarget;
import '../../data/playback/outside_play.dart';
import '../../data/playback/player_engine.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/badges.dart';
import '../../data/sources/debrid/debrid.dart';
import '../../data/sources/regions.dart';
import '../../data/sources/sources.dart';
import '../../data/sources/torrents.dart';
import '../../data/catalog/tmdb.dart' hide Video;
import '../../mpv/mpv.dart' as pz;
import 'player_page.dart' show PlayerEpisode;

/// What a player is doing, kept apart from how it is drawn: the engine and the video it has
/// open (how far in, how long, whether it is playing or loading, what went wrong). The page
/// ([PlayerPage]'s state) owns one for its whole life, listens to it, and draws from it; its
/// focus, menus, animations and dialogs stay with the page.
///
/// Anything here that changes what the page shows says so with [notifyListeners], and the
/// page rebuilds. The page may also set these fields itself inside its own setState, as it did
/// when they were its own: either way the next frame shows them.
///
/// Moved out of player_page.dart a piece at a time; what is still there reads and writes these
/// fields through the page's `_c`.
class PlayerController extends ChangeNotifier {
  PlayerController({
    required this.fullScreen,
    required this.media,
    PlayerEpisode? episode,
    this.anime,
    this.pick,
    this.server,
  }) : ep = episode;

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
  /// first time it is asked for, as the page's own was.
  late final player = pz.Player(useExoPlayer: PlayerEngine.forFullScreen && fullScreen);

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
  /// next episode comes from the same addon, the same release when it can.
  AddonPick? pick;

  /// The title's own language, as TMDB writes it ('en'): the sources' country tags and the
  /// servers in your language (Settings > Playback) go by it.
  String? ownLanguage;

  List<StreamSource> sources = [];
  bool loadingSources = true; // still looking for the first server that plays
  int source = 1; // index into [sources]
  List<StreamVariant> variants = const []; // renditions of the current server; empty = just one
  int? variant; // index into [variants]; null = Auto
  String playUrl = ''; // upstream playlist being played: the source, or one of its variants
  pz.Media? lastOpened; // what the player opened last (the sound is heard from it)

  Duration? resumeAt; // where this film or episode was left last time
  Duration? resumeOverride; // switching source mid-video: carry on from here

  String? torrent; // info hash of the torrent playing (through our engine)
  String? torrentNote; // "12 peers · 4.1 MB/s", under the spinner while it loads
  String? loadNote; // "Getting it from Real-Debrid…"
  Timer? torrentTimer;

  /// The newest load ([PlayerPage]'s `_loadAndPlay`): anything an older one started that
  /// answers late is dropped.
  int loadId = 0;
  int openSeq = 0; // the newest open; an older one that finishes late is ignored

  // fMP4 servers can't be seeked by mpv; they reopen a playlist trimmed at the target instead,
  // and everything mpv reports is shifted by where that playlist starts.
  bool fragmented = false;

  String? timeline; // fMP4 played as a segment timeline (StreamProxy.timeline): seeks natively
  double offset = 0;
  // Opens of the same video at another spot still on their way. Counted, not a flag: a run of
  // skips on an fMP4 stream could start a reopen while the one before was still opening, and the
  // first to finish cleared the flag for both (the bar and the black veil then went by a file
  // that was being replaced).
  int reopens = 0;

  Duration? seekTarget; // where the bar stays until the player catches up
  DateTime seekAt = DateTime.now();
  int seekSeq = 0;

  // ── "Autoplay the best source" (Settings → Playback) ──
  // It never plays anything by itself. You pick the first source; the Next episode button (the
  // Up next card too) then plays the best match for the next one, by your autoplay order.

  bool bestPicked = false; // what's playing was chosen for you (by Next), not picked by hand
  List<AddonPick> bestRest = const []; // the next best ones, should it not play
  int bestTries = 0;

  /// Next was pressed for the episode about to load. The page's `_loadAndPlay` takes it and
  /// clears it.
  bool nextPressed = false;

  String? swapFetchedFor; // the episode whose other streams were looked up for a swap

  /// What's playing, for the Sources menu: your own server, or the picked addon.
  ({String name, String? note})? get playingFrom => switch ((server, pick?.stream)) {
    (final s?, _) => (name: s.label, note: s.note),
    (_, final s?) => (name: s.addon.name, note: [?s.source, ?s.hdr, ?s.sizeLabel, if (s.cached) 'cached'].join(' · ')),
    _ => null,
  };

  void holdAt(Duration t) {
    seekTarget = t;
    seekAt = DateTime.now();
    position.value = t;
  }

  /// Whether [t] sits in the stretch mpv has cached around the playhead (up to ~3 min ahead,
  /// some behind). Seeking there never touches the network, so fMP4 streams don't need a reopen.
  Future<bool> cached(Duration t) async {
    final mpv = player;
    if (reopening) return false;
    try {
      final state = json.decode(await mpv.getProperty('demuxer-cache-state') ?? '');
      final now = double.parse(await mpv.getProperty('time-pos') ?? '');
      final at = t.inMilliseconds / 1000 - offset;
      for (final r in (state['seekable-ranges'] as List? ?? const [])) {
        final start = (r['start'] as num).toDouble();
        final end = (r['end'] as num).toDouble();
        // the range the playhead is in, with a margin so mpv never falls back to a real seek
        if (now >= start && now <= end + 1 && at >= start + .5 && at <= end - 2) return true;
      }
    } catch (_) {}
    return false;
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

  /// The highest quality: the first, unless this device's decoders may not take it.
  StreamVariant get highest => variants.firstWhere((v) => !v.decoderDoubt, orElse: () => variants.first);

  /// The quality Settings > Playback > Preferred quality asks for among [variants]: Best there is
  /// (the tallest, or the highest bitrate when no sizes are given), or a height (that, or the
  /// tallest below it; none below: the smallest). Null: Automatic, or nothing to choose from.
  static int? preferredPick(List<StreamVariant> variants) {
    final want = AppSettings.preferredQuality.value;
    if (want == 'auto' || variants.length < 2) return null;
    final sized = [for (var i = 0; i < variants.length; i++) if (variants[i].lines > 0) i];
    if (want == 'best') {
      if (sized.isEmpty) {
        var top = 0;
        for (var i = 1; i < variants.length; i++) {
          if (variants[i].bandwidth > variants[top].bandwidth) top = i;
        }
        return top;
      }
      return sized.reduce((a, b) => variants[b].lines > variants[a].lines || (variants[b].lines == variants[a].lines && variants[b].bandwidth > variants[a].bandwidth) ? b : a);
    }
    final h = int.tryParse(want);
    if (h == null || sized.isEmpty) return null;
    int? best, smallest;
    for (final i in sized) {
      final l = variants[i].lines;
      // (a 1920x800 film is "1080p": its width says so, see StreamVariant.lines)
      if (l <= h && (best == null || l > variants[best].lines)) best = i;
      if (smallest == null || l < variants[smallest].lines) smallest = i;
    }
    return best ?? smallest;
  }

  /// Where mpv starts on a master that has no 1080p (it is never given the whole master): the
  /// best at or below 1080p, else the smallest; a master that gives no sizes, its highest
  /// bitrate (what mpv took from the whole master).
  static int mpvStart(List<StreamVariant> variants) {
    int? best, smallest;
    for (var i = 0; i < variants.length; i++) {
      final l = variants[i].lines;
      if (l <= 0) continue;
      if (l <= 1080 && (best == null || l > variants[best].lines)) best = i;
      if (smallest == null || l < variants[smallest].lines) smallest = i;
    }
    if (best != null) return best;
    if (smallest != null) return smallest;
    var top = 0;
    for (var i = 1; i < variants.length; i++) {
      if (variants[i].bandwidth > variants[top].bandwidth) top = i;
    }
    return top;
  }

  /// The quality to go to when the one playing is too big for this device's decoder: the best at
  /// or below 1080p, else the next smaller one. [failedLines]: how tall the refused picture was,
  /// when known (Auto). Null when there is nothing smaller, or the quality playing is no bigger
  /// than 1080p.
  int? stepDownTarget({int? failedLines}) {
    if (variants.length < 2) return null;
    final v = variant;
    final now = failedLines != null && failedLines > 0 ? failedLines : (v != null && v < variants.length ? variants[v].lines : 0);
    // (Auto, or a size not said: anything up to 1080p is smaller than what was refused)
    final top = now > 0 ? now : 100000;
    if (top <= 1080) return null;
    int? best, next;
    for (var i = 0; i < variants.length; i++) {
      final l = variants[i].lines;
      if (l <= 0 || l >= top || i == v) continue;
      if (l <= 1080 && (best == null || l > variants[best].lines)) best = i;
      if (next == null || l > variants[next].lines) next = i;
    }
    return best ?? next;
  }

  /// Everything plays through the local relay, which sends each host the headers it expects.
  static bool isDashUrl(String url) {
    final u = Uri.tryParse(url);
    return u != null && (u.scheme == 'http' || u.scheme == 'https') && u.path.toLowerCase().endsWith('.mpd');
  }

  /// Your addons' streams for [ep] in the order to try them: your autoplay order from Settings,
  /// or best first without one ([Addons.best]). Without the ones that would have to ask first:
  /// a torrent goes through your debrid service, or peer to peer once you've allowed that.
  /// Among equals, [like]'s release.
  Future<List<AddonPick>> findBest(PlayerEpisode? ep, {AddonPick? like}) async {
    try {
      final t = like != null
          ? await Addons.episodeOf(like.target, ep?.season, ep?.number)
          : await Addons.target(media, season: ep?.season, episode: ep?.number, anime: anime?.anime);
      final p2p = !AppSettings.disableTorrentDebrid.value && AppSettings.p2pStreaming.value;
      final list = await Addons.best(t, where: (s) => !s.torrent || (!AppSettings.disableTorrentDebrid.value && (Debrid.active || p2p)));
      final group = like?.stream.bingeGroup;
      if (group != null && list.isNotEmpty) {
        final same = list.takeWhile((s) => s.rank == list.first.rank).where((s) => s.bingeGroup == group).firstOrNull;
        if (same != null) {
          list
            ..remove(same)
            ..insert(0, same);
        }
      }
      // Settings > Playback > Audio language, servers in it first: the streams that say they're
      // in it lead, each in the order above (for a title not in that language already)
      final want = AppSettings.audioLanguage.value;
      if (want.isNotEmpty && AppSettings.audioServers.value && !sameLanguage(ownLanguage, want)) {
        final inIt = [for (final s in list) if (s.languages.any((l) => sameLanguage(l, want))) s];
        if (inIt.isNotEmpty && inIt.length < list.length) {
          list
            ..removeWhere(inIt.contains)
            ..insertAll(0, inIt);
        }
      }
      return [for (final s in list) AddonPick(s, t)];
    } catch (_) {
      return const [];
    }
  }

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

  bool get autoBest => bestPicked && AppSettings.autoplayBest.value;

  /// Media3 seeks every kind of HLS stream itself, so nothing is trimmed or reopened for it
  /// (until it hands a video to mpv: the page's `_handedToMpv`). An LG TV's player does too.
  bool get nativeHlsSeek => notMpv && !player.mpvCore;

  bool get reopening => reopens > 0;

  Duration get offsetDur => Duration(milliseconds: (offset * 1000).round());


  /// Lets go of the engine. The page calls it from its own dispose, where it let go of it before.
  @override
  void dispose() {
    _disposed = true;
    player.dispose();
    position.dispose();
    duration.dispose();
    buffered.dispose();
    super.dispose();
  }
}
