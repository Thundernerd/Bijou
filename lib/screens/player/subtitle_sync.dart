import 'dart:async';
import 'dart:math' as math;

import 'package:clock/clock.dart';

import '../../core/logs/sub_log.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../data/app_settings.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/subtitles/auto_sync.dart';
import '../../data/subtitles/mkv_subtitle_index.dart';
import '../../data/subtitles/sound_listener.dart';
import '../../data/subtitles/sound_sync.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../data/subtitles/sync_memory.dart';
import '../../mpv/mpv.dart' as pz;
import 'player_controller.dart';
import 'subtitle_sync_panel.dart' show SyncCue, parseCues;

typedef SubtitleIndexReader = Future<List<MkvSubtitleTrack>?> Function(String url, {Map<String, String> headers});

typedef SyncNews = ({String say, sub.SubtitleTrack? switchTo});

/// Never times a subtitle that came with the video, and never over a timing you set yourself.
class SubtitleSync {
  SubtitleSync(this._c, {required SoundListener ear, required SubtitleIndexReader readIndex})
      : _ear = ear,
        _readIndex = readIndex {
    _subs
      ..add(_c.positions.listen(_onPosition))
      ..add(_c.bufferingChanges.listen(_onBuffering))
      ..add(_c.player.secondaryLines.listen(_heard));
    AppSettings.autoSyncSubtitles.addListener(_settingChanged);
  }

  final PlayerController _c;
  final SoundListener _ear;
  final SubtitleIndexReader _readIndex;
  final _subs = <StreamSubscription<Object?>>[];
  final _news = StreamController<SyncNews>.broadcast(sync: true);

  List<Span>? _file;
  int _run = 0;
  SyncMap? _map;
  bool _said = false;
  String? _indexFor;
  AutoSync? _asItPlays;
  String? _sid;
  String? _sidUrl;
  int _looked = 0;
  bool _busy = false;
  String? _earFor;
  bool _earAtWork = false;
  String? _earGaveWayFor;
  Timer? _checkTimer;
  String _by = '';
  int _places = 0;
  double _agreed = 0;
  (double, double)? _doubt;
  String? _status;
  bool _done = false;
  double _before = 0;
  Timer? _probe;

  double? _autoOffset;
  String? _autoOffsetFor;

  double? get autoOffset => _autoOffset;

  String? get autoOffsetFor => _autoOffsetFor;

  /// Remembered with your progress as such, so it may be timed again next time.
  bool get timedIt => _autoOffset != null && _autoOffset == _c.subOffset;

  Stream<SyncNews> get news => _news.stream;

  bool get _gone => _c.disposed;

  void newLoad({double? timed, String? timedFor}) {
    _autoOffset = timed;
    _autoOffsetFor = timedFor;
    _stop();
  }

  void fileOn() {
    _start();
    if (SubLog.enabled) _probe ??= Timer.periodic(const Duration(seconds: 8), (_) => _syncProbe());
  }

  void fileOff() {
    _stop();
    _probe?.cancel();
  }

  /// A delay the automatic sync set for the previous file doesn't stay on this one (yours does).
  void leaveAlone() {
    _stop();
    final auto = _autoOffset;
    final its = auto != null && (_c.subOffset - auto).abs() < .01;
    _autoOffset = null;
    if (!its || _c.subOffset == 0 || _gone) return;
    SubLog.line('AUTO-SYNC leaves it alone: it came with the video (the ${_c.subOffset}s set for the file before is taken off)');
    _c.subOffset = 0;
    _c.changed();
    _c.applySubDelay();
  }

  /// The auto delay for the previous file is dropped: kept, it left an untimeable file sitting off,
  /// out of sight, until the player was reopened.
  void newFile(String url) {
    final auto = _autoOffset;
    if (_autoOffsetFor == url || auto == null || (_c.subOffset - auto).abs() >= .01 || _c.subOffset == 0) return;
    SubLog.line('  the ${_c.subOffset}s auto-sync set for the file before is taken off');
    _autoOffset = null;
    _c.subOffset = 0;
    _c.changed();
    _c.applySubDelay();
  }

  void secondTrackWanted() => _stopListening();

  void byHand(double seconds) {
    _stop();
    _autoOffset = null;
    _c.subOffset = seconds;
    _c.changed();
    _c.applySubDelay();
  }

  String get note {
    final on = AppSettings.autoSyncSubtitles.value;
    if (!on) return 'Lines them up with the video';
    if (PlayerController.cameWithVideo(_c.activeSubTrack)) return 'Not for built-in subtitles: they came timed for this video';
    if (_c.subPath == null) return 'Pick a subtitle and it is lined up with the video';
    if (_c.subOffset != 0 && _c.subOffset != _autoOffset && _map == null) return 'Your own timing comes first. Sync now to replace it';
    return _status ?? 'Lines them up with the video';
  }

  bool get canSyncNow =>
      AppSettings.autoSyncSubtitles.value &&
      _c.subPath != null &&
      _c.cues.isNotEmpty &&
      !PlayerController.cameWithVideo(_c.activeSubTrack) &&
      (_file == null || _done);

  bool get canUndo => _map != null;

  void syncNow() {
    if (!canSyncNow) return;
    SubLog.line('AUTO-SYNC now (asked for)');
    if (_key(_c.activeSubTrack) case final key?) SyncMemory.forget(key);
    _earGaveWayFor = null;
    _autoOffset = _c.subOffset;
    _autoOffsetFor = _c.activeSubTrack?.url;
    _start();
  }

  void undo() {
    final back = _before;
    SubLog.line('AUTO-SYNC undone: back to ${back}s');
    if (_key(_c.activeSubTrack) case final key?) SyncMemory.forget(key);
    _stop();
    _autoOffset = null;
    _say('Undone. Sync now to time it again', done: true);
    _c.subOffset = back;
    _c.changed();
    _c.applySubDelay();
  }

  void _settingChanged() {
    if (_gone) return;
    if (AppSettings.autoSyncSubtitles.value) {
      if (_file == null && _c.subPath != null && !PlayerController.cameWithVideo(_c.activeSubTrack)) {
        _autoOffset = _c.subOffset;
        _autoOffsetFor = _c.activeSubTrack?.url;
        _start();
      }
    } else {
      final auto = _autoOffset;
      final its = auto != null && (_c.subOffset - auto).abs() < .01;
      _stop();
      _autoOffset = null;
      if (its && _c.subOffset != 0) {
        _c.subOffset = 0;
        _c.applySubDelay();
      }
    }
    _c.changed();
  }

  void _say(String? s, {bool done = false}) {
    _status = s;
    _done = done;
    _c.changed();
  }

  void _start() {
    if (PlayerController.cameWithVideo(_c.activeSubTrack)) return leaveAlone();
    _stop();
    if (!AppSettings.autoSyncSubtitles.value || _c.subPath == null || _c.cues.isEmpty) return;
    if (_c.subOffset != 0 && _c.subOffset != _autoOffset) return;
    final file = _file = [for (final c in _c.cues) (c.start, c.end)];
    _said = false;
    _before = _c.subOffset;
    _say('Getting ready to time this file…');
    if (!_c.notMpv) {
      _asItPlays = AutoSync(file);
      _sidUrl = _c.playUrl;
      _looked = 0;
    }
    unawaited(arm());
  }

  void _stop() {
    _run++;
    _checkTimer?.cancel();
    _doubt = null;
    _file = null;
    _map = null;
    _indexFor = null;
    _ear.stop();
    _earFor = null;
    _status = null;
    _done = false;
    _stopListening();
  }

  void dispose() {
    _run++;
    AppSettings.autoSyncSubtitles.removeListener(_settingChanged);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _ear.stop();
    _checkTimer?.cancel();
    _probe?.cancel();
    unawaited(_news.close());
  }

  /// Plain before styled: ASS signs and songs blur the timing.
  sub.SubtitleTrack? _ref() {
    final want = _c.activeSubTrack?.lang;
    int rank(sub.SubtitleTrack t) =>
        (t.format == 'ass' ? 8 : 0) + (RegExp(r'\b(SDH|CC)\b').hasMatch(t.release) ? 4 : 0) + (t.lang == want ? 0 : (t.lang == 'en' ? 1 : 2));
    sub.SubtitleTrack? best;
    for (final t in _c.builtIn) {
      if (!t.url.startsWith('mpv-sid:') || t.release.contains('Forced')) continue;
      if (best == null || rank(t) < rank(best)) best = t;
    }
    return best;
  }

  Future<void> arm() async {
    final file = _file;
    if (file == null) return;
    final src = _c.source < _c.sources.length ? _c.sources[_c.source] : null;
    if (src != null && !src.hls && _c.playUrl.isNotEmpty && _indexFor != _c.playUrl) {
      _indexFor = _c.playUrl;
      unawaited(_fromIndex(_run, _c.playUrl, src.headers, file));
    }
    // a website's stream keeps no index (and rarely subtitles of its own): by ear
    if (src != null && src.hls) unawaited(_byEar());
    if (_asItPlays == null || _c.notMpv || _c.secondarySubTrack != null) return;
    final ref = _ref();
    if (ref == null) return;
    if (_sidUrl != _c.playUrl) {
      _asItPlays = AutoSync(file);
      _sidUrl = _c.playUrl;
      _looked = 0;
    }
    final sid = ref.url.substring('mpv-sid:'.length);
    if (sid == _sid && _c.player.state.track.secondarySubtitle?.id == sid) return;
    _sid = sid;
    if (_map == null) _say("Following the video's own subtitles as it plays…");
    SubLog.line('AUTO-SYNC listening to built-in #$sid (${ref.language}${ref.release.isEmpty ? '' : ' · ${ref.release}'}, ${ref.format})');
    try {
      await _c.player.setProperty('secondary-sub-visibility', 'no'); // first: it never shows
      await _c.player.setProperty('secondary-sub-delay', '0');
      if (_sid != sid) return;
      await _c.player.setProperty('secondary-sid', sid);
    } catch (e) {
      SubLog.line('  AUTO-SYNC could not put it on: $e');
    }
  }

  Future<void> _fromIndex(int run, String url, Map<String, String> headers, List<Span> file) async {
    if (_map == null) _say("Reading the video's own subtitles…");
    final tracks = await _readIndex(url, headers: headers);
    if (run != _run || _gone) return;
    // plain before styled: ASS signs and songs blur the timing
    final want = (_c.activeSubTrack?.lang ?? '').toLowerCase();
    bool same(String a, String b) => a.length >= 2 && b.length >= 2 && a.substring(0, 2) == b.substring(0, 2);
    int rank(MkvSubtitleTrack t) =>
        (t.codec.contains('ASS') || t.codec.contains('SSA') ? 8 : 0) +
        (t.hearingImpaired || RegExp(r'\b(SDH|CC)\b').hasMatch(t.name) ? 4 : 0) +
        (same(t.lang.toLowerCase(), want) ? 0 : (t.lang.toLowerCase().startsWith('en') ? 1 : 2));
    MkvSubtitleTrack? ref;
    for (final t in tracks ?? const <MkvSubtitleTrack>[]) {
      if (!t.text || t.forced || t.lines.length < 50) continue;
      if (ref == null || rank(t) < rank(ref)) ref = t;
    }
    if (ref == null) {
      SubLog.line('AUTO-SYNC no index of the video\'s own subtitles${tracks == null ? '' : ' (${tracks.length} subtitle tracks indexed)'}');
      return _byEar();
    }
    final end = math.max(ref.lines.last.$2, _c.duration.value.inMilliseconds / 1000);
    final v = await fitInBackground(ref.lines, file, [(0, end + 1)], whole: true);
    if (run != _run || _gone) return;
    SubLog.line('AUTO-SYNC from the index ($ref): ${v.kind.name}: ${v.why}');
    if (v.kind != AutoSyncKind.fits) {
      if (_sid != null) return _say("Following the video's own subtitles as it plays…");
      return _say("No clear match with the video's own subtitles. Try another file", done: true);
    }
    _stopListening();
    _follow(v.map!, by: "the video's own subtitles");
  }

  void _stopListening() {
    _asItPlays = null;
    final sid = _sid;
    _sid = null;
    if (sid != null && !_c.notMpv) unawaited(_c.player.setProperty('secondary-sid', 'no').catchError((Object _) {}));
  }

  /// Runs the matcher every 8 lines (every 40 after a couple of hundred), off the UI thread.
  void _heard((double, double) line) {
    final a = _asItPlays;
    if (a == null || _c.reopening) return;
    if (!AppSettings.autoSyncSubtitles.value) return _stop();
    a.line(line.$1 + _c.stream.fileStart, line.$2 + _c.stream.fileStart);
    final every = a.lineCount < AutoSync.maxLines ? 8 : 40;
    if (_busy || a.lineCount < minLines || a.lineCount - _looked < every) return;
    _looked = a.lineCount;
    _busy = true;
    final run = _run, heard = a.lineCount;
    fitInBackground(a.heard, a.file, a.played).then((v) {
      _busy = false;
      if (run != _run || _gone || _asItPlays != a) return;
      SubLog.line('AUTO-SYNC as it plays: ${v.kind.name}: ${v.why}');
      if (v.kind == AutoSyncKind.fits) return _follow(v.map!, by: "the video's own subtitles");
      if (heard >= AutoSync.maxLines && _map == null) {
        _stopListening();
        _say("No clear match with the video's own subtitles. Try another file", done: true);
      }
    }, onError: (Object e) {
      _busy = false;
      SubLog.line('AUTO-SYNC failed: $e');
      if (run == _run && _map == null) _say('Something went wrong timing it. Sync now to try again', done: true);
    });
  }

  /// Not for a torrent: the stretches would come from its peers, taking from the film's own download.
  Future<void> _byEar() async {
    final media = _c.lastOpened;
    if (_file == null || media == null || _earFor == media.uri || _map != null) return;
    _earFor = media.uri;
    final run = _run;
    for (var i = 0; i < 90 && (!_c.started || _c.duration.value <= Duration.zero || _c.reopening); i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (run != _run || _gone) return;
    }
    if (!_c.started || _map != null) return;
    if (!_c.notMpv && _ref() != null) return;
    final key = _key(_c.activeSubTrack);
    final remembered = key == null ? null : SyncMemory.recall(key);
    if (remembered != null) {
      SubLog.line('AUTO-SYNC remembered for this video and file: ${remembered.map}');
      return _follow(remembered.map, by: remembered.by, listened: _c.torrent == null && !_c.tvPlayer);
    }
    if (_c.torrent != null) {
      return _say("Not for this torrent: it has no subtitles of its own to go by, and listening would slow its download", done: true);
    }
    // (an LG TV has no second player to hear the film with: its one decoder is showing it)
    if (_c.tvPlayer) return _say("Not on this TV: its one player is busy showing the film", done: true);
    if (_earGaveWayFor == media.uri) return _say('Stopped while the film loaded. Sync now to try again', done: true);
    final lines = spokenLines([for (final c in _c.cues) (c.start, c.end, c.text)]);
    final ear = await _earSource(media);
    if (run != _run || _gone) return;
    if (tooHeavyToHear(lines: ear.tall, tv: PlatformDetector.isTV())) {
      SubLog.line('AUTO-SYNC by ear: not on a TV for a ${ear.tall}p stream with no smaller version (it would take from the film)');
      return _say('Not on a TV for a ${ear.tall}p stream with no smaller version: listening would slow the film', done: true);
    }
    final (:url, :headers, :offset) = (url: ear.url, headers: ear.headers, offset: ear.offset);
    final spots = listenAt(lines, _c.duration.value.inMilliseconds / 1000, _c.position.value.inMilliseconds / 1000);
    SubLog.line('AUTO-SYNC by ear: listening at ${spots.map((s) => '${s.round()}s').join(', ')}${ear.lighter == null ? '' : ' (to the ${ear.lighter} version)'}');
    final heard = <Heard>[];
    try {
      for (var k = 0; k < spots.length; k++) {
        _say('Listening to the dialogue (${k + 1} of ${spots.length})…');
        _earAtWork = true;
        final h = await _ear.hear(url, headers, spots[k] - offset);
        _earAtWork = false;
        if (_earGaveWayFor == media.uri) return;
        if (run != _run || _gone || _map != null) return;
        SubLog.line('  heard ${spots[k].round()}s: ${h == null ? 'nothing' : '${(h.speech.where((x) => x == 1).length / h.speech.length * 100).round()}% speech'}');
        if (h != null) heard.add(Heard(spots[k], h.speech));
        if (heard.length < 2 || (k != 1 && k != spots.length - 1)) continue;
        final v = await fitToSpeechInBackground(heard, lines);
        if (run != _run || _gone) return;
        SubLog.line('AUTO-SYNC by ear: ${v.kind.name}: ${v.why}');
        if (v.kind == AutoSyncKind.fits) return _follow(v.map!, by: 'the dialogue', places: heard.length, listened: true);
      }
      if (run == _run && !_gone && _map == null) {
        if (heard.isNotEmpty && await _tryOtherFiles(run, heard)) return;
        if (run != _run || _gone) return;
        _say(heard.isEmpty ? "Couldn't get the film's sound to listen to. Sync now to try again" : 'No clear match with the dialogue. Try another file', done: true);
      }
    } finally {
      _earAtWork = false;
      if (run == _run && !_gone) _ear.stop();
    }
  }

  void _onBuffering(bool v) {
    if (_gone) return;
    if (v && _earAtWork && _c.started && !_c.reopening && clock.now().difference(_c.seekAt) > const Duration(seconds: 3)) _earGivesWay();
  }

  /// Timing the subtitles is not worth a film that stutters.
  void _earGivesWay() {
    _earAtWork = false;
    _earGaveWayFor = _c.lastOpened?.uri;
    _ear.stop();
    SubLog.line('AUTO-SYNC by ear: the film stopped to load, so the listening stops for this video');
    if (_map == null) _say('Stopped while the film loaded. Sync now to try again', done: true);
  }

  /// The server without its size (every size of a stream is one release). Null until the length is known.
  String? _key(sub.SubtitleTrack? t) {
    final src = _c.sources.isEmpty || _c.source >= _c.sources.length ? null : _c.sources[_c.source];
    final length = _c.duration.value.inSeconds;
    if (t == null || src == null || length <= 0) return null;
    final m = _c.media;
    final server = src.server.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '');
    return '${m.isTv ? 'tv' : 'movie'}:${m.addonId ?? ''}:${m.id}:${_c.ep?.season ?? ''}x${_c.ep?.number ?? ''}|$server|$length|${t.url}';
  }

  Future<bool> _tryOtherFiles(int run, List<Heard> heard) async {
    final active = _c.activeSubTrack;
    if (active == null) return false;
    final others = _c.subtitleTracks.where((t) => t.lang == active.lang && t.url != active.url && !t.translated && !PlayerController.cameWithVideo(t)).take(5).toList();
    for (var i = 0; i < others.length; i++) {
      final t = others[i];
      _say('No clear match for this file. Trying another ${active.language} file (${i + 1} of ${others.length})…');
      final List<SyncCue> cues;
      try {
        cues = parseCues(_c.subCache[t.url] ??= await sub.fetchSubtitleContent(t));
      } catch (_) {
        continue;
      }
      if (run != _run || _gone) return true;
      if (cues.length < 50) continue;
      final lines = [for (final c in cues) (c.start, c.end, c.text)];
      final v = await fitToSpeechInBackground(heard, spokenLines(lines));
      const by = 'the dialogue';
      if (run != _run || _gone) return true;
      SubLog.line('AUTO-SYNC another file (${t.provider} ${t.release}): ${v.kind.name}: ${v.why}');
      if (v.kind != AutoSyncKind.fits) continue;
      if (_key(t) case final key?) SyncMemory.remember(key, v.map!, by);
      final name = t.release.isEmpty ? t.provider : t.release;
      if (_c.subsChosen) {
        _say('No clear match for this file. Another ${active.language} file fits this video: $name', done: true);
        return true;
      }
      _news.add((say: 'Switched to a ${active.language} subtitle that fits this video', switchTo: t));
      return true;
    }
    return false;
  }

  /// The smallest version: the sound is the same in every size and comes inside the picture's
  /// pieces, so the 4K one costs ten times the 480p one for nothing.
  Future<({String url, Map<String, String> headers, double offset, int tall, String? lighter})> _earSource(pz.Media media) async {
    final src = _c.sources.isEmpty || _c.source >= _c.sources.length ? null : _c.sources[_c.source];
    final light = _c.variants.length > 1 ? StreamVariant.lightest(_c.variants) : null;
    if (src != null && light != null && light.url != _c.playUrl) {
      try {
        return (
          url: src.hls ? await StreamProxy.instance.wrap(light.url) : light.url,
          headers: src.hls ? const <String, String>{} : src.headers,
          offset: 0.0,
          tall: light.lines,
          lighter: light.label,
        );
      } catch (_) {}
    }
    return (url: media.uri, headers: media.headers ?? const <String, String>{}, offset: _c.stream.fileStart, tall: StreamVariant.linesOf(qualityLabel(_c.videoW, _c.videoH)), lighter: null);
  }

  void _follow(SyncMap m, {required String by, int places = 0, bool listened = false}) {
    _map = m;
    _by = by;
    _places = places;
    _sayFit();
    _apply(_c.position.value.inMilliseconds / 1000);
    if (listened) {
      if (_key(_c.activeSubTrack) case final key?) SyncMemory.remember(key, m, by);
      _agreed = _c.position.value.inMilliseconds / 1000;
      _doubt = null;
      _checkLater(_run, const Duration(minutes: 3));
    }
  }

  void _sayFit() {
    final m = _map;
    if (m == null) return;
    final shift = m.parts.last.$3;
    final how = m.simple ? ' (${shift >= 0 ? '+' : '−'}${shift.abs().toStringAsFixed(1)}s)' : ', all the way through';
    _say('Synced by $_by$how${_places > 1 ? ', checked at $_places places' : ''}', done: true);
  }

  void _checkLater(int run, Duration wait) {
    _checkTimer?.cancel();
    _checkTimer = Timer(wait, () => unawaited(_checkAhead(run)));
  }

  Future<void> _checkAhead(int run) async {
    final media = _c.lastOpened, m = _map;
    if (run != _run || _gone || m == null || media == null || _earGaveWayFor == media.uri) return;
    if (!_c.playing || _c.reopening || _earAtWork) return _checkLater(run, const Duration(minutes: 1));
    final now = _c.position.value.inMilliseconds / 1000, end = _c.duration.value.inMilliseconds / 1000;
    double? at;
    for (var t = now + 20; t + 30 <= end && t < now + 600; t += 10) {
      final inside = _c.cues.where((c) {
        final (speed, shift) = m.partAt(t);
        final f = c.start * speed + shift;
        return f >= t && f <= t + 30;
      }).length;
      if (inside >= 6) {
        at = t;
        break;
      }
    }
    if (at == null) return _checkLater(run, const Duration(minutes: 5));
    final ear = await _earSource(media);
    if (run != _run || _gone || tooHeavyToHear(lines: ear.tall, tv: PlatformDetector.isTV())) return;
    _earAtWork = true;
    final h = await _ear.hear(ear.url, ear.headers, at - ear.offset, length: 30);
    _earAtWork = false;
    if (run != _run || _gone || _map == null || _earGaveWayFor == media.uri) return;
    if (h == null) return _checkLater(run, const Duration(minutes: 5));
    final heard = Heard(at, h.speech);
    final cues = [for (final c in _c.cues) (c.start, c.end, c.text)];
    final local = checkSpeech(heard, spokenLines(cues), m);
    final (speed, expected) = m.partAt(at);
    SubLog.line('AUTO-SYNC ahead at ${at.round()}s: ${local == null ? 'unclear' : 'shift ${local.toStringAsFixed(2)}s, the map has ${expected.toStringAsFixed(2)}s'}');
    if (local == null) return _checkLater(run, const Duration(minutes: 4));
    if ((local - expected).abs() <= .35) {
      _places++;
      _agreed = at + 30;
      _doubt = null;
      _sayFit();
      return _checkLater(run, const Duration(minutes: 5));
    }
    final doubt = _doubt;
    if (doubt == null || (doubt.$1 - local).abs() > .35) {
      // once could be a stray: heard again a minute on
      _doubt = (local, at);
      return _checkLater(run, const Duration(minutes: 1));
    }
    final from = (_agreed + doubt.$2) / 2;
    SubLog.line('AUTO-SYNC ahead: a new part from ${from.round()}s, shift ${((local + doubt.$1) / 2).toStringAsFixed(2)}s');
    final moved = _map = m.from(from, speed, (local + doubt.$1) / 2);
    if (_key(_c.activeSubTrack) case final key?) SyncMemory.remember(key, moved, _by);
    _places += 2;
    _agreed = at + 30;
    _doubt = null;
    _sayFit();
    _apply(_c.position.value.inMilliseconds / 1000);
    _checkLater(run, const Duration(minutes: 5));
  }

  void _onPosition(Duration p) {
    final secs = p.inMilliseconds / 1000;
    _asItPlays?.position(secs);
    _apply(secs);
  }

  void _apply(double t) {
    final m = _map;
    if (m == null || _gone) return;
    final d = (m.delayAt(t) * 100).round() / 100;
    if ((d - _c.subOffset).abs() < .05) return;
    _autoOffset = d;
    _autoOffsetFor = _c.activeSubTrack?.url;
    _c.subOffset = d;
    _c.changed();
    _c.applySubDelay();
    if (_said) return;
    _said = true;
    _news.add((
      say: m.simple ? 'Subtitles synced to the video (${d >= 0 ? '+' : '−'}${d.abs().toStringAsFixed(1)}s)' : 'Subtitles synced to the video, all the way through',
      switchTo: null,
    ));
  }

  static String _plain(String s) => s.replaceAll(RegExp(r'<[^>]*>|\{[^}]*\}'), '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  Future<void> _syncProbe() async {
    if (_c.notMpv || _gone || _c.subPath == null || _c.cues.isEmpty || !_c.started || !_c.playing || _c.reopening) return;
    try {
      final tp = double.tryParse(await _c.player.getProperty('time-pos') ?? '');
      if (tp == null) return;
      final shown = await _c.player.getProperty('sub-text') ?? '';
      final film = tp + _c.stream.fileStart;
      final at = film - _c.subOffset;
      final want = _c.cues.where((c) => c.start <= at && at < c.end).map((c) => c.text).join(' / ');
      if (shown.trim().isEmpty && want.trim().isEmpty) return;
      final same = _plain(shown) == _plain(want) || (_plain(want).isNotEmpty && _plain(shown).contains(_plain(want)));
      var drift = '';
      if (!same && shown.trim().isNotEmpty) {
        final p = _plain(shown);
        SyncCue? best;
        for (final c in _c.cues) {
          if (_plain(c.text) == p && (best == null || (c.start - at).abs() < (best.start - at).abs())) best = c;
        }
        if (best != null) drift = ' · mpv is showing the line from ${best.start.toStringAsFixed(1)}s, ${(at - best.start).toStringAsFixed(1)}s off';
      }
      SubLog.line('SYNC film ${film.toStringAsFixed(1)}s (mpv ${tp.toStringAsFixed(1)} + offset ${_c.stream.fileStart.toStringAsFixed(1)}): '
          'shows "${SubLog.clip(shown, 45)}" · file says "${SubLog.clip(want, 45)}"${same ? '' : '  <-- DIFFERENT$drift'}');
    } catch (_) {}
  }
}
