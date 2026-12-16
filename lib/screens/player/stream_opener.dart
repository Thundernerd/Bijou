// Opening a stream on the player, and moving about in it.
//
// Given a source and where to start, [StreamOpener] decides how the stream is opened (which of
// its qualities, whole or through the relay, a playlist trimmed at the resume point or not) and
// opens it. Seeks go through it too: a fragmented MP4 stream (fMP4) can't be seeked by mpv, so a
// far seek reopens a playlist trimmed at the target. A trimmed playlist begins somewhere into the
// film; the engine is told where ([pz.Player.open]'s `timelineOffset`), so every position, buffer
// and seek the page sees or sends is film time. Only what is read straight from mpv's own
// properties (the subtitle delay, chapter times, `time-pos`, the lines of its subtitle text) is
// in the opened file's time: [StreamOpener.fileStart] is where that file begins.
//
// The rules for which quality to start on are [VariantChoice], pure and table-tested.
import 'dart:async';
import 'dart:convert';

import '../../core/logs/sub_log.dart';
import '../../data/app_settings.dart';
import '../../data/playback/decode_check.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/sources.dart';
import '../../mpv/mpv.dart' as pz;

/// The engine a stream is opened on, as far as opening it goes.
enum OpenEngine {
  /// mpv: one quality at a time (a master narrowed to it), DASH converted by the relay, fMP4
  /// seeked by reopening a trimmed playlist.
  mpv,

  /// Media3 (Android): takes a whole master and chooses among its sizes as it plays, plays DASH
  /// itself, seeks every kind of HLS itself.
  media3,

  /// A TV's own player (an LG's, a Samsung's): as Media3.
  tv,

  /// Media3 handed the video to mpv (its plugin carries on with mpv): DASH as Media3 had it,
  /// HLS as on mpv.
  media3OnMpv;

  /// Plays an .mpd manifest itself (on mpv it goes through the relay, which converts it).
  bool get playsDash => this != mpv;

  /// Chooses among a master's sizes as it plays, and seeks HLS itself: nothing is narrowed,
  /// trimmed or reopened for it.
  bool get choosesSizes => this == media3 || this == tv;
}

/// What a source is opened from, before its qualities are read: one of the source's own files
/// when it lists them ([files], [file]), and whether it goes to the player as it is ([direct])
/// or through the relay ([relayDash]: an .mpd the relay converts for mpv).
typedef StreamEntry = ({List<StreamVariant> files, int? file, String url, bool relayDash, bool direct});

/// Which quality a stream starts on, and what address is opened for it. Pure: the preferred
/// quality (Settings > Playback) is passed in as [want] ('auto', 'best', or a height such as
/// '1080').
abstract final class VariantChoice {
  /// An HTTP(S) .mpd manifest.
  static bool isDash(String url) {
    final u = Uri.tryParse(url);
    return u != null && (u.scheme == 'http' || u.scheme == 'https') && u.path.toLowerCase().endsWith('.mpd');
  }

  /// The quality Settings > Playback > Preferred quality asks for, among [variants]: "Best"
  /// (the tallest, or the highest bitrate when no sizes are given), or a height (that, or the
  /// nearest below it, else the smallest). Null for Automatic, or with one quality or none.
  static int? preferred(List<StreamVariant> variants, String want) {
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

  /// The quality mpv starts a master on when nothing else says (it can't switch as it plays):
  /// the best at or below 1080p, else the smallest; a master that gives no sizes, its highest
  /// bitrate.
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

  /// The highest quality: the first, unless this device's decoders may not take it.
  static StreamVariant highest(List<StreamVariant> variants) => variants.firstWhere((v) => !v.decoderDoubt, orElse: () => variants.first);

  /// The quality to go to when the one playing ([playing]) is too big for this device's decoder:
  /// the best at or below 1080p, else the next smaller one. [failedLines]: how tall the refused
  /// picture was, when known (Auto). Null when there is nothing smaller, or the quality playing
  /// is no bigger than 1080p.
  static int? stepDown(List<StreamVariant> variants, int? playing, {int? failedLines}) {
    if (variants.length < 2) return null;
    final v = playing;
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

  /// Where [src] is opened from: with files of its own, the preferred one, else the one its
  /// address names (when it plays that first), else 1080p, else the first.
  static StreamEntry entry(StreamSource src, OpenEngine engine, {required String want}) {
    final files = [for (final q in src.qualities) StreamVariant(url: q.url, name: q.label)];
    final hd = files.indexWhere((v) => v.label == '1080p');
    final own = src.playsUrlFirst ? files.indexWhere((v) => v.url == src.url) : -1;
    final file = files.isEmpty ? null : (preferred(files, want) ?? (own >= 0 ? own : (hd >= 0 ? hd : 0)));
    final url = file == null ? src.url : files[file].url;
    // mpv on Android phones / desktops has no libmpv DASH demuxer ("Failed to recognize file
    // format."); HTTP(S) .mpd manifests go through StreamProxy, which converts SegmentTemplate
    // MPDs into fMP4 HLS.
    final relayDash = !engine.playsDash && isDash(url);
    return (files: files, file: file, url: url, relayDash: relayDash, direct: !src.hls && !relayDash);
  }

  /// Once the stream's qualities ([variants]) are read: the one to start on (null: the whole
  /// [entry] as it is) and the address opened for it.
  ///
  /// The preferred quality first, then the one the source's address names, then 1080p. "Best"
  /// on an engine that [OpenEngine.choosesSizes], with a master: the whole master (it goes as
  /// high as the line carries; pinned to the top size it could only stop to load on a slower
  /// line). mpv is never handed a master with several qualities: FFmpeg opens and probes every
  /// one of them and their sound and subtitles before it plays a frame. It plays one, picked
  /// here ([mpvStart] when nothing else says), from the master narrowed to it.
  static ({int? pick, String url}) start(List<StreamVariant> variants, {required StreamSource src, required String entry, required OpenEngine engine, required String want}) {
    final hd = variants.indexWhere((v) => v.label == '1080p');
    final own = src.playsUrlFirst ? variants.indexWhere((v) => v.url == src.url) : -1;
    final adaptive = engine.choosesSizes && src.qualities.isEmpty && want == 'best';
    var pick = adaptive ? null : (preferred(variants, want) ?? (own >= 0 ? own : (hd >= 0 ? hd : (src.qualities.isNotEmpty ? 0 : null))));
    final narrowed = pick == null && variants.isNotEmpty && !engine.choosesSizes;
    if (narrowed) pick = mpvStart(variants);
    final url = pick == null ? entry : (narrowed ? StreamProxy.narrow(entry, variants[pick].url) : variants[pick].url);
    return (pick: pick, url: url);
  }

  /// Media3 was playing a whole master (Auto) when it handed the video to mpv: the quality mpv
  /// goes on with. A size you chose is kept; "Best there is" starts where mpv starts by itself
  /// (this is the way out for a video Media3 could not play, not the place to ask the most of
  /// the device).
  static int handOver(List<StreamVariant> variants, {required String want}) => (want == 'best' ? null : preferred(variants, want)) ?? mpvStart(variants);

  /// A quality picked in the menu ([i]; null is Auto): the address opened, and whether it goes
  /// to the player as it is. Auto on mpv is the highest quality, as mpv took from a whole
  /// master, but opened by itself.
  static ({String url, bool direct}) picked(int? i, List<StreamVariant> variants, {required StreamSource src, required OpenEngine engine}) {
    final url = i != null
        ? variants[i].url
        : (src.hls && !engine.choosesSizes && variants.isNotEmpty ? StreamProxy.narrow(src.url, highest(variants).url) : src.url);
    // plain video files (addon links), or DASH the engine plays itself
    return (url: url, direct: !src.hls && !(!engine.playsDash && isDash(url)));
  }
}

/// What [StreamOpener] needs from the player it opens for (SourceRecovery, source_recovery.dart).
abstract interface class StreamHost {
  /// The screen is still up.
  bool get alive;

  /// The newest load of a film or episode: a reopen that began under an older one is dropped.
  int get loadId;

  /// [src] is still the source being played.
  bool isCurrent(StreamSource src);

  /// Playing (not paused): a reopen carries on the same way.
  bool get playing;

  /// Where the bar is, in film time.
  Duration get position;

  /// Keep the bar at [at] until the engine gets there.
  void hold(Duration at);

  /// The qualities, or the one picked, changed.
  void changed();

  /// Black over the picture while a reopen swaps streams, so it doesn't flicker.
  void veil(bool on);

  /// Ready the engine for a load (the subtitle file and its delay go in before the video does).
  Future<void> prepare();

  /// Hand [media] to the engine. [timelineOffset]: where the opened file begins in the film.
  Future<void> load(pz.Media media, {bool play = true, Duration timelineOffset = Duration.zero});
}

/// Opens a source on the player and moves about in it. See the top of this file.
class StreamOpener {
  StreamOpener(this._player, {required OpenEngine Function() engine, StreamProxy? proxy, String Function()? want})
      : _engine = engine,
        _proxy = proxy ?? StreamProxy.instance,
        _want = want ?? (() => AppSettings.preferredQuality.value);

  final pz.Player _player;
  final OpenEngine Function() _engine;
  final StreamProxy _proxy;
  final String Function() _want;

  /// Set by the player (PlayerController) before the first [open].
  late StreamHost host;

  StreamSource? _src;
  List<StreamVariant> _variants = const [];
  int? _variant;
  String _playUrl = '';
  pz.Media? _last;
  int _seq = 0;
  int _seekSeq = 0;
  Timer? _reopenTimer;

  // fMP4 servers can't be seeked by mpv; they reopen a playlist trimmed at the target instead,
  // which starts [_offset] seconds into the film.
  bool _fragmented = false;
  String? _timeline; // fMP4 played as a segment timeline (StreamProxy.timeline): seeks natively
  double _offset = 0;

  // Opens of the same video at another spot still on their way. Counted, not a flag: a run of
  // skips on an fMP4 stream could start a reopen while the one before was still opening, and the
  // first to finish cleared the flag for both (the bar and the black veil then went by a file
  // that was being replaced).
  int _reopens = 0;

  /// The renditions of the source playing; empty when it has just one.
  List<StreamVariant> get variants => _variants;

  /// Index into [variants]; null is Auto.
  int? get variant => _variant;

  /// The upstream playlist or file being played: the source, or one of its qualities.
  String get playUrl => _playUrl;

  /// What the engine was handed last (the sound is heard from it).
  pz.Media? get lastOpened => _last;

  /// The newest open: anything an older one started that answers late is ignored.
  int get openSeq => _seq;

  /// The same video is being opened again at another spot: what the engine reports is about the
  /// file being replaced.
  bool get reopening => _reopens > 0;

  /// Far seeks reopen a trimmed playlist (fMP4 on mpv).
  bool get seeksByReopening => _fragmented;

  /// The engine giving up now needs nothing from the screen: it is a segment timeline that
  /// would not open, and the stream goes back to trimmed playlists by itself.
  bool get recoversByItself => _timeline != null && _player.state.duration == Duration.zero;

  /// Where the opened file begins in the film, in seconds: for what is read straight from mpv's
  /// properties (they are in the file's time). Positions, the buffer and seeks are film time.
  double get fileStart => _offset;

  /// The film's length, from the length the engine gives (that of the file opened, which may
  /// be trimmed at its start).
  Duration filmDuration(Duration engine) => engine + _offsetDur;

  Duration get _offsetDur => Duration(milliseconds: (_offset * 1000).round());

  /// The quality to step down to when the one playing is too big for the decoder; see
  /// [VariantChoice.stepDown].
  int? stepDownTarget({int? failedLines}) => VariantChoice.stepDown(_variants, _variant, failedLines: failedLines);

  void dispose() => _reopenTimer?.cancel();

  /// Opens [src], at [at] when given (film time). [patient]: the player may wait on data still
  /// arriving (a torrent's pieces) for two minutes instead of one.
  ///
  /// The open's number ([openSeq]) is taken before this returns its future.
  Future<void> open(StreamSource src, {Duration? at, bool patient = false}) async {
    _reopenTimer?.cancel();
    final seq = ++_seq;
    _src = src;
    _offset = 0;
    _fragmented = false;
    _timeline = null;
    _playUrl = src.url;
    _variant = null;
    _variants = const [];
    host.changed();
    final want = _want();
    final engine = _engine();
    final entry = VariantChoice.entry(src, engine, want: want);
    if (entry.direct) {
      _variants = entry.files;
      _variant = entry.file;
      host.changed();
      _playUrl = entry.url;
      await host.prepare();
      // a torrent can make the player wait on pieces still arriving: let it wait (2 min)
      // instead of giving up on the stream at 60 s
      await _player.setProperty('network-timeout', patient ? '120' : '60');
      await _load(pz.Media(_playUrl, headers: src.headers, start: at));
      return;
    }
    _playUrl = entry.url;
    if (entry.relayDash && (src.headers.isNotEmpty || src.referrer.isNotEmpty || src.userAgent.isNotEmpty)) {
      _proxy.useHeaders(entry.url, {
        if (src.userAgent.isNotEmpty) 'User-Agent': src.userAgent,
        if (src.referrer.isNotEmpty) 'Referer': src.referrer,
        ...src.headers,
      });
    }
    // Read the server's qualities first so playback starts on the right one: 1080p when it's
    // there. (mpv can't switch quality on its own, so "Auto" would always take the 4K stream.)
    final listed = src.qualities.isNotEmpty ? entry.files : await _proxy.variants(entry.url).catchError((Object _) => const <StreamVariant>[]);
    if (!host.alive || _playUrl != entry.url) return;
    // (a quality bigger than 1080p that this device's decoders don't take is left out)
    final playable = await DecodeCheck.playable(listed);
    if (!host.alive || _playUrl != entry.url) return;
    final start = VariantChoice.start(playable, src: src, entry: entry.url, engine: engine, want: want);
    _variants = playable;
    _variant = start.pick;
    host.changed();
    final url0 = _playUrl = start.url;
    final (frag, tl) = await _probe(url0, engine);
    if (!host.alive || _playUrl != url0 || seq != _seq) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    if (tl != null) {
      await host.prepare();
      await _load(pz.Media(tl, start: at));
      _watchTimeline(tl, seq);
    } else if (at != null && frag) {
      // fMP4 can't start mid-way by seeking; open a playlist trimmed at that point
      final secs = at.inMilliseconds / 1000;
      final begins = await _proxy.fragmentedStart(url0, secs) ?? 0;
      final url = await _proxy.wrap(url0, from: secs);
      _reopens++;
      host.veil(true);
      _offset = begins;
      try {
        await host.prepare();
        await _load(pz.Media(url, start: at));
      } finally {
        _reopens--;
      }
    } else {
      final url = await _proxy.wrap(url0);
      await host.prepare();
      await _load(pz.Media(url, start: at));
    }
  }

  /// One seek to [t] (film time), handed to the engine: at once, unless the stream seeks by
  /// reopening and [t] is not in what mpv has cached; then a run of them settles into one
  /// reopen there.
  void seek(Duration t) {
    // (the relay carries on no piece the player asked for before this: it has moved on)
    _proxy.seeked();
    if (!_fragmented) {
      _player.seek(t);
      return;
    }
    _reopenTimer?.cancel();
    final seq = ++_seekSeq;
    _cached(t).then((hit) {
      if (!host.alive || seq != _seekSeq) return;
      // already downloaded: mpv jumps inside its cache, no reopen and no black screen
      if (hit) {
        SubLog.line('  in cache: seek without reopening');
        _player.seek(t);
        return;
      }
      // held arrow keys and quick clicks settle into one reopen
      _reopenTimer = Timer(const Duration(milliseconds: 220), () => _reopenAt(t));
    });
  }

  /// Opens what is playing again at [at], for a picture a seek left stuck that a second seek did
  /// not bring back: a new decoder. An fMP4 stream on mpv is reopened as for a far seek.
  Future<void> reopenHere(Duration at) async {
    final m = _last;
    if (!host.alive || m == null) return;
    if (_fragmented || _timeline != null) return _reopenAt(at);
    host.hold(at);
    _reopens++;
    try {
      await host.prepare();
      await _load(m.copyWith(start: at));
    } catch (_) {
    } finally {
      _reopens--;
    }
  }

  /// Plays quality [i] of [variants] (null: Auto) from where the bar is.
  Future<void> pickQuality(int? i) async {
    final src = _src;
    if (src == null || i == _variant) return;
    final at = host.position;
    _variant = i;
    host.changed();
    final engine = _engine();
    final p = VariantChoice.picked(i, _variants, src: src, engine: engine);
    _playUrl = p.url;
    if (p.direct) {
      // another file of the same episode: open it where we are
      host.hold(at);
      // (the file is whole: it begins at the film's start, whatever a trimmed playlist did)
      _offset = 0;
      await host.prepare();
      await _load(pz.Media(_playUrl, headers: src.headers, start: at), play: host.playing);
      return;
    }
    final url = _playUrl;
    final (frag, tl) = await _probe(url, engine);
    if (!host.alive || url != _playUrl) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    host.hold(at);
    await _reopenAt(at);
  }

  /// Media3 couldn't play this video and its plugin carried on with mpv, at the same spot; mpv
  /// seeks fMP4 streams by reopening them, as on the mpv engine. [onReopen]: a reopen has just
  /// begun (the newest load from there, numbered as [openSeq]).
  Future<void> handedToMpv({void Function()? onReopen}) async {
    final src = _src;
    if (src == null || !host.isCurrent(src) || !src.hls) return;
    final url = _playUrl;
    // Auto: Media3 was given the whole master, and its plugin carried on with mpv on it
    if (src.qualities.isEmpty && _variant == null && _variants.isNotEmpty && url == src.url) return _narrowForMpv(src, onReopen);
    unawaited(_proxy.fragmentedStart(url, 0).then((start) {
      if (host.alive && url == _playUrl && start != null) _fragmented = true;
    }, onError: (Object _) {}));
  }

  /// mpv is never handed a master with several qualities (see [VariantChoice.start]), so the
  /// master Media3 was playing is opened again here, where the video is, narrowed to one.
  Future<void> _narrowForMpv(StreamSource src, void Function()? onReopen) async {
    final pick = VariantChoice.handOver(_variants, want: _want());
    final at = host.position;
    final url = StreamProxy.narrow(src.url, _variants[pick].url);
    _variant = pick;
    host.changed();
    _playUrl = url;
    final (frag, tl) = await _probe(url, OpenEngine.media3OnMpv);
    if (!host.alive || url != _playUrl || !host.isCurrent(src)) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    host.hold(at);
    final reopen = _reopenAt(at);
    onReopen?.call();
    await reopen;
  }

  /// Whether [url] is fMP4 (seeked by reopening), and its segment timeline when it can be played
  /// as one. Not asked on an engine that seeks HLS itself.
  Future<(bool, String?)> _probe(String url, OpenEngine engine) async {
    final frag = !engine.choosesSizes && await _proxy.fragmentedStart(url, 0).then((s) => s != null, onError: (Object _) => false);
    final tl = frag ? await _proxy.timeline(url).catchError((Object _) => null) : null;
    return (frag, tl);
  }

  Future<void> _load(pz.Media m, {bool play = true}) {
    _last = m;
    return host.load(m, play: play, timelineOffset: _offsetDur);
  }

  Future<void> _reopenAt(Duration t) async {
    final src = _src;
    if (src == null) return;
    final from = _playUrl;
    final secs = t.inMilliseconds / 1000;
    final id = host.loadId;
    final seq = ++_seq;
    var counted = false;
    try {
      final frag = _fragmented;
      final tl = _timeline;
      final start = frag ? await _proxy.fragmentedStart(from, secs) ?? 0 : 0.0;
      final url = tl ?? (frag ? await _proxy.wrap(from, from: secs) : await _proxy.wrap(from));
      if (!host.alive || id != host.loadId || seq != _seq || !host.isCurrent(src) || from != _playUrl) return;
      final play = host.playing;
      _reopens++;
      counted = true;
      host.veil(true);
      SubLog.line('REOPEN at ${secs.toStringAsFixed(2)}s: playlist starts at ${start.toStringAsFixed(3)}s (was offset $_offset)${tl != null ? ' timeline' : ''}');
      _offset = start;
      await host.prepare();
      // the trimmed playlist begins at its segment's start; a short seek inside it lands exactly
      final into = Duration(milliseconds: ((secs - start) * 1000).round());
      await _load(pz.Media(url, start: frag ? (into > const Duration(milliseconds: 200) ? t : null) : t), play: play);
      if (tl != null) _watchTimeline(tl, seq);
    } catch (_) {
      if (host.alive) host.veil(false);
    } finally {
      if (counted) _reopens--;
    }
  }

  /// If mpv can't play the segment timeline (no length after a while, or an error before it
  /// starts), go back to reopening trimmed playlists.
  void _watchTimeline(String tl, int seq) {
    late final StreamSubscription<pz.PlayerError> errors;
    late final Timer timer;
    void check() {
      timer.cancel();
      errors.cancel();
      if (!host.alive || seq != _seq || _timeline != tl || _player.state.duration > Duration.zero) return;
      _timeline = null;
      _fragmented = true;
      _reopenAt(host.position);
    }

    timer = Timer(const Duration(seconds: 12), check);
    errors = _player.streams.error.listen((_) => check());
  }

  /// Whether [t] sits in the stretch mpv has cached around the playhead (up to ~3 min ahead,
  /// some behind). Seeking there never touches the network, so fMP4 streams don't need a reopen.
  /// (mpv's own properties: the opened file's time.)
  Future<bool> _cached(Duration t) async {
    if (reopening) return false;
    try {
      final state = json.decode(await _player.getProperty('demuxer-cache-state') ?? '') as Map;
      final now = double.parse(await _player.getProperty('time-pos') ?? '');
      final at = t.inMilliseconds / 1000 - _offset;
      for (final r in (state['seekable-ranges'] as List? ?? const []).cast<Map<dynamic, dynamic>>()) {
        final start = (r['start'] as num).toDouble();
        final end = (r['end'] as num).toDouble();
        // the range the playhead is in, with a margin so mpv never falls back to a real seek
        if (now >= start && now <= end + 1 && at >= start + .5 && at <= end - 2) return true;
      }
    } catch (_) {}
    return false;
  }
}
