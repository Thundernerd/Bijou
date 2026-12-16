import 'dart:async';
import 'dart:io';

import '../../core/logs/sub_log.dart';
import '../../data/app_settings.dart';
import '../../data/playback/intro_db.dart';
import '../../data/playback/playback_failure.dart';
import '../../data/playback/playback_report.dart';
import '../../data/playback/player_engine.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/debrid/debrid.dart';
import '../../data/sources/source_queue.dart';
import '../../data/sources/sources.dart';
import '../../data/sources/torrents.dart';
import '../../mpv/mpv.dart' as pz;
import 'player_controller.dart';
import 'player_page.dart' show PlayerEpisode;
import 'stream_opener.dart';

sealed class RecoveryEvent {
  const RecoveryEvent();
}

final class OpeningSource extends RecoveryEvent {
  const OpeningSource(this.src);
  final StreamSource src;
}

final class PickedOpened extends RecoveryEvent {
  const PickedOpened(this.id, this.ep);
  final int id;
  final PlayerEpisode? ep;
}

final class TorrentOpened extends RecoveryEvent {
  const TorrentOpened(this.hash, this.id);
  final String hash;
  final int id;
}

final class BestChosen extends RecoveryEvent {
  const BestChosen(this.stream);
  final AddonStream stream;
}

final class NothingToPlay extends RecoveryEvent {
  const NothingToPlay(this.ep);
  final PlayerEpisode? ep;
}

final class SourceSwapped extends RecoveryEvent {
  const SourceSwapped({required this.stalled, required this.label});
  final bool stalled;
  final String label;
}

final class SteppedDown extends RecoveryEvent {
  const SteppedDown({required this.from, required this.to, required this.why});
  final String from, to, why;
}

final class EngineError extends RecoveryEvent {
  const EngineError(this.error);
  final pz.PlayerError error;
}

final class GaveUp extends RecoveryEvent {
  const GaveUp();
}

final class PartDropped extends RecoveryEvent {
  const PartDropped(this.part, this.line);
  final String part, line;
}

final class SoundDropped extends RecoveryEvent {
  const SoundDropped(this.line);
  final String line;
}

final class PictureDropped extends RecoveryEvent {
  const PictureDropped();
}

final class ServerBusy extends RecoveryEvent {
  const ServerBusy(this.line, this.secs);
  final String line;
  final int secs;
}

class SourceRecovery implements StreamHost {
  SourceRecovery(this._c, {Future<bool> Function()? askP2p, Future<bool> Function(pz.Media media)? openElsewhere})
      : _askP2p = askP2p,
        _openElsewhere = openElsewhere {
    final s = _c.player.streams;
    _subs
      ..add(_c.bufferingChanges.listen(_onBuffering))
      ..add(_c.positions.listen((_) {
        if (veiled && !_c.buffering) {
          veiled = false;
          _c.changed();
        }
      }))
      ..add(s.playbackRestart.listen((_) => _shown = true))
      ..add(s.fileLoadFailed.listen((_) => _gaveUp = true))
      ..add(s.error.listen(_onError))
      ..add(s.log.listen(_watchForDroppedPart))
      ..add(s.log.listen(_watchForBusyServer));
  }

  final PlayerController _c;
  final Future<bool> Function()? _askP2p;
  final Future<bool> Function(pz.Media media)? _openElsewhere;
  final _subs = <StreamSubscription<Object?>>[];
  final _events = StreamController<RecoveryEvent>.broadcast(sync: true);

  Stream<RecoveryEvent> get events => _events.stream;

  void _say(RecoveryEvent e) {
    if (!_c.disposed) _events.add(e);
  }

  bool veiled = false;

  /// This device refused passthrough sound: it is decoded here from now on.
  bool passthroughGivenUp = false;

  Timer? _swapTimer;
  Timer? _startTimer;
  (StreamSource, int)? _watched;
  bool _shown = false;
  bool _gaveUp = false;

  Future<void> play(StreamSource src, {Duration? at}) async {
    _say(OpeningSource(src));
    _c.clearError();
    _shown = false;
    final resume = at != null && at > const Duration(seconds: 5) ? at : null;
    if (resume != null) _c.holdAt(resume);
    _c.videoW = _c.videoH = 0;
    _c.subtitleTracks = _c.withStreamSubs(_c.subtitleTracks);
    _c.changed();
    final opening = _c.stream.open(src, at: resume, patient: _c.torrent != null);
    _watchStart(src, _c.openSeq);
    await opening;
  }

  Future<void> playPicked(int id, {bool viaNext = false}) async {
    final ep = _c.ep;
    var finding = false;
    final load = await _c.queue.load(
      ep?.season,
      ep?.number,
      viaNext: viaNext,
      live: () => _c.current(id),
      findingBest: () {
        finding = true;
        _c.note('Finding the best source…');
      },
    );
    if (!_c.current(id)) return;
    if (finding) _c.loadNote = null;
    if (load == SourceLoad.none) return _say(NothingToPlay(ep));
    final pick = _c.pick!;
    if (load == SourceLoad.best) _say(BestChosen(pick.stream));
    final was = _c.torrent;
    if (was != null && was != pick.stream.infoHash) {
      _c.torrent = null;
      unawaited(Torrents.release(was));
    }
    if (pick.stream.torrent && AppSettings.disableTorrentDebrid.value) {
      _c
        ..loadingSources = false
        ..error = 'Torrent and Debrid sources are disabled in Privacy settings.'
        ..changed();
      return;
    }
    // debrid: the service fetches the torrent and hands back an HTTPS link, no P2P here
    final viaDebrid = pick.stream.torrent && Debrid.active;
    // P2P may have been turned off since: ask before the engine starts
    if (pick.stream.torrent && !viaDebrid && !await (_askP2p?.call() ?? Future.value(false))) {
      if (!_c.current(id)) return;
      _c
        ..loadingSources = false
        ..error = 'P2P streaming is off. Pick another source.'
        ..changed();
      return;
    }
    if (!_c.current(id)) return;
    final StreamSource src;
    if (viaDebrid) {
      final st = pick.stream;
      _c.note('Getting it from ${Debrid.name}…');
      try {
        final (season, episode) = pick.target.fileNumbers(st);
        final f = await Debrid.resolve(st, season: season, episode: episode, episodeTitle: ep?.name);
        if (!_c.current(id)) return;
        unawaited(Torrents.forgetPrepared());
        _c.loadNote = null;
        src = StreamSource(url: f.downloadUrl, server: st.addon.name, quality: st.quality, referrer: '', userAgent: '', hls: false);
      } catch (e) {
        if (!_c.current(id)) return;
        if (_nextBest(id)) return;
        final why = '$e'.replaceFirst(RegExp(r'^\w*Exception[^:]*:\s*'), '').trim();
        _c.failed("${Debrid.name} couldn't get this one${why.isEmpty || why.length > 140 ? '' : ': $why'}. Try another source.");
        return;
      }
    } else if (pick.stream.torrent) {
      final st = pick.stream;
      _c
        ..watchTorrent(st.infoHash!)
        ..torrentNote = 'Finding peers…'
        ..changed();
      try {
        // for a source that names no file (the built-in one): the episode's file is then found by name
        final (season, episode) = pick.target.fileNumbers(st);
        final url = await Torrents.open(
          st.infoHash!,
          fileIdx: st.fileIdx,
          filename: st.filename,
          trackers: st.trackers,
          title: st.release,
          season: season,
          episode: episode,
          episodeTitle: ep?.name,
        );
        if (!_c.current(id)) return;
        _say(TorrentOpened(st.infoHash!, id));
        unawaited(Torrents.forgetPrepared());
        src = StreamSource(url: url, server: st.addon.name, quality: st.quality, referrer: '', userAgent: '', hls: false);
      } catch (e) {
        if (!_c.current(id)) return;
        if (_nextBest(id)) return;
        _c
          ..loadingSources = false
          ..error = e is EpisodeNotInTorrent
              ? "This torrent doesn't have that episode. Try another source."
              : 'No peers for this torrent right now. Try another source.'
          ..changed();
        return;
      }
    } else {
      src = Addons.sourceOf(pick);
    }
    final media = _c.media;
    if (_c.anime == null && media.tmdbKnown && !media.isAddon && (!media.isTv || ep != null)) {
      unawaited(fetchSegments(tmdbId: media.id, season: ep?.season, episode: ep?.number).then((s) {
        if (!_c.current(id)) return;
        _c.segments = s;
        _c.changed();
      }));
    }
    _c.found(src);
    await play(src, at: _c.resumeAt);
    if (!_c.current(id)) return;
    _say(PickedOpened(id, ep));
  }

  bool handPick(AddonPick p) {
    final now = _c.pick?.stream;
    if (now != null && p.stream.sameAs(now)) return false;
    _c.resumeOverride = _c.position.value > const Duration(seconds: 5) ? _c.position.value : null;
    _c.queue.handPick(p);
    return true;
  }

  bool reportBad() {
    if (_c.pick == null) return false;
    final id = _c.loadId;
    _c.resumeOverride = _c.position.value > const Duration(seconds: 5) ? _c.position.value : null;
    return _tryInstead(id, _c.queue.markBad());
  }

  /// mpv starts the file from nothing, so the start-up watch restarts; it used to keep Media3's clock
  /// and gave up on links mpv was still opening.
  void handedToMpv() {
    _shown = false;
    final watched = _watched;
    if (watched != null && (_startTimer?.isActive ?? false)) _watchStart(watched.$1, watched.$2);
    unawaited(_c.stream.handedToMpv(onReopen: () {
      final watched = _watched;
      if (watched != null && (_startTimer?.isActive ?? false)) _watchStart(watched.$1, _c.openSeq);
    }));
  }

  bool _nextBest(int id, {String? like}) {
    if (!_c.current(id)) return false;
    return _tryInstead(id, _c.queue.next(like: like));
  }

  bool _tryInstead(int id, AddonPick? next) {
    if (next == null) return false;
    _c
      ..error = null
      ..loadingSources = true
      ..loadNote = "That one didn't play. Trying the next source…"
      ..changed();
    unawaited(playPicked(id));
    return true;
  }

  void _onBuffering(bool v) {
    _swapTimer?.cancel();
    if (v && !_c.reopening && AppSettings.autoSourceSwap.value && _c.started && _c.playing) {
      final id = _c.loadId;
      _swapTimer = Timer(const Duration(seconds: 20), () {
        if (_c.disposed || id != _c.loadId || !_c.buffering || _c.reopening || !_c.playing) return;
        unawaited(_swapAway(id, stalled: true));
      });
    }
  }

  Future<bool> _swapAway(int id, {required bool stalled}) async {
    if (!_c.current(id) || _c.reopening || !AppSettings.autoSourceSwap.value) return false;
    final like = _c.swapQuality;
    final label = like.isEmpty || like == 'Auto' || like == 'SD' ? 'another source' : 'another $like source';
    if (_c.pick == null || _c.torrent != null) return false;
    final ep = _c.ep;
    final next = await _c.queue.swap(ep?.season, ep?.number, like: like, live: () => _c.current(id));
    if (!_c.current(id)) return false;
    final at = _c.position.value;
    if (!_tryInstead(id, next)) return false;
    _c.resumeOverride = stalled && at > const Duration(seconds: 5) ? at : null;
    _say(SourceSwapped(stalled: stalled, label: label));
    return true;
  }

  void _watchStart(StreamSource src, int seq, {Duration extra = Duration.zero}) {
    _startTimer?.cancel();
    _watched = (src, seq);
    _startTimer = Timer(const Duration(seconds: 25) + extra, () async {
      final id = _c.loadId;
      if (_c.disposed || seq != _c.openSeq || _c.player.state.duration > Duration.zero) return;
      // a torrent still finding peers is left be
      if (AppSettings.autoSourceSwap.value && _c.pick != null) {
        await _swapAway(id, stalled: false);
      }
    });
  }

  void _onError(pz.PlayerError e) {
    if (e.cause == pz.PlayerError.videoTooBig && _stepDown(e)) return;
    _say(EngineError(e));
    final ended = _gaveUp ||
        const {pz.PlayerError.playerInitFailed, pz.PlayerError.serverHttp404, pz.PlayerError.serverHttp500, pz.PlayerError.audioOutputFailed}.contains(e.cause);
    _gaveUp = false;
    if (ended) unawaited(_playerFailed(e));
  }

  /// Without this the player ended on a black, silent screen (seen on Dolby Vision and HDR films).
  Future<void> _playerFailed(pz.PlayerError e) async {
    if (_c.disposed) return;
    // (a segment timeline that would not open goes back to trimmed playlists by itself)
    if (_c.stream.recoversByItself) return;
    final seq = _c.openSeq, id = _c.loadId;
    final src = _c.sources.isEmpty || _c.source >= _c.sources.length ? null : _c.sources[_c.source];
    SubLog.line('the player gave the video up: ${PlaybackReport.scrub(e.message)}');
    if ((!_c.started || !_shown) && src != null && _c.pick != null && _nextBest(id)) return;
    if (_c.disposed || seq != _c.openSeq || id != _c.loadId) return;
    final w = PlaybackFailure.words(
      e.message,
      cause: e.cause,
      started: _c.started,
      handOverOff: _c.media3 && !_c.player.mpvCore && !PlayerEngine.handOver,
      otherSources: _c.server == null,
    );
    _startTimer?.cancel();
    _c.showFailure(w);
    veiled = false;
    _c.changed();
    _say(const GaveUp());
  }

  bool _stepDown(pz.PlayerError e) {
    if (_c.sources.isEmpty || _c.source >= _c.sources.length) return false;
    final m = RegExp(r'(\d+)×(\d+)').firstMatch(e.message);
    final failed = m == null ? null : StreamVariant.linesOf(qualityLabel(int.parse(m[1]!), int.parse(m[2]!)));
    final to = _c.stream.stepDownTarget(failedLines: failed);
    if (to == null) return false;
    final v = _c.variant;
    final from = v != null && v < _c.variants.length ? _c.variants[v].label : (m == null ? 'this quality' : qualityLabel(int.parse(m[1]!), int.parse(m[2]!)));
    final label = _c.variants[to].label;
    final src = _c.sources[_c.source];
    _gaveUp = false;
    SubLog.line('Media3: $from is too big for this device\'s decoder, stepping down to $label (${PlaybackReport.scrub(e.message)})');
    unawaited(() async {
      // what the decoder said of the refused picture, before the smaller one replaces it
      Map<String, dynamic> stats = const {};
      try {
        stats = await _c.player.getStats();
      } catch (_) {}
      if (_c.disposed || _c.sources.isEmpty || _c.sources[_c.source] != src) return;
      final said = [
        PlaybackReport.scrub(e.message),
        if (stats['videoTrackSupport'] is String) stats['videoTrackSupport'] as String,
        if (stats['videoDecoderLimit'] is String) stats['videoDecoderLimit'] as String,
      ].join('\n');
      _say(SteppedDown(from: from, to: label, why: said));
      if (to != _c.variant) await _c.stream.pickQuality(to);
      if (!_c.disposed && !_c.started && _c.sources.isNotEmpty && _c.sources[_c.source] == src) _watchStart(src, _c.openSeq);
    }());
    return true;
  }

  int _droppedAt = -1;
  final _droppedParts = <String>{};

  /// mpv drops one half of a video and plays on with the other, saying so only in its log.
  void _watchForDroppedPart(pz.PlayerLog l) {
    if (l.prefix == 'tv-basic') return;
    final part = PlaybackFailure.droppedPart(
      error: l.level == pz.PlayerLogLevel.error || l.level == pz.PlayerLogLevel.fatal,
      prefix: l.prefix,
      text: l.text,
    );
    if (part == null || _c.disposed) return;
    if (_droppedAt != _c.openSeq) {
      _droppedAt = _c.openSeq;
      _droppedParts.clear();
    }
    if (!_droppedParts.add(part)) return;
    // (the track playing now: mpv deselects it right after this line)
    final track = _c.audioNow ?? _c.audioTracks.firstOrNull;
    _say(PartDropped(part, l.text.trim()));
    SubLog.line('mpv gave up the $part of this video: ${l.text.trim()}');
    unawaited(part == 'audio' ? _soundDropped(track) : _pictureDropped());
  }

  Future<void> _soundDropped(pz.AudioTrack? track) async {
    final seq = _c.openSeq;
    void say(String line) {
      if (_c.disposed || seq != _c.openSeq) return;
      _say(SoundDropped(line));
    }

    if (_c.player.audioPassthroughActive && !passthroughGivenUp && !_c.notMpv) {
      passthroughGivenUp = true;
      try {
        await _c.player.setAudioPassthrough(false);
        if (track != null && !_c.disposed && seq == _c.openSeq) await _c.player.selectAudioTrack(track);
      } catch (_) {}
      return say('This device would not take the sound untouched · decoding it here for now');
    }
    say("No sound: this device can't play this audio track · try another track or source");
  }

  /// Only once mpv has actually let the picture go (it tries software decoding first).
  Future<void> _pictureDropped() async {
    final seq = _c.openSeq;
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_c.disposed || seq != _c.openSeq) return;
    String? vid;
    try {
      vid = await _c.player.getProperty('vid');
    } catch (_) {}
    if (_c.disposed || seq != _c.openSeq || (vid != null && vid != 'no')) return;
    const w = (title: 'No picture', why: "this device can't decode this video's picture", hint: 'Pick another source');
    _c.showFailure(w, stopped: false);
    veiled = false;
    _c.changed();
    _say(const PictureDropped());
  }

  /// Media3 waits on a busy server (HTTP 429, or 503 with Retry-After; ServerBusyPolicy on Android):
  /// the start watch is extended by that wait so the link is not given up on.
  void _watchForBusyServer(pz.PlayerLog l) {
    if (l.prefix != 'server-busy' || _c.disposed) return;
    final line = l.text.trim();
    final secs = int.tryParse(RegExp(r'in (\d+) s').firstMatch(line)?[1] ?? '') ?? 30;
    SubLog.line('the server is busy: $line');
    _say(ServerBusy(line, secs));
    final w = _watched;
    if (w != null && !_c.started) _watchStart(w.$1, w.$2, extra: Duration(seconds: secs + 5));
  }

  @override
  bool get alive => !_c.disposed;

  @override
  int get loadId => _c.loadId;

  @override
  bool isCurrent(StreamSource src) => _c.sources.isNotEmpty && _c.source < _c.sources.length && _c.sources[_c.source] == src;

  @override
  bool get playing => _c.playing;

  @override
  Duration get position => _c.position.value;

  @override
  void hold(Duration at) => _c.holdAt(at);

  @override
  void changed() => _c.changed();

  @override
  void veil(bool on) {
    if (_c.disposed) return;
    veiled = on;
    _c.changed();
  }

  /// The subtitle file goes in before the load so the right line is up from the first frame.
  @override
  Future<void> prepare() async {
    final mpv = _c.player;
    if (_c.subPath != null || _c.embeddedSid != null) {
      SubLog.line('PREP open: sub-delay=${(_c.subOffset - _c.stream.fileStart).toStringAsFixed(3)} file=${_c.subPath == null ? '-' : _c.subPath!.split(Platform.pathSeparator).last} built-in=${_c.embeddedSid ?? '-'}');
    }
    await mpv.setProperty('sub-delay', (_c.subOffset - _c.stream.fileStart).toStringAsFixed(3));
    if (_c.notMpv) return; // the file goes in with the video itself: see load
    await _c.engineSettings.setBrightness(AppSettings.videoBrightness.value);
    final path = _c.subPath;
    if (path == null) {
      await mpv.command(['change-list', 'sub-files', 'clr', '']);
    } else {
      await mpv.setProperty('sub-files', path);
    }
    // mpv only switches an external file on by itself when its language is a wanted one
    final lang = path == null ? null : RegExp(r'\.([a-z]{2,3})\.\w+$').firstMatch(path)?[1];
    if (lang != null) await mpv.setProperty('slang', lang);
    await mpv.setProperty('sid', _c.subPath != null ? 'auto' : (_c.embeddedSid ?? 'no'));
  }

  /// Media3 and an LG TV's player take the subtitle file along with the video (mpv got it in [prepare]).
  @override
  Future<void> load(pz.Media m, {bool play = true, Duration timelineOffset = Duration.zero}) async {
    final elsewhere = _openElsewhere;
    if (play && AppSettings.preferExternalPlayer.value && elsewhere != null) {
      // (another app is handed the file in its own time)
      if (await elsewhere(m.start == null ? m : m.copyWith(start: m.start! - timelineOffset))) {
        play = false;
      }
    }
    if (_c.media3) await _c.player.setProperty('vyse-lower-quality', _c.stream.stepDownTarget() != null ? 'yes' : 'no');
    if (!_c.notMpv) return _c.player.open(m, play: play, timelineOffset: timelineOffset);
    final path = _c.subPath;
    await _c.player.open(m, play: play, externalSubtitles: path == null ? null : [_c.subFile(path)], timelineOffset: timelineOffset);
    // a file picked while this open was on its way went with the previous video: hand it over again
    final now = _c.subPath;
    if (now != null && now != path && !_c.disposed) {
      await _c.player.addSubtitleFile(Uri.file(now).toString(), title: _c.activeSubTrack?.language, language: _c.activeSubTrack?.lang);
    }
  }

  void dispose() {
    _swapTimer?.cancel();
    _startTimer?.cancel();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _c.stream.dispose();
    unawaited(_events.close());
  }
}
