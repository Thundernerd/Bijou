// mpv can't seek fMP4, so far seeks reopen a playlist trimmed at the target. Everything the page sees
// is film time; only values read straight from mpv's properties are in the opened file's time
// ([StreamOpener.fileStart]).
import 'dart:async';
import 'dart:convert';

import '../../core/logs/sub_log.dart';
import '../../data/app_settings.dart';
import '../../data/playback/decode_check.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/sources.dart';
import '../../mpv/mpv.dart' as pz;

enum OpenEngine {
  /// One quality at a time (a master narrowed to it), DASH via the relay, fMP4 seeked by reopening.
  mpv,

  /// Takes a whole master and picks sizes as it plays; plays DASH and seeks every HLS itself.
  media3,

  tv,

  /// Media3 handed the video to mpv: DASH as Media3 had it, HLS as on mpv.
  media3OnMpv;

  bool get playsDash => this != mpv;

  bool get choosesSizes => this == media3 || this == tv;
}

typedef StreamEntry = ({List<StreamVariant> files, int? file, String url, bool relayDash, bool direct});

abstract final class VariantChoice {
  static bool isDash(String url) {
    final u = Uri.tryParse(url);
    return u != null && (u.scheme == 'http' || u.scheme == 'https') && u.path.toLowerCase().endsWith('.mpd');
  }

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
      // (a 1920x800 film is "1080p": see StreamVariant.lines)
      if (l <= h && (best == null || l > variants[best].lines)) best = i;
      if (smallest == null || l < variants[smallest].lines) smallest = i;
    }
    return best ?? smallest;
  }

  /// mpv can't switch quality as it plays: the best at or below 1080p, else the smallest.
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

  static StreamVariant highest(List<StreamVariant> variants) => variants.firstWhere((v) => !v.decoderDoubt, orElse: () => variants.first);

  static int? stepDown(List<StreamVariant> variants, int? playing, {int? failedLines}) {
    if (variants.length < 2) return null;
    final v = playing;
    final now = failedLines != null && failedLines > 0 ? failedLines : (v != null && v < variants.length ? variants[v].lines : 0);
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

  static StreamEntry entry(StreamSource src, OpenEngine engine, {required String want}) {
    final files = [for (final q in src.qualities) StreamVariant(url: q.url, name: q.label)];
    final hd = files.indexWhere((v) => v.label == '1080p');
    final own = src.playsUrlFirst ? files.indexWhere((v) => v.url == src.url) : -1;
    final file = files.isEmpty ? null : (preferred(files, want) ?? (own >= 0 ? own : (hd >= 0 ? hd : 0)));
    final url = file == null ? src.url : files[file].url;
    // mpv has no libmpv DASH demuxer; StreamProxy converts SegmentTemplate MPDs into fMP4 HLS.
    final relayDash = !engine.playsDash && isDash(url);
    return (files: files, file: file, url: url, relayDash: relayDash, direct: !src.hls && !relayDash);
  }

  /// mpv is never handed a master with several qualities: FFmpeg probes every one (and their audio
  /// and subtitles) before it plays a frame.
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

  static int handOver(List<StreamVariant> variants, {required String want}) => (want == 'best' ? null : preferred(variants, want)) ?? mpvStart(variants);

  static ({String url, bool direct}) picked(int? i, List<StreamVariant> variants, {required StreamSource src, required OpenEngine engine}) {
    final url = i != null
        ? variants[i].url
        : (src.hls && !engine.choosesSizes && variants.isNotEmpty ? StreamProxy.narrow(src.url, highest(variants).url) : src.url);
    return (url: url, direct: !src.hls && !(!engine.playsDash && isDash(url)));
  }
}

abstract interface class StreamHost {
  bool get alive;

  int get loadId;

  bool isCurrent(StreamSource src);

  bool get playing;

  Duration get position;

  void hold(Duration at);

  void changed();

  void veil(bool on);

  Future<void> prepare();

  Future<void> load(pz.Media media, {bool play = true, Duration timelineOffset = Duration.zero});
}

class StreamOpener {
  StreamOpener(this._player, {required OpenEngine Function() engine, StreamProxy? proxy, String Function()? want})
      : _engine = engine,
        _proxy = proxy ?? StreamProxy.instance,
        _want = want ?? (() => AppSettings.preferredQuality.value);

  final pz.Player _player;
  final OpenEngine Function() _engine;
  final StreamProxy _proxy;
  final String Function() _want;

  late StreamHost host;

  StreamSource? _src;
  List<StreamVariant> _variants = const [];
  int? _variant;
  String _playUrl = '';
  pz.Media? _last;
  int _seq = 0;
  int _seekSeq = 0;
  Timer? _reopenTimer;

  // mpv can't seek fMP4 servers; they reopen a playlist trimmed at the target, starting [_offset] s in.
  bool _fragmented = false;
  String? _timeline;
  double _offset = 0;

  // Counted, not a flag: overlapping reopens from a run of skips would otherwise clear each other's state.
  int _reopens = 0;

  List<StreamVariant> get variants => _variants;

  int? get variant => _variant;

  String get playUrl => _playUrl;

  pz.Media? get lastOpened => _last;

  int get openSeq => _seq;

  bool get reopening => _reopens > 0;

  bool get seeksByReopening => _fragmented;

  bool get recoversByItself => _timeline != null && _player.state.duration == Duration.zero;

  /// In seconds; for values read straight from mpv's properties, which are in the opened file's time.
  double get fileStart => _offset;

  Duration filmDuration(Duration engine) => engine + _offsetDur;

  Duration get _offsetDur => Duration(milliseconds: (_offset * 1000).round());

  int? stepDownTarget({int? failedLines}) => VariantChoice.stepDown(_variants, _variant, failedLines: failedLines);

  void dispose() => _reopenTimer?.cancel();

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
      // a torrent can keep the player waiting on pieces still arriving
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
    // mpv can't switch quality on its own, so "Auto" would always take the 4K stream.
    final listed = src.qualities.isNotEmpty ? entry.files : await _proxy.variants(entry.url).catchError((Object _) => const <StreamVariant>[]);
    if (!host.alive || _playUrl != entry.url) return;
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

  void seek(Duration t) {
    // (the relay drops pieces requested before this seek)
    _proxy.seeked();
    if (!_fragmented) {
      _player.seek(t);
      return;
    }
    _reopenTimer?.cancel();
    final seq = ++_seekSeq;
    _cached(t).then((hit) {
      if (!host.alive || seq != _seekSeq) return;
      if (hit) {
        SubLog.line('  in cache: seek without reopening');
        _player.seek(t);
        return;
      }
      // held arrow keys and quick clicks settle into one reopen
      _reopenTimer = Timer(const Duration(milliseconds: 220), () => _reopenAt(t));
    });
  }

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

  Future<void> handedToMpv({void Function()? onReopen}) async {
    final src = _src;
    if (src == null || !host.isCurrent(src) || !src.hls) return;
    final url = _playUrl;
    if (src.qualities.isEmpty && _variant == null && _variants.isNotEmpty && url == src.url) return _narrowForMpv(src, onReopen);
    unawaited(_proxy.fragmentedStart(url, 0).then((start) {
      if (host.alive && url == _playUrl && start != null) _fragmented = true;
    }, onError: (Object _) {}));
  }

  /// mpv is never handed a master with several qualities (see [VariantChoice.start]).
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
      final into = Duration(milliseconds: ((secs - start) * 1000).round());
      await _load(pz.Media(url, start: frag ? (into > const Duration(milliseconds: 200) ? t : null) : t), play: play);
      if (tl != null) _watchTimeline(tl, seq);
    } catch (_) {
      if (host.alive) host.veil(false);
    } finally {
      if (counted) _reopens--;
    }
  }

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

  /// mpv caches up to ~3 min ahead; seeking there never touches the network, so fMP4 needs no reopen.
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
        // with a margin so mpv never falls back to a real seek
        if (now >= start && now <= end + 1 && at >= start + .5 && at <= end - 2) return true;
      }
    } catch (_) {}
    return false;
  }
}
