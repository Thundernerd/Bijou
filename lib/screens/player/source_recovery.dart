// What to try when a source doesn't play.
//
// [SourceRecovery] is the player's side of that: it opens a source ([SourceRecovery.play], and
// the one your addons line up, [SourceRecovery.playPicked]) and watches it go. A source that
// never starts, stalls for good, or that the engine gives up on is moved on from to the next one
// the [SourceQueue] lines up; a picture too big for the decoder steps down to a smaller quality;
// a source you flag as bad is reported and swapped. Which source is next is the queue's to say
// (source_queue.dart); opening it is [StreamOpener]'s (stream_opener.dart), which meets this as
// its [StreamHost].
//
// What became of it is told to the page as [RecoveryEvent]s, which it shows (the report card,
// notes and toasts, the sources page). The state it leaves (the error, the line under the
// spinner) is the controller's, which the page draws from, with the veil ([SourceRecovery.veiled]).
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

/// What [SourceRecovery] tells the page, for it to show.
sealed class RecoveryEvent {
  const RecoveryEvent();
}

/// [src] is about to be opened: the page readies what it draws for it (the report card, the
/// seek thumbnails) and claims the sound. Told before anything about it is set.
final class OpeningSource extends RecoveryEvent {
  const OpeningSource(this.src);
  final StreamSource src;
}

/// A source from your addons, for [ep], has been handed to the engine under load [id]: its
/// subtitles may be looked for.
final class PickedOpened extends RecoveryEvent {
  const PickedOpened(this.id, this.ep);
  final int id;
  final PlayerEpisode? ep;
}

/// A torrent of load [id] is being fetched (peer to peer): the subtitle files in it may be
/// looked for.
final class TorrentOpened extends RecoveryEvent {
  const TorrentOpened(this.hash, this.id);
  final String hash;
  final int id;
}

/// The best source was chosen for you (by Next).
final class BestChosen extends RecoveryEvent {
  const BestChosen(this.stream);
  final AddonStream stream;
}

/// Nothing plays [ep] by itself: its sources, to pick from.
final class NothingToPlay extends RecoveryEvent {
  const NothingToPlay(this.ep);
  final PlayerEpisode? ep;
}

/// What played [stalled] (or never started) and another source, [label] ('another 1080p
/// source'), is playing instead.
final class SourceSwapped extends RecoveryEvent {
  const SourceSwapped({required this.stalled, required this.label});
  final bool stalled;
  final String label;
}

/// The picture was too big for this device's decoder: quality [to] plays instead of [from].
/// [why]: what the decoder said.
final class SteppedDown extends RecoveryEvent {
  const SteppedDown({required this.from, required this.to, required this.why});
  final String from, to, why;
}

/// The engine said something went wrong (it may not have ended the video).
final class EngineError extends RecoveryEvent {
  const EngineError(this.error);
  final pz.PlayerError error;
}

/// The engine gave the video up, and nothing else was tried: why is on the controller
/// ([PlayerController.failure]).
final class GaveUp extends RecoveryEvent {
  const GaveUp();
}

/// mpv gave up one [part] ('audio', 'video') of the video and plays on with the other; [line]
/// is what it said.
final class PartDropped extends RecoveryEvent {
  const PartDropped(this.part, this.line);
  final String part, line;
}

/// The sound went: [line] says what was done about it.
final class SoundDropped extends RecoveryEvent {
  const SoundDropped(this.line);
  final String line;
}

/// The picture went for good, the sound playing on: said on the controller
/// ([PlayerController.failure]).
final class PictureDropped extends RecoveryEvent {
  const PictureDropped();
}

/// The server said it is busy ([line]); the engine tries again in [secs] seconds.
final class ServerBusy extends RecoveryEvent {
  const ServerBusy(this.line, this.secs);
  final String line;
  final int secs;
}

/// Opens sources on the controller's engine, and moves on from one that doesn't play. See the
/// top of this file. The controller makes one and owns it; the page reaches it as
/// [PlayerController.recovery].
///
/// The page asks: [play] (a source found by the page itself), [playPicked] (the source your
/// addons line up), [handPick], [reportBad] and [handedToMpv]. The rest it does by itself, from
/// what the engine says.
class SourceRecovery implements StreamHost {
  /// [askP2p]: whether a torrent may be fetched peer to peer (it asks you). [openElsewhere]:
  /// hands a video to another app instead (Settings > Playback > external player), and says
  /// whether it did.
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

  /// What became of a source, for the page to show.
  Stream<RecoveryEvent> get events => _events.stream;

  void _say(RecoveryEvent e) {
    if (!_c.disposed) _events.add(e);
  }

  /// Black over the video while a reopen swaps streams, so it doesn't flicker.
  bool veiled = false;

  /// This device refused the sound untouched (passthrough): it is decoded here from now on.
  bool passthroughGivenUp = false;

  Timer? _swapTimer;
  Timer? _startTimer;
  (StreamSource, int)? _watched; // what the start-up watch is on: the source and its load
  bool _shown = false; // a frame of the source opened last has shown
  bool _gaveUp = false; // the player ended the video with an error: its words come next

  // ── the page asks ──

  /// Opens [src], at [at] when it is more than 5 seconds in, and watches it start.
  Future<void> play(StreamSource src, {Duration? at}) async {
    _say(OpeningSource(src));
    _c.clearError();
    _shown = false;
    final resume = at != null && at > const Duration(seconds: 5) ? at : null;
    if (resume != null) _c.holdAt(resume);
    _c.videoW = _c.videoH = 0;
    // (the link's own subtitle files, in place of another link's)
    _c.subtitleTracks = _c.withStreamSubs(_c.subtitleTracks);
    _c.changed();
    final opening = _c.stream.open(src, at: resume, patient: _c.torrent != null);
    _watchStart(src, _c.openSeq);
    await opening;
  }

  /// Plays the picked stream ([PlayerController.pick]) for load [id]. Another episode comes from
  /// the same addon, the same release when it has it. The exception is the Next episode button
  /// with "Autoplay the best source" on ([viaNext]): then every addon is asked and the best match
  /// by your autoplay order plays, staying with the source you had only when nothing fits. An
  /// episode picked in the list is never chosen for you. When nothing has the episode:
  /// [NothingToPlay].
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
    // a torrent from the last episode stops downloading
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
    // debrid on: the service fetches the torrent and hands back an HTTPS link, no P2P here
    final viaDebrid = pick.stream.torrent && Debrid.active;
    // P2P turned off since (the next episode's torrent, say): ask before the engine starts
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
      // peer to peer: our engine fetches it and the player streams it from 127.0.0.1
      final st = pick.stream;
      _c
        ..watchTorrent(st.infoHash!)
        ..torrentNote = 'Finding peers…'
        ..changed();
      try {
        // the season and episode are for a source that names no file (the built-in one): the
        // episode's file is then found by name.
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
        unawaited(Torrents.forgetPrepared()); // ones only pointed at on the sources list go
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

  /// Another source, [p], picked by hand (the Sources overlay): it plays from where the video is
  /// now, the next episodes follow it, and it starts a fresh fallback run. False when it is what
  /// plays already. Loading it is the page's next step (a new load).
  bool handPick(AddonPick p) {
    final now = _c.pick?.stream;
    if (now != null && p.stream.sameAs(now)) return false;
    _c.resumeOverride = _c.position.value > const Duration(seconds: 5) ? _c.position.value : null;
    // picked by hand: the next episodes follow this one, not the best
    _c.queue.handPick(p);
    return true;
  }

  /// You flagged what's playing as bad: it is reported, and the next source down the line plays.
  /// False when nothing is picked or there is no next one (choosing another is up to you).
  bool reportBad() {
    if (_c.pick == null) return false;
    final id = _c.loadId;
    _c.resumeOverride = _c.position.value > const Duration(seconds: 5) ? _c.position.value : null;
    return _tryInstead(id, _c.queue.markBad());
  }

  /// Media3 couldn't play this video and its plugin carried on with mpv, at the same spot: mpv
  /// starts on the file from nothing, so it gets the time any player gets to start one. (The
  /// clock used to run on from when Media3 opened it; on a slow host that left mpv a few
  /// seconds, and the link was given up on while mpv was still opening it: "it says media3
  /// can't play this one - using mpv, and then it skips to another source".) With Auto, mpv
  /// opens one quality again where the video is; that reopen is the newest load from there, and
  /// the start-up watch goes on with it.
  void handedToMpv() {
    _shown = false;
    final watched = _watched;
    if (watched != null && (_startTimer?.isActive ?? false)) _watchStart(watched.$1, watched.$2);
    unawaited(_c.stream.handedToMpv(onReopen: () {
      final watched = _watched;
      if (watched != null && (_startTimer?.isActive ?? false)) _watchStart(watched.$1, _c.openSeq);
    }));
  }

  // ── when one doesn't play ──

  /// What's playing didn't play: the next one down the line ([SourceQueue.next]), a few times
  /// over. [like]: the quality to keep to ('1080p').
  bool _nextBest(int id, {String? like}) {
    if (!_c.current(id)) return false;
    return _tryInstead(id, _c.queue.next(like: like));
  }

  /// Plays [next], lined up by the queue in place of what didn't play. False without one.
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

  /// Settings > Playback > Auto-swap stalled sources: a video that has played and stops to load
  /// for 20 seconds is swapped for another source.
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

  /// Settings > Playback > Auto-swap stalled sources: what's playing never started (nothing
  /// loaded in time) or stopped to load for good, so another source plays it, of the same
  /// quality when there is one (1080p for 1080p), from where it was. Your own pick too (a
  /// source picked from the list used to sit on the spinner). Not a torrent still finding
  /// peers.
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

  /// A link that never gets going shouldn't leave you on the spinner: after a while, carry on
  /// the search from there, one at a time, to the next that plays.
  void _watchStart(StreamSource src, int seq, {Duration extra = Duration.zero}) {
    _startTimer?.cancel();
    _watched = (src, seq);
    _startTimer = Timer(const Duration(seconds: 25) + extra, () async {
      final id = _c.loadId;
      if (_c.disposed || seq != _c.openSeq || _c.player.state.duration > Duration.zero) return;
      // nothing loaded: another source, of the same quality first (a torrent still finding
      // peers is left be)
      if (AppSettings.autoSourceSwap.value && _c.pick != null) {
        await _swapAway(id, stalled: false);
      }
    });
  }

  /// The player's errors. Every one is told ([EngineError]). One that ended the video (it would
  /// not open, nothing here decodes it, the link died) moves on, or is said on screen.
  void _onError(pz.PlayerError e) {
    // (a picture too big for the decoder, with a smaller quality to go to: that one plays instead)
    if (e.cause == pz.PlayerError.videoTooBig && _stepDown(e)) return;
    _say(EngineError(e));
    final ended = _gaveUp ||
        const {pz.PlayerError.playerInitFailed, pz.PlayerError.serverHttp404, pz.PlayerError.serverHttp500, pz.PlayerError.audioOutputFailed}.contains(e.cause);
    _gaveUp = false;
    if (ended) unawaited(_playerFailed(e));
  }

  /// The player gave the video up. That used to end as a black, silent screen: the spinner went
  /// and nothing took its place, whatever the cause (testers: "a black screen, no audio" on
  /// Dolby Vision and HDR films). A link from your addons that never showed is moved on from, as
  /// one that never starts is; anything else says why it did not play, in the middle of the
  /// screen ([GaveUp]).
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

  /// Media3 said the picture is too big for this device's decoder (pz.PlayerError.videoTooBig):
  /// the next smaller quality is opened at the same spot ([SteppedDown]). False when there is
  /// nothing smaller to go to.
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
      // what the decoder said of the picture it refused, before the smaller one replaces it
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

  // ── half a video: a picture with no sound, or sound over a black screen ──

  int _droppedAt = -1; // the open whose dropped half has been said
  final _droppedParts = <String>{};

  /// mpv gives up one half of a video and plays on with the other, saying so only in its log
  /// (PlaybackFailure.droppedPart). That was the other way to a silent film or a black screen
  /// with nothing said. (Media3 hands such a video to mpv itself.)
  void _watchForDroppedPart(pz.PlayerLog l) {
    if (l.prefix == 'tv-basic') return; // (the page's: the TV's basic player, for the report card)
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

  /// No sound. When it was being sent on untouched (Passthrough) and this device would not open
  /// its output for it, it is decoded here instead from now on, and the track put back on; a
  /// track nothing here can decode says so.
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

  /// No picture, the sound playing on: said in the middle of the screen once mpv has in fact
  /// let the picture go (it tries software decoding first).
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

  /// Media3 is waiting on a server that said it is busy (HTTP 429, or 503 with a Retry-After; see
  /// ServerBusyPolicy on Android): told while it waits, and the start watch given the time it
  /// waits, so the link is not given up on meanwhile.
  void _watchForBusyServer(pz.PlayerLog l) {
    if (l.prefix != 'server-busy' || _c.disposed) return;
    final line = l.text.trim();
    final secs = int.tryParse(RegExp(r'in (\d+) s').firstMatch(line)?[1] ?? '') ?? 30;
    SubLog.line('the server is busy: $line');
    _say(ServerBusy(line, secs));
    final w = _watched;
    if (w != null && !_c.started) _watchStart(w.$1, w.$2, extra: Duration(seconds: secs + 5));
  }

  // ── StreamHost: what the opener needs ──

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

  /// Hands mpv the subtitle file and its timing before a load, so the right line is up from
  /// the first frame instead of being added once the stream is already playing.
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

  /// Opens [m] (its start in film time; the file begins [timelineOffset] into the film). Media3
  /// and an LG TV's player take the subtitle file in use along with the video (mpv was told in
  /// [prepare]), and put it on. Only [StreamOpener] opens anything.
  @override
  Future<void> load(pz.Media m, {bool play = true, Duration timelineOffset = Duration.zero}) async {
    final elsewhere = _openElsewhere;
    if (play && AppSettings.preferExternalPlayer.value && elsewhere != null) {
      // (another app is handed the file in its own time)
      if (await elsewhere(m.start == null ? m : m.copyWith(start: m.start! - timelineOffset))) {
        play = false;
      }
    }
    // (Media3: whether there is a smaller quality to go to, should this picture be too big for
    // the device's decoder: see _stepDown)
    if (_c.media3) await _c.player.setProperty('vyse-lower-quality', _c.stream.stepDownTarget() != null ? 'yes' : 'no');
    if (!_c.notMpv) return _c.player.open(m, play: play, timelineOffset: timelineOffset);
    final path = _c.subPath;
    await _c.player.open(m, play: play, externalSubtitles: path == null ? null : [_c.subFile(path)], timelineOffset: timelineOffset);
    // a file picked while this open was on its way reached the player before the video did,
    // and went with the one before it: hand it over again
    final now = _c.subPath;
    if (now != null && now != path && !_c.disposed) {
      await _c.player.addSubtitleFile(Uri.file(now).toString(), title: _c.activeSubTrack?.language, language: _c.activeSubTrack?.lang);
    }
  }

  /// Stops watching: the timers, the engine, the opener.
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
