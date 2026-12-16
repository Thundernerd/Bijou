// The automatic subtitle sync for one player: the downloaded subtitle file in use lined up with
// the video, and kept so as the film plays. Its pieces live in lib/data/subtitles (the matcher
// in auto_sync.dart, hearing the film in sound_sync.dart and sound_listener.dart, the timings
// kept in sync_memory.dart); this is what runs them for a player.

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

/// Reads the subtitles a video file keeps in its index (MkvSubtitleIndex.read): null when it
/// keeps none, or the file could not be read.
typedef SubtitleIndexReader = Future<List<MkvSubtitleTrack>?> Function(String url, {Map<String, String> headers});

/// Something the page is to say, in a toast: [say]. With [switchTo], the automatic sync found
/// that another file fits this video, and the page is to put it on.
typedef SyncNews = ({String say, sub.SubtitleTrack? switchTo});

/// Times the downloaded subtitle file in use to the video, every way there is: by the video's
/// own subtitles read from its file's index (whatever the engine); on mpv also by the video's
/// own track as it plays, kept on hidden as mpv's second subtitle; and with neither, by the
/// speech in the film's sound. A fit found is followed as the film plays (the file's delay kept
/// to it), checked again further on when it was found by listening, and remembered for this
/// video and file. Never for a subtitle that came with the video, and never over a timing you
/// set yourself.
///
/// It belongs to a [PlayerController] (its `sync`) and reads the player's state from it: the
/// subtitle in use and its lines, what plays and where. It follows the controller's positions
/// and buffering and the engine's second-subtitle lines itself, from when it is made until
/// [dispose]. The delay it settles on goes into the controller's `subOffset` and to the engine.
///
/// The page tells it what happened to the subtitle ([fileOn], [fileOff], [leaveAlone],
/// [newFile], [arm], [secondTrackWanted]) and what you asked for ([syncNow], [undo], [byHand]),
/// shows [note] under the menu's switch (with [canSyncNow] and [canUndo]), and says [news].
class SubtitleSync {
  /// [ear] hears stretches of the film's sound; [readIndex] reads its file's subtitle index.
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
  final SoundListener _ear; // hears stretches of its sound (sound_listener.dart)
  final SubtitleIndexReader _readIndex;
  final _subs = <StreamSubscription<Object?>>[];
  final _news = StreamController<SyncNews>.broadcast(sync: true);

  List<Span>? _file; // the file being timed; null when nothing is
  int _run = 0; // the newest attempt: an older one that answers late is dropped
  SyncMap? _map; // where the file's lines belong, followed as the film plays
  bool _said = false; // the "synced" note was shown for this file
  String? _indexFor; // the video whose index was read for this file
  AutoSync? _asItPlays; // listening to the video's own track, for the file in use; null when not
  String? _sid; // the video's own track it listens to (mpv's number for it)
  String? _sidUrl; // the video it listens on: another one starts it over
  int _looked = 0; // lines heard at the last look
  bool _busy = false; // a look is under way
  String? _earFor; // the video listened to by ear for this file
  bool _earAtWork = false; // a stretch of the film's sound is being fetched and heard right now
  String? _earGaveWayFor; // the video whose listening was stopped because the film had to load
  Timer? _checkTimer; // the next look ahead, after a fit found by listening
  String _by = ''; // what the fit followed was found by, for the menu
  int _places = 0; // stretches of the film that agree with it
  double _agreed = 0; // where the film was last heard to agree with it (film seconds)
  (double, double)? _doubt; // a shift heard once, ahead, that the map doesn't have, and where
  String? _status; // what the automatic sync is doing, or found, for the file in use
  bool _done = false; // it has finished with this file (fits, or gave up): Sync now may try again
  double _before = 0; // the file's delay before the automatic sync changed it, for Undo
  Timer? _probe; // the log's look at what mpv shows, every few seconds

  double? _autoOffset; // the delay it set last (the next file may be timed too); null once you set one
  String? _autoOffsetFor; // the subtitle (its link) that delay was worked out for

  /// The delay it set last, while it is still its own (you haven't set one since).
  double? get autoOffset => _autoOffset;

  /// The subtitle (its link) [autoOffset] was worked out for.
  String? get autoOffsetFor => _autoOffsetFor;

  /// The timing on now is the automatic sync's, not yours: remembered with your progress as such,
  /// so it may be timed again next time.
  bool get timedIt => _autoOffset != null && _autoOffset == _c.subOffset;

  /// What the page is to say: the file synced, or another file that fits.
  Stream<SyncNews> get news => _news.stream;

  bool get _gone => _c.disposed;

  // ── what the page and the controller tell it ──

  /// A new load (the controller's startLoad): whatever was being timed stops. [timed]: the
  /// subtitle coming back with your progress carries a delay the automatic sync set, for the
  /// file [timedFor]; it may be timed again (another source, a later spot).
  void newLoad({double? timed, String? timedFor}) {
    _autoOffset = timed;
    _autoOffsetFor = timedFor;
    _stop();
  }

  /// A downloaded subtitle file has just been put on (its lines are the controller's `cues`):
  /// it is timed, unless it is off in Settings or the timing is yours.
  void fileOn() {
    _start();
    if (SubLog.enabled) _probe ??= Timer.periodic(const Duration(seconds: 8), (_) => _syncProbe());
  }

  /// Subtitles off: nothing is timed.
  void fileOff() {
    _stop();
    _probe?.cancel();
  }

  /// A subtitle that came with the video is on: nothing times it, and a delay the automatic sync
  /// set for the file before it doesn't stay on it. (A delay you set yourself does.)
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

  /// A new subtitle file, [url], is about to show: a delay the automatic sync worked out for the
  /// file before belonged to that one, so this one starts from none (said to the engine). A
  /// timing you set yourself stays. It used to keep it, and a file auto-sync then couldn't time
  /// sat that far off, out of sight, until the player was opened again (the user's Android TV,
  /// 2026-12-11, both engines).
  void newFile(String url) {
    final auto = _autoOffset;
    if (_autoOffsetFor == url || auto == null || (_c.subOffset - auto).abs() >= .01 || _c.subOffset == 0) return;
    SubLog.line('  the ${_c.subOffset}s auto-sync set for the file before is taken off');
    _autoOffset = null;
    _c.subOffset = 0;
    _c.changed();
    _c.applySubDelay();
  }

  /// The second subtitle is wanted on screen (dual subtitles): the video's own track it listened
  /// to there is taken off.
  void secondTrackWanted() => _stopListening();

  /// You set the timing to [seconds] yourself (the sync panel): it is yours from now on, the
  /// automatic sync stops for this file and its last delay is forgotten.
  void byHand(double seconds) {
    _stop();
    _autoOffset = null;
    _c.subOffset = seconds;
    _c.changed();
    _c.applySubDelay();
  }

  // ── the menu ──

  /// What "Sync automatically" is doing for this video, under it in the subtitle menu: what it
  /// is working on, what it found, or why it can't (it used to say "Lines them up with the
  /// video" through all of those, so a file it couldn't time looked like a switch that did
  /// nothing).
  String get note {
    final on = AppSettings.autoSyncSubtitles.value;
    if (!on) return 'Lines them up with the video';
    if (PlayerController.cameWithVideo(_c.activeSubTrack)) return 'Not for built-in subtitles: they came timed for this video';
    if (_c.subPath == null) return 'Pick a subtitle and it is lined up with the video';
    if (_c.subOffset != 0 && _c.subOffset != _autoOffset && _map == null) return 'Your own timing comes first. Sync now to replace it';
    return _status ?? 'Lines them up with the video';
  }

  /// Sync now (the subtitle menu): the file in use timed again from the start, every way there
  /// is, even over a timing of your own or a listening that had to stop for the film once.
  bool get canSyncNow =>
      AppSettings.autoSyncSubtitles.value &&
      _c.subPath != null &&
      _c.cues.isNotEmpty &&
      !PlayerController.cameWithVideo(_c.activeSubTrack) &&
      (_file == null || _done);

  /// It follows a fit for the file in use: Undo takes it off.
  bool get canUndo => _map != null;

  void syncNow() {
    if (!canSyncNow) return;
    SubLog.line('AUTO-SYNC now (asked for)');
    if (_key(_c.activeSubTrack) case final key?) SyncMemory.forget(key); // (heard afresh)
    _earGaveWayFor = null;
    _autoOffset = _c.subOffset; // (yours to replace: you asked)
    _autoOffsetFor = _c.activeSubTrack?.url;
    _start();
  }

  /// Undo (the subtitle menu): the timing the automatic sync set is taken off, back to what
  /// the file had before it, and nothing times this file again until you ask.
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

  /// "Sync automatically" turned off or on while you watch (in the subtitle menu, or Settings):
  /// off stops it and undoes a timing it set; on lines the file up now, even over a timing of
  /// your own (you asked it to).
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

  /// The automatic sync says [s] under its switch. [done]: it has finished with this file (it
  /// fits, or it gave up), so Sync now may start it over.
  void _say(String? s, {bool done = false}) {
    _status = s;
    _done = done;
    _c.changed();
  }

  // ── a run: started for the file in use, stopped by anything that changes it ──

  /// Starts timing the downloaded file just put on by the video's own subtitles: from the video
  /// file's index when it keeps one (whatever the engine), and on mpv also as it plays, with the
  /// video's own track on, hidden; with none of its own, by the speech in its sound (whatever
  /// the engine). Not when it is off in Settings, or when the timing is yours: set by hand, or
  /// remembered that way. And never for a subtitle that came with the video (inside its
  /// file, or a file in its torrent): that one is in time already.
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

  /// Lets go of everything: the listening, the timers, what it follows. The controller's
  /// dispose.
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

  // ── the video's own subtitles: its file's index, and mpv's hidden second subtitle ──

  /// The video's own text subtitle to time a file by: a full one (not only the forced lines),
  /// plain before styled (ASS signs and songs blur the timing), without sound descriptions when
  /// there is a choice, in the file's language first, then English.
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

  /// Looks for the video's own subtitles, again after each open (the page, once the video's
  /// tracks are read): in the file's index (once for each video), and on mpv as it plays, with
  /// the video's own track as its hidden second subtitle (every open starts with none). Another
  /// video (a source or server switch) starts over.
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
    if (ref == null) return; // nothing of the video's own to go by (yet)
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
      if (_sid != sid) return; // stopped meanwhile (another subtitle, your own timing)
      await _c.player.setProperty('secondary-sid', sid);
    } catch (e) {
      SubLog.line('  AUTO-SYNC could not put it on: $e');
    }
  }

  /// The video's own subtitles from the file's index: the whole film at once. A fit is followed
  /// from then on, and the hidden track is taken off (there is nothing more to learn). With no
  /// index, by ear.
  Future<void> _fromIndex(int run, String url, Map<String, String> headers, List<Span> file) async {
    if (_map == null) _say("Reading the video's own subtitles…");
    final tracks = await _readIndex(url, headers: headers);
    if (run != _run || _gone) return;
    // a full text track (not only the forced lines), plain before styled (ASS signs and songs
    // blur the timing), without sound descriptions when there is a choice, in the file's
    // language first, then English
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
      // (mpv may still hear something as it plays)
      if (_sid != null) return _say("Following the video's own subtitles as it plays…");
      return _say("No clear match with the video's own subtitles. Try another file", done: true);
    }
    _stopListening();
    _follow(v.map!, by: "the video's own subtitles");
  }

  /// Takes the video's own track off mpv's second subtitle.
  void _stopListening() {
    _asItPlays = null;
    final sid = _sid;
    _sid = null;
    if (sid != null && !_c.notMpv) unawaited(_c.player.setProperty('secondary-sid', 'no').catchError((Object _) {}));
  }

  /// A line of the video's own track, as it shows (hidden). Every 8 lines once there are enough
  /// (every 40 after a couple of hundred), a look at where the file fits, away from the screen's
  /// thread. A fit is followed, and the listening goes on, so a part further on that needs
  /// another shift is found too. Only a clear answer changes anything.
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
      // nothing clear after a couple of hundred lines, and nothing found before: let it go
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

  // ── by ear: the film's speech ──

  /// The file timed by the film's speech (sound_sync.dart), for a video with nothing of its own
  /// to go by: no index, and on mpv no text subtitles to follow as it plays. Once the film is
  /// playing, two stretches of its sound, where the file has dialogue, are decoded ahead by
  /// mpv's listener core (nothing is played out loud) and heard for speech; then two more if
  /// that wasn't clear. Only a clear fit is followed. Not for a torrent: the stretches would
  /// come from its peers, taking from the film's own download.
  Future<void> _byEar() async {
    final media = _c.lastOpened;
    if (_file == null || media == null || _earFor == media.uri || _map != null) return;
    _earFor = media.uri;
    final run = _run;
    // the film playing, its length and tracks known (and not competing with its start)
    for (var i = 0; i < 90 && (!_c.started || _c.duration.value <= Duration.zero || _c.reopening); i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (run != _run || _gone) return;
    }
    if (!_c.started || _map != null) return;
    if (!_c.notMpv && _ref() != null) return; // its own subtitles, followed as it plays
    // timed before, for this video and file (or handed over by _tryOtherFiles)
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
    // (the film had to stop for it once: not again, unless you ask)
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
      if (run == _run && !_gone) _ear.stop(); // nothing more to hear
    }
  }

  /// The film stopped to load (the controller's bufferingChanges) while its sound was being
  /// listened to, and not for a seek: the film comes first.
  void _onBuffering(bool v) {
    if (_gone) return;
    if (v && _earAtWork && _c.started && !_c.reopening && clock.now().difference(_c.seekAt) > const Duration(seconds: 3)) _earGivesWay();
  }

  /// The film stopped to load while its sound was being listened to: the listening ends there,
  /// for this video. Timing the subtitles is not worth a film that stutters; they keep the
  /// timing they have.
  void _earGivesWay() {
    _earAtWork = false;
    _earGaveWayFor = _c.lastOpened?.uri;
    _ear.stop();
    SubLog.line('AUTO-SYNC by ear: the film stopped to load, so the listening stops for this video');
    if (_map == null) _say('Stopped while the film loaded. Sync now to try again', done: true);
  }

  /// What a timing is remembered by (sync_memory.dart): the title and episode, the server
  /// (without its size: every size of a stream is one release), the stream's length, and the
  /// subtitle file [t]. Null until the video's length is known.
  String? _key(sub.SubtitleTrack? t) {
    final src = _c.sources.isEmpty || _c.source >= _c.sources.length ? null : _c.sources[_c.source];
    final length = _c.duration.value.inSeconds;
    if (t == null || src == null || length <= 0) return null;
    final m = _c.media;
    final server = src.server.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '');
    return '${m.isTv ? 'tv' : 'movie'}:${m.addonId ?? ''}:${m.id}:${_c.ep?.season ?? ''}x${_c.ep?.number ?? ''}|$server|$length|${t.url}';
  }

  /// The file in use fits nothing heard: the other files in its language (up to five, none
  /// made by translation) are timed against the same stretches, nothing more listened to.
  /// The first that fits is remembered with its timing; picked by the app, it is switched to
  /// (and in time at once: [news]); picked by you, it is named instead, yours stays. True when
  /// one fit.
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

  /// What is listened to: the smallest version of the stream there is. The sound is the same in
  /// every size and comes inside the picture's own pieces, so the 4K one costs ten times the
  /// 480p one for nothing. With no smaller version it is the film's own stream. [offset]: a
  /// stream opened part way along counts its time from there; [tall]: its picture's height;
  /// [lighter]: the smaller version's label, when it is one.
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

  // ── following a fit ──

  /// Follows [m] from now on: the file's delay is kept to it as the film plays. [by]: what it
  /// was timed by, and [places] how many stretches of the film agreed, for the menu.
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

  /// After a fit found by listening: every few minutes, 30 seconds just ahead of where the film
  /// plays (where the file has lines) are heard and checked against the map. A stretch that
  /// agrees adds to "checked at"; one that doesn't is heard again a minute on, and when that
  /// says the same, the map takes a new part from between the two (a scene one release has and
  /// the other hasn't, or a file that slowly slides). Same rules as the first listening: the
  /// lightest version, never on a TV for a stream over 1080p, and none once the film had to
  /// stop to load for it.
  Future<void> _checkAhead(int run) async {
    final media = _c.lastOpened, m = _map;
    if (run != _run || _gone || m == null || media == null || _earGaveWayFor == media.uri) return;
    if (!_c.playing || _c.reopening || _earAtWork) return _checkLater(run, const Duration(minutes: 1));
    final now = _c.position.value.inMilliseconds / 1000, end = _c.duration.value.inMilliseconds / 1000;
    // the first 30 s from 20 s ahead holding six of the file's lines, by the map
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

  /// Each position the controller passes on: the video's own track heard as it plays learns
  /// what has played, and the map followed sets the delay for it.
  void _onPosition(Duration p) {
    final secs = p.inMilliseconds / 1000;
    _asItPlays?.position(secs);
    _apply(secs);
  }

  /// The file's delay for this moment of the film [t], by the map being followed. The first
  /// change says so; the ones after (a file that slides, a part with another shift) are quiet.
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

  // ── the log ──

  static String _plain(String s) => s.replaceAll(RegExp(r'<[^>]*>|\{[^}]*\}'), '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

  /// Every few seconds while a subtitle file is on: the line mpv shows next to the line the file
  /// says should be up now, and how far off it is when they differ.
  Future<void> _syncProbe() async {
    if (_c.notMpv || _gone || _c.subPath == null || _c.cues.isEmpty || !_c.started || !_c.playing || _c.reopening) return;
    try {
      final tp = double.tryParse(await _c.player.getProperty('time-pos') ?? '');
      if (tp == null) return;
      final shown = await _c.player.getProperty('sub-text') ?? '';
      final film = tp + _c.stream.fileStart; // where we are in the film
      final at = film - _c.subOffset; // the file's clock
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
